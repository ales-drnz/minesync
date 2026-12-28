// Details of the chosen modpack: description, links and version.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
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
    return MsSlot(
      padding: const EdgeInsets.all(16),
      child: SizedBox.expand(child: body),
    );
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
              variant: MsButtonVariant.ghost,
              size: MsButtonSize.sm,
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
                  MsText.h3(h.title, maxLines: 2),
                  if (h.author.isNotEmpty) MsText.small(s.by(h.author), tone: MsTextTone.secondary),
                  packMeta(context, h),
                ],
              ),
            ),
          ],
        ),
        if (b.projectError != null && b.versionsError != null)
          MsAlert(
            title: s.detailsError,
            tone: MsAlertTone.err,
            actions: [
              MsButton(
                label: context.s.actions.retry,
                size: MsButtonSize.sm,
                onPressed: b.retryDetails,
              ),
            ],
          )
        else
          _versionPicker(context),
        if (c.importError != null)
          MsAlert(
            title: context.s.newServer.importError,
            text: '${c.importError}',
            tone: MsAlertTone.err,
          ),
        if (c.importing)
          ValueListenableBuilder(
            valueListenable: c.packProgress,
            builder: (context, v, _) {
              final (got, total) = v ?? (0, 0);
              final fmt = context.s.fmt;
              return MsStack(
                gap: 4,
                children: [
                  MsProgress(value: total > 0 ? (got / total).clamp(0.0, 1.0) : null),
                  MsText.small(
                    total > 0
                        ? s.downloading(fmt.size(got), fmt.size(total))
                        : s.downloading(null, null),
                    tone: MsTextTone.secondary,
                    tabular: true,
                  ),
                ],
              );
            },
          ),
        if (h.serverSide == MrEnv.unsupported)
          MsAlert(
            title: s.clientOnlyChip,
            text: s.clientOnlyNote,
            icon: const MsIcon(MsIcons.players),
          ),
        if (h.description.isNotEmpty) MsText(decodeHtmlEntities(h.description)),
        if (b.detailsLoading && b.projectError == null)
          const MsStack(
            gap: 8,
            children: [
              MsSkeleton(height: 14),
              MsSkeleton(height: 14),
              MsSkeleton(widthFactor: .6, height: 14),
            ],
          )
        else if (text != null)
          _Description(text: text),
        MsRow(
          gap: 8,
          children: [
            for (final (label, url) in links)
              MsButton(
                label: label,
                size: MsButtonSize.sm,
                variant: MsButtonVariant.ghost,
                icon: const MsIcon(MsIcons.globe),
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
        tone: MsAlertTone.err,
        actions: [
          MsButton(
            label: context.s.actions.retry,
            size: MsButtonSize.sm,
            onPressed: b.retryDetails,
          ),
        ],
      );
    }
    if (vs.isEmpty) return MsAlert(title: s.noVersions, tone: MsAlertTone.warn);
    final visible = b.visibleVersions;
    return MsStack(
      gap: 12,
      children: [
        MsField(
          label: s.version,
          child: MsSelect<String>(
            semanticLabel: s.version,
            value: b.version?.id,
            options: [
              for (final v in visible)
                MsSelectOption(value: v.id, label: _versionLabel(context, v)),
            ],
            onChanged: c.importing
                ? null
                : (id) => b.chooseVersion(visible.firstWhere((v) => v.id == id)),
          ),
        ),
        MsSwitch(value: b.showBeta, label: s.showBeta, onChanged: b.setShowBeta),
        MsButton(
          label: s.use,
          variant: MsButtonVariant.primary,
          block: true,
          icon: const MsIcon(MsIcons.check),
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
    if (text.isEmpty) return MsText.small(s.noDescription, tone: MsTextTone.secondary);
    return MsStack(
      gap: 8,
      children: [
        for (final b in text.blocks)
          switch (b.kind) {
            MdBlockKind.heading => Padding(
              padding: EdgeInsets.only(top: PixelScope.of(context).d(8)),
              child: MsText(b.text, weight: 700),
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
