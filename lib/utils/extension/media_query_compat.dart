import 'package:material_ui/material_ui.dart';

/// 上游把 `context.xxx` 扩展换成了 Flutter SDK 补丁提供的
/// `MediaQuery.isPortraitOf / isTabletOf / shortestSideOf`。
/// 本机 SDK 未应用 `lib/scripts/media_query.patch`，这里提供等价实现。
abstract final class MediaQueryCompat {
  /// 与上游补丁一致：窄于 600 或纵向都算竖屏。
  static bool isPortrait(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width < 600 || size.height >= size.width;
  }

  /// 与上游补丁一致：最短边 >= 600 视为平板。
  static bool isTablet(BuildContext context) =>
      MediaQuery.sizeOf(context).shortestSide >= 600;

  static double shortestSide(BuildContext context) =>
      MediaQuery.sizeOf(context).shortestSide;
}
