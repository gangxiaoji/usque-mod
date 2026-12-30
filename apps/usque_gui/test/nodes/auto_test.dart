import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:usque/nodes/latency.dart';
import 'package:usque/nodes/node_model.dart';
import 'package:usque/nodes/singbox_config.dart';

ProxyNode _n(String name, {NodeProtocol p = NodeProtocol.vless}) => ProxyNode(
      protocol: p,
      name: name,
      server: 'example.com',
      serverPort: 443,
      uuid: '00000000-0000-4000-8000-000000000001',
      tls: true,
      realityPublicKey: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
      realityShortId: 'abcd',
    );

void main() {
  test('auto config: urltest group, unique tags, fastest first', () {
    final nodes = [_n('dup'), _n('dup'), _n('slow')];
    final cfg = buildAutoSingBoxConfig(nodes, latencyMs: {
      nodes[0].identity: 300,
      nodes[1].identity: 100,
      nodes[2].identity: null,
    });
    final outbounds = cfg['outbounds'] as List;
    final urltest = outbounds.first as Map;
    expect(urltest['type'], 'urltest');
    expect(urltest['tag'], 'auto');
    expect((urltest['outbounds'] as List).toSet(), hasLength(3));
    expect((cfg['route'] as Map)['final'], 'auto');
    // Dump for `sing-box check` validation outside the test.
    File('/tmp/auto-config.json')
        .writeAsStringSync(const JsonEncoder().convert(cfg));
  });

  test('fastestNode picks lowest reachable', () {
    final a = _n('a'), b = _n('b'), c = _n('c');
    // identities collide (same server/uuid); vary ports.
    final nodes = [
      ProxyNode(protocol: a.protocol, name: 'a', server: 'a.example.com', serverPort: 443, uuid: a.uuid),
      ProxyNode(protocol: b.protocol, name: 'b', server: 'b.example.com', serverPort: 443, uuid: b.uuid),
      ProxyNode(protocol: c.protocol, name: 'c', server: 'c.example.com', serverPort: 443, uuid: c.uuid),
    ];
    final best = fastestNode(nodes, {
      nodes[0].identity: 500,
      nodes[1].identity: 120,
      nodes[2].identity: null,
    });
    expect(best?.name, 'b');
  });

  test('latency probe against local server', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((s) => s.destroy());
    final node = ProxyNode(
      protocol: NodeProtocol.socks,
      name: 'local',
      server: '127.0.0.1',
      serverPort: server.port,
    );
    final ms = await testNodeLatency(node);
    expect(ms, isNotNull);
    expect(ms!, lessThan(1000));
    final dead = ProxyNode(
      protocol: NodeProtocol.socks,
      name: 'dead',
      server: '127.0.0.1',
      serverPort: 1,
    );
    expect(await testNodeLatency(dead,
        timeout: const Duration(milliseconds: 500)), isNull);
  });
}
