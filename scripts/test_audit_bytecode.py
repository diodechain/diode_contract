#!/usr/bin/env python3
"""Unit tests for scripts/audit_bytecode.py."""

import json
import os
import subprocess
import sys
import tempfile
import unittest

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
REPO_ROOT = os.path.dirname(SCRIPT_DIR)
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

import audit_bytecode as ab  # noqa: E402


def make_solc_cbor(ipfs_hash: bytes, solc_version: bytes = b"\x00\x07\x06") -> bytes:
    assert len(ipfs_hash) == 32
    assert len(solc_version) == 3
    payload = b"\xa2\x64ipfs\x58\x22\x12\x20" + ipfs_hash + b"\x64solc\x43" + solc_version
    return payload + len(payload).to_bytes(2, "big")


def write_artifact(
    tmp_dir: str,
    creation: bytes,
    runtime: bytes,
    *,
    evm_version: str = "constantinople",
    remappings: list[str] | None = None,
    solc_version: str = "0.7.6+commit.7338295f",
) -> str:
    if remappings is None:
        remappings = ["cross/=lib/diode/"]
    path = os.path.join(tmp_dir, "TestContract.json")
    artifact = {
        "bytecode": {"object": "0x" + creation.hex()},
        "deployedBytecode": {"object": "0x" + runtime.hex()},
        "metadata": {
            "compiler": {"version": solc_version},
            "settings": {
                "evmVersion": evm_version,
                "remappings": remappings,
            },
        },
    }
    with open(path, "w", encoding="utf-8") as f:
        json.dump(artifact, f)
    return path


