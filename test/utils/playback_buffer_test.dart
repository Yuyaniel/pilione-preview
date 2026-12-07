import 'package:PiliPlus/utils/playback_buffer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('buffer endpoint is converted to remaining playback time', () {
    expect(
      PlaybackBuffer.playableDuration(
        bufferedUntil: const Duration(seconds: 101),
        position: const Duration(seconds: 100),
        speed: 1,
      ),
      const Duration(seconds: 1),
    );
    expect(
      PlaybackBuffer.playableDuration(
        bufferedUntil: const Duration(milliseconds: 106500),
        position: const Duration(milliseconds: 100500),
        speed: 2,
      ),
      const Duration(seconds: 3),
    );
    expect(
      PlaybackBuffer.playableDuration(
        bufferedUntil: const Duration(milliseconds: 100750),
        position: const Duration(milliseconds: 100500),
        speed: 0.5,
      ),
      const Duration(milliseconds: 500),
    );
  });

  test('stale cache positions and invalid rates cannot enable a swap', () {
    for (final rate in [1.0, 0.0, -1.0, double.nan, double.infinity]) {
      expect(
        PlaybackBuffer.playableDuration(
          bufferedUntil: const Duration(seconds: 99),
          position: const Duration(seconds: 100),
          speed: rate,
        ),
        Duration.zero,
      );
    }
  });

  test(
    'high bitrate and playback speed increase only the forward capacity',
    () {
      final normal = PlaybackBuffer.options(
        seconds: 16,
        sizeMiB: 4,
        bitrate: 8000000,
      );
      final doubleSpeed = PlaybackBuffer.options(
        seconds: 16,
        sizeMiB: 4,
        bitrate: 8000000,
        speed: 2,
      );
      expect(normal['demuxer-max-bytes'], '20000000');
      expect(doubleSpeed['demuxer-max-bytes'], '40000000');
      expect(doubleSpeed['cache-secs'], '32.000');
      expect(doubleSpeed['demuxer-max-back-bytes'], (4 * 0x100000).toString());
    },
  );

  test('automatic growth is capped but larger manual settings survive', () {
    final capped = PlaybackBuffer.options(
      seconds: 60,
      sizeMiB: 4,
      bitrate: 50000000,
      speed: 3,
    );
    expect(capped['demuxer-max-bytes'], (64 * 0x100000).toString());
    final manual = PlaybackBuffer.options(
      seconds: 60,
      sizeMiB: 128,
      bitrate: 50000000,
    );
    expect(manual['demuxer-max-bytes'], (128 * 0x100000).toString());
  });

  test('unknown or low bitrate retains the configured capacity', () {
    for (final bitrate in [null, 0, -1, 128000]) {
      final options = PlaybackBuffer.options(
        seconds: 16,
        sizeMiB: 4,
        bitrate: bitrate,
      );
      expect(options['demuxer-max-bytes'], (4 * 0x100000).toString());
    }
  });
}
