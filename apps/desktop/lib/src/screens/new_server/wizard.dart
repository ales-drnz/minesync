// Pieces shared by the steps of the «New server» flow.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../common.dart';

/// Closes the flow and returns to [to] (Home if null).
Future<void> leaveWizard(BuildContext context, NewServerController c, [AppRoute? to]) async {
  final app = AppStateScope.read(context);
  await c.abandon();
  app
    ..resetNewServer()
    ..go(to ?? const HomeRoute());
}

/// Footer of the steps: «Cancel» or «Back», «Next»; with «Next» disabled,
/// beside it, [why] says what is missing.
class WizardNav extends StatelessWidget {
  const WizardNav({required this.c, this.next, this.nextLabel, this.why, this.extra = const []});
  final NewServerController c;
  final VoidCallback? next;
  final String? nextLabel;
  final String? why;
  final List<Widget> extra;

  @override
  Widget build(BuildContext context) {
    final s = context.s.newServer;
    return MsWrap(
      gap: 12,
      children: [
        if (c.step == NsStep.origin)
          MsButton(label: context.s.actions.cancel, onPressed: () => leaveWizard(context, c))
        else
          MsButton(label: s.back, onPressed: c.back),
        ...extra,
        if (next == null && why != null)
          MsText(why!, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
        MsButton(label: nextLabel ?? s.next, variant: MsButtonVariant.primary, onPressed: next),
      ],
    );
  }
}

/// The server name, in the step after the source. It follows
/// [NewServerController.name] when the flow proposes it (modpack title, folder
/// name).
class ServerNameField extends StatefulWidget {
  const ServerNameField({required this.c, this.onSubmitted, this.autofocus = false});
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

Widget javaAlert(BuildContext context, NewServerController c) {
  final s = context.s.newServer;
  final mc = c.targetMc;
  final need = c.javaNeeded;
  if (mc == null || need == 0) return const SizedBox.shrink();
  if (c.javas == null) return LoadingNote(s.javaSearching);
  final j = c.java;
  if (c.javaOk) {
    return MsAlert(
      title: s.javaOk(need),
      text: s.javaOkText(mc, need, 'Java ${j?.version ?? need}'),
      icon: MsIcons.java,
      tone: MsTone.free,
    );
  }
  final app = AppStateScope.of(context);
  return MsAlert(
    title: s.javaMissing(need),
    text: s.javaMissingText(mc, need, j == null ? '' : 'Java ${j.version}'),
    icon: MsIcons.java,
    tone: MsTone.stale,
    actions: [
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
  );
}

/// The server base (loader with version, Minecraft) as a fact.
MsFact baseFact(String term, List<String> items) =>
    MsFact(term, items.where((p) => p.isNotEmpty).join(', '));
