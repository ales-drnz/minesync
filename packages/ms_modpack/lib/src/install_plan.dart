// Server-side install plan: from the previous pack and the new one, looking
// at the files actually present, what to download, move (enable, disable,
// change side) and delete. Only files that the previous pack knew with the
// same hash are deleted: an unknown jar, or one replaced by hand, is never
// touched.
import 'package:ms_protocol/ms_protocol.dart' show caseFoldKey, comparePaths;

import 'pack.dart';

/// A file to download.
final class InstallDownload {
  const InstallDownload(this.mod, this.location);
  final PackMod mod;

  /// Where it goes in the server folder ([PackMod.diskLocation]).
  final String location;
}

/// A move (rename) inside the server folder.
final class InstallMove {
  const InstallMove(this.from, this.to, this.mod);
  final String from;
  final String to;
  final PackMod mod;
}

/// The plan.
final class InstallPlan {
  const InstallPlan({
    required this.pack,
    this.downloads = const [],
    this.moves = const [],
    this.deletes = const [],
    this.unavailable = const [],
  });

  /// The pack being installed.
  final Pack pack;
  final List<InstallDownload> downloads;
  final List<InstallMove> moves;

  /// Files to remove (paths in the server folder).
  final List<String> deletes;

  /// Mods that are missing and have no URL (manual, CurseForge by hand), or
  /// whose place is taken by an unknown jar: the admin must step in.
  final List<PackMod> unavailable;

  bool get isEmpty => downloads.isEmpty && moves.isEmpty && deletes.isEmpty;

  /// Bytes to download.
  int get downloadBytes => downloads.fold(0, (a, d) => a + d.mod.size);
}

/// Plans the move from [from] (null: new server or one without a pack) to
/// [to] with the present files [files] (at least the mods' locations are
/// needed, with SHA-1).
InstallPlan planInstall({Pack? from, required Pack to, required Iterable<LocalFile> files}) {
  final local = <String, LocalFile>{for (final f in files) caseFoldKey(f.path): f};
  final bySha = <String, List<LocalFile>>{};
  for (final f in local.values) {
    (bySha[f.sha1] ??= []).add(f);
  }
  final downloads = <InstallDownload>[];
  final moves = <InstallMove>[];
  final unavailable = <PackMod>[];
  final keep = <String>{}; // locations taken by the new pack
  final consumed = <String>{}; // files moved elsewhere
  for (final m in to.mods) {
    keep.add(caseFoldKey(m.diskLocation));
  }
  for (final m in to.mods) {
    final dest = m.diskLocation;
    final here = local[caseFoldKey(dest)];
    if (here != null && here.sha1 == m.sha1) continue;
    // the same file elsewhere, in a location of the previous pack that the
    // new one does not use: move it instead of downloading it again
    final old = from?.byKey(m.key);
    final candidates = <String>[
      if (old != null) ...[old.diskLocation, old.location, '${old.location}$disabledSuffix'],
      // also from the other side (a manual jar put in the wrong folder)
      for (final l in [m.path, '$clientOverridesDir/${m.path}']) ...[l, '$l$disabledSuffix'],
    ];
    LocalFile? src;
    for (final c in candidates) {
      final f = local[caseFoldKey(c)];
      if (f != null &&
          f.sha1 == m.sha1 &&
          !keep.contains(caseFoldKey(c)) &&
          !consumed.contains(caseFoldKey(c))) {
        src = f;
        break;
      }
    }
    if (src != null && here == null) {
      consumed.add(caseFoldKey(src.path));
      moves.add(InstallMove(src.path, dest, m));
      continue;
    }
    if (m.downloads.isEmpty) {
      unavailable.add(m);
      continue;
    }
    downloads.add(InstallDownload(m, dest));
  }
  // files of the previous pack that the new one no longer wants
  final deletes = <String>{};
  if (from != null) {
    for (final m in from.mods) {
      for (final loc in {m.diskLocation, m.location, '${m.location}$disabledSuffix'}) {
        final k = caseFoldKey(loc);
        final f = local[k];
        if (f == null || f.sha1 != m.sha1) continue;
        if (keep.contains(k) || consumed.contains(k)) continue;
        deletes.add(f.path);
      }
    }
  }
  // a download over a present file (with another hash) replaces it: only if
  // that file was in the previous pack, otherwise it is a manual jar that
  // is set aside
  for (final d in downloads.toList()) {
    final f = local[caseFoldKey(d.location)];
    if (f == null) continue;
    final wasOurs =
        from?.mods.any(
          (m) => caseFoldKey(m.diskLocation) == caseFoldKey(f.path) && m.sha1 == f.sha1,
        ) ??
        false;
    if (wasOurs) {
      deletes.add(f.path);
    } else {
      // conflict with an unknown jar: it is not overwritten
      downloads.remove(d);
      unavailable.add(d.mod);
    }
  }
  final del = deletes.toList()..sort(comparePaths);
  downloads.sort((a, b) => comparePaths(a.location, b.location));
  moves.sort((a, b) => comparePaths(a.to, b.to));
  return InstallPlan(
    pack: to,
    downloads: downloads,
    moves: moves,
    deletes: del,
    unavailable: unavailable,
  );
}
