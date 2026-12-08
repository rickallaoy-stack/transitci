import 'package:flutter_test/flutter_test.dart';
import 'package:transit_ci/services/gtfs_loader.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('GtfsLoader Tests', () {
    test('GtfsLoader singleton instance is accessible', () {
      final loader = GtfsLoader.instance;
      expect(loader, isNotNull);
      expect(loader.isLoaded, isFalse);
    });
  });
}
