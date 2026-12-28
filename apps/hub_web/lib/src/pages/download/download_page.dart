// Download (`/dl`): the desktop app for this PC (system recognized from the
// user agent), three steps, all platforms with SHA-256, requirements (ZeroTier,
// Java, space), automatic update and a note for phones. Without files in
// MINESYNC_DL: empty state.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../platform/client_os.dart';
import '../../widgets/feedback.dart';
import '../../state/hub_state.dart';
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

class _DownloadPageState extends State<DownloadPage> {
  late Future<DlListing> _listing;

  @override
  void initState() {
    super.initState();
    _listing = HubStateScope.read(context).api.downloads();
  }

  void _reload() => setState(() {
    _listing = HubStateScope.read(context).api.downloads();
  });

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
    return MsStack(
      gap: 32,
      children: [
        if (mine != null) _ThisPc(file: mine, os: client!.os, signedSums: listing.signedSums),
        if (client == null)
          MsAlert(tone: MsTone.play, icon: MsIcons.info, title: s.phoneTitle, text: s.phoneText),
        const _Steps(),
        MsStack(
          children: [
            MsSectionHead(s.allPlatforms),
            MsList(children: [for (final f in files) _FileRow(file: f)]),
            if (files.any((f) => f.sha256 != null)) _Integrity(files: files),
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

class _ThisPc extends StatelessWidget {
  const _ThisPc({required this.file, required this.os, required this.signedSums});
  final DlFile file;
  final DlOs os;
  final bool signedSums;

  @override
  Widget build(BuildContext context) {
    final s = context.s.download;
    final f = context.s.fmt;
    final name = s.osName(os);
    return MsSlab(
      colors: MsSlabColors.of(MsTheme.colorsOf(context), MsTone.free),
      child: MsSplitRow(
        start: MsStack(
          gap: 4,
          children: [
            MsText(s.forThisPc(name), tone: MsTextTone.secondary),
            MsText(s.appFor(name), role: MsTextRole.titleL, fitWords: true),
            MsText(s.osDetail(os), tone: MsTextTone.secondary),
            MsText(
              [?file.version, f.size(file.size), if (signedSums) s.signedSums].join(', '),
              role: MsTextRole.bodyS,
              tone: MsTextTone.secondary,
            ),
            MsText(file.name, role: MsTextRole.mono, tone: MsTextTone.secondary),
          ],
        ),
        end: MsButton(
          label: s.downloadFor(name),
          variant: MsButtonVariant.primary,
          icon: MsIcons.download,
          onPressed: () => _download(context, file),
        ),
      ),
    );
  }
}

class _Steps extends StatelessWidget {
  const _Steps();

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s.download;
    final origin = app.platform.origin.toString().replaceAll(RegExp(r'/$'), '');
    return MsStack(
      children: [
        MsSectionHead(s.stepsTitle),
        MsList(
          children: [
            for (final (i, (title, text)) in [
              (s.step1, s.step1Text),
              (s.step2, s.step2Text(origin)),
              (s.step3, s.step3Text),
            ].indexed)
              MsListRow(
                leading: MsText('${i + 1}', role: MsTextRole.titleM),
                title: title,
                meta: [text],
              ),
          ],
        ),
      ],
    );
  }
}

class _FileRow extends StatelessWidget {
  const _FileRow({required this.file});
  final DlFile file;

  @override
  Widget build(BuildContext context) {
    final s = context.s.download;
    return MsListRow(
      leading: MsIcon(osIcon(file.os), size: 24),
      title: _osLabel(s, file),
      meta: [s.osDetail(file.os), context.s.fmt.size(file.size)],
      below: MsText(file.name, role: MsTextRole.mono, tone: MsTextTone.secondary),
      trailing: MsButton(
        label: s.download,
        icon: MsIcons.download,
        semanticLabel: '${s.download} ${file.name}',
        onPressed: () => _download(context, file),
      ),
    );
  }
}

class _Integrity extends StatefulWidget {
  const _Integrity({required this.files});
  final List<DlFile> files;

  @override
  State<_Integrity> createState() => _IntegrityState();
}

class _IntegrityState extends State<_Integrity> {
  var _open = false;

  @override
  Widget build(BuildContext context) {
    final s = context.s.download;
    return MsStack(
      children: [
        MsWrap(
          children: [
            MsButton(
              label: _open ? s.integrityHide : s.integrity,
              icon: MsIcons.shield,
              onPressed: () => setState(() => _open = !_open),
            ),
          ],
        ),
        // name above the fingerprint, which wraps in full: no ellipsis
        if (_open)
          MsList(
            children: [
              for (final f in widget.files)
                if (f.sha256 != null)
                  MsListRow(
                    title: f.name,
                    below: MsText(f.sha256!, role: MsTextRole.mono, tone: MsTextTone.secondary),
                    trailing: MsButton.icon(
                      icon: MsIcons.copy,
                      label: '${s.copyHash} ${f.name}',
                      onPressed: () => copyToClipboard(context, f.sha256!),
                    ),
                  ),
            ],
          ),
      ],
    );
  }
}
