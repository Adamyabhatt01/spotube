import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart' show Material, MaterialType;
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/components/button/back_button.dart';
import 'package:spotube/components/titlebar/titlebar.dart';
import 'package:spotube/extensions/context.dart';
import 'package:spotube/pages/settings/settings_registry.dart';

/// One settings section on its own page.
///
/// The body is the same section widget the old single settings page rendered,
/// so every control keeps its behaviour; only the chrome (titlebar + back) and
/// the dropped card heading are new.
@RoutePage()
class SettingsSectionPage extends HookConsumerWidget {
  final String sectionId;

  const SettingsSectionPage({
    super.key,
    @PathParam('sectionId') required this.sectionId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = useScrollController();
    final section = settingsSectionById(sectionId);
    final l10n = context.l10n;

    // A theme can trim the section list, and platform-only sections do not
    // exist everywhere; a stale url falls back to a quiet empty page instead
    // of an unknown widget.
    if (section == null || !section.available) {
      return SafeArea(
        bottom: false,
        child: Scaffold(
          headers: [
            TitleBar(
              leading: const [BackButton()],
              title: Text(l10n.settings),
            ),
          ],
          child: Center(child: Text(l10n.nothing_found)),
        ),
      );
    }

    return SafeArea(
      bottom: false,
      child: Scaffold(
        headers: [
          TitleBar(
            leading: const [BackButton()],
            title: Text(section.title(l10n)),
          ),
        ],
        child: Scrollbar(
          controller: controller,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1366),
              child: ScrollConfiguration(
                behavior: const ScrollBehavior().copyWith(scrollbars: false),
                child: Material(
                  type: MaterialType.transparency,
                  child: ListView(
                    controller: controller,
                    padding: const EdgeInsets.only(bottom: 200),
                    children: [section.builder()],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
