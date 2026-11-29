#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 albertjunkim
# The Arch distro image: vendor/build/distro/arch.erofs and arch.ext4
# (guest/lib/image.sh), the read-only root that the base initramfs mounts
# under the root overlay: Arch Linux ARM with Omarchy's terminal setup, as
# tools/prepare-rootfs.sh leaves it (pins.sh: the two steps; this is the
# second), with a bash PID 1. The kw guest tools and the runtime its init
# calls (/usr/lib/kw/: mounts, network by DHCP, welcome, shutdown) come from
# the base's kw layer. No pre-overlay hook. The files unkernel adds are in
# rootfs/, at their installed paths (guest/lib/stage.sh: install_tree).
#
#   /usr/local/sbin/kw-init   PID 1 (bash), which the base execs before
#                             /sbin/init (systemd, not used): the kw layer's
#                             rc, welcome and net, a login shell on hvc0 and
#                             kwtty serve (respawned), once per machine the
#                             machine id;
#                             poweroff, halt and reboot in /usr/local/sbin
#                             signal it, and it runs the layer's shutdown,
#                             then reboot(2). No services.
#   /usr/lib/kw-distro        "arch"
#   /usr/lib/kw-image         arch-<version>-<hash of the tree>, the version
#                             being the tarball's (/usr/lib/kw-arch-release)
#   /etc/pacman.conf          the tarball's (Omarchy's, with DisableSandbox:
#                             this kernel has no Landlock, checked here)
#   kw-pacman-keyring.hook    this machine's pacman master key, before the
#                             first transaction that updates a keyring
#                             package (/usr/local/libexec/kw-pacman-keyring)
#   /etc/resolv.conf          an empty file (the tarball's is docker's): the
#                             kw layer's udhcpc writes it
#   /etc/profile.d/kw-omarchy.sh  Omarchy's commands on PATH, the theme's
#                             colours sent to the terminal at login
#   kw-omarchy-theme          Omarchy's themes without its desktop (list,
#                             set NAME), also as omarchy-theme-set outside
#                             a desktop session
#   omarchy-desktop           Omarchy's desktop session: Hyprland on
#                             /dev/dri/card0 (the page's Display window), with
#                             udev, seatd and the system bus started for it;
#                             uwsm, uwsm-app and systemd-cat stand in for
#                             what needs systemd as PID 1, nm-online for
#                             NetworkManager (Omarchy's first run waits on
#                             it); a progress line in its terminal; Hyprland's
#                             settings for this display in
#                             ~/.config/hypr/kw-unkernel.lua (also its logo
#                             while the shell starts); the shell's idle
#                             screensaver and lock off and its Agents widget
#                             on Claude Code alone (shell.json)
#   /usr/lib/kw/wlandr        wland's relay (Debian's pins), and
#                             xwayland-satellite linked beside it: Wayland
#                             and X apps as windows of the page
#   user                      the default user of the console and kwtty
#                             sessions (uid 1000, bash, /home/user with
#                             /etc/skel's files: Omarchy's, and Neovim's
#                             plugins, which leave /etc/skel so that the
#                             image holds them once, and the README), in
#                             wheel, audio, video, input, users, seat (seatd)
#                             and render; sudo
#                             without a password (/etc/sudoers.d/kw-user).
#                             /etc/bash.bashrc sources /usr/lib/kw/shrc, so
#                             that every interactive shell gets the kw
#                             profile files, not only login shells
#   claude, fx                Claude Code and fx in ~/.local/bin, as the kw
#                             layer's shim installs them on first use (rex,
#                             Superlogical's, is a package: tools/prepare-inside.sh)
#
# ARCH_TARBALL=file is the tarball of step 1; without it the pinned ARCH_URL
# (pins.sh), if there is one; with neither, a build of every distro
# (guest/build.sh distro, KW_DISTRO_ALL=1) skips this one and a build of
# this one fails.
set -euo pipefail

