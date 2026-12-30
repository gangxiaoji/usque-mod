/// Subscription / share-link parsers (phase 1). Pure Dart.
///
/// Formats: v2rayNG (base64 blob or plain lines of share links),
/// sing-box JSON (outbounds/endpoints), Clash YAML (proxies: list,
/// minimal indentation parser — no yaml dependency added).
library;

import 'dart:convert';

import 'node_model.dart';
import 'warp_config.dart';

class ParseResult {
  ParseResult(this.nodes, this.errors);
  final List<ProxyNode> nodes;
  final List<String> errors;
}

String? _tryBase64Decode(String s) {
  var t = s.replaceAll(RegExp(r'\s+'), '');
  if (t.isEmpty) return null;
  t = t.replaceAll('-', '+').replaceAll('_', '/');
  while (t.length % 4 != 0) {
    t += '=';
  }
  try {
    return utf8.decode(base64.decode(t));
  } catch (_) {
    return null;
  }
}

bool _looksLikeLink(String s) =>
    RegExp(r'^(vless|vmess|trojan|ss|hysteria2|hy2|tuic|anytls|'
            r'shadowtls|naive|socks5?|https?|wireguard|amneziawg|awg|ssh)://')
        .hasMatch(s.trim().toLowerCase());

/// Entry point: auto-detect format.
ParseResult parseSubscriptionText(String text, {String? sourceId}) {
  final trimmed = text.trim();
  if (looksLikeWireGuardConf(trimmed)) {
    final node = parseWarpConfig(trimmed);
    return ParseResult(node == null ? [] : [node], const []);
  }
  if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
    return _parseSingBoxJson(trimmed, sourceId);
  }
  if (RegExp(r'(^|\n)\s*proxies\s*:').hasMatch(trimmed)) {
    return _parseClashYaml(trimmed, sourceId);
  }
  var body = trimmed;
  if (!_looksLikeLink(body)) {
    final decoded = _tryBase64Decode(body);
    if (decoded != null && decoded.contains('://')) body = decoded;
  }
  final nodes = <ProxyNode>[];
  final errors = <String>[];
  for (final raw in body.split(RegExp(r'\r?\n'))) {
    final line = raw.trim();
    if (line.isEmpty || !_looksLikeLink(line)) continue;
    try {
      final n = parseShareLink(line, sourceId: sourceId);
      if (n != null) nodes.add(n);
    } catch (e) {
      errors.add('$line -> $e');
    }
  }
  return ParseResult(_dedupe(nodes), errors);
}

List<ProxyNode> _dedupe(List<ProxyNode> nodes) {
  final seen = <String>{};
  return [for (final n in nodes) if (seen.add(n.identity)) n];
}

ProxyNode? parseShareLink(String link, {String? sourceId}) {
  final scheme = link.split('://').first.toLowerCase();
  switch (scheme) {
    case 'vmess':
      return _parseVmess(link, sourceId);
    case 'ss':
      return _parseShadowsocks(link, sourceId);
    case 'vless':
    case 'trojan':
    case 'hysteria2':
    case 'hy2':
    case 'tuic':
    case 'anytls':
    case 'shadowtls':
    case 'naive':
    case 'socks':
    case 'socks5':
    case 'http':
    case 'https':
    case 'wireguard':
    case 'amneziawg':
    case 'awg':
    case 'ssh':
      return _parseUrlStyle(link, scheme, sourceId);
    default:
      return null;
  }
}

NodeProtocol _protocolOf(String scheme) => switch (scheme) {
      'vless' => NodeProtocol.vless,
      'vmess' => NodeProtocol.vmess,
      'trojan' => NodeProtocol.trojan,
      'ss' => NodeProtocol.shadowsocks,
      'hysteria2' || 'hy2' => NodeProtocol.hysteria2,
      'tuic' => NodeProtocol.tuic,
      'anytls' => NodeProtocol.anytls,
      'shadowtls' => NodeProtocol.shadowtls,
      'naive' => NodeProtocol.naive,
      'wireguard' => NodeProtocol.wireguard,
      'amneziawg' || 'awg' => NodeProtocol.amneziawg,
      'socks' || 'socks5' => NodeProtocol.socks,
      'http' || 'https' => NodeProtocol.http,
      'ssh' => NodeProtocol.ssh,
      _ => NodeProtocol.unknown,
    };

