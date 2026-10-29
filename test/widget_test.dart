import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:transit_ci/main.dart';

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
}
