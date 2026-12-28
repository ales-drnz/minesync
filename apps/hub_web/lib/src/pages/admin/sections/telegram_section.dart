// Telegram: bot state (off, active with chat and last message, error), switch,
// token never shown (last 4 digits, «Replace», «Remove»), chat with
// «Find chat», language, what to announce, times, per-server topics with row-by-row
// test, preview and test message. Telegram errors (400, 429, 502) show below
// the button.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';
import '../../../widgets/feedback.dart';
import '../admin_data.dart';
import '../widgets/section_load.dart';
import '../widgets/setting_inputs.dart';
import '../widgets/setting_row.dart';

const _tg = telegramSection;

class TelegramSection extends StatefulWidget {
  const TelegramSection({super.key});

  @override
  State<TelegramSection> createState() => _TelegramSectionState();
}

/// Outcome of a topic test.
typedef _RowResult = ({bool ok, String text});

class _TelegramSectionState extends State<TelegramSection> {
  bool _howOpen = false;
  bool _finding = false;
  List<TelegramChat>? _chats;
  Object? _findError;
  bool _testing = false;
  Object? _testError;
  final _rows = <String, _RowResult>{};
  final _rowBusy = <String>{};

  AdminData get _d => AdminScope.read(context);

  /// Draft values to try without saving them.
  ({String? chat, String? language}) _drafts() => (
    chat: _d.isDraft(_tg, 'chat') ? _d.value(_tg, 'chat') as String? : null,
    language: _d.isDraft(_tg, 'language') ? _d.value(_tg, 'language') as String? : null,
  );

  Future<void> _sendTest() async {
    final s = context.s;
    final d = _d;
    setState(() {
      _testing = true;
      _testError = null;
    });
    try {
      final v = _drafts();
      final r = await d.app.api.testTelegram(chat: v.chat, language: v.language);
      if (mounted) {
        toast(context, s.admin.bot.testSent(s.fmt.clock(d.app.localTime(r.sentAt))));
      }
    } on Object catch (e) {
      if (mounted) setState(() => _testError = e);
    } finally {
      if (mounted) setState(() => _testing = false);
      unawaited(d.reloadTelegram());
    }
  }

  Future<void> _testRow(SpaceSummary sp) async {
    final s = context.s;
    final d = _d;
    setState(() => _rowBusy.add(sp.id));
    try {
      final v = _drafts();
      final topicDraft = d.isDraft(_tg, 'topics.${sp.id}');
      final r = await d.app.api.testTelegram(
        chat: v.chat,
        language: v.language,
        spaceId: topicDraft ? null : sp.id,
        topic: topicDraft ? d.value(_tg, 'topics.${sp.id}') as String? : null,
      );
      _rows[sp.id] = (ok: true, text: s.admin.bot.arrived(s.fmt.clock(d.app.localTime(r.sentAt))));
    } on Object catch (e) {
      _rows[sp.id] = (ok: false, text: errorText(s, e));
    } finally {
      if (mounted) setState(() => _rowBusy.remove(sp.id));
    }
  }

  Future<void> _find() async {
    setState(() {
      _finding = true;
      _findError = null;
    });
    try {
      final r = await _d.app.api.findTelegramChats();
      if (mounted) setState(() => _chats = r);
    } on Object catch (e) {
      if (mounted) setState(() => _findError = e);
    } finally {
      if (mounted) setState(() => _finding = false);
    }
  }

  Future<void> _replaceToken() async {
    final d = _d;
    final s = context.s;
    final t = await showMsDialog<TelegramStatus>(
      context: context,
      builder: (_) => const _TokenDialog(),
    );
    if (t == null || !mounted) return;
    d.setTelegram(t);
    toast(context, s.admin.bot.tokenSaved);
  }

