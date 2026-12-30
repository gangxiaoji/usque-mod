/// WARP / WireGuard config-file import (pure Dart, unit-testable).
///
/// Accepts:
/// - WireGuard `.conf` (incl. wgcf-generated WARP configs and
///   AmneziaWG-flavoured confs carrying Jc/Jmin/... params),
/// - JSON forms: flat snake_case/camelCase, `{interface, peer(s)}`,
///   and sing-box wireguard endpoint objects.
///
/// Install modes: plain (original state) or obfuscated — the latter
/// auto-fills AmneziaWG obfuscation params (Jc/Jmin/Jmax/S1/S2/H1-H4)
/// into `node.extra` as `awg_*` and flips the protocol to
/// [NodeProtocol.amneziawg]. The server side must use the exact same
/// obfuscation params or the handshake will fail.
library;

import 'dart:convert';
import 'dart:math';

import 'node_model.dart';

/// Service protocols offered when importing a WARP config. MASQUE is
/// listed for clarity but the node engine (sing-box) cannot run an
/// imported MASQUE config yet, so the UI disables it.
enum WarpServiceProtocol {
  wireguard('WireGuard', supported: true),
  masque('MASQUE（引擎未支持）', supported: false);

  const WarpServiceProtocol(this.label, {required this.supported});
  final String label;
  final bool supported;
}

const awgParamKeys = [
  'awg_Jc',
  'awg_Jmin',
  'awg_Jmax',
  'awg_S1',
  'awg_S2',
  'awg_H1',
  'awg_H2',
  'awg_H3',
  'awg_H4',
];

bool looksLikeWireGuardConf(String text) {
  final t = text.toLowerCase();
  return t.contains('[interface]') &&
      t.contains('privatekey') &&
      t.contains('[peer]');
}

/// True when [text] is a WARP/WireGuard config we can turn into a
/// node (conf or JSON), as opposed to a subscription/share-link blob.
bool looksLikeWarpConfig(String text) {
  final t = text.trim();
  if (looksLikeWireGuardConf(t)) return true;
  if (t.startsWith('{')) {
    try {
      final j = jsonDecode(t);
      return j is Map && _warpJsonNode(j.cast<String, Object?>(), '') != null;
    } catch (_) {
      return false;
    }
  }
  return false;
}

/// Parse a WARP config file's contents into a node, or null when the
/// text is not a recognisable WARP/WireGuard config. [fallbackName]
/// (usually the file name) names the node when the config has none.
ProxyNode? parseWarpConfig(String text, {String fallbackName = ''}) {
  final t = text.trim();
  if (looksLikeWireGuardConf(t)) return _parseConf(t, fallbackName);
  if (t.startsWith('{')) {
    try {
      final j = jsonDecode(t);
      if (j is Map)
        return _warpJsonNode(j.cast<String, Object?>(), fallbackName);
    } catch (_) {
      return null;
    }
  }
  return null;
}

ProxyNode? _parseConf(String text, String fallbackName) {
  final sections = <String, Map<String, String>>{};
  var current = '';
  String? commentName;
  for (final raw in text.split(RegExp(r'\r?\n'))) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('#') || line.startsWith(';')) {
      // wgcf confs carry no name; some generators put one in a comment.
      final m = RegExp(
        r'^(?:#|;)\s*(?:name|名称)\s*[:=]\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(line);
      if (m != null) commentName = m.group(1)!.trim();
      continue;
    }
    final sec = RegExp(r'^\[(.+)\]$').firstMatch(line);
    if (sec != null) {
      current = sec.group(1)!.trim().toLowerCase();
      sections.putIfAbsent(current, () => {});
      continue;
    }
    final eq = line.indexOf('=');
    if (eq <= 0 || current.isEmpty) continue;
    sections[current]![line.substring(0, eq).trim().toLowerCase()] = line
        .substring(eq + 1)
        .trim();
  }
  final iface = {...?sections['device'], ...?sections['interface']};
  final peer = sections['peer'] ?? const {};
  final privateKey = iface['privatekey'];
  final peerPublicKey = peer['publickey'];
  final endpoint = _splitEndpoint(peer['endpoint'] ?? '');
  if (privateKey == null || peerPublicKey == null || endpoint == null) {
    return null;
  }
  final awg = <String, Object?>{};
  for (final k in [
    'jc',
    'jmin',
    'jmax',
    's1',
    's2',
    's3',
    's4',
    'h1',
    'h2',
    'h3',
    'h4',
    'i1',
    'i2',
    'i3',
    'i4',
    'i5',
  ]) {
    final v = iface[k] ?? peer[k];
    if (v != null) {
      awg['awg_${k[0].toUpperCase()}${k.substring(1)}'] =
          int.tryParse(v) ?? v;
    }
  }
  return ProxyNode(
    protocol: awg.isEmpty ? NodeProtocol.wireguard : NodeProtocol.amneziawg,
    name: commentName ?? (fallbackName.isEmpty ? 'WARP' : fallbackName),
    server: endpoint.$1,
    serverPort: endpoint.$2,
    extra: {
      'privateKey': privateKey,
      'peerPublicKey': peerPublicKey,
      if (peer['presharedkey'] != null) 'presharedKey': peer['presharedkey'],
      if (iface['address'] != null) 'address': iface['address'],
      if (iface['dns'] != null) 'dns': iface['dns'],
      if (iface['mtu'] != null) 'mtu': int.tryParse(iface['mtu']!),
      if (peer['allowedips'] != null) 'allowedIps': peer['allowedips'],
      if (peer['persistentkeepalive'] != null)
        'keepalive': int.tryParse(peer['persistentkeepalive']!),
      if (iface['reserved'] != null) 'reserved': iface['reserved'],
      'serviceProtocol': WarpServiceProtocol.wireguard.name,
      'source': 'warp-import',
      ...awg,
    },
  );
}

