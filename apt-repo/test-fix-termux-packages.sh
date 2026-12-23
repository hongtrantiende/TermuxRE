#!/usr/bin/env bash
# Tests the functions that fix-termux-packages.sh adds to the termux-packages build scripts, in a
# small fake checkout under a temporary directory. Needs ar, tar and xz, no network.
#
# Usage: apt-repo/test-fix-termux-packages.sh

# The same options as build-package.sh, which the functions run in.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
exists() { local f; for f in "$@"; do [ -e "$f" ] || fail "$f was removed"; done; }
gone() { local f; for f in "$@"; do [ ! -e "$f" ] || fail "$f was not removed"; done; }

### A checkout with what fix-termux-packages.sh changes
CHECKOUT="$WORK/termux-packages"
mkdir -p "$CHECKOUT"/scripts/build "$CHECKOUT"/packages/{command-not-found,termux-tools,libfoo,bar}
printf '\tmv -f "${BOOTSTRAP_TMPDIR}/bootstrap-${1}.zip" "$TERMUX_PACKAGES_DIRECTORY/"\n' \
	> "$CHECKOUT/scripts/build-bootstraps.sh"
: > "$CHECKOUT/packages/command-not-found/build.sh"
echo 'TERMUX_PKG_VERSION=1' > "$CHECKOUT/packages/termux-tools/build.sh"
: > "$CHECKOUT/packages/libfoo/build.sh"
: > "$CHECKOUT/packages/libfoo/foo-tools.subpackage.sh"
: > "$CHECKOUT/packages/bar/build.sh"
echo 'termux_check_package_in_building_packages_list() { [[ " $BUILDING " == *" $1 "* ]]; }' \
	> "$CHECKOUT/build-package.sh"
# Succeeds only for the URL in $AVAILABLE.
cat > "$CHECKOUT/scripts/build/termux_download.sh" <<'EOF'
termux_download() {
	echo "$1" >> "$TRIED"
	[ "$1" = "$AVAILABLE" ] && echo "$1" > "$2"
}
EOF
cat > "$CHECKOUT/scripts/build/termux_step_get_dependencies.sh" <<'EOF'
termux_step_get_dependencies() {
	[ -z "${PKG:-}" ] || termux_download_deb_pac $PKG $DEP_ARCH $DEP_VERSION
}
EOF
# Fails, like a package that the repository doesn't have, unless $PUBLISHED names it.
cat > "$CHECKOUT/scripts/build/termux_download_deb_pac.sh" <<'EOF'
termux_download_deb_pac() {
	[[ " $PUBLISHED " == *" $1 "* ]]
}
EOF
"$REPO/fix-termux-packages.sh" "$CHECKOUT" > /dev/null

cd "$CHECKOUT"
# shellcheck source=/dev/null
source build-package.sh
for f in termux_download termux_step_get_dependencies termux_download_deb_pac; do source "scripts/build/$f.sh"; done

### Source download fallbacks
TRIED="$WORK/tried"
SHA256="$(printf 'x' | sha256sum | cut -d' ' -f1)"
AVAILABLE=https://web.mit.edu/kerberos/dist/krb5/1.22/krb5-1.22.5.tar.gz
: > "$TRIED"
termux_download https://kerberos.org/dist/krb5/1.22/krb5-1.22.5.tar.gz "$WORK/krb5.tar.gz" "$SHA256" > /dev/null || \
	fail "kerberos.org has no fallback"
[ "$(cat "$WORK/krb5.tar.gz")" = "$AVAILABLE" ] || fail "wrong kerberos.org fallback"
# Without a checksum to verify the file there is none.
: > "$TRIED"
! termux_download https://kerberos.org/dist/krb5/1.22/krb5-1.22.5.tar.gz "$WORK/krb5.tar.gz" SKIP_CHECKSUM > /dev/null || \
	fail "fallback without a checksum"
[ "$(wc -l < "$TRIED")" -eq 1 ] || fail "fallback tried without a checksum"
echo "ok: download fallbacks"

### Needed subpackages that the repository doesn't have
TERMUX_ARCH=aarch64
TERMUX_PREFIX="$WORK/prefix"
TERMUX_COMMON_CACHEDIR="$WORK/cache"
TERMUX_OUTPUT_DIR="$WORK/output"
TERMUX_BUILT_PACKAGES_DIRECTORY="$WORK/built"
TERMUX_PACKAGES_DIRECTORIES=(packages)
TERMUX_PKG_DEPENDS="bar"
MARKER="$TERMUX_BUILT_PACKAGES_DIRECTORY/libfoo"
LIB="$TERMUX_PREFIX/lib/libfoo.so" HEADER="$TERMUX_PREFIX/include/foo.h" OTHER="$TERMUX_PREFIX/lib/libbar.so"

