// Checkbox and radio: the whole row is the target.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import '../shape/pixel_grid.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';
import 'list_row.dart';
import 'pressable.dart';
import 'text.dart';

/// The box of 24 of a checkbox or a radio: a frame of 4 when off.
class _Box extends StatelessWidget {
  const _Box({required this.on, required this.radio});

  final bool on;
  final bool radio;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    return MsSurface(
      corners: MsCorners.all(radio ? 2 : (on ? 1 : 0)),
      color: on ? c.primary : c.outline,
      ink: c.onPrimary,
      child: SizedBox.square(
        dimension: g.d(24),
        child: on
            ? Center(child: MsIcon(radio ? MsIcons.free : MsIcons.check, size: 16))
            : Padding(
                padding: EdgeInsets.all(g.d(4)),
                child: MsSurface(corners: MsCorners.all(radio ? 1 : 0), color: c.surface),
              ),
      ),
    );
  }
}

Widget _text(BuildContext context, String title, String? description, Widget? trailing) {
  final g = PixelScope.of(context);
  return ExcludeSemantics(
    child: Row(
      spacing: g.d(16),
      children: [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MsText(title, role: MsTextRole.label),
              if (description != null) MsText(description, tone: MsTextTone.secondary),
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// A choice on or off in a row of an `MsList`. Disabled when [onChanged] is
/// null.
class MsCheckbox extends StatelessWidget {
  const MsCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
    this.description,
    this.trailing,
    this.focusNode,
    this.autofocus = false,
    this.forcedStates,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String label;
  final String? description;

  /// A word or a figure at the right; not a control.
  final Widget? trailing;
  final FocusNode? focusNode;
  final bool autofocus;
  final MsStates? forcedStates;

  @override
  Widget build(BuildContext context) => MsRowBox(
    pressable: true,
    onPressed: onChanged == null ? null : () => onChanged!(!value),
    focusNode: focusNode,
    autofocus: autofocus,
    forcedStates: forcedStates,
    wrapSemantics: (child) => Semantics(
      checked: value,
      enabled: onChanged != null,
      label: [label, ?description].join(', '),
      child: child,
    ),
    child: Builder(
      builder: (context) => Row(
        spacing: PixelScope.of(context).d(16),
        children: [
          _Box(on: value, radio: false),
          Expanded(child: _text(context, label, description, trailing)),
        ],
      ),
    ),
  );
}

/// One value of an [MsRadioGroup].
@immutable
final class MsRadioOption<T> {
  const MsRadioOption({
    required this.value,
    required this.label,
    this.description,
    this.trailing,
    this.enabled = true,
  });

  final T value;
  final String label;
  final String? description;
  final Widget? trailing;
  final bool enabled;
}

/// One of a list of values, a row each; [columns] side by side.
///
/// One stop for the keyboard: the arrows choose and skip the disabled ones.
class MsRadioGroup<T> extends StatefulWidget {
  const MsRadioGroup({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
    this.columns = 1,
    this.forcedStates = const {},
  });

  final List<MsRadioOption<T>> options;
  final T? value;
  final ValueChanged<T>? onChanged;
  final String semanticLabel;
  final int columns;

  /// By index, for galleries.
  final Map<int, MsStates> forcedStates;

  @override
  State<MsRadioGroup<T>> createState() => _MsRadioGroupState<T>();
}

class _StepIntent extends Intent {
  const _StepIntent(this.by);

  final int by;
}

class _MsRadioGroupState<T> extends State<MsRadioGroup<T>> {
  final _nodes = <FocusNode>[];

  @override
  void dispose() {
    for (final n in _nodes) {
      n.dispose();
    }
    super.dispose();
  }

  void _move(int from, int by) {
    final n = widget.options.length;
    for (var k = 1; k <= n; k++) {
      final i = ((from + by * k) % n + n) % n;
      if (!widget.options[i].enabled) continue;
      widget.onChanged?.call(widget.options[i].value);
      _nodes[i].requestFocus();
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = widget.options;
    while (_nodes.length < options.length) {
      _nodes.add(FocusNode(debugLabel: 'MsRadio ${_nodes.length}'));
    }
    final at = options.indexWhere((o) => o.value == widget.value);
    final stop = at >= 0 && options[at].enabled ? at : options.indexWhere((o) => o.enabled);
    return MsList(
      semanticLabel: widget.semanticLabel,
      columns: widget.columns,
      children: [for (final (i, o) in options.indexed) _row(i, o, i == at, i == stop)],
    );
  }

  Widget _row(int i, MsRadioOption<T> o, bool on, bool stop) {
    final enabled = o.enabled && widget.onChanged != null;
    _nodes[i].skipTraversal = !stop;
    return MsRowBox(
      pressable: true,
      onPressed: enabled ? () => widget.onChanged!(o.value) : null,
      focusNode: _nodes[i],
      forcedStates: widget.forcedStates[i],
      shortcuts: const {
        ...msPressShortcuts,
        SingleActivator(LogicalKeyboardKey.arrowDown): _StepIntent(1),
        SingleActivator(LogicalKeyboardKey.arrowRight): _StepIntent(1),
        SingleActivator(LogicalKeyboardKey.arrowUp): _StepIntent(-1),
        SingleActivator(LogicalKeyboardKey.arrowLeft): _StepIntent(-1),
      },
      actions: {_StepIntent: CallbackAction<_StepIntent>(onInvoke: (m) => _move(i, m.by))},
      wrapSemantics: (child) => Semantics(
        inMutuallyExclusiveGroup: true,
        checked: on,
        enabled: enabled,
        label: [o.label, ?o.description].join(', '),
        child: child,
      ),
      child: Builder(
        builder: (context) => Row(
          spacing: PixelScope.of(context).d(16),
          children: [
            _Box(on: on, radio: true),
            Expanded(child: _text(context, o.label, o.description, o.trailing)),
          ],
        ),
      ),
    );
  }
}
