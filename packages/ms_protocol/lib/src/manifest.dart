// Manifest of a generation: path → entry map, with a canonical digest that
// client and hub compute byte for byte the same way.
import 'dart:collection';
import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;

import 'paths.dart';

final _hashRe = RegExp(r'^[0-9a-f]{64}$');

/// True if [h] is a lowercase hexadecimal SHA-256.
bool isHash(String h) => _hashRe.hasMatch(h);

/// Threshold beyond which a file is split into chunks (2 MiB).
const int chunkThreshold = 2 << 20;

/// A piece of a large file.
final class Chunk {
  const Chunk(this.h, this.size);

  factory Chunk.fromJson(Object? json) {
    final m = _map(json, 'chunk');
    return Chunk(_hash(m['h'], 'chunk.h'), _size(m['size'], 'chunk.size'));
  }

  final String h;
  final int size;

  Map<String, Object> toJson() => {'h': h, 'size': size};

  @override
  bool operator ==(Object other) => other is Chunk && other.h == h && other.size == size;

  @override
  int get hashCode => Object.hash(h, size);
}

/// An entry of the manifest.
final class FileEntry {
  FileEntry({required this.size, required this.h, List<Chunk>? chunks, this.x = false})
    : chunks = chunks == null ? null : List.unmodifiable(chunks) {
    if (size < 0) throw const FormatException('negative size');
    if (!isHash(h)) throw FormatException('invalid hash: $h');
    final c = this.chunks;
    if (c != null) {
      if (c.isEmpty) throw const FormatException('empty chunk list');
      var sum = 0;
      for (final k in c) {
        sum += k.size;
      }
      if (sum != size) throw const FormatException('the chunk sizes do not add up to the size');
    }
  }

  factory FileEntry.fromJson(Object? json) {
    final m = _map(json, 'entry');
    final c = m['chunks'];
    return FileEntry(
      size: _size(m['size'], 'size'),
      h: _hash(m['h'], 'h'),
      chunks: c == null ? null : [for (final k in _list(c, 'chunks')) Chunk.fromJson(k)],
      x: m['x'] == true,
    );
  }

  final int size;

  /// SHA-256 of the whole file.
  final String h;

  /// Chunks of the file, or null if the file is a single blob ([h]).
  final List<Chunk>? chunks;

  /// Execute bit.
  final bool x;

  /// Blobs needed to rebuild the file.
  Iterable<String> get blobs => chunks?.map((c) => c.h) ?? [h];

  /// Same content (ignores how it was split into chunks).
  bool sameContent(FileEntry o) => o.h == h && o.size == size && o.x == x;

  /// Canonical encoding: keys in the fixed order size, h, chunks, x.
  Map<String, Object> toJson() => {
    'size': size,
    'h': h,
    if (chunks != null) 'chunks': [for (final c in chunks!) c.toJson()],
    if (x) 'x': true,
  };

  @override
  bool operator ==(Object other) =>
      other is FileEntry &&
      other.size == size &&
      other.h == h &&
      other.x == x &&
      _sameChunks(other.chunks, chunks);

  @override
  int get hashCode => Object.hash(size, h, x);
}

bool _sameChunks(List<Chunk>? a, List<Chunk>? b) {
  if (a == null || b == null) return a == b;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Immutable manifest, sorted by path (UTF-8 byte order).
final class Manifest {
  Manifest._(this._files);

  /// Builds a manifest validating every path and the upper/lower case
  /// collisions. Throws [ManifestError] at the first problem.
  factory Manifest(Map<String, FileEntry> files) {
    final sorted = SplayTreeMap<String, FileEntry>(comparePaths);
    for (final e in files.entries) {
      final p = checkPath(e.key);
      if (p != null) throw ManifestError(e.key, p.name);
      sorted[e.key] = e.value;
    }
    final c = caseCollisions(sorted.keys);
    if (c.isNotEmpty) throw ManifestError(c.first.$2, 'caseCollision');
    return Manifest._(UnmodifiableMapView(sorted));
  }

  factory Manifest.fromJson(Object? json) {
    final m = _map(json, 'manifest');
    return Manifest({for (final e in m.entries) e.key: FileEntry.fromJson(e.value)});
  }

  static final Manifest empty = Manifest._(const {});

  final Map<String, FileEntry> _files;

  Map<String, FileEntry> get files => _files;
  int get length => _files.length;
  bool get isEmpty => _files.isEmpty;
  FileEntry? operator [](String path) => _files[path];

  /// Sum of the file sizes.
  int get totalSize => _files.values.fold(0, (a, e) => a + e.size);

  /// All the referenced blobs (without duplicates).
  Set<String> get blobs => {for (final e in _files.values) ...e.blobs};

  Map<String, Object> toJson() => {for (final e in _files.entries) e.key: e.value.toJson()};

  /// Canonical bytes: JSON object without spaces, entries in path order.
  List<int> canonicalBytes() => utf8.encode(jsonEncode(toJson()));

  /// SHA-256 of the canonical bytes: the identity of a generation.
  String digest() => crypto.sha256.convert(canonicalBytes()).toString();
}

/// An invalid manifest path.
final class ManifestError implements Exception {
  const ManifestError(this.path, this.reason);
  final String path;
  final String reason;
  @override
  String toString() => 'ManifestError($reason): $path';
}

/// Differences between two manifests.
final class ManifestDiff {
  ManifestDiff(Manifest from, Manifest to)
    : added = [
        for (final p in to.files.keys)
          if (from[p] == null) p,
      ],
      removed = [
        for (final p in from.files.keys)
          if (to[p] == null) p,
      ],
      changed = [
        for (final e in to.files.entries)
          if (from[e.key] case final old? when !old.sameContent(e.value)) e.key,
      ];

  final List<String> added;
  final List<String> removed;
  final List<String> changed;

  bool get isEmpty => added.isEmpty && removed.isEmpty && changed.isEmpty;
}

Map<String, Object?> _map(Object? v, String what) =>
    v is Map<String, Object?> ? v : throw FormatException('$what: expected an object');

List<Object?> _list(Object? v, String what) =>
    v is List<Object?> ? v : throw FormatException('$what: expected a list');

String _hash(Object? v, String what) =>
    v is String && isHash(v) ? v : throw FormatException('$what: invalid hash');

int _size(Object? v, String what) =>
    v is int && v >= 0 ? v : throw FormatException('$what: invalid size');
