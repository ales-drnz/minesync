// Settings: language, colours and size of the interface.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';

/// [sizeKey] marks the row of the interface size, that [onSize] keeps still.
List<MsSettingRow> appearanceRows(
  BuildContext context,
  AppState app, {
  required Key sizeKey,
  required ValueChanged<int> onSize,
}) {
  final t = context.s.settings;
  final theme = app.theme;
  return [
    MsSettingRow(
      title: t.language,
      description: t.languageHint,
      wideControl: true,
      control: MsSegmented<String>(
        semanticLabel: t.language,
        value: app.config.lang ?? 'system',
        onChanged: (v) => app.setLang(parseLang(v)),
        segments: [
          MsSegment(value: 'it', label: t.italian),
          MsSegment(value: 'en', label: t.english),
          MsSegment(value: 'system', label: t.asSystem),
        ],
      ),
    ),
    MsSettingRow(
      title: t.theme,
      description: t.themeHint,
      wideControl: true,
      control: MsSegmented<String>(
        semanticLabel: t.theme,
        value: switch (app.config.prefs['theme']) {
          final String v when v == 'light' || v == 'system' => v,
          _ => 'dark',
        },
        onChanged: (v) => app.setPref('theme', v),
        segments: [
          MsSegment(value: 'dark', label: t.dark),
          MsSegment(value: 'light', label: t.light),
          MsSegment(value: 'system', label: t.asSystem),
        ],
      ),
    ),
    MsSettingRow(
      title: t.style,
      description: t.styleHint,
      below: LayoutBuilder(
        builder: (context, box) => MsList(
          // side by side only where no word of a sample breaks
          columns:
              box.maxWidth < PixelScope.of(context).d(MediaQuery.textScalerOf(context).scale(480))
              ? 1
              : 3,
          semanticLabel: t.style,
          children: [
            for (final (palette, name) in [
              (MsPalette.prato, t.prato),
              (MsPalette.abisso, t.abisso),
              (MsPalette.crimson, t.crimson),
            ])
              _PaletteSample(
                name: name,
                theme: theme.copyWith(palette: palette),
                chosen: palette == theme.palette,
                onPressed: () => app.setPref('palette', palette.name),
              ),
          ],
        ),
      ),
    ),
    // a menu and not a group: everything moves when the size changes, and the
    // next value would no longer be under the pointer
    MsSettingRow(
      key: sizeKey,
      title: t.size,
      description: t.sizeHint,
      control: MsSelect<int>(
        width: 136,
        semanticLabel: t.size,
        value: theme.sizeStep,
        onChanged: onSize,
        options: [
          for (var i = 0; i <= AppState.maxSizeStep; i++)
            MsSelectOption(value: i, label: context.s.fmt.percent(_scale(context, i))),
        ],
      ),
    ),
    MsSettingRow(
      title: t.motion,
      description: t.motionHint,
      control: MsSwitch(
        value: theme.reducedMotion,
        semanticLabel: t.motion,
        onChanged: (v) => app.setPref('reducedMotion', v),
      ),
    ),
  ];
}

/// Real size of interface size [step] on this screen: whole steps of the grid,
/// so on a scaled screen it is not always a multiple of 25 %.
double _scale(BuildContext context, int step) =>
    PixelGrid.forDpr(MediaQuery.devicePixelRatioOf(context), step: step).scale;

/// A palette to choose, with pieces of the app in its colours.
class _PaletteSample extends StatelessWidget {
  const _PaletteSample({
    required this.name,
    required this.theme,
    required this.chosen,
    required this.onPressed,
  });

  final String name;
  final MsThemeData theme;
  final bool chosen;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return MsRowBox(
      selected: chosen,
      onPressed: onPressed,
      padding: const EdgeInsets.all(12),
      wrapSemantics: (child) =>
          Semantics(inMutuallyExclusiveGroup: true, checked: chosen, label: name, child: child),
      child: ExcludeSemantics(
        child: MsStack(
          gap: 12,
          children: [
            ExcludeFocus(
              child: IgnorePointer(
                child: MsTheme(
                  data: theme,
                  child: Builder(
                    builder: (context) => MsSurface(
                      color: theme.colors.surface,
                      ink: theme.colors.onSurface,
                      child: Padding(
                        padding: EdgeInsets.all(g.d(12)),
                        child: MsWrap(
                          gap: 12,
                          children: [
                            MsButton(
                              label: context.s.actions.play,
                              icon: MsIcons.play,
                              variant: MsButtonVariant.primary,
                              size: MsButtonSize.medium,
                              onPressed: () {},
                            ),
                            const LockBadge(LockView.free),
                            const LockBadge(LockView.playing),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(child: MsText(name, role: MsTextRole.label)),
                if (chosen) const MsIcon(MsIcons.check),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
