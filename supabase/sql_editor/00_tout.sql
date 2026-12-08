-- ============================================================
-- 01_schema.sql
-- ============================================================
-- Transit CI â€” schÃ©ma public restaurÃ© depuis le dump cluster du 2026-08-20.
-- Cible : projet Supabase vierge (Postgres 15+, schÃ©mas auth/storage/realtime prÃ©sents).
-- Appliquer via SQL Editor ou : psql "$DATABASE_URL" -f <ce fichier>
--
-- Corrections par rapport au dump d'origine :
--   1. vehicules_live : contrainte UNIQUE (chauffeur_id) â€” requise par l'upsert
--      onConflict: 'chauffeur_id' du mode chauffeur (absente du dump).
--   2. arrets_signales : table absente du dump alors que l'app l'utilise.
--   3. Policies dÃ©dupliquÃ©es (le dump en contenait plusieurs redondantes).
--   4. Vues en security_invoker pour que la RLS s'applique.

begin;

-- â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
-- Tables
-- â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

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
    -- Un seul vÃ©hicule live par chauffeur (upsert onConflict: chauffeur_id).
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

-- â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
-- Index
-- â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

create index if not exists idx_arrets_coords on public.arrets using btree (latitude, longitude);
create index if not exists idx_ligne_arrets_arret_id on public.ligne_arrets using btree (arret_id);
create index if not exists idx_ligne_arrets_ligne_id on public.ligne_arrets using btree (ligne_id);
create index if not exists idx_lignes_type on public.lignes using btree (type);
create index if not exists idx_vehicules_live_updated_at on public.vehicules_live using btree (updated_at desc);
create index if not exists idx_arrets_signales_zone on public.arrets_signales using btree (latitude, longitude, statut);
create index if not exists idx_arrets_signales_statut on public.arrets_signales using btree (statut);

-- â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
-- Vues (security_invoker : la RLS de l'appelant s'applique)
-- â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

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

-- â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
-- Row Level Security
-- â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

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

-- DonnÃ©es de transport : lecture publique.
drop policy if exists "lines_read_public" on public.lignes;
create policy "lines_read_public" on public.lignes
    for select to anon, authenticated using (true);

drop policy if exists "stops_read_public" on public.arrets;
create policy "stops_read_public" on public.arrets
    for select to anon, authenticated using (true);

drop policy if exists "line_stops_read_public" on public.ligne_arrets;
create policy "line_stops_read_public" on public.ligne_arrets
    for select to anon, authenticated using (true);

-- ArrÃªts signalÃ©s : lecture des arrÃªts en attente/validÃ©s, insert public.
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

-- VÃ©hicules live : lecture publique (carte passager), Ã©criture propriÃ©taire.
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

-- Sessions / activitÃ©s / trajets : propriÃ©taire uniquement.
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

-- Ã‰valuations : le chauffeur lit les siennes, tout le monde peut en crÃ©er.
drop policy if exists "evaluations_select_own" on public.evaluations;
create policy "evaluations_select_own" on public.evaluations
    for select to authenticated using (chauffeur_id = auth.uid());

drop policy if exists "evaluations_insert_public" on public.evaluations;
create policy "evaluations_insert_public" on public.evaluations
    for insert to anon, authenticated with check (true);

-- â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
-- Realtime (idempotent : ignore les tables dÃ©jÃ  publiÃ©es)
-- â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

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

