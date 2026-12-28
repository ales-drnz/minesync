// Sizes, speeds, durations, dates and numbers: the only place that writes them,
// so the app, the web hub and the CLI show the same values.
import 'lang.dart';

/// Text with bold parts: (text, bold).
typedef Rich = List<(String, bool)>;

abstract final class FormatStrings {
  const FormatStrings();

  static FormatStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  /// Decimal separator.
  String get _dec;

  /// Thousands separator.
  String get _thousands;

  /// Readable size: 4 KB, 38 MB, 3,4 GB.
  String size(int bytes) {
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var v = bytes.toDouble();
    var i = 0;
    while (v >= 1024 && i < units.length - 1) {
      v /= 1024;
      i++;
    }
    if (i == 0) return '$bytes B';
    final t = v < 10 ? v.toStringAsFixed(1) : v.toStringAsFixed(0);
    return '${t.replaceAll('.', _dec)} ${units[i]}';
  }

  /// Speed: 3,1 MB/s.
  String speed(double bytesPerSecond) => '${size(bytesPerSecond.round())}/s';

  /// Memory given to a server, from MB: 6 GB, 6,5 GB.
  String memory(int mb) {
    final gb = mb / 1024;
    return '${gb == gb.roundToDouble() ? gb.toInt() : decimal(gb)} GB';
  }

  /// Number with one decimal: 2,4.
  String decimal(double v) => v.toStringAsFixed(1).replaceAll('.', _dec);

  /// Whole number with the thousands separator: 1.842.
  String number(int n) {
    final d = n.abs().toString();
    final b = StringBuffer(n < 0 ? '−' : '');
    for (var i = 0; i < d.length; i++) {
      if (i > 0 && (d.length - i) % 3 == 0) b.write(_thousands);
      b.write(d[i]);
    }
    return b.toString();
  }

  /// Number of a version: #41.
  String gen(int n) => '#$n';

  /// List of names: "alice, bob e carol".
  String names(List<String> names) => names.length < 2
      ? names.join()
      : '${names.sublist(0, names.length - 1).join(', ')} $_and ${names.last}';

  /// The word before the last name of a list.
  String get _and;

  /// Whole percentage.
  String percent(double fraction) => '${(fraction * 100).floor()}%';

  /// Whole percentage with a space, as in sentences: "91 %".
  String percentSpaced(double fraction) => '${(fraction * 100).floor()} %';

  /// Short duration: 40 s, 4 min, 1 h 12 min.
  String duration(Duration d) {
    if (d.inSeconds < 60) return '${d.inSeconds.clamp(0, 59)} s';
    if (d.inMinutes < 60) return '${d.inMinutes} min';
    final m = d.inMinutes % 60;
    return m == 0 ? '${d.inHours} h' : '${d.inHours} h ${_two(m)} min';
  }

  /// Time left, for a transfer: 45 s, 5 min, 1 h 05 min.
  String timeLeft(Duration d) => d.inSeconds < 60
      ? '${d.inSeconds < 1 ? 1 : d.inSeconds} s'
      : d.inSeconds < 3600
      ? '${(d.inSeconds / 60).ceil()} min'
      : duration(d);

  /// Countdown: 04:09.
  String countdown(Duration d) {
    final s = d.inSeconds.clamp(0, 359999);
    return '${_two(s ~/ 60)}:${_two(s % 60)}';
  }

  /// Time of day: 18:42.
  String clock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

  /// Time of day with the seconds, for logs: 18:42:07.
  String clockSeconds(DateTime t) => '${clock(t)}:${_two(t.second)}';

  /// Time of day and how long ago: "18:42 (3 min fa)"; with the day alone if it
  /// is not today: "ieri 21:40".
  String clockAgo(DateTime t, DateTime now) =>
      otherDay(t, now) ? when(t, now) : '${clock(t)} (${ago(t, now)})';

  /// Time of day with the day if it is not today, to put after «alle» or
  /// «dalle»: "18:42", "18:42 di ieri", "18:42 di lunedì", "18:42 del 3 nov".
  String clockOn(DateTime t, DateTime now) {
    final d = _days(t, now);
    return d == 0 ? clock(t) : '${clock(t)} ${_onDay(t, d)}';
  }

  /// The day of [t] ([days] days ago, never 0) to append to a time.
  String _onDay(DateTime t, int days);

  /// True if [t] is a different day from that of [now].
  bool otherDay(DateTime t, DateTime now) => _days(t, now) != 0;

  /// How long ago, short: "12 min fa", "ieri 21:40", "lun 22:15", "3 nov".
  String ago(DateTime t, DateTime now);

