// The top of the page of a server.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import 'join.dart';
import 'lock.dart';
import 'scope.dart';
import 'world.dart';

/// The top of the page of a server: picture and name, state, a sentence, a line
/// and what can be done.
///
/// [title] and [text] have a default for every state. A free server needs a
/// [text], because what to do differs: in the app Play is here, on the hub it is
/// not.
class ServerHero extends StatelessWidget {
  const ServerHero({
    super.key,
    required this.space,
    this.me,
    this.image,
    this.facts,
    this.title,
    this.text,
    this.note,
    this.address,
    this.actions = const [],
  });

  final SpaceSummary space;
  final Me? me;

  /// The server's own icon.
  final ImageProvider? image;

  /// Instead of [worldFacts] with the version of the loader.
  final List<String>? facts;
  final String? title;
  final String? text;

  /// A line more; without it a free server says who saved last. An empty one
  /// shows none.
  final String? note;

  /// Instead of the first of [joinAddresses].
  final String? address;

  /// Large buttons, the main one last.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final v = context.views;
    final s = v.strings;
    final g = PixelScope.of(context);
    final phone = MsTheme.phoneOf(context);
    final view = LockView.of(space, me: me);
    final colors = view.slab(MsTheme.colorsOf(context));
    final l = space.lock;
    final head = space.head;
    final who = LockView.holderOf(space, me);
    final address = this.address ?? joinAddresses(space).main;
    final title =
        this.title ??
        switch (view) {
          LockView.free => s.lock.freeTitle,
          LockView.playing || LockView.mine => s.lock.playingTitle(who),
          LockView.uploading => s.lock.uploadingTitle(who),
          LockView.stale => s.lock.staleTitle(who),
        };
    final text =
        this.text ??
        switch (view) {
          LockView.free => null,
          LockView.playing || LockView.mine => s.lock.playingText(
            v.since(l!.since),
            l.info.players.length,
            saved: head == null ? null : v.ago(head.ts),
          ),
          LockView.uploading => s.lock.uploadingText(v.since(l!.since)),
          LockView.stale => _stale(v, l!),
        };
    final note =
        this.note ??
        (view == LockView.free && head != null
            ? s.lock.lastSave(head.author, v.ago(head.ts))
            : null);
    final say = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LockBadge(view),
        SizedBox(height: g.d(12)),
        Semantics(header: true, child: MsText(title, role: MsTextRole.titleL, fitWords: true)),
        if (text != null) MsText(text),
        if (note != null && note.isNotEmpty) MsText(note),
        if (view.isOpen)
          Padding(
            padding: EdgeInsets.only(top: g.d(12)),
            child: address == null
                ? MsText(s.lock.addressPending)
                : MsText(address, role: MsTextRole.address),
          ),
      ],
    );
    return MsHero(
      colors: colors,
      landscape: MsLandscape(id: space.id, colors: colors, lit: view.isOpen),
      top: Row(
        spacing: g.d(phone ? 16 : 24),
        children: [
          MsTile(id: space.id, image: image),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: MsText(space.name, role: MsTextRole.display, fitWords: true),
                ),
                MsText((facts ?? worldFacts(s, space, loaderVersion: true)).join(', ')),
              ],
            ),
          ),
        ],
      ),
      bottom: MsButtonScope(
        size: MsButtonSize.large,
        child: phone
            ? MsStack(
                gap: 8,
                children: [
                  say,
                  if (actions.isNotEmpty) SizedBox(height: g.d(16)),
                  ...actions,
                ],
              )
            : SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: g.d(24),
                  runSpacing: g.d(24),
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: g.d(560)),
                      child: say,
                    ),
                    if (actions.isNotEmpty) MsWrap(end: true, children: actions),
                  ],
                ),
              ),
      ),
    );
  }

  String _stale(ViewsScope v, LockHolder l) {
    final last = l.lastBeat <= 0 ? null : v.clock(l.lastBeat);
    return v.strings.lock.staleText(last?.at, ago: last?.ago);
  }
}
