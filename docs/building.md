# Building from source

You need [Flutter](https://docs.flutter.dev/get-started) 3.47.5, the version
the checks run on. The repository is a pub workspace with one lockfile.

## Try it on one PC

You can run the hub and the app together without ZeroTier.
`MINESYNC_DEV_USER` makes every request come from one development user.

```bash
git clone https://github.com/ales-drnz/minesync.git
cd minesync
flutter pub get --enforce-lockfile
(cd apps/hub_web && flutter build web --wasm --no-web-resources-cdn)
MINESYNC_DATA=/tmp/minesync-hub MINESYNC_ADDR=127.0.0.1:8084 \
  MINESYNC_DEV_USER=alice MINESYNC_ADMINS=dev-alice \
  MINESYNC_WEB=apps/hub_web/build/web dart run apps/hub/bin/hub.dart
```

In another terminal, start the app and enter `http://127.0.0.1:8084` as the
hub:

```bash
cd apps/desktop && flutter run -d linux   # or windows, or macos
```

To try two players at once, replace `MINESYNC_DEV_USER=alice` with
`MINESYNC_DEV_USERS=127.0.0.1=alice,127.0.0.2=bob`. Give the second app its own
configuration folder with `MINESYNC_CONFIG_DIR`, and the hub
`http://127.0.0.2:8084`.

## Build and check

```bash
tools/check.sh                                    # format, analysis and every test
dart compile exe apps/hub/bin/hub.dart -o build/minesync-hub
(cd apps/desktop && flutter build linux)          # or windows, or macos
docker build --build-arg VERSION=$(cat VERSION) -t minesync-hub -f deploy/Dockerfile .
```

Packages to give to other people are made by
[tools/package](../tools/package/README.md).

## What is where

| Folder | What it holds |
| :--- | :--- |
| `packages/ms_protocol` | API models and paths, shared by the hub and the apps |
| `packages/ms_core` | The sync engine: scan, hashing, pieces, pull and push |
| `packages/ms_minecraft` | Server layout, Java, `server.properties` and mods |
| `packages/ms_session` | The game session: lock, autosave, crash restarts and console |
| `packages/ms_modpack` | Modrinth, `.mrpack`, dependencies and server installers |
| `packages/ms_ui` | The pixel design system |
| `packages/ms_l10n` | Italian and English strings |
| `packages/ms_log` | Logging |
| `apps/hub` | The hub |
| `apps/hub_web` | The web pages of the hub, in Flutter |
| `apps/desktop` | The desktop app, in Flutter |
| `apps/cli` | The `minesync` command line |
| `apps/guard` | The supervisor of the Minecraft server process |
| `apps/launcher` | The launcher and the signed updates |
| `deploy` | Dockerfile, Compose example and a smoke test of the image |
| `docs` | Guides, designs and the behaviour rules |

The [architecture](design/architecture.md), the [protocol](design/protocol.md)
and the [behaviour rules](spec/behaviour.md) explain how the parts work
together.

## Screenshots

The apps draw the pictures in `imgs` themselves, from `apps/desktop/test/readme`
and `apps/hub_web/test/readme`. After a visual change, run this in each of the
two apps:

```bash
flutter test --update-goldens test/readme
```

The README shows WebP copies of them, in `imgs/figures`.

## Releases

Versions follow [Semantic Versioning](https://semver.org). Set the version in
`VERSION`, add its section to the [changelog](../CHANGELOG.md), commit, then
push a `vX.Y.Z` tag. CI builds and signs the packages for every system,
publishes the `X.Y.Z`, `X.Y` and `latest` images and drafts the GitHub release.
[Making a release](release.md) has every step.
