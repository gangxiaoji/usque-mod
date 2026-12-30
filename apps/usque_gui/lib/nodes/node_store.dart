import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'node_model.dart';
import 'subscription_parser.dart';

/// Persists subscriptions + nodes in SharedPreferences (phase 1).
class NodeStore {
  static final _rng = Random();
  static String _newId(String prefix) =>
      '$prefix-${DateTime.now().microsecondsSinceEpoch}-'
      '${_rng.nextInt(1 << 32).toRadixString(16)}';
  static const _subsKey = 'nodes.subscriptions.v1';
  static const _nodesKey = 'nodes.nodes.v1';
  static const _selectedKey = 'nodes.selected.v1';
  static const _helperKey = 'nodes.helper.v1';
  static const _chainKey = 'nodes.chain.v1';
  static const _latencyKey = 'nodes.latency.v1';
  static const _autoGroupKey = 'nodes.autoGroup.v1';
  static const _sortKey = 'nodes.sortByLatency.v1';
  static const _foldersKey = 'nodes.folders.v1';
  static const _realLatencyKey = 'nodes.realLatency.v1';
  static const _defaultAutoUpdateKey = 'nodes.defaultAutoUpdateHours.v1';
  static const _defaultFolderLatencyKey =
      'nodes.defaultFolderLatencyMinutes.v1';
  static const _defaultFolderLatencyKindKey =
      'nodes.defaultFolderLatencyKind.v1';
  static const _nodeLatencySchedulesKey = 'nodes.nodeLatencySchedules.v1';

  List<NodeFolder> folders = [];
  List<NodeSubscription> subscriptions = [];
  List<ProxyNode> nodes = [];
  String? selectedIdentity;
  String? helperIdentity;
  String? chainIdentity;

  /// Last measured latency per node identity (null value = unreachable).
  Map<String, int?> latencyMs = {};

  /// Real (through-proxy HTTP) latency per node identity.
  Map<String, int?> realLatencyMs = {};

  /// Group chosen for auto-connect: null = single node, 'all' (global
  /// auto across every folder/subscription/manual node), 'manual',
  /// 'folder:<id>', or a subscription id. Defaults to 'all' on first
  /// load when the user has never picked anything.
  String? autoGroup;
  bool sortByLatency = false;

  /// Global default auto-update interval (hours) for new subscriptions.
  int defaultAutoUpdateHours = 24;

  /// Global default scheduled folder-latency interval (minutes,
  /// 0 = off) and kind; folders/nodes without their own setting
  /// follow these.
  int defaultFolderLatencyMinutes = 0;
  FolderLatencyKind defaultFolderLatencyKind = FolderLatencyKind.tcp;

