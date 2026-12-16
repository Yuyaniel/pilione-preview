import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/utils/playback_startup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  NetworkSource source() => NetworkSource(
    videoSource: 'https://v.invalid/primary?sign=original',
    audioSource: 'https://a.invalid/primary?sign=original',
    videoBackups: ['https://v.invalid/backup?sign=original'],
    audioBackups: ['https://a.invalid/backup?sign=original'],
    mediaOptions: const {'user-agent': 'trial-agent', 'referrer': ''},
  );

  test('ready initial source is opened exactly once', () async {
    final initial = source();
    final opened = <NetworkSource>[];
    final result = await PlaybackStartup.openWithBackups(
      initial: initial,
      open: (source, _) async => opened.add(source),
      nextBackup: (source) => source.nextBackup,
      isCancelled: () => false,
    );
    expect(result, same(initial));
    expect(opened, [initial]);
  });

  test(
    'media failure retries original backups and retains resume and pause',
    () async {
      final opened = <NetworkSource>[];
      final positions = <Duration>[];
      final playback = <bool>[];
      var wantsPlayback = true;
      const seek = Duration(seconds: 26);
      final result = await PlaybackStartup.openWithBackups(
        initial: source(),
        open: (source, _) async {
          opened.add(source);
          positions.add(seek);
          playback.add(wantsPlayback);
          if (opened.length == 1) {
            wantsPlayback = false;
            throw const PlaybackStartupException('media failed');
          }
        },
        nextBackup: (source) => source.nextBackup,
        isCancelled: () => false,
      );
      expect(result, same(opened.last));
      expect(opened.map((s) => s.videoSource), [
        'https://v.invalid/primary?sign=original',
        'https://v.invalid/backup?sign=original',
      ]);
      expect(result!.audioSource, 'https://a.invalid/backup?sign=original');
      expect(result.mediaOptions, {
        'user-agent': 'trial-agent',
        'referrer': '',
      });
      expect(positions, [seek, seek]);
      expect(playback, [true, false]);
    },
  );

  test('cancellation before open does not touch any source', () async {
    final opened = <NetworkSource>[];
    final result = await PlaybackStartup.openWithBackups(
      initial: source(),
      open: (source, _) async => opened.add(source),
      nextBackup: (source) => source.nextBackup,
      isCancelled: () => true,
    );
    expect(result, isNull);
    expect(opened, isEmpty);
  });

  test('page change during failed open never starts a backup', () async {
    var cancelled = false;
    var calls = 0;
    final result = await PlaybackStartup.openWithBackups(
      initial: source(),
      open: (source, _) {
        calls++;
        cancelled = true;
        throw const PlaybackStartupException('late media failure');
      },
      nextBackup: (source) => source.nextBackup,
      isCancelled: () => cancelled,
    );
    expect(result, isNull);
    expect(calls, 1);
  });

  test(
    'cancellation during successful open does not report readiness',
    () async {
      final gate = Completer<void>();
      var cancelled = false;
      final pending = PlaybackStartup.openWithBackups(
        initial: source(),
        open: (source, _) => gate.future,
        nextBackup: (source) => source.nextBackup,
        isCancelled: () => cancelled,
      );
      cancelled = true;
      gate.complete();
      expect(await pending, isNull);
    },
  );

  test(
    'exhausted trial sources surface an error for ordinary fallback',
    () async {
      var calls = 0;
      const error = PlaybackStartupException('media failed');
      await expectLater(
        PlaybackStartup.openWithBackups(
          initial: source(),
          open: (source, _) {
            calls++;
            throw error;
          },
          nextBackup: (source) => source.nextBackup,
          isCancelled: () => false,
        ),
        throwsA(same(error)),
      );
      expect(calls, 2);
    },
  );

  test('non-media errors do not consume backup addresses', () async {
    var calls = 0;
    final error = StateError('unrelated initialization failure');
    await expectLater(
      PlaybackStartup.openWithBackups(
        initial: source(),
        open: (source, _) {
          calls++;
          throw error;
        },
        nextBackup: (source) => source.nextBackup,
        isCancelled: () => false,
      ),
      throwsA(same(error)),
    );
    expect(calls, 1);
  });

  test('attempt timeout is capped by the remaining total budget', () async {
    final timeouts = <Duration>[];
    await expectLater(
      PlaybackStartup.openWithBackups(
        initial: source(),
        open: (source, timeout) {
          timeouts.add(timeout);
          throw const PlaybackStartupException('media failed');
        },
        nextBackup: (source) => source.nextBackup,
        isCancelled: () => false,
        attemptTimeout: const Duration(seconds: 4),
        totalTimeout: const Duration(seconds: 6),
      ),
      throwsA(isA<PlaybackStartupException>()),
    );
    expect(timeouts.length, 2);
    expect(timeouts.first, const Duration(seconds: 4));
    expect(timeouts.last, lessThanOrEqualTo(const Duration(seconds: 2)));
  });

  test('exhausted total budget stops opening further backups', () async {
    final opened = <NetworkSource>[];
    await expectLater(
      PlaybackStartup.openWithBackups(
        initial: source(),
        open: (source, timeout) async {
          opened.add(source);
          await Future<void>.delayed(const Duration(milliseconds: 35));
          throw const PlaybackStartupException('media failed');
        },
        nextBackup: (source) => source.nextBackup,
        isCancelled: () => false,
        attemptTimeout: const Duration(seconds: 1),
        totalTimeout: const Duration(milliseconds: 20),
      ),
      throwsA(isA<PlaybackStartupException>()),
    );
    expect(opened.length, 1);
  });
}
