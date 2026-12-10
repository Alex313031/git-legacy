#!/usr/bin/env bash

# Copyright (c) 2026 Alex313031

# Cross-compiles Git for legacy Windows (XP and later) from Linux, with a
# MinGW-w64 toolchain.
#
# It builds the libraries first -- zlib, libiconv, expat, PCRE2, OpenSSL and
# libcurl, all static --
# then Git itself against them, for one architecture; --all does the whole
# thing for both, packages included. With --package it also builds the HTML
# documentation, runs `make install` into a staging directory and zips the
# result. That .zip is an update for an
# installed Git for Windows 2.10, which supplies the MSYS side -- bash, perl,
# ssh -- that this script does not build. It holds the mingw32/ (or mingw64/)
# directory, a few prebuilt tools from vendor/, and vendor/install.bat to copy
# it all into place.
#
# OpenSSL is there mostly for libcurl, to give git-remote-https a TLS stack
# that does not depend on what the Windows version offers. Git's one direct
# use of it is in git-imap-send. The curl and openssl command-line programs
# come out of the same builds, and go into the package in place of the curl
# 7.50 and OpenSSL 1.0.2 ones of Git for Windows 2.10.
#
# Nothing here needs a config.mak. Every setting is passed to make on the
# command line, where it also overrides what config.mak.uname picks. A
# config.mak would be read as well, and could quietly change the build, so the
# script refuses to run while one exists.

set -u -o pipefail

SCRIPTNAME=$(basename "$0")
SCRIPTVER="1.8.2"

HERE=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )

# zlib release to build, and the checksum of its tarball.
ZLIB_VERSION="1.3.2"
ZLIB_SHA256="bb329a0a2cd0274d05519d61c667c062e06990d72e125ee2dfa8de64f0119d16"
ZLIB_URL="https://github.com/madler/zlib/releases/download/v$ZLIB_VERSION/zlib-$ZLIB_VERSION.tar.gz"

# GNU libiconv, for converting between character encodings: commit messages
# that are not UTF-8, and files with a working-tree-encoding attribute.
ICONV_VERSION="1.19.1"
ICONV_SHA256="9a06844846d664d7122161700c10a64480d7c7bcead3091925a785b38c91edab"
ICONV_URL="https://ftp.gnu.org/pub/gnu/libiconv/libiconv-$ICONV_VERSION.tar.gz"

# expat, the XML parser. Only git-http-push uses it, to read what a WebDAV
# server answers.
EXPAT_VERSION="2.11.0"
EXPAT_SHA256="b3e3fcbb629e4d357a9cc0af5b146b85959bcf1cefe87e529d2c0a9234be737f"
EXPAT_URL="https://github.com/libexpat/libexpat/releases/download/R_${EXPAT_VERSION//./_}/expat-$EXPAT_VERSION.tar.gz"

# PCRE2, for Perl-compatible regular expressions: git grep -P, and
# --perl-regexp in git log.
PCRE2_VERSION="10.49"
PCRE2_SHA256="929f0b20e62879252a15886b06c89f1edef61a363cbd5826fb041080a5e557ae"
PCRE2_URL="https://github.com/PCRE2Project/pcre2/releases/download/pcre2-$PCRE2_VERSION/pcre2-$PCRE2_VERSION.tar.gz"

# OpenSSL: the 3.5 long-term-support series.
OPENSSL_VERSION="3.5.10"
OPENSSL_SHA256="809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03"
OPENSSL_URL="https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL_VERSION/openssl-$OPENSSL_VERSION.tar.gz"

# curl: 8.18.0 is the last release that builds for Windows XP; 8.19.0 and
# later refuse a target below Windows Vista.
CURL_VERSION="8.18.0"
CURL_SHA256="e9274a5f8ab5271c0e0e6762d2fce194d5f98acc568e4ce816845b2dcc0cf88f"
CURL_URL="https://curl.se/download/curl-$CURL_VERSION.tar.gz"

# The CA certificates git-remote-https trusts: Mozilla's list, as extracted
# by the curl project. Installed as etc/ssl/certs/ca-bundle.crt, where http.c
# looks when http.sslCAInfo is not set.
CACERT_DATE="2026-12-03"
CACERT_SHA256="e356a5219f234da64b8589947e3a6f1ed9fc0906358c8d354d804bf3c0ff2f12"
CACERT_URL="https://curl.se/ca/cacert-$CACERT_DATE.pem"

# PuTTY's command-line tools, as an ssh client newer than the OpenSSH 7.3 of
# Git for Windows 2.10: plink to connect, pageant and puttygen for its keys.
# These are not built here. They are PuTTY's own "w32old" binaries, the
# flavour it publishes for Windows versions before Vista; 32-bit, which the
# x64 package ships as well. Checksums are those of PuTTY's sha256sums file.
PUTTY_VERSION="0.85"
PUTTY_URL="https://the.earth.li/~sgtatham/putty/$PUTTY_VERSION/w32old"
PUTTY_PLINK_SHA256="14a376c2b7e6319717fe18d2a98859accc0a098001c7492d64b94baf15c7eae0"
PUTTY_PAGEANT_SHA256="2df90a454bcac2177cd59a4e9758e2a7be656ddf79d2bac5d433ab87e95f1062"
PUTTY_PUTTYGEN_SHA256="49338c178d1d7062cacd130281fca2e60344be6f3d189039bf9913a2f126f55d"

# GnuPG, as a newer gpg than the 1.4.20 of Git for Windows 2.10: one that
# knows ed25519 keys and has an agent. Not built here either. It is GnuPG's
# own Windows installer, unpacked. 2.4.0 is the last release whose files
# load on every system this is for: 2.4.1 to 2.4.4 (and 2.2.42 on) import
# GetProcessDEPPolicy, which Windows XP SP3 has but Server 2003 and XP x64
# do not; 2.4.5 imports _putenv_s, and 2.4.6 and later the process
# attribute list functions of Vista. 32-bit, for both packages.
GNUPG_VERSION="2.4.0"
GNUPG_FILE="gnupg-w32-${GNUPG_VERSION}_20221216.exe"
GNUPG_SHA256="0d4539afefaca0e0a0b0fe0d06baf207512a9520e38d680aaa90c1c57905cf48"
GNUPG_URL="https://gnupg.org/ftp/gcrypt/binary/$GNUPG_FILE"

