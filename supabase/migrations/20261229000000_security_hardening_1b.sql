-- =============================================================
-- Chantier 1b — Durcissement sécurité backend Supabase
-- Idempotent : peut être rejoué sans effet de bord.
-- NE TOUCHE PAS aux droits authenticated ni au SELECT public
-- de public.vehicules_live (interface chauffeur & carte passager).
-- =============================================================

begin;

-- -------------------------------------------------------------
-- 1. public.api_rate_limits : RLS + privilèges stricts service_role
-- -------------------------------------------------------------
alter table public.api_rate_limits enable row level security;

revoke all on table public.api_rate_limits from public, anon, authenticated;
grant all on table public.api_rate_limits to service_role;

-- -------------------------------------------------------------
-- 2. RPC public.check_and_increment_rate_limit :
--    - Signature identique : (varchar, varchar, int, int) -> boolean
--    - SET search_path = public (exigé pour SECURITY DEFINER)
--    - Nettoyage borné à p_endpoint (évite qu'une fenêtre 60s
--      n'efface un compteur global journalier 86400s)
--    - Exécution réservée exclusivement à service_role
-- -------------------------------------------------------------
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

    -- Sérialise les requêtes concurrentes sur une même clé (y compris la
    -- toute première insertion où FOR UPDATE ne verrouille encore aucune ligne).
    perform pg_advisory_xact_lock(
        hashtextextended(p_endpoint || ':' || p_identifier, 0)
    );

    -- Nettoyer uniquement les fenêtres expirées de ce même endpoint
    -- (ne supprime jamais les compteurs journaliers d'un autre endpoint).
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

-- -------------------------------------------------------------
-- 3. public.evaluations : retirer l'INSERT public/authentifié
--    (aligné sur sql_editor/06_check_policies.sql ; aucune écriture app)
-- -------------------------------------------------------------
drop policy if exists "evaluations_insert_public" on public.evaluations;
drop policy if exists "evaluations_insert_authenticated" on public.evaluations;
revoke insert, update, delete on public.evaluations from anon, authenticated;

-- -------------------------------------------------------------
-- 4. public.ligne_arrets : lecture seule pour anon & authenticated
--    (complète 05_hardening.sql)
-- -------------------------------------------------------------
revoke insert, update, delete, truncate, references, trigger
    on public.ligne_arrets
    from anon, authenticated;
grant select on public.ligne_arrets to anon, authenticated;

-- -------------------------------------------------------------
-- 5. public.vehicules_live : défense en profondeur côté anon
--    (ne touche pas à SELECT public ni aux droits authenticated)
-- -------------------------------------------------------------
revoke insert, update, delete, truncate on public.vehicules_live from anon;

-- -------------------------------------------------------------
-- 6. public.arrets_signales : borner les insertions publiques
--    (statut en_attente, nom 2..120 car., zone Grand Abidjan)
-- -------------------------------------------------------------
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
