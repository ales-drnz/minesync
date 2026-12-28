// First run: introduction on the left, on the right the connection to the hub
// in three steps (hub, ZeroTier network, ready). Nothing is saved until the
// user presses «Start»: first the hub is tried, then the user chooses where to
// keep the worlds.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../l10n/l10n.dart';
import '../state/app_state.dart';
import 'common.dart';

enum _Step { welcome, connecting, error, connected }

/// Reason why the connection failed.
enum _Failure { unreachable, timeout, notMember, other }

class FirstRunScreen extends StatefulWidget {
  const FirstRunScreen({super.key});

  @override
  State<FirstRunScreen> createState() => _FirstRunScreenState();
}

class _FirstRunScreenState extends State<FirstRunScreen> {
  late final TextEditingController _address;
  late final TextEditingController _worlds;
  late final bool _prefilled;
  var _step = _Step.welcome;
  var _attempt = 0;
  _Failure? _failure;
  String _details = '';
  String? _invalid;
  HubInfo? _info;
  var _spaces = 0;
  var _autostart = true;
  var _starting = false;
  var _showZt = false;

  @override
  void initState() {
    super.initState();
    final app = AppStateScope.read(context);
    final pre = app.config.hub ?? app.deps.env['MINESYNC_HUB'];
    _prefilled = pre != null && pre.isNotEmpty;
    _address = TextEditingController(text: pre ?? '');
    _worlds = TextEditingController(text: app.displayPath(app.worldsDir));
  }

  @override
  void dispose() {
    _address.dispose();
    _worlds.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final app = AppStateScope.read(context);
    final s = context.s.firstRun;
    final text = _address.text.trim();
    final Uri uri;
    try {
      uri = AppState.hubUri(text);
      if (text.isEmpty || uri.host.isEmpty) throw const FormatException();
    } on FormatException {
      setState(() => _invalid = s.addressInvalid);
      return;
    }
    final attempt = ++_attempt;
    setState(() {
      _invalid = null;
      _step = _Step.connecting;
    });
    try {
      final (info, spaces) = await app.probeHub(text);
      if (!mounted || attempt != _attempt) return;
      unawaited(app.probePc());
      setState(() {
        _info = info;
        _spaces = spaces.length;
        _step = _Step.connected;
      });
    } on Object catch (e) {
      if (!mounted || attempt != _attempt) return;
      setState(() {
        _failure = _classify(e);
        _details = '$uri\n$e';
        _step = _Step.error;
      });
    }
  }

  static _Failure _classify(Object e) => switch (e) {
    HubUnreachable(:final cause) when cause is TimeoutException => _Failure.timeout,
    HubUnreachable() => _Failure.unreachable,
    ApiError(:final code) when code == ErrorCode.unauthenticated || code == ErrorCode.forbidden =>
      _Failure.notMember,
    _ => _Failure.other,
  };

  void _cancel() => setState(() {
    _attempt++;
    _step = _Step.welcome;
  });