# The system libraries a static OpenSSL has to be followed by when linking.
OPENSSL_SYSLIBS="-lcrypt32 -lgdi32 -lws2_32"

# The directory OpenSSL reads its configuration file from when nothing names
# another, compiled into the library and with it into every program linked
# against it. It is OpenSSL's own default for Windows: a place only an
# administrator can write to. Left to the build, it would be a path under
# this source tree, which on Windows names a directory on the current drive
# that any user could create, and put an openssl.cnf into.
OPENSSL_CONF_DIR="C:/Program Files/Common Files/SSL"

# The Windows version everything is built for: 0x0501 is Windows XP. Git sets
# this itself, in git-compat-util.h; the libraries have to be told.
WIN32_WINNT="0x0501"

# Where each library is downloaded, built and installed, per architecture.
ZLIB_BUILD_PATH="$HERE/zlib_build"
OPENSSL_BUILD_PATH="$HERE/openssl_build"
CURL_BUILD_PATH="$HERE/curl_build"
ICONV_BUILD_PATH="$HERE/iconv_build"
EXPAT_BUILD_PATH="$HERE/expat_build"
PCRE2_BUILD_PATH="$HERE/pcre2_build"
# Where the staging directory and the .zip go.
OUT_PATH="$HERE/out"
# (PuTTY and GnuPG are downloaded when packaging, into out/vendor.)
# What goes into the package without being built: install.bat and its list
# of files to delete, use_new_tools.bat, the smoke test, the package's
# README.txt, the icon for the shortcuts, and the
# licences of the binaries downloaded for it.
VENDOR_PATH="$HERE/vendor"

# Where the MinGW-w64 toolchains are, one directory per architecture, each
# with a bin/ holding <triplet>-gcc and friends. Override with MINGW_ROOT, or
# put the tools on PATH, which is where they are looked for next.
MINGW_ROOT="${MINGW_ROOT:-$HOME/bin/WIN32/gn-legacy/tools/mingw/linux}"

ARCH="x86"
JOBS=$(nproc 2>/dev/null || echo 4)
ARCH_GIVEN=""
DO_ALL=0
DO_PACKAGE=0
DO_CLEAN=0

usage() {
  cat <<EOF
$SCRIPTNAME $SCRIPTVER -- build Git for legacy Windows

Usage: $SCRIPTNAME [x86|x64] [options]
       $SCRIPTNAME --all [options]

  x86 | x64        Architecture to build for. Default: x86.
  -a, --all        Everything: build and package x86, then x64. With
                   --clean, clean both instead.
  -p, --package    Also build the HTML documentation, stage an install
                   and zip it into out/.
  -c, --clean      Remove this architecture's library builds and Git's
                   build products, then stop.
  -j N             Parallel jobs. Default: the number of CPUs ($JOBS).
  -h, --help       This text.

Environment:
  MINGW_ROOT       Directory of MinGW-w64 toolchains (i686/, x64/).
                   Default: $MINGW_ROOT
EOF
}

error_exit() {
  printf '%s: %s\n' "$SCRIPTNAME" "$1" >&2
  exit 1
}

step() {
  printf '\n== %s\n' "$1"
}

while [ $# -gt 0 ]; do
  case "$1" in
    x86|x64) ARCH="$1"; ARCH_GIVEN="$1" ;;
    -a|--all) DO_ALL=1 ;;
    -p|--package) DO_PACKAGE=1 ;;
    -c|--clean) DO_CLEAN=1 ;;
    -j) shift; [ $# -gt 0 ] || error_exit "-j needs a number"; JOBS="$1" ;;
    -j*) JOBS="${1#-j}" ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; error_exit "unknown argument: $1" ;;
  esac
  shift
done

case "$JOBS" in
  ''|*[!0-9]*) error_exit "-j needs a number, got '$JOBS'" ;;
esac

# --all: one run of this script per architecture, each as if it had been
# started by hand. They cannot share a run: both build Git in the source
# tree, and everything below is set up for a single architecture.
if [ "$DO_ALL" -eq 1 ]; then
  [ -z "$ARCH_GIVEN" ] \
    || error_exit "--all is both architectures; leave out $ARCH_GIVEN"
  if [ "$DO_CLEAN" -eq 1 ]; then
    all_mode="--clean"
  else
    all_mode="--package"
  fi
  for all_arch in x86 x64; do
    bash "$HERE/$SCRIPTNAME" "$all_arch" "$all_mode" -j "$JOBS" \
      || error_exit "$all_arch failed; x64 is only started after x86"
  done
  if [ "$DO_CLEAN" -eq 0 ]; then
    step "Done: both architectures"
    ls -1 "$OUT_PATH"/git-legacy-"$(sed -n 's/^GIT_VERSION = //p' \
      "$HERE/GIT-VERSION-FILE")"-x{86,64}.zip
  fi
  exit 0
fi

# Per-architecture names. MSYSTEM is what config.mak.uname keys the install
# prefix and the entry point on; uname_M is what it would have read from
# `uname -m` inside MSYS2.
case "$ARCH" in
  x86)
    TRIPLET="i686-w64-mingw32"
    TOOLCHAIN_DIR="i686"
    MSYSTEM_NAME="MINGW32"
    UNAME_M="i686"
    PREFIX_NAME="mingw32"
    OPENSSL_TARGET="mingw"
    ;;
  x64)
    TRIPLET="x86_64-w64-mingw32"
    TOOLCHAIN_DIR="x64"
    MSYSTEM_NAME="MINGW64"
    UNAME_M="x86_64"
    PREFIX_NAME="mingw64"
    OPENSSL_TARGET="mingw64"
    ;;
esac

ZLIB_ARCH_PATH="$ZLIB_BUILD_PATH/$ARCH"
ZLIB_SRC_PATH="$ZLIB_ARCH_PATH/zlib-$ZLIB_VERSION"
ZLIB_PREFIX="$ZLIB_ARCH_PATH/prefix"
ZLIB_TARBALL="$ZLIB_BUILD_PATH/zlib-$ZLIB_VERSION.tar.gz"