ProxyNode _parseUrlStyle(String link, String scheme, String? sourceId) {
  final uri = Uri.parse(link);
  final q = uri.queryParameters;
  final userInfo = uri.userInfo;
  String? uuid, password, username;
  if (scheme == 'vless' || scheme == 'tuic') {
    final parts = userInfo.split(':');
    uuid = Uri.decodeComponent(parts.first);
    if (parts.length > 1) password = Uri.decodeComponent(parts[1]);
  } else if (scheme == 'trojan' ||
      scheme == 'hysteria2' ||
      scheme == 'hy2' ||
      scheme == 'anytls' ||
      scheme == 'shadowtls' ||
      scheme == 'wireguard' ||
      scheme == 'amneziawg' ||
      scheme == 'awg') {
    password = Uri.decodeComponent(userInfo);
  } else {
    final parts = userInfo.split(':');
    username = parts.isEmpty ? null : Uri.decodeComponent(parts.first);
    if (parts.length > 1) {
      password = Uri.decodeComponent(parts.sublist(1).join(':'));
    }
  }
  final security = (q['security'] ?? '').toLowerCase();
  final isReality = security == 'reality';
  final tls = isReality ||
      security == 'tls' ||
      scheme == 'trojan' ||
      scheme == 'hysteria2' ||
      scheme == 'hy2' ||
      scheme == 'tuic' ||
      scheme == 'anytls' ||
      scheme == 'naive' ||
      scheme == 'https';
  return ProxyNode(
    protocol: _protocolOf(scheme),
    name: uri.fragment.isEmpty ? '' : Uri.decodeComponent(uri.fragment),
    server: uri.host,
    serverPort: uri.hasPort ? uri.port : (tls ? 443 : 80),
    uuid: uuid,
    password: password,
    username: username,
    flow: q['flow'],
    network: q['type'] ?? q['network'],
    tls: tls,
    sni: q['sni'] ?? q['peer'] ?? q['host'],
    alpn: (q['alpn'] ?? '').split(',').where((e) => e.isNotEmpty).toList(),
    fingerprint: q['fp'],
    realityPublicKey: isReality ? q['pbk'] : null,
    realityShortId: isReality ? q['sid'] : null,
    path: q['path'],
    host: q['host'],
    serviceName: q['serviceName'],
    insecure: q['insecure'] == '1' ||
        q['allowInsecure'] == '1' ||
        q['allow_insecure'] == '1',
    extra: {
      if (q['obfs'] != null) 'obfs': q['obfs'],
      if (q['obfs-password'] != null) 'obfsPassword': q['obfs-password'],
      if (q['congestion_control'] != null)
        'congestionControl': q['congestion_control'],
      if (q['udp_relay_mode'] != null) 'udpRelayMode': q['udp_relay_mode'],
      if (q['privateKey'] != null) 'privateKey': q['privateKey'],
      if (q['publicKey'] != null) 'peerPublicKey': q['publicKey'],
      if (q['address'] != null) 'address': q['address'],
      if (q['reserved'] != null) 'reserved': q['reserved'],
      if (q['mtu'] != null) 'mtu': int.tryParse(q['mtu']!),
      if (q['encryption'] != null) 'encryption': q['encryption'],
      if (q['headerType'] != null) 'headerType': q['headerType'],
      if (q['mode'] != null) 'mode': q['mode'],
      if (q['spx'] != null) 'spiderX': q['spx'],
      // AmneziaWG obfuscation params (jc/jmin/jmax/s1/s2/h1-h4/i1-i5).
      for (final k in ['jc','jmin','jmax','s1','s2','h1','h2','h3','h4',
          'i1','i2','i3','i4','i5'])
        if (q[k] != null) 'awg_${k.toUpperCase()}': q[k],
      if (q['presharedKey'] != null) 'presharedKey': q['presharedKey'],
    },
    sourceId: sourceId,
  );
}

ProxyNode _parseVmess(String link, String? sourceId) {
  final payload = link.substring('vmess://'.length).split('#').first;
  final decoded = _tryBase64Decode(payload);
  if (decoded != null && decoded.trim().startsWith('{')) {
    final j = jsonDecode(decoded) as Map<String, Object?>;
    String? s(String k) => j[k]?.toString();
    return ProxyNode(
      protocol: NodeProtocol.vmess,
      name: s('ps') ?? '',
      server: s('add') ?? '',
      serverPort: int.tryParse(s('port') ?? '') ?? 443,
      uuid: s('id'),
      network: s('net'),
      tls: s('tls') == 'tls',
      sni: s('sni'),
      path: s('path'),
      host: s('host'),
      extra: {
        'alterId': int.tryParse(s('aid') ?? '') ?? 0,
        'security': s('scy') ?? 'auto',
        if (s('type') != null) 'headerType': s('type'),
      },
      sourceId: sourceId,
    );
  }
  // URL-style vmess (rare)
  return _parseUrlStyle(link, 'vmess', sourceId);
}

