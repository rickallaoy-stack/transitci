-- ⚠️ Fichier historique : les policies faisant foi sont désormais dans
-- supabase/migrations/20260820000000_initial_schema.sql (appliquées avec le
-- schéma restauré). Ce fichier est conservé pour référence.
--
-- Review the deployed schema before applying this file.
-- Assumption: chauffeurs.id and chauffeur_id columns are UUIDs equal to
-- auth.uid(). The Flutter app writes those identifiers from the signed-in
-- Supabase user. Do not apply if the live schema uses a separate profile ID.

alter table public.chauffeurs enable row level security;
alter table public.sessions_service enable row level security;
alter table public.activites_chauffeur enable row level security;
alter table public.vehicules_live enable row level security;
alter table public.trajets_historique enable row level security;
alter table public.arrets_signales enable row level security;
alter table public.lignes enable row level security;
alter table public.arrets enable row level security;
alter table public.ligne_arrets enable row level security;

drop policy if exists "chauffeurs_select_self" on public.chauffeurs;
create policy "chauffeurs_select_self" on public.chauffeurs
  for select to authenticated using (id = auth.uid());
drop policy if exists "chauffeurs_insert_self" on public.chauffeurs;
create policy "chauffeurs_insert_self" on public.chauffeurs
  for insert to authenticated with check (id = auth.uid());

drop policy if exists "sessions_select_self" on public.sessions_service;
create policy "sessions_select_self" on public.sessions_service
  for select to authenticated using (chauffeur_id = auth.uid());
drop policy if exists "sessions_insert_self" on public.sessions_service;
create policy "sessions_insert_self" on public.sessions_service
  for insert to authenticated with check (chauffeur_id = auth.uid());
drop policy if exists "sessions_update_self" on public.sessions_service;
create policy "sessions_update_self" on public.sessions_service
  for update to authenticated using (chauffeur_id = auth.uid())
  with check (chauffeur_id = auth.uid());

drop policy if exists "activities_select_self" on public.activites_chauffeur;
create policy "activities_select_self" on public.activites_chauffeur
  for select to authenticated using (chauffeur_id = auth.uid());
drop policy if exists "activities_insert_self" on public.activites_chauffeur;
create policy "activities_insert_self" on public.activites_chauffeur
  for insert to authenticated with check (chauffeur_id = auth.uid());

-- Vehicle positions are intentionally readable by passengers for the live map.
-- Drivers can only create, update, or delete their own position row.
drop policy if exists "vehicles_select_public_map" on public.vehicules_live;
create policy "vehicles_select_public_map" on public.vehicules_live
  for select to anon, authenticated using (true);
drop policy if exists "vehicles_insert_self" on public.vehicules_live;
create policy "vehicles_insert_self" on public.vehicules_live
  for insert to authenticated with check (chauffeur_id = auth.uid());
drop policy if exists "vehicles_update_self" on public.vehicules_live;
create policy "vehicles_update_self" on public.vehicules_live
  for update to authenticated using (chauffeur_id = auth.uid())
  with check (chauffeur_id = auth.uid());
drop policy if exists "vehicles_delete_self" on public.vehicules_live;
create policy "vehicles_delete_self" on public.vehicules_live
  for delete to authenticated using (chauffeur_id = auth.uid());

drop policy if exists "trips_select_self" on public.trajets_historique;
create policy "trips_select_self" on public.trajets_historique
  for select to authenticated using (chauffeur_id = auth.uid());
drop policy if exists "trips_insert_self" on public.trajets_historique;
create policy "trips_insert_self" on public.trajets_historique
  for insert to authenticated with check (chauffeur_id = auth.uid());

drop policy if exists "reported_stops_read_public" on public.arrets_signales;
create policy "reported_stops_read_public" on public.arrets_signales
  for select to anon, authenticated using (statut in ('en_attente', 'valide'));
drop policy if exists "reported_stops_insert_pending" on public.arrets_signales;
create policy "reported_stops_insert_pending" on public.arrets_signales
  for insert to anon, authenticated with check (statut = 'en_attente');

drop policy if exists "lines_read_public" on public.lignes;
create policy "lines_read_public" on public.lignes
  for select to anon, authenticated using (true);
drop policy if exists "stops_read_public" on public.arrets;
create policy "stops_read_public" on public.arrets
  for select to anon, authenticated using (true);
drop policy if exists "line_stops_read_public" on public.ligne_arrets;
create policy "line_stops_read_public" on public.ligne_arrets
  for select to anon, authenticated using (true);

-- The stats_jour, note_moyenne, and temps_actif_jour objects are views.
-- Verify their definitions use security_invoker = true and preserve the
-- chauffeur_id filter, or expose them through a restricted RPC instead.
