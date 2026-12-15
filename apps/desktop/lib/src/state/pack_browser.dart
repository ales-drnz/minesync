// Modrinth modpack catalog in the «New server» flow, modeled on the Modrinth
// tab of Prism Launcher: list right at opening (most downloaded), search while
// typing (with a 300 ms pause), sorting, filters by loader and Minecraft
// version, pages with offset («Load more» or scrolling), details of the chosen
// modpack with its versions. Icons go through the modpack transport (never the
// real network in tests) and stay cached in memory and, if available, on disk.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:path/path.dart' as p;

/// Catalog sorting.
enum PackSort {
  downloads(MrSearchIndex.downloads),
  relevance(MrSearchIndex.relevance),
  newest(MrSearchIndex.newest),
  updated(MrSearchIndex.updated);

  const PackSort(this.mr);
  final MrSearchIndex mr;
}

/// Loaders that can be filtered (those of MineSync servers).
const packLoaders = [Loader.fabric, Loader.quilt, Loader.neoforge, Loader.forge];

/// The loader of a result, from its categories.
Loader? hitLoader(MrSearchHit h) {
  for (final l in packLoaders) {
    if (h.categories.contains(mrLoader(l))) return l;
  }
  return null;
}

/// All the loaders of a result.
List<Loader> hitLoaders(MrSearchHit h) => [
  for (final l in packLoaders)
    if (h.categories.contains(mrLoader(l))) l,
];

/// Comparison between Minecraft versions (`1.21.1` > `1.20.6`, `26.1` >
/// `1.21.11`); non-numeric pieces count as zero.
int compareMc(String a, String b) {
  final x = a.split(RegExp('[.-]')), y = b.split(RegExp('[.-]'));
  for (var i = 0; i < x.length || i < y.length; i++) {
    final p = i < x.length ? int.tryParse(x[i]) ?? 0 : 0;
    final q = i < y.length ? int.tryParse(y[i]) ?? 0 : 0;
    if (p != q) return p.compareTo(q);
  }
  return 0;
}

/// The latest Minecraft version among [versions] (null if empty).
String? latestMc(Iterable<String> versions) {
  String? best;
  for (final v in versions) {
    if (best == null || compareMc(v, best) > 0) best = v;
  }
  return best;
}

/// Project icons: memory (LRU) and, with [dir], disk. A single request per
/// URL even if several rows ask for it together. Only https, at most
/// [maxBytes].
final class IconCache {
  IconCache(this.transport, {required this.userAgent, this.dir, this.maxEntries = 300});

  final HttpTransport transport;
  final String userAgent;

  /// Disk cache folder (null: memory only).
  final String? dir;
  final int maxEntries;
  static const maxBytes = 1 << 20;

  final _mem = <String, Uint8List>{};
  final _failed = <String>{};
  final _pending = <String, Future<Uint8List?>>{};

  /// The icon already in memory, if any.
  Uint8List? peek(String url) => _mem[url];

  /// True if the icon could not be obtained (the fallback drawing is shown).
  bool failed(String url) => _failed.contains(url);

  /// Marks the icon as unreadable (broken image).
  void markFailed(String url) {
    _failed.add(url);
    _mem.remove(url);
  }

  Future<Uint8List?> load(String url) {
    final hit = _mem[url];
    if (hit != null) return SynchronousFuture(hit);
    if (_failed.contains(url)) return SynchronousFuture(null);
    // the callback must not return the future itself (it would wait on itself)
    return _pending[url] ??= _fetch(url).whenComplete(() {
      _pending.remove(url);
    });
  }

  /// File name: 64-bit FNV-1a of the URL (stable from one launch to the
  /// next).
  String _file(String url) {
    var h = BigInt.parse('cbf29ce484222325', radix: 16);
    final prime = BigInt.parse('100000001b3', radix: 16);
    final mask = (BigInt.one << 64) - BigInt.one;
    for (final c in url.codeUnits) {
      h = ((h ^ BigInt.from(c)) * prime) & mask;
    }
    return p.join(dir!, '${h.toRadixString(16).padLeft(16, '0')}.img');
  }

