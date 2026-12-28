// Web hub header: name of the hub, Servers / Download / Admin (admins only), the
// connection with its latency, who is looking, IT/EN and theme. On a phone the
// places are in a bar at the bottom ([HubNavBar]) and the name of who is looking
// is left out.
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_protocol/ms_protocol.dart' show Me, minesyncVersion;
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' as views;

import '../l10n/l10n.dart';
import '../router.dart';
import '../state/hub_state.dart';

const _product = 'MineSync';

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
    // with large text the places need the room of the version and of the name
    final narrow =
        MsTheme.stackOf(context) ||
        MediaQuery.sizeOf(context).width < MediaQuery.textScalerOf(context).scale(1240);
    final places = _places(app, s);
    final name = app.hub?.name ?? _product;
    final version = app.hub?.version ?? minesyncVersion;
    return MsHeader(
      name: _short(name, narrow ? 18 : 28),
      // a hub without a name of its own is called MineSync already
      version: narrow ? null : (name == _product ? version : s.version(version)),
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
        if (!narrow && !denied && app.me != null) _User(me: app.me!),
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

  /// Only the icon, with the words for a screen reader and in the tooltip.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s.link;
    final link = switch (app.connection) {
      HubConnection.online => views.HubLink.online,
      HubConnection.offline => views.HubLink.offline,
      HubConnection.connecting || HubConnection.denied => views.HubLink.connecting,
    };
    if (compact) {
      final c = MsTheme.colorsOf(context);
      final (icon, color, label) = switch (link) {
        views.HubLink.online => (MsIcons.signal, c.free, s.online(null, app.latencyMs)),
        views.HubLink.offline => (MsIcons.warn, c.stale, s.offline),
        views.HubLink.connecting => (MsIcons.warn, c.stale, s.connecting),
      };
      return MsTooltip(
        message: label,
        child: MsIcon(icon, size: 16, color: color, semanticLabel: label),
      );
    }
    final state = views.HubConnection(link: link, latencyMs: app.latencyMs);
    return link == views.HubLink.online ? MsTooltip(message: s.onlineTip, child: state) : state;
  }
}

class _User extends StatelessWidget {
  const _User({required this.me});
  final Me me;

  @override
  Widget build(BuildContext context) {
    final s = context.s.shell;
    return MsText.rich(
      [
        MsSpan(_short(me.name, 20), strong: true),
        MsSpan(' (${me.admin ? s.roleAdmin : s.roleMember})'),
      ],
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
