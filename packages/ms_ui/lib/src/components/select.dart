// One of many values.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import '../shape/pixel_grid.dart';
import '../theme.dart';
import 'field.dart';
import 'menu.dart';
import 'pressable.dart';

/// One option of an [MsSelect].
@immutable
final class MsSelectOption<T> {
  const MsSelectOption({required this.value, required this.label, this.enabled = true});

  final T value;
  final String label;
  final bool enabled;
}

/// A field that opens a list of options, with the same [label], [help],
/// [error] and [actions] as `MsTextInput`.
///
/// Enter, Space, Up and Down open it; in the list the keys are those of
/// `MsMenu`. Disabled when [onChanged] is null.
class MsSelect<T> extends StatefulWidget {
  const MsSelect({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.label,
    this.semanticLabel,
    this.placeholder,
    this.help,
    this.error,
    this.actions = const [],
    this.width,
    this.focusNode,
    this.autofocus = false,
    this.forcedStates,
  }) : assert(label != null || semanticLabel != null, 'a field needs a name');

  final List<MsSelectOption<T>> options;
  final T? value;
  final ValueChanged<T>? onChanged;
  final String? label;
  final String? semanticLabel;

  /// Shown when [value] is none of the options.
  final String? placeholder;
  final String? help;
  final String? error;
  final List<Widget> actions;

  /// In dp; all the width there is without it.
  final double? width;
  final FocusNode? focusNode;
  final bool autofocus;
  final MsStates? forcedStates;

  @override
  State<MsSelect<T>> createState() => _MsSelectState<T>();
}

class _MsSelectState<T> extends State<MsSelect<T>> {
  static const _keys = <ShortcutActivator, Intent>{
    ...msPressShortcuts,
    SingleActivator(LogicalKeyboardKey.arrowDown): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.arrowUp): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.arrowDown, alt: true): ActivateIntent(),
  };

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    final enabled = widget.onChanged != null;
    final at = widget.options.indexWhere((o) => o.value == widget.value);
    final text = at >= 0 ? widget.options[at].label : widget.placeholder ?? '';
    final name = widget.semanticLabel ?? widget.label;
    // the menu is as wide as the slot, so the anchor is only that
    Widget slot = MsMenuAnchor(
      focusNode: widget.focusNode,
      semanticLabel: name,
      items: [
        for (final (i, o) in widget.options.indexed)
          MsMenuItem(
            label: o.label,
            selected: i == at,
            onSelected: o.enabled ? () => widget.onChanged?.call(o.value) : null,
          ),
      ],
      builder: (context, open, focus, toggle) => MergeSemantics(
        child: Semantics(
          button: true,
          enabled: enabled,
          expanded: open,
          label: name,
          value: text,
          child: MsPressable(
            enabled: enabled,
            onPressed: toggle,
            focusNode: focus,
            autofocus: widget.autofocus,
            forced: widget.forcedStates,
            shortcuts: _keys,
            builder: (context, s) => ExcludeSemantics(
              child: MsFieldFrame(
                enabled: true,
                hovered: s.hovered,
                focused: s.focused || open,
                failed: widget.error != null,
                trailingIcon: MsIcons.chevDown,
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MsTheme.textOf(
                    context,
                    MsTextRole.body,
                    color: at >= 0 ? c.onSurface : c.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (widget.width != null) slot = SizedBox(width: g.d(widget.width!), child: slot);
    if (!enabled) slot = Opacity(opacity: .38, child: slot);
    return MsFieldNotes(
      label: widget.label,
      help: widget.help,
      error: widget.error,
      stretch: widget.width == null,
      child: widget.actions.isEmpty
          ? slot
          : Row(
              mainAxisSize: widget.width == null ? MainAxisSize.max : MainAxisSize.min,
              spacing: g.d(8),
              children: [
                if (widget.width == null) Expanded(child: slot) else slot,
                ...widget.actions,
              ],
            ),
    );
  }
}
