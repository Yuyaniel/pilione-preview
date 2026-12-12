import 'package:PiliPlus/grpc/grpc_req.dart';
import 'package:PiliPlus/grpc/player_trial.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/trial_response_cache.dart';

abstract final class OfficialTrialPlayback {
  static const endpoint = '/bilibili.app.playerunite.v1.Player/PlayViewUnite';
  // 与参考 APK 的 IjkMediaConfigParams 默认媒体配置一致。
  static const mediaOptions = {
    'user-agent': 'Bilibili Freedoooooom/MarkII',
    'referrer': '',
  };
  static const requestTimeout = Duration(seconds: 30);
  static final _cache = TrialResponseCache();

  static String _cacheKey({
    required Account account,
    required int aid,
    required int cid,
    required int quality,
    required bool voiceBalance,
  }) => '${account.mid}:$aid:$cid:$quality:${voiceBalance ? 1 : 0}';

  /// 媒体加载失败时丢弃缓存，避免同一失效签名地址在有效期内反复命中。
  static void invalidate({
    required Account account,
    required int aid,
    required int cid,
    required int quality,
    required bool voiceBalance,
  }) {
    _cache.invalidate(
      _cacheKey(
        account: account,
        aid: aid,
        cid: cid,
        quality: quality,
        voiceBalance: voiceBalance,
      ),
    );
  }

  static Future<OfficialTrialResult> request({
    required Account account,
    required int aid,
    required int cid,
    required int quality,
    bool voiceBalance = false,
    bool bypassCache = false,
  }) async {
    if (!Pref.officialQualityTrial) {
      throw const FormatException('官方画质试用未开启');
    }
    if (!account.isLogin || account.accessKey?.isNotEmpty != true) {
      throw const FormatException('播放账号缺少 App 登录凭证，请重新登录后再试');
    }
    final key = _cacheKey(
      account: account,
      aid: aid,
      cid: cid,
      quality: quality,
      voiceBalance: voiceBalance,
    );
    if (!bypassCache) {
      final cached = _cache.get(key);
      if (cached != null) {
        try {
          return OfficialTrialResult.fromReply(
            TrialPlayReply.fromBuffer(cached),
            account.mid,
          );
        } catch (_) {
          _cache.invalidate(key);
        }
      }
    }
    final response = await GrpcReq.request(
      endpoint,
      TrialPlayRequest(
        aid: aid,
        cid: cid,
        quality: quality,
        voiceBalance: voiceBalance,
      ),
      TrialPlayReply.fromBuffer,
      requestOptions: GrpcReq.options.copyWith(
        extra: {'account': account, 'officialTrial': true},
        sendTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
      ),
    ).timeout(requestTimeout);
    return switch (response) {
      Success(:final response) => _storeResult(key, response, account.mid),
      Error(:final errMsg) => throw FormatException('官方试用请求失败：$errMsg'),
      _ => throw const FormatException('官方试用未返回有效响应'),
    };
  }

  static OfficialTrialResult _storeResult(
    String key,
    TrialPlayReply reply,
    int accountMid,
  ) {
    final result = OfficialTrialResult.fromReply(reply, accountMid);
    _cache.put(key, reply.writeToBuffer());
    return result;
  }
}
