import 'dart:convert';

import 'package:PiliPlus/services/mcp/mcp_rpc.dart';
import 'package:PiliPlus/services/mcp/mcp_tool.dart';
import 'package:flutter_test/flutter_test.dart';

McpTool _echoTool() => McpTool(
  name: 'echo',
  title: 'Echo',
  description: '回显 value',
  readOnly: true,
  inputSchema: const {
    'type': 'object',
    'properties': {
      'value': {'type': 'string'},
    },
  },
  handler: (args) async => <String, Object?>{
    'ok': true,
    'value': args['value'],
  },
);

McpTool _failTool() => McpTool(
  name: 'fail',
  title: 'Fail',
  description: '固定失败',
  inputSchema: const {'type': 'object', 'properties': {}},
  handler: (args) async => throw const McpToolException('boom'),
);

McpRpc _rpc() => McpRpc(
  tools: [_echoTool(), _failTool()],
  serverName: 'test',
  serverVersion: '1.0.0',
  instructions: 'test instructions',
);

Map<String, Object?> _asMap(Object? value) => value as Map<String, Object?>;

void main() {
  test('initialize 返回协商版本与工具能力', () async {
    final response = _asMap(
      await _rpc().handle({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {'protocolVersion': '2025-03-26'},
      }),
    );
    expect(response['id'], 1);
    final result = _asMap(response['result']);
    expect(result['protocolVersion'], '2025-03-26');
    expect(result['serverInfo'], {'name': 'test', 'version': '1.0.0'});
    expect(_asMap(result['capabilities'])['tools'], isNotNull);
    expect(result['instructions'], 'test instructions');
  });

  test('未知协议版本回落到最新版本', () async {
    final response = _asMap(
      await _rpc().handle({
        'jsonrpc': '2.0',
        'id': 'x',
        'method': 'initialize',
        'params': {'protocolVersion': '1999-01-01'},
      }),
    );
    expect(
      _asMap(response['result'])['protocolVersion'],
      McpRpc.latestProtocolVersion,
    );
  });

  test('tools/list 带 schema 与只读标注', () async {
    final response = _asMap(
      await _rpc().handle({'jsonrpc': '2.0', 'id': 2, 'method': 'tools/list'}),
    );
    final tools = _asMap(response['result'])['tools'] as List<dynamic>;
    expect(tools.length, 2);
    final echo = _asMap(tools.first);
    expect(echo['name'], 'echo');
    expect(_asMap(echo['inputSchema'])['properties'], isNotNull);
    expect(_asMap(echo['annotations'])['readOnlyHint'], true);
  });

  test('tools/call 返回文本与结构化内容', () async {
    final response = _asMap(
      await _rpc().handle({
        'jsonrpc': '2.0',
        'id': 3,
        'method': 'tools/call',
        'params': {
          'name': 'echo',
          'arguments': {'value': 'hi'},
        },
      }),
    );
    final result = _asMap(response['result']);
    expect(result['isError'], false);
    final content = (result['content'] as List<dynamic>).first;
    expect(_asMap(content)['text'], contains('"value":"hi"'));
    expect(_asMap(result['structuredContent'])['ok'], true);
  });

  test('工具异常以 isError 返回而不是 JSON-RPC 错误', () async {
    final response = _asMap(
      await _rpc().handle({
        'jsonrpc': '2.0',
        'id': 4,
        'method': 'tools/call',
        'params': {'name': 'fail'},
      }),
    );
    final result = _asMap(response['result']);
    expect(result['isError'], true);
    final text =
        _asMap((result['content'] as List<dynamic>).first)['text'] as String;
    final payload = _asMap(jsonDecode(text));
    final error = _asMap(payload['error']);
    expect(error['message'], 'boom');
    expect(error['code'], 'TOOL_ERROR');
    expect(error['retryable'], false);
    expect(response.containsKey('error'), isFalse);
  });

  test('结构化错误保留风控字段', () async {
    final rpc = McpRpc(
      tools: [
        McpTool(
          name: 'risk',
          title: 'Risk',
          description: '',
          inputSchema: const {'type': 'object', 'properties': {}},
          handler: (args) async => throw const McpToolException(
            '风控校验失败',
            code: 'RISK_CONTROL',
            biliCode: -352,
          ),
        ),
      ],
      serverName: 'test',
      serverVersion: '1.0.0',
    );
    final response = _asMap(
      await rpc.handle({
        'jsonrpc': '2.0',
        'id': 9,
        'method': 'tools/call',
        'params': {'name': 'risk'},
      }),
    );
    final result = _asMap(response['result']);
    final text =
        _asMap((result['content'] as List<dynamic>).first)['text'] as String;
    final error = _asMap(_asMap(jsonDecode(text))['error']);
    expect(error['code'], 'RISK_CONTROL');
    expect(error['bili_code'], -352);
    expect(error['retryable'], false);
  });

  test('通知不产生响应，批量里只回请求', () async {
    final rpc = _rpc();
    expect(
      await rpc.handle({
        'jsonrpc': '2.0',
        'method': 'notifications/initialized',
      }),
      isNull,
    );
    final batch = await rpc.handle([
      {'jsonrpc': '2.0', 'id': 5, 'method': 'ping'},
      {'jsonrpc': '2.0', 'method': 'notifications/initialized'},
    ]);
    expect(batch, isA<List<dynamic>>());
    expect((batch as List<dynamic>).length, 1);
  });

  test('未知方法与非法参数返回标准错误码', () async {
    final unknown = _asMap(
      await _rpc().handle({'jsonrpc': '2.0', 'id': 6, 'method': 'nope'}),
    );
    expect(_asMap(unknown['error'])['code'], -32601);

    final invalid = _asMap(
      await _rpc().handle({
        'jsonrpc': '2.0',
        'id': 7,
        'method': 'tools/call',
        'params': {'name': 'missing'},
      }),
    );
    expect(_asMap(invalid['error'])['code'], -32602);

    final badRequest = _asMap(
      await _rpc().handle({'jsonrpc': '1.0', 'id': 8, 'method': 'ping'}),
    );
    expect(_asMap(badRequest['error'])['code'], -32600);
  });

  test('缺少 id 的非法消息也不回应', () async {
    expect(await _rpc().handle({'jsonrpc': '1.0', 'method': 'ping'}), isNull);
    expect(await _rpc().handle('not a map'), isNotNull);
  });
}
