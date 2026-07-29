import 'package:flutter_test/flutter_test.dart';
import 'package:transit_ci/models/weather_snapshot.dart';

void main() {
  group('WeatherSnapshot mapping OpenWeatherMap', () {
    test('ciel clair → ni pluie ni embouteillage', () {
      final snap = WeatherSnapshot.fromOpenWeatherJson(
        {
          'weather': [
            {'id': 800, 'main': 'Clear', 'description': 'ciel dégagé', 'icon': '01d'}
          ],
          'main': {'temp': 30.2, 'humidity': 70},
          'visibility': 10000,
          'wind': {'speed': 3.1},
          'name': 'Abidjan',
        },
        lat: 5.36,
        lon: -4.01,
      );

      expect(snap.isRaining, isFalse);
      expect(snap.impliesTrafficJam, isFalse);
      expect(snap.toConditions.actif, isFalse);
      expect(snap.temperatureC, closeTo(30.2, 0.01));
      expect(snap.locationName, 'Abidjan');
    });

    test('légère pluie → pluie sans embouteillage forcé', () {
      final snap = WeatherSnapshot.fromOpenWeatherJson(
        {
          'weather': [
            {'id': 500, 'main': 'Rain', 'description': 'légère pluie', 'icon': '10d'}
          ],
          'main': {'temp': 26.0, 'humidity': 90},
          'visibility': 8000,
          'rain': {'1h': 0.8},
          'name': 'Abidjan',
        },
        lat: 5.36,
        lon: -4.01,
      );

      expect(snap.isRaining, isTrue);
      expect(snap.impliesTrafficJam, isFalse);
      expect(snap.toConditions.pluie, isTrue);
      expect(snap.toConditions.embouteillage, isFalse);
    });

    test('orage → pluie + embouteillage', () {
      final snap = WeatherSnapshot.fromOpenWeatherJson(
        {
          'weather': [
            {
              'id': 211,
              'main': 'Thunderstorm',
              'description': 'orage',
              'icon': '11d'
            }
          ],
          'main': {'temp': 24.0, 'humidity': 95},
          'visibility': 2000,
          'rain': {'1h': 6.5},
          'name': 'Abidjan',
        },
        lat: 5.36,
        lon: -4.01,
      );

      expect(snap.isRaining, isTrue);
      expect(snap.impliesTrafficJam, isTrue);
      expect(snap.toConditions.actif, isTrue);
      expect(snap.emoji, '⛈️');
    });

    test('forte pluie (502) → embouteillage', () {
      final snap = WeatherSnapshot.fromOpenWeatherJson(
        {
          'weather': [
            {
              'id': 502,
              'main': 'Rain',
              'description': 'forte pluie',
              'icon': '10d'
            }
          ],
          'main': {'temp': 25.0, 'humidity': 92},
          'visibility': 4000,
          'name': 'Abidjan',
        },
        lat: 5.36,
        lon: -4.01,
      );

      expect(snap.isRaining, isTrue);
      expect(snap.impliesTrafficJam, isTrue);
    });
  });
}
