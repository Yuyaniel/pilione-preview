import 'dart:async' show Completer, StreamSubscription, Timer, unawaited;
import 'dart:convert' show ascii, utf8;
import 'dart:io' show Platform;
import 'dart:math' show max, min;
import 'dart:ui' as ui;

import 'package:PiliPlus/utils/playback_resume.dart';

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/audio_normalization.dart';
import 'package:PiliPlus/models/common/dm_chart_source.dart';
import 'package:PiliPlus/models/common/super_resolution_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/user/danmaku_rule.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/video/video_shot/data.dart';
import 'package:PiliPlus/pages/audio/controller.dart' show AudioController;
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/plugin/pl_player/models/auto_fullscreen_delay.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/double_tap_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/duration.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_mode.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_layout.dart';
import 'package:PiliPlus/plugin/pl_player/models/heart_beat_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/speed_lock_hint.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/plugin/pl_player/utils/danmaku_options.dart';
import 'package:PiliPlus/plugin/pl_player/utils/fullscreen.dart';
import 'package:PiliPlus/services/live_pip_overlay_service.dart';
import 'package:PiliPlus/services/logger.dart' show LoggerUtils;
import 'package:PiliPlus/services/pip_overlay_service.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/android/android_helper.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/asset_utils.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/box_ext.dart';
import 'package:PiliPlus/utils/extension/native_geometry_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/ios/pip_helper.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/playback_buffer.dart';
import 'package:PiliPlus/utils/playback_recovery.dart';
import 'package:PiliPlus/utils/playback_startup.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:archive/archive.dart' show getCrc32;
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/foundation.dart'
    show ValueNotifier, clampDouble, kDebugMode, visibleForTesting;
import 'package:flutter/services.dart'
    show
        DeviceOrientation,
        HapticFeedback,
        KeyDownEvent,
        MissingPluginException;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:native_device_orientation/native_device_orientation.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi show Size, Rectangle;
import 'package:path/path.dart' as path;
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:window_manager/window_manager.dart';
import 'package:PiliPlus/plugin/pl_player/models/auto_audio_only_state.dart';

typedef PlayCallback = Future<void>? Function();
typedef PlayerInitCallback = Future<void> Function();
typedef PlayOwner = ({String tag, Type? type});

class PlPlayerController with BlockConfigMixin, AudioNormalizationMixin {
  Player? _videoPlayerController;
  VideoController? _videoController;
  Future<Player?>? _playerInitFuture;
  Player? _disposedPlayer;

  static PlPlayerController? _instance;

  final Rx<PlayerStatus> _playerStatus = Rx(.paused);
  PlayerStatus get playerStatus => _playerStatus.value;
  set playerStatus(PlayerStatus value) => _playerStatus.value = value;

  final Rx<DataStatus> dataStatus = Rx(.none);

  Duration? seekToPos;
  bool hasToasted = false;
  final RxBool isSeeking = false.obs;

  final RxInt position = RxInt(0);
  final _pendingPosition = PendingPlaybackPosition();
  final RxInt seekPosition = RxInt(0);
  int get progress => isSeeking.value ? seekPosition.value : position.value;

  int get positionInMilliseconds => _pendingPosition
      .resolve(videoPlayerController?.state.position ?? Duration.zero)
      .inMilliseconds;

  final RxInt buffered = RxInt(0);

  bool _playbackRequested = false;
  bool get playbackRequested => _playbackRequested;
  int _sourceGeneration = 0;
  bool _videoFrameProbeUnsupported = false;
  late final _playbackRecovery = PlaybackRecovery(
    snapshot: () {
      final player = _videoPlayerController;
      return PlaybackRecoverySnapshot(
        position: player?.state.position ?? Duration.zero,
        eligible:
            player != null &&
            _playerCount > 0 &&
            !isLive &&
            dataSource is NetworkSource &&
            dataStatus.loaded &&
            !processing &&
            !isSeeking.value &&
            !suppressBufferingIndicator.value &&
            !_autoAudioRestoreInProgress,
        wantsPlayback: _playbackRequested && !(player?.state.completed ?? true),
        buffering: isBuffering.value,
        videoOutputExpected:
            player != null && _isVideoFrameCheckApplicable(player),
      );
    },
    sampleVideoFrame: _sampleVideoFrameTimestamp,
    recover: _recoverPlayback,
    onExhausted: () => SmartDialog.showToast('播放恢复失败，请检查网络后重试'),
  );

  /// 仅当画面确实应该持续出新帧时启用纹理时间戳检测：
  /// 排除纯音频/听视频、无视频轨、非 PiP 后台播放、非视频页遮挡等场景。
  bool _isVideoFrameCheckApplicable(Player player) {
    if (!Platform.isAndroid) return false;
    if (onlyPlayAudio.value ||
        _autoAudioState == AutoAudioOnlyState.manualAudioOnly ||
        _autoAudioState == AutoAudioOnlyState.autoAudioOnly) {
      return false;
    }
    if (player.state.track.video.id == 'no') return false;
    final lifecycle = _lastAppLifecycleState;
    final visibleLifecycle =
        lifecycle == null ||
        lifecycle == AppLifecycleState.resumed ||
        lifecycle == AppLifecycleState.inactive ||
        isPipMode;
    if (!visibleLifecycle) return false;
    // 视频页（含横屏全屏）、系统 PiP、应用内悬浮窗可见时检测；被其他页面盖住时不误判。
    return isPipMode || _isInInAppPip || _isCurrVideoPage;
  }

  Future<int?> _sampleVideoFrameTimestamp() async {
    if (!Platform.isAndroid || _videoFrameProbeUnsupported) return null;
    final textureId = _videoController?.id.value;
    if (textureId == null) return null;
    try {
      return await Utils.channel
          .invokeMethod<int>('videoFrameTimestamp', textureId)
          .timeout(
            const Duration(milliseconds: 800),
            onTimeout: () => null,
          );
    } on MissingPluginException {
      // 原生未实现（如热重载旧原生壳）时停止采样，回退到原有恢复逻辑。
      _videoFrameProbeUnsupported = true;
      return null;
    } catch (_) {
      return null;
    }
  }

  // ── 视频输出健康采样（诊断用）──────────────────────────────
  // 正常播放零日志写入：每秒只读内存状态，连续 3 秒异常才落一条，
  // 恢复再落一条；同一次异常不重复写，30 秒冷却，日志超过 1MB 停写。
  int _videoHealthSampleAtMs = 0;
  int _videoHealthStreak = 0;
  bool _videoHealthLogged = false;
  int _videoHealthLastLogAtMs = 0;

  static const int _videoHealthSampleIntervalMs = 1000;
  static const int _videoHealthStreakThreshold = 3;
  static const int _videoHealthLogCooldownMs = 30000;
  static const int _videoHealthLogFileLimitBytes = 1024 * 1024;

  void _resetVideoHealth() {
    _videoHealthStreak = 0;
    _videoHealthLogged = false;
  }

  void _sampleVideoHealth(Duration position) {
    if (!Pref.enableLog && !kDebugMode) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _videoHealthSampleAtMs < _videoHealthSampleIntervalMs) return;
    _videoHealthSampleAtMs = now;

    final player = _videoPlayerController;
    if (player == null || !_playbackRequested || !playerStatus.isPlaying) {
      _resetVideoHealth();
      return;
    }

    final state = player.state;
    final trackNo = state.track.video.id == 'no';
    final params = state.videoParams;
    final noParams = (params.dw ?? params.w ?? 0) <= 0 ||
        (params.dh ?? params.h ?? 0) <= 0;
    final rect = _videoController?.rect.value;
    final rectZero = rect == null || rect.width <= 1 || rect.height <= 1;

    if (!trackNo && !noParams && !rectZero) {
      if (_videoHealthLogged) {
        _writeVideoHealthLog('RECOVERED', position, false, false, false);
      }
      _resetVideoHealth();
      return;
    }

