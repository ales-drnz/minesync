// Unknown path or a server that does not exist (any more).
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../router.dart';
import '../widgets/page.dart';

class NotFoundPage extends StatelessWidget {
  const NotFoundPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.s.shell;
    return PageBody(
      title: s.notFoundTitle,
      children: [
        MsEmptyState(
          icon: MsIcons.search,
          title: s.notFoundTitle,
          text: s.notFoundText,
          action: MsButton(
            label: s.backToServers,
            variant: MsButtonVariant.primary,
            icon: MsIcons.server,
            onPressed: () => context.go(HubRoutes.overview),
          ),
        ),
      ],
    );
  }
}
