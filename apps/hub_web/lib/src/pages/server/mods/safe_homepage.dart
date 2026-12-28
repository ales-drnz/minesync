// Which sites declared by a mod or a modpack can be opened.

/// A mod's site if it is a valid http/https URL (B-META-05: the hub already
/// filters them, here it is rechecked before opening it).
Uri? safeHomepage(String? raw) {
  if (raw == null) return null;
  final u = Uri.tryParse(raw.trim());
  if (u == null || !u.hasAuthority || u.host.isEmpty) return null;
  return u.scheme == 'http' || u.scheme == 'https' ? u : null;
}
