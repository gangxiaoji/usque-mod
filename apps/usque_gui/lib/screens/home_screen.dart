import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_strings.dart';
import '../core/usque_theme.dart';
import '../models/app_models.dart';
import '../state/app_controller.dart';
import '../state/exit_choice.dart';
import '../widgets/common.dart';
import '../widgets/controller_selector.dart';
import '../widgets/desktop_shortcuts.dart';
import '../widgets/exit_picker.dart';
import '../widgets/exit_region.dart';
import '../widgets/glass.dart';
import '../widgets/home/home_details.dart';
import '../widgets/home/home_hero.dart';
import '../widgets/home/home_local_proxies.dart';
import '../widgets/home/home_phone.dart';
import '../widgets/home/home_traffic.dart';
import '../widgets/home_desktop_controls.dart';
import '../widgets/setup_handoff.dart';
import 'diagnostics_screen.dart';

export '../widgets/home/home_details.dart' show killSwitchStatusKey;

/// The instrument panel: one connection control, one status readout, and the
/// live numbers that prove the tunnel is doing something.
///
/// Each block subscribes to its own slice of the controller, so a traffic
/// sample arriving every second repaints the traffic card instead of the
/// page. Cards group the session, the outputs and the traffic; everything
/// else stays on the canvas.
class HomeScreen extends StatelessWidget {
  const HomeScreen({
    required this.controller,
    this.onOpenChainProxy,
    this.onOpenDiagnostics,
    super.key,
  });

  final AppController controller;

  /// Opens the chain editor from the exit picker; the shell keeps it in the
  /// Proxy section.
  final VoidCallback? onOpenChainProxy;

  /// Opens Diagnostics with a Standard run; the shell keeps it in Settings.
  final VoidCallback? onOpenDiagnostics;

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = controller.strings;
    final viewport = MediaQuery.sizeOf(context);
    // Windows always keeps the desktop sections; a narrow window stacks them
    // instead of dropping the output switches and local proxies.
    final bool compact =
        defaultTargetPlatform != TargetPlatform.windows &&
        defaultTargetPlatform != TargetPlatform.linux &&
        defaultTargetPlatform != TargetPlatform.macOS &&
        (viewport.width < 760 ||
            defaultTargetPlatform == TargetPlatform.android &&
                viewport.shortestSide < 600);
    final diagnose =
        onOpenDiagnostics ?? () => openDiagnostics(context, controller);
    final notice = _HomeAdvisoryNotices(controller: controller);
    final errorSlot = _ErrorSlot(
      controller: controller,
      strings: strings,
      onOpenChainProxy: onOpenChainProxy,
      onOpenDiagnostics: diagnose,
    );
    if (compact) {
      final expansion = _phoneExpansion(context);
      return PageFrame(
        title: strings.get('home'),
        titleWidget: HomePhoneHeader(controller: controller),
        child: SetupEntranceTransition(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              notice,
              errorSlot,
              _FlDashboard(controller: controller),
              const SizedBox(height: UsqueSpace.m),
              HomeTrafficCard(
                controller: controller,
                compact: true,
                chartHeight: 64 + expansion * 24,
              ),
              const SizedBox(height: UsqueSpace.m),
              HomeStatusCard(controller: controller, strings: strings),
            ],
          ),
        ),
      );
    }
    // Cmd/Ctrl+L opens the exit picker, like the location row.
    return PageShortcut(
      activator: primaryDesktopShortcut(LogicalKeyboardKey.keyL),
      // The picker itself does nothing for engines without other exits.
      onInvoke: () => showExitPicker(
        context,
        controller,
        onOpenChainProxy: onOpenChainProxy,
      ),
      child: PageFrame(
        title: strings.get('home'),
        showHeading:
            defaultTargetPlatform != TargetPlatform.windows &&
            defaultTargetPlatform != TargetPlatform.macOS,
        fillViewport: true,
        child: SetupEntranceTransition(
          child: _DesktopHome(
            controller: controller,
            strings: strings,
            header: [notice, errorSlot],
            onOpenChainProxy: onOpenChainProxy,
          ),
        ),
      ),
    );
  }
}

/// Shares a small, bounded amount of breathing room across the phone
/// sections on tall screens. Large text and short viewports keep the compact
/// spacing.
double _phoneExpansion(BuildContext context) {
  final media = MediaQuery.of(context);
  if (media.textScaler.scale(14) > 21) return 0;
  final usableHeight = media.size.height - media.viewPadding.vertical;
  return ((usableHeight - 812) / 120).clamp(0, 1).toDouble();
}

