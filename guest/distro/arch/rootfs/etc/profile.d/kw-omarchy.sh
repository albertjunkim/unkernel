# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 albertjunkim
# Omarchy in the Arch image's shells (login shells, and through
# /usr/lib/kw/shrc the others): its commands on PATH after the system's (its
# package would put them in /usr/bin; here /usr/share/omarchy is its tree),
# and, once per login shell on a terminal, the colours of the Omarchy theme
# in use sent to that terminal (kw-omarchy-theme osc: OSC 4, 10, 11 and 12
# for the page's wterm), since a theme's colours live in the terminal.

case ":$PATH:" in *":/usr/share/omarchy/bin:"*) ;; *) PATH=$PATH:/usr/share/omarchy/bin ;; esac
export PATH
if [ -n "${BASH_VERSION-}" ] && shopt -q login_shell && [ -t 1 ] && [ "${TERM:-dumb}" != dumb ]; then
	/usr/local/bin/kw-omarchy-theme osc 2>/dev/null || true
fi
