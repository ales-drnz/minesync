# syntax=docker/dockerfile:1
# MineSync hub image: hub (Dart AOT), web UI (hub_web) and client downloads
# (/dl), multi-arch linux/amd64 and linux/arm64.
#
# From the repository root, with BuildKit (buildx):
#   docker buildx build --platform linux/amd64,linux/arm64 \
#     --build-arg VERSION=$(cat VERSION) -f deploy/Dockerfile .
#   docker build --build-arg VERSION=$(cat VERSION) -t minesync-hub -f deploy/Dockerfile .
# With the classic builder (Docker without buildx, for example on a NAS) the
# platform arguments are not set automatically: pass the host's ones and do
# NOT pass --platform (it would apply to the build stages too):
#   DOCKER_BUILDKIT=0 docker build --build-arg BUILDPLATFORM=linux/arm64 \
#     --build-arg TARGETARCH=arm64 -t minesync-hub -f deploy/Dockerfile .
#
# The build stages ALWAYS run on the builder's architecture
# ($BUILDPLATFORM): the web UI is compiled once for both architectures and
# the hub is cross-compiled with
# `dart compile exe --target-os linux --target-arch`. No qemu emulation: the
# final stage has no RUN instructions.
#
# deploy/dl/ (desktop downloads + update/) is filled by the release CI; it is
# empty for local builds, and the hub then shows an empty downloads page.

# Values for the classic builder; BuildKit overrides them.
ARG BUILDPLATFORM=linux/amd64
# The one place where the Flutter version is written: CI
# (.github/actions/flutter) and the Linux packages (tools/package/linux) read
# it from here. FLUTTER_COMMIT is the tag's commit, checked below: change them
# together. The pub workspace contains Flutter packages: even the hub,
# which is pure Dart, is resolved with `flutter pub get` and Flutter's Dart.
# Not 3.50 yet: on Linux arm64 what its Dart compiles asks for glibc 2.34, and
# MineSync runs from 2.31.
ARG FLUTTER_VERSION=3.47.5
ARG FLUTTER_COMMIT=6a19cca56475dbfba1478ee68d7bd0c2ef891da1
ARG DEBIAN_IMAGE=debian:12-slim
ARG RUNTIME_IMAGE=gcr.io/distroless/cc-debian12:nonroot

