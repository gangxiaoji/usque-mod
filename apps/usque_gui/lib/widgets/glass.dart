import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../core/usque_theme.dart';

/// Seed-tinted gradient backdrop shown behind every page in glass style.
/// Standard style renders nothing (the scaffold canvas shows through).
class UsqueBackdrop extends StatelessWidget {
  const UsqueBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = UsqueTokens.of(context);
    if (!tokens.glass) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final light = scheme.brightness == Brightness.light;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            tokens.backdropStart,
            tokens.backdropMid,
            tokens.backdropEnd,
          ],
        ),
      ),
      child: Stack(
        children: <Widget>[
          // Two soft colour pools give the blur something to refract.
          Positioned(
            top: -120,
            right: -80,
            width: 340,
            height: 340,
            child: _pool(scheme.primary, light ? 0.20 : 0.16),
          ),
          Positioned(
            bottom: -140,
            left: -90,
            width: 380,
            height: 380,
            child: _pool(scheme.tertiary, light ? 0.16 : 0.13),
          ),
        ],
      ),
    );
  }

  Widget _pool(Color color, double alpha) => DecoratedBox(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: RadialGradient(
        colors: <Color>[
          color.withValues(alpha: alpha),
          color.withValues(alpha: 0),
        ],
      ),
    ),
  );
}

/// Frosted-glass wrapper for large surfaces (big cards, floating nav).
/// In standard style it is a pass-through. List rows deliberately do not
/// use this: they only get the translucent fill from the theme, so a long
/// list never stacks dozens of backdrop blurs.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    required this.child,
    this.radius = UsqueRadii.card,
    super.key,
  });

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    if (!UsqueTokens.of(context).glass) return child;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: child,
      ),
    );
  }
}
