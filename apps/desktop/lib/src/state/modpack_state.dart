// Modpack state of a server on this PC: the pack of the local copy
// (minesync-pack.json, or recognized from the jars on first use), prepared
// changes not yet applied, updates, Modrinth search, version or loader change
// with the compatibility check, and the application: everything downloaded
// and verified before touching the folder, then the normal upload to the hub
// (new generation, going back is done from History). Refused while someone is
// playing: it can be queued. Also the package for players (optional mods
// chosen on this PC, .mrpack, Prism, official launcher profile).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:ms_minecraft/ms_minecraft.dart' show pickJava, requiredJava;
import 'package:ms_core/ms_core.dart' show CancelToken, HubUnreachable, LockKeeper;
import 'package:ms_modpack/io.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_modpack/ms_modpack.dart' as mp show checkUpdates;
import 'package:ms_protocol/ms_protocol.dart';
import 'package:path/path.dart' as p;

import '../l10n/l10n.dart';
import 'app_state.dart';
import 'launcher_profile.dart';
import 'space_state.dart';

/// Where the pack reading stands.
enum PackPhase {
  /// Not read yet.
  idle,
  loading,

  /// The server has no folder on this PC.
  noFolder,

  /// No pack and Minecraft version or loader not recognizable.
  noVersion,

  /// Recognizing the jars on Modrinth in progress.
  recognizing,
  ready,

  /// Reading failed ([ModpackController.loadError]).
  error,
}

/// A Modrinth search result.
@immutable
final class SearchHitView {
  const SearchHitView(
    this.hit, {
    required this.fits,
    this.loaders = const [],
    this.installed = false,
  });

  final MrSearchHit hit;

  /// Runs on the server's Minecraft version and loader.
  final bool fits;

  /// Loaders it exists for (to explain why it does not fit).
  final List<String> loaders;
  final bool installed;
}

/// Outcome of applying the changes.
sealed class ApplyState {
  const ApplyState();
}

final class ApplyIdle extends ApplyState {
  const ApplyIdle();
}

/// Waiting for the server to become free.
final class ApplyQueued extends ApplyState {
  const ApplyQueued(this.holder);
  final String holder;
}

final class Applying extends ApplyState {
  const Applying(this.step, {this.done = 0, this.total = 0, this.current});

  /// `pull`, `install`, `download`, `push`.
  final String step;
  final int done;
  final int total;

  /// Mods being downloaded.
  final String? current;
}

final class ApplyDone extends ApplyState {
  const ApplyDone(this.n, this.changes);

  /// Generation created (null if there was nothing to upload).
  final int? n;
  final int changes;
}

final class ApplyFailed extends ApplyState {
  const ApplyFailed(this.reason, [this.error, this.mods = const []]);

  /// `locked`, `lock` (the hub lock could not be taken), `pull`, `java`,
  /// `install`, `unavailable`, `download`, `modrinth`, `push`.
  final String reason;
  final Object? error;

  /// Mods that cannot be installed (`unavailable`).
  final List<PackMod> mods;
}

/// Where the players' package is ready on this PC.
@immutable
final class ClientInstall {
  const ClientInstall({required this.target, required this.n, this.path});

  /// `prism`, `launcher` or `file`.
  final String target;

  /// Generation it was prepared from.
  final int n;

  /// Exported file or game folder.
  final String? path;

  Map<String, Object?> toJson() => {'target': target, 'n': n, 'path': ?path};

  static ClientInstall? fromJson(Object? j) {
    if (j is! Map<String, Object?>) return null;
    final t = j['target'], n = j['n'];
    if (t is! String || n is! int) return null;
    return ClientInstall(target: t, n: n, path: j['path'] as String?);
  }
}

final class ModpackController extends ChangeNotifier {
  ModpackController(this.app, this.id) {
    app.addListener(_onApp);
  }

  final AppState app;
  final String id;

  SpaceState get space => app.spaceState(id);
  ModpackEnv get env => app.modpackEnv;
  SpaceSummary? get summary => app.space(id);
  String? get root => space.folder;

  bool _disposed = false;

  // --- pack ------------------------------------------------------------------

  PackPhase _phase = PackPhase.idle;
  PackPhase get phase => _phase;
  Object? _loadError;
  Object? get loadError => _loadError;

  Pack? _base;
  Pack? _draft;

  /// The pack as it is in the local copy (or as it was recognized).
  Pack? get base => _base;

  /// The pack with the prepared changes.
  Pack? get draft => _draft;

  /// The minesync-pack.json file does not exist yet: it is written on apply.
  bool _baseIsNew = false;
  bool get packIsNew => _baseIsNew;

  /// First mod configuration: the package does not exist yet on the hub and
  /// the mods do. Counts as a change and is always shown in the list.
  bool get firstSetup => _baseIsNew && (_draft?.mods.isNotEmpty ?? false);