  /// When, for lists: "oggi 18:37", "ieri 23:10", "lun 22:15", "3 nov 18:02".
  String when(DateTime t, DateTime now);

  /// When, in a sentence: "oggi alle 18:37", "ieri alle 23:10".
  String whenLong(DateTime t, DateTime now);

  /// Time for the activity log: the time if it is today, otherwise the day.
  String eventTime(DateTime t, DateTime now) {
    final days = _days(t, now);
    if (days == 0) return clock(t);
    return _day(t, now);
  }

  /// Short day: "ieri", "lun", "3 nov".
  String _day(DateTime t, DateTime now);

  /// Calendar days from [t] to [now]. Counted in UTC: in local time the night
  /// the clocks go forward has 23 hours, and yesterday would read as today.
  static int _days(DateTime t, DateTime now) => DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(t.year, t.month, t.day)).inDays;
}

String _two(int v) => v.toString().padLeft(2, '0');

final class _It extends FormatStrings {
  const _It();
  @override
  String get _dec => ',';
  @override
  String get _thousands => '.';
  @override
  String get _and => 'e';

  static const _wd = ['lun', 'mar', 'mer', 'gio', 'ven', 'sab', 'dom'];
  static const _mo = [
    'gen', 'feb', 'mar', 'apr', 'mag', 'giu', 'lug', 'ago', 'set', 'ott', 'nov', 'dic', //
  ];

  @override
  String _day(DateTime t, DateTime now) {
    final d = FormatStrings._days(t, now);
    if (d == 1) return 'ieri';
    if (d > 1 && d < 7) return _wd[t.weekday - 1];
    return '${t.day} ${_mo[t.month - 1]}';
  }

  static const _wdLong = [
    'lunedì', 'martedì', 'mercoledì', 'giovedì', 'venerdì', 'sabato', 'domenica', //
  ];

  @override
  String _onDay(DateTime t, int days) {
    if (days == 1) return 'di ieri';
    if (days > 1 && days < 7) return 'di ${_wdLong[t.weekday - 1]}';
    // dell'1, dell'8, dell'11
    final art = t.day == 1 || t.day == 8 || t.day == 11 ? "dell'" : 'del ';
    return '$art${t.day} ${_mo[t.month - 1]}';
  }

  @override
  String ago(DateTime t, DateTime now) {
    final diff = now.difference(t);
    if (diff.inMinutes < 1) return 'ora';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min fa';
    if (FormatStrings._days(t, now) == 0) return '${diff.inHours} h fa';
    return '${_day(t, now)} ${clock(t)}';
  }

  @override
  String when(DateTime t, DateTime now) =>
      FormatStrings._days(t, now) == 0 ? 'oggi ${clock(t)}' : '${_day(t, now)} ${clock(t)}';

  @override
  String whenLong(DateTime t, DateTime now) {
    final d = FormatStrings._days(t, now);
    if (d == 0) return 'oggi alle ${clock(t)}';
    if (d == 1) return 'ieri alle ${clock(t)}';
    return '${_day(t, now)} alle ${clock(t)}';
  }
}

final class _En extends FormatStrings {
  const _En();
  @override
  String get _dec => '.';
  @override
  String get _thousands => ',';
  @override
  String get _and => 'and';

  static const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _mo = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec', //
  ];

  @override
  String _day(DateTime t, DateTime now) {
    final d = FormatStrings._days(t, now);
    if (d == 1) return 'yesterday';
    if (d > 1 && d < 7) return _wd[t.weekday - 1];
    return '${t.day} ${_mo[t.month - 1]}';
  }

  static const _wdLong = [
    'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday', //
  ];

  @override
  String _onDay(DateTime t, int days) {
    if (days == 1) return 'yesterday';
    if (days > 1 && days < 7) return 'on ${_wdLong[t.weekday - 1]}';
    return 'on ${t.day} ${_mo[t.month - 1]}';
  }

  @override
  String ago(DateTime t, DateTime now) {
    final diff = now.difference(t);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
    if (FormatStrings._days(t, now) == 0) return '${diff.inHours} h ago';
    return '${_day(t, now)} ${clock(t)}';
  }

  @override
  String when(DateTime t, DateTime now) =>
      FormatStrings._days(t, now) == 0 ? 'today ${clock(t)}' : '${_day(t, now)} ${clock(t)}';

  @override
  String whenLong(DateTime t, DateTime now) {
    final d = FormatStrings._days(t, now);
    if (d == 0) return 'today at ${clock(t)}';
    if (d == 1) return 'yesterday at ${clock(t)}';
    return '${_day(t, now)} at ${clock(t)}';
  }
}
