import 'dart:convert';

import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:PiliPlus/utils/sponsor_block_node.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:collection/collection.dart';
import 'package:dio/dio.dart';

export 'package:PiliPlus/utils/sponsor_block_node.dart';

/// 空降助手节点清单（servers.v4.json）的缓存、测速与自动选择。
///
/// 清单只存本机，选中节点写回 [SettingBoxKey.blockServer]，
/// 因此其余请求代码无需关心清单的存在。
abstract final class SponsorBlockNodeStore {
  /// 第三方维护的公开清单，仅供快速导入，不保证长期可用
  static const String recommendManifestUrl =
      'https://nkbe.top/bilisponsorblock/servers.v4.json';

  /// 测速单节点超时，与公开测速页保持一致
  static const Duration probeTimeout = Duration(seconds: 4);

  /// 清单下载超时
  static const Duration manifestTimeout = Duration(seconds: 10);

  /// 自动选择的冷却时间：过了这段时间才重新测速
  static const Duration autoRefreshInterval = Duration(hours: 6);

  /// 请求失败触发的强制重测，避免连续失败时反复测速
  static const Duration forceCooldown = Duration(minutes: 5);

  static List<SponsorBlockNode>? _nodes;
  static Future<List<SponsorBlockNode>>? _loading;
  static DateTime? _lastAttempt;
  static Future<String?>? _autoTask;

  static List<SponsorBlockNode>? get nodesOrNull => _nodes;

  static DateTime? get updateTime {
    final ts = GStorage.localCache.get(LocalCacheKey.sponsorBlockNodeListTime);
    return ts is int ? DateTime.fromMillisecondsSinceEpoch(ts) : null;
  }

  static DateTime? get probeTime {
    final ts = GStorage.localCache.get(LocalCacheKey.sponsorBlockNodeProbeTime);
    return ts is int ? DateTime.fromMillisecondsSinceEpoch(ts) : null;
  }

  static String? get sourceUrl {
    final source = GStorage.localCache.get(
      LocalCacheKey.sponsorBlockNodeSource,
    );
    return source is String && source.isNotEmpty ? source : null;
  }

  /// 最近一次测速结果：节点基址 -> 毫秒
  static Map<String, int> get latencies {
    final raw = GStorage.localCache.get(LocalCacheKey.sponsorBlockNodeLatency);
    if (raw is! String) {
      return const {};
    }
    try {
      final data = jsonDecode(raw);
      if (data is Map) {
        return {
          for (final entry in data.entries)
            if (entry.key is String && entry.value is num)
              entry.key as String: (entry.value as num).toInt(),
        };
      }
    } catch (_) {}
    return const {};
  }

  /// 读取缓存的清单；没有缓存时返回空列表
  static Future<List<SponsorBlockNode>> load() {
    final cached = _nodes;
    if (cached != null) {
      return Future.value(cached);
    }
    return _loading ??= _load();
  }

  static Future<List<SponsorBlockNode>> _load() async {
    final raw = GStorage.localCache.get(LocalCacheKey.sponsorBlockNodeList);
    if (raw is String) {
      try {
        final parsed = SponsorBlockNodeParser.parseManifest(jsonDecode(raw));
        if (parsed != null) {
          return _nodes = parsed;
        }
      } catch (_) {}
    }
    return _nodes = const [];
  }

  /// 丢弃内存缓存，重新读本地清单
  static Future<List<SponsorBlockNode>> reload() {
    _nodes = null;
    _loading = null;
    return load();
  }

  /// 导入清单。支持直接粘贴 JSON，也支持填写清单地址。
  /// 返回 null 表示成功，否则为错误提示。
  static Future<String?> importFrom(String input) async {
    var text = input.trim();
    if (text.isEmpty) {
      return '请输入清单地址或 JSON';
    }
    if (text.startsWith('{') || text.startsWith('[')) {
      return _storeManifest(text, null);
    }
    final uri = Uri.tryParse(text);
    if (uri == null || uri.host.isEmpty || uri.scheme != 'https') {
      return '请填写 https 清单地址，或直接粘贴 JSON';
    }
    final dio = _newDio(timeout: manifestTimeout);
    try {
      final res = await dio.get<String>(text);
      final body = res.data;
      if (res.statusCode != 200 || body is! String) {
        return '下载失败（HTTP ${res.statusCode ?? '未知'}）';
      }
      final error = await _storeManifest(body, text);
      return error;
    } on DioException catch (e) {
      return '下载失败：${_dioMessage(e)}';
    } finally {
      dio.close(force: true);
    }
  }

  static Future<String?> _storeManifest(String body, String? source) async {
    if (body.length > 1 << 20) {
      return '清单文件过大';
    }
    List<SponsorBlockNode>? parsed;
    try {
      parsed = SponsorBlockNodeParser.parseManifest(jsonDecode(body));
    } catch (_) {
      return '清单不是合法 JSON';
    }
    if (parsed == null) {
      return '清单格式不支持，需要 servers 数组';
    }
    await GStorage.localCache.put(
      LocalCacheKey.sponsorBlockNodeList,
      body,
    );
    await GStorage.localCache.put(
      LocalCacheKey.sponsorBlockNodeListTime,
      DateTime.now().millisecondsSinceEpoch,
    );
    if (source == null) {
      await GStorage.localCache.delete(LocalCacheKey.sponsorBlockNodeSource);
    } else {
      await GStorage.localCache.put(
        LocalCacheKey.sponsorBlockNodeSource,
        source,
      );
    }
    _nodes = parsed;
    _loading = Future.value(parsed);
    return null;
  }

