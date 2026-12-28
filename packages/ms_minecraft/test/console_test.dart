import 'dart:convert';

import 'package:ms_minecraft/ms_minecraft.dart';
import 'package:test/test.dart';

void main() {
  // System lines must be recognized on all loaders; chat must never be able
  // to drive the session: writing "alice left the game" used to be enough
  // to empty the player list and trigger the automatic shutdown with the
  // server full.
  group('B-SESSION-11 join and leave', () {
    const systemLines = {
      '[22:20:14] [Server thread/INFO]: alice joined the game': PlayerJoined('alice'),
      '[22:23:33] [Server thread/INFO]: bob left the game': PlayerLeft('bob'),
      '[12:00:00] [Server thread/INFO] [minecraft/MinecraftServer]: Steve joined the game':
          PlayerJoined('Steve'),
      '[29Jan2024 12:00:00.123] [Server thread/INFO] [net.minecraft.server.MinecraftServer/]: '
          'alice left the game': PlayerLeft(
        'alice',
      ),
      '[Server thread/INFO]: Alex_99 left the game': PlayerLeft('Alex_99'),
      '[22:20:14] [Server thread/INFO]: .BedrockUser joined the game': PlayerJoined('.BedrockUser'),
      '[12:00:00 INFO]: alice joined the game': PlayerJoined('alice'),
      '[12:00:00] [Server thread/INFO]: bob joined the game\r': PlayerJoined('bob'),
      '\x1B[32m[12:00:00 INFO]: alice joined the game\x1B[0m': PlayerJoined('alice'),
    };
    for (final MapEntry(key: line, value: fact) in systemLines.entries) {
      test('recognizes ${jsonEncode(line)}', () {
        expect(parseConsoleLine(line), fact);
      });
    }

    const chat = [
      '[22:20:14] [Server thread/INFO]: <bob> alice left the game',
      "[22:20:14] [Server thread/INFO]: <bob> chi e' appena joined the game?",
      '[22:20:14] [Server thread/INFO]: [Not Secure] <bob> alice left the game',
      '[22:20:14] [Server thread/INFO]: <alice> bob joined the game',
      '[22:20:14] [Server thread/INFO]: [bob] alice left the game', // /say
      '[22:20:14] [Server thread/INFO]: * bob alice left the game', // /me
      '[22:20:14] [Server thread/INFO]: bob » alice left the game', // chat mod
      '[22:20:14] [Server thread/INFO]: bob: alice left the game',
      '[12:00:00 INFO]: [bob] alice left the game', // /say on Paper
      '[12:00:00] [Async Chat Thread - #0/INFO]: alice left the game',
      'alice left the game',
    ];
    for (final line in chat) {
      test('ignores chat ${jsonEncode(line)}', () {
        expect(parseConsoleLine(line), isNull);
      });
    }
  });

  group('B-SESSION-12 startup, save and shutdown only from system lines', () {
    test('the real lines', () {
      expect(
        parseConsoleLine('[12:00:00] [Server thread/INFO]: Done (41.402s)! For help, type "help"'),
        const ServerStarted(),
      );
      expect(
        parseConsoleLine(
          '[12:00:00] [Server thread/INFO] [minecraft/DedicatedServer]: '
          'Done (12.345s)! For help, type "help" or "?"',
        ),
        const ServerStarted(),
      );
      expect(
        parseConsoleLine('[12:00:00 INFO]: Done (8.1s)! For help, type "help"'),
        const ServerStarted(),
      );
      expect(
        parseConsoleLine(
          "[12:00:00] [Server thread/INFO]: Saving chunks for level 'ServerLevel[world]'/minecraft:overworld",
        ),
        const SavingStarted(),
      );
      expect(
        parseConsoleLine(
          '[12:00:00] [Server thread/INFO]: Saving the game (this may take a moment!)',
        ),
        const SavingStarted(),
      );
      expect(
        parseConsoleLine('[12:00:00] [Server thread/INFO]: Stopping server'),
        const ServerStopping(),
      );
      expect(
        parseConsoleLine('[12:00:00] [Server thread/INFO]: Stopping the server'),
        const ServerStopping(),
      );
      expect(
        parseConsoleLine('[12:00:00] [Server thread/INFO]: Saved the game'),
        const SaveConfirmed(),
      );
    });

    test('chat does not produce them', () {
      const forged = [
        '[12:00:00] [Server thread/INFO]: <bob> Saved the game',
        '[12:00:00] [Server thread/INFO]: <bob> Stopping server adesso',
        '[12:00:00] [Server thread/INFO]: <bob> Done (1.0s)!',
        '[12:00:00] [Server thread/INFO]: [bob] Done (1.0s)! For help, type "help"',
        '[12:00:00] [Server thread/INFO]: * bob Stopping server',
        '[12:00:00] [Server thread/INFO]: [bob] Stopping server',
        '[12:00:00] [Server thread/INFO]: Stopping server adesso',
        '[12:00:00] [Server thread/INFO]: [bob] Saving the game',
        'Done (1.0s)! For help, type "help"',
        'Stopping server',
      ];
      for (final l in forged) {
        expect(parseConsoleLine(l), isNull, reason: l);
      }
    });

    test('EULA not accepted', () {
      expect(parseConsoleLine('[12:00:00] [main/WARN]: Failed to load eula.txt'), isNull);
      expect(
        parseConsoleLine(
          '[12:00:00] [main/INFO]: You need to agree to the EULA in order to run the server. '
          'Go to eula.txt for more info.',
        ),
        const EulaRequired(),
      );
      expect(
        parseConsoleLine(
          '[12:00:00] [Server thread/INFO]: <bob> You need to agree to the EULA in order to run '
          'the server.',
        ),
        isNull,
      );
    });
  });

  // The save confirmation is recognized only as the EXACT body of an INFO
  // line of the server thread, in the real formats of the various servers.
  test('B-SESSION-13 save confirmation in the real formats', () {
    const genuine = [
      '[12:00:00] [Server thread/INFO]: Saved the game',
      '[12:00:00] [Server thread/INFO] [minecraft/MinecraftServer]: Saved the game',
      '[29Jan2024 12:00:00.123] [Server thread/INFO] [net.minecraft.server.MinecraftServer/]: '
          'Saved the game',
      '[12:00:00] [Server thread/INFO] (Minecraft) Saved the game',
      '[12:00:00 INFO]: Saved the game',
      '> [12:00:00 INFO]: Saved the game',
      '[12:00:00] [Server thread/INFO]: ThreadedAnvilChunkStorage: All dimensions are saved',
      '[12:00:00] [Server thread/INFO]: Saved the game\r',
    ];
    for (final l in genuine) {
      expect(parseConsoleLine(l), const SaveConfirmed(), reason: l);
    }
  });

  // A false "saved" used to start the snapshot while the world was still
  test('B-SESSION-14 save confirmation cannot be forged', () {
    const forged = [
      '[12:00:00] [Server thread/INFO]: * Steve Saved the game', // /me
      '[12:00:00] [Server thread/INFO]: [Steve] Saved the game', // /say
      '[12:00:00] [Server thread/INFO] [minecraft/MinecraftServer]: [Steve] Saved the game',
      '[12:00:00 INFO]: [Steve] Saved the game', // /say on Paper
      '[12:00:00] [Server thread/INFO]: Steve was slain by Zombie using [Saved the game]',
      '[12:00:00] [Server thread/INFO]: Steve » Saved the game', // chat mod
      '[12:00:00] [Server thread/INFO]: <Steve> Saved the game',
      '[12:00:00] [Server thread/INFO]: [Not Secure] <Steve> Saved the game',
      '[12:00:00] [Async Chat Thread - #0/INFO]: Saved the game', // other thread
      '[12:00:00] [Server thread/WARN]: Saved the game',
      'Saved the game',
      '[12:00:00] [Server thread/INFO]: Saved the game, just kidding',
      '[12:00:00] [Server thread/INFO]: [Steve] [Server thread/INFO]: Saved the game',
    ];
    for (final l in forged) {
      expect(parseConsoleLine(l), isNot(const SaveConfirmed()), reason: l);
    }
  });

  test('B-SESSION-16 long lines: truncateConsoleLine', () {
    expect(truncateConsoleLine('short'), 'short');
    final exact = 'x' * maxConsoleLine;
    expect(truncateConsoleLine(exact), exact);
    final long = truncateConsoleLine('y' * (maxConsoleLine * 3));
    expect(long.length, maxConsoleLine + truncatedMarker.length);
    expect(long, endsWith(truncatedMarker));
    // a surrogate pair straddling the limit is not split
    final emoji = '${'z' * (maxConsoleLine - 1)}😀tail';
    expect(truncateConsoleLine(emoji), '${'z' * (maxConsoleLine - 1)}$truncatedMarker');
  });
}
