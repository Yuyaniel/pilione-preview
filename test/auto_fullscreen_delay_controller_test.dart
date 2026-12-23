import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:media_kit/media_kit.dart';

class _FakePlayer extends Fake implements NativePlayer {
  @override
  final state = PlayerState();

  final positions = StreamController<Duration>.broadcast(sync: true);
  final durations = StreamController<Duration>.broadcast(sync: true);
  final playings = StreamController<bool>.broadcast(sync: true);
  final bufferings = StreamController<bool>.broadcast(sync: true);
  final completeds = StreamController<bool>.broadcast(sync: true);

  @override
  late final stream = PlayerStream(
    const Stream.empty(),
    playings.stream,
    completeds.stream,
    positions.stream,
    durations.stream,
    bufferings.stream,
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
  );

  @override
  Future<void> dispose() async {
    await positions.close();
    await durations.close();
    await playings.close();
    await bufferings.close();
    await completeds.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    directory = await Directory('.dart_tool').createTemp('auto-fs-ctrl-');
    Hive.init(directory.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.video = await Hive.openBox('video');
    GStorage.localCache = await Hive.openBox('localCache');
    Request();
    Request.dio.interceptors
      ..clear()
      ..add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: const {'code': 0, 'data': {}},
            ),
          ),
        ),
      );
  });

  tearDownAll(() async {
    Request.dio.close(force: true);
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() async {
    await GStorage.setting.clear();
    await GStorage.setting.put(SettingBoxKey.enableAutoEnter, true);
    await GStorage.setting.put(
      SettingBoxKey.autoEnterFullScreenDelaySeconds,
      5,
    );
  });

  tearDown(() async {
    await GStorage.setting.clear();
  });

  testWidgets(
    'ignores playback before source opened; starts countdown only after video plays without buffering',
    (tester) async {
      final player = _FakePlayer();
      final pl = PlPlayerController.forTesting(player)
        ..playerStatus = PlayerStatus.playing;
      addTearDown(pl.cancelAutoFullScreenDelay);

      var pageActive = true;
      pl.prepareAutoFullScreenOnEntry(isPageActive: () => pageActive);
      expect(pl.debugAutoFullScreenDelayPending, isTrue);
      expect(pl.debugAutoFullScreenDelayCountingDown, isFalse);

      // Previous video (e.g. preInit singleton) is still playing before new source opens.
      player.state.playing = true;
      player.state.buffering = false;
      player.positions.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 10));
      expect(pl.debugAutoFullScreenDelayCountingDown, isFalse);

      // New source open finished (setDataSource -> dataStatus.loaded), still buffering.
      player.state.playing = false;
      player.state.buffering = true;
      pl.debugNotifyAutoFullScreenSourceOpened();
      await tester.pump(const Duration(seconds: 20));
      expect(pl.debugAutoFullScreenDelayCountingDown, isFalse);

      // Unpausing starts playback intent, but still buffering -> must not start yet.
      player
        ..state.playing = true
        ..bufferings.add(true);
      await tester.pump(const Duration(seconds: 10));
      expect(pl.debugAutoFullScreenDelayCountingDown, isFalse);

      // Buffering cleared while playing: video finished initial loading -> countdown begins.
      player.state.buffering = false;
      player.bufferings.add(false);
      expect(pl.debugAutoFullScreenDelayCountingDown, isTrue);
      expect(pl.debugAutoFullScreenDelayPending, isTrue);

      // Further buffering / position events (quality switch etc.) must not reset it.
      await tester.pump(const Duration(seconds: 3));
      player
        ..state.buffering = true
        ..bufferings.add(true)
        ..state.buffering = false
        ..bufferings.add(false);
      expect(pl.debugAutoFullScreenDelayCountingDown, isTrue);

      // Page goes inactive before deadline: timer elapses without entering fullscreen.
      pageActive = false;
      await tester.pump(const Duration(seconds: 2));
      expect(pl.debugAutoFullScreenDelayPending, isFalse);
      expect(pl.debugAutoFullScreenDelayCountingDown, isFalse);
      expect(pl.isFullScreen.value, isFalse);

      unawaited(player.dispose());
    },
  );

  testWidgets(
    'position ticks after source opened start countdown when not buffering',
    (tester) async {
      final player = _FakePlayer();
      final pl = PlPlayerController.forTesting(player);
      addTearDown(pl.cancelAutoFullScreenDelay);

      pl
        ..prepareAutoFullScreenOnEntry()
        ..debugNotifyAutoFullScreenSourceOpened();
      await tester.pump(const Duration(seconds: 8));
      expect(pl.debugAutoFullScreenDelayCountingDown, isFalse);

      // Fast start: no buffering transition observed, playback position advances.
      player.state.playing = true;
      player.state.buffering = false;
      player.positions.add(const Duration(milliseconds: 300));
      expect(pl.debugAutoFullScreenDelayCountingDown, isTrue);

      await tester.pump(const Duration(seconds: 3));
      pl.cancelAutoFullScreenDelay();
      expect(pl.debugAutoFullScreenDelayPending, isFalse);
      await tester.pump(const Duration(seconds: 10));
      expect(pl.isFullScreen.value, isFalse);

      unawaited(player.dispose());
    },
  );

  test('zero delay or disabled auto fullscreen does not arm delay', () async {
    final player = _FakePlayer();
    final pl = PlPlayerController.forTesting(player);
    addTearDown(pl.cancelAutoFullScreenDelay);

    await GStorage.setting.put(
      SettingBoxKey.autoEnterFullScreenDelaySeconds,
      0,
    );
    pl.prepareAutoFullScreenOnEntry();
    expect(pl.debugAutoFullScreenDelayPending, isFalse);

    await GStorage.setting.put(
      SettingBoxKey.autoEnterFullScreenDelaySeconds,
      5,
    );
    await GStorage.setting.put(SettingBoxKey.enableAutoEnter, false);
    pl.prepareAutoFullScreenOnEntry();
    expect(pl.debugAutoFullScreenDelayPending, isFalse);

    unawaited(player.dispose());
  });
}
