// Modpack resolver: add a mod with its required dependencies, update (one
// or all) with the reason when it cannot be done, remove with who depends
// on it, change Minecraft version or loader with a mod-by-mod report. Pure
// and deterministic: it works on an already loaded [ModCatalog] (filled by
// [CatalogLoader] with the Modrinth client), never on the network.
import 'package:ms_protocol/ms_protocol.dart' show Loader;

import 'modrinth.dart';
import 'modrinth_models.dart';
import 'pack.dart';

/// Where a mod must work: Minecraft version and loader.
final class PackTarget {
  const PackTarget(this.mcVersion, this.loader);

  factory PackTarget.of(Pack p) => PackTarget(p.mcVersion, p.loader);

  final String mcVersion;
  final Loader loader;

  /// Version [v] runs here: it lists [mcVersion] and a compatible loader
  /// (Quilt also accepts Fabric; vanilla only `minecraft`, i.e. resource
  /// packs and datapacks).
  bool fits(MrVersion v) =>
      v.gameVersions.contains(mcVersion) && v.loaders.any(compatibleLoaders(loader).contains);

  @override
  bool operator ==(Object other) =>
      other is PackTarget && other.mcVersion == mcVersion && other.loader == loader;

  @override
  int get hashCode => Object.hash(mcVersion, loader);

  @override
  String toString() => '${loader.name} $mcVersion';
}

/// Modrinth data already loaded.
abstract interface class ModCatalog {
  MrProject? project(String id);

  /// Known versions of a project (even already filtered); null if not loaded.
  List<MrVersion>? versionsOf(String projectId);
  MrVersion? version(String versionId);
}

/// In-memory catalog.
final class MemoryCatalog implements ModCatalog {
  MemoryCatalog({
    Iterable<MrProject> projects = const [],
    Iterable<MrVersion> versions = const [],
  }) {
    projects.forEach(addProject);
    for (final v in versions) {
      addVersion(v);
    }
  }

  final _projects = <String, MrProject>{};
  final _versions = <String, MrVersion>{};
  final _byProject = <String, Map<String, MrVersion>>{};

  void addProject(MrProject p) => _projects[p.id] = p;

  /// Adds a version; with [listed] (default) it counts among the project's
  /// versions, otherwise it is known only by id (an exact dependency).
  void addVersion(MrVersion v, {bool listed = true}) {
    _versions[v.id] = v;
    if (listed) (_byProject[v.projectId] ??= {})[v.id] = v;
  }

  /// Marks the versions of [projectId] as loaded (even if none).
  void markLoaded(String projectId) => _byProject[projectId] ??= {};

  bool hasVersionsOf(String projectId) => _byProject.containsKey(projectId);

  @override
  MrProject? project(String id) => _projects[id];

  @override
  List<MrVersion>? versionsOf(String projectId) => _byProject[projectId]?.values.toList();

  @override
  MrVersion? version(String versionId) => _versions[versionId];
}

/// Version ordering: most recent first (publication date), then
/// `featured`, then id (to be deterministic).
int newestFirst(MrVersion a, MrVersion b) {
  final d = b.datePublished.compareTo(a.datePublished);
  if (d != 0) return d;
  if (a.featured != b.featured) return a.featured ? -1 : 1;
  return a.id.compareTo(b.id);
}

/// The best version for [target]: the most recent release; if there are none
/// and [maxType] allows it, the most recent beta, then alpha. Null if none
/// fits.
MrVersion? bestVersion(
  Iterable<MrVersion> versions,
  PackTarget target, {
  MrVersionType maxType = MrVersionType.release,
}) {
  final fit = versions.where(target.fits).toList()..sort(newestFirst);
  for (final t in MrVersionType.values) {
    if (t.index > maxType.index) break;
    final v = fit.where((v) => v.versionType == t).firstOrNull;
    if (v != null) return v;
  }
  return null;
}

/// Why an operation cannot be done.
enum BlockReason {
  /// The project has no versions for the Minecraft version and the loader.
  noCompatibleVersion,

  /// There are only betas or alphas (MineSync does not pick them on its own).
  onlyPrerelease,

  /// A required dependency does not exist for the version and the loader.
  dependencyUnavailable,

