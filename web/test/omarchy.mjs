// SPDX-License-Identifier: MIT
// Copyright (C) 2026 albertjunkim
// Omarchy's desktop in the real page (headless Chromium): the built page
// (web/.output, with an Arch image) loaded on Arch with guest GL (virgl on
// the browser's WebGL2; Chromium's is SwiftShader here, without --gpu) or
// without (--gl 0: a 2D device, llvmpipe), no network, no data disk. It
// starts omarchy-desktop as the user, then every --every seconds reads the
// display's frame back (vm.readFrame(): the KMS scanout) into OUT as a PNG
// with the GL and virtio-gpu counters, presses Super+Return once the shell
// runs, and at the end saves the session's logs (logs.txt). Exit 0 when
// Hyprland ran and a frame had more than one colour.
//
//   node web/test/omarchy.mjs [--port 8093] [--out DIR] [--timeout S] [--every S] [--gl 0|1] [--cpus N] [--size WxH]
import { spawn } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { findChrome, opt, sleep, startServer } from "./lib.mjs";

/** Headless Chromium with WebGL2 on SwiftShader (as test/gl/page-check.mjs), one page, over DevTools. */
async function openGlPage() {
	const profile = mkdtempSync(join(tmpdir(), "kw-omarchy-"));
	const dport = 30000 + Math.floor(Math.random() * 20000);
	const chrome = spawn(process.env.CHROME || findChrome(), [
		"--headless=new", "--no-sandbox", "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--hide-scrollbars",
		`--remote-debugging-port=${dport}`, `--user-data-dir=${profile}`, "about:blank",
	], { stdio: ["ignore", "ignore", "ignore"] });
	let target;
	for (let i = 0; i < 100 && !target; i++) {
		await sleep(100);
		try { target = (await (await fetch(`http://127.0.0.1:${dport}/json/list`)).json()).find((t) => t.type === "page"); } catch {}
	}
	if (!target) { chrome.kill("SIGKILL"); throw new Error("chrome did not start"); }
	const ws = new WebSocket(target.webSocketDebuggerUrl);
	await new Promise((r, j) => { ws.onopen = r; ws.onerror = j; });
	let id = 0;
	const pending = new Map(), exceptions = [], consoleLines = [];
	ws.onmessage = (m) => {
		const msg = JSON.parse(m.data);
		if (msg.id && pending.has(msg.id)) { pending.get(msg.id)(msg); pending.delete(msg.id); }
		if (msg.method === "Runtime.consoleAPICalled") consoleLines.push(msg.params.args.map((a) => a.value ?? a.description).join(" "));
		if (msg.method === "Runtime.exceptionThrown") exceptions.push(msg.params.exceptionDetails.exception?.description ?? msg.params.exceptionDetails.text);
	};
	const send = (method, params = {}) => new Promise((r) => { pending.set(++id, r); ws.send(JSON.stringify({ id, method, params })); });
	const evaluate = async (expression) => {
		const r = await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true });
		if (r.result?.exceptionDetails) throw new Error(`evaluate failed: ${r.result.exceptionDetails.exception?.description ?? expression.slice(0, 80)}`);
		return r.result?.result?.value;
	};
	await send("Runtime.enable");
	await send("Page.enable");
	return {
		send, evaluate, exceptions, consoleLines,
		emulate: (m) => send("Emulation.setDeviceMetricsOverride", m),
		async close() { try { ws.close(); } catch {} chrome.kill("SIGKILL"); await sleep(500); rmSync(profile, { recursive: true, force: true }); },
	};
}

const port = Number(opt("port", "8093"));
const out = opt("out", "/tmp/omarchy-page");
const timeout = Number(opt("timeout", "1200")) * 1000;
const every = Number(opt("every", "60")) * 1000;
const gl = opt("gl", "1");
const cpus = opt("cpus", "1");
const [w, h] = opt("size", "1280x860").split("x").map(Number);
mkdirSync(out, { recursive: true });
const t0 = Date.now();
const lines = [];
const note = (s) => {
	const l = `${((Date.now() - t0) / 1000).toFixed(0).padStart(5)} s  ${s}`;
	console.log(l);
	lines.push(l);
};