. "$(dirname "$0")/../../lib/env.sh"   # root, build, guest, dl, base_bundle, fetch_verified
. "$guest/lib/stage.sh"                # distro_unpack, install_tree, install_common, install_user
. "$guest/lib/image.sh"                # distro_images
. "$guest/distro/arch/pins.sh"         # ALARM_*, OMARCHY_*, ARCH_*
. "$guest/distro/debian/pins.sh"       # WLANDR_*: the same relay as Debian's
umask 022
here="$guest/distro/arch"
fail() { echo "arch: $*" >&2; exit 1; }

if [ -z "${ARCH_TARBALL:-}" ] && [ -z "$ARCH_URL" ] && [ "${KW_DISTRO_ALL:-}" = 1 ]; then
	echo "arch: skipped: no ARCH_TARBALL=file and no pinned ARCH_URL (pins.sh)" >&2
	exit 0
fi
if [ -z "${ARCH_TARBALL:-}" ] && [ -z "$ARCH_URL" ]; then
	echo "arch: no ARCH_TARBALL=file and no pinned ARCH_URL (pins.sh). Make the tarball with" \
		"guest/distro/arch/tools/prepare-rootfs.sh on an aarch64 host with docker (CI:" \
		".github/workflows/arch.yml), then ARCH_TARBALL=<it> guest/build.sh distro arch" >&2
	exit 2
fi
distro_unpack arch ARCH   # $stage, $ARCH_TARBALL

release="$stage/usr/lib/kw-arch-release"
[ -f "$release" ] || fail "$ARCH_TARBALL has no /usr/lib/kw-arch-release: not a tarball of tools/prepare-rootfs.sh"
version=$(sed -n 's/^ARCH_VERSION=//p' "$release")
omarchy=$(sed -n 's/^OMARCHY_VERSION=//p' "$release")
[ -n "$version" ] && [ -n "$omarchy" ] || fail "$release names no ARCH_VERSION or OMARCHY_VERSION"
[ -z "$ARCH_VERSION" ] || [ "$ARCH_VERSION" = "$version" ] ||
	fail "the tarball is $version, pins.sh says ARCH_VERSION=$ARCH_VERSION"

# What the rest relies on, so that a change upstream fails the build.
[ "$(readlink "$stage/sbin")" = usr/bin ] || fail "expected /sbin -> usr/bin"
[ -x "$stage/usr/bin/bash" ] && [ -x "$stage/usr/bin/sudo" ] || fail "no bash or sudo in the tarball"
grep -qx '@includedir /etc/sudoers.d' "$stage/etc/sudoers" || fail "/etc/sudoers does not include /etc/sudoers.d"
grep -qx DisableSandbox "$stage/etc/pacman.conf" || fail "/etc/pacman.conf has no DisableSandbox (this kernel has no Landlock)"
[ -d "$stage/usr/share/omarchy/bin" ] && [ -x "$stage/usr/share/omarchy/bin/omarchy-theme-set-templates" ] ||
	fail "no Omarchy in /usr/share/omarchy"
# The theme as kw-omarchy-theme left it: btop.theme rendered line by line
# (Omarchy's renderer needs GNU awk's RT, which Arch's awk is).
theme="$stage/etc/skel/.local/state/omarchy/current/theme"
[ -f "$theme/colors.toml" ] && [ "$(wc -l < "$theme/btop.theme")" -gt 20 ] || fail "/etc/skel has no rendered Omarchy theme"
# The desktop: Hyprland, the shell, Omarchy's Hyprland config in /etc/skel.
for f in usr/bin/Hyprland usr/bin/quickshell usr/bin/seatd usr/lib/systemd/systemd-udevd etc/skel/.config/hypr/hyprland.lua; do
	[ -e "$stage/$f" ] || fail "no /$f (the desktop's)"
done

