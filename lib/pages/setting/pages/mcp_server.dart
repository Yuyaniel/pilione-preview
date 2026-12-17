import 'dart:convert';

import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/services/mcp/mcp_server.dart';
import 'package:PiliPlus/services/mcp/mcp_tools.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

class McpServerPage extends StatefulWidget {
  const McpServerPage({super.key});

  @override
  State<McpServerPage> createState() => _McpServerPageState();
}

class _McpServerPageState extends State<McpServerPage> {
  bool _enabled = Pref.mcpServerEnabled;
  int _port = Pref.mcpServerPort;
  late String _token = McpServer.ensureToken();
  bool _busy = false;
  String? _error;

  String get _endpoint =>
      'http://127.0.0.1:${McpServer.instance.port ?? _port}/mcp';

  @override
  void initState() {
    super.initState();
    if (_enabled && !McpServer.instance.isRunning) {
      _start(silent: true);
    }
    McpServer.instance.recentCalls.addListener(_onCallsChanged);
  }

  @override
  void dispose() {
    McpServer.instance.recentCalls.removeListener(_onCallsChanged);
    super.dispose();
  }

  void _onCallsChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  static String _formatTime(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}:'
      '${time.second.toString().padLeft(2, '0')}';

  Future<void> _start({bool silent = false}) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    final error = await McpServer.instance.start(port: _port);
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
    if (error != null) {
      await GStorage.setting.put(SettingBoxKey.mcpServerEnabled, false);
      if (mounted) {
        setState(() => _enabled = false);
      }
      SmartDialog.showToast(error);
    } else if (!silent && Pref.mcpServerEnabled) {
      SmartDialog.showToast('MCP 服务已启动');
    }
  }

  Future<void> _stop() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    await McpServer.instance.stop();
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      _error = null;
    });
  }

  Future<void> _toggle(bool value) async {
    setState(() {
      _enabled = value;
      _error = null;
    });
    await GStorage.setting.put(SettingBoxKey.mcpServerEnabled, value);
    if (value) {
      await _start();
    } else {
      await _stop();
      if (mounted) {
        SmartDialog.showToast('MCP 服务已停止');
      }
    }
  }

  Future<void> _editPort() async {
    var text = '$_port';
    final value = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('监听端口'),
          content: TextField(
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (value) => text = value,
            decoration: const InputDecoration(
              hintText: '18765',
              helperText: '1024-65535，重启后生效',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () {
                final parsed = int.tryParse(text);
                if (parsed == null ||
                    parsed < McpServer.minPort ||
                    parsed > McpServer.maxPort) {
                  SmartDialog.showToast(
                    '端口需在 ${McpServer.minPort}-${McpServer.maxPort} 之间',
                  );
                  return;
                }
                Navigator.pop(dialogContext, parsed);
              },
              child: const Text('确定'),
            ),
          ],
        );
      },
    );
    if (value == null || !mounted) {
      return;
    }
    await GStorage.setting.put(SettingBoxKey.mcpServerPort, value);
    final restart = McpServer.instance.isRunning;
    if (restart) {
      await _stop();
      if (!mounted) {
        return;
      }
    }
    setState(() => _port = value);
    if (restart) {
      await _start();
    }
  }

  void _showToken() {
    var token = _token;
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('访问令牌'),
              content: SingleChildScrollView(
                child: SelectableText(
                  token,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    token = McpServer.regenerateToken();
                    if (mounted) {
                      setState(() => _token = token);
                    }
                    setDialogState(() {});
                    SmartDialog.showToast('令牌已重置');
                  },
                  child: const Text('重新生成'),
                ),
                TextButton(
                  onPressed: () => Utils.copyText(token),
                  child: const Text('复制'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('关闭'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _copyEndpoint() {
    Utils.copyText(_endpoint);
  }

  void _copyConfig() {
    final config = const JsonEncoder.withIndent('  ').convert({
      'mcpServers': {
        'pilione': {
          'type': 'http',
          'url': _endpoint,
          'headers': {'Authorization': 'Bearer $_token'},
        },
      },
    });
    Utils.copyText(config);
  }

  void _copyAdb() {
    Utils.copyText('adb forward tcp:$_port tcp:$_port');
  }

  String _maskedToken(String token) {
    if (token.length <= 12) {
      return token;
    }
    return '${token.substring(0, 6)}…${token.substring(token.length - 4)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titleStyle = TextStyle(
      fontSize: 15,
      color: theme.colorScheme.onSurface,
    );
    final subTitleStyle = TextStyle(
      fontSize: 12,
      color: theme.colorScheme.outline,
    );
    final divider = Divider(
      height: 1,
      color: theme.colorScheme.outline.withValues(alpha: 0.1),
    );
    final running = McpServer.instance.isRunning;
    final records = McpServer.instance.recentCalls.value;
    final toolLines = [
      for (final tool in buildMcpTools())
        '${tool.name}（${tool.title}${tool.destructive ? '，会改账号' : ''}）',
    ].join('\n');
    final String status;
    Color? statusColor;
    if (_busy || McpServer.instance.isStarting) {
      status = '启动中…';
    } else if (_error != null) {
      status = '错误';
      statusColor = theme.colorScheme.error;
    } else if (running) {
      status = '运行中';
      statusColor = theme.colorScheme.primary;
    } else {
      status = '未启动';
    }

    return SimpleScaffold(
      appBar: AppBar(title: const Text('MCP 服务')),
      body: ListView(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewPaddingOf(context).bottom + 100,
        ),
        children: [
          const SizedBox(height: 8),
          ListTile(
            dense: true,
            onTap: () => _toggle(!_enabled),
            title: Text('启用 MCP 服务', style: titleStyle),
            subtitle: Text(
              '只监听手机本机 127.0.0.1，外部 agent 需带令牌访问；App 退到后台可能被系统暂停',
              style: subTitleStyle,
            ),
            trailing: Transform.scale(
              alignment: Alignment.centerRight,
              scale: 0.8,
              child: Switch(value: _enabled, onChanged: _toggle),
            ),
          ),
          divider,
          ListTile(
            dense: true,
            onTap: _editPort,
            title: Text('监听端口', style: titleStyle),
            subtitle: Text('修改后会自动重启服务', style: subTitleStyle),
            trailing: Text('$_port', style: const TextStyle(fontSize: 13)),
          ),
          divider,
          ListTile(
            dense: true,
            onTap: _showToken,
            title: Text('访问令牌', style: titleStyle),
            subtitle: Text(_maskedToken(_token), style: subTitleStyle),
            trailing: Text(
              '点击查看',
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          divider,
          ListTile(
            dense: true,
            onTap: _copyEndpoint,
            title: Text('连接地址', style: titleStyle),
            subtitle: Text(_endpoint, style: subTitleStyle),
            trailing: Text(
              '复制',
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          divider,
          ListTile(
            dense: true,
            onTap: _copyConfig,
            title: Text('客户端配置', style: titleStyle),
            subtitle: Text(
              '复制 mcpServers JSON，可直接粘进支持 HTTP 传输的 MCP 客户端',
              style: subTitleStyle,
            ),
          ),
          divider,
          ListTile(
            dense: true,
            onTap: _copyAdb,
            title: Text('电脑端转发命令', style: titleStyle),
            subtitle: Text(
              'adb forward tcp:$_port tcp:$_port',
              style: subTitleStyle,
            ),
          ),
          divider,
          ListTile(
            dense: true,
            title: Text('服务状态', style: titleStyle),
            trailing: Text(
              status,
              style: TextStyle(fontSize: 13, color: statusColor),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                _error!,
                style: TextStyle(fontSize: 12, color: theme.colorScheme.error),
              ),
            ),
          divider,
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 6),
            child: Text('调用统计', style: theme.textTheme.titleSmall),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              '总计 ${McpServer.instance.callCount} 次，失败 '
              '${McpServer.instance.failedCallCount} 次',
              style: TextStyle(fontSize: 12, color: theme.colorScheme.outline),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
            child: records.isEmpty
                ? Text(
                    '暂无调用记录',
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.outline,
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final record in records.reversed.take(10))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '${_formatTime(record.time)} ${record.tool} '
                            '${record.ok ? '成功' : '失败'} '
                            '${record.durationMs}ms'
                            '${record.ok ? '' : ' · ${record.error ?? ''}'}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: record.ok
                                  ? theme.colorScheme.outline
                                  : theme.colorScheme.error,
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
          divider,
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 6),
            child: Text('可用工具', style: theme.textTheme.titleSmall),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              toolLines,
              style: TextStyle(
                fontSize: 12,
                height: 1.7,
                color: theme.colorScheme.outline,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 6),
            child: Text('说明', style: theme.textTheme.titleSmall),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
            child: Text(
              '备注只写在本机（Pref.remarkMids），不会同步到 B 站，也不会改动对方昵称。\n'
              '关注分组、创建/删除分组、关注/取关会真实修改 B 站账号，调用前请确认。\n'
              '批量调整分组先 plan_move 看 diff，再 apply_move 执行；计划 5 分钟过期、单次有效。\n'
              '读接口失败会自动重试 2 次，错误以 JSON 返回 code / retryable 等字段。\n'
              'Android 上电脑端无法直连手机 127.0.0.1，先用上面的 adb forward 命令转发。',
              style: TextStyle(
                fontSize: 12,
                height: 1.7,
                color: theme.colorScheme.outline,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
