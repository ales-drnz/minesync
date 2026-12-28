// Minimal authoritative DNS for the hub's zone (B-DNS-01…07), with no
// dependencies: UDP and, if the port is free, TCP too.
//
//   zerotier.<space>.<zone>                 A    -> IP of the current host
//   _minecraft._tcp.zerotier.<space>.<zone> SRV  -> 0 0 <port> <A name>
//                                                   + glue A in ADDITIONAL
//
// Answers read a snapshot of the lock (never the space's mutex): a long
// commit does not slow DNS down. TTL 5 s, because the host changes often.
// Split horizon: if the host itself asks, it gets its LAN address.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:ms_protocol/ms_protocol.dart' show DnsStatus;
import 'package:ms_protocol/shared.dart' show defaultGamePort;

import '../members.dart' show canonicalIp;
import '../state.dart' show LockState, SpaceState;

/// TTL of every record (negative caching too).
const int dnsTtl = 5;

const _typeA = 1, _typeSOA = 6, _typeSRV = 33, _classIN = 1;
const _rcOk = 0, _rcNxDomain = 3, _rcRefused = 5;

/// Who hosts a space, as DNS sees it.
final class DnsHost {
  const DnsHost({required this.ip, this.lan, this.port = defaultGamePort});

  /// Address seen on the socket (`LockHolder.ip`).
  final String ip;

  /// LAN address published by the client (`LockInfo.lan`), for the host only.
  final String? lan;
  final int port;
}

/// Result of a space lookup: [exists] false = NXDOMAIN; [host] null = nobody
/// hosts.
typedef DnsEntry = ({bool exists, DnsHost? host});

/// Resolves a space id (already lowercase). Must be synchronous and fast:
/// it reads in-memory snapshots.
typedef DnsLookup = DnsEntry Function(String spaceId);

/// Adapter for the hub's state: [space] returns the in-memory state (null if
/// the space does not exist), [isStale] says whether a lock has expired.
DnsLookup lockLookup(SpaceState? Function(String id) space, bool Function(LockState l) isStale) {
  return (id) {
    final st = space(id);
    if (st == null || st.deleted) return (exists: false, host: null);
    final l = st.lock;
    if (l == null || l.ip == null || l.info.action != 'play' || isStale(l)) {
      return (exists: true, host: null);
    }
    return (
      exists: true,
      host: DnsHost(ip: l.ip!, lan: l.info.lan, port: l.info.port ?? defaultGamePort),
    );
  };
}

/// DNS server for the zone [zone].
final class DnsServer {
  DnsServer({required String zone, required this.lookup, void Function(String)? log})
    : zone = zone.toLowerCase().replaceAll(RegExp(r'^\.+|\.+$'), ''),
      _log = log ?? ((m) => stderr.writeln(m));

  /// Zone served, lowercase and without leading/trailing dots.
  final String zone;
  final DnsLookup lookup;
  final void Function(String) _log;

  RawDatagramSocket? _udp;
  ServerSocket? _tcp;
  final _conns = <Socket>{};
  String? _addr;
  String? _error;

  /// Actual UDP port (useful with port 0 in tests).
  int? get port => _udp?.port;

  /// TCP port, if TCP started.
  int? get tcpPort => _tcp?.port;

  bool get running => _udp != null;

  /// Status for the System page.
  DnsStatus get status => DnsStatus(on: running, zone: zone, addr: _addr, error: _error);

  /// Starts listening. Never throws: a failed bind (port 53 taken,
  /// permissions) stays in the status and the hub continues without DNS.
  Future<bool> start(InternetAddress address, int port) async {
    String fmt(int p) => address.type == InternetAddressType.IPv6
        ? '[${address.address}]:$p'
        : '${address.address}:$p';
    _addr = fmt(port);
    try {
      // without SO_REUSEADDR: a port already taken must give an error
      final s = await RawDatagramSocket.bind(address, port, reuseAddress: false);
      _udp = s;
      _addr = fmt(s.port);
      s.listen((ev) {
        if (ev != RawSocketEvent.read) return;
        Datagram? d;
        while ((d = s.receive()) != null) {
          final out = answer(d!.data, d.address);
          if (out != null) s.send(out, d.address, d.port);
        }
      });
    } catch (e) {
      _error = '$e';
      _log('dns: start failed on $_addr: $e');
      return false;
    }
    _error = null;
    try {
      // TCP on the same port (with port 0, the one chosen for UDP)
      final t = await ServerSocket.bind(address, _udp!.port);
      _tcp = t;
      t.listen(_serveTcp);
    } catch (e) {
      _log('dns: TCP unavailable on $_addr: $e (UDP only)');
    }
    return true;
  }