/// Desktop Home: the session and output cards side by side at one height,
/// with the traffic card taking the window height left below them.
///
/// Narrow windows and text above 150% stack the three cards.
class _DesktopHome extends StatelessWidget {
  const _DesktopHome({
    required this.controller,
    required this.strings,
    required this.header,
    this.onOpenChainProxy,
  });

  final AppController controller;
  final AppStrings strings;
  final List<Widget> header;
  final VoidCallback? onOpenChainProxy;

  /// Content width from which the output card sits beside the session card.
  static const double _sideBySide = 860;
  static const double _cardGap = UsqueSpace.m;
  static const double _heroPadding = UsqueSpace.l;

  /// Narrowest session readout beside the ring.
  static const double _readoutMin = 220;

  /// The traffic chart grows into spare window height up to this card height.
  static const double _maxTrafficExtent = 420;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final largeText = MediaQuery.textScalerOf(context).scale(14) > 21;
      final details = HomeDetails(controller: controller, strings: strings);
      Widget outputs({required bool fill}) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
        children: [
          if (fill)
            Expanded(
              child: HomeDesktopControls(controller: controller, fill: true),
            )
          else
            HomeDesktopControls(controller: controller),
          const SizedBox(height: UsqueSpace.xxs),
          Divider(height: 1, color: UsqueTokens.of(context).hairline),
          const SizedBox(height: UsqueSpace.s),
          HomeLocalProxies(controller: controller),
        ],
      );
      const outputsPadding = EdgeInsets.fromLTRB(20, 6, 20, 16);
      const heroPadding = EdgeInsets.fromLTRB(
        _heroPadding,
        _heroPadding,
        _heroPadding,
        UsqueSpace.xs,
      );
      final traffic = HomeTrafficCard(controller: controller);

      if (width >= _sideBySide && !largeText) {
        final outputsWidth = width >= 960 ? 340.0 : 312.0;
        final heroInner = width - _cardGap - outputsWidth - 2 * _heroPadding;
        final ring = (heroInner - _readoutMin - UsqueSpace.xl).clamp(
          200.0,
          264.0,
        );
        return FillColumn(
          maxLastExtent: _maxTrafficExtent,
          children: [
            ...header,
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Panel(
                      padding: heroPadding,
                      child: HomeConnectionHero(
                        controller: controller,
                        strings: strings,
                        onOpenChainProxy: onOpenChainProxy,
                        ringSize: ring,
                        fill: true,
                        footer: details,
                      ),
                    ),
                  ),
                  const SizedBox(width: _cardGap),
                  SizedBox(
                    width: outputsWidth,
                    child: Panel(
                      padding: outputsPadding,
                      child: outputs(fill: true),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: _cardGap),
            traffic,
          ],
        );
      }

      // Stacked: the ring stays beside its readouts while the card is wide
      // enough, and moves above them otherwise.
      final heroInner = width - 2 * _heroPadding;
      final ring = heroInner >= 520 && !largeText
          ? (heroInner - _readoutMin - UsqueSpace.xl).clamp(200.0, 264.0)
          : null;
      return FillColumn(
        maxLastExtent: _maxTrafficExtent,
        children: [
          ...header,
          Panel(
            padding: heroPadding,
            child: HomeConnectionHero(
              controller: controller,
              strings: strings,
              onOpenChainProxy: onOpenChainProxy,
              ringSize: ring,
              footer: details,
            ),
          ),
          const SizedBox(height: _cardGap),
          Panel(padding: outputsPadding, child: outputs(fill: false)),
          const SizedBox(height: _cardGap),
          traffic,
        ],
      );
    },
  );
}

class _HomeAdvisoryNotices extends StatelessWidget {
  const _HomeAdvisoryNotices({required this.controller});

  final AppController controller;

