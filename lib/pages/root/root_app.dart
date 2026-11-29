import 'package:auto_route/auto_route.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:shadcn_flutter/shadcn_flutter_extension.dart';
import 'package:spotube/hooks/configurators/use_check_yt_dlp_installed.dart';
import 'package:spotube/models/database/database.dart';
import 'package:spotube/modules/app_layout/app_layout.dart';
import 'package:spotube/modules/root/aside/aside_region.dart';
import 'package:spotube/modules/root/bottom_player.dart';
import 'package:spotube/modules/root/sidebar/sidebar.dart';
import 'package:spotube/modules/root/shell_layout_host.dart';
import 'package:spotube/modules/root/spotube_navigation_bar.dart';
import 'package:spotube/hooks/configurators/use_endless_playback.dart';
import 'package:spotube/modules/root/use_global_subscriptions.dart';
import 'package:spotube/modules/theme_background/real_transparency.dart';
import 'package:spotube/modules/theme_ui/theme_ui_host.dart';
import 'package:spotube/provider/glance/glance.dart';
import 'package:spotube/provider/user_preferences/user_preferences_provider.dart';

/// The shell around the router can legitimately gain or lose layers — a
/// background image, a surface tint, a collapsing sidebar, an inset-chrome
/// panel — and each of those changes the depth at which `AutoRouter` mounts.
/// Without a key that is a teardown, not a move, and `AutoRouter` re-pushes
/// the level's `initial: true` route: an open page jumps to Home.
final appRouterSlotKey = GlobalKey(debugLabel: 'app-router-slot');