  /// The prepared changes (empty if there are none).
  PackDiff? get changes {
    final b = _base, d = _draft;
    return b == null || d == null ? null : PackDiff(b, d);
  }

  /// How many changes (one per mod, plus version/loader).
  int get changeCount {
    final c = changes;
    if (c == null) return 0;
    return (c.mcVersion != null || c.loader != null ? 1 : 0) +
        c.added.length +
        c.removed.length +
        c.updated.length +
        c.toggled.length +
        c.changed.length +
        (c.sharedChanged ? 1 : 0) +
        (firstSetup ? 1 : 0);
  }

  bool get dirty => changeCount > 0;

  /// Reads the pack of the local copy; without a file it rebuilds it from the
  /// jars.
  Future<void> load({bool force = false}) async {
    if (!force && (_phase == PackPhase.loading || _phase == PackPhase.recognizing)) return;
    if (!force && _phase == PackPhase.ready) return;
    final r = root;
    if (r == null) {
      _set(PackPhase.noFolder);
      return;
    }
    _set(PackPhase.loading);
    try {
      final onDisk = await readPackFile(r);
      if (onDisk != null) {
        _base = onDisk;
        _baseIsNew = false;
        if (force || _draft == null || _draft!.mcVersion != onDisk.mcVersion) _draft = onDisk;
        _restoreDraft();
        _set(PackPhase.ready);
        unawaited(_checkWatch());
        return;
      }
      await _recognize(r);
    } on Object catch (e) {
      _loadError = e;
      _set(PackPhase.error);
    }
  }

  /// First use: the folder's jars become the pack. Those Modrinth recognizes
  /// by SHA-1 become Modrinth mods; the others manual entries, server side by
  /// default (client if they are in client-overrides/mods/).
  Future<void> _recognize(String r) async {
    final l = space.layout;
    final mc = l?.mcVersion;
    final loader = _loaderOf(l?.loader);
    final files = await env.scanMods(r);
    if (mc == null || loader == null || (loader != Loader.vanilla && l?.loaderVersion == null)) {
      if (files.isEmpty && mc != null) {
        // vanilla without mods: nothing to recognize
        _base = _draft = Pack(name: summary?.name, mcVersion: mc, loader: Loader.vanilla);
        _baseIsNew = true;
        _set(PackPhase.ready);
        return;
      }
      _set(PackPhase.noVersion);
      return;
    }
    _set(PackPhase.recognizing);
    final mods = <PackMod>[];
    if (files.isNotEmpty) {
      final Map<String, MrVersion> known;
      final Map<String, MrProject> projects;
      try {
        known = await env.modrinth.versionFiles(files.map((f) => f.sha1));
        final ps = await env.modrinth.projects(known.values.map((v) => v.projectId));
        projects = {for (final p in ps) p.id: p};
        _modrinthOk();
      } on ModrinthUnavailable catch (e) {
        _modrinthFailed();
        _loadError = e;
        _set(PackPhase.error);
        return;
      }
      final seen = <String>{};
      for (final f in files) {
        final v = known[f.sha1];
        final base = manualEntry(f);
        if (v == null || !seen.add(v.projectId)) {
          mods.add(base);
          continue;
        }
        final file = v.files.where((x) => x.sha1 == f.sha1).firstOrNull ?? v.primaryFile;
        if (file == null) {
          mods.add(base);
          continue;
        }
        final pr = projects[v.projectId];
        final (side, optional) = pr?.side ?? (PackSide.both, false);
        // a jar in client-overrides/ stays client-only
        final s = base.side == PackSide.client ? PackSide.client : side;
        mods.add(
          base.copyWith(
            name: pr?.title,
            side: s,
            optional: optional,
            source: PackSource.modrinth,
            projectId: v.projectId,
            versionId: v.id,
            versionNumber: v.versionNumber,
            downloads: [file.url],
            requires: requiredProjects(v, null),
          ),
        );
      }
    }
    // libraries that Modrinth marks client-only but that a server mod
    // requires stay on the server
    final pack = withServerDependencies(
      Pack(
        name: summary?.name,
        mcVersion: mc,
        loader: loader,
        loaderVersion: loader == Loader.vanilla ? null : l!.loaderVersion,
        mods: mods,
      ),
    );
    _base = _draft = pack;
    _baseIsNew = true;
    _restoreDraft();
    _set(PackPhase.ready);
  }

  static Loader? _loaderOf(String? s) {
    if (s == null) return null;
    try {
      final l = Loader.parse(s);
      return l == Loader.paper ? null : l;
    } on Object {
      return null;
    }
  }

  // --- changes ---------------------------------------------------------------

