# Jev (TypeSafe AI) — décisions structurées

## Pourquoi Jev ne remplace pas Gemini

Jev est un modèle « System One » : il ne rédige pas de texte. Il répond à des
questions typées sur un état fourni, avec une probabilité calibrée :

| Primitive | Réponse |
|---|---|
| `noul` | probabilité que la réponse soit « oui » (0 → 1) |
| `choice` | une option parmi une liste + confiance + probabilités |
| `score` | une note pondérée sur une échelle + confiance |

TransitBot reste donc basé sur Gemini (chat textuel). Jev sert aux **décisions**
que l'application doit prendre : classer des itinéraires, détecter une
intention, évaluer la plausibilité d'un arrêt signalé.

## Architecture

```
Flutter (JevService)
   │  POST /functions/v1/jev-proxy   (apikey du projet)
   ▼
Supabase Edge Function  ──►  https://api.typesafe.ai/v1/systemone
   │                          Authorization: Bearer <JEV_API_KEY>
   ▼
{ answers: { ... }, model, usage }
```

La clé `JEV_API_KEY` n'est jamais embarquée dans l'application.

## Déploiement (quand l'accès TypeSafe est disponible)

```powershell
npx supabase login
npx supabase link --project-ref <ref>
npx supabase secrets set JEV_API_KEY=<clé TypeSafe>
npx supabase functions deploy jev-proxy
```

Optionnel : surcharger l'URL avec `JEV_API_URL` (utile pour un environnement de
test TypeSafe).

Vérification rapide :

```powershell
curl "https://<ref>.supabase.co/functions/v1/jev-proxy" `
  -H "apikey: <publishable_key>" `
  -H "Content-Type: application/json" `
  -d '{\"model\":\"jev-latest\",\"state\":\"Je veux aller a Cocody\",\"questions\":{\"intent\":{\"type\":\"choice\",\"instructions\":\"Quelle est l intention ?\",\"criteria\":{\"recherche\":\"Chercher un itineraire\",\"autre\":\"Autre chose\"}}}}'
```

## Activation dans l'application

Le service est **désactivé par défaut**. Il faut compiler avec :

```powershell
flutter run --dart-define=JEV_ENABLED=true
```

`JevService.isEnabled` exige aussi que `SUPABASE_URL` et
`SUPABASE_PUBLISHABLE_KEY` soient définis. Sinon, tous les appels renvoient
`null` sans réseau.

## API Dart

```dart
// Oui / non
final probable = await JevService.noul(
  state: 'Le message « je suis à Adjamé » indique une position ?',
  instructions: 'Le texte décrit-il une position géographique ?',
);

// Choix parmi des options
final choix = await JevService.choice(
  state: messageUtilisateur,
  instructions: 'Quelle action l’utilisateur demande-t-il ?',
  criteria: {
    'itineraire': 'Chercher un trajet',
    'signaler': 'Signaler un problème ou un arrêt',
    'aide': 'Demander de l’aide',
  },
);
if (choix != null && choix.confidence > 0.7) {
  // agir ; sinon, laisser Gemini répondre normalement
}

// Classement d’itinéraires (une seule requête)
final classement = await JevService.rank(
  state: {
    'destination': 'Cocody',
    'priorite': 'équilibre',
    'heure': '18:30',
    'trafic': 'dense',
  },
  options: {
    't1': 'Gbaka Adjamé → Cocody, 25 min, 300 FCFA, 1 correspondance',
    't2': 'Woro-woro direct, 35 min, 1000 FCFA, 0 correspondance',
  },
  instructions: 'Classe ces trajets pour un passager pressé mais économe.',
);
// classement!.first.id == meilleure option
```

## Règles d'intégration

1. **Toujours un fallback local.** Si `JevService` renvoie `null`, l'app garde
   son tri/score existant. Aucune fonctionnalité ne doit dépendre de Jev.
2. **Confiance minimale.** Pour agir automatiquement, exiger par exemple
   `confidence >= 0.7` ; sinon demander confirmation ou laisser Gemini.
3. **Pas de données personnelles.** Ne pas envoyer téléphone, e-mail, nom de
   chauffeur ou position exacte de l'utilisateur dans `state`. Envoyer des
   agrégats (quartier, distance arrondie, prix, durée).
4. **Coût/latence.** Jev est annoncé à ~100–500 ms. Une requête `rank` avec
   8 options reste une seule requête HTTP.

## État actuel

- Proxy `supabase/functions/jev-proxy/index.ts` : prêt.
- Client `lib/services/jev_service.dart` : prêt (feature flag off).
- Intégration UI (filtre « IA » dans les résultats) : à faire une fois la clé
  disponible, pour éviter un bouton inactif en production.