  Future<Uint8List?> _fetch(String url) async {
    final u = Uri.tryParse(url);
    if (u == null || u.scheme != 'https' || u.host.isEmpty) {
      _failed.add(url);
      return null;
    }
    try {
      if (dir != null) {
        final f = File(_file(url));
        if (f.existsSync()) return _put(url, await f.readAsBytes());
      }
      final res = await transport.send(HttpReq('GET', u, headers: {'User-Agent': userAgent}));
      if (!res.ok) {
        await res.drain();
        _failed.add(url);
        return null;
      }
      final b = await res.readAll(max: maxBytes);
      if (b.isEmpty) {
        _failed.add(url);
        return null;
      }
      if (dir != null) {
        try {
          await Directory(dir!).create(recursive: true);
          await File(_file(url)).writeAsBytes(b, flush: true);
        } on FileSystemException {
          // the disk cache is a bonus
        }
      }
      return _put(url, b);
    } on Object {
      _failed.add(url);
      return null;
    }
  }

  Uint8List _put(String url, Uint8List b) {
    _mem.remove(url);
    _mem[url] = b;
    while (_mem.length > maxEntries) {
      _mem.remove(_mem.keys.first);
    }
    return b;
  }
}

/// The catalog with the details of the chosen modpack.
final class PackBrowser extends ChangeNotifier {
  PackBrowser(
    this.modrinth, {
    this.debounce = const Duration(milliseconds: 300),
    this.pageSize = 20,
  });

  final ModrinthClient modrinth;

  /// Pause after the last keystroke before searching.
  final Duration debounce;
  final int pageSize;
  bool _disposed = false;

  // --- list ------------------------------------------------------------------

  String query = '';
  PackSort sort = PackSort.downloads;
  Loader? loader;
  String? mcVersion;

  /// Minecraft versions for the filter (releases only, newest first).
  List<String>? mcVersions;

  bool started = false;
  List<MrSearchHit> hits = const [];
  int total = 0;

  /// First page loading (skeletons in place of the rows).
  bool loading = false;
  bool loadingMore = false;

  /// Error of the first page (Modrinth does not respond): error state with
  /// «Try again».
  Object? error;

  /// Error of a later page: the rows stay, «Try again» at the bottom.
  Object? moreError;
  int _gen = 0;
  Timer? _timer;

  bool get hasMore => hits.length < total;

  /// First opening: loads the most downloaded and the game versions.
  void open() {
    if (started) return;
    started = true;
    unawaited(reload());
    unawaited(loadMcVersions());
  }

  Future<void> loadMcVersions() async {
    try {
      final all = await modrinth.gameVersions();
      mcVersions = [
        for (final v in all)
          if (v.versionType == 'release') v.version,
      ]..sort((a, b) => compareMc(b, a));
    } on Object {
      mcVersions = const [];
    }
    _notify();
  }

  /// The search text: searches [debounce] after the last keystroke.
  void setQuery(String q) {
    if (q.trim() == query) return;
    query = q.trim();
    _timer?.cancel();
    _timer = Timer(debounce, () => unawaited(reload()));
  }

  /// Searches immediately (Enter in the field).
  void searchNow(String q) {
    _timer?.cancel();
    query = q.trim();
    unawaited(reload());
  }

  void setSort(PackSort s) {
    if (s == sort) return;
    sort = s;
    unawaited(reload());
  }

  void setLoader(Loader? l) {
    if (l == loader) return;
    loader = l;
    unawaited(reload());
  }

  void setMcVersion(String? v) {
    if (v == mcVersion) return;
    mcVersion = v;
    unawaited(reload());
  }

  /// Restarts from the first page with the current search and filters.
  Future<void> reload() async {
    _timer?.cancel();
    final gen = ++_gen;
    hits = const [];
    total = 0;
    loading = true;
    loadingMore = false;
    error = null;
    moreError = null;
    _notify();
    try {
      final r = await _search(0);
      if (gen != _gen) return;
      hits = r.hits;
      total = r.total;
    } on Object catch (e) {
      if (gen != _gen) return;
      error = e;
    }
    loading = false;
    _notify();
  }

  /// The next page.
  Future<void> loadMore() async {
    if (loading || loadingMore || !hasMore || error != null) return;
    final gen = _gen;
    loadingMore = true;
    moreError = null;
    _notify();
    try {
      final r = await _search(hits.length);
      if (gen != _gen) return;
      final seen = {for (final h in hits) h.projectId};
      hits = [
        ...hits,
        for (final h in r.hits)
          if (!seen.contains(h.projectId)) h,
      ];
      // empty page: nothing more (even if the total said there was more)
      total = r.hits.isEmpty ? hits.length : r.total;
    } on Object catch (e) {
      if (gen != _gen) return;
      moreError = e;
    }
    loadingMore = false;
    _notify();
  }

