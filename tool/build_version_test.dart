import 'dart:convert';
import 'dart:io';

import 'build_version.dart';

void expect(Object? actual, Object? expected, String reason) {
  if (actual != expected) throw StateError('$reason: $actual != $expected');
}

void main() {
  final project = Directory.systemTemp.createTempSync('pilione-version-test-');
  try {
    File('${project.path}/CHANGELOG.md').writeAsStringSync(
      '# Changelog\n## [Unreleased]\n## 2.6.2 - Aha\n## 2.1.6 - Arcane\n',
    );
    final pubspec = File('${project.path}/pubspec.yaml');
    const original = 'version: 2.2.0+1\n';
    pubspec.writeAsStringSync(original);
    final now = DateTime.utc(2026, 12, 7, 6);
    final first = reserveBuildVersion(project, now: now);
    final code = first['pili.code'] as int;
    expect(first['pili.name'], '2.6.2', 'Latest formal release is selected');
    expect(first['pili.hash'], 'N/A', 'Source archive builds without git');
    expect(code, now.millisecondsSinceEpoch ~/ 60000, 'Minute timestamp');
    final second = reserveBuildVersion(project, now: now);
    expect(second['pili.code'], code + 1, 'Same-minute builds must differ');

    // Simulate clean: only the root counter survives removal of generated output.
    File('${project.path}/pili_release.json').deleteSync();
    final third = reserveBuildVersion(
      project,
      now: now.subtract(const Duration(days: 1)),
    );
    expect(
      third['pili.code'],
      code + 2,
      'Clean and clock rollback cannot reuse',
    );
    expect(
      pubspec.readAsStringSync(),
      original,
      'Local build preserves pubspec',
    );
    expect(
      jsonDecode(
        File('${project.path}/pili_release.json').readAsStringSync(),
      )['pili.code'],
      third['pili.code'],
      'About page defines use the reserved native number',
    );

    final android = Directory('${project.path}/android')..createSync();
    File('${android.path}/local.properties').writeAsStringSync(
      'flutter.versionCode=${code + 10}\n',
    );
    expect(
      reserveBuildVersion(project, now: now)['pili.code'],
      code + 11,
      'Existing native build number establishes a higher floor',
    );
    final saved = File('${project.path}/.pilione-build-number')
      ..writeAsStringSync('broken');
    var rejected = false;
    try {
      reserveBuildVersion(project, now: now);
    } on FormatException {
      rejected = true;
    }
    expect(
      rejected,
      true,
      'Corrupt counter must fail instead of reusing a number',
    );
    expect(
      saved.readAsStringSync(),
      'broken',
      'Failed reservation preserves state',
    );
    stdout.writeln('Build version regression checks passed (10 checks).');
  } finally {
    project.deleteSync(recursive: true);
  }
}
