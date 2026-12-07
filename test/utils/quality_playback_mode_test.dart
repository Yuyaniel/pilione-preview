import 'package:PiliPlus/models/common/video/quality_playback_mode.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('both switches off use official playback', () {
    expect(
      QualityPlaybackMode.fromFlags(officialTrial: false, thirdParty: false),
      QualityPlaybackMode.official,
    );
  });

  test('trial and third party switches select separate playback modes', () {
    expect(
      QualityPlaybackMode.fromFlags(officialTrial: true, thirdParty: false),
      QualityPlaybackMode.officialTrial,
    );
    expect(
      QualityPlaybackMode.fromFlags(officialTrial: false, thirdParty: true),
      QualityPlaybackMode.thirdParty,
    );
  });

  test('a conflicting imported configuration uses official trial only', () {
    expect(
      QualityPlaybackMode.fromFlags(officialTrial: true, thirdParty: true),
      QualityPlaybackMode.officialTrial,
    );
  });
}
