// How to join an open server, and who is on it.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_protocol/shared.dart' show defaultGamePort;
import 'package:ms_ui/ms_ui.dart';

import 'scope.dart';

/// The addresses of a server: [fixed] by name, [direct] with the port.
typedef JoinAddresses = ({String? fixed, String? direct});

extension JoinMain on JoinAddresses {
  /// The one to give to the other players.
  String? get main => fixed ?? direct;
}

/// How to reach [space]: the name in the DNS of the hub, and the IP of the host
/// as the hub sees it. [localIps] are those of this PC, where it hosts and the
/// hub does not know yet; [port] is the one of its server.
JoinAddresses joinAddresses(SpaceSummary space, {List<String> localIps = const [], int? port}) {
  final l = space.lock;
  final ip = [
    l?.ip,
    l?.info.address,
    ...localIps,
  ].firstWhere((a) => a != null && a.isNotEmpty, orElse: () => null);
  final name = space.dnsName;
  return (
    fixed: name == null || name.isEmpty ? null : name,
    direct: ip == null ? null : '$ip:${port ?? l?.info.port ?? defaultGamePort}',
  );
}

/// [address] with room to go to a new line after a dot or before the port, never
/// inside a word. To show, not to copy; [CopyBox] and `ServerHero` do it
/// themselves.
String breakable(String address) => address.replaceAll('.', '.\u200B').replaceAll(':', '\u200B:');

/// A row with something to copy: an address, a seed.
class CopyBox extends StatelessWidget {
  const CopyBox({
    super.key,
    required this.label,
    required this.value,
    required this.copyLabel,
    required this.onCopy,
    this.note,
    this.strong = false,
  });

  final String label;
  final String value;

  /// Name of the button: "Copy address".
  final String copyLabel;

  /// Copies [value]: `copyText` of `ms_ui`, with the clipboard of the app.
  final VoidCallback onCopy;
  final String? note;

  /// The one to use first.
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return MsRowBox(
      controls: true,
      child: Row(
        spacing: g.d(16),
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MsText(label, role: MsTextRole.label),
                SizedBox(height: g.d(4)),
                MsText(
                  breakable(value),
                  role: MsTextRole.mono,
                  strong: strong,
                  semanticsLabel: value,
                ),
                if (note != null) MsText(note!, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
              ],
            ),
          ),
          MsButton.icon(icon: MsIcons.copy, label: copyLabel, onPressed: onCopy),
        ],
      ),
    );
  }
}

/// What the hub found at the port of the host, with a button to test again.
class PortCheckRow extends StatelessWidget {
  const PortCheckRow({
    super.key,
    required this.check,
    this.port,
    this.here = false,
    this.testing = false,
    this.onRetry,
  });

  final PortCheck check;

  /// When [check] does not say it.
  final int? port;

  /// This PC is the host.
  final bool here;

  /// A test asked from here has not answered yet.
  final bool testing;

  /// Absent where the test is off. The hub refuses a test in a hurry: the reason
  /// is in `PortStrings.refused`, to say as a plain notice.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final v = context.views;
    final s = v.strings.port;
    final g = PixelScope.of(context);
    final state = testing ? PortState.pending : check.state;
    final n = check.port ?? port ?? defaultGamePort;
    final at = check.checkedAt;
    final (icon, tone) = switch (state) {
      PortState.reachable => (MsIcons.check, MsTextTone.free),
      PortState.blocked => (MsIcons.warn, MsTextTone.stale),
      PortState.pending => (MsIcons.clock, MsTextTone.secondary),
      PortState.off => (MsIcons.info, MsTextTone.secondary),
    };
    return MsRowBox(
      controls: true,
      child: Builder(
        builder: (context) => Row(
          spacing: g.d(16),
          children: [
            MsIcon(icon, color: msToneColor(context, tone)),
            Expanded(
              child: Semantics(
                container: true,
                liveRegion: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MsText(s.state(state), role: MsTextRole.label),
                    MsText(
                      state == PortState.blocked
                          ? s.blockedHint(n, here: here)
                          : s.detail(state, n, ago: at == null ? null : v.ago(at)),
                      role: MsTextRole.bodyS,
                      tone: MsTextTone.secondary,
                    ),
                  ],
                ),
              ),
            ),
            if (state != PortState.off)
              MsButton.icon(
                icon: MsIcons.refresh,
                label: s.retryTip,
                onPressed: state == PortState.pending ? null : onRetry,
              ),
          ],
        ),
      ),
    );
  }
}

/// A player who is online: face, name, whether they host, for how long.
class OnlineRow extends StatelessWidget {
  const OnlineRow(this.name, {super.key, this.isHost = false, this.isMe = false, this.since});

  final String name;
  final bool isHost;
  final bool isMe;

  /// When they came, on the clock of this device; null if it is not known.
  final DateTime? since;

  @override
  Widget build(BuildContext context) {
    final v = context.views;
    final s = v.strings;
    return MsListRow(
      leading: MsAvatar(name, decorative: true),
      title: name,
      meta: [
        if (isMe) s.lock.you,
        if (isHost) s.join.host,
        if (since != null) s.join.since(s.fmt.duration(v.now().difference(since!))),
      ],
    );
  }
}

/// How many are online, at the right of the title of their list.
class OnlineCount extends StatelessWidget {
  const OnlineCount(this.online, {super.key, this.max});

  final int online;

  /// Places on the server, if they are known.
  final int? max;

  @override
  Widget build(BuildContext context) {
    final s = context.views.strings.join;
    return MsText(
      s.count(online, max),
      tone: MsTextTone.secondary,
      semanticsLabel: s.countLabel(online, max),
    );
  }
}
