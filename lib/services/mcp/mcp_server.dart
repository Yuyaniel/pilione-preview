import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/services/mcp/mcp_rpc.dart';
import 'package:PiliPlus/services/mcp/mcp_tools.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;

/// 一次工具调用的记录，供设置页展示
class McpCallRecord {
  const McpCallRecord({
    required this.tool,
    required this.ok,
    required this.time,
    required this.durationMs,
    this.error,
  });

  final String tool;
  final bool ok;
  final DateTime time;
  final int durationMs;
  final String? error;
}

/// 供外部 agent 连接的本地 MCP 服务。
///
/// 只监听 127.0.0.1，必须带 Bearer token；Android 上电脑端需先执行
/// `adb forward tcp:<port> tcp:<port>` 才能访问。
class McpServer {
  McpServer._();

  static final McpServer instance = McpServer._();

  static const int defaultPort = 18765;
  static const int minPort = 1024;
  static const int maxPort = 65535;
  static const int _maxBodyBytes = 1 << 20;

  HttpServer? _server;
  Future<String?>? _starting;
  String? _lastError;
  final Completer<void> _requestReady = Completer<void>();

  /// Request 初始化完成后调用；在此之前收到的 MCP 请求会先等待，避免启动竞态。
  void markRequestReady() {
    if (!_requestReady.isCompleted) {
      _requestReady.complete();
    }
  }

  static const int _maxCallRecords = 50;
  final List<McpCallRecord> _callRecords = [];
  int _callCount = 0;
  int _failedCallCount = 0;

  /// 最近调用记录（最新在后），设置页监听它刷新
  final ValueNotifier<List<McpCallRecord>> recentCalls = ValueNotifier(
    const [],
  );

  int get callCount => _callCount;

  int get failedCallCount => _failedCallCount;

  late final McpRpc _rpc = McpRpc(
    tools: buildMcpTools(),
    serverName: 'pilione',
    serverVersion: BuildConfig.versionName,
    instructions: mcpInstructions,
    onToolCall: _recordCall,
  );

  void _recordCall(String tool, bool ok, String? error, int durationMs) {
    _callCount++;
    if (!ok) {
      _failedCallCount++;
    }
    _callRecords.add(
      McpCallRecord(
        tool: tool,
        ok: ok,
        time: DateTime.now(),
        durationMs: durationMs,
        error: error,
      ),
    );
    if (_callRecords.length > _maxCallRecords) {
      _callRecords.removeAt(0);
    }
    recentCalls.value = List.unmodifiable(_callRecords);
  }

  bool get isRunning => _server != null;

  bool get isStarting => _starting != null;

  int? get port => _server?.port;

  String? get lastError => _lastError;

  String get endpoint => 'http://127.0.0.1:${port ?? Pref.mcpServerPort}/mcp';

  static String ensureToken() {
    final existing = Pref.mcpServerToken;
    if (existing.isNotEmpty) {
      return existing;
    }
    return regenerateToken();
  }

  static String regenerateToken() {
    final random = Random.secure();
    final bytes = List<int>.generate(24, (_) => random.nextInt(256));
    final token = base64UrlEncode(bytes).replaceAll('=', '');
    GStorage.setting.put(SettingBoxKey.mcpServerToken, token);
    return token;
  }

  Future<String?> startIfEnabled() async {
    if (!Pref.mcpServerEnabled) {
      return null;
    }
    return start();
  }

  /// 返回 null 表示启动成功，否则为错误提示
  Future<String?> start({int? port}) {
    final starting = _starting;
    if (starting != null) {
      return starting;
    }
    if (_server != null) {
      return Future<String?>.value();
    }
    final task = _start(port: port);
    _starting = task;
    task.whenComplete(() {
      if (identical(_starting, task)) {
        _starting = null;
      }
    });
    return task;
  }

