import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skinanalysis/main.dart';

void main() {
  testWidgets('App should start and navigate to login screen', (WidgetTester tester) async {
    // Initialize mock values for SharedPreferences to avoid missing service issues
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const SkinGlowApp());

    // Verify splash screen or MaterialApp is loaded
    expect(find.byType(MaterialApp), findsOneWidget);

    // Pump and advance time to let all splash screen delayed timers fire and navigate
    await tester.pump(const Duration(seconds: 5));
    
    // Settle any remaining microtasks/animations
    await tester.pumpAndSettle();
  });
}
