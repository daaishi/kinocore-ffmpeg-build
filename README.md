# kinocore-ffmpeg-build

Corresponding source and build scripts for the FFmpeg libraries shipped with
**KinoCore for Unity** (by Dougu, <https://dougu.dev/>).

KinoCore for Unity ships FFmpeg as separate, dynamically linked shared libraries
(`avcodec`, `avformat`, `avutil`, `swscale`, `swresample`, `avfilter`). They are licensed
under the **GNU Lesser General Public License, version 2.1 or later**. This repository
publishes what you need to rebuild and replace them.

## Source

- FFmpeg **n8.1.2**, unmodified upstream release `ffmpeg-8.1.2.tar.xz`
  (SHA-256 in [`ffmpeg/FFMPEG_SHA256`](ffmpeg/FFMPEG_SHA256)), with the upstream signature `.asc`.
- The tarball is attached to the GitHub release
  [`ffmpeg-n8.1.2`](https://github.com/daaishi/kinocore-ffmpeg-build/releases/tag/ffmpeg-n8.1.2).
- No patches are applied.

## Build scripts

`ffmpeg/` holds the scripts used to build the shipped libraries:

| File | Purpose |
|---|---|
| `configure-flags.txt` | The configure flags (minimal decoder/demuxer allow-list, LGPL only) |
| `build-common.sh` | Unpacks the tarball, configures and builds (prefix `/kinocore-ffmpeg`, installed through `DESTDIR`) |
| `build-windows.ps1` | Windows x86_64 build with MSVC (adds `--toolchain=msvc`, D3D11VA/DXVA2) |
| `build-linux.sh` | Linux build used for development |
| `verify-build.py` | Rejects a build that enables GPL, nonfree or version3 code, or external libraries |

The exact configure line of each shipped build is in `Licenses/FFmpeg-README.md` inside the
KinoCore for Unity package, and is embedded in the libraries themselves
(`avutil_configuration()`).

## Replacing the libraries

You may rebuild FFmpeg (modified or not) and replace the DLLs that ship in
`Plugins/Windows/x86_64/` of the package or of an application built with it, as long as the
replacement keeps the same ABI (same major library versions).

## Contact

Questions and written source requests: support@dougu.dev
