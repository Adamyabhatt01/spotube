import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/modules/theme_background/palette_transition_scope.dart';
import 'package:spotube/provider/metadata_plugin/metadata_plugin_provider.dart';
import 'package:spotube/utils/theme_converter.dart';

/// Applies the plugin surface tint centrally via [CardTheme].
///
/// Inactive (no tint, or malformed tint) returns [child] unchanged,
/// preserving existing appearance exactly. When active, overrides only
/// the fill behavior (`filled: true`, `fillColor: tint`); surface
/// opacity/blur are deliberately left null so they keep resolving
/// through [ThemeData] (wired from `ThemeDefinition.surfaces` in main).
/// Cards with explicit `fillColor` keep their intentional appearance
/// since widget values beat component-theme values.
///
/// A tint declared by both themes crossfades on the palette clock; otherwise
/// every card would jump to the new fill while the palette around it was
/// still moving.
class ThemeSurfacesScope extends ConsumerWidget {
  final Widget child;
  const ThemeSurfacesScope({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Reads the retained active pair rather than the raw live providers:
    // during a theme reload the raw definition is null and the tint would
    // drop to untinted even though the old theme is still on screen.
    final tintHex = ref.watch(
      activeThemeDefinitionProvider.select((d) => d?.surfaces.tint),
    );
    if (tintHex == null) return child;

    late final Color tint;
    try {
      tint = ThemeConverter.parseColor(tintHex);
    } catch (_) {
      return child;
    }

    final transition = ThemeTransitionScope.maybeOf(context);
    return _SurfaceTintTransition(
      tint: tint,
      duration: transition?.duration ?? Duration.zero,
      curve: transition?.curve ?? kThemeTransitionCurve,
      child: child,
    );
  }
}

class _SurfaceTintTransition extends ImplicitlyAnimatedWidget {
  final Color tint;
  final Widget child;

  const _SurfaceTintTransition({
    required this.tint,
    required this.child,
    required super.duration,
    super.curve,
  });

  @override
  AnimatedWidgetBaseState<_SurfaceTintTransition> createState() =>
      _SurfaceTintTransitionState();
}

class _SurfaceTintTransitionState
    extends AnimatedWidgetBaseState<_SurfaceTintTransition> {
  _ColorTween? _tint;

  @override
  void forEachTween(TweenVisitor<dynamic> visitor) {
    _tint = visitor(
      _tint,
      widget.tint,
      (value) => _ColorTween(value as Color),
    ) as _ColorTween?;
  }

  @override
  Widget build(BuildContext context) {
    return ComponentTheme(
      data: CardTheme(filled: true, fillColor: _tint!.evaluate(animation)),
      child: widget.child,
    );
  }
}

class _ColorTween extends Tween<Color> {
  _ColorTween(Color begin) : super(begin: begin);

  @override
  Color lerp(double t) => Color.lerp(begin, end, t)!;
}
