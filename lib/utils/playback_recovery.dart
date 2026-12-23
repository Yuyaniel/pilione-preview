import 'dart:async';

class PlaybackRecoverySnapshot {
  const PlaybackRecoverySnapshot({
    required this.position,
    required this.eligible,
    required this.wantsPlayback,
    required this.buffering,
  });

  final Duration position;
  final bool eligible;
  final bool wantsPlayback;
  final bool buffering;
}

/// 只有持续停滞才恢复；短暂出帧不会清空失败计数。
/// 生命周期变化会使异步恢复结果失效，防止旧请求覆盖新视频或主动暂停。
class PlaybackRecovery {
  PlaybackRecovery({
    required this.snapshot,
    required this.recover,
    required this.onExhausted,
    Duration Function()? elapsed,
  }) : _elapsed = elapsed ?? (Stopwatch()..start()).readElapsed;

  final PlaybackRecoverySnapshot Function() snapshot;
  final Future<void> Function(int attempt, bool Function() isCancelled) recover;
  final void Function() onExhausted;
  final Duration Function() _elapsed;
  Timer? _timer;
  int _generation = 0;
  int _attempts = 0;
  bool _recovering = false;
  bool _exhausted = false;
  Duration? _lastRequestedAt;
  Duration? _lastPosition;
  Duration? _stalledSince;
  Duration? _healthySince;

  bool get isRunning => _timer != null;

  void start() {
    if (isRunning || _exhausted) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void stop() {
    _exhausted = false;
    _generation++;
    _timer?.cancel();
    _timer = null;
    _recovering = false;
    _attempts = 0;
    _lastPosition = null;
    _stalledSince = null;
    _healthySince = null;
    _lastRequestedAt = null;
  }

  /// Media errors such as a truncated HTTP stream can leave audio advancing
  /// while video decoding is stuck, so position based stall detection misses
  /// them. Let the player request a bounded recovery immediately.
  void requestRecovery() {
    if (_recovering || _exhausted) return;
    final state = snapshot();
    if (!state.eligible || !state.wantsPlayback) return;
    if (_attempts >= 3) {
      _timer?.cancel();
      _timer = null;
      _exhausted = true;
      onExhausted();
      return;
    }
    final now = _elapsed();
    final lastRequestedAt = _lastRequestedAt;
    if (lastRequestedAt != null &&
        now - lastRequestedAt < const Duration(seconds: 10)) {
      return;
    }
    _lastRequestedAt = now;
    _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    _recovering = true;
    unawaited(_runRecovery(++_attempts, _generation));
  }

  void _tick() {
    if (_recovering) return;
    final state = snapshot();
    final now = _elapsed();
    if (!state.eligible || !state.wantsPlayback) {
      _lastPosition = state.position;
      _stalledSince = null;
      _healthySince = null;
      return;
    }
    final advanced = _lastPosition != null && state.position > _lastPosition!;
    _lastPosition = state.position;
    if (advanced) {
      _stalledSince = null;
      if (state.buffering) {
        _healthySince = null;
        return;
      }
      _healthySince ??= now;
      // 连续正常播放 15 秒后，才允许一轮新的恢复预算。
      final lastRequestedAt = _lastRequestedAt;
      if (now - _healthySince! >= const Duration(seconds: 15) &&
          (lastRequestedAt == null ||
              now - lastRequestedAt >= const Duration(seconds: 15))) {
        _attempts = 0;
      }
      return;
    }
    _healthySince = null;
    _stalledSince ??= now;
    final delay = Duration(
      seconds: switch (_attempts) {
        0 => 5,
        1 => 10,
        _ => 20,
      },
    );
    if (now - _stalledSince! < delay) return;
    if (_attempts >= 3) {
      stop();
      _exhausted = true;
      onExhausted();
      return;
    }
    _recovering = true;
    final generation = _generation;
    unawaited(_runRecovery(++_attempts, generation));
  }

  Future<void> _runRecovery(int attempt, int generation) async {
    bool isCancelled() => generation != _generation || !isRunning;
    try {
      await recover(attempt, isCancelled);
    } catch (_) {
      // 网络与播放器失败仍消耗本轮预算，等待退避后再试。
    } finally {
      if (!isCancelled()) {
        _recovering = false;
        _lastPosition = snapshot().position;
        _stalledSince = _elapsed();
        _healthySince = null;
      }
    }
  }
}

extension on Stopwatch {
  Duration readElapsed() => elapsed;
}
