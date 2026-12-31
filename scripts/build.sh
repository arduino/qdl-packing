#!/bin/sh
# Build qdl with static dependencies, so that the result is one self-contained binary.
#
# Usage: build.sh <qdl-source-dir> <work-dir>
#
# The script downloads and builds zlib, libusb, libxml2, libzip, zstd and libarchive as static libraries
# in <work-dir>/deps, then builds qdl in <work-dir>/qdl-build.
# On Windows (MSYS2) the static zlib from the MSYS2 environment is used.
#
# Environment variables:
#   QDL_VERSION  Version string to embed in qdl (default: from git describe).
#
# Required tools: a C compiler, make, cmake, meson, ninja, pkg-config, curl, tar.

set -eu

ZLIB_VERSION=1.4
ZLIB_SHA256=02dd159783677a749c04adbdd02b55b8a2bcc7e054f51b76b549199a916ad584
LIBUSB_VERSION=1.0.30
LIBUSB_SHA256=fea36f34f9156400209595e300840767ab1a385ede1dc7ee893015aea9c6dbaf
LIBXML2_VERSION=2.15.4
LIBXML2_SHA256=98087fd181d9070724f3fbc65c7377db03038eb92bd882374daff44940138821
LIBZIP_VERSION=1.12.1
LIBZIP_SHA256=c40062022a1963c80573d48f6070792297cecd7c6bffe3aefcac0d8b9bee8913
ZSTD_VERSION=1.6.0
ZSTD_SHA256=2ba599ae2a257976278e7e71e998433a387bfd18aa7b78678229fd5d84f5e9b8
LIBARCHIVE_VERSION=3.8.12
LIBARCHIVE_SHA256=eee4c0cd98fd69ca77fa1d8aaca8fc5ecbb93551f3f577ab4fa81cee86faa950

if [ $# -ne 2 ]; then
  echo "Usage: $0 <qdl-source-dir> <work-dir>" >&2
  exit 1
fi

case "$(uname -s)" in
  Linux) HOST_OS=linux ;;
  Darwin) HOST_OS=macos ;;
  MINGW* | CLANG* | UCRT* | MSYS*) HOST_OS=windows ;;
  *)
    echo "Unsupported host OS: $(uname -s)" >&2
    exit 1
    ;;
esac

QDL_SRC=$(cd "$1" && pwd)
mkdir -p "$2"
WORK_DIR=$(cd "$2" && pwd)
if [ "$HOST_OS" = windows ]; then
  # Use "C:/..." paths: native Windows tools (meson, pkgconf, gcc) do not understand MSYS2 "/c/..." paths.
  QDL_SRC=$(cygpath -m "$QDL_SRC")
  WORK_DIR=$(cygpath -m "$WORK_DIR")
fi
PREFIX="$WORK_DIR/deps"
SRC_DIR="$WORK_DIR/src"
QDL_BUILD="$WORK_DIR/qdl-build"

if command -v nproc >/dev/null 2>&1; then
  JOBS=$(nproc)
else
  JOBS=$(sysctl -n hw.ncpu)
fi

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d ' ' -f 1
  else
    shasum -a 256 "$1" | cut -d ' ' -f 1
  fi
}

# fetch <url> <sha256> [tar-args...]: download, verify and extract a source tarball in $SRC_DIR.
fetch() {
  url="$1"
  sum="$2"
  shift 2
  archive=$(basename "$url")
  (
    # Use relative paths: tar reads "C:/..." as a remote host.
    cd "$SRC_DIR"
    curl -fsSL --retry 3 -o "$archive" "$url"
    actual=$(sha256 "$archive")
    if [ "$actual" != "$sum" ]; then
      echo "Checksum mismatch for $archive: expected $sum, got $actual" >&2
      exit 1
    fi
    tar -xf "$archive" "$@"
  )
}

cmake_build() {
  src="$1"
  shift
  cmake -S "$src" -B "$src/build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$PREFIX" \
    -DCMAKE_INSTALL_LIBDIR=lib \
    -DCMAKE_PREFIX_PATH="$PREFIX" \
    -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
    -DBUILD_SHARED_LIBS=OFF \
    "$@"
  cmake --build "$src/build" --parallel "$JOBS"
  cmake --install "$src/build"
}

