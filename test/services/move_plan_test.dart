import 'package:PiliPlus/services/mcp/move_plan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('移动到默认分组会清空自定义分组', () {
    final diff = computeMoveDiff([3, 5], {0});
    expect(diff.add, isEmpty);
    expect(diff.remove, [3, 5]);
    expect(diff.noChange, isFalse);
  });

  test('移动到自定义分组算出新增与移除', () {
    final diff = computeMoveDiff([3, 5], {3, 7});
    expect(diff.add, [7]);
    expect(diff.remove, [5]);
  });

  test('目标与现状一致视为无变化', () {
    final diff = computeMoveDiff([3], {3});
    expect(diff.noChange, isTrue);
    expect(computeMoveDiff(const [], {0}).noChange, isTrue);
  });

  test('当前无自定义分组时只体现新增', () {
    final diff = computeMoveDiff(const [], {9});
    expect(diff.add, [9]);
    expect(diff.remove, isEmpty);
  });

  test('忽略 B 站返回的 0', () {
    final diff = computeMoveDiff([0, 4], {4});
    expect(diff.noChange, isTrue);
  });

  test('特别关注 -10 可作为目标保留或新增', () {
    final preserve = computeMoveDiff([-10, 3], {-10, 7});
    expect(preserve.add, [7]);
    expect(preserve.remove, [3]);

    final addSpecial = computeMoveDiff([3], {-10, 7});
    expect(addSpecial.add, [-10, 7]);
    expect(addSpecial.remove, [3]);

    final keepWithDefault = computeMoveDiff([-10, 3], {0, -10});
    expect(keepWithDefault.add, isEmpty);
    expect(keepWithDefault.remove, [3]);
  });

  test('目标不包含 -10 时会移除特别关注', () {
    final diff = computeMoveDiff([-10, 3], {3});
    expect(diff.add, isEmpty);
    expect(diff.remove, [-10]);
  });
}
