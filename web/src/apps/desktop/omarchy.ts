// SPDX-License-Identifier: MIT
// Copyright (C) 2026 albertjunkim
// Omarchy: Omarchy's desktop (Hyprland, its shell's bar, launcher and menus,
// foot, its keys and themes) on the guest's DRM device, in the page's
// Display window (Arch). The image carries all of it; omarchy-desktop (the
// image's) starts udev, seatd and the system bus, then Hyprland on
// /dev/dri/card0: with guest GL, Mesa's virgl driver draws through the
// browser's WebGL2; without (the page then gives Arch a 2D device),
// llvmpipe on the CPU. The terminal tab stays with the session and says how
// far the start is (minutes on the emulated CPU: Hyprland's logo first, then
// the shell's bar and wallpaper); Ctrl-C there, or Super+Escape > Exit in the
// desktop, ends it.
import type { TerminalApp } from "../types.ts";

export default {
	id: "omarchy",
	title: "Omarchy",
	desc: "Omarchy's Hyprland desktop in the Display window (Arch): its logo at once, the bar after a few minutes",
	// Three tiled windows (crafted).
	icon: { svg: '<path d="M3 4a1 1 0 0 1 1-1h7v18H4a1 1 0 0 1-1-1Zm10-1h7a1 1 0 0 1 1 1v7h-8Zm0 10h8v7a1 1 0 0 1-1 1h-7Z"/>' },
	colors: ["#7aa2f7", "#1a1b26"],
	terminal: "window",
	// Hyprland and the shell take about 500 MiB: in 512 MiB (465 for the guest) they are killed for memory.
	needs: { display: true, memMiB: 1024 },
	packages: { arch: [] },
	files: {
		// Hyprland stops a config (re)load that runs longer than 1.5 s (LuaCaller.hpp, a constant),
		// which Omarchy's Lua config takes while the emulated CPU is busy (the start): the rest goes
		// unapplied, under an "execution timed out in config reload" error bar. An image whose
		// omarchy-desktop does not reload it itself (no retimed()) gets this check beside it: every
		// 30 s while Hyprland runs, a timed-out load is loaded again once the load average is below 3,
		// backing off up to 10 minutes while reloads keep timing out.
		"omarchy.sh": { mode: 0o755, content: `#!/bin/sh
# Omarchy's desktop (omarchy-desktop), and, where it lacks one, the check that
# reloads Hyprland's config after a load that timed out.
if ! grep -q retimed /usr/local/bin/omarchy-desktop 2>/dev/null; then
	(
		export XDG_RUNTIME_DIR="/run/user/$(id -u)"
		wait=30 seen=
		while sleep "$wait"; do
			if ! pgrep -x Hyprland >/dev/null; then [ -n "$seen" ] && exit 0; continue; fi
			seen=1
			hyprctl -i 0 configerrors 2>/dev/null | grep -q "timed out" || { wait=30; continue; }
			awk '{ exit !($1 < 3) }' /proc/loadavg || continue
			hyprctl -i 0 reload >/dev/null 2>&1
			sleep 5
			if hyprctl -i 0 configerrors 2>/dev/null | grep -q "timed out"; then
				wait=$((wait * 2)); [ "$wait" -le 600 ] || wait=600
			else
				echo "omarchy: reloaded Hyprland's config (it had timed out while the CPU was busy)" >&2; wait=30
			fi
		done
	) &
fi
exec omarchy-desktop "$@"
` },
	},
	commands: ["./omarchy.sh"],
} satisfies TerminalApp;
