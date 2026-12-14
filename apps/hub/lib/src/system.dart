// Runtime state that other parts of the hub (DNS, /dl, web UI) set while
// running, read by GET /hub, GET /spaces and GET /system.
import 'package:ms_protocol/ms_protocol.dart';

/// State of the built-in DNS server. The DNS server updates it when it
/// starts listening (or fails to); while [running] is false the hub exposes
/// neither `dnsZone` nor `dnsName`.
final class DnsRuntime {
  DnsRuntime({this.zone, this.addr});

  /// The server answers on the port.
  bool running = false;

  /// Zone served (MINESYNC_DNS_ZONE, lowercase).
  String? zone;

  /// Listen address (MINESYNC_DNS_ADDR or `:53`).
  String? addr;

  /// Why it did not start (e.g. port in use).
  String? error;

  /// The zone, only with the server listening.
  String? get activeZone => running && zone != null && zone!.isNotEmpty ? zone : null;

  /// `zerotier.<id>.<zone>` (B-DNS-01), only with the server listening.
  String? nameOf(String spaceId) {
    final z = activeZone;
    return z == null ? null : 'zerotier.$spaceId.$z';
  }

  DnsStatus toStatus() => DnsStatus(on: running, zone: zone, addr: addr, error: error);
}

/// Data coming from /dl and the web build, supplied by whoever serves them.
final class HubExtras {
  /// Platforms with auto-update published on /dl.
  Future<List<UpdateChannel>> Function() updates = () async => const [];

  /// Bytes used by MINESYNC_DL (for `GET /usage`).
  Future<int> Function() dlBytes = () async => 0;

  /// Id of the web build being served, if any.
  String? Function() webBuild = () => null;
}
