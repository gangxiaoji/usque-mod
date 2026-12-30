import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/usque_theme.dart';

import '../nodes/latency.dart';
import '../nodes/node_edit.dart';
import '../nodes/node_model.dart';
import '../nodes/node_store.dart';
import '../nodes/singbox_channel.dart';
import '../nodes/subscription_parser.dart';
import '../nodes/warp_account.dart';
import '../nodes/warp_config.dart';
import '../nodes/zip_text.dart';

/// Phase-1 nodes page: subscriptions + manual nodes + sing-box connect.
/// Self-contained; does not depend on AppController internals. The
/// shell injects three callbacks for the WARP account node, which
/// runs on the Usque engine rather than sing-box.
class NodesScreen extends StatefulWidget {
  const NodesScreen({
    super.key,
    this.warpAccount,
    this.onToggleWarpAccount,
    this.warpAccountConnected,
  });

  /// Non-secret snapshot of the active profile's registered account.
  final WarpAccountInfo? Function()? warpAccount;

  /// Connect/disconnect the engine (same action as the home page).
  final Future<void> Function()? onToggleWarpAccount;

  /// Whether the engine is currently connected.
  final bool Function()? warpAccountConnected;
  @override
  State<NodesScreen> createState() => _NodesScreenState();
}

class _NodesScreenState extends State<NodesScreen> {
  final _store = NodeStore();
  final _core = SingBoxChannel();
  bool _loading = true;
  bool _busy = false;
  bool _coreAvailable = false;
  bool _running = false;
  String? _message;
  String _group = 'all'; // 'all' | 'manual' | subscription id
  bool _testing = false;
  LatencyKind _latencyKind = LatencyKind.tcp;
  bool _multiSelect = false;
  final Set<String> _checked = {};
  String? _testProgress;
  String _query = '';
  Timer? _dueTimer;

  @override
  void dispose() {
    _dueTimer?.cancel();
    super.dispose();
  }

  String _autoUpdateText(NodeSubscription s) {
    if (s.autoUpdateHours <= 0) return '自动更新已关闭';
    final next = s.nextUpdateMs;
    final when = next == null
        ? '下次打开时更新'
        : '下次 ${DateTime.fromMillisecondsSinceEpoch(next).toString().substring(5, 16)}';
    return '自动更新${NodeSubscription.autoUpdateLabel(s.autoUpdateHours)} · $when';
  }

  Widget _autoUpdateDropdown(int value, ValueChanged<int> onChanged) {
    return DropdownButtonFormField<int>(
      initialValue: NodeSubscription.autoUpdateChoices.contains(value)
          ? value
          : 24,
      decoration: const InputDecoration(labelText: '自动更新'),
      items: [
        for (final h in NodeSubscription.autoUpdateChoices)
          DropdownMenuItem(
            value: h,
            child: Text(NodeSubscription.autoUpdateLabel(h)),
          ),
      ],
      onChanged: (v) => onChanged(v ?? value),
    );
  }

  @override
  void initState() {
    super.initState();
    unawaited(_init());
  }