  Future<void> _removeToken() async {
    final d = _d;
    final b = context.s.admin.bot;
    final ok = await showMsConfirm(
      context: context,
      steps: [
        MsConfirmStep(
          title: b.removeTitle,
          body: MsText(b.removeBody),
          cancelLabel: context.s.actions.cancel,
          confirmLabel: b.removeConfirm,
          icon: MsIcons.trash,
        ),
      ],
    );
    if (!ok || !mounted) return;
    try {
      final enabled = d.telegram?.settings.enabled ?? false;
      d.setTelegram(
        await d.app.api.patchTelegram(
          TelegramPatch(removeToken: true, enabled: enabled ? false : null),
        ),
      );
      if (mounted) toast(context, b.tokenRemoved);
    } on Object catch (e) {
      if (mounted) toastError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    final s = context.s;
    final a = s.admin;
    final b = a.bot;
    final t = d.telegram;
    if (t == null) {
      return SectionLoad(error: d.telegramError, title: a.telegram, onRetry: d.reloadTelegram);
    }
    return MsStack(
      gap: 32,
      children: [
        _StateAlert(status: t),
        MsList(
          children: [
            MsSettingRow(
              title: b.enabled,
              description: b.enabledHint,
              control: MsSwitch(
                value: d.value(_tg, 'enabled') == true,
                semanticLabel: b.enabled,
                onChanged: (v) => d.set(_tg, 'enabled', v),
              ),
            ),
            _tokenRow(context, t),
            _chatRow(context),
            ChoiceSetting(
              section: _tg,
              field: 'language',
              label: b.language,
              options: [('hub', b.langHub), ('it', a.langIt), ('en', a.langEn)],
            ),
          ],
        ),
        _announce(context),
        MsList(
          children: [
            NumberSetting(
              section: _tg,
              field: 'coalesceMinutes',
              label: b.coalesce,
              hint: b.coalesceHint,
              unit: a.unitMinutes,
              text: (v) => a.minutes(v! as int),
            ),
            NumberSetting(
              section: _tg,
              field: 'pushWarnMinutes',
              label: b.pushWarn,
              hint: b.pushWarnHint,
              unit: a.unitMinutes,
              text: (v) => a.minutes(v! as int),
            ),
          ],
        ),
        _topics(context, t),
        _previewAndTest(context),
      ],
    );
  }

  Widget _tokenRow(BuildContext context, TelegramStatus t) {
    final b = context.s.admin.bot;
    final set = t.settings.tokenSet;
    return MsSettingRow(
      title: b.token,
      description: b.tokenHint,
      below: MsWrap(
        children: [
          if (set)
            MsText(masked(t.settings.tokenHint ?? '••••'), role: MsTextRole.mono)
          else
            MsText(b.tokenNone, tone: MsTextTone.secondary),
          MsButton(
            label: set ? b.replace : b.addToken,
            icon: MsIcons.key,
            onPressed: _replaceToken,
          ),
          if (set) MsButton(label: b.removeToken, icon: MsIcons.trash, onPressed: _removeToken),
        ],
      ),
    );
  }

  Widget _chatRow(BuildContext context) {
    final s = context.s;
    final b = s.admin.bot;
    final chats = _chats;
    MsText small(String t, [MsTextTone tone = MsTextTone.secondary]) =>
        MsText(t, role: MsTextRole.bodyS, tone: tone);
    return MsSettingRow(
      title: b.chat,
      description: b.chatHint,
      below: MsStack(
        gap: 8,
        children: [
          TextSettingInput(section: _tg, field: 'chat', mono: true, semanticLabel: b.chat),
          MsWrap(
            children: [
              MsButton(
                label: b.chatHow,
                icon: _howOpen ? MsIcons.arrowUp : MsIcons.chevDown,
                onPressed: () => setState(() => _howOpen = !_howOpen),
              ),
            ],
          ),
          if (_howOpen) ...[
            for (final step in b.chatSteps) small(step),
            MsWrap(
              children: [
                MsButton(
                  label: b.findChat,
                  icon: MsIcons.search,
                  loading: _finding,
                  onPressed: _finding ? null : _find,
                ),
              ],
            ),
            if (_findError != null) small(errorText(s, _findError!), MsTextTone.error),
            if (chats != null && chats.isEmpty)
              small(b.findNone)
            else if (chats != null)
              MsList(
                children: [
                  for (final c in chats)
                    MsListRow(
                      title: c.title ?? c.id,
                      meta: [b.chatKind(c.type), c.id],
                      trailing: MsButton(
                        label: b.useChat,
                        onPressed: () => _d.set(_tg, 'chat', c.id),
                      ),
                    ),
                ],
              ),
          ],
          ?fieldFoot(context, section: _tg, field: 'chat', text: (v) => '$v'),
        ],
      ),
    );
  }

  Widget _announce(BuildContext context) {
    final d = AdminScope.of(context);
    final b = context.s.admin.bot;
    Widget box(String key, String label, String desc) => MsCheckbox(
      value: d.value(_tg, 'notify.$key') == true,
      label: label,
      description: desc,
      onChanged: (v) => d.set(_tg, 'notify.$key', v),
    );
    return MsStack(
      children: [
        MsSectionHead(b.announce),
        MsList(
          semanticLabel: b.announce,
          children: [
            box('open', b.nOpen, b.nOpenD),
            box('close', b.nClose, b.nCloseD),
            box('alerts', b.nAlerts, b.nAlertsD),
            box('status', b.nStatus, b.nStatusD),
          ],
        ),
      ],
    );
  }

  Widget _topics(BuildContext context, TelegramStatus t) {
    final app = HubStateScope.of(context);
    final d = AdminScope.of(context);
    final b = context.s.admin.bot;
    Widget? result(SpaceSummary sp) {
      final v = (d.value(_tg, 'topics.${sp.id}') ?? '') as String;
      final (String? text, tone) = switch (_rows[sp.id]) {
        final r? => (r.text, r.ok ? MsTextTone.free : MsTextTone.error),
        null when t.missingTopics.contains(sp.id) => (b.topicMissing, MsTextTone.stale),
        null when v.isEmpty => (b.mainChat, MsTextTone.secondary),
        null => (null, MsTextTone.secondary),
      };
      return text == null ? null : MsText(text, role: MsTextRole.bodyS, tone: tone);
    }

    return MsStack(
      children: [
        MsSectionHead(b.topics, text: b.topicsHint),
        MsList(
          children: [
            for (final sp in app.spaces)
              MsSettingRow(
                title: sp.name,
                below: MsStack(
                  gap: 4,
                  children: [
                    TextSettingInput(
                      section: _tg,
                      field: 'topics.${sp.id}',
                      mono: true,
                      placeholder: b.topicField,
                      semanticLabel: b.topicPlaceholder(sp.name),
                      actions: [
                        MsButton(
                          label: b.testRow,
                          semanticLabel: b.testTopicFor(sp.name),
                          loading: _rowBusy.contains(sp.id),
                          onPressed: _rowBusy.contains(sp.id) ? null : () => _testRow(sp),
                        ),
                      ],
                    ),
                    ?result(sp),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _previewAndTest(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final b = s.admin.bot;
    final sp =
        app.spaces.where((x) => x.lock != null && !x.lock!.stale).firstOrNull ??
        app.spaces.firstOrNull;
    final lock = sp?.lock;
    final who = lock?.name ?? app.me?.name ?? '';
    final port = lock?.info.port ?? 25565;
    final ip = lock?.ip ?? '…';
    return MsStack(
      children: [
        MsSectionHead(b.preview),
        if (sp != null)
          MsPane(
            padding: 16,
            child: MsStack(
              gap: 4,
              children: [
                MsText(b.previewOpen(sp.name), role: MsTextRole.label),
                MsText(b.previewHost(who, sp.dnsName ?? '$ip:$port')),
                MsWrap(
                  children: [
                    MsText(b.previewIp('$ip:$port')),
                    MsText(
                      s.fmt.clock(app.now().toLocal()),
                      role: MsTextRole.bodyS,
                      tone: MsTextTone.secondary,
                    ),
                  ],
                ),
              ],
            ),
          ),
        MsWrap(
          children: [
            MsButton(
              label: b.sendTest,
              variant: MsButtonVariant.primary,
              icon: MsIcons.play,
              loading: _testing,
              onPressed: _testing ? null : _sendTest,
            ),
          ],
        ),
        if (_testError != null)
          MsText('${b.testFailed}: ${errorText(s, _testError!)}', tone: MsTextTone.error),
      ],
    );
  }
}

class _StateAlert extends StatelessWidget {
  const _StateAlert({required this.status});

  final TelegramStatus status;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final b = s.admin.bot;
    final app = HubStateScope.of(context);
    final t = status;
    String when(int ms) => s.fmt.when(app.localTime(ms), app.now());
    final missing = [for (final id in t.missingTopics) app.space(id)?.name ?? id];
    final main = switch (t.state) {
      TelegramState.disabled => MsAlert(title: b.offTitle, text: b.offText),
      TelegramState.incomplete => MsAlert(
        tone: MsTone.stale,
        title: b.incompleteTitle,
        text: b.incompleteText,
      ),
      TelegramState.active => MsAlert(
        tone: MsTone.free,
        title: b.activeTitle(t.chatTitle),
        text: t.lastSentAt == null
            ? b.noMessage
            : b.lastSent(when(t.lastSentAt!), t.lastSent ?? ''),
      ),
      TelegramState.error => MsAlert(
        tone: MsTone.error,
        title: b.errorTitle,
        text: b.errorText(t.lastErrorAt == null ? '—' : when(t.lastErrorAt!), t.lastError ?? ''),
      ),
    };
    return MsStack(
      gap: 8,
      children: [
        main,
        if (missing.isNotEmpty)
          MsAlert(tone: MsTone.stale, title: b.missingTopics(s.fmt.names(missing))),
      ],
    );
  }
}

/// Dialog for a new token: saved with `PATCH /telegram`, the hub error stays in
/// the field.
class _TokenDialog extends StatefulWidget {
  const _TokenDialog();

  @override
  State<_TokenDialog> createState() => _TokenDialogState();
}

class _TokenDialogState extends State<_TokenDialog> {
  final _c = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final s = context.s;
    final v = _c.text.trim();
    if (v.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final TelegramStatus t = await HubStateScope.read(
        context,
      ).api.patchTelegram(TelegramPatch(token: v));
      if (mounted) Navigator.of(context).pop(t);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(s, e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final b = s.admin.bot;
    return MsDialog(
      title: b.tokenDialogTitle,
      icon: MsIcons.key,
      onDismiss: () => Navigator.of(context).pop(),
      body: MsTextInput(
        controller: _c,
        label: b.token,
        help: b.tokenDialogHelp,
        error: _error,
        mono: true,
        obscure: true,
        autofocus: true,
        onSubmitted: (_) => _save(),
      ),
      actions: [
        MsButton(
          label: s.actions.cancel,
          variant: MsButtonVariant.text,
          onPressed: () => Navigator.of(context).pop(),
        ),
        MsButton(
          label: s.actions.save,
          variant: MsButtonVariant.primary,
          loading: _busy,
          onPressed: _busy ? null : _save,
        ),
      ],
    );
  }
}
