# Official Termux packages (compatibility layer)

Enable the switch in Tools → Package repositories. The bootstrap must already be
installed. The app stages its assets and runs the same command available in the
terminal afterwards:

```
termux-re-official on
apt update
pkg install codex ripgrep fd
termux-re-official status
termux-re-official off
apt update
```

To add the official X11 repository or the Termux User Repository (TUR) as well,
install `x11-repo` or `tur-repo`, see [below](#x11-repository-and-tur).

This is experimental. Packages are rewritten for Termux RE. Most work, some can
break. Enabling is a choice to execute upstream packages and maintainer scripts.
It does not provide a sandbox or guarantee upstream package compatibility.

## Installation and trust

The source is `https://packages.termux.dev/apt/termux-main stable main`, restricted
with `signed-by` to `$PREFIX/share/keyrings/termux-re-official.gpg`. Its keys are
not added to global apt trust. The asset contains the public `.gpg` keys from
upstream termux-keyring 3.14, downloaded from:

https://packages.termux.dev/apt/termux-main/pool/main/t/termux-keyring/termux-keyring_3.14_all.deb

SHA-256: `ff25fc1fa648552ec1349b30f825b983aa65555c1f3bbec87a955dbf189983bb`.
The hash was checked against the official Packages index. Key rotations require
an app asset update. The app stages its assets when it has installed the
bootstrap, so `termux-re-official` is there from the start, but does nothing until
it is run. The staged copies record a digest of the assets they came from
(`libexec/termux-re-compat/assets-version`). When the app starts with different
assets, as after an update, it stages them again and, if the layer is on, runs
`termux-re-official refresh` in the background, which writes the configuration
again. Repository signatures were successfully verified on device.

Apt verifies downloads normally, then invokes
`$PREFIX/libexec/termux-re-compat/dpkg` using `Dir::Bin::dpkg`. The wrapper only
handles `.deb` arguments in `--unpack`, `--install`, and `-i` operations. The same
configuration sets `Dpkg::Install::Recursive "false"` and
`Dpkg::Install::Recursive::Force "true"`, so apt names each archive instead of
passing dpkg a directory of links with `--recursive` for larger installs. If dpkg
is given `--recursive` (or `-R`) anyway, the wrapper expands each directory into
its `*.deb` files, in dpkg's sorted order, and passes those instead. It
recognizes upstream archives by their `data/data/com.termux/files` members.
Archives built for our prefix pass through untouched. Direct calls to the real
`dpkg` do not use the layer; use apt/pkg to install upstream packages.

For upstream archives, a private directory under `$PREFIX/tmp` holds an extracted
copy. The file tree moves to `data/data/com.termux.re/files`. Regular-file bytes
and symlink targets replace `/data/data/com.termux/files` with
`/data/data/com.termux.re//f`, both 27 bytes. The app data symlink `f -> files`
makes that runtime path valid. GNU sed in the C locale preserves NULs, invalid
UTF-8 and ELF offsets. Conffile metadata and the path arguments of file
triggers (`interest*` and `activate*` lines in `DEBIAN/triggers`) instead name
the actual paths, because dpkg compares them with installed paths and does not
collapse `//`; md5sums are regenerated. The archive is rebuilt without
compression for speed, and its extracted copy is removed right away. The real
dpkg installs the rebuilt archives, and they are removed even on failure.
Cached downloads remain unchanged. Dpkg's file list owns the real paths, so
normal uninstall works.

Allow substantial free disk space: downloaded archives, the uncompressed rebuilt
archives, installed files and the extracted copy of one package coexist during
an install. Codex alone uses
hundreds of MB. Large binaries may take time to rewrite. Android sed can print
`failed to set default file creation context ... Permission denied`; this was a
warning on the tested device and installation succeeded.

## X11 repository and TUR

As in Termux, two packages add more repositories:

```
pkg install x11-repo     # graphical programs: Xfce, aterm (xterm), VNC servers, Firefox, ...
pkg install tur-repo     # Termux User Repository: packages by the community
pkg install aterm xdotool
```

They are packages of the Termux RE repository. The repositories they add are
built for the official app, so they need this layer. Installing one of them turns
the layer on if it is off, says so, and updates the package lists.

To remove them again:

```
pkg uninstall x11-repo tur-repo
```

This removes their sources, pins, downloaded package lists and the key of TUR.
Removing the last one also turns the layer off again if installing them had
turned it on. If you turned it on yourself, before or after, it stays on.
Programs that you installed from these repositories stay installed and keep
working, but get no updates; uninstall them like any other package.

`termux-re-official off` (or the switch) turns these repositories off together
with the layer, because their packages must not be installed without the wrapper.
`termux-re-official on` brings them back while x11-repo and tur-repo are
installed.

| | X11 repository | TUR |
| --- | --- | --- |
| Source | `https://packages-cf.termux.dev/apt/termux-x11` `x11 main` | `https://tur.kcubeterm.com` `tur-packages tur tur-on-device tur-nightly` |
| Signed by | the official Termux keys above | `43EE C3A2 9343 4331 5717 FF6F 6A5C 550C 2606 67D1` (TUR AUTOBUILD key) |
| Trusted key file | `$PREFIX/share/keyrings/termux-re-official.gpg` | `$PREFIX/share/termux-re-official/tur.gpg` |
| apt source | `termux-re-x11.list` | `termux-re-tur.list` |

The sources are the ones of the upstream packages. Each key is only trusted for
its own repository, unlike in Termux, where the key of TUR is trusted for all of
them. The fingerprint of the TUR key was compared with the ones in TUR's own build
scripts ([tur](https://github.com/termux-user-repository/tur/blob/master/common-files/building-system-patches/0001-import-gpg-key.patch),
[dists](https://github.com/termux-user-repository/dists/blob/master/scripts/dist_handler.sh)).
The build of `tur-repo` fails if the key changes, so a new key is checked first.
TUR is run by volunteers outside the Termux project; install from it if you trust
them.

The official `x11-repo` and `tur-repo` packages can't be installed in Termux RE.
They add their sources without this layer, and the source file `x11.list` of the
official x11-repo makes `pkg` fail with `None of the mirrors are accessible` the
next time it checks the mirrors, which it does after 6 hours. If you installed it
before with the layer on, `apt update && apt install x11-repo` replaces it.

If one of the repositories is already an apt source, for example one you added
yourself, it is not added a second time, because apt stops working when a
repository is listed twice with different keys. The command names the file to
remove it from.

### Showing graphical programs

- **VNC** needs nothing from the app: install `tigervnc` from the X11 repository,
  start `vncserver` and connect a VNC viewer app to `localhost:5901`. It needs
  OpenSSL 4, see the limits below.
- **Termux:X11** should work, but was not tested on a device yet. Its app and
  command don't depend on the `com.termux` app: `termux-x11` starts the X server
  from the installed APK as a process of Termux RE and connects to the app with a
  broadcast that the app accepts from any other app. Install the regular APK
  (`termux-x11-default-release.apk`) from the
  [Termux:X11 releases](https://github.com/termux/termux-x11/releases/tag/nightly)
  and run:

  ```
  pkg install x11-repo
  pkg install termux-x11-nightly
  export XKB_CONFIG_ROOT=$PREFIX/share/X11/xkb
  termux-x11 :1 &
  DISPLAY=:1 aterm
  ```

  `XKB_CONFIG_ROOT` is needed because the X server in the APK, which is not
  rewritten, only looks for keyboard layouts in the folder of the official app.
  `termux-x11-sharedUid-release.apk` can't work: it becomes part of the official
  Termux app and must be signed with the same key.

### Limits of these repositories

- The Termux:API app doesn't work with Termux RE. Its command package,
  `termux-api`, can be installed because Xfce, KDE, MATE, LXQt and Cinnamon depend
  on it, but its commands get no data. Desktops therefore can't show the battery,
  as in Termux without the Termux:API app.
- `sway`, `labwc` and `wlroots` can't be installed, because they need the
  Termux:GUI add-on of the official app.
- Libraries come from the Termux RE repository when it has them, but the programs
  are built with the newest official ones. While the Termux RE repository has an
  older major version of a library, programs that use it don't start, with an error
  like `library "libcrypto.so.4" not found`. In December 2026 that is the case for
  OpenSSL (3.6.5 instead of 4.1.1). It affects the X servers of the X11 repository
  (VNC, Xvfb, Xephyr), Qt 6 and so KDE, and other programs that use OpenSSL, but not
  Xfce with Termux:X11. Please report such an error; a newer library in the Termux
  RE repository solves it. Don't install the official `openssl` instead: curl,
  OpenSSH, Python and other programs from the Termux RE repository need the version
  that it replaces.
- Everything in the section about rewriting applies: paths that a program puts
  together at runtime, downloads by itself, or stores compressed or encoded are
  not rewritten. That includes software that brings its own prebuilt files, like
  extensions of code-server, and Python packages from TUR's separate PyPI index.
- TUR also has old versions of some main packages, like Python. The version of the
  Termux RE repository is preferred.

## Package selection and dependency limits

Our origin has priority 700; the official origins have priority 500. All
`termux-*` packages, `apt`, `dpkg`, `command-not-found`, `x11-repo` and `tur-repo`
have priority -1 from the official origins, including the X11 repository and TUR,
which has a `termux-tools` package of its own. The wrapper also refuses those
packages. This deliberately protects more than the named core packages, including
termux-auth and future Termux-specific integrations. It means upstream-only
termux-* packages cannot be installed with this layer. The only exceptions are
`termux-x11-nightly`, the command of the Termux:X11 app, and `termux-api`, which
desktops depend on. Our repository has neither.

Apt pinning cannot simultaneously always prefer our older package and
automatically choose a lower-priority newer official version to satisfy another
package. If apt reports a version conflict, inspect `apt-cache policy LIBRARY`
and explicitly select the required official version:

```
apt install APPLICATION LIBRARY=VERSION
```

Review apt's proposed changes. Do not override protected app integration
packages, or replace a library with another major version of it: installed
programs that need the old one stop working. No automatic dependency escalation is implemented. A newer selected
library stays installed (priorities below 1000 do not force downgrades).
No current official version constraint exceeds the corresponding library
version in our repository at verification time. An isolated apt simulation on
the Pixel verified that our fixture library v1 won by default, an application
requiring v2 failed, and explicitly adding `compat-lib=2` resolved it.

Prefix rewriting does not fix app package identifiers, JNI assumptions,
Android permissions, absent APIs, binary signatures or self-checks, or paths
assembled at runtime. Official plugins and app integrations can remain
incompatible. Arbitrary unofficial sources and protected package overrides are
outside this feature's guarantees.

## Disabling and recovery

Off removes the managed sources, apt wrapper configuration, preferences and active
keyring, and drops official package list files. It retains installed packages,
the `f` symlink, and inert command/assets so those packages work and the command
can re-enable the layer. Do not delete `f` while rewritten packages remain.
Disabling does not downgrade or convert installed official packages. To revert a
particular package, remove it or explicitly reinstall a version from our repo.
The generic source controls cannot edit the managed official source: use the
compatibility switch instead. Other manually added upstream sources are not
managed or removed by this feature.

## Verification

`assembleDebug assembleRelease test` with bootstrap URL
`https://riyadmondol2006.github.io/termux-app-RE/bootstrap/20261115.11` passed.
Host unit tests cover partial installation detection and actual archive rewriting
(binary bytes, symlinks, conffiles, md5sums, cache integrity, own archive handling
and temporary cleanup after success/failure, protected-package refusal and
dpkg exit-status propagation, file trigger paths, apt's `--recursive` directory
of links, and removal of each extracted copy before dpkg runs). A second fixture
runs `termux-re-official on|off|status` in a relocated prefix and checks the apt
configuration it writes. A third one runs the install and removal scripts of
`x11-repo` and `tur-repo` against it and checks sources, pins, keys, package lists
and whether the layer is on after each step. The fixture tests require bash, dpkg-deb and GNU tools
on the build host.

Pixel 6 (`24011FDF6009HJ`) results:

- codex 0.171.0: `--version` passed.
- ripgrep 16.0.0: version and PCRE2 lookbehind search passed.
- fd 10.5.2: version passed.
- python-msgpack 1.2.4: Python pack/unpack round-trip passed.
- bash-completion 2.18.0: sourced successfully; `_init_completion` defined.
- lazygit 0.66.3: Go binary `--version` passed.
- units 2.27 and screen 5.0.2: version passed.
- `pkg upgrade -y`: seven packages upgraded from our repository successfully.
- `pkg uninstall`: temporary packages removed; disabling retained working codex,
  ripgrep, fd, Python and Git; `dpkg --audit` was clean.
- neofetch 7.1.0-1: executable rewritten env/bash shebang and version passed.
- proxychains-ng 4.18: installation passed; runtime help did not produce useful
  output, so no proxy traffic functionality is claimed.
- privoxy 4.2.0: rebuild failed safely before dpkg installation:
  `dpkg-deb: error: conffile '/data/data/com.termux.re/files/usr/var/service/privoxy/log/down' does not appear in package`.
  The upstream archive declares that conffile but does not ship it. Real-package
  conffile installation remains unverified; fixture conffile tests passed.
- bats: unavailable (`E: Unable to locate package bats`).

X11 repository and TUR, in an Android userland on a computer (x86_64, the
published bootstrap, no `com.termux` directory), not on a device:

- `x11-repo` turned the layer on; `xterm` (aterm 1.0.1), xclip 0.13 and xdotool
  4.20260303.1 installed as 39 packages in total, and `xclip -version` and
  `xdotool version` passed.
- `tur-repo`: hello-tur 0.1, wiggle 1.3 and dcfldd 1.9.3 installed and ran.
- Uninstalling both turned the layer off and left no sources, pins, keys or
  package lists. `apt update` and installing tree from our repository worked, and
  xclip and hello-tur still ran.
- tigervnc 1.16.2: did not start, `library "libcrypto.so.4" not found`. With the
  libraries of the official openssl 4.1.1 in `LD_LIBRARY_PATH` for the server only,
  xdpyinfo and xeyes connected to it.
- apt simulations for all four architectures with the real repositories and pins
  resolved xfce4, plasma-desktop, lxqt, tigervnc, firefox and python3.12, and took
  every `termux-*` package except termux-api from our repository.

The debug APK installed successfully over the existing app. Launching the
repository activity with its full class name succeeded; interactive switch
verification remained incomplete because the phone screen was locked. Shell
operations exercise the same installer. A transient DNS failure
(`No address associated with hostname`) affected both repositories during later
tests; normal access recovered without changing settings. No system settings
or other apps were changed. Temporary packages and the old compat-test-1 and
compat-test-2 directories were removed; codex, ripgrep and fd were retained.
