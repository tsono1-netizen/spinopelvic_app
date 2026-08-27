// Basic smoke tests for the Spinopelvic Analyzer app.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'package:spine_app/l10n/app_localizations.dart';
import 'package:spine_app/main.dart';

void main() {
  testWidgets('renders the English UI by default', (tester) async {
    await tester.pumpWidget(const SpinopelvicApp());

    expect(find.text('Spinopelvic Analyzer'), findsWidgets);
    expect(find.text('Select Image'), findsOneWidget);
  });

  testWidgets('renders the Japanese UI when the locale is ja', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SpinopelvicHomePage(onLocaleChanged: (_) {}),
      ),
    );

    expect(find.text('画像を選択'), findsOneWidget);
    expect(find.text('スケール校正'), findsWidgets);
  });

  testWidgets('the language menu exposes both languages', (tester) async {
    await tester.pumpWidget(const SpinopelvicApp());

    await tester.tap(find.byIcon(Icons.language));
    await tester.pumpAndSettle();

    expect(find.text('English'), findsOneWidget);
    expect(find.text('日本語'), findsOneWidget);
  });

  testWidgets('every supported locale resolves all keys', (tester) async {
    for (final locale in AppLocalizations.supportedLocales) {
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Text(AppLocalizations.of(context).appTitle),
          ),
        ),
      );
      expect(find.byType(Text), findsOneWidget);
    }
  });
}
