/// ProxyNode -> sing-box outbound + full config generation. Pure Dart.
library;

import 'dart:convert';

import 'node_model.dart';

Map<String, Object?> _clean(Map<String, Object?> m) =>
    {for (final e in m.entries) if (e.value != null) e.key: e.value};

Map<String, Object?>? _tls(ProxyNode n) {
  if (!n.tls && n.realityPublicKey == null) return null;
  return _clean({
    'enabled': true,
    'server_name': n.sni ?? n.server,
    'insecure': n.insecure ? true : null,
    'alpn': n.alpn.isEmpty ? null : n.alpn,
    'utls': n.fingerprint == null
        ? null
        : {'enabled': true, 'fingerprint': n.fingerprint},
    'reality': n.realityPublicKey == null
        ? null
        : _clean({
            'enabled': true,
            'public_key': n.realityPublicKey,
            'short_id': n.realityShortId,
          }),
  });
}

Map<String, Object?>? _transport(ProxyNode n) {
  switch ((n.network ?? 'tcp').toLowerCase()) {
    case 'ws':
    case 'websocket':
      return _clean({
        'type': 'ws',
        'path': n.path ?? '/',
        'headers': n.host == null ? null : {'Host': n.host},
      });
    case 'grpc':
      return _clean({'type': 'grpc', 'service_name': n.serviceName});
    case 'http':
    case 'h2':
      return _clean({
        'type': 'http',
        'host': n.host == null ? null : [n.host],
        'path': n.path ?? '/',
      });
    case 'httpupgrade':
      return _clean({'type': 'httpupgrade', 'host': n.host, 'path': n.path});
    case 'xhttp':
      // sing-box has no xhttp transport; phase 2 (Xray core) covers it.
      return {'type': 'xhttp-unsupported-in-singbox'};
    default:
      return null;
  }
}

/// Returns the sing-box outbound (or endpoint for wireguard) map.
/// WireGuard is an endpoint in modern sing-box; caller separates by
/// checking protocol.
Map<String, Object?> nodeToSingBoxOutbound(ProxyNode n) {
  if (n.rawOutbound != null) {
    return {...n.rawOutbound!, 'tag': n.tag};
  }
  final base = <String, Object?>{
    'tag': n.tag,
    'server': n.server,
    'server_port': n.serverPort,
  };
  switch (n.protocol) {
    case NodeProtocol.vless:
      return _clean({
        ...base,
        'type': 'vless',
        'uuid': n.uuid,
        'flow': n.flow,
        'tls': _tls(n),
        'transport': _transport(n),
      });
    case NodeProtocol.vmess:
      return _clean({
        ...base,
        'type': 'vmess',
        'uuid': n.uuid,
        'security': n.extra['security'] ?? 'auto',
        'alter_id': n.extra['alterId'] ?? 0,
        'tls': _tls(n),
        'transport': _transport(n),
      });
    case NodeProtocol.trojan:
      return _clean({
        ...base,
        'type': 'trojan',
        'password': n.password,
        'tls': _tls(n),
        'transport': _transport(n),
      });
    case NodeProtocol.shadowsocks:
      return _clean({
        ...base,
        'type': 'shadowsocks',
        'method': n.method,
        'password': n.password,
        'plugin': n.extra['plugin'],
      });
    case NodeProtocol.hysteria2:
      return _clean({
        ...base,
        'type': 'hysteria2',
        'password': n.password,
        'obfs': n.extra['obfs'] == null
            ? null
            : {'type': n.extra['obfs'], 'password': n.extra['obfsPassword']},
        'tls': _tls(n),
      });
    case NodeProtocol.tuic:
      return _clean({
        ...base,
        'type': 'tuic',
        'uuid': n.uuid,
        'password': n.password,
        'congestion_control': n.extra['congestionControl'] ?? 'bbr',
        'udp_relay_mode': n.extra['udpRelayMode'],
        'tls': _tls(n),
      });
    case NodeProtocol.anytls:
      return _clean({
        ...base,
        'type': 'anytls',
        'password': n.password,
        'tls': _tls(n),
      });
    case NodeProtocol.shadowtls:
      return _clean({
        ...base,
        'type': 'shadowtls',
        'version': 3,
        'password': n.password,
        'tls': _tls(n),
      });
    case NodeProtocol.naive:
      return _clean({
        ...base,
        'type': 'naive',
        'username': n.username,
        'password': n.password,
        'tls': _tls(n),
      });
    case NodeProtocol.wireguard:
    case NodeProtocol.amneziawg:
      // Stock sing-box has no AmneziaWG obfuscation; endpoint is
      // plain WireGuard (awg_* params kept in node.extra). Servers
      // requiring obfuscation may not handshake.
      return _clean({
        'type': 'wireguard',
        'tag': n.tag,
        'address': [
          for (final a in '${n.extra['address'] ?? '172.16.0.2/32'}'
              .split(','))
            a.trim()
        ],
        'private_key': n.extra['privateKey'] ?? n.password,
        'mtu': n.extra['mtu'],
        'peers': [
          _clean({
            'address': n.server,
            'port': n.serverPort,
            'public_key': n.extra['peerPublicKey'],
            'allowed_ips': [
              for (final a in '${n.extra['allowedIps'] ?? '0.0.0.0/0, ::/0'}'
                  .split(','))
                if (a.trim().isNotEmpty) a.trim()
            ],
            'reserved': _reserved(n.extra['reserved']),
            'pre_shared_key': n.extra['presharedKey'],
          })
        ],
      });
    case NodeProtocol.socks:
      return _clean({
        ...base,
        'type': 'socks',
        'version': '5',
        'username': n.username,
        'password': n.password,
      });
    case NodeProtocol.http:
      return _clean({
        ...base,
        'type': 'http',
        'username': n.username,
        'password': n.password,
        'tls': _tls(n),
      });
    case NodeProtocol.ssh:
      return _clean({
        ...base,
        'type': 'ssh',
        'user': n.username,
        'password': n.password,
        'private_key': n.extra['privateKey'],
      });
    case NodeProtocol.masque:
      // Account nodes run on the Usque engine, never sing-box.
      // Placeholder only; buildAutoSingBoxConfig excludes them and
      // the connect path routes them to the engine.
      return {...base, 'type': 'direct'};
    case NodeProtocol.unknown:
      return {...base, 'type': 'direct'};
  }
}

