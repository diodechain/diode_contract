#!/usr/bin/env python3
"""Audit compiled Foundry artifacts for post-Constantinople opcodes, remappings, EVM version, and EIP-170 size limits.

Usage:
  python3 scripts/audit_bytecode.py --profile diode
  python3 scripts/audit_bytecode.py --profile all
  python3 scripts/audit_bytecode.py --artifact out/Drive.sol/Drive.json [--profile diode]
"""

import argparse
import json
import os
import shutil
import subprocess
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EIP170_LIMIT = 24_576
SOLC_CBOR_TRAILER = b"\x64solc\x43"

EXPECTED_EVM = {
    "diode": "constantinople",
    "base": "prague",
    "oasis": "paris",
    "moonbeam": "cancun",
}

EVM_ORDER = (
    "homestead",
    "tangerineWhistle",
    "spuriousDragon",
    "byzantium",
    "constantinople",
    "petersburg",
    "istanbul",
    "berlin",
    "london",
    "paris",
    "shanghai",
    "cancun",
    "prague",
)

POST_CONSTANTINOPLE_OPCODES = {
    0x46: "CHAINID (Istanbul)",
    0x47: "SELFBALANCE (Istanbul)",
    0x48: "BASEFEE (London)",
    0x49: "BLOBHASH (Cancun)",
    0x4A: "BLOBBASEFEE (Cancun)",
    0x5C: "TLOAD (Cancun)",
    0x5D: "TSTORE (Cancun)",
    0x5E: "MCOPY (Cancun)",
    0x5F: "PUSH0 (Shanghai)",
}

DEFAULT_ARTIFACTS = [
    ("Drive", ["out/Drive.sol/Drive.json"]),
    ("DriveMember", ["out/DriveMember.sol/DriveMember.json"]),
    ("ChatGroup", ["out/ChatGroup.sol/ChatGroup.json"]),
    ("ManagedProxy", ["out/ManagedProxy.sol/ManagedProxy.json", "out/ManagedProxy.sol/ManagedProxy.0.7.6.json"]),
    ("DriveFactory", ["out/DriveFactory.sol/DriveFactory.json"]),
    ("Proxy", ["out/Proxy.sol/Proxy.json", "out/Proxy.sol/Proxy.0.7.6.json"]),
]


def hex_to_bytes(hex_str: str) -> bytes:
    if hex_str.startswith("0x"):
        hex_str = hex_str[2:]
    return bytes.fromhex(hex_str)


def _decode_cbor_uint(data: bytes, pos: int, end: int, additional: int) -> tuple[int, int]:
    if additional < 24:
        return additional, pos
    if additional == 24:
        width = 1
    elif additional == 25:
        width = 2
    elif additional == 26:
        width = 4
    elif additional == 27:
        width = 8
    else:
        raise ValueError("unsupported CBOR additional info")
    if pos + width > end:
        raise ValueError("truncated CBOR integer")
    return int.from_bytes(data[pos : pos + width], "big"), pos + width


def _decode_cbor_item(data: bytes, pos: int, end: int) -> tuple[object, int]:
    if pos >= end:
        raise ValueError("unexpected end of CBOR data")
    initial = data[pos]
    pos += 1
    major = initial >> 5
    additional = initial & 0x1F

    if major == 7:
        if additional < 24:
            return additional, pos
        if additional == 24:
            if pos + 1 > end:
                raise ValueError("truncated CBOR simple value")
            return data[pos], pos + 1
        if additional == 25:
            if pos + 2 > end:
                raise ValueError("truncated CBOR float16")
            return data[pos : pos + 2], pos + 2
        if additional == 26:
            if pos + 4 > end:
                raise ValueError("truncated CBOR float32")
            return data[pos : pos + 4], pos + 4
        if additional == 27:
            if pos + 8 > end:
                raise ValueError("truncated CBOR float64")
            return data[pos : pos + 8], pos + 8
        raise ValueError("unsupported CBOR simple/float value")

    length, pos = _decode_cbor_uint(data, pos, end, additional)
    if major == 0:
        return length, pos
    if major == 1:
        return -1 - length, pos
    if major == 2:
        if pos + length > end:
            raise ValueError("truncated CBOR byte string")
        return data[pos : pos + length], pos + length
    if major == 3:
        if pos + length > end:
            raise ValueError("truncated CBOR text string")
        text = data[pos : pos + length].decode("utf-8")
        return text, pos + length
    if major == 4:
        items = []
        for _ in range(length):
            item, pos = _decode_cbor_item(data, pos, end)
            items.append(item)
        return items, pos
    if major == 5:
        mapping = {}
        for _ in range(length):
            key, pos = _decode_cbor_item(data, pos, end)
            if not isinstance(key, str):
                raise ValueError("non-string CBOR map key")
            val, pos = _decode_cbor_item(data, pos, end)
            mapping[key] = val
        return mapping, pos
    raise ValueError("unsupported CBOR major type")


