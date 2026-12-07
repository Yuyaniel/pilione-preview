import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/models/common/setting_type.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:material_ui/material_ui.dart';

class CommonSetting extends StatefulWidget {
  const CommonSetting({
    super.key,
    required this.settingType,
    this.showAppBar = true,
  });

  final bool showAppBar;
  final SettingType settingType;

  @override
  State<CommonSetting> createState() => _CommonSettingState();
}

class _CommonSettingState extends State<CommonSetting> {
  late EdgeInsets padding;
  late List<SettingsModel> settings;
  late final _qualityModeChanges = GStorage.setting.watch().where(
    (event) =>
        event.key == SettingBoxKey.highQualityPlayback ||
        event.key == SettingBoxKey.officialQualityTrial,
  );

  void _initSetting() {
    settings = widget.settingType.settings;
  }

  @override
  void initState() {
    super.initState();
    _initSetting();
  }

  @override
  void didUpdateWidget(CommonSetting oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.settingType != oldWidget.settingType) {
      _initSetting();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    padding = MediaQuery.viewPaddingOf(context);
  }

  @override
  Widget build(BuildContext context) {
    final showAppBar = widget.showAppBar;
    Widget buildList(List<SettingsModel> items) => ListView.builder(
      key: ValueKey(widget.settingType),
      padding: EdgeInsets.only(
        left: showAppBar ? padding.left : 0,
        right: showAppBar ? padding.right : 0,
        bottom: padding.bottom + 100,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) => items[index].widget,
    );
    return SimpleScaffold(
      appBar: showAppBar ? AppBar(title: Text(widget.settingType.title)) : null,
      body: widget.settingType == SettingType.labSetting
          ? StreamBuilder(
              stream: _qualityModeChanges,
              builder: (context, snapshot) =>
                  buildList(widget.settingType.settings),
            )
          : buildList(settings),
    );
  }
}