const server = await startServer({ port });
const page = await openGlPage();
let ok = false;
try {
	await page.emulate({ width: w, height: h, deviceScaleFactor: 1, mobile: false });
	await page.send("Page.navigate", { url: `http://127.0.0.1:${port}/?distro=arch&data=0&net=0&gl=${gl}&cpus=${cpus}` });
	for (let i = 0; i < 600 && !(await page.evaluate("typeof globalThis.KW?.ready === 'function' && !!globalThis.KW.config").catch(() => false)); i++) await sleep(200);
	await page.evaluate("KW.ready().then(() => 1)");
	note(`booted: ${await page.evaluate("JSON.stringify({ guest: KW.config.guest, gl: KW.config.gl, gpu: KW.config.gpu, glWhy: KW.config.glWhy, cpus: KW.config.cpus })")}`);
	const exec = (cmd, ms = 120000) => page.evaluate(`KW.vm.exec("sh", ["-c", ${JSON.stringify(cmd)}], { user: "root", timeout: ${ms} }).then((r) => r.stdout + r.stderr)`);
	note(await exec("cat /usr/lib/kw-image; ls /dev/dri; grep -o 'kw.gl=1' /proc/cmdline"));
	await exec("setsid -f su - user -c 'omarchy-desktop > /tmp/omarchy-desktop.out 2>&1' </dev/null >/dev/null 2>&1");
	note("omarchy-desktop started");
	let n = 0, hypr = false, shell = false, pressed = false, colours = 0, last = 0;
	const shot = async (label) => {
		const r = await page.evaluate(`(async () => {
			const f = await KW.vm.readFrame();
			if (!f) return null;
			const c = new OffscreenCanvas(f.width, f.height);
			c.getContext("2d").putImageData(new ImageData(new Uint8ClampedArray(f.data), f.width, f.height), 0, 0);
			const seen = new Set();
			for (let i = 0; i < f.data.length; i += 4 * 97) seen.add((f.data[i] << 16) | (f.data[i + 1] << 8) | f.data[i + 2]);
			const b = new Uint8Array(await (await c.convertToBlob({ type: "image/png" })).arrayBuffer());
			let s = "";
			for (let i = 0; i < b.length; i += 32768) s += String.fromCharCode(...b.subarray(i, i + 32768));
			const st = KW.vm.stats();
			return { png: btoa(s), w: f.width, h: f.height, colours: seen.size, gl: KW.vm.gl ? JSON.stringify(KW.vm.gl.status) : "-", gpu: JSON.stringify(st.gpu ?? null), glgpu: KW.vm.gl?.gpu ? JSON.stringify(KW.vm.gl.gpu.stats ?? null) : "-" };
		})()`);
		if (!r) { note(`${label}: no frame`); return 0; }
		const name = `${String(++n).padStart(2, "0")}-${label}.png`;
		writeFileSync(`${out}/${name}`, Buffer.from(r.png, "base64"));
		note(`${name}: ${r.w}x${r.h}, ${r.colours} colours; gl ${r.gl}; virtio-gpu ${r.gpu}; 3D ${r.glgpu}`);
		return r.colours;
	};
	while (Date.now() - t0 < timeout) {
		await sleep(10000);
		const ps = await exec("pgrep -x Hyprland >/dev/null && echo H; pgrep -x quickshell >/dev/null && echo Q; pgrep -x foot >/dev/null && echo F; pgrep -f omarchy-desktop >/dev/null && echo D");
		if (!hypr && ps.includes("H")) { hypr = true; note("Hyprland is running"); }
		if (!shell && ps.includes("Q")) { shell = true; note("the shell (quickshell) is running"); }
		if (hypr && !ps.includes("H")) { note("Hyprland exited"); break; }
		if (!hypr && !ps.includes("D")) { note("omarchy-desktop exited before Hyprland ran"); break; }
		if (shell && !pressed && Date.now() - t0 > 120000) {
			await page.evaluate("(() => { const e = KW.vm.evdev; e.key(125, true); e.key(28, true); e.key(28, false); e.key(125, false); return 1; })()");
			pressed = true;
			note("pressed Super+Return");
		}
		if (Date.now() - last >= every) { last = Date.now(); colours = Math.max(colours, await shot("t")); }
	}
	await shot("end");
	ok = hypr && colours > 1;
	const logs = await exec(`for f in /tmp/omarchy-desktop.out /home/user/.local/state/omarchy-desktop/*.log /run/user/1000/hypr/*/hyprland.log; do [ -f "$f" ] && { echo "===== $f"; tail -c 150000 "$f"; }; done; echo "===== ps"; ps -eo pid,etime,time,rss,comm --sort=-time | head -25`, 180000).catch((e) => String(e));
	writeFileSync(`${out}/logs.txt`, logs);
	if (page.exceptions.length) writeFileSync(`${out}/exceptions.txt`, page.exceptions.join("\n"));
	writeFileSync(`${out}/console.txt`, page.consoleLines.join("\n"));
} catch (e) {
	note(`error: ${e.message}`);
} finally {
	note(ok ? "PASS" : "FAIL");
	writeFileSync(`${out}/summary.txt`, lines.join("\n") + "\n");
	await page.close();
	await server.kill();
	process.exit(ok ? 0 : 1);
}
