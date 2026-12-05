# Restauration de la base Transit CI

## Contexte

- Projet Supabase d'origine **supprimé** : `wkljpkv4rsgv300cpvpgww.supabase.co`
  et `hrhdddtwnnipodqiszbo.supabase.co` renvoient NXDOMAIN (DNS).
- Le seul artefact restant est `db_cluster-20-08-2026@08-26-05.backup.gz`
  (dump SQL de 416 Ko, projet `hrhdddtwnnipodqiszbo`).
- Ce dossier contient le paquet de restauration validé sur PostgreSQL 18 local.

## Contenu restauré

| Élément | Détail |
|---|---|
| Tables `public` | 10 (lignes, arrets, ligne_arrets, arrets_signales, chauffeurs, vehicules_live, sessions_service, activites_chauffeur, trajets_historique, evaluations) |
| Vues | 3 (`note_moyenne`, `stats_jour`, `temps_actif_jour`) |
| Policies RLS | 17 |
| Données | 123 lignes, 43 arrêts |
| Non restauré | comptes `auth.users` / chauffeurs, positions live, sessions, trajets (liés aux comptes) |
| Vide dans le dump source | `ligne_arrets` (0 ligne) |

Corrections intégrées par rapport au dump :

1. `vehicules_live` : contrainte `UNIQUE (chauffeur_id)` — sinon l'upsert
   `onConflict: 'chauffeur_id'` du mode chauffeur échoue.
2. `arrets_signales` : table créée (absente du dump alors que l'app l'utilise).
3. Policies dédupliquées et vues en `security_invoker = true`.
4. Grants cohérents (le SELECT `chauffeurs` est accordé mais la RLS limite à
   `auth.uid()`, donc les anonymes voient une relation vide et non une erreur).

## Procédure

### 1. Créer le nouveau projet Supabase

Dashboard Supabase → **New project** → noter :

- **Project URL** : `https://<ref>.supabase.co`
- **Publishable key** (ou clé `anon` legacy)
- mot de passe de la base

### 2. Appliquer le schéma et les données

Option A — Dashboard (le plus simple) :

1. SQL Editor → coller `migrations/20260820000000_initial_schema.sql` → Run.
2. SQL Editor → coller `seed.sql` → Run.

Option B — psql (connexion directe ou session pooler) :

```powershell
# Depuis transitci/
psql "postgresql://postgres:<MOT_DE_PASSE>@db.<ref>.supabase.co:5432/postgres" `
  -v ON_ERROR_STOP=1 -f supabase/migrations/20260820000000_initial_schema.sql
psql "postgresql://postgres:<MOT_DE_PASSE>@db.<ref>.supabase.co:5432/postgres" `
  -v ON_ERROR_STOP=1 -f supabase/seed.sql
```

Option C — script fourni :

```powershell
.\supabase\apply_restore.ps1 -DatabaseUrl "postgresql://postgres:<MOT_DE_PASSE>@db.<ref>.supabase.co:5432/postgres"
```

Le script applique la migration, le seed puis `verify.sql`.

> Le port 5432 (session) accepte le DDL. Éviter le pooler transaction (6543).
> Si l'hôte direct est injoignable (IPv6), utiliser le session pooler :
> `postgresql://postgres.<ref>:<MOT_DE_PASSE>@aws-0-<region>.pooler.supabase.com:5432/postgres`

### 3. Configurer l'authentification

Pour le MVP, dans **Authentication → Providers → Email** :

- désactiver **Confirm email** (sinon `signUp` ne crée pas de session et
  l'insertion dans `chauffeurs` échoue silencieusement) ;
- activer **Phone** si l'inscription par téléphone est utilisée.

### 4. Déployer les Edge Functions

```powershell
npx supabase login
npx supabase link --project-ref <ref>
npx supabase secrets set GEMINI_API_KEY=... OPENWEATHER_API_KEY=...
npx supabase functions deploy gemini-proxy
npx supabase functions deploy weather-proxy
```

Jev (décisions structurées) est optionnel et désactivé par défaut :

```powershell
npx supabase secrets set JEV_API_KEY=<clé TypeSafe>
npx supabase functions deploy jev-proxy
flutter run --dart-define=JEV_ENABLED=true
```

Voir `docs/JEV.md`. Vérifier que `SUPABASE_ANON_KEY` (ou
`SUPABASE_PUBLISHABLE_KEYS`) est disponible dans les secrets des functions :
`_shared/security.ts` l'exige.

### 5. Mettre à jour l'application

- `.env.dev` :

```dotenv
SUPABASE_URL=https://<ref>.supabase.co
SUPABASE_PUBLISHABLE_KEY=<publishable_key>
MAPTILER_API_KEY=<clé MapTiler>
```

- Corriger les lanceurs pour utiliser le bon nom de variable :
  `SUPABASE_PUBLISHABLE_KEY` (et non `SUPABASE_ANON_KEY`).
- Mettre à jour la valeur par défaut de `lib/config/supabase_config.dart` ou la
  retirer pour éviter de pointer vers un projet mort.

### 6. Vérifier

```sql
select count(*) from public.lignes;        -- 123
select count(*) from public.arrets;        -- 43
select count(*) from pg_policies where schemaname = 'public'; -- 17
```

Puis côté REST :

```powershell
curl "https://<ref>.supabase.co/rest/v1/lignes?select=id,nom&limit=3" `
  -H "apikey: <publishable_key>"
```

Attendu : HTTP 200 avec 3 lignes.

## Limites connues

- 8 lignes sur 123 n'ont pas de coordonnées et sont ignorées par l'app
  (`SupabaseService.getLignes` filtre les terminus sans lat/lng).
- `ligne_arrets` est vide : les lignes Supabase n'ont pas d'arrêts
  intermédiaires pour les correspondances (les lignes GTFS restent utilisables).
- Les comptes chauffeurs doivent être recréés (4 comptes de test dans le dump,
  non restaurés car liés à `auth.users`).
- Les positions `vehicules_live` du dump sont périmées et non restaurées.