  void _edit(Pack Function(Pack d) f) {
    final d = _draft;
    if (d == null) return;
    _draft = f(d);
    if (_apply is ApplyDone || _apply is ApplyFailed) _apply = const ApplyIdle();
    _saveDraft();
    _notify();
  }

  // --- changes prepared on disk ----------------------------------------------

  /// Prepared changes and the «Apply when … quits» queue, with the base
  /// they are made on: not lost by closing the app while someone else plays.
  String get _draftPath => p.join(app.deps.configDir, 'modpack', '$id.draft.json');

  void _saveDraft() {
    final b = _base, d = _draft;
    final f = File(_draftPath);
    try {
      // nothing to remember: draft equal to the base and no queue
      if (b == null || d == null || (d == b && !_queued)) {
        if (f.existsSync()) f.deleteSync();
        return;
      }
      f.parent.createSync(recursive: true);
      // synchronous: it is small, and the app may close right after
      final tmp = File('$_draftPath.tmp')
        ..writeAsStringSync(
          jsonEncode({
            'base': b.toJson(),
            'baseIsNew': _baseIsNew,
            'draft': d.toJson(),
            'queued': _queued,
          }),
          flush: true,
        );
      tmp.renameSync(_draftPath);
    } on Object {
      // without a disk the changes stay only in memory, as before
    }
  }

  /// Restores the saved changes if they are made on the same base; if the
  /// mods changed in the meantime (someone else applied them) they are no
  /// longer valid and the file is removed.
  void _restoreDraft() {
    final f = File(_draftPath);
    if (!f.existsSync()) return;
    try {
      final j = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
      final base = Pack.fromJson(j['base']);
      if (base != _base || (j['baseIsNew'] == true) != _baseIsNew) {
        f.deleteSync();
        return;
      }
      _draft = Pack.fromJson(j['draft']);
      _queued = j['queued'] == true && dirty;
      if (_queued) _apply = ApplyQueued(holder ?? '');
    } on Object {
      // corrupted file: start over from the base
      try {
        f.deleteSync();
      } on FileSystemException {
        // already gone
      }
    }
  }

  /// Turns a mod on or off.
  void toggle(String key) => _edit((d) {
    final m = d.byKey(key);
    return m == null ? d : d.withMods([m.copyWith(disabled: !m.disabled)]);
  });

  /// Changes the side of a mod (mostly for manual additions).
  void setSide(String key, PackSide side) => _edit((d) {
    final m = d.byKey(key);
    return m == null ? d : d.withMods([m.copyWith(side: side)]);
  });

  void setOptional(String key, bool optional) => _edit((d) {
    final m = d.byKey(key);
    return m == null ? d : d.withMods([m.copyWith(optional: optional)]);
  });

  void setPinned(String key, bool pinned) => _edit((d) {
    final m = d.byKey(key);
    return m == null ? d : d.withMods([m.copyWith(pinned: pinned)]);
  });

  /// Who goes away by removing [key] (dependents and orphaned dependencies).
  RemovePlan? planRemoval(String key) {
    final d = _draft;
    return d == null || d.byKey(key) == null ? null : planRemove(d, key);
  }

  void remove(RemovePlan plan) => _edit((d) => plan.apply(d));

  /// Cancels all the prepared changes.
  void discard() {
    _draft = _base;
    _queued = false;
    _apply = const ApplyIdle();
    _saveDraft();
    _notify();
  }

  /// How the mod was before the changes (null if it is new).
  PackMod? before(String key) => _base?.byKey(key);

  // --- Modrinth: availability ------------------------------------------------

  bool _modrinthDown = false;
  DateTime? _lastAttempt;
  Timer? _retry;

  /// Modrinth did not respond to the last request.
  bool get modrinthDown => _modrinthDown;
  DateTime? get lastAttempt => _lastAttempt;

  void _modrinthOk() {
    _modrinthDown = false;
    _lastAttempt = DateTime.now();
    _retry?.cancel();
    _retry = null;
  }

  void _modrinthFailed() {
    _modrinthDown = true;
    _lastAttempt = DateTime.now();
    _retry?.cancel();
    if (!_disposed) _retry = Timer(env.retryEvery, () => unawaited(retryModrinth()));
  }

  /// Retries now: updates, search and, if needed, the recognition.
  Future<void> retryModrinth() async {
    _retry?.cancel();
    _retry = null;
    if (_phase == PackPhase.error && _base == null) {
      await load(force: true);
      return;
    }
    await checkUpdates();
    if (_query.isNotEmpty) await search(_query);
  }

  // --- updates ---------------------------------------------------------------

  List<UpdateCheck> _updates = const [];
  DateTime? _updatesAt;
  bool _updatesLoading = false;

  /// Checks of the Modrinth mods (empty until checked).
  List<UpdateCheck> get updates => _updates;
  DateTime? get updatesAt => _updatesAt;
  bool get updatesLoading => _updatesLoading;

