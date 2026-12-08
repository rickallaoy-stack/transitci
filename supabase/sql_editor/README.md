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

## En cas d'erreur

Colle-moi le message complet du SQL Editor (numéro de ligne + texte). Rien
n'est perdu : les scripts sont idempotents sauf le seed.
