# qdl-packing

This repository contains the release pipeline to build [qdl](https://github.com/linux-msm/qdl) statically on multiple platforms:
- Linux 64bit
- Linux ARM64
- MacOS 64bit
- MacOS ARM64
- Windows 64bit
- Windows 32bit
- Windows ARM64

Each target is built natively on a GitHub Actions runner by [`scripts/build.sh`](scripts/build.sh).
The script builds the dependencies (zlib, libusb, libxml2, libzip, zstd and libarchive) as static libraries and links them into a single `qdl` binary:
- Linux: built in an Alpine Linux container, the binary is fully static (musl) and runs on all distributions.
- MacOS: only system libraries and frameworks are linked dynamically.
- Windows: built with [MSYS2](https://www.msys2.org/), the binary does not need additional DLLs.

## Patches

The patches in [`patches`](patches) are applied to the qdl sources before building:
- `archive_include.patch`: lets `-i` take a tar archive, so that images are flashed straight from it without extracting it, e.g. `qdl -i . -i image.tar.zst::flash prog_firehose_ddr.elf rawprogram0.xml patch0.xml`. It includes the upstream commit that allows more than one `-i`, which qdl v2.9.1 does not have.
- `musl_unused.patch`: fixes the build with musl.
- `ucrt_progress.patch`: fixes the progress bar on Windows UCRT builds.

libarchive is built with gzip and zstd only, so `.tar`, `.tar.gz` and `.tar.zst` archives are supported out of the box. `.tar.bz2` and `.tar.xz` need the `bzip2` or `xz` program installed on the host, which libarchive runs instead.

The release workflow is started manually. On pull requests that change the build, the workflow only builds the binaries.
