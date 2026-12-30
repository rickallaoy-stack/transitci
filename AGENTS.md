# AGENTS.md — TransitCI

> Fichier lu par l'agent de code (Antigravity, opencode…) au début de chaque session.
> Mets à jour la section « État d'avancement » à la fin de chaque étape.

## 1. Le projet

TransitCI est une app Flutter de transport urbain pour Abidjan : calcul d'itinéraires
multimodaux (Woro-Woro, Gbaka, SOTRA, Yango), carte, suivi de trajet, véhicules en direct,
assistant IA (TransitBot).

- Public cible : utilisateurs d'Abidjan, souvent sur Android entrée/milieu de gamme.
- Appareil de référence pour les performances : **Samsung Galaxy A15 (Mali-G57)**.
- Objectifs : 60 FPS sur l'A15, ouverture de la carte en moins de 2 s, aucune saccade
  sur les véhicules, zoom/rotation instantanés.

## 2. Stack et fichiers clés

- Flutter / Dart, `maplibre_gl`, tuiles vectorielles MapTiler (OpenMapTiles v3).
- Backend : Supabase (véhicules live, lignes, arrêts). Routage : algorithme multi-segments
  maison + OSRM pour la marche. IA : Gemini (peut changer).
- Style de carte : `assets/map_style/explorer.json`
- Thème et ambiances (day / twilight / night) : `lib/core/theme/explorer_theme.dart`
- Config carte : `lib/core/map_config.dart`
- Marqueurs dessinés au Canvas : `lib/core/map_annotation_manager.dart`
- Couche des gares (GeoJSON + couches natives) : `lib/core/gares_map_layer.dart`
  (doc : `docs/MAP_GARES.md`)
- Écrans : `lib/screens/home_screen.dart`, `lib/screens/navigation_screen.dart`,
  `lib/screens/navigation/navigation_bottom_panel.dart`, `lib/screens/home/*`
