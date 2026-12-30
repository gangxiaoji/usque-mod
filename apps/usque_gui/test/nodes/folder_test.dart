import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:usque/nodes/latency.dart';
import 'package:usque/nodes/node_model.dart';
import 'package:usque/nodes/node_store.dart';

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

  test('old data without folders lands in default folder', () async {
    SharedPreferences.setMockInitialValues({
      'nodes.subscriptions.v1': jsonEncode([
        {
          'id': 'sub-old',
          'name': '旧订阅',
          'url': 'https://example.com/sub',
          'autoUpdateHours': 24,
          'nodeCount': 1,
        }
      ]),
      'nodes.nodes.v1': jsonEncode([
        _node('n1', 'a.example.com', sourceId: 'sub-old').toJson()
      ]),
    });
    final store = NodeStore();
    await store.load();
    expect(store.folders, hasLength(1));
    expect(store.folders.single.isDefault, isTrue);
    expect(store.subscriptions.single.folderId, NodeFolder.defaultId);
    expect(
        store.nodesInGroup(NodeStore.folderGroup(NodeFolder.defaultId)),
        hasLength(1));
  });

  test('folder add/rename/move/sort persists order', () async {
    final store = await _store();
    final a = await store.addFolder('甲');
    final b = await store.addFolder('乙');
    await store.renameFolder(a, '甲改');
    expect(store.folderById(a.id)?.name, '甲改');
    // default, 甲改, 乙 -> move 乙 up twice to front.
    await store.moveFolder(b, -1);
    await store.moveFolder(b, -1);
    expect(store.folders.map((f) => f.id),
        [b.id, NodeFolder.defaultId, a.id]);
    await store.reorderFolders(0, 3);
    expect(store.folders.last.id, b.id);
    final reloaded = NodeStore();
    await reloaded.load();
    expect(reloaded.folders.map((f) => f.id),
        store.folders.map((f) => f.id));
  });

  test('subscription move between folders + folder node scope', () async {
    final store = await _store();
    final folder = await store.addFolder('工作');
    final sub = await store.addSubscription(
        name: 's1', url: 'https://example.com/1');
    store.nodes.addAll([
      _node('in-sub', 'a.example.com', sourceId: sub.id),
      _node('manual', 'b.example.com'),
    ]);
    await store.save();
    expect(store.nodesInGroup(NodeStore.folderGroup(folder.id)), isEmpty);
    await store.moveSubscription(sub, folder.id);
    final inFolder = store.nodesInGroup(NodeStore.folderGroup(folder.id));
    expect(inFolder.map((n) => n.name), ['in-sub']);
    expect(store.groupName(NodeStore.folderGroup(folder.id)), '工作');
  });

  test('delete subscription removes its nodes and selections', () async {
    final store = await _store();
    final sub = await store.addSubscription(
        name: 's1', url: 'https://example.com/1');
    final keep = _node('manual', 'b.example.com');
    final gone = _node('in-sub', 'a.example.com', sourceId: sub.id);
    store.nodes.addAll([gone, keep]);
    store.selectedIdentity = gone.identity;
    store.autoGroup = sub.id;
    store.latencyMs[gone.identity] = 100;
    await store.save();
    await store.deleteSubscription(sub);
    expect(store.subscriptions, isEmpty);
    expect(store.nodes.map((n) => n.name), ['manual']);
    expect(store.selectedIdentity, isNull);
    expect(store.autoGroup, 'all'); // falls back to global auto
    expect(store.latencyMs.containsKey(gone.identity), isFalse);
  });

  test('delete whole folder removes subs+nodes; default protected',
      () async {
    final store = await _store();
    final folder = await store.addFolder('临时');
    final sub = await store.addSubscription(
        name: 's1', url: 'https://example.com/1', folderId: folder.id);
    store.nodes.add(_node('in-sub', 'a.example.com', sourceId: sub.id));
    store.autoGroup = NodeStore.folderGroup(folder.id);
    await store.save();
    expect(await store.deleteFolder(folder), 1);
    expect(store.folders.any((f) => f.id == folder.id), isFalse);
    expect(store.subscriptions, isEmpty);
    expect(store.nodes, isEmpty);
    expect(store.autoGroup, 'all'); // falls back to global auto
    final def = store.folderById(NodeFolder.defaultId)!;
    expect(await store.deleteFolder(def), 0);
    expect(store.folderById(NodeFolder.defaultId), isNotNull);
  });

  test('delete single manual node', () async {
    final store = await _store();
    final n = _node('manual', 'b.example.com');
    store.nodes.add(n);
    await store.save();
    await store.deleteNode(n);
    expect(store.nodes, isEmpty);
  });

  test('edit subscription url then refresh refetches from new url',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) {
      req.response
        ..headers.contentType = ContentType.text
        ..write(
            'vless://00000000-0000-4000-8000-000000000001@new.example.com:443?security=tls#new-node')
        ..close();
    });
    HttpOverrides.global = null; // undo flutter_test HTTP mock
    final store = await _store();
    final sub = await store.addSubscription(
        name: 's1', url: 'https://old.example.com/sub');
    store.nodes.add(_node('old-node', 'old.example.com', sourceId: sub.id));
    await store.save();
    final changed = await store.editSubscription(sub,
        url: 'http://127.0.0.1:${server.port}/sub');
    expect(changed, isTrue);
    final result = await store.refreshSubscription(sub);
    expect(result.nodes.single.name, 'new-node');
    expect(store.nodesInGroup(sub.id).single.server, 'new.example.com');
    // Editing name only does not flag a refetch.
    expect(await store.editSubscription(sub, name: '改名'), isFalse);
    expect(sub.name, '改名');
  });

  test('folder auto fastest only considers nodes inside the folder',
      () async {
    final store = await _store();
    final folder = await store.addFolder('甲');
    final subIn = await store.addSubscription(
        name: 'in', url: 'https://example.com/1', folderId: folder.id);
    final subOut = await store.addSubscription(
        name: 'out', url: 'https://example.com/2');
    final slowIn = _node('slow-in', 'a.example.com', sourceId: subIn.id);
    final fastOut = _node('fast-out', 'b.example.com', sourceId: subOut.id);
    store.nodes.addAll([slowIn, fastOut]);
    await store.save();
    final latency = {slowIn.identity: 500, fastOut.identity: 10};
    final scoped =
        store.nodesInGroup(NodeStore.folderGroup(folder.id));
    expect(fastestNode(scoped, latency)?.name, 'slow-in');
    expect(fastestNode(store.nodesInGroup(subIn.id), latency)?.name,
        'slow-in');
    expect(fastestNode(store.nodesInGroup('all'), latency)?.name,
        'fast-out');
  });
}
