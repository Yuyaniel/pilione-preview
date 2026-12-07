/// Keeps trial selection tied to the video's advertised tiers and normal streams.
abstract final class OfficialTrialQuality {
  static int? trialTarget({
    required int requested,
    required Iterable<int> available,
  }) {
    int? target;
    for (final quality in available) {
      if (quality > 80 &&
          quality <= requested &&
          (target == null || quality > target)) {
        target = quality;
      }
    }
    return target;
  }

  static int screenPreference({
    required bool fullScreen,
    required int fullScreenQuality,
    int? halfScreenQuality,
  }) =>
      !fullScreen &&
          halfScreenQuality != null &&
          halfScreenQuality < fullScreenQuality
      ? halfScreenQuality
      : fullScreenQuality;

  static bool isTrial({
    required int quality,
    required bool enabled,
    required Iterable<int> advertised,
    required Iterable<int> available,
  }) =>
      enabled &&
      quality > 80 &&
      advertised.contains(quality) &&
      !available.contains(quality);

  static int? preferred({
    required int preference,
    required bool enabled,
    required Iterable<int> advertised,
    required Iterable<int> available,
  }) {
    final candidates = <int>{
      ...available,
      if (enabled) ...advertised.where((quality) => quality > 80),
    };
    int? below;
    int? lowest;
    for (final quality in candidates) {
      if (lowest == null || quality < lowest) lowest = quality;
      if (quality <= preference && (below == null || quality > below)) {
        below = quality;
      }
    }
    return below ?? lowest;
  }
}
