// Details of the chosen modpack: description, links and version.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../common.dart';
import '../modpack/mod_labels.dart';
import 'pack_icon.dart';
import 'pack_row.dart';

class PackDetails extends StatelessWidget {
  const PackDetails({required this.c, required this.narrow});
  final NewServerController c;
  final bool narrow;

  PackBrowser get b => c.browser;

  @override
  Widget build(BuildContext context) {
    final s = context.s.packBrowser;
    final h = b.selected;
    final g = PixelScope.of(context);
    final Widget body;
    if (h == null) {
      // compact empty state at the top, not an illustration at half height
      body = Align(
        alignment: Alignment.topLeft,
        child: Row(
          children: [
            const MsIcon(MsIcons.mods),
            const PixelGap(12, 0),
            Expanded(child: MsText(s.pickHint, tone: MsTextTone.secondary)),
          ],
        ),
      );
    } else {
      body = SingleChildScrollView(
        padding: EdgeInsets.all(g.d(4)),
        child: _detailsBody(context, h),
      );
    }
    return MsPane(padding: 16, child: SizedBox.expand(child: body));
  }

  Widget _detailsBody(BuildContext context, MrSearchHit h) {
    final s = context.s.packBrowser;
    final app = AppStateScope.of(context);
    final p = b.project;
    final open = app.modpackEnv.tools.openUrl;
    final text = p == null ? null : _plain(p.body);
    final links = <(String, String)>[
      (s.openPage, p?.pageUrl ?? h.pageUrl),
      if (p?.sourceUrl case final u?) (s.source, u),
      if (p?.issuesUrl case final u?) (s.issues, u),
      if (p?.wikiUrl case final u?) (s.wiki, u),
      if (p?.discordUrl case final u?) (s.discord, u),
      for (final l in (text?.links ?? const <MdLink>[]).take(8))
        (l.text.length > 40 ? '${l.text.substring(0, 39)}…' : l.text, l.url),
    ];
    return MsStack(
      gap: 16,
      children: [
        if (narrow)
          Align(
            alignment: Alignment.centerLeft,
            child: MsButton(
              label: s.backToList,
              variant: MsButtonVariant.text,
              size: MsButtonSize.small,
              onPressed: b.clearSelection,
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PackIcon(url: h.iconUrl, seed: h.slug, size: 72),
            const PixelGap(16, 0),
            Expanded(
              child: MsStack(
                gap: 4,
                children: [
                  MsText(h.title, role: MsTextRole.titleS, maxLines: 2),
                  if (h.author.isNotEmpty)
                    MsText(s.by(h.author), role: MsTextRole.bodyS, tone: MsTextTone.secondary),
                  packMeta(context, h),
                ],
              ),
            ),
          ],
        ),
        if (b.projectError != null && b.versionsError != null)
          MsAlert(
            title: s.detailsError,
            tone: MsTone.error,
            actions: [MsButton(label: context.s.actions.retry, onPressed: b.retryDetails)],
          )
        else
          _versionPicker(context),
        if (c.importError != null)
          MsAlert(
            title: context.s.newServer.importError,
            text: '${c.importError}',
            tone: MsTone.error,
          ),
        if (c.importing)
          ValueListenableBuilder(
            valueListenable: c.packProgress,
            builder: (context, v, _) {
              final (got, total) = v ?? (0, 0);
              final fmt = context.s.fmt;
              return total > 0
                  ? MsProgress(
                      value: (got / total).clamp(0.0, 1.0),
                      label: s.downloading(fmt.size(got), fmt.size(total)),
                    )
                  : LoadingNote(s.downloading(null, null));
            },
          ),
        if (h.serverSide == MrEnv.unsupported)
          MsAlert(title: s.clientOnlyChip, text: s.clientOnlyNote, icon: MsIcons.players),
        if (h.description.isNotEmpty) MsText(decodeHtmlEntities(h.description)),
        if (b.detailsLoading && b.projectError == null)
          const MsStack(
            gap: 8,
            children: [
              MsSkeleton(height: 14),
              MsSkeleton(height: 14),
              MsSkeleton(part: .6, height: 14),
            ],
          )
        else if (text != null)
          _Description(text: text),
        MsWrap(
          children: [
            for (final (label, url) in links)
              MsButton(
                label: label,
                size: MsButtonSize.small,
                variant: MsButtonVariant.text,
                icon: MsIcons.globe,
                onPressed: () => unawaited(open(url)),
              ),
          ],
        ),
      ],
    );
  }

  Widget _versionPicker(BuildContext context) {
    final s = context.s.packBrowser;
    final vs = b.versions;
    if (vs == null) return const MsSkeleton(height: 40);
    if (b.versionsError != null && b.projectError == null) {
      return MsAlert(
        title: s.versionsError,
        tone: MsTone.error,
        actions: [MsButton(label: context.s.actions.retry, onPressed: b.retryDetails)],
      );
    }
    if (vs.isEmpty) return MsAlert(title: s.noVersions, tone: MsTone.stale);
    final visible = b.visibleVersions;
    return MsStack(
      gap: 12,
      children: [
        MsSelect<String>(
          label: s.version,
          value: b.version?.id,
          options: [
            for (final v in visible) MsSelectOption(value: v.id, label: _versionLabel(context, v)),
          ],
          onChanged: c.importing
              ? null
              : (id) => b.chooseVersion(visible.firstWhere((v) => v.id == id)),
        ),
        MsCheckbox(value: b.showBeta, label: s.showBeta, onChanged: b.setShowBeta),
        MsButton(
          label: s.use,
          variant: MsButtonVariant.primary,
          expand: true,
          icon: MsIcons.check,
          loading: c.importing,
          onPressed: b.version == null || c.importing ? null : c.usePack,
        ),
      ],
    );
  }

  String _versionLabel(BuildContext context, MrVersion v) {
    final s = context.s.packBrowser;
    final loaders = [
      for (final l in packLoaders)
        if (v.loaders.contains(mrLoader(l))) loaderLabel(context, l),
    ].join(', ');
    return s.versionOption(
      v.versionNumber.isEmpty ? v.name : v.versionNumber,
      latestMc(v.gameVersions) ?? '?',
      loaders,
      v.versionType == MrVersionType.release ? null : v.versionType.name,
    );
  }
}

/// The long description in plain text.
class _Description extends StatelessWidget {
  const _Description({required this.text});
  final PlainText text;

  @override
  Widget build(BuildContext context) {
    final s = context.s.packBrowser;
    if (text.isEmpty) return MsText(s.noDescription, tone: MsTextTone.secondary);
    return MsStack(
      gap: 8,
      children: [
        for (final b in text.blocks)
          switch (b.kind) {
            MdBlockKind.heading => Padding(
              padding: EdgeInsets.only(top: PixelScope.of(context).d(8)),
              child: MsText(b.text, strong: true),
            ),
            MdBlockKind.bullet => MsText('•  ${b.text}', tone: MsTextTone.secondary),
            MdBlockKind.paragraph => MsText(b.text, tone: MsTextTone.secondary),
          },
      ],
    );
  }
}

// a modpack's description can be long: it is parsed once, not on every
// rebuild of the wizard
String? _plainKey;

PlainText? _plainValue;

PlainText _plain(String body) {
  if (body != _plainKey || _plainValue == null) {
    _plainKey = body;
    _plainValue = plainMarkdown(body);
  }
  return _plainValue!;
}
