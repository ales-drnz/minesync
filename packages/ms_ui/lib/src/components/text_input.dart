// One line of text.
import 'dart:ui' show SemanticsValidationResult;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import '../shape/pixel_grid.dart';
import '../theme.dart';
import 'field.dart';
import 'pressable.dart';
import 'text.dart';

/// A text field with everything around it: [label] above, [help] or [error]
/// below, [actions] at its right (a reset, a browse button).
///
/// It takes the width there is, or [width] dp with a [unit] after it for a
/// number. The name for a screen reader is [semanticLabel], or [label].
class MsTextInput extends StatefulWidget {
  const MsTextInput({
    super.key,
    this.controller,
    this.focusNode,
    this.label,
    this.semanticLabel,
    this.placeholder,
    this.help,
    this.error,
    this.failed = false,
    this.counter,
    this.icon,
    this.actions = const [],
    this.width,
    this.unit,
    this.mono = false,
    this.enabled = true,
    this.obscure = false,
    this.autofocus = false,
    this.maxLength,
    this.keyboardType,
    this.inputFormatters = const [],
    this.onChanged,
    this.onSubmitted,
    this.forcedStates,
  }) : assert(
         label != null || semanticLabel != null || placeholder != null,
         'a field needs a name',
       );

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? label;
  final String? semanticLabel;

  /// Shown while it is empty; also its name if there is no other.
  final String? placeholder;
  final String? help;

  /// Instead of [help], in red with an icon.
  final String? error;

  /// The look of an error, when the words are elsewhere.
  final bool failed;

  /// At the end of the label: "7 / 40".
  final String? counter;
  final MsIconData? icon;
  final List<Widget> actions;

  /// In dp; 88 for a number.
  final double? width;
  final String? unit;

  /// A path, a version, a command.
  final bool mono;
  final bool enabled;
  final bool obscure;
  final bool autofocus;
  final int? maxLength;
  final TextInputType? keyboardType;
  final List<TextInputFormatter> inputFormatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final MsStates? forcedStates;

  @override
  State<MsTextInput> createState() => _MsTextInputState();
}

class _MsTextInputState extends State<MsTextInput> {
  TextEditingController? _ownText;
  FocusNode? _ownFocus;
  bool _hover = false;

  TextEditingController get _text => widget.controller ?? (_ownText ??= TextEditingController());
  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode(debugLabel: 'MsTextInput'));

  @override
  void dispose() {
    _ownText?.dispose();
    _ownFocus?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    final enabled = widget.enabled;
    final bad = widget.failed || widget.error != null;
    final role = widget.mono ? MsTextRole.mono : MsTextRole.body;
    final style = MsTheme.textOf(context, role, color: c.onSurface);
    final name = widget.semanticLabel ?? widget.label ?? widget.placeholder;
    final slot = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      descendantsAreFocusable: enabled,
      child: Semantics(
        label: name,
        validationResult: bad ? SemanticsValidationResult.invalid : SemanticsValidationResult.none,
        child: ListenableBuilder(
          listenable: _text,
          builder: (context, field) {
            final hint = widget.placeholder != null && _text.text.isEmpty;
            return Semantics(
              hint: hint && widget.placeholder != name ? widget.placeholder : null,
              child: Stack(
                alignment: AlignmentDirectional.centerStart,
                children: [
                  if (hint)
                    ExcludeSemantics(
                      child: Text(
                        widget.placeholder!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.copyWith(color: c.onSurfaceVariant),
                      ),
                    ),
                  field!,
                ],
              ),
            );
          },
          child: EditableText(
            controller: _text,
            focusNode: _focus,
            readOnly: !enabled,
            autofocus: widget.autofocus,
            obscureText: widget.obscure,
            style: style,
            cursorColor: c.onSurface,
            cursorWidth: g.line(2),
            backgroundCursorColor: c.onSurfaceVariant,
            selectionColor: c.secondaryContainer,
            keyboardType: widget.keyboardType,
            inputFormatters: [
              ...widget.inputFormatters,
              if (widget.maxLength != null) LengthLimitingTextInputFormatter(widget.maxLength),
            ],
            onChanged: widget.onChanged,
            onSubmitted: widget.onSubmitted,
          ),
        ),
      ),
    );
    Widget box = MouseRegion(
      cursor: enabled ? SystemMouseCursors.text : SystemMouseCursors.forbidden,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: TextFieldTapRegion(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? _focus.requestFocus : null,
          child: ListenableBuilder(
            listenable: _focus,
            builder: (context, slot) => MsFieldFrame(
              failed: bad,
              icon: widget.icon,
              enabled: enabled,
              hovered: enabled && (widget.forcedStates?.hovered ?? _hover),
              focused: enabled && (widget.forcedStates?.focused ?? _focus.hasFocus),
              child: slot!,
            ),
            child: slot,
          ),
        ),
      ),
    );
    final wide = widget.width == null;
    if (!wide) box = SizedBox(width: g.d(widget.width!), child: box);
    if (widget.unit != null || widget.actions.isNotEmpty) {
      box = Row(
        mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
        spacing: g.d(8),
        children: [
          if (wide) Expanded(child: box) else box,
          if (widget.unit != null)
            Flexible(
              child: ExcludeSemantics(child: MsText(widget.unit!, tone: MsTextTone.secondary)),
            ),
          ...widget.actions,
        ],
      );
    }
    return MsFieldNotes(
      label: widget.label,
      counter: widget.counter,
      help: widget.help,
      error: widget.error,
      stretch: wide,
      child: box,
    );
  }
}
