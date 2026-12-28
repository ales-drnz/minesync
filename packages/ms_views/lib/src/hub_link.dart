// The hub itself: connection, out of reach, disk.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import 'scope.dart';

enum HubLink { connecting, online, offline }

/// The connection to the hub, in the bar at the top: "Homelab, 42 ms".
class HubConnection extends StatelessWidget {
  const HubConnection({
    super.key,
    required this.link,
    this.hub,
    this.latencyMs,
    this.compact = false,
  });

  final HubLink link;

  /// Name of the hub, where it is not beside this already.
  final String? hub;
  final int? latencyMs;

  /// Only the icon, with the words for a screen reader and in the tooltip.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final s = context.views.strings.link;
    return MsConnection(
      online: link == HubLink.online,
      compact: compact,
      label: switch (link) {
        HubLink.connecting => s.connecting,
        HubLink.online => s.online(hub, latencyMs),
        HubLink.offline => s.offline,
      },
    );
  }
}

/// The hub is out of reach: on every page, above the content.
class OfflineNotice extends StatelessWidget {
  const OfflineNotice({
    super.key,
    required this.inApp,
    required this.retryIn,
    required this.onRetry,
  });

  /// In the app, on the PC that has the worlds; false on the page of the hub.
  final bool inApp;

  /// Seconds to the next try, null while trying.
  final int? retryIn;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final s = context.views.strings;
    return MsAlert(
      tone: MsTone.stale,
      title: s.link.offline,
      // as a body: a screen reader is not told the seconds one by one
      body: MsText(
        s.link.offlineText(inApp: inApp, retryIn: retryIn),
        semanticsLabel: s.link.offlineText(inApp: inApp),
      ),
      actions: [
        MsButton(
          label: s.actions.retry,
          icon: MsIcons.refresh,
          variant: MsButtonVariant.primary,
          loading: retryIn == null,
          onPressed: retryIn == null ? null : onRetry,
        ),
      ],
    );
  }
}

/// How full the disk of the hub is: the one threshold for notices and bars.
enum DiskLevel {
  fine(MsTone.free),

  /// Nearly full: less than twice what the hub keeps free, or than 5 % of the
  /// disk.
  low(MsTone.stale),

  /// Saves are refused.
  full(MsTone.error);

  const DiskLevel(this.tone);

  /// Of the bar and of the notice.
  final MsTone tone;

  static DiskLevel of(DiskInfo disk) {
    if (disk.total <= 0) return fine;
    if (disk.free < disk.minFree) return full;
    return disk.free < disk.minFree * 2 || disk.free < disk.total ~/ 20 ? low : fine;
  }
}
