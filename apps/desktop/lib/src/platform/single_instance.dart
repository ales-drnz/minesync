// A single app instance per user. The first takes an exclusive lock on
// instance.lock in the config folder (it holds it as long as it lives: the
// system releases it even if the process dies) and listens on 127.0.0.1 on a
// port chosen by the system, written with a random token in instance.json.
// A second instance does not get the lock, reads port and token, asks the
// first to "show yourself" and exits. On Windows it first lets the first one
// take the foreground (it may, having just been started by a click; the
// first may not), or the window would only flash in the taskbar.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:minesync_launcher/minesync_launcher.dart' show allowSetForegroundWindow;
import 'package:ms_core/ms_core.dart' show renameRetrying;

/// Tries to take the lock of [path]; null if another process holds it.
typedef InstanceLocker = Future<RandomAccessFile?> Function(String path);

Future<RandomAccessFile?> _fileLock(String path) async {
  final RandomAccessFile raf;
  try {
    raf = await File(path).open(mode: FileMode.append);
  } on FileSystemException {
    // opened exclusively by another process (antivirus): treat as busy
    return null;
  }
  try {
    await raf.lock(FileLock.exclusive);
    return raf;
  } on FileSystemException {
    await raf.close();
    return null;
  }
}

/// Outcome of the startup: primary instance, or secondary (it already asked
/// the primary to show itself, or could not reach it).
sealed class InstanceRole {
  const InstanceRole();
}

final class PrimaryInstance extends InstanceRole {
  PrimaryInstance._(this._lock, this._server, this._info);

  final RandomAccessFile _lock;
  final ServerSocket _server;
  final File _info;
  final _show = StreamController<void>.broadcast();

  /// Another instance asked to show the window.
  Stream<void> get showRequests => _show.stream;

  int get port => _server.port;

  Future<void> dispose() async {
    await _server.close();
    try {
      await _info.delete();
    } on FileSystemException {
      // already gone
    }
    await _lock.close();
    await _show.close();
  }
}

final class SecondaryInstance extends InstanceRole {
  const SecondaryInstance({required this.signaled, this.otherPid});

  /// true if the primary confirmed the request.
  final bool signaled;

  /// Pid of the primary, from instance.json (for the log).
  final int? otherPid;
}

const _hello = 'minesync-show';

abstract final class SingleInstance {
  /// Decides the role of this process using the files in [dir].
  static Future<InstanceRole> acquire(
    String dir, {
    InstanceLocker lock = _fileLock,
    Duration wait = const Duration(seconds: 5),
    void Function(int pid) allowForeground = _allowForeground,
  }) async {
    await Directory(dir).create(recursive: true);
    final sep = Platform.pathSeparator;
    final info = File('$dir${sep}instance.json');
    final raf = await lock('$dir${sep}instance.lock');
    if (raf != null) return _becomePrimary(raf, info);
    // The primary may have just started and not yet written the port: retry
    // for a few seconds.
    final deadline = DateTime.now().add(wait);
    while (true) {
      if (await _signal(info, allowForeground)) return const SecondaryInstance(signaled: true);
      if (DateTime.now().isAfter(deadline)) {
        return SecondaryInstance(signaled: false, otherPid: await _pidOf(info));
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  static Future<int?> _pidOf(File info) async {
    try {
      final j = jsonDecode(await info.readAsString());
      return j is Map<String, Object?> ? j['pid'] as int? : null;
    } on Object {
      return null;
    }
  }

  static Future<PrimaryInstance> _becomePrimary(RandomAccessFile raf, File info) async {
    ServerSocket? server;
    try {
      server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final rnd = Random.secure();
      final token = List.generate(16, (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, '0'));
      final me = PrimaryInstance._(raf, server, info);
      final data = jsonEncode({'port': server.port, 'token': token.join(), 'pid': pid});
      final tmp = File('${info.path}.tmp');
      await tmp.writeAsString(data, flush: true);
      try {
        // on Windows, Defender, the indexer or a second instance reading it
        // keep instance.json open: retry
        await renameRetrying(tmp, info.path);
      } on FileSystemException {
        // still blocked: write in place (a reader retries if it finds a
        // half-written JSON)
        await info.writeAsString(data, flush: true);
        try {
          await tmp.delete();
        } on FileSystemException {
          // the temp file stays, harmless
        }
      }
      server.listen((s) => _serve(s, '$_hello ${token.join()}', me._show));
      return me;
    } on Object {
      // without the signal the primary is useless: release the lock,
      // otherwise every later start would become a mute second instance
      await server?.close();
      await raf.close();
      rethrow;
    }
  }

  static void _serve(Socket s, String expected, StreamController<void> show) {
    s
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .first
        .timeout(const Duration(seconds: 2))
        .then((line) {
          if (line == expected) {
            if (!show.isClosed) show.add(null);
            s.write('ok\n');
          }
        })
        .catchError((Object _) {})
        .whenComplete(() async {
          try {
            await s.flush();
          } on Object {
            // client already gone
          }
          s.destroy();
        });
  }

  static void _allowForeground(int pid) => allowSetForegroundWindow(pid);

  static Future<bool> _signal(File info, void Function(int pid) allowForeground) async {
    final int port;
    final String token;
    final int? other;
    try {
      final j = jsonDecode(await info.readAsString()) as Map<String, Object?>;
      port = j['port']! as int;
      token = j['token']! as String;
      other = j['pid'] as int?;
    } on Object {
      return false; // not written yet, or unreadable
    }
    if (other != null) allowForeground(other);
    Socket? s;
    try {
      s = await Socket.connect(
        InternetAddress.loopbackIPv4,
        port,
        timeout: const Duration(seconds: 1),
      );
      s.write('$_hello $token\n');
      await s.flush();
      final reply = await s
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first
          .timeout(const Duration(seconds: 2));
      return reply == 'ok';
    } on Object {
      return false;
    } finally {
      s?.destroy();
    }
  }
}
