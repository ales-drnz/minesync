// Redaction: before ending up in a file (and again before leaving the PC in
// "Copia dettagli" or in the bundle) tokens, passwords and the user's home
// folder are removed. Private IPs stay: they help to understand network
// problems (ZeroTier, LAN) and the developer already knows them.

/// Replacement text for a secret.
const redacted = '«redatto»';

final class Redactor {
  /// [home] is the home folder (replaced with `~`); [names] are other words
  /// to hide (e.g. the system user name), replaced with `<utente>`.
  Redactor({String? home, Iterable<String> names = const []})
    : _home = (home == null || home.length < 3) ? null : home,
      _names = [
        for (final n in names)
          if (n.trim().length >= 3)
            RegExp('\\b${RegExp.escape(n.trim())}\\b', caseSensitive: false),
      ];

  /// From the environment's home folder and user name.
  factory Redactor.fromEnv(Map<String, String> env) {
    final home = env['USERPROFILE'] ?? env['HOME'];
    final user = env['USERNAME'] ?? env['USER'];
    return Redactor(home: home, names: [?user]);
  }

  final String? _home;
  final List<RegExp> _names;

  static final _patterns = <(RegExp, String Function(Match))>[
    // Telegram bot URL: https://api.telegram.org/bot123:ABC/...
    (RegExp(r'bot\d{5,}:[A-Za-z0-9_-]{20,}'), (_) => 'bot$redacted'),
    // Authorization: Bearer xxx / Basic xxx
    (
      RegExp(r'(authorization\s*[:=]\s*)(bearer|basic)?\s*[^\s,;"]+', caseSensitive: false),
      (m) => '${m[1]}${m[2] == null ? '' : '${m[2]} '}$redacted',
    ),
    (RegExp(r'\bbearer\s+[A-Za-z0-9._~+/=-]{8,}', caseSensitive: false), (_) => 'Bearer $redacted'),
    // JWT
    (RegExp(r'\beyJ[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]{5,}'), (_) => redacted),
    // token=..., password: ..., "apiToken":"..." (JSON keys included)
    (
      RegExp(
        r'''(["']?\b[A-Za-z_]*(?:token|password|passwd|secret|apikey|api_key)["']?\s*[:=]\s*["']?)([^"'\s,;&}]+)''',
        caseSensitive: false,
      ),
      (m) => '${m[1]}$redacted',
    ),
  ];

  String call(String text) {
    var t = text;
    for (final (re, f) in _patterns) {
      t = t.replaceAllMapped(re, f);
    }
    final h = _home;
    if (h != null) {
      t = t.replaceAll(h, '~');
      // on Windows paths also arrive with forward slashes or in
      // lowercase (C:/Users/Nome, c:\users\nome)
      final alt = h.replaceAll('\\', '/');
      if (alt != h) t = t.replaceAll(alt, '~');
      t = t.replaceAll(RegExp(RegExp.escape(h), caseSensitive: false), '~');
    }
    for (final n in _names) {
      t = t.replaceAll(n, '<utente>');
    }
    return t;
  }
}
