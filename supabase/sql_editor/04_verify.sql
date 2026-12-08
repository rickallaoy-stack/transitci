-- Vérification après restauration (compatible SQL Editor du dashboard).
-- Chaque bloc renvoie un tableau : compare les valeurs à la colonne « attendu ».

-- 1) Comptes attendus : lignes = 123, arrets = 43, ligne_arrets = 0,
--    policies = 17, tables = 11 (10 métier + api_rate_limits).
select 'comptes' as controle,
       (select count(*) from public.lignes)        as lignes_123,
       (select count(*) from public.arrets)        as arrets_43,
       (select count(*) from public.ligne_arrets)  as ligne_arrets_0,
       (select count(*) from pg_policies where schemaname = 'public') as policies_17,
       (select count(*) from pg_tables where schemaname = 'public')   as tables_11;

-- 2) Tables et vues présentes.
select table_name, table_type
from information_schema.tables
where table_schema = 'public'
order by table_type, table_name;

-- 3) Contraintes clés (primaire, unique, étrangère).
select conrelid::regclass as table, conname, contype
from pg_constraint
where connamespace = 'public'::regnamespace
  and contype in ('p', 'u', 'f')
order by 1, 2;

-- 4) RLS activée sur toutes les tables métier.
select tablename, rowsecurity
from pg_tables
where schemaname = 'public'
order by tablename;

-- 5) Échantillon lisible des données.
select nom, type, depart, arrivee, prix
from public.lignes
order by nom
limit 10;