# --- SDK: Debian + Flutter (with its Dart) -----------------------------------
FROM --platform=$BUILDPLATFORM ${DEBIAN_IMAGE} AS sdk
ARG FLUTTER_VERSION
ARG FLUTTER_COMMIT
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl git unzip xz-utils brotli \
 && rm -rf /var/lib/apt/lists/*
RUN git clone --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git /opt/flutter \
 && test "$(git -C /opt/flutter rev-parse HEAD)" = "$FLUTTER_COMMIT"
ENV PATH=/opt/flutter/bin:/opt/flutter/bin/cache/dart-sdk/bin:$PATH \
    CI=true FLUTTER_SUPPRESS_ANALYTICS=true PUB_CACHE=/opt/pub-cache
# Dart SDK and web artifacts downloaded once, in this layer
RUN flutter config --no-analytics --no-cli-animations \
 && flutter precache --web --no-android --no-ios --no-linux --no-macos --no-windows --no-fuchsia \
 && dart --disable-analytics \
 && flutter --version

# --- Workspace sources and dependencies --------------------------------------
FROM sdk AS src
WORKDIR /src
# the pubspecs first: dependencies stay cached until they change
COPY pubspec.yaml pubspec.lock analysis_options.yaml ./
COPY packages/ms_protocol/pubspec.yaml packages/ms_protocol/
COPY packages/ms_core/pubspec.yaml packages/ms_core/
COPY packages/ms_minecraft/pubspec.yaml packages/ms_minecraft/
COPY packages/ms_session/pubspec.yaml packages/ms_session/
COPY packages/ms_l10n/pubspec.yaml packages/ms_l10n/
COPY packages/ms_ui/pubspec.yaml packages/ms_ui/
COPY packages/ms_views/pubspec.yaml packages/ms_views/
COPY packages/ms_modpack/pubspec.yaml packages/ms_modpack/
COPY packages/ms_log/pubspec.yaml packages/ms_log/
COPY apps/hub/pubspec.yaml apps/hub/
COPY apps/hub_web/pubspec.yaml apps/hub_web/
COPY apps/desktop/pubspec.yaml apps/desktop/
COPY apps/cli/pubspec.yaml apps/cli/
COPY apps/guard/pubspec.yaml apps/guard/
COPY apps/launcher/pubspec.yaml apps/launcher/
COPY tools/e2e/pubspec.yaml tools/e2e/
RUN flutter pub get --enforce-lockfile
COPY VERSION ./
COPY packages packages
COPY apps apps
RUN flutter pub get --enforce-lockfile --offline

# --- Web UI (architecture independent) --------------------------------------
FROM src AS web
# 1 = .br files next to .js/.mjs/.wasm/.json/.ttf/.otf (the hub serves them
# to clients that accept brotli); 0 = faster build, only gzip by the hub.
ARG BROTLI=1
WORKDIR /src/apps/hub_web
RUN flutter build web --wasm --release --no-web-resources-cdn --no-source-maps --base-href / \
 && cd build/web \
 && find . \( -name '*.symbols' -o -name '*.map' -o -name '*.gz' \) -type f -delete \
 && if [ "$BROTLI" = 1 ]; then \
      find . -type f \( -name '*.js' -o -name '*.mjs' -o -name '*.wasm' -o -name '*.json' \
        -o -name '*.ttf' -o -name '*.otf' \) -exec brotli -k -q 11 {} + ; \
    fi \
 && mv /src/apps/hub_web/build/web /out-web

# --- Hub, cross-compiled for the target architecture ------------------------
FROM src AS hub
ARG TARGETARCH=amd64
# If passed (CI), it must match VERSION: the image label and the version the
# hub reports cannot diverge.
ARG VERSION=
RUN set -eu; \
    if [ -n "$VERSION" ] && [ "$VERSION" != "$(cat VERSION)" ]; then \
      echo "VERSION=$VERSION but the VERSION file says $(cat VERSION)"; exit 1; fi; \
    case "$TARGETARCH" in amd64) A=x64;; arm64) A=arm64;; *) echo "arch $TARGETARCH not supported"; exit 1;; esac; \
    mkdir -p /out && \
    dart compile exe --target-os linux --target-arch "$A" apps/hub/bin/hub.dart -o /out/hub

# --- Downloads, data folder --------------------------------------------------
FROM --platform=$BUILDPLATFORM ${DEBIAN_IMAGE} AS files
COPY deploy/dl/ /out/dl/
# no hidden files (.gitkeep) in /dl; /data owned by the nonroot user (65532)
RUN find /out/dl -mindepth 1 -name '.*' -prune -exec rm -rf {} + \
 && chmod -R a+rX,go-w /out/dl \
 && mkdir -p /out/data && chown 65532:65532 /out/data

# --- Final image -------------------------------------------------------------
# distroless/cc: glibc + libgcc + libssl, tzdata, certificates; no shell.
# nonroot user = 65532. The Dart AOT binary links glibc dynamically.
FROM ${RUNTIME_IMAGE}
ARG VERSION=
ARG REVISION=
ARG SOURCE=
LABEL org.opencontainers.image.title="MineSync hub" \
      org.opencontainers.image.description="Self-hosted hub that syncs Minecraft server worlds between friends over a private ZeroTier network" \
      org.opencontainers.image.licenses="BSD-3-Clause" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${REVISION}" \
      org.opencontainers.image.source="${SOURCE}"
COPY LICENSE /app/LICENSE
COPY --from=hub /out/hub /app/hub
COPY --from=web /out-web /app/web
COPY --from=files /out/dl /app/dl
COPY --from=files --chown=65532:65532 /out/data /data
USER 65532:65532
WORKDIR /data
VOLUME /data
# 8084: HTTP (API, web UI, /dl). 53/udp+tcp: built-in DNS, only with
# MINESYNC_DNS_ZONE. With `network_mode: service:zerotier` the ports are not
# published: they are those of the ZeroTier container's network namespace.
# In a namespace of its own (bridge, Docker >= 20.10)
# net.ipv4.ip_unprivileged_port_start is 0: :53 opens even as nonroot.
EXPOSE 8084/tcp 53/udp 53/tcp
ENV MINESYNC_DATA=/data \
    MINESYNC_ADDR=:8084 \
    MINESYNC_WEB=/app/web \
    MINESYNC_DL=/app/dl
# Dart heap cap (old space, MB): dart:io reads up to ~4-6 MiB per event from
# the socket and those chunks stay in old space until mark-sweep runs; with
# no cap the RSS peak follows the throughput (measured). With the cap GC
# kicks in sooner. 256 rather than 128: with an 8 GB world the head and a
# generation read from disk (GC, metadata) sit in memory together and 128
# left little headroom.
# The push begin limit (16 MiB, defaultJsonLimit in apps/hub config.dart) and
# its two-at-a-time gate are sized against this cap: change them together.
ENV DART_VM_OPTIONS=--old_gen_heap_size=256
# No shell: the hub queries itself (GET / on MINESYNC_ADDR).
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --start-interval=2s --retries=3 \
    CMD ["/app/hub", "healthcheck"]
STOPSIGNAL SIGTERM
ENTRYPOINT ["/app/hub"]
