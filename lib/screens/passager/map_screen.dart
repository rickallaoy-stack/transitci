import 'dart:async';

import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../../services/supabase_service.dart';
import '../../core/map_config.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final Completer<MapLibreMapController> _controller = Completer();
  final LatLng _abidjan = const LatLng(5.3600, -4.0083);
  Timer? _timer;
  final Map<String, Symbol> _symbols = {};

  @override
  void initState() {
    super.initState();
    _loadMarkers();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _loadMarkers());
  }

  Future<void> _loadMarkers() async {
    final vehicles = await SupabaseService.getVehiculesLive();
    if (!mounted) return;

    final nouveaux = <String, Symbol>{};
    for (final vehicle in vehicles) {
      final latitude = double.tryParse(vehicle['latitude']?.toString() ?? '') ?? 5.3570;
      final longitude = double.tryParse(vehicle['longitude']?.toString() ?? '') ?? -4.0120;
      final title = vehicle['ligne_id']?.toString() ?? 'Véhicule';
      final markerId = vehicle['id']?.toString() ?? vehicle['chauffeur_id']?.toString() ?? '$latitude:$longitude';

      final symbol = Symbol(
        markerId,
        SymbolOptions(
          geometry: LatLng(latitude, longitude),
          textField: title,
          textSize: 12,
          textColor: '#FF6B2B',
          textAnchor: 'center',
          iconImage: 'none',
        ),
      );
      nouveaux[markerId] = symbol;
    }

    setState(() {
      _symbols.clear();
      _symbols.addAll(nouveaux);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Carte des bus'),
        backgroundColor: const Color(0xFFFF6B00),
      ),
      body: MapLibreMap(
        initialCameraPosition: CameraPosition(
          target: _abidjan,
          zoom: 13,
        ),
        styleString: MapConfig.styleUrl,
        myLocationEnabled: true,
        compassEnabled: false,
        logoEnabled: false,
        scaleControlEnabled: false,
        onMapCreated: (controller) {
          if (!_controller.isCompleted) {
            _controller.complete(controller);
          }
        },
      ),
    );
  }
}
