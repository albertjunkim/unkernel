# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 albertjunkim
# Pinned inputs of the Arch Linux ARM + Omarchy image, sourced by build.sh
# and tools/prepare-rootfs.sh.
#
# The image is made in two steps, because Arch is a rolling release with no
# dated root file system to pin:
#
#   1. tools/prepare-rootfs.sh (an aarch64 Linux host with docker: CI's
#      ubuntu-24.04-arm runner, .github/workflows/arch.yml): Arch Linux
#      ARM's generic aarch64 root file system (ALARM_URL, the newest, checked
#      against Arch Linux ARM's build key, keys/ALARM_KEY.asc), upgraded by
#      pacman, with the packages of ./packages from Arch Linux ARM and
#      Omarchy's repository, and Omarchy itself (OMARCHY_COMMIT, a release
#      tag of github.com/basecamp/omarchy) at /usr/share/omarchy with its
#      terminal configuration in /etc/skel. It writes
#      arch-omarchy-<YYYY.MM.DD>-aarch64.tar.gz.
#   2. build.sh: that tarball (ARCH_TARBALL=file, or the pinned ARCH_URL)
#      becomes the distro image, as Alpine's and Debian's do.
#
# ARCH_URL and ARCH_SHA256 pin a tarball of step 1 that a release of this
# repository carries; with neither set, build.sh needs ARCH_TARBALL.
ALARM_URL="http://os.archlinuxarm.org/os/ArchLinuxARM-aarch64-latest.tar.gz"
ALARM_KEY=68B3537F39A313B3E574D06777193F152BDBE6A6
ALARM_KEY_SHA256=6ce771e853f04a38a5b533cb33e61f877b9b06b58b6db051eb8a15d737a2332f
# Omarchy's package signing key (omarchy-keyring then carries it), fetched by
# fingerprint as Omarchy's own omarchy-update-keyring does.
OMARCHY_KEY=40DFB630FF42BCFFB047046CF0134EE680CAC571
OMARCHY_KEYSERVER=keys.openpgp.org
OMARCHY_VERSION=4.5.0
OMARCHY_REPO=https://github.com/basecamp/omarchy.git
OMARCHY_COMMIT=ac2690cd7be4f47e4a255f5e2e78d904d436b068
# The theme the image starts with (Omarchy's default).
OMARCHY_THEME="Tokyo Night"

# Superlogical's pacman repository, for rex (its terminal multiplexer), set
# up as its instructions do: the key from REX_KEY_URL, taken only if it is
# REX_KEY (its fingerprint) and nothing else, locally signed; [rex] in
# /etc/pacman.d/rex.conf (REX_SERVER: pacman expands $arch), included from
# /etc/pacman.conf. Only where the repository has a database for aarch64:
# a [rex] without one would fail every pacman -Sy in the guest.
REX_KEY=E28636AC71905C6DDE40C1EDFAA6B80F641307A7
REX_KEY_URL=https://pkgs.superlogical.com/rex/keys/rex.asc
# shellcheck disable=SC2016 # pacman expands $arch
REX_SERVER='https://pkgs.superlogical.com/rex/arch/snapshot/$arch'

# Claude Code and fx (releases.fx.sh) go into the user's home as the kw
# layer's shim installs them on first use (guest/base/rootfs/usr/lib/kw/bin/fx):
# the newest when the image is built (build.sh), or these versions.
KW_CLAUDE_VERSION="${KW_CLAUDE_VERSION:-}"
KW_FX_VERSION="${KW_FX_VERSION:-}"

ARCH_VERSION="${ARCH_VERSION:-}"
ARCH_TARBALL_NAME="arch-omarchy-${ARCH_VERSION:-unpinned}-aarch64.tar.gz"
ARCH_URL="${ARCH_URL:-}"
ARCH_SHA256="${ARCH_SHA256:-}"