  Future<void> stop() async {
    _udp?.close();
    _udp = null;
    await _tcp?.close();
    _tcp = null;
    for (final c in _conns.toList()) {
      c.destroy();
    }
    _conns.clear();
  }

  /// Every TCP message is preceded by its 2-byte length.
  void _serveTcp(Socket c) {
    // a peer already closed with RST makes remoteAddress throw and writes
    // fail: neither error must reach the process
    final InternetAddress from;
    try {
      from = c.remoteAddress;
    } on SocketException {
      c.destroy();
      return;
    }
    c.done.catchError((Object _) {});
    _conns.add(c);
    final buf = BytesBuilder();
    Timer? idle;
    void arm() {
      idle?.cancel();
      idle = Timer(const Duration(seconds: 10), c.destroy);
    }

    arm();
    c.listen(
      (chunk) {
        arm();
        buf.add(chunk);
        var data = buf.takeBytes();
        while (data.length >= 2) {
          final n = data[0] << 8 | data[1];
          if (data.length < 2 + n) break;
          final out = answer(Uint8List.sublistView(data, 2, 2 + n), from);
          if (out != null) {
            try {
              c.add([out.length >> 8, out.length & 0xff, ...out]);
            } on Object {
              c.destroy();
              return;
            }
          }
          data = Uint8List.sublistView(data, 2 + n);
        }
        if (data.length > 4096) {
          c.destroy(); // no query is that long
          return;
        }
        buf.add(data);
      },
      onDone: () {
        idle?.cancel();
        _conns.remove(c);
        c.destroy();
      },
      onError: (Object _) {
        idle?.cancel();
        _conns.remove(c);
        c.destroy();
      },
      cancelOnError: true,
    );
  }

  /// Answer to a query, or null to drop it silently: malformed messages,
  /// responses (QR=1), opcodes other than QUERY, non-IN classes (no
  /// reflection or amplification, B-DNS-06).
  Uint8List? answer(Uint8List req, InternetAddress from) {
    if (req.length < 12) return null;
    if (req[2] & 0x80 != 0 || (req[2] >> 3) & 0x0f != 0) return null;
    final qd = req[4] << 8 | req[5];
    if (qd != 1) return null;
    final q = _question(req);
    if (q == null || q.qclass != _classIN) return null;
    final r = _Reply(req[0], req[1], rd: req[2] & 0x01 != 0, question: q.raw);

    final labels = [for (final l in q.labels) l.toLowerCase()];
    final zl = zone.split('.');
    if (labels.length < zl.length || !_endsWith(labels, zl)) {
      r.rcode = _rcRefused; // not ours (B-DNS-05)
      return r.bytes();
    }
    var core = labels.sublist(0, labels.length - zl.length);
    final srv = core.length >= 2 && core[0] == '_minecraft' && core[1] == '_tcp';
    if (srv) core = core.sublist(2);
    if (core.length != 2 || core[0] != 'zerotier') {
      r.rcode = _rcNxDomain;
      return r.finish(zone);
    }
    final id = core[1];
    final e = lookup(id);
    if (!e.exists) {
      r.rcode = _rcNxDomain;
      return r.finish(zone);
    }
    final host = e.host;
    final ip = host == null ? null : _pick(host, canonicalIp(from));
    final target = ['zerotier', id, ...zl];
    if (ip != null) {
      if (q.qtype == _typeA && !srv) {
        r.answers.add(_rr(const [], _typeA, ip.rawAddress, pointer: true));
      } else if (q.qtype == _typeSRV && srv) {
        final rd = BytesBuilder()
          ..add(_u16(0)) // priority
          ..add(_u16(0)) // weight
          ..add(_u16(host!.port))
          ..add(_name(target));
        r.answers.add(_rr(const [], _typeSRV, rd.takeBytes(), pointer: true));
        r.additional.add(_rr(target, _typeA, ip.rawAddress));
      }
    }
    // AAAA and other types: empty NOERROR (the client does not wait for IPv6)
    return r.finish(zone);
  }

