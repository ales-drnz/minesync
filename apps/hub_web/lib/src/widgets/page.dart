// Parts shared by pages: browser tab title, page body (maximum width, margins,
// hub offline notice), a server's picture.
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show OfflineNotice;

import '../l10n/l10n.dart';
import '../state/hub_state.dart';

/// Browser tab title: "[page] (`hub`)".
class PageTitle extends StatelessWidget {
  const PageTitle({super.key, required this.page, required this.child});

  final String page;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final hub = HubStateScope.of(context).hub?.name;
    return Title(
      title: context.s.shell.pageTitle(page, hub),
      color: MsTheme.colorsOf(context).primary,
      child: child,
    );
  }
}

/// Page body: scrolls vertically, with the margins of the header and at most
/// [MsWidths.page] wide; [gap] dp between blocks. With the hub offline it shows
/// the notice at the top.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.gap = 32, this.title});

  final List<Widget> children;
  final double gap;

  /// Browser tab title (see [PageTitle]).
  final String? title;

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final app = HubStateScope.of(context);
    final phone = MsTheme.phoneOf(context);
    final side = g.d(phone ? 16 : 32);
    final body = SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(side, g.d(phone ? 8 : 16), side, g.d(phone ? 32 : 48)),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: g.d(MsWidths.page)),
          child: MsStack(
            gap: gap,
            children: [
              if (app.connection == HubConnection.offline)
                Ticking(
                  every: const Duration(seconds: 1),
                  builder: (context) =>
                      OfflineNotice(inApp: false, retryIn: app.retryIn, onRetry: app.retry),
                ),
              ...children,
            ],
          ),
        ),
      ),
    );
    return title == null ? body : PageTitle(page: title!, child: body);
  }
}

/// Picture of a server: the HEAD's `server-icon.png` if there is one,
/// otherwise the one drawn from its id. [cell] as in [MsTile].
class SpaceIcon extends StatelessWidget {
  const SpaceIcon({super.key, required this.id, this.cell = 6});

  final String id;
  final double cell;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    return MsTile(id: id, cell: cell, image: app.platform.networkImage(app.api.iconUrl(id)));
  }
}
