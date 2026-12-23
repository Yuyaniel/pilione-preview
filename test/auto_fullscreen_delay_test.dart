import 'package:PiliPlus/plugin/pl_player/models/auto_fullscreen_delay.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('zero delay enters immediately once player is ready', (
    tester,
  ) async {
    var enterCount = 0;
    final readyFirst = AutoFullScreenDelay(
      delay: Duration.zero,
      canEnter: () => true,
      onEnter: () => enterCount++,
    )..start();
    expect(enterCount, 0);
    readyFirst.notifyPlayerReady();
    expect(enterCount, 1);
    expect(readyFirst.isPending, isFalse);

    // Player ready before start (or repeated notify) still enters only once.
    readyFirst.notifyPlayerReady();
    expect(enterCount, 1);

    var lateStartCount = 0;
    AutoFullScreenDelay(
      delay: Duration.zero,
      canEnter: () => true,
      onEnter: () => lateStartCount++,
    ).start();
    // Without notifyPlayerReady a zero delay still waits for readiness.
    expect(lateStartCount, 0);
  });

  testWidgets('player ready before delay enters exactly at deadline', (
    tester,
  ) async {
    var enterCount = 0;
    final delay = AutoFullScreenDelay(
      delay: const Duration(seconds: 5),
      canEnter: () => true,
      onEnter: () => enterCount++,
    );

    // Not started: notifying ready alone must not enter.
    delay.notifyPlayerReady();
    await tester.pump(const Duration(seconds: 10));
    expect(enterCount, 0);

    // Re-arm a fresh instance as the page would on entry.
    final armed = AutoFullScreenDelay(
      delay: const Duration(seconds: 5),
      canEnter: () => true,
      onEnter: () => enterCount++,
    )..start();
    expect(armed.isPending, isTrue);

    await tester.pump(const Duration(seconds: 1));
    armed.notifyPlayerReady();
    await tester.pump(const Duration(milliseconds: 3999));
    expect(enterCount, 0);

    await tester.pump(const Duration(milliseconds: 1));
    expect(enterCount, 1);
    expect(armed.isPending, isFalse);

    // Late source reloads must not trigger a second auto fullscreen.
    armed.notifyPlayerReady();
    await tester.pump(const Duration(seconds: 10));
    expect(enterCount, 1);
  });

  testWidgets(
    'player ready after delay enters as soon as ready without extra wait',
    (
      tester,
    ) async {
      var enterCount = 0;
      final delay = AutoFullScreenDelay(
        delay: const Duration(seconds: 5),
        canEnter: () => true,
        onEnter: () => enterCount++,
      )..start();

      await tester.pump(const Duration(seconds: 5));
      expect(enterCount, 0, reason: 'player is still loading at deadline');
      expect(delay.isPending, isTrue);

      await tester.pump(const Duration(seconds: 3));
      delay.notifyPlayerReady();
      expect(
        enterCount,
        1,
        reason: 'delay already elapsed so enter immediately',
      );
      expect(delay.isPending, isFalse);

      await tester.pump(const Duration(seconds: 20));
      expect(enterCount, 1);
    },
  );

  testWidgets(
    'canEnter is checked once at trigger and false consumes the chance',
    (
      tester,
    ) async {
      var canEnter = true;
      var enterCount = 0;
      final delay = AutoFullScreenDelay(
        delay: const Duration(seconds: 5),
        canEnter: () => canEnter,
        onEnter: () => enterCount++,
      )..start();
      delay.notifyPlayerReady();

      // Page covered / backgrounded / setting turned off at the trigger moment.
      canEnter = false;
      await tester.pump(const Duration(seconds: 5));
      expect(enterCount, 0);
      expect(delay.isPending, isFalse);

      // Returning to the page later must not unexpectedly fullscreen.
      canEnter = true;
      delay.notifyPlayerReady();
      await tester.pump(const Duration(seconds: 10));
      expect(enterCount, 0);
    },
  );

  testWidgets('player ready after deadline also re-checks canEnter', (
    tester,
  ) async {
    var canEnter = true;
    var enterCount = 0;
    final delay = AutoFullScreenDelay(
      delay: const Duration(seconds: 5),
      canEnter: () => canEnter,
      onEnter: () => enterCount++,
    )..start();

    await tester.pump(const Duration(seconds: 5));
    canEnter = false;
    delay.notifyPlayerReady();
    expect(enterCount, 0);
    expect(delay.isPending, isFalse);
  });

  testWidgets(
    'already fullscreen (canEnter false) is consumed without re-trigger',
    (
      tester,
    ) async {
      var isFullScreen = true;
      var enterCount = 0;
      final delay = AutoFullScreenDelay(
        delay: const Duration(seconds: 3),
        canEnter: () => !isFullScreen,
        onEnter: () {
          enterCount++;
          isFullScreen = true;
        },
      )..start();
      delay.notifyPlayerReady();

      await tester.pump(const Duration(seconds: 3));
      expect(enterCount, 0);
      isFullScreen = false;
      delay.notifyPlayerReady();
      await tester.pump(const Duration(seconds: 10));
      expect(enterCount, 0);
    },
  );

  testWidgets(
    'cancel prevents pending timer from firing and cancels underlying timer',
    (
      tester,
    ) async {
      var enterCount = 0;
      final delay = AutoFullScreenDelay(
        delay: const Duration(seconds: 5),
        canEnter: () => true,
        onEnter: () => enterCount++,
      )..start();

      await tester.pump(const Duration(seconds: 2));
      delay.cancel();
      expect(delay.isPending, isFalse);

      await tester.pump(const Duration(seconds: 10));
      delay.notifyPlayerReady();
      expect(enterCount, 0);
      // testWidgets binding also asserts no Timer is left pending at teardown.
    },
  );

  testWidgets(
    'cancel after deadline but before readiness prevents late enter',
    (
      tester,
    ) async {
      var enterCount = 0;
      final delay = AutoFullScreenDelay(
        delay: const Duration(seconds: 5),
        canEnter: () => true,
        onEnter: () => enterCount++,
      )..start();

      await tester.pump(const Duration(seconds: 6));
      delay.cancel();
      delay.notifyPlayerReady();
      expect(enterCount, 0);
    },
  );

  testWidgets(
    'repeated start does not restart clock or schedule duplicate timers',
    (tester) async {
      var enterCount = 0;
      final delay = AutoFullScreenDelay(
        delay: const Duration(seconds: 5),
        canEnter: () => true,
        onEnter: () => enterCount++,
      )..start();
      delay.notifyPlayerReady();

      await tester.pump(const Duration(seconds: 4));
      delay.start();
      await tester.pump(const Duration(seconds: 1));
      expect(enterCount, 1, reason: 'original deadline unchanged');
      await tester.pump(const Duration(seconds: 10));
      expect(enterCount, 1);
    },
  );
}
