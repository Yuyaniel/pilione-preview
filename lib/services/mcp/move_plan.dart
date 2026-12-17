/// 关注分组移动的纯计算，便于单独测试。
class MoveDiff {
  const MoveDiff({required this.add, required this.remove});

  /// 需要新增的分组
  final List<int> add;

  /// 会被移除的分组
  final List<int> remove;

  bool get noChange => add.isEmpty && remove.isEmpty;
}

/// [current] 为 B 站返回的当前 tag 列表（可能含 0、-10），
/// [target] 为目标分组；0 表示默认分组（不落库），-10 表示特别关注。
/// 只传 {0} 表示移回默认分组；要让结果保留特别关注，target 必须包含 -10。
MoveDiff computeMoveDiff(List<int> current, Set<int> target) {
  final currentGroups = current.where((tag) => tag != 0).toSet();
  final targetGroups = target.where((tag) => tag != 0).toSet();
  final add = targetGroups.difference(currentGroups).toList()..sort();
  final remove = currentGroups.difference(targetGroups).toList()..sort();
  return MoveDiff(add: add, remove: remove);
}
