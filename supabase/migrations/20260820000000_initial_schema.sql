-- Transit CI — schéma public restauré depuis le dump cluster du 2026-08-20.
-- Cible : projet Supabase vierge (Postgres 15+, schémas auth/storage/realtime présents).
-- Appliquer via SQL Editor ou : psql "$DATABASE_URL" -f <ce fichier>
--
-- Corrections par rapport au dump d'origine :
--   1. vehicules_live : contrainte UNIQUE (chauffeur_id) — requise par l'upsert
--      onConflict: 'chauffeur_id' du mode chauffeur (absente du dump).
--   2. arrets_signales : table absente du dump alors que l'app l'utilise.
--   3. Policies dédupliquées (le dump en contenait plusieurs redondantes).
--   4. Vues en security_invoker pour que la RLS s'applique.

begin;

-- ─────────────────────────────────────────────────────────────
-- Tables
-- ─────────────────────────────────────────────────────────────

create table if not exists public.lignes (
    id uuid primary key default gen_random_uuid(),
    nom text not null,
    type text,
    depart text not null,
    arrivee text not null,
    created_at timestamptz default now(),
    prix integer default 200,
    frequence text,
    horaires text,
    reseau text,
    terminus_depart_lat double precision,
    terminus_depart_lng double precision,
    terminus_arrivee_lat double precision,
    terminus_arrivee_lng double precision,
    constraint lignes_type_check check (
        type is null or type = any (array['gbaka'::text, 'warren'::text, 'sotra'::text, 'woro_woro'::text])
    )
);

create table if not exists public.arrets (
    id uuid primary key default gen_random_uuid(),
    nom text not null,
    latitude double precision not null,
    longitude double precision not null,
    commune text,
    type text default 'arret'::text,
    created_at timestamptz default now(),
    constraint arrets_type_check check (
        type is null or type = any (array['arret'::text, 'gare'::text, 'terminus'::text])
    )
);

create table if not exists public.ligne_arrets (
    id uuid primary key default gen_random_uuid(),
    ligne_id uuid not null references public.lignes(id) on delete cascade,
    arret_id uuid not null references public.arrets(id) on delete cascade,
    ordre integer not null,
    constraint ligne_arrets_unique unique (ligne_id, arret_id)
);

create table if not exists public.arrets_signales (
    id uuid primary key default gen_random_uuid(),
    nom text not null,
    latitude double precision not null,
    longitude double precision not null,
    type_transport text not null,
    ligne_id uuid references public.lignes(id) on delete set null,
    statut text not null default 'en_attente'::text,
    votes_confirmes integer not null default 0,
    votes_infirmes integer not null default 0,
    created_at timestamptz not null default now(),
    constraint arrets_signales_type_check check (
        type_transport = any (array['woroWoro'::text, 'woro_woro'::text, 'gbaka'::text, 'sotra'::text, 'yango'::text])
    ),
    constraint arrets_signales_statut_check check (
        statut = any (array['en_attente'::text, 'valide'::text, 'rejete'::text])
    )
);

create table if not exists public.chauffeurs (
    id uuid primary key references auth.users(id),
    nom text not null,
    telephone text not null unique,
    type_vehicule text,
    est_actif boolean default false,
    created_at timestamptz default now()
);

create table if not exists public.vehicules_live (
    id uuid primary key default gen_random_uuid(),
    chauffeur_id uuid references public.chauffeurs(id) on delete cascade,
    ligne_id uuid references public.lignes(id) on delete set null,
    latitude double precision not null,
    longitude double precision not null,
    vitesse double precision,
    updated_at timestamptz default now(),
    heading double precision,
    -- Un seul véhicule live par chauffeur (upsert onConflict: chauffeur_id).
    constraint vehicules_live_chauffeur_id_key unique (chauffeur_id)
);

create table if not exists public.sessions_service (
    id uuid primary key default gen_random_uuid(),
    chauffeur_id uuid not null references auth.users(id),
    ligne_id uuid references public.lignes(id),
    debut timestamptz default now(),
    fin timestamptz,
    created_at timestamptz default now()
);

create table if not exists public.activites_chauffeur (
    id uuid primary key default gen_random_uuid(),
    chauffeur_id uuid not null references auth.users(id),
    type text,
    titre text not null,
    montant numeric,
    created_at timestamptz default now(),
    constraint activites_chauffeur_type_check check (
        type is null or type = any (array['trajet'::text, 'pause'::text, 'connexion'::text, 'deconnexion'::text])
    )
);

