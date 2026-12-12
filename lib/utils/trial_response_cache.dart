import 'dart:typed_data';

/// 成功的官方试用 gRPC 响应短时缓存。
/// 保存原始 protobuf 字节，每次命中重新构造模型，避免共享可变播放数据。
class TrialResponseCache {
  TrialResponseCache({
    this.ttl = const Duration(seconds: 60),
    this.maxEntries = 12,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Duration ttl;
  final int maxEntries;
  final DateTime Function() _now;
  final Map<String, _Entry> _entries = {};

  Uint8List? get(String key) {
    final entry = _entries[key];
    if (entry == null) return null;
    if (!_now().isBefore(entry.expiresAt)) {
      _entries.remove(key);
      return null;
    }
    // 命中后移到队尾，淘汰时先丢最久未用的条目。
    _entries.remove(key);
    _entries[key] = entry;
    return entry.bytes;
  }

  void put(String key, Uint8List bytes) {
    _entries.remove(key);
    _entries[key] = _Entry(bytes, _now().add(ttl));
    _prune();
  }

  void invalidate(String key) => _entries.remove(key);

  void clear() => _entries.clear();

  void _prune() {
    final now = _now();
    _entries.removeWhere((_, entry) => !now.isBefore(entry.expiresAt));
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }
}

class _Entry {
  const _Entry(this.bytes, this.expiresAt);

  final Uint8List bytes;
  final DateTime expiresAt;
}
