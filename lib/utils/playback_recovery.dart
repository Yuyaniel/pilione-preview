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

final RegExp _prematureEofPattern = RegExp(
  r'stream ends prematurely at (\d+),\s*should be (\d+)',
  caseSensitive: false,
);

class _HttpEofSample {
  const _HttpEofSample(this.at, this.offset);

  final Duration at;
  final int offset;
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
  final Map<int, List<_HttpEofSample>> _httpEofSamples = {};

  static const Duration _httpEofWindow = Duration(seconds: 20);
  static const int _httpEofMinSamples = 3;
  static const int _httpEofMaxSpanBytes = 256 * 1024;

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
    _httpEofSamples.clear();
  }

  /// mpv 的 HTTP 短读重连很常见：CDN 每隔几分钟断开、或音频流单独短读时，
  /// mpv 会自动 Range 续传，下载字节仍在推进，画面和声音都不受影响。
  /// 只有同一条流在 [_httpEofWindow] 内多次（≥3 次）卡在几乎同一字节偏移
  /// （跨度 ≤ [_httpEofMaxSpanBytes]）重连失败，才说明 HTTP 流真正卡死。
  /// 返回 true 表示本次确实发起了恢复请求。
  bool reportMediaError(String message) {
    final match = _prematureEofPattern.firstMatch(message);
    if (match == null) return false;
    final offset = int.tryParse(match.group(1)!);
    final expectedSize = int.tryParse(match.group(2)!);
    if (offset == null || expectedSize == null || expectedSize <= 0) {
      return false;
    }
    final state = snapshot();
    if (!state.eligible || !state.wantsPlayback || _recovering || _exhausted) {
      return false;
    }

    final now = _elapsed();
    final cutoff = now - _httpEofWindow;
    _httpEofSamples.removeWhere((_, samples) {
      samples.removeWhere((sample) => sample.at < cutoff);
      return samples.isEmpty;
    });
    final samples = _httpEofSamples.putIfAbsent(expectedSize, () => [])
      ..add(_HttpEofSample(now, offset));
    if (samples.length < _httpEofMinSamples) return false;

    var minOffset = samples.first.offset;
    var maxOffset = samples.first.offset;
    for (final sample in samples.skip(1)) {
      if (sample.offset < minOffset) minOffset = sample.offset;
      if (sample.offset > maxOffset) maxOffset = sample.offset;
    }
    if (maxOffset - minOffset > _httpEofMaxSpanBytes) return false;
    return requestRecovery();
  }

  /// Explicit bounded recovery request (position stalls or confirmed HTTP stalls).
  bool requestRecovery() {
    if (_recovering || _exhausted) return false;
    final state = snapshot();
    if (!state.eligible || !state.wantsPlayback) return false;
    if (_attempts >= 3) {
      _timer?.cancel();
      _timer = null;
      _exhausted = true;
      onExhausted();
      return false;
    }
    final now = _elapsed();
    final lastRequestedAt = _lastRequestedAt;
    if (lastRequestedAt != null &&
        now - lastRequestedAt < const Duration(seconds: 10)) {
      return false;
    }
    _lastRequestedAt = now;
    _httpEofSamples.clear();
    _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    _recovering = true;
    unawaited(_runRecovery(++_attempts, _generation));
    return true;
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
