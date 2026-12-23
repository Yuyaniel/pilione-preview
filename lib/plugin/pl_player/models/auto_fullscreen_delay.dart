import 'dart:async';

/// 「自动全屏延迟」一次性触发器：先待命，等视频加载完成并开始起播
/// （[notifyVideoLoaded]）后才开始倒计时，倒计时结束时尝试进入一次全屏。
///
/// - 视频未加载完成前：无论等多久都不启动倒计时，也不会全屏；
/// - 首次 [notifyVideoLoaded] 启动倒计时，之后重复通知不会重置计时；
/// - 倒计时结束时统一过 [canEnter] 把关并消费掉本次机会，之后不再补触发，
///   避免离开页面、退后台或手动操作后被旧计时器突然拉起全屏。
class AutoFullScreenDelay {
  AutoFullScreenDelay({
    required this.delay,
    required this.canEnter,
    required this.onEnter,
  });

  final Duration delay;
  final bool Function() canEnter;
  final void Function() onEnter;

  Timer? _timer;
  bool _countdownStarted = false;
  bool _done = false;

  bool get isPending => !_done;

  bool get isCountingDown => !_done && _countdownStarted;

  void notifyVideoLoaded() {
    if (_done || _countdownStarted) return;
    _countdownStarted = true;
    if (delay <= Duration.zero) {
      _finish();
      return;
    }
    _timer = Timer(delay, _finish);
  }

  void cancel() {
    _done = true;
    _timer?.cancel();
    _timer = null;
  }

  void _finish() {
    _timer = null;
    _done = true;
    if (canEnter()) onEnter();
  }
}
