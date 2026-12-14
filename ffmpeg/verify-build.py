#!/usr/bin/env python3
"""Verify an FFmpeg build for KinoCore for Unity (PLAN.md section 3.1, task M2.1).

    python3 ffmpeg/verify-build.py ffmpeg/out/<platform>

Checks, from BUILDINFO.txt (written by build-common.sh) and the shared libraries:
  1. licence line is "LGPL version 2.1 or later";
  2. no forbidden flag in the configure line, nor in any library's embedded strings
     (--enable-gpl, --enable-nonfree, --enable-version3, gmp, libx264/x265/fdk-aac, openssl);
  3. every required decoder and demuxer is enabled, and no held-back decoder (HEVC: patent
     position undecided) is; d3d12va is not configured (removed in Z6e);
  4. the library set is avcodec, avformat, avutil, swscale, swresample (+ avfilter), with no
     avdevice/postproc;
  5. the build machine's home directory does not appear in the libraries (WARN only; with
     build-common.sh's placeholder prefix it should not, see the comment there).
Exit status 0 when 1-4 pass. Standard library only.
"""
import os
import re
import sys
from pathlib import Path

REQUIRED_DECODERS = {"hap", "notchlc", "prores", "h264", "aac", "mp3float", "alac",
                     "pcm_s16le", "pcm_s24le", "pcm_s32le", "pcm_f32le"}
REQUIRED_DEMUXERS = {"mov", "avi", "matroska", "mp3", "wav"}
# Not shipped until the owner decides on its patent position (PLAN.md D5).
HELD_BACK_DECODERS = {"hevc"}
# Video decode is D3D11 only (Z6e): nothing in kinocore opens d3d12va any more.
REMOVED_FLAGS = [b"--enable-d3d12va", b"d3d12va,", b"_d3d12va"]
FORBIDDEN = [b"--enable-gpl", b"--enable-nonfree", b"--enable-version3", b"--enable-gmp",
             b"--enable-libx264", b"--enable-libx265", b"--enable-libfdk-aac",
             b"--enable-libfdk_aac", b"--enable-openssl"]
REQUIRED_LIBS = {"avcodec", "avformat", "avutil", "swscale", "swresample"}
OPTIONAL_LIBS = {"avfilter"}
BANNED_LIBS = {"avdevice", "postproc"}

LIB_PATTERNS = [
    re.compile(r"^(?:lib)?(av\w+|sw\w+|postproc)-\d+\.dll$"),         # Windows
    re.compile(r"^lib(av\w+|sw\w+|postproc)\.\d+(?:\.\d+)*\.dylib$"),  # macOS (real file)
    re.compile(r"^lib(av\w+|sw\w+|postproc)\.so\.\d+(?:\.\d+)*$"),     # Linux (real file)
]


def find_libs(root: Path) -> dict:
    libs = {}
    for f in list(root.glob("bin/*")) + list(root.glob("lib/*")):
        if f.is_symlink():
            continue
        for pattern in LIB_PATTERNS:
            m = pattern.match(f.name)
            if m:
                libs[m.group(1)] = f
    return libs


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    root = Path(sys.argv[1])
    info_path = root / "BUILDINFO.txt"
    if not info_path.exists():
        print(f"FAIL: {info_path} not found (build with ffmpeg/build-*.{{sh,ps1}})")
        return 1
    info = {}
    for line in info_path.read_text(encoding="utf-8").splitlines():
        key, _, value = line.partition(": ")
        info[key.strip()] = value.strip()

    failures = []
    print(f"version:   {info.get('version', '?')}")
    print(f"license:   {info.get('license', '?')}")
    print(f"configure: {info.get('configure', '?')}")

    if "LGPL version 2.1 or later" not in info.get("license", ""):
        failures.append("licence is not LGPL version 2.1 or later")

    configure = info.get("configure", "").encode()
    bad_flags = [f.decode() for f in FORBIDDEN if f in configure]
    if bad_flags:
        failures.append(f"forbidden configure flags: {bad_flags}")

    decoders = set(info.get("decoders", "").split())
    demuxers = set(info.get("demuxers", "").split())
    missing = sorted(REQUIRED_DECODERS - decoders) + sorted(REQUIRED_DEMUXERS - demuxers)
    if missing:
        failures.append(f"missing decoders/demuxers: {missing}")
    else:
        print(f"PASS: required decoders present: {' '.join(sorted(REQUIRED_DECODERS))}")
        print(f"PASS: required demuxers present: {' '.join(sorted(REQUIRED_DEMUXERS))}")
    removed = [f.decode() for f in REMOVED_FLAGS if f in configure]
    if removed:
        failures.append(f"d3d12va is configured (removed in Z6e): {removed}")
    held = sorted(HELD_BACK_DECODERS & decoders)
    if held:
        failures.append(f"held-back decoders enabled (patent position undecided): {held}")
    extra = sorted(decoders - REQUIRED_DECODERS)
    if extra:
        print(f"note: additional decoders enabled: {' '.join(extra)}")

    libs = find_libs(root)
    print(f"libraries: {', '.join(f'{k} ({v.name})' for k, v in sorted(libs.items()))}")
    if REQUIRED_LIBS - libs.keys():
        failures.append(f"missing libraries: {sorted(REQUIRED_LIBS - libs.keys())}")
    if BANNED_LIBS & libs.keys():
        failures.append(f"libraries that must not ship: {sorted(BANNED_LIBS & libs.keys())}")
    unknown = libs.keys() - REQUIRED_LIBS - OPTIONAL_LIBS - BANNED_LIBS
    if unknown:
        failures.append(f"unexpected libraries: {sorted(unknown)}")

    home = os.path.expanduser("~").encode()
    leaked = []
    for name, path in sorted(libs.items()):
        data = path.read_bytes()
        found = [f.decode() for f in FORBIDDEN if f in data]
        if found:
            failures.append(f"{path.name} embeds forbidden flags: {found}")
        if len(home) > 1 and home in data:
            leaked.append(path.name)
    if not bad_flags and not any("embeds forbidden" in f for f in failures):
        print("PASS: no gpl/nonfree/version3 (configure line and library strings)")
    if leaked:
        print(f"WARN: build machine home path ({home.decode()}) appears in: {', '.join(leaked)}")
    else:
        print("PASS: no build machine home path in the libraries")

    for f in failures:
        print(f"FAIL: {f}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
