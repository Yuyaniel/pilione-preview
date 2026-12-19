// 果冻胶囊底栏：可拖动切换 tab，选中胶囊带弹簧形变。
// 运动引擎见 jelly_motion.dart，移植自 Lume 的 NavigationJellyMotion。

import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:PiliPlus/common/widgets/gesture/horizontal_drag_gesture_recognizer.dart'
    show deviceTouchSlop;
import 'package:PiliPlus/common/widgets/jelly_navigation_bar/jelly_motion.dart';
import 'package:flutter/scheduler.dart' show Ticker;
// App 全程使用 material_ui 的主题体系（见 main.dart）。必须从这里取
// Theme/ColorScheme/ElevationOverlay，否则 Flutter 自带的 Theme.of 读到的是默认浅色主题。
import 'package:material_ui/material_ui.dart';

const _kHeight = 64.0;
const _kIndicatorWidth = 92.0;
const _kInset = 4.0;
const _kHorizontalMargin = 16.0;

/// 与 [FloatingNavigationDestination] 解耦的纯数据项。
class JellyDestination {
  const JellyDestination({
    required this.label,
    required this.icon,
    this.selectedIcon,
  });

  final String label;
  final Widget icon;
  final Widget? selectedIcon;
}

class JellyNavigationBar extends StatefulWidget {
  const JellyNavigationBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    this.onDestinationSelected,
    this.backgroundColor,
    this.indicatorColor,
    this.bottomPadding = 8.0,
  }) : assert(destinations.length >= 2),
       assert(0 <= selectedIndex && selectedIndex < destinations.length);

  final List<JellyDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int>? onDestinationSelected;

  final Color? backgroundColor;
  final Color? indicatorColor;
  final double bottomPadding;

  @override
  State<JellyNavigationBar> createState() => _JellyNavigationBarState();
}

