// Languages, and how one is recognised.

/// Supported languages.
enum Lang { it, en }

/// Recognizes a language from a locale string (`it`, `it_IT.UTF-8`, `it-IT`,
/// `IT`, `it_CH@euro`, `en_US`...) or from a list separated by commas or
/// colons (the first supported one wins). `C`, `POSIX` and unsupported
/// languages give null.
Lang? parseLang(String? s) {
  if (s == null) return null;
  for (final raw in s.split(RegExp('[,:]'))) {
    final part = raw.trim();
    if (part.contains(';q=0') && !part.contains(';q=0.')) continue;
    final code = part.split(RegExp('[-_.@;]')).first.toLowerCase();
    for (final l in Lang.values) {
      if (l.name == code) return l;
    }
  }
  return null;
}

/// Language from the system environment variables (LC_ALL, LC_MESSAGES,
/// LANGUAGE, LANG), with [fallback] if none is recognized.
Lang langFromEnv(Map<String, String> env, {Lang fallback = Lang.en}) {
  for (final k in ['MINESYNC_LANG', 'LC_ALL', 'LC_MESSAGES', 'LANGUAGE', 'LANG']) {
    final l = parseLang(env[k]);
    if (l != null) return l;
  }
  return fallback;
}
