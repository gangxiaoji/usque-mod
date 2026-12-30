import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:usque/nodes/node_model.dart';
import 'package:usque/nodes/node_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('interval choices and labels', () {
    expect(NodeSubscription.autoUpdateChoices, [0, 1, 6, 12, 24, 168]);
    expect(NodeSubscription.autoUpdateLabel(0), '关闭');
    expect(NodeSubscription.autoUpdateLabel(1), '每小时');
    expect(NodeSubscription.autoUpdateLabel(168), '每周');
  });

  test('due logic: off never due, never-updated due, interval respected', () {
    const t0 = 1000000000000;
    NodeSubscription sub(int hours, int? last) => NodeSubscription(
          id: 's',
          name: 's',
          url: 'https://example.com/sub',
          autoUpdateHours: hours,
          lastUpdatedMs: last,
        );
    expect(sub(0, null).dueAt(t0), isFalse);
    expect(sub(0, t0 - 999999999).dueAt(t0), isFalse);
    expect(sub(0, t0).nextUpdateMs, isNull);
    expect(sub(24, null).dueAt(t0), isTrue);
    expect(sub(1, t0).dueAt(t0 + 59 * 60 * 1000), isFalse);
    expect(sub(1, t0).dueAt(t0 + 60 * 60 * 1000), isTrue);
    expect(sub(6, t0).nextUpdateMs, t0 + 6 * 3600 * 1000);
    expect(sub(168, t0).dueAt(t0 + 167 * 3600 * 1000), isFalse);
    expect(sub(168, t0).dueAt(t0 + 168 * 3600 * 1000), isTrue);
  });

  test('global default applies to new subs and persists', () async {
    SharedPreferences.setMockInitialValues({});
    final store = NodeStore();
    await store.load();
    expect(store.defaultAutoUpdateHours, 24);
    await store.setDefaultAutoUpdateHours(6);
    final a = await store.addSubscription(
      name: 'a',
      url: 'https://example.com/a',
    );
    expect(a.autoUpdateHours, 6);
    final b = await store.addSubscription(
      name: 'b',
      url: 'https://example.com/b',
      autoUpdateHours: 0,
    );
    expect(b.autoUpdateHours, 0);

    final store2 = NodeStore();
    await store2.load();
    expect(store2.defaultAutoUpdateHours, 6);
    expect(
      store2.subscriptions.firstWhere((s) => s.name == 'a').autoUpdateHours,
      6,
    );
  });

  test('edit subscription changes interval and persists', () async {
    SharedPreferences.setMockInitialValues({});
    final store = NodeStore();
    await store.load();
    final sub = await store.addSubscription(
      name: 'a',
      url: 'https://example.com/a',
    );
    await store.editSubscription(sub, autoUpdateHours: 12);
    expect(sub.autoUpdateHours, 12);
    final store2 = NodeStore();
    await store2.load();
    expect(
      store2.subscriptions.firstWhere((s) => s.id == sub.id).autoUpdateHours,
      12,
    );
  });
}
