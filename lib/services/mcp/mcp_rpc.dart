import 'dart:convert';

import 'package:PiliPlus/services/mcp/mcp_tool.dart';

/// JSON-RPC 2.0 分发器，只负责 MCP 协议层，不碰网络与 App 状态。
class McpRpc {
  McpRpc({
    required List<McpTool> tools,
    required this.serverName,
    required this.serverVersion,
    this.instructions,
    this.onToolCall,
  }) : _tools = {for (final tool in tools) tool.name: tool};

  /// 每次工具调用结束后回调，用于记录调用日志与统计
  final void Function(String tool, bool ok, String? error, int durationMs)?
  onToolCall;

  static const List<String> supportedProtocolVersions = [
    '2024-11-05',
    '2025-03-26',
    '2025-06-18',
  ];

  static const String latestProtocolVersion = '2025-06-18';

  final Map<String, McpTool> _tools;
  final String serverName;
  final String serverVersion;
  final String? instructions;

  List<McpTool> get tools => List.unmodifiable(_tools.values);

  /// 处理单条或批量消息。全部是通知时返回 null（HTTP 应回 202）。
  Future<Object?> handle(dynamic payload) async {
    if (payload is List) {
      if (payload.isEmpty) {
        return _error(null, -32600, 'Invalid Request');
      }
      final responses = <Map<String, Object?>>[];
      for (final item in payload) {
        final response = await _handleMessage(item);
        if (response != null) {
          responses.add(response);
        }
      }
      return responses.isEmpty ? null : responses;
    }
    return _handleMessage(payload);
  }

  Future<Map<String, Object?>?> _handleMessage(dynamic payload) async {
    if (payload is! Map) {
      return _error(null, -32600, 'Invalid Request');
    }
    final message = Map<String, dynamic>.from(payload);
    final hasId = message.containsKey('id');
    final id = message['id'];
    if (message['jsonrpc'] != '2.0') {
      return hasId ? _error(id, -32600, 'Invalid Request') : null;
    }
    final method = message['method'];
    if (method is! String) {
      return hasId ? _error(id, -32600, 'Invalid Request') : null;
    }
    // 通知（如 notifications/initialized）不需要回应
    if (!hasId) {
      return null;
    }
    try {
      return switch (method) {
        'initialize' => _result(id, _initialize(message['params'])),
        'ping' => _result(id, const <String, Object?>{}),
        'tools/list' => _result(id, _toolsList()),
        'tools/call' => await _callTool(id, message['params']),
        _ => _error(id, -32601, 'Method not found: $method'),
      };
    } catch (e) {
      return _error(id, -32603, 'Internal error: $e');
    }
  }

  Map<String, Object?> _initialize(dynamic params) {
    final requested = params is Map ? params['protocolVersion'] : null;
    final version =
        requested is String && supportedProtocolVersions.contains(requested)
        ? requested
        : latestProtocolVersion;
    return {
      'protocolVersion': version,
      'capabilities': {
        'tools': {'listChanged': false},
      },
      'serverInfo': {'name': serverName, 'version': serverVersion},
      if (instructions != null) 'instructions': instructions,
    };
  }

  Map<String, Object?> _toolsList() => {
    'tools': [for (final tool in _tools.values) _toolJson(tool)],
  };

  Map<String, Object?> _toolJson(McpTool tool) => {
    'name': tool.name,
    'title': tool.title,
    'description': tool.description,
    'inputSchema': tool.inputSchema,
    'annotations': {
      'readOnlyHint': tool.readOnly,
      'destructiveHint': tool.destructive,
      'openWorldHint': false,
    },
  };

  Future<Map<String, Object?>> _callTool(dynamic id, dynamic params) async {
    if (params is! Map) {
      return _error(id, -32602, 'Invalid params');
    }
    final name = params['name'];
    if (name is! String) {
      return _error(id, -32602, 'Invalid params: name');
    }
    final tool = _tools[name];
    if (tool == null) {
      return _error(id, -32602, 'Unknown tool: $name');
    }
    final rawArguments = params['arguments'];
    final Map<String, dynamic> args;
    if (rawArguments == null) {
      args = <String, dynamic>{};
    } else if (rawArguments is Map) {
      args = Map<String, dynamic>.from(rawArguments);
    } else {
      return _error(id, -32602, 'Invalid params: arguments');
    }
    final stopwatch = Stopwatch()..start();
    try {
      final result = await tool.handler(args);
      onToolCall?.call(name, true, null, stopwatch.elapsedMilliseconds);
      final text = result is String ? result : jsonEncode(result);
      return _result(id, {
        'content': [
          {'type': 'text', 'text': text},
        ],
        if (result is Map<String, Object?>) 'structuredContent': result,
        'isError': false,
      });
    } on McpToolException catch (e) {
      onToolCall?.call(
        name,
        false,
        '${e.code}: ${e.message}',
        stopwatch.elapsedMilliseconds,
      );
      return _result(id, {
        'content': [
          {'type': 'text', 'text': jsonEncode(e.toJson())},
        ],
        'isError': true,
      });
    } catch (e) {
      onToolCall?.call(name, false, '$e', stopwatch.elapsedMilliseconds);
      return _result(id, {
        'content': [
          {
            'type': 'text',
            'text': jsonEncode({
              'error': {
                'code': 'INTERNAL',
                'message': '$e',
                'retryable': false,
              },
            }),
          },
        ],
        'isError': true,
      });
    }
  }

  Map<String, Object?> _result(Object? id, Object? result) => {
    'jsonrpc': '2.0',
    'id': id,
    'result': result,
  };

  Map<String, Object?> _error(Object? id, int code, String message) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  };
}