# A .deb in the download cache: <architecture directory> <file name> <file>...
make_deb() {
	local dir="$TERMUX_COMMON_CACHEDIR-$1" name="$2" tree="$WORK/tree" file
	shift 2
	rm -rf "$tree"; mkdir -p "$tree" "$dir"
	for file in "$@"; do mkdir -p "$tree$(dirname "$file")"; echo x > "$tree$file"; done
	tar -C "$tree" -cJf "$tree/data.tar.xz" ".$WORK"
	(cd "$tree" && ar rc "$dir/$name" data.tar.xz)
}

# libfoo, downloaded and extracted like termux_step_get_dependencies does.
setup() {
	rm -rf "$TERMUX_PREFIX" "$TERMUX_OUTPUT_DIR" "$TERMUX_BUILT_PACKAGES_DIRECTORY" "$TERMUX_COMMON_CACHEDIR"-*
	mkdir -p "$TERMUX_PREFIX"/{lib,include} "$TERMUX_OUTPUT_DIR" "$TERMUX_BUILT_PACKAGES_DIRECTORY"
	make_deb aarch64 libfoo_1.0_aarch64.deb "$LIB" "$HEADER"
	echo x | tee "$LIB" "$HEADER" "$OTHER" > /dev/null
	echo 1.0 > "$MARKER"
	PUBLISHED="libfoo" BUILDING="" TERMUX_PKG_BUILD_DEPENDS="bar, libfoo-static (>= 1.0)"
}

# What termux_step_get_dependencies does with a dependency that can't be downloaded.
missing() {
	if termux_download_deb_pac "$1" aarch64 1.0 > "$WORK/log"; then fail "$1 was downloaded"; fi
}
untouched() { exists "$LIB" "$HEADER" "$OTHER" "$MARKER"; }

setup; missing libfoo-static
gone "$LIB" "$HEADER" "$MARKER"; exists "$OTHER"
grep -q 'building libfoo from source' "$WORK/log" || fail "no message"

# A subpackage with a .subpackage.sh file, named in TERMUX_PKG_DEPENDS, with another one of the
# same package downloaded too.
setup; TERMUX_PKG_BUILD_DEPENDS="" TERMUX_PKG_DEPENDS="bar | baz, foo-tools"
make_deb all libfoo-static_1.0_all.deb "$TERMUX_PREFIX/lib/libfoo.a"
echo x > "$TERMUX_PREFIX/lib/libfoo.a"
echo 1.0 > "$TERMUX_BUILT_PACKAGES_DIRECTORY/libfoo-static"
missing foo-tools
gone "$LIB" "$HEADER" "$MARKER" "$TERMUX_PREFIX/lib/libfoo.a" "$TERMUX_BUILT_PACKAGES_DIRECTORY/libfoo-static"
exists "$OTHER"
TERMUX_PKG_DEPENDS="bar"

# Not named by the package being built.
setup; missing foo-tools; untouched
# A package, not a subpackage.
setup; missing bar; untouched
# Already built from source.
setup; : > "$TERMUX_OUTPUT_DIR/libfoo_1.0_aarch64.deb"; missing libfoo-static; untouched
# In a dependency cycle.
setup; BUILDING="packages/libfoo"; missing libfoo-static; untouched
# The repository has it.
setup; PUBLISHED="libfoo libfoo-static"
termux_download_deb_pac libfoo-static aarch64 1.0 || fail "download of a published package failed"
untouched
echo "ok: needed subpackages are built from source"

### CMake import files with missing files
setup
CMAKE_DIR="$TERMUX_PREFIX/lib/cmake/foo"
mkdir -p "$CMAKE_DIR" "$TERMUX_PREFIX/share"
cat > "$CMAKE_DIR/fooTargets-release.cmake" <<EOF
list(APPEND _cmake_import_check_targets foo::foo )
list(APPEND _cmake_import_check_files_for_foo::foo "\${_IMPORT_PREFIX}/lib/libfoo.so" )
list(APPEND _cmake_import_check_targets foo::foo_static )
list(APPEND _cmake_import_check_files_for_foo::foo_static "\${_IMPORT_PREFIX}/lib/libfoo.a" )
list(APPEND _cmake_import_check_targets foo.two )
list(APPEND _cmake_import_check_files_for_foo.two "$LIB" "$TERMUX_PREFIX/bin/foo" )
list(APPEND _cmake_import_check_targets fooxtwo )
list(APPEND _cmake_import_check_files_for_fooxtwo "\${_IMPORT_PREFIX}/lib/libfoo.so" )
EOF
termux_step_get_dependencies > "$WORK/log"
checked="$(sed -n 's/^list(APPEND _cmake_import_check_targets \(.*\) )$/\1/p' "$CMAKE_DIR/fooTargets-release.cmake" | tr '\n' ' ')"
[ "$checked" = "foo::foo fooxtwo " ] || fail "checked targets are '$checked'"
[ "$(grep -c 'not checking' "$WORK/log")" -eq 2 ] || fail "unexpected messages: $(cat "$WORK/log")"
# Nothing to check in a prefix without CMake files.
rm -rf "$TERMUX_PREFIX"
termux_step_get_dependencies
echo "ok: CMake import files don't check missing files"
