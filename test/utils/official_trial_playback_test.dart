import 'package:PiliPlus/grpc/bilibili/playershared.pb.dart' as shared;
import 'package:PiliPlus/grpc/player_trial.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';

shared.Stream video(
  int quality, {
  bool needVip = false,
  bool vipFree = false,
  bool withUrl = true,
  bool drm = false,
  int codec = 7,
}) => shared.Stream(
  streamInfo: shared.StreamInfo(
    quality: quality,
    needVip: needVip,
    needLogin: quality >= 64,
    vipFree: vipFree,
    intact: true,
    newDescription: 'quality $quality',
  ),
  dashVideo: withUrl
      ? shared.DashVideo(
          baseUrl: 'https://media.invalid/video/$quality',
          backupUrl: ['https://backup.invalid/video/$quality?sign=a%2Fb'],
          bandwidth: 5201988,
          codecid: codec,
          width: 1920,
          height: 1080,
          frameRate: '60',
          widevinePssh: drm ? 'encrypted' : '',
        )
      : null,
);

TrialPlayReply reply({bool? eligible = true, List<shared.Stream>? streams}) {
  final value = TrialPlayReply()
    ..setField(
      1,
      shared.VodInfo(
        quality: 116,
        timelength: Int64(121258),
        streamList: streams ?? [video(116, needVip: true), video(80)],
        dashAudio: [
          shared.DashItem(
            id: 30280,
            baseUrl: 'https://media.invalid/audio',
            backupUrl: ['https://backup.invalid/audio'],
            bandwidth: 192000,
            codecid: 0,
          ),
        ],
      ),
    );
  if (eligible != null) {
    value.setField(
      7,
      shared.QnTrialInfo(
        trialAble: eligible,
        remainingTimes: 5,
        timeLength: 36,
      ),
    );
  }
  return value;
}

void main() {
  test(
    'trial request contains exact VideoVod field 11 and playback identity',
    () {
      final request = TrialPlayRequest(aid: 123, cid: 456, quality: 116);
      final parsed = TrialPlayRequest(aid: 0, cid: 0, quality: 0)
        ..clear()
        ..mergeFromBuffer(request.writeToBuffer());
      final vod = parsed.getField(1) as shared.VideoVod;
      expect(vod.aid.toInt(), 123);
      expect(vod.cid.toInt(), 456);
      expect(vod.qn.toInt(), 116);
      expect(vod.fnval, 4048);
      expect(vod.fourk, isTrue);
      expect(vod.isNeedTrial, isTrue);
      expect(vod.download, 0);
      expect(vod.preferCodecType, shared.CodeType.CODE264);
      expect(parsed.getField(8), 'normal');
    },
  );

  test('reply ignores unknown fields and preserves actual trial metadata', () {
    final bytes = [...reply().writeToBuffer(), 0x98, 0x06, 0x01];
    final parsed = TrialPlayReply.fromBuffer(bytes);
    final result = OfficialTrialResult.fromReply(parsed, 42);
    expect(result.accountMid, 42);
    expect(result.trialInfo!.trialAble, isTrue);
    expect(result.trialInfo!.remainingTimes, 5);
    expect(result.trialInfo!.timeLength, 36);
    expect(result.playUrl.timeLength, 121258);
    expect(result.playUrl.dash!.video!.map((v) => v.id), [116, 80]);
    final video = result.playUrl.dash!.video!.first;
    expect(video.codecs, 'avc1');
    expect(video.bandWidth, 5201988);
    expect(
      video.backupUrl!.single,
      'https://backup.invalid/video/116?sign=a%2Fb',
    );
    expect(video.frameRate, '60');
    expect(result.playUrl.dash!.audio!.single.id, 30280);
    expect(
      result.playUrl.dash!.audio!.single.backupUrl!.single,
      'https://backup.invalid/audio',
    );
  });

  test('trial qualification is required for a member-only returned stream', () {
    for (final eligible in <bool?>[false, null]) {
      final result = OfficialTrialResult.fromReply(
        reply(eligible: eligible),
        1,
      );
      expect(result.playUrl.dash!.video!.map((v) => v.id), [80]);
    }
    final free = OfficialTrialResult.fromReply(
      reply(
        eligible: null,
        streams: [video(116, needVip: true, vipFree: true)],
      ),
      1,
    );
    expect(free.playUrl.dash!.video!.single.id, 116);
  });

  test(
    'advertised tiers without URLs, DRM and unknown codecs are not playable',
    () {
      final result = OfficialTrialResult.fromReply(
        reply(
          streams: [
            video(120, needVip: true, withUrl: false),
            video(116, drm: true),
            video(112, codec: 999),
            video(80, codec: 12),
            video(64, codec: 13),
          ],
        ),
        1,
      );
      expect(result.playUrl.supportFormats!.map((f) => f.quality), [
        120,
        116,
        112,
        80,
        64,
      ]);
      expect(result.playUrl.dash!.video!.map((v) => v.id), [80, 64]);
      expect(result.playUrl.dash!.video!.map((v) => v.codecs), [
        'hev1',
        'av01',
      ]);
    },
  );

  test(
    'missing playback data or only unavailable streams produces an error',
    () {
      expect(
        () => OfficialTrialResult.fromReply(TrialPlayReply(), 1),
        throwsFormatException,
      );
      expect(
        () => OfficialTrialResult.fromReply(
          reply(streams: [video(120, withUrl: false)]),
          1,
        ),
        throwsFormatException,
      );
    },
  );
}
