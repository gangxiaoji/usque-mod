import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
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

  test('first load defaults to global auto (all)', () async {
    final store = await _store();
    expect(store.autoGroup, 'all');
  });

  test('explicit single-node pick is not overridden on reload', () async {
    final store = await _store();
    final node = _node('m', 'm.example.com');
    store.nodes.add(node);
    store.selectedIdentity = node.identity;
    store.autoGroup = null;
    await store.save();
    final reloaded = NodeStore();
    await reloaded.load();
    expect(reloaded.autoGroup, isNull);
    expect(reloaded.selectedIdentity, node.identity);
  });

  test('global auto scope = every node across folders/subs/manual',
      () async {
    final store = await _store();
    final folder = await store.addFolder('工作');
    final subA = await store.addSubscription(
        name: 'a', url: 'https://example.com/a');
    final subB = await store.addSubscription(
        name: 'b', url: 'https://example.com/b', folderId: folder.id);
    store.nodes.addAll([
      _node('a1', 'a1.example.com', sourceId: subA.id),
      _node('b1', 'b1.example.com', sourceId: subB.id),
      _node('manual', 'm.example.com'),
    ]);
    expect(store.nodesInGroup('all'), hasLength(3));
    // Group autos stay scoped and independent of the global one.
    expect(store.nodesInGroup(subA.id), hasLength(1));
    expect(store.nodesInGroup(NodeStore.folderGroup(folder.id)),
        hasLength(1));
    expect(store.nodesInGroup('manual'), hasLength(1));
  });

  test('deleting the selected folder/sub falls back to global auto',
      () async {
    final store = await _store();
    final folder = await store.addFolder('工作');
    final sub = await store.addSubscription(
        name: 'b', url: 'https://example.com/b', folderId: folder.id);
    store.autoGroup = sub.id;
    await store.deleteSubscription(sub);
    expect(store.autoGroup, 'all');
    store.autoGroup = NodeStore.folderGroup(folder.id);
    await store.deleteFolder(folder);
    expect(store.autoGroup, 'all');
  });
}
