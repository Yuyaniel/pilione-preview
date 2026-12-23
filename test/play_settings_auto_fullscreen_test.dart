import 'dart:io';

import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/models/play_settings.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    directory = await Directory('.dart_tool').createTemp('auto-fs-setting-');
    Hive.init(directory.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.video = await Hive.openBox('video');
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  tearDown(() async {
    await GStorage.setting.clear();
  });

  test(
    'delay seconds default to 0 and persist custom integer seconds',
    () async {
      expect(Pref.autoEnterFullScreenDelaySeconds, 0);
      await GStorage.setting.put(
        SettingBoxKey.autoEnterFullScreenDelaySeconds,
        8,
      );
      expect(Pref.autoEnterFullScreenDelaySeconds, 8);
    },
  );

  test(
    'delay item sits right after auto fullscreen switch and reflects value',
    () {
      final settings = playSettings;
      final autoFsIndex = settings.indexWhere(
        (e) => e is SwitchModel && e.setKey == SettingBoxKey.enableAutoEnter,
      );
      expect(autoFsIndex, greaterThanOrEqualTo(0));

      final delayModel = settings[autoFsIndex + 1];
      expect(delayModel, isA<NormalModel>());
      expect(delayModel.title, '自动全屏延迟');
      expect(delayModel.effectiveSubtitle, contains('当前 立即'));
      expect(delayModel.effectiveSubtitle, contains('0 = 立即'));
      expect(delayModel.effectiveSubtitle, contains('视频加载完成后开始计时'));

      GStorage.setting.put(SettingBoxKey.autoEnterFullScreenDelaySeconds, 6);
      final updated = playSettings;
      expect(updated[autoFsIndex + 1].effectiveSubtitle, contains('当前 6 秒'));
    },
  );
}
