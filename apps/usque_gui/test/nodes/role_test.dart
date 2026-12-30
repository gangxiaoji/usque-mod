import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:usque/nodes/node_model.dart';
import 'package:usque/nodes/singbox_config.dart';

void main() {
  test('role round-trips through json, defaults to direct', () {
    final n = ProxyNode(
      protocol: NodeProtocol.vless,
      name: 'n1',
      server: 'example.com',
      serverPort: 443,
      uuid: '00000000-0000-4000-8000-000000000001',
      role: NodeRole.helper,
    );
    expect(ProxyNode.fromJson(n.toJson()).role, NodeRole.helper);
    final legacy = n.toJson()..remove('role');
    expect(ProxyNode.fromJson(legacy).role, NodeRole.direct);
  });

  test('bridge config: mixed inbound on bridge port, no tun', () {
    final n = ProxyNode(
      protocol: NodeProtocol.shadowsocks,
      name: 'ss1',
      server: 'example.com',
      serverPort: 8388,
      method: 'aes-256-gcm',
      password: 'secret',
    );
    final cfg = jsonDecode(buildNodeBridgeConfigJson(n)) as Map;
    final inbounds = cfg['inbounds'] as List;
    expect(inbounds, hasLength(1));
    expect(inbounds.single['type'], 'mixed');
    expect(inbounds.single['listen'], '127.0.0.1');
    expect(inbounds.single['listen_port'], nodeBridgePort);
    expect((cfg['route'] as Map)['final'], 'ss1');
  });
}
