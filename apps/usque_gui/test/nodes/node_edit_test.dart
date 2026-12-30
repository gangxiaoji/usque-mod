import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:usque/nodes/node_edit.dart';
import 'package:usque/nodes/node_model.dart';
import 'package:usque/nodes/node_store.dart';

ProxyNode _vless({String? sourceId}) => ProxyNode(
  protocol: NodeProtocol.vless,
  name: 'node-a',
  server: 'a.example.com',
  serverPort: 443,
  uuid: '00000000-0000-4000-8000-000000000001',
  sourceId: sourceId,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('manual node edit replaces in place with all fields', () {
    final original = _vless();
    final nodes = [original];
    final edited = buildEditedNode(
      original,
      protocol: NodeProtocol.trojan,
      name: 'renamed',
      server: 'b.example.com',
      port: 8443,
      password: 'secret',
      sni: 'b.example.com',
      tls: true,
    );
    expect(validateEditedNode(edited), isEmpty);
    applyNodeEdit(nodes, original, edited);
    expect(nodes, hasLength(1));
    expect(nodes.single.name, 'renamed');
    expect(nodes.single.protocol, NodeProtocol.trojan);
    expect(nodes.single.serverPort, 8443);
    expect(nodes.single.sourceId, isNull);
  });

  test(
    'subscription node edit saves manual copy, original untouched',
    () async {
      final original = _vless(sourceId: 'sub-1');
      final nodes = [original];
      final edited = buildEditedNode(
        original,
        protocol: NodeProtocol.vless,
        name: 'node-a 改',
        server: 'a.example.com',
        port: 2053,
        uuid: original.uuid,
        copyId: 'test-copy',
      );
      applyNodeEdit(nodes, original, edited);
      expect(nodes, hasLength(2));
      expect(nodes.first.serverPort, 443); // original unchanged
      expect(nodes.first.sourceId, 'sub-1');
      final copy = nodes.last;
      expect(copy.sourceId, isNull);
      expect(copy.serverPort, 2053);
      expect(copy.extra['copiedFromSubscription'], 'sub-1');
      expect(copy.identity, isNot(original.identity));

      // Copy survives persistence as a manual node.
      SharedPreferences.setMockInitialValues({});
      final store = NodeStore();
      await store.load();
      store.nodes.addAll(nodes);
      await store.save();
      final reloaded = NodeStore();
      await reloaded.load();
      expect(reloaded.nodes.where((n) => n.sourceId == null), hasLength(1));
      expect(reloaded.nodesInGroup('manual').single.name, 'node-a 改');
    },
  );

  test('validation: required fields and port range', () {
    final bad = buildEditedNode(
      _vless(),
      protocol: NodeProtocol.vless,
      name: ' ',
      server: '',
      port: 70000,
      uuid: '',
    );
    final errors = validateEditedNode(bad);
    expect(errors, contains('名称不能为空'));
    expect(errors, contains('服务器地址不能为空'));
    expect(errors, contains('端口必须在 1-65535 之间'));
    expect(errors, contains('UUID 不能为空'));

    final wgBad = ProxyNode(
      protocol: NodeProtocol.amneziawg,
      name: 'warp',
      server: 'engage.cloudflareclient.com',
      serverPort: 2408,
    );
    expect(validateEditedNode(wgBad), containsAll(['私钥不能为空', '对端公钥不能为空']));
  });

  test('WARP node edit updates keys and obfuscation params', () {
    final warp = ProxyNode(
      protocol: NodeProtocol.amneziawg,
      name: 'WARP',
      server: 'engage.cloudflareclient.com',
      serverPort: 2408,
      extra: const {'privateKey': 'AAA=', 'peerPublicKey': 'BBB=', 'awg_Jc': 5},
    );
    final edited = buildEditedNode(
      warp,
      protocol: NodeProtocol.amneziawg,
      name: 'WARP 改',
      server: '162.159.192.1',
      port: 4500,
      extraUpdates: const {
        'privateKey': 'CCC=',
        'peerPublicKey': 'DDD=',
        'awg_Jc': 9,
        'awg_S3': 12,
      },
    );
    expect(validateEditedNode(edited), isEmpty);
    expect(edited.extra['privateKey'], 'CCC=');
    expect(edited.extra['awg_Jc'], 9);
    expect(edited.extra['awg_S3'], 12);
  });
}
