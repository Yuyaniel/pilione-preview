import 'dart:async';

/// 共享高画质解析请求，只缓存成功响应的 JSON，避免调用方互相修改播放模型。
class HighQualityRequestCache {
  HighQualityRequestCache({
    this.ttl = const Duration(minutes: 5),
    this.maxEntries = 6,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Duration ttl;
  final int maxEntries;
  final DateTime Function() _now;
  final Map<Object, Future<String?>> _pending = {};
  final Map<Object, ({String json, DateTime expiresAt})> _completed = {};

  Future<String?> get(Object key, Future<String?> Function() request) {
    final pending = _pending[key];
    if (pending != null) return pending;
    final cached = _completed[key];
    if (cached != null) {
      if (_now().isBefore(cached.expiresAt)) {
        return Future.value(cached.json);
      }
      _completed.remove(key);
    }

    late final Future<String?> future;
    future = Future<String?>.sync(request).then(
      (json) {
        // clear 之后旧请求仍可能完成，不能重新填回已失效的缓存。
        if (identical(_pending[key], future)) {
          _pending.remove(key);
          if (json != null) {
            _completed[key] = (json: json, expiresAt: _now().add(ttl));
            while (_completed.length > maxEntries) {
              _completed.remove(_completed.keys.first);
            }
          }
        }
        return json;
      },
      onError: (Object error, StackTrace stack) {
        if (identical(_pending[key], future)) _pending.remove(key);
        Error.throwWithStackTrace(error, stack);
      },
    );
    _pending[key] = future;
    return future;
  }

  void clear() {
    _pending.clear();
    _completed.clear();
  }
}
