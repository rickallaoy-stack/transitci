# Transit CI — Plan d'amélioration global

> Basé sur l'audit du codebase au 2026-07-21.  
> Priorité P0 → P1 → P2 → P3. Chaque item contient : contexte, livrable, fichiers impactés.

---

## P0 — FONDATION (bloquant / crash / perf)

### 1. Android namespace + release signing
- **Contexte** : `android/app/build.gradle.kts:11` utilise encore `com.example.transit_ci`, pas de keystore release.
- **Livrable** :
  - Changer `namespace` + `applicationId` vers le nom définitif (ex: `ci.transit.app`).
  - Créer `android/key.properties` + config signing release dans `build.gradle.kts`.
  - Retirer `signingConfig = signingConfigs.getByName("debug")` du release.
- **Fichiers** : `android/app/build.gradle.kts`, `android/local.properties` (gitignore), `android/key.properties` (gitignore).

### 2. GTFS pagination + lazy loading
- **Contexte** : `GtfsLoader.instance.initialize()` charge *tous* les GTFS en mémoire d'un coup (`_loadAllLines`). `home_screen.dart` reconstruit tout à chaque frame.
- **Livrable** :
  - `GtfsLoader` : ajouter `loadRoutesByZone(LatLng center, double radius)` et `loadStopsByZone(...)` qui filtrent par zone visible.
  - `Ligne` : constructeur paresseux — ne calculer `tousLesArrets` que si `arretsPossibles` est null (utiliser un `_arretsPossiblesComputed`).
  - `home_screen.dart` : appeler le chargement par zone après le premier `onCameraIdle`, puis incrémental.
- **Fichiers** : `lib/services/gtfs_loader.dart`, `lib/models/ligne.dart`, `lib/screens/home_screen.dart`.

### 3. Watchdog Supabase + fallback GTFS avec indicateur visuel
- **Contexte** : `supabase_service.dart` renvoie `[]` en cas d'erreur silencieuse. `vehicules_live` peut être vide sans alerte. Aucun indicateur de source de données.
- **Livrable** :
  - Ajouter `SupabaseWatchdog` (singleton) qui tracke la date du dernier succès par table (`lignes`, `vehicules_live`, `arrets`).
  - Si `vehicules_live` vide depuis > X minutes → afficher un badge d'avertissement dans `home_map_controls.dart`.
  - `DataSourceIndicator` widget (GTFS / Supabase / Mixte) affiché dans `home_header.dart`.
  - Dans `RoutingService.calculerTrajets`, prioriser GTFS quand Supabase échoue et inversement.
- **Fichiers** : `lib/services/supabase_service.dart`, `lib/services/supabase_watchdog.dart` (nouveau), `lib/screens/home/home_map_controls.dart`, `lib/screens/home/home_header.dart`.

### 4. Cache hors-ligne (SQLite / Hive)
- **Contexte** : GTFS + lignes Supabase sont rechargés à chaque lancement. Pas de persistance locale.
- **Livrable** :
  - Ajouter `sqflite` + `path_provider` (ou `hive` + `hive_flutter`) au `pubspec.yaml`.
  - `OfflineCacheService` (singleton) : sérialiser les lignes GTFS et Supabase en JSON, stocker dans Hive.
  - Au démarrage : tenter le chargement depuis le cache, puis rafraîchir en background et mettre à jour le cache.
  - Afficher un indicateur "Mode hors-ligne" quand le réseau est indisponible (`connectivity_plus`).
- **Fichiers** : `pubspec.yaml`, `lib/services/offline_cache_service.dart` (nouveau), `lib/main.dart`, `lib/screens/home_screen.dart`.

