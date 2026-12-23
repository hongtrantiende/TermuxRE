#!/usr/bin/env bash
# Works around problems of termux-packages builds on GitHub Actions runners, in a termux-packages
# checkout. Used by the Build bootstraps and Build packages workflows for any package name.
#
# - scripts/build-bootstraps.sh builds packages by name, and some of its names are now
#   subpackages, like bzip2 of libbz2, which build-package.sh can't build by name. They are
#   replaced by the package that builds them; their .deb files end up in output/ like before.
# - The Docker container of termux-packages may only write to output/ of the checkout (its
#   restricted AppArmor profile), but build-bootstraps.sh moves the bootstrap archives to the
#   checkout itself and ignores that this fails. They are moved to output/ instead, and a
#   failure fails the build.
# - Source downloads that fail are tried from a second place, and only used if they have exactly
#   the checksum the package expects:
#   - git.kernel.org often times out from GitHub Actions runners, for example for the dash
#     sources. Its snapshots are `git archive | gzip -n` of a tag, so termux_download makes them
#     from the kernel.googlesource.com mirror of the repository instead.
#   - downloads.apache.org only has the newest releases, older ones move to archive.apache.org,
#     for example apr-util 1.6.5, a build dependency of git.
#   - invisible-mirror.net returns a small web page instead of the file, for example for the
#     dialog sources that termux-tools needs. invisible-island.net is the site it mirrors.
#   - xorg.freedesktop.org sometimes can't be reached from GitHub Actions runners, for example
#     for util-macros. www.x.org has the same files on another host.
#   - kerberos.org often can't be reached from GitHub Actions runners, for example for krb5, which
#     openssh, rsync and dnsutils need. web.mit.edu has the same files.
# - termux-tools' configure takes the app package name and paths from environment variables
#   that termux-packages doesn't export, and falls back to com.termux, so pkg, login and other
#   scripts used /data/data/com.termux paths (only their shebangs were fixed). They are exported
#   for it now.
# - command-not-found builds its database from the Contents-<arch>.gz files of the repositories
#   in repo.json, of which it only uses files under the build's own prefix, and it needs the
#   official repository names. It now uses the file list of the repository in
#   TERMUX_RE_COMMAND_NOT_FOUND_REPO, which patch-termux-packages.sh sets to the Termux RE
#   repository, so it only suggests packages that can be installed. Without it, or if that
#   repository has no file list yet, it uses the official main repository's file list with the
#   prefix replaced by the build's prefix, so it suggests the same packages as Termux. The root
#   and x11 lists are empty, since those repositories don't exist for other package names.
# - Libtool archives (.la) of downloaded dependencies can name .la files that weren't downloaded:
#   a package with a static library gets its .la files moved to a -static subpackage, which isn't
#   a dependency, but a package without one keeps its .la file, which names the .la files of the
#   libraries it links to. libxrender's libXrender.la names libX11.la of libx11-static, so
#   building libxft (for git through tk) failed with "libX11.la is not a valid libtool archive".
#   After the dependencies are installed, a missing .la file named in another one is replaced by
#   the -l flag of its library, which is all that libtool needs from it.
# - The repository only has the packages that were asked for and their runtime dependencies, not
#   the other subpackages of a package, like -static or -tools ones. When it has a package but not
#   one of its subpackages, build-package.sh -I downloads the package, which marks it as built, and
#   then skips building it for the subpackage, so the subpackage's files stay missing: libheif
#   (for w3m and php) needs libaom-static, and CMake stopped at "libaom.a does not exist".
#   - When the package being built depends on a subpackage that can't be downloaded, its
#     package's downloaded files are removed, and it is built from source instead.
#   - CMake import files check that every file of a package's targets exists, including those of
#     subpackages that nothing asked for, like aomenc of aom-tools. After the dependencies are
#     installed, targets with missing files are no longer checked, so only a build that uses
#     such a file fails.
# - maturin 1.17.0 (2026-12-22) picks the build machine's Python instead of the cross Python of
#   termux-packages, so Rust Python modules like python-cryptography failed with "is not a valid
#   python interpreter" and an x86_64 Linux target. Packages that install maturin for the cross
#   build without a version get maturin < 1.17, the last one that worked. Remove this once
#   termux-packages pins or adapts to a newer maturin.
#
# Usage: fix-termux-packages.sh <termux-packages dir>

