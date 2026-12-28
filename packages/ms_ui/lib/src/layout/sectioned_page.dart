// Settings of the app and Admin of the hub: sections at the left, the rows of
// one at the right.
import 'package:flutter/widgets.dart';

import '../components/nav_item.dart';
import '../components/select.dart';
import '../components/text.dart';
import '../icons/icons.dart';
import '../shape/pixel_grid.dart';
import '../theme.dart';
import '../tokens.g.dart';
import 'stack.dart';

/// One section of an [MsSectionedPage].
@immutable
final class MsPageSection<T> {
  const MsPageSection({
    required this.value,
    required this.label,
    required this.icon,
    this.text,
    this.figure,
    this.heading,
  });

  final T value;
  final String label;
  final MsIconData icon;

  /// Under the title of the section.
  final String? text;

  /// At the right of the name in the list: how many.
  final String? figure;

  /// Starts a group with this name in the list.
  final String? heading;
}

/// A list of [sections] and the content of the one chosen, up to 832 dp wide.
/// On a phone the list is a select.
class MsSectionedPage<T> extends StatelessWidget {
  const MsSectionedPage({
    super.key,
    required this.sections,
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
    required this.child,
    this.search,
    this.trailing = const [],
  });

  final List<MsPageSection<T>> sections;
  final T value;
  final ValueChanged<T> onChanged;

  /// Name of the list: "Settings sections".
  final String semanticLabel;

  /// The rows of the section.
  final Widget child;

  /// Above the list; on a phone, above the select.
  final Widget? search;

  /// Below the sections in the list.
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final now = sections.where((s) => s.value == value).firstOrNull;
    final body = MsStack(
      gap: 24,
      children: [
        if (now != null)
          MsStack(
            gap: 0,
            children: [
              Semantics(header: true, child: MsText(now.label, role: MsTextRole.titleM)),
              if (now.text != null) MsText(now.text!, tone: MsTextTone.secondary),
            ],
          ),
        child,
      ],
    );
    if (MsTheme.phoneOf(context)) {
      return MsStack(
        gap: 24,
        children: [
          MsStack(
            gap: 8,
            children: [
              ?search,
              MsSelect<T>(
                semanticLabel: semanticLabel,
                value: value,
                onChanged: onChanged,
                options: [for (final s in sections) MsSelectOption(value: s.value, label: s.label)],
              ),
              ...trailing,
            ],
          ),
          body,
        ],
      );
    }
    final narrow = MsTheme.stackOf(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: g.d(narrow ? 24 : 32),
      children: [
        SizedBox(
          width: g.d(narrow ? 208 : 240),
          child: FocusTraversalGroup(
            child: MsStack(
              gap: 8,
              children: [
                ?search,
                MsNavColumn(
                  semanticLabel: semanticLabel,
                  children: [
                    for (final s in sections) ...[
                      if (s.heading != null) MsNavHeading(s.heading!),
                      MsNavItem(
                        label: s.label,
                        icon: s.icon,
                        current: s.value == value,
                        semanticLabel: s.figure == null ? null : '${s.label}, ${s.figure}',
                        trailing: s.figure == null
                            ? null
                            : MsText(s.figure!, role: MsTextRole.bodyS, maxLines: 1),
                        onPressed: () => onChanged(s.value),
                      ),
                    ],
                    ...trailing,
                  ],
                ),
              ],
            ),
          ),
        ),
        Flexible(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: g.d(MsWidths.form)),
            child: FocusTraversalGroup(child: body),
          ),
        ),
      ],
    );
  }
}
