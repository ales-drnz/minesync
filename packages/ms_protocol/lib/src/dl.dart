// Desktop app downloads served by MINESYNC_DL (/dl) and their list
// (`GET /api/v1/dl`).
import 'admin.dart' show UpdateChannel;
import 'json.dart';
import 'models.dart' show obj, str, integer;

/// Operating system of a downloadable file.
enum DlOs {
  windows,
  macos,
  linux;

  static DlOs parse(Object? v) => enumOf(values, v, 'system');
}

/// A file at the top of MINESYNC_DL.
final class DlFile {
  const DlFile({
    required this.name,
    required this.os,
    required this.size,
    this.arch,
    this.version,
    this.sha256,
  });

  factory DlFile.fromJson(Object? j) {
    final m = obj(j, 'file');
    return DlFile(
      name: str(m, 'name'),
      os: DlOs.parse(m['os']),
      size: integer(m, 'size'),
      arch: optStr(m, 'arch'),
      version: optStr(m, 'version'),
      sha256: optStr(m, 'sha256'),
    );
  }

  /// File name: downloaded from `/dl/<name>`.
  final String name;
  final DlOs os;
  final int size;

  /// `x64`, `arm64` or `universal`; null if the name does not say.
  final String? arch;

  /// Version read from the file name.
  final String? version;

  /// From SHA256SUMS, if present.
  final String? sha256;

  Map<String, Object?> toJson() => {
    'name': name,
    'os': os.name,
    'size': size,
    if (arch != null) 'arch': arch,
    if (version != null) 'version': version,
    if (sha256 != null) 'sha256': sha256,
  };
}

/// `GET /api/v1/dl`.
final class DlListing {
  const DlListing({required this.files, this.updates = const [], this.signedSums = false});

  factory DlListing.fromJson(Object? j) {
    final m = obj(j, 'dl');
    return DlListing(
      files: listOf(m, 'files', DlFile.fromJson),
      updates: optListOf(m, 'updates', UpdateChannel.fromJson),
      signedSums: optBool(m, 'signedSums') ?? false,
    );
  }

  /// Sorted by system and then by name. Never SHA256SUMS(.sig) or update/.
  final List<DlFile> files;

  /// Platforms with automatic update (`/dl/update/<platform>/`).
  final List<UpdateChannel> updates;

  /// SHA256SUMS has its own signature SHA256SUMS.sig.
  final bool signedSums;

  Map<String, Object?> toJson() => {
    'files': [for (final f in files) f.toJson()],
    if (updates.isNotEmpty) 'updates': [for (final u in updates) u.toJson()],
    'signedSums': signedSums,
  };
}
