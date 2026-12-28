// The pages of the app.

/// App screens.
sealed class AppRoute {
  const AppRoute();
}

final class FirstRunRoute extends AppRoute {
  const FirstRunRoute();
}

final class HomeRoute extends AppRoute {
  const HomeRoute();
}

final class ServerRoute extends AppRoute {
  const ServerRoute(this.space);
  final String space;
  @override
  bool operator ==(Object other) => other is ServerRoute && other.space == space;
  @override
  int get hashCode => space.hashCode;
}

final class SessionRoute extends AppRoute {
  const SessionRoute(this.space);
  final String space;
  @override
  bool operator ==(Object other) => other is SessionRoute && other.space == space;
  @override
  int get hashCode => space.hashCode;
}

final class HistoryRoute extends AppRoute {
  const HistoryRoute(this.space);
  final String space;
  @override
  bool operator ==(Object other) => other is HistoryRoute && other.space == space;
  @override
  int get hashCode => space.hashCode;
}

/// A server's Mod tab: [client] opens the players' pack.
final class ModpackRoute extends AppRoute {
  const ModpackRoute(this.space, {this.client = false});
  final String space;
  final bool client;
  @override
  bool operator ==(Object other) =>
      other is ModpackRoute && other.space == space && other.client == client;
  @override
  int get hashCode => Object.hash(space, client);
}

/// The «New server» flow (admin).
final class NewServerRoute extends AppRoute {
  const NewServerRoute();
}

final class SettingsRoute extends AppRoute {
  const SettingsRoute();
}
