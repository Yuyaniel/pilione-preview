import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/utils/config_archive.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:archive/archive.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

/// 局域网内被发现的设备
class LanPeer {
  const LanPeer({
    required this.id,
    required this.name,
    required this.ip,
    required this.port,
    required this.platform,
  });

  final String id;
  final String name;
  final String ip;
  final int port;
  final String platform;

  String get address => '$ip:$port';
}

class LanSyncResult {
  const LanSyncResult({required this.ok, this.message});

  final bool ok;
  final String? message;
}

/// 局域网同步的发现、监听与推送服务。
///
/// 监听端口优先用 6888；被占用时自动换 6889-6891，再不行交给系统分配。
/// 实际端口通过发现应答告知对端，所以手动连接失败时仍可用扫描结果。
class LanSyncService {
  LanSyncService._();

  static final LanSyncService instance = LanSyncService._();

  static const int defaultPort = 6888;
  static const int minPort = 1024;
  static const int maxPort = 65535;

  /// 备用端口，避免 6888 被其它软件占用时功能不可用
  static const List<int> fallbackPorts = [6889, 6890, 6891];

  /// 探测包依次发往这些端口，覆盖 mDNS 之外的广播发现
  static const List<int> discoveryPorts = [37020, 37021, 37022];

  static const int _maxArchiveBytes = 64 * 1024 * 1024;

  HttpServer? _http;
  RawDatagramSocket? _responder;
  StreamSubscription<RawSocketEvent>? _responderSub;
  String? _deviceName;
  String? _localIp;
  bool _applying = false;
  Future<String?>? _starting;

  bool get isRunning => _http != null;

  /// 实际监听端口，可能与请求的端口不同
  int? get port => _http?.port;

  String get deviceName => _deviceName ?? Platform.localHostname;

  String? get localIp => _localIp;

  /// 设备号只在首次使用时生成并持久化，用于过滤扫描结果里的自己
  static String ensureDeviceId() {
    final box = GStorage.setting;
    final existing = box.get(SettingBoxKey.lanSyncDeviceId);
    if (existing is String && existing.isNotEmpty) {
      return existing;
    }
    final random = Random.secure();
    final id = List<int>.generate(8, (_) => random.nextInt(256))
        .map((e) => e.toRadixString(16).padLeft(2, '0'))
        .join();
    unawaited(box.put(SettingBoxKey.lanSyncDeviceId, id));
    return id;
  }