  /// The dependency asks for an exact version that does not run here
  /// ([Blocker.gameVersions] says where it runs).
  dependencyIncompatible,

  /// A required dependency stays blocked.
  dependencyBlocked,

  /// Incompatible with an installed mod (or vice versa).
  conflict,

  /// Already in the pack.
  alreadyInstalled,

  /// The Modrinth data was not loaded (network): retry.
  notLoaded,
}

/// An impediment, with the data to explain it.
final class Blocker {
  const Blocker(
    this.reason, {
    required this.projectId,
    this.otherProjectId,
    this.versionId,
    this.versionNumber,
    this.gameVersions = const [],
  });

  final BlockReason reason;

  /// The project that cannot be installed or updated.
  final String projectId;

  /// The dependency or the mod in conflict, if relevant.
  final String? otherProjectId;

  /// The requested (exact dependency) or chosen version.
  final String? versionId;
  final String? versionNumber;

  /// Where the requested version runs ([BlockReason.dependencyIncompatible]).
  final List<String> gameVersions;

  @override
  String toString() =>
      'Blocker(${reason.name}, $projectId${otherProjectId == null ? '' : ' ← $otherProjectId'})';
}

/// Instance folder for a Modrinth project type.
String folderFor(String projectType) => switch (projectType) {
  'resourcepack' => 'resourcepacks',
  'shader' => 'shaderpacks',
  _ => 'mods',
};

/// The pack entry for version [v] of project [p] (side from
/// `client_side`/`server_side`, if the project is known).
PackMod modFromVersion(
  MrVersion v, {
  MrProject? project,
  ModCatalog? catalog,
  bool auto = false,
  PackMod? previous,
}) {
  final f = v.primaryFile;
  if (f == null) throw FormatException('version ${v.id} has no file');
  final (side, optional) = project?.side ?? (PackSide.both, false);
  return PackMod(
    path: '${folderFor(project?.projectType ?? 'mod')}/${f.filename}',
    name: project?.title ?? previous?.name,
    sha1: f.sha1,
    sha512: f.sha512,
    size: f.size,
    // a side chosen by the admin stays
    side: previous?.side ?? side,
    optional: previous?.optional ?? optional,
    source: PackSource.modrinth,
    pinned: previous?.pinned ?? false,
    disabled: previous?.disabled ?? false,
    auto: previous?.auto ?? auto,
    downloads: [f.url],
    projectId: v.projectId,
    versionId: v.id,
    versionNumber: v.versionNumber,
    requires: requiredProjects(v, catalog),
  );
}

/// Projects required by [v] (dependencies by version only are resolved
/// with the catalog).
List<String> requiredProjects(MrVersion v, ModCatalog? catalog) => {
  for (final d in v.ofType(MrDependencyType.required))
    if (d.projectId ?? catalog?.version(d.versionId ?? '')?.projectId case final p?)
      if (p != v.projectId) p,
}.toList()..sort();

String? _depProject(MrDependency d, ModCatalog cat) =>
    d.projectId ?? (d.versionId == null ? null : cat.version(d.versionId!)?.projectId);

// ---------------------------------------------------------------- add

/// Plan to add a mod.
final class AddPlan {
  const AddPlan({
    required this.projectId,
    this.mod,
    this.dependencies = const [],
    this.satisfied = const [],
    this.blockers = const [],
    this.suggested = const [],
  });

  final String projectId;

  /// The chosen mod (null if there is no suitable version).
  final PackMod? mod;

  /// Required dependencies to add together (`auto`).
  final List<PackMod> dependencies;

  /// Required dependencies already in the pack.
  final List<PackMod> satisfied;
  final List<Blocker> blockers;

  /// Optional dependencies not installed (project ids).
  final List<String> suggested;

  bool get ok => mod != null && blockers.isEmpty;

  /// The pack with the mod and the dependencies. [StateError] if the plan is
  /// blocked.
  Pack apply(Pack p) {
    if (!ok) throw StateError('blocked plan: $blockers');
    return p.withMods([mod!, ...dependencies]);
  }
}

