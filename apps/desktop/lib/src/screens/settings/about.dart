// Settings: version, updates, diagnostics.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:ms_log/ms_log.dart' show LogSystem, Logger, logDir;
import 'package:ms_protocol/ms_protocol.dart' show minesyncVersion;
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../platform/diagnostics.dart';
import '../../state/app_state.dart';

List<MsSettingRow> aboutRows(BuildContext context, AppState app) {
  final t = context.s.settings;
  final updates = app.deps.platform.updates;
  final ready = updates.ready;
  final env = app.deps.env;
  // app data in the header of «Copy diagnostic info» and of the package
  final extra = {
    'hub': '${app.config.hub ?? '-'} (${app.hub?.version ?? '?'})',
    'connection': app.connection.name,
    'servers': '${app.spaces.length}, linked ${app.config.links.length}',
    if (app.session != null) 'game session': '${app.session!.space} ${app.session!.phase.name}',
  };
  final toasts = ToastScope.of(context);
  return [
    MsSettingRow(
      title: 'MineSync $minesyncVersion',
      description: t.platform(Platform.operatingSystem),
      wideControl: true,
      control: ready == null
          ? null
          : MsWrap(
              end: true,
              children: [
                MsChip(t.ready(ready), tone: MsChipTone.good),
                MsButton(
                  label: t.restartUpdate,
                  variant: MsButtonVariant.primary,
                  size: MsButtonSize.medium,
                  icon: MsIcons.refresh,
                  onPressed: app.hosting ? null : updates.restart,
                ),
              ],
            ),
    ),
    MsSettingRow(
      title: t.updates,
      description: t.updatesHint,
      wideControl: true,
      control: MsWrap(
        end: true,
        gap: 12,
        children: [
          if (ready == null)
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: PixelScope.of(context).d(8),
              children: [
                MsIcon(MsIcons.check, color: MsTheme.colorsOf(context).free),
                MsText(t.upToDate, tone: MsTextTone.free),
              ],
            ),
          _CheckNow(app: app),
        ],
      ),
    ),
    MsSettingRow(
      title: t.diagnostics,
      description: t.diagnosticsHint,
      wideControl: true,
      control: MsButton(
        label: t.copyDiagnostics,
        icon: MsIcons.copy,
        onPressed: () => unawaited(
          copyText(
            context,
            copyableDetails(env: env, extra: extra, title: 'Diagnostics'),
            done: context.s.actions.copied,
          ),
        ),
      ),
    ),
    MsSettingRow(
      title: t.logs,
      description: t.logsHint,
      wideControl: true,
      control: MsWrap(
        end: true,
        children: [
          MsButton(
            label: t.openLogs,
            onPressed: () => unawaited(openFolder(LogSystem.current?.dir ?? logDir(env))),
          ),
          MsButton(
            label: t.exportBundle,
            onPressed: () async {
              try {
                final path = await exportDiagnostics(env: env, extra: extra);
                toasts.show(MsToastData(t.exported(app.displayPath(path))));
                await openFolder(File(path).parent.path);
              } on Object catch (e, st) {
                Logger('diagnostics').warning('export failed', e, st);
                toasts.show(MsToastData(t.exportFailed, error: true));
              }
            },
          ),
        ],
      ),
    ),
  ];
}

/// Looks for an update by hand: if there is a version the dialog opens even if
/// it had been postponed.
class _CheckNow extends StatefulWidget {
  const _CheckNow({required this.app});
  final AppState app;

  @override
  State<_CheckNow> createState() => _CheckNowState();
}

class _CheckNowState extends State<_CheckNow> {
  var _checking = false;

  Future<void> _check(Uri hub) async {
    setState(() => _checking = true);
    await widget.app.deps.platform.updates.check(hub);
    widget.app.requestUpdatePrompt(explicit: true);
    if (mounted) setState(() => _checking = false);
  }

  @override
  Widget build(BuildContext context) {
    final hub = widget.app.config.hub;
    return MsButton(
      label: context.s.settings.checkNow,
      loading: _checking,
      onPressed: hub == null ? null : () => _check(Uri.parse(hub)),
    );
  }
}
