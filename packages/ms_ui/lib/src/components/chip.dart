// Small words: a fact in a chip, a pattern, the state of something.
import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import '../shape/pixel_grid.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';
import 'pressable.dart';

enum MsChipTone { plain, good, warning }

/// One fact in a word: "Current", "1 damaged file". Never a control.
///
/// [MsChip.pattern] is a pattern of files in mono: with a padlock where it is
/// fixed, with a button to remove it where it is one's own. There can be many
/// of them, so they are quiet: a fixed one has no colour of its own.
class MsChip extends StatelessWidget {
  const MsChip(this.label, {super.key, this.tone = MsChipTone.plain, this.icon})
    : _pattern = false,
      onRemove = null,
      removeLabel = null;

  const MsChip.pattern(this.label, {super.key, this.onRemove, this.removeLabel})
    : assert(onRemove == null || removeLabel != null, 'the button needs a name'),
      _pattern = true,
      tone = MsChipTone.plain,
      icon = null;

  final String label;
  final MsChipTone tone;
  final MsIconData? icon;
  final VoidCallback? onRemove;

  /// Name of the button: "Remove bluemap/**".
  final String? removeLabel;
  final bool _pattern;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    final own = onRemove != null;
    final (bg, ink) = switch (tone) {
      _ when _pattern && !own => (null, MsSurfaceScope.secondaryOf(context)),
      MsChipTone.good => (c.freeContainer, c.onFreeContainer),
      MsChipTone.warning => (c.staleContainer, c.onStaleContainer),
      // where rows are on -highest already
      MsChipTone.plain => (
        MsDialogArea.of(context) ? c.surfaceContainer : c.surfaceContainerHighest,
        c.onSurface,
      ),
    };
    final side = MsTheme.touchOf(context) && own ? 48.0 : 32.0;
    final text = Text(
      label,
      style: MsTheme.textOf(context, _pattern ? MsTextRole.mono : MsTextRole.labelS, color: ink),
    );
    return MsSurface(
      color: bg,
      ink: ink,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: g.d(_pattern ? side : 24)),
        child: Padding(
          padding: EdgeInsets.only(
            left: g.d(_pattern ? 12 : 8),
            right: own ? 0 : g.d(_pattern ? 12 : 8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: g.d(_pattern ? 8 : 4),
            children: [
              if (_pattern && !own)
                const MsIcon(MsIcons.lock, size: 16)
              else if (icon != null)
                MsIcon(icon!, size: 16),
              Flexible(child: text),
              if (own)
                MergeSemantics(
                  child: Semantics(
                    button: true,
                    label: removeLabel,
                    child: MsPressable(
                      onPressed: onRemove,
                      builder: (context, s) => MsSurface(
                        corners: MsCorners.all(s.hovered ? 1 : 0),
                        color: s.focused ? bg : null,
                        ink: s.hovered || s.focused ? ink : c.onSurfaceVariant,
                        overlay: s.overlay,
                        focused: s.focused,
                        child: SizedBox.square(
                          dimension: g.d(side),
                          child: const Center(child: MsIcon(MsIcons.x, size: 16)),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Marks what is inside a dialog, where rows and buttons are already on
/// `surface-container-highest`. `MsDialog` contains one.
class MsDialogArea extends InheritedWidget {
  const MsDialogArea({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MsDialogArea>() != null;

  @override
  bool updateShouldNotify(MsDialogArea old) => false;
}

/// The state of something, icon and word on its solid colour: never the colour
/// alone. Always in one line: smaller where there is no room at all.
class MsStateMark extends StatelessWidget {
  const MsStateMark({super.key, required this.icon, required this.label, required this.tone});

  final MsIconData icon;
  final String label;
  final MsTone tone;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final t = MsSlabColors.of(MsTheme.colorsOf(context), tone);
    return MsSurface(
      corners: const MsCorners.all(1),
      color: t.accent,
      ink: t.onAccent,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: g.d(32)),
        child: Padding(
          padding: EdgeInsets.only(left: g.d(8), right: g.d(12)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: g.d(8),
            children: [
              MsIcon(icon, size: 16),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    softWrap: false,
                    style: MsTheme.textOf(context, MsTextRole.label),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
