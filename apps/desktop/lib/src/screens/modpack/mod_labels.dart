// Names, versions, sides and changes of the mods, in words.

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show modTitle;

import '../../l10n/l10n.dart';

/// Name of a mod to show.
String modName(PackMod m) => modTitle(m.name ?? m.file);

/// Version of a mod to show.
String modVersion(PackMod m) => m.versionNumber ?? m.file;

/// Segments of the «Where it is needed» selector, with the side icons, in the
/// order server, server and players, players.
List<MsSegment<PackSide>> sideSegments(ModpackStrings s) => [
  MsSegment(value: PackSide.server, label: s.sideServer, icon: MsIcons.server),
  MsSegment(value: PackSide.both, label: s.sideBoth, icon: MsIcons.sideBoth),
  MsSegment(value: PackSide.client, label: s.sideClient, icon: MsIcons.user),
];

/// Name of a loader.
String loaderLabel(BuildContext context, Loader l) => context.s.world.loader(l.name);

/// Reason for a block in words.
String blockerText(ModpackStrings s, Blocker b, String Function(String id) name) => s.blockReason(
  b.reason.name,
  other: b.otherProjectId == null ? null : name(b.otherProjectId!),
  versions: b.gameVersions,
);

/// The changes in words, one each: as many as `ModpackController.changeCount`.
List<String> changeLines(BuildContext context, PackDiff d, {bool packIsNew = false}) {
  final s = context.s.modpack;
  final world = context.s.world;
  return [
    if (packIsNew) s.lineFirstSetup,
    if (d.mcVersion != null || d.loader != null)
      [
        if (d.mcVersion case (_, final mc)?) world.minecraft(mc),
        if (d.loader case (_, (final loader, final version))?) world.loader(loader.name, version),
      ].join(', '),
    for (final m in d.added) s.lineAdded(modName(m), modVersion(m)),
    for (final (a, b) in d.updated) s.lineUpdated(modName(b), modVersion(a), modVersion(b)),
    for (final (_, b) in d.toggled)
      b.disabled ? s.lineDisabled(modName(b)) : s.lineEnabled(modName(b)),
    for (final m in d.removed) s.lineRemoved(modName(m)),
    for (final (_, b) in d.changed) s.lineChanged(modName(b)),
    if (d.sharedChanged) s.lineShared,
  ];
}
