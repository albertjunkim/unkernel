#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 albertjunkim
# Run by tools/prepare-rootfs.sh as root inside a container of Arch Linux
# ARM's root file system, with Omarchy at /kw/omarchy and guest/distro/arch
# at /kw/arch (both read-only), and OMARCHY_* from pins.sh in the
# environment. What it leaves is step 1's tree (pins.sh):
#
#   /etc/pacman.conf          Omarchy's for aarch64 (stable channel: the
#                             [omarchy] repository first, then Arch Linux
#                             ARM's core, extra and alarm), plus
#                             DisableSandbox (the guest kernel has no
#                             Landlock) and NoExtract for documentation and
#                             translations other than English
#   /etc/pacman.d/mirrorlist  Omarchy's stable mirror of Arch Linux ARM, then
#                             Arch Linux ARM's own (packages are signed
#                             either way)
#   /etc/pacman.d/gnupg       the keyring, populated with Arch Linux ARM's,
#                             Arch's and Omarchy's keys and trusting them,
#                             without the secret half of its master key
#                             (every image would share it): the guest makes
#                             a key of its own when pacman first updates a
#                             keyring (build.sh's rootfs: kw-pacman-keyring)
#   no package lists          /var/lib/pacman/sync is empty: Arch is rolling,
#                             so the first command is pacman -Syu
#   packages                  the system upgraded, ./packages installed;
#                             no kernel, firmware, initramfs generator,
#                             DHCP client or wireless tools (the guest's
#                             kernel and network come from unkernel)
#   /usr/share/omarchy        Omarchy at OMARCHY_COMMIT (OMARCHY_PATH, as its
#                             package installs it), without the manual and
#                             the themes' images and videos; its
#                             /etc/profile.d/omarchy.sh and fastfetch's
#                             config
#   /etc/skel                 Omarchy's ~/.bashrc and the terminal apps'
#                             configs (starship, btop, lazygit, git, tmux),
#                             Neovim's (omarchy-nvim's, its plugins fetched
#                             ahead), and the OMARCHY_THEME theme applied
#                             (kw-omarchy-theme)
#   no "alarm" user           Arch Linux ARM's default account (uid 1000) is
#                             removed, and root has no password: build.sh
#                             adds the image's user
#   /usr/lib/kw-arch-release  ARCH_VERSION (today, UTC), OMARCHY_VERSION and
#                             OMARCHY_COMMIT
set -euo pipefail
export LANG=C.UTF-8 TERM=dumb
om=/kw/omarchy
arch=/kw/arch
conf=/etc/pacman.conf
say() { echo "prepare-inside: $*" >&2; }

# --- pacman ---------------------------------------------------------------------
cp "$om/default/pacman/aarch64/pacman-stable.conf" "$conf"
grep -qx '\[omarchy\]' "$conf" && grep -qx '\[alarm\]' "$conf" ||
	{ say "Omarchy's pacman-stable.conf has no [omarchy] or [alarm] (upstream changed it?)"; exit 1; }
grep -qx DisableSandbox "$conf" || sed -i '/^\[options\]$/a DisableSandbox' "$conf"
sed -i '/^\[options\]$/a NoExtract = usr/share/locale/* !usr/share/locale/en* !usr/share/locale/locale.alias' "$conf"
sed -i '/^\[options\]$/a NoExtract = usr/share/help/* usr/share/doc/* usr/share/gtk-doc/* usr/share/info/*' "$conf"
{
	grep '^Server' "$om/default/pacman/aarch64/mirrorlist-stable"
	# shellcheck disable=SC2016 # pacman expands $arch and $repo
	echo 'Server = http://mirror.archlinuxarm.org/$arch/$repo'
} > /etc/pacman.d/mirrorlist

pacman-key --init
pacman-key --populate archlinuxarm
pacman-key --recv-keys "$OMARCHY_KEY" --keyserver "hkps://$OMARCHY_KEYSERVER"
pacman-key --lsign-key "$OMARCHY_KEY"
pacman -Syyu --noconfirm
pacman -S --noconfirm --needed archlinuxarm-keyring omarchy-keyring
pacman-key --populate