  Future<void> _start() async {
    final app = AppStateScope.read(context);
    setState(() => _starting = true);
    final shown = app.displayPath(app.worldsDir);
    final worlds = _worlds.text.trim();
    if (worlds.isNotEmpty && worlds != shown) await app.setWorldsDir(worlds);
    try {
      await app.deps.platform.autostart.setEnabled(_autostart);
    } on Object {
      // autostart can be fixed from the settings
    }
    try {
      await app.connectTo(_address.text);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _failure = _classify(e);
        _details = '$e';
        _step = _Step.error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final edge = pagePadding(context);
    // in the pane like every other page, without the navigation beside it
    return Padding(
      padding: EdgeInsets.fromLTRB(g.d(8), 0, g.d(8), g.d(8)),
      child: MsPane(
        page: true,
        child: LayoutBuilder(
          builder: (context, box) => box.maxWidth < g.d(880)
              ? SingleChildScrollView(
                  padding: EdgeInsets.all(edge),
                  child: MsStack(gap: 24, children: [const _Intro(), _panel(context)]),
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 2,
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(edge, edge, 0, edge),
                        child: _Intro(minHeight: (box.maxHeight - 2 * edge) / g.d(1)),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: SingleChildScrollView(
                        padding: EdgeInsets.symmetric(horizontal: g.d(48), vertical: edge),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: box.maxHeight - 2 * edge),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: g.d(600)),
                              child: _panel(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _panel(BuildContext context) {
    final s = context.s.firstRun;
    return Semantics(
      container: true,
      label: s.panelLabel,
      child: MsStack(
        gap: 24,
        children: [
          MsSteps(
            semanticLabel: s.stepsLabel,
            current: switch (_step) {
              _Step.welcome => 0,
              _Step.connecting => 1,
              // the hub answered only to a PC out of the network
              _Step.error => _failure == _Failure.notMember ? 1 : 0,
              _Step.connected => 2,
            },
            steps: [for (final step in s.steps) MsStep(step)],
          ),
          ...switch (_step) {
            _Step.welcome => _welcome(context),
            _Step.connecting => _connecting(context),
            _Step.error => _error(context),
            _Step.connected => _connected(context),
          },
          MsText(s.footer, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
        ],
      ),
    );
  }

  Widget _title(String title, List<MsSpan> text) => MsStack(
    gap: 8,
    children: [
      Semantics(header: true, child: MsText(title, role: MsTextRole.headline, fitWords: true)),
      MsText.rich(text),
    ],
  );

  List<Widget> _welcome(BuildContext context) {
    final s = context.s.firstRun;
    return [
      _title(s.welcomeTitle, [MsSpan(s.welcomeText)]),
      MsTextInput(
        key: const ValueKey('first-run-address'),
        label: s.addressLabel,
        help: _prefilled ? s.addressHintPrefilled : null,
        error: _invalid,
        icon: MsIcons.server,
        controller: _address,
        mono: true,
        autofocus: true,
        placeholder: '192.0.2.10:8084',
        onSubmitted: (_) => _connect(),
      ),
      MsWrap(
        children: [
          MsButton(label: s.connect, variant: MsButtonVariant.primary, onPressed: _connect),
          MsButton(
            label: s.whatIsZt,
            variant: MsButtonVariant.text,
            size: MsButtonSize.large,
            icon: _showZt ? MsIcons.chevDown : MsIcons.chev,
            onPressed: () => setState(() => _showZt = !_showZt),
          ),
        ],
      ),
      if (_showZt) MsText(s.ztExplain, tone: MsTextTone.secondary),
    ];
  }

  List<Widget> _connecting(BuildContext context) {
    final s = context.s.firstRun;
    final g = PixelScope.of(context);
    return [
      _title(s.connectingTitle, [MsSpan(s.connectingText)]),
      MsLoading(label: s.connectingTitle, child: const MsSkeleton(height: 12)),
      MsList(
        semanticLabel: s.connectingTitle,
        children: [
          MsListRow(
            leading: MsIcon(MsIcons.check, color: MsTheme.colorsOf(context).free),
            title: s.checkAddress,
          ),
          MsListRow(
            leading: SizedBox(
              width: g.d(24),
              child: Center(child: MsDots(MsTheme.colorsOf(context).onSurface)),
            ),
            title: s.checkReach,
          ),
          MsListRow(leading: const MsIcon(MsIcons.clock), title: s.checkWho),
        ],
      ),
      MsWrap(
        children: [
          MsButton(
            label: context.s.actions.cancel,
            size: MsButtonSize.large,
            autofocus: true,
            onPressed: _cancel,
          ),
        ],
      ),
    ];
  }

  List<Widget> _error(BuildContext context) {
    final strings = context.s;
    final s = strings.firstRun;
    final g = PixelScope.of(context);
    final (title, text, todo) = switch (_failure!) {
      _Failure.notMember => (s.errNotMemberTitle, s.errNotMemberText, s.todoNotMember),
      _Failure.unreachable => (
        s.errUnreachableTitle,
        s.errUnreachableText(_address.text.trim()),
        s.todoUnreachable,
      ),
      _Failure.timeout => (s.errTimeoutTitle, s.errTimeoutText, s.todoUnreachable),
      _Failure.other => (s.errOtherTitle, s.errOtherText, s.todoOther),
    };
    return [
      Semantics(liveRegion: true, child: _title(title, [MsSpan('$text ${s.untouched}')])),
      MsList(
        semanticLabel: s.whatToDo,
        children: [
          for (final (i, step) in todo.indexed)
            MsRowBox(
              child: Row(
                spacing: g.d(16),
                children: [
                  SizedBox(
                    width: g.d(24),
                    child: MsText('${i + 1}', role: MsTextRole.titleM),
                  ),
                  Expanded(child: RichLine(step)),
                ],
              ),
            ),
        ],
      ),
      MsWrap(
        children: [
          MsButton(
            label: strings.actions.retry,
            variant: MsButtonVariant.primary,
            icon: MsIcons.refresh,
            autofocus: true,
            onPressed: _connect,
          ),
          MsButton(
            label: s.changeAddress,
            size: MsButtonSize.large,
            onPressed: () => setState(() => _step = _Step.welcome),
          ),
          MsButton(
            label: s.copyDetails,
            variant: MsButtonVariant.text,
            size: MsButtonSize.large,
            icon: MsIcons.copy,
            onPressed: () => copyText(context, _details, done: s.copied),
          ),
        ],
      ),
    ];
  }

  List<Widget> _connected(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.firstRun;
    final info = _info!;
    final free = app.worldsDisk == null ? null : strings.fmt.size(app.worldsDisk!.free);
    return [
      _title(s.hello(info.me.name), [
        for (final (text, strong) in s.youAre(info.name, info.me.admin))
          MsSpan(text, strong: strong),
        MsSpan(' ${s.waiting(_spaces)}'),
      ]),
      MsTextInput(
        key: const ValueKey('first-run-worlds'),
        label: s.worldsLabel,
        help: s.worldsHint(free),
        icon: MsIcons.folder,
        controller: _worlds,
        mono: true,
      ),
      MsList(
        children: [
          MsCheckbox(
            value: _autostart,
            label: s.autostart,
            description: s.autostartText,
            onChanged: (v) => setState(() => _autostart = v),
          ),
        ],
      ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: MsKey(label: s.start, autofocus: true, onPressed: _starting ? null : _start),
      ),
    ];
  }
}

/// What the app is for, over its land.
class _Intro extends StatelessWidget {
  const _Intro({this.minHeight});

  /// Height to fill beside the steps, in dp; null above them, where only the
  /// words stay and the land leaves the room to the steps.
  final double? minHeight;

  @override
  Widget build(BuildContext context) {
    final s = context.s.firstRun;
    final colors = MsSlabColors.of(MsTheme.colorsOf(context), MsTone.play);
    return MsHero(
      colors: colors,
      minHeight: minHeight ?? 0,
      landscape: minHeight == null
          ? null
          : MsLandscape(id: 'first', colors: colors, lit: true, cell: 16, house: 14),
      top: MsStack(
        children: [
          Semantics(
            header: true,
            child: MsText(s.feat1Title, role: MsTextRole.headline, fitWords: true),
          ),
          MsText(s.feat2Title),
          MsText(s.feat3Title),
        ],
      ),
    );
  }
}