class _JellyNavigationBarState extends State<JellyNavigationBar>
    with TickerProviderStateMixin {
  late JellyMotion _motion;
  Ticker? _ticker;
  int? _activePointer;
  Offset? _downPosition;
  bool _claimed = false;
  bool _disposed = false;
  bool _reduceMotion = false;
  Duration? _lastTick;

  int get _count => widget.destinations.length;
  double get _barWidth => _count * _kIndicatorWidth + 2 * _kInset;

  @override
  void initState() {
    super.initState();
    _motion = JellyMotion(widget.selectedIndex, _count);
    _motion.resize(_barWidth, _kHeight);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // MediaQuery 是 InheritedWidget。只能在 initState 返回后读取。
    _reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
  }

  @override
  void didUpdateWidget(covariant JellyNavigationBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final countChanged =
        oldWidget.destinations.length != widget.destinations.length;
    if (countChanged) {
      _motion = JellyMotion(widget.selectedIndex, _count);
      _motion.resize(_barWidth, _kHeight);
      _tick(Duration.zero);
    } else if (oldWidget.selectedIndex != widget.selectedIndex &&
        !_motion.dragging) {
      // 外部（返回键、代码）改了 tab：让胶囊跟随。
      if (_reduceMotion) {
        _motion.snapTo(widget.selectedIndex);
        _tick(Duration.zero);
      } else {
        _motion.select(widget.selectedIndex);
        _startTicker();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.dispose();
    super.dispose();
  }

  void _startTicker() {
    _ticker ??= createTicker(_tick);
    if (!_ticker!.isActive) {
      _lastTick = null;
      _ticker!.start();
    }
  }

  void _tick(Duration elapsed) {
    if (_disposed) return;
    final seconds = _lastTick == null
        ? 0.0
        : (elapsed - _lastTick!).inMicroseconds / 1e6;
    _lastTick = elapsed;
    _motion.advance(seconds);
    if (mounted) setState(() {});
    if (!_motion.running) {
      _ticker?.stop();
      _lastTick = null;
    }
  }

  void _onPointerDown(PointerDownEvent event, BuildContext barContext) {
    if (_activePointer != null) return;
    final box = barContext.findRenderObject() as RenderBox?;
    if (box == null) return;
    final local = box.globalToLocal(event.position);
    _activePointer = event.pointer;
    _downPosition = local;
    _claimed = false;
    if (!_reduceMotion) {
      _motion.begin(local.dx, local.dy);
      _startTicker();
    }
  }

  void _onPointerMove(PointerMoveEvent event, BuildContext barContext) {
    if (event.pointer != _activePointer || _downPosition == null) return;
    final box = barContext.findRenderObject() as RenderBox?;
    if (box == null) return;
    final local = box.globalToLocal(event.position);
    final delta = local - _downPosition!;
    if (!_claimed &&
        math.max(delta.dx.abs(), delta.dy.abs()) > deviceTouchSlop) {
      _claimed = true;
    }
    if (_claimed && !_reduceMotion) {
      _motion.drag(delta.dx, delta.dy);
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    if (event.pointer != _activePointer) return;
    _activePointer = null;
    final down = _downPosition;
    _downPosition = null;

    int index;
    if (_reduceMotion) {
      if (down == null) return;
      index = _motion.indexAt(down.dx);
      _motion.snapTo(index);
      _tick(Duration.zero);
    } else {
      index = _motion.finish();
      _startTicker();
    }
    if (index != widget.selectedIndex) {
      widget.onDestinationSelected?.call(index);
    }
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (event.pointer != _activePointer) return;
    _activePointer = null;
    _downPosition = null;
    if (_reduceMotion) {
      _motion.snapTo(widget.selectedIndex);
      _tick(Duration.zero);
    } else {
      _motion.select(widget.selectedIndex);
      _startTicker();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // 深色底栏由 darkenTheme 注入到 material_ui 的 NavigationBarTheme，
    // 必须用同一个类读取，否则读不到 surfaceTintColor 而回退成浅色。
    final barTheme = NavigationBarTheme.of(context);
    final padding = MediaQuery.viewPaddingOf(context);
    final frame = _motion.frame;

    // 与原 FloatingNavigationBar 一致：底色叠加 surfaceTint 并抬高 elevation。
    // 深色模式真正的深色来自 surfaceTintColor(surfaceContainerHighest) + elevation=3，
    // 少了 applySurfaceTint 这一步就会显示成浅色 surfaceContainer。
    final background = ElevationOverlay.applySurfaceTint(
      widget.backgroundColor ??
          barTheme.backgroundColor ??
          colors.surfaceContainer,
      barTheme.surfaceTintColor,
      barTheme.elevation ?? 3.0,
    );
    final indicator =
        widget.indicatorColor ??
        barTheme.indicatorColor ??
        colors.secondaryContainer.withValues(alpha: 0.8);

    final bar = SizedBox(
      width: _barWidth,
      height: _kHeight,
      child: Listener(
        onPointerDown: (e) => _onPointerDown(e, context),
        onPointerMove: (e) => _onPointerMove(e, context),
        onPointerUp: _onPointerUp,
        onPointerCancel: _onPointerCancel,
        behavior: HitTestBehavior.opaque,
        child: _JellyBarPainter(
          destinations: widget.destinations,
          frame: frame,
          count: _count,
          background: background,
          indicator: indicator,
          selectedColor: colors.onSecondaryContainer,
          unselectedColor: colors.onSurfaceVariant,
          textScale: MediaQuery.textScalerOf(context).scale(1).clamp(0.8, 1.3),
        ),
      ),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        padding.left + _kHorizontalMargin,
        0,
        padding.right + _kHorizontalMargin,
        widget.bottomPadding + padding.bottom,
      ),
      child: Semantics(role: SemanticsRole.tabBar, container: true, child: bar),
    );
  }
}

class _JellyBarPainter extends StatelessWidget {
  const _JellyBarPainter({
    required this.destinations,
    required this.frame,
    required this.count,
    required this.background,
    required this.indicator,
    required this.selectedColor,
    required this.unselectedColor,
    required this.textScale,
  });

  final List<JellyDestination> destinations;
  final JellyFrame frame;
  final int count;
  final Color background;
  final Color indicator;
  final Color selectedColor;
  final Color unselectedColor;
  final double textScale;

  @override
  Widget build(BuildContext context) {
    // 背景留在底栏圆角内；胶囊和内容不裁到圆角，才能像 Lume 一样向上鼓起。
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: ShapeDecoration(
            color: background,
            shape: const RoundedSuperellipseBorder(
              borderRadius: BorderRadius.all(.circular(_kHeight / 2)),
            ),
          ),
        ),
        Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..translateByDouble(
              frame.trackScale *
                  (frame.trackScaleX * frame.panelOffset +
                      (1 - frame.trackScaleX) *
                          (frame.originX - count * _kIndicatorWidth / 2)),
              frame.trackScale * frame.trackOffsetY,
              0,
              1,
            )
            ..scaleByDouble(
              frame.trackScale * frame.trackScaleX,
              frame.trackScale,
              1,
              1,
            ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ClipPath(
                clipper: _DifferencePathClip(frame, count),
                clipBehavior: Clip.antiAlias,
                child: _TabRow(
                  destinations: destinations,
                  active: false,
                  color: unselectedColor,
                  textScale: textScale,
                  contentScale: 1.0,
                ),
              ),
              CustomPaint(
                painter: _PillPainter(frame, count, indicator),
                child: const SizedBox.expand(),
              ),
              ClipPath(
                clipper: _PillPathClip(frame, count),
                clipBehavior: Clip.antiAlias,
                child: _TabRow(
                  destinations: destinations,
                  active: true,
                  color: selectedColor,
                  textScale: textScale,
                  contentScale: frame.contentScale,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TabRow extends StatelessWidget {
  const _TabRow({
    required this.destinations,
    required this.active,
    required this.color,
    required this.textScale,
    required this.contentScale,
  });

  final List<JellyDestination> destinations;
  final bool active;
  final Color color;
  final double textScale;
  final double contentScale;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(_kInset),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final destination in destinations)
            Expanded(
              // 每个 tab 以自己的格子为中心缩放，避免左右 tab 文字被整排缩放推向两边。
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.diagonal3Values(
                  contentScale,
                  contentScale,
                  1,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconTheme(
                      data: IconThemeData(size: 24, color: color),
                      child: active
                          ? (destination.selectedIcon ?? destination.icon)
                          : destination.icon,
                    ),
                    SizedBox(height: 2 * textScale),
                    Text(
                      destination.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12 * textScale,
                        color: color,
                        height: 1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Path _pillPath(Size size, JellyFrame frame, int count) {
  final itemWidth = ((size.width - 2 * _kInset) / count).clamp(0.0, size.width);
  final itemHeight = (size.height - 2 * _kInset).clamp(0.0, size.height);
  final centerX = _kInset + (frame.position + 0.5) * itemWidth;
  final halfWidth = itemWidth * frame.pillScaleX / 2;
  final halfHeight = itemHeight * frame.pillScaleY / 2;
  final radius = math.min(itemWidth, itemHeight) / 2;
  return Path()
    ..addRRect(
      RRect.fromLTRBR(
        centerX - halfWidth,
        size.height / 2 - halfHeight,
        centerX + halfWidth,
        size.height / 2 + halfHeight,
        Radius.elliptical(
          radius * frame.pillScaleX,
          radius * frame.pillScaleY,
        ),
      ),
    );
}

class _PillPathClip extends CustomClipper<Path> {
  const _PillPathClip(this.frame, this.count);

  final JellyFrame frame;
  final int count;

  @override
  Path getClip(Size size) => _pillPath(size, frame, count);

  @override
  bool shouldReclip(_PillPathClip old) => old.frame != frame || old.count != count;
}

class _DifferencePathClip extends CustomClipper<Path> {
  const _DifferencePathClip(this.frame, this.count);

  final JellyFrame frame;
  final int count;

  @override
  Path getClip(Size size) => Path.combine(
    PathOperation.difference,
    Path()..addRect(Offset.zero & size),
    _pillPath(size, frame, count),
  );

  @override
  bool shouldReclip(_DifferencePathClip old) =>
      old.frame != frame || old.count != count;
}

class _PillPainter extends CustomPainter {
  const _PillPainter(this.frame, this.count, this.color);

  final JellyFrame frame;
  final int count;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      _pillPath(size, frame, count),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_PillPainter old) =>
      old.frame != frame || old.count != count || old.color != color;
}
