import 'package:delokbase_app/core/design/design.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // Raw Firebase errors (e.g. an App Check 403) can run to many lines.
  final longError = 'Failed: ${'[firebase_functions/permission-denied] App attestation failed. ' * 40}';

  Future<void> showToast(
    WidgetTester tester, {
    bool keyboard = false,
    bool fab = false,
    String message = 'Saved the IDR rate card',
  }) async {
    tester.view.physicalSize = const Size(393 * 3, 852 * 3);
    tester.view.devicePixelRatio = 3;
    if (keyboard) tester.view.viewInsets = const FakeViewPadding(bottom: 336 * 3);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: DsTheme.light(),
        home: Scaffold(
          floatingActionButton: fab ? FloatingActionButton(onPressed: () {}, child: const Text('+')) : null,
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => DsToast.show(context, message),
              child: const Text('show'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('show'));
    await tester.pumpAndSettle();
  }

  for (final (keyboard, fab) in [(false, false), (true, false), (false, true), (true, true)]) {
    testWidgets('DsToast fits on screen (keyboard: $keyboard, fab: $fab)', (tester) async {
      await showToast(tester, keyboard: keyboard, fab: fab);
      expect(tester.takeException(), isNull);
      final bar = tester.getRect(find.byType(SnackBar));
      expect(bar.top, greaterThanOrEqualTo(0));
      expect(bar.height, lessThan(120));
    });
  }

  testWidgets('DsToast clamps a long error message (keyboard up)', (tester) async {
    await showToast(tester, keyboard: true, message: longError);
    expect(tester.takeException(), isNull);
    final bar = tester.getRect(find.byType(SnackBar));
    expect(bar.top, greaterThanOrEqualTo(0));
    expect(bar.height, lessThan(160));
  });
}
