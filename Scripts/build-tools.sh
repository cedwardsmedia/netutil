#!/bin/bash
#
# Builds the command-line tools that macOS doesn't provide: finger and nmap.
# Results go to ThirdParty/.build/out and are reused until an input changes.
#
# Xcode runs this through embed-tools.sh. To run it by hand:
#   Scripts/build-tools.sh                 both architectures
#   ARCHS=arm64 Scripts/build-tools.sh     one architecture
#
# Must work with the bash 3.2 that ships with macOS.

set -euo pipefail

NMAP_VERSION=7.993
NMAP_SHA256=270e55f04915bfcecb5db8feb959d4c5ba86a48c094520a4f1c07571e1c79c59
NMAP_URL="https://nmap.org/dist/nmap-${NMAP_VERSION}.tar.bz2"
NMAP_DATA="nmap-services nmap-service-probes nmap-protocols nmap-rpc"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$ROOT/ThirdParty/.build"
OUT="$WORK/out"
ARCHS="${ARCHS:-arm64 x86_64}"
MIN_MACOS="${MACOSX_DEPLOYMENT_TARGET:-14.0}"

# Xcode exports many build settings that confuse configure scripts, so start
# again with a clean environment.
if [ -z "${NETUTIL_CLEAN_ENV:-}" ]; then
    exec env -i NETUTIL_CLEAN_ENV=1 HOME="$HOME" TMPDIR="${TMPDIR:-/tmp}" \
        PATH="${NETUTIL_TOOL_PATH:-/usr/bin:/bin:/usr/sbin:/sbin}" \
        DEVELOPER_DIR="${DEVELOPER_DIR:-$(xcode-select -p)}" \
        ARCHS="$ARCHS" MACOSX_DEPLOYMENT_TARGET="$MIN_MACOS" \
        /bin/bash "$0" "$@"
fi

# A configure script fails in confusing ways when the path contains a space.
case "$ROOT" in
    *[[:space:]]*) echo "error: move the project to a folder whose path has no spaces: $ROOT" >&2; exit 1 ;;
esac

mkdir -p "$WORK" "$OUT/bin" "$OUT/nmap" "$OUT/licenses"

# The stamp's first line identifies the inputs; the second lists the
# architectures built. A build for both also satisfies a request for one.
INPUTS="$(cat "$0" "$ROOT"/ThirdParty/finger/*.[ch] "$ROOT"/ThirdParty/finger/compat/utmp.h | shasum -a 256 | cut -d' ' -f1) $MIN_MACOS"
if [ -f "$OUT/stamp" ] && [ "$(sed -n 1p "$OUT/stamp")" = "$INPUTS" ]; then
    missing=""
    for arch in $ARCHS; do
        case " $(sed -n 2p "$OUT/stamp") " in *" $arch "*) ;; *) missing=1 ;; esac
    done
    if [ -z "$missing" ]; then
        echo "Bundled tools are up to date."
        exit 0
    fi
fi
rm -f "$OUT/stamp"

SDK="$(xcrun --sdk macosx --show-sdk-path)"
CLANG="$(xcrun --sdk macosx --find clang)"
CLANGXX="$(xcrun --sdk macosx --find clang++)"
CPUS="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"
ARCH_COUNT="$(echo $ARCHS | wc -w)"
JOBS=$(( CPUS / ARCH_COUNT )); [ "$JOBS" -ge 1 ] || JOBS=1

fetch_nmap() {
    local tarball="$WORK/nmap-$NMAP_VERSION.tar.bz2"
    if [ ! -f "$tarball" ]; then
        echo "Downloading nmap $NMAP_VERSION"
        curl --fail --location --silent --show-error --retry 3 -o "$tarball.part" "$NMAP_URL"
        mv "$tarball.part" "$tarball"
    fi
    if ! echo "$NMAP_SHA256  $tarball" | shasum -a 256 -c - >/dev/null; then
        rm -f "$tarball"
        echo "error: nmap $NMAP_VERSION doesn't match its expected checksum" >&2
        exit 1
    fi
}

build_arch() {
    local arch="$1"
    local dir="$WORK/$arch"
    local flags="-arch $arch -isysroot $SDK -mmacosx-version-min=$MIN_MACOS"
    # The libraries inside nmap pick their macOS settings from the Darwin
    # version. Darwin 23 is macOS 14, the oldest version the app supports.
    local host="$arch-apple-darwin23.0.0"
    [ "$arch" = arm64 ] && host="aarch64-apple-darwin23.0.0"

    rm -rf "$dir"
    mkdir -p "$dir"

    "$CLANG" $flags -Os -w '-D__FBSDID(x)=' -I"$ROOT/ThirdParty/finger/compat" -o "$dir/finger" "$ROOT"/ThirdParty/finger/*.c

    tar -xjf "$WORK/nmap-$NMAP_VERSION.tar.bz2" -C "$dir"
    cd "$dir/nmap-$NMAP_VERSION"
    # --build differs from --host so configure never tries to run what it
    # compiles; that makes Intel and Apple silicon builds behave the same.
    # Scripting (Lua), OpenSSL and SSH support are left out: the app doesn't
    # use them and each would add another library to ship. Static libraries
    # keep nmap self-contained. By default libpcap builds for both architectures
    # at once; --disable-universal makes it build only the one asked for.
    ./configure --build=none-apple-darwin --host="$host" \
        CC="$CLANG $flags" CXX="$CLANGXX $flags" CFLAGS="-O2 -w" CXXFLAGS="-O2 -w" \
        --disable-shared --enable-static --disable-universal \
        --without-zenmap --without-ndiff --without-nping --without-ncat \
        --without-liblua --without-openssl --without-libssh2 \
        --with-libpcap=included --with-libpcre=included --with-libz=included \
        --with-libdnet=included --with-liblinear=included
    make -j"$JOBS" nmap
    cp nmap "$dir/nmap"
}

fetch_nmap

pids=""
for arch in $ARCHS; do
    echo "Building finger and nmap for $arch (log: ThirdParty/.build/$arch.log)"
    ( build_arch "$arch" ) >"$WORK/$arch.log" 2>&1 &
    pids="$pids $!:$arch"
done
failed=""
for entry in $pids; do
    wait "${entry%%:*}" || failed="$failed ${entry##*:}"
done
if [ -n "$failed" ]; then
    for arch in $failed; do
        echo "error: building the bundled tools for $arch failed. Last lines of ThirdParty/.build/$arch.log:" >&2
        tail -n 25 "$WORK/$arch.log" >&2
    done
    exit 1
fi

for tool in finger nmap; do
    inputs=""
    for arch in $ARCHS; do inputs="$inputs $WORK/$arch/$tool"; done
    xcrun lipo -create $inputs -output "$OUT/bin/$tool"
    xcrun strip -x "$OUT/bin/$tool"
    chmod 755 "$OUT/bin/$tool"
done

first_arch="${ARCHS%% *}"
nmap_src="$WORK/$first_arch/nmap-$NMAP_VERSION"
for file in $NMAP_DATA; do cp "$nmap_src/$file" "$OUT/nmap/"; done
cp "$nmap_src/LICENSE" "$OUT/licenses/nmap.txt"
sed -n '1,/\*\//p' "$ROOT/ThirdParty/finger/finger.c" >"$OUT/licenses/finger.txt"

for arch in $ARCHS; do rm -rf "$WORK/$arch"; done
printf '%s\n%s\n' "$INPUTS" "$ARCHS" >"$OUT/stamp"
echo "Built finger and nmap $NMAP_VERSION for: $ARCHS"
