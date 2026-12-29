-- =============================================================
-- 09_rollback_1b.sql — Retour arrière SQL du Chantier 1b
-- Restaure les policies et droits antérieurs (avant 09_security_hardening_1b.sql).
-- À utiliser UNIQUEMENT si la migration 1b provoque une régression en base.
-- Idempotent.
-- =============================================================

begin;

-- 1. Restaurer la policy INSERT arrets_signales (sans bornes nom/coords)
drop policy if exists "reported_stops_insert_pending" on public.arrets_signales;
create policy "reported_stops_insert_pending" on public.arrets_signales
    for insert to anon, authenticated
    with check (statut = 'en_attente'::text);

-- 2. Restaurer la policy INSERT evaluations antérieure
drop policy if exists "evaluations_insert_authenticated" on public.evaluations;
grant insert on public.evaluations to anon, authenticated;
drop policy if exists "evaluations_insert_public" on public.evaluations;
create policy "evaluations_insert_public" on public.evaluations
    for insert to anon, authenticated
    with check (true);

-- 3. Restaurer la fonction check_and_increment_rate_limit sans verrou consultatif
--    si nécessaire : on conserve volontairement RLS activée, search_path=public
--    et le verrou consultatif sur api_rate_limits car ils ne cassent aucun
--    client Flutter. Si besoin absolu de revenir à l'état antérieur d'avant 1b
--    sur la RPC, décommenter les 2 lignes ci-dessous :
-- alter table public.api_rate_limits disable row level security;
-- grant execute on function public.check_and_increment_rate_limit(varchar, varchar, int, int) to anon, authenticated;

commit;

-- Vérification rapide post-rollback
select tablename, policyname, roles, cmd, with_check
from pg_policies
where schemaname = 'public'
  and tablename in ('arrets_signales', 'evaluations')
order by tablename, policyname;
