// What the pieces need from the app they are in: texts and time.
import 'package:flutter/widgets.dart';
import 'package:ms_l10n/ui.dart';
import 'package:ms_ui/ms_ui.dart';

/// The texts and the time of the pieces of this package.
class ViewsScope extends InheritedWidget {
  const ViewsScope({
    super.key,
    required this.strings,
    required this.now,
    required this.localTime,
    required super.child,
  });

  /// The texts of the app, in its language.
  final UiStrings strings;

  /// The time of this device, corrected as [localTime].
  final DateTime Function() now;

  /// A time of the hub, in ms, on the clock of this device.
  final DateTime Function(int ms) localTime;

  static ViewsScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<ViewsScope>();
    assert(scope != null, 'a ViewsScope above the Navigator is needed');
    return scope!;
  }

  /// How long ago [ms] was, as a duration: "34 min".
  String since(int ms) => strings.fmt.duration(now().difference(localTime(ms)));

  /// How long ago [ms] was, as a sentence: "4 min ago".
  String ago(int ms) => strings.fmt.ago(localTime(ms), now());

  /// When [ms] was: "today 17:15", "yesterday 22:10".
  String when(int ms) => strings.fmt.when(localTime(ms), now());

  /// The time of day of [ms], with the day if it is not today, and how long ago
  /// only if it is.
  ({String at, String? ago}) clock(int ms) {
    final t = localTime(ms);
    final n = now();
    return (
      at: strings.fmt.clockOn(t, n),
      ago: strings.fmt.otherDay(t, n) ? null : strings.fmt.ago(t, n),
    );
  }

  @override
  bool updateShouldNotify(ViewsScope old) => old.strings.lang != strings.lang;
}

extension ViewsContext on BuildContext {
  ViewsScope get views => ViewsScope.of(this);
}

/// The pieces of a text of `ms_l10n`, for `MsText.rich`.
List<MsSpan> richSpans(Rich parts) => [
  for (final (text, strong) in parts) MsSpan(text, strong: strong),
];
