#!/usr/bin/env bash
# KinoCore for Unity: FFmpeg build core (PLAN.md section 3.1 / M0.4 / M2.1).
#
# Shared by build-linux.sh (native) and build-windows.ps1 (runs this inside MSYS2 bash from a
# VS x64 developer shell, with --toolchain=msvc). The macOS product build (universal, lipo,
# @rpath) is deferred per the Windows-first owner decision; this script still runs on macOS
# for dev capability checks.
#
# Usage: build-common.sh --platform <name> [--capability] [--jobs N] [-- extra configure flags]
#   --platform     output directory name under ffmpeg/out/ (e.g. linux-x64, windows-x64)
#   --capability   M0.4 capability build: keeps the ffmpeg/ffprobe programs plus the minimum the
#                  CLI needs (null muxer, wrapped_avframe encoder, auto-inserted filters),
#                  plus decoders only the engine's test fixtures need (ffv1). Engine
#                  `cargo test` runs against this build, not the product one.
#                  Output goes to ffmpeg/out/<platform>-capability. NOT a product build.
#
# Environment: FFMPEG_SRC_CACHE (download cache dir, default ffmpeg/src).
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
version="$(tr -d '[:space:]' < "$here/FFMPEG_VERSION")"     # e.g. n8.1.2
tarball_version="${version#n}"                                # e.g. 8.1.2
platform=""
capability=0
jobs="$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)"
extra=()

while [ $# -gt 0 ]; do
  case "$1" in
    --platform) platform="$2"; shift 2 ;;
    --capability) capability=1; shift ;;
    --jobs) jobs="$2"; shift 2 ;;
    --) shift; extra=("$@"); break ;;
    *) echo "build-common.sh: unknown argument: $1" >&2; exit 2 ;;
  esac
done
[ -n "$platform" ] || { echo "build-common.sh: --platform is required" >&2; exit 2; }

out_name="$platform"
[ "$capability" -eq 1 ] && out_name="$platform-capability"
prefix="$here/out/$out_name"
src_cache="${FFMPEG_SRC_CACHE:-$here/src}"
build_dir="$here/build/$out_name"

# --- flags -------------------------------------------------------------------------------
flags=()
while IFS= read -r line; do
  line="${line%%#*}"
  line="$(echo "$line" | tr -d '[:space:]')"
  [ -n "$line" ] && flags+=("$line")
done < "$here/configure-flags.txt"

if [ "$capability" -eq 1 ]; then
  kept=()
  for f in "${flags[@]}"; do
    [ "$f" = "--disable-programs" ] || kept+=("$f")
  done
  # shellcheck disable=SC2054  # the commas are inside configure values, not separators
  flags=("${kept[@]}"
    --enable-ffmpeg --enable-ffprobe
    --enable-muxer=null --enable-encoder=wrapped_avframe,pcm_s16le
    --enable-decoder=ffv1   # engine test fixture sample_fullrange_tagged.mkv (test-only, not shipped)
    --enable-filter=buffer,buffersink,abuffer,abuffersink,null,anull,format,aformat,scale,aresample,trim,atrim,setpts,asetpts)
fi
flags+=("${extra[@]+"${extra[@]}"}")

# Refuse forbidden licence-changing flags and external libraries (section 3.1).
for f in "${flags[@]}"; do
  case "$f" in
    --enable-gpl|--enable-nonfree|--enable-version3|--enable-libx264|--enable-libx265|\
    --enable-libfdk-aac|--enable-libfdk_aac|--enable-openssl|--enable-gmp)
      echo "build-common.sh: forbidden flag: $f (PLAN.md section 3.1)" >&2; exit 3 ;;
  esac
done

# --- source ------------------------------------------------------------------------------
mkdir -p "$src_cache"
tarball="$src_cache/ffmpeg-$tarball_version.tar.xz"
if [ ! -f "$tarball" ]; then
  echo "downloading ffmpeg-$tarball_version.tar.xz"
  curl -fL --retry 3 -o "$tarball.part" "https://ffmpeg.org/releases/ffmpeg-$tarball_version.tar.xz"
  mv -f "$tarball.part" "$tarball"
fi
if command -v sha256sum >/dev/null 2>&1; then
  got="$(sha256sum "$tarball" | cut -d' ' -f1)"
else
  got="$(shasum -a 256 "$tarball" | cut -d' ' -f1)"
fi
want="$(tr -d '[:space:]' < "$here/FFMPEG_SHA256")"
if [ "$got" != "$want" ]; then
  echo "build-common.sh: SHA-256 mismatch for $tarball: got $got, want $want (FFMPEG_SHA256)" >&2
  exit 4
fi

rm -rf "$build_dir"
mkdir -p "$build_dir"
tar -xJf "$tarball" -C "$build_dir" --strip-components=1

# --- configure / build -------------------------------------------------------------------
cd "$build_dir"
# Keep the build machine's paths out of the binaries. FFmpeg embeds its
# configure line (avutil_configuration), which includes --prefix, so configure
# against a fixed placeholder prefix and install through DESTDIR. __FILE__ is
# already relative: this is an in-tree build (SRC_PATH=.). Measured 2026-12-13:
# the configure line was the only place the home path appeared. Do not add
# path-mapping compiler flags: they would put the path right back into it.
install_prefix="/kinocore-ffmpeg"
echo "configure: ${flags[*]}"
./configure --prefix="$install_prefix" "${flags[@]}" | tee "$build_dir/configure.out"

# Licence gate on what configure actually decided, not just on our flag list.
license_line="$(grep -i '^License:' "$build_dir/configure.out" || true)"
echo "$license_line"
case "$license_line" in
  *"LGPL version 2.1 or later"*) ;;
  *) echo "build-common.sh: unexpected licence line: '$license_line' (want LGPL version 2.1 or later)" >&2; exit 5 ;;
esac

make -j"$jobs"
stage="$build_dir/stage"
rm -rf "$stage" "$prefix"
make install DESTDIR="$stage"
mkdir -p "$(dirname "$prefix")"
mv "$stage$install_prefix" "$prefix"

# MSVC builds install the import libraries (.lib) next to the DLLs in bin/;
# ffmpeg-sys-next looks for them in lib/ (LNK1181 otherwise).
case "$platform" in
  windows-*)
    for lib in "$prefix"/bin/*.lib; do
      [ -e "$lib" ] && cp -f "$lib" "$prefix/lib/"
    done
    ;;
esac

# Record exactly what was built next to the output.
{
  echo "version: $version"
  echo "tarball_sha256: $got"
  echo "license: ${license_line#License: }"
  echo "configure: ${flags[*]}"
  # What configure enabled, for verify-build.py (no programs in product builds).
  # FFmpeg 6+ keeps component switches in config_components.h, not config.h.
  echo "decoders: $(sed -n 's/^#define CONFIG_\([A-Z0-9_]*\)_DECODER 1$/\1/p' config_components.h | tr '[:upper:]' '[:lower:]' | tr '\n' ' ')"
  echo "demuxers: $(sed -n 's/^#define CONFIG_\([A-Z0-9_]*\)_DEMUXER 1$/\1/p' config_components.h | tr '[:upper:]' '[:lower:]' | tr '\n' ' ')"
} > "$prefix/BUILDINFO.txt"
echo "installed to $prefix"
