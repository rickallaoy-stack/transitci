import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:transit_ci/main.dart';
import 'package:transit_ci/screens/settings_screen.dart';

class _WidgetTestMapLibrePlatform extends MapLibreMethodChannel {
  // The native channel is intentionally not initialized in widget tests.
  @override
  // ignore: must_call_super
  void dispose() {}
}

void main() {
  final originalMapLibrePlatformFactory = MapLibrePlatform.createInstance;

  setUp(() {
    MapLibrePlatform.createInstance = _WidgetTestMapLibrePlatform.new;
  });

  tearDown(() {
    MapLibrePlatform.createInstance = originalMapLibrePlatformFactory;
  });

  testWidgets('TransitCIApp renders successfully', (WidgetTester tester) async {
    await tester.pumpWidget(const TransitCIApp());

    expect(find.byType(TransitCIApp), findsOneWidget);
  });

  testWidgets('la route /settings ouvre SettingsScreen',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const TransitCIApp());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed('/settings');
    await tester.pumpAndSettle();

    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('Page introuvable'), findsNothing);
  });
}