    _videoHealthStreak++;
    if (_videoHealthStreak < _videoHealthStreakThreshold ||
        _videoHealthLogged ||
        now - _videoHealthLastLogAtMs < _videoHealthLogCooldownMs) {
      return;
    }
    _videoHealthLogged = true;
    _videoHealthLastLogAtMs = now;
    _writeVideoHealthLog('STALLED', position, trackNo, noParams, rectZero);
  }

  Future<void> _writeVideoHealthLog(
    String event,
    Duration position,
    bool trackNo,
    bool noParams,
    bool rectZero,
  ) async {
    if (Pref.enableLog) {
      try {
        final file = await LoggerUtils.getLogsPath();
        if (file.lengthSync() >= _videoHealthLogFileLimitBytes) return;
      } catch (_) {
        return;
      }
    }
    final state = _videoPlayerController?.state;
    final msg = 'videoHealth $event bvid=${_bvid ?? '-'} cid=$cid '
        'pos=${position.inMilliseconds} hwdec=$hwdec '
        'trackNo=$trackNo noParams=$noParams rectZero=$rectZero '
        'onlyAudio=${onlyPlayAudio.value} status=${playerStatus.name} '
        'track=${state?.track.video.id} rect=${_videoController?.rect.value} '
        'dw=${state?.videoParams.dw} dh=${state?.videoParams.dh}';
    Utils.reportError(msg);
    if (kDebugMode) debugPrint(msg);
  }

  /// 按当前进度与倍速换算的可续播时间，保持毫秒精度。
  Duration get playableBuffer {
    final state = _videoPlayerController?.state;
    if (state == null) return Duration.zero;
    return PlaybackBuffer.playableDuration(
      bufferedUntil: state.buffer,
      position: state.position,
      speed: playbackSpeed,
    );
  }

  void cancelPlaybackRecovery() {
    _playbackRequested = false;
    _playbackRecovery.stop();
  }

  void _startPlaybackRecovery() {
    if (_playerCount > 0 &&
        _playbackRequested &&
        !isLive &&
        dataStatus.loaded &&
        dataSource is NetworkSource) {
      _playbackRecovery.start();
    }
  }

  Future<void> _recoverPlayback(
    int attempt,
    bool Function() isCancelled,
  ) async {
    final player = _videoPlayerController;
    final source = dataSource;
    final sourceGeneration = _sourceGeneration;
    if (player == null || source is! NetworkSource || isCancelled()) return;
    final reason = _playbackRecovery.lastTriggerReason;
    final initialFrameTs = _playbackRecovery.lastFrameTimestamp;
    void logRecovery(String stage, [Object? error]) {
      final cleanErr = error
          ?.toString()
          .replaceAll(RegExp(r'https?://[^\s,;]+'), '<url>')
          .split('\n')
          .first;
      final errText = cleanErr == null ? '' : ' err=$cleanErr';
      Utils.reportError(
        'playbackRecovery $stage reason=$reason attempt=$attempt '
        'posMs=${player.state.position.inMilliseconds} '
        'frameTs=${_playbackRecovery.lastFrameTimestamp ?? initialFrameTs} '
        'playableBufferMs=${playableBuffer.inMilliseconds}$errText',
      );
    }

    logRecovery('start');
    try {
      NetworkSource? next;
      if (attempt == 1) {
        next = source.nextBackup ?? source;
      } else if (attempt == 3 && source.nextBackup != null) {
        next = source.nextBackup;
      } else {
        // 刷新只获取地址，不在 Future 完成后直接操作播放器。
        next = await source.refresh?.call().timeout(source.refreshTimeout);
      }
      if (next == null ||
          isCancelled() ||
          !_playbackRequested ||
          !identical(player, _videoPlayerController)) {
        logRecovery('cancelled');
        return;
      }
      final resumeAt = player.state.position;
      final rotate = int.tryParse(player.getProperty('video-rotate'));
      _processing = true;
      try {
        dataSource = next;
        await _createVideoController(
          next,
          resumeAt,
          currentVolume.value,
          rotate,
          isCancelled: isCancelled,
        );
        if (isCancelled()) {
          logRecovery('cancelled');
          return;
        }
        await player.setRate(playbackSpeed);
        if (isCancelled() || !_playbackRequested) {
          logRecovery('cancelled');
          return;
        }
        await player.play();
      } finally {
        if (sourceGeneration == _sourceGeneration) {
          _processing = false;
        }
      }
      logRecovery('done');
    } catch (e) {
      logRecovery('error', e);
      rethrow;
    }
  }

  final RxInt duration = RxInt(0);

  int durationInMilliseconds = 0;

  void updateDuration(Duration value) {
    duration.value = value.inSeconds;
    durationInMilliseconds = value.inMilliseconds;
  }

  int _playerCount = 0;

  late double lastPlaybackSpeed = 1.0;
  final RxDouble _playbackSpeed = Pref.playSpeedDefault.obs;
  late final RxDouble _longPressSpeed = Pref.longPressSpeedDefault.obs;

  final RxDouble volume = RxDouble(
    PlatformUtils.isDesktop ? Pref.desktopVolume : 1.0,
  );
  final setSystemBrightness = Pref.setSystemBrightness;

  /// 系统音量（仅在应用内音量模式下用于追踪当前系统音量）
  final RxDouble systemVolume = RxDouble(1.0);

  /// duck 相关状态
  bool _isDucked = false;
  double _preDuckVolume = 1.0;
  final RxDouble brightness = (-1.0).obs;

  final RxBool showControls = false.obs;

  final RxBool showBrightnessStatus = false.obs;

  final RxBool longPressStatus = false.obs;

  /// 长按倍速锁定（仅当次播放生效，不持久化）
  bool speedLocked = false;

  /// 长按倍速锁定提示（六态，驱动播放器顶部 toast）
  final Rx<SpeedLockHint> speedLockHint = SpeedLockHint.none.obs;

  /// 长按中滑动越线后的预备态：松手才提交锁定/解锁
  bool _speedLockArmed = false;
  Timer? _speedLockHintTimer;

  final RxBool controlsLock = false.obs;

  final RxBool isFullScreen = false.obs;
  late final Rx<FullscreenLayout> fullscreenLayout = Pref.fullscreenLayout.obs;
  bool editingFullscreenLayout = false;

  bool get usesFullscreenLayout => isFullScreen.value && !isLive && !isPipMode;

  Future<void> saveFullscreenLayout(FullscreenLayout layout) async {
    await Pref.saveFullscreenLayout(layout);
    fullscreenLayout.value = layout;
  }

  void Function(bool isFullScreen)? onFullScreenChanged;
  // 系统原生 PiP 状态
  final RxBool isNativePip = false.obs;
  bool isLive = false;

  bool _isVertical = false;

  final Rx<VideoFitType> videoFit = Rx(.contain);

  late final RxBool continuePlayInBackground =
      Pref.continuePlayInBackground.obs;

  bool _autoPlay = false;

  // 记录历史记录
  int? _aid;
  String? _bvid;
  int? cid;
  int? roomId;
  int? _epid;
  int? _seasonId;
  int? _pgcType;
  VideoType _videoType = VideoType.ugc;
  int _heartDuration = 0;
  int? width;
  int? height;

  late final tryLook = !Accounts.get(AccountType.video).isLogin && Pref.p1080;

  late DataSource dataSource;

  Timer? _timer;

  Box setting = GStorage.setting;

  // final Durations durations;

  String get bvid => _bvid!;

  bool isCurrentVideoSource({required String bvid, required int cid}) =>
      dataStatus.value == DataStatus.loaded && _bvid == bvid && this.cid == cid;

  /// 视频播放速度
  double get playbackSpeed => _playbackSpeed.value;

  // 长按倍速
  double get longPressSpeed => _longPressSpeed.value;

  /// [videoPlayerController] instance of Player
  Player? get videoPlayerController => _videoPlayerController;

  /// [videoController] instance of Player
  VideoController? get videoController => _videoController;

  bool isMuted = false;

  /// 听视频
  late final RxBool onlyPlayAudio = false.obs;

  /// 后台自动只听音频状态机
  AutoAudioOnlyState _autoAudioState = AutoAudioOnlyState.idle;
  Timer? _autoAudioOnlyTimer;
  bool _audioReopened = false;
  AppLifecycleState? _lastAppLifecycleState;
  bool _autoAudioRestoreInProgress = false;
  int _autoAudioRestoreGeneration = 0;
  Timer? _autoAudioRestoreTimer;
  StreamSubscription? _autoAudioRestoreSubscription;
  Completer<bool>? _autoAudioRestoreCompleter;
  final RxBool suppressBufferingIndicator = false.obs;

  /// 自动恢复需要重初始化的回调（视频→playerInit，直播→queryLiveUrl）
  PlayerInitCallback? onNeedsPlayerInit;

  /// 镜像
  late final RxBool flipX = false.obs;

  late final RxBool flipY = false.obs;

  final RxBool isBuffering = true.obs;

  /// 全屏方向
  // ignore: unnecessary_getters_setters
  bool get isVertical => _isVertical;

  set isVertical(bool value) {
    _isVertical = value;
  }

  /// 弹幕开关
  late final RxBool enableShowDanmaku = Pref.enableShowDanmaku.obs;
  late final RxBool enableShowLiveDanmaku = Pref.enableShowLiveDanmaku.obs;
  RxBool get enableShowDanmakuAdaptive =>
      isLive ? enableShowLiveDanmaku : enableShowDanmaku;

  late final bool autoPiP = Pref.autoPiP;
  bool get isPipMode =>
      isNativePip.value ||
      (Platform.isAndroid && AndroidHelper.isPipMode) ||
      (PlatformUtils.isDesktop && isDesktopPip);
  late bool isDesktopPip = false;
  late nativeapi.Size _lastMinSize;
  late nativeapi.Rectangle _lastWindowBounds;
  static nativeapi.Rectangle? _lastPipBounds;

  nativeapi.Rectangle _adjustPipBounds(
    nativeapi.Rectangle lastRect,
    nativeapi.Size size,
    double aspectRatio,
  ) {
    final lastSize = lastRect.size;
    final lastOrientation = lastSize.orientation;
    final orientation = size.orientation;

    if (lastOrientation != orientation) {
      final double width, height;
      switch (orientation) {
        case .portrait:
          if (lastSize.width > size.height) {
            height = min(lastSize.width, _lastWindowBounds.size.height);
            width = height * aspectRatio;
          } else {
            height = size.height;
            width = size.width;
          }
        case .landscape:
          if (lastSize.height > size.width) {
            width = lastSize.height;
            height = width / aspectRatio;
          } else {
            height = size.height;
            width = size.width;
          }
      }

      return _lastPipBounds = nativeapi.Rectangle(
        x: lastRect.x,
        y: lastRect.y,
        width: width,
        height: height,
      );
    }
    return _lastPipBounds = nativeapi.Rectangle(
      x: lastRect.x,
      y: lastRect.y,
      width: lastSize.width,
      height: lastSize.width / aspectRatio,
    );
  }

  bool updatePipBounds(Window window) {
    if (isDesktopPip) {
      _lastPipBounds = window.bounds;
      return true;
    }
    return false;
  }

  late final showWindowTitleBar = Pref.showWindowTitleBar;
  late final RxBool isAlwaysOnTop = false.obs;
  void setAlwaysOnTop(bool value, {Window? window}) {
    window ??= WindowController.instance.window;
    if (window == null) return;

    isAlwaysOnTop.value = value;
    window.isAlwaysOnTop = value;
  }

  void exitDesktopPip() {
    final window = WindowController.instance.window;
    if (window == null) return;

    isDesktopPip = false;
    if (showWindowTitleBar) window.titleBarStyle = .normal;
    window
      ..minimumSize = _lastMinSize
      ..bounds = _lastWindowBounds
      ..aspectRatio = 0;
    setAlwaysOnTop(false, window: window);
  }

  void enterDesktopPip() {
    final window = WindowController.instance.window;
    if (window == null) return;

    if (isFullScreen.value) return;

    isDesktopPip = true;

    _lastMinSize = window.minimumSize;
    _lastWindowBounds = window.bounds;

    if (showWindowTitleBar) window.titleBarStyle = .hidden;

    const shortSide = 280.0;
    const minShortSide = 160.0;
    final nativeapi.Size size;
    final nativeapi.Size minimumSize;
    final state = videoPlayerController!.state;
    int width = state.width;
    int height = state.height;
    if (width == 0) width = this.width ?? 16;
    if (height == 0) height = this.height ?? 9;
    final aspectRatio = width / height;
    if (height > width) {
      size = nativeapi.Size(width: shortSide, height: shortSide / aspectRatio);
      minimumSize = nativeapi.Size(
        width: minShortSide,
        height: minShortSide / aspectRatio,
      );
    } else {
      size = nativeapi.Size(width: shortSide * aspectRatio, height: shortSide);
      minimumSize = nativeapi.Size(
        width: minShortSide * aspectRatio,
        height: minShortSide,
      );
    }

    window.minimumSize = minimumSize;
    setAlwaysOnTop(true, window: window);
    if (_lastPipBounds != null) {
      window.bounds = _adjustPipBounds(_lastPipBounds!, size, aspectRatio);
    } else {
      window.contentSize = size;
    }
    window.aspectRatio = aspectRatio;
  }

  void toggleDesktopPip() {
    if (isDesktopPip) {
      exitDesktopPip();
    } else {
      enterDesktopPip();
    }
  }

  late bool _isAutoEnterPip = false;
  bool get isAutoEnterPip => _isAutoEnterPip;

  static bool get _isCurrVideoPage {
    final routing = Get.routing;
    if (routing.route is! GetPageRoute) {
      return false;
    }
    return _isVideoPage(routing.current);
  }

  static bool _isVideoPage(String routeName) {
    return routeName == '/videoV' || routeName == '/liveRoom';
  }

  bool get _isInInAppPip {
    return PipOverlayService.isInPipMode || LivePipOverlayService.isInPipMode;
  }

  void enterPip({bool autoEnter = false}) {
    if (videoPlayerController case NativePlayer(:final state)) {
      if (Platform.isIOS) {
        if (videoController?.id.value case final textureId?) {
          IOSPipHelper.enter(
            textureId,
            width: state.width == 0 ? width : state.width,
            height: state.height == 0 ? height : state.height,
            autoEnter: autoEnter,
            state: _iosPipState(state),
          );
        }
        return;
      }
      PageUtils.enterPip(
        autoEnter: autoEnter,
        width: state.width == 0 ? width : state.width,
        height: state.height == 0 ? height : state.height,
        isLive: isLive,
        isPlaying: playerStatus.isPlaying,
      );
    }
  }

  // void _disableAutoEnterPipIfNeeded() {
  //   // 对齐上游逻辑，如果是从视频页返回到非视频页，则切断 Auto-Enter PiP
  //   if (!_isPreviousVideoPage) {
  //     _disableAutoEnterPip();
  //   }
  // }

  void disableAutoEnterPip() => _disableAutoEnterPip();

  void _disableAutoEnterPip() {
    if (_isAutoEnterPip) {
      if (Platform.isIOS) {
        IOSPipHelper.disableAutoEnter();
      } else {
        PiliAndroidHelper.disableAutoEnterPip();
      }
    }
  }

  Map<String, Object> _iosPipState(PlayerState state, [Duration? position]) {
    return {
      'isPlaying': playerStatus.isPlaying,
      'isBuffering': isBuffering.value,
      'isLive': isLive,
      'position': (position ?? state.position).inMilliseconds,
      'duration': durationInMilliseconds,
      'speed': state.rate,
    };
  }

  void _updateIOSPip([Duration? position]) {
    if (Platform.isIOS && IOSPipHelper.needsUpdate) {
      if (_videoPlayerController case final player?) {
        IOSPipHelper.update(_iosPipState(player.state, position));
      }
    }
  }

  // 弹幕相关配置
  late final enableTapDm = PlatformUtils.isMobile && Pref.enableTapDm;
  late RuleFilter filters = Pref.danmakuFilterRule;
  // 关联弹幕控制器
  DanmakuController<DanmakuExtra>? danmakuController;

  /// 弹幕遮挡区（弹幕层坐标系）。PLVideoPlayer 的几何驱动写入，PlDanmaku 消费；
  /// 两端都以此对象为交接点，画布重建（切 P）时 PlDanmaku 从这里补读。
  final ValueNotifier<Path?> danmakuMaskPath = ValueNotifier(null);
  bool showDanmaku = true;
  Set<int> dmState = <int>{};
  late final mergeDanmaku = Pref.mergeDanmaku;
  late final String midHash = getCrc32(
    ascii.encode(Accounts.main.mid.toString()),
    0,
  ).toRadixString(16);
  late final RxDouble danmakuOpacity = Pref.danmakuOpacity.obs;

  late List<double> speedList = Pref.speedList;
  late bool enableAutoLongPressSpeed = Pref.enableAutoLongPressSpeed;
  late final showControlDuration = Pref.enableLongShowControl
      ? const Duration(seconds: 30)
      : const Duration(seconds: 3);
  // 字幕
  late double subtitleFontScale = Pref.subtitleFontScale;
  late double subtitleFontScaleFS = Pref.subtitleFontScaleFS;
  late int subtitlePaddingH = Pref.subtitlePaddingH;
  int? tmpSubtitlePaddingB;
  late int subtitlePaddingB = Pref.subtitlePaddingB;
  late double subtitleBgOpacity = Pref.subtitleBgOpacity;
  final bool showVipDanmaku = Pref.showVipDanmaku; // loop unswitching
  late double subtitleStrokeWidth = Pref.subtitleStrokeWidth;
  late int subtitleFontWeight = Pref.subtitleFontWeight;
  // 副字幕(位置边距与主字幕共用)
  late double subtitleSecondaryFontScale = Pref.subtitleSecondaryFontScale;
  late double subtitleSecondaryFontScaleFS = Pref.subtitleSecondaryFontScaleFS;
  late double subtitleSecondaryBgOpacity = Pref.subtitleSecondaryBgOpacity;
  late double subtitleSecondaryStrokeWidth = Pref.subtitleSecondaryStrokeWidth;
  late int subtitleSecondaryFontWeight = Pref.subtitleSecondaryFontWeight;
  late double subtitleSecondarySpacing = Pref.subtitleSecondarySpacing;

  // settings
  late final showFSActionItem = Pref.showFSActionItem;
  late final enableShrinkVideoSize = Pref.enableShrinkVideoSize;
  late final enablePinchRotate = Pref.enablePinchRotate;
  late final darkVideoPage = Pref.darkVideoPage;
  late final enableSlideVolumeBrightness = Pref.enableSlideVolumeBrightness;
  late final enableSlideFS = Pref.enableSlideFS;
  late final enableScrollVolume = Pref.enableScrollVolume;
  late final enableDragSubtitle = Pref.enableDragSubtitle;
  late final fastForBackwardInSeconds = Pref.fastForBackwardDuration;
  late final fastForBackwardDuration = Duration(
    seconds: fastForBackwardInSeconds,
  );

  late final horizontalSeasonPanel = Pref.horizontalSeasonPanel;
  late final preInitPlayer = Pref.preInitPlayer;
  late final showRelatedVideo = Pref.showRelatedVideo;
  late final showVideoReply = Pref.showVideoReply;
  late final showBangumiReply = Pref.showBangumiReply;
  late final reverseFromFirst = Pref.reverseFromFirst;
  late final horizontalPreview = Pref.horizontalPreview;
  DmChartSource get dmChartSource => Pref.dmChartSource;
  bool get showDmChart => dmChartSource.isEnabled;
  late final showViewPoints = Pref.showViewPoints;
  late final showFsScreenshotBtn = Pref.showFsScreenshotBtn;
  late final showFsLockBtn = Pref.showFsLockBtn;
  late final showFsLockBtnRight = Pref.showFsLockBtnRight;
  late final keyboardControl = Pref.keyboardControl;
  late final uiScale = Pref.uiScale;

  late final bool autoEnterFullScreen = Pref.autoEnterFullScreen;
  AutoFullScreenDelay? _autoFullScreenDelay;
  bool _autoFullScreenSourceOpened = false;
  late final bool autoExitFullscreen = Pref.autoExitFullscreen;
  late final bool autoPlayEnable = Pref.autoPlayEnable;
  late final bool enableVerticalExpand = Pref.enableVerticalExpand;
  late final bool pipNoDanmaku = Pref.pipNoDanmaku;

  late final bool tempPlayerConf = Pref.tempPlayerConf;

  static const int videoPictureParameterMin = -100;
  static const int videoPictureParameterMax = 100;
  static const int audioDelayMin = -1000;
  static const int audioDelayMax = 1000;
  static const int audioDelayStep = 10;
  static const Duration _videoPictureSaveDelay = Duration(milliseconds: 300);

  late final RxInt videoBrightness =
      (tempPlayerConf ? 0 : Pref.videoBrightness).obs;
  late final RxInt videoContrast =
      (tempPlayerConf ? 0 : Pref.videoContrast).obs;
  late final RxInt videoSaturation =
      (tempPlayerConf ? 0 : Pref.videoSaturation).obs;
  late final RxInt videoGamma = (tempPlayerConf ? 0 : Pref.videoGamma).obs;
  late final RxInt videoHue = (tempPlayerConf ? 0 : Pref.videoHue).obs;
  late final RxInt audioDelayMs = (tempPlayerConf ? 0 : Pref.audioDelayMs).obs;
  Timer? _videoPictureSaveTimer;

  late int? cacheVideoQa = PlatformUtils.isMobile || Platform.isLinux
      ? null
      : Pref.defaultVideoQa;
  late int cacheAudioQa = Pref.defaultAudioQa;
  bool enableHeart = true;
  late final String? hwdec = Pref.enableHA ? Pref.hardwareDecoding : null;

  late final progressType = Pref.btmProgressBehavior;
  late final enableQuickDouble = Pref.enableQuickDouble;
  late final fullScreenGestureReverse = Pref.fullScreenGestureReverse;

  late final isRelative = Pref.useRelativeSlide;
  late final offset = isRelative
      ? Pref.sliderDuration / 100
      : Pref.sliderDuration * 1000;

  num get sliderScale => isRelative ? durationInMilliseconds * offset : offset;

  // 播放顺序相关
  late PlayRepeat playRepeat = Pref.playRepeat;

  TextStyle _buildSubtitleStyle({
    required double fontScale,
    required double fontScaleFS,
    required int fontWeight,
    required double bgOpacity,
  }) => TextStyle(
    height: 1.5,
    fontSize: 16 * (isFullScreen.value ? fontScaleFS : fontScale),
    letterSpacing: 0.1,
    wordSpacing: 0.1,
    color: Colors.white,
    fontWeight: FontWeight.values[fontWeight],
    backgroundColor: bgOpacity == 0
        ? null
        : Colors.black.withValues(alpha: bgOpacity),
  );

  TextStyle get subTitleStyle => _buildSubtitleStyle(
    fontScale: subtitleFontScale,
    fontScaleFS: subtitleFontScaleFS,
    fontWeight: subtitleFontWeight,
    bgOpacity: subtitleBgOpacity,
  );

  TextStyle get subTitleSecondaryStyle => _buildSubtitleStyle(
    fontScale: subtitleSecondaryFontScale,
    fontScaleFS: subtitleSecondaryFontScaleFS,
    fontWeight: subtitleSecondaryFontWeight,
    bgOpacity: subtitleSecondaryBgOpacity,
  );

  late final Rx<SubtitleViewConfiguration> subtitleConfig = getSubConfig.obs;
  String? _activeVideoContextKey;

  SubtitleViewConfiguration get getSubConfig {
    final subTitleStyle = this.subTitleStyle;
    final secondaryStyle = subTitleSecondaryStyle;

    // 无背景时用描边保证可读性,主副字幕各自独立
    TextStyle? strokeOf(TextStyle base, double bgOpacity, double strokeWidth) =>
        bgOpacity == 0
        ? base.copyWith(
            color: null,
            background: null,
            backgroundColor: null,
            foreground: Paint()
              ..color = Colors.black
              ..style = PaintingStyle.stroke
              ..strokeWidth = strokeWidth,
          )
        : null;

    return SubtitleViewConfiguration(
      style: subTitleStyle,
      strokeStyle: strokeOf(
        subTitleStyle,
        subtitleBgOpacity,
        subtitleStrokeWidth,
      ),
      secondaryStyle: secondaryStyle,
      secondaryStrokeStyle: strokeOf(
        secondaryStyle,
        subtitleSecondaryBgOpacity,
        subtitleSecondaryStrokeWidth,
      ),
      spacing: subtitleSecondarySpacing,
      padding: EdgeInsets.only(
        left: subtitlePaddingH.toDouble(),
        right: subtitlePaddingH.toDouble(),
        bottom: subtitlePaddingB.toDouble(),
      ),
      textScaleFactor: 1,
    );
  }

  void updateSubtitleStyle() {
    subtitleConfig.value = getSubConfig;
  }

  void onUpdatePadding(EdgeInsets padding) {
    tmpSubtitlePaddingB = null;
    subtitlePaddingB = padding.bottom.round().clamp(0, 200);
    updateSubtitleStyle();
    putSubtitleSettings();
  }

  static PlPlayerController? get instance => _instance;

  static bool instanceExists() {
    return _instance != null;
  }

  static void setPlayCallBack(
    PlayCallback? playCallBack, {
    PlayOwner? playOwner,
  }) {
    _playCallBack = playCallBack;
    _playOwner = playOwner;
  }

  static PlayOwner? _playOwner;
  static PlayOwner? get playOwner => _playOwner;
  static PlayCallback? _playCallBack;

  static Future<void>? playIfExists() {
    if (_instance != null && !(_instance!.playerStatus.isPlaying)) {
      return _instance!.play();
    }
    return _playCallBack?.call();
  }

  // try to get PlayerStatus
  static PlayerStatus? getPlayerStatusIfExists() {
    return _instance?.playerStatus;
  }

  static Future<void>? pauseIfExists({
    bool notify = true,
    bool isInterrupt = false,
  }) {
    if (_instance?.playerStatus.isPlaying ?? false) {
      return _instance?.pause(notify: notify, isInterrupt: isInterrupt);
    }
    return null;
  }

  static Future<void>? seekToIfExists(Duration position) {
    return _instance?.seekTo(position);
  }

  static double? getVolumeIfExists() {
    return _instance?.volume.value;
  }

  static Future<void>? setVolumeIfExists(
    double volumeNew, {
    bool showIndicator = true,
  }) {
    return _instance?.setVolume(volumeNew, showIndicator: showIndicator);
  }

  Box video = GStorage.video;

  bool visible = true;

  DeviceOrientation? _orientation;
  late final checkIsAutoRotate = Platform.isAndroid && mode != .gravity;
  StreamSubscription<OrientationParams>? _orientationListener;
  OrientationParams? _pendingLayoutOrientation;

  void finishFullscreenLayoutEditing({required bool applyOrientation}) {
    editingFullscreenLayout = false;
    final pending = _pendingLayoutOrientation;
    _pendingLayoutOrientation = null;
    if (applyOrientation && pending != null) {
      _onOrientationChanged(pending);
    }
  }

  /// 「全屏时禁止上下翻转」：全屏期间锁死当前方向，忽略所有传感器方向变化。
  ///
  /// 躺床上横屏看视频时手机接近水平，重力方向会在 landscapeLeft /
  /// landscapeRight（有时还有 portrait）之间跳动。旧实现只比较相邻两次方向，
  /// 中间夹一次竖屏就会把 _orientation 污染成竖屏，横屏翻转随即漏判，
  /// 画面照翻。这里改为开关开启且已进全屏时一律忽略，彻底避免乱翻。
  /// 进全屏之前的自动横屏、退出全屏的按钮/返回键都不走这里，不受影响。
  bool _shouldIgnoreUpsideDown() {
    if (!Pref.blockUpsideDownRotation) {
      return false;
    }
    return isFullScreen.value;
  }

  void _stopOrientationListener() {
    _orientationListener?.cancel();
    _orientationListener = null;
  }

  void _onOrientationChanged(OrientationParams param) {
    if (_shouldIgnoreUpsideDown()) {
      return;
    }
    _orientation = param.orientation;
    if (editingFullscreenLayout) {
      _pendingLayoutOrientation = param;
      return;
    }
    if (Platform.isIOS && !visible) return;
    if (controlsLock.value) return;
    final orientation = param.orientation;
    final isFullScreen = this.isFullScreen.value;
    // 系统“自动旋转”关闭时，传感器不再改变任何页面方向。
    // 旧条件只挡住非全屏和竖屏，全屏横屏仍会随左右翻转切换方向。
    if (checkIsAutoRotate && param.isAutoRotate != true) {
      return;
    }
    switch (orientation) {
      case .portraitUp:
        if (!horizontalScreen && !_isVertical && isFullScreen) {
          if (!isManualFS) {
            triggerFullScreen(status: false, orientation: orientation);
          }
        } else {
          portraitUpMode();
        }
      case .portraitDown:
        if (!horizontalScreen) return;
        portraitDownMode();
      case .landscapeLeft:
        if (!horizontalScreen && !isFullScreen) {
          triggerFullScreen(orientation: orientation, isManualFS: false);
        } else {
          landscapeLeftMode();
        }
      case .landscapeRight:
        if (!horizontalScreen && !isFullScreen) {
          triggerFullScreen(orientation: orientation, isManualFS: false);
        } else {
          landscapeRightMode();
        }
    }
  }

  // 测试用：注入 Player 并只启动监听，不触发单例初始化
  PlPlayerController.forTesting(Player player)
    : _videoPlayerController = player {
    _playerCount = 1;
    enableHeart = false;
    _startListeners(player);
  }

  // 添加一个私有构造函数
  PlPlayerController._() {
    if (PlatformUtils.isMobile && !DeviceUtils.isChromeOS) {
      _orientationListener = NativeDeviceOrientationPlatform.instance
          .onOrientationChanged(
            checkIsAutoRotate: checkIsAutoRotate,
            angleDegrees: Platform.isAndroid ? Pref.angleDegrees : null,
          )
          .listen(_onOrientationChanged);
    }

    if (!Accounts.heartbeat.isLogin || Pref.historyPause) {
      enableHeart = false;
    }

    if (Platform.isAndroid) {
      // onPipChanged 回调是本 fork 的系统 PiP 状态同步通道（上游没有），
      // 与下方的 autoPiP 注册共用同一个 MethodChannel handler
      Utils.channel.setMethodCallHandler((call) async {
        if (call.method == 'onPipChanged') {
          final bool isInPip = call.arguments as bool;
          isNativePip.value = isInPip;
          PipOverlayService.isNativePip = isInPip;
          LivePipOverlayService.isNativePip = isInPip;
          handleAutoAudioOnlyPipChanged(isInPip);
        }
      });

      if (autoPiP) {
        if (DeviceUtils.sdkInt < 31) {
          final func = Runnable.implement($Runnable(run: _onUserLeaveHint));
          AndroidHelper$ToDart.onUserLeaveHint = func;
          func.release();
        } else {
          _isAutoEnterPip = true;
        }
      }
    } else if (Platform.isIOS && autoPiP && IOSPipHelper.isAvailable) {
      _isAutoEnterPip = true;
    }
  }

  void _onUserLeaveHint() {
    if (_isInInAppPip) {
      enterPip();
      return;
    }
    if (playerStatus.isPlaying && _isCurrVideoPage) {
      enterPip();
    }
  }

  // 获取实例 传参
  static PlPlayerController getInstance({bool isLive = false}) {
    // 如果实例尚未创建，则创建一个新实例
    return (_instance ??= PlPlayerController._())
      ..isLive = isLive
      .._playerCount += 1;
  }

  static PlPlayerController ensureInstance({bool isLive = false}) {
    return (_instance ??= PlPlayerController._())..isLive = isLive;
  }

  static bool _isAnimPgcType(int? pgcType) => pgcType == 1 || pgcType == 4;

  void resetTempSettings({int? nextPgcType}) {
    if (!tempPlayerConf) {
      return;
    }

    if (kDebugMode) {
      debugPrint(
        '[PlPlayer] resetTempSettings (currentContext: $_activeVideoContextKey, nextPgcType: $nextPgcType)',
      );
    }

    enableShowDanmaku.value = Pref.enableShowDanmaku;
    enableShowLiveDanmaku.value = Pref.enableShowLiveDanmaku;
    videoPlayerServiceHandler?.enableBackgroundPlay = Pref.enableBackgroundPlay;
    continuePlayInBackground.value = Pref.continuePlayInBackground;
    playRepeat = Pref.playRepeat;
    cacheVideoQa = PlatformUtils.isMobile ? null : Pref.defaultVideoQa;
    cacheAudioQa = Pref.defaultAudioQa;
    if (_playbackSpeed.value != playSpeedDefault) {
      unawaited(setPlaybackSpeed(playSpeedDefault));
    }

    final defaultSuperResolutionType = _isAnimPgcType(nextPgcType)
        ? Pref.superResolutionType
        : SuperResolutionType.disable;
    superResolutionType.value = defaultSuperResolutionType;
    if (_videoPlayerController != null) {
      unawaited(setShader(defaultSuperResolutionType, _videoPlayerController!));
    }

    resetAllVideoPictureParameters(persist: false);
  }

  int _normalizeVideoPictureParameter(num value) => value
      .round()
      .clamp(videoPictureParameterMin, videoPictureParameterMax)
      .toInt();

  RxInt? _videoPictureParameterState(String property) => switch (property) {
    'brightness' => videoBrightness,
    'contrast' => videoContrast,
    'saturation' => videoSaturation,
    'gamma' => videoGamma,
    'hue' => videoHue,
    _ => null,
  };

  void setVideoPictureParameter(String property, num value) {
    final state = _videoPictureParameterState(property);
    if (state == null) return;

    final normalized = _normalizeVideoPictureParameter(value);
    state.value = normalized;
    _applyVideoPictureProperty(property, normalized);
    _scheduleVideoPictureSettingsSave();
  }

  void resetVideoPictureParameter(String property) {
    setVideoPictureParameter(property, 0);
  }

  void setAudioDelay(int value) {
    audioDelayMs.value = value.clamp(audioDelayMin, audioDelayMax).toInt();
    _applyAudioDelay();
    _scheduleVideoPictureSettingsSave();
  }

  void resetAudioDelay() => setAudioDelay(0);

  void _applyAudioDelay() {
    final player = _videoPlayerController;
    if (player == null || onlyPlayAudio.value) return;
    try {
      player.setProperty('audio-delay', (audioDelayMs.value / 1000).toString());
    } catch (_) {}
  }

  void resetAllVideoPictureParameters({bool persist = true}) {
    videoBrightness.value = 0;
    videoContrast.value = 0;
    videoSaturation.value = 0;
    videoGamma.value = 0;
    videoHue.value = 0;
    audioDelayMs.value = 0;
    applyVideoPictureParameters();
    if (persist) {
      _scheduleVideoPictureSettingsSave();
    }
  }

  void _applyVideoPictureProperty(String property, int value) {
    final player = _videoPlayerController;
    if (player == null || onlyPlayAudio.value) return;
    try {
      player.setProperty(property, value.toString());
    } catch (_) {}
  }

  void applyVideoPictureParameters([Player? target]) {
    final player = target ?? _videoPlayerController;
    if (player == null || onlyPlayAudio.value) return;
    try {
      player
        ..setProperty('brightness', videoBrightness.value.toString())
        ..setProperty('contrast', videoContrast.value.toString())
        ..setProperty('saturation', videoSaturation.value.toString())
        ..setProperty('gamma', videoGamma.value.toString())
        ..setProperty('hue', videoHue.value.toString())
        ..setProperty('audio-delay', (audioDelayMs.value / 1000).toString());
    } catch (_) {}
  }

  void _scheduleVideoPictureSettingsSave() {
    if (tempPlayerConf) return;
    _videoPictureSaveTimer?.cancel();
    _videoPictureSaveTimer = Timer(
      _videoPictureSaveDelay,
      persistVideoPictureSettings,
    );
  }

  void persistVideoPictureSettings() {
    _videoPictureSaveTimer?.cancel();
    _videoPictureSaveTimer = null;
    if (tempPlayerConf) return;
    setting.putAllNE({
      SettingBoxKey.videoBrightness: videoBrightness.value,
      SettingBoxKey.videoContrast: videoContrast.value,
      SettingBoxKey.videoSaturation: videoSaturation.value,
      SettingBoxKey.videoGamma: videoGamma.value,
      SettingBoxKey.videoHue: videoHue.value,
      SettingBoxKey.audioDelayMs: audioDelayMs.value,
    });
  }

  static const Duration _loudnessSaveDelay = Duration(milliseconds: 250);
  late final RxString audioNormalizationMode = Pref.audioNormalization.obs;
  late final RxInt loudnessTarget = Pref.loudnessTarget.obs;
  late final RxInt loudnessStrength = Pref.loudnessStrength.obs;
  late final RxInt loudnessPreGain = Pref.loudnessPreGain.obs;
  late final RxBool showPlayerLoudnessBtn = Pref.showPlayerLoudnessBtn.obs;
  final Rxn<Volume> currentVolume = Rxn<Volume>();
  Timer? _loudnessSaveTimer;

  bool get enableAudioNormalization =>
      AudioNormalization.isPlatformSupported &&
      AudioNormalization.isEnabledConfig(audioNormalizationMode.value);

  LoudnessActiveSummary get loudnessActiveSummary =>
      AudioNormalization.describeActiveState(
        config: audioNormalizationMode.value,
        targetLufs: loudnessTarget.value,
        strength: loudnessStrength.value,
        volume: currentVolume.value,
        fallbackConfig: Pref.fallbackNormalization,
        isLive: isLive,
        preGainDb: loudnessPreGain.value,
      );

  /// 实时下发 mpv 音频滤镜（支持普通播放、后台播放、听视频、后台自动纯音频、画中画、缓存视频与直播）
  void applyAudioNormalization([Player? target]) {
    final player = target ?? _videoPlayerController;
    if (player == null) return;
    applyCombinedAudioFilters(
      player,
      config: audioNormalizationMode.value,
      targetLufs: loudnessTarget.value,
      strength: loudnessStrength.value,
      volume: currentVolume.value,
      fallbackConfig: Pref.fallbackNormalization,
      isLive: isLive,
      preGainDb: loudnessPreGain.value,
    );
  }

  void toggleLoudnessBalance([bool? enable]) {
    final nextEnabled = enable ?? !enableAudioNormalization;
    if (nextEnabled) {
      final mode = Pref.lastEnabledAudioNormalization;
      audioNormalizationMode.value = mode;
      setting.putAllNE({
        SettingBoxKey.audioNormalization: mode,
        SettingBoxKey.lastEnabledAudioNormalization: mode,
      });
    } else {
      if (enableAudioNormalization) {
        setting.put(
          SettingBoxKey.lastEnabledAudioNormalization,
          audioNormalizationMode.value,
        );
      }
      audioNormalizationMode.value = AudioNormalization.disableCode;
      setting.put(
        SettingBoxKey.audioNormalization,
        AudioNormalization.disableCode,
      );
    }
    applyAudioNormalization();
    AudioController.syncAllAudioNormalization();
  }

  void setAudioNormalizationMode(String mode) {
    final normalized = mode.trim().isEmpty
        ? AudioNormalization.disableCode
        : mode.trim();
    audioNormalizationMode.value = normalized;
    setting.putAllNE({
      SettingBoxKey.audioNormalization: normalized,
      if (AudioNormalization.isEnabledConfig(normalized))
        SettingBoxKey.lastEnabledAudioNormalization: normalized,
    });
    applyAudioNormalization();
    AudioController.syncAllAudioNormalization();
  }

  void setLoudnessTarget(num value, {bool persist = true}) {
    const min = AudioNormalization.minTargetLufs;
    const step = AudioNormalization.targetLufsStep;
    final clamped = value
        .round()
        .clamp(min, AudioNormalization.maxTargetLufs)
        .toInt();
    // 对齐到 -18 + n*2 的刻度，保证任何入口写入的值都符合滑块步进 2
    loudnessTarget.value = min + ((clamped - min) / step).round() * step;
    if (!enableAudioNormalization) {
      audioNormalizationMode.value = AudioNormalization.bewlyCode;
      setting.putAllNE({
        SettingBoxKey.audioNormalization: AudioNormalization.bewlyCode,
        SettingBoxKey.lastEnabledAudioNormalization:
            AudioNormalization.bewlyCode,
      });
    }
    applyAudioNormalization();
    if (persist) {
      _scheduleLoudnessSettingsSave();
    }
  }

  void setLoudnessStrength(num value, {bool persist = true}) {
    final clamped = value
        .round()
        .clamp(AudioNormalization.minStrength, AudioNormalization.maxStrength)
        .toInt();
    loudnessStrength.value = clamped;
    if (!enableAudioNormalization) {
      audioNormalizationMode.value = AudioNormalization.bewlyCode;
      setting.putAllNE({
        SettingBoxKey.audioNormalization: AudioNormalization.bewlyCode,
        SettingBoxKey.lastEnabledAudioNormalization:
            AudioNormalization.bewlyCode,
      });
    }
    applyAudioNormalization();
    if (persist) {
      _scheduleLoudnessSettingsSave();
    }
  }

  void setLoudnessPreGain(num value, {bool persist = true}) {
    final clamped = value
        .round()
        .clamp(AudioNormalization.minPreGainDb, AudioNormalization.maxPreGainDb)
        .toInt();
    loudnessPreGain.value = clamped;
    // 预增益在音量均衡关闭时也生效（直播、离线缓存拿不到响度数据时靠它兜底），
    // 因此不像目标响度那样强制切到 bewly 模式。
    applyAudioNormalization();
    if (persist) {
      _scheduleLoudnessSettingsSave();
    }
  }

  void resetLoudnessTarget() =>
      setLoudnessTarget(AudioNormalization.defaultTargetLufs);

  void resetLoudnessStrength() =>
      setLoudnessStrength(AudioNormalization.defaultStrength);

  void resetLoudnessPreGain() =>
      setLoudnessPreGain(AudioNormalization.defaultPreGainDb);

  void resetLoudnessSettings() {
    audioNormalizationMode.value = AudioNormalization.bewlyCode;
    loudnessTarget.value = AudioNormalization.defaultTargetLufs;
    loudnessStrength.value = AudioNormalization.defaultStrength;
    loudnessPreGain.value = AudioNormalization.defaultPreGainDb;
    showPlayerLoudnessBtn.value = false;
    persistLoudnessSettings();
    applyAudioNormalization();
    AudioController.syncAllAudioNormalization();
  }

  void setShowPlayerLoudnessBtn(bool show) {
    showPlayerLoudnessBtn.value = show;
    setting.put(SettingBoxKey.showPlayerLoudnessBtn, show);
  }

  void syncAudioNormalizationFromPref() {
    audioNormalizationMode.value = Pref.audioNormalization;
    loudnessTarget.value = Pref.loudnessTarget;
    loudnessStrength.value = Pref.loudnessStrength;
    loudnessPreGain.value = Pref.loudnessPreGain;
    showPlayerLoudnessBtn.value = Pref.showPlayerLoudnessBtn;
    applyAudioNormalization();
  }

  void _scheduleLoudnessSettingsSave() {
    _loudnessSaveTimer?.cancel();
    _loudnessSaveTimer = Timer(_loudnessSaveDelay, () {
      persistLoudnessSettings();
      AudioController.syncAllAudioNormalization();
    });
  }

  void persistLoudnessSettings() {
    _loudnessSaveTimer?.cancel();
    _loudnessSaveTimer = null;
    setting.putAllNE({
      SettingBoxKey.audioNormalization: audioNormalizationMode.value,
      if (enableAudioNormalization)
        SettingBoxKey.lastEnabledAudioNormalization:
            audioNormalizationMode.value,
      SettingBoxKey.loudnessTarget: loudnessTarget.value,
      SettingBoxKey.loudnessStrength: loudnessStrength.value,
      SettingBoxKey.loudnessPreGain: loudnessPreGain.value,
      SettingBoxKey.showPlayerLoudnessBtn: showPlayerLoudnessBtn.value,
    });
  }

  bool _processing = false;
  bool get processing => _processing;

  // offline
  bool get isFileSource => dataSource is FileSource;

  // 初始化资源
  Future<void> setDataSource(
    DataSource dataSource, {
    bool isLive = false,
    bool autoplay = true,
    // 初始化播放位置
    Duration? seekTo,
    // 初始化播放速度
    double speed = 1.0,
    int? width,
    int? height,
    Duration? duration,
    // 方向
    bool? isVertical,
    // 记录历史记录
    int? aid,
    String? bvid,
    int? cid,
    int? roomId,
    int? epid,
    int? seasonId,
    int? pgcType,
    VideoType? videoType,
    VoidCallback? onInit,
    Volume? volume,
    bool autoFullScreenFlag = false,
    int? rotate,
    bool verifyPlayback = false,
    Duration verifyTimeout = const Duration(seconds: 15),
    Duration? verifyTotalTimeout,
    bool Function()? isCancelled,
  }) async {
    final generation = ++_sourceGeneration;
    bool cancelled() =>
        generation != _sourceGeneration ||
        _playerCount == 0 ||
        (isCancelled?.call() ?? false);
    _playbackRecovery.stop();
    _playbackRequested = autoplay;
    try {
      _processing = true;
      // 换视频/换P：结束长按及倍速锁定，恢复长按前速度。
      // 必须先于临时配置重置执行，否则 lastPlaybackSpeed 会被先行覆盖
      await releaseSpeedLock();
      if (verifyPlayback && cancelled()) return;
      final nextVideoContextKey = PipOverlayService.buildVideoContextKey(
        videoType: videoType ?? VideoType.ugc,
        bvid: bvid,
        cid: cid,
        epId: epid,
        seasonId: seasonId,
      );
      final shouldResetTempSettings =
          tempPlayerConf &&
          _activeVideoContextKey != null &&
          nextVideoContextKey != null &&
          nextVideoContextKey != _activeVideoContextKey;
      if (shouldResetTempSettings) {
        resetTempSettings(nextPgcType: pgcType);
      }
      _activeVideoContextKey = nextVideoContextKey;

      // 换视频上下文时取消自动只听定时器，状态保持
      _cancelAutoAudioOnlyTimer();
      _interruptAutoAudioRestore();
      if (_autoAudioState == AutoAudioOnlyState.autoAudioOnly) {
        _audioReopened = true;
      }
      this.isLive = isLive;
      _videoType = videoType ?? VideoType.ugc;
      this.width = width;
      this.height = height;
      this.dataSource = dataSource;
      _autoPlay = autoplay;
      // 初始化数据加载状态
      dataStatus.value = DataStatus.loading;
      _autoFullScreenSourceOpened = false;
      // 初始化全屏方向
      _isVertical = isVertical ?? false;
      _aid = aid;
      _bvid = bvid;
      this.cid = cid;
      this.roomId = roomId;
      _epid = epid;
      _seasonId = seasonId;
      _pgcType = pgcType;

      if (showSeekPreview) {
        _clearPreview();
      }
      hideDesktopProgressPreview();
      cancelLongPressTimer();
      if (_videoPlayerController != null &&
          _videoPlayerController!.state.playing) {
        await pause(notify: false);
      }
      if (verifyPlayback && cancelled()) return;
      // The internal pause above belongs to the previous video. Subsequent
      // user pauses during a verified initial open must still take precedence.
      if (verifyPlayback) _playbackRequested = autoplay;

      if (_playerCount == 0) {
        if (kDebugMode) {
          debugPrint(
            '[PlPlayer] setDataSource aborted: _playerCount == 0 before init',
          );
        }
        return;
      }
      // 配置Player 音轨、字幕等等
      if (verifyPlayback) {
        await PlaybackStartup.openWithBackups<DataSource>(
          initial: dataSource,
          open: (source, timeout) async {
            this.dataSource = source;
            await _createVideoController(
              source,
              seekTo,
              volume,
              rotate,
              verifyPlayback: true,
              verifyTimeout: timeout,
              isCancelled: cancelled,
            );
          },
          nextBackup: (source) =>
              source is NetworkSource ? source.nextBackup : null,
          isCancelled: cancelled,
          attemptTimeout: verifyTimeout,
          totalTimeout: verifyTotalTimeout,
        );
        if (cancelled()) return;
      } else {
        await _createVideoController(dataSource, seekTo, volume, rotate);
      }

      if (_playerCount == 0) {
        if (kDebugMode) {
          debugPrint(
            '[PlPlayer] setDataSource aborted: _playerCount == 0 after createVideoController',
          );
        }
        _removeListeners();
        _videoPlayerController?.dispose();
        _videoPlayerController = null;
        _videoController = null;
        return;
      }

      updateDuration(duration ?? _videoPlayerController!.state.duration);
      position.value = buffered.value = seekTo?.inSeconds ?? 0;

      dataStatus.value = .loaded;
      if (_canUseSeekPreview) {
        unawaited(ensureVideoShot());
      }

      _notifyAutoFullScreenSourceOpened();
      if (autoFullScreenFlag && autoEnterFullScreen) {
        final autoFullScreenDelay = _autoFullScreenDelay;
        if (autoFullScreenDelay == null || !autoFullScreenDelay.isPending) {
          triggerFullScreen(status: true);
        }
      }

      await _initializePlayer(respectPlaybackRequest: verifyPlayback);
      if (verifyPlayback && cancelled()) return;
      onInit?.call();
    } catch (err, stackTrace) {
      if (verifyPlayback && cancelled()) return;
      if (!cancelled()) cancelAutoFullScreenDelay();
      dataStatus.value = DataStatus.error;
      if (kDebugMode) {
        debugPrint(stackTrace.toString());
        debugPrint('plPlayer err:  $err');
      }
      if (verifyPlayback) rethrow;
    } finally {
      if (generation == _sourceGeneration) _processing = false;
    }
  }

  String? shadersDirPath;
  Future<String> get copyShadersToExternalDirectory async {
    if (shadersDirPath != null) {
      return shadersDirPath!;
    }

    return shadersDirPath = await AssetUtils.getOrCopy(
      'assets/shaders',
      Assets.mpvAnime4KShaders.followedBy(Assets.mpvAnime4KShadersLite),
      path.join(appSupportDirPath, 'anime_shaders'),
    );
  }

  late final isAnim = _pgcType == 1 || _pgcType == 4;
  late final Rx<SuperResolutionType> superResolutionType =
      (isAnim ? Pref.superResolutionType : SuperResolutionType.disable).obs;
  Future<void> setShader([SuperResolutionType? type, NativePlayer? pp]) async {
    if (type == null) {
      type = superResolutionType.value;
    } else {
      superResolutionType.value = type;
      if (isAnim && !tempPlayerConf) {
        setting.put(SettingBoxKey.superResolutionType, type.index);
      }
    }
    pp ??= _videoPlayerController!;
    switch (type) {
      case SuperResolutionType.disable:
        return pp.command(const ['change-list', 'glsl-shaders', 'clr', '']);
      case SuperResolutionType.efficiency:
        return pp.command([
          'change-list',
          'glsl-shaders',
          'set',
          PathUtils.buildShadersAbsolutePath(
            await copyShadersToExternalDirectory,
            Assets.mpvAnime4KShadersLite,
          ),
        ]);
      case SuperResolutionType.quality:
        return pp.command([
          'change-list',
          'glsl-shaders',
          'set',
          PathUtils.buildShadersAbsolutePath(
            await copyShadersToExternalDirectory,
            Assets.mpvAnime4KShaders,
          ),
        ]);
    }
  }

  Future<Player?> _ensurePlayerInitialized() {
    final existing = _videoPlayerController;
    if (existing != null) return Future.value(existing);
    return _playerInitFuture ??= _initPlayer()
        .then<Player?>((player) {
          if (_playerCount == 0) {
            _disposePreparedPlayer(player);
            return null;
          }
          return player;
        })
        .whenComplete(() {
          _playerInitFuture = null;
        });
  }

  void _disposePreparedPlayer(Player player) {
    if (identical(_disposedPlayer, player)) return;
    _disposedPlayer = player;
    _removeListeners();
    player.dispose();
    _videoController = null;
  }

  /// 预热 mpv 与视频纹理，让网络请求和播放器创建并行。
  /// 只用于普通投稿试用起播；番剧的着色器初始化仍留在 setDataSource 内。
  Future<void> preparePlayer() async {
    if (_videoPlayerController != null || _playerCount == 0) return;
    final player = await _ensurePlayerInitialized();
    if (player == null) return;
    if (_playerCount == 0) {
      _disposePreparedPlayer(player);
      return;
    }
    _videoPlayerController ??= player;
  }

  Future<Player> _initPlayer() async {
    assert(_videoPlayerController == null);
    if (PlatformUtils.isMobile && Pref.enableAppVolume) {
      // 移动平台应用内音量模式：初始化系统音量
      systemVolume.value = (await FlutterVolumeController.getVolume()) ?? 1.0;
      // 从持久化存储读取应用内音量
      volume.value = Pref.appVolume;
    }
    final opt = {
      'video-sync': Pref.videoSync,
      // 换流时新流要 seek 到切换时刻，默认的 keyframe seek 会落到更早的
      // 关键帧上，观感就是「画面退回一点」。这里开帧精确 seek，并允许
      // 为此丢中间帧，避免精确 seek 时出现快进感。
      'hr-seek': 'yes',
      'hr-seek-framedrop': 'yes',
      if (Platform.isAndroid) 'ao': Pref.audioOutput,
    };
    final autosync = Pref.autosync;
    if (autosync != '0') {
      opt['autosync'] = autosync;
    }

    final player = await Player.create(
      configuration: PlayerConfiguration(
        logLevel: kDebugMode ? .warn : .error,
        options: opt,
      ),
    );

    // >100% 的音量走 af 增益+限幅，避免直接放大 mpv volume 导致削波
    await setVolumeCapped(
      player,
      PlatformUtils.isMobile && !Pref.enableAppVolume
          ? Pref.playerVolume / 100
          : volume.value,
      reapplyFilters: () => applyAudioNormalization(player),
    );

    assert(_videoController == null);

    _videoController = await VideoController.create(
      player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: hwdec != null,
        androidAttachSurfaceAfterVideoParameters: false,
        hwdec: hwdec,
      ),
    );

    if (Platform.isAndroid) {
      // Avoid sizing the surface using mpv's idle window between media loads.
      player.setProperty('force-window', 'no');
    }

    player.setMediaHeader(userAgent: BrowserUa.pc, referer: HttpString.baseUrl);

    _startListeners(player);

    return player;
  }

  Map<String, String> get buffer {
    final source = dataSource;
    final bitrate = source is NetworkSource
        ? (onlyPlayAudio.value ? 0 : (source.videoBitrate ?? 0)) +
              (source.audioBitrate ?? 0)
        : null;
    return Pref.initBuffer(playbackSpeed, bitrate);
  }

  void _applyBufferOptions() {
    final player = _videoPlayerController;
    if (player == null || isLive || dataSource is FileSource) return;
    for (final entry in buffer.entries) {
      player.setProperty(entry.key, entry.value);
    }
  }

  late final liveBuffer = Pref.initLiveBuffer();

  // 配置播放器
  Future<void> _createVideoController(
    DataSource dataSource,
    Duration? seekTo,
    Volume? volume,
    int? rotate, {
    bool Function()? isCancelled,
    bool verifyPlayback = false,
    Duration verifyTimeout = const Duration(seconds: 15),
  }) async {
    if (isCancelled?.call() ?? false) return;
    currentVolume.value = volume;
    isBuffering.value = false;
    _heartDuration = 0;
    position.value = seekTo?.inSeconds ?? 0;
    buffered.value = 0;
    danmakuController?.clear();

    var player = _videoPlayerController;

    if (player == null) {
      final prepared = await _ensurePlayerInitialized();
      if (prepared == null) return;
      if (_playerCount == 0) {
        _disposePreparedPlayer(prepared);
        return;
      }
      player = prepared;
      _videoPlayerController = prepared;
      if (isAnim && superResolutionType.value != .disable) {
        await setShader();
      }
    }

    final Map<String, String> extras = {
      if (dataSource is FileSource)
        'cache': 'no'
      else if (isLive)
        ...liveBuffer
      else
        ...buffer,
      'video-rotate': ?rotate?.toString(),
      if (dataSource is NetworkSource) ...dataSource.mediaOptions,
    };

    String video = dataSource.videoSource;
    if (dataSource.audioSource case final audio? when (audio.isNotEmpty)) {
      if (onlyPlayAudio.value) {
        video = audio;
      } else {
        // dely_open need provide length
        video =
            ('edl://'
            '!no_chapters;'
            // '!delay_open,media_type=video;'
            '%${isFileSource ? utf8.encode(video).length : video.length}%$video;'
            '!new_stream;!no_chapters;'
            // '!delay_open,media_type=audio;'
            '%${isFileSource ? utf8.encode(audio).length : audio.length}%$audio');
      }
    }

    assert(!isLive || seekTo == null);
    bool active = true;
    bool cancelled() => !active || (isCancelled?.call() ?? false);
    Future<void> open() async {
      if (cancelled()) return;
      _pendingPosition.begin(seekTo);
      await player!.open(
        Media(video, start: seekTo, extras: extras.isEmpty ? null : extras),
        play: false,
      );
      if (cancelled()) return;
      applyVideoPictureParameters(player);
      applyAudioNormalization(player);
    }

    try {
      if (verifyPlayback) {
        await PlaybackStartup.wait(
          open: open,
          videoReady: player.stream.videoParams.map(
            (params) => (params.w ?? 0) > 0 && (params.h ?? 0) > 0,
          ),
          audioReady: player.stream.audioParams.map(
            (params) => (params.sampleRate ?? 0) > 0,
          ),
          errors: player.stream.error,
          needsVideo: !onlyPlayAudio.value || dataSource.audioSource == null,
          needsAudio: dataSource.audioSource?.isNotEmpty == true,
          isCancelled: cancelled,
          timeout: verifyTimeout,
        );
      } else {
        await open();
      }
    } finally {
      active = false;
    }
  }

  /// 换流后把进度对齐到 [seekTo]。
  ///
  /// 只用于「直接 open」兜底路径：预读路径改走 [_seekAndWait]，
  /// 因为那边必须等解码到位再 play。
  Future<void> _alignAfterSwap(
    NativePlayer player,
    Duration? seekTo, {
    bool Function()? isCancelled,
  }) async {
    if (seekTo == null || seekTo <= Duration.zero) return;
    for (var i = 0; i < 14; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (!identical(_videoPlayerController, player) ||
          (isCancelled?.call() ?? false)) {
        return;
      }
      final pos = player.state.position;
      if (pos <= Duration.zero) continue;
      if ((pos - seekTo).inMilliseconds.abs() <= 500) return;
      await player.seek(seekTo);
      return;
    }
  }

  /// seek 并等 mpv 真正解码到目标位置。
  ///
  /// media_kit 的 seek 只等命令入队（mpv_command_async），不等画面到位；
  /// 紧接着 play() 会先输出旧位置那一帧，观感就是「画面退回一点」。
  Future<void> _seekAndWait(
    NativePlayer player,
    Duration target, {
    int toleranceMs = 80,
    Duration timeout = const Duration(milliseconds: 600),
  }) async {
    if (!identical(_videoPlayerController, player)) return;
    final done = Completer<void>();
    final sub = player.stream.position.listen((pos) {
      if (!done.isCompleted &&
          (pos - target).inMilliseconds.abs() <= toleranceMs) {
        done.complete();
      }
    });
    try {
      await player.seek(target);
      await done.future.timeout(timeout, onTimeout: () {});
    } finally {
      await sub.cancel();
    }
  }

  /// 播放列表预读等待：给 mpv 后台打开并缓冲新流的时间，实验室可调。
  /// 调短虽能更早切换，但 next() 之后可能还要等网络；调长可保证
  /// 切换点新流已有缓冲，旧流继续播，用户全程无感。
  static Duration get _prefetchWait =>
      Duration(milliseconds: Pref.playerPrefetchWaitMs);

  /// 原地换流：复用同一个 mpv 实例与视频纹理，不重建 Player、不重置 UI 状态。
  ///
  /// [prefetch] 为 true 时先把新流追加到播放列表让 mpv 后台预读
  /// （旧流继续播，用户无感），再 `playlist-next` 切过去；
  /// 没切成会自动退回直接 open。
  ///
  /// 返回 true 表示走了预读无缝路径（位置已精确对齐、画面不黑），
  /// 返回 false 表示退回了直接 open（会黑一下、位置需要调用方补偿）。
  Future<bool> swapSource(
    DataSource dataSource, {
    Duration? seekTo,
    bool? play,
    bool prefetch = false,
    bool verifyPlayback = false,
    Duration verifyTimeout = const Duration(seconds: 15),
    Duration? verifyTotalTimeout,
    bool Function()? isCancelled,
  }) async {
    if (isCancelled?.call() ?? false) return false;
    final generation = ++_sourceGeneration;
    final player = _videoPlayerController;
    bool cancelled() =>
        generation != _sourceGeneration ||
        _playerCount == 0 ||
        player == null ||
        !identical(player, _videoPlayerController) ||
        (isCancelled?.call() ?? false);
    if (cancelled()) return false;
    _playbackRecovery.stop();
    _playbackRequested = play ?? playerStatus.isPlaying;
    _processing = true;
    if (verifyPlayback) {
      dataStatus.value = .loading;
    }
    try {
      var seamless = false;
      final opened = await PlaybackStartup.openWithBackups<DataSource>(
        initial: dataSource,
        open: (candidate, timeout) async {
          seamless = await _swapSource(
            candidate,
            seekTo: seekTo,
            play: play,
            prefetch: prefetch && !verifyPlayback,
            waitForReady: verifyPlayback,
            verifyTimeout: timeout,
            isCancelled: cancelled,
          );
        },
        nextBackup: (source) => verifyPlayback && source is NetworkSource
            ? source.nextBackup
            : null,
        isCancelled: cancelled,
        attemptTimeout: verifyTimeout,
        totalTimeout: verifyTotalTimeout,
      );
      if (opened != null) dataStatus.value = .loaded;
      return opened != null && seamless;
    } catch (_) {
      if (!cancelled() && verifyPlayback) {
        dataStatus.value = .error;
        isBuffering.value = false;
      }
      rethrow;
    } finally {
      if (generation == _sourceGeneration) {
        _processing = false;
        _startPlaybackRecovery();
      }
    }
  }

  Future<bool> _swapSource(
    DataSource dataSource, {
    Duration? seekTo,
    bool? play,
    bool prefetch = false,
    bool waitForReady = false,
    Duration verifyTimeout = const Duration(seconds: 15),
    // 预读窗口内页面是否被切集 / 改画质 / 关闭接管
    bool Function()? isCancelled,
  }) async {
    final player = _videoPlayerController;
    if (player == null || _playerCount == 0 || (isCancelled?.call() ?? false)) {
      return false;
    }
    this.dataSource = dataSource;

    Media buildMedia(Duration? start) {
      final Map<String, String> extras = {
        if (dataSource is FileSource)
          'cache': 'no'
        else if (isLive)
          ...liveBuffer
        else
          ...buffer,
        if (dataSource is NetworkSource) ...dataSource.mediaOptions,
      };
      String video = dataSource.videoSource;
      if (dataSource.audioSource case final audio? when (audio.isNotEmpty)) {
        if (onlyPlayAudio.value) {
          video = audio;
        } else {
          // dely_open need provide length
          video =
              ('edl://'
              '!no_chapters;'
              '%${isFileSource ? utf8.encode(video).length : video.length}%$video;'
              '!new_stream;!no_chapters;'
              '%${isFileSource ? utf8.encode(audio).length : audio.length}%$audio');
        }
        audioFilterExtras(null, map: extras);
      }
      return Media(video, start: start, extras: extras.isEmpty ? null : extras);
    }

    if (prefetch) {
      try {
        final beforeLength = player.state.playlist.medias.length;
        final beforeIndex = player.state.playlist.index;
        player.setProperty('prefetch-playlist', 'yes');
        // 等 media_kit 把播放列表同步过来：订阅 playlist 流而不是盲轮询
        final appended = Completer<void>();
        final appendSub = player.stream.playlist.listen((playlist) {
          if (playlist.medias.length > beforeLength && !appended.isCompleted) {
            appended.complete();
          }
        });
        try {
          // 预读条目的 start 一旦写进 loadfile 就改不了，而真正切换发生
          // 在 _prefetchWait 之后，届时旧流已经往前走了这么多。这里先
          // 把起点往前推一个预读窗口，缩短切换后要 seek 的距离。
          var prefetchStart = seekTo;
          if (seekTo != null) {
            final total = player.state.duration;
            final ahead = seekTo + _prefetchWait;
            // 别把起点推出片尾：越界会让新条目直接 EOF
            if (total <= Duration.zero ||
                ahead <= total - const Duration(seconds: 2)) {
              prefetchStart = ahead;
            }
          }
          await player.add(buildMedia(prefetchStart));
          await appended.future.timeout(
            const Duration(milliseconds: 500),
            onTimeout: () {},
          );
        } finally {
          await appendSub.cancel();
        }
        if (player.state.playlist.medias.length > beforeLength) {
          // 预读期间旧流仍在播，用户无感
          await Future<void>.delayed(_prefetchWait);
          // 预读窗口内若切集 / 改画质 / 关页，丢弃追加项，
          // 否则 player.next() 会把新一集切到上一集预读的那条流
          if (!identical(_videoPlayerController, player) ||
              (isCancelled?.call() ?? false)) {
            final last = player.state.playlist.medias.length - 1;
            if (last > beforeIndex) await player.remove(last);
            return false;
          }
          // 预读期间旧流还在往前走，切换点必须取现在的位置，
          // 否则换完会倒回去一小段
          final live = isLive ? null : player.state.position;
          final isJump =
              seekTo != null &&
              live != null &&
              (live - seekTo).inMilliseconds.abs() > 3000;
          final resumeAt = isLive ? null : (isJump ? seekTo : (live ?? seekTo));
          // 等播放列表真正切到新条目：订阅 playlist 流，命中即刻继续。
          // 原来固定 30×50ms 盲轮询，切得快也要空转满 1.5 秒。
          final switched = Completer<void>();
          final playlistSub = player.stream.playlist.listen((playlist) {
            if (playlist.index > beforeIndex && !switched.isCompleted) {
              switched.complete();
            }
          });
          try {
            await player.next();
            await switched.future.timeout(
              const Duration(milliseconds: 1500),
              onTimeout: () {},
            );
          } finally {
            await playlistSub.cancel();
          }
          if (player.state.playlist.index > beforeIndex) {
            final speed = isLive ? 1.0 : playbackSpeed;
            if (player.state.rate != speed) {
              await setPlaybackSpeed(speed);
            }
            // 顺序很关键：新条目的 start 是切换发起时的旧位置，
            // 先 play() 会先吐出旧位置那一帧，再被 seek 拽回当前，
            // 观感就是「画面退回一点」。改成先 seek 到位再开始播。
            if (resumeAt != null) {
              await _seekAndWait(player, resumeAt);
            }
            if (play ?? playerStatus.isPlaying) {
              await player.play();
            }
            return true;
          }
          // 没切过去：删掉追加项，避免播完自动跳进这一条
          final last = player.state.playlist.medias.length - 1;
          if (last > 0) await player.remove(last);
        }
      } catch (_) {
        // 预读失败就落到下面的直接 open
      }
    }

    final shouldPlay = play ?? playerStatus.isPlaying;
    bool active = true;
    bool cancelled() => !active || (isCancelled?.call() ?? false);
    Future<void> open() async {
      _pendingPosition.begin(seekTo);
      await player.open(buildMedia(seekTo), play: false);
      if (cancelled()) return;
      final speed = isLive ? 1.0 : playbackSpeed;
      if (player.state.rate != speed) {
        await setPlaybackSpeed(speed);
        if (cancelled()) return;
      }
      // 等待期间主动暂停仍应生效，不能用切换发起时的播放状态覆盖。
      if (waitForReady ? _playbackRequested : shouldPlay) {
        await player.play();
      }
    }

    try {
      if (waitForReady) {
        final loaded = await PlaybackStartup.wait(
          open: open,
          videoReady: player.stream.videoParams.map(
            (params) => (params.w ?? 0) > 0 && (params.h ?? 0) > 0,
          ),
          audioReady: player.stream.audioParams.map(
            (params) => (params.sampleRate ?? 0) > 0,
          ),
          errors: player.stream.error,
          needsVideo: !onlyPlayAudio.value || dataSource.audioSource == null,
          needsAudio: dataSource.audioSource?.isNotEmpty == true,
          isCancelled: cancelled,
          timeout: verifyTimeout,
        );
        if (!loaded || cancelled()) return false;
      } else {
        await open();
        if (cancelled()) return false;
      }
      await _alignAfterSwap(player, seekTo, isCancelled: cancelled);
    } finally {
      active = false;
    }
    return false;
  }

  Future<void>? refreshPlayer() {
    if (dataSource is FileSource) {
      return null;
    }
    if (_videoPlayerController case final ctr? when (ctr.current.isNotEmpty)) {
      var media = ctr.current.last;
      if (!isLive) {
        _playbackRecovery.stop();
        _playbackRequested = true;
        media = media.copyWith(start: ctr.state.position);
      }
      return ctr.open(media, play: true).whenComplete(() {
        applyVideoPictureParameters(ctr);
        applyAudioNormalization(ctr);
        _startPlaybackRecovery();
      });
    }
    return null;
  }

  // 开始播放
  Future<void> _initializePlayer({bool respectPlaybackRequest = false}) async {
    if (_instance == null) return;
    // 设置倍速
    if (_videoPlayerController != null) {
      final speed = isLive ? 1.0 : playbackSpeed;
      if (_videoPlayerController!.state.rate != speed) {
        await setPlaybackSpeed(speed);
      }
    }
    _initVideoFit();

    // 自动播放
    if (respectPlaybackRequest ? _playbackRequested : _autoPlay) {
      playIfExists();
    }
  }

  List<StreamSubscription>? _subscriptions;
  final Set<ValueChanged<Duration>> _positionListeners = {};
  final Set<ValueChanged<PlayerStatus>> _statusListeners = {};

  Timer? _wakeLockTimer;

  void _startWakeLockTimer() {
    _wakeLockTimer?.cancel();
    _wakeLockTimer = Timer(const Duration(milliseconds: 500), _stopWakeLock);
  }

  void _stopWakeLockTimer() {
    _wakeLockTimer?.cancel();
    _wakeLockTimer = null;
  }

  void _stopWakeLock() {
    WakelockPlus.disable();
    _updatePlaybackState(debugLabel: 'onVideoPaused');
  }

  void _updatePlaybackState({Duration? position, String? debugLabel}) {
    videoPlayerServiceHandler?.onUpdateState(
      playerStatus,
      isBuffering.value,
      isLive,
      position: position ?? _videoPlayerController!.state.position,
      speed: playbackSpeed,
      debugLabel: debugLabel,
    );
    _updateIOSPip(position);
  }

  /// 播放事件监听
  void _startListeners(NativePlayer player) {
    assert(_subscriptions == null);
    final stream = player.stream;
    _subscriptions = [
      /// playing
      stream.playing.listen((bool playing) {
        if (playing) {
          playerStatus = .playing;
          _stopWakeLockTimer();
          _updatePlaybackState();
          WakelockPlus.enable();

          if (_isAutoEnterPip &&
              _autoAudioState != AutoAudioOnlyState.autoAudioOnly) {
            if (_isCurrVideoPage || _isInInAppPip) {
              enterPip(autoEnter: true);
            } else {
              _disableAutoEnterPip();
            }
          }
        } else {
          playerStatus = .paused;
          _startWakeLockTimer();
          _disableAutoEnterPip();
          _updateIOSPip();
        }

        for (final element in _statusListeners) {
          element(playing ? .playing : .paused);
        }

        final seconds = videoPlayerController!.state.position.inSeconds;
        if (seconds != 0) {
          makeHeartBeat(seconds, type: .status);
        }
      }),

      ///completed
      stream.completed.listen((bool completed) {
        if (completed) {
          _playbackRequested = false;
          _playbackRecovery.stop();
          playerStatus = .completed;
          _startWakeLockTimer();

          for (final element in _statusListeners) {
            element(.completed);
          }

          makeHeartBeat(-1, type: .completed);
        }
      }),

      /// position
      stream.position.listen((Duration position) {
        _pendingPosition.observe(position);
        final posInSeconds = position.inSeconds;

        if (posInSeconds != this.position.value) {
          if (posInSeconds == 0 && playerStatus.isPlaying) {
            _updatePlaybackState(position: position);
          }

          this.position.value = posInSeconds;

          makeHeartBeat(posInSeconds);
        }

        for (final element in _positionListeners) {
          element(position);
        }
        _sampleVideoHealth(position);
        _tryStartAutoFullScreenDelayOnPlayback();
      }),
      stream.duration.listen((Duration duration) {
        updateDuration(duration);
        _updateIOSPip();
      }),
      stream.buffer.listen((Duration buffer) {
        buffered.value = buffer.inSeconds;
      }),
      stream.buffering.listen((bool buffering) {
        isBuffering.value = buffering;
        if (!playerStatus.isCompleted) {
          _stopWakeLockTimer();
          _updatePlaybackState();
        }
        _tryStartAutoFullScreenDelayOnPlayback();
      }),
      stream.log.listen(((PlayerLog log) {
        // 只在 stream.log 这一处上报媒体错误，避免与 stream.error 重复计数。
        // 单次断流短读 / NAL 警告不直接重载；画面冻结由帧时间戳停滞检测确认，
        // 所有恢复动作统一在 _recoverPlayback 写 start/done/error 日志。
        if (!onlyPlayAudio.value) {
          _playbackRecovery.reportMediaError(log.text);
        }
        if (log.level == 'error' || log.level == 'fatal') {
          if (kDebugMode) {
            Utils.reportError(
              '${log.level}: ${log.prefix}: ${log.text}\n${player.state.playlist}',
              null,
            );
          }
        } else if (kDebugMode) {
          debugPrint(log.toString());
        }
      })),
      stream.error.listen((String event) {
        if (dataSource is FileSource &&
            event.startsWith("Failed to open file")) {
          return;
        }
        if (isLive) {
          if (event.startsWith('tcp: ffurl_read returned ') ||
              event.startsWith("Failed to open https://") ||
              event.startsWith("Can not open external file https://")) {
            Timer(const Duration(milliseconds: 3000), refreshPlayer);
          }
          return;
        }
        if (PlaybackStartup.isSourceError(event)) {
          // 统一交给持续停滞检测；中途卡顿不再要求 buffered == 0。
          _startPlaybackRecovery();
        } else if (event.startsWith('Could not open codec')) {
          SmartDialog.showToast('无法加载解码器, $event，可能会切换至软解');
        } else if (!onlyPlayAudio.value) {
          if (event.startsWith("error running") ||
              event.startsWith("Failed to open .") ||
              event.startsWith("Cannot open") ||
              event.startsWith("Can not open")) {
            return;
          }
          if (!kDebugMode) {
            Utils.reportError('$event\n${player.state.playlist}');
          }
          // SmartDialog.showToast('视频加载错误, $event');
        }
      }),
    ];
  }

  /// 移除事件监听
  void _removeListeners() {
    _playbackRecovery.stop();
    _subscriptions?.forEach((e) => e.cancel());
    _subscriptions?.clear();
    _subscriptions = null;
  }

  /// 跳转至指定位置
  ///
  /// [userInitiated] 仅为对齐上游调用签名：本 fork 的 seek 不分来源，
  /// 统一按用户跳转处理（都会作废挂起的卡顿恢复并刷新期望位置）。
  Future<void> seekTo(Duration position, {bool userInitiated = true}) async {
    if (_playerCount == 0) return;

    _playbackRecovery.stop();
    _pendingPosition.begin(position);
    _heartDuration = position.inSeconds;

    danmakuController?.clear();
    try {
      await _videoPlayerController?.seek(position);
      _updateIOSPip(position);
    } catch (e) {
      if (kDebugMode) debugPrint('seek failed: $e');
    } finally {
      _startPlaybackRecovery();
    }
  }

  /// 设置倍速
  Future<void> setPlaybackSpeed(double speed) async {
    lastPlaybackSpeed = playbackSpeed;

    if (speed == _videoPlayerController?.state.rate) return;

    await _videoPlayerController?.setRate(speed);
    if (!isLive) _playbackSpeed.value = speed;
    _applyBufferOptions();
    _updatePlaybackState();
    if (danmakuController != null) {
      try {
        danmakuController?.updateOption(
          danmakuController!.option.copyWith(
            duration: DanmakuOptions.danmakuDuration / speed,
            staticDuration: DanmakuOptions.danmakuStaticDuration / speed,
          ),
        );
      } catch (_) {}
    }
  }

  // 还原默认速度
  double playSpeedDefault = Pref.playSpeedDefault;
  Future<void> setDefaultSpeed() async {
    await _videoPlayerController?.setRate(playSpeedDefault);
    _playbackSpeed.value = playSpeedDefault;
    _applyBufferOptions();
  }

  bool _showControlsOnNextPlay = false;

  void markManualEpisodeChange() {
    if (Pref.showControlsOnManualEpisodeChange) {
      _showControlsOnNextPlay = true;
    }
  }

  bool _consumeShowControlsOnNextPlay() {
    final showControls = _showControlsOnNextPlay;
    _showControlsOnNextPlay = false;
    return showControls;
  }

  /// 底层播放：申请音频焦点 + 启动播放，不含 UI 副作用
  Future<void> _rawPlay() async {
    _playbackRecovery.stop();
    _playbackRequested = true;
    await _videoPlayerController?.play();
    audioSessionHandler?.setActive(true);
    playerStatus = PlayerStatus.playing;
    _startPlaybackRecovery();
  }

  /// 播放视频
  Future<void> play({
    bool repeat = false,
    bool hideControls = true,
    bool userInitiated = false,
  }) async {
    if (_playerCount == 0) return;
    // 播放时自动隐藏控制条
    final showControlsOnNextPlay = _consumeShowControlsOnNextPlay();
    if (showControlsOnNextPlay) {
      controls = true;
    } else if (hideControls) {
      controls = false;
    }
    // repeat为true，将从头播放
    if (repeat) {
      await seekTo(Duration.zero);
    }

    await _rawPlay();
  }

  /// 暂停播放
  Future<void> pause({bool notify = true, bool isInterrupt = false}) async {
    _playbackRequested = false;
    _playbackRecovery.stop();
    await _videoPlayerController?.pause();
    playerStatus = .paused;

    // 主动暂停时让出音频焦点
    if (!isInterrupt) {
      audioSessionHandler?.setActive(false);
    }
  }

  bool tripling = false;

  /// 隐藏控制条
  void hideTaskControls() {
    _timer?.cancel();
    _timer = Timer(showControlDuration, () {
      if (!isSeeking.value && !tripling && !showDesktopProgressFeedback.value) {
        controls = false;
      }
      _timer = null;
    });
  }

  void onSeekStart(int seekFrom) {
    _playbackRecovery.stop();
    seekPosition.value = seekFrom;
    isSeeking.value = true;
  }

  void onSeekEnd() {
    if (showSeekPreview) {
      showPreview.value = false;
    }
    hasToasted = false;
    isSeeking.value = false;
    _startPlaybackRecovery();
    if (PlatformUtils.isDesktop) {
      requireDesktopProgressHoverReenter = _desktopProgressPointerInside;
      hideDesktopProgressPreview();
    }
    hideTaskControls();
  }

  final RxBool volumeIndicator = false.obs;
  Timer? volumeTimer;
  bool volumeInterceptEventStream = false;

  double get maxVolume => PlatformUtils.isDesktop
      ? Pref.maxVolume
      : (Pref.enableAppVolume && Pref.enableVolumeBoost ? 2.0 : 1.0);

  // 音量增强二次确认：是否已解锁突破 100%（松手后重置）
  bool volumeBoostUnlocked = false;

  // 手势滑动时的音量上限：未解锁时最大 1.0，解锁后最大 2.0
  double get gestureVolumeMax {
    if (Pref.enableAppVolume && Pref.enableVolumeBoost) {
      return volumeBoostUnlocked ? 2.0 : 1.0;
    }
    return maxVolume;
  }

  // 松手时重置解锁状态
  void onVolumeGestureEnd() {
    if (Pref.enableAppVolume && Pref.enableVolumeBoost) {
      volumeBoostUnlocked = false;
    }
  }

  Future<void> setVolume(double volume, {bool showIndicator = true}) async {
    if (this.volume.value != volume) {
      this.volume.value = volume;
      try {
        if (PlatformUtils.isDesktop) {
          await setVolumeCapped(
            _videoPlayerController,
            volume,
            reapplyFilters: applyAudioNormalization,
          );
        } else {
          // 移动平台：根据设置选择音量控制方式
          if (Pref.enableAppVolume) {
            // 应用内音量模式：使用 media_kit 控制应用内音量
            await setVolumeCapped(
              _videoPlayerController,
              volume,
              reapplyFilters: applyAudioNormalization,
            );
          } else {
            // 默认模式：控制系统音量
            FlutterVolumeController.updateShowSystemUI(false);
            await FlutterVolumeController.setVolume(volume);
          }
        }
      } catch (err) {
        if (kDebugMode) debugPrint(err.toString());
      }
    }
    if (showIndicator) {
      volumeIndicator.value = true;
    }
    volumeInterceptEventStream = true;
    volumeTimer?.cancel();
    volumeTimer = Timer(const Duration(milliseconds: 200), () {
      volumeIndicator.value = false;
      volumeInterceptEventStream = false;
      if (PlatformUtils.isDesktop) {
        setting.put(SettingBoxKey.desktopVolume, volume.toPrecision(3));
      } else if (Pref.enableAppVolume) {
        // 移动平台应用内音量模式：保存音量到持久化存储
        // duck 期间不保存，避免保存临时的减半音量
        if (!_isDucked) {
          Pref.appVolume = volume;
        }
      }
    });
  }

  /// 处理应用内音量设置变更
  Future<void> onAppVolumeSettingChanged() async {
    if (!PlatformUtils.isMobile) return;

    // 如果播放器未初始化，直接返回（设置已保存，下次播放器初始化时生效）
    if (_videoPlayerController == null) return;

    if (Pref.enableAppVolume) {
      // 切换到应用内音量模式
      // 获取当前系统音量
      final currentSystemVolume =
          (await FlutterVolumeController.getVolume()) ?? 1.0;
      systemVolume.value = currentSystemVolume;

      final appVolume = (Pref.playerVolume / 100)
          .clamp(0.0, maxVolume)
          .toDouble();
      volume.value = appVolume;
      Pref.appVolume = appVolume;
      volumeBoostUnlocked = false;

      // 关闭上游固定增益，避免和应用内音量叠加
      await setVolumeCapped(
        _videoPlayerController,
        appVolume,
        reapplyFilters: applyAudioNormalization,
      );

      // 显示提示
      SmartDialog.showToast('已切换到应用内音量模式');
    } else {
      // 切换到同步系统音量模式
      // 恢复上游播放器音量设置，并按增益折算系统音量
      final currentSystemVolume =
          (await FlutterVolumeController.getVolume()) ?? 1.0;
      final playerGain = max(Pref.playerVolume / 100, 0.01);
      final newSystemVolume = (currentSystemVolume * volume.value / playerGain)
          .clamp(0.0, 1.0)
          .toDouble();

      await FlutterVolumeController.updateShowSystemUI(false);
      await FlutterVolumeController.setVolume(newSystemVolume);
      await setVolumeCapped(
        _videoPlayerController,
        Pref.playerVolume / 100,
        reapplyFilters: applyAudioNormalization,
      );
      volumeBoostUnlocked = false;

      // 更新状态
      systemVolume.value = newSystemVolume;
      volume.value = newSystemVolume;

      SmartDialog.showToast('已切换到同步系统音量模式');
    }
  }

  /// duck 事件处理（由 audio_session.dart 调用）
  Future<void> handleDuck(bool begin) async {
    if (!PlatformUtils.isMobile) return;

    if (Pref.enableAppVolume) {
      // 应用内音量模式：使用临时音量，不影响持久化值
      if (begin) {
        if (_isDucked) return;
        _isDucked = true;
        _preDuckVolume = volume.value;
        volume.value = volume.value * 0.5;
        await setVolumeCapped(
          _videoPlayerController,
          volume.value,
          reapplyFilters: applyAudioNormalization,
        );
      } else {
        if (!_isDucked) return;
        _isDucked = false;
        volume.value = _preDuckVolume;
        await setVolumeCapped(
          _videoPlayerController,
          volume.value,
          reapplyFilters: applyAudioNormalization,
        );
      }
    }
    // 同步模式：使用原有逻辑，直接调用 setVolume 即可
  }

  /// Toggle Change the videofit accordingly
  void toggleVideoFit(VideoFitType value) {
    _prefFit = videoFit.value = value;
    video.put(VideoBoxKey.cacheVideoFit, value.index);
  }

  /// 读取fit
  var _prefFit = VideoFitType.values[Pref.cacheVideoFit];
  void _initVideoFit() {
    if (_prefFit == .fill && _isVertical) {
      videoFit.value = .contain;
    } else {
      videoFit.value = _prefFit;
    }
  }

  /// 设置后台播放
  void setBackgroundPlay(bool val) {
    videoPlayerServiceHandler?.enableBackgroundPlay = val;
    if (!tempPlayerConf) {
      setting.put(SettingBoxKey.enableBackgroundPlay, val);
    }
  }

  set controls(bool visible) {
    if (!visible && PlatformUtils.isDesktop) {
      hideDesktopProgressPreview();
    }
    showControls.value = visible;
    _timer?.cancel();
    if (visible) {
      hideTaskControls();
    }
  }

  Timer? longPressTimer;
  void cancelLongPressTimer() {
    longPressTimer?.cancel();
    longPressTimer = null;
  }

  /// 设置长按倍速状态 live模式下禁用
  Future<void> setLongPressStatus(bool val, {bool isCancel = false}) async {
    if (isLive) {
      return;
    }
    if (controlsLock.value) {
      return;
    }
    if (longPressStatus.value == val) {
      return;
    }
    if (val) {
      if (playerStatus.isPlaying) {
        _speedLockArmed = false;
        _cancelSpeedLockHintTimer();
        longPressStatus.value = val;
        HapticFeedback.lightImpact();
        if (speedLocked) {
          // 锁定态：速度已固化为锁定值，不得再调速——setPlaybackSpeed 会
          // 覆盖 lastPlaybackSpeed（锁定前速度），动态倍速下还会二次翻倍
          speedLockHint.value = SpeedLockHint.swipeDownToUnlock;
        } else {
          await setPlaybackSpeed(
            enableAutoLongPressSpeed ? playbackSpeed * 2 : longPressSpeed,
          );
          if (longPressStatus.value && Pref.enableLongPressSpeedLock) {
            speedLockHint.value = SpeedLockHint.swipeUpToLock;
          } else if (longPressStatus.value) {
            speedLockHint.value = SpeedLockHint.none;
          }
        }
      }
    } else {
      // 预备态在松手时提交；系统打断（cancel）一律不提交
      final bool commit =
          _speedLockArmed &&
          !isCancel &&
          (speedLocked || Pref.enableLongPressSpeedLock);
      _speedLockArmed = false;
      longPressStatus.value = val;
      if (speedLocked) {
        if (commit) {
          speedLocked = false;
          HapticFeedback.mediumImpact();
          await setPlaybackSpeed(lastPlaybackSpeed);
          _showTransientSpeedLockHint(SpeedLockHint.unlockedConfirm);
        } else {
          speedLockHint.value = SpeedLockHint.none;
        }
      } else {
        if (commit) {
          speedLocked = true;
          HapticFeedback.mediumImpact();
          _showTransientSpeedLockHint(SpeedLockHint.lockedConfirm);
        } else {
          speedLockHint.value = SpeedLockHint.none;
          await setPlaybackSpeed(lastPlaybackSpeed);
        }
      }
    }
  }

  // 长按倍速锁定：预备阈值 = 播放器实高 × 比例，clamp 到人体工学区间。
  // 比例由实测锚点反推（横屏半屏 48/231≈0.21、横屏全屏 96/411≈0.23），
  // 下限保小窗/小播放器手感，上限≈2.7cm 为拇指第一指节舒适推程封顶
  static const double _speedLockThresholdRatio = 0.22;
  static const double _speedLockThresholdMin = 48;
  static const double _speedLockThresholdMax = 112;
  static const double _speedLockHysteresis = 10;

  /// 长按中手指移动，dy 为相对长按起点的纵向偏移（上滑为负），
  /// [playerHeight] 为播放器组件实高（决定阈值）。
  /// 越线进入预备态、滑回取消预备，均可反复，提交只发生在松手
  void onLongPressMove(double dy, double playerHeight) {
    if (!longPressStatus.value ||
        (!speedLocked && !Pref.enableLongPressSpeedLock)) {
      return;
    }
    final double threshold = clampDouble(
      playerHeight * _speedLockThresholdRatio,
      _speedLockThresholdMin,
      _speedLockThresholdMax,
    );
    if (speedLocked) {
      // 下滑预备退出
      if (!_speedLockArmed && dy >= threshold) {
        _speedLockArmed = true;
        HapticFeedback.lightImpact();
        speedLockHint.value = SpeedLockHint.releaseToUnlock;
      } else if (_speedLockArmed && dy <= threshold - _speedLockHysteresis) {
        _speedLockArmed = false;
        HapticFeedback.lightImpact();
        speedLockHint.value = SpeedLockHint.swipeDownToUnlock;
      }
    } else {
      // 上滑预备锁定
      if (!_speedLockArmed && dy <= -threshold) {
        _speedLockArmed = true;
        HapticFeedback.lightImpact();
        speedLockHint.value = SpeedLockHint.releaseToLock;
      } else if (_speedLockArmed && dy >= -(threshold - _speedLockHysteresis)) {
        _speedLockArmed = false;
        HapticFeedback.lightImpact();
        speedLockHint.value = SpeedLockHint.swipeUpToLock;
      }
    }
  }

  /// 手动调速（倍速菜单/快捷键）：锁定态下先解除锁定再应用所选速度
  Future<void> setManualPlaybackSpeed(double speed) async {
    if (speedLocked) {
      await releaseSpeedLock(restoreSpeed: false);
    }
    await setPlaybackSpeed(speed);
  }

  /// 结束长按及倍速锁定；[restoreSpeed] 为 true 时恢复长按前速度
  Future<void> releaseSpeedLock({bool restoreSpeed = true}) async {
    if (!speedLocked && !longPressStatus.value) {
      return;
    }
    longPressStatus.value = false;
    speedLocked = false;
    _speedLockArmed = false;
    _cancelSpeedLockHintTimer();
    speedLockHint.value = SpeedLockHint.none;
    if (restoreSpeed) {
      await setPlaybackSpeed(lastPlaybackSpeed);
    }
  }

  void _showTransientSpeedLockHint(SpeedLockHint hint) {
    speedLockHint.value = hint;
    _speedLockHintTimer?.cancel();
    _speedLockHintTimer = Timer(const Duration(seconds: 2), () {
      if (speedLockHint.value == hint) {
        speedLockHint.value = SpeedLockHint.none;
      }
    });
  }

  void _cancelSpeedLockHintTimer() {
    _speedLockHintTimer?.cancel();
    _speedLockHintTimer = null;
  }

  bool get isCompleted =>
      videoPlayerController!.state.completed ||
      durationInMilliseconds - positionInMilliseconds <= 50;

  // 双击播放、暂停
  Future<void> onDoubleTapCenter() async {
    if (!isLive && isCompleted) {
      await videoPlayerController!.seek(Duration.zero);
      await _rawPlay();
    } else if (videoPlayerController!.state.playing) {
      await pause();
    } else {
      await _rawPlay();
    }
  }

  final RxBool mountSeekBackwardButton = false.obs;
  final RxBool mountSeekForwardButton = false.obs;

  void onDoubleTapSeekBackward() {
    mountSeekBackwardButton.value = true;
  }

  void onDoubleTapSeekForward() {
    mountSeekForwardButton.value = true;
  }

  void onForward(Duration duration) {
    onForwardBackward(videoPlayerController!.state.position + duration);
  }

  void onBackward(Duration duration) {
    onForwardBackward(videoPlayerController!.state.position - duration);
  }

  void multiBackwardStart([_]) {
    isSeeking.value = true;
    seekPosition.value = max(0, seekPosition.value - fastForBackwardInSeconds);
  }

  void multiBackwardEnd() {
    if (isSeeking.value) {
      isSeeking.value = false;
      onForwardBackward(Duration(seconds: seekPosition.value));
    } else {
      onBackward(fastForBackwardDuration);
    }
  }

  void onForwardBackward(Duration duration) {
    seekTo(duration.clamp(Duration.zero, videoPlayerController!.state.duration))
        .whenComplete(play);
  }

  void doubleTapFuc(DoubleTapType type) {
    if (!enableQuickDouble) {
      onDoubleTapCenter();
      return;
    }
    switch (type) {
      case DoubleTapType.left:
        // 双击左边区域 👈
        onDoubleTapSeekBackward();
        break;
      case DoubleTapType.center:
        onDoubleTapCenter();
        break;
      case DoubleTapType.right:
        // 双击右边区域 👈
        onDoubleTapSeekForward();
        break;
    }
  }

  /// 关闭控制栏
  void onLockControl(bool val) {
    feedBack();
    controlsLock.value = val;
    if (val) {
      hideDesktopProgressPreview();
    }
    if (!val && showControls.value) {
      showControls.refresh();
    }
    controls = !val;
  }

  void _setFullScreen(bool val) {
    isFullScreen.value = val;
    updateSubtitleStyle();
    onFullScreenChanged?.call(val);
  }

  double screenRatio = 0.0;
  bool isManualFS = true;
  late final FullScreenMode mode = Pref.fullScreenMode;
  late final horizontalScreen = Pref.horizontalScreen;
  late final removeSafeArea = Pref.removeSafeArea;

  Future<void>? changeOrientation({
    required bool isVertical,
    DeviceOrientation? orientation,
  }) {
    if (orientation == null && (mode == .none || mode == .gravity)) {
      return null;
    }
    if (orientation == null &&
        (mode == .vertical ||
            (mode == .auto && isVertical) ||
            (mode == .ratio && (isVertical || screenRatio < kScreenRatio)))) {
      return portraitUpMode();
    } else {
      // https://github.com/flutter/flutter/issues/73651
      // https://github.com/flutter/flutter/issues/183708
      if (Platform.isAndroid) {
        if ((orientation ?? _orientation) == .landscapeRight) {
          return landscapeRightMode();
        } else {
          return landscapeLeftMode();
        }
      } else {
        if (orientation == .landscapeLeft) {
          return landscapeLeftMode();
        } else {
          return landscapeRightMode();
        }
      }
    }
  }

  /// 进入播放页时挂接「自动全屏延迟」：先待命，等视频加载完成并开始起播后
  /// 再开始倒计时，倒计时结束时尝试进入一次全屏；延迟期间 [setDataSource] 不立即全屏。
  /// 延迟为 0 或未开启自动全屏时不挂接，保持原立即全屏行为。
  void prepareAutoFullScreenOnEntry({bool Function()? isPageActive}) {
    cancelAutoFullScreenDelay();
    final seconds = Pref.autoEnterFullScreenDelaySeconds;
    if (!Pref.autoEnterFullScreen || seconds <= 0) return;
    _autoFullScreenDelay = AutoFullScreenDelay(
      delay: Duration(seconds: seconds),
      canEnter: () =>
          Pref.autoEnterFullScreen &&
          visible &&
          playerStatus.isPlaying &&
          !isPipMode &&
          !_isInInAppPip &&
          !isFullScreen.value &&
          (isPageActive?.call() ?? true),
      onEnter: () => triggerFullScreen(status: true),
    );
  }

  void cancelAutoFullScreenDelay() {
    _autoFullScreenDelay?.cancel();
    _autoFullScreenDelay = null;
    _autoFullScreenSourceOpened = false;
  }

  void _notifyAutoFullScreenSourceOpened() {
    if (_autoFullScreenDelay == null) return;
    _autoFullScreenSourceOpened = true;
    _tryStartAutoFullScreenDelayOnPlayback();
  }

  void _tryStartAutoFullScreenDelayOnPlayback() {
    final delay = _autoFullScreenDelay;
    if (delay == null || !delay.isPending || delay.isCountingDown) return;
    if (!_autoFullScreenSourceOpened) return;
    final player = _videoPlayerController;
    if (player == null) return;
    if (player.state.playing && !player.state.buffering) {
      delay.notifyVideoLoaded();
    }
  }

  @visibleForTesting
  void debugNotifyAutoFullScreenSourceOpened() =>
      _notifyAutoFullScreenSourceOpened();

  @visibleForTesting
  bool get debugAutoFullScreenDelayCountingDown =>
      _autoFullScreenDelay?.isCountingDown ?? false;

  @visibleForTesting
  bool get debugAutoFullScreenDelayPending =>
      _autoFullScreenDelay?.isPending ?? false;

  // 全屏
  bool _fsProcessing = false;
  Future<void> triggerFullScreen({
    bool status = true,
    bool inAppFullScreen = false,
    DeviceOrientation? orientation,
    bool isManualFS = true,
  }) async {
    if (isDesktopPip) return;
    if (isFullScreen.value == status) return;

    if (_fsProcessing) return;
    if (isManualFS) cancelAutoFullScreenDelay();
    _fsProcessing = true;
    this.isManualFS = isManualFS;
    try {
      if (status) {
        if (PlatformUtils.isMobile) {
          hideSystemBar();
          await changeOrientation(
            isVertical: isVertical,
            orientation: orientation,
          );
        } else {
          enterDesktopFullScreen(inAppFullScreen: inAppFullScreen);
        }
      } else {
        if (PlatformUtils.isMobile) {
          if (!removeSafeArea) {
            showSystemBar();
          }
          if (orientation == null && mode == .none) {
            return;
          }
          await resetScreenRotation();
        } else {
          exitDesktopFullScreen();
        }
      }
    } finally {
      _setFullScreen(status);
      _fsProcessing = false;
    }
  }

  void addPositionListener(ValueChanged<Duration> listener) {
    if (_playerCount == 0) return;
    _positionListeners.add(listener);
  }

  void removePositionListener(ValueChanged<Duration> listener) =>
      _positionListeners.remove(listener);

  void addStatusLister(ValueChanged<PlayerStatus> listener) {
    if (_playerCount == 0) return;
    _statusListeners.add(listener);
  }

  void removeStatusLister(ValueChanged<PlayerStatus> listener) =>
      _statusListeners.remove(listener);

  // 记录播放记录
  Future<void>? makeHeartBeat(
    int progress, {
    HeartBeatType type = .playing,
    bool isManual = false,
    dynamic aid,
    dynamic bvid,
    dynamic cid,
    dynamic epid,
    dynamic seasonId,
    dynamic pgcType,
    VideoType? videoType,
  }) {
    if (!isManual && dataStatus.value != DataStatus.loaded) {
      return null;
    }
    if (isLive ||
        !enableHeart ||
        progress == 0 ||
        (playerStatus.isPaused && !isManual)) {
      return null;
    }

    Future<void> send() {
      return VideoHttp.heartBeat(
        aid: aid ?? _aid,
        bvid: bvid ?? _bvid,
        cid: cid ?? this.cid,
        progress: progress,
        epid: epid ?? _epid,
        seasonId: seasonId ?? _seasonId,
        subType: pgcType ?? _pgcType,
        videoType: videoType ?? _videoType,
      );
    }

    switch (type) {
      case .playing:
        if (progress - _heartDuration >= 5) {
          _heartDuration = progress;
          return send();
        }
      case .status:
        if (progress - _heartDuration >= 2) {
          _heartDuration = progress;
          return send();
        }
      case .completed:
        if (playerStatus.isCompleted &&
            (durationInMilliseconds - positionInMilliseconds) <= 1000) {
          progress = -1;
        }
        return send();
    }
    return null;
  }

  void setPlayRepeat(PlayRepeat type) {
    playRepeat = type;
    if (!tempPlayerConf) video.put(VideoBoxKey.playRepeat, type.index);
  }

  void putSubtitleSettings() {
    setting.putAllNE({
      SettingBoxKey.subtitleFontScale: subtitleFontScale,
      SettingBoxKey.subtitleFontScaleFS: subtitleFontScaleFS,
      SettingBoxKey.subtitlePaddingH: subtitlePaddingH,
      SettingBoxKey.subtitlePaddingB: subtitlePaddingB,
      SettingBoxKey.subtitleBgOpacity: subtitleBgOpacity,
      SettingBoxKey.subtitleStrokeWidth: subtitleStrokeWidth,
      SettingBoxKey.subtitleFontWeight: subtitleFontWeight,
      SettingBoxKey.subtitleSecondaryFontScale: subtitleSecondaryFontScale,
      SettingBoxKey.subtitleSecondaryFontScaleFS: subtitleSecondaryFontScaleFS,
      SettingBoxKey.subtitleSecondaryBgOpacity: subtitleSecondaryBgOpacity,
      SettingBoxKey.subtitleSecondaryStrokeWidth: subtitleSecondaryStrokeWidth,
      SettingBoxKey.subtitleSecondaryFontWeight: subtitleSecondaryFontWeight,
      SettingBoxKey.subtitleSecondarySpacing: subtitleSecondarySpacing,
    });
  }

  bool _isCloseAll = false;
  bool get isCloseAll => _isCloseAll;

  Future<void>? resetScreenRotation() {
    if (horizontalScreen) {
      return fullMode();
    } else {
      return portraitUpMode();
    }
  }

  void onCloseAll() {
    _isCloseAll = true;
    if (PlatformUtils.isDesktop) exitDesktopFullScreen();
    dispose();
    Get.until((route) => route.isFirst);
  }

  // ──────────────────────────────────────────────
  // 后台自动只听音频 — 状态机
  // ──────────────────────────────────────────────

  /// 手动听视频/仅播放音频标记，由三点菜单或直播按钮调用
  void markManualOnlyPlayAudio(bool enabled) {
    _interruptAutoAudioRestore();
    if (enabled) {
      _cancelAutoAudioOnlyTimer();
      _autoAudioState = AutoAudioOnlyState.manualAudioOnly;
    } else {
      if (_autoAudioState == AutoAudioOnlyState.manualAudioOnly ||
          _autoAudioState == AutoAudioOnlyState.autoAudioOnly) {
        _autoAudioState = AutoAudioOnlyState.idle;
      }
    }
  }

  /// 设置项变更时调用
  void onAutoAudioOnlySettingChanged() {
    if (!Pref.autoAudioOnlyInBackground || !continuePlayInBackground.value) {
      if (_autoAudioState == AutoAudioOnlyState.arm ||
          _autoAudioState == AutoAudioOnlyState.pipHold) {
        _cancelAutoAudioOnlyTimer();
        _autoAudioState = AutoAudioOnlyState.idle;
      } else if (_autoAudioState == AutoAudioOnlyState.autoAudioOnly) {
        _cancelAutoAudioOnlyTimer();
        unawaited(restoreFromAutoAudioOnly());
      }
    }
  }

  void _cancelAutoAudioOnlyTimer() {
    _autoAudioOnlyTimer?.cancel();
    _autoAudioOnlyTimer = null;
  }

  /// 自动只听准入检查
  bool _canEnterAutoAudioOnly() {
    if (!PlatformUtils.isMobile) return false;
    if (!Pref.autoAudioOnlyInBackground) return false;
    if (!continuePlayInBackground.value) return false;
    if (_videoPlayerController == null) return false;
    if (!playerStatus.isPlaying) return false;
    if (isPipMode) return false;
    if (_autoAudioState == AutoAudioOnlyState.manualAudioOnly) return false;
    if (_autoAudioState == AutoAudioOnlyState.autoAudioOnly) return false;
    if (Get.currentRoute == '/audio') return false;
    // 点播有独立音轨才可切；直播没有音轨限制
    if (!isLive && !_hasIndependentAudioTrack) return false;
    return true;
  }

  bool get _hasIndependentAudioTrack {
    if (dataSource is FileSource) {
      return !(dataSource as FileSource).isMp4;
    }
    return dataSource.audioSource?.isNotEmpty == true;
  }

  /// 后台 10 秒到点，切到只听
  Future<void> applyAutoAudioOnly() async {
    if (!_canEnterAutoAudioOnly()) {
      _autoAudioState = AutoAudioOnlyState.idle;
      return;
    }

    onlyPlayAudio.value = true;

    if (isLive) {
      // 直播：重拉 only_audio=1
      _autoAudioState = AutoAudioOnlyState.autoAudioOnly;
      await onNeedsPlayerInit?.call();
    } else {
      // 点播：通过 media_kit 的轨道 API 关闭当前视频输出。
      try {
        await _videoPlayerController?.setVideoTrack(VideoTrack.no());
      } catch (_) {
        onlyPlayAudio.value = false;
        _autoAudioState = AutoAudioOnlyState.idle;
        return;
      }
      _audioReopened = false;
      _autoAudioState = AutoAudioOnlyState.autoAudioOnly;
    }
  }

  /// 回到前台，恢复画面
  Future<void> restoreFromAutoAudioOnly() async {
    if (_autoAudioState != AutoAudioOnlyState.autoAudioOnly) return;
    if (_autoAudioRestoreInProgress) return;

    _cancelAutoAudioOnlyTimer();
    _autoAudioRestoreInProgress = true;
    final restoreGeneration = ++_autoAudioRestoreGeneration;
    suppressBufferingIndicator.value = !isLive && !_audioReopened;

    try {
      // 直播，以及自动只听期间已经重开过纯音频 Media 的点播，
      // 都没有可供 vid=auto 复用的视频输入，直接走页面级恢复。
      if (isLive || _audioReopened) {
        await _fullRestore();
        return;
      }

      final player = _videoPlayerController;
      if (player == null || player.current.isEmpty) {
        await _fullRestore();
        return;
      }

      onlyPlayAudio.value = false;

      // 第一层：在当前 EDL Media 上重新选择视频轨，不重开 Media。
      try {
        await player.setVideoTrack(VideoTrack.auto());
      } catch (_) {
        await _fullRestore();
        return;
      }
      applyVideoPictureParameters();
      applyAudioNormalization(player);

      final restoredByTrackSwitch = await _waitForVideoOutput(
        restoreGeneration,
        checkCurrentState: false,
      );
      if (!_isAutoAudioRestoreCurrent(restoreGeneration)) {
        return;
      }

      if (restoredByTrackSwitch) {
        _completeAutoAudioRestore();
        return;
      }

      if (!_canUseAutoAudioRestoreFallback(player)) {
        _completeAutoAudioRestore();
        return;
      }

      // 第二层：当前 EDL 仍可复用时，只重开这一个 Media。
      if (await _reopenCurrentMedia(restoreGeneration)) {
        _completeAutoAudioRestore();
        return;
      }

      if (_isAutoAudioRestoreCurrent(restoreGeneration) &&
          _canUseAutoAudioRestoreFallback(player)) {
        // 第三层：当前 Media 也无法恢复时，交给页面重新初始化资源。
        await _fullRestore();
      } else if (_isAutoAudioRestoreCurrent(restoreGeneration)) {
        _completeAutoAudioRestore();
      }
    } finally {
      if (restoreGeneration == _autoAudioRestoreGeneration) {
        _autoAudioRestoreInProgress = false;
        suppressBufferingIndicator.value = false;
      }
    }
  }

  /// 等待当前 Media 恢复真实视频输出。
  Future<bool> _waitForVideoOutput(
    int restoreGeneration, {
    bool checkCurrentState = true,
  }) {
    final player = _videoPlayerController;
    if (player == null) return Future.value(false);
    if (checkCurrentState && _hasVideoOutput(player)) {
      return Future.value(true);
    }

    final completer = _autoAudioRestoreCompleter = Completer<bool>();
    final subscription = player.stream.videoParams.listen((_) {
      if (!_isAutoAudioRestoreCurrent(restoreGeneration)) {
        _finishAutoAudioRestoreWait(false);
      } else if (_hasVideoOutput(player)) {
        _finishAutoAudioRestoreWait(true);
      }
    });
    _autoAudioRestoreSubscription = subscription;
    _autoAudioRestoreTimer = Timer(
      const Duration(seconds: 4),
      () => _finishAutoAudioRestoreWait(false),
    );
    return completer.future;
  }

  bool _hasVideoOutput(Player player) {
    final state = player.state;
    if (state.track.video.id == 'no') return false;
    final params = state.videoParams;
    final width = params.dw ?? params.w ?? 0;
    final height = params.dh ?? params.h ?? 0;
    return width > 0 && height > 0;
  }

  bool _canUseAutoAudioRestoreFallback(Player player) =>
      playerStatus.isPlaying || player.state.buffering;

  bool _isAutoAudioRestoreCurrent(int restoreGeneration) =>
      restoreGeneration == _autoAudioRestoreGeneration &&
      _autoAudioState == AutoAudioOnlyState.autoAudioOnly &&
      _lastAppLifecycleState != AppLifecycleState.hidden &&
      _lastAppLifecycleState != AppLifecycleState.paused &&
      _lastAppLifecycleState != AppLifecycleState.detached &&
      !isPipMode;

  void _completeAutoAudioRestore() {
    _autoAudioState = AutoAudioOnlyState.idle;
    _audioReopened = false;
  }

  void _finishAutoAudioRestoreWait(bool result) {
    final completer = _autoAudioRestoreCompleter;
    if (completer == null || completer.isCompleted) return;
    _autoAudioRestoreTimer?.cancel();
    _autoAudioRestoreTimer = null;
    unawaited(_autoAudioRestoreSubscription?.cancel());
    _autoAudioRestoreSubscription = null;
    _autoAudioRestoreCompleter = null;
    completer.complete(result);
  }

  void _interruptAutoAudioRestore() {
    if (!_autoAudioRestoreInProgress && _autoAudioRestoreCompleter == null) {
      return;
    }
    _autoAudioRestoreGeneration++;
    _autoAudioRestoreInProgress = false;
    suppressBufferingIndicator.value = false;
    _finishAutoAudioRestoreWait(false);
  }

  /// 第二层：重开当前 Media，避免立即进入页面级 playerInit 的加载状态。
  Future<bool> _reopenCurrentMedia(int restoreGeneration) async {
    final player = _videoPlayerController;
    if (player == null || player.current.isEmpty) return false;
    if (!_isAutoAudioRestoreCurrent(restoreGeneration)) return false;

    try {
      final shouldResumePlayback = player.state.playing;
      await player.open(
        player.current.last.copyWith(start: player.state.position),
        play: shouldResumePlayback,
      );
      applyVideoPictureParameters(player);
      applyAudioNormalization(player);
    } catch (_) {
      return false;
    }

    if (!_isAutoAudioRestoreCurrent(restoreGeneration)) return false;
    return _waitForVideoOutput(restoreGeneration);
  }

  /// 第三层：点播 playerInit，直播 queryLiveUrl。
  Future<void> _fullRestore() async {
    suppressBufferingIndicator.value = false;
    onlyPlayAudio.value = false;
    _completeAutoAudioRestore();
    await onNeedsPlayerInit?.call();
  }

  /// 生命周期变化 — 由 view 转发
  void handleAutoAudioOnlyLifecycle(AppLifecycleState state) {
    _lastAppLifecycleState = state;

    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        _cancelAutoAudioOnlyTimer();
        if (_autoAudioRestoreInProgress) {
          _interruptAutoAudioRestore();
        }
        // 已在只听/手动听视频时，保持状态不退出
        if (_autoAudioState == AutoAudioOnlyState.autoAudioOnly ||
            _autoAudioState == AutoAudioOnlyState.manualAudioOnly) {
          break;
        }
        if (isPipMode) {
          _autoAudioState = AutoAudioOnlyState.pipHold;
        } else if (_canEnterAutoAudioOnly()) {
          _autoAudioOnlyTimer = Timer(
            const Duration(seconds: 10),
            applyAutoAudioOnly,
          );
          _autoAudioState = AutoAudioOnlyState.arm;
        }
        break;
      case AppLifecycleState.resumed:
        _cancelAutoAudioOnlyTimer();
        if (_autoAudioState == AutoAudioOnlyState.autoAudioOnly) {
          if (!_autoAudioRestoreInProgress) {
            unawaited(restoreFromAutoAudioOnly());
          }
        } else if (_autoAudioState == AutoAudioOnlyState.arm ||
            _autoAudioState == AutoAudioOnlyState.pipHold) {
          _autoAudioState = AutoAudioOnlyState.idle;
        }
        // manualAudioOnly / pipHold / arm / idle：保持状态不重置
        break;
      case AppLifecycleState.inactive:
        // 过渡状态，忽略
        break;
      case AppLifecycleState.detached:
        _cancelAutoAudioOnlyTimer();
        _interruptAutoAudioRestore();
        break;
    }
  }

  /// 系统 PiP 变化时由 onPipChanged 调用
  void handleAutoAudioOnlyPipChanged(bool isInPip) {
    if (isInPip) {
      _cancelAutoAudioOnlyTimer();
      if (_autoAudioRestoreInProgress) {
        _interruptAutoAudioRestore();
      }
      if (_autoAudioState == AutoAudioOnlyState.arm) {
        _autoAudioState = AutoAudioOnlyState.pipHold;
      }
    } else {
      // PiP 关闭
      _cancelAutoAudioOnlyTimer();
      if (_lastAppLifecycleState == AppLifecycleState.resumed) {
        if (_autoAudioState == AutoAudioOnlyState.autoAudioOnly) {
          unawaited(restoreFromAutoAudioOnly());
        } else if (_autoAudioState == AutoAudioOnlyState.arm ||
            _autoAudioState == AutoAudioOnlyState.pipHold) {
          _autoAudioState = AutoAudioOnlyState.idle;
        }
        // manualAudioOnly 保持不动
      } else {
        // 仍在后台：仅当不在只听/手动听时重新 arm
        if (_autoAudioState == AutoAudioOnlyState.autoAudioOnly ||
            _autoAudioState == AutoAudioOnlyState.manualAudioOnly) {
          return;
        }
        _autoAudioState = AutoAudioOnlyState.arm;
        _autoAudioOnlyTimer = Timer(
          const Duration(seconds: 10),
          applyAutoAudioOnly,
        );
      }
    }
  }

  void dispose() {
    cancelAutoFullScreenDelay();
    _cancelAutoAudioOnlyTimer();
    _interruptAutoAudioRestore();
    _autoAudioState = AutoAudioOnlyState.idle;
    _audioReopened = false;
    _lastAppLifecycleState = null;
    // 每次减1，最后销毁
    resetScreenRotation();
    cancelLongPressTimer();
    _cancelSpeedLockHintTimer();
    speedLocked = false;
    _speedLockArmed = false;
    speedLockHint.value = SpeedLockHint.none;
    if (!_isCloseAll && _playerCount > 1) {
      _playerCount -= 1;
      _heartDuration = 0;
      return;
    }

    _playbackRecovery.stop();
    _playerCount = 0;
    if (removeSafeArea) {
      showSystemBar();
    }
    danmakuController = null;
    danmakuMaskPath.value = null;
    _stopOrientationListener();
    _disableAutoEnterPip();
    setPlayCallBack(null);
    dmState.clear();
    hideDesktopProgressPreview();
    if (showSeekPreview) {
      _clearPreview();
    }
    if (Platform.isAndroid) {
      AndroidHelper$ToDart.onUserLeaveHint = null;
    } else if (Platform.isIOS) {
      IOSPipHelper.dispose();
    }
    _timer?.cancel();
    persistVideoPictureSettings();
    persistLoudnessSettings();
    // _position.close();
    // _playerEventSubs?.cancel();
    // _sliderPosition.close();
    // _sliderTempPosition.close();
    // _isSliderMoving.close();
    // _duration.close();
    // _buffered.close();
    // _showControls.close();
    // _controlsLock.close();

    // playerStatus.close();
    // dataStatus.close();

    if (PlatformUtils.isDesktop && isAlwaysOnTop.value) {
      WindowController.instance.window?.isAlwaysOnTop = false;
    }

    _removeListeners();
    _positionListeners.clear();
    _statusListeners.clear();
    _stopWakeLockTimer();
    WakelockPlus.disable();
    if (kDebugMode) {
      debugPrint('dispose player');
    }
    _videoPlayerController?.dispose();
    _videoPlayerController = null;
    _videoController = null;
    _activeVideoContextKey = null;
    danmakuMaskPath.dispose();
    _instance = null;
    videoPlayerServiceHandler?.clear();
  }

  static void updatePlayCount() {
    if (_instance?._playerCount == 1) {
      _instance?.dispose();
    } else {
      _instance?._playerCount -= 1;
    }
  }

  void setContinuePlayInBackground() {
    continuePlayInBackground.toggle();
    if (!tempPlayerConf) {
      setting.put(
        SettingBoxKey.continuePlayInBackground,
        continuePlayInBackground.value,
      );
    }
    // 关掉后台播放时，停止自动只听状态机
    if (!continuePlayInBackground.value) {
      onAutoAudioOnlySettingChanged();
    }
  }

  late final Map<String, ui.Image?> previewCache = {};
  LoadingState<VideoShotData>? videoShot;
  late final RxBool showPreview = false.obs;
  late final showSeekPreview = Pref.showSeekPreview;

  /// 上游 seek 结束/暂停等入口统一调用；预览关闭时不做任何事。
  void hidePreviewIfNeeded() {
    if (showSeekPreview) {
      showPreview.value = false;
    }
  }

  late final previewIndex = RxnInt();
  final RxBool showDesktopProgressFeedback = false.obs;
  final Rx<double?> desktopProgressHoverValue = Rx<double?>(null);
  final Rx<double?> desktopProgressPreviewValue = Rx<double?>(null);
  final RxInt progressPreviewSeconds = 0.obs;
  final RxInt desktopProgressPreviewLayoutVersion = 0.obs;
  bool _desktopProgressPointerInside = false;
  bool requireDesktopProgressHoverReenter = false;

  bool get _canUseSeekPreview =>
      !isFileSource && showSeekPreview && cid != null;

  void refreshDesktopProgressPreviewLayout() {
    desktopProgressPreviewLayoutVersion.value++;
  }

  double _progressValueFromDuration(Duration value) {
    if (durationInMilliseconds <= 0) {
      return 0.0;
    }
    return (value.inMilliseconds / durationInMilliseconds).clamp(0.0, 1.0);
  }

  void _setDesktopProgressPreviewState(Duration value) {
    final progressValue = _progressValueFromDuration(value);
    progressPreviewSeconds.value = value.inSeconds;
    desktopProgressHoverValue.value = progressValue;
    desktopProgressPreviewValue.value = progressValue;
  }

  void updateDesktopProgressPreviewFromDrag(Duration value) {
    if (!PlatformUtils.isDesktop) {
      return;
    }
    _setDesktopProgressPreviewState(value);
    showDesktopProgressFeedback.value = true;
    if (!isFileSource && showSeekPreview) {
      updatePreviewIndex(value.inSeconds);
    }
  }

  void onDesktopProgressDragStart(Duration value) {
    _desktopProgressPointerInside = true;
    requireDesktopProgressHoverReenter = false;
    updateDesktopProgressPreviewFromDrag(value);
  }

  void onDesktopProgressHoverStart(Duration value) {
    _desktopProgressPointerInside = true;
    if (controlsLock.value || isSeeking.value) {
      return;
    }
    if (requireDesktopProgressHoverReenter) {
      return;
    }
    _setDesktopProgressPreviewState(value);
    showDesktopProgressFeedback.value = true;
    if (!isFileSource && showSeekPreview) {
      updatePreviewIndex(value.inSeconds);
    }
  }

  void onDesktopProgressHoverUpdate(Duration value) {
    _desktopProgressPointerInside = true;
    if (controlsLock.value || isSeeking.value) {
      return;
    }
    if (requireDesktopProgressHoverReenter) {
      return;
    }
    _setDesktopProgressPreviewState(value);
    showDesktopProgressFeedback.value = true;
    if (!isFileSource && showSeekPreview) {
      updatePreviewIndex(value.inSeconds);
    }
  }

  void onDesktopProgressHoverEnd() {
    _desktopProgressPointerInside = false;
    requireDesktopProgressHoverReenter = false;
    if (!isSeeking.value) {
      hideDesktopProgressPreview();
      hideTaskControls();
    }
  }

  void hideDesktopProgressPreview() {
    showDesktopProgressFeedback.value = false;
    desktopProgressHoverValue.value = null;
    desktopProgressPreviewValue.value = null;
    if (showSeekPreview) {
      showPreview.value = false;
    }
  }

  void _setPreviewIndexFromShot(int seconds) {
    final shot = videoShot;
    if (shot case Success(:final response)) {
      previewIndex.value = max(
        0,
        (response.index.where((item) => item <= seconds).length - 2),
      );
    }
  }

  Future<void> ensureVideoShot() async {
    if (!_canUseSeekPreview) {
      return;
    }
    if (videoShot is Loading) {
      return;
    }
    if (videoShot case Success()) {
      return;
    }

    final requestBvid = bvid;
    final requestCid = cid!;
    videoShot = LoadingState.loading();
    final response = await VideoHttp.videoshot(
      bvid: requestBvid,
      cid: requestCid,
    );
    if (requestBvid != _bvid || requestCid != cid) {
      return;
    }

    videoShot = response;
    if (!showPreview.value) {
      return;
    }
    if (response case Success()) {
      _setPreviewIndexFromShot(progressPreviewSeconds.value);
    } else {
      showPreview.value = false;
      previewIndex.value = null;
    }
  }

  void updatePreviewIndex(int seconds) {
    if (!_canUseSeekPreview) {
      return;
    }
    showPreview.value = true;
    if (videoShot == null) {
      previewIndex.value = null;
      unawaited(ensureVideoShot());
      return;
    }
    if (videoShot is Loading) {
      previewIndex.value = null;
      return;
    }
    if (videoShot case Success()) {
      _setPreviewIndexFromShot(seconds);
    } else {
      showPreview.value = false;
      previewIndex.value = null;
    }
  }

  void _clearPreview() {
    showPreview.value = false;
    previewIndex.value = null;
    videoShot = null;
    for (final i in previewCache.values) {
      i?.dispose();
    }
    previewCache.clear();
  }

  /// 上游的 getVideoShot 与之并存的 ensureVideoShot（本 fork）：
  /// ensureVideoShot 会做 _canUseSeekPreview 守卫 + 迟到响应丢弃，
  /// 保留本 fork 版本，删除上游的简单版避免命名冲突。
  int _screenshotState = 0;
  Future<void> takeScreenshot() async {
    if (_screenshotState > 0) return;
    _screenshotState = 1;
    SmartDialog.showToast('截图中');
    final image = await videoPlayerController?.screenshot();
    if (image != null) {
      SmartDialog.showToast('点击弹窗或按 Enter 保存截图');
      await showDialog(
        context: Get.context!,
        requestFocus: true,
        builder: (context) {
          Future<void> save() async {
            if (_screenshotState > 1) return;
            _screenshotState = 2;
            final bytes = await image.toByteData(format: .png);
            if (bytes != null) {
              final time = DurationUtils.formatDuration(
                positionInMilliseconds / 1000,
              ).replaceAll(':', '-');
              ImageUtils.saveByteImg(
                bytes: bytes.buffer.asUint8List(),
                fileName: 'screenshot_${cid}_$time',
              );
            } else {
              SmartDialog.showToast('保存失败');
            }
            Get.back();
          }

          return Focus(
            autofocus: true,
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent) {
                final key = event.logicalKey;
                if (key == .keyS || key == .enter || key == .numpadEnter) {
                  save();
                  return .handled;
                }
              }
              return .ignored;
            },
            child: GestureDetector(
              onTap: save,
              child: Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: min(MediaQuery.widthOf(context) / 3, 350),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(
                          width: 5,
                          color: ColorScheme.of(context).surface,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: RawImage(image: image),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
      image.dispose();
    } else {
      SmartDialog.showToast('截图失败');
    }
    _screenshotState = 0;
  }

  void onPopInvokedWithResult(
    bool didPop,
    Object? result, {
    bool pauseOnPop = true,
  }) {
    if (didPop) {
      if (pauseOnPop && playerStatus.isPlaying) {
        pause();
      }

      setPlayCallBack(null);

      if (Platform.isAndroid && _playerCount <= 1) {
        _disableAutoEnterPip();
        if (!setSystemBrightness) {
          ScreenBrightnessPlatform.instance.resetApplicationScreenBrightness();
        }
      }

      return;
    }

    if (controlsLock.value) {
      onLockControl(false);
      return;
    }
    if (isDesktopPip) {
      exitDesktopPip();
      return;
    }
    if (isFullScreen.value) {
      triggerFullScreen(status: false);
      return;
    }
    Get.back();
  }
}
