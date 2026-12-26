import 'dart:async';

class PlaybackRecoverySnapshot {
  const PlaybackRecoverySnapshot({
    required this.position,
    required this.eligible,
    required this.wantsPlayback,
    required this.buffering,
    this.videoOutputExpected = false,
  });

  final Duration position;
  final bool eligible;
  final bool wantsPlayback;
  final bool buffering;

  /// 画面当前应当持续出新帧（前台可见、非纯音频、未在缓冲等）。
  /// 仅在 true 时做视频帧停滞检测，避免把后台只听、页面遮挡、纯音频误判为画面卡死。
  final bool videoOutputExpected;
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
    this.sampleVideoFrame,
  }) : _elapsed = elapsed ?? (Stopwatch()..start()).readElapsed;

  final PlaybackRecoverySnapshot Function() snapshot;
  final Future<void> Function(int attempt, bool Function() isCancelled) recover;
  final void Function() onExhausted;
  final Duration Function() _elapsed;

  /// 读取当前已消费视频纹理的时间戳；返回 null 表示读不到，绝不能当作卡死。
  final Future<int?> Function()? sampleVideoFrame;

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

  // 解码错误只开启重点观察窗口，不直接重载；仍需视频帧时间戳确实停滞才恢复。
  Duration? _videoWatchUntil;
  Duration? _nalErrorAt;
  Duration? _missingPictureAt;

  // 纹理时间戳采样与冻结状态。先证明时间戳会随出帧变化（≥3 次变化且跨度 ≥1s），
  // 才允许启用冻结判定，防止个别设备时间戳恒定时每几秒误重载一次。
  bool _samplingFrame = false;
  int? _lastFrameTs;
  bool _frameProbeProven = false;
  Duration? _frameChangeWindowStart;
  int _frameChangesInWindow = 0;
  Duration? _lastFrameChangeAt;
  Duration? _positionAtLastFrameChange;
  String _lastTriggerReason = 'unknown';

  static const Duration _decodeWatchWindow = Duration(seconds: 20);
  static const Duration _nalPairWindow = Duration(seconds: 2);
  static const Duration _frameChangeProofSpan = Duration(seconds: 1);
  static const Duration _videoFrameStallThreshold = Duration(seconds: 5);
  static const Duration _videoFrameWatchStallThreshold = Duration(seconds: 4);

  bool get isRunning => _timer != null;

  /// 最近一次触发恢复的原因（position_stall / http_eof_stall / video_frame_stall），供日志记录。
  String get lastTriggerReason => _lastTriggerReason;

  /// 最近读到的纹理时间戳，供日志记录。
  int? get lastFrameTimestamp => _lastFrameTs;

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
    _videoWatchUntil = null;
    _nalErrorAt = null;
    _missingPictureAt = null;
    _lastTriggerReason = 'unknown';
    _resetFrameTracking();
  }

  /// mpv 的 HTTP 短读重连很常见：CDN 每隔几分钟断开、或音频流单独短读时，
  /// mpv 会自动 Range 续传，下载字节仍在推进，画面和声音都不受影响。
  /// 只有同一条流在 [_httpEofWindow] 内多次（≥3 次）卡在几乎同一字节偏移
  /// （跨度 ≤ [_httpEofMaxSpanBytes]）重连失败，才说明 HTTP 流真正卡死。
  /// 返回 true 表示本次确实发起了恢复请求。
  bool reportMediaError(String message) {
    final lower = message.toLowerCase();
    // 单次 NAL 错误 / 画面缺失 / seek failed 不直接重载；仅 NAL 与缺图成对出现时
    // 标记重点观察窗口，缩短后续“已确认的画面冻结”阈值。
    if (lower.contains('invalid nal unit')) {
      _nalErrorAt = _elapsed();
      _markVideoWatchIfPaired();
      return false;
    }
    if (lower.contains('missing picture in access unit')) {
      _missingPictureAt = _elapsed();
      _markVideoWatchIfPaired();
      return false;
    }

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
    return requestRecovery(reason: 'http_eof_stall');
  }

  void _markVideoWatchIfPaired() {
    final nal = _nalErrorAt;
    final missing = _missingPictureAt;
    if (nal == null || missing == null) return;
    if ((nal - missing).inMilliseconds.abs() > _nalPairWindow.inMilliseconds) {
      return;
    }
    _videoWatchUntil = _elapsed() + _decodeWatchWindow;
  }

  /// Explicit bounded recovery request (position stalls or confirmed HTTP stalls).
  bool requestRecovery({String reason = 'manual'}) {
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
    _lastTriggerReason = reason;
    _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    _recovering = true;
    unawaited(_runRecovery(++_attempts, _generation));
    return true;
  }

  void _tick() {
    if (_recovering || _exhausted) return;
    final state = snapshot();
    final now = _elapsed();
    _scheduleVideoFrameCheck(state);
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
      // 画面应持续出新帧但时间戳已超 3 秒未动时，即便音频带动 position 在走，
      // 也不算“正常播放”，避免反复画面冻结提前把重试预算清零。
      final lastChangeAt = _lastFrameChangeAt;
      final framesHealthy =
          sampleVideoFrame == null ||
          !state.videoOutputExpected ||
          lastChangeAt == null ||
          now - lastChangeAt < const Duration(seconds: 3);
      if (state.buffering || !framesHealthy) {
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
    _lastTriggerReason = 'position_stall';
    _recovering = true;
    final generation = _generation;
    unawaited(_runRecovery(++_attempts, generation));
  }

  void _scheduleVideoFrameCheck(PlaybackRecoverySnapshot state) {
    final sampler = sampleVideoFrame;
    final canCheck =
        sampler != null &&
        state.eligible &&
        state.wantsPlayback &&
        !state.buffering &&
        state.videoOutputExpected;
    if (!canCheck) {
      _resetFrameTracking();
      return;
    }
    if (_samplingFrame) return;
    _samplingFrame = true;
    unawaited(_runFrameSample(sampler, _generation));
  }

  Future<void> _runFrameSample(
    Future<int?> Function() sampler,
    int generation,
  ) async {
    try {
      final ts = await sampler();
      if (generation != _generation ||
          !isRunning ||
          _recovering ||
          _exhausted) {
        return;
      }
      _handleFrameSample(ts, snapshot(), _elapsed());
    } catch (_) {
      // 通道异常 / 纹理释放不等于画面卡死，不触发任何恢复。
    } finally {
      _samplingFrame = false;
    }
  }

  void _handleFrameSample(
    int? ts,
    PlaybackRecoverySnapshot state,
    Duration now,
  ) {
    if (ts == null ||
        !state.eligible ||
        !state.wantsPlayback ||
        state.buffering ||
        !state.videoOutputExpected) {
      _resetFrameTracking();
      return;
    }

    final last = _lastFrameTs;
    if (last == null) {
      _lastFrameTs = ts;
      _lastFrameChangeAt = now;
      _positionAtLastFrameChange = state.position;
      _frameChangeWindowStart = now;
      _frameChangesInWindow = 0;
      return;
    }

    if (ts != last) {
      // 出帧恢复推进：立即刷新最近出帧时刻，旧冻结计时自然作废。
      _lastFrameTs = ts;
      _lastFrameChangeAt = now;
      _positionAtLastFrameChange = state.position;
      _frameChangesInWindow++;
      final start = _frameChangeWindowStart ?? now;
      _frameChangeWindowStart = start;
      if (!_frameProbeProven &&
          _frameChangesInWindow >= 3 &&
          now - start >= _frameChangeProofSpan) {
        _frameProbeProven = true;
      }
      return;
    }

    if (!_frameProbeProven) return;

    final changedAt = _lastFrameChangeAt ?? now;
    final stillFor = now - changedAt;
    final inWatch = _videoWatchUntil != null && now < _videoWatchUntil!;
    final threshold = inWatch
        ? _videoFrameWatchStallThreshold
        : _videoFrameStallThreshold;
    if (stillFor < threshold) return;
    // 进度还在走才对应“画面卡住、音频继续”；整体进度停滞交给原有位置停滞逻辑。
    if (state.position <= (_positionAtLastFrameChange ?? state.position)) {
      return;
    }

    final triggered = requestRecovery(reason: 'video_frame_stall');
    if (triggered) {
      _resetFrameTracking();
    }
  }

  void _resetFrameTracking() {
    _lastFrameTs = null;
    _frameProbeProven = false;
    _frameChangeWindowStart = null;
    _frameChangesInWindow = 0;
    _lastFrameChangeAt = null;
    _positionAtLastFrameChange = null;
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

  /// 测试专用：直接驱动一次每秒检查，配合假时钟与假时间戳确定性回放。
  void tickForTest() => _tick();
}

extension on Stopwatch {
  Duration readElapsed() => elapsed;
}
