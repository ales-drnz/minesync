// Modpack catalog in the «From a modpack» step of the «New server» flow, with
// the ideas of Prism Launcher's Modrinth tab (list right away, search as you
// type, filters, details alongside) but with MineSync's pixel components:
// rows with icon, author, description, downloads, loader and version; details
// with a plain-text description, links opened in the system browser, version
// choice and «Use this modpack»; then the summary with the split between
// server and players.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../modpack/mod_labels.dart';
import 'pack_details.dart';
import 'pack_row.dart';

/// Above this width (logical px) list and details sit side by side.
const double packSplitWidth = 820;

/// Height of the catalog area: almost the whole window, never too short.
double _browserHeight(BuildContext context) =>
    (MediaQuery.sizeOf(context).height - 400).clamp(440.0, 1100.0);

/// Search, filters, list and details.
class PackBrowserView extends StatefulWidget {
  const PackBrowserView({super.key, required this.c});
  final NewServerController c;

  @override
  State<PackBrowserView> createState() => _PackBrowserViewState();
}

class _PackBrowserViewState extends State<PackBrowserView> {
  late final _q = TextEditingController(text: widget.c.browser.query);
  final _scroll = ScrollController();

  PackBrowser get b => widget.c.browser;

  @override
  void initState() {
    super.initState();
    b.open();
    _scroll.addListener(_maybeMore);
  }

  /// Scrolling near the bottom: the next page.
  void _maybeMore() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.extentAfter < 400 && b.hasMore && !b.loadingMore && b.moreError == null) {
      unawaited(b.loadMore());
    }
  }

  @override
  void dispose() {
    _q.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _clearFilters() {
    _q.clear();
    b
      ..loader = null
      ..mcVersion = null
      ..query = '';
    unawaited(b.reload());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: b,
      builder: (context, _) => LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= packSplitWidth;
          final h = _browserHeight(context);
          final list = _list(context);
          // error or empty list: full width, details are not needed
          final full = b.error != null || (!b.loading && b.hits.isEmpty);
          final Widget area;
          if (full) {
            area = list;
          } else if (wide) {
            area = Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 1, child: list),
                const PixelGap(16, 0),
                Expanded(flex: 1, child: PackDetails(c: widget.c, narrow: false)),
              ],
            );
          } else {
            area = b.selected == null ? list : PackDetails(c: widget.c, narrow: true);
          }
          return MsStack(
            gap: 12,
            children: [
              _toolbar(context, box.maxWidth),
              SizedBox(height: h, child: area),
            ],
          );
        },
      ),
    );
  }

  Widget _toolbar(BuildContext context, double width) {
    final s = context.s.packBrowser;
    final search = MsField(
      label: s.search,
      child: MsTextInput(
        controller: _q,
        autofocus: true,
        placeholder: s.searchPlaceholder,
        semanticLabel: s.search,
        onChanged: b.setQuery,
        onSubmitted: b.searchNow,
      ),
    );
    final sort = MsField(
      label: s.sort,
      child: MsSelect<PackSort>(
        semanticLabel: s.sort,
        value: b.sort,
        options: [
          for (final o in PackSort.values) MsSelectOption(value: o, label: s.sortName(o.name)),
        ],
        onChanged: b.setSort,
      ),
    );
    final loader = MsField(
      label: s.loader,
      child: MsSelect<Loader?>(
        semanticLabel: s.loader,
        value: b.loader,
        options: [
          MsSelectOption<Loader?>(value: null, label: s.anyLoader),
          for (final l in packLoaders)
            MsSelectOption<Loader?>(value: l, label: loaderLabel(context, l)),
        ],
        onChanged: b.setLoader,
      ),
    );
    final mc = MsField(
      label: 'Minecraft',
      child: MsSelect<String?>(
        semanticLabel: 'Minecraft',
        value: b.mcVersion,
        options: [
          MsSelectOption<String?>(value: null, label: s.anyMc),
          for (final v in (b.mcVersions ?? const <String>[]).take(80))
            MsSelectOption<String?>(value: v, label: v),
        ],
        onChanged: b.setMcVersion,
      ),
    );
    final g = PixelScope.of(context);
    if (width >= packSplitWidth) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: g.d(12),
        children: [
          Expanded(child: search),
          SizedBox(width: g.d(220), child: sort),
          SizedBox(width: g.d(150), child: loader),
          SizedBox(width: g.d(130), child: mc),
        ],
      );
    }
    return MsStack(
      gap: 12,
      children: [
        search,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: g.d(12),
          children: [
            Expanded(flex: 3, child: sort),
            Expanded(flex: 2, child: loader),
            Expanded(flex: 2, child: mc),
          ],
        ),
      ],
    );
  }

  Widget _list(BuildContext context) {
    final s = context.s.packBrowser;
    if (b.error != null) {
      return Center(
        child: MsEmptyState(
          error: true,
          art: const MsArt(MsArts.crackedBlock),
          title: s.errorTitle,
          text: s.errorText,
          action: MsRow(
            gap: 8,
            children: [
              MsButton(
                label: context.s.actions.retry,
                variant: MsButtonVariant.primary,
                icon: const MsIcon(MsIcons.refresh),
                onPressed: b.reload,
              ),
              MsButton(
                label: s.useFile,
                onPressed: () => widget.c.setPackSource(NsPackSource.file),
              ),
            ],
          ),
        ),
      );
    }
    if (!b.loading && b.hits.isEmpty) {
      final filtered = b.query.isNotEmpty || b.loader != null || b.mcVersion != null;
      return Center(
        child: MsEmptyState(
          art: const MsArt(MsArts.emptyIsland),
          title: s.emptyTitle,
          text: s.emptyText,
          action: filtered ? MsButton(label: s.clearFilters, onPressed: _clearFilters) : null,
        ),
      );
    }
    final g = PixelScope.of(context);
    final n = b.loading ? 6 : b.hits.length + 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.only(bottom: g.d(8)),
          child: MsText.small(
            b.loading ? ' ' : s.results(b.total),
            tone: MsTextTone.secondary,
            tabular: true,
          ),
        ),
        Expanded(
          child: Semantics(
            label: s.listLabel,
            container: true,
            child: ListView.builder(
              controller: _scroll,
              // room for the extruded side and the focus outline of the cards
              padding: EdgeInsets.fromLTRB(g.d(4), g.d(4), g.d(8), g.d(8)),
              itemCount: n,
              itemBuilder: (context, i) {
                if (b.loading) return const PackRowSkeleton();
                if (i == b.hits.length) return _footer(context);
                final h = b.hits[i];
                return Padding(
                  padding: EdgeInsets.only(bottom: g.d(12)),
                  child: PackRow(
                    hit: h,
                    selected: b.selected?.projectId == h.projectId,
                    onTap: () => unawaited(b.select(h)),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _footer(BuildContext context) {
    final s = context.s.packBrowser;
    if (b.loadingMore) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: Center(child: MsSpinner()),
      );
    }
    if (b.moreError != null) {
      return MsRow(
        children: [
          MsText.small(s.moreError, tone: MsTextTone.err),
          MsButton(label: context.s.actions.retry, size: MsButtonSize.sm, onPressed: b.loadMore),
        ],
      );
    }
    if (!b.hasMore) return const SizedBox.shrink();
    return Center(
      child: MsButton(label: s.loadMore, onPressed: b.loadMore),
    );
  }
}
