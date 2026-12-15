// Event log: append-only JSON lines files under events/, with a seq that
// keeps growing across restarts. The latest events stay in memory for
// GET /events and to resume an SSE stream.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';

import 'clock.dart';
import 'mutex.dart';

final class EventLog {
  EventLog(
    this.dir, {
    required Clock clock,
    this.memory = 1000,
    this.segmentEvents = 10000,
    this.keepSegments = 20,
    this.seqReserve = 1000,
  }) : _clock = clock;

  final String dir;
  final Clock _clock;

  /// Events kept in memory.
  final int memory;

  /// Events per file before moving to the next.
  final int segmentEvents;

  /// Files kept (the oldest are deleted).
  final int keepSegments;

  /// How far ahead of the current seq the stored mark is kept (see
  /// [_reserve]).
  final int seqReserve;

  final _ring = <HubEvent>[];
  final _live = StreamController<HubEvent>.broadcast(sync: true);
  final _io = Mutex();
  int _seq = 0;
  RandomAccessFile? _file;
  int _inSegment = 0;

  /// The seq mark stored on disk: no seq above it has ever been handed out.
  int _reserved = 0;
  bool _reserving = false;

  String get _markPath => '$dir/seq';

  int get lastSeq => _seq;

  /// First seq of each file on disk, in order (from the file name).
  final _segFirst = <int>[];

  /// New events, just published.
  Stream<HubEvent> get live => _live.stream;

  Future<void> open() async {
    await Directory(dir).create(recursive: true);
    final segs = await _segments();
    _segFirst.addAll(segs.map(_firstOf));
    // reload the latest events; damaged lines (interrupted write) are
    // skipped
    final loaded = <HubEvent>[];
    for (final f in segs.reversed) {
      final evs = await _readSegment(f);
      if (f == segs.last) _inSegment = evs.length;
      loaded.insertAll(0, evs);
      if (loaded.length >= memory) break;
    }
    for (final e in loaded) {
      if (e.seq > _seq) _seq = e.seq;
    }
    // Events go out to the streams before they reach the disk, and some
    // never do (a crash right after publish, a full disk): the newest seq
    // on disk can be lower than one the clients already saw, and they drop
    // every event whose seq is not above the last one they have (old
    // clients included). Start above the stored mark as well.
    _seq = max(_seq, await _readMark());
    await _reserve();
    final start = loaded.length > memory ? loaded.length - memory : 0;
    _ring.addAll(loaded.sublist(start));
    if (segs.isNotEmpty && _inSegment < segmentEvents) {
      final f = await File(segs.last).open(mode: FileMode.append);
      // A write cut short by a crash leaves a last line with no newline:
      // the next event would be glued to it and lost with it on the next
      // read. Close the broken line first.
      if (!await _endsWithNewline(f)) await f.writeString('\n');
      _file = f;
    }
  }

  /// The events of the file [path], skipping lines that are cut short or
  /// unreadable. Bytes that are not valid UTF-8 (a damaged sector, a
  /// write torn by a crash) only spoil their own line: decoding the whole
  /// file strictly would make one bad byte stop the hub from starting.
  static Future<List<HubEvent>> _readSegment(String path) async {
    final text = utf8.decode(await File(path).readAsBytes(), allowMalformed: true);
    final evs = <HubEvent>[];
    for (final line in const LineSplitter().convert(text)) {
      if (line.isEmpty) continue;
      try {
        evs.add(HubEvent.fromJson(jsonDecode(line)));
      } catch (_) {
        // partial or unreadable line
      }
    }
    return evs;
  }

  /// Whether the file open in [f] is empty or ends with a newline.
  static Future<bool> _endsWithNewline(RandomAccessFile f) async {
    final len = await f.length();
    if (len == 0) return true;
    await f.setPosition(len - 1);
    final last = await f.read(1);
    await f.setPosition(len);
    return last.isNotEmpty && last.first == 0x0a;
  }

  Future<int> _readMark() async {
    try {
      return int.tryParse((await File(_markPath).readAsString()).trim()) ?? 0;
    } on FileSystemException {
      return 0;
    }
  }

  /// Stores a mark [seqReserve] events above the current seq. [publish]
  /// renews it when half of the reserve is used, so the mark stays ahead of
  /// every seq handed out without a disk write for each event. If the write
  /// fails (full disk) the next publish tries again.
  Future<void> _reserve() async {
    final mark = _seq + seqReserve;
    try {
      await writeAtomic(_markPath, utf8.encode('$mark\n'));
      if (mark > _reserved) _reserved = mark;
    } catch (err) {
      stderr.writeln('events: storing the seq mark failed: $err');
    }
  }

