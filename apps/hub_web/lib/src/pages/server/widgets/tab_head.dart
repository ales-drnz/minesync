// The title of a tab of a server.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show worldFacts;

import '../../../l10n/l10n.dart';

/// [title], and under it which server it is and [more] about the tab.
class TabHead extends StatelessWidget {
  const TabHead({super.key, required this.space, required this.title, this.more});

  final SpaceSummary space;
  final String title;
  final String? more;

  @override
  Widget build(BuildContext context) {
    final where = [
      space.name,
      ...worldFacts(context.s, space, loaderVersion: true).take(2),
    ].join(', ');
    return MsPageHead(title: title, text: more == null ? where : '$where. $more');
  }
}
