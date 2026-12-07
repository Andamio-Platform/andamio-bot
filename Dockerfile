# Two stages, each image pinned by digest. Both carry the Node patch in .nvmrc;
# move all three together.
#
# Build stage: Debian slim (glibc), matching the runtime's C library, which the
# prebuilt better-sqlite3 binary links against.
FROM node:26-trixie-slim@sha256:0266f6c9d930c7e62881a56f737231ea23fc02b0e96703da0784a09032f71389 AS build

WORKDIR /app

# Install deps first for layer caching. `npm ci` is reproducible from the lockfile.
# --ignore-scripts: no dependency needs an install script (better-sqlite3 loads
# its bundled prebuilt binary), and without the flag `npm ci` tries to compile
# it from source, which this image has no toolchain for.
COPY package*.json ./
RUN npm ci --ignore-scripts

# Copy source and build (.dockerignore keeps out .env, data/, node_modules), then
# drop dev dependencies. The empty data/ gives the runtime a directory it owns.
COPY . .
RUN npm run build && npm prune --omit=dev && mkdir -p data

# Runtime stage: distroless. No shell, no package manager, no npm; it runs as
# nonroot (uid 65532) and its entrypoint is node.
FROM gcr.io/distroless/nodejs26-debian13:nonroot@sha256:856db4bb580bcae43603aeba041fb63ed778add6d65a48a09dcdf6005a271b2c

WORKDIR /app

COPY --from=build --chown=nonroot:nonroot /app/node_modules ./node_modules
COPY --from=build --chown=nonroot:nonroot /app/dist ./dist
COPY --from=build --chown=nonroot:nonroot /app/config ./config
COPY --from=build --chown=nonroot:nonroot /app/package.json ./
COPY --from=build --chown=nonroot:nonroot /app/data ./data

# SQLite (links + refresh tokens) lives at DB_PATH=/app/data/bot.sqlite. Attach a
# PERSISTENT volume mounted at /app/data, or every redeploy wipes connections and
# refresh tokens. The volume must be writable by uid 65532. NOTE: do not declare a
# Dockerfile `VOLUME` — Railway rejects it ("VOLUME ... is not supported, use
# Railway Volumes"); configure the mount in the host (Railway: add a Volume at
# /app/data). Other hosts: `docker run -v ...`.

# The callback web server binds to $PORT (host-injected), default 3000.
EXPOSE 3000

CMD ["dist/index.js"]
