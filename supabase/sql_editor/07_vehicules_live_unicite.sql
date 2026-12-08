-- 07_vehicules_live_unicite.sql
-- Objectif : garantir UNE seule ligne public.vehicules_live par chauffeur_id,
-- condition indispensable pour upsert(..., onConflict: 'chauffeur_id').
--
-- A executer dans le SQL Editor du projet Supabase, APRES 01_schema.sql.
-- Le script est idempotent : on peut le relancer sans effet de bord.
--
-- Etapes :
--   1. diagnostic (doublons, lignes sans chauffeur)
--   2. suppression des doublons (on garde la position la plus recente)
--   3. suppression des lignes orphelines (chauffeur_id null)
--   4. passage de chauffeur_id en NOT NULL
--   5. creation conditionnelle de l'index unique
--   6. trigger updated_at (fraicheur garantie cote serveur)
--   7. verifications finales (contrainte, policies, RLS, grants)


-- ============================================================
-- 1. DIAGNOSTIC AVANT
-- ============================================================

select
  (select count(*) from public.vehicules_live) as lignes_total,
  (select count(*) from public.vehicules_live
    where chauffeur_id is null) as lignes_sans_chauffeur,
  (select count(*) from (
     select chauffeur_id
     from public.vehicules_live
     where chauffeur_id is not null
     group by chauffeur_id
     having count(*) > 1
   ) d) as chauffeurs_en_doublon;


-- ============================================================
-- 2. SUPPRESSION DES DOUBLONS (avant toute contrainte)
--    On conserve la ligne la plus recente pour chaque chauffeur.
--    Sans doublon, cette requete ne supprime rien.
-- ============================================================

with doublons as (
  select id,
         row_number() over (
           partition by chauffeur_id
           order by updated_at desc nulls last, id
         ) as rang
  from public.vehicules_live
  where chauffeur_id is not null
)
delete from public.vehicules_live v
using doublons d
where v.id = d.id
  and d.rang > 1;


-- ============================================================
-- 3. SUPPRESSION DES LIGNES ORPHELINES (chauffeur_id null)
--    Obligatoire avant d'appliquer NOT NULL. Une ligne sans chauffeur
--    ne peut de toute facon jamais etre revendiquee (RLS).
-- ============================================================

delete from public.vehicules_live
where chauffeur_id is null;


-- ============================================================
-- 4. chauffeur_id NOT NULL
-- ============================================================

do $$
begin
  if exists (
    select 1
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'vehicules_live'
      and column_name = 'chauffeur_id'
      and is_nullable = 'YES'
  ) then
    if exists (
      select 1 from public.vehicules_live where chauffeur_id is null
    ) then
      raise exception
        'Des lignes sans chauffeur_id subsistent : NOT NULL non applique.';
    end if;

    alter table public.vehicules_live
      alter column chauffeur_id set not null;

    raise notice 'NOT NULL ajoute sur vehicules_live.chauffeur_id.';
  else
    raise notice 'chauffeur_id est deja NOT NULL : rien a faire.';
  end if;
end $$;


-- ============================================================
-- 5. INDEX UNIQUE SUR chauffeur_id (conditionnel)
--    - si la contrainte vehicules_live_chauffeur_id_key existe : on ne
--      cree rien (l'index de la contrainte suffit a l'upsert) ;
--    - si un autre index unique couvre deja exactement (chauffeur_id) :
--      on ne cree rien non plus ;
--    - sinon on cree un index unique.
-- ============================================================

do $$
declare
  v_contrainte_existe boolean;
  v_index_existe boolean;
begin
  select exists (
    select 1
    from pg_constraint
    where conrelid = 'public.vehicules_live'::regclass
      and conname = 'vehicules_live_chauffeur_id_key'
  ) into v_contrainte_existe;

  select exists (
    select 1
    from pg_index i
    where i.indrelid = 'public.vehicules_live'::regclass
      and i.indisunique
      and i.indpred is null
      and pg_get_indexdef(i.indexrelid) ~ '\(chauffeur_id\)'
  ) into v_index_existe;

  if v_contrainte_existe then
    raise notice
      'Contrainte vehicules_live_chauffeur_id_key deja presente : aucun index cree.';
  elsif v_index_existe then
    raise notice
      'Un index unique sur (chauffeur_id) existe deja : aucun index cree.';
  else
    execute
      'create unique index vehicules_live_chauffeur_id_uidx
         on public.vehicules_live (chauffeur_id)';
    raise notice 'Index unique vehicules_live_chauffeur_id_uidx cree.';
  end if;
