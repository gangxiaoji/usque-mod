/// Standalone parser/config tests: `dart test/nodes/parser_test_main.dart`
/// Also wrapped by parser_test.dart for flutter test.
library;

import 'dart:convert';
import 'dart:io';

import '../../lib/nodes/node_model.dart';
import '../../lib/nodes/singbox_config.dart';
import '../../lib/nodes/subscription_parser.dart';

int _pass = 0, _fail = 0;
void check(String name, bool ok, [Object? detail]) {
  if (ok) {
    _pass++;
    print('PASS $name');
  } else {
    _fail++;
    print('FAIL $name ${detail ?? ''}');
  }
}

void main() {
  // v2rayNG plain links (synthetic credentials only)
  const links = '''
vless://11111111-2222-3333-4444-555555555555@example.com:443?security=reality&pbk=TESTPUBKEY&sid=abcd&fp=chrome&sni=www.microsoft.com&type=tcp&flow=xtls-rprx-vision#RealityNode
trojan://testpass@example.org:443?sni=example.org#TrojanNode
ss://YWVzLTI1Ni1nY206dGVzdHBhc3M=@example.net:8388#SSNode
hysteria2://testpass@example.com:8443?sni=example.com&obfs=salamander&obfs-password=obfspass#Hy2
tuic://11111111-2222-3333-4444-555555555555:testpass@example.com:443?congestion_control=bbr&sni=example.com#Tuic
anytls://testpass@example.com:443?sni=example.com#AnyTLS
socks5://user:pass@example.com:1080#Socks
''';
  var r = parseSubscriptionText(links);
  check('plain links count', r.nodes.length == 7, r.nodes.length);
  final reality = r.nodes.first;
  check('reality fields',
      reality.realityPublicKey == 'TESTPUBKEY' && reality.flow == 'xtls-rprx-vision');
  check('ss decode', r.nodes[2].method == 'aes-256-gcm' && r.nodes[2].password == 'testpass');

  // base64 whole subscription
  final b64 = base64.encode(utf8.encode(links));
  r = parseSubscriptionText(b64);
  check('base64 subscription', r.nodes.length == 7, r.nodes.length);

  // vmess base64 json
  final vmessJson = base64.encode(utf8.encode(jsonEncode({
    'v': '2', 'ps': 'VmessNode', 'add': 'example.com', 'port': '443',
    'id': '11111111-2222-3333-4444-555555555555', 'aid': '0',
    'net': 'ws', 'host': 'example.com', 'path': '/ws', 'tls': 'tls',
    'sni': 'example.com',
  })));
  final vm = parseShareLink('vmess://$vmessJson');
  check('vmess parse', vm != null && vm.network == 'ws' && vm.tls);

  // sing-box JSON
  r = parseSubscriptionText(jsonEncode({
    'outbounds': [
      {'type': 'vless', 'tag': 'SB-Vless', 'server': 'example.com', 'server_port': 443, 'uuid': 'x'},
      {'type': 'direct', 'tag': 'direct'},
      {'type': 'selector', 'tag': 'auto', 'outbounds': ['SB-Vless']},
    ],
    'endpoints': [
      {'type': 'wireguard', 'tag': 'SB-WG', 'address': ['172.16.0.2/32']},
    ],
  }));
  check('sing-box json', r.nodes.length == 2 && r.nodes.first.rawOutbound != null);

  // Clash YAML
  const clash = '''
proxies:
  - name: ClashVless
    type: vless
    server: example.com
    port: 443
    uuid: 11111111-2222-3333-4444-555555555555
    tls: true
    servername: example.com
    network: ws
    ws-opts:
      path: /ws
      headers:
        Host: example.com
  - name: ClashSS
    type: ss
    server: example.net
    port: 8388
    cipher: 2022-blake3-aes-128-gcm
    password: testpass
proxy-groups:
  - name: auto
''';
  r = parseSubscriptionText(clash);
  check('clash yaml', r.nodes.length == 2, '${r.nodes.length} ${r.errors}');
  check('clash ws host', r.nodes.first.host == 'example.com' && r.nodes.first.path == '/ws');

  // config generation
  final cfg = buildSingBoxConfig(reality);
  final out = (cfg['outbounds'] as List).first as Map;
  check('config reality', (out['tls'] as Map)['reality'] != null);
  check('config tun', ((cfg['inbounds'] as List).first as Map)['type'] == 'tun');
  final wg = ProxyNode(
    protocol: NodeProtocol.wireguard, name: 'WG', server: 'example.com',
    serverPort: 51820,
    extra: {'privateKey': 'PRIV', 'peerPublicKey': 'PUB', 'address': '172.16.0.2/32'},
  );
  final wgCfg = buildSingBoxConfig(wg);
  check('wg endpoint', wgCfg.containsKey('endpoints'));
  // every protocol generates an outbound without throwing
  for (final p in NodeProtocol.values) {
    final n = ProxyNode(protocol: p, name: p.name, server: 'example.com',
        serverPort: 443, uuid: 'u', password: 'p', username: 'user',
        method: 'aes-256-gcm', tls: true, sni: 'example.com');
    final o = nodeToSingBoxOutbound(n);
    check('outbound ${p.name}', o['type'] != null);
  }
  // manual node json roundtrip
  final rt = ProxyNode.fromJson(reality.toJson());
  check('json roundtrip', rt.identity == reality.identity);

  print('--- $_pass passed, $_fail failed');
  if (_fail > 0) exit(1);
}
