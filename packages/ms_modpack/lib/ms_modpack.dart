/// MineSync modpack: the `minesync-pack.json` file, the Modrinth API v2
/// client (with injected transport), the `.mrpack` format, the resolver and
/// the install plans. Pure Dart, usable on the web too; files, real HTTP and
/// server installers live in `io.dart`.
library;

export 'package:ms_protocol/ms_protocol.dart' show ClientPack, Loader, PackMissingMod;
export 'package:ms_protocol/shared.dart' show packFileName;

export 'src/catalog_loader.dart';
export 'src/description_text.dart';
export 'src/http.dart';
export 'src/install_plan.dart';
export 'src/links.dart';
export 'src/modrinth.dart';
export 'src/modrinth_models.dart';
export 'src/mrpack.dart';
export 'src/pack.dart';
export 'src/resolver.dart';
export 'src/server_split.dart';
