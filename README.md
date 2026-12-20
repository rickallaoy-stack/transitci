# TransitCI

**Application de mobilité urbaine multimodale pour Abidjan (Côte d'Ivoire)** — comparaison d'itinéraires (SOTRA, Gbaka, Woro-Woro, marche à pied), cartographie MapLibre 3D, suivi temps réel Supabase, cache hors-ligne et assistant IA **TransitBot**.

> **Démo Web en ligne** : [https://transitci.vercel.app](https://transitci.vercel.app)

---

## Fonctionnalités principales

- **Cartographie MapLibre & 3D** : bâtiments 3D, affichage natif des gares par couches GeoJSON (`SymbolLayer`), badges vectoriels Canvas haute densité (`2x`/`3x`) par mode de transport et 3 ambiances automatiques selon l'heure UTC d'Abidjan (Jour, Crépuscule, Nuit).
- **Routing multimodal intelligent** : comparaison de trajets selon la durée, le coût et les correspondances (SOTRA, Gbaka, Woro-Woro, marche à pied plafonnée).
- **Assistant IA (TransitBot)** : guide conversationnel pour planifier un trajet et répondre aux questions sur le réseau (intégré via Google Gemini / proxy sécurisé Supabase).
- **Espaces Passager & Chauffeur** : navigation guidée pas à pas côté passager, diffusion de position GPS temps réel sécurisée par **Row Level Security (RLS)** côté chauffeur.
- **Mode Offline-First** : démarrage rapide sur cache local **Hive** avec détection automatique de l'état réseau.

---

## Stack technique

- **Mobile & Web** : Flutter / Dart
- **Cartographie & Géolocalisation** : MapLibre GL, GeoJSON, GTFS, Geolocator, Nominatim
- **Backend & Temps réel** : Supabase (PostgreSQL, Auth, Realtime, Edge Functions, RLS)
- **Stockage hors-ligne** : Hive, SharedPreferences
- **IA** : Google Generative AI (Gemini)
- **Qualité & Déploiement** : GitHub Actions (`flutter analyze` + `flutter test`), Vercel (Web)

---

## Démarrage rapide

```bash
flutter pub get

# Lancer avec vos variables Supabase (ou en mode démo)
flutter run \
  --dart-define=SUPABASE_URL=https://votre-projet.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=votre-cle-anon
```

Pour plus de détails, voir [docs/MAP_GARES.md](docs/MAP_GARES.md), [docs/IMPROVEMENT_PLAN.md](docs/IMPROVEMENT_PLAN.md) et [SECURITY.md](SECURITY.md).
