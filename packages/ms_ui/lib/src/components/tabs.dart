// Sections of a page, or the pages of the hub.
import 'dart:ui' show SemanticsRole;

import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import 'group.dart';
import 'pressable.dart';

/// One tab of an [MsTabs].
@immutable
final class MsTab<T> {
  const MsTab({
    required this.value,
    required this.label,
    this.count,
    this.icon,
    this.enabled = true,
  });

  final T value;
  final String label;

  /// How many there are, after the label; not on a phone.
  final String? count;
  final MsIconData? icon;
  final bool enabled;
}

/// The sections of a server, or the main navigation of the hub.
///
/// One stop for the keyboard; Left, Right, Home and End choose and skip the
/// disabled ones. Where they do not fit they go on more rows. [value] can be
/// none of them: the page is elsewhere.
class MsTabs<T> extends StatelessWidget {
  const MsTabs({
    super.key,
    required this.tabs,
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
    this.forcedStates = const {},
  });

  final List<MsTab<T>> tabs;
  final T? value;
  final ValueChanged<T> onChanged;
  final String semanticLabel;

  /// By index, for galleries.
  final Map<int, MsStates> forcedStates;

  @override
  Widget build(BuildContext context) => MsGroupBar(
    role: SemanticsRole.tabBar,
    semanticLabel: semanticLabel,
    items: [
      for (final t in tabs)
        MsGroupItem(label: t.label, count: t.count, icon: t.icon, enabled: t.enabled),
    ],
    selected: tabs.indexWhere((t) => t.value == value),
    onSelect: (i) => onChanged(tabs[i].value),
    tabs: true,
    forced: forcedStates,
    itemSemantics: (i, selected, label, child) => MergeSemantics(
      child: Semantics(
        role: SemanticsRole.tab,
        selected: selected,
        enabled: tabs[i].enabled,
        label: label,
        child: child,
      ),
    ),
  );
}
