import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/download/bili_download_media_file_info.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/high_quality_playback.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:collection/collection.dart';

abstract final class DownloadHttp {
  static const String referer = "https://www.bilibili.com/";
  static const String userAgent = "Bilibili Freedoooooom/MarkII";
  static const int _shortStreamTolerance = 5000;

  /// 取返回流里实际能拿到的最高档位；失败或无流时返回 0。
  ///
  /// 官方接口在权限不足时会静默降档（例如非大会员请求 116 只给 80），
  /// 必须自己比对，否则会把降档后的流当成目标画质存下来。
  static int _bestQualityOf(PlayUrlModel? model) {
    if (model == null) return 0;
    final videos = model.dash?.video;
    if (videos != null && videos.isNotEmpty) {
      return videos.map((item) => item.id).reduce((a, b) => a > b ? a : b);
    }
    return model.quality ?? 0;
  }

  static bool _isShortStream(PlayUrlModel? model, int totalTimeMilli) {
    if (model == null || totalTimeMilli <= 0) return false;
    final timeLength = model.timeLength ?? 0;
    if (timeLength > 0 && timeLength < totalTimeMilli - _shortStreamTolerance) {
      return true;
    }
    // 有些番剧响应 timelength 仍是完整时长，但 dash.duration 只有试看片段
    final dashDuration = (model.dash?.duration ?? 0) * 1000;
    return dashDuration > 0 &&
        dashDuration < totalTimeMilli - _shortStreamTolerance;
  }

  /// 远端结果是否比官方结果更值得用来缓存：
  /// 档位更高，或档位相同但官方只是短试看、远端是完整流。
  static bool _preferRemote({
    required LoadingState<PlayUrlModel> remote,
    required LoadingState<PlayUrlModel> official,
    required int totalTimeMilli,
  }) {
    if (remote is! Success<PlayUrlModel>) return false;
    final remoteModel = remote.response;
    if (_isShortStream(remoteModel, totalTimeMilli)) return false;
    final remoteBest = _bestQualityOf(remoteModel);
    if (remoteBest <= 0) return false;
    final officialModel = official is Success<PlayUrlModel>
        ? official.response
        : null;
    final officialBest = _bestQualityOf(officialModel);
    if (remoteBest != officialBest) return remoteBest > officialBest;
    return _isShortStream(officialModel, totalTimeMilli);
  }

  static Future<LoadingState<PlayUrlModel>> _fetchRemote({
    required BiliDownloadEntryInfo entry,
    required EpInfo? ep,
    required VideoType videoType,
    required int target,
  }) async {
    final totalTimeMilli = entry.totalTimeMilli;
    final localDurationMs = totalTimeMilli > 0 ? totalTimeMilli : null;
    final PlayUrlModel? remote;
    if (videoType == VideoType.ugc) {
      remote = await HighQualityPlayback.request(
        avid: entry.avid,
        bvid: entry.bvid,
        cid: entry.cid,
        localDurationMs: localDurationMs,
        qnOverride: target,
        skipCooldown: true,
        forCache: true,
      );
    } else if (videoType == VideoType.pgc) {
      remote = await HighQualityPlayback.requestPgc(
        epId: ep?.episodeId ?? 0,
        seasonId: int.tryParse(entry.seasonId ?? '') ?? 0,
        cid: entry.cid,
        qn: target,
        localDurationMs: localDurationMs,
        forCache: true,
        skipCooldown: true,
      );
    } else {
      remote = null;
    }
    if (remote == null) {
      return Error(HighQualityPlayback.lastStatus ?? '远端解析失败');
    }
    return Success(remote);
  }

