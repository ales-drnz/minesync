// Keyboard shortcuts of a screen.
import 'package:flutter/widgets.dart';

/// Keyboard shortcuts of a screen. A shortcut without a callback is off;
/// none fires while typing in a text field, so the letters reach the field.
class KeyShortcuts extends StatelessWidget {
  const KeyShortcuts({super.key, required this.bindings, required this.child});

  final Map<ShortcutActivator, VoidCallback?> bindings;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final entries = bindings.entries.toList();
    return Shortcuts(
      shortcuts: {for (var i = 0; i < entries.length; i++) entries[i].key: _KeyIntent(i)},
      child: Actions(
        actions: {
          _KeyIntent: _KeyAction([for (final e in entries) e.value]),
        },
        child: Focus(autofocus: true, child: child),
      ),
    );
  }
}

class _KeyIntent extends Intent {
  const _KeyIntent(this.index);
  final int index;
}

class _KeyAction extends Action<_KeyIntent> {
  _KeyAction(this.callbacks);
  final List<VoidCallback?> callbacks;

  @override
  bool isEnabled(_KeyIntent intent) =>
      callbacks[intent.index] != null &&
      FocusManager.instance.primaryFocus?.context?.widget is! EditableText;

  @override
  Object? invoke(_KeyIntent intent) {
    callbacks[intent.index]!();
    return null;
  }
}
