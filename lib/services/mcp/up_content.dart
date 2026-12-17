import 'dart:convert';

import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_tag/data.dart';
import 'package:PiliPlus/services/mcp/mcp_tool.dart';
import 'package:PiliPlus/services/mcp/video_zone.dart';

/// 只读取原投稿，保留分页位置；视频详情按账号隔离做短时、限量缓存。
class McpUpContent {
  McpUpContent({
    required this.fetchPage,
    required this.fetchDetail,
    required this.fetchTags,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Future<DynamicsDataModel> Function(int mid, String offset) fetchPage;
  final Future<VideoDetailData> Function(String bvid) fetchDetail;
  final Future<List<VideoTagItem>?> Function(String bvid) fetchTags;
  final DateTime Function() _now;
  final _cache = <String, ({DateTime time, Map<String, Object?> fields})>{};
  static const _cacheLifetime = Duration(minutes: 5);
  static const _cacheLimit = 200;
  static final _bvidPattern = RegExp(r'^BV[0-9A-Za-z]{10}$');
  DateTime? _lastRequestAt;

  Future<Map<String, Object?>> read({
    required int mid,
    int limit = 5,
    String cursor = '',
    bool includePartition = true,
    bool includeTags = true,
    String cacheScope = '',
  }) async {
    final (offset, startIndex) = _decodeCursor(mid, cursor);
    final data = await fetchPage(mid, offset);
    final items = data.items ?? const <DynamicItemModel>[];
    final results = <Map<String, Object?>>[];
    final seen = <String>{};
    McpToolException? blocked;
    var nextIndex = items.length;
    for (final (index, item) in items.indexed) {
      // 番剧追更、转发、合集更新不等同于这个 UP 的视频投稿。
      if (item.type != 'DYNAMIC_TYPE_AV' ||
          item.modules.moduleAuthor?.mid != mid) {
        continue;
      }
      final archive = item.modules.moduleDynamic?.major?.archive;
      final bvid = archive?.bvid?.trim();
      if (archive == null ||
          archive.title?.trim().isNotEmpty != true ||
          bvid == null ||
          !_bvidPattern.hasMatch(bvid) ||
          !seen.add(bvid) ||
          index < startIndex) {
        continue;
      }
      if (results.length == limit) {
        nextIndex = index;
        break;
      }
      final author = item.modules.moduleAuthor!;
      final result = <String, Object?>{
        'dynamic_id': item.idStr?.toString(),
        'title': archive.title,
        'bvid': bvid,
        if (archive.aid != null) 'aid': archive.aid,
        if (author.name != null) 'author_name': author.name,
        if (author.pubTs case final ts?) ...{
          'dynamic_timestamp': ts,
          'dynamic_time': DateTime.fromMillisecondsSinceEpoch(
            ts * 1000,
            isUtc: true,
          ).toIso8601String(),
        },
      };
      for (final field in [
        if (includePartition) 'partition',
        if (includeTags) 'tags',
      ]) {
        if (blocked != null) {
          result['${field}_error'] = blocked.toJson()['error'];
          continue;
        }
        try {
          result.addAll(await _metadata(cacheScope, bvid, field));
        } on McpToolException catch (e) {
          result['${field}_error'] = e.toJson()['error'];
          if ({
            'RISK_CONTROL',
            'REQUEST_BLOCKED',
            'RATE_LIMITED',
            'NOT_LOGGED_IN',
          }.contains(e.code)) {
            blocked = e;
          }
        }
      }
      results.add(result);
    }

    String? nextCursor;
    if (nextIndex < items.length) {
      nextCursor = _encodeCursor(mid, offset, nextIndex);
    } else if (data.hasMore == true &&
        data.offset?.isNotEmpty == true &&
        data.offset != offset &&
        data.offset != '-1') {
      nextCursor = _encodeCursor(mid, data.offset!, 0);
    }
    return {
      'mid': mid,
      'source': 'dynamic_original_uploads',
      'count': results.length,
      'has_more': nextCursor != null,
      'next_cursor': ?nextCursor,
      'items': results,
      if (results.isEmpty)
        'note': '本页没有可识别的本人视频投稿，不代表该 UP 没有投稿；可用 next_cursor 续读（如有）。',
    };
  }

  Future<Map<String, Object?>> _metadata(
    String scope,
    String bvid,
    String field,
  ) async {
    final now = _now();
    _cache.removeWhere(
      (_, value) => now.difference(value.time) >= _cacheLifetime,
    );
    final key = '$scope/$bvid/$field';
    final cached = _cache[key];
    if (cached != null) return cached.fields;
    // 只给新增的元数据请求留间隔，命中缓存时不等待。
    final last = _lastRequestAt;
    if (last != null) {
      final waitMs = 150 - _now().difference(last).inMilliseconds;
      if (waitMs > 0) {
        await Future<void>.delayed(Duration(milliseconds: waitMs));
      }
    }
    _lastRequestAt = _now();
    final Map<String, Object?> fields;
    if (field == 'partition') {
      final detail = await fetchDetail(bvid);
      final tname = detail.tname?.trim();
      fields = {
        'partition_id': detail.tid,
        'partition': tname != null && tname.isNotEmpty
            ? tname
            : (videoZoneName(detail.tid) ?? ''),
      };
    } else {
      final tags = await fetchTags(bvid);
      if (tags == null) {
        throw const McpToolException('标签接口未返回有效数据', code: 'NO_DATA');
      }
      final seen = <String>{};
      fields = {
        'tags': [
          for (final tag in tags)
            if (tag.tagName?.trim() case final name?
                when name.isNotEmpty && seen.add(name))
              {
                'name': name,
                if (tag.tagId != null) 'id': tag.tagId,
                if (tag.tagType != null) 'type': tag.tagType,
              },
        ],
      };
    }
    while (_cache.length >= _cacheLimit) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = (time: now, fields: fields);
    return fields;
  }

  String _encodeCursor(int mid, String offset, int index) => base64Url.encode(
    utf8.encode(jsonEncode({'mid': mid, 'offset': offset, 'index': index})),
  );

  (String, int) _decodeCursor(int mid, String cursor) {
    if (cursor.isEmpty) return ('', 0);
    try {
      if (cursor.length > 2048) throw const FormatException();
      final data = jsonDecode(utf8.decode(base64Url.decode(cursor)));
      if (data is Map &&
          data['mid'] == mid &&
          data['offset'] is String &&
          data['index'] is int &&
          (data['index'] as int) >= 0 &&
          (data['index'] as int) <= 1000) {
        return (data['offset'] as String, data['index'] as int);
      }
      throw const FormatException();
    } on FormatException {
      throw const McpToolException(
        'cursor 无效或属于其他 UP，请从第一页重新调用',
        code: 'INVALID_PARAMS',
      );
    }
  }
}
