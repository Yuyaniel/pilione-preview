import 'dart:io';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

LoginAccount account(int mid) => LoginAccount(
  BiliCookieJar.fromJson({'DedeUserID': '$mid', 'bili_jct': 'test-csrf-$mid'}),
  'test-access-key',
  'test-refresh-token',
);

// Accidental network requests fail; only synthetic accounts are used.
class NoNetworkAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) => throw StateError('Unexpected network request: ${options.path}');
  @override
  void close({bool force = false}) {}
}

void main() {
  late Directory tempDir;
  late LoginAccount history;
  late LoginAccount video;
  final requests = <RequestOptions>[];
  var cloudTime = 42345;
  var cloudCode = 0;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('pilione-cloud-history-');
    Hive.init(tempDir.path);
    GStorage.regAdapter();
    Accounts.account = await Hive.openBox<LoginAccount>('account');
    GStorage.setting = await Hive.openBox<dynamic>('setting');
    GStorage.localCache = await Hive.openBox<dynamic>('localCache');
    await GStorage.setting.put('buvid', 'test-buvid');
    await GStorage.localCache.putAll({
      LocalCacheKey.mixinKey: 'test-mixin-key',
      LocalCacheKey.timeStamp: DateTime.now().millisecondsSinceEpoch,
    });
    Request();
    Request.dio.httpClientAdapter.close(force: true);
    Request.dio.httpClientAdapter = NoNetworkAdapter();
    Request.dio.interceptors
      ..clear()
      ..add(AccountManager())
      ..add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path == '/x/frontend/finger/spi') {
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'code': 0,
                    'data': {'b_3': 'test-b3', 'b_4': 'test-b4'},
                  },
                ),
              );
              return;
            }
            requests.add(options);
            if (options.path != Api.playInfo && options.path != Api.heartBeat) {
              throw StateError('Unexpected API: ${options.path}');
            }
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'code': cloudCode,
                  'message': 'test-response',
                  'data': {
                    'last_play_time': cloudTime,
                    'last_play_cid': options.queryParameters['cid'] ?? 3,
                  },
                },
              ),
            );
          },
        ),
      );
  });

  setUp(() {
    requests.clear();
    cloudTime = 42345;
    cloudCode = 0;
    history = account(111);
    video = account(222);
    Accounts.accountMode[AccountType.main.index] = video;
    Accounts.accountMode[AccountType.video.index] = video;
    Accounts.accountMode[AccountType.heartbeat.index] = history;
  });

  tearDownAll(() async {
    Request.dio.close(force: true);
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  test(
    'official progress reads the history account rather than media account',
    () async {
      final result = await VideoHttp.playInfo(bvid: 'test-video', cid: 3);
      expect(result.dataOrNull?.lastPlayTime, 42345);
      expect(requests.single.extra['account'], same(history));
      expect(requests.single.headers['x-bili-mid'], '111');
      expect(requests.single.queryParameters['cid'], 3);
    },
  );

  test(
    'requested part and successful official replay zero are preserved',
    () async {
      cloudTime = 0;
      final result = await VideoHttp.playInfo(bvid: 'test-video', cid: 4);
      expect(result.isSuccess, isTrue);
      expect(result.dataOrNull?.lastPlayTime, 0);
      expect(result.dataOrNull?.lastPlayCid, 4);
    },
  );

  test('official failure is distinct from successful zero history', () async {
    cloudCode = -101;
    final result = await VideoHttp.playInfo(bvid: 'test-video', cid: 3);
    expect(result.isSuccess, isFalse);
    expect(result.dataOrNull, isNull);
  });

  test(
    'heartbeat sends seconds with active history account cookies and csrf',
    () async {
      await VideoHttp.heartBeat(
        bvid: 'test-video',
        cid: 3,
        progress: 42,
        videoType: VideoType.ugc,
      );
      final request = requests.single;
      expect(request.extra['account'], same(history));
      expect(request.headers['x-bili-mid'], '111');
      expect(
        request.headers[HttpHeaders.cookieHeader],
        contains('DedeUserID=111'),
      );
      expect(request.data['csrf'], 'test-csrf-111');
      expect(request.data['played_time'], 42);
      expect(request.data['cid'], 3);
    },
  );

  test('completion retains the official minus-one sentinel', () async {
    await VideoHttp.heartBeat(
      bvid: 'test-video',
      cid: 3,
      progress: -1,
      videoType: VideoType.ugc,
    );
    expect(requests.single.data['played_time'], -1);
    expect(requests.single.extra['account'], same(history));
  });
}