ProxyNode _parseShadowsocks(String link, String? sourceId) {
  var rest = link.substring('ss://'.length);
  var name = '';
  final hash = rest.indexOf('#');
  if (hash >= 0) {
    name = Uri.decodeComponent(rest.substring(hash + 1));
    rest = rest.substring(0, hash);
  }
  String? plugin;
  final qm = rest.indexOf('?');
  if (qm >= 0) {
    plugin = Uri.parse('ss://x${rest.substring(qm)}').queryParameters['plugin'];
    rest = rest.substring(0, qm);
  }
  String method, password, hostPort;
  if (rest.contains('@')) {
    final at = rest.lastIndexOf('@');
    var user = rest.substring(0, at);
    hostPort = rest.substring(at + 1);
    if (!user.contains(':')) {
      user = _tryBase64Decode(user) ?? user;
    } else {
      user = Uri.decodeComponent(user);
    }
    final c = user.indexOf(':');
    method = user.substring(0, c);
    password = user.substring(c + 1);
  } else {
    final decoded = _tryBase64Decode(rest) ?? rest;
    final at = decoded.lastIndexOf('@');
    final user = decoded.substring(0, at);
    hostPort = decoded.substring(at + 1);
    final c = user.indexOf(':');
    method = user.substring(0, c);
    password = user.substring(c + 1);
  }
  final uri = Uri.parse('ss://$hostPort');
  return ProxyNode(
    protocol: NodeProtocol.shadowsocks,
    name: name,
    server: uri.host,
    serverPort: uri.hasPort ? uri.port : 8388,
    method: method,
    password: password,
    extra: {if (plugin != null) 'plugin': plugin},
    sourceId: sourceId,
  );
}

ParseResult _parseSingBoxJson(String text, String? sourceId) {
  final nodes = <ProxyNode>[];
  final errors = <String>[];
  try {
    final decoded = jsonDecode(text);
    final List<Object?> items;
    if (decoded is List) {
      items = decoded;
    } else if (decoded is Map) {
      items = [
        ...((decoded['outbounds'] as List?) ?? const []),
        ...((decoded['endpoints'] as List?) ?? const []),
      ];
    } else {
      return ParseResult([], ['not a sing-box config']);
    }
    const skip = {'direct', 'block', 'dns', 'selector', 'urltest'};
    for (final item in items) {
      if (item is! Map) continue;
      final m = item.map((k, v) => MapEntry('$k', v));
      final type = '${m['type'] ?? ''}';
      if (skip.contains(type)) continue;
      nodes.add(ProxyNode(
        protocol: _protocolOf(type == 'shadowsocks' ? 'ss' : type),
        name: '${m['tag'] ?? ''}',
        server: '${m['server'] ?? ''}',
        serverPort: (m['server_port'] as num?)?.toInt() ?? 0,
        rawOutbound: m,
        sourceId: sourceId,
      ));
    }
  } catch (e) {
    errors.add('$e');
  }
  return ParseResult(nodes, errors);
}

