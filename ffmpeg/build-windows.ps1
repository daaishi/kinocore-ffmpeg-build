# KinoCore for Unity: Windows x64 FFmpeg build (PLAN.md section 3.1, M0.4 / M2.1).
#
# Run from a "x64 Native Tools Command Prompt / Developer PowerShell for VS" so that cl.exe,
# link.exe and lib.exe are MSVC's. The configure/make run inside MSYS2 bash (build-common.sh)
# with --toolchain=msvc; MSYS2 only provides the shell, make, nasm and coreutils.
#
#   .\build-windows.ps1                 product build      -> ffmpeg\out\windows-x64
#   .\build-windows.ps1 -Capability     + ffmpeg/ffprobe   -> ffmpeg\out\windows-x64-capability
#
# Prerequisites (MSYS2 shell): pacman -S make diffutils tar xz curl mingw-w64-x86_64-nasm
# MSYS2's /usr/bin/link.exe may stay: the script puts MSVC's bin dir first on PATH inside bash.
param(
    [switch]$Capability,
    [int]$Jobs = [Environment]::ProcessorCount,
    [string]$Msys2Root = $(if ($env:MSYS2_ROOT) { $env:MSYS2_ROOT } else { 'C:\msys64' })
)
$ErrorActionPreference = 'Stop'

if (-not (Get-Command cl.exe -ErrorAction SilentlyContinue)) {
    throw 'cl.exe not found: run this from a VS x64 developer shell (vcvars64).'
}
if ($env:VSCMD_ARG_TGT_ARCH -and $env:VSCMD_ARG_TGT_ARCH -ne 'x64') {
    throw "VS developer shell targets '$($env:VSCMD_ARG_TGT_ARCH)', need x64."
}
$bash = Join-Path $Msys2Root 'usr\bin\bash.exe'
if (-not (Test-Path $bash)) { throw "MSYS2 bash not found at $bash (set -Msys2Root or MSYS2_ROOT)." }

# The link trap from kinocore/docs/windows-build.md: an MSYS2 FFmpeg package makes the
# linker pick up its import libraries instead of ours. Refuse to run while it is installed.
$pacman = Join-Path $Msys2Root 'usr\bin\pacman.exe'
& $pacman -Q mingw-w64-x86_64-ffmpeg *> $null
if ($LASTEXITCODE -eq 0) {
    throw 'mingw-w64-x86_64-ffmpeg is installed in MSYS2; remove it first (pacman -R mingw-w64-x86_64-ffmpeg). See kinocore/docs/windows-build.md.'
}

$env:MSYS2_PATH_TYPE = 'inherit'   # keep the VS environment (cl/link/INCLUDE/LIB) inside bash
$env:CHERE_INVOKING = '1'
$script = (& $bash -lc "cygpath -u '$((Join-Path $PSScriptRoot 'build-common.sh'))'").Trim()

# MSYS2's coreutils ship /usr/bin/link.exe, which shadows MSVC's link.exe once the login shell
# puts /usr/bin first. Instead of asking the user to rename a system file, put MSVC's bin dir
# (where cl.exe and link.exe live) in front of PATH inside bash. nasm comes from MSYS2's
# mingw64 tree (pacman -S mingw-w64-x86_64-nasm) and is appended, so that mingw64's gcc /
# pkg-config never shadow anything.
$msvcBin = Split-Path (Get-Command link.exe).Source -Parent
$msvcBinMsys = (& $bash -lc "cygpath -u '$msvcBin'").Trim()
$nasmDirMsys = (& $bash -lc "cygpath -u '$(Join-Path $Msys2Root 'mingw64\bin')'").Trim()
# GIT_CEILING_DIRECTORIES: the build tree lives inside this repo (ffmpeg/build/...); without a
# ceiling FFmpeg's version.sh would run `git describe` on kinocore-unity and stamp its revision.
$buildDirMsys = (& $bash -lc "cygpath -u '$(Join-Path $PSScriptRoot 'build')'").Trim()
$pathPrefix = "export PATH=`"${msvcBinMsys}:`$PATH:${nasmDirMsys}`"; export GIT_CEILING_DIRECTORIES=`"$buildDirMsys`";"

# Keep the build machine's paths out of the DLLs (verify-build.py check 5). MSVC writes two:
# __FILE__ expands to the absolute path of the source or header (assert messages), and the
# debug directory names the .pdb by its absolute path.
# - /d1trimfile strips the build-tree prefix from __FILE__. It names the path itself, so it
#   goes through cl.exe's own CL environment variable: FFmpeg embeds its configure line
#   (--extra-cflags included) in the DLLs.
# - /PDBALTPATH:%_PDB% records only the .pdb file name. It contains no path, so it is an
#   ordinary --extra-ldflags below (the LINK environment variable would also reach lib.exe,
#   which breaks compat/windows/makedef).
$buildTree = Join-Path $PSScriptRoot "build\windows-x64$(if ($Capability) { '-capability' })"
$env:CL = "/d1trimfile:$buildTree\"

$linkPath = (& $bash -lc "$pathPrefix command -v link").Trim()
if ($linkPath -like '/usr/bin/*' -or $linkPath -like '/bin/*') {
    throw "'link' still resolves to MSYS2 $linkPath, not MSVC ($msvcBin)."
}
$nasmPath = (& $bash -lc "$pathPrefix command -v nasm || true").Trim()
if (-not $nasmPath) {
    throw "nasm not found in MSYS2 (install it: pacman -S mingw-w64-x86_64-nasm)."
}
Write-Host "link: $linkPath"
Write-Host "nasm: $nasmPath"

$buildArgs = @('--platform', 'windows-x64', '--jobs', "$Jobs")
if ($Capability) { $buildArgs += '--capability' }
$buildArgs += @('--', '--toolchain=msvc', '--target-os=win64', '--arch=x86_64',
           '--enable-d3d11va', '--enable-dxva2',
           # --disable-everything also drops hwaccels: re-enable the H.264 ones explicitly.
           # No d3d12va: video decode is D3D11 only (Z6e, owner decision 2026-12-14;
           # docs/design/gpu-decode-zero-copy.md). D3D12 rendering decodes with d3d11va.
           # HEVC stays out (decoder, parser and hwaccels) until its patent position is decided.
           '--enable-hwaccel=h264_d3d11va,h264_d3d11va2,h264_dxva2',
           '--extra-ldflags=/PDBALTPATH:%_PDB%')
& $bash -lc "$pathPrefix '$script' $($buildArgs -join ' ')"
if ($LASTEXITCODE -ne 0) { throw "build-common.sh failed with exit code $LASTEXITCODE" }