OPENSSL_ARCH_PATH="$OPENSSL_BUILD_PATH/$ARCH"
OPENSSL_SRC_PATH="$OPENSSL_ARCH_PATH/openssl-$OPENSSL_VERSION"
OPENSSL_OBJ_PATH="$OPENSSL_ARCH_PATH/build"
OPENSSL_PREFIX="$OPENSSL_ARCH_PATH/prefix"
OPENSSL_TARBALL="$OPENSSL_BUILD_PATH/openssl-$OPENSSL_VERSION.tar.gz"

ICONV_ARCH_PATH="$ICONV_BUILD_PATH/$ARCH"
ICONV_SRC_PATH="$ICONV_ARCH_PATH/libiconv-$ICONV_VERSION"
ICONV_OBJ_PATH="$ICONV_ARCH_PATH/build"
ICONV_PREFIX="$ICONV_ARCH_PATH/prefix"
ICONV_TARBALL="$ICONV_BUILD_PATH/libiconv-$ICONV_VERSION.tar.gz"

EXPAT_ARCH_PATH="$EXPAT_BUILD_PATH/$ARCH"
EXPAT_SRC_PATH="$EXPAT_ARCH_PATH/expat-$EXPAT_VERSION"
EXPAT_OBJ_PATH="$EXPAT_ARCH_PATH/build"
EXPAT_PREFIX="$EXPAT_ARCH_PATH/prefix"
EXPAT_TARBALL="$EXPAT_BUILD_PATH/expat-$EXPAT_VERSION.tar.gz"

PCRE2_ARCH_PATH="$PCRE2_BUILD_PATH/$ARCH"
PCRE2_SRC_PATH="$PCRE2_ARCH_PATH/pcre2-$PCRE2_VERSION"
PCRE2_OBJ_PATH="$PCRE2_ARCH_PATH/build"
PCRE2_PREFIX="$PCRE2_ARCH_PATH/prefix"
PCRE2_TARBALL="$PCRE2_BUILD_PATH/pcre2-$PCRE2_VERSION.tar.gz"

CURL_ARCH_PATH="$CURL_BUILD_PATH/$ARCH"
CURL_SRC_PATH="$CURL_ARCH_PATH/curl-$CURL_VERSION"
CURL_OBJ_PATH="$CURL_ARCH_PATH/build"
CURL_PREFIX="$CURL_ARCH_PATH/prefix"
CURL_TARBALL="$CURL_BUILD_PATH/curl-$CURL_VERSION.tar.gz"
CACERT_FILE="$CURL_BUILD_PATH/cacert-$CACERT_DATE.pem"
# Git's replacements for C runtime functions Windows XP lacks, compiled on
# their own for the two programs that are not linked by Git's Makefile.
SECURE_CRT_SRC="$HERE/compat/win32/secure-crt.c"
SECURE_CRT_OBJ="$CURL_ARCH_PATH/secure-crt.o"

WINCRED_PATH="$HERE/contrib/credential/wincred"
STAGE_PATH="$OUT_PATH/stage-$ARCH"
PUTTY_DL_PATH="$OUT_PATH/vendor/putty-$PUTTY_VERSION"
GNUPG_DL_PATH="$OUT_PATH/vendor/gnupg-$GNUPG_VERSION"

