// Pieces shared by the server screens: page frame, tabs, lock, text with
// bold parts, copy to clipboard, error texts.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../app.dart';
import '../l10n/l10n.dart';
import '../state/app_state.dart';

/// Content of a screen: scrolls vertically, 24 page margin on all sides,
/// the full width of the window.
class ScreenBody extends StatelessWidget {
  const ScreenBody({super.key, required this.children, this.gap = 16});

  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return SingleChildScrollView(
      padding: EdgeInsets.all(g.d(24)),
      // the full width of the window: no empty space on the right
      child: MsStack(gap: gap, children: children),
    );
  }
}

/// Side-by-side columns that wrap below [minWidth] (like the canvas flex
/// grids): each child has a weight.
///
/// Side by side they have equal height ([MsEqualRow]): a panel fills the
/// column with its footer at the bottom, a column of several panels uses
/// `MsStack(fillLast: true)` so the last one reaches the bottom of its
/// neighbour. With [equal] false each column is only as tall as its content
/// (e.g. a detail next to a long list).
class Columns extends StatelessWidget {
  const Columns({
    super.key,
    required this.children,
    this.minWidth = 380,
    this.gap = 16,
    this.equal = true,
  });

  final List<(int, Widget)> children;

  /// Columns of equal height when they are side by side.
  final bool equal;

  /// Minimum width of the narrowest column, in design px.
  final double minWidth;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return LayoutBuilder(
      builder: (context, c) {
        // side by side only if even the narrowest column (smaller flex) is at
        // least [minWidth] wide: with 5:3 the 3 column does not wrap below
        final flexes = [for (final e in children) e.$1];
        final total = flexes.fold(0, (a, b) => a + b);
        final least = flexes.reduce((a, b) => a < b ? a : b);
        final need = g.d(minWidth) * total / least + (children.length - 1) * g.d(gap);
        if (c.maxWidth < need) {
          return MsStack(gap: gap, children: [for (final e in children) e.$2]);
        }
        if (equal) {
          return MsEqualRow(
            gap: gap,
            flex: [for (final e in children) e.$1],
            children: [for (final e in children) e.$2],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: g.d(gap),
          children: [for (final e in children) Expanded(flex: e.$1, child: e.$2)],
        );
      },
    );
  }
}

/// Grid of items at least [minWidth] wide (canvas auto-fill).
class AutoGrid extends StatelessWidget {
  const AutoGrid({
    super.key,
    required this.children,
    this.minWidth = 300,
    this.gap = 16,
    this.minColumns = 1,
  });

  final List<Widget> children;
  final double minWidth;
  final double gap;

  /// With few children no more columns than needed are used, but at least
  /// [minColumns]: a single card takes half a row instead of a third.
  final int minColumns;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return LayoutBuilder(
      builder: (context, c) {
        final gap = g.d(this.gap);
        final fit = ((c.maxWidth + gap) / (g.d(minWidth) + gap)).floor().clamp(1, 99);
        final want = children.length < minColumns ? minColumns : children.length;
        final cols = minColumns > 1 ? fit.clamp(1, want) : fit;
        // rows of items of equal height (like the side-by-side columns): two
        // neighbouring cards end up on the same row even with different texts
        return MsStack(
          gap: this.gap,
          children: [
            for (var i = 0; i < children.length; i += cols)
              MsEqualRow(
                gap: this.gap,
                children: [
                  for (var j = i; j < i + cols; j++)
                    j < children.length ? children[j] : const SizedBox.shrink(),
                ],
              ),
          ],
        );
      },
    );
  }
}

/// Text with bold parts.
class RichLine extends StatelessWidget {
  const RichLine(this.parts, {super.key, this.kind = MsTextKind.body, this.tone});

  final Rich parts;
  final MsTextKind kind;
  final MsTextTone? tone;

  @override
  Widget build(BuildContext context) => MsText.rich(
    [for (final p in parts) MsSpan(p.$1, strong: p.$2)],
    kind: kind,
    tone: tone ?? MsTextTone.primary,
  );
}

/// How a server's lock looks to whoever is looking.
///
/// [saving] is a lock held only to upload from the app, whoever holds it:
/// nobody is playing.
enum LockView { free, play, saving, stale, mine }

/// [l] is held only to upload from the app.
bool isSaving(LockHolder l) => l.info.action == 'push';

LockView lockViewOf(SpaceSummary sp, Me? me) {
  final l = sp.lock;
  if (l == null) return LockView.free;
  if (l.stale) return LockView.stale;
  if (isSaving(l)) return LockView.saving;
  if (me != null && l.memberId == me.id) return LockView.mine;
  return LockView.play;
}

/// Secondary row of [MsListRow] with several short data (author, time,
/// size...): [MsListRow] recognises it and shows each datum as a flat label
/// ([MsMeta]), without separators on screen. Empty data are skipped.
String listMeta(Iterable<String?> items) => [
  for (final i in items)
    if (i != null && i.isNotEmpty) i,
].join(' · ');

