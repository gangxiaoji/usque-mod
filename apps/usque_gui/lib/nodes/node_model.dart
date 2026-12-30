/// Unified proxy node model for subscription/manual nodes (phase 1).
/// Pure Dart: no Flutter imports so it can be unit-tested standalone.
library;

enum NodeProtocol {
  vless,
  vmess,
  trojan,
  shadowsocks,
  hysteria2,
  tuic,
  anytls,
  shadowtls,
  naive,
  wireguard,
  amneziawg,

  /// WARP via the app's own registered account (MASQUE identity held
  /// by the Usque engine). Not a sing-box outbound: connecting routes
  /// through the engine, see warp_account.dart.
  masque,
  socks,
  http,
  ssh,
  unknown,
}

/// What a custom node is used for: direct TUN exit, WARP helper
/// (borrowed to establish WARP in a chosen country), or chain exit
/// (traffic exits via the node after WARP).
enum NodeRole {
  direct('直连'),
  helper('辅助节点'),
  chain('链式出口');

  const NodeRole(this.label);
  final String label;
  static NodeRole parse(Object? v) => NodeRole.values.firstWhere(
    (e) => e.name == v,
    orElse: () => NodeRole.direct,
  );
}

class ProxyNode {
  ProxyNode({
    required this.protocol,
    required this.name,
    required this.server,
    required this.serverPort,
    this.uuid,
    this.password,
    this.username,
    this.method,
    this.flow,
    this.network,
    this.tls = false,
    this.sni,
    this.alpn = const [],
    this.fingerprint,
    this.realityPublicKey,
    this.realityShortId,
    this.path,
    this.host,
    this.serviceName,
    this.insecure = false,
    this.extra = const {},
    this.rawOutbound,
    this.sourceId,
    this.folderId,
    this.role = NodeRole.direct,
  });

  final NodeProtocol protocol;
  String name;
  final String server;
  final int serverPort;
  final String? uuid;
  final String? password;
  final String? username;
  final String? method; // ss cipher
  final String? flow; // vless vision
  final String? network; // tcp/ws/grpc/httpupgrade/xhttp
  final bool tls;
  final String? sni;
  final List<String> alpn;
  final String? fingerprint;
  final String? realityPublicKey;
  final String? realityShortId;
  final String? path;
  final String? host;
  final String? serviceName;
  final bool insecure;

  /// Protocol-specific leftovers (wg keys, hy2 obfs, tuic cc, ssh key...).
  final Map<String, Object?> extra;

  /// Verbatim sing-box outbound/endpoint when imported from sing-box JSON.
  final Map<String, Object?>? rawOutbound;
  final String? sourceId;

  /// Explicit folder override (multi-select move); null = follow
  /// the subscription's folder (manual nodes: no folder).
  String? folderId;
  NodeRole role;

  String get tag => name.isEmpty ? '$server:$serverPort' : name;
  String get identity =>
      '${protocol.name}|$server|$serverPort|${uuid ?? password ?? username ?? ''}'
      // Manual copies of subscription nodes share the fields above;
      // copyId keeps their identity distinct from the original.
      '${extra['copyId'] == null ? '' : '|copy:${extra['copyId']}'}';

  Map<String, Object?> toJson() => {
    'protocol': protocol.name,
    'name': name,
    'server': server,
    'serverPort': serverPort,
    'uuid': uuid,
    'password': password,
    'username': username,
    'method': method,
    'flow': flow,
    'network': network,
    'tls': tls,
    'sni': sni,
    'alpn': alpn,
    'fingerprint': fingerprint,
    'realityPublicKey': realityPublicKey,
    'realityShortId': realityShortId,
    'path': path,
    'host': host,
    'serviceName': serviceName,
    'insecure': insecure,
    'extra': extra,
    'rawOutbound': rawOutbound,
    'sourceId': sourceId,
    'folderId': folderId,
    'role': role.name,
  };

