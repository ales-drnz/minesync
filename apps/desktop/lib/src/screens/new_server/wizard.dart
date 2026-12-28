// Pieces shared by the steps of the «New server» flow.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../common.dart';

/// Closes the flow and goes to [to].
Future<void> leaveWizard(
  BuildContext context,
  NewServerController c, [
  AppRoute to = const HomeRoute(),
]) async {
  final app = AppStateScope.read(context);
  await c.abandon();
  app
    ..resetNewServer()
    ..go(to);
}

/// One step: its question under the title, the steps, [children], and the
/// buttons below, always in sight.
class WizardPage extends StatelessWidget {
  const WizardPage({
    super.key,
    required this.c,
    required this.title,
    this.text,
    required this.children,
    this.next,
    this.nextLabel,
    this.why,
    this.extra,
    this.hasNext = true,
  });

  final NewServerController c;
  final String title;
  final String? text;
  final List<Widget> children;
  final VoidCallback? next;
  final String? nextLabel;

  /// Beside a disabled «Next»: what is missing.
  final String? why;

  /// Before «Back».
  final Widget? extra;

  /// False while the step goes on with a button of its own.
  final bool hasNext;

  @override
  Widget build(BuildContext context) {
    final s = context.s.newServer;
    final steps = c.steps;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ScreenBody(
            // a step opens from its top
            key: ValueKey(c.step),
            children: [
              MsPageHead(title: s.title, text: text == null ? title : '$title. $text'),
              MsSteps(
                semanticLabel: s.stepsLabel,
                positionLabel: s.stepOf,
                current: steps.indexOf(c.step),
                steps: [for (final st in steps) MsStep(s.step(st.name), skipped: c.skipped(st))],
              ),
              ...children,
            ],
          ),
        ),
        WizardFooter(
          onCancel: () => leaveWizard(context, c),
          note: hasNext && next == null ? why : null,
          children: [
            ?extra,
            if (c.step != NsStep.origin) MsButton(label: s.back, onPressed: c.back),
            if (hasNext)
              MsButton(
                label: nextLabel ?? s.next,
                variant: MsButtonVariant.primary,
                onPressed: next,
              ),
          ],
        ),
      ],
    );
  }
}

/// The bar at the foot of the page: «Cancel», and [children] at the right, with
/// [note] before them, or above in a narrow window.
class WizardFooter extends StatelessWidget {
  const WizardFooter({super.key, required this.onCancel, this.note, this.children = const []});
  final VoidCallback onCancel;
  final String? note;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final edge = pagePadding(context);
    final g = PixelScope.of(context);
    final narrow = MsTheme.stackOf(context);
    final said = note == null ? null : MsText(note!, tone: MsTextTone.secondary);
    final cancel = MsButton(
      label: context.s.actions.cancel,
      variant: MsButtonVariant.text,
      onPressed: onCancel,
    );
    return ColoredBox(
      color: MsTheme.colorsOf(context).surfaceContainerLow,
      child: FocusTraversalGroup(
        child: Padding(
          padding: EdgeInsets.fromLTRB(edge - g.d(16), g.d(12), edge, g.d(12)),
          child: Align(
            alignment: AlignmentDirectional.topStart,
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: g.d(MsWidths.page + 16)),
              child: MsButtonScope(
                size: MsButtonSize.large,
                child: MsStack(
                  gap: 4,
                  children: [
                    if (narrow && said != null)
                      Padding(
                        padding: EdgeInsets.only(left: g.d(16)),
                        child: said,
                      ),
                    MsSplitRow(
                      minStart: 104,
                      start: Align(
                        alignment: AlignmentDirectional.centerStart,
                        heightFactor: 1,
                        child: cancel,
                      ),
                      end: MsWrap(end: true, children: [if (!narrow) ?said, ...children]),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The server name, in the step after the source. It follows
/// [NewServerController.name] when the flow proposes it (modpack title, folder
/// name).
class ServerNameField extends StatefulWidget {
  const ServerNameField({super.key, required this.c, this.onSubmitted, this.autofocus = false});
  final NewServerController c;
  final VoidCallback? onSubmitted;
  final bool autofocus;

  @override
  State<ServerNameField> createState() => _NameFieldState();
}

class _NameFieldState extends State<ServerNameField> {
  late final _name = TextEditingController(text: widget.c.name);

  @override
  void didUpdateWidget(ServerNameField old) {
    super.didUpdateWidget(old);
    if (_name.text != widget.c.name) _name.text = widget.c.name;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MsTextInput(
      label: context.s.newServer.name,
      controller: _name,
      autofocus: widget.autofocus,
      maxLength: nsMaxName,
      onChanged: widget.c.setName,
      onSubmitted: (_) => widget.onSubmitted?.call(),
    );
  }
}

/// Why «Next» is disabled because of Java: still looking for it, or missing.
String? javaMissing(BuildContext context, NewServerController c) {
  if (c.javaOk) return null;
  final s = context.s.newServer;
  return c.javas == null ? s.javaSearching : s.needJava(c.javaNeeded);
}

/// The Java that the server needs, as a row; null while the version is unknown.
Widget? javaRow(BuildContext context, NewServerController c) {
  final s = context.s.newServer;
  final mc = c.targetMc;
  final need = c.javaNeeded;
  if (mc == null || need == 0) return null;
  if (c.javas == null) {
    return MsSettingRow(icon: MsIcons.java, title: s.javaSearching);
  }
  final j = c.java;
  if (c.javaOk) {
    return MsSettingRow(
      icon: MsIcons.check,
      tone: MsTextTone.free,
      title: s.javaOk(need),
      description: s.javaOkText(mc, need, 'Java ${j?.version ?? need}'),
    );
  }
  final app = AppStateScope.of(context);
  return MsSettingRow(
    icon: MsIcons.warn,
    tone: MsTextTone.stale,
    title: s.javaMissing(need),
    description: s.javaMissingText(mc, need, j == null ? null : 'Java ${j.version}'),
    wideControl: true,
    control: MsWrap(
      end: true,
      children: [
        MsButton(
          label: s.javaHow,
          icon: MsIcons.globe,
          onPressed: () => unawaited(app.modpackEnv.tools.openUrl(temurinUrl(need))),
        ),
        MsButton(
          label: s.javaRescan,
          icon: MsIcons.refresh,
          loading: c.javaLoading,
          onPressed: c.javaLoading ? null : c.findJava,
        ),
      ],
    ),
  );
}
