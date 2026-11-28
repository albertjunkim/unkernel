// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 albertjunkim
// A check of the Arch image's desktop (omarchy-desktop) on Node: a boot of
// KERNEL with IMAGE as the distro, a display (WxH, default 1280x800) on a
// 2D virtio-gpu device (no WebGL2 on Node: Mesa draws with llvmpipe, as the
// page does without guest GL), then omarchy-desktop as the user. It waits
// for Hyprland and the Omarchy shell (quickshell), presses Super+Return (a
// terminal), and writes into OUT the screenshots it took (PNG, every
// --every seconds and at each step), the session's logs and a summary
// (summary.txt). Exit 0 when Hyprland ran and drew something other than one
// colour; the logs say the rest.
//
//   node guest/distro/arch/tools/desktop-check.ts KERNEL IMAGE OUT [--size WxH]
//        [--timeout SECONDS] [--every SECONDS] [--mem MiB] [--setup SCRIPT] [--long]
//
// --setup runs SCRIPT (sh, as root) after the boot, before the session (to
// try a setting: ~user/.config/omarchy-desktop/env is read by
// omarchy-desktop); --long keeps taking screenshots until the timeout
// instead of stopping once the terminal is up.
import { mkdirSync, writeFileSync } from "node:fs";
import { deflateSync } from "node:zlib";
import { createKernel } from "../../../../js/node.ts";

const [kernelPath, imagePath, out, ...rest] = process.argv.slice(2);
if (!kernelPath || !imagePath || !out) {
	console.error("usage: desktop-check.ts KERNEL IMAGE OUT [--size WxH] [--timeout S] [--every S] [--mem MiB]");
	process.exit(2);
}
const opt = (name: string, def: string) => {
	const i = rest.indexOf(name);
	return i >= 0 && rest[i + 1] ? rest[i + 1]! : def;
};
const [width, height] = opt("--size", "1280x800").split("x").map(Number) as [number, number];
const timeout = Number(opt("--timeout", "1500")) * 1000;
const every = Number(opt("--every", "60")) * 1000;
const memoryMiB = Number(opt("--mem", "2048"));
const setup = opt("--setup", "");
const long = rest.includes("--long");
mkdirSync(out, { recursive: true });
const t0 = Date.now();
const secs = () => ((Date.now() - t0) / 1000).toFixed(0).padStart(5);
const summary: string[] = [];
const note = (s: string) => {
	const line = `${secs()} s  ${s}`;
	console.log(line);
	summary.push(line);
};

// --- PNG (RGB, no filter): what a screenshot needs, no dependency -----------------
const crcTable = new Uint32Array(256).map((_, n) => {
	let c = n;
	for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
	return c >>> 0;
});
const crc32 = (b: Uint8Array) => {
	let c = 0xffffffff;
	for (const x of b) c = crcTable[(c ^ x) & 0xff]! ^ (c >>> 8);
	return (c ^ 0xffffffff) >>> 0;
};
function png(w: number, h: number, rgba: Uint8ClampedArray): Buffer {
	const raw = Buffer.alloc(h * (1 + w * 3));
	for (let y = 0; y < h; y++) {
		raw[y * (1 + w * 3)] = 0;
		for (let x = 0; x < w; x++) {
			const s = (y * w + x) * 4, d = y * (1 + w * 3) + 1 + x * 3;
			raw[d] = rgba[s]!; raw[d + 1] = rgba[s + 1]!; raw[d + 2] = rgba[s + 2]!;
		}
	}
	const chunk = (type: string, data: Buffer) => {
		const td = Buffer.concat([Buffer.from(type, "ascii"), data]);
		const len = Buffer.alloc(4); len.writeUInt32BE(data.length);
		const crc = Buffer.alloc(4); crc.writeUInt32BE(crc32(td));
		return Buffer.concat([len, td, crc]);
	};
	const ihdr = Buffer.alloc(13);
	ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4); ihdr[8] = 8; ihdr[9] = 2;
	return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk("IHDR", ihdr), chunk("IDAT", deflateSync(raw, { level: 6 })), chunk("IEND", Buffer.alloc(0))]);
}

