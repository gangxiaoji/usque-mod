import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../nodes/node_model.dart';
import '../nodes/node_store.dart';

/// Pick one of the user's custom nodes (subscription/manual) to serve as
/// WARP helper or chain exit. Selection persists via [NodeStore].
class NodeRolePickerScreen extends StatefulWidget {
  const NodeRolePickerScreen({required this.role, super.key});
  final NodeRole role;
  @override
  State<NodeRolePickerScreen> createState() => _NodeRolePickerScreenState();
}

class _NodeRolePickerScreenState extends State<NodeRolePickerScreen> {
  final _store = NodeStore();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _store.load().then((_) {
      if (mounted) setState(() => _loading = false);
    });
  }

  String? get _selectedIdentity => widget.role == NodeRole.helper
      ? _store.helperIdentity
      : _store.chainIdentity;

  Future<void> _pick(ProxyNode? node) async {
    await _store.selectForRole(widget.role, node);
    if (mounted) Navigator.of(context).pop(node);
  }

  @override
  Widget build(BuildContext context) {
    final isHelper = widget.role == NodeRole.helper;
    return Scaffold(
      appBar: AppBar(title: Text(isHelper ? '自定义节点 · 辅助节点' : '自定义节点 · 链式出口')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _store.nodes.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  '还没有自定义节点。先到「节点」页添加订阅或手动添加节点，再回来选。',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              children: [
                ListTile(
                  leading: const Icon(LucideIcons.ban),
                  title: const Text('不使用自定义节点'),
                  trailing: _selectedIdentity == null
                      ? const Icon(LucideIcons.check)
                      : null,
                  onTap: () => _pick(null),
                ),
                const Divider(height: 1),
                for (final n in _store.nodes)
                  ListTile(
                    leading: const Icon(LucideIcons.server),
                    title: Text(n.tag),
                    subtitle: Text(
                      '${n.protocol.name} · ${n.server}:${n.serverPort}'
                      '${n.role != NodeRole.direct ? ' · ${n.role.label}' : ''}',
                    ),
                    trailing: n.identity == _selectedIdentity
                        ? const Icon(LucideIcons.check)
                        : null,
                    onTap: () => _pick(n),
                  ),
              ],
            ),
    );
  }
}
