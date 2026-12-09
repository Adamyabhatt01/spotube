import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart' show ListTile, Material, MaterialType;
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:shadcn_flutter/shadcn_flutter_extension.dart';
import 'package:spotube/collections/routes.gr.dart';
import 'package:spotube/collections/spotube_icons.dart';
import 'package:spotube/components/titlebar/titlebar.dart';
import 'package:spotube/extensions/context.dart';
import 'package:spotube/hooks/controllers/use_shadcn_text_editing_controller.dart';
import 'package:spotube/modules/app_layout/app_layout.dart';
import 'package:spotube/modules/settings/section_card_with_heading.dart';
import 'package:spotube/modules/theme_shell/theme_navigation.dart';
import 'package:spotube/modules/theme_shell/theme_shell.dart';
import 'package:spotube/modules/theme_ui/theme_ui_host.dart';
import 'package:spotube/pages/settings/settings_registry.dart';
import 'package:spotube/pages/settings/settings_search.dart';
import 'package:spotube/provider/metadata_plugin/metadata_plugin_provider.dart';
import 'package:spotube/provider/user_preferences/user_preferences_provider.dart';

/// The settings hub: one row per section, each opening its own page, with a
/// search field that ranks sections and their notable settings.
///
/// The long single-page layout moved into [SettingsSectionPage]; this page
/// keeps the same visual language (titlebar, 1366px column, card + ListTile
/// rows) and the same theme surface: `layout.settings` still orders the
/// sections, `settings.before`/`settings.after` still frame them, and theme
/// pages parented to settings still appear here.
@RoutePage()
class SettingsPage extends HookConsumerWidget {
  static const name = "settings";

  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = useScrollController();
    final searchController = useShadcnTextEditingController();
    final query = useValueListenable(searchController).text;
    final preferencesNotifier = ref.watch(userPreferencesProvider.notifier);
    final layout = context.layout;
    final hasBefore = themeUiSlotExists(ref, 'settings.before');
    final hasAfter = themeUiSlotExists(ref, 'settings.after');
    final l10n = context.l10n;

    // A non-empty section list is the theme's surface; otherwise the host
    // order is kept whole. Platform-only groups are not offered on the
    // platforms they do not exist on.
    final sections = useMemoized(
      () => resolveThemeSections(
        defaults: [
          for (final section in settingsSections)
            if (section.available) section.id,
        ],
        block: layout.settings,
      ),
      [layout],
    );

    final visibleSections = <SettingsSectionDef>[];
    for (final id in sections) {
      final section = settingsSectionById(id);
      if (section != null && section.available) visibleSections.add(section);
    }
    final visibleIds = {for (final section in visibleSections) section.id};

    // Pages the theme parents to settings, offered after the host sections.
    final themeUi = ref.watch(themeUiProvider).asData?.value;
    final themePages = themePageTiles(themeUi, parent: 'settings');

    final searchItems = <SettingsSearchItem>[
      for (final section in visibleSections)
        SettingsSearchItem(
          id: 'section:${section.id}',
          sectionId: section.id,
          sectionTitle: section.title(l10n),
          label: section.title(l10n),
          keywords: section.keywords,
          icon: section.icon,
          onOpen: () =>
              context.pushRoute(SettingsSectionRoute(sectionId: section.id)),
        ),
      for (final (index, entry) in settingsSearchEntries.indexed)
        if (visibleIds.contains(entry.sectionId))
          SettingsSearchItem(
            id: 'entry:$index',
            sectionId: entry.sectionId,
            sectionTitle:
                settingsSectionTitle(entry.sectionId, l10n) ?? l10n.settings,
            label: entry.label(l10n),
            keywords: entry.keywords,
            icon: entry.icon,
            onOpen: () {
              final destination = entry.destination;
              if (destination == null) {
                context.pushRoute(
                  SettingsSectionRoute(sectionId: entry.sectionId),
                );
                return;
              }
              final route = _destinationRoute(destination);
              if (route != null) context.pushRoute(route);
            },
          ),
      for (final tile in themePages)
        SettingsSearchItem(
          id: 'theme:${tile.id}',
          sectionId: 'theme_pages',
          sectionTitle: l10n.settings,
          label: tile.title,
          keywords: const ['theme', 'page'],
          icon: tile.icon,
          onOpen: () => openSideBarTile(context, ref, tile),
        ),
    ];

    final searching = query.trim().isNotEmpty;
    final results = searching
        ? searchSettings(query, searchItems)
        : const <SettingsSearchItem>[];

