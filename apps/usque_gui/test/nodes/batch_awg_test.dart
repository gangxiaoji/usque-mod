import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:usque/nodes/node_model.dart';
import 'package:usque/nodes/node_store.dart';
import 'package:usque/nodes/singbox_config.dart';
import 'package:usque/nodes/subscription_parser.dart';

ProxyNode _node(String name, String server, {String? sourceId}) => ProxyNode(
      protocol: NodeProtocol.vless,
      name: name,
      server: server,
      serverPort: 443,
      uuid: '00000000-0000-4000-8000-000000000001',
      sourceId: sourceId,
    );

Future<NodeStore> _store() async {
  SharedPreferences.setMockInitialValues({});
  final store = NodeStore();
  await store.load();
  return store;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('dedupe by identity keeps one', () async {
    final store = await _store();
    store.nodes.addAll([
      _node('a', 'x.example.com'),
      _node('a-copy', 'x.example.com'),
      _node('b', 'y.example.com'),
    ]);
    await store.save();
    expect(await store.dedupeNodes(), 1);
    expect(store.nodes, hasLength(2));
    expect(await store.dedupeNodes(), 0);
  });

  test('delete invalid only removes tested-failed nodes', () async {
    final store = await _store();
    final dead = _node('dead', 'a.example.com');
    final alive = _node('alive', 'b.example.com');
    final untested = _node('untested', 'c.example.com');
    final realDead = _node('real-dead', 'd.example.com');
    store.nodes.addAll([dead, alive, untested, realDead]);
    store.latencyMs[dead.identity] = null;
    store.latencyMs[alive.identity] = 100;
    store.realLatencyMs[realDead.identity] = null;
    await store.save();
    expect(store.invalidNodes().map((n) => n.name),
        containsAll(['dead', 'real-dead']));
    expect(await store.deleteInvalidNodes(), 2);
    expect(store.nodes.map((n) => n.name), containsAll(['alive', 'untested']));
  });

  test('multi-select move pins nodes to folder; batch delete', () async {
    final store = await _store();
    final folder = await store.addFolder('收藏');
    final a = _node('a', 'x.example.com');
    final b = _node('b', 'y.example.com');
    store.nodes.addAll([a, b]);
    await store.save();
    await store.moveNodesToFolder({a.identity}, folder.id);
    expect(
        store
            .nodesInGroup(NodeStore.folderGroup(folder.id))
            .map((n) => n.name),
        ['a']);
    expect(await store.deleteNodes({a.identity, b.identity}), 2);
    expect(store.nodes, isEmpty);
  });

  test('delete all nodes keeps subscriptions and folders', () async {
    final store = await _store();
    final sub = await store.addSubscription(
        name: 's', url: 'https://example.com/sub');
    store.nodes.add(_node('a', 'x.example.com', sourceId: sub.id));
    sub.nodeCount = 1;
    store.autoGroup = 'all';
    await store.save();
    expect(await store.deleteAllNodes(), 1);
    expect(store.nodes, isEmpty);
    expect(store.subscriptions, hasLength(1));
    expect(store.subscriptions.single.nodeCount, 0);
    expect(store.autoGroup, 'all'); // falls back to global auto
  });

  test('refresh all subscriptions counts ok/failed', () async {
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) {
      req.response
        ..write(
            'vless://00000000-0000-4000-8000-000000000001@a.example.com:443?security=tls#n1')
        ..close();
    });
    final store = await _store();
    await store.addSubscription(
        name: 'good', url: 'http://127.0.0.1:${server.port}/sub');
    await store.addSubscription(
        name: 'bad', url: 'http://127.0.0.1:1/sub');
    final (ok, failed) = await store.refreshAllSubscriptions();
    expect(ok, 1);
    expect(failed, 1);
    expect(store.nodes, hasLength(1));
  });

  test('awg/amneziawg links import with obfs params', () {
    const link =
        'awg://cHJpdmF0ZWtleQ%3D%3D@awg.example.com:51820?publicKey=cHVibGlja2V5&address=10.8.0.2/32&jc=4&jmin=40&jmax=70&s1=15&s2=20&h1=1&h2=2&h3=3&h4=4#AWG节点';
    final result = parseSubscriptionText(link);
    expect(result.nodes, hasLength(1));
    final node = result.nodes.single;
    expect(node.protocol, NodeProtocol.amneziawg);
    expect(node.name, 'AWG节点');
    expect(node.server, 'awg.example.com');
    expect(node.extra['awg_JC'], '4');
    expect(node.extra['awg_H4'], '4');
    final outbound = nodeToSingBoxOutbound(node);
    expect(outbound['type'], 'wireguard');
    expect((outbound['peers'] as List).single['public_key'], 'cHVibGlja2V5');
    // amneziawg:// scheme too.
    expect(
        parseSubscriptionText(link.replaceFirst('awg://', 'amneziawg://'))
            .nodes
            .single
            .protocol,
        NodeProtocol.amneziawg);
  });
}