find_toolchain() {
  # Sets CROSS to the prefix every tool name is appended to.
  if [ -x "$MINGW_ROOT/$TOOLCHAIN_DIR/bin/$TRIPLET-gcc" ]; then
    CROSS="$MINGW_ROOT/$TOOLCHAIN_DIR/bin/$TRIPLET-"
  elif command -v "$TRIPLET-gcc" > /dev/null 2>&1; then
    CROSS="$TRIPLET-"
  else
    error_exit "no $TRIPLET-gcc in $MINGW_ROOT/$TOOLCHAIN_DIR/bin or on PATH"
  fi
  # OpenSSL and curl's configure scripts find the tools by name, on PATH.
  case "$CROSS" in
    */*) PATH="${CROSS%/*}:$PATH"; export PATH ;;
  esac
}

fetch() {
  # fetch <what> <url> <file> <sha256>: download once, verify every time --
  # the file is what the build trusts, however it got there.
  local what="$1" url="$2" file="$3" want="$4" sum
  if [ ! -f "$file" ]; then
    step "Downloading $what"
    mkdir -p "$(dirname "$file")" || error_exit "cannot create $(dirname "$file")"
    curl -fL --retry 3 -o "$file.part" "$url" \
      || error_exit "download failed: $url"
    mv "$file.part" "$file"
  fi
  sum=$(sha256sum "$file" | cut -d' ' -f1)
  [ "$sum" = "$want" ] || error_exit "checksum mismatch for $file (got $sum)"
}

# Git's Makefile works out the platform by running uname, so the answers it
# would have got inside MSYS2 are given to it here. After those, the choices
# that differ from what config.mak.uname makes for MinGW:
#
#  - libcurl is linked in statically. Git for Windows loads libcurl-4.dll at
#    run time instead (LAZYLOAD_LIBCURL), to choose between TLS backends;
#    here there is one backend and no DLL to ship.
#  - OpenSSL is the static one built here. Git itself uses it in one place,
#    git-imap-send, for IMAP over TLS without libcurl. A static libcrypto
#    needs a few system libraries after it, which Git's Makefile does not
#    add, so the two variables that name the OpenSSL libraries are given in
#    full.
#  - libiconv is the static one built here. HAVE_LIBCHARSET_H is turned
#    off: it only matters to the gettext code, which is not built.
#  - expat is the static one built here, for git-http-push. Its header
#    declares the functions as imports from a DLL unless XML_STATIC is
#    defined, and Git's Makefile has no variable for that, so it goes in
#    CFLAGS.
#  - PCRE2 is the static one built here, with PCRE2_STATIC in CFLAGS for
#    the same reason.
#  - The commands written in perl (git svn, git send-email, ...) are built.
#    That takes a perl on this machine, to generate them; on Windows they
#    run with the perl of the install being updated, which is /usr/bin/perl
#    there as well. perllibdir is where Git for Windows 2.10 keeps Git's
#    perl modules, so that the new ones replace the old.
#  - git-gui and gitk are built, which takes a tclsh on this machine. They
#    are started through "wish", found on PATH at run time.
#  - Not git-p4: there is no python in the install to run it.
#  - None of the other optional libraries.
#
# -std=gnu17, because GCC 15 and later default to C23, where thread_local is
# a keyword and builtin/index-pack.c has a struct of that name.
git_make() {
  make -C "$HERE" \
    uname_S=MINGW uname_M="$UNAME_M" uname_O=Msys uname_R=3.4 \
    MSYSTEM="$MSYSTEM_NAME" \
    CC="${CROSS}gcc" AR="${CROSS}ar" RC="${CROSS}windres -O coff" \
    STRIP="${CROSS}strip" \
    CFLAGS="-g -O2 -Wall -std=gnu17 -DXML_STATIC -DPCRE2_STATIC" \
    ZLIB_PATH="$ZLIB_PREFIX" \
    LAZYLOAD_LIBCURL= \
    CURL_CONFIG="$CURL_PREFIX/bin/curl-config" \
    CURL_CFLAGS="$("$CURL_PREFIX/bin/curl-config" --cflags)" \
    CURL_LDFLAGS="$("$CURL_PREFIX/bin/curl-config" --static-libs)" \
    OPENSSLDIR="$OPENSSL_PREFIX" \
    OPENSSL_LIBSSL="-lssl -lcrypto $OPENSSL_SYSLIBS" \
    LIB_4_CRYPTO="-L$OPENSSL_PREFIX/lib -lcrypto $OPENSSL_SYSLIBS" \
    NO_EXPAT= EXPATDIR="$EXPAT_PREFIX" \
    NO_GETTEXT=1 \
    ICONVDIR="$ICONV_PREFIX" HAVE_LIBCHARSET_H= \
    USE_LIBPCRE=YesPlease LIBPCREDIR="$PCRE2_PREFIX" \
    NO_PERL= PERL_PATH=/usr/bin/perl \
    perllibdir="/$PREFIX_NAME/share/perl5/site_perl" \
    NO_TCLTK= TCLTK_PATH=wish TCL_PATH=tclsh \
    NO_PYTHON=1 \
    INSTALL=install \
    "$@"
}

build_zlib() {
  if [ -f "$ZLIB_PREFIX/lib/libz.a" ] && [ -f "$ZLIB_PREFIX/include/zlib.h" ]; then
    step "zlib $ZLIB_VERSION already built for $ARCH"
    return
  fi
  fetch "zlib $ZLIB_VERSION" "$ZLIB_URL" "$ZLIB_TARBALL" "$ZLIB_SHA256"
  step "Building zlib $ZLIB_VERSION for $ARCH"
  rm -rf "$ZLIB_SRC_PATH"
  mkdir -p "$ZLIB_ARCH_PATH" || error_exit "cannot create $ZLIB_ARCH_PATH"
  tar -xzf "$ZLIB_TARBALL" -C "$ZLIB_ARCH_PATH" \
    || error_exit "cannot unpack $ZLIB_TARBALL"
  # zlib's own makefile for MinGW. Only the static library is built: Git
  # links it in, so there is no zlib1.dll to ship.
  make -C "$ZLIB_SRC_PATH" -f win32/Makefile.gcc -j "$JOBS" \
    PREFIX="$CROSS" libz.a \
    || error_exit "zlib build failed"
  mkdir -p "$ZLIB_PREFIX/include" "$ZLIB_PREFIX/lib"
  cp "$ZLIB_SRC_PATH/zlib.h" "$ZLIB_SRC_PATH/zconf.h" "$ZLIB_PREFIX/include/" \
    && cp "$ZLIB_SRC_PATH/libz.a" "$ZLIB_PREFIX/lib/" \
    || error_exit "zlib install failed"
}

build_iconv() {
  if [ -f "$ICONV_PREFIX/lib/libiconv.a" ] && [ -f "$ICONV_PREFIX/include/iconv.h" ]; then
    step "libiconv $ICONV_VERSION already built for $ARCH"
    return
  fi
  fetch "libiconv $ICONV_VERSION" "$ICONV_URL" "$ICONV_TARBALL" "$ICONV_SHA256"
  step "Building libiconv $ICONV_VERSION for $ARCH"
  rm -rf "$ICONV_SRC_PATH" "$ICONV_OBJ_PATH" "$ICONV_PREFIX"
  mkdir -p "$ICONV_OBJ_PATH" || error_exit "cannot create $ICONV_OBJ_PATH"
  tar -xzf "$ICONV_TARBALL" -C "$ICONV_ARCH_PATH" \
    || error_exit "cannot unpack $ICONV_TARBALL"
  # The static library only; --disable-nls keeps it from wanting gettext for
  # the messages of the iconv program, which is built but not shipped.
  ( cd "$ICONV_OBJ_PATH" && "$ICONV_SRC_PATH/configure" \
      --host="$TRIPLET" --prefix="$ICONV_PREFIX" \
      --disable-shared --enable-static --disable-nls \
      CPPFLAGS="-D_WIN32_WINNT=$WIN32_WINNT" \
      > "$ICONV_ARCH_PATH/configure.log" 2>&1 ) \
    || error_exit "libiconv configure failed, see $ICONV_ARCH_PATH/configure.log"
  make -C "$ICONV_OBJ_PATH" -j "$JOBS" > "$ICONV_ARCH_PATH/build.log" 2>&1 \
    || error_exit "libiconv build failed, see $ICONV_ARCH_PATH/build.log"
  make -C "$ICONV_OBJ_PATH" install > "$ICONV_ARCH_PATH/install.log" 2>&1 \
    || error_exit "libiconv install failed, see $ICONV_ARCH_PATH/install.log"
}

build_expat() {
  if [ -f "$EXPAT_PREFIX/lib/libexpat.a" ] && [ -f "$EXPAT_PREFIX/include/expat.h" ]; then
    step "expat $EXPAT_VERSION already built for $ARCH"
    return
  fi
  fetch "expat $EXPAT_VERSION" "$EXPAT_URL" "$EXPAT_TARBALL" "$EXPAT_SHA256"
  step "Building expat $EXPAT_VERSION for $ARCH"
  rm -rf "$EXPAT_SRC_PATH" "$EXPAT_OBJ_PATH" "$EXPAT_PREFIX"
  mkdir -p "$EXPAT_OBJ_PATH" || error_exit "cannot create $EXPAT_OBJ_PATH"
  tar -xzf "$EXPAT_TARBALL" -C "$EXPAT_ARCH_PATH" \
    || error_exit "cannot unpack $EXPAT_TARBALL"
  # The static library only: not the xmlwf program, the tests or the
  # examples.
  ( cd "$EXPAT_OBJ_PATH" && "$EXPAT_SRC_PATH/configure" \
      --host="$TRIPLET" --prefix="$EXPAT_PREFIX" \
      --disable-shared --enable-static \
      --without-xmlwf --without-examples --without-tests --without-docbook \
      CPPFLAGS="-D_WIN32_WINNT=$WIN32_WINNT" \
      > "$EXPAT_ARCH_PATH/configure.log" 2>&1 ) \
    || error_exit "expat configure failed, see $EXPAT_ARCH_PATH/configure.log"
  make -C "$EXPAT_OBJ_PATH" -j "$JOBS" > "$EXPAT_ARCH_PATH/build.log" 2>&1 \
    || error_exit "expat build failed, see $EXPAT_ARCH_PATH/build.log"
  make -C "$EXPAT_OBJ_PATH" install > "$EXPAT_ARCH_PATH/install.log" 2>&1 \
    || error_exit "expat install failed, see $EXPAT_ARCH_PATH/install.log"
}

build_pcre2() {
  if [ -f "$PCRE2_PREFIX/lib/libpcre2-8.a" ] && [ -f "$PCRE2_PREFIX/include/pcre2.h" ]; then
    step "PCRE2 $PCRE2_VERSION already built for $ARCH"
    return
  fi
  fetch "PCRE2 $PCRE2_VERSION" "$PCRE2_URL" "$PCRE2_TARBALL" "$PCRE2_SHA256"
  step "Building PCRE2 $PCRE2_VERSION for $ARCH"
  rm -rf "$PCRE2_SRC_PATH" "$PCRE2_OBJ_PATH" "$PCRE2_PREFIX"
  mkdir -p "$PCRE2_OBJ_PATH" || error_exit "cannot create $PCRE2_OBJ_PATH"
  tar -xzf "$PCRE2_TARBALL" -C "$PCRE2_ARCH_PATH" \
    || error_exit "cannot unpack $PCRE2_TARBALL"
  # The 8-bit library only, which is the one Git uses, with the JIT
  # compiler, which Git uses when it is there.
  ( cd "$PCRE2_OBJ_PATH" && "$PCRE2_SRC_PATH/configure" \
      --host="$TRIPLET" --prefix="$PCRE2_PREFIX" \
      --disable-shared --enable-static \
      --enable-pcre2-8 --disable-pcre2-16 --disable-pcre2-32 \
      --enable-jit --disable-pcre2grep-libz --disable-pcre2grep-libbz2 \
      CPPFLAGS="-D_WIN32_WINNT=$WIN32_WINNT" \
      > "$PCRE2_ARCH_PATH/configure.log" 2>&1 ) \
    || error_exit "PCRE2 configure failed, see $PCRE2_ARCH_PATH/configure.log"
  make -C "$PCRE2_OBJ_PATH" -j "$JOBS" > "$PCRE2_ARCH_PATH/build.log" 2>&1 \
    || error_exit "PCRE2 build failed, see $PCRE2_ARCH_PATH/build.log"
  make -C "$PCRE2_OBJ_PATH" install > "$PCRE2_ARCH_PATH/install.log" 2>&1 \
    || error_exit "PCRE2 install failed, see $PCRE2_ARCH_PATH/install.log"
}

forget_linked_programs() {
  # A library Git links statically was rebuilt. Make does not know Git's
  # programs depend on it, so remove them and have them linked again.
  rm -f "$HERE"/git.exe "$HERE"/git-*.exe "$HERE"/scalar.exe \
    "$HERE"/headless-git.exe
}

build_openssl() {
  # openssl.exe is asked for as well: a build from before the program was
  # part of it also has the old configuration directory, and is redone.
  if [ -f "$OPENSSL_PREFIX/lib/libssl.a" ] && [ -f "$OPENSSL_PREFIX/lib/libcrypto.a" ] \
      && [ -f "$OPENSSL_PREFIX/bin/openssl.exe" ]; then
    step "OpenSSL $OPENSSL_VERSION already built for $ARCH"
    return
  fi
  fetch "OpenSSL $OPENSSL_VERSION" "$OPENSSL_URL" "$OPENSSL_TARBALL" "$OPENSSL_SHA256"
  step "Building OpenSSL $OPENSSL_VERSION for $ARCH"
  rm -rf "$OPENSSL_SRC_PATH" "$OPENSSL_OBJ_PATH" "$OPENSSL_PREFIX"
  mkdir -p "$OPENSSL_OBJ_PATH" || error_exit "cannot create $OPENSSL_OBJ_PATH"
  tar -xzf "$OPENSSL_TARBALL" -C "$OPENSSL_ARCH_PATH" \
    || error_exit "cannot unpack $OPENSSL_TARBALL"
  # Static libraries, with only what a TLS client needs, and the openssl
  # program. The Windows version decides which APIs OpenSSL lets itself
  # use: locks, random numbers and so on.
  ( cd "$OPENSSL_OBJ_PATH" && "$OPENSSL_SRC_PATH/Configure" "$OPENSSL_TARGET" \
      --cross-compile-prefix="$TRIPLET-" \
      --prefix="$OPENSSL_PREFIX" --libdir=lib \
      --openssldir="$OPENSSL_PREFIX/ssl" \
      no-shared no-tests no-docs no-quic no-engine no-dso no-module \
      no-async no-comp no-ssl3 no-dtls no-srp no-legacy no-uplink \
      -D_WIN32_WINNT="$WIN32_WINNT" \
      > "$OPENSSL_ARCH_PATH/configure.log" 2>&1 ) \
    || error_exit "OpenSSL configure failed, see $OPENSSL_ARCH_PATH/configure.log"
  # build_sw is the libraries and the programs. (Naming the two targets
  # for them side by side has make build both at once, in each other's way.)
  #
  # The three directories are given to make and not to Configure, which,
  # running on Linux, would take a path starting with a drive letter for a
  # relative one and put the prefix in front of it.
  make -C "$OPENSSL_OBJ_PATH" -j "$JOBS" \
      OPENSSLDIR="$OPENSSL_CONF_DIR" \
      ENGINESDIR="$OPENSSL_CONF_DIR/engines-3" \
      MODULESDIR="$OPENSSL_CONF_DIR/ossl-modules" \
      build_sw \
      > "$OPENSSL_ARCH_PATH/build.log" 2>&1 \
    || error_exit "OpenSSL build failed, see $OPENSSL_ARCH_PATH/build.log"
  make -C "$OPENSSL_OBJ_PATH" install_dev \
      > "$OPENSSL_ARCH_PATH/install.log" 2>&1 \
    || error_exit "OpenSSL install failed, see $OPENSSL_ARCH_PATH/install.log"
  # The program and its sample configuration, by hand: the install target
  # for them would also create the configuration directory, here.
  mkdir -p "$OPENSSL_PREFIX/bin" "$OPENSSL_PREFIX/ssl" \
    && cp "$OPENSSL_OBJ_PATH/apps/openssl.exe" "$OPENSSL_PREFIX/bin/" \
    && cp "$OPENSSL_SRC_PATH/apps/openssl.cnf" "$OPENSSL_PREFIX/ssl/" \
    || error_exit "OpenSSL install failed: no openssl.exe or openssl.cnf"
  # libcurl and curl.exe have the old library in them.
  rm -rf "$CURL_PREFIX"
  forget_linked_programs
}

build_curl() {
  # secure-crt.o is asked for as well: a build without it has a curl.exe
  # that does not start on Windows XP, and is redone.
  if [ -f "$CURL_PREFIX/lib/libcurl.a" ] && [ -x "$CURL_PREFIX/bin/curl-config" ] \
      && [ -f "$CURL_PREFIX/bin/curl.exe" ] && [ -f "$SECURE_CRT_OBJ" ]; then
    step "curl $CURL_VERSION already built for $ARCH"
    return
  fi
  fetch "curl $CURL_VERSION" "$CURL_URL" "$CURL_TARBALL" "$CURL_SHA256"
  step "Building curl $CURL_VERSION for $ARCH"
  rm -rf "$CURL_SRC_PATH" "$CURL_OBJ_PATH" "$CURL_PREFIX"
  mkdir -p "$CURL_OBJ_PATH" || error_exit "cannot create $CURL_OBJ_PATH"
  tar -xzf "$CURL_TARBALL" -C "$CURL_ARCH_PATH" \
    || error_exit "cannot unpack $CURL_TARBALL"
  # A static libcurl for HTTP(S), FTP(S) and IMAP, which is all Git asks of
  # it. No CA bundle is compiled in: Git passes the path at run time.
  #
  # --disable-file is not only for size. That protocol lists directories
  # with opendir(), which would come from the MinGW runtime and collide
  # with the opendir() Git defines for itself.
  #
  # The curl program is built along with the library, and shipped. It has
  # no CA bundle compiled in either; --enable-ca-search-safe makes it look
  # for curl-ca-bundle.crt in its own directory, and nowhere else. The
  # default on Windows is to search the current directory and PATH as well,
  # where a file of that name could be anybody's.
  #
  # LIBS: the system libraries the static OpenSSL needs, which configure's
  # test for OpenSSL would otherwise fail to link without.
  ( cd "$CURL_OBJ_PATH" && "$CURL_SRC_PATH/configure" \
      --host="$TRIPLET" --prefix="$CURL_PREFIX" \
      --disable-shared --enable-static \
      --with-openssl="$OPENSSL_PREFIX" --with-zlib="$ZLIB_PREFIX" \
      --without-ca-bundle --without-ca-path \
      --without-libpsl --without-zstd --without-brotli --without-nghttp2 \
      --without-libidn2 --without-winidn --without-librtmp --without-libssh2 \
      --disable-ldap --disable-ldaps --disable-rtsp --disable-dict \
      --disable-telnet --disable-tftp --disable-pop3 --disable-smtp \
      --disable-gopher --disable-mqtt --disable-smb --disable-ares \
      --disable-file --disable-unix-sockets --disable-websockets \
      --disable-manual --disable-docs --enable-ca-search-safe \
      CPPFLAGS="-D_WIN32_WINNT=$WIN32_WINNT" \
      LIBS="$OPENSSL_SYSLIBS" \
      > "$CURL_ARCH_PATH/configure.log" 2>&1 ) \
    || error_exit "curl configure failed, see $CURL_ARCH_PATH/configure.log"
  # curl calls a few of the C runtime's *_s functions, which the msvcrt.dll
  # of Windows XP does not have; a program importing one does not start
  # there. Git brings replacements for the libcurl inside it
  # (compat/win32/secure-crt.c). The curl program gets the same file, as an
  # object on its link line: CURL_LDFLAGS_BIN is a variable of curl's
  # makefile that only the program is linked with. Not through LIBS, which
  # would end up in what curl-config tells Git to link, a second time.
  "${CROSS}gcc" -O2 -Wall -D_WIN32_WINNT="$WIN32_WINNT" \
      -c "$SECURE_CRT_SRC" -o "$SECURE_CRT_OBJ" \
    || error_exit "cannot compile $SECURE_CRT_SRC"
  make -C "$CURL_OBJ_PATH" -j "$JOBS" CURL_LDFLAGS_BIN="$SECURE_CRT_OBJ" \
      > "$CURL_ARCH_PATH/build.log" 2>&1 \
    || error_exit "curl build failed, see $CURL_ARCH_PATH/build.log"
  make -C "$CURL_OBJ_PATH" install CURL_LDFLAGS_BIN="$SECURE_CRT_OBJ" \
      > "$CURL_ARCH_PATH/install.log" 2>&1 \
    || error_exit "curl install failed, see $CURL_ARCH_PATH/install.log"
  forget_linked_programs
}

build_git() {
  local stamp="$OUT_PATH/last-arch" last=""
  # Both architectures build in the source tree, one at a time. Make does
  # rebuild the objects when the compiler changes, but a resource file left
  # from the other architecture has been seen to reach the linker; so start
  # from clean whenever the architecture is not the one built last.
  [ -f "$stamp" ] && last=$(cat "$stamp")
  if [ "$last" != "$ARCH" ]; then
    step "Cleaning Git's build products (last build: ${last:-unknown})"
    git_make clean > /dev/null || error_exit "make clean failed"
  fi
  mkdir -p "$OUT_PATH" && printf '%s\n' "$ARCH" > "$stamp" \
    || error_exit "cannot write $stamp"
  step "Building Git for $ARCH"
  git_make -j "$JOBS" all || error_exit "Git build failed"

  # The helper that keeps passwords in the Windows credential store. It is
  # not part of Git's own build: one source file in contrib. Compiled here
  # and not by the makefile next to it, because it needs a second file: it
  # too calls *_s functions that Windows XP lacks (see build_curl).
  step "Building git-credential-wincred for $ARCH"
  "${CROSS}gcc" -g -O2 -Wall -D_WIN32_WINNT="$WIN32_WINNT" \
      "$WINCRED_PATH/git-credential-wincred.c" "$SECURE_CRT_SRC" \
      -o "$WINCRED_PATH/git-credential-wincred.exe" \
    || error_exit "git-credential-wincred build failed"
}

build_docs() {
  # The manual pages as HTML, which is what "git help <command>" opens on
  # Windows. The same for both architectures; make only redoes what changed.
  command -v asciidoc > /dev/null 2>&1 \
    || error_exit "asciidoc is needed to build the documentation"
  step "Building the HTML documentation"
  make -C "$HERE/Documentation" -j "$JOBS" html > "$OUT_PATH/doc-html.log" 2>&1 \
    || error_exit "documentation build failed, see $OUT_PATH/doc-html.log"
}

crlf_copy() {
  # crlf_copy <from> <to>: cmd.exe wants its batch files with CRLF line
  # ends, whatever the checkout has.
  sed -e 's/\r$//' -e 's/$/\r/' "$1" > "$2" || error_exit "cannot write $2"
}

package_git() {
  local version zip prefix f name sum bad
  prefix="$STAGE_PATH/$PREFIX_NAME"
  step "Staging install in $STAGE_PATH"
  rm -rf "$STAGE_PATH"
  mkdir -p "$STAGE_PATH" || error_exit "cannot create $STAGE_PATH"
  git_make DESTDIR="$STAGE_PATH" install > "$OUT_PATH/install-$ARCH.log" 2>&1 \
    || error_exit "make install failed, see $OUT_PATH/install-$ARCH.log"
  [ -f "$prefix/bin/git.exe" ] \
    || error_exit "no $PREFIX_NAME/bin/git.exe in the staged install"

  # The HTML documentation, into share/doc/git-doc, over that of 2.10.
  git_make DESTDIR="$STAGE_PATH" install-html \
      >> "$OUT_PATH/install-$ARCH.log" 2>&1 \
    || error_exit "installing the documentation failed, see $OUT_PATH/install-$ARCH.log"
  [ -f "$prefix/share/doc/git-doc/git-switch.html" ] \
    || error_exit "no share/doc/git-doc/git-switch.html in the staged install"

  cp "$WINCRED_PATH/git-credential-wincred.exe" "$prefix/libexec/git-core/" \
    || error_exit "cannot install git-credential-wincred.exe"

  # curl and openssl, the programs, in place of the ones 2.10 has in the
  # same directory. Both are linked statically, so the DLLs the old ones
  # needed can go (delete-list.txt). curl's CA bundle goes next to it, under
  # the name it looks for; openssl's sample configuration where 2.10 had
  # its own, for whoever passes it with -config or OPENSSL_CONF.
  fetch "CA certificates ($CACERT_DATE)" "$CACERT_URL" "$CACERT_FILE" "$CACERT_SHA256"
  mkdir -p "$prefix/ssl" \
    && cp "$CURL_PREFIX/bin/curl.exe" "$OPENSSL_PREFIX/bin/openssl.exe" \
          "$prefix/bin/" \
    && cp "$CACERT_FILE" "$prefix/bin/curl-ca-bundle.crt" \
    && cp "$OPENSSL_PREFIX/ssl/openssl.cnf" "$prefix/ssl/openssl.cnf" \
    || error_exit "cannot install curl.exe and openssl.exe"

  # With NO_PERL and NO_PYTHON, the commands written in those languages are
  # installed as stubs that only print an error. Leave them out: the install
  # being updated has working, if old, versions of them, and its own perl.
  grep -rl --null 'git was built without support for' "$prefix/bin" \
      "$prefix/libexec/git-core" | xargs -0 -r rm -f \
    || error_exit "cannot remove the stub scripts"

  # Completion and the prompt function for bash. Git's Makefile does not
  # install these; the shell profile of Git for Windows loads them from here.
  mkdir -p "$prefix/share/git/completion" \
    && cp "$HERE/contrib/completion/git-completion.bash" \
          "$HERE/contrib/completion/git-prompt.sh" \
          "$prefix/share/git/completion/" \
    || error_exit "cannot install the completion scripts"

  # The icon the Start menu shortcuts of Git for Windows 2.10 point at. Its
  # installer creates the shortcuts but leaves the file out, so they show up
  # without an icon. This one is what git-bash.exe 2.10 carries in its
  # resources, so Windows XP is known to draw it: the sizes it uses are plain
  # bitmaps. The icon in today's Git for Windows stores its small sizes as
  # PNG, which needs Vista.
  cp "$VENDOR_PATH/git-for-windows.ico" "$prefix/share/git/" \
    || error_exit "cannot install git-for-windows.ico"

  # The CA bundle, where http.c looks for it by default -- and where Git for
  # Windows 2.10 kept its own, since that install's configuration may name
  # the old path in http.sslCAInfo.
  for f in etc/ssl/certs ssl/certs; do
    mkdir -p "$prefix/$f" && cp "$CACERT_FILE" "$prefix/$f/ca-bundle.crt" \
      || error_exit "cannot install the CA bundle"
  done

  # The build keeps debug information (-g); the installed copies do not.
  # Before the PuTTY tools are added: those stay exactly as published.
  find "$STAGE_PATH" -name '*.exe' -exec "${CROSS}strip" {} + \
    || error_exit "strip failed"

  # Nothing built here may import one of the C runtime's *_s functions:
  # Windows XP's msvcrt.dll has none, and refuses to start such a program.
  # (Before the prebuilt programs are added, which are not ours to check.)
  bad=$(find "$STAGE_PATH" -name '*.exe' | sort | while IFS= read -r f; do
      "${CROSS}objdump" -p "$f" \
        | awk -v f="${f#"$STAGE_PATH"/}" \
            '/^\t/ && $NF ~ /^[_a-z0-9]+_s$/ { print "  " f ": " $NF }'
    done)
  [ -z "$bad" ] || error_exit "programs that would not start on Windows XP:
$bad"

  for name in plink pageant puttygen; do
    case "$name" in
      plink) sum="$PUTTY_PLINK_SHA256" ;;
      pageant) sum="$PUTTY_PAGEANT_SHA256" ;;
      puttygen) sum="$PUTTY_PUTTYGEN_SHA256" ;;
    esac
    fetch "PuTTY $PUTTY_VERSION $name.exe" "$PUTTY_URL/$name.exe" \
      "$PUTTY_DL_PATH/$name.exe" "$sum"
    cp "$PUTTY_DL_PATH/$name.exe" "$prefix/bin/" \
      || error_exit "cannot install $name.exe"
  done
  mkdir -p "$prefix/share/licenses/putty" \
    && cp "$VENDOR_PATH/putty/LICENCE" "$prefix/share/licenses/putty/" \
    || error_exit "cannot install the PuTTY licence"

  # GnuPG, in a directory of its own next to mingw32: it finds its parts
  # relative to its bin directory, and its DLLs (a zlib1.dll among them)
  # must not replace those of the same name in mingw32/bin. The installer
  # is an NSIS archive, which 7z unpacks. Left out: the translations, the
  # headers and import libraries, and the uninstaller.
  command -v 7z > /dev/null 2>&1 || error_exit "7z is needed to unpack GnuPG"
  fetch "GnuPG $GNUPG_VERSION" "$GNUPG_URL" "$GNUPG_DL_PATH/$GNUPG_FILE" \
    "$GNUPG_SHA256"
  rm -rf "$GNUPG_DL_PATH/unpacked"
  7z x -y -o"$GNUPG_DL_PATH/unpacked" "$GNUPG_DL_PATH/$GNUPG_FILE" \
    > "$GNUPG_DL_PATH/unpack.log" 2>&1 \
    || error_exit "cannot unpack GnuPG, see $GNUPG_DL_PATH/unpack.log"
  [ -f "$GNUPG_DL_PATH/unpacked/bin/gpg.exe" ] \
    || error_exit "no bin/gpg.exe in the unpacked GnuPG installer"
  mkdir -p "$STAGE_PATH/gnupg/bin" "$STAGE_PATH/gnupg/share" \
    && cp "$GNUPG_DL_PATH/unpacked/bin/"*.exe \
          "$GNUPG_DL_PATH/unpacked/bin/"*.dll "$STAGE_PATH/gnupg/bin/" \
    && cp -r "$GNUPG_DL_PATH/unpacked/share/gnupg" \
             "$GNUPG_DL_PATH/unpacked/share/doc" "$STAGE_PATH/gnupg/share/" \
    && cp "$GNUPG_DL_PATH/unpacked/README.txt" "$STAGE_PATH/gnupg/" \
    || error_exit "cannot install GnuPG"

  # The installer, next to the directories it copies.
  crlf_copy "$VENDOR_PATH/install.bat" "$STAGE_PATH/install.bat"
  crlf_copy "$VENDOR_PATH/delete-list.txt" "$STAGE_PATH/delete-list.txt"
  crlf_copy "$VENDOR_PATH/use_new_tools.bat" "$STAGE_PATH/use_new_tools.bat"
  # The smoke test, to run from Git Bash once installed. A shell script:
  # it keeps its LF line ends.
  cp "$VENDOR_PATH/git_legacy_test.sh" "$STAGE_PATH/" \
    || error_exit "cannot stage git_legacy_test.sh"
  # For Notepad, which is what opens it on Windows XP.
  crlf_copy "$VENDOR_PATH/README.txt" "$STAGE_PATH/README.txt"

  version=$(sed -n 's/^GIT_VERSION = //p' "$HERE/GIT-VERSION-FILE")
  [ -n "$version" ] || error_exit "cannot read the version from GIT-VERSION-FILE"
  zip="$OUT_PATH/git-legacy-$version-$ARCH.zip"

  step "Packaging $zip"
  rm -f "$zip"
  # make install hard-links the copies of git.exe; zip stores each one in
  # full, which is what a plain unzip on Windows needs anyway.
  ( cd "$STAGE_PATH" \
      && zip -qr "$zip" README.txt install.bat delete-list.txt \
           use_new_tools.bat git_legacy_test.sh \
           "$PREFIX_NAME" gnupg ) \
    || error_exit "zip failed"
  printf '%s\n' "$zip"
}

clean_all() {
  step "Cleaning $ARCH"
  # Git first: its Makefile asks curl-config what to link.
  if [ -x "$CURL_PREFIX/bin/curl-config" ]; then
    git_make clean > /dev/null || error_exit "make clean failed"
  fi
  rm -f "$WINCRED_PATH/git-credential-wincred.exe"
  rm -rf "$ZLIB_ARCH_PATH" "$ICONV_ARCH_PATH" "$EXPAT_ARCH_PATH" \
    "$PCRE2_ARCH_PATH" "$OPENSSL_ARCH_PATH" \
    "$CURL_ARCH_PATH" "$STAGE_PATH"
}

[ -f "$HERE/config.mak" ] && error_exit \
  "config.mak exists and would override this script's settings; remove it"

find_toolchain

if [ "$DO_CLEAN" -eq 1 ]; then
  clean_all
  exit 0
fi

build_zlib
build_iconv
build_expat
build_pcre2
build_openssl
build_curl
build_git
if [ "$DO_PACKAGE" -eq 1 ]; then
  build_docs
  package_git
fi

step "Done"
