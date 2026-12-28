// What the Mods page reads from its controller: phases, search results, the
// apply in progress, the installation for the players.

import 'package:flutter/foundation.dart';
import 'package:ms_modpack/ms_modpack.dart';

/// Where the pack reading stands.
enum PackPhase {
  /// Not read yet.
  idle,
  loading,

  /// The server has no folder on this PC.
  noFolder,

  /// No pack and Minecraft version or loader not recognizable.
  noVersion,

  /// Recognizing the jars on Modrinth in progress.
  recognizing,
  ready,

  /// Reading failed ([ModpackController.loadError]).
  error,
}

/// A Modrinth search result.
@immutable
final class SearchHitView {
  const SearchHitView(
    this.hit, {
    required this.fits,
    this.loaders = const [],
    this.installed = false,
  });

  final MrSearchHit hit;

  /// Runs on the server's Minecraft version and loader.
  final bool fits;

  /// Loaders it exists for (to explain why it does not fit).
  final List<String> loaders;
  final bool installed;
}

/// Outcome of applying the changes.
sealed class ApplyState {
  const ApplyState();
}

final class ApplyIdle extends ApplyState {
  const ApplyIdle();
}

/// Waiting for the server to become free.
final class ApplyQueued extends ApplyState {
  const ApplyQueued();
}

final class Applying extends ApplyState {
  const Applying(this.step, {this.done = 0, this.total = 0, this.current});

  /// `pull`, `install`, `download`, `push`.
  final String step;
  final int done;
  final int total;

  /// Mods being downloaded.
  final String? current;
}

final class ApplyDone extends ApplyState {
  const ApplyDone(this.n);

  /// Generation created (null if there was nothing to upload).
  final int? n;
}

final class ApplyFailed extends ApplyState {
  const ApplyFailed(this.reason, [this.error, this.mods = const []]);

  /// `locked`, `lock` (the hub lock could not be taken), `pull`, `java`,
  /// `install`, `unavailable`, `download`, `modrinth`, `push`.
  final String reason;
  final Object? error;

  /// Mods that cannot be installed (`unavailable`).
  final List<PackMod> mods;
}

/// Where the players' package is ready on this PC.
@immutable
final class ClientInstall {
  const ClientInstall({required this.target, required this.n, this.path});

  /// `prism`, `launcher` or `file`.
  final String target;

  /// Generation it was prepared from.
  final int n;

  /// Exported file or game folder.
  final String? path;

  Map<String, Object?> toJson() => {'target': target, 'n': n, 'path': ?path};

  static ClientInstall? fromJson(Object? j) {
    if (j is! Map<String, Object?>) return null;
    final t = j['target'], n = j['n'];
    if (t is! String || n is! int) return null;
    return ClientInstall(target: t, n: n, path: j['path'] as String?);
  }
}
