-- =============================================================
-- 09_security_hardening_1b.sql (miroir SQL Editor du Chantier 1b)
-- À exécuter dans Supabase -> SQL Editor, puis vérifier la table
-- de résultats en bas (toutes les colonnes doivent valoir true).
-- Idempotent : peut être relancé sans effet de bord.
-- =============================================================

begin;

-- 1. public.api_rate_limits : RLS + privilèges stricts service_role
alter table public.api_rate_limits enable row level security;

revoke all on table public.api_rate_limits from public, anon, authenticated;
grant all on table public.api_rate_limits to service_role;

-- 2. RPC public.check_and_increment_rate_limit :
--    signature exacte (varchar, varchar, int, int) -> boolean,
--    search_path = public, nettoyage isolé par endpoint, service_role only.
create or replace function public.check_and_increment_rate_limit(
    p_identifier varchar(255),
    p_endpoint varchar(100),
    p_max_requests int,
    p_window_seconds int
) returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
    v_record record;
    v_now timestamptz := now();
    v_window_start timestamptz;
begin
    if p_identifier is null or btrim(p_identifier) = ''
       or p_endpoint is null or btrim(p_endpoint) = ''
       or p_max_requests is null or p_max_requests <= 0
       or p_window_seconds is null or p_window_seconds <= 0 then
        return false;
    end if;

    v_window_start := v_now - make_interval(secs => p_window_seconds);

    perform pg_advisory_xact_lock(
        hashtextextended(p_endpoint || ':' || p_identifier, 0)
    );

    delete from public.api_rate_limits
    where endpoint = p_endpoint
      and window_start < v_window_start;

    select * into v_record
    from public.api_rate_limits
    where identifier = p_identifier
      and endpoint = p_endpoint
      and window_start >= v_window_start
    for update;

    if found then
        if v_record.request_count >= p_max_requests then
            return false;
        else
            update public.api_rate_limits
            set request_count = request_count + 1,
                updated_at = v_now
            where id = v_record.id;
            return true;
        end if;
    else
        insert into public.api_rate_limits (identifier, endpoint, request_count, window_start)
        values (p_identifier, p_endpoint, 1, v_now);
        return true;
    end if;
end;
$$;

revoke all on function public.check_and_increment_rate_limit(varchar, varchar, int, int)
    from public, anon, authenticated;
grant execute on function public.check_and_increment_rate_limit(varchar, varchar, int, int)
    to service_role;

-- 3. public.evaluations : retirer les écritures anon & authenticated
drop policy if exists "evaluations_insert_public" on public.evaluations;
drop policy if exists "evaluations_insert_authenticated" on public.evaluations;
revoke insert, update, delete on public.evaluations from anon, authenticated;

-- 4. public.ligne_arrets : lecture seule pour anon & authenticated
revoke insert, update, delete, truncate, references, trigger
    on public.ligne_arrets
    from anon, authenticated;
grant select on public.ligne_arrets to anon, authenticated;

-- 5. public.vehicules_live : défense en profondeur côté anon
--    (conserve SELECT public et tous les droits/policies authenticated chauffeur)
revoke insert, update, delete, truncate on public.vehicules_live from anon;

-- 6. public.arrets_signales : borner les insertions publiques
drop policy if exists "reported_stops_insert_pending" on public.arrets_signales;
create policy "reported_stops_insert_pending" on public.arrets_signales
    for insert to anon, authenticated
    with check (
        statut = 'en_attente'::text
        and char_length(btrim(nom)) between 2 and 120
        and latitude between 5.0 and 5.8
        and longitude between -4.6 and -3.5
    );

commit;

-- =============================================================
-- REQUÊTE DE CONTRÔLE UNIQUE (SQL Editor affiche la dernière)
-- Attendu : TOUTES les lignes doivent afficher ok = true.
-- =============================================================
select controle, ok
from (values
    (
        'api_rate_limits RLS activée',
        (select relrowsecurity from pg_class where oid = 'public.api_rate_limits'::regclass)
    ),
    (
        'api_rate_limits aucun droit SELECT/INSERT pour anon',
        not has_table_privilege('anon', 'public.api_rate_limits', 'SELECT')
        and not has_table_privilege('anon', 'public.api_rate_limits', 'INSERT')
    ),
    (
        'api_rate_limits droits complets pour service_role',
        has_table_privilege('service_role', 'public.api_rate_limits', 'SELECT')
        and has_table_privilege('service_role', 'public.api_rate_limits', 'INSERT')
        and has_table_privilege('service_role', 'public.api_rate_limits', 'UPDATE')
        and has_table_privilege('service_role', 'public.api_rate_limits', 'DELETE')
    ),
    (
        'RPC rate_limit search_path=public et réservée service_role',
        (
            select exists (
                select 1
                from pg_proc p
                join pg_namespace n on n.oid = p.pronamespace
                where n.nspname = 'public'
                  and p.proname = 'check_and_increment_rate_limit'
                  and 'search_path=public' = any (coalesce(p.proconfig, array[]::text[]))
            )
        )
        and not has_function_privilege('anon', 'public.check_and_increment_rate_limit(varchar, varchar, int, int)', 'EXECUTE')
        and not has_function_privilege('authenticated', 'public.check_and_increment_rate_limit(varchar, varchar, int, int)', 'EXECUTE')
        and has_function_privilege('service_role', 'public.check_and_increment_rate_limit(varchar, varchar, int, int)', 'EXECUTE')
    ),
    (
        'evaluations : ni anon ni authenticated ne peuvent insérer',
        not has_table_privilege('anon', 'public.evaluations', 'INSERT')
        and not has_table_privilege('authenticated', 'public.evaluations', 'INSERT')
        and not exists (
            select 1 from pg_policies
            where schemaname = 'public'
              and tablename = 'evaluations'
              and cmd in ('INSERT', 'UPDATE', 'DELETE', 'ALL')
        )
    ),
    (
        'ligne_arrets : lecture seule pour anon & authenticated',
        has_table_privilege('anon', 'public.ligne_arrets', 'SELECT')
        and not has_table_privilege('anon', 'public.ligne_arrets', 'INSERT')
        and not has_table_privilege('authenticated', 'public.ligne_arrets', 'INSERT')
    ),
    (
        'vehicules_live : anon lecture seule, authenticated chauffeur intact',
        has_table_privilege('anon', 'public.vehicules_live', 'SELECT')
        and not has_table_privilege('anon', 'public.vehicules_live', 'INSERT')
        and not has_table_privilege('anon', 'public.vehicules_live', 'UPDATE')
        and not has_table_privilege('anon', 'public.vehicules_live', 'DELETE')
        and has_table_privilege('authenticated', 'public.vehicules_live', 'INSERT')
        and has_table_privilege('authenticated', 'public.vehicules_live', 'UPDATE')
        and has_table_privilege('authenticated', 'public.vehicules_live', 'DELETE')
    ),
    (
        'arrets_signales : policy INSERT bornée présente',
        exists (
            select 1 from pg_policies
            where schemaname = 'public'
              and tablename = 'arrets_signales'
              and policyname = 'reported_stops_insert_pending'
              and with_check like '%<= 120%'
        )
    )
) as checks(controle, ok);
