/// Resolve history before opening media; a successful cloud zero is authoritative.
abstract final class PlaybackResume {
  static Duration resolve({
    Duration? explicitPosition,
    Duration? sessionPosition,
    required int cid,
    int? cloudTime,
    int? cloudCid,
    required Duration fallback,
    bool allowMissingCid = false,
  }) {
    if (explicitPosition != null) return explicitPosition;
    if (sessionPosition != null) return sessionPosition;
    if (cloudTime == null) return fallback;
    final samePart =
        cloudCid == cid ||
        (allowMissingCid && (cloudCid == null || cloudCid == 0));
    return cloudTime > 0 && samePart
        ? Duration(milliseconds: cloudTime)
        : Duration.zero;
  }
}

/// Native open/seek completes before its position events reach the target.
/// Keep that target available to an immediate quality switch in the meantime.
class PendingPlaybackPosition {
  Duration? _target;

  void begin(Duration? target) {
    _target = target;
  }

  Duration resolve(Duration actual) => _target ?? actual;

  void observe(Duration actual) {
    final target = _target;
    if (target != null &&
        actual >= target - const Duration(milliseconds: 500) &&
        (target > Duration.zero ||
            actual <= const Duration(milliseconds: 500))) {
      _target = null;
    }
  }
}
