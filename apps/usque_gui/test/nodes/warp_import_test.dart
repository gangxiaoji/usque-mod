import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:usque/nodes/node_model.dart';
import 'package:usque/nodes/node_store.dart';
import 'package:usque/nodes/singbox_config.dart';
import 'package:usque/nodes/subscription_parser.dart';
import 'package:usque/nodes/warp_config.dart';
import 'package:usque/nodes/zip_text.dart';

const _wgcfConf = '''
[Interface]
PrivateKey = cHJpdmF0ZS1rZXktZXhhbXBsZS1mb3ItdGVzdHMtb25seQ==
Address = 172.16.0.2/32, 2606:4700:110:abcd::2/128
DNS = 1.1.1.1, 1.0.0.1
MTU = 1280
[Peer]
PublicKey = bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo=
AllowedIPs = 0.0.0.0/0, ::/0
Endpoint = engage.cloudflareclient.com:2408
PersistentKeepalive = 25
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('parses wgcf WARP conf (keys/address/dns/mtu/endpoint)', () {
    final n = parseWarpConfig(_wgcfConf, fallbackName: 'wgcf-profile')!;
    expect(n.protocol, NodeProtocol.wireguard);
    expect(n.name, 'wgcf-profile');
    expect(n.server, 'engage.cloudflareclient.com');
    expect(n.serverPort, 2408);
    expect(n.extra['privateKey'], contains('cHJpdmF0ZS'));
    expect(n.extra['peerPublicKey'], startsWith('bmXOC'));
    expect(n.extra['address'], contains('172.16.0.2/32'));
    expect(n.extra['dns'], '1.1.1.1, 1.0.0.1');
    expect(n.extra['mtu'], 1280);
    expect(n.extra['allowedIps'], '0.0.0.0/0, ::/0');
    expect(looksLikeWarpConfig(_wgcfConf), isTrue);
    // Subscription entry point also recognises a bare conf.
    expect(parseSubscriptionText(_wgcfConf).nodes, hasLength(1));
  });

  test('parses IPv6 endpoint and AWG params from conf', () {
    final n = parseWarpConfig('''
