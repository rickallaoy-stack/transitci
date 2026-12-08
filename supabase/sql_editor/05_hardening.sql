-- Durcissement des droits : l'app ne doit que LIRE les lignes et les arrêts.
-- Exécuter APRÈS le seed (00_tout.sql). Idempotent.

revoke insert, update, delete, truncate, references, trigger
on public.lignes, public.arrets
from anon, authenticated;

-- On s'assure que la lecture reste bien accordée.
grant select on public.lignes, public.arrets, public.ligne_arrets to anon, authenticated;

-- Vérification : seuls SELECT (r) doivent rester pour anon et authenticated.
select grantee, table_name, privilege_type
from information_schema.role_table_grants
where table_schema = 'public'
  and table_name in ('lignes', 'arrets')
  and grantee in ('anon', 'authenticated')
order by table_name, grantee, privilege_type;