/// Split `host:port` / `[ipv6]:port`. Returns null without a port.
(String, int)? _splitEndpoint(String endpoint) {
  final e = endpoint.trim();
  if (e.isEmpty) return null;
  if (e.startsWith('[')) {
    final close = e.indexOf(']');
    if (close < 0 || close + 2 > e.length || e[close + 1] != ':') return null;
    final port = int.tryParse(e.substring(close + 2));
    return port == null ? null : (e.substring(1, close), port);
  }
  final colon = e.lastIndexOf(':');
  if (colon <= 0) return null;
  final port = int.tryParse(e.substring(colon + 1));
  return port == null ? null : (e.substring(0, colon), port);
}

ProxyNode? _warpJsonNode(Map<String, Object?> j, String fallbackName) {
  String? s(Map<String, Object?> m, List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v != null && '$v'.isNotEmpty) return '$v';
    }
    return null;
  }

  Map<String, Object?> sub(Map<String, Object?> m, List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v is Map) return v.cast<String, Object?>();
      if (v is List && v.isNotEmpty && v.first is Map) {
        return (v.first as Map).cast<String, Object?>();
      }
    }
    return const {};
  }

  final iface = sub(j, ['interface', 'Interface']);
  final peer = sub(j, ['peer', 'peers', 'Peer']);
  final privateKey =
      s(iface, ['privateKey', 'private_key', 'PrivateKey']) ??
      s(j, ['privateKey', 'private_key', 'PrivateKey']);
  final peerPublicKey =
      s(peer, ['publicKey', 'public_key', 'PublicKey']) ??
      s(j, ['peerPublicKey', 'peer_public_key', 'publicKey', 'public_key']);
  if (privateKey == null || peerPublicKey == null) return null;

  // Endpoint: "host:port" string, or separate address/server + port
  // (sing-box endpoint peers use address + port).
  var host =
      s(peer, ['address', 'server', 'host']) ??
      s(j, ['server', 'host', 'address']);
  var port = int.tryParse(
    s(peer, ['port', 'server_port']) ?? s(j, ['port', 'server_port']) ?? '',
  );
  final endpointText =
      s(peer, ['endpoint', 'Endpoint']) ?? s(j, ['endpoint', 'Endpoint']);
  if (endpointText != null) {
    final ep = _splitEndpoint(endpointText);
    if (ep != null) {
      host = ep.$1;
      port = ep.$2;
    } else {
      host ??= endpointText;
    }
  }
  if (host == null || host.isEmpty) return null;
  port ??= 2408; // WARP WireGuard default.

  String? joined(Object? v) => switch (v) {
    List<Object?> l => l.map((e) => '$e').join(', '),
    null => null,
    _ => '$v',
  };
  final address = joined(
    iface['address'] ??
        iface['addresses'] ??
        j['address'] ??
        j['addresses'] ??
        j['local_address'],
  );
  final dns = joined(iface['dns'] ?? iface['DNS'] ?? j['dns'] ?? j['DNS']);
  final allowed = joined(
    peer['allowed_ips'] ??
        peer['allowedIPs'] ??
        peer['AllowedIPs'] ??
        j['allowed_ips'] ??
        j['allowedIPs'],
  );
  final mtu = int.tryParse(
    s(iface, ['mtu', 'MTU']) ?? s(j, ['mtu', 'MTU']) ?? '',
  );
  final reserved = joined(peer['reserved'] ?? j['reserved']);
  final awg = <String, Object?>{};
  for (final k in [
    'jc',
    'jmin',
    'jmax',
    's1',
    's2',
    's3',
    's4',
    'h1',
    'h2',
    'h3',
    'h4',
  ]) {
    final v = iface[k] ?? j[k] ?? iface[k.toUpperCase()] ?? j[k.toUpperCase()];
    if (v != null) {
      awg['awg_${k[0].toUpperCase()}${k.substring(1)}'] = v is num
          ? v.toInt()
          : int.tryParse('$v') ?? '$v';
    }
  }
  return ProxyNode(
    protocol: awg.isEmpty ? NodeProtocol.wireguard : NodeProtocol.amneziawg,
    name:
        s(j, ['name', 'tag', 'remark']) ??
        (fallbackName.isEmpty ? 'WARP' : fallbackName),
    server: host,
    serverPort: port,
    extra: {
      'privateKey': privateKey,
      'peerPublicKey': peerPublicKey,
      if (s(peer, ['pre_shared_key', 'presharedKey', 'PresharedKey']) != null)
        'presharedKey': s(peer, [
          'pre_shared_key',
          'presharedKey',
          'PresharedKey',
        ]),
      if (address != null) 'address': address,
      if (dns != null) 'dns': dns,
      if (mtu != null) 'mtu': mtu,
      if (allowed != null) 'allowedIps': allowed,
      if (reserved != null) 'reserved': reserved,
      'serviceProtocol': WarpServiceProtocol.wireguard.name,
      'source': 'warp-import',
      ...awg,
    },
  );
}

