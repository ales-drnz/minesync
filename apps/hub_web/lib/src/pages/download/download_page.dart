// Download (`/dl`): the desktop app for this PC (system recognized from the
// user agent), three steps, all platforms with SHA-256 and a note for phones.
// Without files in MINESYNC_DL: empty state.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../platform/client_os.dart';
import '../../shell/numbered_steps.dart';
import '../../state/hub_state.dart';
import '../../state/retry_when_online.dart';
import '../../widgets/feedback.dart';
import '../../widgets/page.dart';

MsIconData osIcon(DlOs os) => switch (os) {
  DlOs.windows => MsIcons.osWindows,
  DlOs.macos => MsIcons.osMac,
  DlOs.linux => MsIcons.terminal,
};

class DownloadPage extends StatefulWidget {
  const DownloadPage({super.key});

  @override
  State<DownloadPage> createState() => _DownloadPageState();
}

class _DownloadPageState extends State<DownloadPage> with RetryWhenOnline {
  late Future<DlListing> _listing;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _listing = watched(HubStateScope.read(context).api.downloads());
  }

  void _reload() => setState(_load);

  @override
  void retryFailed() => _load();

  @override
  Widget build(BuildContext context) {
    final s = context.s.download;
    return PageBody(
      title: s.pageTitle,
      children: [
        MsPageHead(title: s.title, text: s.lead),
        FutureBuilder<DlListing>(
          future: _listing,
          builder: (context, snap) {
            if (snap.hasError) {
              return MsAlert(
                tone: MsTone.error,
                title: s.loadError,
                text: errorText(context.s, snap.error!),
                actions: [
                  MsButton(
                    label: context.s.actions.retry,
                    icon: MsIcons.refresh,
                    onPressed: _reload,
                  ),
                ],
              );
            }
            if (!snap.hasData) {
              return MsLoading(
                label: context.s.actions.loading,
                child: const MsStack(
                  gap: 12,
                  children: [MsSkeleton(part: .6, height: 28), MsSkeleton(), MsSkeleton(part: .8)],
                ),
              );
            }
            return _Listing(listing: snap.data!);
          },
        ),
      ],
    );
  }
}

class _Listing extends StatelessWidget {
  const _Listing({required this.listing});
  final DlListing listing;

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s.download;
    final files = listing.files;
    final client = ClientOs.detect(app.platform.userAgent);
    final mine = client?.pick(files);
    if (files.isEmpty) {
      return MsEmptyState(
        icon: MsIcons.download,
        title: s.noneTitle,
        text: app.isAdmin ? s.noneAdmin : s.noneMember,
      );
    }
    final origin = app.platform.origin.toString().replaceAll(RegExp(r'/$'), '');
    return MsStack(
      gap: 32,
      children: [
        if (mine != null) _ThisPc(file: mine, signedSums: listing.signedSums),
        if (client == null)
          MsAlert(tone: MsTone.play, icon: MsIcons.info, title: s.phoneTitle, text: s.phoneText),
        MsColumns(
          children: [
            (
              1,
              MsStack(
                gap: 0,
                children: [
                  MsSectionHead(s.stepsTitle),
                  NumberedSteps([
                    (s.step1, s.step1Text),
                    (s.step2, s.step2Text(origin)),
                    (s.step3, s.step3Text),
                  ]),
                ],
              ),
            ),
            (1, _AllPlatforms(files: files)),
          ],
        ),
      ],
    );
  }
}

void _download(BuildContext context, DlFile f) {
  final app = HubStateScope.read(context);
  app.platform.download(app.api.downloadUrl(f.name), filename: f.name);
}

String _osLabel(DownloadStrings s, DlFile f) =>
    f.arch == null || f.arch == 'universal' ? s.osName(f.os) : '${s.osName(f.os)} (${f.arch})';

/// The system of who is looking: the one thing this page is for.
class _ThisPc extends StatelessWidget {
  const _ThisPc({required this.file, required this.signedSums});
  final DlFile file;
  final bool signedSums;

  @override
  Widget build(BuildContext context) {
    final s = context.s.download;
    final os = s.osName(file.os);
    final colors = MsSlabColors.of(MsTheme.colorsOf(context), MsTone.neutral);
    final phone = MsTheme.phoneOf(context);
    final text = MsStack(
      gap: 0,
      children: [
        MsText(s.forThisPc),
        SizedBox(height: PixelScope.of(context).d(8)),
        Semantics(
          header: true,
          child: MsText(s.appFor(os, file.version), role: MsTextRole.titleL, fitWords: true),
        ),
        MsText(
          [
            s.osDetail(file.os),
            context.s.fmt.size(file.size),
            if (signedSums) s.signedSums,
          ].join(', '),
        ),
      ],
    );
    final key = MsKey(
      label: s.downloadFor(os),
      icon: MsIcons.download,
      expand: phone,
      onPressed: () => _download(context, file),
    );
    return MsHero(
      colors: colors,
      minHeight: 0,
      landscape: MsLandscape(id: 'download', colors: colors),
      top: phone ? text : MsSplitRow(start: text, end: key, minStart: 320),
      bottom: phone ? key : null,
    );
  }
}

/// Every file; their fingerprints when asked for.
class _AllPlatforms extends StatefulWidget {
  const _AllPlatforms({required this.files});
  final List<DlFile> files;

  @override
  State<_AllPlatforms> createState() => _AllPlatformsState();
}

class _AllPlatformsState extends State<_AllPlatforms> {
  var _hashes = false;

  @override
  Widget build(BuildContext context) {
    final s = context.s.download;
    return MsStack(
      gap: 0,
      children: [
        MsSectionHead(
          s.allPlatforms,
          trailing: widget.files.every((f) => f.sha256 == null)
              ? null
              : MsButton(
                  label: _hashes ? s.integrityHide : s.integrity,
                  size: MsButtonSize.small,
                  onPressed: () => setState(() => _hashes = !_hashes),
                ),
        ),
        MsList(children: [for (final f in widget.files) _row(context, f)]),
      ],
    );
  }

  Widget _row(BuildContext context, DlFile f) {
    final s = context.s.download;
    final sha = _hashes ? f.sha256 : null;
    return MsListRow(
      leading: MsIcon(osIcon(f.os), size: 32),
      title: _osLabel(s, f),
      meta: [s.osDetail(f.os), context.s.fmt.size(f.size)],
      below: MsStack(
        gap: 8,
        children: [
          MsText(f.name, role: MsTextRole.mono, tone: MsTextTone.secondary),
          if (sha != null)
            // in full on more lines: no ellipsis
            Row(
              spacing: PixelScope.of(context).d(8),
              children: [
                Expanded(
                  child: MsText(sha, role: MsTextRole.mono, tone: MsTextTone.secondary),
                ),
                MsButton.icon(
                  icon: MsIcons.copy,
                  label: '${s.copyHash} ${f.name}',
                  onPressed: () => copyToClipboard(context, sha),
                ),
              ],
            ),
        ],
      ),
      trailing: MsButton(
        label: s.download,
        icon: MsIcons.download,
        semanticLabel: '${s.download} ${f.name}',
        onPressed: () => _download(context, f),
      ),
    );
  }
}
