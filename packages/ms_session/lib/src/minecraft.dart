// Link to the console recognition of ms_minecraft.
import 'package:ms_minecraft/ms_minecraft.dart';

import 'server_process.dart';

/// Session parser based on real console recognition (robust against chat,
/// /say and /me).
ServerFact? minecraftParse(String line) => switch (parseConsoleLine(line)) {
  ServerStarted() => const FactStarted(),
  PlayerJoined(:final name) => FactJoined(name),
  PlayerLeft(:final name) => FactLeft(name),
  SaveConfirmed() => const FactSaved(),
  ServerStopping() => const FactStopping(),
  _ => null,
};
