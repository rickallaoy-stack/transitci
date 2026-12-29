import 'package:flutter_test/flutter_test.dart';
import 'package:transit_ci/models/gare.dart';
import 'package:transit_ci/models/ligne.dart';
import 'package:transit_ci/services/gtfs_loader.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Ligne — modèle taxis partagés (T1)', () {
    const depart = Arret(nom: 'Départ', latitude: 5.35, longitude: -4.00);
    const arrivee = Arret(nom: 'Arrivée', latitude: 5.36, longitude: -4.01);

    test('reste rétrocompatible avec le constructeur const sans famille ni commune', () {
      const ligne = Ligne(
        id: 'L1',
        nom: 'Test',
        type: TransportType.woroWoro,
        terminusDepart: depart,
        terminusArrivee: arrivee,
        prix: 300,
        couleurVehicule: '#1779C2',
      );

      expect(ligne.famille, FamilleTaxiPartage.inconnue);
      expect(ligne.commune, isNull);
      expect(ligne.places, isNull);
    });

    test('déduit places depuis la famille et force commune à null pour gare', () {
      const comm = Ligne(
        id: 'L_COMM',
        nom: 'Cocody interne',
        type: TransportType.woroWoro,
        terminusDepart: depart,
        terminusArrivee: arrivee,
        prix: 300,
        couleurVehicule: '#1779C2',
        famille: FamilleTaxiPartage.communautaire,
        commune: 'Port-Bouët',
      );
      const gare = Ligne(
        id: 'L_GARE',
        nom: 'Intercommunal',
        type: TransportType.woroWoro,
        terminusDepart: depart,
        terminusArrivee: arrivee,
        prix: 500,
        couleurVehicule: '#1779C2',
        famille: FamilleTaxiPartage.gare,
        commune: 'Cocody',
      );

      expect(comm.places, 4);
      expect(comm.commune, 'Port-Bouët');

      expect(gare.places, 6);
      expect(gare.commune, isNull);
    });

    test('toJson / fromJson préservent famille et commune sans stocker places', () {
      const ligne = Ligne(
        id: 'L_JSON',
        nom: 'Port-Bouët interne',
        type: TransportType.woroWoro,
        terminusDepart: depart,
        terminusArrivee: arrivee,
        prix: 300,
        couleurVehicule: '#1779C2',
        famille: FamilleTaxiPartage.communautaire,
        commune: 'Port-Bouët',
      );

      final json = ligne.toJson();
      expect(json.containsKey('places'), isFalse);
      expect(json['famille'], 'communautaire');
      expect(json['commune'], 'Port-Bouët');

      final restored = Ligne.fromJson(json);
      expect(restored.famille, FamilleTaxiPartage.communautaire);
      expect(restored.commune, 'Port-Bouët');
      expect(restored.places, 4);

      // Ancien JSON sans famille ni commune → inconnue / null.
      final legacyJson = Map<String, dynamic>.from(json)
        ..remove('famille')
        ..remove('commune');
      final legacy = Ligne.fromJson(legacyJson);
      expect(legacy.famille, FamilleTaxiPartage.inconnue);
      expect(legacy.commune, isNull);
      expect(legacy.places, isNull);
    });

    test('table communeCouleurs vide et normalisation de clé unifiée', () {
      expect(Ligne.communeCouleurs, isEmpty);

      expect(Ligne.normaliserCleCommune('Port-Bouët'), 'port-bouet');
      expect(Ligne.normaliserCleCommune('Port Bouet'), 'port-bouet');
      expect(Ligne.normaliserCleCommune('PORT-BOUËT'), 'port-bouet');
      expect(Ligne.normaliserCleCommune("  Attécoubé  "), 'attecoube');

      const tableTest = {'port-bouet': '#123456'};
      for (final variante in const ['Port-Bouët', 'Port Bouet', 'PORT-BOUËT']) {
        expect(
          Ligne.couleurHexPourCommune(variante, table: tableTest),
          '#123456',
          reason: 'variante "$variante" doit correspondre à port-bouet',
        );
      }
      expect(Ligne.couleurHexPourCommune('Port-Bouët'), isNull);
    });
  });

  group('GtfsLoader — déduction taxi partagé depuis agency_name', () {
    test('déduit communautaire + commune d\'origine pour Woro-woro de / d\'', () {
      final cocody =
          GtfsLoader.deduireTaxiPartageDepuisAgency('Woro-woro de Cocody');
      expect(cocody.famille, FamilleTaxiPartage.communautaire);
      expect(cocody.commune, 'Cocody');

      final portBouet =
          GtfsLoader.deduireTaxiPartageDepuisAgency('Woro-woro de Port-Bouët');
      expect(portBouet.famille, FamilleTaxiPartage.communautaire);
      expect(portBouet.commune, 'Port-Bouët');

      final attecoube =
          GtfsLoader.deduireTaxiPartageDepuisAgency("Woro-woro d'Attécoubé");
      expect(attecoube.famille, FamilleTaxiPartage.communautaire);
      expect(attecoube.commune, 'Attécoubé');

      final abobo =
          GtfsLoader.deduireTaxiPartageDepuisAgency("Woro-woro d'Abobo");
      expect(abobo.famille, FamilleTaxiPartage.communautaire);
      expect(abobo.commune, 'Abobo');
    });

    test('classe Woro-woro Banalisé en inconnue (Choix A, ne devine pas)', () {
      final banalise =
          GtfsLoader.deduireTaxiPartageDepuisAgency('Woro-woro Banalisé');
      expect(banalise.famille, FamilleTaxiPartage.inconnue);
      expect(banalise.commune, isNull);
    });

    test('renvoie inconnue pour les valeurs absentes, autres modes ou ambiguës', () {
      for (final raw in const [
        '',
        '   ',
        'Gbaka de Cocody',
        'SOTRA',
        'Woro-woro',
        'Woro-woro de ',
        'Taxi inconnu',
      ]) {
        final res = GtfsLoader.deduireTaxiPartageDepuisAgency(raw);
        expect(res.famille, FamilleTaxiPartage.inconnue, reason: 'raw="$raw"');
        expect(res.commune, isNull, reason: 'raw="$raw"');
      }
    });

    test('GtfsLoader singleton charge les lignes réelles avec famille et commune', () async {
      final loader = GtfsLoader.instance;
      expect(loader, isNotNull);
      await loader.initialize();
      expect(loader.isLoaded, isTrue);

      final woros =
          loader.lignes.where((l) => l.type == TransportType.woroWoro).toList();
      expect(woros, isNotEmpty);

      final commCocody = woros
          .where(
            (l) =>
                l.famille == FamilleTaxiPartage.communautaire &&
                l.commune == 'Cocody',
          )
          .toList();
      expect(commCocody, isNotEmpty);
      expect(commCocody.first.places, 4);

      final banalises = woros
          .where((l) => l.nom.toLowerCase().contains('banalisé'))
          .toList();
      expect(banalises, isNotEmpty);
      expect(
        banalises.every(
          (l) => l.famille == FamilleTaxiPartage.inconnue && l.commune == null,
        ),
        isTrue,
      );

      final gbakas =
          loader.lignes.where((l) => l.type == TransportType.gbaka).toList();
      expect(
        gbakas.every(
          (l) => l.famille == FamilleTaxiPartage.inconnue && l.commune == null,
        ),
        isTrue,
      );
    });
  });
}
