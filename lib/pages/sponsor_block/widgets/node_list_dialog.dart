import 'package:PiliPlus/common/widgets/loading_widget/m3e_loading_indicator.dart';
import 'package:PiliPlus/utils/sponsor_block_node_store.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// 空降助手节点清单：导入、测速、选择。
/// 选中后通过 Navigator 返回节点基址。
class SponsorBlockNodeDialog extends StatefulWidget {
  const SponsorBlockNodeDialog({super.key, required this.currentServer});

  final String currentServer;

  @override
  State<SponsorBlockNodeDialog> createState() => _SponsorBlockNodeDialogState();
}

class _SponsorBlockNodeDialogState extends State<SponsorBlockNodeDialog> {
  final _nodes = <SponsorBlockNode>[];
  final _testingOne = <String>{};
  final _importController = TextEditingController();
  var _latency = <String, int>{};
  var _loading = true;
  var _testingAll = false;
  var _refreshing = false;

  @override
  void initState() {
    super.initState();
    _loadNodes();
  }

  @override
  void dispose() {
    _importController.dispose();
    super.dispose();
  }

  Future<void> _loadNodes() async {
    final nodes = await SponsorBlockNodeStore.load();
    if (!mounted) {
      return;
    }
    setState(() {
      _nodes
        ..clear()
        ..addAll(nodes);
      _latency = Map.of(SponsorBlockNodeStore.latencies);
      _loading = false;
    });
  }

  List<SponsorBlockNode> get _sorted {
    final list = [..._nodes]
      ..sort((a, b) {
        final left = _latency[a.url] ?? 0x7FFFFFFF;
        final right = _latency[b.url] ?? 0x7FFFFFFF;
        if (left != right) {
          return left.compareTo(right);
        }
        final regionA = a.region ?? '';
        final regionB = b.region ?? '';
        if (regionA != regionB) {
          return regionA.compareTo(regionB);
        }
        return a.label.compareTo(b.label);
      });
    return list;
  }

  Future<void> _testAll() async {
    if (_testingAll || _nodes.isEmpty) {
      return;
    }
    setState(() => _testingAll = true);
    final result = await SponsorBlockNodeStore.probe(nodes: _nodes);
    if (!mounted) {
      return;
    }
    setState(() {
      _testingAll = false;
      _latency = Map.of(SponsorBlockNodeStore.latencies);
    });
    if (result.isEmpty) {
      SmartDialog.showToast('测速失败，请检查网络');
    }
  }

  Future<void> _testOne(SponsorBlockNode node) async {
    if (_testingOne.contains(node.url)) {
      return;
    }
    setState(() => _testingOne.add(node.url));
    final ms = await SponsorBlockNodeStore.probeNode(node);
    if (!mounted) {
      return;
    }
    setState(() {
      _testingOne.remove(node.url);
      if (ms != null) {
        _latency[node.url] = ms;
      }
    });
    if (ms == null) {
      SmartDialog.showToast('${node.label} 测速失败');
    }
  }

  Future<void> _refresh() async {
    if (_refreshing) {
      return;
    }
    setState(() => _refreshing = true);
    final error = await SponsorBlockNodeStore.refresh();
    if (!mounted) {
      return;
    }
    setState(() => _refreshing = false);
    if (error != null) {
      SmartDialog.showToast(error);
      return;
    }
    await _loadNodes();
    if (mounted) {
      SmartDialog.showToast('清单已更新');
    }
  }

