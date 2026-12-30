import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:usque/nodes/node_model.dart';
import 'package:usque/nodes/node_store.dart';

ProxyNode node(String name, {String? sourceId}) => ProxyNode(
      protocol: NodeProtocol.vless,
      name: name,
      server: '$name.example.com',
      serverPort: 443,
      uuid: 'uuid-$name',
      sourceId: sourceId,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const t0 = 1000000000000;

  test('interval choices and labels', () {
    expect(NodeFolder.latencyChoices, [0, 15, 30, 60, 360, 1440]);
    expect(NodeFolder.latencyLabel(0), '关闭');
    expect(NodeFolder.latencyLabel(15), '每15分钟');
    expect(NodeFolder.latencyLabel(1440), '每天');
    expect(FolderLatencyKind.both.label, '两者');
  });

  test('folder due logic: off never, never-tested due, interval held', () {
    final f = NodeFolder(id: 'f', name: 'f');
    expect(f.latencyDueAt(0, t0), isFalse);
    expect(f.nextLatencyMs(0), isNull);
    expect(f.latencyDueAt(15, t0), isTrue);
    expect(f.nextLatencyMs(15), isNull);
    f.lastLatencyTestMs = t0;
    expect(f.latencyDueAt(15, t0 + 14 * 60 * 1000), isFalse);
    expect(f.latencyDueAt(15, t0 + 15 * 60 * 1000), isTrue);
    expect(f.nextLatencyMs(30), t0 + 30 * 60 * 1000);
  });

  test('global default, folder override, due folders, persistence',
      () async {
    SharedPreferences.setMockInitialValues({});
    final store = NodeStore();
    await store.load();
    expect(store.defaultFolderLatencyMinutes, 0);
    expect(store.dueLatencyFolders(t0), isEmpty);

    await store.setDefaultFolderLatency(
        minutes: 30, kind: FolderLatencyKind.both);
    final a = await store.addFolder('a');
    final b = await store.addFolder('b');
    // Both follow the global default: never tested => due.
    expect(store.folderLatencyMinutes(a), 30);
    expect(store.folderLatencyKind(a), FolderLatencyKind.both);
    expect(store.dueLatencyFolders(t0).map((f) => f.id),
        containsAll([a.id, b.id, NodeFolder.defaultId]));

    // Folder override beats global; explicit off never due.
    await store.setFolderLatencySchedule(b, minutes: 0, kind: null);
    expect(store.dueLatencyFolders(t0).map((f) => f.id),
        isNot(contains(b.id)));
    await store.markFolderLatencyTested(a, t0);
    expect(store.dueLatencyFolders(t0 + 29 * 60 * 1000).map((f) => f.id),
        isNot(contains(a.id)));
    expect(store.dueLatencyFolders(t0 + 30 * 60 * 1000).map((f) => f.id),
        contains(a.id));

    final store2 = NodeStore();
    await store2.load();
    expect(store2.defaultFolderLatencyMinutes, 30);
    expect(store2.defaultFolderLatencyKind, FolderLatencyKind.both);
    expect(store2.folderById(b.id)!.latencyIntervalMinutes, 0);
    expect(store2.folderById(a.id)!.lastLatencyTestMs, t0);
  });

  test('folder scope: only that folder nodes are in the run list',
      () async {
    SharedPreferences.setMockInitialValues({});
    final store = NodeStore();
    await store.load();
    final folder = await store.addFolder('f');
    final sub = await store.addSubscription(
        name: 's', url: 'https://example.com/s', folderId: folder.id);
    final other = await store.addSubscription(
        name: 'o', url: 'https://example.com/o');
    store.nodes = [
      node('in', sourceId: sub.id),
      node('out', sourceId: other.id),
      node('manual'),
    ];
    final scoped = store.nodesInGroup(NodeStore.folderGroup(folder.id));
    expect(scoped.map((n) => n.name), ['in']);
  });

  test('per-node override beats folder, survives refresh by identity',
      () async {
    SharedPreferences.setMockInitialValues({});
    final store = NodeStore();
    await store.load();
    await store.setDefaultFolderLatency(minutes: 60);
    final folder = await store.addFolder('f');
    await store.setFolderLatencySchedule(folder,
        minutes: 30, kind: FolderLatencyKind.tcp);
    final sub = await store.addSubscription(
        name: 's', url: 'https://example.com/s', folderId: folder.id);
    final n = node('n', sourceId: sub.id);
    store.nodes = [n];
    // No own entry: follows folder, not individually due.
    expect(store.nodeLatencyMinutes(n), 30);
    expect(store.dueLatencyNodes(t0), isEmpty);

    await store.setNodeLatencySchedule(n,
        minutes: 15, kind: FolderLatencyKind.real);
    expect(store.nodeLatencyMinutes(n), 15);
    expect(store.nodeLatencyKind(n), FolderLatencyKind.real);
    expect(store.dueLatencyNodes(t0).map((e) => e.name), ['n']);
    await store.markNodeLatencyTested(n, t0);
    expect(store.dueLatencyNodes(t0 + 14 * 60 * 1000), isEmpty);
    expect(store.dueLatencyNodes(t0 + 15 * 60 * 1000), hasLength(1));

    // Subscription refresh replaces node objects; identity-keyed
    // schedule still applies to the fresh object.
    store.nodes = [node('n', sourceId: sub.id)];
    expect(store.nodeLatencyMinutes(store.nodes.single), 15);
    expect(store.dueLatencyNodes(t0 + 15 * 60 * 1000), hasLength(1));

    // Explicit off beats folder; clearing returns to folder.
    await store.setNodeLatencySchedule(store.nodes.single,
        minutes: 0, kind: null);
    expect(store.dueLatencyNodes(t0 + 999 * 60 * 1000), isEmpty);
    await store.setNodeLatencySchedule(store.nodes.single,
        minutes: null, kind: null);
    expect(store.nodeLatencySchedules, isEmpty);
    expect(store.nodeLatencyMinutes(store.nodes.single), 30);

    // Persistence across reload.
    await store.setNodeLatencySchedule(store.nodes.single,
        minutes: 360, kind: FolderLatencyKind.both);
    final store2 = NodeStore();
    await store2.load();
    expect(store2.nodeLatencyMinutes(store2.nodes.single), 360);
    expect(store2.nodeLatencyKind(store2.nodes.single),
        FolderLatencyKind.both);
  });
}
