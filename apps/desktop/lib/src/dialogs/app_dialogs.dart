// The app's critical dialogs (canvas "AppDialogs"): each message says what
// happened, what is safe and what to do. The button focused on opening is the
// safe one; Esc is the same as «Cancel».
import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../app.dart' show ToastScope;
import '../l10n/l10n.dart';
import '../platform/platform.dart' show UpdateService;
import '../state/app_state.dart';

/// Body paragraph of a dialog.
Widget _p(String text, {MsTextTone tone = MsTextTone.primary, bool small = false}) =>
    small ? MsText.small(text, tone: tone) : MsText(text, tone: tone);

// --- 1 · conflict ------------------------------------------------------------

/// Conflict data shown in the dialog.
@immutable
final class ConflictFacts {
  const ConflictFacts({
    required this.server,
    required this.folder,
    required this.changed,
    required this.removed,
    required this.base,
    required this.head,
    this.lastAuthor,
  });

  factory ConflictFacts.of(SessionController s, {String? lastAuthor}) => ConflictFacts(
    server: s.name,
    folder: s.folder,
    changed: s.conflict?.changed.length ?? 0,
    removed: s.conflict?.removed.length ?? 0,
    base: s.conflict?.base,
    head: s.conflict?.head ?? 0,
    lastAuthor: lastAuthor,
  );

  final String server;
  final String folder;
  final int changed;
  final int removed;
  final int? base;
  final int head;

  /// Who uploaded the hub's latest version (and when), if known.
  final String? lastAuthor;
}

/// Local changes that never reached the hub, with the hub having moved on:
/// three choices. «Upload local changes as a new version…» asks for a second confirmation.
class ConflictDialog extends StatefulWidget {
  const ConflictDialog({super.key, required this.facts, required this.onChoice});

  final ConflictFacts facts;
  final ValueChanged<ConflictChoice> onChoice;

  @override
  State<ConflictDialog> createState() => _ConflictDialogState();
}

class _ConflictDialogState extends State<ConflictDialog> {
  bool _second = false;

  @override
  Widget build(BuildContext context) {
    final t = context.s.dialogs;
    final f = widget.facts;
    if (_second) {
      return MsDialog(
        key: const ValueKey('conflict2'),
        title: t.conflict2Title,
        step: t.conflict2Step,
        tone: MsDialogTone.danger,
        icon: const MsIcon(MsIcons.upload),
        onDismiss: () => setState(() => _second = false),
        body: MsStack(
          gap: 12,
          children: [
            _p(t.conflict2Text),
            MsFacts([
              MsFact(t.uploading, t.uploadingValue(f.changed, f.removed)),
              MsFact(t.replaced, t.replacedValue(f.lastAuthor)),
              MsFact(t.goBack, t.goBackValue),
            ]),
            _p(t.conflict2Hint, tone: MsTextTone.secondary, small: true),
          ],
        ),
        actions: [
          MsButton(
            label: t.noGoBack,
            autofocus: true,
            onPressed: () => setState(() => _second = false),
          ),
          MsButton(
            label: t.confirmKeepMine,
            variant: MsButtonVariant.danger,
            onPressed: () => widget.onChoice(ConflictChoice.keepMine),
          ),
        ],
      );
    }
    return MsDialog(
      key: const ValueKey('conflict1'),
      title: t.conflictTitle,
      tone: MsDialogTone.warn,
      icon: const MsIcon(MsIcons.warn),
      stackedActions: true,
      onDismiss: () => widget.onChoice(ConflictChoice.cancel),
      body: MsStack(
        gap: 12,
        children: [
          _p(t.conflictText(f.server)),
          MsFacts([MsFact(t.changedFiles, '${f.changed}'), MsFact(t.removedFiles, '${f.removed}')]),
        ],
      ),
      actions: [
        MsButton(
          label: t.useHub,
          variant: MsButtonVariant.primary,
          block: true,
          autofocus: true,
          onPressed: () => widget.onChoice(ConflictChoice.useHub),
        ),
        MsButton(
          label: t.keepMine,
          variant: MsButtonVariant.danger,
          block: true,
          onPressed: () => setState(() => _second = true),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: MsButton(label: t.cancel, onPressed: () => widget.onChoice(ConflictChoice.cancel)),
        ),
      ],
    );
  }
}

