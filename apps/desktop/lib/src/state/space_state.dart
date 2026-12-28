// Local state of a server on this PC: linked folder, version the local copy
// starts from, Minecraft server found in the folder, Java, free space; and the
// sync actions (download, upload, verify) with their progress. The screens read
// this object and call its methods: no IO and no hub directly from widgets.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_minecraft/ms_minecraft.dart';
import 'package:ms_protocol/ms_protocol.dart';

import 'app_state.dart';
import 'space_types.dart';

export 'space_types.dart';

/// The app, in the information of the locks it takes to upload.
const desktopClient = 'minesync-desktop/$minesyncVersion';

final class SpaceState extends ChangeNotifier {
  SpaceState(this.app, this.id);

  final AppState app;

  /// Id of the space.
  final String id;

  bool _disposed = false;
  bool _loaded = false;
  bool _loading = false;

  /// The local information has been read at least once.
  bool get loaded => _loaded;

  /// Linked folder, or null.
  String? get folder => app.folderOf(id);
  bool get linked => folder != null;

  /// Proposed folder if none is linked.
  String get suggestedFolder => app.defaultFolderFor(id);

  SpaceSummary? get summary => app.space(id);

  int? _baseN;

  /// Version the local copy starts from (null = never synced).
  int? get baseN => _baseN;

  LocalScan _scan = const LocalScan();
  LocalScan get scan => _scan;
  ServerLayout? get layout => _scan.layout;

  PendingDownload? _pending;

  /// What is missing to reach the head (null if up to date or unknown).
  PendingDownload? get pending => _pending;

  /// The local copy is at the hub head.
  bool get upToDate {
    final head = summary?.headN ?? 0;
    return linked && (_baseN ?? 0) == head && (_baseN != null || head == 0);
  }

  // --- Java ------------------------------------------------------------------

  List<JavaRuntime>? _javas;
  bool _javaLoading = false;

  /// Runtimes found (null until the search has finished).
  List<JavaRuntime>? get javas => _javas;
  bool get javaLoading => _javaLoading;

  /// Major version required by the server (0 = unknown).
  int get requiredJava => layout?.requiredJavaMajor ?? 0;

  /// Chosen runtime: the one set for this server, otherwise the best one
  /// found.
  JavaRuntime? get java {
    final list = _javas;
    if (list == null) return null;
    final chosen = app.config.prefs[ServerPrefs.key(id, 'java')] as String?;
    if (chosen != null) {
      for (final j in list) {
        if (j.path == chosen) return j;
      }
    }
    return pickJava(list, requiredJava);
  }

  /// The chosen runtime is older than the required one.
  bool get javaTooOld {
    final j = java;
    return j != null && requiredJava > 0 && j.major > 0 && j.major < requiredJava;
  }

  /// A suitable runtime, if the chosen one is not.
  JavaRuntime? get betterJava {
    if (!javaTooOld) return null;
    final best = pickJava(_javas ?? const [], requiredJava);
    return best != null && best.major >= requiredJava ? best : null;
  }

  /// Uses [j] for this server (null: the best one found), also in the
  /// current session.
  Future<void> useJava(JavaRuntime? j) async {
    final saved = app.setServerPref(id, 'java', j?.path);
    _notify();
    await saved;
  }

  /// Searches for Java (once; [force] to repeat).
  Future<void> ensureJava({bool force = false}) async {
    if (_javaLoading || (_javas != null && !force)) return;
    _javaLoading = true;
    _notify();
    try {
      _javas = await app.localProbe.java(serverRoot: layout?.workDir);
    } on Object {
      _javas = const [];
    } finally {
      _javaLoading = false;
      _notify();
    }
  }

  // --- reading the local state -----------------------------------------------

  /// Reads the local state once.
  void ensureLoaded() {
    if (_loaded || _loading) return;
    unawaited(refresh());
  }

  /// Rereads base, folder and what is missing compared to the hub.
  Future<void> refresh() async {
    _loading = true;
    try {
      final f = folder ?? suggestedFolder;
      _baseN = linked ? LocalState(f).loadBase(id)?.n : null;
      _scan = await app.localProbe.scan(f);
      _loaded = true;
      _notify();
      await _computePending();
    } on Object {
      _loaded = true;
    } finally {
      _loading = false;
      _notify();
    }
  }

  /// Compares the local base with the hub head.
  Future<void> _computePending() async {
    final head = summary?.head;
    final c = app.client;
    if (!linked || head == null || c == null || _baseN == head.n) {
      _pending = null;
      return;
    }
    final base = LocalState(folder!).loadBase(id);
    final g = await c.generation(id, n: head.n);
    final diff = ManifestDiff(base?.manifest ?? Manifest.empty, g.manifest);
    _pending = PendingDownload(files: diff.added.length + diff.changed.length);
  }

