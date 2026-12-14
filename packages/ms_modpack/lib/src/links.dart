// External links that the app shows instead of acting on its own: Java to
// install (never downloaded automatically) and CurseForge mods to download
// by hand. CurseForge: only the model (no API client, which needs a key per
// app); a mod whose distribution is forbidden by the author is downloaded
// from its page and the file is pointed out.
import 'pack.dart';

/// Eclipse Temurin download page for Java major [major].
String temurinUrl(int major) =>
    major > 0 ? 'https://adoptium.net/temurin/releases/?version=$major' : 'https://adoptium.net/';

/// Page of a CurseForge Minecraft project from the slug.
String curseForgeProjectUrl(String slug) =>
    'https://www.curseforge.com/minecraft/mc-mods/${Uri.encodeComponent(slug)}';

/// The entry of a CurseForge mod whose file the admin downloaded by hand
/// from the page [pageUrl]: hash from the file, side chosen by the admin
/// (default server only), no URL (it never goes into the package: each
/// player downloads it from the same page).
PackMod curseForgeEntry(
  LocalFile f, {
  required String pageUrl,
  int? projectId,
  int? fileId,
  PackSide side = PackSide.server,
  bool optional = false,
  String? name,
  bool allowDistribution = false,
}) {
  final m = manualEntry(f, side: side, name: name);
  return m.copyWith(
    source: PackSource.curseforge,
    optional: optional,
    curseforge: CurseForgeRef(
      projectId: projectId,
      fileId: fileId,
      pageUrl: pageUrl,
      allowDistribution: allowDistribution,
    ),
  );
}
