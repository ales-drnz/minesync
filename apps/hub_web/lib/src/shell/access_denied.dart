// «Device not recognised»: the hub answered 401 to GET /hub, so this device is not a
// member of the ZeroTier network. Three steps and «Retry». The address and the
// network appear only if the hub sends them in the error details (`details.ip`,
// `details.network`).
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../state/hub_state.dart';
import '../widgets/page.dart';
import 'numbered_steps.dart';

/// ZeroTier information page.
final zeroTierInfo = Uri.parse('https://www.zerotier.com/');

class AccessDeniedPage extends StatelessWidget {
  const AccessDeniedPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s.shell;
    final g = PixelScope.of(context);
    final err = app.lastError;
    final details = err is ApiError ? err.details : const <String, Object?>{};
    final facts = [
      if (details['ip'] case final String ip) (s.deniedAddress, ip),
      if (details['network'] case final String network) (s.deniedNetwork, network),
    ];
    final phone = MsTheme.phoneOf(context);
    final colors = MsSlabColors.quiet(MsTheme.colorsOf(context), MsTone.stale);
    final side = g.d(phone ? 16 : 32);
    return PageTitle(
      page: s.deniedPage,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(side, g.d(phone ? 8 : 16), side, g.d(phone ? 32 : 48)),
        child: Align(
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: g.d(1200)),
            child: MsColumns(
              children: [
                (
                  1,
                  MsHero(
                    colors: colors,
                    minHeight: 520,
                    landscape: MsLandscape(id: 'first', cell: 16, house: 17, colors: colors),
                    top: MsStack(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        MsStateMark(icon: MsIcons.lock, label: s.deniedPage, tone: MsTone.stale),
                        Semantics(
                          header: true,
                          child: MsText(s.deniedTitle, role: MsTextRole.display, fitWords: true),
                        ),
                        MsText(s.deniedText, role: MsTextRole.bodyL),
                      ],
                    ),
                  ),
                ),
                (
                  1,
                  MsStack(
                    gap: 20,
                    children: [
                      if (facts.isNotEmpty)
                        MsList(
                          dense: true,
                          children: [
                            for (final (name, value) in facts)
                              MsSettingRow(
                                title: name,
                                wideControl: true,
                                control: MsText(value, role: MsTextRole.address),
                              ),
                          ],
                        ),
                      NumberedSteps([
                        (s.deniedStep1, s.deniedStep1Text),
                        (s.deniedStep2, s.deniedStep2Text),
                        (s.deniedStep3, s.deniedStep3Text),
                      ]),
                      MsWrap(
                        gap: 12,
                        children: [
                          MsButton(
                            label: context.s.actions.retry,
                            variant: MsButtonVariant.primary,
                            icon: MsIcons.refresh,
                            onPressed: app.retry,
                          ),
                          MsButton(
                            label: s.whatIsZeroTier,
                            size: MsButtonSize.large,
                            icon: MsIcons.globe,
                            onPressed: () => app.platform.openExternal(zeroTierInfo),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