  /// Updates available or blocked (those to show).
  List<UpdateCheck> get pendingUpdates => [
    for (final u in _updates)
      if (u.status == UpdateStatus.available || u.status == UpdateStatus.blocked) u,
  ];

  /// The update of [key] is already in the changes.
  bool updateQueued(String key) {
    final b = _base?.byKey(key), d = _draft?.byKey(key);
    return b != null && d != null && b.versionId != d.versionId;
  }

  Future<void> checkUpdates() async {
    final d = _draft;
    if (d == null || _updatesLoading) return;
    if (!d.mods.any((m) => m.source == PackSource.modrinth)) {
      _updates = const [];
      _updatesAt = DateTime.now();
      _notify();
      return;
    }
    _updatesLoading = true;
    _notify();
    try {
      final base = _base ?? d;
      final cat = await CatalogLoader(env.modrinth).forUpdates(base);
      _updates = mp.checkUpdates(base, cat);
      _updatesAt = DateTime.now();
      _modrinthOk();
    } on ModrinthUnavailable {
      _modrinthFailed();
    } on Object {
      _modrinthFailed();
    } finally {
      _updatesLoading = false;
      _notify();
    }
  }

  /// Puts the update of [key] in the changes.
  void update(String key) {
    final u = _updates.where((u) => u.mod.key == key).firstOrNull;
    if (u == null || u.status != UpdateStatus.available) return;
    _edit((d) => applyUpdates(d, [u], includePinned: true));
  }

  /// «Update all»: skips the blocked and the pinned ones.
  void updateAll() => _edit((d) => applyUpdates(d, pendingUpdates));

  // --- search ----------------------------------------------------------------

  String _query = '';
  bool _onlyCompatible = true;
  MrSearchIndex _sort = MrSearchIndex.relevance;
  List<SearchHitView> _results = const [];
  bool _searching = false;
  Object? _searchError;
  int _searchSeq = 0;

  String get query => _query;
  bool get onlyCompatible => _onlyCompatible;
  MrSearchIndex get sort => _sort;
  List<SearchHitView> get results => _results;
  bool get searching => _searching;
  Object? get searchError => _searchError;

  set onlyCompatible(bool v) {
    _onlyCompatible = v;
    _notify();
    if (_query.isNotEmpty) unawaited(search(_query));
  }

  set sort(MrSearchIndex v) {
    _sort = v;
    _notify();
    if (_query.isNotEmpty) unawaited(search(_query));
  }

  /// Searches Modrinth. With "compatible only" it filters Modrinth by version
  /// and loader; otherwise it shows everything and says why a mod does not fit.
  Future<void> search(String q) async {
    final d = _draft;
    _query = q.trim();
    if (d == null || _query.isEmpty) {
      _results = const [];
      _notify();
      return;
    }
    final seq = ++_searchSeq;
    _searching = true;
    _searchError = null;
    _notify();
    try {
      final r = await env.modrinth.search(
        query: _query,
        gameVersion: _onlyCompatible ? d.mcVersion : null,
        loader: _onlyCompatible && d.loader != Loader.vanilla ? d.loader : null,
        index: _sort,
      );
      if (seq != _searchSeq) return;
      final ok = compatibleLoaders(d.loader).toSet();
      _results = [
        for (final h in r.hits)
          SearchHitView(
            h,
            fits:
                h.gameVersions.contains(d.mcVersion) &&
                (d.loader == Loader.vanilla || h.categories.any(ok.contains)),
            loaders: [
              for (final c in h.categories)
                if (_mrLoaders.contains(c)) c,
            ],
            installed: d.byProject(h.projectId) != null,
          ),
      ];
      _modrinthOk();
    } on ModrinthUnavailable catch (e) {
      if (seq != _searchSeq) return;
      _searchError = e;
      _results = const [];
      _modrinthFailed();
    } on Object catch (e) {
      if (seq != _searchSeq) return;
      _searchError = e;
      _results = const [];
    } finally {
      if (seq == _searchSeq) {
        _searching = false;
        _notify();
      }
    }
  }

  static const _mrLoaders = {'fabric', 'quilt', 'forge', 'neoforge'};

  /// The plan to add [projectId] (with dependencies).
  Future<AddPlan> planAddition(String projectId, {String? versionId}) async {
    final d = _draft!;
    try {
      final cat = await CatalogLoader(env.modrinth).forAdd(d, projectId, versionId: versionId);
      _modrinthOk();
      return planAdd(d, cat, projectId, versionId: versionId);
    } on ModrinthUnavailable {
      _modrinthFailed();
      rethrow;
    }
  }

