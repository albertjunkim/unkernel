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
#   /etc/pacman.d/rex.conf    Superlogical's [rex] (pins.sh REX_*), included
#                             from pacman.conf, its key locally signed, and
#                             rex from it: only where it has an aarch64
#                             database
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
#                             package installs it), without the manual; its
#                             /etc/profile.d/omarchy.sh and its fastfetch,
#                             mpv, xdg and xkb configs
#   /etc/skel                 as Omarchy's package leaves it: ~/.bashrc,
#                             ~/.config (all of config/: Hyprland, the shell,
#                             foot, the terminal apps), its desktop entries,
#                             Neovim's config (omarchy-nvim's, its plugins
#                             fetched ahead), its virtual machine toggles,
#                             its migrations marked done, and the
#                             OMARCHY_THEME theme applied (kw-omarchy-theme)
#   no "alarm" user           Arch Linux ARM's default account (uid 1000) is
#                             removed, and root has no password: build.sh
#                             adds the image's user
#   /usr/lib/kw-arch-release  ARCH_VERSION (today, UTC), OMARCHY_VERSION,
#                             OMARCHY_COMMIT and REX (rex's version, or none)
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

# Superlogical's [rex] (pins.sh REX_*), as its instructions add it, where it
# has packages for aarch64: the key only if it is REX_KEY and nothing else.
rex=
if ! curl -fsSL --retry 3 -o /tmp/rex.asc "$REX_KEY_URL"; then
	say "rex: cannot fetch $REX_KEY_URL: no [rex]"
elif [ "$(gpg --batch --with-colons --show-keys /tmp/rex.asc 2>/dev/null |
	awk -F: '$1 == "pub" { p = 1; next } p && $1 == "fpr" { print $10; p = 0 }')" != "$REX_KEY" ]; then
	say "rex: $REX_KEY_URL is not (only) the key $REX_KEY"; exit 1
elif ! curl -fsS --retry 3 -r 0-0 -o /dev/null "${REX_SERVER//\$arch/aarch64}/rex.db"; then
	say "rex: ${REX_SERVER//\$arch/aarch64} has no rex.db (no aarch64 packages): no [rex]"
else
	pacman-key --add /tmp/rex.asc
	pacman-key --lsign-key "$REX_KEY"
	printf '[rex]\nSigLevel = Required DatabaseRequired\nServer = %s\n' "$REX_SERVER" > /etc/pacman.d/rex.conf
	chmod 644 /etc/pacman.d/rex.conf
	grep -qxF 'Include = /etc/pacman.d/rex.conf' "$conf" || echo 'Include = /etc/pacman.d/rex.conf' >> "$conf"
	rex=1
fi
rm -f /tmp/rex.asc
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
# rex from [rex] (above); its repository stays for pacman -Syu either way.
rex_pkg=none
if [ -n "$rex" ]; then
	if pacman -S --noconfirm --needed rex/rex; then
		rex_pkg=$(pacman -Q rex | cut -d' ' -f2)
	else
		say "rex: [rex] has no rex for aarch64"
	fi
fi
# seatd's group, which omarchy-desktop's user is in (build.sh), where its
# package's sysusers file did not make it.
getent group seat >/dev/null || groupadd -r seat

# --- Omarchy --------------------------------------------------------------------
mkdir -p /usr/share/omarchy
cp -a "$om/." /usr/share/omarchy/
rm -rf /usr/share/omarchy/manual
chown -R root:root /usr/share/omarchy
# Its system files that apply here (not its login manager's, boot's,
# printers', firewall's or name service's: nsswitch.conf wants mDNS).
install -Dm644 "$om/etc/profile.d/omarchy.sh" /etc/profile.d/omarchy.sh
for d in fastfetch mpv xdg xkb; do
	[ ! -d "$om/etc/$d" ] || { mkdir -p "/etc/$d"; cp -a "$om/etc/$d/." "/etc/$d/"; }
done
echo LANG=C.UTF-8 > /etc/locale.conf

# The user's files, as Omarchy's package leaves /etc/skel (which
# omarchy-reinstall-configs copies over a home): its .bashrc, every config
# (config/: Hyprland's, the shell's, foot's, the terminal apps'), its web
# apps' desktop entries, Neovim's, the theme, the toggles Omarchy's
# installer sets in a virtual machine (no animations, blur or shadows;
# opaque windows: here the browser's GPU or llvmpipe draws every frame), and
# every migration marked done (they bring an older install up to this one).
skel=/etc/skel
install -m644 "$om/default/bashrc" "$skel/.bashrc"
mkdir -p "$skel/.config" "$skel/.local/share/applications" "$skel/.local/state/omarchy/toggles/hypr" \
	"$skel/.local/state/omarchy/migrations"
cp -a "$om/config/." "$skel/.config/"
[ ! -d "$om/applications" ] || cp -a "$om/applications/." "$skel/.local/share/applications/"
for t in no-animations window-opaque; do
	[ ! -f "$om/default/hypr/toggles/$t.lua" ] || cp "$om/default/hypr/toggles/$t.lua" "$skel/.local/state/omarchy/toggles/hypr/"
done
for m in "$om"/migrations/*.sh; do [ ! -f "$m" ] || : > "$skel/.local/state/omarchy/migrations/${m##*/}"; done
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
	echo "REX=$rex_pkg"
} > /usr/lib/kw-arch-release
say "done: $(pacman -Qq | wc -l) packages"
