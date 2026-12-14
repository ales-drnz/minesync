// The hub zone's DNS server (B-DNS-01…07): real queries over UDP (and TCP)
// to 127.0.0.1, port chosen by the system.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:minesync_hub/minesync_hub.dart';
import 'package:test/test.dart';

import 'support.dart';

const zone = 'mc.test';
const tA = 1, tSOA = 6, tSRV = 33, tAAAA = 28;

/// Query with a fixed id; [flags] allows forging responses or other opcodes.
Uint8List query(String name, int type, {int flags = 0x0100, int id = 0x1234}) {
  final b = BytesBuilder()
    ..add([id >> 8, id & 0xff, flags >> 8, flags & 0xff, 0, 1, 0, 0, 0, 0, 0, 0]);
  for (final l in name.split('.')) {
    b
      ..addByte(l.length)
      ..add(l.codeUnits);
  }
  b
    ..addByte(0)
    ..add([type >> 8, type & 0xff, 0, 1]);
  return b.takeBytes();
}

final class Rr {
  Rr(this.type, this.data);
  final int type;
  final Uint8List data;
  String get ip => data.join('.');
  int get srvPort => data[4] << 8 | data[5];
}

final class Msg {
  Msg(this.raw);
  final Uint8List raw;
  int get id => raw[0] << 8 | raw[1];
  int get rcode => raw[3] & 0x0f;
  bool get aa => raw[2] & 0x04 != 0;
  late final List<List<Rr>> sections = _parse();
  List<Rr> get answers => sections[0];
  List<Rr> get authority => sections[1];
  List<Rr> get additional => sections[2];

  int _skipName(int off) {
    while (true) {
      final l = raw[off];
      if (l == 0) return off + 1;
      if (l & 0xc0 == 0xc0) return off + 2;
      off += l + 1;
    }
  }

  List<List<Rr>> _parse() {
    var off = _skipName(12) + 4;
    final out = <List<Rr>>[];
    for (final count in [raw[6] << 8 | raw[7], raw[8] << 8 | raw[9], raw[10] << 8 | raw[11]]) {
      final sec = <Rr>[];
      for (var i = 0; i < count; i++) {
        off = _skipName(off);
        final type = raw[off] << 8 | raw[off + 1];
        final len = raw[off + 8] << 8 | raw[off + 9];
        sec.add(Rr(type, Uint8List.sublistView(raw, off + 10, off + 10 + len)));
        off += 10 + len;
      }
      out.add(sec);
    }
    return out;
  }
}

/// Sends [q] from [from] and waits for the reply (null if none arrives).
Future<Msg?> ask(int port, Uint8List q, {String from = '127.0.0.1'}) async {
  final s = await RawDatagramSocket.bind(InternetAddress(from), 0);
  final c = Completer<Msg?>();
  s.listen((ev) {
    if (ev == RawSocketEvent.read) {
      final d = s.receive();
      if (d != null && !c.isCompleted) c.complete(Msg(d.data));
    }
  });
  s.send(q, InternetAddress.loopbackIPv4, port);
  final r = await c.future.timeout(const Duration(milliseconds: 400), onTimeout: () => null);
  s.close();
  return r;
}

