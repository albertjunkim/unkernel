// SPDX-License-Identifier: MIT
// Copyright (C) 2026 albertjunkim
// The terminal emulator under every terminal of the page: wterm draws the
// rows and takes the keys (@wterm/dom), and its core parses what the guest's
// pty sends and keeps the screen and the history. By default that core is
// libghostty's (@wterm/ghostty: Ghostty's VT engine built to wasm): Unicode
// graphemes, every SGR attribute and underline style, the Kitty keyboard and
// graphics protocols, OSC 8 links, OSC 52 clipboard writes, OSC 133 shell
// marks and soft-wrap-aware copy, as Ghostty and rex (Superlogical's
// multiplexer, which renders with libghostty) see the same bytes. ?term=wterm
// takes wterm's own small core instead, as does any terminal whose Ghostty
// core fails to load (the reason goes to the console). Each terminal has a
// core of its own (its own wasm instance); the module is fetched and
// compiled once.
import { GhosttyCore } from "@wterm/ghostty";

/** The emulator the page's terminals use: "ghostty" (libghostty) unless ?term=wterm. */
export const TERM_ENGINE: "ghostty" | "wterm" =
	typeof location !== "undefined" && new URLSearchParams(location.search).get("term") === "wterm" ? "wterm" : "ghostty";

/** Lines of history each terminal keeps (wterms.ts TERM_OPTIONS has the same). */
const SCROLLBACK = 5000;

let warned = false;

/**
 * A new terminal core: libghostty's, or undefined for wterm's own (with
 * ?term=wterm, or when Ghostty's does not load). Never rejects. The caller
 * disposes it with its terminal (WTerm.destroy() leaves a core it was given).
 */
export async function termCore(): Promise<GhosttyCore | undefined> {
	if (TERM_ENGINE !== "ghostty") return undefined;
	try {
		return await GhosttyCore.load({ scrollbackLines: SCROLLBACK });
	} catch (e) {
		if (!warned) console.warn(`[host] terminal: libghostty's core did not load (${(e as Error)?.message ?? e}); wterm's own core instead`);
		warned = true;
		return undefined;
	}
}

/**
 * The console's core (terminal 0), loaded while the boot module loads, so
 * that boot.ts start() has it at once: wterm's own if it takes longer than
 * `ms` (that core, when it comes, is disposed).
 */
export async function consoleCore(ms = 5000): Promise<GhosttyCore | undefined> {
	const p = termCore();
	let late = false;
	const timeout = new Promise<undefined>((resolve) => setTimeout(() => { late = true; resolve(undefined); }, ms));
	const core = await Promise.race([p, timeout]);
	if (late) p.then((c) => c?.dispose());
	return core;
}
