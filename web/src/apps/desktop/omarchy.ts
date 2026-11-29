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
	commands: ["omarchy-desktop"],
} satisfies TerminalApp;
