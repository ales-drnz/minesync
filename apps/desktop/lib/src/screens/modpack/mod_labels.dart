// Names, versions, sides and changes of the mods, in words.

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';

/// Name of a mod to show.
String modName(PackMod m) => m.name ?? m.file;

/// Version of a mod to show.
String modVersion(PackMod m) => m.versionNumber ?? m.file;

/// Signal of a mod's side in the rows. «Server and players» is the normal
/// case and has no signal; only the exceptions have a neutral icon with the
/// meaning in the tooltip. Always 24 px wide, so the controls on the right
/// stay in a column.
Widget sideMarker(BuildContext context, PackSide side) {
  final s = context.s.modpack;
  final g = PixelScope.of(context);
  return SizedBox(
    width: g.d(24),
    child: switch (side) {
      PackSide.both => null,
      PackSide.server => _tip(MsIcons.server, s.sideServerTip),
      PackSide.client => _tip(MsIcons.user, s.sideClientTip),
    },
  );
}

Widget _tip(MsIconData icon, String text) => MsTooltip(
  message: text,
  child: MsIcon(icon, semanticLabel: text),
);

/// Segments of the «Where it is needed» selector, with the side icons, in the
/// order server · server and players · players.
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

/// Rows of the changes summary (also in the bottom bar).
List<String> changeLines(BuildContext context, PackDiff d, {bool packIsNew = false}) {
  final s = context.s.modpack;
  // the pack's internal file is not shown: in its place the first mod
  // configuration, which counts as a change (as in
  // ModpackState.changeCount)
  return [
    if (packIsNew) s.lineFirstSetup,
    if (d.mcVersion != null || d.loader != null)
      s.lineTarget(loaderLabel(context, d.loader?.$2.$1 ?? Loader.vanilla), d.mcVersion?.$2 ?? ''),
    for (final m in d.added) s.lineAdded(modName(m), modVersion(m)),
    for (final (a, b) in d.updated) s.lineUpdated(modName(b), modVersion(a), modVersion(b)),
    for (final (_, b) in d.toggled)
      b.disabled ? s.lineDisabled(modName(b)) : s.lineEnabled(modName(b)),
    for (final m in d.removed) s.lineRemoved(modName(m)),
    for (final (_, b) in d.changed) s.lineChanged(modName(b)),
    if (d.sharedChanged) s.lineShared,
  ];
}