  Future<String> resolveDeviceName() async {
    if (_deviceName != null) {
      return _deviceName!;
    }
    var name = Platform.localHostname;
    try {
      final plugin = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        name = (await plugin.androidInfo).model;
      } else if (Platform.isIOS) {
        name = (await plugin.iosInfo).name;
      } else if (Platform.isWindows) {
        name = (await plugin.windowsInfo).computerName;
      } else if (Platform.isMacOS) {
        name = (await plugin.macOsInfo).computerName;
      } else if (Platform.isLinux) {
        name = (await plugin.linuxInfo).prettyName;
      }
    } catch (_) {
      // 取不到型号时退回主机名
    }
    if (name.trim().isEmpty) {
      name = Platform.localHostname;
    }
    _deviceName = name;
    return name;
  }

  Future<String?> resolveLocalIp() async {
    if (_localIp != null) {
      return _localIp;
    }
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final candidates = <String>[];
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          final ip = address.address;
          if (ip.startsWith('169.254.')) {
            continue;
          }
          candidates.add(ip);
        }
      }
      if (candidates.isEmpty) {
        return null;
      }
      candidates.sort((a, b) => _score(b).compareTo(_score(a)));
      return _localIp = candidates.first;
    } catch (_) {
      return null;
    }
  }

  /// 私有网段优先，避免选中 VPN 或虚拟网卡
  static int _score(String ip) {
    if (ip.startsWith('192.168.')) {
      return 3;
    }
    if (ip.startsWith('10.')) {
      return 2;
    }
    if (ip.startsWith('172.')) {
      final parts = ip.split('.');
      final second = parts.length > 1 ? int.tryParse(parts[1]) : null;
      if (second != null && second >= 16 && second <= 31) {
        return 2;
      }
    }
    return 1;
  }

  Future<String?> start({int port = defaultPort}) {
    if (_http != null) {
      return Future.value(null);
    }
    return _starting ??= _doStart(port: port).whenComplete(
      () => _starting = null,
    );
  }

  Future<String?> _doStart({required int port}) async {
    final candidates = <int>[
      port,
      for (final fallback in fallbackPorts)
        if (fallback != port) fallback,
      0,
    ];
    HttpServer? server;
    for (final candidate in candidates) {
      try {
        server = await HttpServer.bind(InternetAddress.anyIPv4, candidate);
        break;
      } on SocketException {
        // 该端口被占用，换下一个
      }
    }
    if (server == null) {
      return '无法监听任何端口，请检查网络权限';
    }
    _http = server;
    server.listen(_handle);
    await resolveDeviceName();
    _localIp = await resolveLocalIp();
    await _startResponder();
    return null;
  }

  Future<void> stop() async {
    await _responderSub?.cancel();
    _responderSub = null;
    _responder?.close();
    _responder = null;
    await _http?.close(force: true);
    _http = null;
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    response.headers.contentType = ContentType.json;
    try {
      if (request.method == 'GET' && request.uri.path == '/ping') {
        response.write(jsonEncode(_peerJson()));
      } else if (request.method == 'POST' &&
          request.uri.path == '/sync' &&
          request.headers.value('x-pilione-sync') == '1') {
        await _receiveArchive(request, response);
      } else {
        response
          ..statusCode = HttpStatus.notFound
          ..write(jsonEncode({'ok': false, 'error': 'not_found'}));
      }
    } catch (e) {
      response
        ..statusCode = HttpStatus.internalServerError
        ..write(jsonEncode({'ok': false, 'error': '$e'}));
    } finally {
      await response.close();
    }
  }

  Future<void> _receiveArchive(
    HttpRequest request,
    HttpResponse response,
  ) async {
    if (_applying) {
      response
        ..statusCode = HttpStatus.conflict
        ..write(jsonEncode({'ok': false, 'error': '正在应用另一份配置'}));
      return;
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in request) {
      builder.add(chunk);
      if (builder.length > _maxArchiveBytes) {
        response
          ..statusCode = HttpStatus.requestEntityTooLarge
          ..write(jsonEncode({'ok': false, 'error': '数据包过大'}));
        return;
      }
    }
    final bytes = builder.takeBytes();
    if (bytes.isEmpty) {
      response
        ..statusCode = HttpStatus.badRequest
        ..write(jsonEncode({'ok': false, 'error': '数据包为空'}));
      return;
    }

    _applying = true;
    try {
      final warning = await ConfigArchive.import(
        bytes,
        onWarning: (_) async => true,
      );
      response.write(jsonEncode({'ok': true, 'message': warning ?? ''}));
      SmartDialog.showToast('已接收并应用一份局域网配置');
    } catch (e) {
      response
        ..statusCode = HttpStatus.badRequest
        ..write(jsonEncode({'ok': false, 'error': '$e'}));
    } finally {
      _applying = false;
    }
  }

  Map<String, dynamic> _peerJson() => {
    'id': ensureDeviceId(),
    'name': _deviceName ?? Platform.localHostname,
    'port': port ?? defaultPort,
    'platform': Platform.operatingSystem,
    'version': BuildConfig.versionName,
  };

  /// 只回应探测包，不主动广播自己的存在
  Future<void> _startResponder() async {
    if (_responder != null) {
      return;
    }
    RawDatagramSocket? socket;
    for (final discoveryPort in discoveryPorts) {
      try {
        socket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          discoveryPort,
          reuseAddress: true,
        );
        break;
      } on SocketException {
        // 换下一个发现端口
      }
    }
    if (socket == null) {
      return;
    }
    socket.broadcastEnabled = true;
    _responder = socket;
    _responderSub = socket.listen((event) {
      if (event != RawSocketEvent.read) {
        return;
      }
      final datagram = socket!.receive();
      if (datagram == null) {
        return;
      }
      try {
        final payload = jsonDecode(utf8.decode(datagram.data));
        if (payload is Map && payload['t'] == 'probe') {
          final reply = _peerJson()..['t'] = 'peer';
          socket.send(
            utf8.encode(jsonEncode(reply)),
            datagram.address,
            datagram.port,
          );
        }
      } catch (_) {
        // 非法报文直接丢弃
      }
    });
  }

  Future<List<LanPeer>> discover({
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final found = <String, LanPeer>{};
    RawDatagramSocket? socket;
    StreamSubscription<RawSocketEvent>? sub;
    try {
      final local = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      local.broadcastEnabled = true;
      socket = local;
      sub = local.listen((event) {
        if (event != RawSocketEvent.read) {
          return;
        }
        final datagram = local.receive();
        if (datagram == null) {
          return;
        }
        try {
          final payload = jsonDecode(utf8.decode(datagram.data));
          if (payload is Map && payload['t'] == 'peer') {
            final peer = _peerFrom(payload, datagram.address.address);
            if (peer != null) {
              found[peer.id] = peer;
            }
          }
        } catch (_) {
          // 非法报文直接丢弃
        }
      });
      final probe = utf8.encode(
        jsonEncode({'t': 'probe', 'v': 1, 'id': ensureDeviceId()}),
      );
      for (final discoveryPort in discoveryPorts) {
        local.send(probe, InternetAddress('255.255.255.255'), discoveryPort);
      }
      await Future<void>.delayed(timeout);
    } catch (_) {
      return const [];
    } finally {
      await sub?.cancel();
      socket?.close();
    }
    final list = found.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return list;
  }

  /// 把本机配置打包后推送到对端，由对端直接应用
  Future<LanSyncResult> pushBackup(LanPeer peer) async {
    final Uint8List bytes;
    try {
      final out = OutputMemoryStream();
      ConfigArchive.export(out);
      bytes = out.getBytes();
      out.closeSync();
    } catch (e) {
      return LanSyncResult(ok: false, message: '打包失败：$e');
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.postUrl(
        Uri.parse('http://${peer.ip}:${peer.port}/sync'),
      );
      request.headers
        ..contentType = ContentType('application', 'zip')
        ..set('x-pilione-sync', '1');
      request
        ..contentLength = bytes.length
        ..add(bytes);
      final response = await request.close().timeout(
        const Duration(seconds: 120),
      );
      final body = await response.transform(utf8.decoder).join();
      final payload = jsonDecode(body);
      if (response.statusCode == HttpStatus.ok &&
          payload is Map &&
          payload['ok'] == true) {
        return LanSyncResult(
          ok: true,
          message: payload['message']?.toString(),
        );
      }
      final error = payload is Map ? payload['error']?.toString() : null;
      return LanSyncResult(
        ok: false,
        message: error ?? '对方返回 ${response.statusCode}',
      );
    } catch (e) {
      return LanSyncResult(ok: false, message: '连接失败：$e');
    } finally {
      client.close(force: true);
    }
  }

  LanPeer? _peerFrom(Map payload, String ip) {
    final id = payload['id'];
    final peerPort = payload['port'];
    if (id is! String || id.isEmpty || id == ensureDeviceId()) {
      return null;
    }
    if (peerPort is! int || peerPort < minPort || peerPort > maxPort) {
      return null;
    }
    final rawName = payload['name'];
    final name = rawName is String && rawName.trim().isNotEmpty
        ? rawName.trim()
        : ip;
    return LanPeer(
      id: id,
      name: name,
      ip: ip,
      port: peerPort,
      platform: payload['platform']?.toString() ?? '',
    );
  }
}
