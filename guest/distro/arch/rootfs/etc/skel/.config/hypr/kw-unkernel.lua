# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 albertjunkim
# What Hyprland needs on the Arch image's display (omarchy-desktop), loaded
# last by ~/.config/hypr/hyprland.lua (build.sh adds the require): a
# software cursor (the page ignores virtio-gpu's cursor plane) and GTK's X
# apps at scale 1 (Omarchy sets 2, for HiDPI laptops). Omarchy's virtual
# machine toggles (no animations, blur or shadows; opaque windows) are in
# ~/.local/state/omarchy/toggles/hypr.

-- unkernel: the page draws no hardware cursor, so Hyprland draws its own.
hl.config({
  cursor = {
    no_hardware_cursors = 1,
  },
})
hl.env("GDK_SCALE", "1")
