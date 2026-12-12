import 'package:PiliPlus/utils/official_trial_quality.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const advertised = [125, 120, 116, 112, 80, 64, 32];
  const available = [80, 64, 32];

  test(
    'locked 4K is directly selectable as a trial before any trial request',
    () {
      expect(
        OfficialTrialQuality.isTrial(
          quality: 120,
          enabled: true,
          advertised: advertised,
          available: available,
        ),
        isTrue,
      );
      expect(
        OfficialTrialQuality.preferred(
          preference: 120,
          enabled: true,
          advertised: advertised,
          available: available,
        ),
        120,
      );
    },
  );

  test('all advertised locked premium tiers carry the trial label', () {
    for (final quality in [125, 120, 116, 112]) {
      expect(
        OfficialTrialQuality.isTrial(
          quality: quality,
          enabled: true,
          advertised: advertised,
          available: available,
        ),
        isTrue,
      );
    }
    for (final quality in available) {
      expect(
        OfficialTrialQuality.isTrial(
          quality: quality,
          enabled: true,
          advertised: advertised,
          available: available,
        ),
        isFalse,
      );
    }
  });

  test('available member tiers do not carry a trial label', () {
    expect(
      OfficialTrialQuality.isTrial(
        quality: 120,
        enabled: true,
        advertised: advertised,
        available: [120, ...available],
      ),
      isFalse,
    );
  });

  test(
    'disabled trials neither label nor automatically select locked tiers',
    () {
      expect(
        OfficialTrialQuality.isTrial(
          quality: 120,
          enabled: false,
          advertised: advertised,
          available: available,
        ),
        isFalse,
      );
      expect(
        OfficialTrialQuality.preferred(
          preference: 120,
          enabled: false,
          advertised: advertised,
          available: available,
        ),
        80,
      );
    },
  );

  test('a video without 4K selects its highest eligible tier within the preference', () {
    expect(
      OfficialTrialQuality.preferred(
        preference: 120,
        enabled: true,
        advertised: [116, 112, 80, 64],
        available: [80, 64],
      ),
      116,
    );
    expect(
      OfficialTrialQuality.isTrial(
        quality: 120,
        enabled: true,
        advertised: [116, 112, 80, 64],
        available: [80, 64],
      ),
      isFalse,
    );
  });

  test('a normal half screen preset does not consume a high quality trial', () {
    final preference = OfficialTrialQuality.screenPreference(
      fullScreen: false,
      fullScreenQuality: 120,
      halfScreenQuality: 64,
    );
    expect(preference, 64);
    expect(
      OfficialTrialQuality.preferred(
        preference: preference,
        enabled: true,
        advertised: advertised,
        available: available,
      ),
      64,
    );
  });

  test('entering fullscreen uses 4K rather than the half screen limit', () {
    final preference = OfficialTrialQuality.screenPreference(
      fullScreen: true,
      fullScreenQuality: 120,
      halfScreenQuality: 64,
    );
    expect(
      OfficialTrialQuality.preferred(
        preference: preference,
        enabled: true,
        advertised: advertised,
        available: available,
      ),
      120,
    );
  });

  test('half screen may itself default to a trial tier', () {
    final preference = OfficialTrialQuality.screenPreference(
      fullScreen: false,
      fullScreenQuality: 120,
      halfScreenQuality: 112,
    );
    expect(
      OfficialTrialQuality.preferred(
        preference: preference,
        enabled: true,
        advertised: advertised,
        available: available,
      ),
      112,
    );
  });

  test(
    'half screen follows fullscreen when unset and respects the network cap',
    () {
      expect(
        OfficialTrialQuality.screenPreference(
          fullScreen: false,
          fullScreenQuality: 120,
        ),
        120,
      );
      expect(
        OfficialTrialQuality.screenPreference(
          fullScreen: false,
          fullScreenQuality: 64,
          halfScreenQuality: 120,
        ),
        64,
      );
    },
  );

  test('tiers below 1080P are not sent to the premium trial service', () {
    expect(
      OfficialTrialQuality.isTrial(
        quality: 74,
        enabled: true,
        advertised: [80, 74, 64],
        available: [64],
      ),
      isFalse,
    );
    expect(
      OfficialTrialQuality.preferred(
        preference: 80,
        enabled: true,
        advertised: [80, 74, 64],
        available: [64],
      ),
      64,
    );
  });

  test('empty stream catalogues have no default candidate', () {
    expect(
      OfficialTrialQuality.preferred(
        preference: 120,
        enabled: true,
        advertised: [],
        available: [],
      ),
      isNull,
    );
  });

  test('early request only guesses premium presets', () {
    expect(
      OfficialTrialQuality.earlyRequest(enabled: true, preference: 120),
      120,
    );
    expect(
      OfficialTrialQuality.earlyRequest(enabled: true, preference: 116),
      116,
    );
    expect(
      OfficialTrialQuality.earlyRequest(enabled: true, preference: 80),
      isNull,
    );
    expect(
      OfficialTrialQuality.earlyRequest(enabled: false, preference: 120),
      isNull,
    );
    expect(
      OfficialTrialQuality.earlyRequest(enabled: true, preference: null),
      isNull,
    );
  });

  test('early reply may start playback only for the current preset', () {
    expect(
      OfficialTrialQuality.canStartWith(
        target: 116,
        preferred: 116,
        normalAvailable: [80, 64],
      ),
      isTrue,
    );
    expect(
      OfficialTrialQuality.canStartWith(
        target: 120,
        preferred: 116,
        normalAvailable: [80, 64],
      ),
      isFalse,
      reason: 'half screen must not jump to the full screen tier',
    );
    expect(
      OfficialTrialQuality.canStartWith(
        target: 116,
        preferred: 116,
        normalAvailable: [116, 80],
      ),
      isFalse,
      reason: 'an ordinary stream already provides the tier',
    );
    expect(
      OfficialTrialQuality.canStartWith(
        target: null,
        preferred: 116,
        normalAvailable: [80],
      ),
      isFalse,
    );
  });

  test('a higher trial prefetch may serve a lower target tier', () {
    expect(
      OfficialTrialQuality.canReusePrefetch(requested: 120, target: 116),
      isTrue,
    );
    expect(
      OfficialTrialQuality.canReusePrefetch(requested: 116, target: 116),
      isTrue,
    );
    expect(
      OfficialTrialQuality.canReusePrefetch(requested: 116, target: 120),
      isFalse,
    );
  });
}
