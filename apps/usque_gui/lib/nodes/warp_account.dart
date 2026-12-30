/// WARP node backed by the app's own registered account (pure Dart,
/// unit-testable).
///
/// The registered Usque identity is a MASQUE (P-256/P-384) identity
/// whose secret material lives in the engine's platform vault; the
/// Dart layer only ever sees non-secret status (license state,
/// account type, assigned addresses, registered endpoint). So an
/// account node carries no credentials at all — just a reference to
/// the profile — and connecting it routes through the original
/// Usque engine (MASQUE), not sing-box.
///
/// WireGuard cannot be derived from this account: the identity has
/// no X25519 keys, and the engine exposes no WireGuard registration.
/// Users who want a WireGuard WARP node import a config file
/// instead (see warp_config.dart).
library;

import 'dart:math';

import 'node_model.dart';
import 'warp_config.dart';

/// Non-secret snapshot of the active profile's registered account,
/// as reported by the engine. Built by the shell from AppController;
/// contains nothing that must stay secret.
class WarpAccountInfo {
  const WarpAccountInfo({
    required this.profileId,
    required this.profileName,
    required this.registered,
    this.licenseLabel = '',
    this.accountType = '',
    this.organization = '',
    this.assignedIpv4 = '',
    this.assignedIpv6 = '',
    this.endpointHost = '',
    this.endpointPort = 443,
  });

  final String profileId;
  final String profileName;

  /// True when the engine holds a usable identity for the profile
  /// (ready, or locked behind the macOS keychain prompt).
  final bool registered;
  final String licenseLabel;
  final String accountType;
  final String organization;
  final String assignedIpv4;
  final String assignedIpv6;

  /// Endpoint from the active profile's settings (what the engine
  /// will actually dial); recorded on the node for display/latency.
  final String endpointHost;
  final int endpointPort;
}

bool isWarpAccountNode(ProxyNode n) =>
    n.protocol == NodeProtocol.masque && n.extra['source'] == 'warp-account';

/// Build a node referencing the registered account, or null when
/// the account is not registered yet (caller prompts the user to
/// register/connect once on the home page first). [name]/[host]/
/// [port] are the user's import edits; host/port are recorded on
/// the node, while the engine connection itself uses the active
/// profile's endpoint settings.
ProxyNode? warpAccountNode(
  WarpAccountInfo info, {
  String? name,
  String? host,
  int? port,
}) {
  if (!info.registered) return null;
  final addresses = [
    if (info.assignedIpv4.isNotEmpty) info.assignedIpv4,
    if (info.assignedIpv6.isNotEmpty) info.assignedIpv6,
  ];
  return ProxyNode(
    protocol: NodeProtocol.masque,
    name: (name == null || name.trim().isEmpty)
        ? 'WARP（本机账号）'
        : name.trim(),
    server: (host == null || host.trim().isEmpty)
        ? info.endpointHost
        : host.trim(),
    serverPort: (port == null || port <= 0 || port > 65535)
        ? info.endpointPort
        : port,
    // Keeps identity distinct per account; not a credential.
    uuid: info.profileId,
    extra: {
      'source': 'warp-account',
      'engine': 'usque',
      'serviceProtocol': 'masque',
      'profileId': info.profileId,
      'profileName': info.profileName,
      if (info.licenseLabel.isNotEmpty) 'licenseState': info.licenseLabel,
      if (info.accountType.isNotEmpty) 'accountType': info.accountType,
      if (info.organization.isNotEmpty) 'organization': info.organization,
      if (addresses.isNotEmpty) 'address': addresses.join(', '),
    },
  );
}

/// Install choice for an account node. Same plain/obfuscated prompt
/// as file import, but the protocol stays MASQUE either way:
/// obfuscation params are auto-filled and saved for the record —
/// Cloudflare's official WARP servers do not support AmneziaWG
/// obfuscation, so they cannot take effect on this node.
ProxyNode applyAccountInstallMode(
  ProxyNode node, {
  required bool obfuscated,
  Random? random,
}) {
  final extra = Map<String, Object?>.of(node.extra);
  if (obfuscated) {
    final generated = generateAwgObfuscation(random);
    for (final k in awgParamKeys) {
      extra.putIfAbsent(k, () => generated[k]);
    }
    extra['installMode'] = 'obfuscated';
  } else {
    extra.removeWhere((k, _) => k.startsWith('awg_'));
    extra['installMode'] = 'plain';
  }
  return ProxyNode(
    protocol: NodeProtocol.masque,
    name: node.name,
    server: node.server,
    serverPort: node.serverPort,
    uuid: node.uuid,
    extra: extra,
    sourceId: node.sourceId,
    folderId: node.folderId,
    role: node.role,
  );
}