  static int _firstOf(String path) {
    final name = path.substring(path.lastIndexOf('/') + 1);
    return int.tryParse(name.substring(0, name.length - '.jsonl'.length)) ?? 0;
  }

  Future<List<String>> _segments() async {
    final out = <String>[];
    await for (final e in Directory(dir).list()) {
      if (e is File && e.path.endsWith('.jsonl')) out.add(e.path);
    }
    out.sort();
    return out;
  }

  /// Publishes an event: first in memory and to the streams, then on disk.
  HubEvent publish(
    String type, {
    String? space,
    String? actor,
    Map<String, Object?> data = const {},
  }) {
    final e = HubEvent(
      seq: ++_seq,
      ts: _clock.wallMs(),
      type: type,
      space: space,
      actor: actor,
      data: data,
    );
    _ring.add(e);
    if (_ring.length > memory) _ring.removeRange(0, _ring.length - memory);
    if (!_reserving && _seq > _reserved - seqReserve ~/ 2) {
      _reserving = true;
      _io.run(_reserve).whenComplete(() => _reserving = false).ignore();
    }
    _io.run(() => _append(e)).ignore();
    if (!_live.isClosed) _live.add(e);
    return e;
  }

  Future<void> _append(HubEvent e) async {
    try {
      if (_file == null || _inSegment >= segmentEvents) {
        await _file?.close();
        final name = '$dir/${e.seq.toString().padLeft(12, '0')}.jsonl';
        _file = await File(name).open(mode: FileMode.append);
        _inSegment = 0;
        final segs = await _segments();
        for (var i = 0; i < segs.length - keepSegments; i++) {
          await File(segs[i]).delete();
        }
        _segFirst
          ..clear()
          ..addAll(
            segs.skip(segs.length > keepSegments ? segs.length - keepSegments : 0).map(_firstOf),
          );
      }
      await _file!.writeString('${jsonEncode(e.toJson())}\n');
      _inSegment++;
    } catch (err) {
      stderr.writeln('eventi: scrittura fallita: $err');
    }
  }

  static bool _match(HubEvent e, String? space, Set<String>? types) =>
      (space == null || e.space == space) && (types == null || types.contains(e.type));

  /// Events with seq > [after], at most [limit], in order; only of the space
  /// [space] and of the types [types], if given.
  List<HubEvent> after(int after, {int limit = 1000, String? space, Set<String>? types}) {
    final out = <HubEvent>[];
    for (final e in _ring) {
      if (e.seq > after && _match(e, space, types)) {
        out.add(e);
        if (out.length >= limit) break;
      }
    }
    return out;
  }

  /// Events with seq < [before], newest first, at most [limit]: first from
  /// memory, then from the files on disk. [more] says whether older ones exist.
  Future<({List<HubEvent> events, bool more})> before(
    int before, {
    int limit = 100,
    String? space,
    Set<String>? types,
  }) => _io.run(() async {
    final out = <HubEvent>[];
    for (var i = _ring.length - 1; i >= 0 && out.length <= limit; i--) {
      final e = _ring[i];
      if (e.seq < before && _match(e, space, types)) out.add(e);
    }
    // below the oldest in memory, read from disk
    var bound = _ring.isEmpty ? before : (_ring.first.seq < before ? _ring.first.seq : before);
    if (out.length <= limit) {
      final segs = await _segments();
      for (final f in segs.reversed) {
        if (out.length > limit) break;
        if (_firstOf(f) >= bound) continue;
        final List<HubEvent> evs;
        try {
          evs = [
            for (final e in await _readSegment(f))
              if (e.seq < bound && _match(e, space, types)) e,
          ];
        } on FileSystemException {
          continue; // file just deleted by the rotation
        }
        evs.sort((a, b) => b.seq.compareTo(a.seq));
        out.addAll(evs);
        bound = _firstOf(f);
      }
    }
    final more = out.length > limit;
    return (events: more ? out.sublist(0, limit) : out, more: more);
  });

  /// The oldest seq still kept (on disk or in memory; 0 if there is
  /// none).
  int get oldestSeq {
    if (_segFirst.isNotEmpty && _segFirst.first > 0) {
      final r = _ring.isEmpty ? _segFirst.first : _ring.first.seq;
      return r < _segFirst.first ? r : _segFirst.first;
    }
    return _ring.isEmpty ? 0 : _ring.first.seq;
  }

  Future<void> close() async {
    await _io.run(() async {
      await _file?.flush();
      await _file?.close();
      _file = null;
    });
    await _live.close();
  }
}
