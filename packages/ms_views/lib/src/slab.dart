// A server in a list of servers.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import 'join.dart';
import 'lock.dart';
import 'scope.dart';
import 'world.dart';

/// A server: picture, name, what it runs, state with who and for how long, and
/// who is online with the address while it is played. All of it opens the server.
class ServerSlab extends StatelessWidget {
  const ServerSlab({
    super.key,
    required this.space,
    this.me,
    this.image,
    this.facts,
    this.address,
    this.note,
    this.actions = const [],
    this.below,
    this.onPressed,
  });

  final SpaceSummary space;
  final Me? me;

  /// The server's own icon.
  final ImageProvider? image;

  /// Instead of [worldFacts].
  final List<String>? facts;

  /// Instead of the first of [joinAddresses].
  final String? address;

  /// A line more under the state: "Started under your name, not in this
  /// window.".
  final String? note;

  /// Large buttons, at the right or, on a phone, below and as wide as the slab.
  final List<Widget> actions;

  /// A download in progress.
  final Widget? below;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final v = context.views;
    final s = v.strings;
    final g = PixelScope.of(context);
    final phone = MsTheme.phoneOf(context);
    final view = LockView.of(space, me: me);
    final open = view.isOpen;
    final address = this.address ?? joinAddresses(space).main;
    final players = space.lock?.info.players ?? const [];
    final name = Semantics(
      header: true,
      child: MsText(space.name, role: MsTextRole.titleL, fitWords: true),
    );
    final head = Row(
      spacing: g.d(phone ? 12 : 20),
      children: [
        MsTile(id: space.id, image: image),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              name,
              MsText(
                [
                  ...facts ?? worldFacts(s, space),
                  if (space.head == null) s.lock.stillEmpty,
                ].join(', '),
              ),
              Padding(
                padding: EdgeInsets.only(top: g.d(12)),
                child: Wrap(
                  spacing: g.d(12),
                  runSpacing: g.d(8),
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [LockBadge(view), MsText.rich(richSpans(v.lockLine(view, space, me)))],
                ),
              ),
              if (note != null)
                Padding(
                  padding: EdgeInsets.only(top: g.d(8)),
                  child: MsText(note!),
                ),
            ],
          ),
        ),
      ],
    );
    return MsSlab(
      colors: view.slab(MsTheme.colorsOf(context)),
      semanticLabel: '${space.name}, ${view.label(s)}',
      onPressed: onPressed,
      child: MsButtonScope(
        size: MsButtonSize.large,
        child: MsStack(
          gap: 12,
          children: [
            if (actions.isEmpty || phone)
              head
            else
              MsSplitRow(
                start: head,
                end: MsWrap(end: true, children: actions),
                minStart: 320,
                gap: 20,
              ),
            if (open)
              Wrap(
                spacing: g.d(12),
                runSpacing: g.d(8),
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (players.isNotEmpty) MsAvatars(players),
                  if (address == null)
                    MsText(s.lock.addressPending)
                  else
                    MsText(breakable(address), role: MsTextRole.address, semanticsLabel: address),
                ],
              ),
            ?below,
            if (phone) ...actions,
          ],
        ),
      ),
    );
  }
}
