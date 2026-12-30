import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:usque/nodes/latency.dart';
import 'package:usque/nodes/node_model.dart';

/// Minimal SOCKS5 server that answers the probe itself with 204
/// (no real upstream), enough to verify the handshake + timing path.
Future<ServerSocket> _fakeSocks() async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((socket) async {
    final buf = <int>[];
    await for (final data in socket) {
      buf.addAll(data);
      if (buf.length >= 3 && buf[0] == 5 && buf[1] == 2) {
        socket.add([5, 0]);
        buf.clear();
      } else if (buf.length >= 5 && buf[0] == 5 && buf[1] == 1) {
        // CONNECT domain form: reply success with 0.0.0.0:0
        socket.add([5, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
        buf.clear();
      } else if (String.fromCharCodes(buf).contains('GET ')) {
        socket.write('HTTP/1.1 204 No Content\r\nContent-Length: 0\r\n\r\n');
        await socket.flush();
        await socket.close();
        break;
      }
    }
  });
  return server;
}

void main() {
  test('real latency via socks5 proxy request', () async {
    final server = await _fakeSocks();
    addTearDown(server.close);
    final node = ProxyNode(
      protocol: NodeProtocol.socks,
      name: 'socks',
      server: '127.0.0.1',
      serverPort: server.port,
    );
    final ms = await testNodeRealLatency(node);
    expect(ms, isNotNull);
    expect(ms!, lessThan(2000));
  });

  test('real latency via http proxy request', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((socket) async {
      await for (final data in socket) {
        if (String.fromCharCodes(data).contains('GET http://')) {
          socket
              .write('HTTP/1.1 204 No Content\r\nContent-Length: 0\r\n\r\n');
          await socket.flush();
          await socket.close();
          break;
        }
      }
    });
    final node = ProxyNode(
      protocol: NodeProtocol.http,
      name: 'http',
      server: '127.0.0.1',
      serverPort: server.port,
    );
    expect(await testNodeRealLatency(node), isNotNull);
  });

  test('real latency for vless needs bridge probe, else null', () async {
    final node = ProxyNode(
      protocol: NodeProtocol.vless,
      name: 'v',
      server: '127.0.0.1',
      serverPort: 443,
      uuid: '00000000-0000-4000-8000-000000000001',
    );
    expect(await testNodeRealLatency(node), isNull);
    expect(
        await testNodeRealLatency(node,
            bridgeProbe: (_) async => 123),
        123);
  });

  test('fastest prefers real latency over tcp', () {
    ProxyNode n(String name, String server) => ProxyNode(
        protocol: NodeProtocol.vless,
        name: name,
        server: server,
        serverPort: 443,
        uuid: '00000000-0000-4000-8000-000000000001');
    final tcpFast = n('tcp-fast', 'a.example.com');
    final realMeasured = n('real', 'b.example.com');
    final best = fastestNodePreferReal(
      [tcpFast, realMeasured],
      {tcpFast.identity: 10, realMeasured.identity: 900},
      {realMeasured.identity: 800},
    );
    expect(best?.name, 'real');
    // Among real-measured nodes the lower real value wins.
    final best2 = fastestNodePreferReal(
      [tcpFast, realMeasured],
      {tcpFast.identity: 10, realMeasured.identity: 900},
      {tcpFast.identity: 300, realMeasured.identity: 800},
    );
    expect(best2?.name, 'tcp-fast');
  });
}