/// Adds [projectId] (at version [versionId], or the best one for the pack)
/// with the required dependencies, recursively. A dependency already in the
/// pack is fine even if the exact version requested is another one: it is
/// the launchers' rule (Modrinth's exact versions are often too strict); the
/// rest must run on the pack's version and loader.
AddPlan planAdd(
  Pack pack,
  ModCatalog cat,
  String projectId, {
  String? versionId,
  MrVersionType maxType = MrVersionType.release,
}) {
  final target = PackTarget.of(pack);
  if (pack.byProject(projectId) != null) {
    return AddPlan(
      projectId: projectId,
      blockers: [Blocker(BlockReason.alreadyInstalled, projectId: projectId)],
    );
  }
  final MrVersion? root;
  final blockers = <Blocker>[];
  if (versionId != null) {
    root = cat.version(versionId);
    if (root == null) {
      return AddPlan(
        projectId: projectId,
        blockers: [Blocker(BlockReason.notLoaded, projectId: projectId, versionId: versionId)],
      );
    }
    if (!target.fits(root)) {
      return AddPlan(
        projectId: projectId,
        blockers: [
          Blocker(
            BlockReason.noCompatibleVersion,
            projectId: projectId,
            versionId: root.id,
            versionNumber: root.versionNumber,
            gameVersions: root.gameVersions,
          ),
        ],
      );
    }
  } else {
    final all = cat.versionsOf(projectId);
    if (all == null) {
      return AddPlan(
        projectId: projectId,
        blockers: [Blocker(BlockReason.notLoaded, projectId: projectId)],
      );
    }
    root = bestVersion(all, target, maxType: maxType);
    if (root == null) {
      final pre = bestVersion(all, target, maxType: MrVersionType.alpha);
      return AddPlan(
        projectId: projectId,
        blockers: [
          Blocker(
            pre == null ? BlockReason.noCompatibleVersion : BlockReason.onlyPrerelease,
            projectId: projectId,
            versionId: pre?.id,
            versionNumber: pre?.versionNumber,
          ),
        ],
      );
    }
  }
  final mod = modFromVersion(root, project: cat.project(projectId), catalog: cat);
  final deps = <String, PackMod>{};
  final satisfied = <String, PackMod>{};
  final chosen = <String, MrVersion>{projectId: root};
  final queue = [root];
  while (queue.isNotEmpty) {
    final v = queue.removeAt(0);
    for (final d in v.ofType(MrDependencyType.required)) {
      final dp = _depProject(d, cat);
      if (dp == null) {
        if (d.versionId != null) {
          blockers.add(
            Blocker(BlockReason.notLoaded, projectId: v.projectId, versionId: d.versionId),
          );
        }
        continue; // external dependency without a project: not resolvable
      }
      if (dp == v.projectId || chosen.containsKey(dp)) continue;
      final installed = pack.byProject(dp);
      if (installed != null) {
        satisfied[dp] = installed;
        continue;
      }
      final r = _pickDependency(d, dp, v.projectId, cat, target, maxType);
      if (r.$2 != null) {
        blockers.add(r.$2!);
        continue;
      }
      final dv = r.$1!;
      chosen[dp] = dv;
      deps[dp] = modFromVersion(dv, project: cat.project(dp), catalog: cat, auto: true);
      queue.add(dv);
    }
  }
  blockers.addAll(_conflicts(pack, cat, chosen.values));
  final suggested = {
    for (final d in root.ofType(MrDependencyType.optional))
      if (_depProject(d, cat) case final p?
          when pack.byProject(p) == null && !chosen.containsKey(p))
        p,
  }.toList()..sort();
  final depList = deps.values.toList()..sort((a, b) => a.path.compareTo(b.path));
  final satList = satisfied.values.toList()..sort((a, b) => a.path.compareTo(b.path));
  return AddPlan(
    projectId: projectId,
    mod: mod,
    dependencies: depList,
    satisfied: satList,
    blockers: blockers,
    suggested: suggested,
  );
}

