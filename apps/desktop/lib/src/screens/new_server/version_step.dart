// Step: name, Minecraft version and server type.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../modpack/mod_labels.dart';
import 'wizard.dart';

class VersionStep extends StatelessWidget {
  const VersionStep({required this.c});
  final NewServerController c;

  @override
  Widget build(BuildContext context) {
    final s = context.s.newServer;
    final versions = c.mcVersions;
    final lvs = c.loaderVersionList;
    final why = c.nameError != null
        ? s.needName
        : c.mc == null
        ? s.needVersion
        : c.loader != Loader.vanilla && c.loaderVersion == null
        ? (lvs == null ? s.wait : s.needLoader(loaderLabel(context, c.loader)))
        : javaMissing(context, c);
    final next = why == null ? c.next : null;
    return MsStack(
      gap: 8,
      children: [
        MsSectionHead(s.versionTitle),
        MsStack(
          children: [
            ServerNameField(c: c, autofocus: true, onSubmitted: next),
            if (c.versionError != null) MsAlert(title: s.versionsError, tone: MsTone.stale),
            MsColumns(
              minWidth: 300,
              children: [
                (
                  1,
                  MsStack(
                    children: [
                      versions == null
                          ? const MsFieldNotes(label: 'Minecraft', child: MsSkeleton(height: 40))
                          : MsSelect<String>(
                              label: 'Minecraft',
                              help: s.popular,
                              value: c.mc,
                              options: [
                                for (final (i, v) in versions.take(60).indexed)
                                  MsSelectOption(value: v, label: i == 0 ? s.latest(v) : v),
                              ],
                              onChanged: c.setMc,
                            ),
                      MsCheckbox(
                        value: c.releasesOnly,
                        label: s.releasesOnly,
                        onChanged: (v) {
                          c.releasesOnly = v;
                          unawaited(c.loadMcVersions());
                        },
                      ),
                      MsFieldNotes(
                        label: '${s.memory} (${s.gb(c.memoryGb)})',
                        help: s.memoryHint,
                        child: MsSlider(
                          value: c.memoryGb.toDouble(),
                          min: 2,
                          max: 16,
                          step: 1,
                          semanticLabel: s.memory,
                          semanticFormatter: (v) => s.gb(v.round()),
                          onChanged: (v) {
                            c.memoryGb = v.round();
                            c.go(NsStep.version);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                (
                  1,
                  MsFieldNotes(
                    label: s.loader,
                    child: MsRadioGroup<Loader>(
                      semanticLabel: s.loader,
                      value: c.loader,
                      options: [
                        for (final l in [
                          Loader.vanilla,
                          Loader.fabric,
                          Loader.quilt,
                          Loader.neoforge,
                          Loader.forge,
                        ])
                          MsRadioOption(
                            value: l,
                            label: l == Loader.vanilla ? s.vanillaTitle : loaderLabel(context, l),
                            description: [
                              s.loaderText(l.name),
                              if (l == c.loader && l != Loader.vanilla)
                                lvs == null
                                    ? '…'
                                    : c.loaderVersion == null
                                    ? s.noLoaderVersions
                                    : s.recommendedVersion(c.loaderVersion!),
                            ].join(' '),
                          ),
                      ],
                      onChanged: c.setLoader,
                    ),
                  ),
                ),
              ],
            ),
            javaAlert(context, c),
          ],
        ),
        MsWrap(
          end: true,
          children: [WizardNav(c: c, next: next, why: why)],
        ),
      ],
    );
  }
}