create table if not exists public.trajets_historique (
    id uuid primary key default gen_random_uuid(),
    chauffeur_id uuid not null references auth.users(id),
    ligne_id uuid references public.lignes(id),
    montant numeric default 500,
    duree_minutes integer,
    statut text default 'termine'::text,
    created_at timestamptz default now(),
    constraint trajets_historique_statut_check check (
        statut is null or statut = any (array['termine'::text, 'annule'::text])
    )
);

create table if not exists public.evaluations (
    id uuid primary key default gen_random_uuid(),
    chauffeur_id uuid not null references auth.users(id),
    note integer,
    commentaire text,
    created_at timestamptz default now(),
    constraint evaluations_note_check check (note is null or (note >= 1 and note <= 5))
);

-- ─────────────────────────────────────────────────────────────
-- Index
-- ─────────────────────────────────────────────────────────────

create index if not exists idx_arrets_coords on public.arrets using btree (latitude, longitude);
create index if not exists idx_ligne_arrets_arret_id on public.ligne_arrets using btree (arret_id);
create index if not exists idx_ligne_arrets_ligne_id on public.ligne_arrets using btree (ligne_id);
create index if not exists idx_lignes_type on public.lignes using btree (type);
create index if not exists idx_vehicules_live_updated_at on public.vehicules_live using btree (updated_at desc);
create index if not exists idx_arrets_signales_zone on public.arrets_signales using btree (latitude, longitude, statut);
create index if not exists idx_arrets_signales_statut on public.arrets_signales using btree (statut);

-- ─────────────────────────────────────────────────────────────
-- Vues (security_invoker : la RLS de l'appelant s'applique)
-- ─────────────────────────────────────────────────────────────

create or replace view public.note_moyenne as
select
    chauffeur_id,
    round(avg(note), 1) as note_moyenne,
    count(*) as nombre_avis
from public.evaluations
group by chauffeur_id;

alter view public.note_moyenne set (security_invoker = true);

create or replace view public.stats_jour as
select
    chauffeur_id,
    count(*) filter (where statut = 'termine'::text) as nombre_trajets,
    coalesce(sum(montant) filter (where statut = 'termine'::text), 0) as gains_jour
from public.trajets_historique
where created_at >= current_date
group by chauffeur_id;

alter view public.stats_jour set (security_invoker = true);

create or replace view public.temps_actif_jour as
select
    chauffeur_id,
    sum(extract(epoch from (coalesce(fin, now()) - debut)) / 60)::integer as minutes_actives
from public.sessions_service
where debut >= current_date
group by chauffeur_id;

alter view public.temps_actif_jour set (security_invoker = true);

-- ─────────────────────────────────────────────────────────────
-- Row Level Security
-- ─────────────────────────────────────────────────────────────

alter table public.lignes enable row level security;
alter table public.arrets enable row level security;
alter table public.ligne_arrets enable row level security;
alter table public.arrets_signales enable row level security;
alter table public.chauffeurs enable row level security;
alter table public.vehicules_live enable row level security;
alter table public.sessions_service enable row level security;
alter table public.activites_chauffeur enable row level security;
alter table public.trajets_historique enable row level security;
alter table public.evaluations enable row level security;

-- Données de transport : lecture publique.
drop policy if exists "lines_read_public" on public.lignes;
create policy "lines_read_public" on public.lignes
    for select to anon, authenticated using (true);

drop policy if exists "stops_read_public" on public.arrets;
create policy "stops_read_public" on public.arrets
    for select to anon, authenticated using (true);

drop policy if exists "line_stops_read_public" on public.ligne_arrets;
create policy "line_stops_read_public" on public.ligne_arrets
    for select to anon, authenticated using (true);

-- Arrêts signalés : lecture des arrêts en attente/validés, insert public.
drop policy if exists "reported_stops_read_public" on public.arrets_signales;
create policy "reported_stops_read_public" on public.arrets_signales
    for select to anon, authenticated
    using (statut = any (array['en_attente'::text, 'valide'::text]));

drop policy if exists "reported_stops_insert_pending" on public.arrets_signales;
create policy "reported_stops_insert_pending" on public.arrets_signales
    for insert to anon, authenticated
    with check (statut = 'en_attente'::text);

-- Chauffeur : profil personnel.
drop policy if exists "chauffeurs_select_self" on public.chauffeurs;
create policy "chauffeurs_select_self" on public.chauffeurs
    for select to authenticated using (id = auth.uid());

