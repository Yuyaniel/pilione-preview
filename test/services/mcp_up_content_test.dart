import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_tag/data.dart';
import 'package:PiliPlus/services/mcp/mcp_tool.dart';
import 'package:PiliPlus/services/mcp/up_content.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

const _mid = 123;
const _bv1 = 'BV1xx411c7mD';
const _bv2 = 'BV1xx411c7mE';
const _bv3 = 'BV1xx411c7mF';

Map<String, dynamic> _video(
  String bvid, {
  int mid = _mid,
  String type = 'DYNAMIC_TYPE_AV',
}) => {
  'id_str': bvid,
  'type': type,
  'modules': {
    'module_author': {'mid': mid, 'name': '测试UP', 'pub_ts': 1700000000},
    'module_dynamic': {
      'major': {
        'type': 'MAJOR_TYPE_ARCHIVE',
        'archive': {'bvid': bvid, 'aid': 1, 'title': '投稿 $bvid'},
      },
    },
  },
};

DynamicsDataModel _page(
  List<Map<String, dynamic>> items, {
  bool hasMore = false,
  String offset = '',
}) => DynamicsDataModel.fromJson({
  'items': items,
  'has_more': hasMore,
  'offset': offset,
}, applyFilters: false);

List<Map<String, Object?>> _items(Map<String, Object?> result) =>
    result['items'] as List<Map<String, Object?>>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    GStorage.setting = await Hive.openBox('settings', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('cache', bytes: Uint8List(0));
  });
  tearDownAll(Hive.close);

  test('reads titles, partition and unique tags; excludes forwards and other authors', () async {
    var detailCalls = 0;
    var tagCalls = 0;
    final service = McpUpContent(
      fetchPage: (mid, offset) async => _page([
        _video(_bv1),
        _video(_bv1),
        _video(_bv2, type: 'DYNAMIC_TYPE_FORWARD'),
        _video(_bv2, type: 'DYNAMIC_TYPE_PGC'),
        _video(_bv2, type: 'DYNAMIC_TYPE_UGC_SEASON'),
        _video(_bv2, mid: 999),
      ]),
      fetchDetail: (bvid) async {
        detailCalls++;
        return VideoDetailData.fromJson({'tid': 201, 'tname': '科学科普'});
      },
      fetchTags: (bvid) async {
        tagCalls++;
        return [
          VideoTagItem(tagId: 1, tagName: ' 科普 '),
          VideoTagItem(tagId: 1, tagName: '科普'),
          VideoTagItem(tagName: ''),
        ];
      },
    );
    final result = await service.read(mid: _mid);
    final item = _items(result).single;
    expect(item['title'], '投稿 $_bv1');
    expect(item['partition_id'], 201);
    expect(item['partition'], '科学科普');
    expect(item['tags'], [
      {'name': '科普', 'id': 1},
    ]);
    expect(item['dynamic_time'], '2023-11-14T22:13:20.000Z');
    expect(result['has_more'], false);
    expect(detailCalls, 1);
    expect(tagCalls, 1);
  });

  test('limit preserves rest of page then advances remote offset', () async {
    final requestedOffsets = <String>[];
    final service = McpUpContent(
      fetchPage: (mid, offset) async {
        requestedOffsets.add(offset);
        return offset.isEmpty
            ? _page(
                [_video(_bv1), _video(_bv2)],
                hasMore: true,
                offset: 'page2',
              )
            : _page([_video(_bv3)]);
      },
      fetchDetail: (_) async => throw StateError('metadata must be disabled'),
      fetchTags: (_) async => throw StateError('metadata must be disabled'),
    );
    var cursor = '';
    final videos = <Object?>[];
    for (var i = 0; i < 3; i++) {
      final result = await service.read(
        mid: _mid,
        limit: 1,
        cursor: cursor,
        includePartition: false,
        includeTags: false,
      );
      videos.add(_items(result).single['bvid']);
      if (i < 2) {
        expect(result['has_more'], true);
        cursor = result['next_cursor'] as String;
      } else {
        expect(result['has_more'], false);
        expect(result.containsKey('next_cursor'), false);
      }
    }
    expect(videos, [_bv1, _bv2, _bv3]);
    expect(requestedOffsets, ['', '', 'page2']);
  });

  test('malformed or wrong-UP cursor fails before any request', () async {
    final service = McpUpContent(
      fetchPage: (_, _) async => throw StateError('should not request'),
      fetchDetail: (_) async => throw StateError('should not request'),
      fetchTags: (_) async => throw StateError('should not request'),
    );
    final wrongMid = base64Url.encode(
      utf8.encode(
        jsonEncode({
          'mid': 999,
          'offset': '',
          'index': 0,
        }),
      ),
    );
    for (final cursor in ['!', wrongMid]) {
      await expectLater(
        service.read(mid: _mid, cursor: cursor),
        throwsA(
          isA<McpToolException>().having(
            (e) => e.code,
            'code',
            'INVALID_PARAMS',
          ),
        ),
      );
    }
  });

  test('empty page can continue; repeated server offset stops', () async {
    var requests = 0;
    final service = McpUpContent(
      fetchPage: (_, offset) async {
        requests++;
        return _page([], hasMore: true, offset: 'same');
      },
      fetchDetail: (_) async => throw StateError('should not request'),
      fetchTags: (_) async => throw StateError('should not request'),
    );
    final first = await service.read(mid: _mid);
    expect(first['count'], 0);
    expect(first['has_more'], true);
    final second = await service.read(
      mid: _mid,
      cursor: first['next_cursor'] as String,
    );
    expect(second['has_more'], false);
    expect(requests, 2);
  });

  test('metadata failure preserves title and other fields; risk stops extra requests', () async {
    var tagCalls = 0;
    final service = McpUpContent(
      fetchPage: (_, _) => Future.value(_page([_video(_bv1), _video(_bv2)])),
      fetchDetail: (_) async => throw const McpToolException(
        '暂时失败',
        code: 'NETWORK',
        retryable: true,
      ),
      fetchTags: (_) {
        tagCalls++;
        throw const McpToolException(
          '风控',
          code: 'RISK_CONTROL',
          biliCode: -352,
        );
      },
    );
    final result = await service.read(mid: _mid);
    final items = _items(result);
    expect(items.length, 2);
    expect(items[0]['title'], '投稿 $_bv1');
    expect((items[0]['partition_error'] as Map)['code'], 'NETWORK');
    expect((items[1]['tags_error'] as Map)['code'], 'RISK_CONTROL');
    expect(tagCalls, 1);
  });

  test(
    'metadata cache is short-lived, scoped by account and respects switches',
    () async {
      var now = DateTime.utc(2026, 12, 15);
      var details = 0;
      var tags = 0;
      final service = McpUpContent(
        now: () => now,
        fetchPage: (_, _) async => _page([_video(_bv1)]),
        fetchDetail: (_) async {
          details++;
          return VideoDetailData(tid: 201, tname: '科学科普');
        },
        fetchTags: (_) async {
          tags++;
          return [];
        },
      );
      await service.read(
        mid: _mid,
        includePartition: false,
        includeTags: false,
      );
      expect((details, tags), (0, 0));
      await service.read(mid: _mid, cacheScope: 'a');
      await service.read(mid: _mid, cacheScope: 'a');
      expect((details, tags), (1, 1));
      await service.read(mid: _mid, cacheScope: 'b');
      expect((details, tags), (2, 2));
      now = now.add(const Duration(minutes: 6));
      await service.read(mid: _mid, cacheScope: 'a');
      expect((details, tags), (3, 3));
    },
  );

  test('raw MCP feed ignores display word filters', () {
    DynamicsDataModel.banWordForDyn = [RegExp('投稿')];
    DynamicsDataModel.enableFilter = true;
    addTearDown(() => DynamicsDataModel.enableFilter = false);
    final data = _page([_video(_bv1)], hasMore: true, offset: 'next');
    expect(
      data.items!.single.modules.moduleDynamic!.major!.archive!.title,
      '投稿 $_bv1',
    );
    expect(data.offset, 'next');
    expect(data.loadNext, isNull);
  });
}
