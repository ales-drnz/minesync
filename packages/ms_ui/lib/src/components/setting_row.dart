// A setting: what it is, and its control.
import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import '../layout/split_row.dart';
import '../shape/pixel_grid.dart';
import '../theme.dart';
import 'list_row.dart';
import 'text.dart';

/// A row of an `MsList` with [title], [description] and a [control].
///
/// The control is at the right, at most 280 dp wide unless [wideControl], and
/// goes below when less than 240 would be left for the text. [below] is a
/// second row, for the values of one's own.
class MsSettingRow extends StatelessWidget {
  const MsSettingRow({
    super.key,
    required this.title,
    this.description,
    this.control,
    this.value,
    this.icon,
    this.tone = MsTextTone.secondary,
    this.source,
    this.sourceLabel,
    this.below,
    this.wideControl = false,
  });

  final String title;
  final String? description;
  final Widget? control;

  /// The value now, before the control: a folder, a version.
  final String? value;
  final MsIconData? icon;

  /// Colour of [icon].
  final MsTextTone tone;

  /// Where a value that cannot be changed comes from, with a padlock.
  final String? source;

  /// What a screen reader says before [source].
  final String? sourceLabel;
  final Widget? below;

  /// The control may take more than 280 dp: a segmented group.
  final bool wideControl;

  @override
  Widget build(BuildContext context) => MsRowBox(
    child: Builder(
      builder: (context) {
        final g = PixelScope.of(context);
        final text = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MsText(title, role: MsTextRole.label),
            if (description != null) MsText(description!, tone: MsTextTone.secondary),
            if (source != null)
              Padding(
                padding: EdgeInsets.only(top: g.d(4)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: g.d(8),
                  children: [
                    MsIcon(
                      MsIcons.lock,
                      size: 16,
                      color: msToneColor(context, MsTextTone.secondary),
                    ),
                    Flexible(
                      child: MsText(
                        source!,
                        role: MsTextRole.mono,
                        tone: MsTextTone.secondary,
                        semanticsLabel: sourceLabel == null ? null : '$sourceLabel $source',
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
        // with little room the control goes below a value that fills the line
        final tight = MsTheme.phoneOf(context) || MediaQuery.textScalerOf(context).scale(10) > 13;
        final end = value == null && control == null
            ? null
            : ConstrainedBox(
                constraints: BoxConstraints(maxWidth: wideControl ? double.infinity : g.d(280)),
                child: tight
                    ? Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: g.d(16),
                        runSpacing: g.d(8),
                        children: [
                          if (value != null) MsText(value!, tone: MsTextTone.secondary),
                          ?control,
                        ],
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: g.d(16),
                        children: [
                          if (value != null)
                            Flexible(child: MsText(value!, tone: MsTextTone.secondary)),
                          if (control != null)
                            if (value == null) Flexible(child: control!) else control!,
                        ],
                      ),
              );
        return Row(
          spacing: g.d(16),
          children: [
            if (icon != null) MsIcon(icon!, color: msToneColor(context, tone)),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: g.d(12),
                children: [
                  if (end == null) text else MsSplitRow(start: text, end: end),
                  ?below,
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}
