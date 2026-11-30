import 'package:delokbase_app/core/design/design.dart';
import 'package:delokbase_app/features/landing/landing_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() {
    DsText.useGoogleFonts = false;
    DsText.reset();
  });

  Future<List<String>> pumpLanding(WidgetTester tester, Size size, {ThemeMode mode = ThemeMode.light}) async {
    final taps = <String>[];
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: DsTheme.light(),
        darkTheme: DsTheme.dark(),
        themeMode: mode,
        home: LandingScreen(onTryNow: () => taps.add('try'), onSignIn: () => taps.add('sign in')),
      ),
    );
    await tester.pump();
    return taps;
  }

  for (final (name, size) in [('phone', Size(375, 812)), ('tablet', Size(768, 1024)), ('desktop', Size(1440, 900))]) {
    testWidgets('lays out on a $name without overflow, top to bottom', (tester) async {
      final errors = <FlutterErrorDetails>[];
      final previous = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = previous);
      await pumpLanding(tester, size);
      expect(find.textContaining('to verified', findRichText: true), findsOneWidget);
      // Scroll through every section so each one is built and laid out.
      await tester.dragUntilVisible(
        find.textContaining('Automated findings must be verified'),
        find.byType(CustomScrollView),
        const Offset(0, -400),
        maxIteration: 60,
      );
      FlutterError.onError = previous;
      expect(errors.map((e) => e.toString()).toList(), isEmpty);
    });
  }

  testWidgets('dark mode lays out too', (tester) async {
    await pumpLanding(tester, const Size(1280, 800), mode: ThemeMode.dark);
    expect(tester.takeException(), isNull);
  });

  testWidgets('"Try now" and "Sign in" open the account screen', (tester) async {
    final taps = await pumpLanding(tester, const Size(1280, 800));

    // In the bar and in the hero.
    expect(find.text('Try now'), findsNWidgets(2));
    await tester.tap(find.text('Try now').first);
    await tester.tap(find.text('Try now').last);
    await tester.tap(find.text('Sign in').first);
    expect(taps, ['try', 'try', 'sign in']);

    // The closing call to action at the bottom.
    await tester.dragUntilVisible(
      find.text('Your next inspection, done today.'),
      find.byType(CustomScrollView),
      const Offset(0, -400),
      maxIteration: 60,
    );
    await tester.pumpAndSettle();
    final last = find.text('Try now').last;
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    await tester.tap(last);
    expect(taps.last, 'try');
  });
}
