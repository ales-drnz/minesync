// The HEAD's minesync-pack.json file as seen by the web UI: only what the Mods
// tab needs (side, optional and disabled of each mod). Tolerant reading: a
// missing field takes the format's default (docs/design/modpack.md); an
// unreadable file counts as absent.
/// Name of the pack file in the server root.
const packFileName = 'minesync-pack.json';

/// A mod of the pack.
final class PackEntry {
  const PackEntry({
    required this.path,
    this.side = 'both',
    this.optional = false,
    this.disabled = false,
  });

  /// Path in the instance (`mods/x.jar`).
  final String path;

  /// `client`, `server` or `both`.
  final String side;
  final bool optional;
  final bool disabled;

  /// Name of the jar.
  String get file => path.substring(path.lastIndexOf('/') + 1);
}

/// The mods of the pack.
final class PackFile {
  const PackFile({this.mods = const []});

  final List<PackEntry> mods;

  /// Mods by jar name (lowercase).
  Map<String, PackEntry> get byFile => {for (final m in mods) m.file.toLowerCase(): m};

  /// The pack from already decoded JSON, or null if it is not a valid pack.
  static PackFile? fromJson(Object? j) {
    if (j is! Map<String, Object?> || j['format'] != 1) return null;
    if (j['minecraft'] is! String || j['loader'] is! String) return null;
    final list = j['mods'];
    return PackFile(
      mods: [
        if (list is List<Object?>)
          for (final m in list)
            if (m is Map<String, Object?> && m['path'] is String)
              PackEntry(
                path: m['path']! as String,
                side: m['side'] is String ? m['side']! as String : 'both',
                optional: m['optional'] == true,
                disabled: m['disabled'] == true,
              ),
      ],
    );
  }
}