/// Shows the conflict dialog; Esc or «Cancel» give [ConflictChoice.cancel].
Future<ConflictChoice> showConflictDialog(BuildContext context, ConflictFacts facts) async {
  final r = await showMsDialog<ConflictChoice>(
    context: context,
    builder: (ctx) => ConflictDialog(facts: facts, onChoice: (c) => Navigator.of(ctx).pop(c)),
  );
  return r ?? ConflictChoice.cancel;
}

// --- 3-4 · force and play ----------------------------------------------------

/// Double confirmation to take someone else's lock (without typing the name).
/// True only after the second confirmation.
Future<bool> showForceDialog(
  BuildContext context, {
  required String server,
  required LockHolder lock,
  GenerationSummary? head,
  DateTime? now,
}) {
  final t = context.s.dialogs;
  final ss = context.s.session;
  final friends = lock.info.players.where((p) => p != lock.name).length;
  final at = now ?? DateTime.now();
  final headAt = head == null ? null : DateTime.fromMillisecondsSinceEpoch(head.ts);
  final f = context.s.fmt;
  final ago = headAt == null || f.otherDay(headAt, at) ? null : ss.ago(at.difference(headAt));
  return showMsTwoStepConfirm(
    context: context,
    secondCancelGoesBack: false,
    first: MsConfirmStep(
      step: lock.stale ? t.forceStep1Stale : t.forceStep1,
      title: t.forceTitle(server),
      icon: const MsIcon(MsIcons.unlock),
      cancelLabel: t.cancel,
      confirmLabel: t.continueLabel,
      body: MsStack(
        gap: 12,
        children: [
          MsRow(
            wrap: false,
            children: [
              MsAvatar(lock.name, semanticLabel: ss.avatarOf(lock.name)),
              Expanded(
                child: _p(
                  lock.stale ? t.forceTextStale(lock.name) : t.forceText(lock.name, friends),
                ),
              ),
            ],
          ),
          MsFacts([
            if (headAt != null) MsFact(t.lastSafe, t.lastSafeValue(ago, f.clockOn(headAt, at))),
            MsFact(t.risk, t.riskValue(lock.name)),
          ]),
          if (!lock.stale) _p(t.forceHint, tone: MsTextTone.secondary, small: true),
        ],
      ),
    ),
    second: MsConfirmStep(
      step: t.forceStep2,
      title: t.forceTitle2,
      icon: const MsIcon(MsIcons.warn),
      cancelLabel: t.noWait,
      confirmLabel: t.yesForce,
      confirmIcon: const MsIcon(MsIcons.play),
      body: MsStack(
        gap: 12,
        children: [
          _p(t.forceText2),
          MsFacts([
            MsFact(lock.name, t.disconnected(friends)),
            MsFact(t.mayLose, t.mayLoseValue),
            if (headAt != null && ago != null) MsFact(t.lastHubSave, '${hhmm(headAt)} ($ago)'),
            if (head != null) MsFact(t.then, t.thenValue(server)),
          ]),
        ],
      ),
    ),
  );
}

// --- 5 · close with an active session ----------------------------------------

/// App close during a session: the clean shutdown starts by itself (up to
/// 60 s) and the dialog closes at the end.
class QuitDialog extends StatefulWidget {
  const QuitDialog({
    super.key,
    required this.session,
    required this.onDone,
    required this.onBackground,
    this.max = const Duration(seconds: 60),
    this.autoStop = true,
  });

  final SessionController session;

  /// Session finished (or time ran out): the app can close.
  final VoidCallback onDone;

  /// «Continue in the background»: the window hides, the shutdown goes on.
  final VoidCallback onBackground;
  final Duration max;

  /// Starts the shutdown on opening (false in previews).
  final bool autoStop;

  @override
  State<QuitDialog> createState() => _QuitDialogState();
}

