import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/services/lan_sync/lan_sync_service.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

class LanSyncPage extends StatefulWidget {
  const LanSyncPage({super.key});

  @override
  State<LanSyncPage> createState() => _LanSyncPageState();
}

class _LanSyncPageState extends State<LanSyncPage> {
  late bool _enabled = Pref.lanSyncEnabled;
  late final int _port = Pref.lanSyncPort;
  final _ipCtr = TextEditingController();
  final _portCtr = TextEditingController(text: '${Pref.lanSyncPort}');
  final List<LanPeer> _peers = [];

  bool _busy = false;
  bool _scanning = false;
  bool _connecting = false;
  bool _syncing = false;
  String? _error;
  String? _ip;
  Timer? _autoScan;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final service = LanSyncService.instance;
    await service.resolveDeviceName();
    final ip = await service.resolveLocalIp();
    if (!mounted) {
      return;
    }
    setState(() => _ip = ip);
    if (_enabled && !service.isRunning) {
      await _start(silent: true);
    }
    if (mounted) {
      await _scan();
      _startAutoScan();
    }
  }

  @override
  void dispose() {
    _autoScan?.cancel();
    _ipCtr.dispose();
    _portCtr.dispose();
    super.dispose();
  }

  /// 开启后每 10 秒静默重扫一次，设备上线下线都能反映出来
  void _startAutoScan() {
    _autoScan?.cancel();
    _autoScan = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted || !_enabled || _scanning) {
        return;
      }
      _scan(silent: true);
    });
  }

  Future<void> _toggle(bool value) async {
    if (_busy) {
      return;
    }
    setState(() {
      _enabled = value;
      _error = null;
    });
    await GStorage.setting.put(SettingBoxKey.lanSyncEnabled, value);
    if (value) {
      await _start();
      if (mounted) {
        _startAutoScan();
        await _scan();
      }
    } else {
      _autoScan?.cancel();
      await LanSyncService.instance.stop();
      if (!mounted) {
        return;
      }
      setState(() {});
      SmartDialog.showToast('局域网同步已关闭');
    }
  }

  Future<void> _start({bool silent = false}) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    final error = await LanSyncService.instance.start(port: _port);
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
      _ip = LanSyncService.instance.localIp ?? _ip;
    });
    if (error != null) {
      await GStorage.setting.put(SettingBoxKey.lanSyncEnabled, false);
      if (mounted) {
        setState(() => _enabled = false);
      }
      SmartDialog.showToast(error);
    } else if (!silent) {
      SmartDialog.showToast('已开启，等待其它设备连接');
    }
  }

  Future<void> _scan({bool silent = false}) async {
    if (_scanning) {
      return;
    }
    if (!silent) {
      setState(() => _scanning = true);
    }
    final peers = await LanSyncService.instance.discover();
    if (!mounted) {
      return;
    }
    setState(() {
      _scanning = false;
      if (!silent || peers.isNotEmpty) {
        _peers
          ..clear()
          ..addAll(peers);
      }
    });
  }

  Future<void> _connect({String? ip, int? port}) async {
    if (_connecting) {
      return;
    }
    final targetIp = (ip ?? _ipCtr.text).trim();
    final targetPort = port ?? int.tryParse(_portCtr.text.trim());
    final address = InternetAddress.tryParse(targetIp);
    if (address == null || address.type != InternetAddressType.IPv4) {
      SmartDialog.showToast('请输入正确的 IPv4 地址');
      return;
    }
    if (targetPort == null ||
        targetPort < LanSyncService.minPort ||
        targetPort > LanSyncService.maxPort) {
      SmartDialog.showToast(
        '端口需在 ${LanSyncService.minPort}-${LanSyncService.maxPort} 之间',
      );
      return;
    }

    setState(() => _connecting = true);
    final peer = await _probe(targetIp, targetPort);
    if (!mounted) {
      return;
    }
    setState(() => _connecting = false);
    if (peer == null) {
      SmartDialog.showToast('连接失败，请确认对方已开启同步');
      return;
    }
    setState(() {
      _peers.removeWhere((e) => e.id == peer.id || e.address == peer.address);
      _peers.insert(0, peer);
    });
    SmartDialog.showToast('已连接 ${peer.name}');
  }

  Future<LanPeer?> _probe(String ip, int port) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final request = await client.getUrl(Uri.parse('http://$ip:$port/ping'));
      final response = await request.close().timeout(
        const Duration(seconds: 3),
      );
      if (response.statusCode != HttpStatus.ok) {
        return null;
      }
      final body = await response.transform(utf8.decoder).join();
      final payload = jsonDecode(body);
      if (payload is! Map) {
        return null;
      }
      return LanPeer(
        id: payload['id']?.toString() ?? '$ip:$port',
        name: payload['name']?.toString() ?? ip,
        ip: ip,
        port: port,
        platform: payload['platform']?.toString() ?? '',
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _sync(LanPeer peer) async {
    if (_syncing) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text('同步到 ${peer.name}？'),
          content: const Text(
            '将把本机的设置、账号信息、搜索历史、黑名单等推送到对方，'
            '并覆盖对方现有数据。此操作不可撤销。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('开始同步'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _syncing = true);
    SmartDialog.showLoading(msg: '正在推送…');
    final result = await LanSyncService.instance.pushBackup(peer);
    SmartDialog.dismiss();
    if (!mounted) {
      return;
    }
    setState(() => _syncing = false);
    if (result.ok) {
      final warning = result.message;
      SmartDialog.showToast(
        warning == null || warning.isEmpty ? '同步完成' : '同步完成，但$warning',
      );
    } else {
      SmartDialog.showToast('同步失败：${result.message}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final running = LanSyncService.instance.isRunning;
    final activePort = LanSyncService.instance.port ?? _port;

    return SimpleScaffold(
      appBar: AppBar(title: const Text('同步到其它设备')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          MediaQuery.viewPaddingOf(context).bottom + 40,
        ),
        children: [
          _localCard(theme, running, activePort),
          if (running && activePort != _port)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '端口 $_port 被占用，已自动改用 $activePort',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          const SizedBox(height: 16),
          _manualCard(theme),
          const SizedBox(height: 26),
          Row(
            children: [
              Text(
                '局域网设备',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: _scanning ? null : _scan,
                child: Text(_scanning ? '扫描中…' : '扫描局域网'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (_peers.isEmpty)
            _emptyCard(theme)
          else
            ..._peers.map((peer) => _peerTile(theme, peer)),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: TextStyle(fontSize: 12, color: scheme.error),
              ),
            ),
        ],
      ),
    );
  }

  Widget _localCard(ThemeData theme, bool running, int activePort) {
    final scheme = theme.colorScheme;
    final onPrimary = scheme.onPrimary;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 12, 18),
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Icon(Icons.router_outlined, color: onPrimary, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '本机：${LanSyncService.instance.deviceName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: onPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _ip == null
                      ? '正在获取本机地址…'
                      : '$_ip:$activePort — ${running ? '等待其它设备连接' : '已关闭'}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: onPrimary.withValues(alpha: 0.82),
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: _enabled,
            onChanged: _busy ? null : _toggle,
            activeThumbColor: onPrimary,
            activeTrackColor: onPrimary.withValues(alpha: 0.34),
            inactiveThumbColor: onPrimary,
            inactiveTrackColor: onPrimary.withValues(alpha: 0.16),
            trackOutlineColor: WidgetStatePropertyAll(
              onPrimary.withValues(alpha: 0.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _manualCard(ThemeData theme) {
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '手动连接',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                flex: 3,
                child: _input(
                  theme,
                  controller: _ipCtr,
                  label: 'IP 地址',
                  hint: '192.168.1.102',
                  keyboardType: TextInputType.text,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: _input(
                  theme,
                  controller: _portCtr,
                  label: '端口',
                  hint: '6888',
                  keyboardType: TextInputType.number,
                  digitsOnly: true,
                ),
              ),
              const SizedBox(width: 6),
              IconButton.filledTonal(
                onPressed: _connecting ? null : _connect,
                icon: _connecting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add),
                tooltip: '连接',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _input(
    ThemeData theme, {
    required TextEditingController controller,
    required String label,
    required String hint,
    required TextInputType keyboardType,
    bool digitsOnly = false,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      textInputAction: TextInputAction.next,
      inputFormatters: digitsOnly
          ? [FilteringTextInputFormatter.digitsOnly]
          : null,
      style: theme.textTheme.bodyMedium,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 14,
        ),
      ),
    );
  }

  Widget _emptyCard(ThemeData theme) {
    final scheme = theme.colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 26),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Text(
            '未找到同一局域网内的其它设备',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: _scanning ? null : _scan,
            child: Text(_scanning ? '扫描中…' : '扫描局域网'),
          ),
        ],
      ),
    );
  }

  Widget _peerTile(ThemeData theme, LanPeer peer) {
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: ListTile(
        onTap: _syncing ? null : () => _sync(peer),
        leading: Icon(Icons.devices_other_outlined, color: scheme.primary),
        title: Text(
          peer.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyLarge,
        ),
        subtitle: Text(
          peer.platform.isEmpty
              ? peer.address
              : '${peer.address} · ${peer.platform}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        trailing: _syncing
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : TextButton(
                onPressed: () => _sync(peer),
                child: const Text('同步'),
              ),
      ),
    );
  }
}
