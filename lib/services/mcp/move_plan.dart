/// 关注分组移动的纯计算，便于单独测试。
class MoveDiff {
  const MoveDiff({required this.add, required this.remove});

  /// 需要新增的分组
  final List<int> add;

  /// 会被移除的分组
  final List<int> remove;

  bool get noChange => add.isEmpty && remove.isEmpty;
}

/// [current] 为 B 站返回的当前 tag 列表（可能含 0），
/// [target] 为目标分组；只传 {0} 表示移回默认分组。
MoveDiff computeMoveDiff(List<int> current, Set<int> target) {
  final currentGroups = current.where((tag) => tag != 0).toSet();
  if (target.length == 1 && target.contains(0)) {
    final remove = currentGroups.toList()..sort();
    return MoveDiff(add: const [], remove: remove);
  }
  final targetGroups = target.where((tag) => tag > 0).toSet();
  final add = targetGroups.difference(currentGroups).toList()..sort();
  final remove = currentGroups.difference(targetGroups).toList()..sort();
  return MoveDiff(add: add, remove: remove);
}
