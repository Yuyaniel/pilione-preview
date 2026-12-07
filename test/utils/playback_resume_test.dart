import 'package:PiliPlus/utils/playback_resume.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Duration resolve({
    Duration? explicit,
    Duration? session,
    int? cloud = 26000,
    int? part = 1566429734,
    bool allowMissingCid = false,
  }) => PlaybackResume.resolve(
    explicitPosition: explicit,
    sessionPosition: session,
    cid: 1566429734,
    cloudTime: cloud,
    cloudCid: part,
    fallback: const Duration(seconds: 5),
    allowMissingCid: allowMissingCid,
  );

  test(
    'HAR: fresh 26 seconds replaces cached 5 seconds for the same account',
    () {
      expect(resolve(), const Duration(seconds: 26));
    },
  );

  test('cloud rewind replaces a later cached position', () {
    expect(resolve(cloud: 2000), const Duration(seconds: 2));
  });

  test('cloud zero and completed history do not revive cached progress', () {
    expect(resolve(cloud: 0), Duration.zero);
    expect(resolve(cloud: -1), Duration.zero);
  });

  test('another part does not restore this part from the stale cache', () {
    expect(resolve(part: 9), Duration.zero);
  });

  test('UGC needs a matching part while PGC may omit it', () {
    expect(resolve(part: null), Duration.zero);
    expect(
      resolve(part: null, allowMissingCid: true),
      const Duration(seconds: 26),
    );
  });

  test('failed or missing cloud history can use the playurl fallback', () {
    expect(resolve(cloud: null), const Duration(seconds: 5));
  });

  test('explicit zero and shared timestamps override cloud history', () {
    expect(resolve(explicit: Duration.zero), Duration.zero);
    expect(
      resolve(explicit: const Duration(seconds: 37)),
      const Duration(seconds: 37),
    );
  });

  test('quality changes and PiP keep the current session position', () {
    expect(
      resolve(session: const Duration(seconds: 42)),
      const Duration(seconds: 42),
    );
    expect(resolve(session: Duration.zero), Duration.zero);
  });

  test('automatic trial switch retains resume before native start is ready', () {
    final pending = PendingPlaybackPosition()..begin(resolve());
    pending
      ..observe(Duration.zero)
      ..observe(const Duration(milliseconds: 200));
    expect(pending.resolve(Duration.zero), const Duration(seconds: 26));
    // The trial media is opened with the same target while native state resets.
    pending.begin(pending.resolve(Duration.zero));
    pending.observe(Duration.zero);
    expect(pending.resolve(Duration.zero), const Duration(seconds: 26));
    pending.observe(const Duration(milliseconds: 26120));
    expect(
      pending.resolve(const Duration(seconds: 29)),
      const Duration(seconds: 29),
    );
  });

  test('manual restart at zero supersedes an unfinished resume', () {
    final pending = PendingPlaybackPosition()
      ..begin(resolve())
      ..begin(Duration.zero);
    expect(pending.resolve(const Duration(seconds: 26)), Duration.zero);
    pending.observe(const Duration(seconds: 26));
    expect(pending.resolve(const Duration(seconds: 26)), Duration.zero);
    pending.observe(Duration.zero);
    expect(
      pending.resolve(const Duration(seconds: 1)),
      const Duration(seconds: 1),
    );
  });

  test('opening a different video clears the previous pending target', () {
    final pending = PendingPlaybackPosition()
      ..begin(resolve())
      ..begin(null);
    expect(pending.resolve(Duration.zero), Duration.zero);
  });
}
