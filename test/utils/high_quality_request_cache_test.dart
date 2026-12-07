import 'dart:async';

import 'package:PiliPlus/utils/high_quality_request_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('manual request shares pending and completed background work', () async {
    final cache = HighQualityRequestCache();
    final response = Completer<String?>();
    var requests = 0;
    Future<String?> fetch() {
      requests++;
      return response.future;
    }

    final background = cache.get('video', fetch);
    final manual = cache.get('video', fetch);
    expect(requests, 1);
    response.complete('stream');
    expect(await background, 'stream');
    expect(await manual, 'stream');
    expect(await cache.get('video', fetch), 'stream');
    expect(requests, 1);
  });

  test('cache reads do not extend stream expiry', () async {
    var now = DateTime(2026);
    final cache = HighQualityRequestCache(now: () => now);
    var requests = 0;
    Future<String?> fetch() async => 'stream-${++requests}';
    expect(await cache.get('video', fetch), 'stream-1');
    now = now.add(const Duration(minutes: 4));
    expect(await cache.get('video', fetch), 'stream-1');
    now = now.add(const Duration(minutes: 1));
    expect(await cache.get('video', fetch), 'stream-2');
  });

  test('failed responses and exceptions can be retried', () async {
    final cache = HighQualityRequestCache();
    expect(await cache.get('video', () async => null), isNull);
    await expectLater(
      cache.get('video', () async => throw StateError('offline')),
      throwsStateError,
    );
    expect(await cache.get('video', () async => 'recovered'), 'recovered');
  });

  test('reset prevents an old response from replacing new work', () async {
    final cache = HighQualityRequestCache();
    final oldResponse = Completer<String?>();
    final newResponse = Completer<String?>();
    final oldRequest = cache.get('video', () => oldResponse.future);
    cache.clear();
    final newRequest = cache.get('video', () => newResponse.future);
    oldResponse.complete('old');
    await oldRequest;
    final shared = cache.get('video', () async => 'unexpected');
    newResponse.complete('new');
    expect(await newRequest, 'new');
    expect(await shared, 'new');
    expect(await cache.get('video', () async => 'unexpected'), 'new');
  });

  test('bounded cache does not evict pending requests', () async {
    final cache = HighQualityRequestCache(maxEntries: 1);
    final response = Completer<String?>();
    final pending = cache.get('pending', () => response.future);
    await cache.get('first', () async => 'first');
    await cache.get('second', () async => 'second');
    final shared = cache.get('pending', () async => 'unexpected');
    response.complete('pending');
    expect(await pending, 'pending');
    expect(await shared, 'pending');
    expect(await cache.get('first', () async => 'refetched'), 'refetched');
  });
}