  static Future<DownloadVideoUrlResult> getVideoUrl({
    required BiliDownloadEntryInfo entry,
    SourceInfo? source,
    PageInfo? pageData,
    EpInfo? ep,
  }) async {
    final isLogin = Accounts.get(AccountType.video).isLogin;
    final videoType = switch (ep?.from) {
      'pugv' => VideoType.pugv,
      != null when isLogin => VideoType.pgc,
      _ => VideoType.ugc,
    };

    Future<LoadingState<PlayUrlModel>> fetch() {
      return VideoHttp.videoUrl(
        avid: entry.avid,
        bvid: entry.bvid,
        cid: entry.cid,
        seasonId: entry.seasonId,
        epid: ep?.episodeId,
        qn: entry.preferedVideoQuality,
        // 本地时长（毫秒），供远端解析识别「试看片段」
        duration: entry.totalTimeMilli > 0 ? entry.totalTimeMilli : null,
        tryLook: !isLogin && Pref.p1080,
        // 离线缓存统一由下方逻辑补档；这里不自动触发在线番剧解析，
        // 也不依赖当前处于官方普通 / 官方试用 / 第三方解析哪种播放模式。
        forCache: true,
        videoType: videoType,
        // 离线缓存沿用「按账号音量」解析，避免下载流与在线播放响度不一致
        voiceBalance: true,
      );
    }

    var res = await fetch();

    // 官方流拿不到用户选的档位，或只给试看片段时，若解析服务可用就再补一次远端解析。
    // 只看服务地址 + 登录，不再看「第三方高画质解析」等在线播放模式开关；
    // 官方能满足（档位够且不是短流）时不请求，不白扣次数。
    final target = entry.preferedVideoQuality;
    final totalTimeMilli = entry.totalTimeMilli;
    if (res case Success(:final response)) {
      final officialInsufficient =
          _bestQualityOf(response) < target ||
          _isShortStream(response, totalTimeMilli);
      if (officialInsufficient &&
          (videoType == VideoType.ugc || videoType == VideoType.pgc) &&
          HighQualityPlayback.cacheAvailable) {
        final remote = await _fetchRemote(
          entry: entry,
          ep: ep ?? entry.ep,
          videoType: videoType,
          target: target,
        );
        if (_preferRemote(
          remote: remote,
          official: res,
          totalTimeMilli: totalTimeMilli,
        )) {
          res = remote;
        }
      }
    }
    if (res case Success(:final response)) {
      final dash = response.dash;

      // segments
      entry
        ..segments = response.clipInfoList
        ..volume = response.volume;

      if (dash != null) {
        final (
          int targetQuality,
          FormatItem targetFormat,
          VideoDecodeFormatType targetDecode,
          VideoItem videoDash,
        ) = VideoUtils.findTargetVideo(
          dash.video!,
          entry.preferedVideoQuality,
          response.acceptQuality,
          response.supportFormats!,
          Pref.preferCodecs,
        );
        final videoUrl = VideoUtils.getCdnUrl(videoDash.playUrls);

        entry
          ..typeTag = targetQuality.toString()
          ..videoQuality = targetQuality
          ..preferedVideoQuality = targetQuality
          ..qualityPithyDescription =
              targetFormat.displayDesc ??
              VideoQuality.fromCode(targetQuality).shortDesc;

        final Type2File videoFile = Type2File(
          id: videoDash.id,
          baseUrl: videoUrl,
          bandwidth: videoDash.bandWidth ?? 0,
          codecid: videoDash.codecid ?? 0,
          size: 0,
          md5: '',
          noRexcode: false,
          frameRate: videoDash.frameRate ?? '',
          width: videoDash.width ?? 1,
          height: videoDash.height ?? 1,
          dashDrmType: 0,
        );
        List<Type2File>? audioFileList;
        final List<AudioItem>? audioList = dash.audio;
        if (audioList != null && audioList.isNotEmpty) {
          final preferAudioQa =
              entry.preferedAudioQuality ?? Pref.defaultAudioQa;
          final audioDash = VideoUtils.findTargetAudio(
            audioList,
            preferAudioQa,
          );
          final audioUrl = VideoUtils.getCdnUrl(
            audioDash.playUrls,
            isAudio: true,
          );
          audioFileList = [
            Type2File(
              id: audioDash.id,
              baseUrl: audioUrl,
              bandwidth: audioDash.bandWidth ?? 0,
              codecid: audioDash.codecid ?? 0,
              size: 0,
              md5: '',
              noRexcode: false,
              frameRate: audioDash.frameRate ?? '',
              width: audioDash.width ?? 1,
              height: audioDash.height ?? 1,
              dashDrmType: 0,
            ),
          ];
          entry.hasDashAudio = true;
        }
        return DownloadVideoUrlResult(
          mediaFileInfo: Type2(
            duration: dash.duration!,
            video: [videoFile],
            audio: audioFileList,
            referer: referer,
            userAgent: userAgent,
          ),
          clipInfoList: response.clipInfoList,
        );
      } else {
        final first = response.durl!.first;
        final List<Type1Segment> segmentList = [
          Type1Segment(
            backupUrls: [],
            bytes: first.size ?? 0,
            duration: first.length ?? 0,
            md5: '',
            metaUrl: '',
            order: first.order ?? 0,
            url: VideoUtils.getCdnUrl(first.playUrls),
          ),
        ];
        final FormatItem? formatItem = response.supportFormats
            ?.firstWhereOrNull((e) => e.quality == response.quality);
        final String description =
            formatItem?.displayDesc ?? VideoQuality.clear480.shortDesc;
        final int targetVideoQa =
            formatItem?.quality ?? VideoQuality.clear480.code;

        entry
          ..mediaType = 1
          ..typeTag = targetVideoQa.toString()
          ..videoQuality = targetVideoQa
          ..preferedVideoQuality = targetVideoQa
          ..qualityPithyDescription = description;

        final List<Type1PlayerCodecConfig> playerCodecConfigList = [
          Type1PlayerCodecConfig(
            player: "IJK_PLAYER",
            useIjkMediaCodec: false,
          ),
          Type1PlayerCodecConfig(
            player: "ANDROID_PLAYER",
            useIjkMediaCodec: false,
          ),
        ];

        return DownloadVideoUrlResult(
          mediaFileInfo: Type1(
            from: pageData?.from ?? ep?.from,
            quality: entry.preferedVideoQuality,
            typeTag: entry.typeTag,
            description: description,
            playerCodecConfigList: playerCodecConfigList,
            segmentList: segmentList,
            parseTimestampMilli: 0,
            availablePeriodMilli: 0,
            isDownloaded: false,
            isResolved: true,
            timeLength: 0,
            marlinToken: '',
            videoCodecId: 0,
            videoProject: true,
            format: response.format!,
            playerError: 0,
            needVip: false,
            needLogin: false,
            intact: false,
            referer: referer,
            userAgent: userAgent,
          ),
          clipInfoList: response.clipInfoList,
        );
      }
    } else {
      throw res.toString();
    }
  }
}

class DownloadVideoUrlResult {
  final BiliDownloadMediaInfo mediaFileInfo;
  final List<SegmentItemModel>? clipInfoList;

  const DownloadVideoUrlResult({
    required this.mediaFileInfo,
    this.clipInfoList,
  });
}