  Future<void> _init() async {
    await _store.load();
    _coreAvailable = await _core.coreAvailable;
    _running = await _core.running;
    if (mounted) setState(() => _loading = false);
    unawaited(
      _store.refreshDue().then((_) {
        if (mounted) setState(() {});
      }),
    );
    // Keep checking while the page is open so intervals (e.g. hourly
    // subscription updates, 15-minute folder latency) actually fire
    // without reopening the page. Background runs are not possible
    // (system limits), so schedules only fire while the app is open.
    unawaited(_runDueLatency());
    _dueTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      unawaited(
        _store.refreshDue().then((_) {
          if (mounted) setState(() {});
        }),
      );
      unawaited(_runDueLatency());
    });
  }

  void _say(String m) => setState(() => _message = m);

  Future<void> _addSubscription() async {
    final nameCtl = TextEditingController();
    final urlCtl = TextEditingController();
    var folderId = NodeStore.isFolderGroup(_group)
        ? NodeStore.folderIdOfGroup(_group)
        : NodeFolder.defaultId;
    var autoUpdateHours = _store.defaultAutoUpdateHours;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('添加订阅'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtl,
                decoration: const InputDecoration(labelText: '名称'),
              ),
              TextField(
                controller: urlCtl,
                decoration: const InputDecoration(
                  labelText: '订阅链接 (http/https)',
                  hintText: 'v2rayNG / sing-box / Clash 格式均可',
                ),
              ),
              DropdownButtonFormField<String>(
                initialValue: folderId,
                decoration: const InputDecoration(labelText: '放入文件夹'),
                items: [
                  for (final f in _store.folders)
                    DropdownMenuItem(value: f.id, child: Text(f.name)),
                ],
                onChanged: (v) => setLocal(() => folderId = v ?? folderId),
              ),
              _autoUpdateDropdown(
                autoUpdateHours,
                (v) => setLocal(() => autoUpdateHours = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('添加并更新'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || urlCtl.text.trim().isEmpty) return;
    final sub = await _store.addSubscription(
      name: nameCtl.text,
      url: urlCtl.text,
      folderId: folderId,
      autoUpdateHours: autoUpdateHours,
    );
    await _refresh(sub);
  }

  Future<bool> _confirm(String title, String body) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(body),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('删除'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _newFolder() async {
    final ctl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('新建文件夹'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          decoration: const InputDecoration(labelText: '文件夹名称'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('创建'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final folder = await _store.addFolder(ctl.text);
    setState(() => _group = NodeStore.folderGroup(folder.id));
    _say('已创建文件夹 ${folder.name}');
  }

  Future<void> _renameFolder(NodeFolder folder) async {
    final ctl = TextEditingController(text: folder.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('重命名文件夹'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          decoration: const InputDecoration(labelText: '文件夹名称'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _store.renameFolder(folder, ctl.text);
    setState(() {});
  }

  Future<void> _deleteFolder(NodeFolder folder) async {
    final subs = _store.subscriptionsInFolder(folder.id);
    final count = _store.nodesInGroup(NodeStore.folderGroup(folder.id)).length;
    if (!await _confirm(
      '删除文件夹「${folder.name}」?',
      '将同时删除里面 ${subs.length} 个订阅和 $count 个节点，此操作不可恢复。',
    )) {
      return;
    }
    await _store.deleteFolder(folder);
    setState(() => _group = 'all');
    _say('已删除文件夹 ${folder.name}');
  }

  Future<void> _deleteSubscription(NodeSubscription sub) async {
    if (!await _confirm(
      '删除订阅「${sub.name}」?',
      '将同时删除它的 ${sub.nodeCount} 个节点，此操作不可恢复。',
    )) {
      return;
    }
    await _store.deleteSubscription(sub);
    setState(() {
      if (_group == sub.id) {
        _group = NodeStore.folderGroup(sub.folderId);
      }
    });
    _say('已删除订阅 ${sub.name}');
  }

  Future<void> _editSubscription(NodeSubscription sub) async {
    final nameCtl = TextEditingController(text: sub.name);
    final urlCtl = TextEditingController(text: sub.url);
    var folderId = sub.folderId;
    var autoUpdateHours = sub.autoUpdateHours;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('编辑订阅'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtl,
                decoration: const InputDecoration(labelText: '名称'),
              ),
              TextField(
                controller: urlCtl,
                decoration: const InputDecoration(
                  labelText: '订阅链接 (http/https)',
                  helperText: '换地址后保存会自动重新拉取',
                ),
              ),
              DropdownButtonFormField<String>(
                initialValue: folderId,
                decoration: const InputDecoration(labelText: '所在文件夹'),
                items: [
                  for (final f in _store.folders)
                    DropdownMenuItem(value: f.id, child: Text(f.name)),
                ],
                onChanged: (v) => setLocal(() => folderId = v ?? folderId),
              ),
              _autoUpdateDropdown(
                autoUpdateHours,
                (v) => setLocal(() => autoUpdateHours = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final urlChanged = await _store.editSubscription(
      sub,
      name: nameCtl.text,
      url: urlCtl.text,
      folderId: folderId,
      autoUpdateHours: autoUpdateHours,
    );
    setState(() {});
    if (urlChanged) {
      _say('地址已更换，正在重新拉取…');
      await _refresh(sub);
    } else {
      _say('已保存 ${sub.name}');
    }
  }

  Future<void> _moveSubscription(NodeSubscription sub) async {
    final target = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('移动「${sub.name}」到文件夹'),
        children: [
          for (final f in _store.folders)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, f.id),
              child: Row(
                children: [
                  Icon(
                    f.id == sub.folderId
                        ? LucideIcons.circleCheck
                        : LucideIcons.folder,
                  ),
                  const SizedBox(width: 8),
                  Text(f.name),
                ],
              ),
            ),
        ],
      ),
    );
    if (target == null || target == sub.folderId) return;
    await _store.moveSubscription(sub, target);
    setState(() {});
    _say('已移动到 ${_store.folderById(target)?.name}');
  }

  Future<void> _deleteNode(ProxyNode node) async {
    if (!await _confirm('删除节点「${node.tag}」?', '此操作不可恢复。')) return;
    await _store.deleteNode(node);
    setState(() {});
    _say('已删除节点 ${node.tag}');
  }

  Future<void> _refreshAll() async {
    if (_store.subscriptions.isEmpty) {
      _say('暂无订阅');
      return;
    }
    setState(() => _busy = true);
    final (ok, failed) = await _store.refreshAllSubscriptions();
    if (mounted) {
      setState(() => _busy = false);
      _say(
        '全部更新完成: $ok 成功${failed > 0 ? ', $failed 失败' : ''}，共 ${_store.nodes.length} 个节点',
      );
    }
  }

  Future<void> _dedupe() async {
    final removed = await _store.dedupeNodes();
    setState(() {});
    _say(removed == 0 ? '没有重复节点' : '已删除 $removed 个重复节点');
  }

  Future<void> _deleteInvalid() async {
    final invalid = _store.invalidNodes();
    if (invalid.isEmpty) {
      _say('没有无效节点（先跑延迟测试，超时/失败的才算）');
      return;
    }
    if (!await _confirm(
      '删除 ${invalid.length} 个无效节点?',
      '这些节点延迟测试超时或真实延迟失败，将被删除。',
    )) {
      return;
    }
    final removed = await _store.deleteInvalidNodes();
    setState(() {});
    _say('已删除 $removed 个无效节点');
  }

  Future<void> _deleteAllNodes() async {
    if (_store.nodes.isEmpty) {
      _say('暂无节点');
      return;
    }
    if (!await _confirm(
      '删除所有 ${_store.nodes.length} 个节点?',
      '订阅和文件夹保留，节点全部清空，此操作不可恢复。',
    )) {
      return;
    }
    final removed = await _store.deleteAllNodes();
    setState(() {
      _checked.clear();
      _multiSelect = false;
    });
    _say('已删除全部 $removed 个节点');
  }

  Future<void> _batchDelete() async {
    if (_checked.isEmpty) return;
    if (!await _confirm('删除选中的 ${_checked.length} 个节点?', '此操作不可恢复。')) {
      return;
    }
    final removed = await _store.deleteNodes(Set.of(_checked));
    setState(() {
      _checked.clear();
      _multiSelect = false;
    });
    _say('已删除 $removed 个节点');
  }

  Future<void> _batchMove() async {
    if (_checked.isEmpty) return;
    final target = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('移动 ${_checked.length} 个节点到文件夹'),
        children: [
          for (final f in _store.folders)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, f.id),
              child: Row(
                children: [
                  const Icon(LucideIcons.folder),
                  const SizedBox(width: 8),
                  Text(f.name),
                ],
              ),
            ),
        ],
      ),
    );
    if (target == null) return;
    await _store.moveNodesToFolder(Set.of(_checked), target);
    setState(() {
      _checked.clear();
      _multiSelect = false;
      _group = NodeStore.folderGroup(target);
    });
    _say('已移动到 ${_store.folderById(target)?.name}');
  }

  Widget _topMenu() {
    return PopupMenuButton<String>(
      tooltip: '更多操作',
      icon: const Icon(LucideIcons.ellipsisVertical),
      onSelected: (v) {
        switch (v) {
          case 'refreshAll':
            _refreshAll();
          case 'multi':
            setState(() {
              _multiSelect = !_multiSelect;
              _checked.clear();
            });
          case 'dedupe':
            _dedupe();
          case 'invalid':
            _deleteInvalid();
          case 'deleteAll':
            _deleteAllNodes();
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: 'refreshAll',
          child: ListTile(
            leading: Icon(LucideIcons.refreshCw),
            title: Text('全部更新'),
          ),
        ),
        PopupMenuItem(
          value: 'multi',
          child: ListTile(
            leading: const Icon(LucideIcons.listChecks),
            title: Text(_multiSelect ? '退出多选' : '多选'),
          ),
        ),
        const PopupMenuItem(
          value: 'dedupe',
          child: ListTile(
            leading: Icon(LucideIcons.copy),
            title: Text('删除重复项'),
          ),
        ),
        const PopupMenuItem(
          value: 'invalid',
          child: ListTile(
            leading: Icon(LucideIcons.heartCrack),
            title: Text('删除无效项'),
          ),
        ),
        const PopupMenuItem(
          value: 'deleteAll',
          child: ListTile(
            leading: Icon(LucideIcons.trash2),
            title: Text('删除所有节点'),
          ),
        ),
      ],
    );
  }

  Future<void> _refresh(NodeSubscription sub) async {
    setState(() => _busy = true);
    try {
      final r = await _store.refreshSubscription(sub);
      _say('${sub.name}: ${r.nodes.length} 个节点');
    } catch (e) {
      _say('更新失败: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      _say('剪贴板为空');
      return;
    }
    if (text.startsWith('http://') || text.startsWith('https://')) {
      final sub = await _store.addSubscription(
        name: '剪贴板订阅',
        url: text,
        folderId: NodeStore.isFolderGroup(_group)
            ? NodeStore.folderIdOfGroup(_group)
            : NodeFolder.defaultId,
      );
      await _refresh(sub);
      return;
    }
    await _importTextSmart(text, sourceLabel: '剪贴板');
  }

  Future<void> _importFile() async {
    final pathCtl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('从文件导入'),
        content: TextField(
          controller: pathCtl,
          decoration: const InputDecoration(
            labelText: '文件路径 (.ovpn / .conf / .json / .zip / .txt)',
            hintText: '/sdcard/Download/warp.conf',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final path = pathCtl.text.trim();
    try {
      final bytes = await File(path).readAsBytes();
      final fileName = path.split('/').last;
      final isZip = bytes.length > 4 &&
          bytes[0] == 0x50 &&
          bytes[1] == 0x4b &&
          fileName.toLowerCase().endsWith('.zip');
      if (isZip) {
        final entries = unzipTextEntries(bytes);
        if (entries.isEmpty) {
          _say('zip 里没有可导入的文本配置');
          return;
        }
        var imported = 0;
        for (final e in entries.entries) {
          imported += await _importTextSmart(
            e.value,
            sourceLabel: e.key.split('/').last,
            quiet: true,
          );
        }
        _say('从 zip 导入 $imported 个节点');
        setState(() {});
        return;
      }
      final text = utf8.decode(bytes, allowMalformed: true);
      await _importTextSmart(text, sourceLabel: fileName);
    } catch (e) {
      _say('导入失败: $e');
    }
  }

  /// Shared import path: WARP/WireGuard configs go through the
  /// edit + install-mode flow, OpenVPN gets an honest notice,
  /// everything else is parsed as subscription/share-link text.
  /// Returns how many nodes were added.
  Future<int> _importTextSmart(
    String text, {
    required String sourceLabel,
    bool quiet = false,
  }) async {
    final trimmed = text.trim();
    if (trimmed.contains('client') &&
        (trimmed.contains('remote ') || trimmed.contains('<ca>'))) {
      if (!quiet) _say('OpenVPN 引擎即将支持，.ovpn 暂不能导入');
      return 0;
    }
    final warp = parseWarpConfig(
      trimmed,
      fallbackName: sourceLabel.replaceAll(
        RegExp(r'\.(conf|json|txt)$', caseSensitive: false),
        '',
      ),
    );
    if (warp != null) {
      final installed = await _installWarpFlow(warp);
      if (!quiet && installed) _say('已添加 ${warp.name}');
      setState(() {});
      return installed ? 1 : 0;
    }
    final added = await _store.importText(trimmed);
    if (!quiet) _say('从$sourceLabel导入 $added 个节点');
    setState(() {});
    return added;
  }

  Future<void> _customJson() async {
    final ctl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('自定义配置 (JSON)'),
        content: TextField(
          controller: ctl,
          maxLines: 8,
          decoration: const InputDecoration(
            labelText: '粘贴 sing-box / WARP JSON 配置',
            alignLabelWithHint: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    if (ok != true || ctl.text.trim().isEmpty) return;
    await _importTextSmart(ctl.text, sourceLabel: '自定义配置');
  }

  /// WARP import: edit service protocol / name / address / port,
  /// then choose plain vs obfuscated install. Returns true when a
  /// node was added.
  Future<bool> _installWarpFlow(ProxyNode parsed) async {
    var service = WarpServiceProtocol.wireguard;
    final nameCtl = TextEditingController(text: parsed.name);
    final hostCtl = TextEditingController(text: parsed.server);
    final portCtl = TextEditingController(text: '${parsed.serverPort}');
    final extra = parsed.extra;
    String summary(String label, Object? v) =>
        v == null || '$v'.isEmpty ? '' : '$label: $v\n';
    final edited = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('导入 WARP 配置'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<WarpServiceProtocol>(
                  initialValue: service,
                  decoration: const InputDecoration(labelText: '服务协议'),
                  items: [
                    for (final p in WarpServiceProtocol.values)
                      DropdownMenuItem(
                        value: p,
                        enabled: p.supported,
                        child: Text(p.label),
                      ),
                  ],
                  onChanged: (v) =>
                      setLocal(() => service = v ?? service),
                ),
                TextField(
                  controller: nameCtl,
                  decoration: const InputDecoration(labelText: '名称'),
                ),
                TextField(
                  controller: hostCtl,
                  decoration: const InputDecoration(labelText: '地址 (endpoint)'),
                ),
                TextField(
                  controller: portCtl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '端口'),
                ),
                const SizedBox(height: 12),
                Text(
                  '${summary('接口地址', extra['address'])}'
                  '${summary('DNS', extra['dns'])}'
                  '${summary('MTU', extra['mtu'])}'
                  '私钥/公钥已从配置文件读取',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('下一步'),
            ),
          ],
        ),
      ),
    );
    if (edited != true || !mounted) return false;
    final node = editWarpNode(
      parsed,
      name: nameCtl.text,
      host: hostCtl.text,
      port: int.tryParse(portCtl.text.trim()),
      serviceProtocol: service,
    );
    final obfuscated = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('安装方式'),
        content: const Text(
          '保持原样：按配置文件原样使用 WireGuard。\n\n'
          '混淆安装：自动填写 AmneziaWG 混淆参数 '
          '(Jc/Jmin/Jmax/S1/S2/H1-H4 随机生成并保存)。'
          '服务器端必须同步相同的混淆参数，否则握手失败；'
          '官方 WARP 服务器不支持混淆，选混淆将连不上。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, null),
            child: const Text('取消'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('保持原样'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('混淆安装'),
          ),
        ],
      ),
    );
    if (obfuscated == null) return false;
    final installed = applyInstallMode(node, obfuscated: obfuscated);
    if (_store.nodes.any((n) => n.identity == installed.identity)) {
      _say('节点已存在，未重复添加');
      return false;
    }
    _store.nodes.add(installed);
    await _store.save();
    return true;
  }

  /// Add-server sheet (screenshot layout): import group + tunnel
  /// group. Unwired engines are labelled 即将支持, not fake buttons.
  Future<void> _showAddServerSheet() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        Widget badge(String text) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                text,
                style: TextStyle(
                  color: scheme.onPrimaryContainer,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            );
        Widget item(
          IconData icon,
          String title, {
          String? subtitle,
          String? action,
          bool free = false,
          bool soon = false,
        }) =>
            ListTile(
              leading: Icon(icon),
              title: Row(
                children: [
                  Flexible(child: Text(title)),
                  if (free) ...[const SizedBox(width: 8), badge('免费')],
                  if (soon) ...[const SizedBox(width: 8), badge('即将支持')],
                ],
              ),
              subtitle: subtitle == null ? null : Text(subtitle),
              enabled: !soon,
              onTap: soon ? null : () => Navigator.pop(context, action),
            );
        Widget section(String title) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                title,
                style: Theme.of(context)
                    .textTheme
                    .titleSmall
                    ?.copyWith(color: scheme.primary),
              ),
            );
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Text(
                    '添加服务器',
                    style: Theme.of(context)
                        .textTheme
                        .headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      badge('免费'),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Cloudflare WARP 免费，无需自己的服务器。'
                          'Psiphon、Tor 即将支持。'
                          '其他方式都连接到你自己的服务器或订阅。',
                          style: TextStyle(color: scheme.onPrimaryContainer),
                        ),
                      ),
                    ],
                  ),
                ),
                section('导入'),
                item(LucideIcons.clipboardPaste, '从剪贴板导入',
                    action: 'clipboard'),
                item(
                  LucideIcons.fileUp,
                  '从文件导入',
                  subtitle: '(.ovpn、.conf、.json、.zip)',
                  action: 'file',
                ),
                item(LucideIcons.scanQrCode, '扫描二维码', soon: true),
                item(LucideIcons.image, '从图片扫描二维码', soon: true),
                item(LucideIcons.pencil, '手动添加', action: 'manual'),
                item(LucideIcons.braces, '自定义配置 (JSON)',
                    action: 'json'),
                section('隧道'),
                item(LucideIcons.zap, '添加 Psiphon', free: true, soon: true),
                item(LucideIcons.lock, '添加 Tor', free: true, soon: true),
                item(LucideIcons.terminal, '添加 SSH 隧道', action: 'ssh'),
                item(
                  LucideIcons.globe,
                  'Cloudflare WARP',
                  subtitle: '使用本机已注册账号 (MASQUE)',
                  free: true,
                  action: 'warp-account',
                ),
                item(
                  LucideIcons.keyRound,
                  'Cloudflare WARP 配置文件',
                  subtitle: '导入 WARP 配置文件 (.conf / JSON)',
                  free: true,
                  action: 'file',
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'clipboard':
        await _importClipboard();
      case 'file':
        await _importFile();
      case 'manual':
        await _addManual();
      case 'json':
        await _customJson();
      case 'ssh':
        await _addManual(preset: NodeProtocol.ssh);
      case 'warp-account':
        await _addWarpAccount();
    }
  }

  /// Add a node backed by the app's own registered WARP account.
  /// The account identity is MASQUE and its secrets stay in the
  /// engine vault; the node only references the profile and
  /// connecting it drives the engine, not sing-box.
  Future<void> _addWarpAccount() async {
    final info = widget.warpAccount?.call();
    if (info == null || !info.registered) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('尚未注册 WARP 账号'),
          content: const Text(
            '本机还没有已注册的 WARP 账号。'
            '请先在首页注册/连接一次，注册完成后回到这里，'
            '就能把本机账号添加为节点。',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
      return;
    }
    final nameCtl = TextEditingController(text: 'WARP（本机账号）');
    final hostCtl = TextEditingController(text: info.endpointHost);
    final portCtl = TextEditingController(text: '${info.endpointPort}');
    String summary(String label, String v) =>
        v.isEmpty ? '' : '$label: $v\n';
    final addresses = [
      if (info.assignedIpv4.isNotEmpty) info.assignedIpv4,
      if (info.assignedIpv6.isNotEmpty) info.assignedIpv6,
    ].join(', ');
    final edited = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('使用本机已注册账号'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                initialValue: 'masque',
                decoration: const InputDecoration(labelText: '服务协议'),
                items: const [
                  DropdownMenuItem(
                    value: 'masque',
                    child: Text('MASQUE（走 Usque 引擎）'),
                  ),
                  DropdownMenuItem(
                    value: 'wireguard',
                    enabled: false,
                    child: Text('WireGuard（本机账号无 WG 密钥，请导入配置文件）'),
                  ),
                ],
                onChanged: (_) {},
              ),
              TextField(
                controller: nameCtl,
                decoration: const InputDecoration(labelText: '名称'),
              ),
              TextField(
                controller: hostCtl,
                decoration: const InputDecoration(labelText: '地址 (endpoint)'),
              ),
              TextField(
                controller: portCtl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '端口'),
              ),
              const SizedBox(height: 12),
              Text(
                '${summary('账号', info.profileName)}'
                '${summary('状态', info.licenseLabel)}'
                '${summary('类型', info.accountType)}'
                '${summary('组织', info.organization)}'
                '${summary('分配地址', addresses)}'
                '凭据保存在引擎保险库中，不写入节点；'
                '地址/端口为节点记录，实际连接走首页当前配置的 endpoint。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('下一步'),
          ),
        ],
      ),
    );
    if (edited != true || !mounted) return;
    final node = warpAccountNode(
      info,
      name: nameCtl.text,
      host: hostCtl.text,
      port: int.tryParse(portCtl.text.trim()),
    );
    if (node == null) return;
    final obfuscated = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('安装方式'),
        content: const Text(
          '保持原样：按本机账号原样使用 MASQUE。\n\n'
          '混淆安装：自动填写 AmneziaWG 混淆参数 '
          '(Jc/Jmin/Jmax/S1/S2/H1-H4 随机生成并保存到节点)。'
          '官方 WARP 服务器不支持混淆，参数无法生效，'
          '连接仍走 MASQUE 保持原样。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, null),
            child: const Text('取消'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('保持原样'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('混淆安装'),
          ),
        ],
      ),
    );
    if (obfuscated == null) return;
    final installed = applyAccountInstallMode(node, obfuscated: obfuscated);
    if (_store.nodes.any((n) => n.identity == installed.identity)) {
      _say('节点已存在，未重复添加');
      return;
    }
    _store.nodes.add(installed);
    await _store.save();
    _say('已添加 ${installed.name}');
    setState(() {});
  }

  Future<void> _addManual({NodeProtocol? preset}) async {
    var protocol = preset ?? NodeProtocol.vless;
    final name = TextEditingController();
    final server = TextEditingController();
    final port = TextEditingController(text: '443');
    final credential = TextEditingController();
    final username = TextEditingController();
    final sni = TextEditingController();
    final network = TextEditingController(text: 'tcp');
    var tls = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('手动添加节点'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<NodeProtocol>(
                  initialValue: protocol,
                  decoration: const InputDecoration(labelText: '协议'),
                  items: [
                    for (final p in NodeProtocol.values.where(
                      (e) =>
                          e != NodeProtocol.unknown &&
                          e != NodeProtocol.masque,
                    ))
                      DropdownMenuItem(value: p, child: Text(p.name)),
                  ],
                  onChanged: (v) => setLocal(() => protocol = v ?? protocol),
                ),
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: '名称'),
                ),
                TextField(
                  controller: server,
                  decoration: const InputDecoration(labelText: '服务器地址'),
                ),
                TextField(
                  controller: port,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '端口'),
                ),
                TextField(
                  controller: credential,
                  decoration: const InputDecoration(labelText: 'UUID / 密码'),
                ),
                TextField(
                  controller: username,
                  decoration: const InputDecoration(labelText: '用户名 (可选)'),
                ),
                TextField(
                  controller: sni,
                  decoration: const InputDecoration(labelText: 'SNI (可选)'),
                ),
                TextField(
                  controller: network,
                  decoration: const InputDecoration(
                    labelText: '传输 tcp/ws/grpc',
                  ),
                ),
                SwitchListTile(
                  title: const Text('TLS'),
                  value: tls,
                  onChanged: (v) => setLocal(() => tls = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('添加'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || server.text.trim().isEmpty) return;
    final isUuid =
        protocol == NodeProtocol.vless ||
        protocol == NodeProtocol.vmess ||
        protocol == NodeProtocol.tuic;
    _store.nodes.add(
      ProxyNode(
        protocol: protocol,
        name: name.text.trim(),
        server: server.text.trim(),
        serverPort: int.tryParse(port.text.trim()) ?? 443,
        uuid: isUuid ? credential.text.trim() : null,
        password: isUuid ? null : credential.text.trim(),
        username: username.text.trim().isEmpty ? null : username.text.trim(),
        method: protocol == NodeProtocol.shadowsocks ? 'aes-256-gcm' : null,
        network: network.text.trim(),
        tls: tls,
        sni: sni.text.trim().isEmpty ? null : sni.text.trim(),
      ),
    );
    await _store.save();
    setState(() {});
  }


  /// Edit one node's full config. Subscription nodes save as a
  /// manual copy (refresh never overwrites it, original untouched).
  Future<void> _editNode(ProxyNode original) async {
    var protocol = original.protocol;
    var tls = original.tls;
    String extraText(String key) => '${original.extra[key] ?? ''}';
    final ctl = <String, TextEditingController>{
      'name': TextEditingController(text: original.name),
      'server': TextEditingController(text: original.server),
      'port': TextEditingController(text: '${original.serverPort}'),
      'uuid': TextEditingController(text: original.uuid ?? ''),
      'password': TextEditingController(text: original.password ?? ''),
      'username': TextEditingController(text: original.username ?? ''),
      'method': TextEditingController(text: original.method ?? ''),
      'flow': TextEditingController(text: original.flow ?? ''),
      'network': TextEditingController(text: original.network ?? ''),
      'sni': TextEditingController(text: original.sni ?? ''),
      'privateKey': TextEditingController(text: extraText('privateKey')),
      'peerPublicKey': TextEditingController(text: extraText('peerPublicKey')),
      'presharedKey': TextEditingController(text: extraText('presharedKey')),
      'address': TextEditingController(text: extraText('address')),
      'dns': TextEditingController(text: extraText('dns')),
      'mtu': TextEditingController(text: extraText('mtu')),
      'allowedIps': TextEditingController(text: extraText('allowedIps')),
      'reserved': TextEditingController(text: extraText('reserved')),
      for (final k in [
        'awg_Jc', 'awg_Jmin', 'awg_Jmax', 'awg_S1', 'awg_S2', 'awg_S3',
        'awg_S4', 'awg_H1', 'awg_H2', 'awg_H3', 'awg_H4', 'awg_I1',
        'awg_I2', 'awg_I3', 'awg_I4', 'awg_I5',
      ])
        k: TextEditingController(text: extraText(k)),
    };
    var errors = <String>[];
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) {
          Widget field(String key, String label,
                  {bool number = false, bool obscure = false}) =>
              TextField(
                controller: ctl[key],
                obscureText: obscure,
                keyboardType: number ? TextInputType.number : null,
                decoration: InputDecoration(labelText: label),
              );
          final isWg = protocol == NodeProtocol.wireguard ||
              protocol == NodeProtocol.amneziawg;
          return AlertDialog(
            title: const Text('编辑配置'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (original.sourceId != null)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text(
                        '这是订阅节点：保存后生成手动节点副本，'
                        '订阅刷新不会覆盖副本，原订阅节点不变。',
                      ),
                    ),
                  if (errors.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        errors.join('\n'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  field('name', '名称 *'),
                  DropdownButtonFormField<NodeProtocol>(
                    initialValue: protocol,
                    decoration: const InputDecoration(labelText: '协议'),
                    items: [
                      for (final p in NodeProtocol.values.where(
                        (e) =>
                            e != NodeProtocol.unknown &&
                            (e != NodeProtocol.masque ||
                                protocol == NodeProtocol.masque),
                      ))
                        DropdownMenuItem(value: p, child: Text(p.name)),
                    ],
                    onChanged: (v) => setLocal(() => protocol = v ?? protocol),
                  ),
                  field('server', '服务器地址 *'),
                  field('port', '端口 * (1-65535)', number: true),
                  if (protocol == NodeProtocol.vless ||
                      protocol == NodeProtocol.vmess ||
                      protocol == NodeProtocol.tuic)
                    field('uuid', 'UUID *'),
                  if (protocol == NodeProtocol.vless)
                    field('flow', 'Flow (如 xtls-rprx-vision)'),
                  if (!isWg) field('password', '密码', obscure: true),
                  if (protocol == NodeProtocol.socks ||
                      protocol == NodeProtocol.http ||
                      protocol == NodeProtocol.ssh)
                    field('username', '用户名'),
                  if (protocol == NodeProtocol.shadowsocks)
                    field('method', '加密方法 *'),
                  if (!isWg) ...[
                    field('sni', 'SNI'),
                    field('network', '传输 tcp/ws/grpc'),
                    SwitchListTile(
                      title: const Text('TLS'),
                      value: tls,
                      onChanged: (v) => setLocal(() => tls = v),
                    ),
                  ],
                  if (isWg) ...[
                    field('privateKey', '私钥 *', obscure: true),
                    field('peerPublicKey', '对端公钥 *'),
                    field('presharedKey', '预共享密钥 (可选)', obscure: true),
                    field('address', '接口地址 (如 172.16.0.2/32)'),
                    field('dns', 'DNS'),
                    field('mtu', 'MTU', number: true),
                    field('allowedIps', 'AllowedIPs'),
                    field('reserved', 'Reserved (如 1,2,3)'),
                  ],
                  if (protocol == NodeProtocol.amneziawg) ...[
                    const Padding(
                      padding: EdgeInsets.only(top: 12, bottom: 4),
                      child: Text('混淆参数 (AmneziaWG，须与服务器端一致)'),
                    ),
                    for (final k in [
                      'awg_Jc', 'awg_Jmin', 'awg_Jmax', 'awg_S1', 'awg_S2',
                      'awg_S3', 'awg_S4', 'awg_H1', 'awg_H2', 'awg_H3',
                      'awg_H4', 'awg_I1', 'awg_I2', 'awg_I3', 'awg_I4',
                      'awg_I5',
                    ])
                      field(k, k.replaceFirst('awg_', '')),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () {
                  final port = int.tryParse(ctl['port']!.text.trim()) ?? 0;
                  Object? numOrText(String key) {
                    final v = ctl[key]!.text.trim();
                    return v.isEmpty ? null : int.tryParse(v) ?? v;
                  }

                  final edited = buildEditedNode(
                    original,
                    protocol: protocol,
                    name: ctl['name']!.text,
                    server: ctl['server']!.text,
                    port: port,
                    uuid: ctl['uuid']!.text,
                    password: ctl['password']!.text,
                    username: ctl['username']!.text,
                    method: ctl['method']!.text,
                    flow: ctl['flow']!.text,
                    network: ctl['network']!.text,
                    tls: tls,
                    sni: ctl['sni']!.text,
                    extraUpdates: isWg
                        ? {
                      'privateKey': ctl['privateKey']!.text.trim(),
                      'peerPublicKey': ctl['peerPublicKey']!.text.trim(),
                      'presharedKey': ctl['presharedKey']!.text.trim(),
                      'address': ctl['address']!.text.trim(),
                      'dns': ctl['dns']!.text.trim(),
                      'mtu': numOrText('mtu'),
                      'allowedIps': ctl['allowedIps']!.text.trim(),
                      'reserved': ctl['reserved']!.text.trim(),
                      for (final k in ctl.keys.where(
                        (k) => k.startsWith('awg_'),
                      ))
                        k: numOrText(k),
                          }
                        : const {},
                  );
                  final problems = validateEditedNode(edited);
                  if (problems.isNotEmpty) {
                    setLocal(() => errors = problems);
                    return;
                  }
                  applyNodeEdit(_store.nodes, original, edited);
                  Navigator.pop(context, true);
                },
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );
    if (saved == true) {
      await _store.save();
      _say(original.sourceId != null ? '已保存为手动节点副本' : '配置已保存');
      setState(() {});
    }
  }

  Future<void> _toggleConnect(ProxyNode node) async {
    if (isWarpAccountNode(node)) {
      // Account nodes connect through the Usque engine (MASQUE),
      // the same action as the home-page power button.
      final toggle = widget.onToggleWarpAccount;
      if (toggle == null) {
        _say('本机账号节点请在首页连接');
        return;
      }
      final wasConnected = widget.warpAccountConnected?.call() ?? false;
      setState(() => _busy = true);
      try {
        if (!wasConnected) {
          _store.selectedIdentity = node.identity;
          _store.autoGroup = null;
          await _store.save();
        }
        await toggle();
        _say(wasConnected ? '已断开' : '已连接 ${node.tag}（本机账号）');
      } catch (e) {
        _say('连接失败: $e');
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      return;
    }
    setState(() => _busy = true);
    try {
      if (_running) {
        await _core.stop();
        _running = false;
        _say('已断开');
      } else {
        _store.selectedIdentity = node.identity;
        _store.autoGroup = null;
        await _store.save();
        await _core.start(node);
        _running = true;
        _say('已连接 ${node.tag}');
      }
    } on PlatformException catch (e) {
      _say(
        e.code == 'CORE_MISSING'
            ? 'sing-box 内核未打包 (libbox.aar 缺失)，节点已保存，配置已生成'
            : '连接失败: ${e.message}',
      );
    } catch (e) {
      _say('连接失败: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _testLatency() =>
      _testNodes(_store.nodesInGroup(_group), _store.groupName(_group));

  /// Latency test scoped to [targets] only: a folder, one
  /// subscription, or a single node.
  Future<void> _testNodes(
    List<ProxyNode> targets,
    String label, {
    LatencyKind? kindOverride,
  }) async {
    if (targets.isEmpty || _testing) return;
    final kind = kindOverride ?? _latencyKind;
    if (kind == LatencyKind.real && _running) {
      _say('真实延迟测速要临时占用 sing-box，请先断开当前连接');
      return;
    }
    setState(() {
      _testing = true;
      _testProgress = '测速 0/${targets.length}';
    });
    void progress(int done, int total) {
      if (mounted) setState(() => _testProgress = '测速 $done/$total');
    }

    // Without the core, real latency can only probe socks/http
    // directly; other nodes are skipped (not recorded as failed).
    final effectiveTargets = kind == LatencyKind.real
        ? targets
              .where(
                (n) =>
                    n.protocol != NodeProtocol.masque &&
                    (_coreAvailable ||
                        n.protocol == NodeProtocol.socks ||
                        n.protocol == NodeProtocol.http),
              )
              .toList()
        : targets;
    if (effectiveTargets.isEmpty) {
      setState(() {
        _testing = false;
        _testProgress = null;
      });
      _say('真实延迟需 sing-box 内核（socks/http 节点除外）');
      return;
    }
    final results = kind == LatencyKind.tcp
        ? await testNodesLatency(effectiveTargets, onProgress: progress)
        : await testNodesRealLatency(
            effectiveTargets,
            bridgeProbe: _coreAvailable ? _core.realLatency : null,
            onProgress: progress,
          );
    if (kind == LatencyKind.tcp) {
      await _store.recordLatency(results);
    } else {
      await _store.recordRealLatency(results);
    }
    final alive = results.values.where((v) => v != null).length;
    if (mounted) {
      setState(() {
        _testing = false;
        _testProgress = null;
      });
      _say(
        '$label ${kind == LatencyKind.tcp ? 'TCP' : '真实'}延迟测速完成: $alive/${effectiveTargets.length} 可达',
      );
    }
  }

  /// Scheduled latency: due folders run all their nodes, then due
  /// individually-scheduled nodes run on their own kind. Only while
  /// the app/page is open (system limits background work). Results
  /// land in the latency maps, so rows and the auto-fastest pick
  /// refresh immediately.
  Future<void> _runDueLatency() async {
    if (_testing || _loading) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final folder in _store.dueLatencyFolders(now)) {
      final targets =
          _store.nodesInGroup(NodeStore.folderGroup(folder.id));
      await _runScheduledKind(
          targets, folder.name, _store.folderLatencyKind(folder));
      await _store.markFolderLatencyTested(
          folder, DateTime.now().millisecondsSinceEpoch);
    }
    for (final node in _store.dueLatencyNodes(
        DateTime.now().millisecondsSinceEpoch)) {
      await _runScheduledKind([node], node.tag, _store.nodeLatencyKind(node));
      await _store.markNodeLatencyTested(
          node, DateTime.now().millisecondsSinceEpoch);
    }
    if (mounted) setState(() {});
  }

  Future<void> _runScheduledKind(
    List<ProxyNode> targets,
    String label,
    FolderLatencyKind kind,
  ) async {
    if (targets.isEmpty) return;
    if (kind == FolderLatencyKind.tcp || kind == FolderLatencyKind.both) {
      await _testNodes(targets, label, kindOverride: LatencyKind.tcp);
    }
    if (kind == FolderLatencyKind.real || kind == FolderLatencyKind.both) {
      await _testNodes(targets, label, kindOverride: LatencyKind.real);
    }
  }

  String _folderLatencyText(NodeFolder folder) {
    final minutes = _store.folderLatencyMinutes(folder);
    if (minutes <= 0) return '定时测延迟已关闭';
    final next = folder.nextLatencyMs(minutes);
    final when = next == null
        ? '下次打开时测'
        : '下次 ${DateTime.fromMillisecondsSinceEpoch(next).toString().substring(5, 16)}';
    return '定时测延迟${NodeFolder.latencyLabel(minutes)}'
        '（${_store.folderLatencyKind(folder).label}）· $when';
  }

  /// Shared schedule dialog. [minutes]/[kind] null = follow
  /// folder/global. Returns null on cancel.
  Future<(int?, FolderLatencyKind?)?> _latencyScheduleDialog({
    required String title,
    required int? minutes,
    required FolderLatencyKind? kind,
    required String followLabel,
  }) async {
    var selMinutes = minutes;
    var selKind = kind;
    return showDialog<(int?, FolderLatencyKind?)>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int?>(
                initialValue: selMinutes,
                decoration: const InputDecoration(labelText: '定时测延迟'),
                items: [
                  DropdownMenuItem(value: null, child: Text(followLabel)),
                  for (final m in NodeFolder.latencyChoices)
                    DropdownMenuItem(
                      value: m,
                      child: Text(NodeFolder.latencyLabel(m)),
                    ),
                ],
                onChanged: (v) => setLocal(() => selMinutes = v),
              ),
              DropdownButtonFormField<FolderLatencyKind?>(
                initialValue: selKind,
                decoration: const InputDecoration(labelText: '测速类型'),
                items: [
                  DropdownMenuItem(value: null, child: Text(followLabel)),
                  for (final k in FolderLatencyKind.values)
                    DropdownMenuItem(value: k, child: Text(k.label)),
                ],
                onChanged: (v) => setLocal(() => selKind = v),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('仅 App 打开期间自动跑，后台不跑（系统限制）'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, (selMinutes, selKind)),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editFolderLatencySchedule(NodeFolder folder) async {
    final r = await _latencyScheduleDialog(
      title: '定时测延迟 · ${folder.name}',
      minutes: folder.latencyIntervalMinutes,
      kind: folder.latencyKind,
      followLabel:
          '跟随全局（${NodeFolder.latencyLabel(_store.defaultFolderLatencyMinutes)}）',
    );
    if (r == null) return;
    await _store.setFolderLatencySchedule(folder, minutes: r.$1, kind: r.$2);
    setState(() {});
    unawaited(_runDueLatency());
  }

  Future<void> _editNodeLatencySchedule(ProxyNode node) async {
    final own = _store.nodeLatencySchedules[node.identity];
    final r = await _latencyScheduleDialog(
      title: '定时测延迟 · ${node.tag}',
      minutes: own?.intervalMinutes,
      kind: own?.kind,
      followLabel: '跟随文件夹',
    );
    if (r == null) return;
    await _store.setNodeLatencySchedule(node, minutes: r.$1, kind: r.$2);
    setState(() {});
    unawaited(_runDueLatency());
  }

  Future<void> _toggleAuto() async {
    // Auto scope is the whole group regardless of the search box:
    // the global 'all' auto covers every subscription/folder/manual
    // node; folder/subscription autos stay inside their own group.
    // MASQUE account nodes run on the engine and cannot join the
    // sing-box urltest group.
    final groupNodes = _store
        .nodesInGroup(_group)
        .where((n) => n.protocol != NodeProtocol.masque)
        .toList();
    if (groupNodes.isEmpty) {
      _say('自动组不含本机账号节点（走 Usque 引擎，单独连接）');
      return;
    }
    setState(() => _busy = true);
    try {
      if (_running && _store.autoGroup == _group) {
        await _core.stop();
        _running = false;
        _say('已断开');
      } else {
        _store.autoGroup = _group;
        await _store.save();
        await _core.startAuto(
          groupNodes,
          latencyMs: {
            for (final n in groupNodes) n.identity: _store.effectiveLatency(n),
          },
          label: '自动·${_store.groupName(_group)}',
        );
        _running = true;
        final best = fastestNodePreferReal(
          groupNodes,
          _store.latencyMs,
          _store.realLatencyMs,
        );
        _say(
          best == null
              ? '自动组已启动，正在选最快节点'
              : '自动组已启动，当前最快 ${best.tag} ${_store.effectiveLatency(best)}ms',
        );
      }
    } on PlatformException catch (e) {
      _say(
        e.code == 'CORE_MISSING'
            ? 'sing-box 内核未打包 (libbox.aar 缺失)'
            : '连接失败: ${e.message}',
      );
    } catch (e) {
      _say('连接失败: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _latencyLabel(ProxyNode n) {
    final parts = <String>[];
    if (_store.latencyMs.containsKey(n.identity)) {
      final ms = _store.latencyMs[n.identity];
      parts.add(ms == null ? 'TCP 超时' : 'TCP ${ms}ms');
    }
    if (_store.realLatencyMs.containsKey(n.identity)) {
      final ms = _store.realLatencyMs[n.identity];
      parts.add(ms == null ? '真实 —' : '真实 ${ms}ms');
    }
    return parts.join(' · ');
  }

  Color? _latencyColor(BuildContext context, ProxyNode n) {
    final ms = _store.effectiveLatency(n);
    if (ms == null) return Theme.of(context).colorScheme.error;
    final tokens = UsqueTokens.of(context);
    if (ms < 200) return tokens.success;
    if (ms < 600) return tokens.caution;
    return Theme.of(context).colorScheme.error;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 76,
        title: Text(
          '服务器',
          style: Theme.of(
            context,
          ).textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: '新建文件夹',
            icon: const Icon(LucideIcons.folderPlus),
            onPressed: _busy ? null : _newFolder,
          ),
          IconButton(
            tooltip: '添加订阅',
            icon: const Icon(LucideIcons.rss),
            onPressed: _busy ? null : _addSubscription,
          ),
          IconButton(
            tooltip: '添加服务器',
            icon: const Icon(LucideIcons.plus),
            onPressed: _busy ? null : _showAddServerSheet,
          ),
          _topMenu(),
        ],
      ),
      body: Column(
        children: [
          if (!_coreAvailable)
            const ListTile(
              leading: Icon(LucideIcons.triangleAlert),
              title: Text('sing-box 内核未打包'),
              subtitle: Text('订阅/节点管理可用；连接需 libbox.aar (见 docs)'),
            ),
          // FlClash-style search pill.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SearchBar(
              hintText: '搜索服务器',
              leading: const Icon(LucideIcons.search),
              elevation: const WidgetStatePropertyAll(0),
              backgroundColor: WidgetStatePropertyAll(
                Theme.of(context).colorScheme.surfaceContainerHigh,
              ),
              shape: const WidgetStatePropertyAll(StadiumBorder()),
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
            ),
          ),
          // Group tabs: 全部 / 手动 / each subscription.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                for (final g in [
                  'all',
                  'manual',
                  ..._store.folders.map((f) => NodeStore.folderGroup(f.id)),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      avatar: NodeStore.isFolderGroup(g)
                          ? const Icon(LucideIcons.folder, size: 18)
                          : null,
                      label: Text(
                        '${_store.groupName(g)}  ${_store.nodesInGroup(g).length}',
                      ),
                      selected: _group == g,
                      onSelected: (_) => setState(() => _group = g),
                    ),
                  ),
              ],
            ),
          ),
          // Selected folder: manage folder + its subscriptions.
          if (NodeStore.isFolderGroup(_group))
            ..._store.folders
                .where((f) => f.id == NodeStore.folderIdOfGroup(_group))
                .map((folder) => _buildFolderSection(context, folder)),
          // Selected subscription card: count, updated time, refresh.
          if (_group != 'all' &&
              _group != 'manual' &&
              !NodeStore.isFolderGroup(_group))
            ..._store.subscriptions.where((s) => s.id == _group).map((s) {
              final updated = s.lastUpdatedMs == null
                  ? '未更新'
                  : DateTime.fromMillisecondsSinceEpoch(
                      s.lastUpdatedMs!,
                    ).toString().substring(0, 16);
              return Card(
                color: Theme.of(context).colorScheme.secondaryContainer,
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: ListTile(
                  leading: const Icon(LucideIcons.rss),
                  title: Text(s.name),
                  subtitle: Text(
                    '${s.nodeCount} 节点 · 更新于 $updated · ${_autoUpdateText(s)}\n${s.url}',
                  ),
                  isThreeLine: true,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(LucideIcons.refreshCw),
                        tooltip: '刷新订阅',
                        onPressed: _busy ? null : () => _refresh(s),
                      ),
                      _subscriptionMenu(s),
                    ],
                  ),
                ),
              );
            }),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                FilledButton.tonalIcon(
                  onPressed: _testing || _busy ? null : _testLatency,
                  icon: _testing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(LucideIcons.gauge),
                  label: Text(_testProgress ?? '延迟测试'),
                ),
                const SizedBox(width: 8),
                SegmentedButton<LatencyKind>(
                  segments: const [
                    ButtonSegment(value: LatencyKind.tcp, label: Text('TCP')),
                    ButtonSegment(value: LatencyKind.real, label: Text('真实')),
                  ],
                  selected: {_latencyKind},
                  onSelectionChanged: _testing
                      ? null
                      : (v) => setState(() => _latencyKind = v.single),
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                  ),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('按延迟排序'),
                  selected: _store.sortByLatency,
                  onSelected: (v) async {
                    _store.sortByLatency = v;
                    await _store.save();
                    setState(() {});
                  },
                ),
              ],
            ),
          ),
          if (_message != null)
            Padding(padding: const EdgeInsets.all(12), child: Text(_message!)),
          Expanded(child: _buildNodeList(context)),
          if (_multiSelect)
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Text('已选 ${_checked.length}'),
                    const Spacer(),
                    TextButton(
                      onPressed: () => setState(() {
                        _multiSelect = false;
                        _checked.clear();
                      }),
                      child: const Text('取消'),
                    ),
                    FilledButton.tonal(
                      onPressed: _checked.isEmpty ? null : _batchMove,
                      child: const Text('移动到文件夹'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _checked.isEmpty ? null : _batchDelete,
                      child: const Text('删除'),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _subscriptionMenu(NodeSubscription sub) {
    return PopupMenuButton<String>(
      tooltip: '订阅操作',
      onSelected: (v) {
        switch (v) {
          case 'refresh':
            _refresh(sub);
          case 'test':
            _testNodes(_store.nodesInGroup(sub.id), sub.name);
          case 'edit':
            _editSubscription(sub);
          case 'move':
            _moveSubscription(sub);
          case 'delete':
            _deleteSubscription(sub);
        }
      },
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: 'refresh',
          child: ListTile(
            leading: Icon(LucideIcons.refreshCw),
            title: Text('刷新订阅'),
          ),
        ),
        PopupMenuItem(
          value: 'test',
          child: ListTile(
            leading: Icon(LucideIcons.gauge),
            title: Text('测本订阅延迟'),
          ),
        ),
        PopupMenuItem(
          value: 'edit',
          child: ListTile(
            leading: Icon(LucideIcons.pencil),
            title: Text('编辑 / 换地址'),
          ),
        ),
        PopupMenuItem(
          value: 'move',
          child: ListTile(
            leading: Icon(LucideIcons.folderInput),
            title: Text('移动到文件夹'),
          ),
        ),
        PopupMenuItem(
          value: 'delete',
          child: ListTile(
            leading: Icon(LucideIcons.trash2),
            title: Text('删除订阅'),
          ),
        ),
      ],
    );
  }

  Widget _buildFolderSection(BuildContext context, NodeFolder folder) {
    final subs = _store.subscriptionsInFolder(folder.id);
    final nodeCount = _store
        .nodesInGroup(NodeStore.folderGroup(folder.id))
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          color: Theme.of(context).colorScheme.primaryContainer,
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: ListTile(
            leading: const Icon(LucideIcons.folder),
            title: Text(folder.name),
            subtitle: Text(
              '${subs.length} 个订阅 · $nodeCount 个节点\n'
              '${_folderLatencyText(folder)}',
            ),
            trailing: PopupMenuButton<String>(
              tooltip: '文件夹操作',
              onSelected: (v) async {
                switch (v) {
                  case 'test':
                    _testNodes(
                      _store.nodesInGroup(NodeStore.folderGroup(folder.id)),
                      folder.name,
                    );
                  case 'schedule':
                    _editFolderLatencySchedule(folder);
                  case 'rename':
                    _renameFolder(folder);
                  case 'up':
                    await _store.moveFolder(folder, -1);
                    setState(() {});
                  case 'down':
                    await _store.moveFolder(folder, 1);
                    setState(() {});
                  case 'delete':
                    _deleteFolder(folder);
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'test',
                  child: ListTile(
                    leading: Icon(LucideIcons.gauge),
                    title: Text('测本文件夹延迟'),
                  ),
                ),
                const PopupMenuItem(
                  value: 'schedule',
                  child: ListTile(
                    leading: Icon(LucideIcons.timer),
                    title: Text('定时测延迟'),
                  ),
                ),
                const PopupMenuItem(
                  value: 'rename',
                  child: ListTile(
                    leading: Icon(LucideIcons.pencil),
                    title: Text('重命名'),
                  ),
                ),
                const PopupMenuItem(
                  value: 'up',
                  child: ListTile(
                    leading: Icon(LucideIcons.arrowUp),
                    title: Text('上移排序'),
                  ),
                ),
                const PopupMenuItem(
                  value: 'down',
                  child: ListTile(
                    leading: Icon(LucideIcons.arrowDown),
                    title: Text('下移排序'),
                  ),
                ),
                if (!folder.isDefault)
                  const PopupMenuItem(
                    value: 'delete',
                    child: ListTile(
                      leading: Icon(LucideIcons.trash2),
                      title: Text('删除整个文件夹'),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (subs.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text('该文件夹暂无订阅，点右上角订阅图标添加时选择此文件夹'),
          ),
        for (final sub in subs)
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
            child: ListTile(
              leading: const Icon(LucideIcons.rss),
              title: Text(sub.name),
              subtitle: Text(
                '${sub.nodeCount} 节点 · ${_autoUpdateText(sub)}\n${sub.url}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: _subscriptionMenu(sub),
              onTap: () => setState(() => _group = sub.id),
            ),
          ),
      ],
    );
  }

  Widget _buildNodeList(BuildContext context) {
    final allGroupNodes = _store.nodesInGroup(_group);
    // Search filters the visible rows only; the auto tile above the
    // list still scopes to the whole group (global auto = all nodes).
    final groupNodes = _query.isEmpty
        ? allGroupNodes
        : allGroupNodes
              .where(
                (n) =>
                    n.tag.toLowerCase().contains(_query) ||
                    n.server.toLowerCase().contains(_query) ||
                    n.protocol.name.contains(_query),
              )
              .toList();
    if (allGroupNodes.isEmpty) {
      return const Center(child: Text('该分组暂无节点，添加订阅或手动添加'));
    }
    final best = fastestNodePreferReal(
      allGroupNodes,
      _store.latencyMs,
      _store.realLatencyMs,
    );
    final autoSelected = _store.autoGroup == _group;
    return ListView.builder(
      itemCount: groupNodes.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          // 自动·分组: urltest picks fastest, fails over automatically.
          return Card(
            color: autoSelected
                ? Theme.of(context).colorScheme.primaryContainer
                : Theme.of(context).colorScheme.secondaryContainer,
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: ListTile(
              leading: Icon(
                autoSelected ? LucideIcons.circleCheck : LucideIcons.zap,
              ),
              title: Text('自动·${_store.groupName(_group)}'),
              subtitle: Text(
                _group == 'all'
                    ? (best == null
                          ? '对所有订阅节点起作用，自动选延迟最低的，失效自动转移'
                          : '所有订阅中当前最快 ${best.tag} · ${_store.effectiveLatency(best)}ms，失效自动转移')
                    : (best == null
                          ? '自动选延迟最低的节点，失效自动转移（先测速更准）'
                          : '当前最快 ${best.tag} · ${_store.effectiveLatency(best)}ms，失效自动转移'),
              ),
              trailing: FilledButton.tonal(
                onPressed: _busy ? null : _toggleAuto,
                child: Text(_running && autoSelected ? '断开' : '连接'),
              ),
              onTap: () async {
                _store.autoGroup = _group;
                await _store.save();
                setState(() {});
              },
            ),
          );
        }
        final n = groupNodes[i - 1];
        final selected =
            _store.autoGroup == null && _store.selectedIdentity == n.identity;
        return Card(
          color: selected
              ? Theme.of(context).colorScheme.primaryContainer
              : null,
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
          child: ListTile(
            leading: _multiSelect
                ? Checkbox(
                    value: _checked.contains(n.identity),
                    onChanged: (v) => setState(() {
                      if (v == true) {
                        _checked.add(n.identity);
                      } else {
                        _checked.remove(n.identity);
                      }
                    }),
                  )
                : Icon(selected ? LucideIcons.circleCheck : LucideIcons.circle),
            title: Text(n.tag),
            subtitle: Text(
              '${n.protocol.name} · ${n.server}:${n.serverPort}'
              '${isWarpAccountNode(n) ? ' · 本机账号' : ''}'
              '${n.role != NodeRole.direct ? ' · ${n.role.label}' : ''}',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_latencyLabel(n).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      _latencyLabel(n),
                      style: TextStyle(
                        color: _latencyColor(context, n),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                FilledButton.tonal(
                  onPressed: _busy ? null : () => _toggleConnect(n),
                  child: Text(
                    isWarpAccountNode(n)
                        ? ((widget.warpAccountConnected?.call() ?? false)
                              ? '断开'
                              : '连接')
                        : (_running && selected ? '断开' : '连接'),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: '节点操作',
                  onSelected: (v) {
                    if (v == 'test') _testNodes([n], n.tag);
                    if (v == 'schedule') _editNodeLatencySchedule(n);
                    if (v == 'edit') _editNode(n);
                    if (v == 'delete') _deleteNode(n);
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'test',
                      child: ListTile(
                        leading: Icon(LucideIcons.gauge),
                        title: Text('测延迟'),
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'schedule',
                      child: ListTile(
                        leading: Icon(LucideIcons.timer),
                        title: Text('定时测延迟'),
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'edit',
                      child: ListTile(
                        leading: Icon(LucideIcons.pencil),
                        title: Text('编辑配置'),
                      ),
                    ),
                    if (n.sourceId == null)
                      const PopupMenuItem(
                        value: 'delete',
                        child: ListTile(
                          leading: Icon(LucideIcons.trash2),
                          title: Text('删除节点'),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            onTap: () async {
              if (_multiSelect) {
                setState(() {
                  if (!_checked.remove(n.identity)) {
                    _checked.add(n.identity);
                  }
                });
                return;
              }
              _store.selectedIdentity = n.identity;
              _store.autoGroup = null;
              await _store.save();
              setState(() {});
            },
          ),
        );
      },
    );
  }
}

// Re-exported for tests / future QR import hook.
ParseResult parseImportedText(String text) => parseSubscriptionText(text);
