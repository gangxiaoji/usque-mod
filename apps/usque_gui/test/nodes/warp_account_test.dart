import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:usque/nodes/node_model.dart';
import 'package:usque/nodes/singbox_config.dart';
import 'package:usque/nodes/warp_account.dart';

const registered = WarpAccountInfo(
  profileId: 'profile-1',
  profileName: 'Default',
  registered: true,
  licenseLabel: 'WARP+',
  accountType: 'consumer',
  assignedIpv4: '172.16.0.2',
  assignedIpv6: '2606:4700:110::2',
  endpointHost: '162.159.198.2',
  endpointPort: 443,
);

void main() {
  test('registered account becomes a MASQUE node without secrets', () {
    final node = warpAccountNode(registered)!;
    expect(node.protocol, NodeProtocol.masque);
    expect(isWarpAccountNode(node), isTrue);
    expect(node.name, 'WARP（本机账号）');
    expect(node.server, '162.159.198.2');
    expect(node.serverPort, 443);
    expect(node.extra['engine'], 'usque');
    expect(node.extra['serviceProtocol'], 'masque');
    expect(node.extra['profileId'], 'profile-1');
    expect(node.extra['licenseState'], 'WARP+');
    expect(node.extra['address'], '172.16.0.2, 2606:4700:110::2');
    // No credential material is ever carried on the node.
    expect(node.extra.containsKey('privateKey'), isFalse);
    expect(node.password, isNull);
    // Identity is per-account so re-adding dedupes.
    expect(warpAccountNode(registered)!.identity, node.identity);
  });

  test('unregistered account yields no node', () {
    const info = WarpAccountInfo(
      profileId: 'profile-1',
      profileName: 'Default',
      registered: false,
    );
    expect(warpAccountNode(info), isNull);
  });

  test('import edits override name/address/port, invalid port falls back',
      () {
    final node = warpAccountNode(
      registered,
      name: '我的 WARP',
      host: '162.159.193.1',
      port: 2408,
    )!;
    expect(node.name, '我的 WARP');
    expect(node.server, '162.159.193.1');
    expect(node.serverPort, 2408);
    expect(warpAccountNode(registered, port: 70000)!.serverPort, 443);
    expect(warpAccountNode(registered, name: '  ')!.name, 'WARP（本机账号）');
  });

  test('install modes keep MASQUE; obfuscated saves awg params', () {
    final node = warpAccountNode(registered)!;
    final plain = applyAccountInstallMode(node, obfuscated: false);
    expect(plain.protocol, NodeProtocol.masque);
    expect(plain.extra['installMode'], 'plain');
    expect(plain.extra.keys.any((k) => k.startsWith('awg_')), isFalse);

    final obfuscated = applyAccountInstallMode(
      node,
      obfuscated: true,
      random: Random(7),
    );
    expect(obfuscated.protocol, NodeProtocol.masque);
    expect(obfuscated.extra['installMode'], 'obfuscated');
    expect(obfuscated.extra['awg_Jc'], isNotNull);
    expect(obfuscated.extra['awg_H4'], isNotNull);
    expect(isWarpAccountNode(obfuscated), isTrue);
    expect(obfuscated.identity, node.identity);
  });

  test('account node survives JSON round-trip and stays out of auto group',
      () {
    final node = warpAccountNode(registered)!;
    final restored = ProxyNode.fromJson(node.toJson());
    expect(restored.protocol, NodeProtocol.masque);
    expect(isWarpAccountNode(restored), isTrue);

    final other = ProxyNode(
      protocol: NodeProtocol.socks,
      name: 's',
      server: '127.0.0.1',
      serverPort: 1080,
    );
    final config = buildAutoSingBoxConfig([node, other]);
    final outbounds = config['outbounds'] as List<Object?>;
    final tags = [
      for (final o in outbounds) (o as Map)['tag'],
    ];
    // urltest + the socks node + direct; no masque placeholder.
    expect(tags, ['auto', 'node-0', 'direct']);
  });
}
