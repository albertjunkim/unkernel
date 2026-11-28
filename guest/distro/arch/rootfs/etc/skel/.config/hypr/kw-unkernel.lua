# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 albertjunkim
# What Hyprland needs on the Arch image's display (omarchy-desktop), loaded
# last by ~/.config/hypr/hyprland.lua (build.sh adds the require): a
# software cursor (the page ignores virtio-gpu's cursor plane), GTK's X
# apps at scale 1 (Omarchy sets 2, for HiDPI laptops), and Hyprland's logo
# and splash on the background (Omarchy turns both off) while the shell,
# whose wallpaper then covers them, takes its minutes to start. Omarchy's virtual
# machine toggles (no animations, blur or shadows; opaque windows) are in
# ~/.local/state/omarchy/toggles/hypr.

-- unkernel: the page draws no hardware cursor, so Hyprland draws its own;
-- and something on the screen at once: the shell draws the wallpaper only
-- after minutes under emulation, and Omarchy's background is black.
hl.config({
  cursor = {
    no_hardware_cursors = 1,
  },
  misc = {
    disable_hyprland_logo = false,
    disable_splash_rendering = false,
    force_default_wallpaper = 0,
    background_color = "rgb(1a1b26)",
  },
})
hl.env("GDK_SCALE", "1")
