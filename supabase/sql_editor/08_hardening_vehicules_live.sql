-- 08_hardening_vehicules_live.sql
-- Defense en profondeur : le role anon ne doit plus avoir de privilege
-- d'ecriture sur public.vehicules_live.
--
-- La carte passager n'a besoin que de SELECT. Les ecritures des chauffeurs
-- passent par le role authenticated (policies RLS + FK vers chauffeurs).
--
-- Idempotent : peut etre relance sans effet de bord.

revoke insert, update, delete on public.vehicules_live from anon;

-- L'editeur Supabase n'affiche que la derniere requete : on regroupe donc
-- les trois controles en un seul resultat.
-- Attendu : false / false / false.
select
  has_table_privilege('anon', 'public.vehicules_live', 'INSERT') as anon_insert,
  has_table_privilege('anon', 'public.vehicules_live', 'UPDATE') as anon_update,
  has_table_privilege('anon', 'public.vehicules_live', 'DELETE') as anon_delete;