/// The version of a dependency: the exact one if given (and it must run
/// here), otherwise the best for the target.
(MrVersion?, Blocker?) _pickDependency(
  MrDependency d,
  String depProject,
  String forProject,
  ModCatalog cat,
  PackTarget target,
  MrVersionType maxType,
) {
  if (d.versionId != null) {
    final exact = cat.version(d.versionId!);
    if (exact == null) {
      return (
        null,
        Blocker(
          BlockReason.notLoaded,
          projectId: forProject,
          otherProjectId: depProject,
          versionId: d.versionId,
        ),
      );
    }
    if (target.fits(exact)) return (exact, null);
    return (
      null,
      Blocker(
        BlockReason.dependencyIncompatible,
        projectId: forProject,
        otherProjectId: depProject,
        versionId: exact.id,
        versionNumber: exact.versionNumber,
        gameVersions: exact.gameVersions,
      ),
    );
  }
  final all = cat.versionsOf(depProject);
  if (all == null) {
    return (
      null,
      Blocker(BlockReason.notLoaded, projectId: forProject, otherProjectId: depProject),
    );
  }
  final best = bestVersion(all, target, maxType: maxType);
  if (best != null) return (best, null);
  return (
    null,
    Blocker(BlockReason.dependencyUnavailable, projectId: forProject, otherProjectId: depProject),
  );
}

/// Conflicts between the [incoming] versions and the pack's mods, in both
/// directions (installed versions are looked at only if they are in the
/// catalog).
List<Blocker> _conflicts(Pack pack, ModCatalog cat, Iterable<MrVersion> incoming) {
  final inc = {for (final v in incoming) v.projectId: v};
  final present = {
    for (final m in pack.mods)
      if (m.projectId != null && !inc.containsKey(m.projectId)) m.projectId!: m,
  };
  final out = <Blocker>[];
  for (final v in inc.values) {
    for (final d in v.ofType(MrDependencyType.incompatible)) {
      final p = _depProject(d, cat);
      if (p != null && present.containsKey(p)) {
        out.add(Blocker(BlockReason.conflict, projectId: v.projectId, otherProjectId: p));
      }
    }
  }
  for (final m in present.values) {
    final mv = m.versionId == null ? null : cat.version(m.versionId!);
    if (mv == null) continue;
    for (final d in mv.ofType(MrDependencyType.incompatible)) {
      final p = _depProject(d, cat);
      if (p != null && inc.containsKey(p)) {
        out.add(Blocker(BlockReason.conflict, projectId: p, otherProjectId: m.projectId));
      }
    }
  }
  return out;
}

// ---------------------------------------------------------------- update

/// Update state of a mod.
enum UpdateStatus {
  upToDate,
  available,
  blocked,

  /// Locked by the admin: there is a new version but «update all» skips it.
  pinned,

  /// Not a Modrinth mod (manual or CurseForge): MineSync does not update it.
  notTracked,

  /// Versions not loaded (network).
  unknown,
}

/// The check of a mod.
final class UpdateCheck {
  const UpdateCheck({
    required this.mod,
    required this.status,
    this.latest,
    this.updated,
    this.alsoAdd = const [],
    this.alsoUpdate = const [],
    this.blockers = const [],
  });

  final PackMod mod;
  final UpdateStatus status;

  /// The proposed version (also for [UpdateStatus.blocked] and
  /// [UpdateStatus.pinned]).
  final MrVersion? latest;

  /// The new entry (with side, optional and state of the old one).
  final PackMod? updated;

  /// New dependencies to add.
  final List<PackMod> alsoAdd;

  /// Installed dependencies to bring to the requested version.
  final List<PackMod> alsoUpdate;
  final List<Blocker> blockers;
}

