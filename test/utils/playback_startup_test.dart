import 'dart:async';

import 'package:PiliPlus/utils/playback_startup.dart';
import 'package:flutter_test/flutter_test.dart';

class _Load {
  final video = StreamController<bool>.broadcast();
  final audio = StreamController<bool>.broadcast();
  final errors = StreamController<String>.broadcast();
  final command = Completer<void>();
  bool cancelled = false;

  Future<bool> start({
    bool needsVideo = true,
    bool needsAudio = true,
    Duration timeout = const Duration(seconds: 15),
  }) => PlaybackStartup.wait(
    open: () => command.future,
    videoReady: video.stream,
    audioReady: audio.stream,
    errors: errors.stream,
    needsVideo: needsVideo,
    needsAudio: needsAudio,
    isCancelled: () => cancelled,
    timeout: timeout,
  );

  void reset() {
    video.add(false);
    audio.add(false);
  }

  Future<void> close() async {
    await video.close();
    await audio.close();
    await errors.close();
  }
}

void main() {
  test('open completion alone does not confirm playback', () async {
    final load = _Load();
    addTearDown(load.close);
    bool? result;
    final pending = load.start().then((value) => result = value);
    load.reset();
    load.command.complete();
    await Future<void>.delayed(Duration.zero);
    expect(result, isNull);
    load.video.add(true);
    await Future<void>.delayed(Duration.zero);
    expect(result, isNull, reason: 'external audio must also be ready');
    load.audio.add(true);
    await Future<void>.delayed(Duration.zero);
    await pending;
    expect(result, isTrue);
    expect(load.video.hasListener, isFalse);
    expect(load.audio.hasListener, isFalse);
    expect(load.errors.hasListener, isFalse);
  });

  test('paused media can become ready without playing events', () async {
    final load = _Load();
    addTearDown(load.close);
    final pending = load.start();
    load.reset();
    load.video.add(true);
    load.audio.add(true);
    load.command.complete();
    await Future<void>.delayed(Duration.zero);
    expect(await pending, isTrue);
  });

  test('queued old decoder parameters do not confirm the new load', () async {
    final load = _Load();
    addTearDown(load.close);
    bool? result;
    final pending = load.start().then((value) => result = value);
    load.video.add(true);
    load.audio.add(true);
    load.command.complete();
    await Future<void>.delayed(Duration.zero);
    expect(result, isNull);
    load.reset();
    load.video.add(true);
    load.audio.add(true);
    await Future<void>.delayed(Duration.zero);
    await pending;
    expect(result, isTrue);
  });

  test('HTTP media failure is immediate and contains no signed URL', () async {
    final load = _Load();
    addTearDown(load.close);
    final pending = expectLater(
      load.start(),
      throwsA(
        isA<PlaybackStartupException>().having(
          (error) => error.message,
          'message',
          '媒体地址加载失败',
        ),
      ),
    );
    load.command.complete();
    load.errors.add('Failed to open http://media.invalid/video?sign=secret');
    await Future<void>.delayed(Duration.zero);
    await pending;
    expect(load.errors.hasListener, isFalse);
  });

  test('unready media times out even if open command is pending', () async {
    final load = _Load();
    addTearDown(load.close);
    final pending = expectLater(
      load.start(timeout: const Duration(milliseconds: 25)),
      throwsA(
        isA<PlaybackStartupException>().having(
          (error) => error.message,
          'message',
          '媒体加载超时',
        ),
      ),
    );

    await pending;
    expect(load.video.hasListener, isFalse);
    load.command.complete();
    await Future<void>.delayed(Duration.zero);
  });

  test('cancellation releases listeners and ignores late completion', () async {
    final load = _Load();
    addTearDown(load.close);
    final pending = load.start();
    load.cancelled = true;

    expect(await pending, isFalse);
    expect(load.errors.hasListener, isFalse);
    load.command.completeError(StateError('late command failure'));
    await Future<void>.delayed(Duration.zero);
  });

  test('audio mode does not wait for a video decoder', () async {
    final load = _Load();
    addTearDown(load.close);
    final pending = load.start(needsVideo: false);
    load.reset();
    load.audio.add(true);
    load.command.complete();
    await Future<void>.delayed(Duration.zero);
    expect(await pending, isTrue);
  });

  test('decoder fallback diagnostics do not abort a playable source', () async {
    final load = _Load();
    addTearDown(load.close);
    final pending = load.start(needsAudio: false);
    load.errors.add('Could not open codec with hardware decoder');
    load.reset();
    load.video.add(true);
    load.command.complete();
    await Future<void>.delayed(Duration.zero);
    expect(await pending, isTrue);
  });

  test('source errors include both HTTP schemes and FFmpeg responses', () {
    for (final error in [
      'Failed to open http://media.invalid/video',
      'Failed to open https://media.invalid/video',
      'Can not open external file http://media.invalid/audio',
      'HTTP error 403 Forbidden',
      'Server returned 403 Forbidden (access denied)',
    ]) {
      expect(PlaybackStartup.isSourceError(error), isTrue);
    }
  });
}