end $$;


-- ============================================================
-- 6. TRIGGER updated_at
--    Garantit une position "fraiche" meme si un client oublie le champ.
-- ============================================================

create or replace function public.set_vehicules_live_updated_at()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists trg_vehicules_live_updated_at
  on public.vehicules_live;

create trigger trg_vehicules_live_updated_at
before insert or update on public.vehicules_live
for each row
execute function public.set_vehicules_live_updated_at();


-- ============================================================
-- 7. VERIFICATIONS FINALES
-- ============================================================

-- 7.1 Contrainte / index unique effectif
select
  exists (
    select 1
    from pg_constraint
    where conrelid = 'public.vehicules_live'::regclass
      and conname = 'vehicules_live_chauffeur_id_key'
  ) as contrainte_attendue,
  exists (
    select 1
    from pg_index i
    where i.indrelid = 'public.vehicules_live'::regclass
      and i.indisunique
      and i.indpred is null
      and pg_get_indexdef(i.indexrelid) ~ '\(chauffeur_id\)'
  ) as index_unique_effectif;

-- 7.2 Doublons restants (attendu : 0 ligne)
select chauffeur_id, count(*) as lignes
from public.vehicules_live
group by chauffeur_id
having count(*) > 1;

-- 7.3 Lignes sans chauffeur (attendu : 0) et nullabilite (attendu : NO)
select
  (select count(*) from public.vehicules_live
    where chauffeur_id is null) as lignes_sans_chauffeur,
  (select is_nullable
     from information_schema.columns
    where table_schema = 'public'
      and table_name = 'vehicules_live'
      and column_name = 'chauffeur_id') as chauffeur_id_nullable;

-- 7.4 Trigger present (attendu : trg_vehicules_live_updated_at)
select tgname as trigger_name
from pg_trigger
where tgrelid = 'public.vehicules_live'::regclass
  and not tgisinternal;

-- 7.5 Policies (attendu : 1 SELECT public + INSERT/UPDATE/DELETE self)
select policyname, cmd, roles, qual, with_check
from pg_policies
where schemaname = 'public'
  and tablename = 'vehicules_live'
order by cmd, policyname;

-- 7.6 RLS active (attendu : true / false)
select relrowsecurity as rls_activee,
       relforcerowsecurity as rls_forcee
from pg_class
where oid = 'public.vehicules_live'::regclass;

-- 7.7 Grants : authenticated doit pouvoir INSERT/UPDATE/DELETE,
--     anon doit pouvoir lire uniquement.
select
  has_table_privilege('authenticated', 'public.vehicules_live', 'SELECT')
    as auth_select,
  has_table_privilege('authenticated', 'public.vehicules_live', 'INSERT')
    as auth_insert,
  has_table_privilege('authenticated', 'public.vehicules_live', 'UPDATE')
    as auth_update,
  has_table_privilege('authenticated', 'public.vehicules_live', 'DELETE')
    as auth_delete,
  has_table_privilege('anon', 'public.vehicules_live', 'SELECT')
    as anon_select,
  has_table_privilege('anon', 'public.vehicules_live', 'INSERT')
    as anon_insert,
  has_table_privilege('anon', 'public.vehicules_live', 'UPDATE')
    as anon_update,
  has_table_privilege('anon', 'public.vehicules_live', 'DELETE')
    as anon_delete;

-- Si anon_insert / anon_update / anon_delete renvoient true, la RLS bloque
-- quand meme les ecritures anonymes (aucune policy anon en ecriture), mais on
-- peut retirer ces privileges par defense en profondeur :
--
--   revoke insert, update, delete on public.vehicules_live from anon;
