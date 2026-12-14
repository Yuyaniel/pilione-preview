import 'dart:async';

import 'package:PiliPlus/utils/playback_prefetch.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('request starts before a consumer awaits it', () async {
    var calls = 0;
    final response = Completer<Object>();
    final prefetch = PlaybackPrefetch(() {
      calls++;
      return response.future;
    });
    expect(calls, 1);
    expect(prefetch.ready, isNull);
    final value = Object();
    response.complete(value);
    expect(await prefetch.resolve(), same(value));
    expect(prefetch.ready, same(value));
    expect(calls, 1);
  });

  test('startup budget includes time spent prefetching', () async {
    final response = Completer<String>();
    final prefetch = PlaybackPrefetch(() => response.future);
    const budget = Duration(milliseconds: 10);
    await Future<void>.delayed(budget * 2);
    final startup = prefetch.readyWithin(budget);
    response.complete('late');
    expect(await startup, isNull);
    expect(await prefetch.resolve(), 'late');
    expect(await prefetch.readyWithin(budget), 'late');
  });

  test('startup can use a response within the remaining budget', () async {
    final response = Completer<String>();
    final prefetch = PlaybackPrefetch(() => response.future);
    final startup = prefetch.readyWithin(const Duration(seconds: 1));
    response.complete('trial');
    expect(await startup, 'trial');
  });

  test('startup falls back on failure and retains the error', () async {
    final prefetch = PlaybackPrefetch<String>(() => throw StateError('failed'));
    expect(await prefetch.readyWithin(const Duration(seconds: 1)), isNull);
    await expectLater(prefetch.resolve(), throwsStateError);
  });

  test('a timed out wait can still reuse the same request later', () async {
    final response = Completer<String>();
    var calls = 0;
    final prefetch = PlaybackPrefetch(() {
      calls++;
      return response.future;
    });

    await expectLater(
      prefetch.resolve().timeout(const Duration(milliseconds: 10)),
      throwsA(isA<TimeoutException>()),
    );
    response.complete('trial');
    expect(await prefetch.resolve(), 'trial');
    expect(calls, 1);
  });

  test(
    'slow request leaves ordinary startup free and is reused later',
    () async {
      final response = Completer<String>();
      var calls = 0;
      final prefetch = PlaybackPrefetch(() {
        calls++;
        return response.future;
      });
      final opened = <String>[prefetch.ready ?? 'ordinary'];
      expect(opened, ['ordinary']);
      final first = prefetch.resolve();
      final second = prefetch.resolve();
      response.complete('trial');
      opened.add(await first);
      expect(await second, 'trial');
      expect(opened, ['ordinary', 'trial']);
      expect(
        calls,
        1,
        reason: 'overlapping consumers must not spend another trial',
      );
    },
  );

  test(
    'completed request can be selected without opening ordinary media',
    () async {
      final prefetch = PlaybackPrefetch(() async => 'trial');
      await Future<void>.delayed(Duration.zero);
      final opened = <String>[prefetch.ready ?? 'ordinary'];
      expect(opened, ['trial']);
      expect(await prefetch.resolve(), 'trial');
    },
  );

  test(
    'early request failure is safe until a later consumer uses it',
    () async {
      final response = Completer<Object>();
      final prefetch = PlaybackPrefetch(() => response.future);
      final error = StateError('trial unavailable');
      response.completeError(error);
      await Future<void>.delayed(Duration.zero);
      expect(prefetch.ready, isNull);
      expect(prefetch.isFailed, isTrue);
      await expectLater(prefetch.resolve(), throwsA(same(error)));
    },
  );

  test('discarding a request handles even a late failure', () async {
    final response = Completer<Object>();
    PlaybackPrefetch(() => response.future);
    response.completeError(StateError('page was closed'));
    await Future<void>.delayed(Duration.zero);
    // flutter_test fails this test on any unhandled asynchronous error.
  });

  test('synchronous request failure is retained too', () async {
    const error = FormatException('missing app credentials');
    final prefetch = PlaybackPrefetch<Object>(() => throw error);
    await Future<void>.delayed(Duration.zero);
    expect(prefetch.ready, isNull);
    await expectLater(prefetch.resolve(), throwsA(same(error)));
  });

  test('a new video never receives the previous request result', () async {
    final old = Completer<String>();
    final current = Completer<String>();
    final previous = PlaybackPrefetch(() => old.future);
    final next = PlaybackPrefetch(() => current.future);
    old.complete('old signed URL');
    await previous.resolve();
    expect(next.ready, isNull);
    current.complete('new signed URL');
    expect(await next.resolve(), 'new signed URL');
    expect(previous.ready, 'old signed URL');
  });
}