-- â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
-- PrivilÃ¨ges (la RLS reste la barriÃ¨re d'accÃ¨s)
-- â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

grant usage on schema public to anon, authenticated, service_role;

grant select on public.lignes, public.arrets, public.ligne_arrets,
    public.arrets_signales, public.vehicules_live
    to anon, authenticated;

-- Le SELECT est accordÃ© mais la policy "chauffeurs_select_self" limite les
-- lignes Ã  auth.uid() ; un visiteur anonyme obtient donc une relation vide
-- (et non une erreur) lors du embed PostgREST vehicules_live -> chauffeurs.
grant select on public.chauffeurs to anon, authenticated;

grant insert on public.arrets_signales, public.evaluations
    to anon, authenticated;

-- NÃ©cessaire pour la vue note_moyenne (security_invoker = true) : la policy
-- Ã©valuations_select_own limite dÃ©jÃ  les lignes Ã  auth.uid().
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


-- ============================================================
-- 02_rate_limiting.sql
-- ============================================================
-- Table pour le rate-limiting persistant et global par appareil / IP
CREATE TABLE IF NOT EXISTS public.api_rate_limits (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    identifier VARCHAR(255) NOT NULL,
    endpoint VARCHAR(100) NOT NULL,
    request_count INT NOT NULL DEFAULT 1,
    window_start TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_api_rate_limits_lookup 
ON public.api_rate_limits (identifier, endpoint, window_start);

-- Fonction pour vÃ©rifier et incrÃ©menter le rate limit (fenÃªtre glissante)
CREATE OR REPLACE FUNCTION public.check_and_increment_rate_limit(
    p_identifier VARCHAR(255),
    p_endpoint VARCHAR(100),
    p_max_requests INT,
    p_window_seconds INT
) RETURNS BOOLEAN AS $$
DECLARE
    v_record RECORD;
    v_now TIMESTAMPTZ := NOW();
    v_window_start TIMESTAMPTZ;
BEGIN
    v_window_start := v_now - (p_window_seconds || ' seconds')::INTERVAL;

    -- Nettoyer les vieux enregistrements
    DELETE FROM public.api_rate_limits 
    WHERE window_start < v_window_start;

    -- Chercher l'enregistrement actif
    SELECT * INTO v_record 
    FROM public.api_rate_limits
    WHERE identifier = p_identifier 
      AND endpoint = p_endpoint 
      AND window_start >= v_window_start
    FOR UPDATE;

    IF FOUND THEN
        IF v_record.request_count >= p_max_requests THEN
            RETURN FALSE;
        ELSE
            UPDATE public.api_rate_limits
            SET request_count = request_count + 1,
                updated_at = v_now
            WHERE id = v_record.id;
            RETURN TRUE;
        END IF;
    ELSE
        INSERT INTO public.api_rate_limits (identifier, endpoint, request_count, window_start)
        VALUES (p_identifier, p_endpoint, 1, v_now);
        RETURN TRUE;
    END IF;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;


-- ============================================================
-- 03_seed.sql
-- ============================================================
-- Transit CI â€” donnÃ©es de base restaurÃ©es depuis le dump du 2026-08-20.
-- Contenu : lignes (123) et arrÃªts (43).
-- Les tables chauffeurs / sessions / vÃ©hicules / trajets ne sont pas semÃ©es :
-- elles rÃ©fÃ©rencent auth.users et appartiennent aux comptes chauffeurs.
-- ligne_arrets Ã©tait vide dans le dump source (0 ligne).

begin;

insert into public.lignes (id, nom, type, depart, arrivee, created_at, prix, frequence, horaires, reseau, terminus_depart_lat, terminus_depart_lng, terminus_arrivee_lat, terminus_arrivee_lng) values
  ('28046797-51a5-4453-9a2a-5865776e7154', 'AdjamÃ© - Cocody', 'gbaka', 'AdjamÃ©', 'Cocody', '2026-06-30 08:24:42.965705+00', 200, null, null, null, null, null, null, null),
  ('c08641ce-8eee-4676-a7dd-b5aa620e57e9', 'AdjamÃ© - Yopougon', 'gbaka', 'AdjamÃ©', 'Yopougon', '2026-06-30 08:24:42.965705+00', 200, null, null, null, null, null, null, null),
  ('845b0126-f1e0-43e2-b856-a1b04d79bd5a', 'Yopougon - Plateau', 'warren', 'Yopougon', 'Plateau', '2026-06-30 08:24:42.965705+00', 200, null, null, null, null, null, null, null),
  ('6a348e1b-d67c-45ad-9145-fb6fea2a27b8', 'Abobo - AdjamÃ©', 'gbaka', 'Abobo', 'AdjamÃ©', '2026-06-30 08:24:42.965705+00', 200, null, null, null, null, null, null, null),
  ('cc5ef40d-d089-47c0-8aca-abb230edb29e', 'Marcory - Plateau', 'warren', 'Marcory', 'Plateau', '2026-06-30 08:24:42.965705+00', 200, null, null, null, null, null, null, null),
  ('aad4b04b-49ab-47a5-b14c-78fa422ed758', 'Cocody - Plateau', 'woro_woro', 'Cocody', 'Plateau', '2026-06-30 08:24:42.965705+00', 200, null, null, null, null, null, null, null),
  ('cbb690e5-d891-4443-9861-200b9172af8a', 'Port-BouÃ«t - Marcory', 'gbaka', 'Port-BouÃ«t', 'Marcory', '2026-06-30 08:24:42.965705+00', 200, null, null, null, null, null, null, null),
  ('df514cbb-3477-404e-ad87-c5a1d54ea5cc', 'Bingerville - Cocody', 'woro_woro', 'Bingerville', 'Cocody', '2026-06-30 08:24:42.965705+00', 200, null, null, null, null, null, null, null),
  ('d963d7ef-49c3-4973-ade0-712a08ccb3ad', 'Bus 6', 'sotra', 'AÃ©roport', 'Gare Sud Plateau', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.2535026, -3.9342336, 5.2526715, -3.934588),
  ('0d194a72-c447-4afd-abdf-9f7904b4d89d', 'Bus 15', 'sotra', 'Abobo Sogefiha', 'Gare Sud Plateau', '2026-07-02 14:45:40.747489+00', 200, '25 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3145193, -4.0181269, 5.3149574, -4.0190515),
  ('5789d1f6-4557-438a-abc9-62fb98c9c009', 'Bus 91', 'sotra', 'Gare Sud', 'LibertÃ© AdjamÃ©', '2026-07-02 14:45:40.747489+00', 200, '48 min', 'Mo-Su,PH 05:00-20:00', 'monbus', 5.3534412, -4.0160729, 5.3534368, -4.0151186),
  ('89dc58d9-5263-4dc7-b826-4603fa90f507', 'Bus 37', 'sotra', 'Gare Sud', 'Yopougon Camp Militaire', '2026-07-02 14:45:40.747489+00', 200, '37 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3229156, -4.0623811, 5.3229046, -4.0617308),
  ('c74a2935-721d-4277-86e2-f5b57863abf7', 'Bus 4', 'sotra', 'Gare Marcory', 'AttÃ©coubÃ©', '2026-07-02 14:45:40.747489+00', 200, '40 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3437965, -4.0345445, 5.3437105, -4.0345466),
  ('fb0569b8-552c-46b3-bcf8-66b6573fd31c', 'Bus 45', 'sotra', 'Gare Nord SOTRA AdjamÃ©', 'Abobo Escalier', '2026-07-02 14:45:40.747489+00', 200, '18 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3592199, -4.0277051, 5.3589202, -4.028142),
  ('34dbf10c-0a1b-4464-9d88-75e20625ef55', 'Bus 79', 'sotra', 'AdjamÃ© LibertÃ©', 'Gendarmerie Abobo', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.3545752, -4.0163607, 5.3547573, -4.0162923),
  ('62db1a88-31e3-48ec-bcf3-8b7654d210d8', 'Bus 14', 'sotra', 'Gare Marcory', 'Gare Williamsville', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3671114, -4.023523, 5.3675208, -4.0235374),
  ('ea35a8ff-1e52-4344-8ff4-3085ef9f3dad', 'Bus 64', 'sotra', 'Gare Nord SOTRA AdjamÃ©', 'Gare Blockauss', '2026-07-02 14:45:40.747489+00', 200, '44 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3587283, -4.0274939, 5.3589613, -4.0273462),
  ('b64ae80f-3e54-48cb-b413-4ca66720f140', 'Bus 49', 'sotra', 'Abobo Sogefiha', 'Gare Campus Cocody', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.4355005, -4.0152871, 5.435116, -4.012751),
  ('c04de45e-f83a-4159-8c87-39c429876538', 'Bus 2', 'sotra', 'Gare Marcory', 'CitÃ© Fairmont', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3089795, -3.9839007, 5.3081317, -3.9847756),
  ('c48fed4e-652f-40b7-805a-0a8317873612', 'Bus 20', 'sotra', 'Gare Sud', 'Yopougon Micao', '2026-07-02 14:45:40.747489+00', 200, '27 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3767559, -4.094525, 5.3728422, -4.096511),
  ('d8b83515-a514-492b-9e3c-077c5a0b7625', 'Bus 39', 'sotra', 'Gare Sud', 'Niangon Sud droite', '2026-07-02 14:45:40.747489+00', 200, '28 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3225962, -4.1045352, 5.3218564, -4.103435),
  ('7ddc186d-1b6d-493b-b542-a2753979a83c', 'Bus 85', 'sotra', 'Yopougon KoutÃ© / PhalÃ¨ne', 'Campus Cocody', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3463953, -3.9936375, 5.3465065, -3.994625),
  ('b00a522f-4202-4cb0-83dd-a3668533b980', 'Bus 7', 'sotra', 'Gare Marcory', 'CitÃ© Vridi', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3087455, -3.9838452, 5.3081317, -3.9847756),
  ('ad1b7e4b-d3f7-4b10-8d55-d2c3f0f2ec66', 'Bus 54', 'sotra', 'Gendarmerie Abobo', 'CitÃ© Administrative', '2026-07-02 14:45:40.747489+00', 200, '20 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.4234525, -4.0189139, 5.4267956, -4.0203914),
  ('1efdf556-6419-47d7-b4cf-046e4da137d3', 'Bus 42', 'sotra', 'Abobo DoumÃ©', 'Yopougon Sideci', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3198586, -4.0803066, 5.3242011, -4.0805244),
  ('93fa8ef6-e7fd-4dd5-bc13-5380cd8011cb', 'Bus 611', 'sotra', 'Gendarmerie Abobo', 'CHU AngrÃ©', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.4263458, -4.0199125, 5.4260975, -4.0198185),
  ('c50d6e2d-5615-4479-b212-427af4ceb547', 'Bus 84', 'sotra', 'Gare Nord', 'Blockauss', '2026-07-02 14:45:40.747489+00', 200, '32 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3250791, -4.0016061, 5.3232873, -4.0021046),
  ('35042f5a-e41e-475f-a12b-9c14a0b202ed', 'Bus 206', 'sotra', 'HÃ´tel de ville', 'Yopougon KoutÃ© / Saint-AndrÃ©', '2026-07-02 14:45:40.747489+00', 200, '96 min', 'Mo-Su,PH 09:00-17:00', 'Express', 5.3295451, -4.0733984, 5.3237338, -4.0197103),
  ('4d1a529d-e62f-40f3-beed-068eae5fd03c', 'Bus 90', 'sotra', 'Blockauss', 'CHU AngrÃ©', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3250791, -4.0016061, 5.3232873, -4.0021046),
  ('626ab353-6f6f-4488-b433-5da4bf82b40b', 'Bus 47', 'sotra', 'Abobo DoumÃ©', 'Yopougon AttiÃ©', '2026-07-02 14:45:40.747489+00', 200, '40 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3104252, -4.0353654, 5.3102193, -4.0353599),
  ('38731f64-1631-42d9-aa55-1ddda310ce69', 'Bus 27', 'sotra', 'Gare Sud', 'Niangon Sud gauche', '2026-07-02 14:45:40.747489+00', 200, '23 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3161807, -4.0897683, 5.3160901, -4.0900625),
  ('ae89a2fa-2ee5-44fb-afb7-36003811c66f', 'Bus 30', 'sotra', 'Gare Sud', 'Yopougon KoutÃ©', '2026-07-02 14:45:40.747489+00', 200, '34 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3295751, -4.0736981, 5.3297137, -4.0738439),
  ('138a0251-77a3-4cc1-ae73-e4341b57acde', 'Bus 94', 'sotra', 'Blockauss', 'Gare Marcory', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'Wibus', 5.3250791, -4.0016061, 5.3232873, -4.0021046),
  ('75760c48-a08b-4c6b-80c2-7e98c84028ef', 'Bus 40', 'sotra', 'Yopougon KoutÃ©', 'Gare Sud', '2026-07-02 14:45:40.747489+00', 200, '32 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3295751, -4.0736981, 5.3297137, -4.0738439),
  ('f1813a4d-8299-4ab3-92ae-d3c932321da9', 'Bus 80', 'sotra', 'CHU AngrÃ©', 'Abobo Biabou', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.3999405, -3.9570889, 5.3997908, -3.9569266),
  ('b5104d7a-c506-4545-b24d-869120a4599c', 'Bus 720', 'sotra', 'Yopougon Lavage Saint AndrÃ©', 'Rond-point Palmeraie', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.361426, -3.9590464, 5.360987, -3.958713),
  ('38b14e06-b356-4741-bb4d-fe1cc8ee97f4', 'Bus 60', 'sotra', 'Mairie Abobo', 'Mairie Anyama', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.4233945, -4.0187827, 5.4217426, -4.0185098),
  ('b1ca0cbc-181f-47c5-8380-2b8c5a2604a7', 'Bus 58', 'sotra', 'AdjamÃ© LibertÃ©', 'Port de pÃªche', '2026-07-02 14:45:40.747489+00', 200, '53 min', 'Mo-Su,PH 09:00-17:00', 'monbus', 5.2875736, -4.0058882, 5.2875615, -4.0057749),
  ('7e2770f1-40fe-4396-909d-bea1ec922fa8', 'Bus 704', 'sotra', 'Abobo BaoulÃ© / Dokui / AngrÃ© ChÃ¢teau', 'Saint Jean', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'Wibus', 5.41545, -3.9931199, 5.397021, -4.0026512),
  ('168b2f7f-56c8-4b05-9e0c-8cf1bfe21c1d', 'Bus 43', 'sotra', 'Yopougon KoutÃ©', 'Gare Nord', '2026-07-02 14:45:40.747489+00', 200, '22 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3295751, -4.0736981, 5.3297137, -4.0738439),
  ('99eb76ee-cc9b-4db6-9d52-2cd376b0729e', 'Bus 44', 'sotra', 'Abobo DoumÃ©', 'Yopougon CitÃ© Verte', '2026-07-02 14:45:40.747489+00', 200, '50 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3320314, -4.1123508, 5.3322934, -4.1104851),
  ('f8259f19-5580-49f1-91f9-9792beebc7fd', 'Bus 92', 'sotra', 'Gare Koumassi', 'Gare Nord', '2026-07-02 14:45:40.747489+00', 200, '17 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3111365, -3.9450528, 5.3106181, -3.9446389),
  ('ac38cd8e-7a5f-4b54-94ee-d05c8b70d07a', 'Bus 22', 'sotra', 'Gare Nord', 'Entente Treichville', '2026-07-02 14:45:40.747489+00', 200, '28 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3046846, -4.0013548, 5.3020916, -4.00043),
  ('d1739978-65d4-4194-9d43-f2ddd6225733', 'Bus 5', 'sotra', 'Koumassi Nord-Est', 'CitÃ© Administrative', '2026-07-02 14:45:40.747489+00', 200, '35 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3311948, -4.0236951, 5.3309818, -4.0236977),
  ('342ecb81-b9ec-4f0a-af32-211cdcdf7b41', 'Bus 16', 'sotra', 'Abobo Biabou', 'Gare Nord', '2026-07-02 14:45:40.747489+00', 200, '24 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.4564091, -3.9725747, 5.4565286, -3.9729085),
  ('0f056fbf-60e3-4754-8533-1a1dfd8b819b', 'Bus 75', 'sotra', 'Abobo BaoulÃ©', 'CitÃ© Administrative', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.4158626, -3.9932613, 5.4159579, -3.9930721),
  ('3a685e55-0ca0-40d9-9df8-15136085c32b', 'Bus 56', 'sotra', 'Koumassi Nord-Est', 'Cocody CHU', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3461932, -3.9940699, 5.3465065, -3.994625),
  ('b966f38e-f0d5-4e4e-a342-2ae42fd09971', 'Bus 82', 'sotra', 'Gare Sud', 'AngrÃ©', '2026-07-02 14:45:40.747489+00', 200, '27 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3148182, -4.0187254, 5.3149574, -4.0190515),
  ('fba211aa-309a-4fb1-8037-a0868fbbbca3', 'Bus 727', 'sotra', 'Yopougon Lavage Saint AndrÃ©', 'Cocody Saint Jean', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.3437212, -4.0733333, 5.3418525, -4.0733784),
  ('3609c1e6-819a-4b12-b30b-a63b2c733181', 'Bus 59', 'sotra', 'Gare Nord', 'CHU Treichville', '2026-07-02 14:45:40.747489+00', 200, '16 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.2949319, -4.0040291, 5.2949865, -4.0041585),
  ('7c34b7b9-ad64-4265-8f36-6753a1556e6d', 'Bus 719', 'sotra', 'Yopougon Lavage Saint AndrÃ©', 'AngrÃ© Terminus 81-82', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.3437212, -4.0733333, 5.3422597, -4.0738262),
  ('21addddd-6e21-4bcb-bade-4425c75d003e', 'Bus 83', 'sotra', 'Gare Nord', 'Riviera Sogefiha / Ã‰cole de Police', '2026-07-02 14:45:40.747489+00', 200, '14 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3534597, -3.9701917, 5.3502735, -3.9881929),
  ('a496a6e5-1be8-4b7f-9e29-7c6784c9fe43', 'Bus 19', 'sotra', 'Gare Nord', 'Vridi Iran', '2026-07-02 14:45:40.747489+00', 200, '10 min', 'Mo-Su,PH 04:00-22:00', 'monbus', 5.2562322, -3.9975022, 5.2563788, -3.99752),
  ('97c06151-ddda-4441-9242-f880b69ccd81', 'Bus 10', 'sotra', 'Gare Sud', 'Gare Nord', '2026-07-02 14:45:40.747489+00', 200, '40 min', 'Mo-Su,PH 05:00-20:00', 'monbus', 5.358563, -4.0279103, 5.3589613, -4.0273462),
  ('dd8bfe32-afa6-4c3b-b6f2-368035894102', 'Bus 11', 'sotra', 'Koumassi Prodomo / Mesano', 'AdjamÃ© LibertÃ©', '2026-07-02 14:45:40.747489+00', 200, '13 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.2992053, -3.9532819, 5.3534368, -4.0151186),
  ('7da30f7e-f9ac-48b2-9953-97ec236c4fa2', 'Bus 610', 'sotra', 'AdjamÃ© LibertÃ©', 'Bingerville', '2026-07-02 14:45:40.747489+00', 200, '44 min', 'Mo-Su,PH 09:00-17:00', 'Wibus', 5.3606692, -3.8840846, 5.3610565, -3.8840613),
  ('edbbb0ab-a8eb-479c-ad9c-7f1a30372876', 'Bus 25', 'sotra', 'Gare Sud', 'Koumassi Sicogi', '2026-07-02 14:45:40.747489+00', 200, '69 min', 'Mo-Su,PH 09:00-22:00', 'monbus', 5.288251, -3.9543347, 5.2873134, -3.9541118),
  ('e626cedb-85a1-4e48-89bf-81297eeb1e29', 'Bus 209', 'sotra', 'Gare Sud', 'Gandhi', '2026-07-02 14:45:40.747489+00', 200, '28 min', 'Mo-Su,PH 05:00-22:00', 'Express', 5.3148675, -4.0183027, 5.3149574, -4.0190515),
  ('fd36ddd9-72ea-468c-b902-1fc04d24f1aa', 'Bus 28', 'sotra', 'Gare Sud', 'Mpouto - CIAD / Riviera 2', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3283739, -3.941038, 5.3535575, -3.9730654),
  ('26f50a04-c951-4037-9341-24af958d24bc', 'Bus 702', 'sotra', 'CitÃ© Eden', 'La Vie', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'Wibus', 5.3283882, -3.9402471, 5.3283917, -3.9401859),
  ('e265c88c-468c-45d6-b512-a3f333e069b2', 'Bus 81', 'sotra', 'Gare Nord', 'AngrÃ©', '2026-07-02 14:45:40.747489+00', 200, '25 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3591773, -4.0278037, 5.3589742, -4.0272732),
  ('1b49f9b8-990d-428f-aa32-ab323c65dce7', 'Bus 12', 'sotra', 'Gare Nord', 'Port-BouÃ«t Phare', '2026-07-02 14:45:40.747489+00', 200, '20 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3590972, -4.0280081, 5.3589613, -4.0273462),
  ('bc16a216-30c6-41ca-9d3b-66ca90877a77', 'Bus 713', 'sotra', 'Gendarmerie Abobo', 'Grand carrefour Koumassi', '2026-07-02 14:45:40.747489+00', 200, '25 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.4234525, -4.0189139, 5.4267452, -4.0201999),
  ('ac22b7d8-8368-4358-888f-2818130afa53', 'Bus 8', 'sotra', 'Abobo Akeikoi Village', 'Gare Nord', '2026-07-02 14:45:40.747489+00', 200, '18 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.4603911, -4.0110129, 5.4604455, -4.0110137),
  ('a20a363d-3a9b-481d-9bfd-e18e53912e93', 'Bus 36', 'sotra', 'Gare Nord', 'Yopougon Abobo DoumÃ©', '2026-07-02 14:45:40.747489+00', 200, '34 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.358563, -4.0279103, 5.3589202, -4.028142),
  ('326827d2-8b39-40c7-88f1-fa38183bfd02', 'Bus 76', 'sotra', 'PK 18 Abobo', 'CitÃ© Administrative', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.4434902, -4.0484806, 5.4436359, -4.0484399),
  ('5719616d-71f2-4df9-b3ea-638efdcf048e', 'Bus 35', 'sotra', 'Cocody Gobelet', 'Gare Nord', '2026-07-02 14:45:40.747489+00', 200, '37 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3591137, -4.0278942, 5.3589742, -4.0272732),
  ('65f5d80c-c787-4389-8418-4e3a0f7e085d', 'Bus 24', 'sotra', 'CPMA Vridi', 'LycÃ©e municipal de Koumassi', '2026-07-02 14:45:40.747489+00', 200, '20 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.2568751, -3.9975061, 5.2678075, -4.0032203),
  ('285fbc8d-363c-4308-ab3d-7910d1dc3ae3', 'Bus 67', 'sotra', 'MarchÃ© de Treichville', 'Gonzagueville / Anani', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.240272, -3.9006159, 5.2368517, -3.8798725),
  ('a4c50e19-75c0-4a5f-9ed0-e07217ee157e', 'Bus 53', 'sotra', 'CitÃ© Vridi / Gonzagueville', 'Gare Campus', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3461932, -3.9940699, 5.3465065, -3.994625),
  ('e545981d-4c0e-4529-ab54-584ebd68c8a1', 'Bus 201', 'sotra', 'PK 18 Abobo', 'HÃ´tel de Ville', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 09:00-17:00', 'Express', 5.3238259, -4.0205945, 5.3237338, -4.0197103),
  ('0edeff7d-56d9-44f8-b976-b84036f538c1', 'Bus 203', 'sotra', 'Gare Sud', 'Gare Abobo Sogefiha', '2026-07-02 14:45:40.747489+00', 200, '24 min', 'Mo-Su,PH 05:00-20:00', 'Express', 5.4355058, -4.0151995, 5.435116, -4.012751),
  ('accceff1-4c91-4ff2-8002-9eeccba25ae3', 'Bus 52', 'sotra', 'Abobo SagbÃ©', 'Campus Cocody', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.4150792, -4.0332306, 5.4151054, -4.0335234),
  ('b6bfa3af-444d-410e-9ac5-eedb52fb02ee', 'Bus 61', 'sotra', 'Mairie Abobo', 'EbimpÃ©', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.4233945, -4.0187827, 5.4217426, -4.0185098),
  ('2e6a2608-4278-4986-9a36-a8567a72bbce', 'Bus 68', 'sotra', 'Anani', 'Gare Koumassi', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.2369018, -3.8802156, 5.2368517, -3.8798725),
  ('83f30a2b-691d-4a8d-b9c9-ea0e8bc1503f', 'Bus 205', 'sotra', 'Gare Sud', 'Djibi', '2026-07-02 14:45:40.747489+00', 200, '34 min', 'Mo-Su,PH 05:00-20:00', 'Express', 5.4029882, -3.9784539, 5.4032778, -3.9763412),
  ('e8d4c757-1125-4674-af3a-f949afaa5f07', 'Bus 3', 'sotra', 'Gare Nord', 'Marcory Anoumabo Aliodan', '2026-07-02 14:45:40.747489+00', 200, '22 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.359061, -4.0275147, 5.3589742, -4.0272732),
  ('7eaa34ff-bc34-4912-9633-b79a83c8ed79', 'Bus 51', 'sotra', 'Abobo SagbÃ©', 'CitÃ© Administrative', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.4150792, -4.0332306, 5.4151054, -4.0335234),
  ('e99059a7-68bd-494f-8772-de6b105273d6', 'Bus 46', 'sotra', 'Yopougon Sideci', 'Plateau CitÃ© Administrative', '2026-07-02 14:45:40.747489+00', 200, '35 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3198586, -4.0803066, 5.3242011, -4.0805244),
  ('983a5afa-73ec-4ec0-b3f0-f4a81d22ecd8', 'Bus 23', 'sotra', 'Port-BouÃ«t Vridi Canal', 'Gare Koumassi', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.2938375, -3.9564267, 5.2938999, -3.9561633),
  ('690ff74c-c0a6-407f-9105-8b78bd1ef225', 'Bus 78', 'sotra', 'Mbadon', 'Gare Nord', '2026-07-02 14:45:40.747489+00', 200, '24 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3286558, -3.9324268, 5.3285146, -3.9322435),
  ('2135ec35-c645-487a-8cf0-bcafb6f31d0c', 'Bus 87', 'sotra', 'La Vie', 'Bingerville', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3455277, -4.0027315, 5.3452972, -4.0027583),
  ('c88f0e8e-f4fa-4d04-8342-a47cb93f6f7d', 'Bus 21', 'sotra', 'CHU de Treichville', 'DÃ©pÃ´t Cocody', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3503879, -3.9881641, 5.3502735, -3.9881929),
  ('bd8cc083-7f57-4555-a621-3b4a7dd2dad2', 'Bus 18', 'sotra', 'Gare Sud Plateau', 'Centre Pilote Port-BouÃ«t', '2026-07-02 14:45:40.747489+00', 200, '48 min', 'Mo-Su,PH 05:00-20:00', 'monbus', 5.2607923, -3.9638958, 5.2609582, -3.9638576),
  ('d34f809b-4005-4057-a89a-15d92cb4d8c0', 'Bus 41', 'sotra', 'AdjamÃ© LibertÃ©', 'Mpouto', '2026-07-02 14:45:40.747489+00', 200, '96 min', 'Mo-Su,PH 09:00-17:00', 'monbus', 5.3534412, -4.0160729, 5.3534362, -4.0155244),
  ('8e6f0f14-f73f-4975-9e2b-98d51e82825d', 'Bus 26', 'sotra', 'Gare Nord', 'Gare Koumassi', '2026-07-02 14:45:40.747489+00', 200, '22 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3587676, -4.0273874, 5.3589742, -4.0272732),
  ('6a4febd2-a324-4689-9ab0-f17ebaaa3ebc', 'Bus 31', 'sotra', 'Marcory Aliodan', 'Commissariat Port', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3029373, -3.9638466, 5.301234, -3.9632904),
  ('14adcd39-126f-498f-9b09-81951fac7330', 'Bus 32', 'sotra', 'Akromiambla', 'Commissariat Port', '2026-07-02 14:45:40.747489+00', 200, '45 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3122906, -3.9527607, 5.3088167, -3.9492939),
  ('7050fdbb-4e62-4dac-b8b7-0b70a9531b62', 'Bus 33', 'sotra', 'Koumassi Akromiambla', 'Gare Sud Plateau', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-20:00', 'monbus', 5.3122906, -3.9527607, 5.3088167, -3.9492939),
  ('2b81636e-2de5-4b3b-acec-2943ab6139a0', 'Bus 13', 'sotra', 'AdjamÃ© LibertÃ©', 'Koumassi HÃ´pital / Gare', '2026-07-02 14:45:40.747489+00', 200, '22 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.2941429, -3.9551373, 5.3534368, -4.0151186),
  ('81302512-5f8e-42f6-b0af-12763509cf54', 'Bus 34', 'sotra', 'CitÃ© Administrative', 'Yopougon Gesco', '2026-07-02 14:45:40.747489+00', 200, '55 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3312414, -4.0238837, 5.3317793, -4.0227837),
  ('ab6e502f-cf57-4cfd-8dda-9434e1fad5b9', 'Bus 50', 'sotra', 'Gare Nord', 'Gare Koumassi', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3534639, -4.0258635, 5.3589613, -4.0273462),
  ('af8bb6e7-f5a1-4efb-be6b-e0673cde5f7a', 'Bus 210', 'sotra', 'Gare Sud', 'Cocody SCI Les Rosiers', '2026-07-02 14:45:40.747489+00', 200, '40 min', 'Mo-Su,PH 05:00-20:00', 'Express', 5.3808532, -3.9644532, 5.380994, -3.9644655),
  ('74105cef-56b6-459b-876a-e59571062c1f', 'Bus 38', 'sotra', 'Yopougon KoweÃ¯t', 'Yopougon Micao', '2026-07-02 14:45:40.747489+00', 200, '50 min', 'Mo-Su,PH 05:00-22:00', 'Wibus', 5.3221507, -4.0540832, 5.3221691, -4.0507686),
  ('8c81c9aa-49e8-4560-b1ed-5326913ed9e7', 'Bus 726', 'sotra', 'Yopougon AttiÃ© - Amondji', 'Gare Sud', '2026-07-02 14:45:40.747489+00', 200, '15 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.3147459, -4.0181659, 5.3149574, -4.0190515),
  ('4c7e1d1d-ba98-4e0b-a9ef-88e6eea940c9', 'Bus 715', 'sotra', 'Grand carrefour Koumassi', 'Sococe Deux plateaux', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.2891786, -3.970828, 5.287045, -3.9704116),
  ('f5118033-0a80-46cf-ae89-46d68f28dc1d', 'Bus 716', 'sotra', 'Grand carrefour Koumassi', 'Carrefour Palmeraie Riviera III', '2026-07-02 14:45:40.747489+00', 200, '45 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.363397, -3.9596467, 5.3635916, -3.9597021),
  ('768d4b26-4520-4b82-ab9e-8cf8e7e4dbb2', 'Bus 717', 'sotra', 'Anani', 'HÃ´tel de ville', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.2369018, -3.8802156, 5.2368517, -3.8798725),
  ('8ed473f1-42df-4358-bc28-82d90ea045ff', 'Bus 718', 'sotra', 'AdjamÃ© LibertÃ©', 'Gonzagueville', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.3534362, -4.0155244, 5.3534368, -4.0151186),
  ('767828b5-48ec-4292-aa2c-4a650f592259', 'Bus 729', 'sotra', 'Yopougon KoweÃ¯t', 'Carrefour Palmeraie Riviera III', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.363397, -3.9596467, 5.3635916, -3.9597021),
  ('fe8c1406-4f18-45d8-828f-43c68ce1cabb', 'Bus 212', 'sotra', 'Gare Sud', 'Niangon Sud droite', '2026-07-02 14:45:40.747489+00', 200, '32 min', 'Mo-Su,PH 05:00-20:00', 'Express', 5.3147459, -4.0181659, 5.3149559, -4.0189509),
  ('69870328-d692-4989-b63b-b5fdda189965', 'Bus 770', 'sotra', 'Akeikoi Abobo', 'CHU Treichville', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.4604455, -4.0110137, 5.4604885, -4.0110143),
  ('bbeec1a7-2e13-4a6f-a5e3-0054552431f2', 'Bus 211', 'sotra', 'CitÃ© Administrative', 'Terminus Gonzagueville', '2026-07-02 14:45:40.747489+00', 200, '15 min', 'Mo-Su,PH 05:00-22:00', 'Express', 5.3309818, -4.0236977, 5.3307262, -4.0237053),
  ('5cd54235-1ae2-46d4-916a-aa551833b05c', 'Bus 772', 'sotra', 'PK 18', 'Vridi Iran', '2026-07-02 14:45:40.747489+00', 200, '20 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.4436164, -4.0485496, 5.4436359, -4.0484399),
  ('45f2b33e-7677-4b04-8dd2-1ac021302f55', 'Bus 721', 'sotra', 'CHU Treichville', 'Riviera Palmeraie', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.2949319, -4.0040291, 5.2949865, -4.0041585),
  ('022a4817-0fc5-4bf2-81c2-dbb41079e603', 'Bus 77', 'sotra', 'Abobo Gendarmerie', 'Yopougon CHU / Micao', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.4283917, -4.0222397, 5.4267121, -4.0210869),
  ('c3a00e7c-5a1c-409e-a180-63495e78909a', 'Bus 712', 'sotra', 'Yopougon Lavage Saint-AndrÃ© / Amondji', 'Grand carrefour Koumassi', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.3395617, -4.0837805, 5.287045, -3.9704116),
  ('e0a0b10b-c785-4ff1-88af-54c83122f4e8', 'Bus 710', 'sotra', 'Feh Kesse / Abatta Village', 'La Vie', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 09:00-17:00', 'Wibus', 5.3742836, -3.9118171, 5.3262305, -3.9158652),
  ('030d7bb7-15db-4853-804a-e60936fe2f10', 'Bus 708', 'sotra', 'La Vie', 'Plateau Gare Sud', '2026-07-02 14:45:40.747489+00', 200, '96 min', 'Mo-Su,PH 05:00-20:00', 'Wibus', 5.3485509, -4.0029632, 5.3485978, -4.0026705),
  ('4795e661-9290-4810-8702-f50c0d051d76', 'Bus 705', 'sotra', 'Terminus 81/82', 'Riviera 2', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'Wibus', 5.4028717, -3.9853269, 5.4031457, -3.985293),
  ('afa8107a-3cee-431c-b335-3fdfd8a6fb85', 'Bus 86', 'sotra', 'Gare Nord', 'Nouveau Camp Akouedo', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su 07:00-09:00,17:00-20:00', 'monbus', 5.3589374, -4.0278162, 5.3589202, -4.028142),
  ('db330ce5-edf5-419b-8232-1aaf42eb7744', 'Bus 616', 'sotra', 'Abatta Village', 'Gare Nord AdjamÃ©', '2026-07-02 14:45:40.747489+00', 200, '40 min', 'Mo-Su,PH 05:00-20:00', 'monbus / Navette', 5.3282649, -3.9166987, 5.3266064, -3.9161207),
  ('3ae05737-b02f-4cc1-9060-56e6c070c0c4', 'Bus 17', 'sotra', 'Gonzagueville / Anani', 'Vridi Canal / Port de pÃªche Treichville', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.2875736, -4.0058882, 5.240272, -3.9006159),
  ('65f8ab2f-5b2d-4c18-a32f-77955cb95e11', 'Bus 29', 'sotra', 'Gare Nord', 'Port-BouÃ«t derriÃ¨re Warf', '2026-07-02 14:45:40.747489+00', 200, '14 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3588717, -4.0279113, 5.3589742, -4.0272732),
  ('671e9a1b-d94e-4bf9-9004-c084c6846643', 'Bus 48', 'sotra', 'Saint Jean', 'Abobo Gendarmerie', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su,PH 05:00-22:00', 'monbus', 5.3368922, -4.003815, 5.3369218, -4.0039293),
  ('9effcf56-a761-4b38-8531-6d3c11621b39', 'Bus 771', 'sotra', 'Yopougon Niangon', 'Vridi Iran', '2026-07-02 14:45:40.747489+00', 200, '30 min', 'Mo-Su 07:00-09:00,17:00-20:00', 'monbus / Navette', 5.2562322, -3.9975022, 5.2563788, -3.99752),
  ('3be04da7-429e-462d-a892-d69264e458e3', 'Bus 501', 'sotra', 'Yopougon Abobo DoumÃ©', 'Treichville', '2026-07-02 14:45:40.747489+00', 200, '5 min', 'Mo-Su,PH 05:00-22:00', 'monbato', 5.310867, -4.0158986, 5.3106316, -4.0345976),
  ('9e3944c5-1810-44a2-96ce-c387d9c4e20a', 'Bus 503', 'sotra', 'Yopougon Abobo DoumÃ©', 'Plateau', '2026-07-02 14:45:40.747489+00', 200, '5 min', 'Mo-Su,PH 05:00-22:00', 'monbato', 5.3140435, -4.0176322, 5.3106316, -4.0345976),
  ('e7aa2de2-8c4b-450c-9f09-27ef036a2b40', 'Bus 502', 'sotra', 'Treichville', 'Blockauss', '2026-07-02 14:45:40.747489+00', 200, '5 min', 'Mo-Su,PH 05:00-22:00', 'monbato', 5.310867, -4.0158986, 5.3211088, -4.0021225),
  ('6283a55f-cfdf-494e-bd80-eeefb56a4cb4', 'Bus 775', 'sotra', 'CHU Treichville', 'AngrÃ© ChÃ¢teau', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.4123472, -3.9815837, 5.4128194, -3.9808943),
  ('9179eaed-8065-4875-be2c-e1d83f12ba45', 'Bus 773', 'sotra', 'Bingerville', 'Gare Sud', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.3606692, -3.8840846, 5.3610565, -3.8840613),
  ('197f3065-0561-4df9-9909-a7bcab741d0c', 'Bus 701', 'sotra', 'Terminus 81/82', 'Orca DÃ©co', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'Wibus', 5.4035686, -3.9834036, 5.4037614, -3.9848878),
  ('2883483d-5ad7-4cbb-bf4c-34a9f3ff9202', 'Bus 728', 'sotra', 'Ecole de police', 'Yopougon Lubafrique', '2026-07-02 14:45:40.747489+00', 200, '60 min', 'Mo-Su,PH 05:00-22:00', 'monbus / Navette', 5.3503879, -3.9881641, 5.3502735, -3.9881929)
on conflict (id) do nothing;

insert into public.arrets (id, nom, latitude, longitude, commune, type, created_at) values
  ('d10d6098-fcca-4c0f-bf0b-870a2a3c394c', 'AdjamÃ© Gare Nord', 5.3667, -4.0197, 'AdjamÃ©', 'gare', '2026-07-11 02:16:47.023343+00'),
  ('c25f6363-ed92-44bf-bcdb-8b0ab2c8f648', 'AdjamÃ© MarchÃ©', 5.3645, -4.0183, 'AdjamÃ©', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('78288512-372f-4add-8f89-4a8dd114b381', 'AdjamÃ© LibertÃ©', 5.3621, -4.0201, 'AdjamÃ©', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('14d8fe59-3b5e-40f9-9ce7-05faf7b21835', 'AdjamÃ© 220 Logements', 5.3589, -4.0215, 'AdjamÃ©', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('771fa89d-89ed-4e5c-ba64-4f48cec44917', 'Plateau Gare Sud', 5.3189, -4.0228, 'Plateau', 'gare', '2026-07-11 02:16:47.023343+00'),
  ('fc451801-7355-4293-b2a9-e26a4a6ff928', 'Plateau Mairie', 5.321, -4.024, 'Plateau', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('22f205b7-1439-4427-b987-128768a67951', 'Plateau La Pyramide', 5.3198, -4.0215, 'Plateau', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('063a8444-e3e3-4e7f-a453-9eaeac3973d2', 'Plateau IndÃ©niÃ©', 5.3175, -4.0199, 'Plateau', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('a87ed629-a9a0-4e3a-9e92-7fc02950d717', 'Plateau Terminal Lagune', 5.316, -4.018, 'Plateau', 'terminus', '2026-07-11 02:16:47.023343+00'),
  ('d06e36b9-d1d3-4b4f-b38d-74d1ed19e10c', 'Treichville Gare', 5.298, -4.012, 'Treichville', 'gare', '2026-07-11 02:16:47.023343+00'),
  ('26cb1387-fb93-42dc-936b-b5f30794642c', 'Treichville MarchÃ©', 5.2965, -4.0098, 'Treichville', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('03dbe659-d9d9-48a3-8dd0-a9bbb58541a0', 'Treichville Avenue 17', 5.295, -4.0075, 'Treichville', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('1b6c6f13-6704-4235-9bf6-c98953710cc6', 'Port-BouÃ«t AÃ©roport', 5.2619, -3.9267, 'Port-BouÃ«t', 'terminus', '2026-07-11 02:16:47.023343+00'),
  ('f308b149-289e-44b7-bd43-5a1f807c81e3', 'Yopougon Gare Selmer', 5.3456, -4.0789, 'Yopougon', 'gare', '2026-07-11 02:16:47.023343+00'),
  ('8ba98062-0a15-4957-93fa-f22ad010374f', 'Yopougon MarchÃ©', 5.3478, -4.0812, 'Yopougon', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('40e33925-7918-45cf-bee6-962910ae2319', 'Yopougon Siporex', 5.3512, -4.0845, 'Yopougon', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('cd5bd7b9-5437-4e50-a1e1-b84eb52b6688', 'Yopougon Wassakara', 5.3534, -4.0923, 'Yopougon', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('bea5a12e-3c80-4fc4-b54e-35fb4b115f35', 'Yopougon KoutÃ©', 5.3489, -4.1012, 'Yopougon', 'terminus', '2026-07-11 02:16:47.023343+00'),
  ('e431e96a-6290-466e-ba56-261fd6666470', 'Abobo Gare', 5.4123, -4.0134, 'Abobo', 'gare', '2026-07-11 02:16:47.023343+00'),
  ('ec4c34db-1a1c-4858-b430-93961dd5a436', 'Abobo Mairie', 5.4198, -4.0167, 'Abobo', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('41ccacdd-3807-4a54-b49a-738443670285', 'Abobo Anador', 5.4267, -4.0089, 'Abobo', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('c34ef72f-b87c-4681-aaf1-3d928bc26c29', 'Abobo PK18', 5.4312, -4.0045, 'Abobo', 'terminus', '2026-07-11 02:16:47.023343+00'),
  ('7d150c8b-ea71-41f3-94aa-9bbabef110f2', 'Abobo BaoulÃ©', 5.4089, -4.0198, 'Abobo', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('dc0be6b0-9a35-483a-9779-a2414d28d446', 'Koumassi Gare', 5.2934, -3.9867, 'Koumassi', 'gare', '2026-07-11 02:16:47.023343+00'),
  ('9d74348a-1c2b-4163-9573-f63c1966c731', 'Koumassi MarchÃ©', 5.2956, -3.9845, 'Koumassi', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('6283e2f8-6761-4aa7-b74d-e71f13575a61', 'Koumassi Remblais', 5.2912, -3.9823, 'Koumassi', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('6d8c7039-2eb3-4a7f-b08b-511d3c923e0b', 'Cocody Gare', 5.3589, -3.9823, 'Cocody', 'gare', '2026-07-11 02:16:47.023343+00'),
  ('6f0feb9e-e027-41d2-8798-b1e8e2ce7e37', 'Cocody Riviera 2', 5.3634, -3.9756, 'Cocody', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('06e53a4c-de9a-40e7-a7e1-339e4fadfbc1', 'Cocody Riviera 3', 5.3712, -3.9689, 'Cocody', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('22083d97-87c4-4ec5-aaf4-a5559215879f', 'Cocody AngrÃ©', 5.3823, -3.9612, 'Cocody', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('24a11fdc-290f-47f7-aadd-bda82f58e871', 'AngrÃ© Terminal', 5.3901, -3.9545, 'Cocody', 'terminus', '2026-07-11 02:16:47.023343+00'),
  ('3cdab21e-eb42-4221-976f-2e9f0ee537e9', 'Cocody 2 Plateaux', 5.3745, -3.9734, 'Cocody', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('adcf3112-3ac4-4600-ac2b-ca457215586c', 'Cocody Ambassades', 5.3512, -3.9878, 'Cocody', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('1c364ef2-716c-4128-9460-8f0a30b18959', 'Marcory Gare', 5.3012, -3.9934, 'Marcory', 'gare', '2026-07-11 02:16:47.023343+00'),
  ('3ad980b0-19a6-4179-b7f4-15c7a0880926', 'Zone 4 Carrefour', 5.3089, -3.9912, 'Marcory', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('9fb826e8-47aa-415b-b202-2deff23aadcf', 'Marcory Anoumabo', 5.2978, -3.9956, 'Marcory', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('b9a61f2f-5df7-41f6-aa24-36175b5e81a7', 'Bingerville Terminal', 5.3567, -3.8912, 'Bingerville', 'terminus', '2026-07-11 02:16:47.023343+00'),
  ('9dbd8cbb-ab88-40b6-98e2-55f8564d39d6', 'Bingerville MarchÃ©', 5.3534, -3.8945, 'Bingerville', 'arret', '2026-07-11 02:16:47.023343+00'),
  ('1b93864c-be3b-42b6-a130-893630a28e80', 'Grand-Bassam EntrÃ©e', 5.2234, -3.7456, 'Grand-Bassam', 'terminus', '2026-07-11 02:16:47.023343+00'),
  ('fe98b298-39bb-436b-bffb-fc536e105846', 'Terminal Lagune Plateau', 5.316, -4.018, 'Plateau', 'terminus', '2026-07-11 02:16:47.023343+00'),
  ('88fb865f-bf3c-4c9b-988a-8ce37f6e52e0', 'Terminal Lagune Treichville', 5.2934, -4.0056, 'Treichville', 'terminus', '2026-07-11 02:16:47.023343+00'),
  ('01e46ca5-5758-406a-919f-499b967472ad', 'Terminal Lagune Locodjro', 5.3312, -4.0534, 'Yopougon', 'terminus', '2026-07-11 02:16:47.023343+00'),
  ('d0a1bc41-9f8f-49b7-8342-2cfb5f006004', 'Terminal Lagune Abidjan Nord', 5.3823, -4.0089, 'Abobo', 'terminus', '2026-07-11 02:16:47.023343+00')
on conflict (id) do nothing;

commit;