  /// Links the server to [path] (created if missing) and rereads the state.
  Future<void> linkTo(String path) async {
    final abs = Directory(path).absolute.path;
    Directory(abs).createSync(recursive: true);
    await app.link(id, abs);
    await refresh();
  }

  Future<void> openFolder() async {
    final f = folder;
    if (f != null) await app.localProbe.openFolder(f);
  }

  // --- actions ---------------------------------------------------------------

  Transfer? _transfer;
  CancelToken? _cancel;
  Future<void>? _running;

  /// Operation in progress, or null.
  Transfer? get transfer => _transfer;
  bool get busy => _transfer != null;

  SpaceOutcome? _outcome;

  /// Outcome of the last operation (null after [clearOutcome]).
  SpaceOutcome? get outcome => _outcome;

  void clearOutcome() {
    _outcome = null;
    _notify();
  }

  /// Cancels the operation in progress (no-op if there is none).
  void cancel() => _cancel?.cancel();

  /// Cancels any prefetch and waits for it to finish: to call before using
  /// the folder for something else (e.g. starting a session).
  Future<void> settle() async {
    if (_transfer?.background ?? false) cancel();
    await _running;
  }

  /// Waits for the operation in progress to finish (e.g. the prefetch started
  /// when the server became free) without cancelling it.
  Future<void> whenIdle() async {
    while (_running != null) {
      await _running;
    }
  }

  /// Downloads the hub head. With [discardLocal] local changes never uploaded
  /// are first copied to a backup. Returns null on failure (the error is in
  /// [outcome]).
  Future<PullResult?> pull({bool discardLocal = false, bool background = false}) =>
      _run(SpaceOp.pull, background: background, (engine, ct) async {
        final r = await engine.pull(discardLocal: discardLocal, cancel: ct);
        _baseN = r.n;
        _pending = null;
        _outcome = PullDone(r, background: background);
        return r;
      });

  /// Uploads the local copy as a new version, taking the lock for the duration
  /// of the upload. With [lock] the caller already holds it (the
  /// modpack's Apply, for its whole run): it is used and not released.
  Future<PushResult?> push({
    String message = '',
    bool confirmMassDelete = false,
    LockGrant? lock,
  }) => _run(SpaceOp.push, (engine, ct) async {
    final c = app.client!;
    final grant =
        lock ?? await c.acquireLock(id, const LockInfo(client: desktopClient, action: 'push'));
    try {
      final r = await engine.push(
        lock: grant,
        message: message,
        confirmMassDelete: confirmMassDelete,
        cancel: ct,
      );
      _baseN = r.generation?.n ?? _baseN;
      _outcome = PushDone(r);
      return r;
    } finally {
      if (lock == null) {
        try {
          await c.releaseLock(id, grant.token);
        } on Object {
          // the lock expires on its own anyway
        }
      }
    }
  });

  /// Rereads all files (without cache) and compares them with the last
  /// sync.
  Future<VerifyDone?> verify() => _run(SpaceOp.verify, (engine, ct) async {
    final c = app.client!;
    final d = await c.space(id);
    ct.check();
    final base = LocalState(folder!).loadBase(id);
    final scan = await scanTree(folder!, Exclusions(d.exclusions));
    ct.check();
    final r = VerifyDone(
      scan.manifest.length,
      ManifestDiff(base?.manifest ?? Manifest.empty, scan.manifest),
    );
    _outcome = r;
    return r;
  });

  Future<T?> _run<T>(
    SpaceOp op,
    Future<T> Function(SyncEngine engine, CancelToken ct) body, {
    bool background = false,
  }) async {
    final c = app.client;
    final f = folder;
    if (busy || c == null || f == null) return null;
    final ct = _cancel = CancelToken();
    final samples = <(int, int)>[];
    final target = op == SpaceOp.pull ? summary?.headN : null;
    _transfer = Transfer(op: op, phase: 'start', background: background, target: target);
    _outcome = null;
    _notify();
    final engine = SyncEngine(
      c,
      id,
      f,
      onProgress: (p) {
        final now = DateTime.now().millisecondsSinceEpoch;
        samples.add((now, p.done));
        while (samples.length > 2 && now - samples.first.$1 > 3000) {
          samples.removeAt(0);
        }
        double? speed;
        if (samples.length > 1) {
          final dt = samples.last.$1 - samples.first.$1;
          if (dt >= 250) speed = (samples.last.$2 - samples.first.$2) / dt * 1000;
        }
        _transfer = Transfer(
          op: op,
          phase: p.phase,
          done: p.done,
          total: p.total,
          files: p.files,
          totalFiles: p.totalFiles,
          bytesPerSecond: speed,
          background: background,
          target: target,
        );
        _notify();
      },
    );
    final done = Completer<void>();
    _running = done.future;
    try {
      return await body(engine, ct);
    } on Object catch (e) {
      _outcome = OpFailed(op, e, background: background);
      return null;
    } finally {
      _transfer = null;
      _cancel = null;
      done.complete();
      _running = null;
      // immediately: the new scan of the folder (thousands of files) takes
      // a few seconds and meanwhile the sidebar stayed at 100%
      _notify();
      if (!_disposed) {
        _scan = await app.localProbe.scan(f).catchError((Object _) => _scan);
        _notify();
      }
    }
  }