drop policy if exists "chauffeurs_insert_self" on public.chauffeurs;
create policy "chauffeurs_insert_self" on public.chauffeurs
    for insert to authenticated with check (id = auth.uid());

drop policy if exists "chauffeurs_update_self" on public.chauffeurs;
create policy "chauffeurs_update_self" on public.chauffeurs
    for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

-- Véhicules live : lecture publique (carte passager), écriture propriétaire.
drop policy if exists "vehicles_select_public_map" on public.vehicules_live;
create policy "vehicles_select_public_map" on public.vehicules_live
    for select to anon, authenticated using (true);

drop policy if exists "vehicles_insert_self" on public.vehicules_live;
create policy "vehicles_insert_self" on public.vehicules_live
    for insert to authenticated with check (chauffeur_id = auth.uid());

drop policy if exists "vehicles_update_self" on public.vehicules_live;
create policy "vehicles_update_self" on public.vehicules_live
    for update to authenticated
    using (chauffeur_id = auth.uid()) with check (chauffeur_id = auth.uid());

drop policy if exists "vehicles_delete_self" on public.vehicules_live;
create policy "vehicles_delete_self" on public.vehicules_live
    for delete to authenticated using (chauffeur_id = auth.uid());

-- Sessions / activités / trajets : propriétaire uniquement.
drop policy if exists "sessions_all_self" on public.sessions_service;
create policy "sessions_all_self" on public.sessions_service
    for all to authenticated
    using (chauffeur_id = auth.uid()) with check (chauffeur_id = auth.uid());

drop policy if exists "activities_all_self" on public.activites_chauffeur;
create policy "activities_all_self" on public.activites_chauffeur
    for all to authenticated
    using (chauffeur_id = auth.uid()) with check (chauffeur_id = auth.uid());

drop policy if exists "trips_all_self" on public.trajets_historique;
create policy "trips_all_self" on public.trajets_historique
    for all to authenticated
    using (chauffeur_id = auth.uid()) with check (chauffeur_id = auth.uid());

-- Évaluations : le chauffeur lit les siennes, tout le monde peut en créer.
drop policy if exists "evaluations_select_own" on public.evaluations;
create policy "evaluations_select_own" on public.evaluations
    for select to authenticated using (chauffeur_id = auth.uid());

drop policy if exists "evaluations_insert_public" on public.evaluations;
create policy "evaluations_insert_public" on public.evaluations
    for insert to anon, authenticated with check (true);

-- ─────────────────────────────────────────────────────────────
-- Realtime (idempotent : ignore les tables déjà publiées)
-- ─────────────────────────────────────────────────────────────

do $$
begin
    if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
        begin
            alter publication supabase_realtime add table public.vehicules_live;
        exception when duplicate_object then null;
        end;
        begin
            alter publication supabase_realtime add table public.activites_chauffeur;
        exception when duplicate_object then null;
        end;
        begin
            alter publication supabase_realtime add table public.trajets_historique;
        exception when duplicate_object then null;
        end;
    end if;
end $$;

-- ─────────────────────────────────────────────────────────────
-- Privilèges (la RLS reste la barrière d'accès)
-- ─────────────────────────────────────────────────────────────

grant usage on schema public to anon, authenticated, service_role;

grant select on public.lignes, public.arrets, public.ligne_arrets,
    public.arrets_signales, public.vehicules_live
    to anon, authenticated;

-- Le SELECT est accordé mais la policy "chauffeurs_select_self" limite les
-- lignes à auth.uid() ; un visiteur anonyme obtient donc une relation vide
-- (et non une erreur) lors du embed PostgREST vehicules_live -> chauffeurs.
grant select on public.chauffeurs to anon, authenticated;

grant insert on public.arrets_signales, public.evaluations
    to anon, authenticated;

-- Nécessaire pour la vue note_moyenne (security_invoker = true) : la policy
-- évaluations_select_own limite déjà les lignes à auth.uid().
grant select on public.evaluations to authenticated;

grant select, insert, update, delete on public.chauffeurs,
    public.vehicules_live, public.sessions_service,
    public.activites_chauffeur, public.trajets_historique
    to authenticated;

grant select on public.note_moyenne, public.stats_jour, public.temps_actif_jour
    to authenticated;

grant all on all tables in schema public to service_role;
grant all on all sequences in schema public to service_role;

commit;