/// Minimal Clash YAML: parse the `proxies:` list of flat maps.
/// Supports `- name: x` items with scalar keys and one level of
/// nested maps (ws-opts / grpc-opts / reality-opts). Not a full YAML.
ParseResult _parseClashYaml(String text, String? sourceId) {
  final nodes = <ProxyNode>[];
  final errors = <String>[];
  final lines = text.split(RegExp(r'\r?\n'));
  var inProxies = false;
  Map<String, Object?>? cur;
  String? nestedKey;
  String? subKey;
  void flush() {
    if (cur != null) {
      try {
        nodes.add(_clashToNode(cur!, sourceId));
      } catch (e) {
        errors.add('$e');
      }
      cur = null;
    }
  }

  for (final raw in lines) {
    if (RegExp(r'^proxies\s*:').hasMatch(raw)) {
      inProxies = true;
      continue;
    }
    if (!inProxies) continue;
    if (RegExp(r'^\S').hasMatch(raw) && raw.trim().isNotEmpty) break;
    final itemStart = RegExp(r'^\s*-\s+(.*)$').firstMatch(raw);
    if (itemStart != null) {
      flush();
      cur = {};
      nestedKey = null;
      subKey = null;
      final rest = itemStart.group(1)!;
      if (rest.contains(':')) _yamlKv(cur!, rest);
      continue;
    }
    if (cur == null) continue;
    final kv = RegExp(r'^(\s*)([\w-]+)\s*:\s*(.*)$').firstMatch(raw);
    if (kv == null) continue;
    final indent = kv.group(1)!.length;
    final key = kv.group(2)!;
    final value = kv.group(3)!.trim();
    if (value.isEmpty) {
      if (indent >= 6 && nestedKey != null) {
        subKey = key;
        (cur![nestedKey] as Map<String, Object?>)[key] = <String, Object?>{};
      } else {
        nestedKey = key;
        subKey = null;
        cur![key] = <String, Object?>{};
      }
    } else if (indent >= 8 && nestedKey != null && subKey != null) {
      ((cur![nestedKey] as Map<String, Object?>)[subKey]
          as Map<String, Object?>)[key] = _yamlScalar(value);
    } else if (indent >= 6 && nestedKey != null) {
      subKey = null;
      (cur![nestedKey] as Map<String, Object?>)[key] = _yamlScalar(value);
    } else {
      nestedKey = null;
      subKey = null;
      cur![key] = _yamlScalar(value);
    }
  }
  flush();
  return ParseResult(_dedupe(nodes), errors);
}

void _yamlKv(Map<String, Object?> m, String s) {
  final i = s.indexOf(':');
  m[s.substring(0, i).trim()] = _yamlScalar(s.substring(i + 1).trim());
}

Object? _yamlScalar(String v) {
  var t = v.trim();
  if ((t.startsWith('"') && t.endsWith('"')) ||
      (t.startsWith("'") && t.endsWith("'"))) {
    return t.substring(1, t.length - 1);
  }
  if (t == 'true') return true;
  if (t == 'false') return false;
  return int.tryParse(t) ?? t;
}

ProxyNode _clashToNode(Map<String, Object?> m, String? sourceId) {
  String? s(String k) => m[k]?.toString();
  final type = (s('type') ?? '').toLowerCase();
  final wsOpts = (m['ws-opts'] as Map?) ?? const {};
  final grpcOpts = (m['grpc-opts'] as Map?) ?? const {};
  final realityOpts = (m['reality-opts'] as Map?) ?? const {};
  final headers = (wsOpts['headers'] as Map?) ?? const {};
  return ProxyNode(
    protocol: _protocolOf(type == 'ss' ? 'ss' : type),
    name: s('name') ?? '',
    server: s('server') ?? '',
    serverPort: int.tryParse(s('port') ?? '') ?? 0,
    uuid: s('uuid'),
    password: s('password'),
    username: s('username'),
    method: s('cipher'),
    flow: s('flow'),
    network: s('network'),
    tls: m['tls'] == true ||
        type == 'trojan' ||
        type == 'hysteria2' ||
        type == 'tuic' ||
        type == 'anytls',
    sni: s('sni') ?? s('servername'),
    alpn: ((m['alpn'] as List?) ?? const []).map((e) => '$e').toList(),
    fingerprint: s('client-fingerprint'),
    realityPublicKey: realityOpts['public-key']?.toString(),
    realityShortId: realityOpts['short-id']?.toString(),
    path: wsOpts['path']?.toString(),
    host: headers['Host']?.toString() ?? headers['host']?.toString(),
    serviceName: grpcOpts['grpc-service-name']?.toString(),
    insecure: m['skip-cert-verify'] == true,
    extra: {
      if (s('obfs') != null) 'obfs': s('obfs'),
      if (s('obfs-password') != null) 'obfsPassword': s('obfs-password'),
      if (s('congestion-controller') != null)
        'congestionControl': s('congestion-controller'),
      if (s('private-key') != null) 'privateKey': s('private-key'),
      if (s('public-key') != null) 'peerPublicKey': s('public-key'),
      if (s('ip') != null) 'address': s('ip'),
      if (m['alterId'] != null) 'alterId': m['alterId'],
      if (s('plugin') != null) 'plugin': s('plugin'),
    },
    sourceId: sourceId,
  );
}
