// One of a few values.
import 'dart:ui' show SemanticsRole;

import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import 'group.dart';
import 'pressable.dart';

/// One value of an [MsSegmented].
@immutable
final class MsSegment<T> {
  const MsSegment({
    required this.value,
    required this.label,
    this.count,
    this.icon,
    this.semanticLabel,
    this.enabled = true,
  });

  final T value;
  final String label;

  /// How many there are, after the label.
  final String? count;
  final MsIconData? icon;
  final String? semanticLabel;
  final bool enabled;
}

/// One of two to six values: filters and settings.
///
/// The group is one stop for the keyboard; the arrows, Home and End choose.
/// Disabled when [onChanged] is null. Where the pieces do not fit in one row
/// they go on more rows, all of the same width; [expand] fills the width also
/// where they fit.
class MsSegmented<T> extends StatelessWidget {
  const MsSegmented({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
    this.expand = false,
    this.forcedStates = const {},
  });

  final List<MsSegment<T>> segments;
  final T? value;
  final ValueChanged<T>? onChanged;

  /// What is being chosen.
  final String semanticLabel;
  final bool expand;

  /// By index, for galleries.
  final Map<int, MsStates> forcedStates;

  @override
  Widget build(BuildContext context) => MsGroupBar(
    role: SemanticsRole.radioGroup,
    semanticLabel: semanticLabel,
    items: [
      for (final s in segments)
        MsGroupItem(
          label: s.label,
          count: s.count,
          icon: s.icon,
          semanticLabel: s.semanticLabel,
          enabled: s.enabled,
        ),
    ],
    selected: segments.indexWhere((s) => s.value == value),
    onSelect: (i) => onChanged?.call(segments[i].value),
    enabled: onChanged != null,
    expand: expand,
    forced: forcedStates,
    itemSemantics: (i, selected, label, child) => MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        enabled: onChanged != null && segments[i].enabled,
        label: label,
        child: child,
      ),
    ),
  );
}
