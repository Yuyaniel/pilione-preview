import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('backup URLs retain signatures, remove duplicates and do not cycle', () {
    final source = NetworkSource(
      videoSource: 'https://custom/video',
      audioSource: 'https://custom/audio',
      videoBitrate: 8000000,
      audioBitrate: 192000,
      mediaOptions: const {'user-agent': 'trial-player', 'referrer': ''},
      refreshTimeout: const Duration(seconds: 30),
      videoBackups: const [
        'https://custom/video',
        '',
        'https://cdn/video?token=a%2Fb',
        'https://cdn/video?token=a%2Fb',
        'https://backup/video',
      ],
      audioBackups: const [
        'https://custom/audio',
        'https://cdn/audio?token=x%2By',
      ],
    );
    final backup = source.nextBackup!;
    expect(backup.videoSource, 'https://cdn/video?token=a%2Fb');
    expect(backup.audioSource, 'https://cdn/audio?token=x%2By');
    expect(backup.videoBitrate, 8000000);
    expect(backup.audioBitrate, 192000);
    expect(backup.mediaOptions, source.mediaOptions);
    expect(backup.refreshTimeout, const Duration(seconds: 30));
    expect(backup.nextBackup!.videoSource, 'https://backup/video');
    expect(backup.nextBackup!.nextBackup, isNull);
    expect(backup.nextBackup!.mediaOptions, source.mediaOptions);
  });

  test('audio backup can change independently of video', () {
    final source = NetworkSource(
      videoSource: 'video',
      audioSource: 'audio',
      audioBackups: const ['backup-audio'],
    );
    expect(source.nextBackup!.videoSource, 'video');
    expect(source.nextBackup!.audioSource, 'backup-audio');
    expect(source.nextBackup!.nextBackup, isNull);
    expect(source.mediaOptions, isEmpty);
  });
}