  Future<String?> _start({int? port}) async {
    final listenPort = port ?? Pref.mcpServerPort;
    if (listenPort < minPort || listenPort > maxPort) {
      _lastError = '端口需在 $minPort-$maxPort 之间';
      return _lastError;
    }
    ensureToken();
    _lastError = null;
    try {
      final server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        listenPort,
        shared: false,
      );
      // 启动过程中用户可能已经关掉开关，此时不要留着一个没人管的服务
      if (!Pref.mcpServerEnabled) {
        await server.close(force: true);
        return null;
      }
      _server = server;
      server.listen(
        (request) => unawaited(_handle(request)),
        onError: (Object error, StackTrace stackTrace) {
          _lastError = '$error';
        },
      );
      return null;
    } on SocketException catch (e) {
      _lastError = e.osError?.message ?? e.message;
      return '端口 $listenPort 无法监听：$_lastError';
    } catch (e) {
      _lastError = '$e';
      return '启动失败：$e';
    }
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      if (request.uri.path != '/mcp') {
        response
          ..statusCode = HttpStatus.notFound
          ..write('Not Found');
        await response.close();
        return;
      }
      if (request.method != 'POST') {
        response
          ..statusCode = HttpStatus.methodNotAllowed
          ..headers.set(HttpHeaders.allowHeader, 'POST')
          ..write('Method Not Allowed');
        await response.close();
        return;
      }
      final origin = request.headers.value('origin');
      if (origin != null && !_isLocalOrigin(origin)) {
        response
          ..statusCode = HttpStatus.forbidden
          ..write('Origin not allowed');
        await response.close();
        return;
      }
      final token = Pref.mcpServerToken;
      final authorization = request.headers.value(
        HttpHeaders.authorizationHeader,
      );
      if (token.isEmpty ||
          authorization == null ||
          !_safeEquals(authorization, 'Bearer $token')) {
        response
          ..statusCode = HttpStatus.unauthorized
          ..headers.set(
            HttpHeaders.wwwAuthenticateHeader,
            'Bearer realm="pilione"',
          )
          ..write('Unauthorized');
        await response.close();
        return;
      }
      if (request.contentLength > _maxBodyBytes) {
        response
          ..statusCode = HttpStatus.requestEntityTooLarge
          ..write('Request body too large');
        await response.close();
        return;
      }
      final builder = BytesBuilder(copy: false);
      var tooLarge = false;
      await for (final chunk in request) {
        if (builder.length + chunk.length > _maxBodyBytes) {
          tooLarge = true;
          break;
        }
        builder.add(chunk);
      }
      if (tooLarge) {
        response
          ..statusCode = HttpStatus.requestEntityTooLarge
          ..write('Request body too large');
        await response.close();
        return;
      }
      dynamic payload;
      try {
        payload = jsonDecode(utf8.decode(builder.takeBytes()));
      } on FormatException {
        await _writeJson(response, {
          'jsonrpc': '2.0',
          'id': null,
          'error': {'code': -32700, 'message': 'Parse error'},
        });
        return;
      }
      await _requestReady.future;
      final result = await _rpc.handle(payload);
      if (result == null) {
        response.statusCode = HttpStatus.accepted;
        await response.close();
        return;
      }
      await _writeJson(response, result);
    } catch (e) {
      try {
        response.statusCode = HttpStatus.internalServerError;
        await _writeJson(response, {
          'jsonrpc': '2.0',
          'id': null,
          'error': {'code': -32603, 'message': 'Internal error: $e'},
        });
      } catch (_) {
        try {
          await response.close();
        } catch (_) {}
      }
    }
  }

  Future<void> _writeJson(HttpResponse response, Object? body) async {
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }

  static bool _isLocalOrigin(String origin) {
    final uri = Uri.tryParse(origin);
    if (uri == null) {
      return false;
    }
    return uri.host == '127.0.0.1' || uri.host == 'localhost';
  }

  /// 定长比较，避免时序侧信道
  static bool _safeEquals(String a, String b) {
    if (a.length != b.length) {
      return false;
    }
    var difference = 0;
    for (var i = 0; i < a.length; i++) {
      difference |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return difference == 0;
  }
}