set -euo pipefail

if [ $# -ne 1 ]; then
	echo "Usage: $0 <termux-packages dir>" >&2
	exit 1
fi
cd "$1"

fail() { echo "fix-termux-packages.sh: $*" >&2; exit 1; }

### Subpackages in the bootstrap package list
BOOTSTRAPS=scripts/build-bootstraps.sh
for name in $(grep -oP '^\s*PACKAGES\+=\("\K[a-z0-9][a-z0-9+._-]*(?="\))' "$BOOTSTRAPS" | sort -u); do
	[ -f "packages/$name/build.sh" ] && continue
	subpackage="$(compgen -G "packages/*/$name.subpackage.sh" | head -n 1 || true)"
	[ -n "$subpackage" ] || fail "'$name' in $BOOTSTRAPS is neither a package nor a subpackage"
	parent="$(basename "$(dirname "$subpackage")")"
	sed -i -E "s/^(\s*)PACKAGES\+=\(\"$name\"\)/\1PACKAGES+=(\"$parent\") # Termux RE: builds the $name subpackage/" "$BOOTSTRAPS"
	echo "Bootstrap package $name is built through $parent"
done

### Bootstrap archives in output/
MOVE='	mv -f "${BOOTSTRAP_TMPDIR}/bootstrap-${1}.zip" "$TERMUX_PACKAGES_DIRECTORY/"'
grep -qxF "$MOVE" "$BOOTSTRAPS" || fail "build-bootstraps.sh no longer moves the archives to the checkout"
sed -i "s|^\tmv -f \"\${BOOTSTRAP_TMPDIR}/bootstrap-\${1}.zip\" \"\$TERMUX_PACKAGES_DIRECTORY/\"\$|\tmv -f \"\${BOOTSTRAP_TMPDIR}/bootstrap-\${1}.zip\" \"\$TERMUX_BUILT_DEBS_DIRECTORY/\" \|\| return 1 # Termux RE: output/ is writable in Docker|" "$BOOTSTRAPS"
grep -qF '"$TERMUX_BUILT_DEBS_DIRECTORY/" || return 1 # Termux RE' "$BOOTSTRAPS" || fail "Failed to change where build-bootstraps.sh puts the archives"
echo "Bootstrap archives are written to output/"

### Source download fallbacks
DOWNLOAD=scripts/build/termux_download.sh
grep -q '^termux_download() {' "$DOWNLOAD" || fail "termux_download not found in $DOWNLOAD"
grep -q 'termux_re_upstream_termux_download' "$DOWNLOAD" && fail "$DOWNLOAD is already patched"
cat >> "$DOWNLOAD" <<'EOF'

# Termux RE: added by apt-repo/fix-termux-packages.sh of the Termux RE app repository.
# Sources that can't be downloaded are tried from a second place, see there.
eval "termux_re_upstream_$(declare -f termux_download)"
termux_download() {
	termux_re_upstream_termux_download "$@" && return 0
	local status=$? url="$1" destination="$2" checksum="${3:-}"
	local alternative=""
	if [[ "$url" =~ ^https://(downloads|www)\.apache\.org/(dist/)?(.+)$ ]]; then
		alternative="https://archive.apache.org/dist/${BASH_REMATCH[3]}"
	elif [[ "$url" =~ ^https://invisible-mirror\.net/archives/(.+)$ ]]; then
		alternative="https://invisible-island.net/archives/${BASH_REMATCH[1]}"
	elif [[ "$url" =~ ^https://xorg\.freedesktop\.org/(releases|archive)/(.+)$ ]]; then
		alternative="https://www.x.org/${BASH_REMATCH[1]}/${BASH_REMATCH[2]}"
	elif [[ "$url" =~ ^https://kerberos\.org/dist/(.+)$ ]]; then
		alternative="https://web.mit.edu/kerberos/dist/${BASH_REMATCH[1]}"
	fi
	if [[ -n "$alternative" && "$checksum" =~ ^[0-9a-f]{64}$ ]]; then
		echo "Trying $alternative instead"
		termux_re_upstream_termux_download "$alternative" "$destination" "$checksum" && return 0
		return $status
	fi
	# git.kernel.org cgit snapshots are `git archive | gzip -n` of a tag: make the snapshot from
	# the kernel.googlesource.com mirror.
	if [[ ! "$checksum" =~ ^[0-9a-f]{64}$ ]] || \
			[[ ! "$url" =~ ^https://git\.kernel\.org/pub/scm/(.+)\.git/snapshot/(([^/]+)-([^/]+))\.tar\.gz$ ]]; then
		return $status
	fi
	local repo="${BASH_REMATCH[1]}" prefix="${BASH_REMATCH[2]}" version="${BASH_REMATCH[4]}"
	local mirror="https://kernel.googlesource.com/pub/scm/$repo" tmpdir ref attempt
	echo "Making $prefix.tar.gz from $mirror instead"
	tmpdir="$(mktemp -d "${TMPDIR:-/tmp}/termux-re-snapshot.XXXXXXXX")"
	for attempt in 1 2 3; do
		rm -rf "$tmpdir/git"
		git clone --quiet --bare --filter=blob:none "$mirror" "$tmpdir/git" && break
		sleep 30
	done
	for ref in "$prefix" "v$version" "$version"; do
		if git -C "$tmpdir/git" rev-parse --verify --quiet "refs/tags/$ref^{commit}" >/dev/null; then
			git -C "$tmpdir/git" archive --format=tar --prefix="$prefix/" "refs/tags/$ref" | gzip -cn > "$tmpdir/snapshot.tar.gz" || continue
			if [[ "$(sha256sum "$tmpdir/snapshot.tar.gz" | cut -d' ' -f1)" == "$checksum" ]]; then
				mv "$tmpdir/snapshot.tar.gz" "$destination"
				rm -rf "$tmpdir"
				echo "Made $prefix.tar.gz from tag $ref of $mirror, checksum matches"
				return 0
			fi
			echo "$prefix.tar.gz made from tag $ref of $mirror has a different checksum"
		fi
	done
	rm -rf "$tmpdir"
	return $status
}
EOF
echo "termux_download falls back to kernel.googlesource.com, archive.apache.org, invisible-island.net, www.x.org and web.mit.edu"

### command-not-found database
CNF=packages/command-not-found/build.sh
grep -q 'termux_re_upstream_termux_step_pre_configure' "$CNF" && fail "$CNF is already patched"
cat >> "$CNF" <<'EOF'

# Termux RE: added by apt-repo/fix-termux-packages.sh of the Termux RE app repository. Build the
# database from the file list of TERMUX_RE_COMMAND_NOT_FOUND_REPO, or of the official main
# repository with the build's prefix.
if declare -F termux_step_pre_configure >/dev/null; then eval "termux_re_upstream_$(declare -f termux_step_pre_configure)"; else termux_re_upstream_termux_step_pre_configure() { :; }; fi
termux_step_pre_configure() {
	termux_re_upstream_termux_step_pre_configure
	local dir="$TERMUX_PKG_TMPDIR/termux-re-command-not-found"
	rm -rf "$dir"
	mkdir -p "$dir/main/dists/stable" "$dir/empty/dists/stable"
	local contents="dists/stable/Contents-$TERMUX_ARCH.gz"
	if [ -n "${TERMUX_RE_COMMAND_NOT_FOUND_REPO:-}" ] && \
			curl -fsSL --retry 3 -o "$dir/main/$contents" "$TERMUX_RE_COMMAND_NOT_FOUND_REPO/$contents?nocache=$RANDOM$RANDOM"; then
		echo "Using the file list of $TERMUX_RE_COMMAND_NOT_FOUND_REPO"
	else
		echo "Using the file list of the official repository"
		termux_download "https://packages-cf.termux.dev/apt/termux-main/$contents" "$dir/official.gz" SKIP_CHECKSUM
		gzip -dc "$dir/official.gz" | sed "s|^data/data/com\.termux/files/usr/|${TERMUX_PREFIX#/}/|" | gzip -n > "$dir/main/$contents"
	fi
	gzip -n < /dev/null > "$dir/empty/dists/stable/Contents-$TERMUX_ARCH.gz"
	jq -n --arg main "file://$dir/main" --arg empty "file://$dir/empty" '{
		"pkg_format": "debian",
		"packages": {"name": "termux-main", "distribution": "stable", "component": "main", "url": $main},
		"root-packages": {"name": "termux-root", "distribution": "stable", "component": "main", "url": $empty},
		"x11-packages": {"name": "termux-x11", "distribution": "stable", "component": "main", "url": $empty}
	}' > "$dir/repo.json"
	grep -q 'join(TERMUX_SCRIPTDIR, "repo.json")' "$TERMUX_PKG_SRCDIR/generate-db.js" || \
		termux_error_exit "generate-db.js no longer reads repo.json from TERMUX_SCRIPTDIR"
	sed -i "s|join(TERMUX_SCRIPTDIR, \"repo.json\")|\"$dir/repo.json\"|" "$TERMUX_PKG_SRCDIR/generate-db.js"
}
EOF
echo "command-not-found uses the official file list with the build's prefix"

### Libtool archives that name missing ones
DEPS=scripts/build/termux_step_get_dependencies.sh
grep -q '^termux_step_get_dependencies() {' "$DEPS" || fail "termux_step_get_dependencies not found in $DEPS"
grep -q 'termux_re_la_upstream_termux_step_get_dependencies' "$DEPS" && fail "$DEPS is already patched"
cat >> "$DEPS" <<'EOF'

# Termux RE: added by apt-repo/fix-termux-packages.sh of the Termux RE app repository. Replace
# .la files that libtool archives name but that weren't installed with -l flags, see there.
eval "termux_re_la_upstream_$(declare -f termux_step_get_dependencies)"
termux_step_get_dependencies() {
	termux_re_la_upstream_termux_step_get_dependencies "$@"
	termux_re_fix_libtool_archives
	termux_re_fix_cmake_import_checks
}

termux_re_fix_libtool_archives() {
	local la dep name
	for la in "$TERMUX_PREFIX"/lib/*.la; do
		[ -f "$la" ] || continue
		for dep in $(sed -n "s/^dependency_libs='\(.*\)'$/\1/p" "$la"); do
			case "$dep" in
				/*.la) [ -e "$dep" ] && continue ;;
				*) continue ;;
			esac
			name="$(basename "$dep" .la)"
			sed -i "s|[[:space:]]${dep//./\\.}\([[:space:]']\)| -l${name#lib}\1|g" "$la"
			echo "Termux RE: $(basename "$la") names the missing $(basename "$dep"), using -l${name#lib} instead"
		done
	done
	return 0
}

# CMake import files have a "list(APPEND _cmake_import_check_files_for_<target> <files>)" line for
# each target, and stop the configure step if one of the files doesn't exist. Targets with missing
# files are removed from the list of those to check.
termux_re_fix_cmake_import_checks() {
	local file target files path
	while IFS= read -r file; do
		while read -r target files; do
			while IFS= read -r path; do
				path="${path//\"/}"
				path="${path/'${_IMPORT_PREFIX}'/$TERMUX_PREFIX}"
				[ -e "$path" ] && continue
				sed -i "/^list(APPEND _cmake_import_check_targets ${target//./\\.} )$/d" "$file"
				echo "Termux RE: $(basename "$file") checks for the missing $(basename "$path"), not checking $target"
				break
			done < <(grep -o '"[^"]*"' <<< "$files")
		done < <(sed -n 's/^list(APPEND _cmake_import_check_files_for_\([^ ]*\) \(.*\))$/\1 \2/p' "$file")
	done < <(grep -rlF --include='*.cmake' 'list(APPEND _cmake_import_check_files_for_' \
		"$TERMUX_PREFIX/lib" "$TERMUX_PREFIX/share" 2>/dev/null)
	return 0
}
EOF
echo "Libtool archives that name missing ones use -l flags instead"
echo "CMake import files don't check for missing files of dependencies"

### Needed subpackages that the repository doesn't have
DEB_DOWNLOAD=scripts/build/termux_download_deb_pac.sh
grep -q '^termux_download_deb_pac() {' "$DEB_DOWNLOAD" || fail "termux_download_deb_pac not found in $DEB_DOWNLOAD"
grep -q 'termux_re_upstream_termux_download_deb_pac' "$DEB_DOWNLOAD" && fail "$DEB_DOWNLOAD is already patched"
# The function relies on these parts of the build scripts.
grep -qF 'termux_download_deb_pac $PKG $DEP_ARCH $DEP_VERSION' "$DEPS" || fail "$DEPS no longer calls termux_download_deb_pac with the version"
grep -q '^termux_check_package_in_building_packages_list() {' build-package.sh || \
	fail "termux_check_package_in_building_packages_list not found in build-package.sh"
cat >> "$DEB_DOWNLOAD" <<'EOF'

# Termux RE: added by apt-repo/fix-termux-packages.sh of the Termux RE app repository. A package
# whose subpackage is needed but can't be downloaded is built from source, see there.
eval "termux_re_upstream_$(declare -f termux_download_deb_pac)"
termux_download_deb_pac() {
	termux_re_upstream_termux_download_deb_pac "$@" && return 0
	local status=$?
	termux_re_build_needed_subpackage "$1" "$3"
	return $status
}

# Called when $1, at version $2, couldn't be downloaded, before its package is built for it. If
# $1 is a subpackage that the package being built depends on, and its package was only downloaded,
# removes the downloaded files and built markers, so that the package is really built.
termux_re_build_needed_subpackage() {
	local subpackage="$1" version="$2" dir parent="" name deb path
	local -a names=()
	tr ',|' '\n' <<< "${TERMUX_PKG_DEPENDS:-},${TERMUX_PKG_BUILD_DEPENDS:-}" | \
		sed -e 's/(.*//' -e 's/[[:space:]]//g' | grep -xF -- "$subpackage" > /dev/null || return 0
	for dir in "${TERMUX_PACKAGES_DIRECTORIES[@]}"; do
		[ -f "$dir/$subpackage/build.sh" ] && return 0 # a package, not a subpackage
		if [ -f "$dir/${subpackage%-static}/build.sh" ]; then
			parent="${subpackage%-static}"
		else
			path="$(compgen -G "$dir/*/$subpackage.subpackage.sh")" || continue
			parent="$(basename "$(dirname "${path%%$'\n'*}")")"
		fi
		break
	done
	[ -n "$parent" ] || return 0
	# Built from source here already: all its files are installed.
	compgen -G "$TERMUX_OUTPUT_DIR/${parent}_${version}_*.deb" > /dev/null && return 0
	# It is being built right now: a dependency cycle, which building it again can't solve.
	termux_check_package_in_building_packages_list "$dir/$parent" && return 0

	echo "Termux RE: $subpackage is needed but not in the repository, building $parent from source"
	names=("$parent" "$parent-static")
	for path in "$dir/$parent"/*.subpackage.sh; do
		[ -f "$path" ] && names+=("$(basename "$path" .subpackage.sh)")
	done
	for name in "${names[@]}"; do
		# Without this, the build would keep files that the download left and that are up to date,
		# and they would be missing from the new .deb files.
		for deb in "$TERMUX_COMMON_CACHEDIR"-{"$TERMUX_ARCH",all}/"${name}_${version}"_{"$TERMUX_ARCH",all}.deb; do
			[ -f "$deb" ] || continue
			while IFS= read -r path; do
				path="/${path#./}"
				[[ "$path" == "$TERMUX_PREFIX"/* && "$path" != */ ]] && rm -f "$path"
			done < <(ar p "$deb" data.tar.xz | tar -tJ)
		done
		rm -f "$TERMUX_BUILT_PACKAGES_DIRECTORY/$name"
	done
	return 0
}
EOF
echo "A package with a needed subpackage that can't be downloaded is built from source"

