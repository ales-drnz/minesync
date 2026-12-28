// Dialogs, and the confirmations made with them.
import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../icons/icons.dart';
import '../layout/split_row.dart';
import '../layout/stack.dart';
import '../shape/pixel_grid.dart';
import '../shape/spring.dart';
import '../shape/stepped_border.dart';
import '../shape/surface.dart';
import '../theme.dart';
import '../tokens.g.dart';
import 'button.dart';
import 'chip.dart';
import 'text.dart';
import 'text_input.dart';

enum MsDialogTone {
  normal,

  /// It replaces, releases or deletes.
  danger,

  /// A conflict: something to decide.
  warn,
}

/// A dialog, 560 dp wide at most. The head and the buttons stay and [body]
/// scrolls; in a low window, or with large text, all of it scrolls.
///
/// The first of [actions] is the safe one: it takes the focus on opening,
/// unless something in the [body] asks for it. The last one acts; on a phone
/// they are stacked with that on top. Buttons in [actions] are large. Esc calls
/// [onDismiss], or closes the route. Show it with [showMsDialog].
class MsDialog extends StatefulWidget {
  const MsDialog({
    super.key,
    required this.title,
    required this.body,
    required this.actions,
    this.icon,
    this.tone = MsDialogTone.normal,
    this.step,
    this.leadingActions = const [],
    this.onDismiss,
    this.width = MsWidths.dialog,
  });

  final String title;
  final Widget? body;
  final List<Widget> actions;
  final MsIconData? icon;
  final MsDialogTone tone;

  /// Above the title: "Step 1 of 2".
  final String? step;

  /// At the left of the buttons, apart from them: "Remove…".
  final List<Widget> leadingActions;
  final VoidCallback? onDismiss;

  /// In dp.
  final double width;

  @override
  State<MsDialog> createState() => _MsDialogState();
}

