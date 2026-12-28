// A hub on its own, for the test that measures its memory: in the process of
// the tests the client and the other suites would be counted too. Alice is
// the only member, and an admin.
//
//   measured_hub DATA_DIR
//
// Prints its port, then the peak of its resident memory (bytes) for every
// line it receives; the end of the input stops it.
import 'dart:convert';
import 'dart:io';

import 'package:minesync_hub/minesync_hub.dart';

Future<void> main(List<String> args) async {
  final hub = await Hub.start(
    HubConfig(
      dataDir: args.single,
      address: InternetAddress.loopbackIPv4,
      port: 0,
      admins: const ['alice'],
    ),
    resolver: StaticResolver({'127.0.0.1': const Identity('a1a1a1a1a1', 'alice')}),
    disk: (_) => (free: 100 << 30, total: 200 << 30),
    // real clients never declare a blob above chunkMax: the cap is lifted to
    // test the streaming on its own
    options: const StoreOptions(maintenanceDelay: Duration(days: 1), blobMax: 1 << 30),
    log: stderr.writeln,
  );
  stdout.writeln(hub.port);
  await for (final _ in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    stdout.writeln(ProcessInfo.maxRss);
  }
  await hub.close();
  exit(0);
}
