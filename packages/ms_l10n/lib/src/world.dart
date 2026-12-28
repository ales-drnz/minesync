// What a server runs: Minecraft version, loader, mods. Always in this order.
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
  List<String> facts({required Profile profile, String? minecraft, String? loader, int mods = 0}) =>
      profile == Profile.generic
      ? [genericFolder]
      : [
          this.minecraft(minecraft),
          if (loader != null) this.loader(loader),
          if (mods > 0) this.mods(mods),
        ];
}

final class _It extends WorldStrings {
  const _It();
  @override
  String get genericFolder => 'Cartella generica';
  @override
  String mods(int n) => '$n mod';
}

final class _En extends WorldStrings {
  const _En();
  @override
  String get genericFolder => 'Generic folder';
  @override
  String mods(int n) => n == 1 ? '1 mod' : '$n mods';
}
