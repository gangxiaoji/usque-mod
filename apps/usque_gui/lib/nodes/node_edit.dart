/// Single-node config editing (pure Dart, unit-testable).
///
/// Manual / WARP-imported nodes are edited in place. Editing a
/// subscription node produces a manual copy instead: the original
/// subscription node is untouched and subscription refreshes never
/// overwrite the copy.
library;

import 'node_model.dart';

/// Validation errors for an edited node; empty means saveable.
/// Checks required fields per protocol and the port range.
List<String> validateEditedNode(ProxyNode n) {
  final errors = <String>[];
  if (n.name.trim().isEmpty) errors.add('名称不能为空');
  if (n.server.trim().isEmpty) errors.add('服务器地址不能为空');
  if (n.serverPort < 1 || n.serverPort > 65535) {
    errors.add('端口必须在 1-65535 之间');
  }
  bool blank(String? v) => v == null || v.trim().isEmpty;
  switch (n.protocol) {
    case NodeProtocol.vless:
    case NodeProtocol.vmess:
    case NodeProtocol.tuic:
      if (blank(n.uuid)) errors.add('UUID 不能为空');
    case NodeProtocol.trojan:
    case NodeProtocol.hysteria2:
    case NodeProtocol.anytls:
    case NodeProtocol.shadowtls:
      if (blank(n.password)) errors.add('密码不能为空');
    case NodeProtocol.shadowsocks:
      if (blank(n.password)) errors.add('密码不能为空');
      if (blank(n.method)) errors.add('加密方法不能为空');
    case NodeProtocol.wireguard:
    case NodeProtocol.amneziawg:
      if (blank(n.extra['privateKey'] as String?) && blank(n.password)) {
        errors.add('私钥不能为空');
      }
      if (blank(n.extra['peerPublicKey'] as String?)) {
        errors.add('对端公钥不能为空');
      }
    case NodeProtocol.ssh:
      if (blank(n.username)) errors.add('用户名不能为空');
    case NodeProtocol.socks:
    case NodeProtocol.http:
    case NodeProtocol.naive:
    case NodeProtocol.masque:
    case NodeProtocol.unknown:
      break;
  }
  return errors;
}

/// Build the edited node from [original] plus the form values.
/// [extraUpdates] merges over the original extra map; a null value
/// removes that key. When [original] came from a subscription the
/// result is a manual copy (sourceId cleared, [copyId] stamped so
/// its identity differs from the subscription original).
ProxyNode buildEditedNode(
  ProxyNode original, {
  required NodeProtocol protocol,
  required String name,
  required String server,
  required int port,
  String? uuid,
  String? password,
  String? username,
  String? method,
  String? flow,
  String? network,
  bool? tls,
  String? sni,
  Map<String, Object?> extraUpdates = const {},
  String? copyId,
}) {
  final extra = Map<String, Object?>.of(original.extra);
  extraUpdates.forEach((k, v) {
    if (v == null || (v is String && v.trim().isEmpty)) {
      extra.remove(k);
    } else {
      extra[k] = v;
    }
  });
  final fromSubscription = original.sourceId != null;
  if (fromSubscription) {
    extra['copiedFromSubscription'] = original.sourceId;
    extra['copyId'] =
        copyId ?? DateTime.now().microsecondsSinceEpoch.toString();
  }
  String? clean(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
  return ProxyNode(
    protocol: protocol,
    name: name.trim(),
    server: server.trim(),
    serverPort: port,
    uuid: clean(uuid),
    password: clean(password),
    username: clean(username),
    method: clean(method),
    flow: clean(flow),
    network: clean(network),
    tls: tls ?? original.tls,
    sni: clean(sni),
    alpn: original.alpn,
    fingerprint: original.fingerprint,
    realityPublicKey: original.realityPublicKey,
    realityShortId: original.realityShortId,
    path: original.path,
    host: original.host,
    serviceName: original.serviceName,
    insecure: original.insecure,
    extra: extra,
    rawOutbound: original.rawOutbound,
    sourceId: fromSubscription ? null : original.sourceId,
    folderId: original.folderId,
    role: original.role,
  );
}

/// Apply an edit to a node list: manual nodes replace in place,
/// subscription nodes keep the original and append the manual copy.
/// Returns the node now in the list.
ProxyNode applyNodeEdit(
  List<ProxyNode> nodes,
  ProxyNode original,
  ProxyNode edited,
) {
  if (original.sourceId != null) {
    nodes.add(edited);
    return edited;
  }
  final index = nodes.indexWhere(
    (n) => n.identity == original.identity && n.sourceId == null,
  );
  if (index >= 0) {
    nodes[index] = edited;
  } else {
    nodes.add(edited);
  }
  return edited;
}