  @override
  Widget build(
    BuildContext context,
  ) => ControllerSelector<(bool, bool, bool, bool)>(
    controller: controller,
    active: (app) => app.section == AppSection.home,
    selector: (app) => (
      app.hasCustomZeroTrustEndpointRisk,
      app.snapshot.isConnected &&
          app.snapshot.endpointSource == 'manual_ipv4_fallback',
      (app.keychainAccessPending ||
              (defaultTargetPlatform == TargetPlatform.linux &&
                  !app.profileIdentitiesLoading &&
                  app.lastError == null)) &&
          app.identityState(app.activeProfileId) == ProfileIdentityState.locked,
      app.busy,
    ),
    builder: (context, state) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.$2)
          Padding(
            padding: const EdgeInsets.only(bottom: UsqueSpace.m),
            child: HintText(
              controller.strings.get('endpoint_preset_fallback_active'),
              key: const ValueKey('home-endpoint-preset-fallback'),
            ),
          ),
        if (state.$3 && defaultTargetPlatform == TargetPlatform.linux)
          Padding(
            padding: const EdgeInsets.only(bottom: UsqueSpace.m),
            child: HintText(
              controller.strings.get('linux_keyring_unavailable'),
            ),
          )
        else if (state.$3)
          Padding(
            padding: const EdgeInsets.only(bottom: UsqueSpace.m),
            child: WarningBanner(
              key: const ValueKey('home-macos-keychain-access'),
              title: controller.strings.get('macos_keychain_unlock_title'),
              message: controller.strings.get('macos_keychain_unlock_body'),
              action: TextButton.icon(
                key: const ValueKey('home-macos-keychain-allow'),
                onPressed: state.$4 ? null : controller.allowKeychainAccess,
                icon: const Icon(LucideIcons.keyRound, size: 18),
                label: Text(controller.strings.get('macos_keychain_unlock')),
              ),
            ),
          ),
        if (state.$1)
          Padding(
            padding: const EdgeInsets.only(bottom: UsqueSpace.m),
            child: WarningBanner(
              key: const ValueKey('home-zero-trust-endpoint-risk'),
              danger: true,
              title: controller.strings.get(
                'zero_trust_endpoint_home_risk_title',
              ),
              message: controller.strings.get(
                'zero_trust_endpoint_home_risk_body',
              ),
            ),
          ),
      ],
    ),
  );
}

class _ErrorSlot extends StatelessWidget {
  const _ErrorSlot({
    required this.controller,
    required this.strings,
    this.onOpenChainProxy,
    this.onOpenDiagnostics,
  });

  final AppController controller;
  final AppStrings strings;
  final VoidCallback? onOpenChainProxy;
  final VoidCallback? onOpenDiagnostics;

