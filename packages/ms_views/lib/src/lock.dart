// The state of a server, the same in slabs, heroes and navigation.
import 'package:flutter/widgets.dart';
import 'package:ms_l10n/ui.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import 'scope.dart';

/// How the lock of a server looks to whoever is looking.
enum LockView {
  free(MsIcons.free, MsTone.free),

  /// Somebody else plays.
  playing(MsIcons.play, MsTone.play),

  /// Whoever is looking plays, from this window or not.
  mine(MsIcons.play, MsTone.play),

  /// The lock is held only to upload from the app, whoever holds it: nobody is
  /// playing.
  uploading(MsIcons.upload, MsTone.play),

  /// The holder's app gives no signal, whoever it is.
  stale(MsIcons.wait, MsTone.stale);

  const LockView(this.icon, this.tone);

  /// The state of [space] for [me]; without [me] nothing is [mine].
  factory LockView.of(SpaceSummary space, {Me? me}) => switch (space.lock) {
    null => free,
    LockHolder(stale: true) => stale,
    LockHolder(info: LockInfo(action: 'push')) => uploading,
    LockHolder(:final memberId) when me != null && memberId == me.id => mine,
    _ => playing,
  };

  final MsIconData icon;
  final MsTone tone;

  /// Somebody is playing: the only states with a coloured slab, an address and
  /// players.
  bool get isOpen => this == playing || this == mine;

  /// The word of the state.
  String label(UiStrings s) => switch (this) {
    free => s.lock.free,
    playing || mine => s.lock.playing,
    uploading => s.lock.uploading,
    stale => s.lock.stale,
  };

  /// The state in a few words, with who: under the name of the server in the
  /// navigation.
  String line(UiStrings s, SpaceSummary space, {Me? me}) => switch (this) {
    free || stale => label(s),
    playing || mine => s.lock.playingTitle(holderOf(space, me)),
    uploading => s.lock.uploadingTitle(holderOf(space, me)),
  };

  /// The colours of the slab of a server in this state.
  MsSlabColors slab(MsColors c) => isOpen ? MsSlabColors.of(c, tone) : MsSlabColors.quiet(c, tone);

  /// Name of who holds the lock of [space], null if it is [me].
  static String? holderOf(SpaceSummary space, Me? me) =>
      space.lock == null || space.lock!.memberId == me?.id ? null : space.lock!.name;
}

/// The state of a server, icon and word.
class LockBadge extends StatelessWidget {
  const LockBadge(this.view, {super.key});

  final LockView view;

  @override
  Widget build(BuildContext context) =>
      MsStateMark(icon: view.icon, label: view.label(context.views.strings), tone: view.tone);
}

/// The icon of the state, at the end of a row of the navigation; [current] takes
/// the colour of the chosen row. Without a name: the row says the state.
class LockIcon extends StatelessWidget {
  const LockIcon(this.view, {super.key, this.current = false});

  final LockView view;
  final bool current;

  @override
  Widget build(BuildContext context) => MsIcon(
    view.icon,
    color: current ? null : MsSlabColors.of(MsTheme.colorsOf(context), view.tone).accent,
  );
}

/// The sentences about a lock that need the time.
extension LockWords on ViewsScope {
  /// Beside the badge: who and for how long.
  Rich lockLine(LockView view, SpaceSummary space, Me? me) {
    final l = space.lock;
    final who = LockView.holderOf(space, me);
    final s = strings.lock;
    switch (view) {
      case LockView.free:
        final last = space.lastSession;
        final head = space.head;
        final (name, at) = last != null
            ? (last.name, last.end ?? last.start)
            : head != null
            ? (head.author, head.ts)
            : (null, null);
        return [(s.freeLine(name, at == null ? null : when(at)), false)];
      case LockView.playing || LockView.mine:
        return s.playingLine(who, since(l!.since), l.info.players.length);
      case LockView.uploading:
        return s.uploadingLine(who, since(l!.since));
      case LockView.stale:
        return s.staleLine(who, l!.lastBeat <= 0 ? null : since(l.lastBeat));
    }
  }
}
