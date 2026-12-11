#!/usr/bin/env python3
"""Verify APK integrity: CRCs, ELF64 AArch64 libs, DEX activity, uncompressed piano assets, permissions, 16 KiB align, and signature."""
from __future__ import annotations

import hashlib
import os
import pathlib
import struct
import subprocess
import sys
import zipfile


def main() -> None:
    apk_path = pathlib.Path(sys.argv[1]).resolve()
    sdk_root = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or r"C:\Android\Sdk"
    bt = pathlib.Path(sdk_root) / "build-tools/36.0.0"
    aapt2_bin = str(bt / ("aapt2.exe" if os.name == "nt" else "aapt2"))
    zipalign_bin = str(bt / ("zipalign.exe" if os.name == "nt" else "zipalign"))
    apksigner_bin = str(bt / ("apksigner.bat" if os.name == "nt" else "apksigner"))

    with zipfile.ZipFile(apk_path) as z:
        assert z.testzip() is None, "Corrupt ZIP CRC in APK"
        names = z.namelist()
        libs = [n for n in names if n.startswith("lib/") and n.endswith(".so")]
        assert "lib/arm64-v8a/libflutter.so" in libs, "libflutter.so missing"
        assert {n.split("/")[1] for n in libs} == {"arm64-v8a"}, f"Unexpected ABIs: {libs}"
        for n in libs:
            with z.open(n) as f:
                h = f.read(64)
            assert h[:6] == b"\x7fELF\x02\x01" and struct.unpack_from("<H", h, 18)[0] == 183, (
                f"Not ELF64 AArch64: {n}"
            )
        assert any(
            b"Ldev/melodysketch/md3/MainActivity;" in z.read(n)
            for n in names
            if n.startswith("classes") and n.endswith(".dex")
        ), "MainActivity missing from DEX"

        # Verify all 30 piano WAVs + tuning.json + NOTICE.txt are packaged UNCOMPRESSED (ZIP_STORED)
        for midi in range(21, 109, 3):
            asset = f"assets/piano/{midi}.wav"
            info = z.getinfo(asset)
            assert info.compress_type == zipfile.ZIP_STORED, (
                f"{asset} must be stored uncompressed (ZIP_STORED), got {info.compress_type}"
            )
        assert "assets/piano/tuning.json" in names
        assert "assets/piano/NOTICE.txt" in names
        assert "assets/flutter_assets/THIRD_PARTY_NOTICES.md" in names

    badging = subprocess.check_output([aapt2_bin, "dump", "badging", str(apk_path)], text=True, encoding="utf-8")
    for expected in (
        "package: name='dev.melodysketch.md3'",
        "launchable-activity: name='dev.melodysketch.md3.MainActivity'",
        "native-code: 'arm64-v8a'",
    ):
        assert expected in badging, f"Missing in badging: {expected}"

    manifest_src = pathlib.Path(__file__).resolve().parent.parent / "android/app/src/main/AndroidManifest.xml"
    manifest_text = manifest_src.read_text(encoding="utf-8")
    assert "<uses-permission" not in manifest_text, "Source AndroidManifest.xml must request zero permissions"

    for forbidden_perm in (
        "RECORD_AUDIO",
        "CAMERA",
        "READ_EXTERNAL_STORAGE",
        "WRITE_EXTERNAL_STORAGE",
        "MANAGE_EXTERNAL_STORAGE",
        "READ_MEDIA_AUDIO",
        "ACCESS_FINE_LOCATION",
        "ACCESS_COARSE_LOCATION",
    ):
        assert forbidden_perm not in badging, f"Unexpected permission in badging: {forbidden_perm}"

    for line in badging.splitlines():
        if line.startswith(
            ("package:", "sdkVersion:", "targetSdkVersion:", "launchable-activity:", "native-code:")
        ):
            print(line)

    subprocess.run([zipalign_bin, "-c", "-P", "16", "4", str(apk_path)], check=True)
    subprocess.run([apksigner_bin, "verify", "--verbose", str(apk_path)], check=True)

    with apk_path.open("rb") as f:
        digest = hashlib.file_digest(f, "sha256").hexdigest()
    print(f"{apk_path.stat().st_size} bytes   SHA-256: {digest}")


if __name__ == "__main__":
    main()