  /// The chosen exit failed, not WARP itself, so another exit can help.
  static ({bool region, bool chain}) _exitFailure(AppController app) {
    final snapshot = app.snapshot;
    final profile = app.activeProfile;
    if (snapshot.phase != ConnectionPhase.error ||
        !exitPickerAvailable(app.engineCapabilities)) {
      return (region: false, chain: false);
    }
    final chain = snapshot.chainExit;
    return (
      region:
          profile.regionEnabled &&
          (snapshot.failure?.sanitizedDetail?.startsWith('exit_region_') ??
              false),
      chain:
          profile.chainEnabled &&
          (chain.failureSource == 'proxy_node' ||
              chain.failureSource == null &&
                  (chain.stage == 'error' ||
                      snapshot.vpnGate.stage == 'error')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ControllerSelector<
      ({String? error, bool failed, ({bool region, bool chain}) exit})
    >(
      controller: controller,
      active: (controller) => controller.section == AppSection.home,
      selector: (controller) => (
        error: controller.lastError,
        failed: controller.snapshot.phase == ConnectionPhase.error,
        exit: _exitFailure(controller),
      ),
      builder: (context, view) {
        final diagnose = view.failed && onOpenDiagnostics != null
            ? TextButton.icon(
                key: const ValueKey('home-error-diagnostics'),
                onPressed: onOpenDiagnostics,
                icon: const Icon(LucideIcons.stethoscope),
                label: Text(strings.get('diag_start')),
              )
            : null;
        // An exit that could not be reached or verified is fixed by choosing
        // again, never by silently leaving the requested one.
        final exit = view.exit.region || view.exit.chain
            ? Wrap(
                spacing: UsqueSpace.xs,
                runSpacing: UsqueSpace.xxs,
                children: [
                  TextButton.icon(
                    key: const ValueKey('home-error-exit-change'),
                    onPressed: () => showExitPicker(
                      context,
                      controller,
                      onOpenChainProxy: onOpenChainProxy,
                    ),
                    icon: const Icon(LucideIcons.mapPin),
                    label: Text(strings.get('exit_change')),
                  ),
                  if (view.exit.region)
                    TextButton.icon(
                      key: const ValueKey('home-error-region-default'),
                      onPressed: () async {
                        if (await applyExitChoice(
                              context,
                              controller,
                              const DefaultExit(),
                            ) &&
                            context.mounted) {
                          await controller.retry();
                        }
                      },
                      icon: const Icon(LucideIcons.globe),
                      label: Text(strings.get('region_clear_retry')),
                    ),
                  ?diagnose,
                ],
              )
            : null;
        return BannerSlot(
          child: view.error == null
              ? null
              : WarningBanner(
                  // The connection heading already names a failed connection.
                  // Other operations share this slot and get a neutral title.
                  title: view.failed ? null : strings.get('error_generic'),
                  message: view.error!,
                  danger: true,
                  onDismiss: controller.clearError,
                  // A failed connection gets a next step beyond Retry; other
                  // operations sharing this slot report their own outcome.
                  action: exit ?? diagnose,
                ),
        );
      },
    );
  }
}

/// FlClash-style dashboard cards (phone home): status + power button,
/// upload/download speed cells, outbound mode capsule, active config.
/// Data comes from the live engine snapshot; the outbound-mode choice is
/// persisted UI state (engine routing wiring is unchanged).
class _FlDashboard extends StatefulWidget {
  const _FlDashboard({required this.controller});
  final AppController controller;
  @override
  State<_FlDashboard> createState() => _FlDashboardState();
}

class _FlDashboardState extends State<_FlDashboard> {
  String _mode = 'rule';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      final saved = prefs.getString('outbound_mode');
      if (mounted && saved != null) setState(() => _mode = saved);
    });
  }

  Future<void> _setMode(String mode) async {
    setState(() => _mode = mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('outbound_mode', mode);
  }

  String _duration(DateTime? since) {
    if (since == null) return '--:--:--';
    final d = DateTime.now().difference(since);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final snap = controller.snapshot;
        final connected = snap.isConnected;
        final exitIp = snap.exit.ipv4 ?? snap.exit.ipv6;
        final location = snap.exit.location;
        Widget card({required Widget child, Color? color}) => GlassSurface(
          child: Card(
            color: color,
            margin: EdgeInsets.zero,
            child: Padding(padding: const EdgeInsets.all(20), child: child),
          ),
        );
        Widget speedCell(String label, IconData icon, int rate, Color color) =>
            Expanded(
              child: card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(icon, size: 18, color: color),
                        const SizedBox(width: 6),
                        Text(label, style: theme.textTheme.labelLarge),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      connected ? formatRate(rate) : '0 B/s',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            card(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: connected
                                    ? UsqueTokens.of(context).success
                                    : scheme.outline,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              connected ? '运行中' : '未运行',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          exitIp == null
                              ? '出口 IP —'
                              : '出口 $exitIp${location.isEmpty ? '' : ' · $location'}',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '运行时长 ${_duration(connected ? snap.connectedAt : null)}',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton(
                    onPressed: controller.busy
                        ? null
                        : () => controller.connectOrDisconnect(),
                    style: FilledButton.styleFrom(
                      shape: const CircleBorder(),
                      padding: const EdgeInsets.all(22),
                      backgroundColor: connected
                          ? scheme.primary
                          : scheme.surfaceContainerHigh,
                      foregroundColor: connected
                          ? scheme.onPrimary
                          : scheme.onSurfaceVariant,
                    ),
                    child: const Icon(LucideIcons.power, size: 34),
                  ),
                ],
              ),
            ),
            const SizedBox(height: UsqueSpace.m),
            Row(
              children: [
                speedCell(
                  '上传',
                  LucideIcons.arrowUp,
                  snap.uploadBytesPerSecond,
                  scheme.primary,
                ),
                const SizedBox(width: UsqueSpace.m),
                speedCell(
                  '下载',
                  LucideIcons.arrowDown,
                  snap.downloadBytesPerSecond,
                  UsqueTokens.of(context).success,
                ),
              ],
            ),
            const SizedBox(height: UsqueSpace.m),
            card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '出站模式',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'rule', label: Text('规则')),
                      ButtonSegment(value: 'global', label: Text('全局')),
                      ButtonSegment(value: 'direct', label: Text('直连')),
                    ],
                    selected: {_mode},
                    showSelectedIcon: false,
                    onSelectionChanged: (v) => _setMode(v.single),
                    style: SegmentedButton.styleFrom(
                      selectedBackgroundColor: scheme.primary,
                      selectedForegroundColor: scheme.onPrimary,
                      shape: const StadiumBorder(),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: UsqueSpace.m),
            card(
              child: Row(
                children: [
                  Icon(LucideIcons.fileText, color: scheme.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '当前配置',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          controller.activeProfile.name,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    controller.homeAccountName,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