def _is_valid_solc_cbor_metadata(data: bytes, start: int, end: int) -> bool:
    if start < 0 or end > len(data) or start >= end:
        return False
    first = data[start]
    if not (0xA1 <= first <= 0xB7):
        return False
    try:
        parsed, cursor = _decode_cbor_item(data, start, end)
    except (ValueError, UnicodeDecodeError):
        return False
    if cursor != end or not isinstance(parsed, dict):
        return False
    solc_ver = parsed.get("solc")
    if not (isinstance(solc_ver, bytes) and len(solc_ver) == 3):
        return False
    ipfs = parsed.get("ipfs")
    bzzr0 = parsed.get("bzzr0")
    bzzr1 = parsed.get("bzzr1")
    has_ipfs = isinstance(ipfs, bytes) and len(ipfs) == 34 and ipfs[:2] == b"\x12\x20"
    has_bzzr0 = isinstance(bzzr0, bytes) and len(bzzr0) == 32
    has_bzzr1 = isinstance(bzzr1, bytes) and len(bzzr1) == 34
    return has_ipfs or has_bzzr0 or has_bzzr1


def strip_cbor_metadata(code: bytes) -> tuple[bytes, int]:
    """Strip Solidity's trailing CBOR metadata section if strictly valid.

    Solidity appends `<cbor-map><2-byte big-endian length>` where `<cbor-map>`
    decodes completely to a definite-length CBOR map containing a 3-byte `solc`
    version and a metadata hash (`ipfs`, `bzzr0`, or `bzzr1`).
    """
    if len(code) < 13:
        return code, 0
    end = len(code) - 2
    meta_len = int.from_bytes(code[end:], "big")
    if 11 <= meta_len <= end and code[end - 9 : end - 3] == SOLC_CBOR_TRAILER:
        start = end - meta_len
        if _is_valid_solc_cbor_metadata(code, start, end):
            return code[:start], meta_len + 2
    return code, 0


def find_solc_cbor_ranges(code: bytes) -> list[tuple[int, int]]:
    """Find all strictly valid solc CBOR metadata sections (including embedded child contracts)."""
    ranges: list[tuple[int, int]] = []
    pos = 0
    while True:
        hit = code.find(SOLC_CBOR_TRAILER, pos)
        if hit == -1:
            break
        end = hit + 9
        if end + 2 <= len(code):
            meta_len = int.from_bytes(code[end : end + 2], "big")
            start = end - meta_len
            if 11 <= meta_len <= end and start < hit and _is_valid_solc_cbor_metadata(code, start, end):
                if not ranges or start >= ranges[-1][1]:
                    ranges.append((start, end + 2))
                pos = end + 2
                continue
        pos = hit + 1
    return ranges


def _parse_solc_major_minor(solc_version: str) -> tuple[int, int] | None:
    parts = solc_version.split("+", 1)[0].split(".")
    if len(parts) < 2:
        return None
    try:
        return int(parts[0]), int(parts[1])
    except ValueError:
        return None


