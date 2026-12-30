import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'node_model.dart';

/// TCP-connect latency probe for one node. Returns milliseconds, or
/// null when unreachable within [timeout]. UDP-based protocols
/// (hysteria2/tuic/wireguard) are probed over TCP to the same port as
/// a reachability approximation, like most clients' "ping" test.
Future<int?> testNodeLatency(
  ProxyNode node, {
  Duration timeout = const Duration(seconds: 3),
}) async {
  final sw = Stopwatch()..start();
  Socket? socket;
  try {
    socket = await Socket.connect(node.server, node.serverPort,
        timeout: timeout);
    sw.stop();
    return sw.elapsedMilliseconds;
  } catch (_) {
    return null;
  } finally {
    socket?.destroy();
  }
}

/// Concurrent latency test over [nodes]. [onProgress] is called after
/// each node finishes with (done, total). Result maps node identity to
/// latency ms (null = unreachable).
Future<Map<String, int?>> testNodesLatency(
  List<ProxyNode> nodes, {
  int concurrency = 32,
  Duration timeout = const Duration(seconds: 3),
  void Function(int done, int total)? onProgress,
}) async {
  final results = <String, int?>{};
  var index = 0;
  var done = 0;
  Future<void> worker() async {
    while (index < nodes.length) {
      final node = nodes[index++];
      results[node.identity] =
          await testNodeLatency(node, timeout: timeout);
      done++;
      onProgress?.call(done, nodes.length);
    }
  }

  final workers = concurrency.clamp(1, nodes.isEmpty ? 1 : nodes.length);
  await Future.wait([for (var i = 0; i < workers; i++) worker()]);
  return results;
}

/// Fastest reachable node by measured latency, or null.
ProxyNode? fastestNode(
    List<ProxyNode> nodes, Map<String, int?> latencyMs) {
  ProxyNode? best;
  int? bestMs;
  for (final n in nodes) {
    final ms = latencyMs[n.identity];
    if (ms != null && (bestMs == null || ms < bestMs)) {
      best = n;
      bestMs = ms;
    }
  }
  return best;
}

enum LatencyKind { tcp, real }

/// Real latency: an actual HTTP request sent *through* the node,
/// timed end to end (proxy handshake + request + response).
/// - socks/http nodes: probed directly from Dart via the proxy.
/// - other protocols (vless/vmess/trojan/ss/hy2/...): Dart cannot
///   speak them, so [bridgeProbe] must run the node in sing-box
///   (local mixed inbound) and request through it; see
///   SingBoxChannel.realLatency. Without a bridge probe they
///   return null (shown as —), never a fake number.
Future<int?> testNodeRealLatency(
  ProxyNode node, {
  Duration timeout = const Duration(seconds: 8),
  String probeHost = 'cp.cloudflare.com',
  int probePort = 80,
  String probePath = '/generate_204',
  Future<int?> Function(ProxyNode node)? bridgeProbe,
}) async {
  try {
    return switch (node.protocol) {
      NodeProtocol.socks => await _socksRealLatency(node,
          timeout: timeout,
          probeHost: probeHost,
          probePort: probePort,
          probePath: probePath),
      NodeProtocol.http => await _httpProxyRealLatency(node,
          timeout: timeout,
          probeHost: probeHost,
          probePort: probePort,
          probePath: probePath),
      // MASQUE account nodes run on the Usque engine; a sing-box
      // bridge probe would measure a direct placeholder, not WARP.
      NodeProtocol.masque => null,
      _ => bridgeProbe == null ? null : await bridgeProbe(node),
    };
  } catch (_) {
    return null;
  }
}

Future<int?> _socksRealLatency(
  ProxyNode node, {
  required Duration timeout,
  required String probeHost,
  required int probePort,
  required String probePath,
}) async {
  final sw = Stopwatch()..start();
  Socket? socket;
  try {
    socket = await Socket.connect(node.server, node.serverPort,
        timeout: timeout);
    final reader = _SocketReader(socket);
    // greeting: version 5, methods [no-auth, user/pass]
    socket.add([5, 2, 0, 2]);
    final greeting = await reader.read(2).timeout(timeout);
    if (greeting[0] != 5) return null;
    if (greeting[1] == 2) {
      final user = (node.username ?? '').codeUnits;
      final pass = (node.password ?? '').codeUnits;
      socket.add([1, user.length, ...user, pass.length, ...pass]);
      final auth = await reader.read(2).timeout(timeout);
      if (auth[1] != 0) return null;
    } else if (greeting[1] != 0) {
      return null;
    }
    final host = probeHost.codeUnits;
    socket.add([
      5, 1, 0, 3, host.length, ...host,
      (probePort >> 8) & 0xff, probePort & 0xff,
    ]);
    final head = await reader.read(4).timeout(timeout);
    if (head[1] != 0) return null;
    final addrLen = switch (head[3]) {
      1 => 4,
      4 => 16,
      3 => (await reader.read(1).timeout(timeout))[0],
      _ => -1,
    };
    if (addrLen < 0) return null;
    await reader.read(addrLen + 2).timeout(timeout);
    socket.write(
        'GET $probePath HTTP/1.1\r\nHost: $probeHost\r\nConnection: close\r\n\r\n');
    final status = await reader.readLine().timeout(timeout);
    sw.stop();
    return status.contains(' 204') || status.contains(' 200')
        ? sw.elapsedMilliseconds
        : null;
  } finally {
    socket?.destroy();
  }
}

