import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:usque/core/usque_theme.dart';
import 'package:usque/widgets/glass.dart';

void main() {
  test('standard style is opaque with canvas scaffold', () {
    final theme = UsqueTheme.light();
    final tokens = theme.extension<UsqueTokens>()!;
    expect(tokens.glass, isFalse);
    expect(theme.scaffoldBackgroundColor, tokens.canvas);
    expect(theme.cardTheme.color!.a, 1.0);
  });

  test('glass style: translucent cards, transparent scaffold, all modes', () {
    for (final theme in <ThemeData>[
      UsqueTheme.light(style: UsqueThemeStyle.glass),
      UsqueTheme.dark(style: UsqueThemeStyle.glass),
      UsqueTheme.dark(pureBlack: true, style: UsqueThemeStyle.glass),
    ]) {
      final tokens = theme.extension<UsqueTokens>()!;
      expect(tokens.glass, isTrue);
      expect(theme.scaffoldBackgroundColor, Colors.transparent);
      expect(theme.cardTheme.color!.a, lessThan(1.0));
      expect(tokens.glassFill.a, lessThan(1.0));
      expect(tokens.glassBorder.a, greaterThan(0));
    }
  });

  test('glass backdrop follows the seed colour', () {
    final blue = UsqueTheme.light(
      seed: const Color(0xFF0A84FF),
      style: UsqueThemeStyle.glass,
    ).extension<UsqueTokens>()!;
    final pink = UsqueTheme.light(
      seed: const Color(0xFFFF4D8D),
      style: UsqueThemeStyle.glass,
    ).extension<UsqueTokens>()!;
    expect(blue.backdropStart, isNot(pink.backdropStart));
  });

  test('pure black glass keeps black canvas', () {
    final tokens = UsqueTheme.dark(
      pureBlack: true,
      style: UsqueThemeStyle.glass,
    ).extension<UsqueTokens>()!;
    expect(tokens.canvas, Colors.black);
  });

  testWidgets('GlassSurface blurs only in glass style', (tester) async {
    Widget app(ThemeData theme) => MaterialApp(
      theme: theme,
      home: const Scaffold(body: GlassSurface(child: Text('x'))),
    );
    await tester.pumpWidget(app(UsqueTheme.light()));
    expect(find.byType(BackdropFilter), findsNothing);
    await tester.pumpWidget(
      app(UsqueTheme.light(style: UsqueThemeStyle.glass)),
    );
    await tester.pumpAndSettle(); // theme lerp crosses to glass at t=0.5
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.byType(UsqueBackdrop), findsNothing); // added by app shell
  });

  test('icon size scale is defined once', () {
    expect(UsqueIconSizes.nav, 22);
    expect(UsqueTheme.light().iconTheme.size, UsqueIconSizes.list);
    expect(
      UsqueTheme.light().navigationBarTheme.iconTheme
          ?.resolve(<WidgetState>{})
          ?.size,
      UsqueIconSizes.nav,
    );
  });
}