/// The lock of [sp] as an [MsLock].
Widget lockBadge(BuildContext context, SpaceSummary sp, {bool big = false}) {
  final app = AppStateScope.of(context);
  final s = context.s.lock;
  final l = sp.lock;
  return switch (lockViewOf(sp, app.me)) {
    LockView.free => MsLock(label: s.free, big: big),
    LockView.play => MsLock(label: s.playing, state: MsLockState.play, meta: l!.name, big: big),
    LockView.mine => MsLock(label: s.playing, state: MsLockState.play, meta: s.you, big: big),
    // occupied, but not in play
    LockView.saving => MsLock(
      label: s.saving,
      state: MsLockState.play,
      meta: l!.memberId == app.me?.id ? s.you : l.name,
      big: big,
    ),
    LockView.stale => MsLock(
      label: s.stale,
      state: MsLockState.stale,
      meta: l!.memberId == app.me?.id ? s.you : l.name,
      big: big,
    ),
  };
}

/// Texture of a server's tile, chosen stably from the id.
MsTextureKind textureFor(String id) {
  const kinds = [
    MsTextureKind.grass,
    MsTextureKind.stone,
    MsTextureKind.amethyst,
    MsTextureKind.wood,
    MsTextureKind.copper,
    MsTextureKind.dirt,
    MsTextureKind.slate,
  ];
  var h = 0;
  for (final c in id.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return kinds[h % kinds.length];
}

/// Square tile of the server: its `server-icon.png` from the hub
/// ([iconUrl]) drawn with crisp pixels, or a texture chosen from the id if
/// there is none.
class ServerTile extends StatelessWidget {
  const ServerTile({super.key, required this.id, this.iconUrl, this.size = 56});

  final String id;
  final Uri? iconUrl;

  /// Outer side in design px.
  final double size;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final inner = g.d(size - 8);
    final texture = MsTexture(textureFor(id), width: inner, height: inner);
    final url = iconUrl;
    return MsSlot.square(
      side: size,
      child: url == null
          ? texture
          : Image.network(
              url.toString(),
              width: inner,
              height: inner,
              fit: BoxFit.cover,
              // the icon is 64x64 pixel art: no smoothing
              filterQuality: FilterQuality.none,
              isAntiAlias: false,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => texture,
            ),
    );
  }
}

/// URL of the icon of server [id] on the hub, tied to version [n] so the
/// image cache changes when the icon changes.
Uri? serverIconUrl(AppState app, String id, int? n) =>
    app.client?.base.resolve('api/v1/spaces/${Uri.encodeComponent(id)}/icon?v=${n ?? 0}');

/// Addresses friends use to join [sp]: [fixed] is the hub's DNS name
/// (`zerotier.<id>.<zone>`, always the same whoever hosts; the port comes
/// from the SRV record), [direct] the host's IP as seen by the hub, with the
/// port. Null when unknown (DNS off, nobody hosting).
typedef JoinAddresses = ({String? fixed, String? direct});

JoinAddresses joinAddresses(SpaceSummary sp, {List<String> local = const [], int? port}) {
  final l = sp.lock;
  final fixed = sp.dnsName == null || sp.dnsName!.isEmpty ? null : sp.dnsName;
  final p = port ?? l?.info.port ?? defaultMcPort;
  // the IP registered by the hub; failing that (old hub, lock just taken)
  // the one declared by the client or the first of this PC
  final ip = [
    l?.ip,
    l?.info.address,
    ...local,
  ].firstWhere((a) => a != null && a.isNotEmpty, orElse: () => null);
  return (fixed: fixed, direct: ip == null ? null : '$ip:$p');
}

/// The main address to join [sp]: the fixed one if there is one,
/// otherwise the direct IP.
String? joinAddress(SpaceSummary sp) {
  final a = joinAddresses(sp);
  return a.fixed ?? a.direct;
}

/// Colour of an activity event's badge: neutral for normal life (saves,
/// games), yellow to look at, red when something is wrong. This way the
/// colour is noticed only when needed.
MsBadgeKind eventBadgeKind(HubEvent e) => switch (e.type) {
  // one's own hung session resumed: no red
  EventType.force when e.isResume => MsBadgeKind.neutral,
  EventType.force || EventType.gcError => MsBadgeKind.force,
  EventType.stale || EventType.telegramError => MsBadgeKind.disk,
  EventType.port => e.data['state'] == 'reachable' ? MsBadgeKind.neutral : MsBadgeKind.force,
  EventType.disk => e.data['level'] == 'full' ? MsBadgeKind.force : MsBadgeKind.disk,
  EventType.ztnet => e.data['state'] == 'ok' ? MsBadgeKind.neutral : MsBadgeKind.disk,
  EventType.restore || EventType.restoreFile => MsBadgeKind.restore,
  _ => MsBadgeKind.neutral,
};

/// Minecraft port if server.properties says nothing else.
const defaultMcPort = 25565;

/// Copies [text] to the clipboard and says so with a notification.
Future<void> copyText(BuildContext context, String text, String done) async {
  final toasts = ToastScope.of(context);
  await Clipboard.setData(ClipboardData(text: text));
  toasts.show(MsToastData(title: done, tone: MsToastTone.ok));
}

/// Shows a pop-up notification.
void toast(BuildContext context, String title, {String? text, MsToastTone tone = MsToastTone.ok}) =>
    ToastScope.of(context).show(MsToastData(title: title, text: text, tone: tone));