    // Ranked rows grouped under their section; groups keep first-match order.
    final groups = <String, List<SettingsSearchItem>>{};
    for (final item in results) {
      groups.putIfAbsent(item.sectionId, () => []).add(item);
    }

    return SafeArea(
      bottom: false,
      child: Scaffold(
        headers: [
          TitleBar(
            title: Text(l10n.settings),
          )
        ],
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1366),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: CallbackShortcuts(
                    bindings: {
                      const SingleActivator(LogicalKeyboardKey.escape): () {
                        if (searchController.text.isEmpty) return;
                        searchController.clear();
                      },
                    },
                    child: TextField(
                      controller: searchController,
                      borderRadius: context.theme.borderRadiusXxl,
                      filled: true,
                      padding: EdgeInsets.symmetric(
                        horizontal: 16 * context.theme.scaling,
                        vertical: 12 * context.theme.scaling,
                      ),
                      textInputAction: TextInputAction.search,
                      placeholder: Text('${l10n.search} ${l10n.settings}'),
                      onSubmitted: (_) {
                        if (results.isNotEmpty) results.first.onOpen?.call();
                      },
                      features: [
                        InputFeature.leading(
                          Icon(
                            SpotubeIcons.search,
                            color: context.theme.colorScheme.mutedForeground,
                          ),
                        ),
                        InputFeature.trailing(
                          query.isEmpty
                              ? const SizedBox.square(dimension: 28)
                              : IconButton.ghost(
                                  size: ButtonSize.small,
                                  icon: const Icon(SpotubeIcons.close),
                                  onPressed: searchController.clear,
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: Scrollbar(
                    controller: controller,
                    child: ScrollConfiguration(
                      behavior:
                          const ScrollBehavior().copyWith(scrollbars: false),
                      child: Material(
                        type: MaterialType.transparency,
                        child: ListView(
                          controller: controller,
                          children: [
                            if (hasBefore)
                              const Padding(
                                padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
                                child: ThemeSlot(
                                  'settings.before',
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                ),
                              ),
                            if (!searching) ...[
                              SectionCardWithHeading(
                                heading: null,
                                children: [
                                  for (final section in visibleSections)
                                    ListTile(
                                      leading: Icon(section.icon),
                                      title: Text(section.title(l10n)),
                                      trailing: const Icon(
                                        SpotubeIcons.angleRight,
                                      ),
                                      onTap: () => context.pushRoute(
                                        SettingsSectionRoute(
                                          sectionId: section.id,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              for (final tile in themePages)
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 4, 16, 4),
                                  child: Button.ghost(
                                    leading: Icon(tile.icon),
                                    onPressed: () =>
                                        openSideBarTile(context, ref, tile),
                                    child: Text(tile.title),
                                  ),
                                ),
                              Center(
                                child: Button.destructive(
                                  onPressed: preferencesNotifier.reset,
                                  child: Text(l10n.restore_defaults),
                                ),
                              ),
                            ] else if (groups.isEmpty)
                              Padding(
                                padding: const EdgeInsets.all(32),
                                child: Center(child: Text(l10n.nothing_found)),
                              )
                            else
                              for (final group in groups.entries)
                                SectionCardWithHeading(
                                  heading: settingsSectionTitle(
                                        group.key,
                                        l10n,
                                      ) ??
                                      l10n.settings,
                                  children: [
                                    for (final item in group.value)
                                      ListTile(
                                        key: ValueKey(item.id),
                                        leading: Icon(
                                          item.icon ??
                                              settingsSectionById(group.key)
                                                  ?.icon ??
                                              SpotubeIcons.magic,
                                        ),
                                        title: Text(item.label),
                                        trailing: const Icon(
                                          SpotubeIcons.angleRight,
                                        ),
                                        onTap: item.onOpen,
                                      ),
                                  ],
                                ),
                            if (hasAfter)
                              const Padding(
                                padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
                                child: ThemeSlot(
                                  'settings.after',
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                ),
                              ),
                            const SizedBox(height: 200),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

PageRouteInfo<void>? _destinationRoute(SettingsDestination destination) {
  return switch (destination) {
    SettingsDestination.metadataProvider =>
      const SettingsMetadataProviderRoute(),
    SettingsDestination.scrobbling => const SettingsScrobblingRoute(),
    SettingsDestination.equalizer => const SettingsEqualizerRoute(),
    SettingsDestination.blacklist => const BlackListRoute(),
    SettingsDestination.logs => const LogsRoute(),
    SettingsDestination.aboutSpotube => const AboutSpotubeRoute(),
  };
}
