import 'dart:async';
import 'dart:math' as math;

import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/services/kv_store/kv_store.dart';
import 'package:spotube/services/logger/logger.dart';
import 'package:spotube/services/wm_tools/close_guard.dart';
import 'package:spotube/utils/platform.dart';
import 'package:window_manager/window_manager.dart';

class WindowSize {
  final double height;
  final double width;
  final bool maximized;

  /// Top-left corner in logical pixels.
  ///
  /// Null on entries written before position was persisted (and whenever the
  /// platform cannot report it), so old JSON restores size only.
  final double? x;
  final double? y;

  WindowSize({
    required this.height,
    required this.width,
    required this.maximized,
    this.x,
    this.y,
  });

  factory WindowSize.fromJson(Map<String, dynamic> json) => WindowSize(
        height: json["height"],
        width: json["width"],
        maximized: json["maximized"],
        x: (json["x"] as num?)?.toDouble(),
        y: (json["y"] as num?)?.toDouble(),
      );

  Map<String, dynamic> toJson() => {
        "height": height,
        "width": width,
        "maximized": maximized,
        if (x != null) "x": x,
        if (y != null) "y": y,
      };
}

class WindowManagerTools with WidgetsBindingObserver, WindowListener {
  static WindowManagerTools? _instance;
  static WindowManagerTools get instance => _instance!;

  WindowManagerTools._();

  static Future<void> initialize() async {
    await windowManager.ensureInitialized();
    _instance = WindowManagerTools._();
    WidgetsBinding.instance.addObserver(instance);
    windowManager.addListener(instance);

    // Install close interception before the window can be shown. The call is
    // part of the unawaited startup step (no first-frame cost), but it must
    // finish before `show()`: otherwise a close landing in the gap destroys
    // the window without ever calling `useCloseBehavior`.
    await CloseGuard.instance.ready;

    await windowManager.waitUntilReadyToShow(
      const WindowOptions(
        title: "Spotube",
        backgroundColor: Colors.transparent,
        minimumSize: Size(300, 700),
        titleBarStyle: TitleBarStyle.hidden,
        center: true,
      ),
      () async {
        final savedSize = KVStoreService.windowSize;
        await windowManager.setResizable(true);
        if (savedSize?.maximized == true &&
            !(await windowManager.isMaximized())) {
          await windowManager.maximize();
        } else if (savedSize != null) {
          await windowManager.setSize(Size(savedSize.width, savedSize.height));
          final position = _visiblePosition(savedSize);
          if (position != null) {
            // Position is advisory: Wayland compositors own placement and may
            // refuse it. A refusal must never keep the window from showing.
            try {
              await windowManager.setPosition(position);
            } catch (e, stack) {
              await AppLogger.reportError(
                e,
                stack,
                'WindowManagerTools.restorePosition',
              );
            }
          }
        }

        await windowManager.focus();
        await windowManager.show();
      },
    );
  }

  /// The saved corner, pulled back onto the primary display.
  ///
  /// A window restored onto a monitor that is no longer attached would be
  /// invisible with no way to drag it back. `dart:ui` reports each display's
  /// size but not its origin, so a saved corner is kept only inside the
  /// primary display's bounds; anything else is clamped to the nearest edge.
  static Offset? _visiblePosition(WindowSize saved) {
    final x = saved.x;
    final y = saved.y;
    if (x == null || y == null) return null;

    final displays =
        WidgetsBinding.instance.platformDispatcher.displays;
    if (displays.isEmpty) return Offset(x, y);

    final display = displays.first;
    final logical = display.size / display.devicePixelRatio;
    final maxX = math.max(0.0, logical.width - saved.width);
    final maxY = math.max(0.0, logical.height - saved.height);

    return Offset(
      x.clamp(0.0, maxX).toDouble(),
      y.clamp(0.0, maxY).toDouble(),
    );
  }

  /// Coalesces the burst of move/resize events a drag produces into one write.
  Timer? _saveTimer;

  void _scheduleSave() {
    if (kIsMobile) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), () {
      unawaited(_saveWindowState());
    });
  }

  Future<void> _saveWindowState() async {
    try {
      final size = await windowManager.getSize();
      final position = await windowManager.getPosition();
      final isMaximized = await windowManager.isMaximized();
      await KVStoreService.setWindowSize(
        WindowSize(
          height: size.height,
          width: size.width,
          maximized: isMaximized,
          x: position.dx,
          y: position.dy,
        ),
      );
    } catch (e, stack) {
      await AppLogger.reportError(
        e,
        stack,
        'WindowManagerTools.saveWindowState',
      );
    }
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    _scheduleSave();
  }

  @override
  void onWindowMoved() {
    _scheduleSave();
  }
}