def resolve_expected_evm(profile_evm: str | None, solc_version: str) -> str | None:
    """Resolve effective expected evmVersion for the artifact's compiler version.

    solc < 0.8.0 caps evmVersion at 'istanbul' (cannot emit berlin/london/paris/cancun/prague).
    solc >= 0.8.0 must match the profile's target evmVersion from foundry.toml.
    """
    if not profile_evm:
        return None
    parsed = _parse_solc_major_minor(solc_version)
    if parsed is not None and parsed < (0, 8):
        if profile_evm in EVM_ORDER and EVM_ORDER.index(profile_evm) > EVM_ORDER.index("istanbul"):
            return "istanbul"
    return profile_evm


def _is_cross_remapping(remapping: str) -> bool:
    lhs = remapping.split("=", 1)[0]
    return lhs.startswith("cross") or ":cross" in lhs


def _has_invalid_and_codecopy_tail_ref(
    code: bytes,
    cbor_ranges: list[tuple[int, int]],
    last_start: int,
    last_end: int,
) -> bool:
    """Verify creation tail is backed by an INVALID terminator and a PUSH..CODECOPY data reference."""
    has_invalid = False
    has_codecopy_ref = False
    tail_end = len(code)
    pc = 0
    range_idx = 0
    # Track remaining instructions after a PUSH pointing into [last_end, tail_end).
    codecopy_countdown = 0

    while pc < last_start:
        while range_idx < len(cbor_ranges) and cbor_ranges[range_idx][1] <= pc:
            range_idx += 1
        if range_idx < len(cbor_ranges) and cbor_ranges[range_idx][0] <= pc < cbor_ranges[range_idx][1]:
            pc = cbor_ranges[range_idx][1]
            codecopy_countdown = 0
            continue

        op = code[pc]
        if op == 0xFE:
            has_invalid = True
        if codecopy_countdown > 0:
            if op == 0x39:  # CODECOPY
                has_codecopy_ref = True
                codecopy_countdown = 0
            else:
                codecopy_countdown -= 1

        if 0x60 <= op <= 0x7F:
            push_len = op - 0x5F
            if pc + 1 + push_len <= last_start:
                val = int.from_bytes(code[pc + 1 : pc + 1 + push_len], "big")
                if last_end <= val < tail_end:
                    codecopy_countdown = 4
            pc += 1 + push_len
        else:
            pc += 1

        if has_invalid and has_codecopy_ref:
            return True

    return False


def _strip_creation_tail(code: bytes) -> tuple[bytes, int]:
    """Strip printable-ASCII initcode data-section strings appended after creation CBOR metadata.

    Both solc 0.7.x and 0.8.x place initcode string literals (e.g. Initializable's
    'Contract instance has already been initialized') after the last CBOR metadata block
    and copy them via PUSH..CODECOPY. Require an INVALID (0xfe) terminator before the
    last CBOR block and an instruction-aligned PUSH..CODECOPY reference into the tail so
    arbitrary trailing printable opcodes (such as 0x46 0x5f) are never silently stripped.
    """
    cbor_ranges = find_solc_cbor_ranges(code)
    if not cbor_ranges:
        return code, 0
    last_start, last_end = cbor_ranges[-1]
    if last_end < len(code):
        tail = code[last_end:]
        if all(0x20 <= b <= 0x7E for b in tail) and _has_invalid_and_codecopy_tail_ref(
            code, cbor_ranges[:-1], last_start, last_end
        ):
            return code[:last_end], len(tail)
    return code, 0


def find_subsequence(haystack: bytes, needle: bytes, start: int = 0) -> list[int]:
    hits = []
    if not needle:
        return hits
    idx = start
    while True:
        pos = haystack.find(needle, idx)
        if pos == -1:
            break
        hits.append(pos)
        idx = pos + len(needle)
    return hits


