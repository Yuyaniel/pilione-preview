import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

const _maxAndroidVersionCode = 2100000000;

/// Reserves a number before building. Failed builds also consume their number.
Map<String, Object> reserveBuildVersion(Directory project, {DateTime? now}) {
  final file = File('${project.path}/.pilione-build-number');
  final lock = File('${file.path}.lock').openSync(mode: FileMode.append);
  try {
    lock.lockSync(FileLock.exclusive);
    final changelog = File('${project.path}/CHANGELOG.md').readAsStringSync();
    final name = RegExp(
      r'^## ([0-9]+\.[0-9]+\.[0-9]+)(?=\s|$)',
      multiLine: true,
    ).firstMatch(changelog)?.group(1);
    if (name == null) {
      throw const FormatException('No release version found in CHANGELOG.md');
    }

    var previous = 0;
    if (file.existsSync()) {
      previous = int.parse(file.readAsStringSync().trim());
      if (previous < 0 || previous >= _maxAndroidVersionCode) {
        throw const FormatException('Invalid saved Android build number');
      }
    }
    // Import the last native build number when adopting the new build scripts.
    for (final entry in {
      'pubspec.yaml': RegExp(r'^version:\s*[^+\r\n]+\+(\d+)', multiLine: true),
      'android/local.properties': RegExp(
        r'^flutter\.versionCode=(\d+)',
        multiLine: true,
      ),
    }.entries) {
      final source = File('${project.path}/${entry.key}');
      if (source.existsSync()) {
        final value = entry.value
            .firstMatch(source.readAsStringSync())
            ?.group(1);
        if (value != null) previous = math.max(previous, int.parse(value));
      }
    }
    final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
    final code = math.max(timestamp ~/ 60, previous + 1);
    if (code <= 0 || code > _maxAndroidVersionCode) {
      throw StateError('Android versionCode is outside the supported range');
    }

    var hash = 'N/A';
    if (FileSystemEntity.typeSync('${project.path}/.git') !=
        FileSystemEntityType.notFound) {
      final result = Process.runSync('git', [
        'rev-parse',
        '--short=9',
        'HEAD',
      ], workingDirectory: project.path);
      if (result.exitCode == 0) hash = (result.stdout as String).trim();
    }
    final version = <String, Object>{
      'pili.name': name,
      'pili.code': code,
      'pili.hash': hash,
      'pili.time': timestamp,
    };
    // Keep this outside build/ and .dart_tool/: flutter clean must not reset it.
    file.writeAsStringSync('$code\n', flush: true);
    File('${project.path}/pili_release.json').writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(version)}\n',
      flush: true,
    );
    return version;
  } finally {
    lock.closeSync();
  }
}

void main() {
  try {
    final project = Directory.fromUri(Platform.script.resolve('../'));
    stdout.writeln(jsonEncode(reserveBuildVersion(project)));
  } on Object catch (error) {
    stderr.writeln('Build version preparation failed: $error');
    exitCode = 1;
  }
}