  /// The versions of [projectId] that run on the server (for "Choose another
  /// version..."), newest first.
  Future<List<MrVersion>> versionsFor(String projectId) async {
    final d = _draft!;
    final all = await env.modrinth.versions(
      projectId,
      gameVersions: [d.mcVersion],
      loaders: d.loader == Loader.vanilla ? null : compatibleLoaders(d.loader),
    );
    return all..sort(newestFirst);
  }

  /// Puts the mod and its dependencies in the changes.
  void add(AddPlan plan) {
    if (!plan.ok) return;
    _edit(plan.apply);
    _results = [
      for (final r in _results)
        r.hit.projectId == plan.projectId
            ? SearchHitView(r.hit, fits: r.fits, loaders: r.loaders, installed: true)
            : r,
    ];
    _notify();
  }

  /// Adds a hand-picked jar (stays as it is, never updated).
  Future<PackMod?> addJar(String path, {PackSide side = PackSide.server}) async {
    final d = _draft, r = root;
    if (d == null || r == null) return null;
    final name = p.basename(path);
    final rel = side == PackSide.client ? '$clientOverridesDir/mods/$name' : 'mods/$name';
    final dest = insideRoot(r, rel);
    final f = File(path);
    if (!f.existsSync()) throw FileSystemException('not found', path);
    final hashed = await hashFile(path, relPath: rel);
    final m = manualEntry(hashed, side: side);
    if (p.normalize(f.absolute.path) != p.normalize(File(dest).absolute.path)) {
      await Directory(p.dirname(dest)).create(recursive: true);
      await f.copy(dest);
    }
    // the file is already in place: for the new pack there is nothing to
    // download, but the starting pack does not know it
    _edit((d) => d.withMods([m]));
    return m;
  }

  // --- version and loader ----------------------------------------------------

  /// Checks every mod for [mcVersion] and [loader] before changing them.
  Future<CompatReport> checkRetarget(String mcVersion, Loader loader, String? loaderVersion) async {
    final d = _draft!;
    final target = PackTarget(mcVersion, loader);
    try {
      final cat = await CatalogLoader(env.modrinth).forRetarget(d, target);
      _modrinthOk();
      return planRetarget(
        d,
        cat,
        mcVersion: mcVersion,
        loader: loader,
        loaderVersion: loader == Loader.vanilla ? null : loaderVersion,
      );
    } on ModrinthUnavailable {
      _modrinthFailed();
      rethrow;
    }
  }

  /// Puts the change in the changes: the ready ones brought to the new
  /// version, the blocked ones removed.
  void retarget(CompatReport report, {bool keepManual = true}) {
    _edit((_) => report.apply(keepManual: keepManual));
    unawaitedClearWatch();
  }

  /// Loader versions for [mcVersion] (stable first).
  Future<List<(String, bool)>> loaderVersions(Loader loader, String mcVersion) =>
      env.installer().loaderVersions(loader, mcVersion);

  /// Minecraft versions (releases only if [releasesOnly]).
  Future<List<String>> minecraftVersions({bool releasesOnly = true}) async => [
    for (final v in await env.installer().mojangVersions())
      if (!releasesOnly || v.type == 'release') v.id,
  ];

  /// «Notify me when they are ready»: rechecks at every opening.
  String? get watch => app.config.prefs['modpack.watch.$id'] as String?;

  /// The saved check now has no blocked mods.
  bool _watchReady = false;
  bool get watchReady => _watchReady;

  Future<void> setWatch(String mcVersion, Loader loader, String? loaderVersion) =>
      app.setPref('modpack.watch.$id', [mcVersion, loader.name, ?loaderVersion].join('|'));

  void unawaitedClearWatch() {
    _watchReady = false;
    if (watch != null) unawaited(app.setPref('modpack.watch.$id', null));
  }

  Future<void> _checkWatch() async {
    final w = watch;
    if (w == null || _draft == null) return;
    final f = w.split('|');
    final loader = _loaderOf(f.length > 1 ? f[1] : null);
    if (loader == null) return;
    try {
      final r = await checkRetarget(f[0], loader, f.length > 2 ? f[2] : null);
      if (r.blocked.isEmpty && !_watchReady) {
        _watchReady = true;
        _notify();
        await app.deps.platform.notifications.show(
          title: summary?.name ?? id,
          body: AppStrings(app.lang).modpack.watchReadyNotice(f[0]),
        );
      }
    } on Object {
      // retried at the next opening
    }
  }

  // --- application -----------------------------------------------------------

  ApplyState _apply = const ApplyIdle();
  ApplyState get applyState => _apply;
  bool _queued = false;

  /// The changes are waiting for the server to become free.
  bool get queued => _queued;

  /// Who holds the server, if someone is playing (live lock, mine too).
  String? get holder {
    final l = summary?.lock;
    return l == null || l.stale ? null : l.name;
  }

  bool get locked => holder != null;
  bool get applying => _applyRunning || _apply is Applying;