### 5. Réduire les rebuilds dans home_screen.dart
- **Contexte** : `home_screen.dart` (927 lignes) est un StatefulWidget géant avec ~40 champs d'état. Chaque `setState` reconstruit tout.
- **Livrable** :
  - Extraire `HomeMapControls` → déjà fait (bon).
  - Extraire `HomeHeader` → déjà fait (bon).
  - Créer `HomeVehicleMarkers` (ValueListenableBuilder sur `_overlayMarkers`).
  - Créer `HomeClusterMarkers` (ValueListenableBuilder sur `_clusterMarkers`).
  - Remplacer les `setState` globaux par des `ValueNotifier` / `ChangeNotifier` séparés pour : markers, position, loading, lignes, erreurs.
  - Ajouter `const` sur tous les widgets statiques.
- **Fichiers** : `lib/screens/home_screen.dart`, nouveaux widgets dans `lib/screens/home/`.

---

## P1 — UX CORE (valeur utilisateur directe)

### 6. Favoris / Historique (shared_preferences)
- **Contexte** : `SettingsService` existe déjà avec `shared_preferences`. Aucun historique de destinations ou trajets favoris.
- **Livrable** :
  - `FavoritesService` (singleton) : sauver destinations récentes + trajets favoris (sérialisés en JSON).
  - Dans `home_bottom_panel.dart` : ajouter un bouton "Historique" + "Favoris" au-dessus du champ de recherche.
  - Dans `results_screen.dart` : bouton étoile pour ajouter un trajet aux favoris.
- **Fichiers** : `lib/services/favorites_service.dart` (nouveau), `lib/screens/home/home_bottom_panel.dart`, `lib/screens/results_screen.dart`, `pubspec.yaml` (shared_preferences déjà présent).

### 7. Horaires temps réel (prochains passages)
- **Contexte** : GTFS contient `stop_times.txt` mais il n'est pas exposé dans l'UI. `Supabase` n'a pas de table GTFS-RT.
- **Livrable** :
  - Dans `GtfsLoader` : parser `stop_times.txt` et stocker les horaires par arrêt + trip.
  - `RealTimeService` : si connexion Supabase active, interroger une table `passages` (ou mock) ; sinon utiliser GTFS statique.
  - Afficher "Prochain passage dans X min" dans les markers d'arrêt (infoWindow étendu ou bottom sheet).
- **Fichiers** : `lib/services/gtfs_loader.dart`, `lib/services/realtime_service.dart` (nouveau), `lib/services/cluster_service.dart`, `lib/screens/navigation_screen.dart`.

### 8. Notifications (arrivée / trafic)
- **Contexte** : `navigation_screen.dart` détecte `hasArrived` mais n'envoie pas de notification système.
- **Livrable** :
  - Ajouter `flutter_local_notifications` au `pubspec.yaml`.
  - `NotificationService` (singleton) : demander la permission, créer des canaux.
  - Dans `NavigationService` / `NavigationScreen` : déclencher une notification locale quand `hasArrived == true` et quand un changement de trafic est détecté (simulation).
  - Optionnel : notification 5 min avant l'arrivée prévue.
- **Fichiers** : `pubspec.yaml`, `lib/services/notification_service.dart` (nouveau), `lib/screens/navigation_screen.dart`, `lib/services/navigation_service.dart`.

### 9. Comparaison transport (vue tableau)
- **Contexte** : `results_screen.dart` a déjà un filtre Economique / Rapide / Équilibré, mais pas de vue tableau comparative prix × durée × confort.
- **Livrable** :
  - Dans `results_screen.dart` : ajouter un toggle "Cartes / Tableau".
  - `_buildComparaisonTableau()` : tableau avec colonnes Type, Prix, Durée, Confort, Score.
  - Intégrer `ScoringService` existant pour le score de confort.
  - Ajouter des filtres préférences utilisateur (ex: exclure woro-woro la nuit).
- **Fichiers** : `lib/screens/results_screen.dart`, `lib/services/scoring_service.dart` (déjà existant).