  Future<void> _import() async {
    _importController.clear();
    final error = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        var busy = false;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('导入节点清单'),
              constraints: const BoxConstraints.tightFor(width: 340),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _importController,
                      minLines: 3,
                      maxLines: 6,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        hintText: '粘贴 servers.v4.json 内容，或填写清单地址',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () {
                          _importController.text =
                              SponsorBlockNodeStore.recommendManifestUrl;
                        },
                        child: const Text('使用推荐清单地址'),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('取消'),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () async {
                          final text = _importController.text.trim();
                          if (text.isEmpty) {
                            SmartDialog.showToast('请输入清单地址或 JSON');
                            return;
                          }
                          setDialogState(() => busy = true);
                          String message;
                          try {
                            message =
                                await SponsorBlockNodeStore.importFrom(text) ??
                                '';
                          } catch (e) {
                            message = '导入失败：$e';
                          }
                          if (!dialogContext.mounted) {
                            return;
                          }
                          // 空串表示成功，null 留给「取消」
                          Navigator.pop(dialogContext, message);
                        },
                  child: busy
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('导入'),
                ),
              ],
            );
          },
        );
      },
    );
    if (!mounted || error == null) {
      return;
    }
    if (error.isNotEmpty) {
      SmartDialog.showToast(error);
      return;
    }
    await _loadNodes();
    if (mounted) {
      SmartDialog.showToast('清单已导入');
    }
  }

  String _formatTime(DateTime time) {
    String pad(int value) => value.toString().padLeft(2, '0');
    return '${time.year}-${pad(time.month)}-${pad(time.day)} '
        '${pad(time.hour)}:${pad(time.minute)}';
  }

  Widget _buildTrailing(ThemeData theme, SponsorBlockNode node) {
    if (_testingOne.contains(node.url)) {
      return const Padding(
        padding: EdgeInsets.all(8),
        child: M3ELoadingIndicator(size: Size.square(18)),
      );
    }
    final ms = _latency[node.url];
    if (ms == null) {
      return IconButton(
        tooltip: '测速',
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.speed),
        onPressed: () => _testOne(node),
      );
    }
    return GestureDetector(
      onTap: () => _testOne(node),
      child: SizedBox(
        width: 56,
        child: Text(
          '${ms}ms',
          textAlign: TextAlign.end,
          style: TextStyle(
            fontSize: 12,
            color: ms <= 500 ? theme.colorScheme.primary : null,
          ),
        ),
      ),
    );
  }

  Widget _buildEmpty(ThemeData theme) {
    return SizedBox(
      height: 220,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.playlist_add,
            size: 32,
            color: theme.colorScheme.outline,
          ),
          const SizedBox(height: 12),
          Text(
            '还没有导入节点清单',
            style: TextStyle(fontSize: 14, color: theme.colorScheme.outline),
          ),
          const SizedBox(height: 4),
          Text(
            '导入 servers.v4.json 后即可按延迟挑选',
            style: TextStyle(fontSize: 12, color: theme.colorScheme.outline),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subTitleStyle = TextStyle(
      fontSize: 12,
      color: theme.colorScheme.outline,
    );
    final updateTime = SponsorBlockNodeStore.updateTime;
    final sorted = _sorted;
    return AlertDialog(
      clipBehavior: Clip.hardEdge,
      title: const Text('服务器节点'),
      constraints: const BoxConstraints.tightFor(width: 340),
      contentPadding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      content: SizedBox(
        width: 324,
        height: 380,
        child: _loading
            ? const Center(child: M3ELoadingIndicator())
            : _nodes.isEmpty
            ? _buildEmpty(theme)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        Text(
                          '${_nodes.length} 个节点',
                          style: TextStyle(
                            fontSize: 12,
                            color: theme.colorScheme.outline,
                          ),
                        ),
                        const Spacer(),
                        if (_testingAll)
                          const Padding(
                            padding: EdgeInsets.all(8),
                            child: M3ELoadingIndicator(size: Size.square(18)),
                          )
                        else
                          TextButton(
                            onPressed: _testAll,
                            child: const Text('测速全部'),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Expanded(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: sorted.length,
                      itemBuilder: (context, index) {
                        final node = sorted[index];
                        final selected = node.url == widget.currentServer;
                        final description = node.description;
                        return ListTile(
                          dense: true,
                          selected: selected,
                          leading: Icon(
                            selected
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            size: 20,
                            color: selected ? theme.colorScheme.primary : null,
                          ),
                          title: Text(
                            node.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            description == null
                                ? node.url
                                : '$description · ${node.url}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: subTitleStyle,
                          ),
                          trailing: _buildTrailing(theme, node),
                          onTap: () => Navigator.pop(context, node.url),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            updateTime == null
                                ? '未记录清单更新时间'
                                : '清单更新于 ${_formatTime(updateTime)}',
                            style: subTitleStyle,
                          ),
                        ),
                        if (_refreshing)
                          const Padding(
                            padding: EdgeInsets.all(8),
                            child: M3ELoadingIndicator(size: Size.square(18)),
                          )
                        else
                          TextButton(
                            onPressed: _refresh,
                            child: const Text('刷新清单'),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
        TextButton(
          onPressed: _import,
          child: const Text('导入清单'),
        ),
      ],
    );
  }
}