/// Checks the update of [mod]. If the current version is a release only
/// releases are proposed; if it is a beta, betas too (never alpha from a
/// beta, unless the current one is alpha).
UpdateCheck checkUpdate(Pack pack, ModCatalog cat, PackMod mod) {
  final pid = mod.projectId;
  if (mod.source != PackSource.modrinth || pid == null) {
    return UpdateCheck(mod: mod, status: UpdateStatus.notTracked);
  }
  final all = cat.versionsOf(pid);
  if (all == null) return UpdateCheck(mod: mod, status: UpdateStatus.unknown);
  final target = PackTarget.of(pack);
  final current = cat.version(mod.versionId!);
  final maxType = current?.versionType ?? MrVersionType.release;
  final best = bestVersion(all, target, maxType: maxType);
  if (best == null ||
      best.id == mod.versionId ||
      best.primaryFile?.sha1 == mod.sha1 ||
      (current != null && newestFirst(best, current) >= 0)) {
    return UpdateCheck(mod: mod, status: UpdateStatus.upToDate, latest: best);
  }
  final updated = modFromVersion(best, project: cat.project(pid), catalog: cat, previous: mod);
  final blockers = <Blocker>[];
  final add = <String, PackMod>{};
  final upd = <String, PackMod>{};
  final chosen = <String, MrVersion>{pid: best};
  final queue = [best];
  while (queue.isNotEmpty) {
    final v = queue.removeAt(0);
    for (final d in v.ofType(MrDependencyType.required)) {
      final dp = _depProject(d, cat);
      if (dp == null || dp == v.projectId || chosen.containsKey(dp)) continue;
      final installed = pack.byProject(dp);
      if (installed != null) {
        // exact version different from the installed one: move there if
        // it runs here, otherwise the update is blocked
        if (d.versionId != null && d.versionId != installed.versionId) {
          final exact = cat.version(d.versionId!);
          if (exact == null) {
            blockers.add(
              Blocker(
                BlockReason.notLoaded,
                projectId: pid,
                otherProjectId: dp,
                versionId: d.versionId,
              ),
            );
          } else if (!target.fits(exact)) {
            blockers.add(
              Blocker(
                BlockReason.dependencyIncompatible,
                projectId: pid,
                otherProjectId: dp,
                versionId: exact.id,
                versionNumber: exact.versionNumber,
                gameVersions: exact.gameVersions,
              ),
            );
          } else {
            final inst = installed.versionId == null ? null : cat.version(installed.versionId!);
            // forward only: a dependency older than the installed one
            // is accepted as it is
            if (inst == null || newestFirst(exact, inst) < 0) {
              chosen[dp] = exact;
              upd[dp] = modFromVersion(
                exact,
                project: cat.project(dp),
                catalog: cat,
                previous: installed,
              );
              queue.add(exact);
            }
          }
        }
        continue;
      }
      final r = _pickDependency(d, dp, pid, cat, target, MrVersionType.release);
      if (r.$2 != null) {
        blockers.add(r.$2!);
        continue;
      }
      chosen[dp] = r.$1!;
      add[dp] = modFromVersion(r.$1!, project: cat.project(dp), catalog: cat, auto: true);
      queue.add(r.$1!);
    }
  }
  // the mod itself does not conflict with its old version
  blockers.addAll(_conflicts(pack.withoutKeys([mod.key]), cat, chosen.values));
  final status = blockers.isNotEmpty
      ? UpdateStatus.blocked
      : (mod.pinned ? UpdateStatus.pinned : UpdateStatus.available);
  return UpdateCheck(
    mod: mod,
    status: status,
    latest: best,
    updated: updated,
    alsoAdd: add.values.toList()..sort((a, b) => a.path.compareTo(b.path)),
    alsoUpdate: upd.values.toList()..sort((a, b) => a.path.compareTo(b.path)),
    blockers: blockers,
  );
}

/// Checks all the pack's mods, in path order.
List<UpdateCheck> checkUpdates(Pack pack, ModCatalog cat) => [
  for (final m in pack.mods) checkUpdate(pack, cat, m),
];

/// Applies the [checks] with state [UpdateStatus.available] (and
/// [UpdateStatus.pinned] only with [includePinned]: the admin asked for
/// that mod explicitly).
Pack applyUpdates(Pack pack, Iterable<UpdateCheck> checks, {bool includePinned = false}) {
  final put = <PackMod>[];
  final drop = <String>[];
  for (final c in checks) {
    final ok =
        c.status == UpdateStatus.available || (includePinned && c.status == UpdateStatus.pinned);
    if (!ok || c.updated == null) continue;
    drop.add(c.mod.key);
    put
      ..add(c.updated!)
      ..addAll(c.alsoAdd)
      ..addAll(c.alsoUpdate);
  }
  // another mod may meanwhile have already added the same dependency
  return pack.withoutKeys(drop).withMods(put);
}

// ---------------------------------------------------------------- remove