rm -rf "$SRC_DIR" "$PREFIX" "$QDL_BUILD"
mkdir -p "$SRC_DIR" "$PREFIX"

if [ "$HOST_OS" = windows ]; then
  # MSYS2 converts a POSIX path list to a Windows one when it starts a native program.
  export PKG_CONFIG_PATH="$(cygpath -u "$PREFIX")/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
else
  # Use only the libraries built here, never the ones installed on the host.
  export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

  fetch "https://github.com/madler/zlib/releases/download/v$ZLIB_VERSION/zlib-$ZLIB_VERSION.tar.gz" "$ZLIB_SHA256"
  (
    cd "$SRC_DIR/zlib-$ZLIB_VERSION"
    CFLAGS="${CFLAGS:-} -O2 -fPIC" ./configure --static --prefix="$PREFIX" --libdir="$PREFIX/lib"
    make -j"$JOBS"
    make install
  )
fi

fetch "https://github.com/libusb/libusb/releases/download/v$LIBUSB_VERSION/libusb-$LIBUSB_VERSION.tar.bz2" "$LIBUSB_SHA256"
(
  cd "$SRC_DIR/libusb-$LIBUSB_VERSION"
  ./configure --prefix="$PREFIX" --libdir="$PREFIX/lib" --enable-static --disable-shared --with-pic \
    --disable-udev --disable-examples-build --disable-tests-build
  make -j"$JOBS"
  make install
)

fetch "https://download.gnome.org/sources/libxml2/${LIBXML2_VERSION%.*}/libxml2-$LIBXML2_VERSION.tar.xz" "$LIBXML2_SHA256"
cmake_build "$SRC_DIR/libxml2-$LIBXML2_VERSION" \
  -DLIBXML2_WITH_ICONV=OFF \
  -DLIBXML2_WITH_ICU=OFF \
  -DLIBXML2_WITH_ZLIB=OFF \
  -DLIBXML2_WITH_PYTHON=OFF \
  -DLIBXML2_WITH_PROGRAMS=OFF \
  -DLIBXML2_WITH_TESTS=OFF \
  -DLIBXML2_WITH_DOCS=OFF

fetch "https://github.com/nih-at/libzip/releases/download/v$LIBZIP_VERSION/libzip-$LIBZIP_VERSION.tar.xz" "$LIBZIP_SHA256"
cmake_build "$SRC_DIR/libzip-$LIBZIP_VERSION" \
  -DENABLE_COMMONCRYPTO=OFF \
  -DENABLE_GNUTLS=OFF \
  -DENABLE_MBEDTLS=OFF \
  -DENABLE_OPENSSL=OFF \
  -DENABLE_WINDOWS_CRYPTO=OFF \
  -DENABLE_BZIP2=OFF \
  -DENABLE_LZMA=OFF \
  -DENABLE_ZSTD=OFF \
  -DBUILD_TOOLS=OFF \
  -DBUILD_REGRESS=OFF \
  -DBUILD_OSSFUZZ=OFF \
  -DBUILD_EXAMPLES=OFF \
  -DBUILD_DOC=OFF

# The tests contain symlinks, which tar cannot create on Windows.
fetch "https://github.com/facebook/zstd/releases/download/v$ZSTD_VERSION/zstd-$ZSTD_VERSION.tar.gz" "$ZSTD_SHA256" \
  --exclude="zstd-$ZSTD_VERSION/tests"
cmake_build "$SRC_DIR/zstd-$ZSTD_VERSION/build/cmake" \
  -DZSTD_BUILD_STATIC=ON \
  -DZSTD_BUILD_SHARED=OFF \
  -DZSTD_BUILD_PROGRAMS=OFF \
  -DZSTD_BUILD_TESTS=OFF \
  -DZSTD_MULTITHREAD_SUPPORT=OFF \
  -DZSTD_LEGACY_SUPPORT=OFF

