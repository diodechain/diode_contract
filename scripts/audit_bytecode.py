#!/usr/bin/env python3
"""Audit compiled Foundry artifacts for post-Constantinople opcodes and EIP-170 size limits.

Usage:
  python3 scripts/audit_bytecode.py --profile diode [--contracts Drive,DriveMember,...]
  python3 scripts/audit_bytecode.py --artifact path/to/Contract.json --expect-clean
"""

import argparse
import json
import os
import subprocess
import sys

EIP170_LIMIT = 24_576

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


def strip_cbor_metadata(code: bytes) -> tuple[bytes, int]:
    """Strip Solidity's trailing CBOR metadata section if present.

    Solidity appends `<cbor-bytes><2-byte big-endian length>`.
    We validate that the section starts with a CBOR map tag (0xa1..0xbf)
    so we never accidentally truncate hand-crafted/metadata-less bytecode.
    """
    if len(code) < 4:
        return code, 0
    meta_len = int.from_bytes(code[-2:], "big")
    if 0 < meta_len <= len(code) - 2:
        start = len(code) - 2 - meta_len
        first = code[start]
        if 0xA1 <= first <= 0xBF:
            return code[:start], meta_len + 2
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


def scan_bytecode(code: bytes, embedded_ranges: list[tuple[int, int]] | None = None) -> tuple[list[tuple[int, int, str]], int]:
    """Disassemble instruction boundaries and detect post-Constantinople opcodes.

    Skips PUSH1..PUSH32 immediate operands (0x60..0x7f) and any explicit embedded
    child-contract bytecode ranges (which are audited separately).
    """
    ranges = sorted(embedded_ranges or [])
    body, stripped = strip_cbor_metadata(code)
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


def resolve_artifact(candidates: list[str]) -> str:
    for path in candidates:
        if os.path.exists(path):
            return path
    raise FileNotFoundError(f"None of {candidates} exist")


def build_profile(profile: str) -> None:
    env = os.environ.copy()
    env["FOUNDRY_PROFILE"] = profile
    # Clean out/ so artifacts cannot leak across profiles.
    subprocess.run(["rm", "-rf", "out"], check=True)
    res = subprocess.run(
        ["forge", "build", "--force"],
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
    embedded_blobs: list[tuple[str, bytes]] | None = None,
) -> tuple[bool, list[str]]:
    with open(path, "r", encoding="utf-8") as f:
        artifact = json.load(f)

    creation = hex_to_bytes(artifact["bytecode"]["object"])
    runtime = hex_to_bytes(artifact["deployedBytecode"]["object"])
    raw_meta = artifact.get("metadata", {})
    if isinstance(raw_meta, str):
        raw_meta = json.loads(raw_meta)
    evm_version = raw_meta.get("settings", {}).get("evmVersion", "unknown")
    solc_version = raw_meta.get("compiler", {}).get("version", "unknown")

    lines = []
    ok = True

    runtime_size = len(runtime)
    size_status = "OK" if runtime_size < EIP170_LIMIT else "EXCEEDS EIP-170"
    if runtime_size >= EIP170_LIMIT:
        ok = False

    if expected_evm and evm_version != expected_evm:
        ok = False
        evm_status = f"MISMATCH(expected={expected_evm})"
    else:
        evm_status = "OK"

    lines.append(
        f"{name:<14} evm={evm_version:<14} ({evm_status}) solc={solc_version:<22} creation={len(creation):>6}B  runtime={runtime_size:>6}B / {EIP170_LIMIT}B ({size_status})"
    )

    if check_opcodes:
        for kind, blob in (("creation", creation), ("runtime", runtime)):
            embedded = find_embedded_ranges(blob, embedded_blobs or [])
            embedded_ranges = [(s, e) for s, e, _ in embedded]
            findings, stripped = scan_bytecode(blob, embedded_ranges)
            embedded_note = ""
            if embedded:
                embedded_note = " embedded=" + ",".join(
                    f"{lbl}@{s}..{e}" for s, e, lbl in embedded
                )
            if findings:
                ok = False
                detail = ", ".join(f"pc={pc}(0x{pc:x}):0x{op:02x}={label}" for pc, op, label in findings)
                lines.append(f"  FAIL {kind} (metadata_stripped={stripped}B{embedded_note}): {detail}")
            else:
                lines.append(f"  PASS {kind} (metadata_stripped={stripped}B{embedded_note}): 0 post-Constantinople opcodes")

    return ok, lines


def load_blob(path: str, key: str) -> bytes:
    with open(path, "r", encoding="utf-8") as f:
        return hex_to_bytes(json.load(f)[key]["object"])


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--profile", choices=["diode", "base", "oasis", "all"], default=None)
    parser.add_argument("--artifact", help="Audit a single Foundry artifact JSON without building")
    parser.add_argument("--check-opcodes", action="store_true", help="Check opcodes even for non-diode artifacts")
    parser.add_argument("--no-build", action="store_true", help="Audit existing out/ artifacts without invoking forge build")
    args = parser.parse_args()

    if args.artifact:
        ok, lines = audit_artifact(os.path.basename(args.artifact), args.artifact, check_opcodes=True)
        print("\n".join(lines))
        return 0 if ok else 1

    profiles = ["diode", "base", "oasis"] if args.profile in (None, "all") else [args.profile]
    all_ok = True

    for profile in profiles:
        print(f"=== Profile: {profile} ===")
        if not args.no_build:
            build_profile(profile)

        chat_creation = load_blob(resolve_artifact(["out/ChatGroup.sol/ChatGroup.json"]), "bytecode")
        proxy_creation = load_blob(
            resolve_artifact(["out/ManagedProxy.sol/ManagedProxy.json", "out/ManagedProxy.sol/ManagedProxy.0.7.6.json"]),
            "bytecode",
        )
        check_opcodes = profile == "diode" or args.check_opcodes
        expected_evm = {"diode": "constantinople", "base": "istanbul", "oasis": "istanbul"}.get(profile)

        for name, candidates in DEFAULT_ARTIFACTS:
            path = resolve_artifact(candidates)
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
                embedded_blobs=embedded,
            )
            print("\n".join(lines))
            all_ok = all_ok and ok
        print()

    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
