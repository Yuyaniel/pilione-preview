import 'package:PiliPlus/utils/official_trial_quality.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('trial uses highest returned premium tier within the requested cap', () {
    expect(
      OfficialTrialQuality.trialTarget(
        requested: 120,
        available: [80, 125, 112, 120, 116, 120],
      ),
      120,
    );
    expect(
      OfficialTrialQuality.trialTarget(
        requested: 120,
        available: [80, 112, 116],
      ),
      116,
    );
  });

  test('ordinary-only trial reply cannot replace the initial source', () {
    expect(
      OfficialTrialQuality.trialTarget(
        requested: 120,
        available: [80, 64, 32],
      ),
      isNull,
    );
  });

  test('empty or above-cap trial replies have no usable startup source', () {
    expect(
      OfficialTrialQuality.trialTarget(
        requested: 112,
        available: [120, 125],
      ),
      isNull,
    );
    expect(
      OfficialTrialQuality.trialTarget(
        requested: 120,
        available: [],
      ),
      isNull,
    );
  });
}