class AuditBytecodeTests(unittest.TestCase):
    def test_non_metadata_cbor_like_byte_does_not_hide_chainid(self):
        code = bytes.fromhex("6000a1460002")
        stripped_body, stripped_len = ab.strip_cbor_metadata(code)
        self.assertEqual(stripped_body, code)
        self.assertEqual(stripped_len, 0)

        findings, total_stripped = ab.scan_bytecode(code)
        self.assertEqual(total_stripped, 0)
        self.assertEqual(findings, [(3, 0x46, "CHAINID (Istanbul)")])

    def test_forged_cbor_with_wrong_length_is_not_stripped(self):
        ipfs_hash = b"\x46" * 32
        payload = b"\xa2\x64ipfs\x58\x22\x12\x20" + ipfs_hash + b"\x64solc\x43\x00\x07\x06"
        bad_cbor = payload + (len(payload) + 1).to_bytes(2, "big")
        code = b"\x60\x00" + bad_cbor
        self.assertEqual(ab.strip_cbor_metadata(code), (code, 0))
        findings, _ = ab.scan_bytecode(code)
        self.assertTrue(any(op == 0x46 for _, op, _ in findings))

    def test_forged_cbor_missing_solc_key_is_not_stripped(self):
        payload = b"\xa1\x64ipfs\x58\x22\x12\x20" + (b"\x46" * 32)
        bad_cbor = payload + len(payload).to_bytes(2, "big")
        code = b"\x60\x00" + bad_cbor
        self.assertEqual(ab.strip_cbor_metadata(code), (code, 0))
        findings, _ = ab.scan_bytecode(code)
        self.assertTrue(any(op == 0x46 for _, op, _ in findings))

    def test_real_cbor_metadata_with_forbidden_bytes_passes_for_creation_and_runtime(self):
        dirty_hash = bytes([0x46, 0x47, 0x48, 0x5C, 0x5D, 0x5E, 0x5F]) + b"\xaa" * 25
        cbor = make_solc_cbor(dirty_hash)
        runtime = b"\x60\x00\x80\xfd\xfe" + cbor
        creation = b"\x60\x00\x80\xfd\xfe" + cbor + b"Contract instance has already been initialized"

        with tempfile.TemporaryDirectory() as tmp_dir:
            path = write_artifact(tmp_dir, creation, runtime)
            ok, lines = ab.audit_artifact(
                "Synthetic",
                path,
                check_opcodes=True,
                expected_evm="constantinople",
                expected_remapping="cross/=lib/diode/",
            )
        self.assertTrue(ok, "\n".join(lines))

    def test_nested_child_cbor_in_creation_passes_without_embedded_blobs(self):
        child_hash = bytes([0x5E, 0x5F, 0x46]) + b"\x11" * 29
        parent_hash = bytes([0x46, 0x5C]) + b"\x22" * 30
        child_creation = b"\x60\x00\x80\xfd\xfe" + make_solc_cbor(child_hash) + b"Contract instance has already been initialized"
        runtime = b"\x60\x00\x80\xfd\xfe" + make_solc_cbor(parent_hash)
        creation = b"\x60\x01\x50" + runtime + child_creation + b"Contract instance has already been initialized"

        with tempfile.TemporaryDirectory() as tmp_dir:
            path = write_artifact(tmp_dir, creation, runtime)
            ok, lines = ab.audit_artifact(
                "DriveLike",
                path,
                check_opcodes=True,
                expected_evm="constantinople",
                expected_remapping="cross/=lib/diode/",
            )
        self.assertTrue(ok, "\n".join(lines))

    def test_chainid_before_real_cbor_still_fails(self):
        cbor = make_solc_cbor(b"\x11" * 32)
        creation = b"\x46\x00\xfe" + cbor + b"Contract instance has already been initialized"
        runtime = b"\x60\x00\x80\xfd\xfe" + cbor
        with tempfile.TemporaryDirectory() as tmp_dir:
            path = write_artifact(tmp_dir, creation, runtime)
            ok, lines = ab.audit_artifact("BadCtor", path, check_opcodes=True)
        self.assertFalse(ok)
        self.assertTrue(any("0x46=CHAINID" in line for line in lines), "\n".join(lines))

    def test_non_ascii_opcode_after_creation_cbor_still_fails(self):
        cbor = make_solc_cbor(b"\x11" * 32)
        creation = b"\x60\x00\xfe" + cbor + b"\x00\x46"
        findings, _ = ab.scan_bytecode(creation, is_creation=True)
        self.assertTrue(any(op == 0x46 for _, op, _ in findings))

    def test_wrong_remapping_fails(self):
        cbor = make_solc_cbor(b"\x11" * 32)
        blob = b"\x60\x00\x80\xfd\xfe" + cbor
        with tempfile.TemporaryDirectory() as tmp_dir:
            path = write_artifact(
                tmp_dir,
                blob,
                blob,
                evm_version="istanbul",
                remappings=["cross/=lib/diode/"],
            )
            ok, lines = ab.audit_artifact(
                "DriveMember",
                path,
                check_opcodes=False,
                expected_evm="istanbul",
                expected_remapping="cross/=lib/oasis/",
            )
            res = subprocess.run(
                [sys.executable, os.path.join(SCRIPT_DIR, "audit_bytecode.py"), "--artifact", path, "--profile", "oasis"],
                capture_output=True,
                text=True,
            )
        self.assertFalse(ok)
        self.assertTrue(any("MISMATCH(expected=cross/=lib/oasis/" in line for line in lines), "\n".join(lines))
        self.assertNotEqual(res.returncode, 0)

    def test_competing_and_context_scoped_cross_remappings_fail(self):
        cbor = make_solc_cbor(b"\x11" * 32)
        blob = b"\x60\x00\x80\xfd\xfe" + cbor
        bad_cases = [
            ["cross/=lib/oasis/", "cross/=lib/oasis/"],
            ["cross/ChainId.sol=lib/diode/ChainId.sol", "cross/=lib/oasis/"],
            ["contracts/:cross/=lib/diode/", "cross/=lib/oasis/"],
            ["contracts/:cross/=lib/oasis/"],
        ]
        for rems in bad_cases:
            with self.subTest(remappings=rems):
                with tempfile.TemporaryDirectory() as tmp_dir:
                    path = write_artifact(tmp_dir, blob, blob, evm_version="istanbul", remappings=rems)
                    ok, lines = ab.audit_artifact(
                        "CrossBad",
                        path,
                        check_opcodes=False,
                        expected_evm="paris",
                        expected_remapping="cross/=lib/oasis/",
                    )
                self.assertFalse(ok, "\n".join(lines))
                self.assertTrue(any("MISMATCH(expected=cross/=lib/oasis/" in line for line in lines), "\n".join(lines))

        with tempfile.TemporaryDirectory() as tmp_dir:
            path = write_artifact(
                tmp_dir,
                blob,
                blob,
                evm_version="istanbul",
                remappings=["other/=lib/cross/", "cross/=lib/oasis/"],
            )
            ok, lines = ab.audit_artifact(
                "CrossGood",
                path,
                check_opcodes=False,
                expected_evm="paris",
                expected_remapping="cross/=lib/oasis/",
            )
        self.assertTrue(ok, "\n".join(lines))

    def test_evm_version_resolved_from_solc_version(self):
        cbor_076 = make_solc_cbor(b"\x11" * 32, b"\x00\x07\x06")
        cbor_0835 = make_solc_cbor(b"\x11" * 32, b"\x00\x08\x23")
        blob_076 = b"\x60\x00\x80\xfd\xfe" + cbor_076
        blob_0835 = b"\x60\x00\x80\xfd\xfe" + cbor_0835
        cases = [
            ("oasis", "0.8.35+commit.47b9dedd", "paris", blob_0835, True),
            ("oasis", "0.8.35+commit.47b9dedd", "istanbul", blob_0835, False),
            ("oasis", "0.7.6+commit.7338295f", "istanbul", blob_076, True),
            ("oasis", "0.7.6+commit.7338295f", "paris", blob_076, False),
            ("base", "0.8.35+commit.47b9dedd", "prague", blob_0835, True),
            ("base", "0.7.6+commit.7338295f", "istanbul", blob_076, True),
            ("moonbeam", "0.8.35+commit.47b9dedd", "cancun", blob_0835, True),
            ("diode", "0.8.35+commit.47b9dedd", "constantinople", blob_0835, True),
            ("diode", "0.7.6+commit.7338295f", "constantinople", blob_076, True),
        ]
        for profile, solc_ver, evm_ver, blob, expected_ok in cases:
            with self.subTest(profile=profile, solc=solc_ver, evm=evm_ver):
                with tempfile.TemporaryDirectory() as tmp_dir:
                    path = write_artifact(
                        tmp_dir,
                        blob,
                        blob,
                        evm_version=evm_ver,
                        remappings=[f"cross/=lib/{profile}/"],
                        solc_version=solc_ver,
                    )
                    res = subprocess.run(
                        [sys.executable, os.path.join(SCRIPT_DIR, "audit_bytecode.py"), "--artifact", path, "--profile", profile],
                        capture_output=True,
                        text=True,
                    )
                if expected_ok:
                    self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
                else:
                    self.assertNotEqual(res.returncode, 0, res.stdout + res.stderr)

    def test_creation_tail_requires_invalid_and_codecopy_reference(self):
        cbor = make_solc_cbor(b"\x11" * 32)
        evil_tail = b"\x46\x5f"  # printable ASCII "F_" encoding CHAINID PUSH0

        # No INVALID terminator and no CODECOPY reference.
        no_boundary = b"\x60\x00" + cbor + evil_tail
        self.assertEqual(ab._strip_creation_tail(no_boundary), (no_boundary, 0))
        findings, _ = ab.scan_bytecode(no_boundary, is_creation=True)
        self.assertEqual({op for _, op, _ in findings}, {0x46, 0x5F})

        # INVALID terminator present, but no PUSH..CODECOPY reference to tail.
        no_codecopy = b"\x60\x00\xfe" + cbor + evil_tail
        self.assertEqual(ab._strip_creation_tail(no_codecopy), (no_codecopy, 0))
        findings, _ = ab.scan_bytecode(no_codecopy, is_creation=True)
        self.assertEqual({op for _, op, _ in findings}, {0x46, 0x5F})

        # Real solc-style PUSH2 <tail_off> PUSH1 <len> SWAP2 CODECOPY + INVALID + CBOR + ASCII tail.
        tail = b"FailedInit_"  # contains 0x46 ('F') and 0x5f ('_')
        prefix_len = 8  # 61 <hi> <lo> 60 <len> 91 39 fe
        tail_off = prefix_len + len(cbor)
        with_ref = (
            b"\x61"
            + tail_off.to_bytes(2, "big")
            + b"\x60"
            + bytes([len(tail)])
            + b"\x91\x39\xfe"
            + cbor
            + tail
        )
        self.assertEqual(ab._strip_creation_tail(with_ref), (with_ref[:-len(tail)], len(tail)))
        findings, stripped = ab.scan_bytecode(with_ref, is_creation=True)
        self.assertEqual(findings, [])
        self.assertEqual(stripped, len(tail) + len(cbor))

        # PUSH..CODECOPY reference present, but missing INVALID terminator before CBOR.
        no_invalid = (
            b"\x61"
            + tail_off.to_bytes(2, "big")
            + b"\x60"
            + bytes([len(tail)])
            + b"\x91\x39\x00"
            + cbor
            + tail
        )
        self.assertEqual(ab._strip_creation_tail(no_invalid), (no_invalid, 0))
        findings, _ = ab.scan_bytecode(no_invalid, is_creation=True)
        self.assertTrue(any(op in (0x46, 0x5F) for _, op, _ in findings))

    def test_zero_runtime_size_fails(self):
        with tempfile.TemporaryDirectory() as tmp_dir:
            path = write_artifact(tmp_dir, b"\x60\x00", b"")
            ok, lines = ab.audit_artifact("Empty", path, check_opcodes=True)
        self.assertFalse(ok)
        self.assertTrue(any("EMPTY RUNTIME" in line for line in lines), "\n".join(lines))

    def test_oversized_runtime_fails(self):
        with tempfile.TemporaryDirectory() as tmp_dir:
            path = write_artifact(tmp_dir, b"\x60\x00", b"\x00" * ab.EIP170_LIMIT)
            ok, lines = ab.audit_artifact("Huge", path, check_opcodes=False)
        self.assertFalse(ok)
        self.assertTrue(any("EXCEEDS EIP-170" in line for line in lines), "\n".join(lines))

    def test_repo_root_is_parent_of_scripts(self):
        self.assertEqual(ab.REPO_ROOT, REPO_ROOT)

    def test_drive_artifact_passes_if_built_for_diode(self):
        drive_path = os.path.join(REPO_ROOT, "out", "Drive.sol", "Drive.json")
        if not os.path.exists(drive_path):
            self.skipTest("out/Drive.sol/Drive.json not built")
        with open(drive_path, "r", encoding="utf-8") as f:
            meta = json.load(f).get("metadata", {})
        if isinstance(meta, str):
            meta = json.loads(meta)
        if meta.get("settings", {}).get("evmVersion") != "constantinople":
            self.skipTest("out/Drive.sol/Drive.json was not built with diode profile")
        res = subprocess.run(
            [sys.executable, os.path.join(SCRIPT_DIR, "audit_bytecode.py"), "--artifact", drive_path, "--profile", "diode"],
            capture_output=True,
            text=True,
        )
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)


if __name__ == "__main__":
    unittest.main()
