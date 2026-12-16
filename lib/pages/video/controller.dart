import 'dart:async';
import 'dart:convert' show jsonDecode, utf8;
import 'dart:io';
import 'dart:math' show Random, min, max;
import 'dart:ui';

import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/common/widgets/progress_bar/segment_progress_bar.dart';
import 'package:PiliPlus/common/widgets/scaffold/mini_scaffold.dart';
import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pbenum.dart'
    show PlaylistSource;
import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart'
    show DanmakuElem;
import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/grpc/player_trial.dart';
import 'package:PiliPlus/utils/extension/media_query_compat.dart';
import 'package:PiliPlus/utils/official_trial_playback.dart';
import 'package:PiliPlus/utils/official_trial_quality.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/list_order.dart';
import 'package:PiliPlus/models/common/sponsor_block/action_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/source_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/download/download_playback.dart';
import 'package:PiliPlus/models_new/download/playback_meta.dart';
import 'package:PiliPlus/models_new/media_list/media_list.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/result.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart' as ugc;
import 'package:PiliPlus/models_new/video/video_pbp/data.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/models_new/video/video_play_info/data.dart';
import 'package:PiliPlus/models_new/video/video_stein_edgeinfo/data.dart';
import 'package:PiliPlus/pages/ai_chat/controller.dart';
import 'package:PiliPlus/pages/audio/view.dart';
import 'package:PiliPlus/pages/common/publish/publish_route.dart';
import 'package:PiliPlus/pages/danmaku/mask/controller.dart';
import 'package:PiliPlus/pages/search/widgets/search_text.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/pages/video/download_panel/view.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/medialist/view.dart';
import 'package:PiliPlus/pages/video/note/view.dart';
import 'package:PiliPlus/pages/video/post_panel/view.dart';
import 'package:PiliPlus/pages/video/send_danmaku/view.dart';
import 'package:PiliPlus/pages/video/widgets/header_control.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_layout.dart';
import 'package:PiliPlus/plugin/pl_player/models/heart_beat_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/services/download/download_library_service.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/services/pip_overlay_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/connectivity_utils.dart';
import 'package:PiliPlus/utils/danmaku_density_trend.dart';
import 'package:PiliPlus/utils/high_quality_playback.dart';
import 'package:PiliPlus/utils/extension/iterable_ext.dart';
import 'package:PiliPlus/utils/extension/nested_scroll_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/extension/size_ext.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/play_url_cache.dart';
import 'package:PiliPlus/utils/playback_resume.dart';
import 'package:PiliPlus/utils/playback_prefetch.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/reply_scheme_helper.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/subtitle_utils.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:collection/collection.dart';
import 'package:dio/dio.dart' show Options;
import 'package:extended_nested_scroll_view/extended_nested_scroll_view.dart'
    show ExtendedNestedScrollViewState;
import 'package:flutter/foundation.dart' show kDebugMode, compute;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' hide Subtitle;
import 'package:path/path.dart' as path;

typedef SubtitleData = ({bool isData, String id});
typedef _PlayInfoLoad = ({
  String bvid,
  int cid,
  Account account,
  Future<LoadingState<PlayInfoData>> result,
});
typedef _OfficialTrialPrefetch = ({
  int quality,
  bool Function() isCurrent,
  PlaybackPrefetch<OfficialTrialResult> request,
});

