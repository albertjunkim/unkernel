# SPDX-License-Identifier: MIT
# Copyright (C) 2026 albertjunkim
# The page in a container, with its own Wisp relay (web/deploy/server.mjs),
# built from the repository's root:
#
#   docker build -f web/Dockerfile -t unkernel-page .
#   docker run -p 8080:8080 unkernel-page
#
# (Railway: a service from this repository with RAILWAY_DOCKERFILE_PATH=
# web/Dockerfile. Railway holds a deploy of a commit whose author is not in
# the workspace, such as the workflow's web/arch-release.txt commit by
# github-actions[bot], for approval in its dashboard.) The kernel bundle and the images (arch, alpine, debian,
# and their distros.json) come from a release of KW_RELEASE_REPO made by
# .github/workflows/arch.yml (KW_RELEASE: a tag, or latest; by default
# web/arch-release.txt's, which that workflow commits), checked against
# that distros.json, and go into the build output (KW_KERNEL, KW_DISTROS:
# web/scripts/kernel.ts), which serves them itself, with the release's GL
# renderer and Vulkan translator (KW_GL, KW_VK: guest GL and Vulkan on the
# browser's WebGL2 and WebGPU), else KW_GL_REPO's, else none. The page's
# guest network is the relay on its own origin (KW_WISP=/wisp/).
FROM node:24-bookworm-slim AS build
ARG KW_RELEASE_REPO=albertjunkim/unkernel
# A tag, or latest; empty: the one web/arch-release.txt names (the Arch
# workflow commits it with each release), else latest.
ARG KW_RELEASE=
# Where the GL renderer and the Vulkan translator come from when that
# release has none (its latest release): the page's guest GL needs them.
ARG KW_GL_REPO=pithings/unkernel
RUN apt-get update -q && apt-get install -y -q --no-install-recommends ca-certificates curl && rm -rf /var/lib/apt/lists/*
ENV COREPACK_ENABLE_DOWNLOAD_PROMPT=0
RUN corepack enable
WORKDIR /src
COPY web/package.json web/arch-release.tx[t] web/
RUN set -eu; \
	[ -n "$KW_RELEASE" ] || KW_RELEASE=$(cat web/arch-release.txt 2>/dev/null || echo latest); \
	echo "release: $KW_RELEASE_REPO $KW_RELEASE"; \
	base="https://github.com/$KW_RELEASE_REPO/releases"; \
	if [ "$KW_RELEASE" = latest ]; then url="$base/latest/download"; else url="$base/download/$KW_RELEASE"; fi; \
	mkdir -p /assets/distros /assets/gl /assets/vk; \
	curl -fsSL --retry 3 -o /assets/unkernel.wasm "$url/unkernel.wasm"; \
	gl() { curl -fsSL --retry 3 -o /assets/gl/virgl.mjs "$1/virgl.mjs" && curl -fsSL --retry 3 -o /assets/gl/virgl.wasm "$1/virgl.wasm" || { rm -f /assets/gl/*; return 1; }; }; \
	vk() { curl -fsSL --retry 3 -o /assets/vk/kwvk-naga.wasm "$1/kwvk-naga.wasm" || { rm -f /assets/vk/*; return 1; }; }; \
	up="https://github.com/$KW_GL_REPO/releases/latest/download"; \
	gl "$url" || { echo "no GL renderer in $KW_RELEASE: $KW_GL_REPO's"; gl "$up" || echo "no GL renderer"; }; \
	vk "$url" || { echo "no Vulkan translator in $KW_RELEASE: $KW_GL_REPO's"; vk "$up" || echo "no Vulkan translator"; }; \
	for f in distros.json arch.erofs alpine.erofs debian.erofs; do curl -fsSL --retry 3 -o "/assets/distros/$f" "$url/$f"; done; \
	node -e ' \
		const fs = require("fs"), crypto = require("crypto"); \
		const idx = JSON.parse(fs.readFileSync("/assets/distros/distros.json", "utf8")); \
		for (const d of idx.distros) { \
			const sum = crypto.createHash("sha256").update(fs.readFileSync("/assets/distros/" + d.file)).digest("hex"); \
			if (sum !== d.sha256) throw new Error(d.file + " does not match distros.json"); \
			console.log(d.name, d.image, d.size); \
		}'
COPY . .
RUN pnpm install --frozen-lockfile
RUN gl=0; [ ! -f /assets/gl/virgl.wasm ] || gl=/assets/gl; vk=0; [ ! -f /assets/vk/kwvk-naga.wasm ] || vk=/assets/vk; \
	KW_KERNEL=/assets/unkernel.wasm KW_DISTROS=/assets/distros KW_GL=$gl KW_VK=$vk KW_WISP=/wisp/ pnpm -C web build

FROM node:24-bookworm-slim
WORKDIR /app
COPY web/deploy/package.json web/deploy/package-lock.json ./deploy/
RUN cd deploy && npm ci --omit=dev --no-audit --no-fund
COPY web/deploy/server.mjs ./deploy/
COPY --from=build /src/web/.output ./.output
ENV NODE_ENV=production PORT=8080
EXPOSE 8080
CMD ["node", "deploy/server.mjs"]
