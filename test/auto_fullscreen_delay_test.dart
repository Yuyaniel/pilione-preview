import 'package:PiliPlus/plugin/pl_player/models/auto_fullscreen_delay.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('does not start countdown or enter before video is loaded', (
    tester,
  ) async {
    var enterCount = 0;
    final delay = AutoFullScreenDelay(
      delay: const Duration(seconds: 5),
      canEnter: () => true,
      onEnter: () => enterCount++,
    );

    expect(delay.isPending, isTrue);
    expect(delay.isCountingDown, isFalse);

    await tester.pump(const Duration(seconds: 30));
    expect(delay.isCountingDown, isFalse);
    expect(enterCount, 0);

    // Loading finishes 30s after arming: countdown starts now, not from arming.
    delay.notifyVideoLoaded();
    expect(delay.isCountingDown, isTrue);
    expect(enterCount, 0);

    await tester.pump(const Duration(seconds: 4));
    expect(enterCount, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(enterCount, 1);
    expect(delay.isPending, isFalse);
    expect(delay.isCountingDown, isFalse);
  });

  testWidgets('countdown starts on notifyVideoLoaded, not on creation', (
    tester,
  ) async {
    var enterCount = 0;
    final delay = AutoFullScreenDelay(
      delay: const Duration(seconds: 5),
      canEnter: () => true,
      onEnter: () => enterCount++,
    );

    await tester.pump(const Duration(seconds: 8));
    delay.notifyVideoLoaded();
    await tester.pump(const Duration(milliseconds: 4999));
    expect(enterCount, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(enterCount, 1);
  });

  testWidgets('repeated video loaded notifications never restart countdown', (
    tester,
  ) async {
    var enterCount = 0;
    final delay = AutoFullScreenDelay(
      delay: const Duration(seconds: 5),
      canEnter: () => true,
      onEnter: () => enterCount++,
    )..notifyVideoLoaded();

    await tester.pump(const Duration(seconds: 4));
    // Simulates quality switch / later reload / buffering recovery events.
    delay.notifyVideoLoaded();
    await tester.pump(const Duration(seconds: 1));
    expect(enterCount, 1, reason: 'must fire at original 5s deadline');

    await tester.pump(const Duration(seconds: 20));
    delay.notifyVideoLoaded();
    await tester.pump(const Duration(seconds: 5));
    expect(enterCount, 1);
    expect(delay.isPending, isFalse);
  });

  testWidgets('zero delay enters immediately once video is loaded', (
    tester,
  ) async {
    var enterCount = 0;
    final delay = AutoFullScreenDelay(
      delay: Duration.zero,
      canEnter: () => true,
      onEnter: () => enterCount++,
    );

    await tester.pump(const Duration(seconds: 10));
    expect(enterCount, 0);
    expect(delay.isCountingDown, isFalse);

    delay.notifyVideoLoaded();
    expect(enterCount, 1);
    expect(delay.isPending, isFalse);

    delay.notifyVideoLoaded();
    expect(enterCount, 1);
  });

  testWidgets('canEnter false at deadline consumes chance without entering', (
    tester,
  ) async {
    var canEnter = true;
    var enterCount = 0;
    final delay = AutoFullScreenDelay(
      delay: const Duration(seconds: 5),
      canEnter: () => canEnter,
      onEnter: () => enterCount++,
    )..notifyVideoLoaded();

    await tester.pump(const Duration(seconds: 2));
    // Backgrounded / page covered / auto fullscreen turned off mid-countdown.
    canEnter = false;
    await tester.pump(const Duration(seconds: 3));
    expect(enterCount, 0);
    expect(delay.isPending, isFalse);

    // Returning to page later must not unexpectedly fullscreen.
    canEnter = true;
    delay.notifyVideoLoaded();
    await tester.pump(const Duration(seconds: 10));
    expect(enterCount, 0);
  });

  testWidgets('already fullscreen at deadline is consumed without re-trigger', (
    tester,
  ) async {
    var isFullScreen = false;
    var enterCount = 0;
    final delay = AutoFullScreenDelay(
      delay: const Duration(seconds: 3),
      canEnter: () => !isFullScreen,
      onEnter: () {
        enterCount++;
        isFullScreen = true;
      },
    )..notifyVideoLoaded();

    await tester.pump(const Duration(seconds: 1));
    isFullScreen = true; // user entered fullscreen manually during countdown
    await tester.pump(const Duration(seconds: 2));
    expect(enterCount, 0);
    expect(delay.isPending, isFalse);
  });

  testWidgets('cancel before video loaded never starts timer', (tester) async {
    var enterCount = 0;
    final delay = AutoFullScreenDelay(
      delay: const Duration(seconds: 5),
      canEnter: () => true,
      onEnter: () => enterCount++,
    )..cancel();

    expect(delay.isPending, isFalse);
    delay.notifyVideoLoaded();
    expect(delay.isCountingDown, isFalse);

    await tester.pump(const Duration(seconds: 20));
    expect(enterCount, 0);
  });

  testWidgets('cancel during countdown cancels underlying timer', (
    tester,
  ) async {
    var enterCount = 0;
    final delay = AutoFullScreenDelay(
      delay: const Duration(seconds: 5),
      canEnter: () => true,
      onEnter: () => enterCount++,
    )..notifyVideoLoaded();

    await tester.pump(const Duration(seconds: 2));
    delay.cancel();
    expect(delay.isPending, isFalse);
    expect(delay.isCountingDown, isFalse);

    await tester.pump(const Duration(seconds: 10));
    delay.notifyVideoLoaded();
    expect(enterCount, 0);
    // testWidgets binding also asserts no Timer is left pending at teardown.
  });
}
