// Hub startup: configuration from the environment, clean shutdown on
// SIGTERM and SIGINT. `hub healthcheck` checks an already running hub (for
// the Docker image's HEALTHCHECK, which has no shell).
import 'dart:async';
import 'dart:io';

import 'package:minesync_hub/minesync_hub.dart';
import 'package:ms_protocol/ms_protocol.dart' show minesyncVersion;

Future<void> main(List<String> args) async {
  // an async error escaping from a request or a timer must not shut the hub
  // down (and make it restart in a loop, with the disk full): write it to
  // the log with the stack and carry on
  await runZonedGuarded(() => _main(args), (e, st) {
    stderr.writeln('hub: unhandled error: $e\n$st');
  });
}

Future<void> _main(List<String> args) async {
  final HubConfig config;
  try {
    config = HubConfig.fromEnv(Platform.environment);
  } on FormatException catch (e) {
    stderr.writeln('hub: invalid configuration: ${e.message}');
    exit(2);
  }
  if (args.isNotEmpty) {
    if (args.length == 1 && args[0] == 'healthcheck') {
      final problem = await healthCheck(config);
      if (problem != null) stderr.writeln('hub: healthcheck: $problem');
      exit(problem == null ? 0 : 1);
    }
    stderr.writeln('usage: hub [healthcheck]');
    exit(64);
  }
  // data folder not writable: a clear message and exit with 78 (EX_CONFIG),
  // not a stack trace at every container restart
  final problem = dataDirProblem(config.dataDir);
  if (problem != null) {
    stderr.writeln(problem);
    exit(78);
  }
  final hub = await Hub.start(config);
  final extras = await _startExtras(hub);
  final stop = Completer<ProcessSignal>();
  final subs = [
    ProcessSignal.sigint.watch().listen((s) => stop.isCompleted ? null : stop.complete(s)),
    if (!Platform.isWindows)
      ProcessSignal.sigterm.watch().listen((s) => stop.isCompleted ? null : stop.complete(s)),
  ];
  // the message after the signal handlers: whoever reads it can already stop us
  stderr.writeln(
    'hub: MineSync $minesyncVersion listening on ${config.address.address}:${hub.port}, data in ${config.dataDir}',
  );
  final sig = await stop.future;
  stderr.writeln('hub: $sig, shutting down');
  for (final s in subs) {
    await s.cancel();
  }
  await extras.stop();
  await hub.close().timeout(const Duration(seconds: 10), onTimeout: () {});
  exit(0);
}

/// DNS and Telegram bot: they start only in the real hub process, not in
/// tests that start [Hub] on their own.
Future<({Future<void> Function() stop})> _startExtras(Hub hub) async {
  final cfg = hub.config, store = hub.store;
  DnsServer? dns;
  final bind = cfg.dnsBind;
  if (cfg.dnsZone != null && bind != null) {
    dns = DnsServer(
      zone: cfg.dnsZone!,
      lookup: lockLookup(store.peekSpace, (l) => l.isStale(store.clock, store.options.lockTtl)),
    );
    if (await dns.start(bind.$1, bind.$2)) {
      stderr.writeln('hub: DNS of zone ${dns.zone} on ${dns.status.addr}');
    }
    // state for GET /hub (dnsZone), the server names and «Admin › System»
    hub.dns
      ..running = dns.running
      ..zone = dns.zone
      ..addr = dns.status.addr
      ..error = dns.status.error;
  }
  final file = TelegramConfigFile('${cfg.dataDir}/telegram.json');
  final bot = TelegramBot(
    transport: HttpTelegramTransport(),
    clock: store.clock,
    spaces: store.listSpaces,
    events: hub.events.live,
    config: await file.load(),
    dnsZone: () => dns != null && dns.running ? dns.zone : null,
    hubLanguage: () => _botLanguage(store.settings.language),
    autosaveMinutes: (id) {
      try {
        return store.effectiveSettingsOf(id).sections.sessions.autosaveMinutes;
      } on Object {
        return null; // space just deleted
      }
    },
    publish: hub.events.publish,
    log: stderr.writeln,
  )..start();
  final routes = TelegramRoutes(
    bot: bot,
    file: file,
    clock: store.clock,
    spaceNames: () => {for (final s in store.listSpaces()) s.id: s.name},
    publish: hub.events.publish,
    onChanged: (who) => store.noteSettingsChange(who, 'telegram'),
  );
  hub.apiRoutes.add(routes.handle);
  return (
    stop: () async {
      await bot.stop();
      await dns?.stop();
    },
  );
}

/// Language of the bot messages: the one of «Admin › General»; "automatic"
/// follows the hub's system language.
String _botLanguage(String setting) => switch (setting) {
  'it' || 'en' => setting,
  _ => Platform.localeName.toLowerCase().startsWith('it') ? 'it' : 'en',
};
