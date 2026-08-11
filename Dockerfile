# syntax=docker/dockerfile:1

# ---- Stage 1: dependencies -------------------------------------------------
# Full Node image (has npm) to install production deps reproducibly, in an
# isolated stage so build tooling / npm cache never reach the final image.
# Pinned by digest (node:22-bookworm-slim as of 2026-08-11).
FROM node:22-bookworm-slim@sha256:d649c27dae7ba0137b3cef5dd75baa422c08dc3d9e3fc0c23dfb172dc3cc6436 AS deps
WORKDIR /app
COPY package.json package-lock.json ./
# Cache the npm store across builds (faster rebuilds); production deps only;
# don't run package lifecycle scripts — supply-chain hardening, our deps need none.
RUN --mount=type=cache,target=/root/.npm \
    npm ci --omit=dev --ignore-scripts --no-audit --no-fund

# ---- Stage 2: runtime ------------------------------------------------------
# Distroless: no shell, no package manager, no busybox — minimal attack surface.
# Pinned by digest (gcr.io/distroless/nodejs22-debian12 as of 2026-08-11).
FROM gcr.io/distroless/nodejs22-debian12@sha256:8a3e96fe3345b5d83ecec2066e7c498139a02a6d1214e4f6c39f9ce359f3f5bc AS runtime
ENV NODE_ENV=production
WORKDIR /app

# Only resolved production deps + application source. Schema/compose/docs never
# belong in a runtime image and are excluded here (and via .dockerignore).
COPY --from=deps /app/node_modules ./node_modules
COPY package.json server.js config.js db.js auth.js otp.js sms.js validate.js logger.js healthcheck.js ./

# Run as a non-root UID — distroless defaults to root (65532 = the 'nonroot' user).
USER 65532:65532

EXPOSE 3000

# Shell-free healthcheck (distroless has no /bin/sh): exec form, absolute node path.
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
  CMD ["/nodejs/bin/node", "/app/healthcheck.js"]

# Distroless nodejs ENTRYPOINT is ["/nodejs/bin/node"], so CMD is just the script.
CMD ["server.js"]