### 10. Tests unitaires (RoutingService, GtfsLoader, ClusterService)
- **Contexte** : `test/cluster_service_test.dart` existe mais est minimal. Aucun test pour `RoutingService` ou `GtfsLoader`.
- **Livrable** :
  - `test/routing_service_test.dart` : couvrir `_trajetDirect`, `_trajetCorrespondance`, `_score`, `_tempsAPied`, `_estimerTempsTransport`.
  - `test/gtfs_loader_test.dart` : tester le parsing CSV (mock de `rootBundle`), la construction de lignes, le filtrage par nom vide.
  - `test/cluster_service_test.dart` : couvrir `construireItems`, `_construireGroupes`, limite `_maxItemsCarte`.
  - Mocker `LocationService.distanceEnMetres` avec des valeurs fixes.
- **Fichiers** : `test/routing_service_test.dart` (nouveau), `test/gtfs_loader_test.dart` (nouveau), `test/cluster_service_test.dart`.

---

## P2 — UX ENHANCED (engagement)

### 11. Navigation vocale étape par étape
- **Contexte** : `navigation_screen.dart` affiche les instructions textuellement mais pas vocalement.
- **Livrable** :
  - Ajouter `flutter_tts` au `pubspec.yaml`.
  - `VoiceGuideService` (singleton) : lire l'instruction courante quand le segment change.
  - Dans `NavigationScreen` : appeler `VoiceGuideService.speak(_nextInstruction)` à chaque changement de segment ou de position.
  - Paramètre dans `SettingsScreen` pour activer/désactiver la voix.
- **Fichiers** : `pubspec.yaml`, `lib/services/voice_guide_service.dart` (nouveau), `lib/screens/navigation_screen.dart`, `lib/screens/settings_screen.dart`.

### 12. Partage d'itinéraire (image ou lien)
- **Contexte** : Aucun export/partage existant.
- **Livrable** :
  - `ShareService` (singleton) :
    - Capture de carte : `google_maps_flutter` n'a pas de capture native → utiliser `RepaintBoundary` sur un widget summary + `screenshot` package, ou partager un lien deep-link.
    - Lien partageable : générer une URL avec query params `origin`, `destination`, `trajet_id`.
  - Bouton "Partager" dans `results_screen.dart` et `navigation_screen.dart`.
- **Fichiers** : `pubspec.yaml`, `lib/services/share_service.dart` (nouveau), `lib/screens/results_screen.dart`, `lib/screens/navigation_screen.dart`.

### 13. Accessibilité
- **Contexte** : Pas de gestion explicite des contrastes, lecteurs d'écran ou tailles de police adaptatives.
- **Livrable** :
  - `AppTheme` : vérifier les contrastes WCAG AA (texte sur fond). Utiliser `Semantics` sur les boutons importants.
  - `SettingsScreen` : ajouter curseur "Taille du texte" (small / normal / large / extra-large) qui modifie `MediaQuery.textScaleFactor`.
  - Tous les `IconButton` et `GestureDetector` : ajouter `Semantics(label: ..., button: true)`.
  - `home_screen.dart` : `excludeFromSemantics` sur les markers de carte.
- **Fichiers** : `lib/app_theme.dart`, `lib/screens/settings_screen.dart`, tous les écrans principaux.

### 14. Mode chauffeur complet
- **Contexte** : `chauffeur_navigation.dart`, `gains_screen.dart`, `stats_screen.dart` existent mais semblent basiques.
- **Livrable** :
  - `ChauffeurService` enrichi : statistiques gains (journalier/hebdomadaire/mensuel), heures de connexion, courses acceptées/refusées.
  - `ChauffeurHomeScreen` : carte avec positions des passagers à proximité + acceptation de course (bouton Accepter / Refuser).
  - Notifications de nouvelles courses.
- **Fichiers** : `lib/services/chauffeur_service.dart`, `lib/screens/chauffeur/chauffeur_navigation.dart`, `lib/screens/chauffeur/gains_screen.dart`, `lib/screens/chauffeur/stats_screen.dart`.

---

## P3 — TECHNIQUE / DEVOPS

