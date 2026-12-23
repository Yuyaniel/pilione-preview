import 'dart:async';

/// 「自动全屏延迟」一次性触发器：从进入播放页开始计时，
/// 「延迟到点」与「播放器就绪」都满足时才尝试进入一次全屏。
///
/// - 先起播、后到点：到点时触发；
/// - 先到点、后起播：播放器就绪时再触发（不再额外等待）；
/// - 触发那一刻统一过 [canEnter] 把关并消费掉本次机会，之后不再补触发，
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
  bool _delayElapsed = false;
  bool _playerReady = false;
  bool _done = false;

  bool get isPending => !_done;

  void start() {
    if (_done || _timer != null || _delayElapsed) return;
    if (delay <= Duration.zero) {
      _delayElapsed = true;
      _tryEnter();
      return;
    }
    _timer = Timer(delay, () {
      _timer = null;
      _delayElapsed = true;
      _tryEnter();
    });
  }

  void notifyPlayerReady() {
    if (_done) return;
    _playerReady = true;
    _tryEnter();
  }

  void cancel() {
    _done = true;
    _timer?.cancel();
    _timer = null;
  }

  void _tryEnter() {
    if (_done || !_delayElapsed || !_playerReady) return;
    _done = true;
    if (canEnter()) onEnter();
  }
}