/// Plan to remove a mod.
final class RemovePlan {
  const RemovePlan({required this.target, this.dependents = const [], this.orphans = const []});

  final PackMod target;

  /// Mods that require it (even indirectly): they must be removed with it.
  final List<PackMod> dependents;

  /// Dependencies added by MineSync (`auto`) that nobody asks for anymore.
  final List<PackMod> orphans;

  List<PackMod> get all => [target, ...dependents, ...orphans];

  /// The pack without the mod and who depends on it; [withOrphans] also
  /// removes the dependencies left orphaned.
  Pack apply(Pack p, {bool withOrphans = true}) => p.withoutKeys([
    target.key,
    ...dependents.map((m) => m.key),
    if (withOrphans) ...orphans.map((m) => m.key),
  ]);
}

/// Removes the mod with key [key] ([PackMod.key]). [ArgumentError] if absent.
RemovePlan planRemove(Pack pack, String key) {
  final target = pack.byKey(key);
  if (target == null) throw ArgumentError.value(key, 'key', 'mod not in the pack');
  final gone = <String>{target.key};
  final goneProjects = <String>{?target.projectId};
  var changed = true;
  while (changed) {
    changed = false;
    for (final m in pack.mods) {
      if (gone.contains(m.key)) continue;
      if (m.requires.any(goneProjects.contains)) {
        gone.add(m.key);
        if (m.projectId != null) goneProjects.add(m.projectId!);
        changed = true;
      }
    }
  }
  final dependents = [
    for (final m in pack.mods)
      if (gone.contains(m.key) && m.key != target.key) m,
  ];
  // orphans: auto and no remaining mod asks for them
  final orphans = <PackMod>[];
  changed = true;
  final removed = {...gone};
  while (changed) {
    changed = false;
    final needed = {
      for (final m in pack.mods)
        if (!removed.contains(m.key)) ...m.requires,
    };
    for (final m in pack.mods) {
      if (removed.contains(m.key) || !m.auto || m.projectId == null) continue;
      if (!needed.contains(m.projectId)) {
        orphans.add(m);
        removed.add(m.key);
        changed = true;
      }
    }
  }
  orphans.sort((a, b) => a.path.compareTo(b.path));
  return RemovePlan(target: target, dependents: dependents, orphans: orphans);
}

// ------------------------------------------------------------ change version

/// State of a mod in a version or loader change.
enum CompatStatus {
  /// There is a version for the new target ([ModCompat.next]).
  ready,

  /// There is none: it must be removed (or the change given up).
  blocked,

  /// Added by hand or from CurseForge: MineSync does not know if it works,
  /// so it keeps it.
  manual,
}

/// The report of a mod.
final class ModCompat {
  const ModCompat({required this.mod, required this.status, this.next, this.blockers = const []});

  final PackMod mod;
  final CompatStatus status;

  /// The entry for the new target (even if equal to the old one).
  final PackMod? next;
  final List<Blocker> blockers;

  /// Stays at the same version (it already runs on the new target).
  bool get unchanged => next != null && next!.versionId == mod.versionId;
}

/// The full report before changing Minecraft version or loader.
final class CompatReport {
  const CompatReport({
    required this.from,
    required this.target,
    required this.loaderVersion,
    required this.entries,
    this.alsoAdd = const [],
  });

  final Pack from;
  final PackTarget target;
  final String? loaderVersion;

  /// One entry per pack mod, in path order.
  final List<ModCompat> entries;

  /// New dependencies that the chosen versions ask for.
  final List<PackMod> alsoAdd;

  Iterable<ModCompat> get ready => entries.where((e) => e.status == CompatStatus.ready);
  Iterable<ModCompat> get blocked => entries.where((e) => e.status == CompatStatus.blocked);
  Iterable<ModCompat> get manual => entries.where((e) => e.status == CompatStatus.manual);

