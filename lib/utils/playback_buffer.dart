import 'dart:math' as math;

/// 点播缓冲按媒体时间计量，对外返回实际还能播放的时长。
abstract final class PlaybackBuffer {
  static Duration playableDuration({
    required Duration bufferedUntil,
    required Duration position,
    required double speed,
  }) {
    if (!speed.isFinite || speed <= 0) return Duration.zero;
    final remaining = bufferedUntil.inMicroseconds - position.inMicroseconds;
    if (remaining <= 0) return Duration.zero;
    return Duration(microseconds: (remaining / speed).floor());
  }

  /// 自动扩容最多 64 MiB；用户明确设置的更大容量仍然保留。
  /// 后向缓存保持用户配置，避免前向扩容也把后向内存翻倍。
  static Map<String, String> options({
    required double seconds,
    required double sizeMiB,
    double speed = 1,
    int? bitrate,
  }) {
    final rate = speed.isFinite && speed > 0 ? speed : 1.0;
    final targetSeconds = seconds.isFinite && seconds >= 0
        ? seconds * rate
        : 16 * rate;
    final configuredBytes =
        ((sizeMiB.isFinite && sizeMiB >= 0 ? sizeMiB : 4) * 0x100000).round();
    var forwardBytes = configuredBytes;
    if (bitrate != null && bitrate > 0 && targetSeconds > 0) {
      // 为可变码率与封装开销留 25% 余量。
      final estimatedBytes = (bitrate / 8 * targetSeconds * 1.25).ceil();
      forwardBytes = math.max(
        configuredBytes,
        math.min(64 * 0x100000, estimatedBytes),
      );
    }
    return {
      'cache': 'yes',
      'cache-secs': targetSeconds.toStringAsFixed(3),
      'demuxer-hysteresis-secs': (targetSeconds / 1.5).toStringAsFixed(3),
      'demuxer-max-bytes': forwardBytes.toString(),
      'demuxer-max-back-bytes': configuredBytes.toString(),
    };
  }
}