  /// Split horizon (B-DNS-02): the host gets its LAN address, everyone else
  /// the one the hub saw. IPv4 only (A record).
  static InternetAddress? _pick(DnsHost h, String from) {
    final ip = InternetAddress.tryParse(h.ip);
    final lan = h.lan == null ? null : InternetAddress.tryParse(h.lan!);
    InternetAddress? v4(InternetAddress? a) =>
        a != null && a.type == InternetAddressType.IPv4 ? a : null;
    if (from == h.ip && v4(lan) != null) return lan;
    return v4(ip);
  }

  static bool _endsWith(List<String> a, List<String> suffix) {
    for (var i = 0; i < suffix.length; i++) {
      if (a[a.length - suffix.length + i] != suffix[i]) return false;
    }
    return true;
  }
}

typedef _Question = ({List<String> labels, int qtype, int qclass, Uint8List raw});

/// The question at offset 12. Client queries use no compression.
_Question? _question(Uint8List m) {
  var off = 12;
  final labels = <String>[];
  var total = 0;
  while (true) {
    if (off >= m.length) return null;
    final l = m[off];
    if (l == 0) {
      off++;
      break;
    }
    if (l & 0xc0 != 0) return null;
    off++;
    if (off + l > m.length) return null;
    total += l + 1;
    if (total > 255) return null;
    labels.add(String.fromCharCodes(m, off, off + l));
    off += l;
  }
  if (off + 4 > m.length) return null;
  return (
    labels: labels,
    qtype: m[off] << 8 | m[off + 1],
    qclass: m[off + 2] << 8 | m[off + 3],
    raw: Uint8List.sublistView(m, 12, off + 4),
  );
}

final class _Reply {
  _Reply(this.id0, this.id1, {required this.rd, required this.question});
  final int id0, id1;
  final bool rd;
  final Uint8List question;
  int rcode = _rcOk;
  final answers = <Uint8List>[];
  final authority = <Uint8List>[];
  final additional = <Uint8List>[];

  /// SOA in AUTHORITY on negative answers (NXDOMAIN and NODATA) for negative
  /// caching (RFC 2308); never on REFUSED or positive ones.
  Uint8List finish(String zone) {
    if (answers.isEmpty && rcode != _rcRefused) authority.add(_soa(zone));
    return bytes();
  }

  Uint8List bytes() {
    // QR=1, opcode 0, AA=1 (only in our zone), RD copied, RCODE
    var flags = 0x8000 | rcode;
    if (rcode != _rcRefused) flags |= 0x0400;
    if (rd) flags |= 0x0100;
    final b = BytesBuilder()
      ..add([id0, id1])
      ..add(_u16(flags))
      ..add(_u16(1))
      ..add(_u16(answers.length))
      ..add(_u16(authority.length))
      ..add(_u16(additional.length))
      ..add(question);
    for (final rr in [...answers, ...authority, ...additional]) {
      b.add(rr);
    }
    return b.takeBytes();
  }
}

/// A record: with [pointer] the name is the pointer to the question (0xC00C).
Uint8List _rr(List<String> owner, int type, List<int> rdata, {bool pointer = false}) {
  final b = BytesBuilder()
    ..add(pointer ? const [0xc0, 0x0c] : _name(owner))
    ..add(_u16(type))
    ..add(_u16(_classIN))
    ..add(_u32(dnsTtl))
    ..add(_u16(rdata.length))
    ..add(rdata);
  return b.takeBytes();
}

/// SOA of the zone apex: only MINIMUM and the record's TTL matter.
Uint8List _soa(String zone) {
  final zl = zone.split('.');
  final rd = BytesBuilder()
    ..add(_name(['hub', ...zl]))
    ..add(_name(['hostmaster', ...zl]))
    ..add(_u32(1)) // serial
    ..add(_u32(3600)) // refresh
    ..add(_u32(600)) // retry
    ..add(_u32(604800)) // expire
    ..add(_u32(dnsTtl)); // minimum
  return _rr(zl, _typeSOA, rd.takeBytes());
}

Uint8List _name(List<String> labels) {
  final b = BytesBuilder();
  for (final l in labels) {
    b
      ..addByte(l.length)
      ..add(l.codeUnits);
  }
  b.addByte(0);
  return b.takeBytes();
}

List<int> _u16(int v) => [v >> 8 & 0xff, v & 0xff];
List<int> _u32(int v) => [v >> 24 & 0xff, v >> 16 & 0xff, v >> 8 & 0xff, v & 0xff];