  /// The pack on the new target: those ready for the new version plus the
  /// new dependencies; the blocked ones removed; the manual ones kept (with
  /// [keepManual]) or removed.
  Pack apply({bool keepManual = true}) => Pack(
    name: from.name,
    mcVersion: target.mcVersion,
    loader: target.loader,
    loaderVersion: target.loader == Loader.vanilla ? null : loaderVersion,
    shared: from.shared,
    updatedAt: from.updatedAt,
    mods: [
      for (final e in entries)
        if (e.status == CompatStatus.ready)
          e.next!
        else if (e.status == CompatStatus.manual && keepManual)
          e.mod,
      ...alsoAdd,
    ],
  );
}

/// Checks each mod of [pack] for [mcVersion] and [loader] before changing
/// them. Releases only, unless the current version is already a beta/alpha
/// ([BlockReason.onlyPrerelease] otherwise). If a ready mod asks for a
/// dependency that stays blocked, it is blocked too.
CompatReport planRetarget(
  Pack pack,
  ModCatalog cat, {
  required String mcVersion,
  required Loader loader,
  String? loaderVersion,
}) {
  final target = PackTarget(mcVersion, loader);
  final chosen = <String, MrVersion>{};
  final blockers = <String, List<Blocker>>{};
  for (final m in pack.mods) {
    final pid = m.projectId;
    if (m.source != PackSource.modrinth || pid == null) continue;
    final all = cat.versionsOf(pid);
    if (all == null) {
      blockers[m.key] = [Blocker(BlockReason.notLoaded, projectId: pid)];
      continue;
    }
    final current = cat.version(m.versionId!);
    final maxType = current?.versionType ?? MrVersionType.release;
    // the current version is still fine: keep it
    final keep = current != null && target.fits(current) ? current : null;
    final best = keep ?? bestVersion(all, target, maxType: maxType);
    if (best == null) {
      final pre = bestVersion(all, target, maxType: MrVersionType.alpha);
      blockers[m.key] = [
        Blocker(
          pre == null ? BlockReason.noCompatibleVersion : BlockReason.onlyPrerelease,
          projectId: pid,
          versionId: pre?.id,
          versionNumber: pre?.versionNumber,
        ),
      ];
      continue;
    }
    chosen[pid] = best;
  }
  // dependencies: in the pack (they follow their fate) or new
  final add = <String, PackMod>{};
  var changed = true;
  while (changed) {
    changed = false;
    for (final m in pack.mods) {
      final pid = m.projectId;
      final v = pid == null ? null : chosen[pid];
      if (v == null) continue;
      for (final d in v.ofType(MrDependencyType.required)) {
        final dp = _depProject(d, cat);
        if (dp == null || dp == pid) continue;
        final dep = pack.byProject(dp);
        if (dep != null) {
          if (blockers.containsKey(dep.key)) {
            blockers[m.key] = [
              Blocker(BlockReason.dependencyBlocked, projectId: pid!, otherProjectId: dp),
            ];
            chosen.remove(pid);
            changed = true;
            break;
          }
          continue;
        }
        if (add.containsKey(dp)) continue;
        final r = _pickDependency(d, dp, pid!, cat, target, MrVersionType.release);
        if (r.$2 != null) {
          blockers[m.key] = [r.$2!];
          chosen.remove(pid);
          changed = true;
          break;
        }
        add[dp] = modFromVersion(r.$1!, project: cat.project(dp), catalog: cat, auto: true);
      }
    }
  }
  // new dependencies of those later blocked: removed
  final stillNeeded = {for (final v in chosen.values) ...requiredProjects(v, cat)};
  add.removeWhere((k, _) => !stillNeeded.contains(k));
  final entries = <ModCompat>[
    for (final m in pack.mods)
      if (m.source != PackSource.modrinth || m.projectId == null)
        ModCompat(mod: m, status: CompatStatus.manual)
      else if (chosen[m.projectId] case final v?)
        ModCompat(
          mod: m,
          status: CompatStatus.ready,
          next: v.id == m.versionId
              ? m
              : modFromVersion(v, project: cat.project(m.projectId!), catalog: cat, previous: m),
        )
      else
        ModCompat(mod: m, status: CompatStatus.blocked, blockers: blockers[m.key] ?? const []),
  ];
  return CompatReport(
    from: pack,
    target: target,
    loaderVersion: loaderVersion,
    entries: entries,
    alsoAdd: add.values.toList()..sort((a, b) => a.path.compareTo(b.path)),
  );
}
