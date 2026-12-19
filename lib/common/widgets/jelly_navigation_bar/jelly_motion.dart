// 移植自 Lume (app.yuyaniel.lume.ui.browser.NavigationJellyMotion)。
// 一个自包含的弹簧求解器：拖动时把手指位移换算成连续 tab 索引，
// 松手吸附最近 tab，并用多个弹簧叠加出果冻形变。纯 Dart，无 Flutter 依赖。

import 'dart:math' as math;

/// 一帧的形状参数。widget 每帧读它来画胶囊和内容。
class JellyFrame {
  const JellyFrame({
    this.position = 0,
    this.pillScaleX = 1,
    this.pillScaleY = 1,
    this.contentScale = 1,
    this.panelOffset = 0,
    this.trackScale = 1,
    this.trackScaleX = 1,
    this.trackOffsetY = 0,
    this.originX = 0,
  });

  /// 连续索引，决定胶囊中心落在哪个 tab 上。
  final double position;

  /// 胶囊横/纵向拉伸。
  final double pillScaleX;
  final double pillScaleY;

  /// 选中项图标与文字的放大。
  final double contentScale;

  /// 整条底栏跟随手指的横向偏移（经过缓动，幅度有限）。
  final double panelOffset;

  /// 整条底栏的按压缩放。
  final double trackScale;

  /// 横向拉伸与形变支点。
  final double trackScaleX;
  final double trackOffsetY;
  final double originX;
}

double _coerceIn(double value, double low, double high) =>
    value < low ? low : (value > high ? high : value);

/// 解析解积分的弹簧。比 Simulation 更适合逐帧手动推进。
class _JellySpring {
  _JellySpring(this.value, this.stiffness, this.dampingRatio);

  double value;
  double velocity = 0;
  final double stiffness;
  final double dampingRatio;

  bool isAtRest(double target) =>
      (value - target).abs() < 0.0001 && velocity.abs() < 0.0001;

  void snapTo(double target) {
    value = target;
    velocity = 0;
  }

  void advance(double target, double seconds) {
    if (isAtRest(target)) {
      snapTo(target);
      return;
    }
    final displacement = value - target;
    final frequency = math.sqrt(stiffness);
    if (dampingRatio == 1.0) {
      final decay = math.exp(-frequency * seconds);
      final coefficient = velocity + frequency * displacement;
      value = target + (displacement + coefficient * seconds) * decay;
      velocity = (velocity - frequency * coefficient * seconds) * decay;
    } else {
      final damping = dampingRatio * frequency;
      final damped = frequency * math.sqrt(1 - dampingRatio * dampingRatio);
      final decay = math.exp(-damping * seconds);
      final cosine = math.cos(damped * seconds);
      final sine = math.sin(damped * seconds);
      final positionCoefficient = (velocity + damping * displacement) / damped;
      final velocityCoefficient =
          (damping * velocity + stiffness * displacement) / damped;
      value = target + decay * (displacement * cosine + positionCoefficient * sine);
      velocity = decay * (velocity * cosine - velocityCoefficient * sine);
    }
  }
}

/// 果冻底栏的运动状态机。
class JellyMotion {
  JellyMotion(int initialIndex, this.tabCount)
    : _position = _JellySpring(
        _coerceIn(initialIndex.toDouble(), 0, (tabCount - 1).toDouble()),
        1000.0,
        1.0,
      ),
      _velocity = _JellySpring(0, 300.0, 0.5),
      _press = _JellySpring(0, 1000.0, 1.0),
      _scaleX = _JellySpring(1, 250.0, 0.6),
      _scaleY = _JellySpring(1, 250.0, 0.7),
      _panel = _JellySpring(0, 300.0, 1.0),
      _trackY = _JellySpring(0, 240.0 / 0.9, _distortionDamping),
      _trackX = _JellySpring(1, 240.0 / 0.9, _distortionDamping),
      _trackPress = _JellySpring(1, 240.0 / 0.9, _distortionDamping) {
    _target = _position.value;
    _originX = width / 2;
    _publish();
  }

  static final double _distortionDamping = 18.0 / (2 * math.sqrt(240.0 * 0.9));

  final int tabCount;

  final _JellySpring _position;
  final _JellySpring _velocity;
  final _JellySpring _press;
  final _JellySpring _scaleX;
  final _JellySpring _scaleY;
  final _JellySpring _panel;
  final _JellySpring _trackY;
  final _JellySpring _trackX;
  final _JellySpring _trackPress;

  double _target = 0;
  double _pressTarget = 0;
  double _shapeTarget = 1;
  bool _releasePending = false;
  double _downX = 0;
  double _dragStartTarget = 0;
  double _dragStartPanel = 0;
  double _dragStartY = 0;
  double _movedDistance = 0;
  double _originX = 0;

  double width = 0;
  double height = 64;

  bool dragging = false;
  bool running = false;
  JellyFrame frame = const JellyFrame();

  double get _maxIndex => (tabCount - 1).toDouble();
  double get _tabWidth => math.max((width - 8) / tabCount, 0);

  void resize(double newWidth, double newHeight) {
    width = newWidth;
    height = newHeight;
    if (!dragging) _originX = width / 2;
    _publish();
  }

  /// 无动画跳到某个 tab（减少动态效果或直接同步外部状态时用）。
  void snapTo(int index) {
    _target = _coerceIn(index.toDouble(), 0, _maxIndex);
    _position.snapTo(_target);
    for (final spring in [_velocity, _press, _panel, _trackY]) {
      spring.snapTo(0);
    }
    for (final spring in [_scaleX, _scaleY, _trackX, _trackPress]) {
      spring.snapTo(1);
    }
    dragging = false;
    _releasePending = false;
    _pressTarget = 0;
    _shapeTarget = 1;
    running = false;
    _publish();
  }

