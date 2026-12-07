import 'package:PiliPlus/grpc/bilibili/playershared.pb.dart' as shared;
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:fixnum/fixnum.dart';
import 'package:protobuf/protobuf.dart' as pb;

final class TrialPlayRequest extends pb.GeneratedMessage {
  TrialPlayRequest._();

  factory TrialPlayRequest({
    required int aid,
    required int cid,
    required int quality,
    bool voiceBalance = false,
  }) => TrialPlayRequest._()
    ..setField(
      1,
      shared.VideoVod(
        aid: Int64(aid),
        cid: Int64(cid),
        qn: Int64(quality),
        fnval: 4048,
        fourk: true,
        preferCodecType: shared.CodeType.CODE264,
        voiceBalance: Int64(voiceBalance ? 1 : 0),
        isNeedTrial: true,
      ),
    )
    ..setField(2, 'united.player-video-detail.0.0')
    ..setField(3, 'search.search-result.0.0')
    ..setField(8, 'normal');

  static final _info =
      pb.BuilderInfo(
          'PlayViewUniteReq',
          package: const pb.PackageName('bilibili.app.playerunite.v1'),
          createEmptyInstance: TrialPlayRequest._,
        )
        ..aOM<shared.VideoVod>(1, 'vod', subBuilder: shared.VideoVod.create)
        ..aOS(2, 'spmid')
        ..aOS(3, 'fromSpmid')
        ..aOS(8, 'fromScene')
        ..hasRequiredFields = false;

  @override
  pb.BuilderInfo get info_ => _info;
  @override
  TrialPlayRequest clone() => TrialPlayRequest._()..mergeFromMessage(this);
  @override
  TrialPlayRequest createEmptyInstance() => TrialPlayRequest._();
}

final class TrialPlayReply extends pb.GeneratedMessage {
  TrialPlayReply();

  factory TrialPlayReply.fromBuffer(List<int> bytes) =>
      TrialPlayReply()..mergeFromBuffer(bytes);

  static final _info =
      pb.BuilderInfo(
          'PlayViewUniteReply',
          package: const pb.PackageName('bilibili.app.playerunite.v1'),
          createEmptyInstance: TrialPlayReply.new,
        )
        ..aOM<shared.VodInfo>(1, 'vodInfo', subBuilder: shared.VodInfo.create)
        ..aOM<shared.QnTrialInfo>(
          7,
          'qnTrialInfo',
          subBuilder: shared.QnTrialInfo.create,
        )
        ..hasRequiredFields = false;

  shared.VodInfo get vodInfo => getField(1) as shared.VodInfo;
  shared.QnTrialInfo? get trialInfo =>
      hasField(7) ? getField(7) as shared.QnTrialInfo : null;

  @override
  pb.BuilderInfo get info_ => _info;
  @override
  TrialPlayReply clone() => TrialPlayReply()..mergeFromMessage(this);
  @override
  TrialPlayReply createEmptyInstance() => TrialPlayReply();
}

final class OfficialTrialResult {
  const OfficialTrialResult({
    required this.playUrl,
    required this.trialInfo,
    required this.accountMid,
  });

  final PlayUrlModel playUrl;
  final shared.QnTrialInfo? trialInfo;
  final int accountMid;

  String get summary {
    final trial = trialInfo;
    if (trial == null) return '接口未返回试用信息';
    return '试用${trial.trialAble ? '可用' : '不可用'} · 剩余 ${trial.remainingTimes} 次 · 接口时长 ${trial.timeLength} 秒';
  }

  factory OfficialTrialResult.fromReply(TrialPlayReply reply, int accountMid) {
    if (!reply.hasField(1)) throw const FormatException('官方接口未返回播放信息');
    final vod = reply.vodInfo;
    final trial = reply.trialInfo;
    final formats = <Map<String, dynamic>>[];
    final videos = <Map<String, dynamic>>[];
    final seen = <int>{};
    for (final stream in vod.streamList) {
      final info = stream.streamInfo;
      if (seen.add(info.quality)) {
        formats.add({
          'quality': info.quality,
          'format': info.format,
          'new_description': info.newDescription.isNotEmpty
              ? info.newDescription
              : info.description,
          'display_desc': info.displayDesc,
        });
      }
      if (!stream.hasDashVideo()) continue;
      final video = stream.dashVideo;
      final codec = switch (video.codecid) {
        7 => 'avc1',
        12 => 'hev1',
        13 => 'av01',
        _ => null,
      };
      if (codec == null ||
          video.baseUrl.isEmpty ||
          video.widevinePssh.isNotEmpty ||
          video.bilidrmUri.isNotEmpty ||
          (info.needVip && !info.vipFree && trial?.trialAble != true) ||
          info.errCode != shared.PlayErr.NoErr)
        continue;
      videos.add({
        'id': info.quality,
        'base_url': video.baseUrl,
        'backup_url': video.backupUrl.toList(),
        'bandwidth': video.bandwidth,
        'codecid': video.codecid,
        'codecs': codec,
        'mime_type': 'video/mp4',
        'width': video.width,
        'height': video.height,
        'frame_rate': video.frameRate,
      });
    }
    videos.sort((a, b) => (b['id'] as int).compareTo(a['id'] as int));
    if (videos.isEmpty) throw const FormatException('官方接口未返回可用视频地址');
    final audios = <Map<String, dynamic>>[
      for (final audio in vod.dashAudio)
        if (audio.baseUrl.isNotEmpty &&
            audio.widevinePssh.isEmpty &&
            audio.bilidrmUri.isEmpty)
          {
            'id': audio.id,
            'base_url': audio.baseUrl,
            'backup_url': audio.backupUrl.toList(),
            'bandwidth': audio.bandwidth,
            'codecid': audio.codecid,
            'codecs': 'mp4a.40.2',
            'mime_type': 'audio/mp4',
          },
    ];
    final model = PlayUrlModel.fromJson({
      'quality': vod.quality,
      'format': vod.format,
      'timelength': vod.timelength.toInt(),
      'video_codecid': vod.videoCodecid,
      'accept_quality': formats.map((f) => f['quality']).toList(),
      'support_formats': formats,
      'dash': {
        'duration': (vod.timelength.toInt() / 1000).ceil(),
        'video': videos,
        'audio': audios,
      },
    });
    if (vod.hasVolume()) {
      final volume = vod.volume;
      model.volume = Volume(
        measuredI: volume.measuredI,
        measuredLra: volume.measuredLra,
        measuredTp: volume.measuredTp,
        measuredThreshold: volume.measuredThreshold,
        targetOffset: volume.targetOffset,
        targetI: volume.targetI,
        targetTp: volume.targetTp,
      );
    }
    return OfficialTrialResult(
      playUrl: model,
      trialInfo: trial,
      accountMid: accountMid,
    );
  }
}
