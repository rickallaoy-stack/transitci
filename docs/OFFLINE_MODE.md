# Mode hors ligne (cache Hive)

## Principe

Toutes les données de transport chargées depuis Supabase sont persistées
localement dans une box Hive (`transit_offline_v1`). Si un appel réseau échoue
(pas de connexion, projet Supabase injoignable, timeout), l'application relit
la dernière version connue au lieu d'afficher une carte vide.

```
Requête Supabase ──succès──► écrire dans Hive ──► afficher
        │
        └──échec──► lire Hive ──► afficher + bandeau « Hors ligne »
```

## Données mises en cache

| Clé Hive | Contenu | Écrite par |
|---|---|---|
| `lignes` | Lignes Supabase enrichies (`Ligne.toJson`) | `SupabaseService.getLignes` |
| `lignes_sotra` | Terminus SOTRA bruts pour les marqueurs | `SupabaseService.getLignesSotra` |
| `arrets` | Arrêts / gares (`arrets`) | `ArretService` |
| `ligne_arrets` | Table de jonction ligne ↔ arrêt | `ArretService` |
| `saved_at` | Horodatage de la dernière synchro réussie | `OfflineCacheService` |

Les données **live** (`vehicules_live`) ne sont volontairement pas cachées :
une position périmée serait plus trompeuse qu'une absence de position.

## Comportement au démarrage

1. `OfflineCacheService.init()` ouvre la box Hive (dans `main.dart`).
2. `HomeScreen` affiche immédiatement le cache s'il existe, puis lance le
   rafraîchissement réseau en arrière-plan.
3. En cas d'échec réseau, le bandeau ambre de l'en-tête indique
   « Hors ligne — données du JJ/MM à HH:MM ».
4. `Supabase.initialize` est protégé par un `try/catch` : une URL morte ne
   bloque plus le démarrage, les services basculent sur le cache.

## Forcer un rafraîchissement / vider le cache

Le cache est réécrit à chaque requête réussie. Pour le vider manuellement
(ex. changement de projet Supabase) :

```dart
await OfflineCacheService.instance.clear();
```

Il n'y a pas de bouton « vider le cache » dans l'UI pour l'instant.

## Limites

- Premier lancement sans réseau : aucun cache, donc pas de lignes Supabase.
  Les lignes GTFS embarquées restent disponibles (elles sont dans les assets).
- Le cache n'a pas d'expiration : une donnée peut être ancienne. C'est
  pour cela que la date de dernière synchro est affichée.
- L'assistant IA et la météo restent dépendants du réseau (edge functions).
