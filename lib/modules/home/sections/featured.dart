import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/components/featured_carousel/featured_carousel.dart';
import 'package:spotube/provider/metadata_plugin/browse/featured.dart';

/// Home's featured fan.
///
/// Sits on the browse sections until the plugin contract grows a dedicated
/// featured call (`homeFeaturedItemsProvider` owns that fallback), and renders
/// nothing at all when there is nothing to feature: an empty carousel would
/// still reserve its height.
class HomeFeaturedSection extends HookConsumerWidget {
  const HomeFeaturedSection({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final items = ref.watch(homeFeaturedItemsProvider);
    if (items.isEmpty) return const SizedBox.shrink();

    return FeaturedCarousel(items: items);
  }
}
