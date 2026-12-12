import 'dart:typed_data';

import 'package:PiliPlus/utils/trial_response_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('cached bytes are reused until the ttl expires', () {
    var now = DateTime(2026, 1, 1);
    final cache = TrialResponseCache(now: () => now);
    final bytes = Uint8List.fromList([1, 2, 3]);

    cache.put('k', bytes);
    expect(cache.get('k'), same(bytes));

    now = now.add(const Duration(seconds: 61));
    expect(cache.get('k'), isNull);
  });

  test('least recently used entries are evicted first', () {
    var now = DateTime(2026, 1, 1);
    final cache = TrialResponseCache(now: () => now, maxEntries: 2);
    final first = Uint8List.fromList([1]);
    final second = Uint8List.fromList([2]);
    final third = Uint8List.fromList([3]);

    cache
      ..put('a', first)
      ..put('b', second);
    expect(cache.get('a'), same(first));
    cache.put('c', third);

    expect(cache.get('a'), same(first));
    expect(cache.get('b'), isNull);
    expect(cache.get('c'), same(third));
  });

  test('invalidate removes only the requested entry', () {
    final cache = TrialResponseCache();
    final bytes = Uint8List.fromList([1]);
    cache
      ..put('a', bytes)
      ..put('b', bytes)
      ..invalidate('a');

    expect(cache.get('a'), isNull);
    expect(cache.get('b'), same(bytes));
  });
}
