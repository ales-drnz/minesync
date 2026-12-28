// Access and members: ZTNET state with «Check now», read-only
// URL/token/network (masked, from environment variables), members table with
// search and role change (admins from configuration cannot be touched), trust
// and refresh times.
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
          MsStack(
            children: [
              _ZtnetCard(status: z!, checking: _checking, onCheck: _check),
              MsList(
                children: [
                  env(a.ztUrl, z.url, 'ZTNET_URL'),
                  env(a.ztToken, secret(z.tokenHint), 'ZTNET_API_TOKEN'),
                  env(a.ztNetwork, secret(z.networkHint), 'ZTNET_NETWORK_ID'),
                ],
              ),
              MsText(a.secretsNote, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
            ],
          ),
          _membersTable(context, ml),
        ],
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
              defaultText: a.refreshDefault(d.defaultOf('members', 'refreshSeconds')! as int, 10),
            ),
          ],
        ),
      ],
    );
  }

  Widget _membersTable(BuildContext context, MemberList ml) {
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
    MsText small(String t) => MsText(t, role: MsTextRole.bodyS, tone: MsTextTone.secondary);
    Widget last(MemberInfo m) {
      final t = m.lastSeen;
      if (t == null) return small(a.never);
      final when = app.localTime(t);
      return MsText(
        app.now().difference(when).inMinutes < 2 ? a.now : s.fmt.ago(when, app.now()),
        role: MsTextRole.bodyS,
      );
    }

    Widget role(MemberInfo m) => MsStack(
      gap: 4,
      children: [
        Row(
          spacing: PixelScope.of(context).d(8),
          children: [
            MsIcon(m.role == MemberRole.admin ? MsIcons.crown : MsIcons.user, size: 16),
            Flexible(child: MsText(m.role == MemberRole.admin ? a.roleAdmin : a.roleMember)),
          ],
        ),
        if (m.fromConfig) small(a.fromConfig),
      ],
    );

    Widget action(MemberInfo m) {
      final name = m.name.isEmpty ? m.id : m.name;
      if (!m.authorized) {
        return MsStack(
          gap: 4,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            MsChip(a.notAuthorized, tone: MsChipTone.warning, icon: MsIcons.warn),
            small(a.authorizeInZtnet),
          ],
        );
      }
      if (m.fromConfig) return small(a.notRemovable);
      final admin = m.role == MemberRole.admin;
      return MsButton(
        label: admin ? a.makeMember : a.makeAdmin,
        size: MsButtonSize.small,
        loading: _busy == m.id,
        semanticLabel: admin ? a.makeMemberFor(name) : a.makeAdminFor(name),
        onPressed: _busy != null
            ? null
            : () => _setRole(m, admin ? MemberRole.member : MemberRole.admin),
      );
    }

    return MsStack(
      children: [
        MsSectionHead(a.seenTitle(ml.members.length)),
        MsTextInput(
          controller: _q,
          icon: MsIcons.search,
          placeholder: a.searchMember,
          semanticLabel: a.searchMember,
        ),
        if (shown.isEmpty)
          MsText(a.noMatch, tone: MsTextTone.secondary)
        else
          MsTable(
            semanticLabel: a.seenTitle(ml.members.length),
            minWidth: 784,
            columns: [
              MsTableColumn(a.colMemberNode, width: 248),
              MsTableColumn(a.colIp, flex: 2, end: false),
              MsTableColumn(a.colLast, flex: 2, end: false),
              MsTableColumn(a.colRole, width: 144, end: false),
              MsTableColumn(a.colActions, flex: 3),
            ],
            rows: [
              for (final m in shown)
                [
                  Row(
                    spacing: PixelScope.of(context).d(12),
                    children: [
                      MsAvatar(m.name.isEmpty ? m.id : m.name, cell: 4, decorative: true),
                      Expanded(
                        child: MsStack(
                          gap: 0,
                          children: [
                            MsText(
                              m.name.isEmpty ? a.noName : m.name,
                              role: MsTextRole.label,
                              tone: m.name.isEmpty ? MsTextTone.secondary : MsTextTone.primary,
                            ),
                            MsText(m.id, role: MsTextRole.mono, tone: MsTextTone.secondary),
                          ],
                        ),
                      ),
                      if (m.id == app.me?.id) MsChip(a.you),
                    ],
                  ),
                  MsText(m.ip ?? '—', role: MsTextRole.mono),
                  last(m),
                  role(m),
                  action(m),
                ],
            ],
          ),
        MsText.rich(
          [for (final (t, b) in a.membersNote) MsSpan(t, strong: b)],
          role: MsTextRole.bodyS,
          tone: MsTextTone.secondary,
        ),
      ],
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
