# Builds the website (website/) with the Godot web export under /speel/ and serves it with nginx.
FROM ubuntu:24.04 AS build
ARG GODOT_VERSION=4.7.2

RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl unzip python3 libfontconfig1 \
 && rm -rf /var/lib/apt/lists/*

# Godot + the single-threaded web template, in its own layer so Docker caches the big download.
RUN set -eux; \
    base=https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable; \
    mkdir -p /opt/godot /root/.local/share/godot/export_templates/${GODOT_VERSION}.stable; \
    cd /opt/godot; \
    curl -sSL -o godot.zip "$base/Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip"; \
    unzip -q godot.zip && mv Godot_v${GODOT_VERSION}-stable_linux.x86_64 /usr/local/bin/godot && rm godot.zip; \
    curl -sSL -o templates.tpz "$base/Godot_v${GODOT_VERSION}-stable_export_templates.tpz"; \
    unzip -q -j templates.tpz templates/web_nothreads_release.zip templates/version.txt \
      -d /root/.local/share/godot/export_templates/${GODOT_VERSION}.stable; \
    rm templates.tpz

WORKDIR /src
COPY . .
# In small steps: a single full import needs about 2 GB of memory.
RUN scripts/sync-godot-assets.sh \
 && mkdir -p /out/speel \
 && scripts/web-build.sh /out/speel/index.html \
 && ls -la /out/speel

# The landing page at /, the game at /speel/, plus the soundtrack and a press kit zip for the site.
RUN cp -r website/. /out/ \
 && mkdir -p /out/audio && cp public/audio/fatbike-flow.mp3 /out/audio/ \
 && python3 scripts/promo/presskit.py /out/perskit.zip

# The co-op relay's only dependency (server/): plain JavaScript, so it can be copied to the Alpine image below.
FROM node:22-alpine AS coop
WORKDIR /opt/coop
COPY server/package.json server/package-lock.json ./
RUN npm ci --omit=dev
COPY server/relay.js ./

# nginx for the site and the game, with the co-op relay next to it (docker/90-coop.sh, /coop in nginx.conf)
FROM nginx:alpine
RUN apk add --no-cache nodejs
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY docker/90-coop.sh /docker-entrypoint.d/90-coop.sh
RUN chmod +x /docker-entrypoint.d/90-coop.sh
COPY --from=coop /opt/coop /opt/coop
COPY --from=build /out /usr/share/nginx/html
EXPOSE 80
