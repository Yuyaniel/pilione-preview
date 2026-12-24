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
  String eofMessage(int offset, int expectedSize) =>
      'http: Stream ends prematurely at $offset, should be $expectedSize';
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

  testWidgets(
    'isolated media warnings and advancing HTTP EOFs do not recover',
    (
      tester,
    ) async {
      final session = _ManualSession();
      try {
        expect(session.recovery.reportMediaError('seek failed'), isFalse);
        expect(
          session.recovery.reportMediaError('invalid nal unit size'),
          isFalse,
        );
        expect(
          session.recovery.reportMediaError('missing picture in access unit'),
          isFalse,
        );

        // 真实日志中音频流约每 2 分钟被 CDN 断开一次，但字节偏移一直在前进。
        final audioOffsets = [
          3330720,
          7104960,
          10023840,
          12624480,
          15608160,
          18749312,
        ];
        var ms = 0;
        for (final offset in audioOffsets) {
          ms += 150000;
          await session.jumpTo(tester, ms);
          expect(
            session.recovery.reportMediaError(eofMessage(offset, 19006153)),
            isFalse,
          );
        }

        // 连续 3 次断流，但字节位置每次都大幅前进，属于可自动续传的断连。
        ms += 60000;
        for (final offset in [92182464, 211033632, 384184352]) {
          await session.jumpTo(tester, ms);
          expect(
            session.recovery.reportMediaError(eofMessage(offset, 565779515)),
            isFalse,
          );
          ms += 4000;
        }
        expect(session.attempts, isEmpty);
      } finally {
        session.recovery.stop();
      }
    },
  );

  testWidgets(
    'repeated HTTP EOF stuck at the same byte offset recovers while position advances',
    (tester) async {
      final session = _ManualSession();
      try {
        await session.jumpTo(tester, 0);
        expect(
          session.recovery.reportMediaError(
            eofMessage(579959701, 785736770),
          ),
          isFalse,
        );
        await session.jumpTo(tester, 1171);
        expect(
          session.recovery.reportMediaError(
            eofMessage(579959795, 785736770),
          ),
          isFalse,
        );
        await session.jumpTo(tester, 4478);
        expect(
          session.recovery.reportMediaError(
            eofMessage(579959795, 785736770),
          ),
          isTrue,
        );
        await tester.pump();
        expect(session.attempts, [1]);
        expect(session.position, greaterThan(const Duration(seconds: 100)));

        // 冷却期内重复报错不会并发触发第二次恢复。
        expect(
          session.recovery.reportMediaError(
            eofMessage(579959795, 785736770),
          ),
          isFalse,
        );
        expect(session.attempts, [1]);
      } finally {
        session.recovery.stop();
      }
    },
  );

  testWidgets(
    'HTTP EOF history is separated by stream size and cleared on stop',
    (
      tester,
    ) async {
      final session = _ManualSession();
      try {
        // 两条不同的流各出现 2 次相近偏移报错：总数虽够 4 次，但按流大小分组后都不满 3 次。
        for (var i = 0; i < 2; i++) {
          await session.jumpTo(tester, i * 1000);
          session.recovery.reportMediaError(eofMessage(10000000, 19000000));
          session.recovery.reportMediaError(eofMessage(10000050, 785000000));
          expect(session.attempts, isEmpty);
        }

        // 窗口内的两条记录被 stop 清空，重启后必须重新积累满 3 条。
        await session.jumpTo(tester, 60000);
        session.recovery.reportMediaError(eofMessage(20000000, 19000000));
        await session.jumpTo(tester, 61000);
        session.recovery.reportMediaError(eofMessage(20000000, 19000000));
        session.recovery.stop();
        session.recovery.start();
        await session.jumpTo(tester, 62000);
        expect(
          session.recovery.reportMediaError(eofMessage(20000000, 19000000)),
          isFalse,
        );
        await session.jumpTo(tester, 63000);
        expect(
          session.recovery.reportMediaError(eofMessage(20000000, 19000000)),
          isFalse,
        );
        await session.jumpTo(tester, 64000);
        expect(
          session.recovery.reportMediaError(eofMessage(20000000, 19000000)),
          isTrue,
        );
      } finally {
        session.recovery.stop();
      }
    },
  );

  testWidgets(
    'replaying the attached freeze log only recovers on the stuck video stream',
    (tester) async {
      // 来自 pilione_logs_画面不动日志.json 的全部 26 条 premature EOF：
      // (相对首条日志的毫秒数, 断点字节偏移, 文件总字节数)。
      const events = [
        (0, 92182464, 565779515),
        (48216, 211033632, 565779515),
        (114457, 384184352, 565779515),
        (129327, 408228704, 565779515),
        (87727589, 20690889, 34625166),
        (88072788, 858168387, 1316597493),
        (88235563, 25653481, 34625166),
        (88466857, 31304041, 34625166),
        (89372931, 16796397, 20772360),
        (172095527, 26641243, 33540108),
        (172548498, 3330720, 19006153),
        (172722350, 7104960, 19006153),
        (172854722, 10023840, 19006153),
        (172966564, 12624480, 19006153),
        (173097344, 15608160, 19006153),
        (173238334, 18749312, 19006153),
        (173439949, 3571428, 11944783),
        (173604791, 7144068, 11944783),
        (173794789, 11129988, 11944783),
        (174647082, 295173015, 785736770),
        (174833692, 10485760, 18924891),
        (175090780, 579959701, 785736770),
        (175091951, 579959795, 785736770),
        (175095258, 579959795, 785736770),
        (175099363, 579959795, 785736770),
        (175107617, 579959795, 785736770),
      ];
      final session = _ManualSession();
      final triggers = <int>[];
      try {
        for (final (ms, offset, total) in events) {
          await session.jumpTo(tester, ms);
          if (session.recovery.reportMediaError(eofMessage(offset, total))) {
            triggers.add(ms);
          }
        }
        // 随后 23:03:42.566 起的 NAL 与 Seek failed 爆发不再额外触发。
        await session.jumpTo(tester, 175107570);
        for (var i = 0; i < 8; i++) {
          expect(session.recovery.reportMediaError('Seek failed'), isFalse);
        }
        expect(triggers, [175095258]);
      } finally {
        session.recovery.stop();
      }
    },
  );
}

class _ManualSession {
  Duration now = Duration.zero;
  Duration position = const Duration(seconds: 100);
  final List<int> attempts = [];
  late final PlaybackRecovery recovery = PlaybackRecovery(
    elapsed: () => now,
    snapshot: () => PlaybackRecoverySnapshot(
      position: position,
      eligible: true,
      wantsPlayback: true,
      buffering: false,
    ),
    recover: (attempt, isCancelled) async {
      attempts.add(attempt);
    },
    onExhausted: () {},
  )..start();

  Future<void> jumpTo(WidgetTester tester, int milliseconds) async {
    final next = Duration(milliseconds: milliseconds);
    position += next - now;
    now = next;
    await tester.pump();
  }
}
