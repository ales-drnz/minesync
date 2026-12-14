// The HEAD's minesync-pack.json file as seen by the web UI: only what the Mods
// tab needs (side, optional, disabled, source of each mod). Tolerant reading: a
// missing field takes the format's default (docs/design/modpack.md); an
// unreadable file counts as absent.
import 'dart:convert';

/// Name of the pack file in the server root.
const packFileName = 'minesync-pack.json';

/// A mod of the pack.
final class PackEntry {
  const PackEntry({
    required this.path,
    this.name,
    this.side = 'both',
    this.optional = false,
    this.disabled = false,
    this.source = 'manual',
    this.version,
    this.size = 0,
  });

  /// Path in the instance (`mods/x.jar`).
  final String path;
  final String? name;

  /// `client`, `server` or `both`.
  final String side;
  final bool optional;
  final bool disabled;

  /// `modrinth`, `curseforge` or `manual`.
  final String source;
  final String? version;
  final int size;

  /// Name of the jar.
  String get file => path.substring(path.lastIndexOf('/') + 1);
  bool get onClient => side != 'server';
}

/// The pack: version, loader and mods.
final class PackFile {
  const PackFile({
    required this.mcVersion,
    required this.loader,
    this.loaderVersion,
    this.mods = const [],
  });

  final String mcVersion;
  final String loader;
  final String? loaderVersion;
  final List<PackEntry> mods;

  /// Mods by jar name (lowercase).
  Map<String, PackEntry> get byFile => {for (final m in mods) m.file.toLowerCase(): m};

  /// The pack from already decoded JSON, or null if it is not a valid pack.
  static PackFile? fromJson(Object? j) {
    if (j is! Map<String, Object?> || j['format'] != 1) return null;
    final mc = j['minecraft'], loader = j['loader'];
    if (mc is! String || loader is! String) return null;
    final list = j['mods'];
    return PackFile(
      mcVersion: mc,
      loader: loader,
      loaderVersion: j['loaderVersion'] is String ? j['loaderVersion']! as String : null,
      mods: [
        if (list is List<Object?>)
          for (final m in list)
            if (m is Map<String, Object?> && m['path'] is String)
              PackEntry(
                path: m['path']! as String,
                name: m['name'] is String ? m['name']! as String : null,
                side: m['side'] is String ? m['side']! as String : 'both',
                optional: m['optional'] == true,
                disabled: m['disabled'] == true,
                source: m['source'] is String ? m['source']! as String : 'manual',
                version: m['versionNumber'] is String ? m['versionNumber']! as String : null,
                size: m['size'] is int ? m['size']! as int : 0,
              ),
      ],
    );
  }

  static PackFile? tryParse(String text) {
    try {
      return fromJson(jsonDecode(text));
    } on FormatException {
      return null;
    }
  }
}
