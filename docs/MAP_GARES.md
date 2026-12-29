# Affichage des gares sur la carte d'accueil

## Objectif

Voir les gares dès l'ouverture de l'écran d'accueil, avec leur nom lisible, et
pouvoir agir directement depuis la carte (ouvrir la fiche d'une gare puis
« Aller ici ») sans passer par la recherche.

## Ce qui a été changé

Avant, chaque gare était un `Symbol` MapLibre ajouté/supprimé un par un à chaque
déplacement de caméra (jusqu'à 150 symboles, plus les images de clusters créées
à la volée). Sur un appareil modeste, cette rafale d'appels natifs saturait la
carte et provoquait un crash au rafraîchissement.

Désormais :

- `ClusterService` **dédoublonne** les gares (une gare desservie par plusieurs
  lignes devient un seul point, avec les lignes et le tarif le plus bas).
- `GaresMapLayer` pousse **une seule `FeatureCollection` GeoJSON** dans une
  source MapLibre (`gares_source`), incluant les gares du réseau et les arrêts
  signalés par la communauté (`ArretSignale`).
- Les badges sont dessinés au **Canvas** en haute densité (`2x` et `3x`) par
  `MapAnnotationManager.registerGareBadges` (10 images enregistrées une seule
  fois par chargement de style, mises en cache en mémoire) à partir d'une table
  de configuration par mode (`transportModeBadges`, clé libre `String`) :
  - **SOTRA** : carré arrondi bleu + bus de face ;
  - **Gbaka** : hexagone vert émeraude + minibus de profil ;
  - **Woro-Woro** (`woroWoro` / `woro_woro` / `warren`) : cercle orange + taxi à enseigne ;
  - **Terminus / Hub** : variante agrandie (+35 %) à double anneau + socle ;
  - **Communauté** : losange plein sarcelle + coche ✓ (`valide`), losange à
    contour en tirets violet + horloge (`en_attente`) ;
  - **Mode inconnu ou prévu inactif** (`metro`, `bateau_bus`, `yango`…) :
    badge neutre ardoise.
- Quatre `SymbolLayer` natifs empilés de bas en haut (pour le placement inverse
  des collisions MapLibre) rendent le tout :
  - `gares_label` : noms des arrêts ordinaires (`minzoom: 14.5`) ;
  - `gares_terminus_label` : noms des terminus (`minzoom: 13.0`) ;
  - `gares_badges` : badges standards et communautaires (`iconImage: ['get', 'icon']`) ;
  - `gares_terminus` : badges terminus prioritaires (`iconImage: ['get', 'icon']`).
- La taille des badges est interpolée selon le zoom (`iconSize`) et respecte
  `ExplorerGraphicsQuality` (mode Économe : badges plats sans ombre) ainsi que
  les 3 ambiances (`day`, `twilight`, `night`) en ajustant contour/ombre sans
  changer la couleur du mode.
- Un rafraîchissement = un seul `setGeoJsonSource`, jamais des centaines
  d'ajouts/suppressions, et aucun `removeLayer` au changement d'ambiance.
- Le toucher passe par `queryRenderedFeaturesInRect` (zone de 22 px) sur
  `GaresMapLayer.hitLayerIds` (`gares_terminus`, `gares_badges`,
  `gares_terminus_label`, `gares_label`) : toucher un badge ou son libellé ouvre
  la fiche de la gare avec le bouton « Aller ici ».

## Fichiers

- `lib/core/map_annotation_manager.dart` : table de configuration des modes
  (`transportModeBadges`) et rendu Canvas haute densité (`2x`/`3x`) des badges.
- `lib/core/gares_map_layer.dart` : source GeoJSON, 4 `SymbolLayer`, hit-test.
- `lib/services/cluster_service.dart` : construction, dédoublonnage,
  filtrage/plafonnement selon le zoom.
- `lib/screens/home_screen.dart` & `lib/screens/navigation_screen.dart` :
  installation des couches au chargement du style, synchronisation qualité/ambiance
  et gestion du tap carte.

## Limites connues

- Les gares proviennent des lignes GTFS/mock et des lignes SOTRA Supabase. Tant
  que `ligne_arrets` est vide en base, les correspondances fines entre lignes ne
  sont pas disponibles.
- Le rendu des libellés dépend des glyphes du style MapTiler (`Open Sans
  Regular`). Si le style change de fournisseur, adapter `textFont`.
- Validation sur appareil physique restant à faire (aucun émulateur Android
  disponible dans l'environnement de développement actuel).
