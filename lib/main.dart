import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/common/widgets/back_detector.dart';
import 'package:PiliPlus/common/widgets/custom_toast.dart';
import 'package:PiliPlus/common/widgets/route_aware_mixin.dart';
import 'package:PiliPlus/common/widgets/scale_app.dart';
import 'package:PiliPlus/common/widgets/scroll_behavior.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/common/theme/theme_color_type.dart';
import 'package:PiliPlus/plugin/pl_player/utils/fullscreen.dart';
import 'package:PiliPlus/router/app_pages.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/services/download/download_folder_service.dart';
import 'package:PiliPlus/services/download/download_library_service.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/services/logger.dart';
import 'package:PiliPlus/services/mcp/mcp_server.dart';
import 'package:PiliPlus/services/route_stack_observer.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/utils/cache_manager.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/desktop/calc_window_position.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/extension/core_palettes_ext.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/font_utils.dart';
import 'package:PiliPlus/utils/high_quality_playback.dart';
import 'package:PiliPlus/utils/ios/pip_helper.dart';
import 'package:PiliPlus/utils/json_file_handler.dart';
import 'package:PiliPlus/utils/max_screen_size.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/request_utils.dart';
import 'package:PiliPlus/utils/sponsor_block_node_store.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:catcher_2/catcher_2.dart';
import 'package:collection/collection.dart';
import 'package:dynamic_color/dynamic_color.dart' show DynamicColorPlugin;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';
import 'package:window_manager/window_manager.dart';

WebViewEnvironment? webViewEnvironment;

EdgeInsets? tmpPadding;

Future<void> _initDownPath() async {
  if (PlatformUtils.isDesktop) {
    final customDownPath = Pref.downloadPath;
    if (customDownPath != null && customDownPath.isNotEmpty) {
      try {
        final dir = Directory(customDownPath);
        if (!dir.existsSync()) {
          await dir.create(recursive: true);
        }
        downloadPath = customDownPath;
      } catch (e) {
        downloadPath = defDownloadPath;
        await GStorage.setting.delete(SettingBoxKey.downloadPath);
        if (kDebugMode) {
          debugPrint('download path error: $e');
        }
      }
    } else {
      downloadPath = defDownloadPath;
    }
  } else if (Platform.isAndroid) {
    final externalStorageDirPath = (await getExternalStorageDirectory())?.path;
    downloadPath = externalStorageDirPath != null
        ? path.join(externalStorageDirPath, PathUtils.downloadDir)
        : defDownloadPath;
  } else {
    downloadPath = defDownloadPath;
  }
}

Future<void> _initTmpPath() async {
  tmpDirPath = (await getTemporaryDirectory()).path;
}

Future<void> _initAppPath() async {
  appSupportDirPath = (await getApplicationSupportDirectory()).path;
}

/// 全局错误兜底：不依赖 Catcher2 是否初始化，也不做任何网络上报
void _installErrorHandlers() {
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    logger.e(
      'FlutterError',
      error: details.exception,
      stackTrace: details.stack,
    );
  };
  PlatformDispatcher.instance.onError = (error, stackTrace) {
    logger.e('UncaughtException', error: error, stackTrace: stackTrace);
    return true;
  };
  if (kReleaseMode) {
    // release 下不要灰色错误块，给一个可识别的占位。
    // 必须自带 Directionality：根节点 build 失败时上层可能没有 MaterialApp。
    ErrorWidget.builder = (_) => const Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: Color(0xFF303030),
        child: Center(
          child: Icon(Icons.error_outline, color: Color(0xFFBDBDBD)),
        ),
      ),
    );
  }
}

