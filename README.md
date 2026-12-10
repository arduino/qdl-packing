# qdl-packing

This repository contains the release pipeline to build [qdl](https://github.com/linux-msm/qdl) statically on multiple platforms:
- Linux 64bit
- Linux 32bit
- Linux ARM64
- MacOS 64bit
- MacOS ARM64
- Windows 64bit
- Windows 32bit
- Windows ARM64

Each target is built natively on a GitHub Actions runner by [`scripts/build.sh`](scripts/build.sh).
The script builds the dependencies (zlib, libusb, libxml2 and libzip) as static libraries and links them into a single `qdl` binary:
- Linux: built in an Alpine Linux container, the binary is fully static (musl) and runs on all distributions.
- MacOS: only system libraries and frameworks are linked dynamically.
- Windows: built with [MSYS2](https://www.msys2.org/), the binary does not need additional DLLs.

The release workflow is started manually. On pull requests that change the build, the workflow only builds the binaries.