  /// [apply] is running, also in the moments it shows no step.
  bool _applyRunning = false;

  /// Applies when the server becomes free (warning first).
  void queueApply(bool on) {
    _queued = on && dirty;
    _apply = _queued ? ApplyQueued(holder ?? '') : const ApplyIdle();
    _saveDraft();
    _notify();
    if (_queued && !locked) unawaited(apply());
  }

  void _onApp() {
    if (_queued && !locked && !applying && app.connection == Connection.online) {
      _queued = false;
      _saveDraft();
      unawaited(() async {
        await app.deps.platform.notifications.show(
          title: summary?.name ?? id,
          body: AppStrings(app.lang).modpack.queuedNotice,
        );
        await apply();
      }());
    }
    _notify();
  }

  /// Applies the changes: local copy to the head, new server if version or
  /// loader change, mods downloaded and verified (if anything fails the folder
  /// does not change), pack written, upload to the hub.
  ///
  /// The hub lock is held from before the pull to after the upload, kept
  /// alive like a session's: nobody can start playing (here or on another
  /// PC) on a folder that is changing, and the upload cannot find the hub
  /// moved on after the mods were already swapped. Without it a friend
  /// starting the server in that window left this folder changed but
  /// impossible to upload.
  Future<ApplyState> apply() async {
    final r = root, d = _draft, b = _base;
    if (r == null || d == null || b == null || applying) return _apply;
    if (locked) return _done(ApplyFailed('locked', holder));
    _applyRunning = true;
    try {
      return await _applyLocking(r, d, b);
    } finally {
      _applyRunning = false;
    }
  }

  Future<ApplyState> _applyLocking(String r, Pack d, Pack b) async {
    // 0. the pack on disk changed since it was read (e.g. prefetch)
    if (!_baseIsNew) {
      final now = await readPackFile(r);
      if (now != null && now != b) {
        _base = now;
        _draft = now;
        _saveDraft();
        return _done(const ApplyFailed('changedMeanwhile'));
      }
    }

    final c = app.client;
    if (c == null) return _done(const ApplyFailed('lock', HubUnreachable('not connected')));
    final LockGrant lock;
    try {
      lock = await c.acquireLock(id, const LockInfo(client: desktopClient, action: 'push'));
    } on ApiError catch (e) {
      if (e.code != ErrorCode.locked) return _done(ApplyFailed('lock', e));
      // someone started playing since the last refresh
      await app.refreshSpaces().catchError((Object _) {});
      return _done(ApplyFailed('locked', holder));
    } on Object catch (e) {
      return _done(ApplyFailed('lock', e));
    }
    final keeper = LockKeeper(c, id, lock, cancel: CancelToken())..start();
    try {
      return await _applyHolding(r, d, b, lock);
    } finally {
      keeper.stop();
      try {
        await c.releaseLock(id, lock.token);
      } on Object {
        // it expires by itself
      }
      // the new head and the lock gone at once, without waiting for the
      // hub's events
      await app.refreshSpaces().catchError((Object _) {});
    }
  }

  Future<ApplyState> _applyHolding(String r, Pack d, Pack b, LockGrant lock) async {
    final count = changeCount;
    final diff = PackDiff(b, d);

    // 1. the local copy must be at the head, or the upload fails; a prefetch
    // started with the same unlock is left to finish
    await space.whenIdle();
    if (!space.upToDate && (summary?.headN ?? 0) > 0) {
      _set2(const Applying('pull'));
      final pulled = await space.pull();
      if (pulled == null) return _done(ApplyFailed('pull', _outcomeError()));
      final now = await readPackFile(r);
      if (now != null && now != b) {
        // someone else changed the mods: recompute on the new base
        _base = now;
        _draft = now;
        _saveDraft();
        return _done(const ApplyFailed('changedMeanwhile'));
      }
    }

    // 2. new server if version or loader change
    if (diff.mcVersion != null || diff.loader != null) {
      final need = requiredJava(d.mcVersion);
      await space.ensureJava();
      final java = pickJava(space.javas ?? const [], need);
      if (java == null || (need > 0 && java.major > 0 && java.major < need)) {
        return _done(ApplyFailed('java', need));
      }
      _set2(const Applying('install'));
      try {
        await env.installer().install(
          ServerInstallRequest(
            dir: r,
            mcVersion: d.mcVersion,
            loader: d.loader,
            loaderVersion: d.loaderVersion,
            javaPath: java.path,
          ),
        );
      } on Object catch (e) {
        return _done(ApplyFailed('install', e));
      }
    }

    // 3. mods: everything downloaded and verified before touching the folder
    try {
      final files = await env.scanMods(r);
      // even on first configuration the base is the pack recognized from the
      // jars on disk (with their SHA-1): an update removes the old jar, or two
      // versions of the same mod would remain
      final plan = planInstall(from: b, to: d, files: files);
      if (plan.unavailable.isNotEmpty) {
        return _done(ApplyFailed('unavailable', null, plan.unavailable));
      }
      final total = plan.downloadBytes;
      var done = 0;
      final got = <String, int>{};
      _set2(Applying('download', total: total));
      await applyInstallPlan(
        r,
        plan,
        env.downloader,
        onProgress: (dl, received, _) {
          got[dl.location] = received;
          done = got.values.fold(0, (a, x) => a + x);
          _set2(
            Applying('download', done: done, total: total, current: dl.mod.name ?? dl.mod.file),
          );
        },
      );
    } on ModsIncompatible catch (e) {
      return _done(ApplyFailed('incompatible', e, [for (final m in e.mods) m.mod]));
    } on Object catch (e) {
      return _done(ApplyFailed('download', e));
    }
    _base = d;
    _baseIsNew = false;

    // 4. normal upload (new generation)
    _set2(const Applying('push'));
    await space.whenIdle();
    final pushed = await space.push(
      message: AppStrings(app.lang).modpack.pushMessage(count),
      lock: lock,
    );
    if (pushed == null) return _done(ApplyFailed('push', _outcomeError()));
    // the updates of the mods that the application did not touch remain
    _updates = [
      for (final u in _updates)
        if (d.byKey(u.mod.key)?.versionId == u.mod.versionId) u,
    ];
    _saveDraft();
    return _done(ApplyDone(pushed.generation?.n, count));
  }

