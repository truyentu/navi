"""TDD regression tests for core-rust/scripts/package_sdk.py & sdk_manifest.py (M-4)."""

from __future__ import annotations

import hashlib
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import package_sdk  # noqa: E402


def _sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


class PackageSdkRegressionTests(unittest.TestCase):
    def _make_fake_repo(self, root: Path) -> tuple[Path, dict[str, str]]:
        files = {
            "contracts/uniffi/navi_core.udl": b"namespace navi_core {};\n",
            "core-rust/dist/host/navi_core.dll": b"MZ_FAKE_HOST_LIB",
            "core-rust/dist/bindings/swift/navi_core.swift": b"public class NaviCoreSession {}\n",
            "core-rust/dist/bindings/swift/navi_coreFFI.h": b"void uniffi_navi_core_fn(void);\n",
            "core-rust/dist/bindings/swift/navi_coreFFI.modulemap": b"module navi_coreFFI {}\n",
            "core-rust/dist/bindings/kotlin/uniffi/navi_core/navi_core.kt": b"package uniffi.navi_core\n",
        }
        digests: dict[str, str] = {}
        for rel, content in files.items():
            p = root / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_bytes(content)
            digests[rel] = _sha(content)
        return root, digests

    def _write_manifest(
        self,
        root: Path,
        digests: dict[str, str],
        *,
        include_udl_header: bool = True,
        udl_header_sha: str | None = None,
        ios_status: str = "PENDING_CI_MACOS15 (missing: macOS/darwin)",
        android_status: str = "PENDING_ANDROID_NDK (missing: cargo-ndk)",
        drop_paths: set[str] | None = None,
        override_paths: dict[str, str] | None = None,
    ) -> Path:
        udl_sha = udl_header_sha or digests["contracts/uniffi/navi_core.udl"]
        lines = [
            "# navi2 Shared Rust Core SDK (M08) — Honest SHA-256 Checksum Manifest",
            "# host_triple=x86_64-pc-windows-gnu profile=release uniffi=0.33.0",
        ]
        if include_udl_header:
            lines.append(f"# udl_contract=contracts/uniffi/navi_core.udl sha256={udl_sha}")
        lines.extend([
            "# target.host=BUILT",
            "# target.bindings_swift=BUILT",
            "# target.bindings_kotlin=BUILT",
            f"# target.ios_xcframework={ios_status}",
            f"# target.android_aar={android_status}",
        ])
        for rel, digest in sorted(digests.items()):
            if drop_paths and rel in drop_paths:
                continue
            shown = (override_paths or {}).get(rel, rel)
            lines.append(f"{digest}  {shown}")
        sha_file = root / "core-rust" / "CORE_SDK_SHA256.txt"
        sha_file.parent.mkdir(parents=True, exist_ok=True)
        sha_file.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
        return sha_file

    def test_verify_rejects_missing_udl_header_and_mismatch(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root, digests = self._make_fake_repo(Path(td))
            valid = self._write_manifest(root, digests)
            self.assertEqual(package_sdk._verify_sha_manifest(root, valid), 0)

            missing_hdr = self._write_manifest(root, digests, include_udl_header=False)
            self.assertNotEqual(package_sdk._verify_sha_manifest(root, missing_hdr), 0)

            bad_hdr = self._write_manifest(root, digests, udl_header_sha="0" * 64)
            self.assertNotEqual(package_sdk._verify_sha_manifest(root, bad_hdr), 0)

    def test_verify_requires_ffi_header_and_modulemap(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root, digests = self._make_fake_repo(Path(td))
            no_h = self._write_manifest(root, digests, drop_paths={"core-rust/dist/bindings/swift/navi_coreFFI.h"})
            self.assertNotEqual(package_sdk._verify_sha_manifest(root, no_h), 0)

            no_mm = self._write_manifest(root, digests, drop_paths={"core-rust/dist/bindings/swift/navi_coreFFI.modulemap"})
            self.assertNotEqual(package_sdk._verify_sha_manifest(root, no_mm), 0)

    def test_verify_crosschecks_built_ios_and_android_artifacts(self) -> None:
        import io
        import zipfile

        def _zip_bytes(items: dict[str, bytes]) -> bytes:
            buf = io.BytesIO()
            with zipfile.ZipFile(buf, "w", compression=zipfile.ZIP_DEFLATED) as zf:
                for k, v in items.items():
                    zf.writestr(k, v)
            return buf.getvalue()

        with tempfile.TemporaryDirectory() as td:
            root, digests = self._make_fake_repo(Path(td))
            ios_missing = self._write_manifest(root, digests, ios_status="BUILT")
            self.assertNotEqual(package_sdk._verify_sha_manifest(root, ios_missing), 0)

            android_missing = self._write_manifest(root, digests, android_status="BUILT")
            self.assertNotEqual(package_sdk._verify_sha_manifest(root, android_missing), 0)

            # Hollow AAR (src/*.kt without classes.jar) labeled BUILT MUST fail verify!
            hollow_aar = _zip_bytes({
                "AndroidManifest.xml": b"<manifest/>",
                "src/uniffi/navi_core/navi_core.kt": b"package uniffi.navi_core\n",
                "jni/arm64-v8a/libnavi_core.so": b"ELF64",
                "jni/armeabi-v7a/libnavi_core.so": b"ELF32",
            })
            aar_p = root / "core-rust/dist/android/navi-core.aar"
            aar_p.parent.mkdir(parents=True, exist_ok=True)
            aar_p.write_bytes(hollow_aar)
            d_hollow = dict(digests, **{"core-rust/dist/android/navi-core.aar": _sha(hollow_aar)})
            self.assertNotEqual(
                package_sdk._verify_sha_manifest(root, self._write_manifest(root, d_hollow, android_status="BUILT")), 0
            )

            # Real structured .xcframework.zip + .aar with classes.jar satisfies BUILT cross-check.
            classes_jar = _zip_bytes({"uniffi/navi_core/NaviCoreKt.class": b"\xca\xfe\xba\xbe"})
            valid_aar = _zip_bytes({
                "AndroidManifest.xml": b"<manifest/>",
                "classes.jar": classes_jar,
                "jni/arm64-v8a/libnavi_core.so": b"ELF64",
                "jni/armeabi-v7a/libnavi_core.so": b"ELF32",
            })
            valid_xcfw = _zip_bytes({
                "NaviCore.xcframework/Info.plist": b"<plist/>",
                "NaviCore.xcframework/ios-arm64/libnavi_core.a": b"!<arch>\nDEV",
                "NaviCore.xcframework/ios-arm64-simulator/libnavi_core.a": b"!<arch>\nSIM",
            })
            for rel, payload in (
                ("core-rust/dist/ios/NaviCore.xcframework.zip", valid_xcfw),
                ("core-rust/dist/android/navi-core.aar", valid_aar),
            ):
                p = root / rel
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_bytes(payload)
                digests[rel] = _sha(payload)
            both_ok = self._write_manifest(root, digests, ios_status="BUILT", android_status="BUILT")
            self.assertEqual(package_sdk._verify_sha_manifest(root, both_ok), 0)

            # Reverse mismatch: sealed .aar/.xcframework.zip while header claims PENDING MUST fail!
            rev_bad = self._write_manifest(root, digests, ios_status="PENDING_CI_MACOS15", android_status="BUILT")
            self.assertNotEqual(package_sdk._verify_sha_manifest(root, rev_bad), 0)

            # Duplicate target.* header MUST fail!
            dup_txt = both_ok.read_text(encoding="utf-8").replace(
                "# target.android_aar=BUILT",
                "# target.android_aar=BUILT\n# target.android_aar=PENDING_ANDROID_NDK",
            )
            both_ok.write_text(dup_txt, encoding="utf-8", newline="\n")
            self.assertNotEqual(package_sdk._verify_sha_manifest(root, both_ok), 0)

    def test_verify_rejects_backslash_and_non_canonical_paths(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root, digests = self._make_fake_repo(Path(td))
            bs = self._write_manifest(
                root, digests,
                override_paths={"core-rust/dist/host/navi_core.dll": r"core-rust\dist\host\navi_core.dll"},
            )
            self.assertNotEqual(package_sdk._verify_sha_manifest(root, bs), 0)

            dot = self._write_manifest(
                root, digests,
                override_paths={"core-rust/dist/host/navi_core.dll": "core-rust/./dist/host/navi_core.dll"},
            )
            self.assertNotEqual(package_sdk._verify_sha_manifest(root, dot), 0)

    def test_android_missing_requires_kotlinc_jdk_and_jna(self) -> None:
        all_targets = {"aarch64-linux-android", "armv7-linux-androideabi"}
        with tempfile.TemporaryDirectory() as td:
            env = {"ANDROID_NDK_HOME": td}
            with mock.patch.dict(os.environ, env, clear=True):
                with mock.patch("shutil.which", side_effect=lambda name: "/bin/cargo-ndk" if name == "cargo-ndk" else None):
                    missing = package_sdk._android_missing(all_targets)
            joined = " ".join(missing)
            self.assertIn("kotlinc", joined)
            self.assertIn("JNA_JAR", joined)

    def test_cargo_target_dir_override_and_deterministic_zip(self) -> None:
        import sdk_manifest

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            custom = root / "custom-target"
            with mock.patch.dict(os.environ, {"CARGO_TARGET_DIR": str(custom)}, clear=False):
                self.assertEqual(sdk_manifest.cargo_target_dir(root), custom.resolve())

            src = root / "sample.bin"
            src.write_bytes(b"deterministic-payload")
            z1, z2 = root / "a.zip", root / "b.zip"
            os.utime(src, (1_700_000_000, 1_700_000_000))
            sdk_manifest.pack_deterministic_zip(z1, [(src, "dir/sample.bin")], [("meta.txt", b"hello\n")])
            os.utime(src, (1_750_000_000, 1_750_000_000))
            sdk_manifest.pack_deterministic_zip(z2, [(src, "dir/sample.bin")], [("meta.txt", b"hello\n")])
            self.assertEqual(_sha(z1.read_bytes()), _sha(z2.read_bytes()))

    def test_build_android_aar_cleans_jni_checks_abis_and_packs_classes_jar(self) -> None:
        import zipfile

        all_targets = {"aarch64-linux-android", "armv7-linux-androideabi"}
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            out_dir = root / "core-rust" / "dist"
            kt = out_dir / "bindings" / "kotlin" / "uniffi" / "navi_core" / "navi_core.kt"
            kt.parent.mkdir(parents=True, exist_ok=True)
            kt.write_text("package uniffi.navi_core\n", encoding="utf-8")
            jna = root / "jna.jar"
            jna.write_bytes(b"PK\x03\x04FAKE_JNA")
            stale = out_dir / "android" / "jni" / "x86" / "libstale.so"
            stale.parent.mkdir(parents=True, exist_ok=True)
            stale.write_bytes(b"STALE")

            def fake_run(cmd: list[str], cwd: Path, check: bool = True) -> object:
                if cmd[:2] == ["cargo", "ndk"]:
                    jni_out = Path(cmd[3])
                    for abi in ("arm64-v8a", "armeabi-v7a"):
                        p = jni_out / abi / "libnavi_core.so"
                        p.parent.mkdir(parents=True, exist_ok=True)
                        p.write_bytes(f"ELF_{abi}".encode())
                elif cmd[0] == "kotlinc":
                    jar_out = Path(cmd[-1])
                    with zipfile.ZipFile(jar_out, "w") as zf:
                        zf.writestr("uniffi/navi_core/NaviCoreKt.class", b"\xca\xfe\xba\xbe")
                return mock.Mock(returncode=0, stdout="", stderr="")

            env = {"ANDROID_NDK_HOME": str(root), "JNA_JAR": str(jna)}
            with mock.patch.dict(os.environ, env, clear=False), \
                 mock.patch("shutil.which", return_value="/bin/tool"), \
                 mock.patch.object(package_sdk, "_run", side_effect=fake_run):
                status, files = package_sdk._build_android_aar(root, out_dir, "release", 4, all_targets)
                self.assertEqual(status, "BUILT")
                self.assertEqual(len(files), 1)
                with zipfile.ZipFile(files[0], "r") as zf:
                    names = sorted(zf.namelist())
                self.assertEqual(
                    names,
                    ["AndroidManifest.xml", "classes.jar", "jni/arm64-v8a/libnavi_core.so", "jni/armeabi-v7a/libnavi_core.so"],
                )
                h1 = _sha(files[0].read_bytes())
                _, files2 = package_sdk._build_android_aar(root, out_dir, "release", 4, all_targets)
                self.assertEqual(h1, _sha(files2[0].read_bytes()))
                self.assertFalse((out_dir / "android" / "classes.jar").exists())

            # Empty classes.jar (0 .class entries) MUST fail closed.
            def fake_run_empty_jar(cmd: list[str], cwd: Path, check: bool = True) -> object:
                if cmd[:2] == ["cargo", "ndk"]:
                    for abi in ("arm64-v8a", "armeabi-v7a"):
                        p = Path(cmd[3]) / abi / "libnavi_core.so"
                        p.parent.mkdir(parents=True, exist_ok=True)
                        p.write_bytes(b"ELF")
                elif cmd[0] == "kotlinc":
                    with zipfile.ZipFile(Path(cmd[-1]), "w") as zf:
                        zf.writestr("META-INF/MANIFEST.MF", b"Manifest-Version: 1.0\n")
                return mock.Mock(returncode=0, stdout="", stderr="")

            with mock.patch.dict(os.environ, env, clear=False), \
                 mock.patch("shutil.which", return_value="/bin/tool"), \
                 mock.patch.object(package_sdk, "_run", side_effect=fake_run_empty_jar):
                with self.assertRaises(RuntimeError):
                    package_sdk._build_android_aar(root, out_dir, "release", 4, all_targets)

            # Missing one ABI .so MUST fail closed.
            def fake_run_missing_abi(cmd: list[str], cwd: Path, check: bool = True) -> object:
                if cmd[:2] == ["cargo", "ndk"]:
                    p = Path(cmd[3]) / "arm64-v8a" / "libnavi_core.so"
                    p.parent.mkdir(parents=True, exist_ok=True)
                    p.write_bytes(b"ELF_ONLY_ONE")
                return mock.Mock(returncode=0, stdout="", stderr="")

            with mock.patch.dict(os.environ, env, clear=False), \
                 mock.patch("shutil.which", return_value="/bin/tool"), \
                 mock.patch.object(package_sdk, "_run", side_effect=fake_run_missing_abi):
                with self.assertRaises(RuntimeError):
                    package_sdk._build_android_aar(root, out_dir, "release", 4, all_targets)


if __name__ == "__main__":
    unittest.main()