### maturin for cross builds of Python modules
MATURIN_SPEC="'maturin<1.17'"
pinned=0
while IFS= read -r build_sh; do
	# Only a bare maturin, not one that the package already restricts to some version.
	sed -i -E "/^TERMUX_PKG_PYTHON_CROSS_BUILD_DEPS=/s/(^TERMUX_PKG_PYTHON_CROSS_BUILD_DEPS=\"|, )maturin(,|\")/\1$MATURIN_SPEC\2/" "$build_sh"
	grep -qF "$MATURIN_SPEC" "$build_sh" && pinned=$((pinned + 1))
done < <(grep -lE '^TERMUX_PKG_PYTHON_CROSS_BUILD_DEPS=.*(^|[" ,])maturin[,"]' packages/*/build.sh x11-packages/*/build.sh root-packages/*/build.sh 2>/dev/null || true)
echo "Python modules built with maturin use maturin < 1.17 ($pinned packages)"

### termux-tools paths
TOOLS=packages/termux-tools/build.sh
grep -q 'termux_re_paths_upstream_termux_step_pre_configure' "$TOOLS" && fail "$TOOLS is already patched"
cat >> "$TOOLS" <<'EOF'

# Termux RE: added by apt-repo/fix-termux-packages.sh of the Termux RE app repository. configure
# reads these from the environment and otherwise uses the paths of com.termux.
if declare -F termux_step_pre_configure >/dev/null; then eval "termux_re_paths_upstream_$(declare -f termux_step_pre_configure)"; else termux_re_paths_upstream_termux_step_pre_configure() { :; }; fi
termux_step_pre_configure() {
	termux_re_paths_upstream_termux_step_pre_configure
	export TERMUX_APP_PACKAGE="$TERMUX_APP__PACKAGE_NAME" TERMUX_BASE_DIR="$TERMUX__ROOTFS" \
		TERMUX_CACHE_DIR="$TERMUX__CACHE_DIR" TERMUX_PREFIX="$TERMUX__PREFIX" TERMUX_ANDROID_HOME="$TERMUX__HOME"
}
EOF
# A higher revision than termux-tools packages built without this fix, which apt replaces then.
revision="$(sed -n -E 's/^TERMUX_PKG_REVISION="?([0-9]+)"?$/\1/p' "$TOOLS")"
if [ -n "$revision" ]; then
	sed -i -E "s/^TERMUX_PKG_REVISION=\"?[0-9]+\"?$/TERMUX_PKG_REVISION=$((revision + 1)) # Termux RE: +1, see apt-repo\/fix-termux-packages.sh/" "$TOOLS"
else
	sed -i -E "0,/^TERMUX_PKG_VERSION=/s//TERMUX_PKG_REVISION=1 # Termux RE: see apt-repo\/fix-termux-packages.sh\n&/" "$TOOLS"
fi
grep -qE '^TERMUX_PKG_REVISION=[0-9]+ # Termux RE' "$TOOLS" || fail "Failed to raise the revision of termux-tools"
grep -q '^termux_step_post_make_install()' "$TOOLS" && cat >> "$TOOLS" <<'EOF'
if declare -F termux_step_post_make_install >/dev/null; then eval "termux_re_paths_upstream_$(declare -f termux_step_post_make_install)"; fi
termux_step_post_make_install() {
	termux_re_paths_upstream_termux_step_post_make_install
	if [ "$TERMUX_APP__PACKAGE_NAME" != "com.termux" ] && \
			grep -l "/data/data/com\.termux/" "$TERMUX_PREFIX/bin/pkg" "$TERMUX_PREFIX/bin/login"; then
		termux_error_exit "termux-tools still uses /data/data/com.termux paths"
	fi
}
EOF
echo "termux-tools is configured with the build's package name and paths"
