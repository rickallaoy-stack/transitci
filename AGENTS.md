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
- [ ] Étape 2
- [ ] Étape 3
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
- À traiter avant publication : `.env` empaqueté dans les assets, release signée en debug,
  route chauffeur sans garde d'authentification, RLS Supabase à auditer,
  dépendance Gemini peu maintenue, incohérences de contraintes SDK dans `pubspec.yaml`.
- Quotas MapTiler : éviter de rendre Satellite/Hybride le style par défaut.

## 8. Journal des décisions

Ajouter une ligne par décision importante (date, décision, raison).

- 2026-12-11 — Palette **« Lagune & Pierre »** retenue pour `ExplorerTheme` (`day`, `twilight`, `night`) et `navigationMode: true` dans `MapConfig.loadExplorerStyle` : sépare immédiatement sol neutre, bâtiments pierre-ardoise nuancés par hauteur et routes blanches/ambrées, sans concurrencer les futurs badges de gares ni nécessiter de `removeLayer` en navigation.
- 2026-12-11 — Sélecteur d'ambiance 4 modes (Option 1 : pill + menu ancré `Auto / Jour / Crépuscule / Nuit`) avec `SettingsService.ambienceModeNotifier` comme source de vérité unique et minuteur 5 min en mode Auto ne rechargeant le style que si l'ambiance résolue change : évite les rechargements MapLibre intermédiaires et toute désynchronisation entre accueil, navigation et réglages.
