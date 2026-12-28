// What a server runs: Minecraft version, loader, mods, always in this order; and
// the words for one mod.
import 'package:ms_protocol/ms_protocol.dart';

import 'lang.dart';

abstract final class WorldStrings {
  const WorldStrings();

  static WorldStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  String get genericFolder;

  /// Kind of server.
  String profile(Profile p) => p == Profile.generic ? genericFolder : minecraft(null);
  String mods(int n);

  /// Where a mod is needed, by the name of its side: null when on both, which
  /// goes without saying, or for one unknown to this version. In the middle of a
  /// line; [serverOnly] and [playersOnly] are for a chip.
  String? side(String? side) => switch (side) {
    'server' => serverOnly.toLowerCase(),
    'client' => playersOnly.toLowerCase(),
    _ => null,
  };
  String get serverOnly;
  String get playersOnly;

  /// In the middle of a line.
  String get modOff;

  /// Minecraft 1.21.1, or just «Minecraft» while the version is unknown.
  String minecraft(String? version) => version == null ? 'Minecraft' : 'Minecraft $version';

  /// Fabric 0.16.9. [name] is the name of a [Loader]; one unknown to this
  /// version is shown as it is.
  String loader(String name, [String? version]) => [
    switch (Loader.values.asNameMap()[name]) {
      Loader.vanilla => 'Vanilla',
      Loader.fabric => 'Fabric',
      Loader.quilt => 'Quilt',
      Loader.forge => 'Forge',
      Loader.neoforge => 'NeoForge',
      Loader.paper => 'Paper',
      null => name,
    },
    ?version,
  ].join(' ');

  /// The facts of a server to show in a row: Minecraft, loader, mods.
  List<String> facts({
    required Profile profile,
    String? minecraft,
    String? loader,
    String? loaderVersion,
    int mods = 0,
  }) => profile == Profile.generic
      ? [genericFolder]
      : [
          this.minecraft(minecraft),
          if (loader != null) this.loader(loader, loaderVersion),
          if (mods > 0) this.mods(mods),
        ];
}

final class _It extends WorldStrings {
  const _It();
  @override
  String get genericFolder => 'Cartella generica';
  @override
  String mods(int n) => '$n mod';
  @override
  String get serverOnly => 'Solo server';
  @override
  String get playersOnly => 'Solo giocatori';
  @override
  String get modOff => 'disattivata';
}

final class _En extends WorldStrings {
  const _En();
  @override
  String get genericFolder => 'Generic folder';
  @override
  String mods(int n) => n == 1 ? '1 mod' : '$n mods';
  @override
  String get serverOnly => 'Server only';
  @override
  String get playersOnly => 'Players only';
  @override
  String get modOff => 'disabled';
}
