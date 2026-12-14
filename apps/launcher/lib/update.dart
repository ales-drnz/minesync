/// Signed update of the desktop app: install format, manifest, signature
/// verification and preparation of new versions. Used by the app (which
/// downloads) and by the launcher (which starts and rolls back).
library;

export 'src/install.dart';
export 'src/manifest.dart';
export 'src/pack.dart';
export 'src/semver.dart';
export 'src/stager.dart';
