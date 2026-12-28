// Index of the screens and choice of the screen for the current route.
import 'package:flutter/widgets.dart';

import '../state/app_state.dart';
import 'first_run.dart';
import 'history/history_screen.dart';
import 'home/home_screen.dart';
import 'modpack/modpack_screen.dart';
import 'new_server/new_server_screen.dart';
import 'server/server_screen.dart';
import 'session/session_screen.dart';
import 'settings.dart';

/// The content screen for [r] (first run takes up the whole window).
Widget screenFor(AppRoute r) => switch (r) {
  FirstRunRoute() => const FirstRunScreen(),
  HomeRoute() => const HomeScreen(),
  ServerRoute(:final space) || SessionRoute(:final space) => ServerOrSession(space: space),
  HistoryRoute(:final space) => HistoryScreen(space: space),
  ModpackRoute(:final space, :final client) => ModpackScreen(space: space, client: client),
  NewServerRoute() => const NewServerScreen(),
  SettingsRoute() => const SettingsScreen(),
};

/// A server's page: the session when it is hosted from this PC, otherwise the
/// overview (no empty «Session» tab).
class ServerOrSession extends StatelessWidget {
  const ServerOrSession({super.key, required this.space});
  final String space;

  @override
  Widget build(BuildContext context) {
    final s = AppStateScope.of(context).session;
    return s != null && s.space == space ? SessionScreen(space: space) : ServerScreen(space: space);
  }
}