def scan_bytecode(
    code: bytes,
    embedded_ranges: list[tuple[int, int]] | None = None,
    *,
    is_creation: bool = False,
    allow_embedded_cbor: bool = False,
) -> tuple[list[tuple[int, int, str]], int]:
    """Disassemble instruction boundaries and detect post-Constantinople opcodes.

    Skips PUSH1..PUSH32 immediate operands (0x60..0x7f), strictly validated solc CBOR
    metadata blocks, and any explicit embedded child-contract bytecode ranges.
    """
    stripped = 0
    body, meta_stripped = strip_cbor_metadata(code)
    stripped += meta_stripped

    if is_creation and meta_stripped == 0:
        trimmed, tail_stripped = _strip_creation_tail(body)
        if tail_stripped > 0:
            body, inner_meta_stripped = strip_cbor_metadata(trimmed)
            stripped += tail_stripped + inner_meta_stripped

    ranges = list(embedded_ranges or [])
    if allow_embedded_cbor or is_creation:
        ranges.extend(find_solc_cbor_ranges(body))
    ranges.sort()

    findings = []
    pc = 0
    n = len(body)
    range_idx = 0

    while pc < n:
        while range_idx < len(ranges) and ranges[range_idx][1] <= pc:
            range_idx += 1
        if range_idx < len(ranges) and ranges[range_idx][0] <= pc < ranges[range_idx][1]:
            pc = ranges[range_idx][1]
            continue

        op = body[pc]
        if op in POST_CONSTANTINOPLE_OPCODES:
            findings.append((pc, op, POST_CONSTANTINOPLE_OPCODES[op]))
        if 0x60 <= op <= 0x7F:
            push_len = op - 0x5F
            pc += 1 + push_len
        else:
            pc += 1

    return findings, stripped


def find_embedded_ranges(code: bytes, embedded_blobs: list[tuple[str, bytes]]) -> list[tuple[int, int, str]]:
    found = []
    for label, blob in embedded_blobs:
        if len(blob) < 32:
            continue
        for pos in find_subsequence(code, blob):
            found.append((pos, pos + len(blob), label))
    return found


def resolve_artifact(candidates: list[str], base_dir: str | None = None) -> str:
    for path in candidates:
        full = os.path.join(base_dir, path) if base_dir and not os.path.isabs(path) else path
        if os.path.exists(full):
            return full
    raise FileNotFoundError(f"None of {candidates} exist")


def build_profile(profile: str) -> None:
    env = os.environ.copy()
    env["FOUNDRY_PROFILE"] = profile
    # Clean out/ under REPO_ROOT so artifacts cannot leak across profiles.
    out_dir = os.path.join(REPO_ROOT, "out")
    if os.path.exists(out_dir):
        shutil.rmtree(out_dir)
    res = subprocess.run(
        ["forge", "build", "--force"],
        cwd=REPO_ROOT,
        env=env,
        capture_output=True,
        text=True,
    )
    if res.returncode != 0:
        sys.stderr.write(res.stdout)
        sys.stderr.write(res.stderr)
        res.check_returncode()


def audit_artifact(
    name: str,
    path: str,
    check_opcodes: bool,
    expected_evm: str | None = None,
    expected_remapping: str | None = None,
    embedded_blobs: list[tuple[str, bytes]] | None = None,
) -> tuple[bool, list[str]]:
    with open(path, "r", encoding="utf-8") as f:
        artifact = json.load(f)

    creation = hex_to_bytes(artifact["bytecode"]["object"])
    runtime = hex_to_bytes(artifact["deployedBytecode"]["object"])
    raw_meta = artifact.get("metadata", {})
    if isinstance(raw_meta, str):
        raw_meta = json.loads(raw_meta)
    settings = raw_meta.get("settings", {})
    evm_version = settings.get("evmVersion", "unknown")
    remappings = settings.get("remappings", [])
    solc_version = raw_meta.get("compiler", {}).get("version", "unknown")

    lines = []
    ok = True

    runtime_size = len(runtime)
    if runtime_size == 0:
        ok = False
        size_status = "EMPTY RUNTIME"
    elif runtime_size >= EIP170_LIMIT:
        ok = False
        size_status = "EXCEEDS EIP-170"
    else:
        size_status = "OK"

    effective_expected_evm = resolve_expected_evm(expected_evm, solc_version)
    if effective_expected_evm and evm_version != effective_expected_evm:
        ok = False
        evm_status = f"MISMATCH(expected={effective_expected_evm})"
    else:
        evm_status = "OK"

    cross_remaps = [r for r in remappings if _is_cross_remapping(r)]
    remap_info = ""
    if expected_remapping:
        if cross_remaps != [expected_remapping]:
            ok = False
            remap_status = f"MISMATCH(expected={expected_remapping},actual={cross_remaps})"
        else:
            remap_status = "OK"
        remap_info = f" cross={','.join(cross_remaps) or 'none'} ({remap_status})"

    lines.append(
        f"{name:<14} evm={evm_version:<14} ({evm_status}){remap_info} solc={solc_version:<22} creation={len(creation):>6}B  runtime={runtime_size:>6}B / {EIP170_LIMIT}B ({size_status})"
    )

    if check_opcodes:
        for kind, blob in (("creation", creation), ("runtime", runtime)):
            embedded = find_embedded_ranges(blob, embedded_blobs or [])
            embedded_ranges = [(s, e) for s, e, _ in embedded]
            findings, stripped = scan_bytecode(
                blob,
                embedded_ranges,
                is_creation=(kind == "creation"),
                allow_embedded_cbor=True,
            )
            embedded_note = ""
            if embedded:
                embedded_note = " embedded=" + ",".join(f"{lbl}@{s}..{e}" for s, e, lbl in embedded)
            if findings:
                ok = False
                detail = ", ".join(f"pc={pc}(0x{pc:x}):0x{op:02x}={label}" for pc, op, label in findings)
                lines.append(f"  FAIL {kind} (metadata_stripped={stripped}B{embedded_note}): {detail}")
            else:
                lines.append(
                    f"  PASS {kind} (metadata_stripped={stripped}B{embedded_note}): 0 post-Constantinople opcodes"
                )

    return ok, lines