// --- the machine ---------------------------------------------------------------------
const { readFileSync } = await import("node:fs");
const vm = await createKernel({
	kernel: new Uint8Array(readFileSync(kernelPath)),
	memoryMiB,
	distro: imagePath,
	display: { width, height, dpi: 96 },
	gpu: true,
	log: () => {},
	consoleSize: { cols: 120, rows: 30 },
});
const sh = async (script: string, user: "root" | "user" = "root", ms = 120_000) => {
	const r = await vm.exec("sh", ["-c", script], { timeout: ms, user });
	return { code: r.exitCode, out: String(r.stdout) + String(r.stderr) };
};
let shots = 0;
const shot = async (label: string) => {
	const f = await vm.readFrame();
	if (!f) { note(`screenshot ${label}: no frame`); return null; }
	const name = `${String(++shots).padStart(2, "0")}-${label}.png`;
	writeFileSync(`${out}/${name}`, png(f.width, f.height, f.data));
	// How many distinct colours (sampled): one means nothing was drawn.
	const seen = new Set<number>();
	for (let i = 0; i < f.data.length; i += 4 * 97) seen.add((f.data[i]! << 16) | (f.data[i + 1]! << 8) | f.data[i + 2]!);
	const g = (vm.stats() as { gpu?: Record<string, unknown> }).gpu;
	note(`screenshot ${name}: ${f.width}x${f.height}, ${seen.size} colours sampled; virtio-gpu ${g ? JSON.stringify(g) : "-"}`);
	return seen.size;
};

let ok = false;
try {
	await sh("true");
	note("booted");
	note((await sh("cat /usr/lib/kw-image; ls -l /dev/dri /dev/input; id user")).out.trim().replace(/\n/g, " | "));
	if (setup) note(`setup: ${(await sh(setup)).out.trim().slice(0, 500)}`);
	await sh("setsid -f su - user -c 'omarchy-desktop > /tmp/omarchy-desktop.out 2>&1' < /dev/null > /dev/null 2>&1");
	note("omarchy-desktop started");
	let hypr = false, shell = false, term = false, last = Date.now(), colours = 0;
	while (Date.now() - t0 < timeout) {
		await new Promise((r) => setTimeout(r, 10_000));
		const ps = (await sh("pgrep -x Hyprland >/dev/null && echo H; pgrep -x quickshell >/dev/null && echo Q; pgrep -x foot >/dev/null && echo F; pgrep -f omarchy-desktop >/dev/null && echo D")).out;
		if (!hypr && ps.includes("H")) { hypr = true; note("Hyprland is running"); colours = (await shot("hyprland")) ?? 0; }
		if (!shell && ps.includes("Q")) { shell = true; note("the Omarchy shell (quickshell) is running"); }
		if (hypr && !ps.includes("H")) { note("Hyprland exited"); break; }
		if (!ps.includes("D") && !hypr) { note("omarchy-desktop exited before Hyprland ran"); break; }
		if (shell && !term && Date.now() - t0 > 0) {
			// Give the shell a minute to draw, then Super+Return: a terminal (foot).
			await new Promise((r) => setTimeout(r, 60_000));
			colours = (await shot("shell")) ?? colours;
			vm.evdev?.key(125, true); vm.evdev?.key(28, true); vm.evdev?.key(28, false); vm.evdev?.key(125, false);
			term = true;
			note("pressed Super+Return");
		}
		if (term && ps.includes("F") && !long) { note("foot is running"); await new Promise((r) => setTimeout(r, 30_000)); colours = (await shot("terminal")) ?? colours; break; }
		if (Date.now() - last >= every) { last = Date.now(); colours = (await shot("t")) ?? colours; }
	}
	ok = hypr && colours > 1;
	if (!term) await shot("end");
} catch (e) {
	note(`error: ${(e as Error).message}`);
} finally {
	const logs = await sh(`
		for f in /tmp/omarchy-desktop.out /var/log/seatd.log /home/user/.local/state/omarchy-desktop/*.log /run/user/1000/hypr/*/hyprland.log; do
			[ -f "$f" ] || continue; echo "===== $f"; tail -c 200000 "$f"
		done
		echo "===== ps"; ps -eo pid,etime,time,rss,comm --sort=-time | head -30
		echo "===== eglinfo"; command -v eglinfo >/dev/null && LIBGL_ALWAYS_SOFTWARE=1 eglinfo -B -p gbm 2>&1 | head -20
	`, "root", 180_000).catch((e) => ({ code: 1, out: String(e) }));
	writeFileSync(`${out}/logs.txt`, logs.out);
	note(ok ? "PASS: Hyprland drew the desktop" : "FAIL: see logs.txt");
	writeFileSync(`${out}/summary.txt`, summary.join("\n") + "\n");
	process.exit(ok ? 0 : 1);
}