  /// Per-node scheduled-latency overrides keyed by node identity, so
  /// they survive subscription refreshes replacing the node objects.
  /// A node entry beats its folder's schedule.
  Map<String, NodeLatencySchedule> nodeLatencySchedules = {};

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    defaultAutoUpdateHours = prefs.getInt(_defaultAutoUpdateKey) ?? 24;
    defaultFolderLatencyMinutes =
        prefs.getInt(_defaultFolderLatencyKey) ?? 0;
    defaultFolderLatencyKind =
        FolderLatencyKind.parse(prefs.getString(_defaultFolderLatencyKindKey)) ??
            FolderLatencyKind.tcp;
    nodeLatencySchedules = _decodeSchedules(
        prefs.getString(_nodeLatencySchedulesKey));
    folders = _decodeList(prefs.getString(_foldersKey))
        .map(NodeFolder.fromJson)
        .toList();
    subscriptions = _decodeList(prefs.getString(_subsKey))
        .map(NodeSubscription.fromJson)
        .toList();
    _normalizeFolders();
    nodes = _decodeList(prefs.getString(_nodesKey))
        .map(ProxyNode.fromJson)
        .toList();
    selectedIdentity = prefs.getString(_selectedKey);
    helperIdentity = prefs.getString(_helperKey);
    chainIdentity = prefs.getString(_chainKey);
    autoGroup = prefs.getString(_autoGroupKey);
    // First run / never selected: default to the global auto group
    // (all nodes across every folder and subscription). An explicit
    // single-node pick sets selectedIdentity, so it is not overridden.
    if (autoGroup == null && selectedIdentity == null) {
      autoGroup = 'all';
    }
    sortByLatency = prefs.getBool(_sortKey) ?? false;
    latencyMs = _decodeLatency(prefs.getString(_latencyKey));
    realLatencyMs = _decodeLatency(prefs.getString(_realLatencyKey));
  }

  Map<String, int?> _decodeLatency(String? s) {
    if (s == null || s.isEmpty) return {};
    final decoded = jsonDecode(s);
    if (decoded is! Map) return {};
    return decoded
        .map((k, v) => MapEntry('$k', v is num ? v.toInt() : null));
  }

  Map<String, NodeLatencySchedule> _decodeSchedules(String? s) {
    if (s == null || s.isEmpty) return {};
    final decoded = jsonDecode(s);
    if (decoded is! Map) return {};
    return {
      for (final e in decoded.entries)
        if (e.value is Map)
          '${e.key}': NodeLatencySchedule.fromJson(
              (e.value as Map).map((k, v) => MapEntry('$k', v))),
    };
  }

  List<Map<String, Object?>> _decodeList(String? s) {
    if (s == null || s.isEmpty) return [];
    final v = jsonDecode(s);
    if (v is! List) return [];
    return [
      for (final e in v)
        if (e is Map) e.map((k, val) => MapEntry('$k', val)),
    ];
  }

  /// Default folder always exists (first when created); subscriptions
  /// pointing at a missing folder fall back to it. Old data without
  /// folders therefore lands in the default folder.
  void _normalizeFolders() {
    if (!folders.any((f) => f.isDefault)) {
      folders.insert(
          0, NodeFolder(id: NodeFolder.defaultId, name: '默认文件夹'));
    }
    final ids = folders.map((f) => f.id).toSet();
    for (final sub in subscriptions) {
      if (!ids.contains(sub.folderId)) sub.folderId = NodeFolder.defaultId;
    }
  }

  Future<void> save() async {
    _normalizeFolders();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _foldersKey, jsonEncode([for (final f in folders) f.toJson()]));
    await prefs.setString(
        _subsKey, jsonEncode([for (final s in subscriptions) s.toJson()]));
    await prefs.setString(
        _nodesKey, jsonEncode([for (final n in nodes) n.toJson()]));
    if (selectedIdentity != null) {
      await prefs.setString(_selectedKey, selectedIdentity!);
    }
    if (helperIdentity != null) {
      await prefs.setString(_helperKey, helperIdentity!);
    } else {
      await prefs.remove(_helperKey);
    }
    if (chainIdentity != null) {
      await prefs.setString(_chainKey, chainIdentity!);
    } else {
      await prefs.remove(_chainKey);
    }
    await prefs.setString(_latencyKey, jsonEncode(latencyMs));
    await prefs.setString(_realLatencyKey, jsonEncode(realLatencyMs));
    if (autoGroup != null) {
      await prefs.setString(_autoGroupKey, autoGroup!);
    } else {
      await prefs.remove(_autoGroupKey);
    }
    await prefs.setBool(_sortKey, sortByLatency);
    await prefs.setInt(_defaultAutoUpdateKey, defaultAutoUpdateHours);
    await prefs.setInt(
        _defaultFolderLatencyKey, defaultFolderLatencyMinutes);
    await prefs.setString(
        _defaultFolderLatencyKindKey, defaultFolderLatencyKind.name);
    await prefs.setString(
      _nodeLatencySchedulesKey,
      jsonEncode({
        for (final e in nodeLatencySchedules.entries) e.key: e.value.toJson(),
      }),
    );
  }

  ProxyNode? get selected {
    for (final n in nodes) {
      if (n.identity == selectedIdentity) return n;
    }
    return nodes.isEmpty ? null : nodes.first;
  }

  ProxyNode? nodeByIdentity(String? identity) {
    for (final n in nodes) {
      if (n.identity == identity) return n;
    }
    return null;
  }

  ProxyNode? get helperNode => nodeByIdentity(helperIdentity);
  ProxyNode? get chainNode => nodeByIdentity(chainIdentity);

  /// Mark [node] as the helper/chain selection (null clears). The node's
  /// role flag follows the selection so lists can badge it.
  Future<void> selectForRole(NodeRole role, ProxyNode? node) async {
    for (final n in nodes) {
      if (n.role == role && n.identity != node?.identity) {
        n.role = NodeRole.direct;
      }
    }
    if (node != null) node.role = role;
    if (role == NodeRole.helper) helperIdentity = node?.identity;
    if (role == NodeRole.chain) chainIdentity = node?.identity;
    await save();
  }

  /// Latency used for sorting/fastest: real when measured, else TCP.
  int? effectiveLatency(ProxyNode n) =>
      realLatencyMs[n.identity] ?? latencyMs[n.identity];

  static String folderGroup(String folderId) => 'folder:$folderId';
  static bool isFolderGroup(String group) => group.startsWith('folder:');
  static String folderIdOfGroup(String group) => group.substring(7);

  List<NodeSubscription> subscriptionsInFolder(String folderId) =>
      subscriptions.where((s) => s.folderId == folderId).toList();

  NodeFolder? folderById(String id) =>
      folders.where((f) => f.id == id).firstOrNull;

  /// Nodes of a group: 'all', 'manual' (no subscription),
  /// 'folder:<id>' (every subscription in that folder), or a sub id.
  /// Auto-connect and latency tests are scoped to exactly this list,
  /// so a folder/subscription auto group never picks outside nodes.
  List<ProxyNode> nodesInGroup(String group) {
    final list = switch (group) {
      'all' => List<ProxyNode>.of(nodes),
      'manual' => nodes.where((n) => n.sourceId == null).toList(),
      _ when isFolderGroup(group) => () {
          final folderId = folderIdOfGroup(group);
          final subIds = subscriptionsInFolder(folderId)
              .map((s) => s.id)
              .toSet();
          return nodes
              .where((n) =>
                  n.folderId == folderId ||
                  (n.folderId == null && subIds.contains(n.sourceId)))
              .toList();
        }(),
      _ => nodes.where((n) => n.sourceId == group).toList(),
    };
    if (sortByLatency) {
      list.sort((a, b) {
        final la = effectiveLatency(a);
        final lb = effectiveLatency(b);
        if (la == null && lb == null) return 0;
        if (la == null) return 1;
        if (lb == null) return -1;
        return la.compareTo(lb);
      });
    }
    return list;
  }

  String groupName(String group) => switch (group) {
        'all' => '全部节点',
        'manual' => '手动节点',
        _ when isFolderGroup(group) =>
          folderById(folderIdOfGroup(group))?.name ?? '文件夹',
        _ => subscriptions
            .where((s) => s.id == group)
            .map((s) => s.name)
            .firstOrNull ??
            '订阅',
      };


  // ---- folders / subscriptions / nodes CRUD ----

  Future<NodeFolder> addFolder(String name) async {
    final folder = NodeFolder(
      id: _newId('folder'),
      name: name.trim().isEmpty ? '新建文件夹' : name.trim(),
    );
    folders.add(folder);
    await save();
    return folder;
  }

  Future<void> renameFolder(NodeFolder folder, String name) async {
    if (name.trim().isNotEmpty) folder.name = name.trim();
    await save();
  }

  /// Delete a whole folder with its subscriptions and their nodes.
  /// The default folder cannot be deleted. Returns removed sub count.
  Future<int> deleteFolder(NodeFolder folder) async {
    if (folder.isDefault) return 0;
    final subs = subscriptionsInFolder(folder.id);
    for (final sub in subs) {
      _removeSubscriptionData(sub);
    }
    folders.removeWhere((f) => f.id == folder.id);
    if (autoGroup == folderGroup(folder.id)) autoGroup = 'all';
    await save();
    return subs.length;
  }

  /// Move folder one step (-1 up / +1 down); order persists via list.
  Future<void> moveFolder(NodeFolder folder, int delta) async {
    final i = folders.indexWhere((f) => f.id == folder.id);
    final j = i + delta;
    if (i < 0 || j < 0 || j >= folders.length) return;
    folders.insert(j, folders.removeAt(i));
    await save();
  }

  Future<void> reorderFolders(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= folders.length) return;
    if (newIndex > oldIndex) newIndex--;
    newIndex = newIndex.clamp(0, folders.length - 1);
    folders.insert(newIndex, folders.removeAt(oldIndex));
    await save();
  }

  Future<void> setDefaultAutoUpdateHours(int hours) async {
    defaultAutoUpdateHours = hours;
    await save();
  }

  // ---- scheduled latency (folder + per-node) ----

  Future<void> setDefaultFolderLatency({
    int? minutes,
    FolderLatencyKind? kind,
  }) async {
    if (minutes != null) defaultFolderLatencyMinutes = minutes;
    if (kind != null) defaultFolderLatencyKind = kind;
    await save();
  }

  /// Effective folder schedule: folder override, else global default.
  int folderLatencyMinutes(NodeFolder folder) =>
      folder.latencyIntervalMinutes ?? defaultFolderLatencyMinutes;
  FolderLatencyKind folderLatencyKind(NodeFolder folder) =>
      folder.latencyKind ?? defaultFolderLatencyKind;

  Future<void> setFolderLatencySchedule(
    NodeFolder folder, {
    required int? minutes,
    required FolderLatencyKind? kind,
  }) async {
    folder.latencyIntervalMinutes = minutes;
    folder.latencyKind = kind;
    await save();
  }

  Future<void> markFolderLatencyTested(NodeFolder folder, int nowMs) async {
    folder.lastLatencyTestMs = nowMs;
    await save();
  }

  /// Folders whose scheduled latency test is due at [nowMs].
  List<NodeFolder> dueLatencyFolders(int nowMs) => folders
      .where((f) => f.latencyDueAt(folderLatencyMinutes(f), nowMs))
      .toList();

  /// Folder a node belongs to (explicit override, else its
  /// subscription's folder, else null for manual nodes).
  NodeFolder? folderOfNode(ProxyNode node) {
    if (node.folderId != null) return folderById(node.folderId!);
    if (node.sourceId == null) return null;
    final sub = subscriptions.where((s) => s.id == node.sourceId).firstOrNull;
    return sub == null ? null : folderById(sub.folderId);
  }

  /// Effective per-node schedule: node override beats folder, folder
  /// beats global. Only nodes with their own entry are scheduled
  /// individually; the rest ride their folder's run.
  int nodeLatencyMinutes(ProxyNode node) {
    final own = nodeLatencySchedules[node.identity]?.intervalMinutes;
    if (own != null) return own;
    final folder = folderOfNode(node);
    return folder == null
        ? defaultFolderLatencyMinutes
        : folderLatencyMinutes(folder);
  }

  FolderLatencyKind nodeLatencyKind(ProxyNode node) {
    final own = nodeLatencySchedules[node.identity]?.kind;
    if (own != null) return own;
    final folder = folderOfNode(node);
    return folder == null
        ? defaultFolderLatencyKind
        : folderLatencyKind(folder);
  }

  Future<void> setNodeLatencySchedule(
    ProxyNode node, {
    required int? minutes,
    required FolderLatencyKind? kind,
  }) async {
    if (minutes == null && kind == null) {
      nodeLatencySchedules.remove(node.identity);
    } else {
      final s = nodeLatencySchedules.putIfAbsent(
          node.identity, NodeLatencySchedule.new);
      s.intervalMinutes = minutes;
      s.kind = kind;
    }
    await save();
  }

  Future<void> markNodeLatencyTested(ProxyNode node, int nowMs) async {
    nodeLatencySchedules[node.identity]?.lastTestMs = nowMs;
    await save();
  }

  /// Nodes with their own schedule entry that is due at [nowMs].
  /// Nodes without an entry are covered by their folder's run.
  List<ProxyNode> dueLatencyNodes(int nowMs) => nodes.where((n) {
        final s = nodeLatencySchedules[n.identity];
        if (s == null) return false;
        return s.dueAt(nodeLatencyMinutes(n), nowMs);
      }).toList();

  Future<NodeSubscription> addSubscription({
    required String name,
    required String url,
    String folderId = NodeFolder.defaultId,
    int? autoUpdateHours,
  }) async {
    final sub = NodeSubscription(
      id: _newId('sub'),
      name: name.trim().isEmpty ? '订阅' : name.trim(),
      url: url.trim(),
      folderId: folderById(folderId) == null
          ? NodeFolder.defaultId
          : folderId,
      autoUpdateHours: autoUpdateHours ?? defaultAutoUpdateHours,
    );
    subscriptions.add(sub);
    await save();
    return sub;
  }

  void _removeSubscriptionData(NodeSubscription sub) {
    final removed = nodes
        .where((n) => n.sourceId == sub.id)
        .map((n) => n.identity)
        .toSet();
    nodes.removeWhere((n) => n.sourceId == sub.id);
    subscriptions.removeWhere((s) => s.id == sub.id);
    _pruneSelections(removed);
    if (autoGroup == sub.id) autoGroup = 'all';
  }

  /// Delete one subscription together with its nodes.
  Future<void> deleteSubscription(NodeSubscription sub) async {
    _removeSubscriptionData(sub);
    await save();
  }

  /// Delete a single (manual) node.
  Future<void> deleteNode(ProxyNode node) async {
    nodes.removeWhere((n) => n.identity == node.identity);
    _pruneSelections({node.identity});
    await save();
  }

  void _pruneSelections(Set<String> removedIdentities) {
    if (removedIdentities.isEmpty) return;
    if (selectedIdentity != null &&
        removedIdentities.contains(selectedIdentity)) {
      selectedIdentity = null;
    }
    if (helperIdentity != null &&
        removedIdentities.contains(helperIdentity)) {
      helperIdentity = null;
    }
    if (chainIdentity != null && removedIdentities.contains(chainIdentity)) {
      chainIdentity = null;
    }
    latencyMs.removeWhere((k, _) => removedIdentities.contains(k));
    realLatencyMs.removeWhere((k, _) => removedIdentities.contains(k));
  }

  Future<void> moveSubscription(
      NodeSubscription sub, String folderId) async {
    sub.folderId =
        folderById(folderId) == null ? NodeFolder.defaultId : folderId;
    await save();
  }

  /// Change subscription url/name/folder without fetching; caller
  /// refreshes afterwards when the url changed. Returns urlChanged.
  Future<bool> editSubscription(
    NodeSubscription sub, {
    String? name,
    String? url,
    String? folderId,
    int? autoUpdateHours,
  }) async {
    var urlChanged = false;
    if (name != null && name.trim().isNotEmpty) sub.name = name.trim();
    if (url != null && url.trim().isNotEmpty && url.trim() != sub.url) {
      sub.url = url.trim();
      urlChanged = true;
    }
    if (folderId != null) {
      sub.folderId =
          folderById(folderId) == null ? NodeFolder.defaultId : folderId;
    }
    if (autoUpdateHours != null) sub.autoUpdateHours = autoUpdateHours;
    await save();
    return urlChanged;
  }

  /// Record latency results (folder/sub/single-node tests all land here).
  Future<void> recordLatency(Map<String, int?> results) async {
    latencyMs.addAll(results);
    await save();
  }

  Future<void> recordRealLatency(Map<String, int?> results) async {
    realLatencyMs.addAll(results);
    await save();
  }


  // ---- batch operations (top-right menu) ----

  /// Refresh every subscription; returns (ok, failed).
  Future<(int, int)> refreshAllSubscriptions() async {
    var ok = 0, failed = 0;
    for (final sub in List.of(subscriptions)) {
      try {
        await refreshSubscription(sub);
        ok++;
      } catch (_) {
        failed++;
      }
    }
    return (ok, failed);
  }

  Future<int> deleteNodes(Set<String> identities) async {
    final before = nodes.length;
    nodes.removeWhere((n) => identities.contains(n.identity));
    _pruneSelections(identities);
    await save();
    return before - nodes.length;
  }

  /// Multi-select move: pin nodes to a folder (override).
  Future<void> moveNodesToFolder(
      Set<String> identities, String folderId) async {
    final target =
        folderById(folderId) == null ? NodeFolder.defaultId : folderId;
    for (final n in nodes) {
      if (identities.contains(n.identity)) n.folderId = target;
    }
    await save();
  }

  /// Remove duplicate nodes by identity, keeping the first (a
  /// selected/helper/chain copy wins over an unselected one).
  Future<int> dedupeNodes() async {
    final keep = <String, ProxyNode>{};
    for (final n in nodes) {
      final existing = keep[n.identity];
      if (existing == null) {
        keep[n.identity] = n;
      } else if (existing.role == NodeRole.direct &&
          n.role != NodeRole.direct) {
        keep[n.identity] = n;
      }
    }
    final removed = nodes.length - keep.length;
    if (removed > 0) {
      nodes = keep.values.toList();
      await save();
    }
    return removed;
  }

  /// Nodes proven invalid by latency tests: TCP tested unreachable,
  /// or real-latency tested unreachable. Untested nodes are kept.
  List<ProxyNode> invalidNodes() => nodes.where((n) {
        final tcpBad =
            latencyMs.containsKey(n.identity) && latencyMs[n.identity] == null;
        final realBad = realLatencyMs.containsKey(n.identity) &&
            realLatencyMs[n.identity] == null;
        return tcpBad || realBad;
      }).toList();

  Future<int> deleteInvalidNodes() async {
    final invalid = invalidNodes().map((n) => n.identity).toSet();
    return deleteNodes(invalid);
  }

  /// Clear every node (subscriptions/folders kept, counts reset).
  Future<int> deleteAllNodes() async {
    final count = nodes.length;
    nodes = [];
    selectedIdentity = null;
    helperIdentity = null;
    chainIdentity = null;
    autoGroup = 'all';
    latencyMs = {};
    realLatencyMs = {};
    for (final sub in subscriptions) {
      sub.nodeCount = 0;
    }
    await save();
    return count;
  }

  /// Fetch (http/https allowed) and replace that subscription's nodes.
  Future<ParseResult> refreshSubscription(NodeSubscription sub) async {
    final uri = Uri.parse(sub.url);
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw FormatException('only http/https subscription urls: ${sub.url}');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..userAgent = 'Usque/0.4.1 (subscription)';
    try {
      final req = await client.getUrl(uri);
      final resp = await req.close();
      if (resp.statusCode != 200) {
        throw HttpException('HTTP ${resp.statusCode}', uri: uri);
      }
      final body = await resp.transform(utf8.decoder).join();
      final result = parseSubscriptionText(body, sourceId: sub.id);
      nodes = [
        ...nodes.where((n) => n.sourceId != sub.id),
        ...result.nodes,
      ];
      sub
        ..lastUpdatedMs = DateTime.now().millisecondsSinceEpoch
        ..nodeCount = result.nodes.length;
      await save();
      return result;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> refreshDue() async {
    for (final sub in subscriptions.where((s) => s.dueForUpdate)) {
      try {
        await refreshSubscription(sub);
      } catch (_) {
        // Keep stale nodes; UI shows last update time.
      }
    }
  }

  Future<int> importText(String text) async {
    final result = parseSubscriptionText(text);
    final existing = nodes.map((n) => n.identity).toSet();
    var added = 0;
    for (final n in result.nodes) {
      if (existing.add(n.identity)) {
        nodes.add(n);
        added++;
      }
    }
    await save();
    return added;
  }
}