  /// 带动画选中某个 tab。
  void select(int index) {
    dragging = false;
    _target = _coerceIn(index.toDouble(), 0, _maxIndex);
    _releasePending = true;
    _pressTarget = 0;
    _shapeTarget = 1;
    running = true;
  }

  /// 手指按下。positionX / positionY 是相对底栏自身的逻辑像素。
  void begin(double positionX, double positionY) {
    _downX = positionX;
    _originX = _coerceIn(positionX, 0, width);
    _dragStartY = _trackY.value;
    _movedDistance = 0;
    if (_tabWidth > 0) _target = indexAt(positionX).toDouble();
    _dragStartTarget = _target;
    _dragStartPanel = _panel.value;
    dragging = true;
    _releasePending = false;
    _pressTarget = 1;
    _shapeTarget = 1.3;
    _panel.velocity = 0;
    running = true;
  }

  /// 手指移动。传入相对按下点的位移。
  void drag(double distanceX, double distanceY) {
    if (!dragging || _tabWidth <= 0) return;
    final deltaX = distanceX;
    final deltaY = distanceY;
    _target = _coerceIn(_dragStartTarget + deltaX / _tabWidth, 0, _maxIndex);
    _panel.snapTo(_dragStartPanel + deltaX);
    _trackY.snapTo(_dragStartY + _rubberBand(deltaY, height) * 0.25);
    _trackX.snapTo(1 - (deltaY.abs() / 700).clamp(0.0, 1.0) * 0.08);
    _originX = _coerceIn(_downX + deltaX, 0, width);
    _movedDistance = math.max(_movedDistance, math.max(deltaX.abs(), deltaY.abs()));
    _publish();
  }

  /// 手指抬起，返回吸附到的 tab 索引。
  int finish() {
    final index = _movedDistance < 4 && _tabWidth > 0
        ? indexAt(_downX)
        : (_target + 0.5).floor().clamp(0, tabCount - 1);
    dragging = false;
    _panel.velocity = 0;
    _target = index.toDouble();
    _releasePending = true;
    running = true;
    return index;
  }

  /// 每帧推进。seconds 为距上一帧的秒数。
  void advance(double seconds) {
    final delta = _coerceIn(seconds, 0, 0.064);
    _position.advance(_target, delta);
    _velocity.advance(
      dragging && tabCount > 1 ? _position.velocity / _maxIndex : 0,
      delta,
    );
    if (!dragging) _panel.advance(0, delta);
    if (_releasePending &&
        (_position.value - _target).abs() < math.max(1, _maxIndex) * 0.025) {
      _releasePending = false;
      _pressTarget = 0;
      _shapeTarget = 1;
    }
    _press.advance(_pressTarget, delta);
    _scaleX.advance(_shapeTarget, delta);
    _scaleY.advance(_shapeTarget, delta);
    _trackPress.advance(dragging ? 1.025 : 1.0, delta);
    if (!dragging) {
      _trackY.advance(0, delta);
      _trackX.advance(1, delta);
      if (_trackX.isAtRest(1)) _originX = width / 2;
    }
    _publish();
    running =
        dragging ||
        _releasePending ||
        !_position.isAtRest(_target) ||
        !_velocity.isAtRest(0) ||
        !_press.isAtRest(0) ||
        !_scaleX.isAtRest(1) ||
        !_scaleY.isAtRest(1) ||
        !_panel.isAtRest(0) ||
        !_trackY.isAtRest(0) ||
        !_trackX.isAtRest(1) ||
        !_trackPress.isAtRest(1);
  }

  int indexAt(double positionX) =>
      ((positionX - 4) / _tabWidth).floor().clamp(0, tabCount - 1);

  void _publish() {
    final speed = _velocity.value / 10;
    frame = JellyFrame(
      position: _position.value,
      pillScaleX: _scaleX.value / (1 - (speed * 0.75).clamp(-0.2, 0.2)),
      pillScaleY: _scaleY.value * (1 - (speed * 0.25).clamp(-0.2, 0.2)),
      contentScale: 1 + 0.2 * _press.value,
      panelOffset: _panelOffset(_panel.value, width),
      trackScale: _trackPress.value,
      trackScaleX: _trackX.value,
      trackOffsetY: _trackY.value,
      originX: _originX,
    );
  }
}

double _rubberBand(double distance, double dimension) {
  if (distance == 0 || dimension <= 0) return 0;
  final damped = (1 - 1 / (distance.abs() * 0.14 / dimension + 1)) * dimension;
  return distance < 0 ? -damped : damped;
}

/// 把原始横向偏移压成小幅缓动，避免整条底栏被拖飞。
double _panelOffset(double rawOffset, double width) {
  if (width <= 0 || rawOffset == 0) return 0;
  final fraction = (rawOffset / width).clamp(-1.0, 1.0);
  final distance = fraction.abs();
  var low = 0.0;
  var high = 1.0;
  var parameter = distance;
  for (var i = 0; i < 10; i++) {
    final bezierX = parameter * parameter * (3 * (1 - parameter) * 0.58 + parameter);
    if (bezierX < distance) {
      low = parameter;
    } else {
      high = parameter;
    }
    parameter = (low + high) / 2;
  }
  final eased = parameter * parameter * (3 * (1 - parameter) + parameter);
  return (fraction < 0 ? -4 : 4) * eased;
}
