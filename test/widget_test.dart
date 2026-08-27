// Basic smoke test for the Spinopelvic Analyzer app.

import 'package:flutter_test/flutter_test.dart';

import 'package:spine_app/main.dart';

void main() {
  testWidgets('app renders its start screen', (tester) async {
    await tester.pumpWidget(const SpinopelvicApp());

    expect(find.text('Spinopelvic Analyzer'), findsWidgets);
    expect(find.text('Select Image'), findsOneWidget);
  });
}
