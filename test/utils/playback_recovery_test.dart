import 'dart:async';

import 'package:PiliPlus/utils/playback_recovery.dart';
import 'package:flutter_test/flutter_test.dart';

class _Session {
  _Session(this.tester) {
    final start = tester.binding.clock.now();
    recovery = PlaybackRecovery(
      elapsed: () => tester.binding.clock.now().difference(start),
      snapshot: () => PlaybackRecoverySnapshot(
        position: position,
        eligible: eligible,
        wantsPlayback: wantsPlayback,
        buffering: buffering,
      ),
      recover: (attempt, isCancelled) async {
        attempts.add(attempt);
        if (pending != null) await pending!.future;
        if (!isCancelled()) committed++;
      },
      onExhausted: () => exhausted++,
    );
    recovery.start();
  }

  final WidgetTester tester;
  late final PlaybackRecovery recovery;
  Duration position = const Duration(seconds: 100);
  bool eligible = true;
  bool wantsPlayback = true;
  bool buffering = true;
  int committed = 0;
  int exhausted = 0;
  final List<int> attempts = [];
  Completer<void>? pending;

  Future<void> elapse(int seconds, {bool advance = false}) async {
    for (var i = 0; i < seconds; i++) {
      if (advance) position += const Duration(seconds: 1);
      await tester.pump(const Duration(seconds: 1));
    }
  }
}

void _testRecovery(
  String description,
  Future<void> Function(_Session session) body,
) {
  testWidgets(description, (tester) async {
    final session = _Session(tester);
    try {
      await body(session);
    } finally {
      session.recovery.stop();
    }
  });
}

void main() {
  _testRecovery('advancing playback ignores a stale buffering flag', (
    session,
  ) async {
    await session.elapse(60, advance: true);
    expect(session.attempts, isEmpty);
  });

  _testRecovery('reported media errors recover while audio time advances', (
    session,
  ) async {
    await session.elapse(20, advance: true);
    session.recovery.requestRecovery();
    expect(session.attempts, [1]);
    session.recovery.requestRecovery();
    expect(session.attempts, [1]);
    await session.elapse(10, advance: true);
    session.recovery.requestRecovery();
    expect(session.attempts, [1, 2]);
    await session.elapse(10, advance: true);
    session.recovery.requestRecovery();
    expect(session.attempts, [1, 2, 3]);
    await session.elapse(10, advance: true);
    session.recovery.requestRecovery();
    expect(session.attempts, [1, 2, 3]);
    expect(session.exhausted, 1);
  });

  _testRecovery('mid-playback stalls retry with backoff and a finite budget', (
    session,
  ) async {
    await session.elapse(5);
    expect(session.attempts, isEmpty);
    await session.elapse(1);
    expect(session.attempts, [1]);
    await session.elapse(9);
    expect(session.attempts, [1]);
    await session.elapse(1);
    expect(session.attempts, [1, 2]);
    await session.elapse(20);
    expect(session.attempts, [1, 2, 3]);
    await session.elapse(40);
    expect(session.attempts, [1, 2, 3]);
    expect(session.exhausted, 1);
    expect(session.recovery.isRunning, isFalse);
    session.recovery.start();
    await session.elapse(40);
    expect(session.attempts, [1, 2, 3]);
    expect(session.exhausted, 1);
  });

  _testRecovery('paused, seeking, or switching sessions do not recover', (
    session,
  ) async {
    session.wantsPlayback = false;
    await session.elapse(30);
    expect(session.attempts, isEmpty);
    session
      ..wantsPlayback = true
      ..eligible = false;
    await session.elapse(30);
    expect(session.attempts, isEmpty);
    session.eligible = true;
    await session.elapse(5);
    expect(session.attempts, isEmpty);
    await session.elapse(1);
    expect(session.attempts, [1]);
  });

  _testRecovery('a short stall clears when playback advances', (session) async {
    await session.elapse(4);
    session.buffering = false;
    await session.elapse(20, advance: true);
    expect(session.attempts, isEmpty);
  });

  _testRecovery('a brief recovery does not reset the retry budget', (
    session,
  ) async {
    await session.elapse(6);
    session.buffering = false;
    await session.elapse(3, advance: true);
    session.buffering = true;
    await session.elapse(11);
    expect(session.attempts, [1, 2]);
  });

  _testRecovery('15 seconds of stable playback restores the retry budget', (
    session,
  ) async {
    await session.elapse(6);
    session.buffering = false;
    await session.elapse(16, advance: true);
    session.buffering = true;
    await session.elapse(6);
    expect(session.attempts, [1, 1]);
  });

  _testRecovery(
    'stopping invalidates an in-flight recovery even after restart',
    (session) async {
      session.pending = Completer<void>();
      await session.elapse(6);
      expect(session.attempts, [1]);
      session.recovery
        ..stop()
        ..start();
      session.pending!.complete();
      await session.tester.pump();
      expect(session.committed, 0);
      session.pending = null;
      await session.elapse(6);
      expect(session.attempts, [1, 1]);
      expect(session.committed, 1);
    },
  );

  _testRecovery('slow recovery requests never run concurrently', (
    session,
  ) async {
    session.pending = Completer<void>();
    await session.elapse(60);
    expect(session.attempts, [1]);
    session.pending!.complete();
    await session.tester.pump();
    session.pending = null;
    await session.elapse(10);
    expect(session.attempts, [1, 2]);
  });
}
