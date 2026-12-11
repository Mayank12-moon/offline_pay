import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offline_pay/i18n.dart';
import 'package:offline_pay/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    lang.value = 'en';
  });

  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(const MaterialApp(home: Home()));
    await t.pumpAndSettle();
  }

  testWidgets('opens on Pay with the create-wallet form', (t) async {
    await open(t);
    expect(find.text('Create wallet'), findsOneWidget);
    expect(find.text('Offline Pay'), findsWidgets);
  });

  testWidgets('switching language changes the screen text', (t) async {
    await open(t);
    lang.value = 'hi';
    await t.pumpAndSettle();
    expect(find.text('वॉलेट बनाएँ'), findsOneWidget);
    lang.value = 'ta';
    await t.pumpAndSettle();
    expect(find.text('வாலட் உருவாக்கு'), findsOneWidget);
  });

  testWidgets('shop tab shows today summary and the bill form', (t) async {
    await open(t);
    await t.tap(find.text('Shop'));
    await t.pumpAndSettle();
    expect(find.text('Show bill QR'), findsOneWidget);
    expect(find.text('₹ 0'), findsOneWidget);
  });
}