  factory ProxyNode.fromJson(Map<String, Object?> j) => ProxyNode(
    protocol: NodeProtocol.values.firstWhere(
      (e) => e.name == j['protocol'],
      orElse: () => NodeProtocol.unknown,
    ),
    name: (j['name'] as String?) ?? '',
    server: (j['server'] as String?) ?? '',
    serverPort: (j['serverPort'] as num?)?.toInt() ?? 0,
    uuid: j['uuid'] as String?,
    password: j['password'] as String?,
    username: j['username'] as String?,
    method: j['method'] as String?,
    flow: j['flow'] as String?,
    network: j['network'] as String?,
    tls: j['tls'] == true,
    sni: j['sni'] as String?,
    alpn: ((j['alpn'] as List?) ?? const []).map((e) => '$e').toList(),
    fingerprint: j['fingerprint'] as String?,
    realityPublicKey: j['realityPublicKey'] as String?,
    realityShortId: j['realityShortId'] as String?,
    path: j['path'] as String?,
    host: j['host'] as String?,
    serviceName: j['serviceName'] as String?,
    insecure: j['insecure'] == true,
    extra: ((j['extra'] as Map?) ?? const {}).map((k, v) => MapEntry('$k', v)),
    rawOutbound: (j['rawOutbound'] as Map?)?.map((k, v) => MapEntry('$k', v)),
    sourceId: j['sourceId'] as String?,
    folderId: j['folderId'] as String?,
    role: NodeRole.parse(j['role']),
  );
}

/// Which latency a folder's scheduled test runs.
enum FolderLatencyKind {
  tcp('TCP'),
  real('真实'),
  both('两者');

  const FolderLatencyKind(this.label);
  final String label;
  static FolderLatencyKind? parse(Object? v) {
    for (final e in FolderLatencyKind.values) {
      if (e.name == v) return e;
    }
    return null;
  }
}

/// Folder grouping subscriptions. List order in the store is the
/// display/sort order. The default folder always exists; subscriptions
/// saved before folders existed land in it.
class NodeFolder {
  NodeFolder({
    required this.id,
    required this.name,
    this.latencyIntervalMinutes,
    this.latencyKind,
    this.lastLatencyTestMs,
  });
  static const defaultId = 'default';
  final String id;
  String name;
  bool get isDefault => id == defaultId;

  /// Scheduled latency test interval (minutes): null = follow the
  /// global default, 0 = explicitly off for this folder.
  int? latencyIntervalMinutes;

  /// Scheduled test kind; null = follow the global default.
  FolderLatencyKind? latencyKind;

  /// Last scheduled latency run (ms epoch).
  int? lastLatencyTestMs;

  /// Selectable scheduled-latency intervals (minutes); 0 = off.
  static const latencyChoices = [0, 15, 30, 60, 360, 1440];

  static String latencyLabel(int minutes) => switch (minutes) {
    0 => '关闭',
    15 => '每15分钟',
    30 => '每30分钟',
    60 => '每小时',
    360 => '每6小时',
    1440 => '每天',
    _ => '每$minutes分钟',
  };

  /// Due check for an effective [intervalMinutes] (already resolved
  /// against the global default). Never tested + enabled = due now.
  bool latencyDueAt(int intervalMinutes, int nowMs) {
    if (intervalMinutes <= 0) return false;
    if (lastLatencyTestMs == null) return true;
    return nowMs - lastLatencyTestMs! >= intervalMinutes * 60 * 1000;
  }

  /// Next scheduled run (ms epoch); null when off or never tested
  /// (never-tested folders run on next open).
  int? nextLatencyMs(int intervalMinutes) =>
      (intervalMinutes <= 0 || lastLatencyTestMs == null)
          ? null
          : lastLatencyTestMs! + intervalMinutes * 60 * 1000;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'latencyIntervalMinutes': latencyIntervalMinutes,
    'latencyKind': latencyKind?.name,
    'lastLatencyTestMs': lastLatencyTestMs,
  };
  factory NodeFolder.fromJson(Map<String, Object?> j) => NodeFolder(
    id: '${j['id']}',
    name: (j['name'] as String?) ?? '文件夹',
    latencyIntervalMinutes: (j['latencyIntervalMinutes'] as num?)?.toInt(),
    latencyKind: FolderLatencyKind.parse(j['latencyKind']),
    lastLatencyTestMs: (j['lastLatencyTestMs'] as num?)?.toInt(),
  );
}

