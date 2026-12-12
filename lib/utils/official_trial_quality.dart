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

  /// 普通 playurl 尚未返回时，只能按用户预设猜一个目标档位提前请求。
  /// 只请求高于 1080P 的档位；返回流会在拿到普通档位表后再校验。
  static int? earlyRequest({
    required bool enabled,
    required int? preference,
  }) => enabled && preference != null && preference > 80 ? preference : null;

  /// 预取结果能否直接作为本次起播源。
  /// 目标必须与画质菜单算出的档位一致，且普通流本身不包含该档位。
  static bool canStartWith({
    required int? target,
    required int? preferred,
    required Iterable<int> normalAvailable,
  }) =>
      target != null &&
      target == preferred &&
      !normalAvailable.contains(target);

  /// 已请求更高档位的预取可以服务更低目标档位；
  /// 试用响应会包含不高于请求档位的可用流。
  static bool canReusePrefetch({
    required int requested,
    required int target,
  }) => requested >= target;
}