  Future<MrSearchResult> _search(int offset) => modrinth.search(
    query: query,
    projectType: 'modpack',
    loader: loader,
    gameVersion: mcVersion,
    // relevance without text is a random order: better the most downloaded
    index: query.isEmpty && sort == PackSort.relevance ? MrSearchIndex.downloads : sort.mr,
    offset: offset,
    limit: pageSize,
  );

  // --- details ---------------------------------------------------------------

  MrSearchHit? selected;
  MrProject? project;
  Object? projectError;
  List<MrVersion>? versions;
  Object? versionsError;

  /// Also shows betas (and alphas) in the version list.
  bool showBeta = false;
  MrVersion? version;
  int _selGen = 0;

  bool get detailsLoading => selected != null && (project == null || versions == null);

  /// The versions to show, newest first.
  List<MrVersion> get visibleVersions => [
    for (final v in versions ?? const <MrVersion>[])
      if (showBeta || v.versionType == MrVersionType.release || v.id == version?.id) v,
  ];

  /// Compatible with the active filters (loader and game version).
  bool fitsFilters(MrVersion v) =>
      (loader == null || v.loaders.contains(mrLoader(loader!))) &&
      (mcVersion == null || v.gameVersions.contains(mcVersion));

  Future<void> select(MrSearchHit h) async {
    if (selected?.projectId == h.projectId && projectError == null && versionsError == null) {
      return;
    }
    final gen = ++_selGen;
    selected = h;
    project = null;
    projectError = null;
    versions = null;
    versionsError = null;
    version = null;
    _notify();
    await Future.wait([
      modrinth
          .project(h.projectId)
          .then((p) {
            if (gen == _selGen) project = p;
          })
          .catchError((Object e) {
            if (gen == _selGen) projectError = e;
          }),
      modrinth
          .versions(h.projectId)
          .then((vs) {
            if (gen != _selGen) return;
            final l = vs.toList()..sort(newestFirst);
            versions = l;
            version = defaultVersion(l);
            if (version != null && version!.versionType != MrVersionType.release) {
              showBeta = true;
            }
          })
          .catchError((Object e) {
            if (gen == _selGen) {
              versions = const [];
              versionsError = e;
            }
          }),
    ]);
    if (gen == _selGen) _notify();
  }

  /// The proposed version: the latest release compatible with the filters,
  /// then the latest release, then the latest overall ([vs] newest first).
  MrVersion? defaultVersion(List<MrVersion> vs) =>
      vs.where((v) => v.versionType == MrVersionType.release && fitsFilters(v)).firstOrNull ??
      vs.where((v) => v.versionType == MrVersionType.release).firstOrNull ??
      vs.where(fitsFilters).firstOrNull ??
      vs.firstOrNull;

  /// Retries the details of the chosen modpack.
  Future<void> retryDetails() async {
    final h = selected;
    if (h == null) return;
    selected = null;
    await select(h);
  }

  void setShowBeta(bool v) {
    showBeta = v;
    final cur = version;
    if (!v && cur != null && cur.versionType != MrVersionType.release) {
      version = defaultVersion(versions ?? const []) ?? cur;
    }
    _notify();
  }

  void chooseVersion(MrVersion v) {
    version = v;
    _notify();
  }

  void clearSelection() {
    _selGen++;
    selected = null;
    project = null;
    versions = null;
    version = null;
    projectError = null;
    versionsError = null;
    _notify();
  }

  /// Sets the state without network, for tests and previews.
  @visibleForTesting
  void debugSet({
    List<MrSearchHit>? hits,
    int? total,
    bool? loading,
    Object? error,
    List<String>? mcVersions,
    MrSearchHit? selected,
    MrProject? project,
    List<MrVersion>? versions,
    MrVersion? version,
  }) {
    started = true;
    if (hits != null) this.hits = hits;
    if (total != null) this.total = total;
    if (loading != null) this.loading = loading;
    if (error != null) this.error = error;
    if (mcVersions != null) this.mcVersions = mcVersions;
    if (selected != null) this.selected = selected;
    if (project != null) this.project = project;
    if (versions != null) this.versions = versions;
    if (version != null) this.version = version;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
