# x11-repo and tur-repo: runs the maintainer scripts that apt-repo/patch-termux-packages.sh puts in
# them against the command of the compatibility layer, in a relocated prefix.
# Usage: official-repos-test.sh <termux-re-official> <dpkg wrapper> <apt-repo/files>
set -eu
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
p="$root/app/files/usr"
sources="$p/etc/apt/sources.list.d"
pins="$p/etc/apt/preferences.d/termux-re-official"
lists="$p/var/lib/apt/lists"
repos="$p/share/termux-re-official"
files=$3
mkdir -p "$p/bin" "$p/libexec/termux-re-compat" "$lists" "$repos"
cp "$2" "$p/libexec/termux-re-compat/dpkg"
chmod +x "$p/libexec/termux-re-compat/dpkg"
printf 'key' > "$p/libexec/termux-re-compat/official.gpg"
sed -e "s|^P=.*|P=$p|" -e 's|export PATH=.*|export PATH=/usr/bin:/bin|' \
    -e "s|/data/data/com\\.termux\\.re/f|$root/app/f|g" "$1" > "$p/bin/termux-re-official"
if sed 1d "$p/bin/termux-re-official" | grep -q '/data/data'; then echo 'command not relocated' >&2; exit 1; fi
sed -i '1s|.*|#!/bin/bash|' "$p/bin/termux-re-official"
chmod +x "$p/bin/termux-re-official"
official() { "$p/bin/termux-re-official" "$@"; }
# apt only records how it was called.
printf '#!/bin/sh\necho "$@" >> "%s"\n' "$root/apt-calls" > "$p/bin/apt"
chmod +x "$p/bin/apt"

fail() { echo "official repos: $*" >&2; exit 1; }
status_is() { [[ $(official status) == "$1" ]] || fail "expected the layer to be $1"; }
script() {
    local package=$1 kind=$2
    shift 2
    sed -e "s|@TERMUX_PREFIX@|$p|g" -e "s|@PACKAGE@|$package|g" -e "s|@NAME@|${package%-repo}|g" \
        "$files/official-repo-$kind" > "$root/script"
    PATH="$p/bin:/usr/bin:/bin" sh "$root/script" "$@"
}
x11_line="deb [signed-by=$p/share/keyrings/termux-re-official.gpg] https://packages-cf.termux.dev/apt/termux-x11/ x11 main"
tur_line="deb [signed-by=$repos/tur.gpg] https://tur.kcubeterm.com tur-packages tur tur-on-device tur-nightly"
# What dpkg does with the packages: it adds or deletes their files, then runs the script.
add() {
    case "$1" in
        x11-repo) echo "$x11_line" > "$repos/x11.list";;
        tur-repo) echo "$tur_line" > "$repos/tur.list"; printf 'tur key' > "$repos/tur.gpg";;
    esac
    script "$1" postinst configure "${2-}"
}
remove() {
    case "$1" in
        x11-repo) rm -f "${root:?}/app/files/usr/share/termux-re-official/x11.list";;
        tur-repo) rm -f "${root:?}/app/files/usr/share/termux-re-official/tur.list" \
            "${root:?}/app/files/usr/share/termux-re-official/tur.gpg";;
    esac
    script "$1" postrm remove
}
# Whether app-specific packages are refused and the others allowed from host $1.
pinned() {
    grep -A2 -Fx 'Package: termux-* apt dpkg command-not-found x11-repo tur-repo' "$pins" | grep -A1 -Fx "Pin: origin $1" | grep -qFx 'Pin-Priority: -1' &&
        grep -A2 -Fx 'Package: *' "$pins" | grep -A1 -Fx "Pin: origin $1" | grep -qFx 'Pin-Priority: 500' &&
        # Only an exception if apt reads it before the pin of termux-*.
        [[ $(grep -B1 -Fx "Pin: origin $1" "$pins" | grep '^Package: ' | head -n 1) == 'Package: termux-api termux-x11-nightly' ]]
}
no_layer_files() {
    local left
    left=$(find "$p/etc/apt" "$p/share/keyrings" "$lists" -type f)
    [[ -z "$left" ]] || fail "files left: $left"
}

# A new installation: the package turns the layer on and adds its source.
status_is off
add x11-repo
status_is on
[[ $(cat "$sources/termux-re-x11.list") == "$x11_line" ]] || fail 'wrong X11 source'
[[ $(cat "$root/apt-calls") == update ]] || fail 'the package lists were not updated'
pinned packages.termux.dev || fail 'the main repository is not pinned'
pinned packages-cf.termux.dev || fail 'the X11 repository is not pinned'
grep -A2 -Fx 'Package: *' "$pins" | grep -A1 -Fx 'Pin: origin riyadmondol2006.github.io' | grep -qFx 'Pin-Priority: 700' || fail 'our packages are not preferred'
if grep -q kcubeterm "$pins"; then fail 'TUR is pinned without tur-repo'; fi
# With an x11.list, pkg fails at its next mirror check, as the mirrors of Termux RE have no X11 repository.
[[ ! -e "$sources/x11.list" && ! -e "$sources/termux-re-tur.list" ]] || fail 'unexpected sources'

