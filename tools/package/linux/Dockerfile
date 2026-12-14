# Linux build environment with glibc 2.31 (Ubuntu 20.04): what is built here
# (GTK runner and app plugins) runs on every distribution with glibc >= 2.31.
# The Flutter engine and the Dart AOT binaries already need only GLIBC_2.18.
# Used by tools/package/linux/container.sh, not to be published.
FROM ubuntu:20.04

ARG FLUTTER_VERSION
ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8

# Tools of the Flutter Linux build (clang, cmake, ninja, GTK 3) and plugin
# libraries: libayatana-appindicator3 (tray_manager), libnotify
# (local_notifier). binutils for the glibc check with objdump.
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl git unzip xz-utils zip file binutils \
      clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev libstdc++-10-dev \
      libayatana-appindicator3-dev libnotify-dev \
    && rm -rf /var/lib/apt/lists/*

# Flutter from the git tag (the same CI uses, also for Linux arm64).
# The SDK stays writable by everyone: the container runs as the runner user.
RUN test -n "$FLUTTER_VERSION" \
    && git clone --depth 1 -b "$FLUTTER_VERSION" https://github.com/flutter/flutter.git /opt/flutter \
    && git config --system --add safe.directory '*' \
    && /opt/flutter/bin/flutter config --no-analytics --no-cli-animations \
    && /opt/flutter/bin/flutter precache --linux --no-android --no-ios --no-web \
    && /opt/flutter/bin/flutter --version \
    && chmod -R a+rwX /opt/flutter
ENV PATH=/opt/flutter/bin:/opt/flutter/bin/cache/dart-sdk/bin:$PATH
