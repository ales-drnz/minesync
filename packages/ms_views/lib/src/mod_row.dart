// A mod in a list.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import 'scope.dart';

/// The name of a mod to show: a file name without its ".jar".
String modTitle(String name) =>
    name.toLowerCase().endsWith('.jar') ? name.substring(0, name.length - 4) : name;

/// A mod: name, then version, where it is needed if not everywhere, and notes.
class ModRow extends StatelessWidget {
  const ModRow({
    super.key,
    required this.name,
    this.version,
    this.side,
    this.notes = const [],
    this.enabled = true,
    this.leading,
    this.trailing,
    this.selected,
    this.onPressed,
  });

  /// Its name or that of its file.
  final String name;
  final String? version;

  /// `server`, `client` or `both`: the field of the protocol, or the name of a
  /// `PackSide`.
  final String? side;

  /// "new", "required by 7 mods".
  final List<String> notes;

  /// False for a mod that is off: dimmed, and it says so.
  final bool enabled;
  final Widget? leading;

  /// Switch and buttons in the app, size on the hub.
  final Widget? trailing;

  /// Its detail is open beside the list; null where it opens elsewhere.
  final bool? selected;

  /// Opens the detail, also of a mod that is off.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final s = context.views.strings.world;
    final version = this.version;
    return MsListRow(
      title: modTitle(name),
      meta: [
        if (version != null && version.isNotEmpty) modTitle(version),
        ?s.side(side),
        ...notes,
        if (!enabled) s.modOff,
      ],
      enabled: enabled,
      leading: leading,
      trailing: trailing,
      selected: selected,
      onPressed: onPressed,
    );
  }
}
