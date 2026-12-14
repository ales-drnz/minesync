// History of a space: differences of a generation from the previous one,
// damaged files with their last intact version, restoring a single file.
import 'json.dart';
import 'models.dart';

/// Lines per group returned by default by `GET .../diff`.
const int diffDefaultLimit = 120;

/// A file in the differences.
final class DiffEntry {
  const DiffEntry({required this.path, required this.size, this.prevSize});

  factory DiffEntry.fromJson(Object? j) {
    final m = obj(j, 'entry');
    return DiffEntry(
      path: str(m, 'path'),
      size: integer(m, 'size'),
      prevSize: optInt(m, 'prevSize'),
    );
  }

  final String path;

  /// Size in the generation (for removed ones: in the previous).
  final int size;

  /// Only for modified ones: size in the previous generation.
  final int? prevSize;

  Map<String, Object?> toJson() => {
    'path': path,
    'size': size,
    if (prevSize != null) 'prevSize': prevSize,
  };
}

/// A group of the differences: the total and at most `limit` lines, in path
/// order.
final class DiffSection {
  const DiffSection({required this.total, required this.items});

  factory DiffSection.fromJson(Object? j) {
    final m = obj(j, 'section');
    return DiffSection(total: integer(m, 'total'), items: listOf(m, 'items', DiffEntry.fromJson));
  }

  static const DiffSection empty = DiffSection(total: 0, items: []);

  final int total;
  final List<DiffEntry> items;

  bool get truncated => items.length < total;

  Map<String, Object?> toJson() => {
    'total': total,
    'items': [for (final e in items) e.toJson()],
  };
}

/// A damaged file and the last previous generation in which it was intact
/// (the «auto» source of restore-file, B-GEN-12).
final class DamagedReport {
  const DamagedReport({required this.file, this.lastIntact});

  factory DamagedReport.fromJson(Object? j) {
    final m = obj(j, 'damaged');
    return DamagedReport(file: DamagedFile.fromJson(m), lastIntact: optInt(m, 'lastIntact'));
  }

  final DamagedFile file;

  /// null if no kept generation has it intact.
  final int? lastIntact;

  Map<String, Object?> toJson() => {
    ...file.toJson(),
    if (lastIntact != null) 'lastIntact': lastIntact,
  };
}

/// `GET /spaces/{id}/generations/{n}/diff`.
final class GenerationChanges {
  const GenerationChanges({
    required this.n,
    required this.parent,
    required this.added,
    required this.changed,
    required this.removed,
    this.damaged = const [],
  });

  factory GenerationChanges.fromJson(Object? j) {
    final m = obj(j, 'diff');
    return GenerationChanges(
      n: integer(m, 'n'),
      parent: integer(m, 'parent'),
      added: DiffSection.fromJson(m['added']),
      changed: DiffSection.fromJson(m['changed']),
      removed: DiffSection.fromJson(m['removed']),
      damaged: optListOf(m, 'damaged', DamagedReport.fromJson),
    );
  }

  final int n;

  /// Comparison generation (0 = empty). If the previous one was deleted, it
  /// is the most recent kept one before [n].
  final int parent;
  final DiffSection added;
  final DiffSection changed;
  final DiffSection removed;
  final List<DamagedReport> damaged;

  Map<String, Object?> toJson() => {
    'n': n,
    'parent': parent,
    'added': added.toJson(),
    'changed': changed.toJson(),
    'removed': removed.toJson(),
    if (damaged.isNotEmpty) 'damaged': [for (final d in damaged) d.toJson()],
  };
}

/// `POST /spaces/{id}/restore-file`.
final class RestoreFileRequest {
  const RestoreFileRequest({required this.path, this.from = 0, this.message = ''});

  factory RestoreFileRequest.fromJson(Object? j) {
    final m = obj(j, 'restoreFile');
    return RestoreFileRequest(
      path: str(m, 'path'),
      from: optInt(m, 'from') ?? 0,
      message: optStr(m, 'message') ?? '',
    );
  }

  final String path;

  /// Source generation; 0 = «auto»: the most recent before HEAD in which the
  /// file exists and is not marked damaged.
  final int from;
  final String message;

  Map<String, Object?> toJson() => {
    'path': path,
    if (from != 0) 'from': from,
    if (message.isNotEmpty) 'message': message,
  };
}
