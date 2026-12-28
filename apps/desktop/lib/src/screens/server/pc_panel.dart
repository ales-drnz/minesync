// The server's copy on this PC: folder, Java, memory.

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../dialogs/java_dialog.dart';
import '../../dialogs/server_settings_dialog.dart';
import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../../state/space_state.dart';

/// What the copy of [space] on this PC runs, for `worldFacts`; null without a
/// copy that was read, when only the hub knows.
WorldChip? worldOnPc(SpaceSummary space, SpaceState state) {
  final l = state.layout;
  if (l == null) return null;
  final hub = space.world;
  return WorldChip(
    mcVersion: l.mcVersion ?? hub?.mcVersion,
    loader: Loader.values.asNameMap()[l.loader] ?? hub?.loader,
    loaderVersion: l.loader == null ? hub?.loaderVersion : l.loaderVersion,
    mods: state.scan.exists ? state.scan.mods : hub?.mods ?? 0,
  );
}

/// This server on this PC: local copy, folder, Java, memory and automatic
/// shutdown (preferences of this PC).
class PcPanel extends StatelessWidget {
  const PcPanel({required this.space, required this.state});
  final SpaceSummary space;
  final SpaceState state;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.server;
    final t = strings.settings;
    final ss = state;
    final id = space.id;
    final mc = space.profile == Profile.minecraft;
    final head = space.headN;
    final base = ss.baseN;
    final pending = ss.pending;
    final java = ss.java;
    final prefs = ServerPrefs.fromPrefs(app.config.prefs, id);
    // without a choice on this PC the hub's one for the server applies
    // (read by _load, never during build)
    final hub = app.sessionSettings(id);
    final xmxGb = ((prefs.xmxMiB ?? 6144) / 1024).round().clamp(2, 16);
    final pill = !ss.linked
        ? null
        : pending != null
        ? MsStateMark(
            icon: MsIcons.download,
            label: s.toDownload(pending.files),
            tone: MsTone.stale,
          )
        : ss.upToDate
        ? MsStateMark(icon: MsIcons.check, label: s.upToDate, tone: MsTone.free)
        : null;
    final l = ss.layout;
    final g = PixelScope.of(context);
    Widget change(String label, VoidCallback on) =>
        MsButton(label: s.change, semanticLabel: '${s.change} $label', onPressed: on);
    return MsStack(
      gap: 0,
      children: [
        MsSectionHead(s.onPc, trailing: pill),
        MsStack(
          gap: 12,
          children: [
            // rows like in the settings
            MsList(
              children: [
                MsSettingRow(
                  icon: MsIcons.folder,
                  title: s.folder,
                  description: ss.linked
                      ? (base == null || base < head ? s.copyBehind(base ?? 0, head) : null)
                      : s.folderLater,
                  // the path wraps instead of ending with dots
                  value: app.displayPath(ss.folder ?? ss.suggestedFolder),
                  control: change(s.folder, () => showServerSettingsDialog(context, ss)),
                ),
                if (mc) ...[
                  MsSettingRow(
                    icon: MsIcons.java,
                    title: s.java,
                    description: prefs.javaPath == null ? t.javaAuto : null,
                    value: java == null
                        ? (ss.javaLoading || ss.javas == null ? s.javaSearching : s.javaNone)
                        : s.javaOption(java.major),
                    control: change(s.java, () => showJavaDialog(context, ss)),
                  ),
                  // the switch turns on the bar beside it (which stays visible,
                  // off, at its value)
                  MsSettingRow(
                    icon: MsIcons.chart,
                    title: t.memoryMax,
                    description: t.memoryHint,
                    wideControl: true,
                    control: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: g.d(16),
                      children: [
                        MsText(t.gb(xmxGb), role: MsTextRole.label),
                        Flexible(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: g.d(240)),
                            child: MsSlider(
                              value: xmxGb.toDouble(),
                              min: 2,
                              max: 16,
                              step: 1,
                              semanticLabel: t.memoryMax,
                              semanticFormatter: (v) => t.gb(v.round()),
                              onChanged: prefs.xmxMiB == null
                                  ? null
                                  : (v) => app.setServerPref(id, 'xmx', v.round() * 1024),
                            ),
                          ),
                        ),
                        MsSwitch(
                          value: prefs.xmxMiB != null,
                          semanticLabel: t.memorySet,
                          onChanged: (v) => app.setServerPref(id, 'xmx', v ? xmxGb * 1024 : null),
                        ),
                      ],
                    ),
                  ),
                  MsSettingRow(
                    icon: MsIcons.stop,
                    title: t.autostop,
                    description: t.autostopHint(hub.autostopMinutes),
                    control: MsSwitch(
                      value: prefs.autostop ?? hub.autostop,
                      semanticLabel: t.autostop,
                      onChanged: (v) => app.setServerPref(id, 'autostop', v),
                    ),
                  ),
                ],
              ],
            ),
            if (mc && l != null && !l.empty && l.launch == null)
              MsAlert(tone: MsTone.stale, title: s.launchMissing),
            if (mc && ss.javaTooOld)
              MsAlert(
                tone: MsTone.stale,
                title: s.javaOldTitle(java!.major),
                text: s.javaOldText(ss.requiredJava, ss.betterJava?.major),
                actions: [
                  if (ss.betterJava != null)
                    MsButton(
                      label: s.useJava(ss.betterJava!.major),
                      onPressed: () => ss.useJava(ss.betterJava),
                    ),
                ],
              )
            else if (mc && ss.javas != null && java == null && ss.requiredJava > 0)
              MsAlert(
                tone: MsTone.stale,
                title: s.javaNoneTitle(ss.requiredJava),
                text: s.javaNoneText(ss.requiredJava),
              ),
          ],
        ),
      ],
    );
  }
}