/// 启动失败时的兜底页面：让用户知道发生了什么，而不是静默闪退
class _StartupFailureApp extends StatelessWidget {
  const _StartupFailureApp({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(
                  Icons.error_outline,
                  size: 48,
                  color: Color(0xFFC0392B),
                ),
                const SizedBox(height: 16),
                Text(
                  '数据文件损坏，应用无法启动',
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Text(
                  '本地数据文件读取失败，应用无法继续加载。'
                  '请记录下方错误信息，再按步骤处理。',
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: SingleChildScrollView(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text('$error', style: theme.textTheme.bodySmall),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text('处理步骤', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                const Text('1. 复制上面的错误信息，便于排查'),
                const Text('2. 在系统设置中清除本应用的数据（会退出登录）'),
                const Text('3. 重新启动应用并登录'),
                const Text('4. 若此前导出过配置，可在「导入/导出所有数据」中恢复'),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: () =>
                            Utils.copyText('$error', needToast: false),
                        child: const Text('复制错误信息'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: OutlinedButton(
                        onPressed: DeviceUtils.exitApp,
                        child: Text('退出'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void main() async {
  ScaledWidgetsFlutterBinding.ensureInitialized();
  try {
    MediaKit.ensureInitialized();
    await _initAppPath();
  } catch (e) {
    // 连应用支持目录都拿不到时日志也无处可写，只能直接给失败页
    if (kDebugMode) debugPrint('app path init error: $e');
    runApp(_StartupFailureApp(error: e));
    return;
  }
  try {
    await GStorage.init();
  } catch (e) {
    if (kDebugMode) debugPrint('GStorage init error: $e');
    // 数据损坏时让用户知道发生了什么，而不是静默闪退
    runApp(_StartupFailureApp(error: e));
    return;
  }
  // MCP：存储就绪后尽早点监听，请求会等待 Request 初始化完成再处理，避免启动竞态。
  unawaited(McpServer.instance.startIfEnabled());
  // 从这里到 runApp 之间的初始化任何一步抛错，runApp 都不会执行，
  // 表现就是「卡在第一屏进不去」且没有任何提示 —— 整段兜住，落到失败页。
  // 卡死也要有出路：启动期某个 await 永不返回时（网络请求没设超时、
  // 原生插件回调丢失等）try/catch 是抓不到的，表现同样是「卡在第一屏」。
  // 超过 60 秒直接落到失败页，至少让用户知道发生了什么。
  try {
    await _bootstrap().timeout(const Duration(seconds: 60));
  } catch (e, s) {
    logger.e('startup failed', error: e, stackTrace: s);
    runApp(_StartupFailureApp(error: e));
  }
}

/// 启动期主流程：存储就绪之后、runApp 之前的全部初始化。
///
/// 抽成独立函数只为让 [main] 能整段兜住异常，逻辑与原内联版本一致。
Future<void> _bootstrap() async {
  // 先挂错误兜底，后续每一步的异步异常都能落进日志，而不是只剩白屏
  _installErrorHandlers();
  // 进程启动时一次性回填最近一次请求/响应，避免设置页在 build 中读缓存
  HighQualityPlayback.restoreLastRecord();
  ScaledWidgetsFlutterBinding.instance.scaleFactor = Pref.uiScale;
  await Future.wait([
    _initDownPath(),
    _initTmpPath(),
    CacheManager.ensureInitialized(),
    FontUtils.init(),
  ]);
  Get
    ..lazyPut(AccountService.new)
    ..lazyPut(DownloadService.new)
    ..put(DownloadFolderService())
    ..put(DownloadLibraryService());
  HttpOverrides.global = _CustomHttpOverrides();

  if (PlatformUtils.isMobile) {
    if (Platform.isAndroid) MaxScreenSize.init();
    await Future.wait([
      if (Pref.horizontalScreen) ?fullMode() else ?portraitUpMode(),
      setupServiceLocator(),
      if (Platform.isIOS) IOSPipHelper.init(),
    ]);
  } else if (Platform.isWindows) {
    if (await WebViewEnvironment.getAvailableVersion() != null) {
      webViewEnvironment = await WebViewEnvironment.create(
        settings: WebViewEnvironmentSettings(
          userDataFolder: path.join(appSupportDirPath, 'flutter_inappwebview'),
        ),
      );
    }
    await setupServiceLocator();
  } else if (Platform.isMacOS || Platform.isLinux) {
    await setupServiceLocator();
  }

  Request();
  Request.setCookie();
  McpServer.instance.markRequestReady();
  RequestUtils.syncHistoryStatus();
  // 空降助手：开启自动选择时，启动后静默测速一次，不阻塞首屏
  unawaited(SponsorBlockNodeStore.autoSelectIfNeeded());
  // 预热 WBI key 与解析服务连接，把冷启动成本挪到用户还没进视频的时候
  HighQualityPlayback.warmUp();

  SmartDialog.config.toast = SmartConfigToast(displayType: .onlyRefresh);

  // ESC 全平台注册：平板/手机外接键盘也可用（PageRoute 默认不消费 escape）
  FocusManager.instance.addEarlyKeyEventHandler(onAppKeyEvent);

  if (PlatformUtils.isMobile) {
    SystemChrome.setEnabledSystemUIMode(.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        statusBarColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
      ),
    );
    if (Platform.isAndroid) {
      FlutterDisplayMode.supported.then((mode) {
        final String? storageDisplay = GStorage.setting.get(
          SettingBoxKey.displayMode,
        );
        DisplayMode? displayMode;
        if (storageDisplay != null) {
          displayMode = mode.firstWhereOrNull(
            (e) => e.toString() == storageDisplay,
          );
        }
        FlutterDisplayMode.setPreferredMode(displayMode ?? DisplayMode.auto);
      });
    } else {
      ScreenBrightnessPlatform.instance.setAutoReset(false);
    }
  }

  if (Pref.dynamicColor) {
    await MyApp.initPlatformState();
  }

  _installErrorHandlers();

  if (Pref.enableLog) {
    // 异常捕获 logo记录
    final customParameters = {
      'Build Time': DateFormatUtils.format(
        BuildConfig.buildTime,
        format: DateFormatUtils.longFormatDs,
      ),
      'Commit Hash': BuildConfig.commitHash,
      'MPV Api Version':
          '${NativePlayer.apiVersion >> 16}.${NativePlayer.apiVersion & 0xFFFF}',
    };
    final fileHandler = await JsonFileHandler.init();

    Catcher2(
      [?fileHandler, const ConsoleHandler()],
      const MyApp(),
      logger: logger,
      customParameters: customParameters,
    );
  } else {
    runApp(const MyApp());
  }

  if (PlatformUtils.isDesktop) {
    final window = WindowManager.instance.getCurrent();
    if (window != null) {
      final showTitleBar = Pref.showWindowTitleBar;
      // macOS 隐藏标题栏时改用 contentUnderTitleBar，保持窗口可拖动
      final useContentUnderTitleBar = Platform.isMacOS && !showTitleBar;
      final (:bounds, :shouldMaximize) = calcWindowBounds();
      window
        ..titleBarStyle = useContentUnderTitleBar || showTitleBar
            ? .normal
            : .hidden
        ..isWindowControlButtonsVisible = true
        ..bounds = bounds
        ..minimumSize = DeviceUtils.desktopMinSize
        ..isVisibleInTaskbar = true
        ..title = Constants.appName;
      if (useContentUnderTitleBar) window.setContentUnderTitleBar(true);
      // phosh 等 Wayland 手机/平板的面板是 layer-shell，窗口以全屏状态恢复时
      // 会压在状态栏下面（GDK 不感知 exclusive zone）。
      if (Platform.isLinux && window.isFullScreen) window.isFullScreen = false;
      // Windows / macOS 有正常的 workArea，且已有 WindowController 的源头
      // 守卫，这里只给 Linux 上的 phosh 兜底。
      if (Pref.isWindowMaximized || (Platform.isLinux && shouldMaximize)) {
        window.maximize();
      }
      void show([_]) => window
        ..focus()
        ..show();
      switch (WidgetsBinding.instance.schedulerPhase) {
        case .idle || .postFrameCallbacks:
          WidgetsBinding.instance.scheduleFrameCallback(show);
        case .transientCallbacks || .midFrameMicrotasks || .persistentCallbacks:
          WidgetsBinding.instance.addPostFrameCallback(show);
      }
    }
  }
}

KeyEventResult onAppKeyEvent(KeyEvent event) {
  if (event is KeyDownEvent && event.logicalKey == .escape) {
    onAppBack();
    return .handled;
  }
  return .ignored;
}

void onAppBack() {
  if (SmartDialog.checkExist()) {
    SmartDialog.dismiss();
    return;
  }

  Get.key.currentState?.maybePop();
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  static ColorScheme? _light, _dark;

  static (ThemeData, ThemeData) getAllTheme() {
    final dynamicColor = _light != null && _dark != null && Pref.dynamicColor;

    final ColorScheme lightScheme, darkScheme;
    if (dynamicColor) {
      lightScheme = _light!;
      darkScheme = _dark!;
    } else {
      final customColor = Pref.customColor;
      final brandColor =
          colorThemeTypes.elementAtOrNull(customColor)?.color ??
          Color(customColor);
      final variant = Pref.schemeVariant;

      lightScheme = brandColor.asColorSchemeSeed(variant, .light);
      darkScheme = brandColor.asColorSchemeSeed(variant, .dark);
    }

    return (
      ThemeUtils.lightTheme = ThemeUtils.getThemeData(
        colorScheme: lightScheme,
        isDynamic: dynamicColor,
      ),
      ThemeUtils.darkTheme = ThemeUtils.getThemeData(
        isDark: true,
        colorScheme: darkScheme,
        isDynamic: dynamicColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (light, dark) = getAllTheme();
    return GetMaterialApp(
      title: Constants.appName,
      theme: light,
      darkTheme: dark,
      themeMode: ThemeUtils.themeMode = Pref.themeMode,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      locale: const Locale("zh", "CN"),
      fallbackLocale: const Locale("zh", "CN"),
      supportedLocales: const [Locale("zh", "CN"), Locale("en", "US")],
      initialRoute: '/',
      getPages: Routes.getPages,
      defaultTransition: Pref.pageTransition,
      builder: FlutterSmartDialog.init(
        toastBuilder: CustomToast.new,
        loadingBuilder: LoadingWidget.new,
        notifyStyle: const FlutterSmartNotifyStyle(
          warningBuilder: NotifyWarning.new,
        ),
        builder: _builder,
      ),
      navigatorObservers: [
        routeObserver,
        routeStackObserver,
        FlutterSmartDialog.observer,
      ],
      scrollBehavior: PlatformUtils.isDesktop
          ? const CustomScrollBehavior()
          : null,
    );
  }

  // 修复后的 Builder 方法
  static Widget _builder(BuildContext context, Widget? child) {
    final uiScale = Pref.uiScale;
    var mediaQuery = MediaQuery.of(context);
    final textScaler = TextScaler.linear(Pref.defaultTextScale);

    // 修复 HyperOS 小窗/自由窗口模式下 MediaQuery 异常上报接近整个窗口
    // 高度的安全区 padding，导致内容被顶出屏幕只剩底栏的问题。
    // 参考: https://github.com/flutter/flutter/issues/161086
    if (Platform.isAndroid) {
      final sizeHeight = mediaQuery.size.height;
      final viewPadding = mediaQuery.viewPadding;
      final topAbnormal = viewPadding.top > sizeHeight * 0.4;
      final bottomAbnormal = viewPadding.bottom > sizeHeight * 0.4;
      if (topAbnormal || bottomAbnormal) {
        mediaQuery = mediaQuery.copyWith(
          padding: mediaQuery.padding.copyWith(
            top: topAbnormal ? 0 : mediaQuery.padding.top,
            bottom: bottomAbnormal ? 0 : mediaQuery.padding.bottom,
          ),
          viewPadding: viewPadding.copyWith(
            top: topAbnormal ? 0 : viewPadding.top,
            bottom: bottomAbnormal ? 0 : viewPadding.bottom,
          ),
        );
      }
    }
    // -----------------------------------------------------------------------

    if (uiScale != 1.0) {
      child = MediaQuery(
        data: mediaQuery.copyWith(
          textScaler: textScaler,
          size: mediaQuery.size / uiScale,
          padding: tmpPadding ?? mediaQuery.padding / uiScale,
          viewInsets: mediaQuery.viewInsets / uiScale,
          viewPadding: tmpPadding ?? mediaQuery.viewPadding / uiScale,
          devicePixelRatio: mediaQuery.devicePixelRatio * uiScale,
        ),
        child: child!,
      );
    } else {
      child = MediaQuery(
        data: mediaQuery.copyWith(
          textScaler: textScaler,
          padding: tmpPadding ?? mediaQuery.padding,
          viewPadding: tmpPadding ?? mediaQuery.viewPadding,
        ),
        child: child!,
      );
    }
    return BackDetector(
      onBack: onAppBack,
      child: child,
    );
  }

  /// from [DynamicColorBuilderState.initPlatformState]
  static Future<bool> initPlatformState() async {
    if (_light != null || _dark != null) return true;
    // Platform messages may fail, so we use a try/catch PlatformException.
    try {
      final colors = await DynamicColorPlugin.channel.invokeMethod(
        DynamicColorPlugin.methodName,
      );

      if (colors != null) {
        final corePalettes = CorePalettesExt.fromList(colors.toList());
        if (kDebugMode) {
          debugPrint('dynamic_color: Core palette detected.');
        }
        _light = corePalettes.toColorScheme();
        _dark = corePalettes.toColorScheme(brightness: Brightness.dark);
        return true;
      }
    } on PlatformException {
      if (kDebugMode) {
        debugPrint('dynamic_color: Failed to obtain core palette.');
      }
    }

    try {
      final Color? accentColor = await DynamicColorPlugin.getAccentColor();

      if (accentColor != null) {
        if (kDebugMode) {
          debugPrint('dynamic_color: Accent color detected.');
        }
        final variant = Pref.schemeVariant;
        _light = accentColor.asColorSchemeSeed(variant, .light);
        _dark = accentColor.asColorSchemeSeed(variant, .dark);
        return true;
      }
    } on PlatformException {
      if (kDebugMode) {
        debugPrint('dynamic_color: Failed to obtain accent color.');
      }
    }
    if (kDebugMode) {
      debugPrint('dynamic_color: Dynamic color not detected on this device.');
    }
    GStorage.setting.put(SettingBoxKey.dynamicColor, false);
    return false;
  }
}

class _CustomHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    // ..maxConnectionsPerHost = 32
    /// The default value is 15 seconds.
    //   ..idleTimeout = const Duration(seconds: 15);
    if (kDebugMode || Pref.badCertificateCallback) {
      client.badCertificateCallback = (cert, host, port) => true;
    }
    return client;
  }
}
