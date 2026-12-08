# Restauration via le SQL Editor (sans mot de passe)

Projet cible : `desimglykeozmxwdinyo` (région `eu-west-1`).

Ouvre **Supabase Dashboard → SQL Editor → New query**, puis exécute les fichiers
**dans cet ordre**, un par un.

## 1. Schéma

```powershell
Get-Content 'C:\Dev_Mobile\Transit-ci\transitci\supabase\sql_editor\01_schema.sql' -Raw | Set-Clipboard
```

Colle dans le SQL Editor → **Run**. Attendu : `Success. No rows returned`.

## 2. Rate limiting

```powershell
Get-Content 'C:\Dev_Mobile\Transit-ci\transitci\supabase\sql_editor\02_rate_limiting.sql' -Raw | Set-Clipboard
```

Colle → **Run**. Attendu : `Success. No rows returned`.

## 3. Données (123 lignes + 43 arrêts)

```powershell
Get-Content 'C:\Dev_Mobile\Transit-ci\transitci\supabase\sql_editor\03_seed.sql' -Raw | Set-Clipboard
```

Colle → **Run**. Attendu : `INSERT 0 123` puis `INSERT 0 43` (ou
`Success. No rows returned` selon l'affichage).

> Le fichier fait 34 Ko : il passe sans découpage dans l'éditeur.
> Ne l'exécute **qu'une seule fois** (les identifiants sont fixes, une seconde
> exécution échouerait sur les clés primaires).

## 4. Vérification

```powershell
Get-Content 'C:\Dev_Mobile\Transit-ci\transitci\supabase\sql_editor\04_verify.sql' -Raw | Set-Clipboard
```

Colle → **Run**. Résultat attendu pour la première requête :

| colonne | valeur attendue |
|---|---|
| `lignes_123` | 123 |
| `arrets_43` | 43 |
| `ligne_arrets_0` | 0 |
| `policies_17` | 17 |
| `tables_11` | 11 |

Copie-moi le résultat (ou une capture) et je vérifie l'API REST puis je lance
l'application.

## 5. Unicité des positions live (chauffeurs)

```powershell
Get-Content 'C:\Dev_Mobile\Transit-ci\transitci\supabase\sql_editor\07_vehicules_live_unicite.sql' -Raw | Set-Clipboard
```

Colle → **Run**. Le script est idempotent : il nettoie les doublons éventuels
**avant** de garantir l'unicité, passe `chauffeur_id` en `NOT NULL` et ajoute un
trigger `updated_at`.

Résultats attendus :

| contrôle | valeur attendue |
|---|---|
| `contrainte_attendue` / `index_unique_effectif` | `true` / `true` |
| doublons restants | 0 ligne |
| `chauffeur_id_nullable` | `NO` |
| trigger | `trg_vehicules_live_updated_at` |
| `auth_insert` / `auth_update` / `auth_delete` | `true` |
| `anon_insert` / `anon_update` / `anon_delete` | `false` (ou bloqués par la RLS) |

> `00_tout.sql` reste le script de restauration initiale : `07` est une
> migration incrémentale, à exécuter après coup.

## 6. Contrôle des policies

```powershell
Get-Content 'C:\Dev_Mobile\Transit-ci\transitci\supabase\sql_editor\06_check_policies.sql' -Raw | Set-Clipboard
```

Colle → **Run**. La requête n°3 ne contrôle plus que les policies d'écriture :
la lecture publique de `vehicules_live` (carte passager) est volontaire.
Attendu : **0 ligne**.

## En cas d'erreur

Colle-moi le message complet du SQL Editor (numéro de ligne + texte). Rien
n'est perdu : les scripts sont idempotents sauf le seed.