/// Generate a reasonable random AmneziaWG obfuscation parameter set.
/// Ranges follow AmneziaWG guidance: Jc junk packets, Jmin<Jmax junk
/// sizes, S1/S2 handshake paddings (S1+56 != S2 so init/response
/// sizes stay distinguishable), H1-H4 distinct magic headers well
/// away from the stock WireGuard values 1-4.
Map<String, Object?> generateAwgObfuscation([Random? random]) {
  final r = random ?? Random.secure();
  int between(int lo, int hi) => lo + r.nextInt(hi - lo + 1);
  final jmin = between(40, 120);
  var s1 = between(15, 120);
  var s2 = between(15, 120);
  while (s1 + 56 == s2) {
    s2 = between(15, 120);
  }
  final headers = <int>{};
  while (headers.length < 4) {
    headers.add(between(5, 0x7fffffff));
  }
  final h = headers.toList();
  return {
    'awg_Jc': between(4, 12),
    'awg_Jmin': jmin,
    'awg_Jmax': jmin + between(200, 880),
    'awg_S1': s1,
    'awg_S2': s2,
    'awg_H1': h[0],
    'awg_H2': h[1],
    'awg_H3': h[2],
    'awg_H4': h[3],
  };
}

ProxyNode _copy(
  ProxyNode n, {
  NodeProtocol? protocol,
  String? name,
  String? server,
  int? serverPort,
  Map<String, Object?>? extra,
}) => ProxyNode(
  protocol: protocol ?? n.protocol,
  name: name ?? n.name,
  server: server ?? n.server,
  serverPort: serverPort ?? n.serverPort,
  uuid: n.uuid,
  password: n.password,
  username: n.username,
  method: n.method,
  flow: n.flow,
  network: n.network,
  tls: n.tls,
  sni: n.sni,
  alpn: n.alpn,
  fingerprint: n.fingerprint,
  realityPublicKey: n.realityPublicKey,
  realityShortId: n.realityShortId,
  path: n.path,
  host: n.host,
  serviceName: n.serviceName,
  insecure: n.insecure,
  extra: extra ?? Map.of(n.extra),
  rawOutbound: n.rawOutbound,
  sourceId: n.sourceId,
  folderId: n.folderId,
  role: n.role,
);

/// Apply the user's import edits (service protocol / name / endpoint
/// address / port) to a parsed WARP node.
ProxyNode editWarpNode(
  ProxyNode node, {
  String? name,
  String? host,
  int? port,
  WarpServiceProtocol? serviceProtocol,
}) {
  final extra = Map<String, Object?>.of(node.extra);
  if (serviceProtocol != null) {
    extra['serviceProtocol'] = serviceProtocol.name;
  }
  return _copy(
    node,
    name: (name == null || name.trim().isEmpty) ? node.name : name.trim(),
    server: (host == null || host.trim().isEmpty) ? node.server : host.trim(),
    serverPort: (port == null || port <= 0 || port > 65535)
        ? node.serverPort
        : port,
    extra: extra,
  );
}

/// Apply the install choice. Obfuscated: keep any obfuscation params
/// already in the config, auto-fill the missing ones, protocol
/// becomes AmneziaWG. Plain: strip obfuscation params, plain
/// WireGuard. Either way the choice is recorded in extra.
ProxyNode applyInstallMode(
  ProxyNode node, {
  required bool obfuscated,
  Random? random,
}) {
  final extra = Map<String, Object?>.of(node.extra);
  if (obfuscated) {
    final generated = generateAwgObfuscation(random);
    for (final k in awgParamKeys) {
      extra.putIfAbsent(k, () => generated[k]);
    }
    extra['installMode'] = 'obfuscated';
    return _copy(node, protocol: NodeProtocol.amneziawg, extra: extra);
  }
  extra.removeWhere((k, _) => k.startsWith('awg_'));
  extra['installMode'] = 'plain';
  return _copy(node, protocol: NodeProtocol.wireguard, extra: extra);
}
