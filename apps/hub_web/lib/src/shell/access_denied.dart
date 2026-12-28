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
      if (details['ip'] is String) MsFact(s.deniedAddress, details['ip']! as String, mono: true),
      if (details['network'] is String)
        MsFact(s.deniedNetwork, details['network']! as String, mono: true),
    ];
    return PageTitle(
      page: s.deniedPage,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(g.d(16), g.d(24), g.d(16), g.d(48)),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: g.d(MsWidths.dialog)),
            child: MsStack(
              gap: 24,
              children: [
                MsEmptyState(icon: MsIcons.lock, title: s.deniedTitle, text: s.deniedText),
                if (facts.isNotEmpty) MsFacts(facts),
                MsList(
                  children: [
                    for (final (i, (title, text)) in [
                      (s.deniedStep1, s.deniedStep1Text),
                      (s.deniedStep2, s.deniedStep2Text),
                      (s.deniedStep3, s.deniedStep3Text),
                    ].indexed)
                      MsListRow(
                        leading: MsText('${i + 1}', role: MsTextRole.titleM),
                        title: title,
                        meta: [text],
                      ),
                  ],
                ),
                MsWrap(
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
        ),
      ),
    );
  }
}