- Navigation : `lib/services/navigation_service.dart`
- Assistant : `lib/widgets/ai_guide_overlay.dart`
- Animations : `assets/lottie/` (~28 fichiers, un seul utilisé aujourd'hui : `car_search.json`)

## 3. Règles de travail (à respecter à chaque session)

1. **Une session = une étape.** Ne traite que l'étape demandée.
2. **Avant de modifier**, liste les fichiers que tu vas toucher et ce que tu vas changer.
   Si tu dois toucher plus de fichiers que prévu, arrête-toi et explique pourquoi.
3. **Pas de réécriture complète d'un fichier.** Pour `explorer.json` et les gros fichiers
   Dart, fais des modifications ciblées.
4. **Ne change pas les versions de Gradle / AGP / Kotlin / Flutter** sauf si l'étape
   l'exige. Ne mets pas à jour les dépendances « au passage ».
5. **Ne commit jamais de secrets** : clés API, `.env`, clés de signature. Les clés passent
   par `--dart-define` ou les fichiers locaux ignorés par Git.
6. **Ne jamais appeler `removeLayer` pendant un changement de style** (erreur
   `STYLE_NOT_READY`). Laisse `_onStyleLoaded` restaurer l'état (mode 3D, couches).
7. Après chaque modification : `flutter analyze` doit rester à **0 erreur, 0 warning**.
   Lance `flutter test` et signale les échecs (un échec préexistant connu :
   `test/routing_service_test.dart`).
8. Respecte `ExplorerGraphicsQuality` (Élevée / Auto / Économe) : toute nouveauté coûteuse
   (couches, animations, marqueurs) doit se réduire ou se désactiver en mode Économe.
9. Vérifie le rendu : lance l'app (émulateur ou web) et décris ce qui a changé.
10. À la fin : résume ce qui a été fait, ce qui reste, et propose un message de commit.

## 4. Conventions de design

- Style « explorer » : ville lisible, ambiance jeu vidéo douce, jamais surchargée.
- Les **arrêts et gares sont l'information principale** : fond de carte, routes et POI
  restent discrets et ne doivent jamais masquer les marqueurs.
- Les POI n'apparaissent qu'à partir d'un zoom élevé.
- Modes de transport : SOTRA (bleu, bus), Gbaka (vert émeraude, minibus),
  Woro-Woro (orange, taxi), Yango (jaune/noir, voiture).
- Texte et interface en français ; accessibilité : l'app doit rester utilisable avec
  très peu de lecture (icônes claires, couleurs par mode).

## 5. Feuille de route (une étape = une session)

| # | Étape | Fichiers principaux |
|---|-------|---------------------|
| 1 | Hiérarchie routière dans `explorer.json` (autoroutes, axes principaux, rues, piétons en pointillés, ponts, rails) avec les 3 palettes | `explorer.json`, `explorer_theme.dart` |
| 1 bis | Lisibilité de la carte : palette « Lagune & Pierre », terrain (forêt, plages, sport), bâtiments 3D progressifs & discrets en navigation, libellés filtrés | `explorer.json`, `explorer_theme.dart`, `map_config.dart`, `navigation_screen.dart` |
| 1 ter | Ambiance crépuscule + mode Auto selon l'heure d'Abidjan (UTC+0), sélecteur 4 modes (`Auto / Jour / Crépuscule / Nuit`), source de vérité unique | `explorer_theme.dart`, `settings_service.dart`, `home_header.dart`, `home_screen.dart`, `navigation_screen.dart`, `settings_screen.dart` |
| 2 | Marqueurs de gares : `SymbolLayer` avec badges par mode (au lieu des `CircleLayer`) | `gares_map_layer.dart`, `map_annotation_manager.dart` |
| 3 | Véhicules live : icône distincte de la position utilisateur, orientée, indicateur LIVE | `home_screen.dart` |
| 4 | `SuiviAnimationWidget` : animations Lottie existantes dans le suivi et à l'arrivée, interface prête pour Rive | `navigation_screen.dart`, `navigation_bottom_panel.dart` |
| 5 | Clustering GeoJSON natif + filtres par mode (Tous / Woro-Woro / Gbaka / SOTRA / Yango) | `gares_map_layer.dart`, `home_map_controls.dart` |
| 6 | POI et communes, très discrets, zoom élevé uniquement | `explorer.json` |
| 7 | Rive réel (`.riv` + State Machine), TransitBot animé, écran d'arrivée | `ai_guide_overlay.dart`, `navigation_screen.dart` |

Priorités produit en parallèle (à ne pas oublier) : gares accessibles sans lire/écrire,
mode hors ligne (Hive), exactitude des données, moteur de choix selon mode et budget.

## 6. État d'avancement

Mettre à jour à la fin de chaque session.

- [x] Étape 1 — Hiérarchie routière dans `explorer.json` (13 couches) et 3 palettes (`day`, `twilight`, `night`)
- [x] Étape 1 bis — Lisibilité de la carte : palette « Lagune & Pierre », terrain distinct, bâtiments 3D progressifs (et discrets en `navigationMode`), noms de rues filtrés
- [x] Étape 1 ter — Ambiance crépuscule activée + mode Auto (Abidjan UTC+0 : 5h30–6h30 aube, 6h30–17h30 jour, 17h30–19h00 coucher, 19h00–5h30 nuit), sélecteur 4 modes (`Auto / Jour / Crépuscule / Nuit`) et `SettingsService.ambienceModeNotifier`
- [x] Étape 2 — Marqueurs de gares en `SymbolLayer` natifs avec badges Canvas haute densité (`2x`/`3x`) pilotés par table de configuration (`sotra`, `gbaka`, `woroWoro` + alias `woro_woro`/`warren`, `metro`/`bateau_bus` prévus inactifs → neutre, sans Yango), variantes terminus (double anneau + socle), badges communautaires en losange (`valide` plein / `en_attente` tirets), mode Économe sans ombre et adaptation aux 3 ambiances
- [x] Chantier T1 — Modèle de données des taxis partagés (`FamilleTaxiPartage`, `commune`, `places` calculé, `communeCouleurs` vide + normalisation de clé, extraction `agency_name` dans `GtfsLoader` avec Choix A `inconnue` pour `Woro-woro Banalisé`, versionnement du cache Hive `lignes_schema_version = 2`)
- [x] Chantier 1a — Correctifs P0 côté application uniquement (sans Supabase, sans M-01 reporté à l'étape 3) : `docs/AUDIT_COMPLET.md` ajouté à `.gitignore`, route `/settings` câblée (`SettingsScreen` + accès `TutorialScreen`), `debugPrint` neutralisé en `kReleaseMode` (+ retrait du `print()` de `GpsService`), correction `setState during build` et rebuilds 60 Hz sur `HomeBottomPanel`/`NavigationBottomPanel`, garde `_styleLoaded = false` / `_garesLayer = null` avant `setStyle` (`HomeScreen`/`NavigationScreen`)
- [x] Chantier 1b — Sécurité backend Supabase : migration idempotente (`20261229000000_security_hardening_1b.sql`, miroir `sql_editor/09_security_hardening_1b.sql` et `09_rollback_1b.sql`), RLS + `service_role` + `pg_advisory_xact_lock` sur le rate-limit persistant, durcissement des droits (`evaluations`, `ligne_arrets`, `vehicules_live`, `arrets_signales`), `verify_jwt = false` + rate-limit DB fail-closed (`SUPABASE_SECRET_KEYS`, IP/min, IP/jour, global/jour) et `readJson` streaming dans `_shared/security.ts`, allowlists strictes (`gemini-flash-latest`, `gemini-3.5-flash-lite` ; `jev-latest`), arrondi météo à 2 décimales et 9 tests (`supabase/tests/edge_security.test.ts`)
- [x] Étape 3 — Véhicules en direct + correctif M-01 : 4 sprites Canvas directionnels haute densité (`2x`/`3x`, orientés Nord = `0°`, distincts de `user_position_marker` et des badges de gares, sans ombre en Économe, adaptés aux 3 ambiances), synchronisation in-place (`updateSymbol`) avec suppression des véhicules disparus et reset sans `removeSymbol` au changement de style, orientation via `heading` ou cap calculé, pilule discrète `LIVE · N` dans `HomeHeader` (statique en Économe) et 5 tests (`test/live_vehicles_test.dart`) ; correctif clic Web (`enableInteraction: false` sur `GaresMapLayer` + garde overlays `_shouldIgnoreMapTap`)
- [x] « Voir le trajet » — V1 (logique pure, sans UI) : `Ligne.shapeId` + `routeKey`, extraction `shape_id` dans `GtfsLoader`, cache Hive v3 (invalidation automatique depuis v2), `GtfsShapeService` à la demande (tranches ~8 ms `Stopwatch`, partage de `Future` + retry après erreur, BOM/CRLF, cache LRU, log debug durée totale + tranche max), `LinePreviewService` (correspondances par route distincte libellées `N lignes`, arrêts principaux, garde SOTRA sans tracé, `calculerBounds`) et 8 nouveaux tests (`test/line_preview_service_test.dart`, `test/offline_cache_service_test.dart`)
- [x] « Voir le trajet » — V2 (accès depuis une gare, sans tracé carte V3) : `ligneIds` sur `ArretClusterItem` et transport GeoJSON dans `GaresMapLayer` (`construireGeoJson` / `hitTest`), `RouteDirectionGroup` + `LinePreviewService.regrouperRoutesPourGare` (regroupement aller/retour par `routeKey`, compteur `"N lignes à moins de 200 m"`), bouton « Voir le trajet » à côté de « Aller ici » dans la fiche gare (`HomeScreen`), sélecteur défilant avec recherche (`GareRoutePickerSheet`), lignes sans tracé désactivées avec courte explication, et aperçu V2 (`LinePreviewV2Sheet` : chargement à la demande + arrêts principaux + bascule Aller/Retour + mention V3)
- [ ] Étape 4
- [ ] Étape 5
- [ ] Étape 6
- [ ] Étape 7

Déjà fait avant cette feuille de route :
- Carte des gares refaite en GeoJSON + 4 couches natives (`gares_source`).
- Thème explorer, avatar joueur, relais/arènes, HUD, mode nuit/jour manuel avec 3D.
- Bâtiments 3D (`fill-extrusion`) et bascule hybride/3D.
- Tap sur une gare → bottom sheet (nom, ligne, prix, bouton « Aller ici »).
- `flutter analyze` à 0 erreur / 0 warning.

## 7. Points de vigilance connus

- En mode crépuscule (`twilight`), les surfaces UI (panneau du bas, HUD, barre de navigation, écrans secondaires) restent en thème clair blanc pur et le dégradé haut `HomeScreen`/`NavigationScreen` reste blanc translucide (`0xCCFFFFFF`) : lisible mais perfectible si l'on souhaite une teinte crème/dorée dédiée au crépuscule.
- Un widget Rive ne peut pas être placé dans la couche GL de MapLibre : il va dans le
  panneau de suivi, la modale d'arrivée ou un overlay Flutter.
- À traiter avant publication : ProGuard/minification Android, `android:allowBackup="false"`,
  identifiant de bundle iOS, politique de confidentialité et suppression de compte,
  migration `hive` v2 → `hive_ce`, incohérences de contraintes SDK dans `pubspec.yaml`.
- Quotas MapTiler : éviter de rendre Satellite/Hybride le style par défaut.

## 8. Journal des décisions

Ajouter une ligne par décision importante (date, décision, raison).

- 2026-12-11 — Palette **« Lagune & Pierre »** retenue pour `ExplorerTheme` (`day`, `twilight`, `night`) et `navigationMode: true` dans `MapConfig.loadExplorerStyle` : sépare immédiatement sol neutre, bâtiments pierre-ardoise nuancés par hauteur et routes blanches/ambrées, sans concurrencer les futurs badges de gares ni nécessiter de `removeLayer` en navigation.
- 2026-12-11 — Sélecteur d'ambiance 4 modes (Option 1 : pill + menu ancré `Auto / Jour / Crépuscule / Nuit`) avec `SettingsService.ambienceModeNotifier` comme source de vérité unique et minuteur 5 min en mode Auto ne rechargeant le style que si l'ambiance résolue change : évite les rechargements MapLibre intermédiaires et toute désynchronisation entre accueil, navigation et réglages.
- 2026-12-11 — Badges de gares **Option A** pilotés par une table `Map<String, TransportModeBadgeConfig>` à clé libre (sans enum fermé ni Yango ; `metro` et `bateau_bus` prévus inactifs → badge neutre ; arrêts communautaires en losange plein/tirets) et 4 `SymbolLayer` empilés libellés-sous-badges (`gares_label` → `gares_terminus_label` → `gares_badges` → `gares_terminus`) : préserve la fluidité GeoJSON, garantit l'affichage conjoint badge + nom au zoom 17 et rend l'ajout d'un mode trivial (1 entrée).
- 2026-12-12 — Chantier taxis partagés : T1 modèle et extraction depuis `agency_name` (sans migration, `Woro-woro Banalisé` en `inconnue` en attente de validation terrain, `places` accesseur calculé, cache Hive versionné v2), T2 routage (embarquement sur ligne vs en gare, limite à la commune), T3 migration Supabase (`places`, `commune`, mode d'arrêt, élargir les `CHECK` pour `metro` et `bateau_bus`).
- 2026-12-13 — Audit complet scindé en **Chantier 1a** (correctifs P0 app uniquement, sans Supabase, M-01 reporté à l'étape 3) et **Chantier 1b** (sécurité backend par migrations relues/appliquées manuellement) ; `docs/AUDIT_COMPLET.md` exclu de Git via `.gitignore` ; `assets/gtfs/shapes.txt` conservé pour parsing ultérieur à la demande (pas au démarrage).
- 2026-12-29 — **Chantier 1b** validé : Edge Functions publiques passagers en `verify_jwt = false` protégées par `hasValidProjectKey` + rate-limit persistant DB fail-closed (`SUPABASE_SECRET_KEYS` sans `Bearer` pour `sb_secret_`, ordre strict `apikey → IP/min → validation corps → IP/jour → global/jour → appel externe` pour ne pas consommer les quotas journaliers sur requêtes invalides), allowlist Gemini réduite à `gemini-flash-latest` et `gemini-3.5-flash-lite` (retrait des modèles 2.0/2.5 dépréciés), et remote principal fixé sur `stack` (`rickallaoy-stack/transitci`).
- 2026-12-29 — **Étape 3 (véhicules live + M-01)** : véhicules colorés par mode issu de `lignes.type` (`sotra`, `gbaka`, `woro_woro`/`warren`, neutre si inconnu — sans couleur de commune inventée tant que T1 bis/T3 ne sont pas en base), sprites Canvas en goutte directionnelle orientée par `heading` (ou cap calculé si déplacement ≥ 8 m), et synchro in-place via `MapAnnotationManager.syncLiveVehicles` pour éliminer la fuite de symboles toutes les 30 s.
- 2026-12-30 — **« Voir le trajet » (V1 → V4)** : Option 1 retenue (`assets/gtfs/shapes.txt` unique indexé à la demande par tranches de ~8 ms via `Stopwatch` avec partage de `Future`, plutôt que 963 fichiers prédécoupés), cache Hive passé en v3 pour `shapeId`, correspondances comptées par route distincte (`routeKey`) avec libellé strict `"N lignes à moins de 200 m"` (jamais « affluence »), regroupement aller/retour par `routeKey` vérifié exact (490/490 routes GTFS), et tracé désactivé avec courte explication sur SOTRA sans arrêts intermédiaires.
- 2026-12-30 — **Déploiement Edge Functions 1b (`desimglykeozmxwdinyo`)** : `serveIfDeno` corrigé (`deno.serve((req) => handler(req))` pour ne pas transmettre `Deno.ServeHandlerInfo` comme `fetchImpl`), logs de diagnostic stricts sans secrets dans `_shared/security.ts` et `gemini-proxy`, et résilience `503` dans `gemini-proxy` (1 réessai sur le modèle demandé + 1 repli sur `gemini-3.5-flash-lite` uniquement sur `503`, jamais sur `4xx`, budget total `34 s` < `42 s` client, sans recompter les quotas) ; 14/14 tests `edge_security.test.ts` verts ; `weather-proxy` et `gemini-proxy` validés en **HTTP 200** (`jev-proxy` non déployé car `JEV_API_KEY` absent).
