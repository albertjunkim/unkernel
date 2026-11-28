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
#                             set NAME), also as omarchy-theme-set
#   user                      the default user of the console and kwtty
#                             sessions (uid 1000, bash, /home/user with
#                             /etc/skel's files: Omarchy's, and Neovim's
#                             plugins, which leave /etc/skel so that the
#                             image holds them once, and the README), in
#                             wheel, audio, video, input and users; sudo
#                             without a password (/etc/sudoers.d/kw-user).
#                             /etc/bash.bashrc sources /usr/lib/kw/shrc, so
#                             that every interactive shell gets the kw
#                             profile files, not only login shells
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

# --- boot ---------------------------------------------------------------------
# The hostname (the kw layer's rc sets it from /etc/hostname); DNS comes
# with the DHCP lease (/usr/lib/kw/udhcpc writes /etc/resolv.conf, which
# must be a file: Arch Linux ARM's is a link into systemd-resolved's /run).
echo unkernel > "$stage/etc/hostname"
printf '127.0.0.1\tlocalhost\n127.0.1.1\tunkernel\n::1\tlocalhost ip6-localhost ip6-loopback\n' > "$stage/etc/hosts"
rm -f "$stage/etc/resolv.conf"
: > "$stage/etc/resolv.conf"
install_tree "$here/rootfs" "$stage"
chmod 440 "$stage/etc/sudoers.d/kw-user"
install_common "$stage"

# --- the user -------------------------------------------------------------------
printf '\n%s\n%s\n' '# unkernel: the kw profile files in interactive shells that are not login shells too' \
	'[ -r /usr/lib/kw/shrc ] && . /usr/lib/kw/shrc' >> "$stage/etc/bash.bashrc"
install_user "$stage" /bin/bash wheel audio video input users
rm -rf "$stage/etc/skel/.local/share/nvim"
install_readme "$stage" arch NAME="Arch Linux ARM with Omarchy $omarchy" USERLAND="glibc, GNU coreutils, bash" \
	PKG="sudo pacman -S" MIRROR="Arch Linux ARM's and Omarchy's" DISTRO=arch REPO=https://github.com/albertjunkim/unkernel

distro_images arch "$stage" "$ARCH_TARBALL" "arch-$version" "${user_owner[@]}"
