// Redazione: prima di finire in un file (e di nuovo prima di uscire dal PC
// in «Copia dettagli» o nel pacchetto) si tolgono token, password e la
// cartella personale dell'utente. Gli IP privati restano: servono per capire
// i problemi di rete (ZeroTier, LAN) e lo sviluppatore li conosce già.

/// Testo sostitutivo di un segreto.
const redacted = '«redatto»';

final class Redactor {
  /// [home] è la cartella personale (sostituita con `~`); [names] altre
  /// parole da nascondere (es. il nome utente del sistema), sostituite con
  /// `<utente>`.
  Redactor({String? home, Iterable<String> names = const []})
    : _home = (home == null || home.length < 3) ? null : home,
      _names = [
        for (final n in names)
          if (n.trim().length >= 3)
            RegExp('\\b${RegExp.escape(n.trim())}\\b', caseSensitive: false),
      ];

  /// Dalla cartella personale e dal nome utente dell'ambiente.
  factory Redactor.fromEnv(Map<String, String> env) {
    final home = env['USERPROFILE'] ?? env['HOME'];
    final user = env['USERNAME'] ?? env['USER'];
    return Redactor(home: home, names: [?user]);
  }

  final String? _home;
  final List<RegExp> _names;

  static final _patterns = <(RegExp, String Function(Match))>[
    // URL del bot Telegram: https://api.telegram.org/bot123:ABC/...
    (RegExp(r'bot\d{5,}:[A-Za-z0-9_-]{20,}'), (_) => 'bot$redacted'),
    // Authorization: Bearer xxx / Basic xxx
    (
      RegExp(r'(authorization\s*[:=]\s*)(bearer|basic)?\s*[^\s,;"]+', caseSensitive: false),
      (m) => '${m[1]}${m[2] == null ? '' : '${m[2]} '}$redacted',
    ),
    (RegExp(r'\bbearer\s+[A-Za-z0-9._~+/=-]{8,}', caseSensitive: false), (_) => 'Bearer $redacted'),
    // JWT
    (RegExp(r'\beyJ[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]{5,}'), (_) => redacted),
    // token=..., password: ..., "apiToken":"..." (chiavi JSON comprese)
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
      // su Windows i percorsi arrivano anche con le barre normali o in
      // minuscolo (C:/Users/Nome, c:\users\nome)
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
