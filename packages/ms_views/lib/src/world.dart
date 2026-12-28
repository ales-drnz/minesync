// What a server runs, and where its world is.
import 'package:flutter/widgets.dart';
import 'package:ms_l10n/ui.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import 'scope.dart';

/// Minecraft, loader and mods of [space], to join with commas. The version of
/// the loader only with [loaderVersion], on the page of the server.
///
/// [world] is what is known better than the hub does: the copy on this PC.
List<String> worldFacts(
  UiStrings s,
  SpaceSummary space, {
  bool loaderVersion = false,
  WorldChip? world,
}) {
  final w = world ?? space.world;
  return s.world.facts(
    profile: space.profile,
    minecraft: w?.mcVersion,
    loader: w?.loader?.name,
    // Vanilla has the version of Minecraft, said already
    loaderVersion: loaderVersion && w?.loader != Loader.vanilla ? w?.loaderVersion : null,
    mods: w?.mods ?? 0,
  );
}

/// Where the world is while the holder of [space] gives no signal: what is safe
/// on the hub, what may be only on the other PC, what to expect. Nothing in
/// another state or without a version.
class WorldWhere extends StatelessWidget {
  const WorldWhere({super.key, required this.space, required this.canForce});

  final SpaceSummary space;

  /// The reader can take the server (the app), not only release it (the hub).
  final bool canForce;

  @override
  Widget build(BuildContext context) {
    final v = context.views;
    final s = v.strings.lock;
    final l = space.lock;
    final head = space.head;
    if (l == null || !l.stale || head == null) return const SizedBox.shrink();
    final at = v.clock(head.ts).at;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MsSectionHead(s.worldWhere),
        MsList(
          semanticLabel: s.worldWhere,
          children: [
            MsSettingRow(
              icon: MsIcons.check,
              tone: MsTextTone.primary,
              title: s.safeOnHub,
              description: s.safeUpTo(head.author, at),
            ),
            MsSettingRow(
              icon: MsIcons.warn,
              tone: MsTextTone.primary,
              title: s.maybeOnly(l.name),
              description: s.maybeAfter(at),
            ),
          ],
        ),
        SizedBox(height: PixelScope.of(context).d(12)),
        MsText(s.waitAdvice(l.name, force: canForce), tone: MsTextTone.secondary),
      ],
    );
  }
}