List<int>? _reserved(Object? v) {
  if (v == null) return null;
  final parts = '$v'.split(',').map((e) => int.tryParse(e.trim())).toList();
  return parts.any((e) => e == null) ? null : parts.cast<int>();
}

/// Full sing-box config: tun inbound (Android VpnService fd is injected
/// by libbox PlatformInterface; auto_route handled by the service),
/// selected node outbound, direct + dns.
Map<String, Object?> buildSingBoxConfig(ProxyNode selected,
    {bool tun = true, int mixedPort = 0}) {
  final outbound = nodeToSingBoxOutbound(selected);
  final isEndpoint = (selected.protocol == NodeProtocol.wireguard ||
          selected.protocol == NodeProtocol.amneziawg) &&
      selected.rawOutbound == null;
  return {
    'log': {'level': 'info', 'timestamp': true},
    'dns': {
      'servers': [
        {'type': 'https', 'tag': 'remote', 'server': '1.1.1.1', 'detour': selected.tag},
        {'type': 'local', 'tag': 'local'},
      ],
      'final': 'remote',
    },
    'inbounds': [
      if (tun)
        {
          'type': 'tun',
          'tag': 'tun-in',
          'address': ['172.19.0.1/30', 'fdfe:dcba:9876::1/126'],
          'auto_route': true,
          'strict_route': true,
          'stack': 'mixed',
        },
      if (mixedPort > 0)
        {'type': 'mixed', 'tag': 'mixed-in', 'listen': '127.0.0.1', 'listen_port': mixedPort},
    ],
    'outbounds': [
      if (!isEndpoint) outbound,
      {'type': 'direct', 'tag': 'direct'},
    ],
    if (isEndpoint) 'endpoints': [outbound],
    'route': {
      'auto_detect_interface': true,
      'default_domain_resolver': 'local',
      'final': selected.tag,
      'rules': [
        {'action': 'sniff'},
        {'protocol': 'dns', 'action': 'hijack-dns'},
      ],
    },
  };
}