# What the guest does not use: unkernel is its kernel, and its kw layer does
# the network (DHCP with the base's udhcpc).
mapfile -t gone < <(pacman -Qq | grep -E '^(linux-aarch64(-headers)?|linux-firmware.*|mkinitcpio.*|uboot-.*|dhcpcd|netctl|wpa_supplicant|wireless_tools|wireless-regdb|iw|dialog|haveged|net-tools|firmware-.*|raspberrypi-.*)$' || true)
# One transaction: they need each other (linux-firmware its parts,
# linux-aarch64 mkinitcpio). One by one only what that left.
if [ ${#gone[@]} -gt 0 ] && ! pacman -Rns --noconfirm "${gone[@]}" >/dev/null; then
	for p in "${gone[@]}"; do
		pacman -Qq "$p" >/dev/null 2>&1 || continue
		pacman -Rns --noconfirm "$p" >/dev/null 2>&1 || say "kept $p (another package needs it)"
	done
fi

# ./packages: "a|b" the first one the repositories have, "?" optional.
want=()
while IFS= read -r line; do
	line=${line%%#*}
	line=${line//[[:space:]]/}
	[ -n "$line" ] || continue
	optional=0
	if [[ $line == *\? ]]; then optional=1; line=${line%\?}; fi
	IFS='|' read -ra alts <<< "$line"
	found=
	for a in "${alts[@]}"; do
		if pacman -Si "$a" >/dev/null 2>&1; then found=$a; break; fi
	done
	if [ -n "$found" ]; then
		want+=("$found")
	elif [ "$optional" = 1 ]; then
		say "no $line in the repositories: skipped"
	else
		say "no $line in the repositories"; exit 1
	fi
done < "$arch/packages"
pacman -S --noconfirm --needed "${want[@]}"

# --- Omarchy --------------------------------------------------------------------
mkdir -p /usr/share/omarchy
cp -a "$om/." /usr/share/omarchy/
rm -rf /usr/share/omarchy/manual
find /usr/share/omarchy/themes -type f \( -name '*.png' -o -name '*.jpg' -o -name '*.jpeg' -o -name '*.webp' -o -name '*.mp4' -o -name '*.webm' \) -delete
chown -R root:root /usr/share/omarchy
install -Dm644 "$om/etc/profile.d/omarchy.sh" /etc/profile.d/omarchy.sh
[ ! -f "$om/etc/fastfetch/config.jsonc" ] || install -Dm644 "$om/etc/fastfetch/config.jsonc" /etc/fastfetch/config.jsonc
echo LANG=C.UTF-8 > /etc/locale.conf

# The user's files, as Omarchy's installer leaves a home (install/user):
# its .bashrc, the configs of the terminal apps, Neovim's, the theme.
skel=/etc/skel
install -m644 "$om/default/bashrc" "$skel/.bashrc"
mkdir -p "$skel/.config"
for c in starship.toml btop lazygit git tmux; do
	[ ! -e "$om/config/$c" ] || cp -a "$om/config/$c" "$skel/.config/"
done
# omarchy-nvim puts its config into /etc/skel itself; else from its share.
if [ ! -e "$skel/.config/nvim" ] && [ -d /usr/share/omarchy-nvim/config ]; then
	cp -a /usr/share/omarchy-nvim/config "$skel/.config/nvim"
fi
HOME=$skel OMARCHY_PATH=/usr/share/omarchy PATH="/usr/share/omarchy/bin:$PATH" \
	"$arch/rootfs/usr/local/bin/kw-omarchy-theme" set --no-osc "$OMARCHY_THEME"

# Neovim's plugins ahead (lazy.nvim's sync, then the tree-sitter parsers,
# which need a compiler that leaves again), so that the first nvim in the
# guest does not clone and build them under emulation. Best effort: without
# them nvim fetches them itself on first use.
if command -v nvim >/dev/null && [ -d "$skel/.config/nvim" ]; then
	tmp_pkgs=()
	for p in gcc make; do pacman -Qq "$p" >/dev/null 2>&1 || tmp_pkgs+=("$p"); done
	[ ${#tmp_pkgs[@]} = 0 ] || pacman -S --noconfirm --needed "${tmp_pkgs[@]}" >/dev/null
	if HOME=$skel timeout 1200 nvim --headless '+Lazy! sync' +qa >/tmp/nvim.log 2>&1; then
		HOME=$skel timeout 1200 nvim --headless '+silent! TSUpdateSync' +qa >>/tmp/nvim.log 2>&1 ||
			say "nvim: the tree-sitter parsers were not built (nvim builds them on first use)"
		say "nvim: $(find "$skel/.local/share/nvim/lazy" -mindepth 1 -maxdepth 1 -type d | wc -l) plugins fetched"
	else
		tail -20 /tmp/nvim.log >&2
		say "nvim: Lazy sync failed (nvim fetches its plugins on first use)"
	fi
	# What nvim left running (Mason's installers, a parser build) stops
	# here: this script is the container's PID 1, so every other process
	# is one of them. Mason's tools, cut off, go too: nvim installs them
	# on first use.
	sleep 2
	for p in /proc/[0-9]*; do
		p=${p#/proc/}
		[ "$p" = $$ ] || kill -9 "$p" 2>/dev/null || true
	done
	sleep 1
	rm -rf "$skel/.local/state/nvim" "$skel/.cache" "$skel/.local/share/nvim/mason"
	[ ${#tmp_pkgs[@]} = 0 ] || pacman -Rns --noconfirm "${tmp_pkgs[@]}" >/dev/null
fi
chown -R root:root "$skel"

# --- accounts, identity, caches --------------------------------------------------
if id alarm >/dev/null 2>&1; then userdel -r alarm 2>/dev/null || userdel alarm; fi
usermod -p '*' root
: > /etc/machine-id
rm -f /etc/ssh/ssh_host_* /var/lib/systemd/random-seed
gpgconf --homedir /etc/pacman.d/gnupg --kill all 2>/dev/null || true
rm -rf /etc/pacman.d/gnupg/private-keys-v1.d /etc/pacman.d/gnupg/openpgp-revocs.d \
	/etc/pacman.d/gnupg/random_seed /etc/pacman.d/gnupg/S.* /etc/pacman.d/gnupg/*~
rm -rf /var/cache/pacman/pkg/* /var/lib/pacman/sync/* /var/log/* /root/.cache /root/.gnupg /tmp/*
{
	echo "ARCH_VERSION=$(date -u +%Y.%m.%d)"
	echo "OMARCHY_VERSION=$OMARCHY_VERSION"
	echo "OMARCHY_COMMIT=$OMARCHY_COMMIT"
} > /usr/lib/kw-arch-release
say "done: $(pacman -Qq | wc -l) packages"