### 15. Observabilité (Sentry / Firebase Crashlytics)
- **Contexte** : Erreurs capturées via `debugPrint` uniquement. Pas de remontée en production.
- **Livrable** :
  - Ajouter `firebase_core` + `firebase_crashlytics` au `pubspec.yaml`.
  - Dans `main.dart` : initialiser Firebase, activer Crashlytics, remplacer les `debugPrint` critiques par `FirebaseCrashlytics.instance.recordError`.
  - Optionnel : Sentry via `sentry_flutter` si préféré.
- **Fichiers** : `pubspec.yaml`, `lib/main.dart`, `android/build.gradle.kts` (plugin Firebase).

### 16. CI/CD GitHub Actions
- **Contexte** : Pas de CI. `run_dev.bat` existe mais pas d'automatisation de build/test.
- **Livrable** :
  - `.github/workflows/flutter_ci.yml` :
    - Trigger : push + PR sur `main`/`develop`.
    - Steps : checkout → setup Flutter → `flutter pub get` → `flutter analyze` → `flutter test` → `flutter build apk --debug` (artifact).
  - Badge CI dans le README.
- **Fichiers** : `.github/workflows/flutter_ci.yml` (nouveau).

### 17. Docker / scripts (justfile / make)
- **Contexte** : `run_dev.bat` fonctionne mais est Windows-only. Pas d'équivalent Linux/Mac ni de Makefile/Justfile.
- **Livrable** :
  - `justfile` (ou `Makefile`) :
    - `just run` → lance l'app avec les dart-define depuis `.env.dev`.
    - `just test` → exécute les tests.
    - `just build-apk` → build release APK.
    - `just lint` → `flutter analyze`.
  - `scripts/run_dev.sh` pour Linux/Mac.
- **Fichiers** : `justfile` (nouveau), `scripts/run_dev.sh` (nouveau), `transitci/run_dev.bat` (garder).

### 18. Rotation des clés (Supabase + Google Maps)
- **Contexte** : Clés Supabase dans `supabase_config.dart` (durcies dans le code client). Google Maps key injectée via env var mais pas de rotation planifiée.
- **Livrable** :
  - Documenter dans `docs/security.md` le flux de rotation :
    - Supabase : créer une nouvelle clé anon dans le dashboard → mettre à jour `.env.dev` + CI secrets → déployer.
    - Google Maps : même flux via Google Cloud Console.
  - Ajouter un checksum/hash des clés dans `build.gradle.kts` pour détecter les clés expirées.
- **Fichiers** : `docs/security.md` (nouveau), `android/app/build.gradle.kts`.

---

## Ordre d'exécution recommandé

```
Semaine 1 (P0)
├── 1. Android namespace + release signing
├── 2. GTFS pagination + lazy loading
├── 3. Watchdog Supabase + fallback + indicateur visuel
└── 4. Cache hors-ligne (Hive)

Semaine 2 (P0 suite + P1)
├── 5. Réduire rebuilds home_screen.dart
├── 6. Favoris / Historique
├── 7. Horaires temps réel
└── 8. Notifications

Semaine 3 (P1 suite)
├── 9. Comparaison transport (vue tableau)
└── 10. Tests unitaires (RoutingService, GtfsLoader, ClusterService)

Semaine 4 (P2)
├── 11. Navigation vocale
├── 12. Partage d'itinéraire
├── 13. Accessibilité
└── 14. Mode chauffeur complet

Semaine 5 (P3)
├── 15. Observabilité
├── 16. CI/CD GitHub Actions
├── 17. Docker / justfile
└── 18. Rotation clés
```

---

## Dépendances à ajouter (pubspec.yaml)

```yaml
dependencies:
  hive: ^2.2.3
  hive_flutter: ^1.1.0
  connectivity_plus: ^5.0.2
  flutter_local_notifications: ^17.0.0
  flutter_tts: ^3.8.5
  screenshot: ^2.1.0
  firebase_core: ^2.24.0
  firebase_crashlytics: ^3.4.0
  sentry_flutter: ^8.0.0       # optionnel

dev_dependencies:
  mocktail: ^1.0.0
  build_runner: ^2.4.0
```