@RoutePage()
class RootAppPage extends HookConsumerWidget {
  const RootAppPage({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final backgroundColor = Theme.of(context).colorScheme.background;
    final brightness = Theme.of(context).brightness;

    ref.listen(glanceProvider, (_, __) {});

    useGlobalSubscriptions(ref);
    useEndlessPlayback(ref);
    useCheckYtDlpInstalled(ref);

    // Bottom-player dock style. Both modes lay the bar out IN FLOW so it
    // always composites over the same ground: `fullWidth` spans the whole
    // shell under the sidebar, `docked` stops at the sidebar edge. The only
    // difference is bar width. Full width previously floated a scaffold
    // footer over live page content (and the sidebar), which showed through
    // the translucent bar and read as "more transparent".
    //
    // The dock only applies where that bar actually exists. Where
    // [BottomPlayer] instead renders `PlayerOverlay` - compact mode, and
    // adaptive below `mdAndDown` - the overlay needs the full-window footer
    // slot to slide in, so it stays in `Scaffold.footers`, and a `docked`
    // preference cannot apply because there is no bar to place.
    final layoutMode =
        ref.watch(userPreferencesProvider.select((s) => s.layoutMode));
    final playerDock = context.playerDock;
    // Real transparency owns the scaffold ground with everything else: an
    // opaque default here would be the window. Inset chrome keeps its own
    // panel treatment (the theme asked for that panel explicitly).
    final realTransparent = ref.watch(realTransparencyActiveProvider);
    final barVisible = bottomPlayerVisibleOf(context, layoutMode);
    final isDocked = playerDock == PlayerDock.docked && barVisible;

    useEffect(() {
      SystemChrome.setSystemUIOverlayStyle(
        SystemUiOverlayStyle(
          statusBarColor: backgroundColor, // status bar color
          statusBarIconBrightness: brightness == Brightness.dark
              ? Brightness.light
              : Brightness.dark,
        ),
      );
      return null;
    }, [backgroundColor, brightness]);

    final scale = context.theme.scaling;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    // A shell owns the space around the router, including the player, so the
    // legacy footer reserve would only add dead space under the outlet.
    final shellLayout = context.layout.shell;
    final routerSlot = MediaQuery(
      key: appRouterSlotKey,
      data: MediaQuery.of(context).copyWith(
        // Both docks lay the player out in flow, so nothing overlays the
        // router; a small pad keeps scrolled content off the bar's edge.
        // While the keyboard is open the scaffold pads the content itself,
        // so the reserve would be dead space above the keyboard. A shell
        // owns its own spacing around the outlet.
        padding: MediaQuery.paddingOf(context).copyWith(
          bottom: keyboardInset > 0 || shellLayout != null ? 0 : 12 * scale,
        ),
      ),
      child: const AutoRouter(),
    );

    final Widget content;
    if (shellLayout != null) {
      content = ShellLayoutHost(shell: shellLayout, content: routerSlot);
    } else {
      // A theme aside only mounts when the theme asked for one, the user has
      // it open, the window is wide enough for a third column, and the theme
      // actually filled the slot. It rides inside Sidebar's child so the
      // sidebar's own visibility rules hide it too, and the docked player
      // spans content plus aside.
      final asideOpen =
          ref.watch(userPreferencesProvider.select((s) => s.asideOpen));
      final hasAside = themeAsideVisible(
            themeAsks: context.asideEnabled,
            userOpen: asideOpen,
            windowWidth: MediaQuery.sizeOf(context).width,
          ) &&
          themeUiSlotExists(ref, 'aside.content');
      // The wrapper stays put whether or not the aside is mounted: adding a
      // parent above the keyed router subtree reparents `AutoRouter`, which
      // Flutter reports as a duplicate GlobalKey while the old parent still
      // holds it (same failure `appRouterSlotKey` documents below). The
      // stable Column keeps the keyed router at a fixed depth whether or not
      // the in-flow full-width player below is mounted.
      content = Column(
        children: [
          Expanded(
            child: Sidebar(
              contentFooter: isDocked ? const BottomPlayer() : null,
              child: Row(
                children: [
                  Expanded(child: routerSlot),
                  if (hasAside) ...[
                    const VerticalDivider(),
                    SizedBox(
                      width: context.asideWidth,
                      child: const AsideRegion(),
                    ),
                  ],
                ],
              ),
            ),
          ),
          // Full width: in flow under the sidebar, spanning the whole shell,
          // on exactly the docked bar's ground. NOT a scaffold footer, so
          // page content can never paint underneath and show through it.
          if (barVisible && !isDocked) const BottomPlayer(),
        ],
      );
    }

    // `chrome: inset` floats the shell in a rounded panel over a darkened
    // shade of the theme's own background. Both player docks ride inside
    // the panel; nothing is painted on the shade except the nav bar.
    final insetChrome = context.insetChrome;
    // Do not strip the bottom view insets here. shadcn's Scaffold consumes
    // them: it hides the footer (mobile nav bar, sliding overlay) while the
    // keyboard is up, pads the body by the keyboard height, and zeroes the inset for
    // descendants. Removing them globally made every text field believe the
    // keyboard did not exist, so the input and results sat underneath it.
    final scaffold = SafeArea(
      top: false,
      child: Scaffold(
        // Only the mobile nav bar floats now; the player bar is in flow in
        // `content`, so nothing can paint underneath it.
        footers: [
          // Where `BottomPlayer` renders `PlayerOverlay`, it occupies no
          // in-flow space but needs a full-window slot to slide in; it is
          // not part of the in-flow bar and keeps scaffold footer placement.
          if (shellLayout == null && !barVisible) const BottomPlayer(),
          if (shellLayout == null) const SpotubeNavigationBar(),
        ],
        floatingFooter: true,
        backgroundColor: realTransparent
            ? Colors.transparent
            : (insetChrome ? context.chromeInkColor : null),
        // Keep the wrapper depth constant whether the theme asks for inset
        // chrome or not. Toggling it (the usual first-frame race: the theme
        // resolves after the splash gate) moves the keyed router subtree to a
        // new parent; `appRouterSlotKey` then tries to reparent it while the
        // old `Expanded` still holds it, which Flutter reports as a duplicate
        // GlobalKey and the view dies. A zero-padding, zero-radius, transparent
        // wrapper is the flat layout, just with a stable element tree.
        child: Padding(
          padding: EdgeInsets.all(insetChrome ? context.chromeInsetGap : 0),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(
              insetChrome ? context.surfaceCornerRadius : 0,
            ),
            child: ColoredBox(
              color: insetChrome
                  ? context.theme.colorScheme.background
                  : Colors.transparent,
              child: content,
            ),
          ),
        ),
      ),
    );

    // Slots can add a band above/below the whole shell; the shell itself keeps
    // every remaining pixel, so a missing slot costs nothing.
    final hasShellBefore = themeUiSlotExists(ref, 'shell.before');
    final hasShellAfter = themeUiSlotExists(ref, 'shell.after');
    Widget shell = scaffold;
    if (hasShellBefore || hasShellAfter) {
      shell = Column(
        children: [
          if (hasShellBefore)
            const ThemeSlot(
              'shell.before',
              crossAxisAlignment: CrossAxisAlignment.stretch,
            ),
          Expanded(child: shell),
          if (hasShellAfter)
            const ThemeSlot(
              'shell.after',
              crossAxisAlignment: CrossAxisAlignment.stretch,
            ),
        ],
      );
    }

    // The overlay is painted above the shell but below theme screens, so its
    // content can be decorative or interactive without displacing anything.
    if (themeUiSlotExists(ref, 'app.overlay')) {
      shell = Stack(
        children: [
          shell,
          const Positioned.fill(
            child: ThemeSlot('app.overlay', stretch: true),
          ),
        ],
      );
    }

    return ThemeUiScreenHost(child: shell);
  }
}
