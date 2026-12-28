// Short messages at the bottom: what just happened.
import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../components/button.dart';
import '../components/text.dart';
import '../icons/icons.dart';
import '../shape/pixel_grid.dart';
import '../shape/spring.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';
import '../tokens.g.dart';

/// A message for [ToastScope]. An [error] stays until it is closed, the others
/// go after 2.6 seconds.
@immutable
final class MsToastData {
  const MsToastData(this.text, {this.detail, this.error = false, this.actionLabel, this.onAction})
    : assert((actionLabel == null) == (onAction == null), 'an action has a name');

  final String text;

  /// Second line: the reason of an error.
  final String? detail;
  final bool error;

  /// "Undo"; the message closes after it.
  final String? actionLabel;
  final VoidCallback? onAction;
}

/// The look of a message; `toast` shows one.
class MsToast extends StatelessWidget {
  const MsToast(this.data, {super.key, this.onClose, this.closeLabel});

  final MsToastData data;
  final VoidCallback? onClose;

  /// Name of the button that closes an error.
  final String? closeLabel;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    final ink = data.error ? c.onError : c.inverseOnSurface;
    final closes = data.error && closeLabel != null;
    return Semantics(
      role: data.error ? SemanticsRole.alert : SemanticsRole.status,
      container: true,
      explicitChildNodes: true,
      child: MsSurface(
        corners: const MsCorners.all(2),
        color: data.error ? c.error : c.inverseSurface,
        ink: ink,
        focusColor: ink,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: g.d(48)),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              g.d(20),
              g.d(4),
              g.d(closes || data.actionLabel != null ? 8 : 16),
              g.d(4),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: g.d(12),
              children: [
                if (data.error) const MsIcon(MsIcons.warn),
                Flexible(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(0, g.d(8), g.d(4), g.d(8)),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        MsText(data.text, role: MsTextRole.label),
                        if (data.detail != null) MsText(data.detail!, role: MsTextRole.bodyS),
                      ],
                    ),
                  ),
                ),
                if (data.actionLabel != null)
                  MsButton(
                    label: data.actionLabel!,
                    variant: MsButtonVariant.text,
                    onPressed: () {
                      data.onAction!();
                      onClose?.call();
                    },
                  ),
                if (closes)
                  MsButton(label: closeLabel!, variant: MsButtonVariant.text, onPressed: onClose),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows the messages of `toast` over [child], above the dialogs when it wraps
/// the navigator. A new message takes the place of the one before; errors stay
/// until closed. The time stops while the pointer is on them.
class ToastScope extends StatefulWidget {
  const ToastScope({super.key, required this.closeLabel, required this.child});

  /// Name of the button that closes an error.
  final String closeLabel;
  final Widget child;

  /// How long a message stays.
  static const stay = Duration(milliseconds: 2600);

  /// To show messages after an `await`, when the context may be gone.
  static ToastScopeState of(BuildContext context) => maybeOf(context)!;

  static ToastScopeState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<ToastScopeState>();

  @override
  State<ToastScope> createState() => ToastScopeState();
}

/// Shows and removes messages; see [ToastScope.of].
class ToastScopeState extends State<ToastScope> {
  final _items = <(int, MsToastData)>[];
  int _next = 0;
  Timer? _timer;

  /// Shows [data] and returns its number, for [dismiss].
  int show(MsToastData data) {
    final id = _next++;
    if (!mounted) return id;
    setState(() {
      _items
        ..removeWhere((e) => !e.$2.error)
        ..add((id, data));
    });
    _start();
    return id;
  }

  void dismiss(int id) {
    if (mounted) setState(() => _items.removeWhere((e) => e.$1 == id));
  }

  void _start() {
    _timer?.cancel();
    if (_items.any((e) => !e.$2.error)) {
      _timer = Timer(ToastScope.stay, () => setState(() => _items.removeWhere((e) => !e.$2.error)));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    return Stack(
      children: [
        widget.child,
        if (_items.isNotEmpty)
          Positioned(
            left: g.d(16),
            right: g.d(16),
            bottom:
                g.d(MsTheme.phoneOf(context) ? 96 : 32) + MediaQuery.viewInsetsOf(context).bottom,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: g.d(8),
              children: [
                for (final (id, data) in _items)
                  MouseRegion(
                    key: ValueKey(id),
                    onEnter: (_) => _timer?.cancel(),
                    onExit: (_) => _start(),
                    child: MsSprung(
                      from: 24,
                      value: 0,
                      spring: MsSprings.spatial,
                      builder: (context, y) => Transform.translate(
                        offset: Offset(0, g.snap(g.d(y))),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: g.d(560)),
                          child: MsToast(
                            data,
                            closeLabel: widget.closeLabel,
                            onClose: () => dismiss(id),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Shows a message at the bottom of the window. Needs a [ToastScope] above.
void toast(
  BuildContext context,
  String text, {
  String? detail,
  bool error = false,
  String? actionLabel,
  VoidCallback? onAction,
}) => ToastScope.of(context).show(
  MsToastData(text, detail: detail, error: error, actionLabel: actionLabel, onAction: onAction),
);

/// Copies [text] and says [done]. [write] does the copy where the clipboard of
/// Flutter is not enough (a page without HTTPS); [failed] is said when it
/// returns false.
Future<void> copyText(
  BuildContext context,
  String text, {
  required String done,
  String? failed,
  Future<bool> Function(String text)? write,
}) async {
  final toasts = ToastScope.of(context);
  var ok = true;
  if (write == null) {
    await Clipboard.setData(ClipboardData(text: text));
  } else {
    ok = await write(text);
  }
  if (ok) {
    toasts.show(MsToastData(done));
  } else if (failed != null) {
    toasts.show(MsToastData(failed, error: true));
  }
}
