// Pack for players: summary the hub computes from the HEAD's
// minesync-pack.json file, for the hub web Mods tab and for the app.
// The real files are GET /spaces/{id}/pack.mrpack and /pack-mods.zip.
import 'json.dart';
import 'models.dart';

/// A mod of the pack that the hub cannot put in the file: it must be
/// downloaded by hand (CurseForge with distribution forbidden by the author,
/// or a hand-added jar that is not in the HEAD).
final class PackMissingMod {
  const PackMissingMod({required this.file, required this.source, this.name, this.pageUrl});

  factory PackMissingMod.fromJson(Object? j) {
    final m = obj(j, 'missing');
    return PackMissingMod(
      file: str(m, 'file'),
      source: str(m, 'source'),
      name: optStr(m, 'name'),
      pageUrl: optStr(m, 'pageUrl'),
    );
  }

  /// Jar name.
  final String file;

  /// `modrinth`, `curseforge` or `manual`.
  final String source;
  final String? name;

  /// Page to download it from (http/https only), if known.
  final String? pageUrl;

  Map<String, Object?> toJson() => {
    'file': file,
    'source': source,
    'name': ?name,
    'pageUrl': ?pageUrl,
  };
}

/// `GET /spaces/{id}/pack`: the HEAD's pack for players.
final class ClientPack {
  const ClientPack({
    required this.n,
    required this.available,
    this.name,
    this.mcVersion,
    this.loader,
    this.loaderVersion,
    this.mods = 0,
    this.required = 0,
    this.optional = 0,
    this.serverOnly = 0,
    this.manual = 0,
    this.disabled = 0,
    this.missing = const [],
    this.fileName,
    this.size,
    this.modsZipName,
    this.modsZipSize,
  });

  factory ClientPack.fromJson(Object? j) {
    final m = obj(j, 'pack');
    return ClientPack(
      n: integer(m, 'n'),
      available: boolean(m, 'available'),
      name: optStr(m, 'name'),
      mcVersion: optStr(m, 'mcVersion'),
      loader: m['loader'] == null ? null : Loader.parse(m['loader']),
      loaderVersion: optStr(m, 'loaderVersion'),
      mods: optInt(m, 'mods') ?? 0,
      required: optInt(m, 'required') ?? 0,
      optional: optInt(m, 'optional') ?? 0,
      serverOnly: optInt(m, 'serverOnly') ?? 0,
      manual: optInt(m, 'manual') ?? 0,
      disabled: optInt(m, 'disabled') ?? 0,
      missing: optListOf(m, 'missing', PackMissingMod.fromJson),
      fileName: optStr(m, 'fileName'),
      size: optInt(m, 'size'),
      modsZipName: optStr(m, 'modsZipName'),
      modsZipSize: optInt(m, 'modsZipSize'),
    );
  }

  /// HEAD generation it is computed from (0 if the space is empty).
  final int n;

  /// False if the HEAD has no `minesync-pack.json` (vanilla or unmanaged
  /// server): nothing to download, the other fields are missing.
  final bool available;
  final String? name;
  final String? mcVersion;
  final Loader? loader;
  final String? loaderVersion;

  /// Mods in the pack file (active and disabled).
  final int mods;

  /// Active and required on the players' PC.
  final int required;

  /// Active and optional for players.
  final int optional;

  /// Active and server-only (they do not go in the pack).
  final int serverOnly;

  /// Added by hand (source `manual`), any side.
  final int manual;

  /// Disabled: they go nowhere.
  final int disabled;

  /// Mods for players that the file does not contain.
  final List<PackMissingMod> missing;

  /// Suggested name of the `.mrpack` (e.g. `Survival-129.mrpack`).
  final String? fileName;

  /// Exact bytes of the `.mrpack`.
  final int? size;

  /// Name and bytes of the ZIP with only the mods for players; null if none
  /// is in the HEAD.
  final String? modsZipName;
  final int? modsZipSize;

  Map<String, Object?> toJson() => {
    'n': n,
    'available': available,
    'name': ?name,
    'mcVersion': ?mcVersion,
    if (loader != null) 'loader': loader!.name,
    'loaderVersion': ?loaderVersion,
    if (available) ...{
      'mods': mods,
      'required': required,
      'optional': optional,
      'serverOnly': serverOnly,
      'manual': manual,
      'disabled': disabled,
      'missing': [for (final x in missing) x.toJson()],
    },
    'fileName': ?fileName,
    'size': ?size,
    'modsZipName': ?modsZipName,
    'modsZipSize': ?modsZipSize,
  };
}
