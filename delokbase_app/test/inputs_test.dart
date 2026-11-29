import 'package:delokbase_app/core/design/design.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() {
    DsText.useGoogleFonts = false;
    DsText.reset();
  });

  testWidgets('a tap outside a field closes the keyboard', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: DsTheme.light(),
        home: Scaffold(
          body: Column(
            children: [
              const DsTextField(label: 'Field measurement', keyboardType: TextInputType.number),
              const SizedBox(height: 200),
              TextButton(onPressed: () {}, child: const Text('elsewhere')),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.tap(find.text('elsewhere'));
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.context?.widget, isNot(isA<EditableText>()));
    expect(tester.testTextInput.isVisible, isFalse);
  });
}