def load_blob(path: str, key: str) -> bytes:
    with open(path, "r", encoding="utf-8") as f:
        return hex_to_bytes(json.load(f)[key]["object"])


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--profile", choices=["diode", "base", "oasis", "moonbeam", "all"], default=None)
    parser.add_argument("--artifact", help="Audit a single Foundry artifact JSON without building")
    parser.add_argument("--check-opcodes", action="store_true", help="Check opcodes even for non-diode artifacts")
    parser.add_argument("--no-build", action="store_true", help="Audit existing out/ artifacts without invoking forge build")
    args = parser.parse_args()

    if args.artifact:
        if args.profile == "all":
            parser.error("--profile all cannot be used with --artifact")
        expected_evm = EXPECTED_EVM.get(args.profile) if args.profile else None
        expected_remapping = f"cross/=lib/{args.profile}/" if args.profile else None
        ok, lines = audit_artifact(
            os.path.basename(args.artifact),
            args.artifact,
            check_opcodes=True,
            expected_evm=expected_evm,
            expected_remapping=expected_remapping,
        )
        print("\n".join(lines))
        return 0 if ok else 1

    profiles = ["diode", "base", "oasis"] if args.profile in (None, "all") else [args.profile]
    all_ok = True

    for profile in profiles:
        print(f"=== Profile: {profile} ===")
        if not args.no_build:
            build_profile(profile)

        chat_creation = load_blob(resolve_artifact(["out/ChatGroup.sol/ChatGroup.json"], REPO_ROOT), "bytecode")
        proxy_creation = load_blob(
            resolve_artifact(
                ["out/ManagedProxy.sol/ManagedProxy.json", "out/ManagedProxy.sol/ManagedProxy.0.7.6.json"],
                REPO_ROOT,
            ),
            "bytecode",
        )
        check_opcodes = profile == "diode" or args.check_opcodes
        expected_evm = EXPECTED_EVM.get(profile)
        expected_remapping = f"cross/=lib/{profile}/"

        for name, candidates in DEFAULT_ARTIFACTS:
            path = resolve_artifact(candidates, REPO_ROOT)
            embedded = []
            if name == "Drive":
                embedded = [
                    ("ChatGroup.creation", chat_creation),
                    ("ManagedProxy.creation", proxy_creation),
                ]
            ok, lines = audit_artifact(
                name,
                path,
                check_opcodes=check_opcodes,
                expected_evm=expected_evm,
                expected_remapping=expected_remapping,
                embedded_blobs=embedded,
            )
            print("\n".join(lines))
            all_ok = all_ok and ok
        print()

    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