  Object? _outcomeError() => switch (space.outcome) {
    OpFailed(:final error) => error,
    _ => null,
  };

  ApplyState _done(ApplyState s) {
    _apply = s;
    _notify();
    return s;
  }

  void _set2(ApplyState s) {
    _apply = s;
    _notify();
  }

  /// Closes the shown outcome.
  void clearApply() {
    if (_apply is ApplyDone || _apply is ApplyFailed) _apply = const ApplyIdle();
    _notify();
  }

  // --- players' package ------------------------------------------------------

  /// Optional mods chosen on this PC (mod keys).
  Set<String> get chosenOptional {
    final v = app.config.prefs['modpack.optional.$id'];
    if (v is List) return {...v.whereType<String>()};
    // by default: all the optional ones
    return {
      for (final m in _base?.mods ?? const <PackMod>[])
        if (m.optional) m.key,
    };
  }

  Future<void> chooseOptional(String key, bool on) async {
    final s = chosenOptional;
    on ? s.add(key) : s.remove(key);
    await app.setPref('modpack.optional.$id', s.toList()..sort());
    _notify();
  }

  /// Where the package was prepared last time.
  ClientInstall? get clientInstall =>
      ClientInstall.fromJson(app.config.prefs['modpack.client.$id']);

  /// The pack as it was when prepared (to tell what changed).
  Pack? get clientSnapshot {
    try {
      final f = File(_snapshotPath);
      return f.existsSync() ? Pack.decode(f.readAsStringSync()) : null;
    } on Object {
      return null;
    }
  }

  String get _snapshotPath => p.join(app.deps.configDir, 'modpack', '$id.client.json');

  bool? _prismChecked;
  String? _prism;

  /// Prism Launcher on this PC (null until searched).
  bool? get prismFound => _prismChecked;
  String? get prismPath => _prism;

  /// Folder of the official launcher, if present.
  String? get launcherDir => env.tools.officialLauncher();

  Future<void> findPrism() async {
    _prism = await env.tools.prism();
    _prismChecked = _prism != null;
    _notify();
  }

  String? _clientBusy;
  Object? _clientError;
  String? _exported;

  /// Operation in progress on the package: `export`, `prism`, `launcher`.
  String? get clientBusy => _clientBusy;
  Object? get clientError => _clientError;

  /// Last exported file.
  String? get exported => _exported;

  /// Name of the `.mrpack` file for generation [n].
  String mrpackName(int n) {
    final name = (_base?.name ?? summary?.name ?? id).replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return '$name-$n.mrpack';
  }

  /// The local copy is at the head: the package can be prepared from it.
  bool get clientReady => space.upToDate && _base != null && !_baseIsNew;

  /// Exports the `.mrpack` (with the optional mods chosen here) to the
  /// Downloads folder. Returns the path.
  Future<String?> exportMrpack({String target = 'file'}) async {
    final r = root, b = _base;
    final n = space.baseN ?? 0;
    if (r == null || b == null || _clientBusy != null) return null;
    _clientBusy = target == 'prism' ? 'prism' : 'export';
    _clientError = null;
    _notify();
    try {
      final out = p.join(env.tools.downloads(), mrpackName(n));
      await exportClientMrpack(
        r,
        b,
        out,
        versionId: '$n',
        name: b.name ?? summary?.name,
        chosenOptional: chosenOptional,
      );
      _exported = out;
      if (target == 'prism') {
        final exe = _prism ?? await env.tools.prism();
        if (exe == null) throw const LauncherProfileError('noPrism');
        await env.tools.openInPrism(exe, out);
      }
      await _remember(target, n, out, b);
      return out;
    } on Object catch (e) {
      _clientError = e;
      return null;
    } finally {
      _clientBusy = null;
      _notify();
    }
  }

