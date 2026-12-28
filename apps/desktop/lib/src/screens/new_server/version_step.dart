// Step: name, Minecraft version and server type.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../modpack/mod_labels.dart';
import 'wizard.dart';

class VersionStep extends StatelessWidget {
  const VersionStep({super.key, required this.c});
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
    return WizardPage(
      c: c,
      title: s.versionTitle,
      text: s.popular,
      next: next,
      why: why,
      children: [
        if (c.versionError != null)
          MsAlert(
            title: s.versionsError,
            text: s.versionsErrorText,
            tone: MsTone.error,
            actions: [MsButton(label: context.s.actions.retry, onPressed: c.loadMcVersions)],
          ),
        MsColumns(
          minWidth: 240,
          gap: 16,
          children: [
            (1, ServerNameField(c: c, autofocus: true, onSubmitted: next)),
            (
              1,
              MsStack(
                gap: 4,
                children: [
                  versions == null
                      ? const MsFieldNotes(label: 'Minecraft', child: MsSkeleton(height: 48))
                      : MsSelect<String>(
                          label: 'Minecraft',
                          value: c.mc,
                          options: [
                            for (final (i, v) in versions.take(60).indexed)
                              MsSelectOption(value: v, label: i == 0 ? s.latest(v) : v),
                          ],
                          onChanged: c.setMc,
                        ),
                  MsList(
                    dense: true,
                    children: [
                      MsCheckbox(
                        value: c.releasesOnly,
                        label: s.releasesOnly,
                        onChanged: (v) {
                          c.releasesOnly = v;
                          unawaited(c.loadMcVersions());
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MsSectionHead(s.loader),
            MsRadioGroup<Loader>(
              semanticLabel: s.loader,
              columns: 2,
              value: c.loader,
              options: [
                for (final l in const [
                  Loader.vanilla,
                  Loader.fabric,
                  Loader.quilt,
                  Loader.neoforge,
                  Loader.forge,
                ])
                  MsRadioOption(
                    value: l,
                    label: loaderLabel(context, l),
                    description: l == c.loader && l != Loader.vanilla
                        ? lvs == null
                              ? s.wait
                              : c.loaderVersion == null
                              ? s.noLoaderVersions
                              : s.recommendedVersion(c.loaderVersion!)
                        : s.loaderText(l.name),
                  ),
              ],
              onChanged: c.setLoader,
            ),
          ],
        ),
        MsList(
          children: [
            ?javaRow(context, c),
            MsSettingRow(
              title: s.memory,
              description: s.memoryHint,
              value: s.gb(c.memoryGb),
              control: SizedBox(
                width: PixelScope.of(context).d(200),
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
            ),
          ],
        ),
      ],
    );
  }
}
