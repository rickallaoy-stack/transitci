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
  source MapLibre (`gares_source`).
- Quatre couches natives rendent le tout :
  - `gares_halo` : halo doux coloré par type ;
  - `gares_cercle` : pastille colorée avec liseré blanc ;
  - `gares_terminus` : anneau autour des terminus ;
  - `gares_label` : nom de la gare, avec halo pour la lisibilité. MapLibre gère
    lui-même les collisions, donc les libellés ne se superposent pas.
- Un rafraîchissement = un seul `setGeoJsonSource`, jamais des centaines
  d'ajouts/suppressions.
- Les libellés apparaissent à partir du zoom `12.5` ; en dessous, seules les
  pastilles restent visibles pour ne pas surcharger la carte.
- Le toucher passe par `queryRenderedFeaturesInRect` (zone de 22 px) : une
  pastille ou son libellé ouvre la fiche de la gare, avec le bouton « Aller ici ».

## Fichiers

- `lib/core/gares_map_layer.dart` : source GeoJSON, couches, hit-test.
- `lib/services/cluster_service.dart` : construction, dédoublonnage,
  filtrage/plafonnement selon le zoom.
- `lib/screens/home_screen.dart` : installation des couches au chargement du
  style et gestion du tap carte.

## Limites connues

- Les gares proviennent des lignes GTFS/mock et des lignes SOTRA Supabase. Tant
  que `ligne_arrets` est vide en base, les correspondances fines entre lignes ne
  sont pas disponibles.
- Le rendu des libellés dépend des glyphes du style MapTiler (`Open Sans
  Regular`). Si le style change de fournisseur, adapter `textFont`.
- Validation sur appareil physique restant à faire (aucun émulateur Android
  disponible dans l'environnement de développement actuel).