# --- boot ---------------------------------------------------------------------
# The hostname (the kw layer's rc sets it from /etc/hostname); DNS comes
# with the DHCP lease (/usr/lib/kw/udhcpc writes /etc/resolv.conf, which
# must be a file: Arch Linux ARM's is a link into systemd-resolved's /run).
echo unkernel > "$stage/etc/hostname"
printf '127.0.0.1\tlocalhost\n127.0.1.1\tunkernel\n::1\tlocalhost ip6-localhost ip6-loopback\n' > "$stage/etc/hosts"
rm -f "$stage/etc/resolv.conf"
: > "$stage/etc/resolv.conf"
install_tree "$here/rootfs" "$stage"
# The image's own shell programs (omarchy-desktop, the stand-ins) parse: a
# syntax error would show only on the guest, when the program runs.
for f in "$stage"/usr/local/bin/* "$stage"/usr/local/sbin/* "$stage"/usr/local/libexec/*; do
	[ -f "$f" ] && head -c 64 "$f" | grep -q '^#!/bin/bash' || continue
	bash -n "$f" || fail "${f#"$stage"}: bash syntax error"
done
chmod 440 "$stage/etc/sudoers.d/kw-user"
install_common "$stage"
# wland's relay (Debian's pins.sh), for the kw layer's /usr/lib/kw/bin/wland:
# Wayland apps as windows in the page, as on Debian; and X apps through
# Arch's xwayland-satellite, where the relay looks for it.
mkdir -p "$stage/usr/lib/kw"
fetch_verified "$WLANDR_URL" "$dl/$WLANDR_TARBALL" "$WLANDR_SHA256"
tar -xzf "$dl/$WLANDR_TARBALL" -O wlandr > "$stage/usr/lib/kw/wlandr"
chmod 755 "$stage/usr/lib/kw/wlandr"
[ ! -x "$stage/usr/bin/xwayland-satellite" ] || ln -sf ../../bin/xwayland-satellite "$stage/usr/lib/kw/xwayland-satellite"
# The Omarchy shell's idle actions off (shell.json, 0 is off): its lock
# screen asks for a password the user has none of, and its screensaver
# animates a full-screen terminal on an emulated CPU. Settings > Idle turns
# them back on. Its Agents widget asks only Claude Code (the one agent the
# image has): with every provider on, each refresh (the first while the
# shell starts) runs some twenty Python collectors at once, which keep the
# one emulated CPU busy for minutes, the desktop black meanwhile. The
# widget's settings turn others back on.
python3 -I - "$stage/etc/skel/.config/omarchy/shell.json" \
	"$stage/usr/share/omarchy/shell/plugins/agents/manifest.json" <<'PY'
import json, sys
p, manifest = sys.argv[1], sys.argv[2]
c = json.load(open(p))
c.setdefault("idle", {}).update({"screensaver": 0, "lock": 0})
ids = list(json.load(open(manifest))["barWidget"]["defaults"]["providers"])
agents = [e for section in c.get("bar", {}).get("layout", {}).values() for e in section
          if isinstance(e, dict) and e.get("id") == "omarchy.agents"]
if not agents:
    sys.exit("shell.json: no omarchy.agents widget on the bar (Omarchy changed it?)")
for e in agents:
    e["providers"] = {i: {"enabled": i == "claude"} for i in ids}
json.dump(c, open(p, "w"), indent=2)
open(p, "a").write("\n")
PY
# Hyprland's settings for this display, after Omarchy's (rootfs:
# ~/.config/hypr/kw-unkernel.lua).
printf '\n%s\n%s\n' '-- unkernel: what this display needs (a software cursor), after everything else.' \
	'require("hypr.kw-unkernel")' >> "$stage/etc/skel/.config/hypr/hyprland.lua"

# --- the user -------------------------------------------------------------------
printf '\n%s\n%s\n' '# unkernel: the kw profile files in interactive shells that are not login shells too' \
	'[ -r /usr/lib/kw/shrc ] && . /usr/lib/kw/shrc' >> "$stage/etc/bash.bashrc"
install_user "$stage" /bin/bash wheel audio video input users seat render
rm -rf "$stage/etc/skel/.local/share/nvim"

# Claude Code and fx in the user's home, where the kw layer's shim
# (guest/base/rootfs/usr/lib/kw/bin/fx) puts them on first use, so that they
# run without a download: Claude Code as `claude install` lays it out
# (~/.local/share/claude/versions/VERSION, linked from ~/.local/bin/claude;
# it updates itself there), checked against its release's manifest.json;
# fx at ~/.local/bin/fx (releases.fx.sh publishes no checksum). The newest of
# each when the image is built, or pins.sh's KW_CLAUDE_VERSION and
# KW_FX_VERSION. Each must be an aarch64 ELF program.
aarch64_elf() {
	[ "$(od -An -tx1 -N6 "$1" | tr -d ' \n')" = 7f454c460201 ] &&
		[ "$(od -An -tx1 -j18 -N2 "$1" | tr -d ' \n')" = b700 ]
}
home="$stage/home/user"
cdn=https://downloads.claude.ai/claude-code-releases
claude=${KW_CLAUDE_VERSION:-}
[ -n "$claude" ] || claude=$(curl -fsSL --retry 3 "$cdn/latest") || fail "cannot reach $cdn/latest"
[[ $claude =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "unexpected Claude Code version '$claude'"
claude_sum=$(curl -fsSL --retry 3 "$cdn/$claude/manifest.json" |
	python3 -Ic 'import json, sys; print(json.load(sys.stdin)["platforms"]["linux-arm64"]["checksum"])') ||
	fail "no linux-arm64 checksum in $cdn/$claude/manifest.json"
fetch_verified "$cdn/$claude/linux-arm64/claude" "$dl/claude-$claude-linux-arm64" "$claude_sum"
aarch64_elf "$dl/claude-$claude-linux-arm64" || fail "Claude Code $claude for linux-arm64 is not an aarch64 program"
install -D -m 755 "$dl/claude-$claude-linux-arm64" "$home/.local/share/claude/versions/$claude"
mkdir -p "$home/.local/bin"
ln -sfn "/home/user/.local/share/claude/versions/$claude" "$home/.local/bin/claude"
fx=${KW_FX_VERSION:-}
[ -n "$fx" ] || fx=$(curl -fsSL --retry 3 https://releases.fx.sh/latest.txt | tr -d '[:space:]') || fail "cannot reach releases.fx.sh"
[[ $fx =~ ^v[0-9]+\.[0-9]+\.[0-9]+ ]] || fail "unexpected fx version '$fx'"
[ -s "$dl/fx-$fx-linux-aarch64.tar.gz" ] ||
	{ curl -fL --retry 3 -o "$dl/fx.part" "https://releases.fx.sh/$fx/fx-linux-aarch64.tar.gz" && mv "$dl/fx.part" "$dl/fx-$fx-linux-aarch64.tar.gz"; } ||
	fail "cannot download fx $fx"
tar -xzOf "$dl/fx-$fx-linux-aarch64.tar.gz" fx > "$home/.local/bin/fx"
chmod 755 "$home/.local/bin/fx"
aarch64_elf "$home/.local/bin/fx" || fail "fx $fx for linux-aarch64 is not an aarch64 program"
printf 'CLAUDE=%s\nFX=%s\n' "$claude" "$fx" >> "$release"
echo "arch: Claude Code $claude, fx $fx, rex $(sed -n 's/^REX=//p' "$release")" >&2
install_readme "$stage" arch NAME="Arch Linux ARM with Omarchy $omarchy" USERLAND="glibc, GNU coreutils, bash" \
	PKG="sudo pacman -S" MIRROR="Arch Linux ARM's and Omarchy's" DISTRO=arch REPO=https://github.com/albertjunkim/unkernel

distro_images arch "$stage" "$ARCH_TARBALL" "arch-$version" "${user_owner[@]}"