class _MsDialogState extends State<MsDialog> {
  final _safe = FocusNode(debugLabel: 'MsDialog safe', skipTraversal: true, canRequestFocus: false);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // after the fields with autofocus, which take it in a microtask
      scheduleMicrotask(() {
        if (!mounted) return;
        final now = FocusScope.of(context).focusedChild?.context;
        final inside = now?.findAncestorStateOfType<_MsDialogState>() == this;
        if (!inside) _safe.traversalDescendants.firstOrNull?.requestFocus();
      });
    });
  }

  @override
  void dispose() {
    _safe.dispose();
    super.dispose();
  }

  void _dismiss() {
    if (widget.onDismiss != null) {
      widget.onDismiss!();
    } else {
      unawaited(Navigator.maybeOf(context)?.maybePop());
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final c = MsTheme.colorsOf(context);
    final phone = MsTheme.phoneOf(context);
    final pad = g.d(phone ? 24 : 32);
    final gap = g.d(20);
    // room for the focus shapes in the part that scrolls
    final bleed = g.d(8);
    final head = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.icon != null)
          Padding(
            padding: EdgeInsets.only(bottom: g.d(16)),
            child: MsIcon(
              widget.icon!,
              size: 48,
              color: switch (widget.tone) {
                MsDialogTone.normal => c.primary,
                MsDialogTone.danger => c.error,
                MsDialogTone.warn => c.stale,
              },
            ),
          ),
        if (widget.step != null) MsText(widget.step!, tone: MsTextTone.secondary),
        Semantics(
          header: true,
          child: MsText(widget.title, role: MsTextRole.titleL, fitWords: phone),
        ),
      ],
    );
    final actions = [
      for (final (i, a) in widget.actions.indexed)
        i == 0 ? Focus.withExternalFocusNode(focusNode: _safe, child: a) : a,
    ];
    final Widget foot;
    if (phone) {
      foot = MsStack(gap: 8, children: [...actions.reversed, ...widget.leadingActions]);
    } else if (widget.leadingActions.isEmpty) {
      foot = Align(
        alignment: AlignmentDirectional.centerEnd,
        heightFactor: 1,
        child: MsWrap(end: true, children: actions),
      );
    } else {
      foot = MsSplitRow(
        start: MsWrap(children: widget.leadingActions),
        end: MsWrap(end: true, children: actions),
        minStart: 160,
        gap: 8,
        runGap: 8,
      );
    }
    final buttons = MsButtonScope(
      size: MsButtonSize.large,
      child: FocusTraversalGroup(child: foot),
    );
    final low =
        MediaQuery.sizeOf(context).height < MediaQuery.textScalerOf(context).scale(g.d(480));
    return Semantics(
      role: widget.tone == MsDialogTone.normal ? SemanticsRole.dialog : SemanticsRole.alertDialog,
      label: widget.title,
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      child: Shortcuts(
        shortcuts: const {SingleActivator(LogicalKeyboardKey.escape): DismissIntent()},
        child: Actions(
          actions: {DismissIntent: CallbackAction<DismissIntent>(onInvoke: (_) => _dismiss())},
          child: FocusTraversalGroup(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: g.d(widget.width)),
              child: MsDialogArea(
                child: MsSurface(
                  corners: const MsCorners.all(5),
                  color: c.surfaceContainerHigh,
                  ink: c.onSurface,
                  secondary: c.onSurfaceVariant,
                  raised: true,
                  child: low
                      ? SingleChildScrollView(
                          padding: EdgeInsets.all(pad),
                          child: MsStack(gap: 20, children: [head, ?widget.body, buttons]),
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(padding: EdgeInsets.fromLTRB(pad, pad, pad, 0), child: head),
                            if (widget.body != null)
                              Flexible(
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: pad - bleed,
                                    vertical: gap - bleed,
                                  ),
                                  child: SingleChildScrollView(
                                    padding: EdgeInsets.all(bleed),
                                    // before the buttons, also where it is
                                    // out of sight
                                    child: FocusTraversalGroup(child: widget.body!),
                                  ),
                                ),
                              )
                            else
                              SizedBox(height: gap),
                            Padding(padding: EdgeInsets.fromLTRB(pad, 0, pad, pad), child: buttons),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens a dialog over a dark page; it rises by 24 dp with the spatial spring.
/// It covers the whole window, also from a navigator inside a frame. A click on
/// the page does not close it.
Future<T?> showMsDialog<T>({required BuildContext context, required WidgetBuilder builder}) {
  final theme = MsTheme.of(context);
  final still = MsTheme.reducedMotionOf(context);
  return Navigator.of(context, rootNavigator: true).push<T>(
    RawDialogRoute<T>(
      barrierColor: const Color(0x8f000000),
      barrierDismissible: false,
      transitionDuration: still ? Duration.zero : const Duration(milliseconds: 150),
      pageBuilder: (context, _, _) => MsTheme(
        data: theme,
        child: SafeArea(
          child: Builder(
            builder: (context) => Padding(
              padding:
                  EdgeInsets.all(PixelScope.of(context).d(16)) +
                  EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
              child: Center(
                child: MsSprung(
                  from: 24,
                  value: 0,
                  spring: MsSprings.spatial,
                  builder: (context, y) {
                    final g = PixelScope.of(context);
                    return Transform.translate(
                      offset: Offset(0, g.snap(g.d(y))),
                      child: Builder(builder: builder),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
      transitionBuilder: (context, animation, _, child) =>
          still ? child : FadeTransition(opacity: animation, child: child),
    ),
  );
}

/// One question of [showMsConfirm].
@immutable
final class MsConfirmStep {
  const MsConfirmStep({
    required this.title,
    this.body,
    required this.cancelLabel,
    required this.confirmLabel,
    this.step,
    this.icon,
    this.tone = MsDialogTone.danger,
    this.typed,
  });

  final String title;
  final Widget? body;
  final String cancelLabel;
  final String confirmLabel;

  /// "Step 1 of 2".
  final String? step;
  final MsIconData? icon;

  /// Normal has a primary button, the others a danger one.
  final MsDialogTone tone;

  /// Something to type before the button works.
  final MsTypedName? typed;
}

/// What has to be typed to confirm something that cannot be undone.
@immutable
final class MsTypedName {
  const MsTypedName({required this.expected, required this.label, this.help});

  /// Exactly this.
  final String expected;

  /// Above the field: "Type Survival to confirm".
  final String label;
  final String? help;
}

/// Asks [steps] one after the other; true only when all are confirmed.
///
/// Cancel closes. Esc goes back to the step before, and closes on the first.
Future<bool> showMsConfirm({
  required BuildContext context,
  required List<MsConfirmStep> steps,
}) async {
  assert(steps.isNotEmpty);
  final yes = await showMsDialog<bool>(context: context, builder: (context) => _Confirm(steps));
  return yes ?? false;
}

class _Confirm extends StatefulWidget {
  const _Confirm(this.steps);

  final List<MsConfirmStep> steps;

  @override
  State<_Confirm> createState() => _ConfirmState();
}

class _ConfirmState extends State<_Confirm> {
  final _text = TextEditingController();
  int _at = 0;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _go(int to) {
    _text.clear();
    setState(() => _at = to);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.steps[_at];
    final typed = s.typed;
    void close(bool yes) => Navigator.of(context).pop(yes);
    void confirm() => _at + 1 < widget.steps.length ? _go(_at + 1) : close(true);
    bool matches() => typed == null || _text.text == typed.expected;
    return MsDialog(
      // a new dialog for each step: the focus goes to its safe button
      key: ValueKey(_at),
      title: s.title,
      icon: s.icon,
      step: s.step,
      tone: s.tone,
      onDismiss: () => _at > 0 ? _go(_at - 1) : close(false),
      body: s.body == null && typed == null
          ? null
          : MsStack(
              children: [
                ?s.body,
                if (typed != null)
                  MsTextInput(
                    controller: _text,
                    autofocus: true,
                    label: typed.label,
                    help: typed.help,
                    onSubmitted: (_) {
                      if (matches()) confirm();
                    },
                  ),
              ],
            ),
      actions: [
        MsButton(label: s.cancelLabel, onPressed: () => close(false)),
        ListenableBuilder(
          listenable: _text,
          builder: (context, _) => MsButton(
            label: s.confirmLabel,
            variant: s.tone == MsDialogTone.normal
                ? MsButtonVariant.primary
                : MsButtonVariant.danger,
            onPressed: matches() ? confirm : null,
          ),
        ),
      ],
    );
  }
}