void main() {
  late DnsServer dns;
  late Map<String, DnsEntry> table;
  var lookups = 0;

  setUp(() async {
    lookups = 0;
    table = {
      'survival': (
        exists: true,
        host: const DnsHost(ip: '192.0.2.10', lan: '198.51.100.7', port: 25570),
      ),
      'creativo': (exists: true, host: null),
      'local': (exists: true, host: const DnsHost(ip: '127.0.0.1', lan: '198.51.100.8')),
    };
    // with port 0 UDP picks a free port, but the same TCP port may be taken
    // by another test running in parallel: then the server starts UDP-only
    // (by design). Here both are needed: retry.
    for (var attempt = 0; ; attempt++) {
      dns = DnsServer(
        zone: zone,
        lookup: (id) {
          lookups++;
          return table[id] ?? (exists: false, host: null);
        },
        log: (_) {},
      );
      expect(await dns.start(InternetAddress.loopbackIPv4, 0), isTrue);
      if (dns.tcpPort != null || attempt >= 9) break;
      await dns.stop();
    }
  });
  tearDown(() => dns.stop());

  test('B-DNS-01 A of zerotier.<space>.<zone> with a live host: one record', () async {
    final m = (await ask(dns.port!, query('zerotier.survival.$zone', tA)))!;
    expect(m.id, 0x1234);
    expect(m.rcode, 0);
    expect(m.aa, isTrue);
    expect(m.answers.map((r) => r.ip), ['192.0.2.10']);
  });

  test('B-DNS-01 names are case-insensitive', () async {
    final m = (await ask(dns.port!, query('ZeroTier.Survival.MC.Test', tA)))!;
    expect(m.answers.single.ip, '192.0.2.10');
  });

  test('B-DNS-02 split horizon: the host gets its LAN address', () async {
    final host = (await ask(dns.port!, query('zerotier.local.$zone', tA), from: '127.0.0.1'))!;
    expect(host.answers.single.ip, '198.51.100.8');
    final other = (await ask(dns.port!, query('zerotier.local.$zone', tA), from: '127.0.0.2'))!;
    expect(other.answers.single.ip, '127.0.0.1');
  });

  test('B-DNS-03 SRV _minecraft._tcp: published port plus glue A', () async {
    final m = (await ask(dns.port!, query('_minecraft._tcp.zerotier.survival.$zone', tSRV)))!;
    expect(m.rcode, 0);
    expect(m.answers, hasLength(1));
    expect(m.answers.single.type, tSRV);
    expect(m.answers.single.srvPort, 25570);
    expect(m.additional, hasLength(1));
    expect(m.additional.single.type, tA);
    expect(m.additional.single.ip, '192.0.2.10');
    expect(m.authority, isEmpty);
  });

  test('B-DNS-04 nobody hosts: empty NOERROR with SOA; unknown space: NXDOMAIN with SOA', () async {
    final off = (await ask(dns.port!, query('zerotier.creativo.$zone', tA)))!;
    expect(off.rcode, 0);
    expect(off.answers, isEmpty);
    expect(off.authority.map((r) => r.type), [tSOA]);
    final nx = (await ask(dns.port!, query('zerotier.avventura.$zone', tA)))!;
    expect(nx.rcode, 3);
    expect(nx.authority.map((r) => r.type), [tSOA]);
    final bad = (await ask(dns.port!, query('www.$zone', tA)))!;
    expect(bad.rcode, 3);
    // positive answer: no SOA
    final on = (await ask(dns.port!, query('zerotier.survival.$zone', tA)))!;
    expect(on.authority, isEmpty);
  });

  test('B-DNS-05 out of zone REFUSED without SOA; AAAA empty NOERROR', () async {
    final out = (await ask(dns.port!, query('example.org', tA)))!;
    expect(out.rcode, 5);
    expect(out.authority, isEmpty);
    expect(out.answers, isEmpty);
    final aaaa = (await ask(dns.port!, query('zerotier.survival.$zone', tAAAA)))!;
    expect(aaaa.rcode, 0);
    expect(aaaa.answers, isEmpty);
  });

  test('B-DNS-06 responses (QR=1) and opcodes other than QUERY are dropped', () async {
    expect(await ask(dns.port!, query('zerotier.survival.$zone', tA, flags: 0x8100)), isNull);
    // opcode 2 (STATUS) and 4 (NOTIFY)
    expect(await ask(dns.port!, query('zerotier.survival.$zone', tA, flags: 0x1000)), isNull);
    expect(await ask(dns.port!, query('zerotier.survival.$zone', tA, flags: 0x2000)), isNull);
    // malformed
    expect(await ask(dns.port!, Uint8List.fromList([1, 2, 3])), isNull);
    // the server still answers
    expect(await ask(dns.port!, query('zerotier.survival.$zone', tA)), isNotNull);
  });

  test('B-DNS-07 answers follow the table immediately (no cache)', () async {
    table['creativo'] = (exists: true, host: const DnsHost(ip: '192.0.2.20'));
    expect(
      (await ask(dns.port!, query('zerotier.creativo.$zone', tA)))!.answers.single.ip,
      '192.0.2.20',
    );
    table.remove('creativo');
    expect((await ask(dns.port!, query('zerotier.creativo.$zone', tA)))!.rcode, 3);
    expect(lookups, 2);
  });

  test('B-DNS-01 over TCP too (2-byte length)', () async {
    final s = await Socket.connect(InternetAddress.loopbackIPv4, dns.tcpPort!);
    final q = query('zerotier.survival.$zone', tA);
    s.add([q.length >> 8, q.length & 0xff, ...q]);
    final b = BytesBuilder();
    await for (final c in s.timeout(const Duration(seconds: 2))) {
      b.add(c);
      final got = b.toBytes();
      if (got.length >= 2 && got.length >= 2 + (got[0] << 8 | got[1])) break;
    }
    s.destroy();
    final raw = b.takeBytes();
    expect(Msg(Uint8List.sublistView(raw, 2)).answers.single.ip, '192.0.2.10');
  });

  test(
    'TCP: clients closing with RST mid-answer do not bring the server down',
    () async {
      final one = query('zerotier.survival.$zone', tA);
      final framed = [one.length >> 8, one.length & 0xff, ...one];
      final many = [for (var i = 0; i < 40; i++) ...framed];
      // SO_LINGER {1, 0}: destroy() closes with a reset instead of FIN
      final linger = ByteData(8)
        ..setInt32(0, 1, Endian.host)
        ..setInt32(4, 0, Endian.host);
      for (var k = 0; k < 100; k++) {
        final c = await Socket.connect(InternetAddress.loopbackIPv4, dns.tcpPort!);
        c.setRawOption(RawSocketOption(1, 13, linger.buffer.asUint8List()));
        c.add(many);
        await c.flush();
        c.destroy();
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final m = (await ask(dns.port!, query('zerotier.survival.$zone', tA)))!;
      expect(m.answers.map((r) => r.ip), ['192.0.2.10']);
    },
    // SOL_SOCKET and SO_LINGER have these values only on Linux
    skip: Platform.isLinux ? false : 'solo Linux',
  );

  test('status for the System page; a failed bind does not throw', () async {
    expect(dns.status.on, isTrue);
    expect(dns.status.zone, zone);
    expect(dns.status.addr, '127.0.0.1:${dns.port}');
    final other = DnsServer(zone: zone, lookup: (_) => (exists: false, host: null), log: (_) {});
    // same UDP port already taken
    expect(await other.start(InternetAddress.loopbackIPv4, dns.port!), isFalse);
    expect(other.status.on, isFalse);
    expect(other.status.error, isNotNull);
    await dns.stop();
    expect(dns.status.on, isFalse);
  });

  group('configuration', () {
    test('MINESYNC_DNS_ADDR: :53 with the zone, off disables, no zone no DNS', () {
      final on = HubConfig.fromEnv({'MINESYNC_DNS_ZONE': 'MC.Test'});
      expect(on.dnsZone, 'mc.test');
      expect(on.dnsBind!.$2, 53);
      final custom = HubConfig.fromEnv({
        'MINESYNC_DNS_ZONE': 'mc.test',
        'MINESYNC_DNS_ADDR': '127.0.0.1:5353',
      });
      expect(custom.dnsBind!.$1.address, '127.0.0.1');
      expect(custom.dnsBind!.$2, 5353);
      final off = HubConfig.fromEnv({'MINESYNC_DNS_ZONE': 'mc.test', 'MINESYNC_DNS_ADDR': 'off'});
      expect(off.dnsBind, isNull);
      expect(off.dnsZone, 'mc.test'); // the zone still counts for the allowed hosts
      expect(HubConfig.fromEnv({}).dnsBind, isNull);
      expect(
        () => HubConfig.fromEnv({'MINESYNC_DNS_ZONE': 'mc.test', 'MINESYNC_DNS_ADDR': 'x'}),
        throwsFormatException,
      );
    });
  });

  group('on the hub\'s real locks', () {
    late TestHub t;
    late DnsServer live;
    setUp(() async {
      t = await TestHub.start();
      live = DnsServer(
        zone: zone,
        lookup: lockLookup(
          t.store.peekSpace,
          (l) => l.isStale(t.store.clock, t.store.options.lockTtl),
        ),
        log: (_) {},
      );
      await live.start(InternetAddress.loopbackIPv4, 0);
    });
    tearDown(() async {
      await live.stop();
      await t.close();
    });

    Future<Res> play(String id, {String as = 'alice', Map<String, Object?> extra = const {}}) =>
        t.req(
          'POST',
          '/spaces/$id/lock',
          as: as,
          body: {
            'info': {'client': 'test', 'action': 'play', ...extra},
          },
        );

    test('B-DNS-07 acquire -> answer, release -> empty, deleted space -> NXDOMAIN', () async {
      final id = await t.createSpace('Survival');
      final name = 'zerotier.$id.$zone';
      expect((await ask(live.port!, query(name, tA)))!.answers, isEmpty);
      final r = await play(id, extra: {'port': 25566, 'lan': '198.51.100.9'});
      expect(r.status, 200);
      final tok = r.obj['token']! as String;
      // bob sees the address from the socket, alice (the host) her LAN one
      expect(
        (await ask(live.port!, query(name, tA), from: '127.0.0.2'))!.answers.single.ip,
        '127.0.0.1',
      );
      expect((await ask(live.port!, query(name, tA)))!.answers.single.ip, '198.51.100.9');
      final srv = (await ask(live.port!, query('_minecraft._tcp.$name', tSRV)))!;
      expect(srv.answers.single.srvPort, 25566);
      // the expired lock no longer answers
      t.clock.advance(t.store.options.lockTtl + const Duration(seconds: 1));
      expect((await ask(live.port!, query(name, tA)))!.answers, isEmpty);
      await t.req('POST', '/spaces/$id/lock/heartbeat', body: {'token': tok});
      expect((await ask(live.port!, query(name, tA)))!.answers, hasLength(1));
      await t.req('DELETE', '/spaces/$id/lock', body: {'token': tok});
      final off = (await ask(live.port!, query(name, tA)))!;
      expect(off.rcode, 0);
      expect(off.answers, isEmpty);
      await t.req('DELETE', '/spaces/$id', as: 'carol');
      expect((await ask(live.port!, query(name, tA)))!.rcode, 3);
    });

    test('B-DNS-07 a push lock is not an open server', () async {
      final id = await t.createSpace('Creativo');
      await t.req(
        'POST',
        '/spaces/$id/lock',
        body: {
          'info': {'client': 'test', 'action': 'push'},
        },
      );
      expect((await ask(live.port!, query('zerotier.$id.$zone', tA)))!.answers, isEmpty);
    });

    test('B-DNS-07 DNS answers even while the space mutex is held', () async {
      final id = await t.createSpace('Avventura');
      await play(id);
      final st = t.store.peekSpace(id)!;
      final hold = Completer<void>();
      final held = st.mutex.run(() => hold.future);
      expect((await ask(live.port!, query('zerotier.$id.$zone', tA)))!.answers, hasLength(1));
      hold.complete();
      await held;
    });
  });
}
