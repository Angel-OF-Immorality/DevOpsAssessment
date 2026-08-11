# Pinned LTS slim base, by digest (was `node:latest` — DOCK-01).
# node:22-bookworm-slim as of 2026-08-11.
FROM node:22-bookworm-slim@sha256:d649c27dae7ba0137b3cef5dd75baa422c08dc3d9e3fc0c23dfb172dc3cc6436

WORKDIR /app

# Install production deps only, from the committed lockfile, for reproducible
# builds. Copy manifests first so this layer caches unless deps change (DOCK-04).
COPY package.json package-lock.json ./
RUN npm ci --omit=dev

# Copy the rest of the source (respects .dockerignore — no .git/.env/docs).
COPY . .

# Drop root — run as the unprivileged 'node' user the base image ships (DOCK-02).
USER node

EXPOSE 3000

# Container-level healthcheck so the orchestrator knows if the app is actually
# serving, not just running (DOCK-05).
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
  CMD node -e "require('http').get('http://127.0.0.1:3000/',(r)=>process.exit(r.statusCode===200?0:1)).on('error',()=>process.exit(1))"

CMD ["node", "server.js"]
