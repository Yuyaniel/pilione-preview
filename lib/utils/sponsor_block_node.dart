/// 空降助手节点清单的纯 Dart 解析层：不依赖 Flutter，便于单独测试。
library;

/// 节点清单里的单个空降助手节点
class SponsorBlockNode {
  const SponsorBlockNode({
    required this.url,
    this.region,
    this.owner,
    this.role,
    this.mode,
  });

  /// 归一化后的接口基址，形如 https://bsb.example.com
  final String url;

  /// 地区标注，如 CN-GZ、HK、Cloudflare
  final String? region;

  /// 维护者/提供方名称
  final String? owner;

  /// primary / mirror
  final String? role;

  /// read-write / upstream-first
  final String? mode;

  String get label {
    final parts = <String>[?region, ?owner];
    return parts.isEmpty ? (Uri.tryParse(url)?.host ?? url) : parts.join(' · ');
  }

  /// 角色与读写模式，用于列表副标题，缺失时为 null
  String? get description {
    final parts = <String>[
      if (role == 'primary') '主节点' else if (role != null) '镜像',
      ?mode,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

abstract final class SponsorBlockNodeParser {
  /// 解析 servers.v4.json，也兼容纯数组与字符串数组。
  /// 无有效节点时返回 null。
  static List<SponsorBlockNode>? parseManifest(dynamic json) {
    final List<dynamic>? servers = switch (json) {
      {'servers': final List<dynamic> list} => list,
      final List<dynamic> list => list,
      _ => null,
    };
    if (servers == null) {
      return null;
    }
    final seen = <String>{};
    final nodes = <SponsorBlockNode>[];
    for (final item in servers) {
      String? rawUrl;
      String? region;
      String? owner;
      String? role;
      String? mode;
      if (item is String) {
        rawUrl = item;
      } else if (item is Map) {
        rawUrl =
            _text(item['url']) ??
            _text(item['server']) ??
            _text(item['baseUrl']);
        region = _text(item['region']);
        owner = _text(item['owner']);
        role = _text(item['role']);
        mode = _text(item['mode']);
        if (owner == null && item['provider'] is Map) {
          owner = _text((item['provider'] as Map)['name']);
        }
      }
      final url = normalizeBaseUrl(rawUrl);
      if (url == null || !seen.add(url)) {
        continue;
      }
      nodes.add(
        SponsorBlockNode(
          url: url,
          region: region,
          owner: owner,
          role: role,
          mode: mode,
        ),
      );
    }
    return nodes.isEmpty ? null : nodes;
  }

  /// 归一化节点基址：只接受 https，去掉结尾斜杠与 /api 后缀。
  /// 清单文件地址、内网地址、带账号密码的地址都会被拒绝。
  static String? normalizeBaseUrl(String? input) {
    if (input == null) {
      return null;
    }
    final uri = Uri.tryParse(input.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    final host = uri.host.toLowerCase();
    if (!_isAllowedHost(host)) {
      return null;
    }
    var path = uri.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    if (path.endsWith('/api')) {
      path = path.substring(0, path.length - 4);
    }
    // 节点是接口基址，不是清单或网页
    final lowerPath = path.toLowerCase();
    if (lowerPath.endsWith('.json') || lowerPath.endsWith('.html')) {
      return null;
    }
    final port = uri.hasPort ? ':${uri.port}' : '';
    return 'https://$host$port$path';
  }

  static final _hostRegex = RegExp(r'^[\w-]+(?:\.[\w-]+)+$');
  static final _ipv4Regex = RegExp(r'^\d{1,3}(?:\.\d{1,3}){3}$');

  static bool _isAllowedHost(String host) {
    if (host == 'localhost' ||
        host.endsWith('.localhost') ||
        host.endsWith('.local') ||
        host.endsWith('.internal') ||
        host.endsWith('.lan')) {
      return false;
    }
    if (_ipv4Regex.hasMatch(host)) {
      return _isPublicIpv4(host);
    }
    return _hostRegex.hasMatch(host);
  }

  static bool _isPublicIpv4(String host) {
    final parts = host.split('.').map(int.tryParse).toList();
    if (parts.length != 4 || parts.any((e) => e == null || e < 0 || e > 255)) {
      return false;
    }
    final a = parts[0]!;
    final b = parts[1]!;
    if (a == 0 || a == 10 || a == 127) {
      return false;
    }
    if (a == 169 && b == 254) {
      return false;
    }
    if (a == 172 && b >= 16 && b <= 31) {
      return false;
    }
    if (a == 192 && b == 168) {
      return false;
    }
    if (a == 100 && b >= 64 && b <= 127) {
      return false;
    }
    return true;
  }

  static String? _text(dynamic value) {
    if (value is String) {
      final text = value.trim();
      return text.isEmpty ? null : text;
    }
    return null;
  }
}