class _QuitDialogState extends State<QuitDialog> {
  @override
  void initState() {
    super.initState();
    if (widget.autoStop) {
      // in a microtask, outside build (the shutdown notifies the state right
      // away) but without waiting for a frame: with the window hidden none
      // would arrive
      Future.microtask(() {
        unawaited(
          widget.session.stopAndWait(max: widget.max).then((finished) {
            if (!mounted) return;
            // time ran out with the final upload still running: closing now
            // would leave the lock taken and the world not saved on the hub, so
            // we continue in the background and the app exits when the session
            // ends
            finished ? widget.onDone() : widget.onBackground();
          }),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.s.dialogs;
    return ListenableBuilder(
      listenable: widget.session,
      builder: (context, _) {
        final s = widget.session;
        final c = MsTheme.colorsOf(context);
        // phases: notice (at once), saving (server stopping), upload, release
        final step = switch (s.phase) {
          SessionPhase.stopping => 1,
          SessionPhase.finalPush => 2,
          SessionPhase.ended || SessionPhase.failed || SessionPhase.cancelled => 4,
          _ => 1,
        };
        final up = s.upload;
        Widget row(int i, String label) {
          final done = i < step;
          final now = i == step;
          return MsRow(
            wrap: false,
            gap: 12,
            children: [
              SizedBox(
                width: PixelScope.of(context).d(16),
                child: done
                    ? MsIcon(MsIcons.check, color: c.ok)
                    : now
                    ? MsSpinner(color: c.accent)
                    : MsIcon(MsIcons.stop, color: c.text3),
              ),
              Expanded(
                child: MsText(label, tone: done || now ? MsTextTone.primary : MsTextTone.tertiary),
              ),
              if (now && i == 2 && up != null)
                MsText.small('${(up.fraction * 100).round()}%', tabular: true),
            ],
          );
        }

        return MsDialog(
          title: t.quitTitle,
          icon: const MsIcon(MsIcons.save),
          onDismiss: () {},
          body: MsStack(
            gap: 12,
            children: [
              _p(t.quitText(s.name)),
              Semantics(
                container: true,
                liveRegion: true,
                child: MsStack(
                  gap: 4,
                  children: [
                    row(0, t.quitStepPlayers),
                    row(1, t.quitStepSave),
                    row(2, t.quitStepUpload),
                    row(3, t.quitStepRelease),
                  ],
                ),
              ),
              if (up != null)
                MsProgress(value: up.fraction, semanticLabel: t.quitProgress)
              else
                MsProgress.indeterminate(semanticLabel: t.quitProgress),
              _p(t.quitHint, tone: MsTextTone.secondary, small: true),
            ],
          ),
          actions: [
            MsButton(
              label: t.quitBackground,
              variant: MsButtonVariant.ghost,
              onPressed: widget.onBackground,
            ),
          ],
        );
      },
    );
  }
}

/// To be wired to `PlatformServices.window.onCloseRequested`: without an
/// active session it returns true at once; with a session it shows the
/// shutdown in progress (first it shows the window, if it was in the system
/// tray) and returns true when the world is on the hub.
/// «Continue in the background», or the time [max] running out with the shutdown still going,
/// hides the window and returns false; the app closes by itself when the
/// session ends if [onFinishedInBackground] does so.
Future<bool> confirmQuit(
  BuildContext context, {
  Duration max = const Duration(seconds: 60),
  VoidCallback? onFinishedInBackground,
}) async {
  final app = AppStateScope.read(context);
  final s = app.session;
  if (s == null || !s.active) return true;
  // «Quit» from the system tray with the window hidden: without showing it
  // the dialog is not seen and, with the window hidden, Flutter draws no
  // frames, so the shutdown would never start
  unawaited(app.deps.platform.window.show());
  final r = await showMsDialog<bool>(
    context: context,
    builder: (ctx) => QuitDialog(
      session: s,
      max: max,
      onDone: () => Navigator.of(ctx).pop(true),
      onBackground: () {
        Navigator.of(ctx).pop(false);
        unawaited(app.deps.platform.window.hide());
        if (onFinishedInBackground != null) unawaited(s.done.then((_) => onFinishedInBackground()));
      },
    ),
  );
  return r ?? false;
}

// --- 2 · update ready --------------------------------------------------------

class UpdateReadyDialog extends StatelessWidget {
  const UpdateReadyDialog({
    super.key,
    required this.version,
    required this.notes,
    required this.onRestart,
    required this.onLater,
    this.stage = UpdateStage.ready,
    this.progress,
  });

  final String version;
  final List<String> notes;
  final VoidCallback onRestart;
  final VoidCallback onLater;

  /// Ready, still downloading (with [progress]) or download failed.
  final UpdateStage stage;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final t = context.s.dialogs;
    final ready = stage == UpdateStage.ready;
    return MsDialog(
      title: ready ? t.updateTitle(version) : t.updateFoundTitle(version),
      icon: const MsIcon(MsIcons.download),
      onDismiss: onLater,
      body: MsStack(
        gap: 12,
        children: [
          switch (stage) {
            UpdateStage.ready => _p(t.updateText),
            UpdateStage.downloading => _p(t.updateDownloading),
            UpdateStage.failed => _p(t.updateFailed, tone: MsTextTone.secondary),
          },
          if (stage == UpdateStage.downloading)
            progress == null
                ? MsProgress.indeterminate(semanticLabel: t.updateDownloading)
                : MsProgress(
                    value: progress!,
                    semanticLabel: t.updateDownloading,
                    valueLabel: '${(progress! * 100).round()}%',
                  ),
          if (notes.isNotEmpty)
            Semantics(
              label: t.updateNotes,
              container: true,
              child: MsStack(gap: 8, children: [for (final n in notes) MsText(n)]),
            ),
          _p(t.updateHint(version), tone: MsTextTone.secondary, small: true),
        ],
      ),
      actions: [
        MsButton(label: t.notNow, onPressed: onLater),
        if (stage != UpdateStage.failed)
          MsButton(
            label: t.restartNow,
            variant: MsButtonVariant.primary,
            autofocus: ready,
            onPressed: ready ? onRestart : null,
          ),
      ],
    );
  }
}

/// Update stage shown by [UpdateReadyDialog].
enum UpdateStage { downloading, ready, failed }

/// «Restart now» / «Not now». Never during a session: with a server running it
/// returns false without showing anything (the chip in the bar remains).
/// With [updates] the dialog follows the download: it opens as soon as the new
/// version is found and the restart is enabled when it is ready.
Future<bool> showUpdateReady(
  BuildContext context, {
  required String version,
  List<String> notes = const [],
  UpdateService? updates,
}) async {
  if (AppStateScope.read(context).hosting) return false;
  Widget dialog(BuildContext ctx, UpdateStage stage, String v, double? progress) =>
      UpdateReadyDialog(
        version: v,
        notes: notes,
        stage: stage,
        progress: progress,
        onRestart: () => Navigator.of(ctx).pop(true),
        onLater: () => Navigator.of(ctx).pop(false),
      );
  final r = await showMsDialog<bool>(
    context: context,
    builder: (ctx) => updates == null
        ? dialog(ctx, UpdateStage.ready, version, null)
        : ListenableBuilder(
            listenable: updates,
            builder: (ctx, _) {
              final ready = updates.ready;
              if (ready != null) return dialog(ctx, UpdateStage.ready, ready, null);
              final d = updates.downloading;
              if (d != null) return dialog(ctx, UpdateStage.downloading, d, updates.progress);
              return dialog(ctx, UpdateStage.failed, version, null);
            },
          ),
  );
  return r ?? false;
}

// --- 9 · EULA ----------------------------------------------------------------

/// Address of the Minecraft EULA.
const minecraftEulaUrl = 'https://aka.ms/MinecraftEULA';

class EulaDialog extends StatelessWidget {
  const EulaDialog({super.key, required this.server, required this.onAnswer});

  final String server;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    final t = context.s.dialogs;
    return MsDialog(
      title: t.eulaTitle,
      icon: const MsIcon(MsIcons.shield),
      onDismiss: () => onAnswer(false),
      body: MsStack(
        gap: 12,
        children: [
          _p(t.eulaText(server)),
          MsRow(gap: 8, children: [MsText(t.eulaRead), const MsCode(minecraftEulaUrl)]),
          _p(t.eulaHint, tone: MsTextTone.secondary, small: true),
        ],
      ),
      actions: [
        MsButton(label: t.cancel, onPressed: () => onAnswer(false)),
        MsButton(
          label: t.eulaAccept,
          variant: MsButtonVariant.primary,
          autofocus: true,
          onPressed: () => onAnswer(true),
        ),
      ],
    );
  }
}

/// Asks to accept the EULA; true if accepted (the app writes eula=true).
Future<bool> showEulaDialog(BuildContext context, {required String server}) async {
  final r = await showMsDialog<bool>(
    context: context,
    builder: (ctx) => EulaDialog(server: server, onAnswer: (v) => Navigator.of(ctx).pop(v)),
  );
  return r ?? false;
}

// --- startup errors (missing Java...) ----------------------------------------

/// What to do after a startup error.
enum StartErrorAction { retry, settings, close }

class StartErrorDialog extends StatelessWidget {
  const StartErrorDialog({
    super.key,
    required this.server,
    required this.error,
    required this.onAction,
  });

  final String server;
  final Object error;
  final ValueChanged<StartErrorAction> onAction;

  @override
  Widget build(BuildContext context) {
    final t = context.s.dialogs;
    final e = error;
    final java = e is JavaMissing ? e.required : null;
    final text = switch (e) {
      JavaMissing(:final required) => t.javaText(server, required),
      NoLaunchFound() => t.noLaunchText,
      EulaDeclined() => t.eulaDeclinedText,
      GuardMissing() => t.guardMissingText,
      ServerStillRunning() => t.serverStillRunningText,
      _ => t.describeError(context.s.common, e),
    };
    final disk = e is SyncException && e.kind == SyncErrorKind.localDiskFull;
    return MsDialog(
      title: java != null ? t.javaTitle(java) : t.startErrorTitle(server),
      tone: MsDialogTone.normal,
      icon: MsIcon(java != null ? MsIcons.java : (disk ? MsIcons.disk : MsIcons.warn)),
      onDismiss: () => onAction(StartErrorAction.close),
      body: MsStack(
        gap: 12,
        children: [
          _p(text),
          MsAlert(
            tone: MsAlertTone.ok,
            icon: const MsIcon(MsIcons.check),
            title: t.nothingTouched,
            text: t.nothingTouchedText,
          ),
          if (java != null) _p(t.javaHint(java), tone: MsTextTone.secondary, small: true),
        ],
      ),
      actions: [
        if (java != null)
          MsButton(
            label: t.openSettings,
            variant: MsButtonVariant.ghost,
            icon: const MsIcon(MsIcons.gear),
            onPressed: () => onAction(StartErrorAction.settings),
          ),
        MsButton(label: t.close, onPressed: () => onAction(StartErrorAction.close)),
        MsButton(
          label: t.retry,
          variant: MsButtonVariant.primary,
          icon: const MsIcon(MsIcons.refresh),
          autofocus: true,
          onPressed: () => onAction(StartErrorAction.retry),
        ),
      ],
    );
  }
}

Future<StartErrorAction> showStartError(
  BuildContext context, {
  required String server,
  required Object error,
}) async {
  final r = await showMsDialog<StartErrorAction>(
    context: context,
    builder: (ctx) =>
        StartErrorDialog(server: server, error: error, onAction: (a) => Navigator.of(ctx).pop(a)),
  );
  return r ?? StartErrorAction.close;
}

// --- 8 · crash with restart --------------------------------------------------

enum CrashAction { console, dontRestart, close }

class CrashDialog extends StatelessWidget {
  const CrashDialog({super.key, required this.server, required this.crash, required this.onAction});

  final String server;
  final CrashInfo crash;
  final ValueChanged<CrashAction> onAction;

  @override
  Widget build(BuildContext context) {
    final t = context.s.dialogs;
    final r = crash.restarting;
    return MsDialog(
      title: t.crashTitle,
      icon: const MsIcon(MsIcons.skull),
      tone: r ? MsDialogTone.normal : MsDialogTone.danger,
      onDismiss: () => onAction(CrashAction.close),
      body: MsStack(
        gap: 12,
        children: [
          _p(t.crashText(server, hhmm(crash.at), crash.savedN, r)),
          if (r)
            MsStack(
              gap: 4,
              children: [
                MsProgressMeta(
                  start: MsText.rich([
                    MsSpan(t.crashRestarting, strong: true),
                    MsSpan(' (${t.attempt(crash.attempt, crash.maxAttempts)})'),
                  ], kind: MsTextKind.small),
                ),
                MsProgress.indeterminate(
                  tone: MsProgressTone.warn,
                  semanticLabel: t.crashRestarting,
                ),
              ],
            ),
          if (crash.lastErrors.isNotEmpty)
            SizedBox(
              height: PixelScope.of(context).d(40 + 20.0 * crash.lastErrors.length),
              child: MsConsole(
                announce: false,
                wrap: false,
                liveLabel: (_) => '',
                lines: [
                  for (final l in crash.lastErrors)
                    MsConsoleLine(l, time: hhmmss(crash.at), level: 'ERR', kind: MsLineKind.err),
                ],
              ),
            ),
          if (!r) _p(t.crashConfig(server), tone: MsTextTone.secondary, small: true),
          if (crash.outOfMemory) _p(t.crashOom, tone: MsTextTone.secondary, small: true),
          if (r) _p(t.crashFriends, tone: MsTextTone.secondary, small: true),
        ],
      ),
      actions: [
        MsButton(
          label: t.console,
          variant: MsButtonVariant.ghost,
          icon: const MsIcon(MsIcons.terminal),
          onPressed: () => onAction(CrashAction.console),
        ),
        if (r)
          MsButton(label: t.dontRestart, onPressed: () => onAction(CrashAction.dontRestart))
        else
          MsButton(label: t.close, autofocus: true, onPressed: () => onAction(CrashAction.close)),
      ],
    );
  }
}

Future<CrashAction> showCrashDialog(
  BuildContext context, {
  required String server,
  required CrashInfo crash,
  ValueListenable<CrashInfo?>? latest,
}) async {
  // with [latest] the dialog always shows the latest crash: a new crash while
  // it is open updates it instead of opening another one on top
  Widget dialog(BuildContext ctx, CrashInfo c) =>
      CrashDialog(server: server, crash: c, onAction: (a) => Navigator.of(ctx).pop(a));
  final r = await showMsDialog<CrashAction>(
    context: context,
    builder: (ctx) => latest == null
        ? dialog(ctx, crash)
        : ValueListenableBuilder<CrashInfo?>(
            valueListenable: latest,
            builder: (ctx, c, _) => dialog(ctx, c ?? crash),
          ),
  );
  return r ?? CrashAction.close;
}

// --- 10 · session ended ------------------------------------------------------

class SessionEndedDialog extends StatelessWidget {
  const SessionEndedDialog({
    super.key,
    required this.session,
    required this.onPlayAgain,
    required this.onClose,
  });

  final SessionController session;
  final VoidCallback onPlayAgain;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = context.s.dialogs;
    final ss = context.s.session;
    final s = session;
    final start = s.startedAt;
    final end = s.endedAt ?? s.now();
    final saved = s.lastSaved;
    return MsDialog(
      title: t.endedTitle,
      icon: const MsIcon(MsIcons.check),
      onDismiss: onClose,
      body: MsStack(
        gap: 12,
        children: [
          _p(s.finalUploadFailed ? t.endedNotUploaded(s.name) : t.endedText(s.name)),
          MsFacts([
            if (start != null) MsFact(t.endedDuration, ss.duration(end.difference(start))),
            if (s.seenPlayers.isNotEmpty) MsFact(t.endedPlayers, s.seenPlayers.join(', ')),
            MsFact(t.endedLastSave, saved == null ? t.endedNoSave : hhmm(saved.at)),
          ]),
        ],
      ),
      actions: [
        MsButton(label: t.close, autofocus: true, onPressed: onClose),
        MsButton(
          label: t.playAgain,
          variant: MsButtonVariant.primary,
          icon: const MsIcon(MsIcons.play),
          onPressed: onPlayAgain,
        ),
      ],
    );
  }
}

/// Session outcome; true if the user wants to play again.
Future<bool> showSessionEnded(BuildContext context, SessionController session) async {
  final r = await showMsDialog<bool>(
    context: context,
    builder: (ctx) => SessionEndedDialog(
      session: session,
      onPlayAgain: () => Navigator.of(ctx).pop(true),
      onClose: () => Navigator.of(ctx).pop(false),
    ),
  );
  return r ?? false;
}

// --- 9 · unexpected error and unclean close ----------------------------------

/// Unexpected error (or unclean close, with [unclean]): what happened, the
/// reference to quote and «Copy details» with header, error and last log
/// lines, to paste in chat to whoever runs the hub.
class ErrorReportDialog extends StatelessWidget {
  const ErrorReportDialog({
    super.key,
    required this.details,
    required this.onClose,
    required this.onOpenLogs,
    this.reference,
    this.unclean = false,
    this.version,
  });