  /// Creates (or updates) the profile in the official launcher.
  Future<LauncherProfileResult?> createProfile() async {
    final r = root, b = _base, dir = launcherDir;
    final n = space.baseN ?? 0;
    if (r == null || b == null || dir == null || _clientBusy != null) return null;
    _clientBusy = 'launcher';
    _clientError = null;
    _notify();
    try {
      final plan = planClientPack(
        b,
        await listServerFiles(r),
        versionId: '$n',
        name: b.name,
        chosenOptional: chosenOptional,
      );
      final res = await createLauncherProfile(
        launcherDir: dir,
        spaceId: id,
        displayName: summary?.name ?? id,
        plan: plan,
        serverRoot: r,
        dl: env.downloader,
        now: app.now(),
      );
      await _remember('launcher', n, res.gameDir, b);
      return res;
    } on Object catch (e) {
      _clientError = e;
      return null;
    } finally {
      _clientBusy = null;
      _notify();
    }
  }

  Future<void> _remember(String target, int n, String path, Pack pack) async {
    await app.setPref(
      'modpack.client.$id',
      ClientInstall(target: target, n: n, path: path).toJson(),
    );
    await writeFileAtomic(_snapshotPath, pack.encodeBytes());
  }

  Future<void> openUrl(String url) => env.tools.openUrl(url);

  // --- tests -----------------------------------------------------------------

  /// Sets the state without IO, for tests and previews.
  @visibleForTesting
  void debugSet({
    PackPhase? phase,
    Pack? base,
    Pack? draft,
    bool? packIsNew,
    List<UpdateCheck>? updates,
    DateTime? updatesAt,
    bool? modrinthDown,
    DateTime? lastAttempt,
    String? query,
    List<SearchHitView>? results,
    bool? onlyCompatible,
    Object? searchError,
    ApplyState? applyState,
    bool? queued,
    bool? prismFound,
    String? exported,
  }) {
    if (phase != null) _phase = phase;
    if (base != null) _base = base;
    if (draft != null) _draft = draft;
    if (base != null && draft == null) _draft ??= base;
    if (packIsNew != null) _baseIsNew = packIsNew;
    if (updates != null) _updates = updates;
    if (updatesAt != null) _updatesAt = updatesAt;
    if (modrinthDown != null) _modrinthDown = modrinthDown;
    if (lastAttempt != null) _lastAttempt = lastAttempt;
    if (query != null) _query = query;
    if (results != null) _results = results;
    if (onlyCompatible != null) _onlyCompatible = onlyCompatible;
    if (searchError != null) _searchError = searchError;
    if (applyState != null) _apply = applyState;
    if (queued != null) _queued = queued;
    if (prismFound != null) {
      _prismChecked = prismFound;
      _prism = prismFound ? '/usr/bin/prismlauncher' : null;
    }
    if (exported != null) _exported = exported;
    _notify();
  }

  // --- mod icons -------------------------------------------------------------

  final _icons = <String, String?>{};
  bool _iconsLoading = false;

  /// Icon URL of the Modrinth project [projectId], if already read.
  String? iconUrlOf(String? projectId) => projectId == null ? null : _icons[projectId];

  /// Reads from Modrinth the icons of the mods it does not have yet (in
  /// blocks of 100, once per project; responses stay in the disk cache).
  Future<void> loadIcons() async {
    final d = _draft ?? _base;
    if (_iconsLoading || d == null) return;
    final ids = {
      for (final m in d.mods)
        if (m.projectId != null && !_icons.containsKey(m.projectId)) m.projectId!,
    }.toList();
    if (ids.isEmpty) return;
    _iconsLoading = true;
    try {
      for (var i = 0; i < ids.length; i += 100) {
        final chunk = ids.sublist(i, i + 100 > ids.length ? ids.length : i + 100);
        for (final id in chunk) {
          _icons[id] = null;
        }
        for (final p in await env.modrinth.projects(chunk)) {
          _icons[p.id] = p.iconUrl;
        }
      }
    } on Object {
      // without Modrinth the placeholders remain
    } finally {
      _iconsLoading = false;
      _notify();
    }
  }

  void _set(PackPhase ph) {
    _phase = ph;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    app.removeListener(_onApp);
    super.dispose();
  }
}
