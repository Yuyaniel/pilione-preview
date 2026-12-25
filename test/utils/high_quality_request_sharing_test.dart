import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/high_quality_playback.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

LoginAccount _account(String mid) => LoginAccount(
  BiliCookieJar.fromJson({
    'DedeUserID': mid,
    'bili_jct': 'csrf-$mid',
    'SESSDATA': 'session-$mid',
  }),
  'access-key',
  'refresh-token',
);

class _ParserAdapter implements HttpClientAdapter {
  int requests = 0;
  Completer<void>? gate;
  bool fail = false;
  int duration = 60000;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path.endsWith('/api/bzusta')) {
      return _response({'code': 0, 'today': 1});
    }
    if (options.path.endsWith('/api/bzview3')) {
      requests++;
      await gate?.future;
      if (fail) return _response({'code': -1, 'message': 'unavailable'});
      return _response({
        'code': 0,
        'data': {
          'video_info': {
            'quality': 120,
            'timelength': duration,
            'accept_quality': [80, 116, 120],
            'support_formats': [
              for (final id in [80, 116, 120])
                {'quality': id, 'codecs': VideoDecodeFormatType.AV1.codes},
            ],
            'dash': {
              'duration': duration ~/ 1000,
              'video': [
                for (final id in [80, 116, 120])
                  {'id': id, 'codecs': VideoDecodeFormatType.AV1.codes.first},
              ],
            },
          },
        },
      });
    }
    requests++;
    await gate?.future;
    if (fail) return _response({'code': -1, 'message': 'unavailable'});
    return _response({
      'code': 0,
      'data': {
        'quality': 116,
        'timelength': duration,
        'accept_quality': [80, 116],
        'support_formats': [
          for (final id in [80, 116])
            {'quality': id, 'codecs': VideoDecodeFormatType.AV1.codes},
        ],
        'dash': {
          'duration': duration ~/ 1000,
          'video': [
            for (final id in [80, 116])
              {'id': id, 'codecs': VideoDecodeFormatType.AV1.codes.first},
          ],
        },
      },
    });
  }

  ResponseBody _response(Map<String, dynamic> body) => ResponseBody.fromString(
    jsonEncode(body),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _ParserAdapter adapter;

  setUpAll(() async {
    GStorage.regAdapter();
    GStorage.userInfo = await Hive.openBox<UserInfoData>(
      'userInfo',
      bytes: Uint8List(0),
    );
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('cache', bytes: Uint8List(0));
    // AnonymousAccount 初始化也会获取设备标识；测试中同样禁止真实请求。
    Request();
    Request.dio.interceptors
      ..clear()
      ..add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.resolve(
            Response(requestOptions: options, data: {'code': -1}),
          ),
        ),
      );
  });

  setUp(() async {
    HighQualityPlayback.reset();
    await GStorage.setting.clear();
    await GStorage.setting.putAll({
      SettingBoxKey.highQualityPlayback: true,
      SettingBoxKey.highQualityPlaybackServer: 'http://parser.test',
      SettingBoxKey.highQualityPlaybackQuality: 116,
      SettingBoxKey.highQualityPlaybackIgnoreShort: false,
    });
    await GStorage.localCache.putAll({
      LocalCacheKey.timeStamp: DateTime.now().millisecondsSinceEpoch,
      LocalCacheKey.mixinKey: '0123456789abcdef0123456789abcdef',
    });
    Accounts.accountMode[AccountType.video.index] = _account('123');
    adapter = _ParserAdapter();
    HighQualityPlayback.injectedDio = Dio()..httpClientAdapter = adapter;
  });

  tearDown(() async {
    await HighQualityPlayback.refreshRemaining();
    HighQualityPlayback.reset();
  });
  tearDownAll(Hive.close);

  test(
    'manual unlock shares background work and receives its own model',
    () async {
      adapter.gate = Completer<void>();
      final background = HighQualityPlayback.request(cid: 1);
      final manual = HighQualityPlayback.request(cid: 1);
      adapter.gate!.complete();
      final results = await Future.wait([background, manual]);
      expect(adapter.requests, 1);
      expect(results.every((result) => result != null), isTrue);
      results.first!.dash!.video!.clear();
      expect(results.last!.dash!.video, hasLength(2));
      final cached = await HighQualityPlayback.request(cid: 1);
      expect(cached!.dash!.video, hasLength(2));
      expect(adapter.requests, 1);
    },
  );

  test(
    'account, service, video and quality changes use separate requests',
    () async {
      await HighQualityPlayback.request(cid: 1);
      Accounts.accountMode[AccountType.video.index] = _account('456');
      await HighQualityPlayback.request(cid: 1);
      await GStorage.setting.put(
        SettingBoxKey.highQualityPlaybackServer,
        'http://another-parser.test',
      );
      await HighQualityPlayback.request(cid: 1);
      await HighQualityPlayback.request(cid: 2);
      final capped = await HighQualityPlayback.request(cid: 2, qnOverride: 80);
      expect(capped!.dash!.video!.map((video) => video.id), [80]);
      expect(adapter.requests, 5);
    },
  );

  test('failure is not cached and a subsequent request can recover', () async {
    adapter.fail = true;
    expect(await HighQualityPlayback.request(cid: 1), isNull);
    adapter.fail = false;
    expect(await HighQualityPlayback.request(cid: 1), isNotNull);
    expect(adapter.requests, 2);
  });

  test(
    'rotated credentials do not reuse the previous session response',
    () async {
      await HighQualityPlayback.request(cid: 1);
      await Accounts.video.cookieJar.saveFromResponse(
        Uri.parse('https://www.bilibili.com'),
        [Cookie('SESSDATA', 'rotated-session')..setBiliDomain()],
      );
      await HighQualityPlayback.request(cid: 1);
      expect(adapter.requests, 2);
    },
  );

  test(
    'equivalent service URL with trailing slash shares the response',
    () async {
      await HighQualityPlayback.request(cid: 1);
      await GStorage.setting.put(
        SettingBoxKey.highQualityPlaybackServer,
        'http://parser.test/',
      );
      await HighQualityPlayback.request(cid: 1);
      expect(adapter.requests, 1);
    },
  );

  test('short-stream validation is preserved when duration changes', () async {
    adapter.duration = 10000;
    expect(await HighQualityPlayback.request(cid: 1), isNotNull);
    expect(
      await HighQualityPlayback.request(cid: 1, localDurationMs: 60000),
      isNull,
    );
    adapter.duration = 60000;
    expect(
      await HighQualityPlayback.request(cid: 1, localDurationMs: 60000),
      isNotNull,
    );
    expect(adapter.requests, 3);
  });

  test('cache parsing ignores playback mode switches', () async {
    await GStorage.setting.put(SettingBoxKey.highQualityPlayback, false);
    await GStorage.setting.put(SettingBoxKey.officialQualityTrial, true);
    expect(HighQualityPlayback.configured, isFalse);
    expect(HighQualityPlayback.cacheAvailable, isTrue);
    expect(await HighQualityPlayback.request(cid: 1), isNull);
    expect(adapter.requests, 0);
    final cached = await HighQualityPlayback.request(
      cid: 1,
      qnOverride: 116,
      localDurationMs: 60000,
      skipCooldown: true,
      forCache: true,
    );
    expect(cached, isNotNull);
    expect(cached!.dash!.video!.map((e) => e.id), contains(116));
    expect(adapter.requests, 1);
  });

  test('pgc cache ignores switches and honors selected qn target', () async {
    await GStorage.setting.put(SettingBoxKey.highQualityPlayback, false);
    await GStorage.setting.put(SettingBoxKey.pgcPlayback, false);
    await GStorage.setting.put(SettingBoxKey.highQualityPlaybackQuality, 80);
    expect(
      await HighQualityPlayback.requestPgc(
        epId: 1,
        seasonId: 2,
        cid: 3,
        qn: 120,
      ),
      isNull,
    );
    final cached = await HighQualityPlayback.requestPgc(
      epId: 1,
      seasonId: 2,
      cid: 3,
      qn: 120,
      localDurationMs: 60000,
      skipCooldown: true,
      forCache: true,
    );
    expect(cached, isNotNull);
    expect(cached!.dash!.video!.map((e) => e.id), contains(120));
    expect(adapter.requests, 1);
  });
}
