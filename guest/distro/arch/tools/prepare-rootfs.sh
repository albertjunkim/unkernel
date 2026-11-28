#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 albertjunkim
# Step 1 of the Arch image (pins.sh): Arch Linux ARM's root file system with
# Omarchy's terminal setup, as a tarball that build.sh takes as its upstream
# (ARCH_TARBALL=file). Needs an aarch64 Linux host with docker, curl, git and
# gpg (pacman and Neovim run the image's own binaries: CI's ubuntu-24.04-arm
# runner, .github/workflows/arch.yml), and the network.
#
#   guest/distro/arch/tools/prepare-rootfs.sh OUT.tar.gz
#
#   1. Arch Linux ARM's generic aarch64 tarball (ALARM_URL), checked against
#      its detached signature by Arch Linux ARM's build key
#      (keys/ALARM_KEY.asc, itself checked by ALARM_KEY_SHA256).
#   2. Omarchy at OMARCHY_COMMIT (a shallow fetch of that commit, checked),
#      without its git metadata and its own tests.
#   3. In a container of the tarball (docker import), tools/prepare-inside.sh:
#      pacman -Syu with Omarchy's pacman.conf, the packages of ./packages,
#      Omarchy at /usr/share/omarchy, its terminal configuration in
#      /etc/skel, no kernel, firmware or default user.
#   4. The container's file system (docker export) without what docker adds
#      (/.dockerenv, /etc/hosts, /etc/hostname, /etc/resolv.conf, the mount
#      points) and without the contents of /dev, /proc, /sys, /run and /tmp,
#      gzipped to OUT.tar.gz. The version (YYYY.MM.DD, UTC) is in its
#      /usr/lib/kw-arch-release, and is all this prints on stdout (the
#      rest goes to stderr).
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"   # guest/distro/arch
. "$here/pins.sh"
out="$(realpath -m "${1:?usage: prepare-rootfs.sh OUT.tar.gz}")"
[ "$(uname -m)" = aarch64 ] || { echo "prepare-rootfs: needs an aarch64 host (the image's own pacman runs here)" >&2; exit 2; }
for c in docker curl git gpg python3; do
	command -v "$c" >/dev/null || { echo "prepare-rootfs: no $c" >&2; exit 2; }
done

work="$(mktemp -d)"
name="kw-arch-prep-$$"
cleanup() {
	docker rm -f "$name" >/dev/null 2>&1 || true
	docker rmi -f "$name:base" >/dev/null 2>&1 || true
	rm -rf "$work"
}
trap cleanup EXIT

# --- 1. Arch Linux ARM ------------------------------------------------------------
key="$here/keys/$ALARM_KEY.asc"
[ "$(sha256sum < "$key" | cut -d' ' -f1)" = "$ALARM_KEY_SHA256" ] ||
	{ echo "prepare-rootfs: $key does not match ALARM_KEY_SHA256" >&2; exit 1; }
export GNUPGHOME="$work/gnupg"
mkdir -m 700 "$GNUPGHOME"
gpg --batch --quiet --import "$key"
echo "prepare-rootfs: $ALARM_URL" >&2
curl -fL --retry 3 --retry-delay 5 -o "$work/alarm.tar.gz" "$ALARM_URL"
curl -fL --retry 3 --retry-delay 5 -o "$work/alarm.tar.gz.sig" "$ALARM_URL.sig"
# VALIDSIG's last field is the primary key's fingerprint.
gpg --batch --status-fd 1 --verify "$work/alarm.tar.gz.sig" "$work/alarm.tar.gz" 2>/dev/null |
	awk -v k="$ALARM_KEY" '$2 == "VALIDSIG" && $NF == k { ok = 1 } END { exit !ok }' ||
	{ echo "prepare-rootfs: $ALARM_URL has no good signature by $ALARM_KEY" >&2; exit 1; }

# --- 2. Omarchy -------------------------------------------------------------------
git init -q "$work/omarchy.git"
git -C "$work/omarchy.git" fetch -q --depth 1 "$OMARCHY_REPO" "$OMARCHY_COMMIT"
[ "$(git -C "$work/omarchy.git" rev-parse FETCH_HEAD)" = "$OMARCHY_COMMIT" ] ||
	{ echo "prepare-rootfs: $OMARCHY_REPO did not give $OMARCHY_COMMIT" >&2; exit 1; }
mkdir "$work/omarchy"
git -C "$work/omarchy.git" archive FETCH_HEAD | tar -x -C "$work/omarchy"
rm -rf "$work/omarchy.git" "$work/omarchy"/{test,oligarchy-tests,plans}

# --- 3. pacman and Omarchy in a container of it ------------------------------------
docker import --platform linux/arm64 "$work/alarm.tar.gz" "$name:base" >/dev/null
docker run --name "$name" --platform linux/arm64 \
	-v "$work/omarchy:/kw/omarchy:ro" -v "$here:/kw/arch:ro" \
	-e OMARCHY_KEY="$OMARCHY_KEY" -e OMARCHY_KEYSERVER="$OMARCHY_KEYSERVER" \
	-e OMARCHY_VERSION="$OMARCHY_VERSION" -e OMARCHY_COMMIT="$OMARCHY_COMMIT" \
	-e OMARCHY_THEME="$OMARCHY_THEME" \
	-e REX_KEY="$REX_KEY" -e REX_KEY_URL="$REX_KEY_URL" -e REX_SERVER="$REX_SERVER" \
	"$name:base" /bin/bash /kw/arch/tools/prepare-inside.sh >&2

# --- 4. the tarball ---------------------------------------------------------------
docker export "$name" | python3 -I "$here/tools/export-filter.py" "$out.tmp"
mv "$out.tmp" "$out"
version=$(tar -xzOf "$out" usr/lib/kw-arch-release | sed -n 's/^ARCH_VERSION=//p')
[ -n "$version" ] || { echo "prepare-rootfs: $out has no ARCH_VERSION in usr/lib/kw-arch-release" >&2; exit 1; }
echo "prepare-rootfs: $out ($(du -h "$out" | cut -f1))" >&2
echo "$version"