/// Per-node scheduled-latency override. Stored by node identity in
/// the store (not on the node) so subscription refreshes keep it.
/// Beats the folder schedule when present.
class NodeLatencySchedule {
  NodeLatencySchedule({
    this.intervalMinutes,
    this.kind,
    this.lastTestMs,
  });

  /// Null = follow folder/global; 0 = explicitly off for this node.
  int? intervalMinutes;
  FolderLatencyKind? kind;
  int? lastTestMs;

  bool dueAt(int effectiveIntervalMinutes, int nowMs) {
    if (effectiveIntervalMinutes <= 0) return false;
    if (lastTestMs == null) return true;
    return nowMs - lastTestMs! >= effectiveIntervalMinutes * 60 * 1000;
  }

  int? nextMs(int effectiveIntervalMinutes) =>
      (effectiveIntervalMinutes <= 0 || lastTestMs == null)
          ? null
          : lastTestMs! + effectiveIntervalMinutes * 60 * 1000;

  Map<String, Object?> toJson() => {
    'intervalMinutes': intervalMinutes,
    'kind': kind?.name,
    'lastTestMs': lastTestMs,
  };
  factory NodeLatencySchedule.fromJson(Map<String, Object?> j) =>
      NodeLatencySchedule(
        intervalMinutes: (j['intervalMinutes'] as num?)?.toInt(),
        kind: FolderLatencyKind.parse(j['kind']),
        lastTestMs: (j['lastTestMs'] as num?)?.toInt(),
      );
}

class NodeSubscription {
  NodeSubscription({
    required this.id,
    required this.name,
    required this.url,
    this.folderId = NodeFolder.defaultId,
    this.autoUpdateHours = 24,
    this.lastUpdatedMs,
    this.nodeCount = 0,
  });
  final String id;
  String name;
  String url; // http or https
  String folderId;
  int autoUpdateHours; // 0 = off
  int? lastUpdatedMs;
  int nodeCount;

  /// Selectable auto-update intervals (hours); 0 = off.
  static const autoUpdateChoices = [0, 1, 6, 12, 24, 168];

  static String autoUpdateLabel(int hours) => switch (hours) {
    0 => '关闭',
    1 => '每小时',
    6 => '每6小时',
    12 => '每12小时',
    24 => '每天',
    168 => '每周',
    _ => '每$hours小时',
  };

  /// Next scheduled auto-update (ms epoch); null when off or never
  /// updated (never-updated subscriptions refresh on next open).
  int? get nextUpdateMs => (autoUpdateHours <= 0 || lastUpdatedMs == null)
      ? null
      : lastUpdatedMs! + autoUpdateHours * 3600 * 1000;

  bool dueAt(int nowMs) {
    if (autoUpdateHours <= 0) return false;
    if (lastUpdatedMs == null) return true;
    return nowMs - lastUpdatedMs! >= autoUpdateHours * 3600 * 1000;
  }

  bool get dueForUpdate => dueAt(DateTime.now().millisecondsSinceEpoch);

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'folderId': folderId,
    'autoUpdateHours': autoUpdateHours,
    'lastUpdatedMs': lastUpdatedMs,
    'nodeCount': nodeCount,
  };
  factory NodeSubscription.fromJson(Map<String, Object?> j) => NodeSubscription(
    id: '${j['id']}',
    name: (j['name'] as String?) ?? '',
    url: (j['url'] as String?) ?? '',
    folderId: (j['folderId'] as String?) ?? NodeFolder.defaultId,
    autoUpdateHours: (j['autoUpdateHours'] as num?)?.toInt() ?? 24,
    lastUpdatedMs: (j['lastUpdatedMs'] as num?)?.toInt(),
    nodeCount: (j['nodeCount'] as num?)?.toInt() ?? 0,
  );
}