[Interface]
PrivateKey = AAA=
Address = 10.0.0.2/32
Jc = 5
Jmin = 50
Jmax = 1000
S1 = 20
S2 = 30
H1 = 111
H2 = 222
H3 = 333
H4 = 444
S3 = 12
S4 = 18
[Peer]
PublicKey = BBB=
Endpoint = [2606:4700:d0::a29f:c001]:2408
''')!;
    expect(n.server, '2606:4700:d0::a29f:c001');
    expect(n.serverPort, 2408);
    expect(n.protocol, NodeProtocol.amneziawg);
    expect(n.extra['awg_Jc'], 5);
    expect(n.extra['awg_H4'], 444);
    expect(n.extra['awg_S3'], 12);
    expect(n.extra['awg_S4'], 18);
  });

  test('parses JSON WARP forms (flat and interface/peer)', () {
    final flat = parseWarpConfig(
      jsonEncode({
        'name': 'my-warp',
        'private_key': 'AAA=',
        'peer_public_key': 'BBB=',
        'endpoint': '162.159.192.1:2408',
        'address': ['172.16.0.2/32'],
        'dns': '1.1.1.1',
        'mtu': 1280,
        'reserved': [1, 2, 3],
      }),
    )!;
    expect(flat.name, 'my-warp');
    expect(flat.server, '162.159.192.1');
    expect(flat.extra['reserved'], '1, 2, 3');

    final nested = parseWarpConfig(
      jsonEncode({
        'interface': {
          'privateKey': 'AAA=',
          'address': '172.16.0.2/32',
          'dns': ['1.1.1.1'],
        },
        'peers': [
          {
            'publicKey': 'BBB=',
            'endpoint': 'engage.cloudflareclient.com:4500',
            'allowedIPs': ['0.0.0.0/0'],
          },
        ],
      }),
    )!;
    expect(nested.serverPort, 4500);
    expect(nested.extra['allowedIps'], '0.0.0.0/0');
    expect(looksLikeWarpConfig('{"foo": 1}'), isFalse);
    expect(parseWarpConfig('not a config'), isNull);
  });

  test('import edits: protocol/name/address/port, invalid port ignored', () {
    final parsed = parseWarpConfig(_wgcfConf)!;
    final edited = editWarpNode(
      parsed,
      name: ' 小诸葛WARP ',
      host: '162.159.193.10',
      port: 4500,
      serviceProtocol: WarpServiceProtocol.wireguard,
    );
    expect(edited.name, '小诸葛WARP');
    expect(edited.server, '162.159.193.10');
    expect(edited.serverPort, 4500);
    expect(edited.extra['serviceProtocol'], 'wireguard');
    expect(editWarpNode(parsed, port: 99999).serverPort, 2408);
    expect(WarpServiceProtocol.masque.supported, isFalse);
  });

  test('obfuscated install auto-fills AWG params and persists', () async {
    final parsed = parseWarpConfig(_wgcfConf)!;
    final obfuscated = applyInstallMode(
      parsed,
      obfuscated: true,
      random: Random(42),
    );
    expect(obfuscated.protocol, NodeProtocol.amneziawg);
    expect(obfuscated.extra['installMode'], 'obfuscated');
    for (final k in awgParamKeys) {
      expect(obfuscated.extra[k], isA<int>(), reason: k);
    }
    final e = obfuscated.extra;
    expect(e['awg_Jmin'] as int, lessThan(e['awg_Jmax'] as int));
    expect((e['awg_S1'] as int) + 56, isNot(e['awg_S2']));
    final headers = [e['awg_H1'], e['awg_H2'], e['awg_H3'], e['awg_H4']];
    expect(headers.toSet(), hasLength(4));
    expect(headers.every((h) => (h as int) > 4), isTrue);

    // Saved through the store and read back intact.
    SharedPreferences.setMockInitialValues({});
    final store = NodeStore();
    await store.load();
    store.nodes.add(obfuscated);
    await store.save();
    final reloaded = NodeStore();
    await reloaded.load();
    expect(reloaded.nodes.single.protocol, NodeProtocol.amneziawg);
    expect(reloaded.nodes.single.extra['awg_Jc'], e['awg_Jc']);

    // Endpoint config carries the node through as wireguard.
    final outbound = nodeToSingBoxOutbound(reloaded.nodes.single);
    expect(outbound['type'], 'wireguard');
    final peer = (outbound['peers'] as List).single as Map;
    expect(peer['allowed_ips'], ['0.0.0.0/0', '::/0']);
  });

  test('plain install strips obfuscation; existing params kept if chosen', () {
    final awgConf = parseWarpConfig(
      _wgcfConf.replaceFirst('[Peer]', 'Jc = 7\n[Peer]'),
    )!;
    expect(awgConf.extra['awg_Jc'], 7);
    final kept = applyInstallMode(awgConf, obfuscated: true, random: Random(1));
    expect(kept.extra['awg_Jc'], 7); // from file, not regenerated
    expect(kept.extra['awg_H1'], isA<int>()); // missing ones filled
    final plain = applyInstallMode(awgConf, obfuscated: false);
    expect(plain.protocol, NodeProtocol.wireguard);
    expect(plain.extra.keys.where((k) => k.startsWith('awg_')), isEmpty);
    expect(plain.extra['installMode'], 'plain');
  });

  test('generated obfuscation ranges hold over many samples', () {
    for (var seed = 0; seed < 50; seed++) {
      final g = generateAwgObfuscation(Random(seed));
      expect(g['awg_Jc'] as int, inInclusiveRange(4, 12));
      expect(g['awg_Jmin'] as int, lessThan(g['awg_Jmax'] as int));
      expect((g['awg_S1'] as int) + 56, isNot(g['awg_S2']));
    }
  });

  test('zip text extraction (stored + deflate entries)', () {
    final confBytes = utf8.encode(_wgcfConf);
    final deflated = ZLibEncoder(raw: true).convert(confBytes);
    final zip = _buildZip([
      ('warp.conf', confBytes, 0),
      ('sub/warp2.conf', deflated, 8),
    ]);
    final entries = unzipTextEntries(zip);
    expect(entries.keys, containsAll(['warp.conf', 'sub/warp2.conf']));
    expect(parseWarpConfig(entries['sub/warp2.conf']!), isNotNull);
  });
}

List<int> _u16(int v) => [v & 0xff, (v >> 8) & 0xff];
List<int> _u32(int v) => [
  v & 0xff,
  (v >> 8) & 0xff,
  (v >> 16) & 0xff,
  (v >> 24) & 0xff,
];

List<int> _buildZip(List<(String, List<int>, int)> files) {
  final body = <int>[];
  final centrals = <int>[];
  for (final (name, payload, method) in files) {
    final nameBytes = utf8.encode(name);
    final localOffset = body.length;
    body.addAll([
      ..._u32(0x04034b50),
      ..._u16(20),
      ..._u16(0),
      ..._u16(method),
      ..._u16(0),
      ..._u16(0),
      ..._u32(0),
      ..._u32(payload.length),
      ..._u32(payload.length),
      ..._u16(nameBytes.length),
      ..._u16(0),
      ...nameBytes,
      ...payload,
    ]);
    centrals.addAll([
      ..._u32(0x02014b50),
      ..._u16(20),
      ..._u16(20),
      ..._u16(0),
      ..._u16(method),
      ..._u16(0),
      ..._u16(0),
      ..._u32(0),
      ..._u32(payload.length),
      ..._u32(payload.length),
      ..._u16(nameBytes.length),
      ..._u16(0),
      ..._u16(0),
      ..._u16(0),
      ..._u16(0),
      ..._u32(0),
      ..._u32(localOffset),
      ...nameBytes,
    ]);
  }
  final cdOffset = body.length;
  return [
    ...body,
    ...centrals,
    ..._u32(0x06054b50),
    ..._u16(0),
    ..._u16(0),
    ..._u16(files.length),
    ..._u16(files.length),
    ..._u32(centrals.length),
    ..._u32(cdOffset),
    ..._u16(0),
  ];
}
