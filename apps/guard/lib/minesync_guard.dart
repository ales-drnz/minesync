/// Supervision of the Minecraft server: the server starts under the guard
/// (`bin/minesync_guard.dart`) and never outlives the app. This library is
/// the app side: [GuardClient] starts the guard and talks to it.
library;

export 'src/client.dart';
export 'src/pid_file.dart';
