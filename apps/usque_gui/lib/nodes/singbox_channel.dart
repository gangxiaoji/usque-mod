import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'node_model.dart';
import 'singbox_config.dart';

/// Dart side of the sing-box core bridge.
/// Android implementation: SingBoxBridge.kt (reflection over libbox AAR;
/// returns CORE_MISSING until libbox.aar is built and dropped in
/// android/app/libs/).
class SingBoxChannel {
  static const _channel =
      MethodChannel('io.github.zhuge555.xiaozhuge/singbox');

  Future<bool> get coreAvailable async {
    try {
      return await _channel.invokeMethod<bool>('coreAvailable') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<String?> coreVersion() async {
    try {
      return await _channel.invokeMethod<String>('coreVersion');
    } on MissingPluginException {
      return null;
    }
  }

  /// Start sing-box with TUN using [node]. Throws PlatformException
  /// with code CORE_MISSING when libbox.aar is not bundled yet.
  Future<void> start(ProxyNode node) async {
    await _channel.invokeMethod<void>('start', {
      'config': buildSingBoxConfigJson(node),
      'tag': node.tag,
    });
  }

  /// Start sing-box TUN with a urltest auto group over [nodes]:
  /// fastest reachable node wins, failover is automatic.
  Future<void> startAuto(List<ProxyNode> nodes,
      {Map<String, int?> latencyMs = const {}, required String label}) async {
    await _channel.invokeMethod<void>('start', {
      'config': buildAutoSingBoxConfigJson(nodes, latencyMs: latencyMs),
      'tag': label,
    });
  }

  /// Real latency through [node]: start sing-box with the bridge
  /// config (mixed inbound on 127.0.0.1:[nodeBridgePort], no TUN),
  /// send an HTTP request through that local proxy, time it, stop.
  /// Sequential only (one bridge port); caller must ensure no TUN
  /// session is running, since the same service is reused.
  Future<int?> realLatency(ProxyNode node,
      {Duration timeout = const Duration(seconds: 10)}) async {
    final sw = Stopwatch()..start();
    try {
      await _channel.invokeMethod<void>('start', {
        'config': buildNodeBridgeConfigJson(node),
        'tag': '测速 ${node.tag}',
      });
      // Wait for the mixed inbound to accept.
      final deadline = DateTime.now().add(timeout);
      while (true) {
        try {
          final probe = await Socket.connect('127.0.0.1', nodeBridgePort,
              timeout: const Duration(milliseconds: 500));
          probe.destroy();
          break;
        } catch (_) {
          if (DateTime.now().isAfter(deadline)) return null;
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      }
      final client = HttpClient()
        ..connectionTimeout = timeout
        ..findProxy = (_) => 'PROXY 127.0.0.1:$nodeBridgePort';
      try {
        final req = await client
            .getUrl(Uri.parse('http://cp.cloudflare.com/generate_204'))
            .timeout(timeout);
        final resp = await req.close().timeout(timeout);
        await resp.drain<void>().timeout(timeout);
        sw.stop();
        return (resp.statusCode == 204 || resp.statusCode == 200)
            ? sw.elapsedMilliseconds
            : null;
      } finally {
        client.close(force: true);
      }
    } catch (_) {
      return null;
    } finally {
      await stop();
    }
  }

  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on MissingPluginException {
      // Nothing running on this platform.
    }
  }

  Future<bool> get running async {
    try {
      return await _channel.invokeMethod<bool>('running') ?? false;
    } on MissingPluginException {
      return false;
    }
  }
}
