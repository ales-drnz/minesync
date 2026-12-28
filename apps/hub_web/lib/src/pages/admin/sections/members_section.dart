// Access and members: ZTNET state with «Check now», members with search and
// role change (admins from configuration cannot be touched), trust and refresh
// times, read-only URL/token/network (masked, from environment variables).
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

class MembersSection extends StatefulWidget {
  const MembersSection({super.key});

  @override
  State<MembersSection> createState() => _MembersSectionState();
}

class _MembersSectionState extends State<MembersSection> {
  final _q = TextEditingController();
  bool _checking = false;
  String? _busy;

  @override
  void initState() {
    super.initState();
    _q.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final d = AdminScope.read(context);
    final s = context.s.admin.access;
    setState(() => _checking = true);
    try {
      d.setZtnet(await d.app.api.refreshMembers());
      unawaited(d.reloadMembers());
      if (mounted) toast(context, s.checked);
    } on Object catch (e) {
      if (mounted) toastError(context, e);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _setRole(MemberInfo m, MemberRole role) async {
    final d = AdminScope.read(context);
    final s = context.s.admin.access;
    final app = d.app;
    final name = m.name.isEmpty ? m.id : m.name;
    final self = m.id == app.me?.id;
    final promote = role == MemberRole.admin;
    final ok = await showMsConfirm(
      context: context,
      steps: [
        MsConfirmStep(
          title: promote ? s.promoteTitle(name) : s.demoteTitle(name),
          body: MsStack(
            gap: 12,
            children: [
              MsText(promote ? s.promoteBody(name) : s.demoteBody(name)),
              if (self && !promote) MsText(s.demoteSelf, tone: MsTextTone.error),
            ],
          ),
          cancelLabel: context.s.actions.cancel,
          confirmLabel: promote ? s.makeAdmin : s.makeMember,
          icon: promote ? MsIcons.crown : MsIcons.user,
          tone: !promote && self ? MsDialogTone.danger : MsDialogTone.normal,
        ),
      ],
    );
    if (!ok || !mounted) return;
    setState(() => _busy = m.id);
    try {
      await app.api.setRole(m.id, role);
      if (mounted) toast(context, s.roleDone(name, promote));
      await d.reloadMembers();
      // changing one's own role also changes the header and the access to this
      // page
      if (self) unawaited(app.retry());
    } on Object catch (e) {
      if (mounted) toastError(context, e);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    final s = context.s.admin;
    final a = s.access;
    final ml = d.members;
    final z = ml?.ztnet;
    Widget env(String label, String? value, String variable) => MsSettingRow(
      title: label,
      source: variable,
      sourceLabel: s.envSet,
      wideControl: true,
      control: value == null
          ? MsText(a.notSet, tone: MsTextTone.secondary)
          : MsText(value, role: MsTextRole.mono),
    );
    String? secret(String? hint) => hint == null ? null : masked(hint);
    return MsStack(
      gap: 32,
      children: [
        if (ml == null)
          SectionLoad(error: d.membersError, title: a.colMember, onRetry: d.reloadMembers)
        else ...[
          _ZtnetCard(status: z!, checking: _checking, onCheck: _check),
          _members(context, ml),
        ],
        MsStack(
          children: [
            MsSectionHead(a.recognition),
            MsList(
              children: [
                NumberSetting(
                  section: 'members',
                  field: 'trustHours',
                  label: a.trust,
                  hint: a.trustHint,
                  unit: s.unitHours,
                  text: (v) => s.hours(v! as int),
                ),
                NumberSetting(
                  section: 'members',
                  field: 'refreshSeconds',
                  label: a.refresh,
                  hint: a.refreshHint,
                  unit: s.unitSeconds,
                  text: (v) => s.seconds(v! as int),
                ),
              ],
            ),
          ],
        ),
        if (z != null)
          MsStack(
            children: [
              MsSectionHead(s.statusZtnet, text: a.secretsNote),
              MsList(
                children: [
                  env(a.ztUrl, z.url, 'ZTNET_URL'),
                  env(a.ztToken, secret(z.tokenHint), 'ZTNET_API_TOKEN'),
                  env(a.ztNetwork, secret(z.networkHint), 'ZTNET_NETWORK_ID'),
                ],
              ),
            ],
          ),
      ],
    );
  }

  Widget _members(BuildContext context, MemberList ml) {
    final s = context.s;
    final a = s.admin.access;
    final app = HubStateScope.of(context);
    final q = _q.text.trim().toLowerCase();
    final shown = [
      for (final m in ml.members)
        if (q.isEmpty ||
            m.name.toLowerCase().contains(q) ||
            m.id.toLowerCase().contains(q) ||
            (m.ip ?? '').contains(q))
          m,
    ];
    String last(MemberInfo m) {
      if (m.lastSeen == null) return a.never;
      final when = app.localTime(m.lastSeen!);
      return app.now().difference(when).inMinutes < 2 ? a.now : s.fmt.ago(when, app.now());
    }

    return MsStack(
      children: [
        MsSectionHead('${a.membersTitle} (${ml.members.length})'),
        MsTextInput(
          controller: _q,
          icon: MsIcons.search,
          placeholder: a.searchMember,
          semanticLabel: a.searchMember,
        ),
        if (shown.isEmpty)
          MsText(a.noMatch, tone: MsTextTone.secondary)
        else
          LayoutBuilder(
            builder: (context, box) {
              // the columns grow with the text; without room they go below
              double w(double dp) =>
                  PixelScope.of(context).d(MediaQuery.textScalerOf(context).scale(dp));
              final wide = box.maxWidth >= w(720);
              return MsList(
                semanticLabel: a.membersTitle,
                children: [
                  for (final m in shown)
                    MsRowBox(
                      child: wide
                          ? Row(
                              spacing: PixelScope.of(context).d(16),
                              children: [
                                Expanded(child: _who(context, m)),
                                SizedBox(
                                  width: w(136),
                                  child: _figure(a.colIp, m.ip ?? '—', mono: true),
                                ),
                                SizedBox(width: w(136), child: _figure(a.colLast, last(m))),
                                SizedBox(
                                  width: w(168),
                                  child: Align(
                                    alignment: AlignmentDirectional.centerEnd,
                                    heightFactor: 1,
                                    child: _action(context, m, end: true),
                                  ),
                                ),
                              ],
                            )
                          : MsStack(
                              gap: 12,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _who(context, m),
                                MsWrap(
                                  gap: 16,
                                  children: [
                                    _figure(a.colIp, m.ip ?? '—', mono: true),
                                    _figure(a.colLast, last(m)),
                                  ],
                                ),
                                _action(context, m),
                              ],
                            ),
                    ),
                ],
              );
            },
          ),
        MsText(a.membersNote, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
      ],
    );
  }

  Widget _figure(String label, String value, {bool mono = false}) => MergeSemantics(
    child: MsStack(
      gap: 0,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MsText(label, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
        MsText(value, role: mono ? MsTextRole.mono : MsTextRole.label),
      ],
    ),
  );

  Widget _who(BuildContext context, MemberInfo m) {
    final a = context.s.admin.access;
    return Row(
      spacing: PixelScope.of(context).d(16),
      children: [
        MsAvatar(m.name.isEmpty ? m.id : m.name, cell: 5, decorative: true),
        Expanded(
          child: MsStack(
            gap: 0,
            children: [
              MsText(m.name.isEmpty ? a.noName : m.name, role: MsTextRole.label),
              MsText(
                a.roleLine(
                  admin: m.role == MemberRole.admin,
                  fromConfig: m.fromConfig,
                  me: m.id == HubStateScope.of(context).me?.id,
                ),
                role: MsTextRole.bodyS,
                tone: MsTextTone.secondary,
              ),
              MsText(m.id, role: MsTextRole.mono, tone: MsTextTone.secondary),
            ],
          ),
        ),
      ],
    );
  }

  Widget _action(BuildContext context, MemberInfo m, {bool end = false}) {
    final a = context.s.admin.access;
    MsText small(String t) => MsText(t, role: MsTextRole.bodyS, tone: MsTextTone.secondary);
    if (!m.authorized) {
      return MsWrap(
        end: end,
        gap: 4,
        children: [
          MsChip(a.notAuthorized, tone: MsChipTone.warning, icon: MsIcons.warn),
          small(a.authorizeInZtnet),
        ],
      );
    }
    if (m.fromConfig) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        spacing: PixelScope.of(context).d(8),
        children: [
          MsIcon(MsIcons.lock, size: 16, color: msToneColor(context, MsTextTone.secondary)),
          Flexible(child: small(a.notRemovable)),
        ],
      );
    }
    final name = m.name.isEmpty ? m.id : m.name;
    final admin = m.role == MemberRole.admin;
    return MsButton(
      label: '${admin ? a.makeMember : a.makeAdmin}…',
      loading: _busy == m.id,
      semanticLabel: admin ? a.makeMemberFor(name) : a.makeAdminFor(name),
      onPressed: _busy != null
          ? null
          : () => _setRole(m, admin ? MemberRole.member : MemberRole.admin),
    );
  }
}

class _ZtnetCard extends StatelessWidget {
  const _ZtnetCard({required this.status, required this.checking, required this.onCheck});

  final ZtnetStatus status;
  final bool checking;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final a = s.admin.access;
    final app = HubStateScope.of(context);
    final now = app.now();
    final parts = <String>[
      if (status.state == ZtnetState.off)
        a.ztOffText
      else if (status.lastRefresh != null)
        a.ztRefreshed(s.fmt.ago(app.localTime(status.lastRefresh!), now), status.members)
      else
        a.ztNever,
      if (status.lastError != null)
        a.ztLastError(
          status.lastErrorAt == null ? '—' : s.fmt.when(app.localTime(status.lastErrorAt!), now),
          status.lastError!,
        ),
    ];
    return MsAlert(
      tone: switch (status.state) {
        ZtnetState.ok => MsTone.free,
        ZtnetState.error => MsTone.error,
        ZtnetState.off => MsTone.play,
      },
      title: switch (status.state) {
        ZtnetState.ok => a.ztOk,
        ZtnetState.error => a.ztErr,
        ZtnetState.off => a.ztOff,
      },
      text: parts.join(' '),
      actions: [
        if (status.state != ZtnetState.off)
          MsButton(
            label: a.checkNow,
            icon: MsIcons.refresh,
            loading: checking,
            onPressed: checking ? null : onCheck,
          ),
      ],
    );
  }
}
