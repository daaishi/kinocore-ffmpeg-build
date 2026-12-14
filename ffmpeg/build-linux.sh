#!/usr/bin/env bash
# KinoCore for Unity: FFmpeg verification build on Linux (PLAN.md M0.4).
# Used for capability checks and CI-style verification; the shipped builds are Windows
# (build-windows.ps1) and, later, macOS (build-macos.sh, deferred: Windows-first).
#
#   ./build-linux.sh                 product-flag build    -> ffmpeg/out/linux-x64
#   ./build-linux.sh --capability    + ffmpeg/ffprobe CLI  -> ffmpeg/out/linux-x64-capability
#
# Needs: a C toolchain, make, nasm, curl, xz. Also runs on macOS for dev checks
# (platform name becomes macos-<arch>).
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
case "$(uname -s)-$(uname -m)" in
  Linux-x86_64) platform=linux-x64 ;;
  Linux-aarch64) platform=linux-arm64 ;;
  Darwin-arm64) platform=macos-arm64 ;;
  Darwin-x86_64) platform=macos-x64 ;;
  *) echo "build-linux.sh: unsupported host $(uname -sm)" >&2; exit 2 ;;
esac
exec "$here/build-common.sh" --platform "$platform" "$@"