add tur-repo
[[ $(cat "$sources/termux-re-tur.list") == "$tur_line" ]] || fail 'wrong TUR source'
for host in packages.termux.dev packages-cf.termux.dev tur.kcubeterm.com; do
    pinned "$host" || fail "$host is not pinned"
done
[[ $(grep -c '^Package: ' "$pins") == 10 ]] || fail 'unexpected pins'
# The key of TUR is only trusted for TUR.
[[ ! -e "$p/etc/apt/trusted.gpg.d" ]] || fail 'a key is trusted for every repository'

# Removing one keeps the other and the layer.
touch "$lists/tur.kcubeterm.com_dists_tur-packages_InRelease" "$lists/tur.kcubeterm.com_dists_tur-packages_tur_binary-aarch64_Packages" \
    "$lists/packages-cf.termux.dev_apt_termux-x11_dists_x11_InRelease" "$lists/packages.termux.dev_apt_termux-main_dists_stable_InRelease"
script tur-repo postrm upgrade 1.0.2-2
[[ -f "$sources/termux-re-tur.list" ]] || fail 'an update removed the source'
remove tur-repo
status_is on
[[ ! -e "$sources/termux-re-tur.list" && -f "$sources/termux-re-x11.list" ]] || fail 'wrong sources after removing tur-repo'
if grep -q kcubeterm "$pins"; then fail 'the pins of TUR are left'; fi
[[ -z $(find "$lists" -name 'tur*') && $(ls "$lists" | wc -l) == 2 ]] || fail 'wrong package lists after removing tur-repo'
# Removing the last one turns off the layer that they turned on.
remove x11-repo
status_is off
no_layer_files
[[ $(readlink "$root/app/f") == files ]] || fail 'installed packages lost their path'

# A layer that the user turned on stays on, whether that was before or after the installation.
official on
add x11-repo
remove x11-repo
status_is on
[[ ! -e "$sources/termux-re-x11.list" ]] || fail 'the X11 source is left'
official off
add tur-repo
official on
remove tur-repo
status_is on
[[ $(ls "$sources") == termux-re-official.list ]] || fail 'unexpected sources'
official off

# The app refreshes the layer after an update, which does not count as the user turning it on.
add x11-repo
official refresh
remove x11-repo
status_is off

# Turning the layer off turns the repositories off with it, updates leave it off, and on brings them back.
add x11-repo
add tur-repo
official off
no_layer_files
: > "$root/apt-calls"
add x11-repo 8.4-2 > "$root/output"
status_is off
no_layer_files
grep -q 'termux-re-official on' "$root/output" || fail 'no hint how to turn the layer on'
[[ ! -s "$root/apt-calls" ]] || fail 'package lists updated without a source'
official on
[[ -f "$sources/termux-re-x11.list" && -f "$sources/termux-re-tur.list" ]] || fail 'the repositories did not come back'
remove x11-repo
remove tur-repo
official off

# apt stops working if a repository is configured twice with different keys.
echo 'deb https://tur.kcubeterm.com/ tur-packages tur' > "$sources/mine.list"
add tur-repo > "$root/output" 2>&1
[[ ! -e "$sources/termux-re-tur.list" ]] || fail 'a repository was added twice'
grep -q "tur.kcubeterm.com is already a source in $sources/mine.list" "$root/output" || fail 'no explanation'
if grep -q 'Update the Termux RE app' "$root/output"; then fail 'a wrong explanation'; fi
[[ $(cat "$sources/mine.list") == 'deb https://tur.kcubeterm.com/ tur-packages tur' ]] || fail 'the source of the user was changed'
echo '# deb https://tur.kcubeterm.com/ tur-packages tur' > "$sources/mine.list"
official on
[[ -f "$sources/termux-re-tur.list" ]] || fail 'a disabled source counts as a duplicate'
mv "$sources/mine.list" "$root/mine.list"
remove tur-repo
official off

# An app version whose command does not know these packages: they install and say what to do.
printf '#!/bin/sh\necho Usage >&2\nexit 2\n' > "$p/bin/termux-re-official"
add x11-repo > "$root/output" 2>&1
grep -q 'Update the Termux RE app' "$root/output" || fail 'no hint to update the app'
remove x11-repo
mv "$p/bin/termux-re-official" "$root/old-command"
add x11-repo > "$root/output" 2>&1
grep -q 'Update the Termux RE app' "$root/output" || fail 'no hint without the command'
remove x11-repo
no_layer_files
echo 'official repos fixtures PASS'
