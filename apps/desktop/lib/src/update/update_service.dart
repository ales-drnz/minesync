// Silent, signed update from the hub. It works only when the app is started
// by the launcher (which passes MINESYNC_ROOT and MINESYNC_VERSION) and the
// build embeds the public signing key:
//   flutter build <os> --dart-define=MINESYNC_UPDATE_PUBKEY=<base64 of 32 bytes>
// Otherwise (development, build without a key) it does nothing.
//
// The manifest is read from <hub>/dl/update/<platform>/manifest.json with
// the signature in manifest.json.sig; the signature is verified before
// downloading anything else. The new version is extracted next to the others
// and marked "pending"; it starts at the restart (exit 75 → the launcher
// starts it on trial).
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:minesync_launcher/update.dart';
import 'package:ms_core/ms_core.dart' show renameRetrying;

import '../platform/platform.dart';

/// ed25519 public key (base64) embedded at build time.
const updatePublicKey = String.fromEnvironment('MINESYNC_UPDATE_PUBKEY');

final class HubUpdateService extends ChangeNotifier implements UpdateService {
  HubUpdateService({
    required Map<String, String> env,
    this.pubKey = updatePublicKey,
    String? platform,
    void Function(int code)? exit,
    void Function(String)? log,
  }) : root = env['MINESYNC_ROOT'],
       version = env['MINESYNC_VERSION'],
       platform = platform ?? currentPlatform(),
       _exit = exit ?? _exitProcess,
       _log = log ?? ((s) => debugPrint('[update] $s'));

  /// Installation folder managed by the launcher, or null.
  final String? root;

  /// Running version (from the launcher), or null.
  final String? version;
  final String pubKey;
  final String platform;
  final void Function(int) _exit;
  final void Function(String) _log;

  static void _exitProcess(int code) => exit(code);

  /// Whether updates are possible for this run.
  bool get managed =>
      root != null && version != null && pubKey.isNotEmpty && SemVer.tryParse(version!) != null;

  String? _ready;
  @override
  String? get ready => _ready;

  String? _downloading;
  @override
  String? get downloading => _downloading;

  double? _progress;
  @override
  double? get progress => _progress;

  /// Last progress notified, in hundredths (not one notify per chunk).
  int _lastPct = -1;

  @override
  Future<void> loadStaged() async {
    if (!managed || _ready != null) return;
    try {
      final pend = (await Install(root!).readState()).pending;
      if (pend != null && isNewer(pend, version!)) _setReady(pend);
    } on Object catch (e) {
      _log('installation state not read: $e');
    }
  }

  /// Last error (signature, hash, network), for diagnostics.
  Object? lastError;

  Future<void>? _running;

  /// Called before exiting for the restart (removes the icon from the
  /// system tray, which on Windows would otherwise stay as a ghost).
  Future<void> Function()? beforeRestart;

  @override
  Future<void> check(Uri hub) {
    if (!managed) return Future.value();
    // One check at a time: if another arrives while downloading, it waits.
    return _running ??= _check(hub).whenComplete(() => _running = null);
  }

  Future<void> _check(Uri hub) async {
    final inst = Install(root!);
    try {
      // Already ready from a previous check (even from an earlier run).
      final pend = (await inst.readState()).pending;
      if (pend != null && isNewer(pend, version!)) return _setReady(pend);
      final dir = hub.path.endsWith('/') ? hub : hub.replace(path: '${hub.path}/');
      final base = dir.resolve('dl/');
      final (outcome, v) = await Stager(
        inst,
        version!,
        pubKey,
        platform: platform,
        log: _log,
        onFound: (v) {
          _downloading = v;
          _progress = null;
          _lastPct = -1;
          notifyListeners();
        },
        onProgress: (got, total) {
          if (total <= 0) return;
          final pct = got * 100 ~/ total;
          if (pct == _lastPct) return;
          _lastPct = pct;
          _progress = got / total;
          notifyListeners();
        },
      ).checkAndStage(base);
      lastError = null;
      if (outcome == UpdateOutcome.staged || outcome == UpdateOutcome.alreadyStaged) {
        _setReady(v);
      }
    } on Object catch (e) {
      // Silent: no update is better than an error in the user's face.
      lastError = e;
      _log('check failed: $e');
    } finally {
      if (_downloading != null) {
        _downloading = null;
        _progress = null;
        notifyListeners();
      }
    }
  }

  void _setReady(String v) {
    if (_ready == v) return;
    _ready = v;
    _log('$v ready for restart');
    notifyListeners();
  }

  /// Exits with the code that asks the launcher to restart into the new
  /// version. The caller first checks that no session is in progress.
  @override
  Future<void> restart() async {
    if (_ready == null) return;
    try {
      await beforeRestart?.call();
    } on Object catch (e) {
      _log('cleanup before restart: $e');
    }
    _exit(exitRestart);
  }
}

/// Writes the "started fine" marker for the launcher: to be called after the
/// first frame is drawn. It does not depend on the hub: someone offline must
/// not go back to the previous version.
Future<void> markHealthy(Map<String, String> env) =>
    _writeMarker(env['MINESYNC_HEALTH_FILE'], env['MINESYNC_VERSION']);

/// First phase of a trial: the app's code is running, so the loader and the
/// antivirus scan of the new exe are over. To be called first thing in
/// main(); from here the launcher gives the app 60 s to draw a frame.
Future<void> markStarted(Map<String, String> env) =>
    _writeMarker(env['MINESYNC_STARTED_FILE'], env['MINESYNC_VERSION']);

Future<void> _writeMarker(String? path, String? v) async {
  if (path == null || v == null) return;
  final f = File(path);
  await f.parent.create(recursive: true);
  final tmp = File('$path.tmp');
  await tmp.writeAsString(v, flush: true);
  await renameRetrying(tmp, path);
}