class VideoDetailController extends GetxController
    with GetTickerProviderStateMixin, BlockMixin {
  /// 路由传参
  late final Map args;
  late String bvid;
  late int aid;
  late final RxInt cid;
  int? epId;
  int? seasonId;
  int? pgcType;
  late final String heroTag;
  late final RxString cover;

  // 视频类型 默认投稿视频
  late final VideoType videoType;
  @override
  late final isUgc = videoType == VideoType.ugc;
  VideoType? _actualVideoType;
  late final ugcIntroCtr = Get.find<UgcIntroController>(tag: heroTag);
  late final pgcIntroCtr = Get.find<PgcIntroController>(tag: heroTag);

  // 页面来源 稍后再看 收藏夹
  late bool isPlayAll;
  late SourceType sourceType;
  late BiliDownloadEntryInfo entry;
  @override
  late bool isFileSource;
  late ListOrder _listOrder = ListOrder.asc;
  ListOrder get listOrder => _listOrder;
  static final _random = Random();
  List<int> _shuffledPages = [];
  int _shufflePageIdx = 0;
  late final RxList<MediaListItemModel> mediaList = <MediaListItemModel>[].obs;
  late String watchLaterTitle;

  // 是否正在进入应用内小窗
  bool isEnteringPip = false;

  // 三点菜单「应用内画中画」的触发入口，由视频页 State 绑定：
  // 小窗流程依赖页面的路由生命周期（pop 收起），controller 自身无法发起
  VoidCallback? onRequestInAppPip;

  // 当前挂着本 controller 一组 GlobalKey（videoPlayerKey/childKey/scrollKey/
  // listKey/headerCtrKey）的视频页 State。同一 controller 被两个驻栈页面共用时
  // （同视频复用、fromPip 展开），非 owner 页不挂这些 key，避免离屏旧页重建时
  // 把 element 抢回去。页面在 initState/didPopNext 认领，dispose 时若仍持有则释放
  Object? pageOwner;

  /// 视频页能否被 pop：页面 popScope 的 canPop 与三点菜单小窗入口共用。
  /// 横屏模式下竖屏才可 pop（横屏由播放器自己接管返回）
  bool canPopPage({required bool isPortrait}) =>
      !plPlayerController.isFullScreen.value &&
      !plPlayerController.isDesktopPip &&
      (horizontalScreen || isPortrait);

  /// tabs相关配置
  late TabController tabCtr;

  // 请求返回的视频信息
  late PlayUrlModel data;
  final RxBool videoState = false.obs;

  /// 播放器配置 画质 音质 解码格式
  final Rxn<VideoQuality> currentVideoQa = Rxn<VideoQuality>();
  AudioQuality? currentAudioQa;
  late VideoDecodeFormatType currentDecodeFormats;

  // 是否开始自动播放 存在多p的情况下，第二p需要为true
  final RxBool _autoPlay = Pref.autoPlayEnable.obs;

  bool _autoPlayNetworkChecked = false;

  final videoPlayerKey = GlobalKey();
  final childKey = GlobalKey<MiniScaffoldState>();

  PlPlayerController plPlayerController = PlPlayerController.getInstance()
    ..brightness.value = -1;
  bool get setSystemBrightness => plPlayerController.setSystemBrightness;
  bool get removeSafeArea => plPlayerController.removeSafeArea;
  double get uiScale => plPlayerController.uiScale;

  late VideoItem firstVideo;
  String? videoUrl;
  String? audioUrl;
  Duration? defaultST;
  Duration? playedTime;

  // 听视频页写回进度用：只在主动进入听视频后接收，避免从普通子页返回时误回拨
  bool _acceptingAudioSync = false;
  Duration? _pendingAudioSyncPosition;

  void syncPositionFromAudio(Duration position) {
    if (!_acceptingAudioSync) return;
    playedTime = position;
    _pendingAudioSyncPosition = position;
  }

  Duration? consumePendingAudioSyncPosition() {
    _acceptingAudioSync = false;
    final pos = _pendingAudioSyncPosition;
    _pendingAudioSyncPosition = null;
    return pos;
  }

  String playedTimePos(bool hasParams) {
    final pos = playedTime?.inMilliseconds;
    if (pos != null && pos > 0) {
      return '${hasParams ? '&' : '?'}t=${pos / 1000}';
    }
    return '';
  }

  // 亮度
  double? brightness;

  int? _rotate = PlatformUtils.isDesktop ? 0 : null;
  int calcRotate(int value) => (_rotate! + value) % 360;
  set rotate(int value) {
    if (_rotate == value) return;
    final player = plPlayerController.videoPlayerController;
    if (player == null) return;
    _rotate = value;
    player.setProperty('video-rotate', _rotate.toString());
  }

  late final headerCtrKey = GlobalKey<TimeBatteryMixin>();

  Box setting = GStorage.setting;

  // 预设的解码格式
  late List<VideoDecodeFormatType> preferCodecs = Pref.preferCodecs;

  bool get showReply => isFileSource
      ? false
      : isUgc
      ? plPlayerController.showVideoReply
      : plPlayerController.showBangumiReply;

  bool get showRelatedVideo =>
      isFileSource ? false : plPlayerController.showRelatedVideo;

  ScrollController? introScrollCtr;
  ScrollController get effectiveIntroScrollCtr =>
      introScrollCtr ??= ScrollController();

  PlayerStatus? playerStatus;

  late final scrollKey = GlobalKey<ExtendedNestedScrollViewState>();
  late final RxBool isVertical;
  late final RxDouble scrollRatio = 0.0.obs;

  ScrollController? _scrollCtr;
  ScrollController get scrollCtr => _scrollCtr ??= ScrollController();

  late bool isExpanding = false;
  late bool isCollapsing = false;

  late double minVideoHeight;
  late double maxVideoHeight;
  late double videoHeight;
  late double animHeight;

  AnimationController? animController;
  AnimationController get animationController =>
      animController ??= (AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 200),
      )..addListener(_animListener));

  void refreshPage() {
    scrollKey.currentState?.refresh();
  }

  void _animListener() {
    if (animationController.isForwardOrCompleted) {
      _calcAnimHeight();
      refreshPage();
    }
  }

  void _calcAnimHeight() {
    if (isExpanding) {
      animHeight = clampDouble(
        videoHeight * animationController.value,
        kToolbarHeight,
        videoHeight,
      );
    } else if (isCollapsing) {
      animHeight = clampDouble(
        maxVideoHeight -
            (maxVideoHeight - minVideoHeight) * animationController.value,
        minVideoHeight,
        maxVideoHeight,
      );
    }
  }

  void animToTop() {
    scrollKey.currentState?.animToTop();
  }

  bool _needAnimOnDimensionChanged(bool isVertical) {
    if (isFullScreen) {
      if (PlatformUtils.isMobile) {
        plPlayerController.changeOrientation(isVertical: isVertical);
      }
      return false;
    }
    return true;
  }

  @pragma('vm:notify-debugger-on-exception')
  void _setVideoHeight() {
    try {
      var width = firstVideo.width;
      var height = firstVideo.height;
      if (width == null || height == null) {
        if (isUgc && !isFileSource) {
          final cid = this.cid.value;
          final part = ugcIntroCtr.videoDetail.value.pages?.firstWhereOrNull(
            (e) => e.cid == cid,
          );
          if (part != null) {
            final dimension = part.dimension!;
            width = dimension.width!;
            height = dimension.height!;
          } else {
            return;
          }
        } else {
          return;
        }
      }
      final isVertical = height > width;
      if (_scrollCtr?.hasClients != true) {
        videoHeight = isVertical ? maxVideoHeight : minVideoHeight;
        if (this.isVertical.value != isVertical) {
          this.isVertical.value = isVertical;
          _needAnimOnDimensionChanged(isVertical);
        }
        return;
      }
      if (this.isVertical.value != isVertical) {
        this.isVertical.value = isVertical;
        double videoHeight = isVertical ? maxVideoHeight : minVideoHeight;
        if (this.videoHeight != videoHeight) {
          if (videoHeight > this.videoHeight) {
            // current minVideoHeight
            if (_needAnimOnDimensionChanged(isVertical)) {
              isExpanding = true;
              animationController.forward(
                from: (minVideoHeight - scrollCtr.offset) / maxVideoHeight,
              );
            }
            this.videoHeight = maxVideoHeight;
          } else {
            // current maxVideoHeight
            final currentHeight = (maxVideoHeight - scrollCtr.offset)
                .toPrecision(2);
            double minVideoHeightPrecise = minVideoHeight.toPrecision(2);
            if (currentHeight == minVideoHeightPrecise) {
              this.videoHeight = minVideoHeight;
              if (_needAnimOnDimensionChanged(isVertical)) {
                isExpanding = true;
                animationController.forward(from: 1);
              }
            } else if (currentHeight < minVideoHeightPrecise) {
              // expand
              if (_needAnimOnDimensionChanged(isVertical)) {
                isExpanding = true;
                animationController.forward(
                  from: currentHeight / minVideoHeight,
                );
              }
              this.videoHeight = minVideoHeight;
            } else {
              // collapse
              if (_needAnimOnDimensionChanged(isVertical)) {
                isCollapsing = true;
                animationController.forward(
                  from: scrollCtr.offset / (maxVideoHeight - minVideoHeight),
                );
              }
              this.videoHeight = minVideoHeight;
            }
          }
        }
      } else {
        if (scrollCtr.offset != 0) {
          isExpanding = true;
          animationController.forward(from: 1 - scrollCtr.offset / videoHeight);
        }
      }
    } catch (_) {}
  }

  final isLoginVideo = Accounts.get(AccountType.video).isLogin;

  late final watchProgress = GStorage.watchProgress;
  void cacheLocalProgress() {
    final libraryService = Get.find<DownloadLibraryService>();
    if (plPlayerController.playerStatus.isCompleted) {
      unawaited(watchProgress.put(cid.value.toString(), entry.totalTimeMilli));
      unawaited(libraryService.clearLastLocalPlayedIfCid(cid.value));
    } else if (playedTime case final playedTime?) {
      final progressMs = playedTime.inMilliseconds;
      unawaited(watchProgress.put(cid.value.toString(), progressMs));
      unawaited(
        libraryService.updateLastLocalPlayed(
          entry: entry,
          progressMs: progressMs,
          playContext:
              DownloadVideoPlayContext.fromArguments(args) ??
              const DownloadVideoPlayContext.all(),
        ),
      );
    }
  }

  void _initLocalSkipIfNeeded() {
    if (plPlayerController.enableBlock) {
      resetBlock();
      if (entry.segments case final list? when list.isNotEmpty) {
        final isPgc = entry.ep != null;
        if (isPgc
            ? plPlayerController.enablePgcSkip
            : plPlayerController.enableSponsorBlock) {
          handleSBData(list, useBlockConfig: !isPgc, isBlockSource: !isPgc);
        }
      }
    }
  }

  void initFileSource(BiliDownloadEntryInfo entry) {
    this.entry = entry;
    // block
    _initLocalSkipIfNeeded();
    // viewPoint
    if (plPlayerController.showViewPoints) {
      final viewPoints = entry.viewPoints;
      if (viewPoints != null && viewPoints.isNotEmpty) {
        try {
          final duration = (entry.totalTimeMilli / 1000);
          viewPointList.value = viewPoints
              .where((e) => e.type == 2 && e.to != null && duration > 0)
              .map((e) => e.toSegment(duration))
              .toList();
        } catch (_) {
          if (kDebugMode) rethrow;
        }
      }
    }
    firstVideo = VideoItem(
      id: entry.preferedVideoQuality,
      quality: VideoQuality.fromCode(entry.preferedVideoQuality),
      width: entry.ep?.width ?? entry.pageData?.width ?? 1,
      height: entry.ep?.height ?? entry.pageData?.height ?? 1,
    );
    if (watchProgress.get(cid.value.toString()) case final int progress?) {
      if (progress >= entry.totalTimeMilli - 400) {
        defaultST = Duration.zero;
      } else {
        defaultST = Duration(milliseconds: progress);
      }
    } else {
      defaultST = Duration.zero;
    }
    data = PlayUrlModel(timeLength: entry.totalTimeMilli);
    _dataCid = cid.value;
    // 离线缓存 / 本地文件没有接口档位数据，不存在可解锁的档位
    _hasLockedQualityTier = false;
    _setVideoHeight();
  }

  /// 注册全屏画质切换回调。
  /// 必须在 onInit 和 didPopNext 中调用，因为 PlPlayerController 是单例，
  /// 新视频页面的 onInit 会覆盖回调为新 controller 的闭包，返回后需重新注册。
  void setupFullScreenQualitySwitch() {
    plPlayerController.onFullScreenChanged = (bool fs) async {
      if (plPlayerController.isLive) return;
      if (canTryOfficialQuality) {
        _officialTrialPresetRevision++;
        _officialTrialPresetPending = true;
        await _applyOfficialTrialPreset();
        return;
      }

      if (!fs) {
        // 退出全屏：停掉还在等缓冲的观察；已经开始的切换不打断。
        // 「打开视频即解析」预取回来的流留在 _bgQaRequest 里，
        // 再次进全屏会直接复用它，不会重复请求。
        _pauseBackgroundHighQuality();
        return;
      }

      // 已经手动解锁过该视频：当前流就是解析流，再走下面的本地升档只会
      // 触发 updatePlayer() 重开（http/video.dart 会重新请求一次解析服务），
      // 白停一下。isUnlocked 是历史标记，与「高画质播放」总开关当前是否还
      // 开着无关，所以这里不依赖 configured：中途关掉总开关 / 清空服务地址，
      // 已解锁状态依然要短路，不能让它落回官方档。
      if (HighQualityPlayback.isUnlocked(cid.value)) {
        return;
      }

      // 后台升档：两个开关任一打开，全屏升档都交给后台任务，
      // 避免先升默认画质、再切目标档的连续两次重开。
      // 「打开视频即解析」是「全屏后开始解析并切换」的超集（同一套后台换流，只是
      // 解析开始得更早），所以这里也必须认它：只开前者时半屏已经解析好流，
      // 若仍走下面的本地升档，会把解析流打回官方档，白停一下。
      // 该视频没有大会员专属（本地拿不到）的档位时不走这条分支：
      // 没有可解锁的目标，白跑一次远端请求；
      // 落到下面的本地升档逻辑（半屏画质 → 全屏画质）即可。
      if ((Pref.highQualityPlaybackOnStartup ||
              Pref.highQualityPlaybackOnOpen) &&
          HighQualityPlayback.configured &&
          _hasUnlockableQuality) {
        // _bgQaPendingCid 由 _scheduleBackgroundHighQuality() 在起播时设好，
        // 退出全屏的 _pauseBackgroundHighQuality() 不清它，本来就能重新接管；
        // 这里刻意不再补赋值：用户手动改画质 / 切集 / 重载会经
        // cancelBackgroundHighQuality() 把它清成 null，此时应尊重「手动优先」，
        // 不重新挂起后台换流（_armBackgroundHighQuality 的前置守卫会挡掉）。
        _armBackgroundHighQuality();
        return;
      }

      if (isQuerying) return;
      // 后台正在静默切源，别叠加第二次重开
      if (_bgQaSwitching) return;
      PlayUrlModel data;
      try {
        data = this.data;
      } catch (_) {
        return;
      }
      if (data.dash == null) return;
      final halfScreenQa = Pref.defaultVideoQaHalfScreen;
      if (halfScreenQa == null) return;
      final isWiFi = await ConnectivityUtils.isWiFi;
      final fsQa = isWiFi ? Pref.defaultVideoQa : Pref.defaultVideoQaCellular;
      final curHighestVideoQa = data.dash!.video!.first.quality.code;
      int targetQa = curHighestVideoQa;
      if (data.acceptQuality?.isNotEmpty == true && fsQa <= curHighestVideoQa) {
        targetQa = data.acceptQuality!.findClosestTarget(
          (e) => e <= fsQa,
          (a, b) => a > b ? a : b,
        );
      }
      // 只升不降：目标 ≤ 当前则跳过切换，保留（可能是手动选择的）当前画质，
      // 避免进全屏降档重载闪屏。半屏/全屏预设回落到同一可用画质时也走此分支。
      final curQa = currentVideoQa.value?.code;
      if (curQa != null && targetQa <= curQa) {
        plPlayerController.cacheVideoQa = curQa;
        return;
      }
      plPlayerController.cacheVideoQa = targetQa;
      currentVideoQa.value = VideoQuality.fromCode(targetQa);
      updatePlayer();
    };
  }

  /// 播放器内手动切换画质的持久化路由：在哪个场景改就写哪个场景的设置
  /// （docs/adr/0002）。桌面端无半屏/蜂窝概念，固定写全屏默认画质；
  /// 半屏为「跟随」时与全屏同值，写当前网络的全屏画质。
  Future<void> persistVideoQa(int quality) async {
    if (plPlayerController.tempPlayerConf) {
      return;
    }
    final String key;
    if (!PlatformUtils.isMobile) {
      key = SettingBoxKey.defaultVideoQa;
    } else if (!plPlayerController.isFullScreen.value &&
        Pref.defaultVideoQaHalfScreen != null) {
      key = SettingBoxKey.defaultVideoQaHalfScreen;
    } else {
      key = await ConnectivityUtils.isWiFi
          ? SettingBoxKey.defaultVideoQa
          : SettingBoxKey.defaultVideoQaCellular;
    }
    GStorage.setting.put(key, quality);
  }

  @override
  void onInit() {
    super.onInit();
    args = Get.arguments;
    plPlayerController.onNeedsPlayerInit = () async {
      playedTime = plPlayerController.videoPlayerController?.state.position;
      await playerInit();
    };

    // 开启新视频时，如果存在前代播放器的应用内小窗，则按播放上下文决定是否重置旧状态
    // 避免不同视频/分P之间 SponsorBlock 片段状态污染，同时保留同上下文无缝恢复能力
    if (PipOverlayService.isInPipMode) {
      if (kDebugMode) {
        debugPrint(
          '[VideoDetailController] Active PiP detected, closing before new video initialization with context-aware reset',
        );
      }
      PipOverlayService.stopPip(
        immediate: true,
        targetContextKey: PipOverlayService.contextKeyFromArgs(args),
      );
      // 同步清理旧视频的 SponsorBlock 状态，避免污染新视频
      // 不能放在 stopPip 里异步执行，否则会与新视频初始化竞态
      resetBlock();
    }

    videoType = args['videoType'];
    if (videoType == VideoType.pgc) {
      if (!isLoginVideo) {
        _actualVideoType = VideoType.ugc;
      }
    }

    bvid = args['bvid'];
    aid = args['aid'];
    cid = RxInt(args['cid']);
    epId = args['epId'];
    seasonId = args['seasonId'];
    pgcType = args['pgcType'];
    heroTag = args['heroTag'];
    cover = RxString(args['cover'] ?? '');
    isVertical = RxBool(args['isVertical'] ?? false);

    sourceType = args['sourceType'] ?? SourceType.normal;
    isFileSource = sourceType == SourceType.file;
    isPlayAll = sourceType != SourceType.normal && !isFileSource;
    if (isFileSource) {
      initFileSource(args['entry']);
    } else if (isPlayAll) {
      watchLaterTitle = args['favTitle'];
      _listOrder = args['desc'] == true ? ListOrder.desc : ListOrder.asc;
      getMediaList();
    }

    tabCtr = TabController(
      length: 2,
      vsync: this,
      initialIndex: Pref.defaultShowComment || args.containsKey(rootRpIdKey)
          ? 1
          : 0,
    );

    // 进入全屏时切换到全屏默认画质
    if (PlatformUtils.isMobile) {
      setupFullScreenQualitySwitch();
    }

    // 进视频页就预热一次：WBI key 与解析服务连接与 cid 无关，
    // 提前建好后停留时间一到就能直接发 POST，不必再吃冷启动
    if (HighQualityPlayback.configured) {
      HighQualityPlayback.warmUp();
    }
  }

  Future<void> getMediaList({
    bool isReverse = false,
    bool isLoadPrevious = false,
    int? pn,
  }) async {
    final count = args['count'];
    if (!isReverse && !isLoadPrevious) {
      if (_listOrder.isShuffle && pn == null) {
        // shuffle mode load-more: use next page from shuffled sequence
        pn = _nextShufflePage();
        if (pn == null) return;
      } else if (count != null && mediaList.length >= count) {
        return;
      }
    }
    final isShufflePn = pn != null;
    final res = await UserHttp.getMediaList(
      type: args['mediaType'] ?? sourceType.mediaType,
      bizId: args['mediaId'] ?? -1,
      ps: 20,
      direction: isLoadPrevious ? true : false,
      pn: pn,
      oid: isShufflePn
          ? null
          : isReverse
          ? null
          : mediaList.isEmpty
          ? args['isContinuePlaying'] == true
                ? args['oid']
                : null
          : isLoadPrevious
          ? mediaList.first.aid
          : mediaList.last.aid,
      otype: isShufflePn
          ? null
          : isReverse
          ? null
          : mediaList.isEmpty
          ? null
          : isLoadPrevious
          ? mediaList.first.type
          : mediaList.last.type,
      desc: _listOrder.isDesc,
      sortField: args['sortField'] ?? 1,
      withCurrent: mediaList.isEmpty && args['isContinuePlaying'] == true
          ? true
          : false,
    );
    if (res case Success(:final response)) {
      if (response.mediaList.isNotEmpty) {
        if (isReverse) {
          mediaList.value = response.mediaList;
          if (_listOrder.isShuffle) {
            mediaList.shuffle();
          }
          for (final item in mediaList) {
            if (item.cid != null) {
              try {
                ugcIntroCtr.onChangeEpisode(item);
              } catch (_) {}
              break;
            }
          }
        } else if (isLoadPrevious) {
          mediaList.insertAll(0, response.mediaList);
        } else if (_listOrder.isShuffle) {
          _shuffleInsert(response.mediaList);
        } else {
          mediaList.addAll(response.mediaList);
        }
      }
    } else {
      res.toast();
    }
  }

  void _shuffleInsert(List<MediaListItemModel> newItems) {
    if (newItems.isEmpty) return;
    final currentIdx = mediaList.indexWhere((e) => e.bvid == bvid);
    final insertStart = currentIdx < 0 ? 0 : currentIdx + 1;
    // Positions: insertStart..mediaList.length (inclusive, "append" is valid)
    final available = mediaList.length - insertStart + 1;
    final pickCount = newItems.length.clamp(0, available);
    final range = List.generate(available, (i) => insertStart + i);
    // Fisher-Yates partial shuffle for unique positions
    for (int i = 0; i < pickCount; i++) {
      final j = i + _random.nextInt(range.length - i);
      final temp = range[i];
      range[i] = range[j];
      range[j] = temp;
    }
    final positions = range.sublist(0, pickCount)..sort();
    // Insert back-to-front to preserve earlier indices
    for (int i = pickCount - 1; i >= 0; i--) {
      mediaList.insert(positions[i], newItems[i]);
    }
  }

  void _initShufflePages() {
    final count = args['count'];
    if (count == null || count <= 0) {
      _shuffledPages = [1];
      _shufflePageIdx = 0;
      return;
    }
    final totalPages = (count / 20).ceil();
    _shuffledPages = List.generate(totalPages, (i) => i + 1);
    _shuffledPages.shuffle(_random);
    // Ensure first page has enough items to trigger load-more
    final firstPageLastItem = count - (totalPages - 1) * 20;
    if (_shuffledPages[0] == totalPages && firstPageLastItem < 2) {
      for (int i = 1; i < _shuffledPages.length; i++) {
        if (_shuffledPages[i] != totalPages) {
          final temp = _shuffledPages[0];
          _shuffledPages[0] = _shuffledPages[i];
          _shuffledPages[i] = temp;
          break;
        }
      }
    }
    _shufflePageIdx = 0;
  }

  int? _nextShufflePage() {
    if (_shufflePageIdx >= _shuffledPages.length) return null;
    return _shuffledPages[_shufflePageIdx++];
  }

  // 稍后再看面板展开
  void showMediaListPanel(BuildContext context) {
    if (mediaList.isNotEmpty) {
      Widget panel() => MediaListPanel(
        mediaList: mediaList,
        onChangeEpisode: (episode, {bool manual = false}) async {
          try {
            return await ugcIntroCtr.onChangeEpisode(episode, manual: manual);
          } catch (_) {}
          return false;
        },
        panelTitle: watchLaterTitle,
        bvid: bvid,
        count: args['count'],
        loadMoreMedia: getMediaList,
        listOrder: _listOrder,
        onReverse: () {
          _listOrder = _listOrder.next;
          if (_listOrder.isShuffle) {
            _initShufflePages();
            final pn = _nextShufflePage();
            getMediaList(isReverse: true, pn: pn);
          } else {
            _shuffledPages = [];
            _shufflePageIdx = 0;
            getMediaList(isReverse: true);
          }
        },
        loadPrevious: args['isContinuePlaying'] == true
            ? () => getMediaList(isLoadPrevious: true)
            : null,
        onDelete:
            sourceType == SourceType.watchLater ||
                (sourceType == SourceType.fav && args['isOwner'] == true)
            ? (item, index) async {
                if (sourceType == SourceType.watchLater) {
                  final res = await UserHttp.toViewDel(aids: item.aid!);
                  if (res.isSuccess) {
                    mediaList.removeAt(index);
                  }
                } else {
                  final res = await FavHttp.favVideo(
                    resources: '${item.aid}:${item.type}',
                    delIds: '${args['mediaId']}',
                  );
                  if (res.isSuccess) {
                    mediaList.removeAt(index);
                    SmartDialog.showToast('取消收藏');
                  } else {
                    res.toast();
                  }
                }
              }
            : null,
      );
      if (plPlayerController.isFullScreen.value || showVideoSheet) {
        PageUtils.showVideoBottomSheet(
          context,
          child: plPlayerController.darkVideoPage
              ? Theme(data: ThemeUtils.darkTheme, child: panel())
              : panel(),
        );
      } else {
        childKey.currentState?.showBottomSheet(
          constraints: const BoxConstraints(),
          (context) => panel(),
        );
      }
    } else {
      getMediaList();
    }
  }

  bool isPortrait = true;

  bool get horizontalScreen => plPlayerController.horizontalScreen;

  bool get showVideoSheet =>
      (!horizontalScreen && !isPortrait) || plPlayerController.isDesktopPip;

  @override
  late final RxString videoLabel = ''.obs;
  @override
  int? get timeLength => data.timeLength;
  @override
  BlockConfigMixin get blockConfig => plPlayerController;
  @override
  Player? get player => plPlayerController.videoPlayerController;
  @override
  bool get isFullScreen => plPlayerController.isFullScreen.value;
  @override
  bool get autoPlay => _autoPlay.value;
  set autoPlay(bool value) => _autoPlay.value = value;
  @override
  bool get preInitPlayer => plPlayerController.preInitPlayer;
  @override
  int get currPosInMilliseconds =>
      defaultST?.inMilliseconds ?? plPlayerController.positionInMilliseconds;
  @override
  Future<void> seekTo(Duration duration, {bool userInitiated = true}) =>
      plPlayerController.seekTo(duration);

  @override
  Widget buildItem(Object item, Animation<double> animation) {
    final theme = ThemeUtils.theme;
    return Align(
      alignment: Alignment.centerLeft,
      child: SlideTransition(
        position: animation.drive(
          Tween<Offset>(begin: const Offset(-1.0, 0.0), end: Offset.zero),
        ),
        child: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: GestureDetector(
            onHorizontalDragUpdate: (DragUpdateDetails details) {
              if (details.delta.dx < 0) {
                onRemoveItem(listData.indexOf(item), item);
              }
            },
            child: SearchText(
              bgColor: theme.colorScheme.secondaryContainer.withValues(
                alpha: 0.8,
              ),
              textColor: theme.colorScheme.onSecondaryContainer,
              padding: const .symmetric(horizontal: 8, vertical: 4),
              fontSize: 14,
              text: item is SegmentModel
                  ? '跳过: ${item.segmentType.shortTitle}'
                  : '上次看到第${(item as int) + 1}P，点击跳转',
              onTap: (_) {
                if (item is int) {
                  try {
                    final part = ugcIntroCtr.videoDetail.value.pages![item];
                    ugcIntroCtr.onChangeEpisode(part);
                    SmartDialog.showToast('已跳至第${item + 1}P');
                  } catch (e) {
                    if (kDebugMode) debugPrint('$e');
                    SmartDialog.showToast('跳转失败');
                  }
                  onRemoveItem(listData.indexOf(item), item);
                } else if (item is SegmentModel) {
                  onSkip(item);
                  onRemoveItem(listData.indexOf(item), item);
                }
              },
            ),
          ),
        ),
      ),
    );
  }

  ({int mode, int fontSize, Color color})? dmConfig;
  String? savedDanmaku;

  /// 发送弹幕
  Future<void> showShootDanmakuSheet() async {
    if (plPlayerController.dmState.contains(cid.value)) {
      SmartDialog.showToast('UP主已关闭弹幕');
      return;
    }
    final isPlaying =
        _autoPlay.value && plPlayerController.playerStatus.isPlaying;
    if (isPlaying) {
      await plPlayerController.pause();
    }
    await Get.key.currentState!.push(
      PublishRoute(
        pageBuilder: (buildContext, animation, secondaryAnimation) {
          final child = SendDanmakuPanel(
            cid: cid.value,
            bvid: bvid,
            progress: plPlayerController.positionInMilliseconds,
            initialValue: savedDanmaku,
            onSave: (danmaku) => savedDanmaku = danmaku,
            onSuccess: (danmakuModel) {
              savedDanmaku = null;
              plPlayerController.danmakuController?.addDanmaku(danmakuModel);
            },
            dmConfig: dmConfig,
            onSaveDmConfig: (dmConfig) => this.dmConfig = dmConfig,
          );
          if (plPlayerController.darkVideoPage) {
            return Theme(data: ThemeUtils.darkTheme, child: child);
          }
          return child;
        },
      ),
    );
    if (isPlaying) {
      plPlayerController.play();
    }
  }

  VideoItem findVideoByQa(int qa, {bool setCodecs = false}) {
    /// 根据currentVideoQa和currentDecodeFormats 重新设置videoUrl
    final allVideos = data.dash!.video!;
    final videoList = allVideos.where((i) => i.id == qa).toList();

    if (videoList.isEmpty) {
      final fallback = allVideos.first;
      currentVideoQa.value = VideoQuality.fromCode(fallback.id);
      return fallback;
    }

    final currentCodes = currentDecodeFormats.codes;
    VideoItem? bestVideo;
    int bestIndex = preferCodecs.length;
    for (final video in videoList) {
      final codecs = video.codecs!;
      if (currentCodes.any(codecs.startsWith)) {
        return video;
      }
      for (int i = 0; i < bestIndex; i++) {
        if (preferCodecs[i].codes.any(codecs.startsWith)) {
          bestIndex = i;
          bestVideo = video;
          break;
        }
      }
    }

    if (setCodecs) {
      if (bestIndex < preferCodecs.length) {
        currentDecodeFormats = preferCodecs[bestIndex];
      } else {
        currentDecodeFormats = VideoDecodeFormatType.fromString(
          videoList.first.codecs!,
        );
      }
    }

    return bestVideo ?? videoList.first;
  }

  /// 更新画质、音质
  Future<void> updatePlayer({bool? autoplay}) async {
    _officialTrialRequest++;
    if (_usesOfficialTrial &&
        _officialTrial?.accountMid != Accounts.video.mid) {
      unawaited(queryVideoUrl(fromReset: true));
      return;
    }
    final currentVideoQa = this.currentVideoQa.value;
    if (currentVideoQa == null) return;
    _autoPlay.value = autoplay ?? true;
    playedTime = plPlayerController.videoPlayerController?.state.position;
    plPlayerController
      ..isBuffering.value = false
      ..buffered.value = 0;

    firstVideo = findVideoByQa(currentVideoQa.code, setCodecs: true);
    videoUrl = VideoUtils.getCdnUrl(firstVideo.playUrls);

    /// 根据currentAudioQa 重新设置audioUrl
    if (currentAudioQa != null) {
      final firstAudio = data.dash!.audio!.firstWhere(
        (i) => i.id == currentAudioQa!.code,
        orElse: () => data.dash!.audio!.first,
      );
      audioUrl = VideoUtils.getCdnUrl(firstAudio.playUrls, isAudio: true);
    }

    await playerInit(autoplay: autoplay);
  }

  bool get _shouldInitPlayer =>
      _autoPlay.value ||
      (plPlayerController.preInitPlayer && !plPlayerController.processing) &&
          (isFileSource ? true : videoPlayerKey.currentState?.mounted == true);

  Future<void>? initPlayerIfNeeded(bool autoFullScreenFlag) {
    if (_shouldInitPlayer) {
      return playerInit(
        autoFullScreenFlag: autoFullScreenFlag && _autoPlay.value,
      );
    }
    return null;
  }

  NetworkSource _networkSource({
    VideoItem? video,
    AudioItem? audio,
    bool originalUrls = false,
  }) {
    video ??= firstVideo;
    audio ??= data.dash?.audio
        ?.where((item) => item.id == currentAudioQa?.code)
        .firstOrNull;
    final expectedBvid = bvid;
    final expectedCid = cid.value;
    final expectedGeneration = _qualityGen;
    final language = currLang.value;
    final quality = currentVideoQa.value?.code;
    final codec = video.codecs;
    final audioQuality = currentAudioQa?.code;
    final trialSource = _usesOfficialTrial;
    final trialAccount = Accounts.video;
    return NetworkSource(
      videoSource: originalUrls || trialSource
          ? video.playUrls.first
          : videoUrl!,
      audioSource: originalUrls || trialSource
          ? audio?.playUrls.firstOrNull
          : audioUrl,
      videoBitrate: video.bandWidth,
      audioBitrate: audio?.bandWidth,
      // 备用地址保持服务端原样，避免自定义 CDN 或签名改写导致反复失败。
      videoBackups: video.playUrls.toList(),
      audioBackups: audio?.playUrls.toList() ?? const [],
      mediaOptions: trialSource ? OfficialTrialPlayback.mediaOptions : const {},
      refreshTimeout: trialSource
          ? OfficialTrialPlayback.requestTimeout
          : const Duration(seconds: 8),
      refresh: () async {
        bool isCurrent() =>
            !isClosed &&
            bvid == expectedBvid &&
            cid.value == expectedCid &&
            _qualityGen == expectedGeneration &&
            currLang.value == language &&
            currentVideoQa.value?.code == quality &&
            firstVideo.codecs == codec &&
            currentAudioQa?.code == audioQuality &&
            trialSource == _usesOfficialTrial &&
            (!trialSource || Pref.officialQualityTrial) &&
            (!trialSource ||
                (identical(trialAccount, Accounts.video) &&
                    _officialTrial?.accountMid == trialAccount.mid));
        if (!isCurrent()) return null;
        if (trialSource) {
          final result = await OfficialTrialPlayback.request(
            account: trialAccount,
            aid: aid,
            cid: expectedCid,
            quality: quality!,
            voiceBalance: plPlayerController.enableAudioNormalization,
            bypassCache: true,
          );
          if (!isCurrent()) return null;
          final refreshedVideo = result.playUrl.dash?.video
              ?.where((item) => item.id == quality && item.codecs == codec)
              .firstOrNull;
          final refreshedAudio = result.playUrl.dash?.audio
              ?.where((item) => item.id == audioQuality)
              .firstOrNull;
          if (refreshedVideo == null ||
              (audioQuality != null && refreshedAudio == null)) {
            return null;
          }
          _officialTrial = result;
          return _networkSource(
            video: refreshedVideo,
            audio: refreshedAudio,
            originalUrls: true,
          );
        }
        final result = await VideoHttp.videoUrl(
          bvid: expectedBvid,
          cid: expectedCid,
          qn: quality ?? VideoQuality.hdrVivid.code,
          duration: _knownDuration,
          epid: epId,
          seasonId: seasonId,
          tryLook: plPlayerController.tryLook,
          videoType: _actualVideoType ?? videoType,
          language: language,
          voiceBalance: plPlayerController.enableAudioNormalization,
          bypassCache: true,
          allowHighQuality: false,
        );
        if (!isCurrent()) return null;
        if (result case Success(:final response)) {
          // 只刷新原画质与编码；没有该档位时不覆盖用户的手动选择。
          final video = response.dash?.video
              ?.where((item) => item.id == quality && item.codecs == codec)
              .firstOrNull;
          final audio = response.dash?.audio
              ?.where((item) => item.id == audioQuality)
              .firstOrNull;
          if (video == null ||
              video.playUrls.isEmpty ||
              (audioQuality != null &&
                  (audio == null || audio.playUrls.isEmpty))) {
            return null;
          }
          return _networkSource(video: video, audio: audio, originalUrls: true);
        }
        return null;
      },
    );
  }

  Future<void> playerInit({
    bool? autoplay,
    bool autoFullScreenFlag = false,
    bool verifyPlayback = false,
    Duration verifyTimeout = const Duration(seconds: 15),
    Duration? verifyTotalTimeout,
    bool Function()? isCancelled,
  }) async {
    // 如果播放器单例已被外部销毁（例如在二级页面关闭了小窗），重新获取一个新实例
    if (plPlayerController.videoPlayerController == null) {
      plPlayerController = PlPlayerController.ensureInstance();
    }
    if (isFileSource) {
      await _loadLocalPlaybackMeta();
    }
    Duration? seek = defaultST ?? playedTime;
    if (seek == .zero) seek = null;
    seek ??= getFirstSegment();
    await plPlayerController.setDataSource(
      isFileSource
          ? FileSource(
              dir: args['dirPath'],
              typeTag: entry.typeTag!,
              isMp4: entry.mediaType == 1,
              hasDashAudio: entry.hasDashAudio,
            )
          : _networkSource(),
      seekTo: seek,
      duration: data.timeLength == null
          ? null
          : Duration(milliseconds: data.timeLength!),
      isVertical: isVertical.value,
      aid: aid,
      bvid: bvid,
      cid: cid.value,
      autoplay: autoplay ?? _autoPlay.value,
      epid: isUgc ? null : epId,
      seasonId: isUgc ? null : seasonId,
      pgcType: isUgc ? null : pgcType,
      videoType: videoType,
      onInit: () {
        videoState.value = true;
        setSubtitle(vttSubtitlesIndex.value);
      },
      width: firstVideo.width,
      height: firstVideo.height,
      volume: volume,
      autoFullScreenFlag: autoFullScreenFlag,
      rotate: _rotate,
      verifyPlayback: verifyPlayback,
      verifyTimeout: verifyTimeout,
      verifyTotalTimeout: verifyTotalTimeout,
      isCancelled: isCancelled,
    );
    if (isCancelled?.call() ?? false) return;

    // 检查 controller 是否已关闭，如果已关闭则跳过后续的资源加载操作
    // （播放信息、弹幕趋势、SponsorBlock 等），避免已销毁的 controller
    // 触发不必要的异步操作和 UI 更新
    if (isClosed) {
      if (kDebugMode) {
        debugPrint(
          '[VideoDetail] playerInit: controller is closed, skipping resource loading',
        );
      }
      return;
    }

    if (plPlayerController.enableBlock) {
      initSkip();
    }
    if (!isFileSource) {
      if (vttSubtitlesIndex.value == -1) {
        unawaited(_queryPlayInfo());
      }

      if (plPlayerController.showDmChart && dmTrend.value == null) {
        _getDmTrend();
      }

      if ((Pref.enableDmCount ||
              (plPlayerController.usesFullscreenLayout &&
                  plPlayerController.fullscreenLayout.value.shows(
                    PlayerLayoutControl.dmCount,
                  ))) &&
          dmCount.value == null) {
        _getDmCount();
      }
    } else {
      if (vttSubtitlesIndex.value == -1) {
        unawaited(_loadFileSubtitles());
      }
    }

    defaultST = null;
    if (!isQuerying && _officialTrialPresetPending) {
      unawaited(_applyOfficialTrialPreset());
    }
  }

  bool isQuerying = false;

  String? _lastQueryBvid;
  int? _lastQueryCid;

  final languages = Rxn<List<LanguageItem>>();
  final currLang = Rxn<String>();
  void setLanguage(String language) {
    if (currLang.value == language) return;
    if (!isLoginVideo) {
      SmartDialog.showToast('账号未登录');
      return;
    }
    currLang.value = language;
    queryVideoUrl(fromReset: true);
  }

  /// [data] 对应的 cid，用于判断 data 是否属于当前这一集
  int? _dataCid;

  /// 当前视频是否存在需要解锁的档位（大会员专属 / 登录限制）。
  ///
  /// 在 [_queryVideoUrl] 拿到 playurl 时按接口档位快照一次，全屏切换路径据此
  /// 跳过「没有可解锁档位」的远端请求与「正在解锁」提示；
  /// 只看接口数据，不做时长/名称之类的启发式判断。
  /// null = playurl 尚未返回，按下限（不解锁）处理。
  bool? _hasLockedQualityTier;

  /// 全屏切换是否值得尝试解锁：仅当 [data] 属于当前这一集时才可信，
  /// 切集后 data 还是上一集的，此时返回 false（跳过解锁是安全侧）。
  bool get _hasUnlockableQuality =>
      _dataCid == cid.value && (_hasLockedQualityTier ?? false);

  /// [data] 是 late 字段，且切集时不会清空，直接读可能拿到上一集的时长，
  /// 会让「短流保护」误判成试看片段，因此只在 cid 匹配时返回。
  int? get _knownDuration {
    try {
      if (_dataCid != cid.value) return null;
      return data.timeLength;
    } catch (_) {
      return null;
    }
  }

  OfficialTrialResult? _officialTrial;
  PlayUrlModel? _officialQualityData;
  PlayUrlModel? _officialTrialData;
  int? _officialTrialCid;
  int _officialTrialRequest = 0;
  bool _officialTrialBusy = false;
  bool _officialTrialPresetPending = false;
  bool _applyingOfficialTrialPreset = false;
  int _officialTrialPresetRevision = 0;
  _OfficialTrialPrefetch? _officialTrialPrefetch;

  /// 首帧最多为云端播放进度额外等待的时间；超时直接用 playurl 自带进度起播。
  static const _historyStartupWait = Duration(milliseconds: 300);

  /// 试用流媒体就绪校验预算：单源与全部备用源总计分别设上限，避免长时间无画面。
  static const _trialVerifyTimeout = Duration(seconds: 4);
  static const _trialVerifyTotalTimeout = Duration(seconds: 6);

  /// Keep the normal tier catalogue after a trial response replaces [data].
  PlayUrlModel get qualityMenuData => _officialQualityData ?? data;

  bool isOfficialTrialQuality(int quality) => OfficialTrialQuality.isTrial(
    quality: quality,
    enabled: canTryOfficialQuality,
    advertised:
        qualityMenuData.supportFormats?.map((item) => item.quality).nonNulls ??
        const [],
    available: qualityMenuData.dash?.video?.map((item) => item.id) ?? const [],
  );

  bool get canTryOfficialQuality =>
      Pref.officialQualityTrial &&
      isUgc &&
      !isFileSource &&
      _actualVideoType != VideoType.pgc;

  bool get _usesOfficialTrial =>
      _officialTrialData != null &&
      identical(data, _officialTrialData) &&
      _officialTrialCid == cid.value;

  /// Both menus and the screen presets use the same quality routing.
  Future<void> selectVideoQuality(
    int quality, {
    bool persist = true,
  }) async {
    if (persist) {
      _officialTrialPresetRevision++;
      _officialTrialPresetPending = false;
      _officialTrialPrefetch = null;
    }
    if (isClosed ||
        isQuerying ||
        _officialTrialBusy ||
        _unlocking ||
        _bgQaSwitching) {
      return;
    }
    if (currentVideoQa.value?.code == quality) return;

    if (isOfficialTrialQuality(quality)) {
      final alreadyAvailable =
          _usesOfficialTrial &&
          _officialTrial?.accountMid == Accounts.video.mid &&
          (data.dash?.video?.any((item) => item.id == quality) ?? false);
      if (!alreadyAvailable) {
        await tryOfficialQuality(quality: quality, persist: persist);
        return;
      }
    } else if (_usesOfficialTrial &&
        (qualityMenuData.dash?.video?.any((item) => item.id == quality) ??
            false)) {
      data = qualityMenuData;
      _officialTrialRequest++;
      _officialTrial = null;
      _officialTrialData = null;
      _officialTrialCid = null;
      volume = data.volume;
      plPlayerController.currentVolume.value = volume;
      final audio = data.dash?.audio;
      final selectedAudio =
          audio?.where((item) => item.id == currentAudioQa?.code).firstOrNull ??
          audio?.firstOrNull;
      currentAudioQa = selectedAudio == null
          ? null
          : AudioQuality.fromCode(selectedAudio.id);
      audioUrl = selectedAudio == null
          ? null
          : VideoUtils.getCdnUrl(selectedAudio.playUrls, isAudio: true);
    }

    if (!(data.dash?.video?.any((item) => item.id == quality) ?? false)) {
      final blockedReason = HighQualityPlayback.unlockBlockedReason();
      if (blockedReason != null) {
        if (persist) SmartDialog.showToast(blockedReason);
        return;
      }
      await unlockQualityWithFeedback(quality);
      return;
    }
    cancelBackgroundHighQuality();
    plPlayerController.cacheVideoQa = quality;
    currentVideoQa.value = VideoQuality.fromCode(quality);
    await updatePlayer(
      autoplay: persist ? null : plPlayerController.playbackRequested,
    );
    if (persist) {
      await persistVideoQa(quality);
      SmartDialog.showToast('画质已变为：${currentVideoQa.value!.desc}');
    }
  }

  /// Apply half/full screen preferences, including tiers that need a trial.
  Future<void> _applyOfficialTrialPreset() async {
    if (_applyingOfficialTrialPreset ||
        !_officialTrialPresetPending ||
        isQuerying ||
        _officialTrialBusy ||
        !canTryOfficialQuality ||
        _dataCid != cid.value ||
        plPlayerController.videoPlayerController == null ||
        !plPlayerController.isCurrentVideoSource(bvid: bvid, cid: cid.value)) {
      return;
    }
    _applyingOfficialTrialPreset = true;
    try {
      while (_officialTrialPresetPending &&
          !isClosed &&
          canTryOfficialQuality &&
          !isQuerying) {
        _officialTrialPresetPending = false;
        final generation = _qualityGen;
        final revision = _officialTrialPresetRevision;
        final currentCid = cid.value;
        final fullScreen = plPlayerController.isFullScreen.value;
        final isWiFi = await ConnectivityUtils.isWiFi;
        if (isClosed ||
            generation != _qualityGen ||
            currentCid != cid.value ||
            !plPlayerController.isCurrentVideoSource(
              bvid: bvid,
              cid: currentCid,
            )) {
          return;
        }
        if (revision != _officialTrialPresetRevision) continue;
        if (fullScreen != plPlayerController.isFullScreen.value) {
          _officialTrialPresetPending = true;
          continue;
        }
        final target = _preferredOfficialQuality(
          isWiFi: isWiFi,
          fullScreen: fullScreen,
        );
        if (target != null) await selectVideoQuality(target, persist: false);
      }
    } finally {
      _applyingOfficialTrialPreset = false;
      if (_officialTrialPresetPending) unawaited(_applyOfficialTrialPreset());
    }
  }

  int? _preferredOfficialQuality({
    required bool isWiFi,
    required bool fullScreen,
  }) {
    final menu = qualityMenuData;
    return OfficialTrialQuality.preferred(
      preference: OfficialTrialQuality.screenPreference(
        fullScreen: fullScreen || !PlatformUtils.isMobile,
        fullScreenQuality: !PlatformUtils.isMobile || isWiFi
            ? Pref.defaultVideoQa
            : Pref.defaultVideoQaCellular,
        halfScreenQuality: Pref.defaultVideoQaHalfScreen,
      ),
      enabled: canTryOfficialQuality,
      advertised:
          menu.supportFormats?.map((item) => item.quality).nonNulls ?? const [],
      available: menu.dash?.video?.map((item) => item.id) ?? const [],
    );
  }

  bool _startsFullScreen(bool autoFullScreenFlag) =>
      plPlayerController.isFullScreen.value ||
      (autoFullScreenFlag &&
          _autoPlay.value &&
          plPlayerController.autoEnterFullScreen);

  int _maxPresetQuality({required bool? isWiFi}) =>
      !PlatformUtils.isMobile || (isWiFi ?? true)
      ? Pref.defaultVideoQa
      : Pref.defaultVideoQaCellular;

  /// 在普通 playurl 之前按最高屏幕预设提前发起试用请求。
  /// 响应包含更低档位，半屏可直接从同一响应里选，不必再请求。
  void _prefetchPresetTrial({required bool? isWiFi}) {
    _prefetchOfficialTrial(
      OfficialTrialQuality.earlyRequest(
        enabled: canTryOfficialQuality,
        preference: _maxPresetQuality(isWiFi: isWiFi),
      ),
      optimistic: true,
    );
  }

  void _prefetchOfficialTrial(int? quality, {bool optimistic = false}) {
    final account = Accounts.video;
    if (!canTryOfficialQuality ||
        !_shouldInitPlayer ||
        quality == null ||
        (!optimistic && !isOfficialTrialQuality(quality)) ||
        (optimistic && quality <= 80) ||
        !account.isLogin ||
        account.accessKey?.isNotEmpty != true ||
        currLang.value?.isNotEmpty == true) {
      if (!optimistic) _officialTrialPrefetch = null;
      return;
    }
    final existing = _officialTrialPrefetch;
    if (existing != null &&
        existing.isCurrent() &&
        !existing.request.isFailed &&
        existing.quality >= quality) {
      return;
    }
    final generation = _qualityGen;
    final currentCid = cid.value;
    final currentBvid = bvid;
    _officialTrialPrefetch = (
      quality: quality,
      isCurrent: () =>
          !isClosed &&
          generation == _qualityGen &&
          cid.value == currentCid &&
          bvid == currentBvid &&
          canTryOfficialQuality &&
          currLang.value?.isNotEmpty != true &&
          identical(account, Accounts.video),
      request: PlaybackPrefetch(
        () => OfficialTrialPlayback.request(
          account: account,
          aid: aid,
          cid: currentCid,
          quality: quality,
          voiceBalance: plPlayerController.enableAudioNormalization,
        ),
      ),
    );
  }

  /// 只消费普通 playurl 返回时已经就绪的试用预取，不在首帧路径上等待试用请求。
  /// 未就绪的预取会留给 [_applyOfficialTrialPreset] 在普通源起播后复用，
  /// 避免试用接口偶发变慢时把等待时间叠加到视频加载上。
  Future<bool> _initPrefetchedOfficialTrial({
    required bool? isWiFi,
    required bool autoFullScreenFlag,
  }) async {
    final prefetch = _officialTrialPrefetch;
    final result = prefetch?.request.ready;
    if (prefetch == null ||
        result == null ||
        prefetch.request.isFailed ||
        isWiFi == null ||
        !prefetch.isCurrent() ||
        !_shouldInitPlayer) {
      return false;
    }
    final quality = _preferredOfficialQuality(
      isWiFi: isWiFi,
      fullScreen: _startsFullScreen(autoFullScreenFlag),
    );
    if (quality == null || !isOfficialTrialQuality(quality)) return false;
    final target = OfficialTrialQuality.trialTarget(
      requested: quality,
      available: result.playUrl.dash?.video?.map((v) => v.id) ?? const [],
    );
    final normalAvailable =
        data.dash?.video?.map((item) => item.id) ?? const <int>[];
    if (target == null ||
        !OfficialTrialQuality.canStartWith(
          target: target,
          preferred: quality,
          normalAvailable: normalAvailable,
        )) {
      return false;
    }
    final ctrl = plPlayerController;
    final previous = data;
    final oldVideo = firstVideo;
    final oldQa = currentVideoQa.value;
    final oldAudioQa = currentAudioQa;
    final oldVideoUrl = videoUrl;
    final oldAudioUrl = audioUrl;
    final oldCodec = currentDecodeFormats;
    final oldCacheQa = ctrl.cacheVideoQa;
    final oldVolume = volume;
    final start = defaultST;
    final revision = _officialTrialPresetRevision;
    _officialTrialPrefetch = null;
    _officialTrialPresetPending = false;
    _officialTrialBusy = true;
    final response = result.playUrl
      ..lastPlayTime = previous.lastPlayTime
      ..lastPlayCid = previous.lastPlayCid
      ..clipInfoList = previous.clipInfoList;
    try {
      data = response;
      _officialTrial = result;
      _officialTrialData = response;
      _officialTrialCid = cid.value;
      ctrl.cacheVideoQa = target;
      currentVideoQa.value = VideoQuality.fromCode(target);
      firstVideo = findVideoByQa(target, setCodecs: true);
      _setVideoHeight();
      videoUrl = firstVideo.playUrls.first;
      final audios = response.dash?.audio;
      final audio = audios == null || audios.isEmpty
          ? null
          : VideoUtils.findTargetAudio(audios, ctrl.cacheAudioQa);
      currentAudioQa = audio == null ? null : AudioQuality.fromCode(audio.id);
      audioUrl = audio?.playUrls.firstOrNull;
      volume = response.volume ?? oldVolume;
      await playerInit(
        autoFullScreenFlag: autoFullScreenFlag && _autoPlay.value,
        verifyPlayback: true,
        verifyTimeout: _trialVerifyTimeout,
        verifyTotalTimeout: _trialVerifyTotalTimeout,
        isCancelled: () => !prefetch.isCurrent(),
      );
    } catch (_) {
      if (!prefetch.isCurrent()) return true;
      OfficialTrialPlayback.invalidate(
        account: Accounts.video,
        aid: aid,
        cid: cid.value,
        quality: prefetch.quality,
        voiceBalance: plPlayerController.enableAudioNormalization,
      );
      data = previous;
      _officialTrial = null;
      _officialTrialData = null;
      _officialTrialCid = null;
      currentVideoQa.value = oldQa;
      currentAudioQa = oldAudioQa;
      firstVideo = oldVideo;
      videoUrl = oldVideoUrl;
      audioUrl = oldAudioUrl;
      currentDecodeFormats = oldCodec;
      ctrl.cacheVideoQa = oldCacheQa;
      volume = oldVolume;
      defaultST = start;
      _setVideoHeight();
      try {
        await playerInit(
          autoplay: ctrl.playbackRequested,
          autoFullScreenFlag: autoFullScreenFlag && ctrl.playbackRequested,
          isCancelled: () => !prefetch.isCurrent(),
        );
      } catch (_) {
        if (prefetch.isCurrent()) {
          SmartDialog.showToast('试用及原画质均加载失败，请检查网络后重试');
        }
      }
    } finally {
      _officialTrialBusy = false;
      // Automatic fullscreen entry must not spend another trial after a lower
      // returned tier or media fallback. A different screen preset still applies.
      if (prefetch.isCurrent() &&
          (revision == _officialTrialPresetRevision ||
              _preferredOfficialQuality(
                    isWiFi: isWiFi,
                    fullScreen: ctrl.isFullScreen.value,
                  ) ==
                  target)) {
        _officialTrialPresetPending = false;
      }
    }
    return true;
  }

  Future<void> tryOfficialQuality({
    required int quality,
    bool persist = true,
  }) async {
    if (_officialTrialBusy || _unlocking || _bgQaSwitching || isQuerying) {
      return;
    }
    if (!Pref.officialQualityTrial) {
      SmartDialog.showToast('请先在设置 → 实验室开启官方画质试用');
      return;
    }
    if (!canTryOfficialQuality) {
      SmartDialog.showToast('官方画质试用目前支持普通投稿视频');
      return;
    }
    final account = Accounts.video;
    if (!account.isLogin || account.accessKey?.isNotEmpty != true) {
      SmartDialog.showToast('请先为播放账号登录 App 凭证');
      return;
    }
    if (currLang.value?.isNotEmpty == true) {
      SmartDialog.showToast('请先切回原始音轨后再试用官方画质');
      return;
    }
    _officialTrialBusy = true;
    cancelBackgroundHighQuality();
    final requestId = ++_officialTrialRequest;
    final generation = _qualityGen;
    final currentCid = cid.value;
    final currentBvid = bvid;
    final previous = data;
    bool isCurrent() =>
        !isClosed &&
        requestId == _officialTrialRequest &&
        generation == _qualityGen &&
        cid.value == currentCid &&
        bvid == currentBvid &&
        plPlayerController.cid == currentCid &&
        plPlayerController.bvid == currentBvid &&
        Pref.officialQualityTrial &&
        identical(account, Accounts.video);
    if (persist) {
      SmartDialog.showToast(
        '正在切换 ${VideoQuality.fromCode(quality).shortDesc}…',
      );
    }
    var requestQuality = quality;
    try {
      final prefetch = _officialTrialPrefetch;
      _officialTrialPrefetch = null;
      final reuse =
          prefetch != null &&
          !prefetch.request.isFailed &&
          OfficialTrialQuality.canReusePrefetch(
            requested: prefetch.quality,
            target: quality,
          ) &&
          prefetch.isCurrent();
      if (reuse) requestQuality = prefetch.quality;
      final result = await (reuse
          ? prefetch.request.resolve()
          : OfficialTrialPlayback.request(
              account: account,
              aid: aid,
              cid: currentCid,
              quality: quality,
              voiceBalance: plPlayerController.enableAudioNormalization,
            ));
      if (!isCurrent() || !identical(previous, data)) return;
      final response = result.playUrl;
      final target = OfficialTrialQuality.trialTarget(
        requested: quality,
        available: response.dash?.video?.map((v) => v.id) ?? const [],
      );
      if (target == null) {
        throw const FormatException('官方未下发目标高画质');
      }
      final ctrl = plPlayerController;
      if (ctrl.videoPlayerController == null) {
        throw const FormatException('请先开始播放，再试用高画质');
      }
      final position = Duration(milliseconds: ctrl.positionInMilliseconds);
      final wasPlaying = ctrl.playbackRequested;
      final oldQa = currentVideoQa.value;
      final oldAudioQa = currentAudioQa;
      final oldVideo = firstVideo;
      final oldVideoUrl = videoUrl;
      final oldAudioUrl = audioUrl;
      final oldCodec = currentDecodeFormats;
      final oldCacheQa = ctrl.cacheVideoQa;
      final oldVolume = volume;
      final oldTrial = _officialTrial;
      final oldTrialData = _officialTrialData;
      final oldTrialCid = _officialTrialCid;
      response
        ..lastPlayTime = previous.lastPlayTime
        ..lastPlayCid = previous.lastPlayCid
        ..clipInfoList = previous.clipInfoList;
      data = response;
      _officialTrial = result;
      _officialTrialData = response;
      _officialTrialCid = currentCid;
      _prepareQualitySource(target);
      final audio = response.dash?.audio;
      final selectedAudio =
          audio?.where((a) => a.id == oldAudioQa?.code).firstOrNull ??
          audio?.firstOrNull;
      currentAudioQa = selectedAudio == null
          ? null
          : AudioQuality.fromCode(selectedAudio.id);
      audioUrl = selectedAudio?.playUrls.firstOrNull;
      videoUrl = firstVideo.playUrls.first;
      volume = response.volume ?? oldVolume;
      try {
        await ctrl.swapSource(
          _networkSource(),
          seekTo: position,
          play: wasPlaying,
          verifyPlayback: true,
          verifyTimeout: _trialVerifyTimeout,
          verifyTotalTimeout: _trialVerifyTotalTimeout,
          isCancelled: () => !isCurrent(),
        );
        if (!isCurrent()) return;
        ctrl.currentVolume.value = volume;
        ctrl.applyAudioNormalization();
        if (persist) {
          await persistVideoQa(target);
          SmartDialog.showToast('画质已变为：${currentVideoQa.value!.desc}');
        }
      } catch (_) {
        if (!isCurrent()) return;
        OfficialTrialPlayback.invalidate(
          account: account,
          aid: aid,
          cid: currentCid,
          quality: requestQuality,
          voiceBalance: plPlayerController.enableAudioNormalization,
        );
        data = previous;
        _officialTrial = oldTrial;
        _officialTrialData = oldTrialData;
        _officialTrialCid = oldTrialCid;
        currentVideoQa.value = oldQa;
        currentAudioQa = oldAudioQa;
        firstVideo = oldVideo;
        videoUrl = oldVideoUrl;
        audioUrl = oldAudioUrl;
        currentDecodeFormats = oldCodec;
        ctrl.cacheVideoQa = oldCacheQa;
        volume = oldVolume;
        ctrl.currentVolume.value = oldVolume;
        try {
          await ctrl.swapSource(
            _networkSource(),
            seekTo: position,
            play: ctrl.playbackRequested,
            verifyPlayback: true,
            verifyTimeout: _trialVerifyTimeout,
            verifyTotalTimeout: _trialVerifyTotalTimeout,
            isCancelled: () => !isCurrent(),
          );
        } catch (_) {
          throw const FormatException('试用及原画质均加载失败，请检查网络后重试');
        }
        if (!isCurrent()) return;
        throw const FormatException('官方高画质媒体加载失败，已恢复原画质');
      }
    } catch (e) {
      if (!isCurrent()) return;
      final message = e is FormatException ? e.message : '官方试用请求或切换失败，请重试';
      SmartDialog.showToast(message, displayTime: const Duration(seconds: 5));
    } finally {
      _officialTrialBusy = false;
      if (_officialTrialPresetPending) unawaited(_applyOfficialTrialPreset());
    }
  }

  void _clearOfficialTrial() {
    _officialTrialPresetRevision++;
    _officialTrialRequest++;
    _officialTrial = null;
    _officialQualityData = null;
    _officialTrialData = null;
    _officialTrialCid = null;
    _officialTrialPresetPending = false;
    _officialTrialPrefetch = null;
  }

  Future<LoadingState<PlayUrlModel>> _getVideoUrl(int quality) {
    return VideoHttp.videoUrl(
      cid: cid.value,
      bvid: bvid,
      qn: quality,
      duration: _knownDuration,
      epid: epId,
      seasonId: seasonId,
      tryLook: plPlayerController.tryLook,
      videoType: _actualVideoType ?? videoType,
      language: currLang.value,
      voiceBalance: plPlayerController.enableAudioNormalization,
    );
  }

  /// 解锁 / 后台切换成功后补写 playurl 短时缓存。
  ///
  /// 这两条路径直接调 [HighQualityPlayback.request]，绕开了 [VideoHttp.videoUrl]，
  /// 因此不会自动写缓存。不补这一步，退出视频再进来时 `_queryVideoUrl` 会
  /// 再打一次远端（多扣一次解析额度），直到那次成功才由 videoUrl 自己 put。
  /// key 必须与起播那次请求完全一致（qn 固定 [VideoQuality.hdrVivid]），
  /// 否则下次 `_getVideoUrl` 拼出的 key 对不上。
  void _cacheUnlockedPlayUrl(int forCid, PlayUrlModel data) {
    if (!Pref.enablePlayUrlCache) return;
    PlayUrlCache.put(
      PlayUrlCache.key(
        cid: forCid,
        bvid: bvid,
        epid: epId,
        seasonId: seasonId,
        qn: VideoQuality.hdrVivid.code,
        language: currLang.value,
        tryLook: plPlayerController.tryLook,
        videoType: (_actualVideoType ?? videoType).name,
        voiceBalance: plPlayerController.enableAudioNormalization,
        fallback: false,
      ),
      data,
    );
  }

  Future<void> _supplementVideoQualities() async {
    // 本方法已改为后台执行：await 期间可能已切分P/换视频，
    // 因此必须锁定当前这集的 data，避免把上一集的流并进新视频（或对新视频空 dash 解引用）
    final current = data;
    final quality = current.missingVideoQualityBelowHighest;
    if (quality == -1) return;
    final result = await _getVideoUrl(quality);
    if (!identical(current, data)) return; // 期间已切换数据源，丢弃过期结果
    if (result case Success(:final response)) {
      current.dash?.video?.merge(response.dash?.video);
    }
  }

  // ===== 全屏后解析并切换高画质（两阶段加载） =====
  //
  // 第一阶段：起播只请求官方 playurl，不等待第三方服务；
  // 第二阶段：停留门槛满足后并行解析与等待缓冲，安全窗口内静默切源续播。
  // 切换失败自动回退原画质；手动改画质 / 切集 / 离开页面都会取消挂起任务。

  /// 停留计时器：到点置 [_dwellSatisfied] 并尝试一次后台解析。
  /// 页面销毁 / 切集 / 换数据源都会经 [cancelBackgroundHighQuality] 取消。
  Timer? _dwellTimer;

  /// 是否已满足停留门槛。与是否全屏无关：全屏也要停满设置值。
  bool _dwellSatisfied = false;

  Timer? _bgQaProbe;

  /// 事件驱动的就绪观察者：订阅播放位置 / 缓冲 / 卡顿 / 全屏，
  /// 只在相关值真的变化时才检查一次，取代原来 500ms 的盲轮询。
  List<Worker> _bgQaWorkers = const [];

  int _bgQaGeneration = 0;
  int? _bgQaTriedCid;
  int? _bgQaPendingCid;
  bool _bgQaSwitching = false;

  /// 满足触发条件后提前发出的远端请求：解析不必等缓冲充足，
  /// 只有换流需要，因此请求与「等首帧/缓冲」并行跑，省掉一次串行等待。
  Future<PlayUrlModel?>? _bgQaRequest;

  /// [_bgQaRequest] 对应的 cid，用于丢弃切集后过期的结果。
  int? _bgQaRequestCid;

  /// 手动解锁进行中：提示可穿透，避免重复触发两次切源
  bool _unlocking = false;

  /// 「正在解锁」提示的 dialog tag：只关自己，不误伤别的 toast
  static const String _unlockTipTag = 'highQualityUnlockTip';

  /// 数据源代次：切集 / 重载时递增，用于丢弃过期的解锁结果
  int _qualityGen = 0;

  /// 起播后登记一次自动切换资格。
  ///
  /// 两个开关的分工是「什么时候开始解析」，不是「什么时候换流」：
  /// - 只开「全屏后开始解析并切换」：进全屏才开始解析并等缓冲；
  /// - 开「打开视频即解析」：起播后满足停留时间就发远端请求（半屏也发），
  ///   但**换流一律等全屏**，半屏只把流准备好放着。
  ///
  /// 停留门槛（[Pref.highQualityPlaybackDelaySeconds]）对全屏与半屏一视同仁：
  /// 只有停满设置秒数才解析，全屏不享有跳过等待的特权。
  void _scheduleBackgroundHighQuality() {
    if (!isUgc || isFileSource || _officialTrialBusy || _usesOfficialTrial)
      return;
    // 两个开关任一打开都算启用：「打开视频即解析」可单独生效
    if (!Pref.highQualityPlaybackOnStartup && !Pref.highQualityPlaybackOnOpen) {
      return;
    }
    if (!HighQualityPlayback.configured) return;
    if (HighQualityPlayback.isUnlocked(cid.value)) return;
    if (_bgQaTriedCid == cid.value) return;
    final targetCid = cid.value;
    _bgQaPendingCid = targetCid;

    // 停留门槛：先起一个可配置的计时器，到点才允许解析。
    // 误触进来看两眼就退出不该扣次数，所以这里不发请求，只登记资格。
    _startDwellTimer(targetCid);
  }

  /// 启动「停留满 [Pref.highQualityPlaybackDelaySeconds] 秒才解析」的计时。
  ///
  /// 同一集只保留一个计时器：重复进入（重载 / 从下层页面返回）会先取消
  /// 旧的再起新的，因此反复进出永远是「从 0 开始」。
  /// 设置为 0 时立即放行，等价于旧行为。
  void _startDwellTimer(int targetCid) {
    _dwellTimer?.cancel();
    _dwellTimer = null;
    _dwellSatisfied = false;
    final seconds = Pref.highQualityPlaybackDelaySeconds;
    if (seconds <= 0) {
      _dwellSatisfied = true;
      _armIfAllowed();
      return;
    }
    _dwellTimer = Timer(Duration(seconds: seconds), () {
      _dwellTimer = null;
      // 到点时页面可能已销毁 / 已切集，两个都要挡住
      if (isClosed || cid.value != targetCid) return;
      if (_bgQaPendingCid != targetCid) return;
      if (_bgQaTriedCid == targetCid) return;
      _dwellSatisfied = true;
      _armIfAllowed();
    });
  }

  /// 满足停留门槛后按原规则决定是否立刻开始等缓冲：
  /// 开了「打开视频即解析」不必等全屏，否则要等用户进全屏。
  void _armIfAllowed() {
    if (Pref.highQualityPlaybackOnOpen ||
        plPlayerController.isFullScreen.value) {
      _armBackgroundHighQuality();
    }
  }

  /// 开始观察缓冲：满足「已出画面 + 缓冲 ≥3s + 不卡顿」就静默切换。
  void _armBackgroundHighQuality() {
    // 全屏与半屏一视同仁：都要等满设置的停留时间
    if (!_dwellSatisfied) return;
    // 该视频没有可解锁的档位：不请求、不提示（起播即全屏的路径据此跳过）
    if (!_hasUnlockableQuality) return;
    // 手动解锁 / 后台切源进行中，别叠加第二次重开
    if (_unlocking || _bgQaSwitching) return;
    final pendingCid = _bgQaPendingCid;
    if (pendingCid == null || pendingCid != cid.value) return;
    if (_bgQaTriedCid == cid.value) return;
    if (_bgQaProbe != null) return;

    final generation = ++_bgQaGeneration;
    // 两种模式都让解析与缓冲等待并行；全屏模式仍须先进入全屏，
    // 且上面的停留门槛仍然生效。换流仍由 [_bgQaReady] 把关。
    if (Pref.highQualityPlaybackOnOpen ||
        plPlayerController.isFullScreen.value) {
      _prefetchBackgroundRequest(pendingCid);
    }

    void trySwitch() {
      if (generation != _bgQaGeneration ||
          isClosed ||
          _bgQaPendingCid != cid.value) {
        _stopBackgroundProbe();
        return;
      }
      if (!_bgQaReady) return;
      _stopBackgroundProbe();
      _bgQaTriedCid = pendingCid;
      unawaited(_runBackgroundHighQuality(generation));
    }

    // 事件驱动：位置 / 缓冲 / 卡顿 / 全屏任一变化才检查一次。
    // 原来 500ms 盲轮询最多要白等 500ms 才可能命中条件。
    _bgQaWorkers = [
      everAll([
        plPlayerController.position,
        plPlayerController.buffered,
        plPlayerController.isBuffering,
        plPlayerController.isFullScreen,
      ], (_) => trySwitch()),
    ];
    // 兜底：30 秒内一个值都没变化时也要退出观察，别把 Worker 挂到页面销毁
    _bgQaProbe = Timer(const Duration(seconds: 30), () {
      if (generation == _bgQaGeneration) _stopBackgroundProbe();
    });
    // 立即判一次：进全屏时条件可能早已满足，等不到下一次变化事件
    trySwitch();
  }

  /// 停掉就绪观察（Worker + 兜底 Timer），不改变 [_bgQaTriedCid] 资格。
  void _stopBackgroundProbe() {
    _bgQaProbe?.cancel();
    _bgQaProbe = null;
    for (final worker in _bgQaWorkers) {
      worker.dispose();
    }
    _bgQaWorkers = const [];
  }

  /// 退出全屏：停掉观察但保留资格，下次进全屏再试。
  void _pauseBackgroundHighQuality() {
    _stopBackgroundProbe();
  }

  /// 触发条件满足后提前发起远端解析，与首帧/缓冲等待并行。
  ///
  /// 请求本身不依赖播放器状态，唯一需要缓冲充足的是随后的换流，
  /// 因此把它从「等首帧稳定 + 缓冲充足」之后挪到之前，两件事并行。
  /// 同一集只发一次；失败返回 null，由 [_runBackgroundHighQuality] 静默回退。
  void _prefetchBackgroundRequest(int forCid) {
    // 并行化后也要在请求前检查，避免已有目标画质时浪费解析额度。
    if ((currentVideoQa.value?.code ?? 0) >= Pref.highQualityPlaybackQuality) {
      return;
    }
    if (_bgQaRequest != null && _bgQaRequestCid == forCid) return;
    _bgQaRequestCid = forCid;
    _bgQaRequest = HighQualityPlayback.request(
      bvid: bvid,
      cid: forCid,
      localDurationMs: _knownDuration,
    );
  }

  /// 切源前的安全窗口：已出画面、缓冲充足、不在卡顿 / 小窗 / 其他切换中。
  bool get _bgQaReady {
    final ctrl = plPlayerController;
    if (ctrl.processing || _bgQaSwitching) return false;
    if (ctrl.isPipMode) return false;
    // 换流只在全屏发生：「打开视频即解析」只负责把流提前解析好，
    // 半屏（含 PiP）期间绝不换源，避免用户看着看着画面突然重开。
    if (!ctrl.isFullScreen.value) return false;
    // 退到后台时不动播放器，避免把后台播放的音频打断
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return false;
    }
    if (!ctrl.dataStatus.loaded) return false;
    if (ctrl.isBuffering.value) return false;
    if (!ctrl.playerStatus.isPlaying && !ctrl.playerStatus.isPaused) {
      return false;
    }
    // buffered 是缓存终点；按当前进度与倍速换算实际还能播放多久。
    if (ctrl.isSeeking.value || ctrl.positionInMilliseconds < 500) return false;
    return ctrl.playableBuffer >= const Duration(seconds: 3);
  }

  /// 取消自动切换资格（手动改画质、切集、离开页面时调用）。
  void cancelBackgroundHighQuality() {
    _bgQaGeneration++;
    _stopBackgroundProbe();
    _stopDwellTimer();
    _bgQaPendingCid = null;
    // 丢弃自动换流引用；服务层仍共享解析，手动解锁可以接续同一次请求。
    _bgQaRequest = null;
    _bgQaRequestCid = null;
  }

  /// 停掉停留计时并复位门槛。下次 [_scheduleBackgroundHighQuality]
  /// 会重新从 0 开始计时，反复进出不会被累计。
  void _stopDwellTimer() {
    _dwellTimer?.cancel();
    _dwellTimer = null;
    _dwellSatisfied = false;
  }

  Future<void> _runBackgroundHighQuality(int generation) async {
    // 全屏默认画质等路径已经达到目标，不再浪费一次解析
    if ((currentVideoQa.value?.code ?? 0) >= Pref.highQualityPlaybackQuality) {
      return;
    }
    final current = data;
    final currentCid = cid.value;
    // 上限只表示「不超过」：提示用当前视频实际可能达到的档位，
    // 视频最高只有 1080P60 时不该显示设置里的 HDR 真彩
    final cap = Pref.highQualityPlaybackQuality;
    final localVideos = current.dash?.video;
    final localTop = localVideos == null || localVideos.isEmpty
        ? (currentVideoQa.value?.code ?? cap)
        : localVideos.map((e) => e.id).reduce(max);
    final expectedQa = localTop < cap ? localTop : cap;
    final targetDesc = VideoQuality.fromCode(expectedQa).desc;
    try {
      // 请求已在等缓冲期间发出，这里直接复用，
      // 不再重复消耗一次解析；没有预取（或切了集）才现发一次。
      final prefetched = _bgQaRequestCid == currentCid ? _bgQaRequest : null;
      _bgQaRequest = null;
      _bgQaRequestCid = null;
      final remote =
          await (prefetched ??
              HighQualityPlayback.request(
                bvid: bvid,
                cid: currentCid,
                localDurationMs: _knownDuration,
              ));
      // 失败静默回退：保持官方流，原因留在 HighQualityPlayback.lastStatus
      if (remote == null) {
        return;
      }
      if (generation != _bgQaGeneration ||
          isClosed ||
          !identical(current, data) ||
          _dataCid != currentCid ||
          cid.value != currentCid) {
        return;
      }

      // 只 merge 不替换：低画质档位保留，切换失败可直接回退
      current.dash?.video?.merge(remote.dash?.video);
      current.dash?.audio?.merge(remote.dash?.audio);

      final videos = current.dash?.video;
      if (videos == null || videos.isEmpty) return;
      final top = videos.map((e) => e.id).reduce(max);
      final target = Pref.highQualityPlaybackQuality;
      final qa = target <= top ? target : top;
      if (qa <= (currentVideoQa.value?.code ?? 0)) return;

      if (!await _switchQualitySilently(qa, generation)) {
        return;
      }
      // 补写短时缓存：退出再进来时直接命中，不再多打一次远端解析
      _cacheUnlockedPlayUrl(currentCid, current);
    } finally {
      // 后台静默解锁不打扰用户：不加提示 pill、不弹剩余次数 toast，
      // 实际档位以画质菜单为准，失败原因留在 HighQualityPlayback.lastStatus
      if (kDebugMode) {
        debugPrint('[HighQuality] 后台解锁 $targetDesc 结束');
      }
    }

    // 后台切换同样消耗一次解析，刷新设置页显示的剩余次数（不弹提示）
    unawaited(
      HighQualityPlayback.refreshRemaining().timeout(
        const Duration(seconds: 3),
        onTimeout: () => null,
      ),
    );
  }

  /// 静默切画质：隐藏加载指示器、保留播放位置与暂停状态，失败回退。
  Future<bool> _switchQualitySilently(int quality, int generation) async {
    final ctrl = plPlayerController;
    final wasPlaying = ctrl.playerStatus.isPlaying;
    final oldPosition = Duration(milliseconds: ctrl.positionInMilliseconds);
    final oldQa = currentVideoQa.value;
    final oldVideoUrl = videoUrl;
    final oldFirstVideo = firstVideo;
    final oldDecodeFormats = currentDecodeFormats;
    final oldCacheQa = ctrl.cacheVideoQa;
    final oldDefaultST = defaultST;
    final oldAutoPlay = _autoPlay.value;

    _bgQaSwitching = true;
    ctrl.suppressBufferingIndicator.value = true;
    var cancelled = false;
    try {
      defaultST = null;
      _prepareQualitySource(quality);
      playedTime = oldPosition;

      bool ok = false;
      // 无缝换流成功时位置已由 swapSource 精确对齐，跳过下面的 drift 补偿
      var seamless = false;
      try {
        seamless = await ctrl
            .swapSource(
              _networkSource(),
              seekTo: oldPosition,
              play: wasPlaying,
              prefetch: true,
              isCancelled: () => generation != _bgQaGeneration || isClosed,
            )
            .timeout(const Duration(seconds: 15));
        ok = ctrl.dataStatus.value != DataStatus.error;
      } catch (_) {
        ok = false;
      }

      // 期间被手动改画质 / 切集 / 关闭页面接管：交给新操作，既不加 seek 也不回退，
      // 否则会把用户刚选的画质或新一集的数据源覆盖回旧值
      cancelled = generation != _bgQaGeneration || isClosed;

      if (cancelled) {
        return false;
      } else if (ok) {
        // 切换期间用户拖过进度：以用户给出的位置为准
        final drift = (ctrl.positionInMilliseconds - oldPosition.inMilliseconds)
            .abs();
        if (!seamless && drift > 3000) {
          // seek 重构后不再等待 duration：切源刚完成时 duration 可能为 0，
          // 直接 seek 会无效并回到 0 秒，这里等到 duration 就绪再试。
          if (ctrl.duration.value == 0) {
            try {
              await ctrl.duration.stream
                  .firstWhere((d) => d > 0)
                  .timeout(const Duration(seconds: 3));
            } catch (_) {
              // 超时就直接尝试，避免卡住切换流程
            }
          }
          await ctrl.seekTo(oldPosition);
        }
        return true;
      } else {
        // 回退：恢复原数据源与画质，位置、播放状态保持不变
        currentVideoQa.value = oldQa;
        videoUrl = oldVideoUrl;
        firstVideo = oldFirstVideo;
        currentDecodeFormats = oldDecodeFormats;
        ctrl.cacheVideoQa = oldCacheQa;
        defaultST = null;
        playedTime = oldPosition;
        try {
          await playerInit(autoplay: wasPlaying)
              .timeout(const Duration(seconds: 15));
        } catch (_) {
          SmartDialog.showToast('画质切换失败，请点击画面重载');
        }
        return false;
      }
    } finally {
      // 被接管时不能再写回旧值：新一集可能已经设置了新的 defaultST / 自动播放
      if (!cancelled) {
        defaultST = oldDefaultST;
        _autoPlay.value = oldAutoPlay;
      }
      ctrl.suppressBufferingIndicator.value = false;
      _bgQaSwitching = false;
    }
  }

  /// 用户点了本地没有的档位：按需向高画质服务解析，成功后并入 dash 并立即切换。
  ///
  /// 起播永远走官方流；自动切换见 [_scheduleBackgroundHighQuality]，
  /// 这里只处理用户的手动选择。
  ///
  /// 返回 null 表示已成功切换；否则返回可直接提示给用户的原因。
  /// 之所以要确认目标档位确实存在：`findVideoByQa` 在找不到时会静默回退到最高可用档，
  /// 直接用 bool 返回会出现「提示已切到 4K、实际播的是 1080P」。
  Future<String?> unlockQuality(int quality) async {
    final current = data;
    final currentCid = cid.value;
    final generation = _qualityGen;
    final remote = await HighQualityPlayback.request(
      bvid: bvid,
      cid: currentCid,
      localDurationMs: current.timeLength,
    );
    if (remote == null) {
      return HighQualityPlayback.lastStatus ?? '解锁失败（未知原因）';
    }
    // 期间已切集 / 换视频，丢弃过期结果
    if (!identical(current, data) ||
        _dataCid != currentCid ||
        cid.value != currentCid ||
        generation != _qualityGen) {
      return '视频已切换，解锁结果已丢弃';
    }
    current.dash?.video?.merge(remote.dash?.video);
    current.dash?.audio?.merge(remote.dash?.audio);

    final videos = current.dash?.video;
    // 显式取最大档位 id，不依赖 dash.video「首元素为最高档」的服务端排序约定
    final ids = videos?.map((e) => e.id);
    final top = (ids == null || ids.isEmpty) ? null : ids.reduce(max);
    if (top == null) return '服务端未返回可用画质';
    // 上限只表示「不超过」：视频没有目标档位时自动降到它支持的最高档
    final effective = quality <= top ? quality : top;
    if (effective <= (currentVideoQa.value?.code ?? 0)) {
      return '当前已是最高可用画质（${VideoQuality.fromCode(effective).desc}）';
    }

    // 切换前的状态，失败时原样恢复
    final oldQa = currentVideoQa.value;
    final oldVideoUrl = videoUrl;
    final oldFirstVideo = firstVideo;
    final oldDecodeFormats = currentDecodeFormats;
    final oldCacheQa = plPlayerController.cacheVideoQa;

    _autoPlay.value = true;
    _prepareQualitySource(effective);

    var switched = false;
    try {
      await playerInit(autoplay: true).timeout(const Duration(seconds: 15));
      switched = plPlayerController.dataStatus.value != DataStatus.error;
    } catch (_) {
      switched = false;
    }

    // 期间切集 / 重载：让当前这一集重新加载，避免被这次切源覆盖
    if (generation != _qualityGen || cid.value != currentCid) {
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 300), () {
          if (!isClosed) queryVideoUrl();
        }),
      );
      return '视频已切换，解锁结果已丢弃';
    }

    if (!switched) {
      // 回退到切换前的数据源，界面与实际保持一致
      currentVideoQa.value = oldQa;
      videoUrl = oldVideoUrl;
      firstVideo = oldFirstVideo;
      currentDecodeFormats = oldDecodeFormats;
      plPlayerController.cacheVideoQa = oldCacheQa;
      playedTime = Duration(
        milliseconds: plPlayerController.positionInMilliseconds,
      );
      try {
        await playerInit(autoplay: true).timeout(const Duration(seconds: 15));
      } catch (_) {
        // 回退也失败：保留错误提示，交给用户点击画面重载
      }
      return '画质切换失败，已保留原画质';
    }

    persistVideoQa(effective);
    // 补写短时缓存：退出再进来时直接命中，不再多打一次远端解析
    _cacheUnlockedPlayUrl(currentCid, current);
    return null;
  }

  /// 切画质前的公共准备：选中目标流并同步 UI 状态（不触发加载）
  void _prepareQualitySource(int quality) {
    final newQa = VideoQuality.fromCode(quality);
    plPlayerController
      ..cacheVideoQa = newQa.code
      ..isBuffering.value = false
      ..buffered.value = 0;
    currentVideoQa.value = newQa;
    playedTime = Duration(
      milliseconds: plPlayerController.positionInMilliseconds,
    );
    firstVideo = findVideoByQa(quality, setCodecs: true);
    videoUrl = VideoUtils.getCdnUrl(firstVideo.playUrls);
  }

  /// 解锁高画质的统一 UI 出口：loading → [unlockQuality] → 剩余解析次数提示。
  /// 画质菜单（header_control / pl_player）共用，避免交互逻辑双份漂移。
  /// 前置的可用性/冷却检查和菜单关闭（Get.back）由各调用方自行处理。
  Future<void> unlockQualityWithFeedback(int quality) async {
    // loading 可穿透：不加锁的话连点会并发两次切源
    if (_unlocking || _officialTrialBusy) return;
    _unlocking = true;
    try {
      // 手动优先：取消自动切换；解析请求由服务层复用，避免重复请求/重开。
      cancelBackgroundHighQuality();
      // 与自动切换一致：按当前视频已知的最高档位提示，不用设置的上限
      final localVideos = data.dash?.video;
      final localTop = localVideos == null || localVideos.isEmpty
          ? (currentVideoQa.value?.code ?? quality)
          : localVideos.map((e) => e.id).reduce(max);
      final expectedQa = localTop < quality ? localTop : quality;
      final desc = VideoQuality.fromCode(expectedQa).desc;
      final startedAt = DateTime.now();
      // 手动点击必须有反馈：底部居中、带转圈的小 pill（不占画面中心）；
      // 兜底 30s：请求最坏 ~10.5s + 一次切源 15s，正常路径由下面的 dismiss 关闭。
      unawaited(_showUnlockTip('正在解锁 $desc…'));
      final error = await unlockQuality(quality).catchError(
        (Object e) => '解锁异常：${HighQualityPlayback.friendlyError(e)}',
      );
      // 请求/切源过快时让提示至少停留 350ms，避免一闪而过
      const minLoading = Duration(milliseconds: 350);
      final elapsed = DateTime.now().difference(startedAt);
      if (elapsed < minLoading) {
        await Future<void>.delayed(minLoading - elapsed);
      }
      // 只关自己的 pill：默认的 smart 会先关掉最顶层弹窗（可能是别的 toast）
      await SmartDialog.dismiss(tag: _unlockTipTag);
      if (isClosed) return;

      if (error != null) {
        SmartDialog.showToast(error, displayTime: const Duration(seconds: 2));
        return;
      }

      // 切源已完成：只报剩余次数，不显示「已解锁并切换到 X」，
      // 实际档位以画质菜单为准
      final remaining = await HighQualityPlayback.refreshRemaining().timeout(
        const Duration(seconds: 3),
        onTimeout: () => null,
      );
      if (isClosed) return;
      SmartDialog.showToast(
        remaining == null ? '剩余解析次数获取失败' : '今日剩余解析次数 $remaining 次',
      );
    } finally {
      _unlocking = false;
    }
  }

  /// 「正在解锁」提示：底部居中、带转圈的轻量 pill，与结果 toast 同一落点。
  /// 走带 tag 的 dialog 而不是 toast，避免被 SmartToastType.onlyRefresh 顶掉，
  /// 也不会误关其它 toast。
  Future<void> _showUnlockTip(
    String msg, {
    Duration displayTime = const Duration(seconds: 30),
  }) async {
    await SmartDialog.dismiss(tag: _unlockTipTag);
    if (isClosed) return;
    SmartDialog.show(
      tag: _unlockTipTag,
      alignment: Alignment.bottomCenter,
      displayTime: displayTime,
      animationType: SmartAnimationType.fade,
      usePenetrate: true,
      maskColor: Colors.transparent,
      builder: (context) => _buildUnlockTip(context, msg),
    );
  }

  Widget _buildUnlockTip(BuildContext context, String msg) {
    final colorScheme = ColorScheme.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(30, 0, 30, 50),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.92),
        borderRadius: const BorderRadius.all(Radius.circular(20)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation(colorScheme.primary),
            ),
          ),
          Flexible(
            child: Text(
              msg,
              style: TextStyle(color: colorScheme.onSurface, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Volume? volume;

  // 视频链接
  /// TODO: merge [DownloadHttp.getVideoUrl].
  Future<void> queryVideoUrl({
    bool fromReset = false,
    bool reinitializePlayer = true,
    bool autoFullScreenFlag = false,
  }) async {
    _clearOfficialTrial();
    // 新数据源会覆盖当前播放，先作废旧的后台高画质任务
    cancelBackgroundHighQuality();
    // 数据源代次 +1：正在进行的解锁结果到这里就作废
    _qualityGen++;
    // 手动重载允许对同一条视频再试一次
    if (fromReset) {
      _bgQaTriedCid = null;
    }
    if (isFileSource) {
      return initPlayerIfNeeded(autoFullScreenFlag);
    }
    if (isQuerying) {
      return;
    }
    isQuerying = true;
    try {
      if (_lastQueryBvid != bvid || _lastQueryCid != cid.value) {
        // 跨视频/分P时重置画质缓存，确保根据半屏/全屏设置重新选择默认画质。
        // resetTempSettings 在 setDataSource 中执行（HTTP 请求之后），
        // 此处提前重置使得 cacheVideoQa == null 分支能正确初始化。
        if (PlatformUtils.isMobile || Platform.isLinux) {
          plPlayerController.cacheVideoQa = null;
        }
        _lastQueryBvid = bvid;
        _lastQueryCid = cid.value;
      }
      await _queryVideoUrl(fromReset, autoFullScreenFlag, reinitializePlayer);
    } finally {
      isQuerying = false;
    }
    if (reinitializePlayer) {
      await _applyOfficialTrialPreset();
    }
  }

  @pragma('vm:prefer-inline')
  Future<void> _queryVideoUrl(
    bool fromReset,
    bool autoFullScreenFlag,
    bool reinitializePlayer,
  ) async {
    final generation = _qualityGen;
    final playInfoLoad = _beginPlayInfoLoad();
    // playurl 不依赖 WiFi 判定，先发出去，和后面的平台通道检查并行。
    final urlFuture = _getVideoUrl(VideoQuality.hdrVivid.code);
    bool? netIsWiFi;
    if (!_autoPlayNetworkChecked) {
      _autoPlayNetworkChecked = true;
      if (PlatformUtils.isMobile && _autoPlay.value && Pref.autoPlayWifiOnly) {
        netIsWiFi = await ConnectivityUtils.isWiFi;
        if (!netIsWiFi) {
          _autoPlay.value = false;
        }
      }
    }
    final prepareTrial =
        reinitializePlayer &&
        canTryOfficialQuality &&
        _isCurrentPlayInfoLoad(playInfoLoad) &&
        generation == _qualityGen;
    final waitForNetwork =
        PlatformUtils.isMobile &&
        netIsWiFi == null &&
        Pref.defaultVideoQa != Pref.defaultVideoQaCellular;
    if (prepareTrial && _shouldInitPlayer) {
      unawaited(
        plPlayerController.preparePlayer().catchError((Object e, StackTrace s) {
          Utils.reportError(e, s);
        }),
      );
      if (!waitForNetwork) _prefetchPresetTrial(isWiFi: netIsWiFi);
    }
    if (plPlayerController.enableSponsorBlock && isBlock && !fromReset) {
      querySponsorBlock(bvid: bvid, cid: cid.value);
    }
    if (PlatformUtils.isMobile ||
        Platform.isLinux ||
        plPlayerController.cacheVideoQa == null) {
      final isWiFi = netIsWiFi ??= await ConnectivityUtils.isWiFi;
      if (plPlayerController.cacheVideoQa == null) {
        final fsQa = isWiFi ? Pref.defaultVideoQa : Pref.defaultVideoQaCellular;
        final halfScreenQa = Pref.defaultVideoQaHalfScreen;
        plPlayerController
          // 半屏与蜂窝是两个正交的画质上限，同时命中取较低者（docs/adr/0002）
          ..cacheVideoQa =
              !plPlayerController.isFullScreen.value && halfScreenQa != null
              ? min(halfScreenQa, fsQa)
              : fsQa
          ..cacheAudioQa = isWiFi
              ? Pref.defaultAudioQa
              : Pref.defaultAudioQaCellular;
      }
      preferCodecs = isWiFi ? Pref.preferCodecs : Pref.preferCodecsCellular;
    }

    if (prepareTrial &&
        waitForNetwork &&
        _isCurrentPlayInfoLoad(playInfoLoad) &&
        generation == _qualityGen) {
      _prefetchPresetTrial(isWiFi: netIsWiFi);
    }

    final result = await urlFuture;
    if (!_isCurrentPlayInfoLoad(playInfoLoad) || generation != _qualityGen) {
      return;
    }

    if (result case Success(:final response)) {
      data = response;
      _officialQualityData = response;
      _dataCid = cid.value;
      // 在补画质 / 解锁 merge 之前快照：本条视频是否真有可解锁的高档位。
      // 之后 dash.video 会被补画质和远端解锁合并，档位差集会变小甚至归零，
      // 那属于「已经拿到」，不代表这条视频本来没有可解锁档位。
      _hasLockedQualityTier = response.hasLockedQualityTier;
      // 补画质不阻塞首帧：后台补齐后直接 merge 进 data.dash
      if (data.dash != null) {
        unawaited(
          _supplementVideoQualities().catchError((Object e, StackTrace s) {
            Utils.reportError(e, s);
          }),
        );
      }

      languages.value = data.language?.items;
      currLang.value = data.curLanguage;

      volume = data.volume;
      final startFullScreen = _startsFullScreen(autoFullScreenFlag);
      if (reinitializePlayer) {
        _officialTrialPresetRevision++;
        _officialTrialPresetPending = canTryOfficialQuality;
        if (canTryOfficialQuality && data.dash != null) {
          // Reuse the startup network check and overlap with fresh history.
          final isWiFi = netIsWiFi ??= await ConnectivityUtils.isWiFi;
          if (!_isCurrentPlayInfoLoad(playInfoLoad) ||
              generation != _qualityGen) {
            return;
          }
          final menuTarget = _preferredOfficialQuality(
            isWiFi: isWiFi,
            fullScreen: startFullScreen,
          );
          final maxPreset = _maxPresetQuality(isWiFi: isWiFi);
          _prefetchOfficialTrial(
            isOfficialTrialQuality(maxPreset) ? maxPreset : menuTarget,
          );
        }
      }

      if (!fromReset) {
        final progress = args.remove('progress');
        final explicitPosition =
            defaultST ??
            (progress == null ? null : Duration(milliseconds: progress));
        PlayInfoData? history;
        if (explicitPosition == null &&
            playedTime == null &&
            plPlayerController.enableHeart &&
            playInfoLoad.account.isLogin) {
          history = await _historyWithin(playInfoLoad);
        }
        if (!_isCurrentPlayInfoLoad(playInfoLoad) ||
            generation != _qualityGen) {
          return;
        }
        defaultST = PlaybackResume.resolve(
          explicitPosition: explicitPosition,
          sessionPosition: playedTime,
          cid: playInfoLoad.cid,
          cloudTime: history?.lastPlayTime,
          cloudCid: history?.lastPlayCid,
          allowMissingCid: (_actualVideoType ?? videoType) != VideoType.ugc,
          fallback: Accounts.video.mid == playInfoLoad.account.mid
              ? _resolvePlayUrlStartTime(
                  lastPlayTime: data.lastPlayTime,
                  lastPlayCid: data.lastPlayCid,
                )
              : Duration.zero,
        );
      }

      if (!isUgc && !fromReset && plPlayerController.enablePgcSkip) {
        if (data.clipInfoList case final clipInfoList?) {
          resetBlock();
          handleSBData(clipInfoList);
        }
      }

      if (data.acceptDesc?.contains('试看') == true) {
        SmartDialog.showToast(
          '该视频为专属视频，仅提供试看',
          displayTime: const Duration(seconds: 3),
        );
      }
      final dash = data.dash;
      if (dash == null) {
        if (data.durl case final durl?) {
          // it will cause all files to be opened simultaneously
          if (durl.length > 1) {
            // TODO: refa
            final sb = StringBuffer('edl://!no_chapters;');
            for (var i in durl) {
              final video = VideoUtils.getCdnUrl(i.playUrls);
              sb.write('%${video.length}%$video,length=${i.length! / 1000};');
            }
            videoUrl = sb.toString();
          } else {
            videoUrl = VideoUtils.getCdnUrl(durl.single.playUrls);
          }

          audioUrl = '';

          // 实际为FLV/MP4格式，但已被淘汰，这里仅做兜底处理
          final videoQuality = VideoQuality.fromFormat(
            data.quality!,
            data.supportFormats,
          );
          firstVideo = VideoItem(
            id: data.quality!,
            baseUrl: videoUrl,
            codecs: 'avc1',
            quality: videoQuality,
          );
          _setVideoHeight();
          currentDecodeFormats = VideoDecodeFormatType.AVC;
          currentVideoQa.value = videoQuality;
          if (reinitializePlayer) {
            await initPlayerIfNeeded(autoFullScreenFlag);
          } else {
            // 从 PiP 返回时，重新初始化 SponsorBlock
            if (plPlayerController.enableSponsorBlock &&
                segmentList.isNotEmpty) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                initSkip();
              });
            }
          }
          return;
        } else {
          SmartDialog.showToast('视频资源不存在');
          _autoPlay.value = false;
          videoState.value = false;
          if (plPlayerController.isFullScreen.value) {
            plPlayerController.triggerFullScreen(status: false);
          }
          return;
        }
      }

      final cacheVideoQa = plPlayerController.cacheVideoQa!;
      final (
        int targetQuality,
        FormatItem targetFormat,
        VideoDecodeFormatType targetDecode,
        VideoItem targetVideo,
      ) = VideoUtils.findTargetVideo(
        dash.video!,
        cacheVideoQa,
        response.acceptQuality,
        response.supportFormats!,
        preferCodecs,
      );
      firstVideo = targetVideo;
      currentDecodeFormats = targetDecode;
      currentVideoQa.value = VideoQuality.fromCode(targetQuality);
      _setVideoHeight();
      videoUrl = VideoUtils.getCdnUrl(firstVideo.playUrls);

      AudioItem? firstAudio;
      final audioList = dash.audio;
      if (audioList != null && audioList.isNotEmpty) {
        firstAudio = VideoUtils.findTargetAudio(
          audioList,
          plPlayerController.cacheAudioQa,
        );
        audioUrl = VideoUtils.getCdnUrl(firstAudio.playUrls, isAudio: true);
        currentAudioQa = AudioQuality.fromCode(firstAudio.id);
      } else {
        audioUrl = '';
      }
      if (reinitializePlayer) {
        final trialStarted = await _initPrefetchedOfficialTrial(
          isWiFi: netIsWiFi,
          autoFullScreenFlag: autoFullScreenFlag,
        );
        if (!trialStarted) await initPlayerIfNeeded(autoFullScreenFlag);
        // 首帧稳定后再在后台升画质，不阻塞起播
        _scheduleBackgroundHighQuality();
      } else {
        // 从 PiP 返回时，播放器已在运行，但需要重新初始化 SponsorBlock 的跳过监听器
        if (plPlayerController.enableSponsorBlock && segmentList.isNotEmpty) {
          // 等待播放器就绪
          WidgetsBinding.instance.addPostFrameCallback((_) {
            initSkip();
          });
        }
      }
    } else {
      _autoPlay.value = false;
      videoState.value = false;
      if (plPlayerController.isFullScreen.value) {
        plPlayerController.triggerFullScreen(status: false);
      }
      result.toast();
    }
  }

  late final List<PostSegmentModel> postList = <PostSegmentModel>[];
  void onBlock(BuildContext context) {
    if (postList.isEmpty) {
      postList.add(
        PostSegmentModel(
          segment: Pair(
            first: 0,
            second: plPlayerController.positionInMilliseconds / 1000,
          ),
          category: SegmentType.sponsor,
          actionType: ActionType.skip,
        ),
      );
    }
    if (plPlayerController.isFullScreen.value || showVideoSheet) {
      final child = PostPanel(
        enableSlide: false,
        videoDetailController: this,
        plPlayerController: plPlayerController,
      );
      PageUtils.showVideoBottomSheet(
        context,
        child: plPlayerController.darkVideoPage
            ? Theme(data: ThemeUtils.darkTheme, child: child)
            : child,
      );
    } else {
      childKey.currentState?.showBottomSheet(
        constraints: const BoxConstraints(),
        (context) => PostPanel(
          videoDetailController: this,
          plPlayerController: plPlayerController,
        ),
      );
    }
  }

  RxList<Subtitle> subtitles = RxList<Subtitle>();
  final danmakuMaskController = DanmakuMaskController();
  final Map<int, ({bool isData, String id})> vttSubtitles = {};
  late final RxInt vttSubtitlesIndex = (-1).obs;
  late final RxBool showVP = Pref.showViewPointsOverlay.obs;
  late final RxList<ViewPointSegment> viewPointList = <ViewPointSegment>[].obs;

  ({List<SegmentItemModel> items, bool useBlockConfig, bool isBlockSource})?
  _resolveLocalSkipSegments(DownloadPlaybackMeta meta) {
    final clipInfo = meta.clipInfo;
    if (entry.ep != null &&
        plPlayerController.enablePgcSkip &&
        clipInfo != null &&
        clipInfo.items.isNotEmpty) {
      return (
        items: clipInfo.toSegmentItemModels(),
        useBlockConfig: false,
        isBlockSource: false,
      );
    }
    final sponsorBlock = meta.sponsorBlock;
    if (plPlayerController.enableSponsorBlock &&
        sponsorBlock != null &&
        sponsorBlock.items.isNotEmpty) {
      return (
        items: sponsorBlock.toSegmentItemModels(),
        useBlockConfig: true,
        isBlockSource: true,
      );
    }
    return null;
  }

  Future<void> _loadLocalPlaybackMeta() async {
    final localEntry = entry;
    final localCid = cid.value;
    final metaFile = File(
      path.join(entry.entryDirPath, PathUtils.playbackMetaName),
    );
    if (!metaFile.existsSync()) {
      return;
    }
    try {
      final meta = DownloadPlaybackMeta.fromJson(
        (jsonDecode(await metaFile.readAsString()) as Map)
            .cast<String, dynamic>(),
      );
      if (isClosed || entry != localEntry || cid.value != localCid) return;
      final durationMs = data.timeLength ?? entry.totalTimeMilli;
      final chapters = meta.chapters;
      if (plPlayerController.showViewPoints &&
          durationMs > 0 &&
          viewPointList.isEmpty &&
          chapters != null) {
        viewPointList.assignAll(
          chapters.items.where((item) => item.toMs != null).map((item) {
            final toMs = item.toMs!;
            return ViewPointSegment(
              end: (toMs / durationMs).clamp(0.0, 1.0),
              title: item.content,
              url: item.imgUrl,
              from: item.fromMs == null ? null : item.fromMs! ~/ 1000,
              to: toMs ~/ 1000,
            );
          }).toList(),
        );
      }
      final resolved = entry.segments?.isNotEmpty == true
          ? null
          : _resolveLocalSkipSegments(meta);
      if (resolved != null) {
        resetBlock();
        await handleSBData(
          resolved.items,
          useBlockConfig: resolved.useBlockConfig,
          isBlockSource: resolved.isBlockSource,
        );
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('load local playback meta failed: $e');
      }
    }
  }

  Future<void> _loadFileSubtitles() async {
    final localEntry = entry;
    final localCid = cid.value;
    await setSecondarySubtitle(0);
    final validSubs = <Subtitle>[
      ...?entry.subtitles?.whereType<LocalSubtitle>().where(
        (sub) => File(sub.path).existsSync(),
      ),
    ];
    if (isClosed || entry != localEntry || cid.value != localCid) return;
    final indexFile = File(
      path.join(
        entry.entryDirPath,
        PathUtils.subtitlesDirName,
        PathUtils.subtitleIndexName,
      ),
    );
    var loaded = <Subtitle>[];
    if (indexFile.existsSync()) {
      try {
        final jsonList = (jsonDecode(await indexFile.readAsString()) as List)
            .cast<Map<String, dynamic>>();
        loaded = jsonList.map(Subtitle.fromJson).toList();
      } catch (e) {
        if (kDebugMode) debugPrint('_loadFileSubtitles parse failed: $e');
      }
    }

    if (isClosed || entry != localEntry || cid.value != localCid) return;

    final languages = validSubs.map((sub) => sub.lan).toSet();
    final legacyPaths = <Subtitle, String>{};
    for (final sub in loaded) {
      if (languages.contains(sub.lan)) continue;
      final vttPath = path.join(
        entry.entryDirPath,
        PathUtils.subtitlesDirName,
        PathUtils.subtitleVttName(sub.lan),
      );
      if (File(vttPath).existsSync()) {
        legacyPaths[sub] = vttPath;
        languages.add(sub.lan);
        validSubs.add(sub);
      }
    }
    if (validSubs.isEmpty ||
        isClosed ||
        entry != localEntry ||
        cid.value != localCid)
      return;

    validSubs.sort();
    vttSubtitles.clear();
    for (var i = 0; i < validSubs.length; i++) {
      final legacyPath = legacyPaths[validSubs[i]];
      if (legacyPath != null) {
        vttSubtitles[i] = (isData: false, id: legacyPath);
      }
    }
    await _setSubtitle(validSubs);
  }

  Future<SubtitleData?> loadFileSubtitle({
    required String path,
    required String fileName,
    int? cacheIndex,
  }) async {
    final subtitleCid = cid.value;
    SubtitleData? data;
    final length = cacheIndex ?? subtitles.length;
    if (SubtitleUtils.isJson(fileName)) {
      final file = File(path);
      final stream = file.openRead().transform(utf8.decoder);
      final buffer = StringBuffer();
      await for (final chunk in stream) {
        if (isClosed || cid.value != subtitleCid) return null;
        buffer.write(chunk);
      }
      if (isClosed || cid.value != subtitleCid) return null;
      String sub = buffer.toString();
      sub = await compute<List, String>(
        SubtitleUtils.json2Vtt,
        jsonDecode(sub)['body'],
      );
      if (isClosed || cid.value != subtitleCid) return null;
      data = (isData: true, id: sub);
      vttSubtitles[length] = data;
    } else {
      data = (isData: false, id: path);
      vttSubtitles[length] = data;
    }
    return data;
  }

  // 设定字幕轨道
  Future<void> setSubtitle(int index) async {
    if (index <= 0) {
      await plPlayerController.videoPlayerController?.setSubtitleTrack(.no());
      vttSubtitlesIndex.value = index;
      return;
    }

    // 防御性兜底:主副不能同轨。正常路径下选择器已将副字幕所在轨置灰,
    // 此处仅防绕过 UI 的调用或面板打开期间的状态竞态;冲突时副字幕让位。
    if (index == vttSecondarySubtitlesIndex.value) {
      await setSecondarySubtitle(0);
    }

    final subUri = await _resolveVttUri(index - 1);
    if (isClosed || subUri == null) return;
    final sub = subtitles[index - 1];
    await plPlayerController.videoPlayerController?.setSubtitleTrack(
      SubtitleTrack(subUri, sub.lanDoc, sub.lan, uri: true),
    );
    vttSubtitlesIndex.value = index;
  }

  // 副字幕(双语字幕):0 表示关闭,>0 对应 subtitles[index - 1]
  late final RxInt vttSecondarySubtitlesIndex = 0.obs;

  Future<void> setSecondarySubtitle(int index) async {
    final player = plPlayerController.videoPlayerController;

    // index == 主字幕轨为防御性兜底(UI 已置灰该项),与 setSubtitle 的
    // 守卫同规则:冲突时副字幕让位,即视为关闭副字幕。
    if (index <= 0 || index == vttSubtitlesIndex.value) {
      vttSecondarySubtitlesIndex.value = 0;
      await player?.setSecondarySubtitleTrack(.no());
      return;
    }

    if (player == null) return;

    final subUri = await _resolveVttUri(index - 1);
    if (isClosed || subUri == null) return;
    final sub = subtitles[index - 1];
    await player.setSecondarySubtitleTrack(
      SubtitleTrack(subUri, sub.lanDoc, sub.lan, uri: true),
    );
    vttSecondarySubtitlesIndex.value = index;
  }

  /// 取 subtitles[subIdx] 的 VTT 播放地址(本地文件路径或 memory:// 数据),
  /// 网络字幕转换结果缓存于 [vttSubtitles]。
  Future<String?> _resolveVttUri(int subIdx) async {
    if (subIdx < 0 || subIdx >= subtitles.length) return null;
    final rawSub = subtitles[subIdx];
    final subtitleCid = cid.value;
    var subtitle = vttSubtitles[subIdx];
    try {
      if (subtitle == null) {
        if (rawSub is LocalSubtitle) {
          subtitle = await loadFileSubtitle(
            path: rawSub.path,
            fileName: PathUtils.subtitleExt,
            cacheIndex: subIdx,
          );
        } else if (rawSub.subtitleUrl case final url? when url.isNotEmpty) {
          final result = await VideoHttp.getSubtitles(url);
          if (result != null) subtitle = (isData: true, id: result);
        }
      }
      if (isClosed ||
          cid.value != subtitleCid ||
          subIdx >= subtitles.length ||
          !identical(rawSub, subtitles[subIdx]) ||
          subtitle == null) {
        return null;
      }
      vttSubtitles[subIdx] = subtitle;
      return subtitle.isData ? 'memory://${subtitle.id}' : subtitle.id;
    } catch (e) {
      if (!isClosed) SmartDialog.showToast('字幕加载失败: $e');
      return null;
    }
  }

  // interactive video
  int? graphVersion;
  EdgeInfoData? steinEdgeInfo;
  late final RxBool showSteinEdgeInfo = false.obs;

  Future<void> getSteinEdgeInfo([int? edgeId]) async {
    steinEdgeInfo = null;
    try {
      final res = await Request().get(
        '/x/stein/edgeinfo_v2',
        queryParameters: {
          'bvid': bvid,
          'graph_version': graphVersion,
          'edge_id': ?edgeId,
        },
      );
      if (res.data['code'] == 0) {
        steinEdgeInfo = EdgeInfoData.fromJson(res.data['data']);
      } else {
        if (kDebugMode) {
          debugPrint('getSteinEdgeInfo error: ${res.data['message']}');
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('getSteinEdgeInfo: $e');
    }
  }

  late bool continuePlayingPart = Pref.continuePlayingPart;

  _PlayInfoLoad? _playInfoLoad;

  _PlayInfoLoad _beginPlayInfoLoad() {
    final account = Accounts.heartbeat;
    final requestedBvid = bvid;
    final requestedCid = cid.value;
    Future<LoadingState<PlayInfoData>> load() async {
      try {
        return await VideoHttp.playInfo(
          bvid: requestedBvid,
          cid: requestedCid,
          seasonId: seasonId,
          epId: epId,
          account: account,
        ).timeout(const Duration(seconds: 8));
      } catch (_) {
        return const Error('播放信息读取失败');
      }
    }

    return _playInfoLoad = (
      bvid: requestedBvid,
      cid: requestedCid,
      account: account,
      result: load(),
    );
  }

  bool _isCurrentPlayInfoLoad(_PlayInfoLoad load) =>
      !isClosed &&
      _playInfoLoad == load &&
      bvid == load.bvid &&
      cid.value == load.cid &&
      identical(Accounts.heartbeat, load.account);

  /// 播放进度只给首帧一个很短等待窗口；慢响应直接放弃并用 playurl 自带进度兜底。
  Future<PlayInfoData?> _historyWithin(_PlayInfoLoad load) async {
    try {
      final state = await load.result.timeout(
        _historyStartupWait,
        onTimeout: () => const Error('播放信息读取超时'),
      );
      return state.dataOrNull;
    } catch (_) {
      return null;
    }
  }

  Duration _resolvePlayUrlStartTime({
    required int lastPlayTime,
    required int? lastPlayCid,
  }) {
    if (lastPlayTime <= 0) {
      return Duration.zero;
    }
    return _canUseLastPlayTime(lastPlayCid)
        ? Duration(milliseconds: lastPlayTime)
        : Duration.zero;
  }

  bool _canUseLastPlayTime(int? lastPlayCid) {
    if (lastPlayCid != null && lastPlayCid != 0) {
      return lastPlayCid == cid.value;
    }
    // PGC/PUGV progress can come from watch_progress without last_play_cid.
    return (_actualVideoType ?? videoType) != VideoType.ugc;
  }

  Future<void> _queryPlayInfo() async {
    final load = _playInfoLoad;
    if (load == null || !_isCurrentPlayInfoLoad(load)) return;
    final requestedCid = load.cid;
    vttSubtitles.clear();
    vttSubtitlesIndex.value = 0;
    // 副字幕不跨 P/视频保留;同时清掉 mpv 的 secondary-sid 选项,
    // 避免残留选项与下个视频 sub-add 产生的轨道 id 冲突
    await setSecondarySubtitle(0);
    if (plPlayerController.showViewPoints) {
      viewPointList.clear();
    }
    final res = await load.result;
    if (!_isCurrentPlayInfoLoad(load)) return;
    if (res case Success(:final response)) {
      if (requestedCid == cid.value) {
        final dmMask = response.dmMask;
        danmakuMaskController.setSource(
          dmMask?.cid == requestedCid ? dmMask : null,
        );
      }

      // interactive video
      if (isUgc && graphVersion == null) {
        try {
          if (ugcIntroCtr.videoDetail.value.rights?.isSteinGate == 1) {
            graphVersion = response.interaction?.graphVersion;
            getSteinEdgeInfo();
          }
        } catch (e) {
          if (kDebugMode) debugPrint('handle stein: $e');
        }
      }

      if (isUgc && continuePlayingPart) {
        continuePlayingPart = false;
        final lastCid = response.lastPlayCid;
        if (lastCid != null && lastCid != 0 && lastCid != cid.value) {
          try {
            final pages = ugcIntroCtr.videoDetail.value.pages;
            if (pages != null && pages.length > 1) {
              final index = pages.indexWhere((item) => item.cid == lastCid);
              if (index != -1) {
                onAddItem(index);
              }
            }
          } catch (_) {}
        }
      }

      if (plPlayerController.showViewPoints &&
          response.viewPoints?.firstOrNull?.type == 2) {
        try {
          final duration = (data.timeLength! / 1000);
          viewPointList.value = response.viewPoints!
              .map((e) => e.toSegment(duration))
              .toList();
        } catch (_) {}
      }

      if (response.subtitle?.subtitles case final sub? when (sub.isNotEmpty)) {
        _setSubtitle(sub);
      } else if (!Accounts.heartbeat.isLogin) {
        final res = await DmGrpc.dmView(aid, cid.value);
        if (res case Success(:final response)) {
          if (DmGrpc.dmViewToSubtitle(response) case final sub?
              when (sub.isNotEmpty)) {
            _setSubtitle(sub);
          }
        } else {
          res.toast();
        }
      }
    }
  }

  Future<void> _setSubtitle(List<Subtitle> sub) async {
    final subtitleCid = cid.value;
    subtitles.value = sub;
    final idx = switch (Pref.subtitlePreferenceV2) {
      .off => 0,
      .on => 1,
      .withoutAi => sub.first.lan.startsWith('ai') ? 0 : 1,
      .auto =>
        !sub.first.lan.startsWith('ai') ||
                (PlatformUtils.isMobile &&
                    (await FlutterVolumeController.getVolume() ?? 0.0) <= 0.0)
            ? 1
            : 0,
    };
    if (!isClosed &&
        cid.value == subtitleCid &&
        identical(subtitles.firstOrNull, sub.firstOrNull)) {
      await setSubtitle(idx);
    }
  }

  void updateMediaListHistory(int aid) {
    if (args['sortField'] != null) {
      VideoHttp.medialistHistory(
        desc: _listOrder.isDesc ? 1 : 0,
        oid: aid,
        upperMid: args['mediaId'],
      );
    }
  }

  void makeHeartBeat() {
    if (plPlayerController.enableHeart &&
        !plPlayerController.playerStatus.isCompleted &&
        playedTime != null) {
      try {
        plPlayerController.makeHeartBeat(
          data.timeLength != null
              ? (data.timeLength! - playedTime!.inMilliseconds).abs() <= 1000
                    ? -1
                    : playedTime!.inSeconds
              : playedTime!.inSeconds,
          type: HeartBeatType.completed,
          isManual: true,
          aid: aid,
          bvid: bvid,
          cid: cid.value,
          epid: isUgc ? null : epId,
          seasonId: isUgc ? null : seasonId,
          pgcType: isUgc ? null : pgcType,
          videoType: videoType,
        );
      } catch (_) {}
    }
  }

  @override
  void onClose() {
    _playInfoLoad = null;
    _acceptingAudioSync = false;
    _pendingAudioSyncPosition = null;
    _clearOfficialTrial();
    cancelBackgroundHighQuality();
    unawaited(SmartDialog.dismiss(tag: _unlockTipTag));
    plPlayerController.onNeedsPlayerInit = null;
    if (isEnteringPip) {
      // 正在进入小窗，保留资源
      return;
    }
    // 页面 pop 后 GetX 才延迟触发 onClose，此时播放器单例可能已被下层视频页
    // 重新接管（didPopNext -> playerInit 恢复播放）；仅当单例仍持有本页内容时
    // 才暂停，否则会与下层页面的恢复播放竞速
    if (plPlayerController.isCurrentVideoSource(bvid: bvid, cid: cid.value)) {
      plPlayerController.pause();
    }
    cancelBlockListener();
    _dmTrendTaskId++;
    cid.close();
    if (isFileSource) {
      cacheLocalProgress();
    }
    introScrollCtr?.dispose();
    introScrollCtr = null;
    tabCtr.dispose();
    _scrollCtr?.dispose();
    animController
      ?..removeListener(_animListener)
      ..dispose();
    subtitles.clear();
    vttSubtitles.clear();
    danmakuMaskController.dispose();
    Get.delete<AiChatController>(tag: heroTag);
    super.onClose();
  }

  void onReset({bool isStein = false}) {
    _playInfoLoad = null;
    _clearOfficialTrial();
    plPlayerController.cancelPlaybackRecovery();
    if (isFileSource) {
      cacheLocalProgress();
    }

    playedTime = null;
    _acceptingAudioSync = false;
    _pendingAudioSyncPosition = null;
    // 切分P/视频：作废挂起的后台高画质任务，新的一条重新开始观察
    cancelBackgroundHighQuality();
    _bgQaTriedCid = null;
    _qualityGen++;
    _dmTrendTaskId++;
    // 切分P/视频时作废全量弹幕任务并清空弹幕数
    _dmFetchTaskId++;
    _dmElemsFuture = null;
    _dmElemsCid = null;
    dmCount.value = null;
    defaultST = null;
    videoUrl = null;
    audioUrl = null;

    // danmaku
    savedDanmaku = null;
    danmakuMaskController.setSource(null);

    // subtitle
    subtitles.clear();
    vttSubtitlesIndex.value = -1;
    vttSubtitles.clear();

    if (plPlayerController.showViewPoints) {
      viewPointList.clear();
    }
    // 小窗模式保留播放进度上下文，不重置跳过片段（上游无小窗概念，条件来自本 fork）
    if (!PipOverlayService.isInPipMode && blockConfig.enableBlock) {
      resetBlock();
    }

    if (!isFileSource) {
      // language
      languages.value = null;
      currLang.value = null;

      // dm trend
      if (plPlayerController.showDmChart) {
        dmTrend.value = null;
      }
      // interactive video
      if (!isStein) {
        graphVersion = null;
      }
      steinEdgeInfo = null;
      showSteinEdgeInfo.value = false;
    }
  }

  late final Rx<LoadingState<List<double>>?> dmTrend =
      Rx<LoadingState<List<double>>?>(null);
  late final RxBool showDmTrendChart = true.obs;
  int _dmTrendTaskId = 0;

  /// 当前分P弹幕数（null 表示尚未就绪）
  late final Rx<int?> dmCount = Rx<int?>(null);
  int _dmFetchTaskId = 0;
  int? _dmElemsCid;
  Future<List<DanmakuElem>?>? _dmElemsFuture;

  /// 拉取当前分P的全量弹幕；同一分P内进行中的请求与成功结果共享，
  /// 避免弹幕数（[_getDmCount]）与高能进度条（[_tryBuildLocalDmTrend]）各发一次请求
  Future<List<DanmakuElem>?> _fetchAllDanmaku() {
    final cid = this.cid.value;
    final cached = _dmElemsFuture;
    if (_dmElemsCid == cid && cached != null) {
      return cached;
    }
    final taskId = ++_dmFetchTaskId;
    bool shouldCancel() => taskId != _dmFetchTaskId || isClosed;
    final durationMs =
        data.timeLength ?? plPlayerController.durationInMilliseconds;
    final future =
        DanmakuDensityTrend.fetchAll(
          cid: cid,
          durationMs: durationMs,
          shouldCancel: shouldCancel,
        ).then((elems) {
          // 失败不留缓存，同一分P内下次触发可重试；被更新的任务顶掉时不动缓存
          if (elems == null && taskId == _dmFetchTaskId) {
            _dmElemsCid = null;
            _dmElemsFuture = null;
          }
          return elems;
        });
    _dmElemsCid = cid;
    _dmElemsFuture = future;
    return future;
  }

  Future<void> _getDmCount() async {
    if (isFileSource) return;
    final requestCid = cid.value;
    final elems = await _fetchAllDanmaku();
    if (elems == null || isClosed || cid.value != requestCid) return;
    dmCount.value = elems.length;
  }

  Future<void> ensureDmCount() async {
    if (!isClosed &&
        !isFileSource &&
        dmCount.value == null &&
        videoState.value) {
      await _getDmCount();
    }
  }

  Future<void> _getDmTrend() async {
    final source = plPlayerController.dmChartSource;
    if (!source.isEnabled) {
      dmTrend.value = null;
      return;
    }

    final taskId = ++_dmTrendTaskId;
    bool shouldCancel() => taskId != _dmTrendTaskId || isClosed;

    dmTrend.value = LoadingState<List<double>>.loading();

    if (source.enableOfficial) {
      final official = await _tryGetOfficialDmTrend();
      if (shouldCancel()) return;
      if (official?.isNotEmpty == true) {
        dmTrend.value = Success(official!);
        return;
      }
      if (!source.enableLocalDensity) {
        dmTrend.value = const Error(null);
        return;
      }
    }

    if (source.enableLocalDensity) {
      final local = await _tryBuildLocalDmTrend(shouldCancel);
      if (shouldCancel()) return;
      if (local?.isNotEmpty == true) {
        dmTrend.value = Success(local!);
        return;
      }
    }

    dmTrend.value = const Error(null);
  }

  Future<List<double>?> _tryGetOfficialDmTrend() async {
    try {
      final res = await Request().get(
        'https://bvc.bilivideo.com/pbp/data',
        queryParameters: {
          'aid': aid,
          'bvid': bvid,
          'cid': cid.value,
          'r': 'loader',
        },
        options: Options(
          headers: {
            'user-agent': BrowserUa.pc,
            'origin': 'https://www.bilibili.com',
            'referer': 'https://www.bilibili.com/video/$bvid',
          },
        ),
      );
      dynamic json;
      try {
        json = (res.data['modules'] as List).first['params']['data'];
      } catch (_) {
        json = res.data;
      }
      final data = PbpData.fromJson(json);
      final stepSec = data.stepSec ?? 0;
      if (stepSec != 0 && data.events?.eDefault?.isNotEmpty == true) {
        return data.events!.eDefault!;
      }
    } catch (e) {
      if (kDebugMode) debugPrint('_tryGetOfficialDmTrend: $e');
    }
    return null;
  }

  Future<List<double>?> _tryBuildLocalDmTrend(
    bool Function() shouldCancel,
  ) async {
    try {
      final durationMs =
          data.timeLength ?? plPlayerController.durationInMilliseconds;
      final elems = await _fetchAllDanmaku();
      if (shouldCancel() || elems == null) return null;
      return await DanmakuDensityTrend.build(
        cid: cid.value,
        durationMs: durationMs,
        elems: elems,
      );
    } catch (e, s) {
      if (kDebugMode) debugPrint('_tryBuildLocalDmTrend: $e');
      Utils.reportError(e, s);
      return null;
    }
  }

  void showNoteList(BuildContext context) {
    String? title;
    try {
      title = ugcIntroCtr.videoDetail.value.title;
    } catch (_) {}
    if (plPlayerController.isFullScreen.value || showVideoSheet) {
      final child = NoteListPage(
        oid: aid,
        enableSlide: false,
        heroTag: heroTag,
        isStein: graphVersion != null,
        title: title,
      );
      PageUtils.showVideoBottomSheet(
        context,
        child: plPlayerController.darkVideoPage
            ? Theme(data: ThemeUtils.darkTheme, child: child)
            : child,
      );
    } else {
      childKey.currentState?.showBottomSheet(
        constraints: const BoxConstraints(),
        (context) => NoteListPage(
          oid: aid,
          heroTag: heroTag,
          isStein: graphVersion != null,
          title: title,
        ),
      );
    }
  }

  @pragma('vm:notify-debugger-on-exception')
  bool onSkipSegment() {
    try {
      if (plPlayerController.enableBlock) {
        if (listData.lastOrNull case final SegmentModel item) {
          onSkip(item);
          onRemoveItem(listData.indexOf(item), item);
          return true;
        }
      }
    } catch (e, s) {
      Utils.reportError(e, s);
    }
    return false;
  }

  void toAudioPage() {
    int? id;
    int? extraId;
    PlaylistSource from = PlaylistSource.UP_ARCHIVE;
    if (isPlayAll) {
      id = args['mediaId'];
      extraId = sourceType.extraId;
      from = sourceType.playlistSource!;
    } else if (isUgc) {
      try {
        id = ugcIntroCtr.videoDetail.value.ugcSeason?.id;
        if (id != null) {
          extraId = 8;
          from = PlaylistSource.MEDIA_LIST;
        }
      } catch (_) {}
    }
    _pendingAudioSyncPosition = null;
    _acceptingAudioSync = _autoPlay.value;
    AudioPage.toAudioPage(
      itemType: 1,
      id: id,
      oid: aid,
      subId: [cid.value],
      from: from,
      heroTag: _autoPlay.value ? heroTag : null,
      start: playedTime,
      audioUrl: audioUrl,
      extraId: extraId,
    );
  }

  Future<void> onDownload(BuildContext context) async {
    VideoDetailData? videoDetail;
    List<ugc.BaseEpisodeItem>? episodes;
    PgcInfoModel? pgcItem;
    if (isUgc) {
      try {
        videoDetail = ugcIntroCtr.videoDetail.value;
        if (videoDetail.ugcSeason?.sections case final sections?) {
          episodes = <ugc.BaseEpisodeItem>[];
          for (final i in sections) {
            if (i.episodes case final e?) {
              episodes.addAll(e);
            }
          }
        } else {
          episodes = videoDetail.pages;
        }
      } catch (e, s) {
        if (kDebugMode) {
          debugPrint('download ugc: $e\n\n$s');
        }
      }
    } else {
      try {
        pgcItem = pgcIntroCtr.pgcItem;
        episodes = pgcItem.episodes;
      } catch (e, s) {
        if (kDebugMode) {
          debugPrint('download pgc: $e\n\n$s');
        }
      }
    }
    if (episodes != null && episodes.isNotEmpty) {
      final downloadService = Get.find<DownloadService>();
      await downloadService.waitForInitialization;
      if (!context.mounted) {
        return;
      }
      final Set<int> cidSet = downloadService.downloadList
          .followedBy(downloadService.waitDownloadQueue)
          .map((e) => e.cid)
          .toSet();
      final targetCid = isUgc ? ugcIntroCtr.seasonCid ?? cid.value : cid.value;
      final index = episodes.indexWhere((e) => e.cid == targetCid);

      showModalBottomSheet(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        constraints: BoxConstraints(
          maxWidth: min(640, MediaQueryCompat.shortestSide(context)),
        ),
        builder: (context) {
          final maxChildSize =
              PlatformUtils.isMobile && !MediaQueryCompat.isPortrait(context)
              ? 1.0
              : 0.7;
          return DraggableScrollableSheet(
            snap: true,
            expand: false,
            minChildSize: 0,
            snapSizes: [maxChildSize],
            maxChildSize: maxChildSize,
            initialChildSize: maxChildSize,
            builder: (context, scrollController) => DownloadPanel(
              index: index,
              videoDetail: videoDetail,
              pgcItem: pgcItem,
              episodes: episodes!,
              scrollController: scrollController,
              videoDetailController: this,
              heroTag: heroTag,
              ugcIntroController: isUgc ? ugcIntroCtr : null,
              cidSet: cidSet,
            ),
          );
        },
      );
    }
  }

  void editPlayUrl() {
    String videoUrl = this.videoUrl ?? '';
    String audioUrl = this.audioUrl ?? '';
    Widget textField({
      required String label,
      required String initialValue,
      required ValueChanged<String> onChanged,
    }) => TextFormField(
      minLines: 1,
      maxLines: 3,
      onChanged: onChanged,
      initialValue: initialValue,
      decoration: InputDecoration(
        label: Text(label),
        border: const OutlineInputBorder(),
      ),
    );
    showDialog(
      context: Get.context!,
      builder: (context) => AlertDialog(
        constraints: Style.dialogFixedConstraints,
        title: const Text('播放地址'),
        content: Column(
          spacing: 20,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            textField(
              label: 'Video Url',
              initialValue: videoUrl,
              onChanged: (value) => videoUrl = value,
            ),
            textField(
              label: 'Audio Url',
              initialValue: audioUrl,
              onChanged: (value) => audioUrl = value,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Get.back();
              this.videoUrl = videoUrl;
              this.audioUrl = audioUrl;
              playerInit();
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  ThemeData get theme => ThemeUtils.theme;

  @pragma('vm:notify-debugger-on-exception')
  Future<void> onCast() async {
    SmartDialog.showLoading();
    final res = await VideoHttp.tvPlayUrl(
      cid: cid.value,
      objectId: epId ?? aid,
      playurlType: epId != null ? 2 : 1,
      qn: currentVideoQa.value?.code,
    );
    SmartDialog.dismiss();
    if (res case Success(:final response)) {
      final first = response.durl?.firstOrNull;
      if (first == null || first.playUrls.isEmpty) {
        SmartDialog.showToast('不支持投屏');
        return;
      }
      final url = VideoUtils.getCdnUrl(first.playUrls);

      String? title;
      try {
        if (isUgc) {
          title = Get.find<UgcIntroController>(tag: heroTag)
              .videoDetail
              .value
              .title;
        } else {
          title = Get.find<PgcIntroController>(tag: heroTag)
              .videoDetail
              .value
              .title;
        }
      } catch (_) {}
      if (kDebugMode) {
        debugPrint(title);
      }
      Get.toNamed('/dlna', parameters: {'url': url, 'title': ?title});
    } else {
      res.toast();
    }
  }
}