# Only the tar reader with gzip (zlib) and zstd decompression is used by qdl.
# On Windows, point it to the static zlib, otherwise it builds against the zlib DLL.
ZLIB_ARGS=""
if [ "$HOST_OS" = windows ]; then
  ZLIB_ARGS="-DZLIB_LIBRARY=$(cygpath -m "$MINGW_PREFIX/lib/libz.a")"
fi
fetch "https://github.com/libarchive/libarchive/releases/download/v$LIBARCHIVE_VERSION/libarchive-$LIBARCHIVE_VERSION.tar.xz" "$LIBARCHIVE_SHA256"
# shellcheck disable=SC2086
cmake_build "$SRC_DIR/libarchive-$LIBARCHIVE_VERSION" $ZLIB_ARGS \
  -DENABLE_ZLIB=ON \
  -DENABLE_ZSTD=ON \
  -DENABLE_BZip2=OFF \
  -DENABLE_LZMA=OFF \
  -DENABLE_LZ4=OFF \
  -DENABLE_LZO=OFF \
  -DENABLE_LIBB2=OFF \
  -DENABLE_MBEDTLS=OFF \
  -DENABLE_NETTLE=OFF \
  -DENABLE_OPENSSL=OFF \
  -DENABLE_MD=OFF \
  -DENABLE_CNG=OFF \
  -DENABLE_LIBXML2=OFF \
  -DENABLE_BSDXML=OFF \
  -DENABLE_EXPAT=OFF \
  -DENABLE_WIN32_XMLLITE=OFF \
  -DENABLE_PCREPOSIX=OFF \
  -DENABLE_PCRE2POSIX=OFF \
  -DENABLE_LIBGCC=OFF \
  -DENABLE_ICONV=OFF \
  -DENABLE_ACL=OFF \
  -DENABLE_XATTR=OFF \
  -DENABLE_TAR=OFF \
  -DENABLE_CPIO=OFF \
  -DENABLE_CAT=OFF \
  -DENABLE_UNZIP=OFF \
  -DENABLE_TEST=OFF

LINK_ARGS=""
C_ARGS=""
if [ "$HOST_OS" != macos ]; then
  # macOS does not support fully static executables: there, only system libraries stay dynamic.
  LINK_ARGS="-static"
fi
if [ "$HOST_OS" = windows ]; then
  # Without it, archive.h declares the libarchive functions as imported from a DLL.
  C_ARGS="-DLIBARCHIVE_STATIC"
fi

meson setup "$QDL_BUILD" "$QDL_SRC" \
  -Dbuildtype=release \
  -Doptimization=2 \
  -Dstrip=true \
  -Dprefer_static=true \
  -Dc_args="$C_ARGS" \
  -Dc_link_args="$LINK_ARGS" \
  -Dzip-container=enabled \
  -Darchive-container=enabled \
  -Dtests=disabled \
  -Dnbdkit=disabled \
  -Dudev=disabled \
  -DVERSION="${QDL_VERSION:-}"
meson compile -C "$QDL_BUILD"

# Make sure that the binary does not depend on non-system shared libraries.
case "$HOST_OS" in
  linux)
    if readelf -d "$QDL_BUILD/qdl" | grep -q NEEDED; then
      readelf -d "$QDL_BUILD/qdl"
      echo "qdl is not statically linked" >&2
      exit 1
    fi
    ;;
  macos)
    otool -L "$QDL_BUILD/qdl"
    if otool -L "$QDL_BUILD/qdl" | tail -n +2 | grep -vE '^[[:space:]]+(/usr/lib/|/System/Library/)'; then
      echo "qdl depends on non-system libraries" >&2
      exit 1
    fi
    ;;
  windows)
    objdump -p "$QDL_BUILD/qdl.exe" | grep 'DLL Name'
    if objdump -p "$QDL_BUILD/qdl.exe" | grep 'DLL Name' | grep -iE 'lib|zlib|zip|xml|usb|pthread|gcc|c\+\+'; then
      echo "qdl depends on non-system DLLs" >&2
      exit 1
    fi
    ;;
esac

"$QDL_BUILD/qdl" --version
