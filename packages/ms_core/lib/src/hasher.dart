// File hashes for the manifest: SHA-256 of the whole file and, above the
// threshold, of its FastCDC chunks, in a single read. Runs in an isolate
// pool, each isolate with the native backend.
import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ms_protocol/ms_protocol.dart';

import 'chunker.dart';
import 'hash/backend.dart';

export 'hash/backend.dart' show Sha256Backend, backend, backendByName;

/// Lowercase hexadecimal of a digest.
String hex(Uint8List d) {
  const digits = '0123456789abcdef';
  final out = StringBuffer();
  for (final b in d) {
    out
      ..write(digits[b >> 4])
      ..write(digits[b & 15]);
  }
  return out.toString();
}

/// Result of hashing a file.
final class FileHash {
  const FileHash(this.size, this.h, this.chunks);

  /// Bytes read (the actual size at the time of reading).
  final int size;
  final String h;
  final List<Chunk>? chunks;
}

/// Contexts reused by the current isolate.
final Sha256Ctx _whole = backend.newCtx();
final Sha256Ctx _part = backend.newCtx();

/// SHA-256 of in-memory bytes, synchronous.
String sha256Hex(Uint8List data) {
  _whole.update(data);
  return hex(_whole.finish());
}

/// Hash of a file, synchronous, on the current isolate. Splits into chunks
/// if the file read is at least [chunkThreshold] bytes.
FileHash hashFileSync(String path) {
  final f = File(path).openSync();
  try {
    final expected = f.lengthSync();
    final chunked = expected >= chunkThreshold;
    final cdc = FastCdc();
    final chunks = <Chunk>[];
    final buf = _whole.buffer;
    var total = 0;
    while (true) {
      final n = f.readIntoSync(buf, 0, buf.length);
      if (n == 0) break;
      _whole.updateBuffer(n);
      total += n;
      if (chunked) {
        var pos = 0;
        while (pos < n) {
          final before = cdc.pending;
          final cut = cdc.scan(buf, pos, n);
          if (cut < 0) {
            _part.updateFrom(_whole, pos, n - pos);
            break;
          }
          _part.updateFrom(_whole, pos, cut - pos);
          chunks.add(Chunk(hex(_part.finish()), before + cut - pos));
          pos = cut;
        }
      }
    }
    if (chunked && cdc.pending > 0) {
      chunks.add(Chunk(hex(_part.finish()), cdc.pending));
    } else if (!chunked) {
      _part.finish();
    }
    final h = hex(_whole.finish());
    // If the file changed under our feet and is now below the threshold, the
    // chunks are not needed (and the sum would match anyway).
    final useChunks = chunked && total >= chunkThreshold;
    return FileHash(total, h, useChunks ? chunks : null);
  } finally {
    f.closeSync();
  }
}

// --- Isolate pool ---------------------------------------------------------

const _kFile = 0, _kBytes = 1;

final class _Job {
  _Job(this.msg);
  final List<Object?> msg;
  final completer = Completer<Object?>();
}

final class _Worker {
  _Worker(this.port);
  final SendPort port;
  int inflight = 0;
}

/// Isolate pool for hashes. Requests queue up until the workers are
/// ready.
final class HashPool {
  HashPool._(this._rx, this._size);

  /// Jobs in flight per worker: 2 hides message latency on small
  /// files.
  static const int depth = 2;

  static HashPool? _shared;

  /// Shared pool: one worker per core, at most 8 (beyond that the limit is
  /// the disk).
  static HashPool get shared =>
      _shared ??= HashPool.spawn(math.min(Platform.numberOfProcessors, 8));

  factory HashPool.spawn(int size) {
    final rx = ReceivePort();
    final pool = HashPool._(rx, size);
    rx.listen(pool._onMessage);
    for (var i = 0; i < size; i++) {
      pool._isolates.add(Isolate.spawn(_workerMain, rx.sendPort, debugName: 'hash-$i'));
    }
    return pool;
  }

  final ReceivePort _rx;
  final int _size;
  final _isolates = <Future<Isolate>>[];
  final _workers = <_Worker>[];
  // FIFO queue with O(1) removal: a scan queues a job per file at once, and
  // with a List and removeAt(0) the cost grew quadratically
  final _queue = ListQueue<_Job>();
  final _pending = <int, (_Job, _Worker)>{};
  var _nextId = 0;
  var _closed = false;

  int get size => _size;

  /// Hash of a file (whole plus chunks if large).
  Future<FileHash> file(String path) async {
    final r = await _submit([_kFile, path]) as List<Object?>;
    final flat = r[2] as Int64List?;
    final hashes = r[3] as List<Object?>?;
    return FileHash(
      r[0] as int,
      r[1] as String,
      flat == null
          ? null
          : [for (var i = 0; i < flat.length; i++) Chunk(hashes![i] as String, flat[i])],
    );
  }

  /// SHA-256 of in-memory bytes (below 1 MiB [sha256Hex] is better).
  Future<String> bytes(Uint8List data) async =>
      await _submit([
            _kBytes,
            TransferableTypedData.fromList([data]),
          ])
          as String;

  Future<Object?> _submit(List<Object?> body) {
    if (_closed) throw StateError('pool closed');
    final job = _Job(body);
    _queue.add(job);
    _pump();
    return job.completer.future;
  }

  void _onMessage(Object? m) {
    if (m is SendPort) {
      _workers.add(_Worker(m));
      _pump();
      return;
    }
    final reply = m as List<Object?>;
    final (job, w) = _pending.remove(reply[0] as int)!;
    w.inflight--;
    final ok = reply[1] as bool;
    if (ok) {
      job.completer.complete(reply[2]);
    } else {
      final err = reply[2] as List<Object?>;
      job.completer.completeError(
        err[0] == 'fs'
            ? FileSystemException(err[1] as String, err[2] as String?)
            : StateError(err[1] as String),
      );
    }
    _pump();
  }

  void _pump() {
    while (_queue.isNotEmpty) {
      _Worker? best;
      for (final w in _workers) {
        if (w.inflight < depth && (best == null || w.inflight < best.inflight)) best = w;
      }
      if (best == null) return;
      final job = _queue.removeFirst();
      final id = _nextId++;
      best.inflight++;
      _pending[id] = (job, best);
      best.port.send([id, ...job.msg]);
    }
  }

  Future<void> close() async {
    _closed = true;
    for (final iso in await Future.wait(_isolates)) {
      iso.kill(priority: Isolate.immediate);
    }
    _rx.close();
    for (final (job, _) in _pending.values) {
      job.completer.completeError(StateError('pool closed'));
    }
    if (identical(this, _shared)) _shared = null;
  }
}

void _workerMain(SendPort out) {
  final rx = RawReceivePort();
  rx.handler = (Object? raw) {
    final m = raw as List<Object?>;
    final id = m[0] as int;
    try {
      final Object? result;
      switch (m[1] as int) {
        case _kFile:
          final r = hashFileSync(m[2] as String);
          final c = r.chunks;
          result = [
            r.size,
            r.h,
            c == null ? null : Int64List.fromList([for (final k in c) k.size]),
            c == null ? null : [for (final k in c) k.h],
          ];
        case _kBytes:
          result = sha256Hex((m[2] as TransferableTypedData).materialize().asUint8List());
        default:
          throw StateError('unknown job');
      }
      out.send([id, true, result]);
    } on FileSystemException catch (e) {
      out.send([
        id,
        false,
        ['fs', e.message, e.path],
      ]);
    } catch (e) {
      out.send([
        id,
        false,
        ['other', '$e', null],
      ]);
    }
  };
  out.send(rx.sendPort);
}
