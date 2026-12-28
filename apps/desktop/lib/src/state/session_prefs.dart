// Preferences of a session: upload limit and settings of the server on this PC.

/// Bandwidth limit mode for background saves.
enum UploadLimitMode { auto, percent, fixed, none }

/// Bandwidth limit from the preferences ('uploadLimit': {mode, percent,
/// kib}).
final class UploadLimit {
  const UploadLimit({this.mode = UploadLimitMode.auto, this.percent = 50, this.kib = 2048});

  factory UploadLimit.fromPrefs(Map<String, Object?> prefs) {
    final m = prefs['uploadLimit'];
    if (m is! Map) return const UploadLimit();
    return UploadLimit(
      mode: UploadLimitMode.values.asNameMap()[m['mode']] ?? UploadLimitMode.auto,
      percent: (m['percent'] as num?)?.toInt().clamp(10, 100) ?? 50,
      kib: (m['kib'] as num?)?.toInt().clamp(16, 1 << 20) ?? 2048,
    );
  }

  final UploadLimitMode mode;
  final int percent;
  final int kib;

  /// Share of the measured speed used in automatic mode.
  static const autoShare = 70;

  Map<String, Object?> toJson() => {'mode': mode.name, 'percent': percent, 'kib': kib};

  UploadLimit copyWith({UploadLimitMode? mode, int? percent, int? kib}) =>
      UploadLimit(mode: mode ?? this.mode, percent: percent ?? this.percent, kib: kib ?? this.kib);

  /// Bytes per second for the engine; 0 = no limit (also when the speed has
  /// not been measured yet).
  int bytesPerSecond(int? measured) => switch (mode) {
    UploadLimitMode.none => 0,
    UploadLimitMode.fixed => kib * 1024,
    UploadLimitMode.auto => measured == null ? 0 : measured * autoShare ~/ 100,
    UploadLimitMode.percent => measured == null ? 0 : measured * percent ~/ 100,
  };
}

/// Key of the measured upload speed (bytes/s).
const String measuredUploadPref = 'measuredUploadBps';

/// Local preferences of a server (`server.<id>.<key>`).
final class ServerPrefs {
  const ServerPrefs({this.xmxMiB, this.javaPath, this.autostop});

  factory ServerPrefs.fromPrefs(Map<String, Object?> prefs, String space) => ServerPrefs(
    xmxMiB: (prefs[key(space, 'xmx')] as num?)?.toInt(),
    javaPath: prefs[key(space, 'java')] as String?,
    autostop: prefs[key(space, 'autostop')] as bool?,
  );

  static String key(String space, String name) => 'server.$space.$name';

  /// -Xmx in MiB; null = the script's one.
  final int? xmxMiB;

  /// Java chosen by hand; null = automatic.
  final String? javaPath;

  /// Automatic shutdown when the server stays empty, chosen on this PC;
  /// null = as the hub says («Admin › Game sessions», or the server's rule).
  final bool? autostop;
}
