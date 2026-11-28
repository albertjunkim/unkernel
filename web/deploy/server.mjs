// SPDX-License-Identifier: MIT
// Copyright (C) 2026 albertjunkim
// The page's server in a container (web/Dockerfile): the built Nitro server
// (.output/server/index.mjs, which answers the page, its COOP/COEP headers
// and the images' Range requests) on 127.0.0.1:NITRO_PORT, behind a front on
// PORT that passes HTTP through as it is and answers WebSocket upgrades on
// /wisp/ with a Wisp server (@mercuryworkshop/wisp-js): the guest network of
// a page built with KW_WISP=/wisp/ (src/net.ts). The relay serves the page's
// own origin only (the Origin's host is the request's Host, or one of
// KW_WISP_ORIGINS), connects to public addresses only (wisp-js refuses
// private and loopback ones) and never to port 25.
//
//   PORT=8080 node web/deploy/server.mjs
//
// Environment: PORT (default 8080), NITRO_PORT (default PORT + 1),
// KW_OUTPUT (the Nitro server, default ../.output/server/index.mjs from this
// file), KW_WISP_ORIGINS (more origins the relay serves, comma-separated).
import { spawn } from "node:child_process";
import http from "node:http";
import net from "node:net";
import { fileURLToPath } from "node:url";
import { logging, server as wisp } from "@mercuryworkshop/wisp-js/server";

const PORT = Number(process.env.PORT || 8080);
const INNER = Number(process.env.NITRO_PORT || PORT + 1);
const OUTPUT = process.env.KW_OUTPUT || fileURLToPath(new URL("../.output/server/index.mjs", import.meta.url));
const ORIGINS = new Set((process.env.KW_WISP_ORIGINS || "").split(",").map((s) => s.trim()).filter(Boolean));

logging.set_level(logging.WARN);
wisp.options.port_blacklist = [25];
wisp.options.stream_limit_total = 512;
// Railway's (and most) front proxies put the client's address in X-Forwarded-For.
wisp.options.parse_real_ip_from = ["127.0.0.1", "::1", "::ffff:127.0.0.1", ...(process.env.KW_TRUSTED_PROXIES || "").split(",").filter(Boolean)];

const inner = spawn(process.execPath, [OUTPUT], {
	env: { ...process.env, PORT: String(INNER), NITRO_PORT: String(INNER), HOST: "127.0.0.1", NITRO_HOST: "127.0.0.1" },
	stdio: "inherit",
});
inner.on("exit", (code, signal) => {
	console.error(`page server exited (${signal ?? code}); stopping`);
	process.exit(code ?? 1);
});
for (const s of ["SIGTERM", "SIGINT"]) process.on(s, () => { inner.kill(s); process.exit(0); });

/** Whether an upgrade request comes from a page this relay serves. */
function allowed(req) {
	const origin = req.headers.origin;
	if (!origin) return false;
	try {
		const o = new URL(origin);
		return ORIGINS.has(o.origin) || o.host === req.headers.host;
	} catch {
		return false;
	}
}

const front = http.createServer((req, res) => {
	const up = http.request({ host: "127.0.0.1", port: INNER, method: req.method, path: req.url, headers: req.headers }, (r) => {
		res.writeHead(r.statusCode ?? 502, r.statusMessage || undefined, r.rawHeaders);
		r.pipe(res);
	});
	up.on("error", () => {
		if (!res.headersSent) res.writeHead(502, { "content-type": "text/plain" });
		res.end("the page server is not up yet\n");
	});
	req.pipe(up);
});

front.on("upgrade", (req, socket, head) => {
	const path = (req.url || "/").split("?")[0];
	if (path === "/wisp" || path.startsWith("/wisp/")) {
		if (!allowed(req)) {
			socket.end("HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n");
			return;
		}
		wisp.routeRequest(req, socket, head);
		return;
	}
	// Any other upgrade goes to the page server as it came.
	const up = net.connect(INNER, "127.0.0.1", () => {
		const lines = [`${req.method} ${req.url} HTTP/${req.httpVersion}`];
		for (let i = 0; i < req.rawHeaders.length; i += 2) lines.push(`${req.rawHeaders[i]}: ${req.rawHeaders[i + 1]}`);
		up.write(lines.join("\r\n") + "\r\n\r\n");
		if (head?.length) up.write(head);
		up.pipe(socket);
		socket.pipe(up);
	});
	up.on("error", () => socket.destroy());
	socket.on("error", () => up.destroy());
});

front.listen(PORT, () => console.log(`unkernel page on :${PORT} (page server :${INNER}, Wisp on /wisp/)`));
