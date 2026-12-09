import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart' show ListTile;

import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/collections/routes.gr.dart';
import 'package:spotube/collections/spotube_icons.dart';
import 'package:spotube/extensions/context.dart';
import 'package:spotube/modules/settings/section_card_with_heading.dart';

/// The plugin system's own settings section.
///
/// One entry point for every plugin kind the manager handles (metadata,
/// audio-source, theme and radio). It lives here instead of inside Account so
/// extensions are a first-class destination.
class SettingsPluginsSection extends StatelessWidget {
  /// Whether to render the section heading above the card. Section pages
  /// already carry the name in their titlebar.
  final bool showHeading;
  const SettingsPluginsSection({super.key, this.showHeading = true});

  @override
  Widget build(BuildContext context) {
    return SectionCardWithHeading(
      heading: showHeading ? context.l10n.plugins : null,
      children: [
        ListTile(
          leading: const Icon(SpotubeIcons.extensions),
          title: Text(context.l10n.plugins),
          subtitle: Text(context.l10n.configure_plugins),
          onTap: () {
            context.pushRoute(const SettingsMetadataProviderRoute());
          },
          trailing: const Icon(SpotubeIcons.angleRight),
        ),
      ],
    );
  }
}