String buildSingBoxConfigJson(ProxyNode n, {bool tun = true}) =>
    const JsonEncoder.withIndent('  ').convert(buildSingBoxConfig(n, tun: tun));


/// Local mixed (SOCKS5+HTTP) port the WARP engine dials through when a
/// custom node serves as helper or chain exit.
const int nodeBridgePort = 2080;

/// Bridge config: no TUN; sing-box listens on 127.0.0.1:[port] (mixed
/// inbound, UDP ASSOCIATE included) and exits via [node]. The Rust
/// engine then uses its existing SOCKS5 chain/helper source pointed at
/// 127.0.0.1:[port] (ChainSource.socks5Proxy is an allowed helper
/// source), so MASQUE dialing borrows the node without engine changes.
String buildNodeBridgeConfigJson(ProxyNode node, {int port = nodeBridgePort}) =>
    const JsonEncoder.withIndent('  ')
        .convert(buildSingBoxConfig(node, tun: false, mixedPort: port));


/// Auto group config (ZedSecure-style 自动·分组): every node becomes an
/// outbound under a sing-box `urltest` group that periodically probes
/// and routes via the fastest reachable node, failing over on its own.
/// Capped at [maxNodes] (known-fastest first when [latencyMs] given).
Map<String, Object?> buildAutoSingBoxConfig(
  List<ProxyNode> nodes, {
  Map<String, int?> latencyMs = const {},
  int maxNodes = 300,
  bool tun = true,
}) {
  // MASQUE account nodes belong to the Usque engine; sing-box must
  // never see them (their outbound would be a direct placeholder).
  final sorted = List<ProxyNode>.of(
    nodes.where((n) => n.protocol != NodeProtocol.masque),
  )
    ..sort((a, b) {
      final la = latencyMs[a.identity];
      final lb = latencyMs[b.identity];
      if (la == null && lb == null) return 0;
      if (la == null) return 1;
      if (lb == null) return -1;
      return la.compareTo(lb);
    });
  final picked = sorted.take(maxNodes).toList();
  final outbounds = <Map<String, Object?>>[];
  final endpoints = <Map<String, Object?>>[];
  final tags = <String>[];
  for (var i = 0; i < picked.length; i++) {
    final n = picked[i];
    final ob = nodeToSingBoxOutbound(n);
    // Node names can collide inside a group; make tags unique.
    final tag = 'node-$i';
    ob['tag'] = tag;
    tags.add(tag);
    if ((n.protocol == NodeProtocol.wireguard ||
            n.protocol == NodeProtocol.amneziawg) &&
        n.rawOutbound == null) {
      endpoints.add(ob);
    } else {
      outbounds.add(ob);
    }
  }
  return {
    'log': {'level': 'info', 'timestamp': true},
    'dns': {
      'servers': [
        {'type': 'https', 'tag': 'remote', 'server': '1.1.1.1', 'detour': 'auto'},
        {'type': 'local', 'tag': 'local'},
      ],
      'final': 'remote',
    },
    'inbounds': [
      if (tun)
        {
          'type': 'tun',
          'tag': 'tun-in',
          'address': ['172.19.0.1/30', 'fdfe:dcba:9876::1/126'],
          'auto_route': true,
          'strict_route': true,
          'stack': 'mixed',
        },
    ],
    'outbounds': [
      {
        'type': 'urltest',
        'tag': 'auto',
        'outbounds': tags,
        'url': 'https://www.gstatic.com/generate_204',
        'interval': '3m',
        'tolerance': 50,
      },
      ...outbounds,
      {'type': 'direct', 'tag': 'direct'},
    ],
    if (endpoints.isNotEmpty) 'endpoints': endpoints,
    'route': {
      'auto_detect_interface': true,
      'default_domain_resolver': 'local',
      'final': 'auto',
      'rules': [
        {'action': 'sniff'},
        {'protocol': 'dns', 'action': 'hijack-dns'},
      ],
    },
  };
}

String buildAutoSingBoxConfigJson(List<ProxyNode> nodes,
        {Map<String, int?> latencyMs = const {}}) =>
    const JsonEncoder.withIndent('  ')
        .convert(buildAutoSingBoxConfig(nodes, latencyMs: latencyMs));
