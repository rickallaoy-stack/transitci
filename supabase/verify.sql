\echo === Comptes attendus ===
select (select count(*) from public.lignes)        as lignes,
       (select count(*) from public.arrets)        as arrets,
       (select count(*) from public.ligne_arrets)  as ligne_arrets,
       (select count(*) from pg_policies where schemaname = 'public') as policies,
       (select count(*) from pg_tables where schemaname = 'public')   as tables;

\echo === Tables et vues ===
select table_name, table_type
from information_schema.tables
where table_schema = 'public'
order by table_type, table_name;

\echo === Contraintes clés ===
select conrelid::regclass as table, conname, contype
from pg_constraint
where connamespace = 'public'::regnamespace
  and contype in ('p', 'u', 'f')
order by 1, 2;
