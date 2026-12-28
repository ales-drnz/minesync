// Web hub header: name of the hub, Servers / Download / Admin (admins only), the
// connection with its latency, who is looking, IT/EN and theme. On a phone the
// places are in a bar at the bottom ([HubNavBar]) and the name of who is looking
// is left out.
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_protocol/ms_protocol.dart' show Me, minesyncVersion;
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../router.dart';
import '../state/hub_state.dart';

/// Current main tab from a path.
enum HubNav { servers, download, admin, none }

HubNav navFor(String path) {
  if (path == '/' || path.startsWith('/server')) return HubNav.servers;
  if (path == HubRoutes.download || path.startsWith('${HubRoutes.download}/')) {
    return HubNav.download;
  }
  if (path == HubRoutes.admin || path.startsWith('${HubRoutes.admin}/')) return HubNav.admin;
  return HubNav.none;
}

/// The places of the hub that [app] may see.
List<(HubNav, String, MsIconData, String)> _places(HubState app, ShellStrings s) => [
  (HubNav.servers, s.navServers, MsIcons.server, HubRoutes.overview),
  (HubNav.download, s.navDownload, MsIcons.download, HubRoutes.download),
  if (app.isAdmin) (HubNav.admin, s.navAdmin, MsIcons.shield, HubRoutes.admin),
];

class HubHeader extends StatelessWidget {
  const HubHeader({super.key, required this.location});

  final String location;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s.shell;
    final denied = app.connection == HubConnection.denied;
    final phone = MsTheme.phoneOf(context);
    final narrow = MsTheme.stackOf(context);
    final places = _places(app, s);
    return MsHeader(
      name: _short(app.hub?.name ?? 'MineSync', narrow ? 18 : 28),
      version: narrow ? null : s.version(app.hub?.version ?? minesyncVersion),
      onHome: denied ? null : () => context.go(HubRoutes.overview),
      nav: phone || denied
          ? null
          : MsTabs<HubNav>(
              semanticLabel: s.navLabel,
              value: navFor(location),
              tabs: [
                for (final (nav, label, icon, _) in places)
                  MsTab(value: nav, label: label, icon: icon),
              ],
              onChanged: (v) => context.go(places.firstWhere((p) => p.$1 == v).$4),
            ),
      end: [
        if (!denied) _Connection(compact: phone),
        if (!narrow && app.me != null) _User(me: app.me!),
        const _LangSwitch(),
        const _ThemeButton(),
      ],
    );
  }
}

/// The places of the hub at the bottom of a phone.
class HubNavBar extends StatelessWidget {
  const HubNavBar({super.key, required this.location});

  final String location;

  @override
  Widget build(BuildContext context) {
    final s = context.s.shell;
    final current = navFor(location);
    return MsNavBar(
      semanticLabel: s.navLabel,
      children: [
        for (final (nav, label, icon, route) in _places(HubStateScope.of(context), s))
          MsNavItem(
            label: label,
            icon: icon,
            current: nav == current,
            onPressed: () => context.go(route),
          ),
      ],
    );
  }
}

/// [name] at most [max] characters long, with ellipsis.
String _short(String name, int max) =>
    name.characters.length <= max ? name : '${name.characters.take(max - 1)}…';

class _Connection extends StatelessWidget {
  const _Connection({required this.compact});
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s.shell;
    return switch (app.connection) {
      HubConnection.online => MsTooltip(
        message: s.liveTip,
        child: compact
            ? MsIcon(
                MsIcons.signal,
                size: 16,
                color: MsTheme.colorsOf(context).free,
                semanticLabel: s.liveShort,
              )
            : MsConnection(
                label: app.latencyMs == null ? s.liveShort : s.live(app.latencyMs!),
                online: true,
              ),
      ),
      HubConnection.offline => MsConnection(label: s.offline, online: false),
      HubConnection.connecting ||
      HubConnection.denied => MsConnection(label: s.connecting, online: false),
    };
  }
}

class _User extends StatelessWidget {
  const _User({required this.me});
  final Me me;

  @override
  Widget build(BuildContext context) {
    final s = context.s.shell;
    return MsText.rich(
      [MsSpan(me.name, strong: true), MsSpan(' (${me.admin ? s.roleAdmin : s.roleMember})')],
      role: MsTextRole.bodyS,
      tone: MsTextTone.secondary,
    );
  }
}

class _LangSwitch extends StatelessWidget {
  const _LangSwitch();

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    return MsSegmented<Lang>(
      semanticLabel: context.s.shell.langLabel,
      value: app.lang,
      segments: const [
        MsSegment(value: Lang.it, label: 'IT', semanticLabel: 'Italiano'),
        MsSegment(value: Lang.en, label: 'EN', semanticLabel: 'English'),
      ],
      onChanged: app.setLang,
    );
  }
}

class _ThemeButton extends StatelessWidget {
  const _ThemeButton();

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s.shell;
    final dark = MsTheme.of(context).brightness == Brightness.dark;
    return MsButton.icon(
      icon: MsIcons.sun,
      label: dark ? s.toLight : s.toDark,
      onPressed: () => app.setTheme(dark ? ThemeChoice.light : ThemeChoice.dark),
    );
  }
}
