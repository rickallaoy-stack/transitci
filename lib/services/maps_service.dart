import 'package:maplibre_gl/maplibre_gl.dart';

class MapsService {
  static const String apiKey = '';

  static LatLng getInitialCameraPosition() {
    return const LatLng(5.3600, -4.0083); // Abidjan
  }
}
