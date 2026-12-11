/// MCP 工具定义。工具处理器返回 JSON 可序列化的对象或字符串。
class McpTool {
  const McpTool({
    required this.name,
    required this.title,
    required this.description,
    required this.inputSchema,
    required this.handler,
    this.readOnly = false,
    this.destructive = false,
  });

  final String name;
  final String title;
  final String description;

  /// JSON Schema，直接放进 tools/list 的 inputSchema
  final Map<String, Object?> inputSchema;

  final Future<Object?> Function(Map<String, dynamic> args) handler;

  /// 只读工具不会被外部 agent 误当成修改操作
  final bool readOnly;

  /// 会真实改动 B 站账号数据的工具，客户端可据此二次确认
  final bool destructive;
}

/// 工具执行失败，message 与错误字段会交给 agent
class McpToolException implements Exception {
  const McpToolException(
    this.message, {
    this.code = 'TOOL_ERROR',
    this.httpStatus,
    this.biliCode,
    this.retryable = false,
    this.retryAfter,
  });

  final String message;

  /// 稳定的错误类别，如 NETWORK / RISK_CONTROL / NOT_LOGGED_IN
  final String code;

  final int? httpStatus;

  final int? biliCode;

  /// 调用方是否可以原样重试
  final bool retryable;

  /// 建议等待秒数
  final int? retryAfter;

  Map<String, Object?> toJson() => {
    'error': {
      'code': code,
      if (httpStatus != null) 'http_status': httpStatus,
      if (biliCode != null) 'bili_code': biliCode,
      'message': message,
      'retryable': retryable,
      if (retryAfter != null) 'retry_after': retryAfter,
    },
  };

  @override
  String toString() => message;
}