  // --- history ---------------------------------------------------------------

  final _history = <GenerationSummary>[];
  bool _historyLoading = false;
  bool _historyEnd = false;
  Object? _historyError;
  final _diffs = <int, Future<GenerationDiff>>{};

  /// Uploaded versions, newest first.
  List<GenerationSummary> get history => List.unmodifiable(_history);

  /// The loaded list does not reach the hub head [head] (saves that arrived
  /// later): it must be reread.
  bool historyBehind(int? head) =>
      head != null &&
      !_historyLoading &&
      _historyError == null &&
      _history.isNotEmpty &&
      _history.first.n != head;
  bool get historyLoading => _historyLoading;

  /// There are no older versions to load.
  bool get historyEnd => _historyEnd;
  Object? get historyError => _historyError;

  /// Loads the first page of the history (or, with [more], the next one).
  Future<void> loadHistory({bool more = false, int page = 50}) async {
    final c = app.client;
    if (c == null || _historyLoading) return;
    _historyLoading = true;
    _historyError = null;
    _notify();
    try {
      final before = more && _history.isNotEmpty ? _history.last.n : null;
      final list = await c.generations(id, before: before, limit: page);
      if (!more) _history.clear();
      _history.addAll(list);
      _historyEnd = list.length < page;
    } on Object catch (e) {
      _historyError = e;
    } finally {
      _historyLoading = false;
      _notify();
    }
  }

  /// Differences of version [n] compared to the one it starts from.
  Future<GenerationDiff> diff(int n) {
    final known = _diffs[n];
    if (known != null) return known;
    final f = _diffs[n] = _loadDiff(n);
    // an error is not kept in memory: next time it is retried
    unawaited(
      f.then<void>(
        (_) {},
        onError: (Object _) {
          if (identical(_diffs[n], f)) _diffs.remove(n);
        },
      ),
    );
    return f;
  }

  Future<GenerationDiff> _loadDiff(int n) async {
    final c = app.client!;
    final g = await c.generation(id, n: n);
    final parentN = g.summary.parent;
    final Manifest from = parentN <= 0
        ? Manifest.empty
        : (await c.generation(id, n: parentN)).manifest;
    final d = ManifestDiff(from, g.manifest);
    List<(String, int)> sized(List<String> paths, Manifest m) => [
      for (final p in paths) (p, m[p]?.size ?? 0),
    ];
    return GenerationDiff(
      parent: parentN,
      added: sized(d.added, g.manifest),
      changed: sized(d.changed, g.manifest),
      removed: sized(d.removed, from),
    );
  }

  /// Forgets the history read (e.g. after a restore).
  void invalidateHistory() {
    _history.clear();
    _historyEnd = false;
    _notify();
  }

  // --- tests -----------------------------------------------------------------

  /// Sets the state without IO, for tests and previews.
  @visibleForTesting
  void debugSet({
    int? baseN,
    LocalScan? scan,
    List<JavaRuntime>? javas,
    PendingDownload? pending,
    Transfer? transfer,
    SpaceOutcome? outcome,
    List<GenerationSummary>? history,
    bool? historyEnd,
    Map<int, GenerationDiff>? diffs,
  }) {
    _loaded = true;
    if (baseN != null) _baseN = baseN;
    if (scan != null) _scan = scan;
    if (javas != null) _javas = javas;
    if (pending != null) _pending = pending;
    if (transfer != null) _transfer = transfer;
    if (outcome != null) _outcome = outcome;
    if (history != null) {
      _history
        ..clear()
        ..addAll(history);
    }
    if (historyEnd != null) _historyEnd = historyEnd;
    diffs?.forEach((k, v) => _diffs[k] = SynchronousFuture(v));
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancel?.cancel();
    super.dispose();
  }
}