  /// Text copied by «Copy details» (computed on opening).
  final String Function() details;
  final VoidCallback onClose;
  final VoidCallback onOpenLogs;
  final String? reference;
  final bool unclean;
  final String? version;

  @override
  Widget build(BuildContext context) {
    final t = context.s.dialogs;
    return MsDialog(
      title: unclean ? t.uncleanTitle : t.errorTitle,
      icon: const MsIcon(MsIcons.warn),
      onDismiss: onClose,
      body: MsStack(
        gap: 12,
        children: [
          _p(unclean ? t.uncleanText(version) : t.errorText),
          if (reference != null) MsText.mono(t.errorRef(reference!), tone: MsTextTone.secondary),
        ],
      ),
      actions: [
        MsButton(label: t.openLogs, variant: MsButtonVariant.ghost, onPressed: onOpenLogs),
        MsButton(label: t.close, onPressed: onClose),
        MsButton(
          label: t.copyDetails,
          variant: MsButtonVariant.primary,
          icon: const MsIcon(MsIcons.copy),
          autofocus: true,
          onPressed: () {
            unawaited(Clipboard.setData(ClipboardData(text: details())));
            ToastScope.maybeOf(
              context,
            )?.show(MsToastData(title: t.detailsCopied, tone: MsToastTone.ok));
          },
        ),
      ],
    );
  }
}