  /// 按导入时的来源地址重新下载；仅粘贴 JSON 导入时没有来源
  static Future<String?> refresh() {
    final source = sourceUrl;
    if (source == null) {
      return Future.value('没有清单来源地址，请重新导入');
    }
    return importFrom(source);
  }

  /// 并发测速全部节点，返回本轮可用的节点与往返毫秒。
  /// 结果会和历史记录合并，仅覆盖本次测过的节点。
  static Future<Map<String, int>> probe({List<SponsorBlockNode>? nodes}) async {
    final list = nodes ?? await load();
    if (list.isEmpty) {
      return const {};
    }
    final dio = _newDio();
    final fresh = <String, int>{};
    try {
      await Future.wait(
        list.map((node) async {
          final ms = await _measure(dio, node.url);
          if (ms != null) {
            fresh[node.url] = ms;
          }
        }),
      );
    } finally {
      dio.close(force: true);
    }
    if (fresh.isNotEmpty) {
      await _saveLatency(fresh, list.map((e) => e.url).toSet());
    }
    return fresh;
  }

  /// 单节点测速，只更新该节点的记录
  static Future<int?> probeNode(SponsorBlockNode node) async {
    final dio = _newDio();
    try {
      final ms = await _measure(dio, node.url);
      if (ms != null) {
        await _saveLatency({node.url: ms}, {node.url});
      }
      return ms;
    } finally {
      dio.close(force: true);
    }
  }

  static Future<void> _saveLatency(
    Map<String, int> fresh,
    Set<String> measured,
  ) async {
    final merged = Map<String, int>.of(latencies)
      ..removeWhere((key, _) => measured.contains(key))
      ..addAll(fresh);
    await GStorage.localCache.put(
      LocalCacheKey.sponsorBlockNodeLatency,
      jsonEncode(merged),
    );
    await GStorage.localCache.put(
      LocalCacheKey.sponsorBlockNodeProbeTime,
      DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// 把节点写入服务器地址，同时同步给账号模块用于跳过该域 cookie
  static Future<void> apply(String url) async {
    final normalized =
        SponsorBlockNodeParser.normalizeBaseUrl(url) ?? url.trim();
    await GStorage.setting.put(SettingBoxKey.blockServer, normalized);
    AccountManager.blockServer = normalized;
  }

  static Future<void> clear() async {
    await Future.wait([
      GStorage.localCache.delete(LocalCacheKey.sponsorBlockNodeList),
      GStorage.localCache.delete(LocalCacheKey.sponsorBlockNodeListTime),
      GStorage.localCache.delete(LocalCacheKey.sponsorBlockNodeSource),
      GStorage.localCache.delete(LocalCacheKey.sponsorBlockNodeLatency),
      GStorage.localCache.delete(LocalCacheKey.sponsorBlockNodeProbeTime),
    ]);
    _nodes = const [];
    _loading = Future.value(_nodes);
  }

  /// 开启自动选择时，按需测速并切到最低延迟节点。
  /// 返回 null 表示无需动作或已是最快；否则为可展示的结果提示。
  static Future<String?> autoSelectIfNeeded({bool force = false}) {
    final running = _autoTask;
    if (running != null) {
      return running;
    }
    final task = _autoSelect(force: force);
    _autoTask = task;
    task.whenComplete(() {
      if (identical(_autoTask, task)) {
        _autoTask = null;
      }
    });
    return task;
  }

  static Future<String?> _autoSelect({required bool force}) async {
    try {
      if (!Pref.blockAutoServer) {
        return null;
      }
      final now = DateTime.now();
      if (force) {
        final last = _lastAttempt;
        if (last != null && now.difference(last) < forceCooldown) {
          return null;
        }
      } else {
        final probedAt = probeTime;
        if (probedAt != null &&
            now.difference(probedAt) < autoRefreshInterval &&
            latencies.isNotEmpty) {
          return null;
        }
      }
      final nodes = await load();
      if (nodes.isEmpty) {
        return '未导入节点清单';
      }
      _lastAttempt = now;
      final result = await probe(nodes: nodes);
      if (result.isEmpty) {
        return '测速失败，保留当前节点';
      }
      final fastest = result.entries
          .reduce((a, b) => a.value <= b.value ? a : b)
          .key;
      if (fastest == Pref.blockServer) {
        return null;
      }
      await apply(fastest);
      final node = nodes.firstWhereOrNull((e) => e.url == fastest);
      return '已自动切换到 ${node?.label ?? fastest}（${result[fastest]}ms）';
    } catch (_) {
      return null;
    }
  }

  static Dio _newDio({Duration timeout = probeTimeout}) => Dio(
    BaseOptions(
      connectTimeout: timeout,
      sendTimeout: timeout,
      receiveTimeout: timeout,
      responseType: ResponseType.plain,
      followRedirects: true,
      validateStatus: (_) => true,
      headers: {'user-agent': BrowserUa.pc},
    ),
  );

  static Future<int?> _measure(Dio dio, String base) async {
    final watch = Stopwatch()..start();
    try {
      final res = await dio.get('$base/api/skipSegments/0000');
      watch.stop();
      return res.statusCode == 200 ? watch.elapsedMilliseconds : null;
    } catch (_) {
      watch.stop();
      return null;
    }
  }

  static String _dioMessage(DioException e) => switch (e.type) {
    DioExceptionType.connectionTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.receiveTimeout => '请求超时',
    DioExceptionType.connectionError => '连接失败',
    _ => e.message ?? '请求失败',
  };
}