Future<int?> _httpProxyRealLatency(
  ProxyNode node, {
  required Duration timeout,
  required String probeHost,
  required int probePort,
  required String probePath,
}) async {
  final sw = Stopwatch()..start();
  Socket? socket;
  try {
    socket = await Socket.connect(node.server, node.serverPort,
        timeout: timeout);
    final reader = _SocketReader(socket);
    final auth = (node.username != null)
        ? 'Proxy-Authorization: Basic '
            '${base64Encode('${node.username}:${node.password ?? ''}'.codeUnits)}\r\n'
        : '';
    socket.write('GET http://$probeHost:$probePort$probePath HTTP/1.1\r\n'
        'Host: $probeHost\r\n$auth'
        'Connection: close\r\n\r\n');
    final status = await reader.readLine().timeout(timeout);
    sw.stop();
    return status.contains(' 204') || status.contains(' 200')
        ? sw.elapsedMilliseconds
        : null;
  } finally {
    socket?.destroy();
  }
}

class _SocketReader {
  _SocketReader(Socket socket) {
    _sub = socket.listen((data) {
      _buffer.addAll(data);
      _pump();
    }, onError: (_) => _pump(), onDone: () {
      _done = true;
      _pump();
    });
  }
  final List<int> _buffer = [];
  final List<({int count, Completer<List<int>> completer})> _waiters = [];
  late final StreamSubscription<List<int>> _sub;
  bool _done = false;

  void _pump() {
    while (_waiters.isNotEmpty) {
      final w = _waiters.first;
      if (_buffer.length >= w.count) {
        _waiters.removeAt(0);
        final out = _buffer.sublist(0, w.count);
        _buffer.removeRange(0, w.count);
        w.completer.complete(out);
      } else if (_done) {
        _waiters.removeAt(0);
        w.completer.completeError(StateError('socket closed'));
      } else {
        break;
      }
    }
  }

  Future<List<int>> read(int count) {
    final completer = Completer<List<int>>();
    _waiters.add((count: count, completer: completer));
    _pump();
    return completer.future;
  }

  Future<String> readLine() async {
    final bytes = <int>[];
    while (true) {
      final b = (await read(1)).single;
      if (b == 10) break;
      if (b != 13) bytes.add(b);
    }
    return String.fromCharCodes(bytes);
  }

  Future<void> close() => _sub.cancel();
}

/// Sequential real-latency test (bridge probes share one local port,
/// so no concurrency). Progress via [onProgress].
Future<Map<String, int?>> testNodesRealLatency(
  List<ProxyNode> nodes, {
  Duration timeout = const Duration(seconds: 8),
  Future<int?> Function(ProxyNode node)? bridgeProbe,
  void Function(int done, int total)? onProgress,
}) async {
  final results = <String, int?>{};
  var done = 0;
  for (final node in nodes) {
    results[node.identity] = await testNodeRealLatency(node,
        timeout: timeout, bridgeProbe: bridgeProbe);
    done++;
    onProgress?.call(done, nodes.length);
  }
  return results;
}

/// Fastest node preferring real latency; TCP only breaks in for
/// nodes without a real measurement.
ProxyNode? fastestNodePreferReal(
  List<ProxyNode> nodes,
  Map<String, int?> tcpMs,
  Map<String, int?> realMs,
) {
  int? effective(ProxyNode n) => realMs[n.identity] ?? tcpMs[n.identity];
  ProxyNode? best;
  int? bestMs;
  var bestIsReal = false;
  for (final n in nodes) {
    final ms = effective(n);
    if (ms == null) continue;
    final isReal = realMs[n.identity] != null;
    if (bestMs == null ||
        (isReal && !bestIsReal) ||
        (isReal == bestIsReal && ms < bestMs)) {
      best = n;
      bestMs = ms;
      bestIsReal = isReal;
    }
  }
  return best;
}
