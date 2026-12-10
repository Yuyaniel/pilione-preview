import 'package:PiliPlus/utils/sponsor_block_node.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseManifest', () {
    test('读取 servers.v4.json 的节点与标注', () {
      final nodes = SponsorBlockNodeParser.parseManifest({
        r'$schema': 'https://example.com/schema.json',
        'schemaVersion': 4,
        'updatedAt': '2026-12-10',
        'servers': [
          {
            'owner': 'BilibiliSponsorBlock',
            'url': 'https://bsb.prts.cc',
            'upstreamUrl': '',
            'role': 'primary',
            'region': 'SG',
            'mode': 'read-write',
            'provider': {'name': 'Re:BilibiliSponsorBlock'},
          },
          {
            'owner': 'RAINighty',
            'url': 'https://120-25-171-215.sslip.io/',
            'role': 'mirror',
            'region': 'CN-GZ',
            'mode': 'upstream-first',
            'provider': {'name': ''},
          },
        ],
      });
      expect(nodes, isNotNull);
      expect(nodes!.length, 2);
      expect(nodes[0].url, 'https://bsb.prts.cc');
      expect(nodes[0].region, 'SG');
      expect(nodes[0].owner, 'Re:BilibiliSponsorBlock');
      expect(nodes[0].role, 'primary');
      expect(nodes[0].mode, 'read-write');
      expect(nodes[0].label, 'SG · BilibiliSponsorBlock');
      expect(nodes[0].description, '主节点 · read-write');
      expect(nodes[1].url, 'https://120-25-171-215.sslip.io');
      expect(nodes[1].owner, 'RAINighty');
    });

    test('兼容纯字符串数组与去重', () {
      final nodes = SponsorBlockNodeParser.parseManifest([
        'https://a.example.com',
        'https://a.example.com/',
        {'url': 'https://b.example.com/api'},
      ]);
      expect(nodes, isNotNull);
      expect(nodes!.map((e) => e.url), [
        'https://a.example.com',
        'https://b.example.com',
      ]);
    });

    test('丢弃不安全或无效的条目', () {
      final nodes = SponsorBlockNodeParser.parseManifest({
        'servers': [
          'http://plain.example.com',
          'https://localhost',
          'https://10.0.0.1',
          'https://192.168.1.10',
          'https://bsb.example.com/servers.v4.json',
          'https://bsb.example.com',
        ],
      });
      expect(nodes, isNotNull);
      expect(nodes!.length, 1);
      expect(nodes.single.url, 'https://bsb.example.com');
    });

    test('不支持的结构返回 null', () {
      expect(SponsorBlockNodeParser.parseManifest(null), isNull);
      expect(SponsorBlockNodeParser.parseManifest('text'), isNull);
      expect(SponsorBlockNodeParser.parseManifest(<String, dynamic>{}), isNull);
      expect(
        SponsorBlockNodeParser.parseManifest({'servers': <dynamic>[]}),
        isNull,
      );
    });
  });

  group('normalizeBaseUrl', () {
    test('统一结尾斜杠与 /api', () {
      expect(
        SponsorBlockNodeParser.normalizeBaseUrl('https://bsb.Example.com/'),
        'https://bsb.example.com',
      );
      expect(
        SponsorBlockNodeParser.normalizeBaseUrl('https://bsb.example.com/api/'),
        'https://bsb.example.com',
      );
      expect(
        SponsorBlockNodeParser.normalizeBaseUrl('https://bsb.example.com:8443'),
        'https://bsb.example.com:8443',
      );
    });

    test('拒绝 http、内网与清单文件地址', () {
      expect(
        SponsorBlockNodeParser.normalizeBaseUrl('http://a.example.com'),
        isNull,
      );
      expect(
        SponsorBlockNodeParser.normalizeBaseUrl('https://127.0.0.1'),
        isNull,
      );
      expect(SponsorBlockNodeParser.normalizeBaseUrl('https://[::1]'), isNull);
      expect(
        SponsorBlockNodeParser.normalizeBaseUrl('https://x.example.com/a.json'),
        isNull,
      );
      expect(
        SponsorBlockNodeParser.normalizeBaseUrl('https://user@a.example.com'),
        isNull,
      );
      expect(
        SponsorBlockNodeParser.normalizeBaseUrl('https://a.example.com?x=1'),
        isNull,
      );
    });
  });
}
