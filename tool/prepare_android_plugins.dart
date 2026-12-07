// Run with the Flutter SDK's package configuration, not this app's:
// dart --packages=<flutter>/packages/flutter_tools/.dart_tool/package_config.json
//   tool/prepare_android_plugins.dart <flutter> <project>
// Uses the installed Flutter tool to generate Android registration without
// requesting desktop symlinks or changing machine-wide Flutter settings.
// ignore_for_file: implementation_imports

import 'dart:io';

import 'package:flutter_tools/src/base/template.dart';
import 'package:flutter_tools/src/cache.dart';
import 'package:flutter_tools/src/context_runner.dart';
import 'package:flutter_tools/src/flutter_plugins.dart';
import 'package:flutter_tools/src/globals.dart' as globals;
import 'package:flutter_tools/src/isolated/mustache_template.dart';
import 'package:flutter_tools/src/project.dart';

Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln('Usage: prepare_android_plugins.dart <flutter> <project>');
    exitCode = 64;
    return;
  }
  Cache.flutterRoot = args[0];
  await runInContext<void>(() async {
    final project = FlutterProject.fromDirectory(globals.fs.directory(args[1]));
    await injectPlugins(project, releaseMode: true, androidPlatform: true);
    final registrant = File(
      '${project.android.pluginRegistrantHost.path}/src/main/java/'
      'io/flutter/plugins/GeneratedPluginRegistrant.java',
    );
    final contents = await registrant.readAsString();
    final count = RegExp(r'flutterEngine\.getPlugins\(\)\.add\(')
        .allMatches(contents)
        .length;
    if (count == 0) throw StateError('Android plugin registration is empty');
    stdout.writeln('Generated Android plugin registration: $count plugins');
  }, overrides: {TemplateRenderer: () => const MustacheTemplateRenderer()});
}
