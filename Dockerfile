# syntax=docker/dockerfile:1

# Multi-stage build. Base is pinned by digest (was `node:latest` — DOCK-01).
# node:22-bookworm-slim as of 2026-08-11.
ARG NODE_IMAGE=node:22-bookworm-slim@sha256:d649c27dae7ba0137b3cef5dd75baa422c08dc3d9e3fc0c23dfb172dc3cc6436

# ---- Stage 1: dependencies -------------------------------------------------
# Installs production dependencies only, from the committed lockfile, in an
# isolated stage so build-time tooling / npm cache never reach the final image.
FROM ${NODE_IMAGE} AS deps
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev

# ---- Stage 2: runtime ------------------------------------------------------
# Carries only the resolved node_modules + application source.
FROM ${NODE_IMAGE} AS runtime
ENV NODE_ENV=production
WORKDIR /app

# Bring in the already-installed production dependencies from the deps stage.
COPY --from=deps /app/node_modules ./node_modules
# Copy application source (respects .dockerignore — no .git/.env/docs/node_modules).
COPY . .

# Drop root — run as the unprivileged 'node' user the base image ships (DOCK-02).
USER node

EXPOSE 3000

# Container-level healthcheck so the orchestrator knows the app is actually
# serving, not just running (DOCK-05).
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
  CMD node -e "require('http').get('http://127.0.0.1:3000/',(r)=>process.exit(r.statusCode===200?0:1)).on('error',()=>process.exit(1))"

CMD ["node", "server.js"]
