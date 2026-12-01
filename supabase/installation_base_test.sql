-- =====================================================================
-- INSTALLATION COMPLÈTE d'une base neuve (base de TEST) — généré par outils/installation-base-test.mjs
-- À exécuter UNE fois dans le SQL Editor du projet de test (jamais sur la vraie base).
-- Contient : 01, 02, 03, 04, 05, 06, 07, 08, 09, 10, 11, 12, 13, 14, 16, 17, 18, 19, 20, 21, 22, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 75, 76, 77, 78, 79, 80, 81.
-- Ensuite : créer son compte (Authentication > Users), se mettre admin (voir en bas),
-- importer le calendrier dans l'outil (.ics), puis lancer supabase/demo_donnees_test.sql.
-- =====================================================================

-- #####################################################################
-- 01_schema.sql
-- #####################################################################
-- =====================================================================
-- Outil Sponsoring <-> Régie — HC Fribourg-Gottéron
-- 01_schema.sql : types, tables, index, fonctions métier, vues
-- À exécuter dans Supabase > SQL Editor (ou via `supabase db push`),
-- puis 02_securite.sql, puis 03_donnees_depart.sql.
-- =====================================================================

create extension if not exists pg_trgm;   -- recherche tolérante sur les noms de sponsors

-- ---------------------------------------------------------------------
-- 1. Types
-- ---------------------------------------------------------------------
create type role_app        as enum ('sponsoring', 'regie', 'admin');
create type famille_produit as enum ('emplacement', 'slide', 'temps', 'exclusif');
create type mode_vente      as enum ('saison', 'match', 'les_deux');
create type type_vente      as enum ('saison', 'match');
create type origine_sponsor as enum ('sponsor', 'club', 'ligue');
create type type_match      as enum ('saison', 'playoffs', 'amical');
create type moment_diffusion as enum (
  'avant_match', 'echauffement', 'apres_echauffement', 'pendant_jeu',
  'pause_tiers', 'arret_de_jeu', 'fin_de_match', 'continu');
create type frequence_diffusion as enum (
  'par_match', 'par_tiers', 'par_pause', 'echauffement', 'fin_de_match', 'autre');
create type regle_rotation  as enum ('unique', 'alterner', 'equilibrer', 'par_match', 'par_langue');
create type statut_ligne    as enum (
  'brouillon', 'vendu', 'fichiers_attendus', 'a_valider', 'valide', 'programme', 'termine', 'annule');
create type statut_asset    as enum ('a_valider', 'valide', 'refuse', 'archive');
create type statut_passage  as enum ('prevu', 'diffuse', 'non_diffuse', 'suspendu');
create type type_demande    as enum ('nouveau_sponsor', 'ajout_produit', 'changement_visuel', 'suppression', 'autre');
create type statut_demande  as enum ('nouvelle', 'en_cours', 'question', 'traitee');

-- ---------------------------------------------------------------------
-- 2. Référentiels (gérés par les admins)
-- ---------------------------------------------------------------------
create table profiles (
  id          uuid primary key references auth.users (id) on delete cascade,
  email       text not null,
  nom         text,
  role        role_app,                      -- null = compte en attente d'activation par un admin
  created_at  timestamptz not null default now()
);

create table saisons (
  id       uuid primary key default gen_random_uuid(),
  libelle  text not null unique,             -- ex. '2026-27'
  debut    date not null,
  fin      date not null,
  active   boolean not null default false,
  check (fin > debut)
);
create unique index saisons_une_seule_active on saisons (active) where active;

create table matchs (
  id          uuid primary key default gen_random_uuid(),
  saison_id   uuid not null references saisons (id),
  numero      int  not null,                 -- 1, 2, 3… dans la saison (sert à « 1 match sur 2 »)
  date_heure  timestamptz not null,
  adversaire  text not null,
  type        type_match not null default 'saison',
  created_at  timestamptz not null default now(),
  unique (saison_id, numero)
);
create index matchs_date on matchs (date_heure);

create table produits (
  id                       uuid primary key default gen_random_uuid(),
  nom                      text not null unique,
  categorie                text,              -- regroupement d'affichage : 'LED bandes', 'Young Dragons', 'Action scenes'…
  famille                  famille_produit not null,
  support                  text,              -- 'Anneau LED', 'Vidéotron', 'Angles', 'Bande LED', 'LED Sportcafé'…
  mode_vente               mode_vente not null default 'saison',
  moment_defaut            moment_diffusion,
  -- capacité
  capacite_s               int,               -- famille 'temps' : secondes disponibles par match (null = non plafonné)
  emplacements_requis      int  default 1,    -- famille 'emplacement' : 1 pour 3M, 2 pour 6M
  logos_par_slide          int,               -- famille 'slide'
  duree_par_slide_s        int,               -- famille 'slide' : durée d'affichage d'une slide
  -- specs attendues des fichiers
  largeur_px               int,
  hauteur_px               int,
  formats                  text[],            -- ex. '{png,jpg,mp4}'
  duree_max_s              int,
  poids_max_mo             int,
  -- liens entre produits
  lie_a_produit_id         uuid references produits (id),   -- vidéotron <-> anneau LED couplé
  diffuse_dans_produit_id  uuid references produits (id),   -- slides -> diffusées dans la pub pause tiers
  actif                    boolean not null default true,
  created_at               timestamptz not null default now(),
  check (famille <> 'slide' or logos_par_slide > 0)
);

create table emplacements (
  id            uuid primary key default gen_random_uuid(),
  bande         text not null,                -- '3M' (anneaux A/B) ou '6M' (anneaux C/D)
  anneau        text not null,                -- 'A', 'B', 'C', 'D'
  zone          text not null,                -- 'OUEST', 'NORD-OUEST', 'NORD'…
  position      int  not null,                -- ordre physique dans l'anneau
  reserve_club  boolean not null default false,
  largeur_px    int not null default 300,
  hauteur_px    int not null default 80,
  unique (anneau, position)
);

-- ---------------------------------------------------------------------
-- 3. Sponsors, contrats, lignes vendues
-- ---------------------------------------------------------------------
create table sponsors (
  id                   uuid primary key default gen_random_uuid(),
  nom                  text not null,
  alias                text[] not null default '{}',   -- variantes d'écriture rencontrées
  origine              origine_sponsor not null default 'sponsor',
  contact_nom          text,
  email                text,
  telephone            text,
  commercial_id        uuid references profiles (id),
  remplace_sponsor_id  uuid references sponsors (id),  -- « Frienergie remplace Ewatra »
  actif                boolean not null default true,
  notes                text,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now()
);
create unique index sponsors_nom_unique on sponsors (lower(nom));
create index sponsors_nom_trgm on sponsors using gin (nom gin_trgm_ops);

create table contrats (
  id                uuid primary key default gen_random_uuid(),
  sponsor_id        uuid not null references sponsors (id),
  saison_debut_id   uuid not null references saisons (id),
  saison_fin_id     uuid not null references saisons (id),   -- = début pour un contrat d'une saison
  reference         text,
  notes             text,
  created_by        uuid references profiles (id) default auth.uid(),
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);
create index contrats_sponsor on contrats (sponsor_id);

create table demandes (
  id                   uuid primary key default gen_random_uuid(),
  sponsor_id           uuid references sponsors (id),      -- null tant qu'un nouveau sponsor n'est pas créé
  sponsor_nom_saisi    text,                               -- nom tel que saisi pour un nouveau sponsor
  type                 type_demande not null,
  date_effet           date,
  match_effet_id       uuid references matchs (id),        -- alternative à la date : « dès le match du 26.9 »
  remarque_sponsoring  text,
  reponse_regie        text,
  statut               statut_demande not null default 'nouvelle',
  cree_par             uuid references profiles (id) default auth.uid(),
  traite_par           uuid references profiles (id),
  traite_le            timestamptz,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now(),
  check (sponsor_id is not null or sponsor_nom_saisi is not null)
);
create index demandes_statut on demandes (statut);

create table demandes_produits (
  demande_id  uuid references demandes (id) on delete cascade,
  produit_id  uuid references produits (id),
  primary key (demande_id, produit_id)
);

create table lignes_vendues (
  id                 uuid primary key default gen_random_uuid(),
  contrat_id         uuid not null references contrats (id) on delete cascade,
  produit_id         uuid not null references produits (id),
  demande_id         uuid references demandes (id),
  type_vente         type_vente not null default 'saison',
  inclut_playoffs    boolean not null default false,
  date_debut         date,                   -- « dès le 26.9 » ; null = début du contrat
  date_fin           date,                   -- date d'effet d'une suppression ; null = fin du contrat
  -- diffusion
  duree_s            int,                    -- durée d'un passage (temps d'antenne)
  occurrences        int not null default 1, -- nombre de passages par match
  frequence          frequence_diffusion not null default 'par_match',
  moment             moment_diffusion,       -- null = moment par défaut du produit
  tiers              smallint[],             -- ex. '{1}' = uniquement au 1er tiers ; null = tous
  un_match_sur       int not null default 1 check (un_match_sur >= 1),
  priorite           int,                    -- ajustement manuel de l'ordre par la Régie
  avec_son           boolean not null default false,
  regle_rotation     regle_rotation not null default 'unique',
  ligne_couplee_id   uuid references lignes_vendues (id),   -- vidéo vidéotron <-> visuel anneau
  consignes          text,                   -- tout ce qui ne rentre pas dans les champs
  -- suivi
  statut             statut_ligne not null default 'brouillon',
  suspendue          boolean not null default false,
  motif_suspension   text,
  reprise_le         date,
  created_by         uuid references profiles (id) default auth.uid(),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  check (date_fin is null or date_debut is null or date_fin >= date_debut)
);
create index lignes_produit on lignes_vendues (produit_id);
create index lignes_contrat on lignes_vendues (contrat_id);
create index lignes_statut on lignes_vendues (statut);

create table lignes_matchs (
  ligne_id  uuid references lignes_vendues (id) on delete cascade,
  match_id  uuid references matchs (id) on delete cascade,
  primary key (ligne_id, match_id)
);

create table lignes_emplacements (
  ligne_id        uuid references lignes_vendues (id) on delete cascade,
  emplacement_id  uuid references emplacements (id),
  primary key (ligne_id, emplacement_id)
);
create index lignes_emplacements_empl on lignes_emplacements (emplacement_id);

-- ---------------------------------------------------------------------
-- 4. Visuels (assets) et passages
-- ---------------------------------------------------------------------
create table assets (
  id              uuid primary key default gen_random_uuid(),
  ligne_id        uuid not null references lignes_vendues (id) on delete cascade,
  demande_id      uuid references demandes (id),
  nom_visuel      text not null,             -- nom exact à retrouver dans Colosseo
  version         int  not null default 1,
  variante        text,                      -- 'FR', 'DE', 'V1', 'moitié nord'…
  match_id        uuid references matchs (id),   -- spot réservé à un match précis (règle par_match)
  storage_path    text,                      -- chemin dans le bucket 'assets'
  mime            text,
  largeur_px      int,
  hauteur_px      int,
  duree_s         numeric(6,2),
  taille_octets   bigint,
  avec_son        boolean,
  conformite      jsonb not null default '[]', -- alertes calculées au dépôt
  statut          statut_asset not null default 'a_valider',
  motif_refus     text,
  depose_par      uuid references profiles (id) default auth.uid(),
  depose_le       timestamptz not null default now(),
  valide_par      uuid references profiles (id),
  valide_le       timestamptz
);
create index assets_ligne on assets (ligne_id);
create index assets_statut on assets (statut);

create table passages (
  id              uuid primary key default gen_random_uuid(),
  ligne_id        uuid not null references lignes_vendues (id) on delete cascade,
  match_id        uuid not null references matchs (id) on delete cascade,
  asset_id        uuid references assets (id) on delete set null,
  ordre           int,
  statut          statut_passage not null default 'prevu',
  motif           text,
  saisi_colosseo  boolean not null default false,
  saisi_par       uuid references profiles (id),
  pointe_par      uuid references profiles (id),
  pointe_le       timestamptz,
  created_at      timestamptz not null default now(),
  unique (ligne_id, match_id)
);
create index passages_match on passages (match_id);

create table journal (
  id          bigint generated always as identity primary key,
  table_nom   text not null,
  ligne_id    uuid,
  action      text not null,
  user_id     uuid default auth.uid(),
  le          timestamptz not null default now(),
  avant       jsonb,
  apres       jsonb
);
create index journal_ligne on journal (ligne_id);

-- =====================================================================
-- 5. Fonctions métier
-- =====================================================================

-- Matchs couverts par une ligne vendue --------------------------------
create or replace function matchs_de_ligne(p_ligne uuid)
returns table (match_id uuid)
language sql stable
set search_path = public
as $$
  with l as (
    select lv.*, c.saison_debut_id, c.saison_fin_id
    from lignes_vendues lv join contrats c on c.id = lv.contrat_id
    where lv.id = p_ligne
  ),
  bornes as (
    select l.*, sd.debut as contrat_debut, sf.fin as contrat_fin
    from l
    join saisons sd on sd.id = l.saison_debut_id
    join saisons sf on sf.id = l.saison_fin_id
  )
  -- vente par match : les matchs cochés
  select lm.match_id
  from bornes b join lignes_matchs lm on lm.ligne_id = b.id
  where b.type_vente = 'match'
  union
  -- vente à la saison : tous les matchs à domicile de la période
  select m.id
  from bornes b
  join matchs m on m.date_heure::date between b.contrat_debut and b.contrat_fin
  where b.type_vente = 'saison'
    and (m.type = 'saison' or (m.type = 'playoffs' and b.inclut_playoffs))
    and (b.date_debut is null or m.date_heure::date >= b.date_debut)
    and (b.date_fin   is null or m.date_heure::date <= b.date_fin)
    and ((m.numero - 1) % b.un_match_sur) = 0
$$;

-- Choix du visuel d'un passage selon la règle de rotation --------------
create or replace function choisir_asset(p_ligne uuid, p_match uuid)
returns uuid
language plpgsql stable
set search_path = public
as $$
declare
  v_regle regle_rotation;
  v_num   int;
  v_nb    int;
  v_id    uuid;
begin
  select regle_rotation into v_regle from lignes_vendues where id = p_ligne;
  select numero into v_num from matchs where id = p_match;

  if v_regle = 'par_match' then
    select id into v_id from assets
    where ligne_id = p_ligne and statut = 'valide' and match_id = p_match
    order by version desc limit 1;
    if v_id is not null then return v_id; end if;
  end if;

  if v_regle in ('alterner', 'equilibrer') then
    select count(*) into v_nb from assets where ligne_id = p_ligne and statut = 'valide' and match_id is null;
    if v_nb > 0 then
      select id into v_id from assets
      where ligne_id = p_ligne and statut = 'valide' and match_id is null
      order by coalesce(variante, ''), version
      offset ((v_num - 1) % v_nb) limit 1;
      return v_id;
    end if;
  end if;

  -- 'unique', 'par_langue' (tous les visuels valides sont affichés dans la préparation) ou repli
  select id into v_id from assets
  where ligne_id = p_ligne and statut = 'valide' and match_id is null
  order by version desc, depose_le desc limit 1;
  return v_id;
end $$;

-- (Re)génère les passages d'une ligne ----------------------------------
-- Ne touche jamais aux passages déjà pointés ni aux matchs passés.
create or replace function generer_passages(p_ligne uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_statut statut_ligne;
begin
  select statut into v_statut from lignes_vendues where id = p_ligne;

  -- ligne pas (ou plus) active : on retire les passages futurs non pointés
  if v_statut in ('brouillon', 'annule') then
    delete from passages p using matchs m
    where p.ligne_id = p_ligne and m.id = p.match_id
      and p.statut = 'prevu' and m.date_heure >= now();
    return;
  end if;

  -- retirer les passages futurs de matchs qui ne sont plus couverts
  delete from passages p using matchs m
  where p.ligne_id = p_ligne and m.id = p.match_id
    and p.statut = 'prevu' and m.date_heure >= now()
    and p.match_id not in (select match_id from matchs_de_ligne(p_ligne));

  -- créer les passages manquants
  insert into passages (ligne_id, match_id, asset_id)
  select p_ligne, x.match_id, choisir_asset(p_ligne, x.match_id)
  from matchs_de_ligne(p_ligne) x
  on conflict (ligne_id, match_id) do nothing;

  -- rafraîchir le visuel des passages futurs non encore saisis dans Colosseo
  update passages p set asset_id = choisir_asset(p.ligne_id, p.match_id)
  from matchs m
  where p.ligne_id = p_ligne and m.id = p.match_id
    and p.statut = 'prevu' and not p.saisi_colosseo and m.date_heure >= now();
end $$;

-- Contrôle d'un fichier déposé par rapport aux specs du produit ---------
create or replace function controler_asset(p_asset assets)
returns jsonb
language plpgsql stable
set search_path = public
as $$
declare
  pr   produits;
  ext  text;
  res  jsonb := '[]';
  nb   int;
begin
  select p.* into pr from produits p join lignes_vendues l on l.produit_id = p.id where l.id = p_asset.ligne_id;

  if pr.famille = 'emplacement' then
    -- un 3M = 300 x 80 px, un 6M = 600 x 80 px
    select greatest(count(*), coalesce(pr.emplacements_requis, 1)) into nb
    from lignes_emplacements where ligne_id = p_asset.ligne_id;
    pr.largeur_px := 300 * nb;
    pr.hauteur_px := 80;
  end if;

  if pr.largeur_px is not null and p_asset.largeur_px is not null
     and (p_asset.largeur_px <> pr.largeur_px or p_asset.hauteur_px <> pr.hauteur_px) then
    res := res || jsonb_build_object('code', 'dimensions',
      'message', format('Attendu %s x %s px, reçu %s x %s px',
                        pr.largeur_px, pr.hauteur_px, p_asset.largeur_px, p_asset.hauteur_px));
  end if;

  ext := lower(substring(coalesce(p_asset.storage_path, p_asset.nom_visuel) from '\.([A-Za-z0-9]+)$'));
  if pr.formats is not null and ext is not null and not (ext = any (pr.formats)) then
    res := res || jsonb_build_object('code', 'format',
      'message', format('Format .%s non accepté (attendu : %s)', ext, array_to_string(pr.formats, ', ')));
  end if;

  if pr.duree_max_s is not null and p_asset.duree_s > pr.duree_max_s then
    res := res || jsonb_build_object('code', 'duree',
      'message', format('Durée %s s > maximum %s s', p_asset.duree_s, pr.duree_max_s));
  end if;

  if pr.poids_max_mo is not null and p_asset.taille_octets > pr.poids_max_mo::bigint * 1024 * 1024 then
    res := res || jsonb_build_object('code', 'poids',
      'message', format('Fichier de %s Mo > maximum %s Mo',
                        round(p_asset.taille_octets / 1048576.0, 1), pr.poids_max_mo));
  end if;

  return res;
end $$;

-- Recherche de sponsor tolérante aux variantes ---------------------------
create or replace function rechercher_sponsors(q text, nb int default 10)
returns table (id uuid, nom text, score real)
language sql stable
set search_path = public
as $$
  select s.id, s.nom,
         greatest(similarity(s.nom, q),
                  coalesce((select max(similarity(a, q)) from unnest(s.alias) a), 0)) as score
  from sponsors s
  where s.nom ilike '%' || q || '%'
     or s.nom % q
     or exists (select 1 from unnest(s.alias) a where a ilike '%' || q || '%' or a % q)
  order by score desc, s.nom
  limit nb
$$;

-- Renouvellement : prolonge d'une saison les contrats choisis ------------
create or replace function renouveler_contrats(p_contrats uuid[], p_saison uuid)
returns int
language plpgsql
set search_path = public
as $$
declare n int;
begin
  update contrats set saison_fin_id = p_saison
  where id = any (p_contrats)
    and (select debut from saisons where id = p_saison) >
        (select fin   from saisons where id = contrats.saison_fin_id);
  get diagnostics n = row_count;
  perform generer_passages(l.id)
  from lignes_vendues l where l.contrat_id = any (p_contrats);
  return n;
end $$;

-- =====================================================================
-- 6. Triggers
-- =====================================================================

create or replace function tg_updated_at() returns trigger language plpgsql as $$
begin new.updated_at := now(); return new; end $$;

create trigger sponsors_updated  before update on sponsors       for each row execute function tg_updated_at();
create trigger contrats_updated  before update on contrats       for each row execute function tg_updated_at();
create trigger demandes_updated  before update on demandes       for each row execute function tg_updated_at();
create trigger lignes_updated    before update on lignes_vendues for each row execute function tg_updated_at();

-- Journal générique
create or replace function tg_journal() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into journal (table_nom, ligne_id, action, avant, apres)
  values (tg_table_name,
          coalesce((case when tg_op = 'DELETE' then old.id else new.id end), null),
          lower(tg_op),
          case when tg_op <> 'INSERT' then to_jsonb(old) end,
          case when tg_op <> 'DELETE' then to_jsonb(new) end);
  return coalesce(new, old);
end $$;

create trigger j_sponsors after insert or update or delete on sponsors       for each row execute function tg_journal();
create trigger j_contrats after insert or update or delete on contrats       for each row execute function tg_journal();
create trigger j_lignes   after insert or update or delete on lignes_vendues for each row execute function tg_journal();
create trigger j_assets   after insert or update or delete on assets         for each row execute function tg_journal();
create trigger j_demandes after insert or update or delete on demandes       for each row execute function tg_journal();

-- Ligne : « vendu » passe directement à « fichiers attendus »
create or replace function tg_ligne_statut() returns trigger language plpgsql as $$
begin
  if new.statut = 'vendu' then
    new.statut := case
      when exists (select 1 from assets where ligne_id = new.id and statut = 'valide') then 'programme'
      when exists (select 1 from assets where ligne_id = new.id and statut = 'a_valider') then 'a_valider'
      else 'fichiers_attendus' end;
  end if;
  return new;
end $$;
create trigger lignes_statut before insert or update of statut on lignes_vendues
  for each row execute function tg_ligne_statut();

-- Ligne modifiée -> passages régénérés
create or replace function tg_ligne_passages() returns trigger language plpgsql as $$
begin
  perform generer_passages(new.id);
  return null;
end $$;
create trigger lignes_passages after insert or update of
  statut, type_vente, inclut_playoffs, date_debut, date_fin, un_match_sur, regle_rotation, contrat_id
  on lignes_vendues for each row execute function tg_ligne_passages();

create or replace function tg_lignes_matchs() returns trigger language plpgsql as $$
begin
  perform generer_passages(coalesce(new.ligne_id, old.ligne_id));
  return null;
end $$;
create trigger lignes_matchs_passages after insert or delete on lignes_matchs
  for each row execute function tg_lignes_matchs();

-- Contrat prolongé -> passages régénérés
create or replace function tg_contrat_passages() returns trigger language plpgsql as $$
begin
  perform generer_passages(l.id) from lignes_vendues l where l.contrat_id = new.id;
  return null;
end $$;
create trigger contrats_passages after update of saison_debut_id, saison_fin_id on contrats
  for each row execute function tg_contrat_passages();

-- Nouveau match au calendrier -> passages des lignes à la saison
create or replace function tg_match_passages() returns trigger language plpgsql as $$
begin
  perform generer_passages(l.id)
  from lignes_vendues l
  where l.type_vente = 'saison' and l.statut not in ('brouillon', 'annule');
  return null;
end $$;
create trigger matchs_passages after insert or update of date_heure, type, numero on matchs
  for each row execute function tg_match_passages();

-- Asset : contrôle au dépôt, droits de validation, effets sur la ligne
create or replace function tg_asset_avant() returns trigger
language plpgsql security definer set search_path = public as $$
declare r role_app;
begin
  select role into r from profiles where id = auth.uid();

  if tg_op = 'INSERT' then
    select coalesce(max(version), 0) + 1 into new.version
    from assets where ligne_id = new.ligne_id and coalesce(variante, '') = coalesce(new.variante, '');
    new.statut := 'a_valider';
  end if;

  if tg_op = 'UPDATE' and new.statut is distinct from old.statut then
    if new.statut in ('valide', 'refuse') and coalesce(r::text, '') not in ('regie', 'admin') then
      raise exception 'Seule la Régie peut valider ou refuser un fichier';
    end if;
    if new.statut = 'refuse' and coalesce(new.motif_refus, '') = '' then
      raise exception 'Un motif est obligatoire pour refuser un fichier';
    end if;
    if new.statut in ('valide', 'refuse') then
      new.valide_par := auth.uid();
      new.valide_le  := now();
    end if;
  end if;

  new.conformite := controler_asset(new);
  return new;
end $$;
create trigger assets_avant before insert or update on assets
  for each row execute function tg_asset_avant();

create or replace function tg_asset_apres() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.statut = 'valide' then
    -- l'ancienne version de la même variante est archivée
    update assets set statut = 'archive'
    where ligne_id = new.ligne_id and id <> new.id and statut = 'valide'
      and coalesce(variante, '') = coalesce(new.variante, '')
      and coalesce(match_id::text, '') = coalesce(new.match_id::text, '');
  end if;

  update lignes_vendues l set statut = case
      when exists (select 1 from assets a where a.ligne_id = l.id and a.statut = 'valide') then 'programme'
      when exists (select 1 from assets a where a.ligne_id = l.id and a.statut = 'a_valider') then 'a_valider'
      else 'fichiers_attendus' end::statut_ligne
  where l.id = new.ligne_id and l.statut in ('fichiers_attendus', 'a_valider', 'valide', 'programme');

  perform generer_passages(new.ligne_id);
  return null;
end $$;
create trigger assets_apres after insert or update of statut on assets
  for each row execute function tg_asset_apres();

-- Demande traitée : horodatage
create or replace function tg_demande_traitee() returns trigger language plpgsql as $$
begin
  if new.statut = 'traitee' and old.statut is distinct from 'traitee' then
    new.traite_par := coalesce(new.traite_par, auth.uid());
    new.traite_le  := now();
  end if;
  return new;
end $$;
create trigger demandes_traitee before update on demandes
  for each row execute function tg_demande_traitee();

-- =====================================================================
-- 7. Vues
-- =====================================================================

-- Tout ce qui passe, à plat : alimente la vue produit, la vue match, les exports
create or replace view v_diffusions with (security_invoker = true) as
select
  p.id                  as passage_id,
  m.id                  as match_id,
  m.numero              as match_numero,
  m.date_heure,
  m.adversaire,
  m.type                as match_type,
  pr.id                 as produit_id,
  pr.nom                as produit,
  pr.categorie,
  pr.famille,
  pr.support,
  coalesce(l.moment, pr.moment_defaut) as moment,
  l.tiers,
  s.id                  as sponsor_id,
  s.nom                 as sponsor,
  s.origine,
  l.id                  as ligne_id,
  l.type_vente,
  coalesce(a.duree_s, l.duree_s) as duree_s,
  l.occurrences,
  coalesce(a.avec_son, l.avec_son) as avec_son,
  l.consignes,
  l.suspendue,
  a.id                  as asset_id,
  a.nom_visuel,
  a.variante,
  a.storage_path,
  p.ordre,
  p.statut              as statut_passage,
  p.saisi_colosseo,
  (select string_agg(e.anneau || '-' || e.zone || '-' || e.position, ', ' order by e.anneau, e.position)
     from lignes_emplacements le join emplacements e on e.id = le.emplacement_id
    where le.ligne_id = l.id) as emplacements
from passages p
join matchs m          on m.id = p.match_id
join lignes_vendues l  on l.id = p.ligne_id
join produits pr       on pr.id = l.produit_id
join contrats c        on c.id = l.contrat_id
join sponsors s        on s.id = c.sponsor_id
left join assets a     on a.id = p.asset_id;

-- Occupation par produit et par match
create or replace view v_capacite with (security_invoker = true) as
with temps as (
  -- temps vendu directement sur le produit
  select pr.id as produit_id, p.match_id,
         sum(coalesce(a.duree_s, l.duree_s, 0) * l.occurrences) as utilise
  from passages p
  join lignes_vendues l on l.id = p.ligne_id and not l.suspendue
  join produits pr on pr.id = l.produit_id and pr.famille = 'temps'
  left join assets a on a.id = p.asset_id
  where p.statut <> 'suspendu'
  group by 1, 2
),
slides as (
  -- les slides consomment du temps dans le produit où elles sont diffusées
  select pr.diffuse_dans_produit_id as produit_id, p.match_id,
         ceil(count(*)::numeric / pr.logos_par_slide) * coalesce(pr.duree_par_slide_s, 0) as utilise
  from passages p
  join lignes_vendues l on l.id = p.ligne_id and not l.suspendue
  join produits pr on pr.id = l.produit_id and pr.famille = 'slide'
  where pr.diffuse_dans_produit_id is not null
  group by pr.id, pr.diffuse_dans_produit_id, pr.logos_par_slide, pr.duree_par_slide_s, p.match_id
),
compte as (
  select l.produit_id, p.match_id, count(*) as nb
  from passages p join lignes_vendues l on l.id = p.ligne_id
  group by 1, 2
),
empl as (
  select p.match_id, count(distinct le.emplacement_id) as nb
  from passages p join lignes_emplacements le on le.ligne_id = p.ligne_id
  group by 1
),
empl_dispo as (
  select count(*) filter (where not reserve_club) as nb from emplacements
)
select
  pr.id as produit_id, pr.nom as produit, pr.famille, pr.support,
  m.id as match_id, m.numero as match_numero, m.date_heure,
  case pr.famille
    when 'temps'       then pr.capacite_s
    when 'exclusif'    then 1
    when 'emplacement' then (select nb from empl_dispo)
    else null end                                          as capacite,
  case pr.famille
    when 'temps'       then coalesce(t.utilise, 0) + coalesce((select sum(utilise) from slides sl
                                                               where sl.produit_id = pr.id and sl.match_id = m.id), 0)
    when 'emplacement' then coalesce(e.nb, 0)
    else coalesce(c.nb, 0) end                             as utilise,
  case pr.famille when 'temps' then 'secondes'
                  when 'emplacement' then 'emplacements (toutes bandes)'
                  when 'slide' then 'logos'
                  else 'sponsors' end                      as unite,
  case when pr.famille = 'slide'
       then ceil(coalesce(c.nb, 0)::numeric / pr.logos_par_slide) end as nb_slides
from produits pr
cross join matchs m
left join temps  t on t.produit_id = pr.id and t.match_id = m.id
left join compte c on c.produit_id = pr.id and c.match_id = m.id
left join empl   e on e.match_id = m.id and pr.famille = 'emplacement'
where pr.actif;

-- Alertes (la capacité ne bloque pas, elle signale)
create or replace view v_alertes with (security_invoker = true) as
select 'capacite_depassee' as type, produit || ' — match ' || match_numero as objet,
       format('%s / %s %s', round(utilise), capacite, unite) as detail, match_id, produit_id, null::uuid as emplacement_id
from v_capacite
where capacite is not null and utilise > capacite and famille <> 'emplacement'
union all
select 'emplacement_double', e.anneau || '-' || e.zone || '-' || e.position || ' — match ' || m.numero,
       count(distinct le.ligne_id) || ' lignes sur le même emplacement', p.match_id, null, e.id
from lignes_emplacements le
join emplacements e on e.id = le.emplacement_id
join passages p on p.ligne_id = le.ligne_id
join matchs m on m.id = p.match_id
group by e.id, e.anneau, e.zone, e.position, p.match_id, m.numero
having count(distinct le.ligne_id) > 1
union all
select 'emplacements_manquants', pr.nom || ' — ' || s.nom,
       format('%s emplacement(s) attribué(s) sur %s', count(le.emplacement_id), pr.emplacements_requis),
       null, pr.id, null
from lignes_vendues l
join produits pr on pr.id = l.produit_id and pr.famille = 'emplacement'
join contrats c on c.id = l.contrat_id
join sponsors s on s.id = c.sponsor_id
left join lignes_emplacements le on le.ligne_id = l.id
where l.statut not in ('brouillon', 'annule', 'termine')
group by l.id, pr.id, pr.nom, s.nom, pr.emplacements_requis
having count(le.emplacement_id) < pr.emplacements_requis;

-- Préparation Colosseo : playlist d'un match, son d'abord, avec les changements.
-- Les logos sur slides sont regroupés en une seule entrée par produit (la vidéo des slides).
create or replace view v_preparation_colosseo with (security_invoker = true) as
with precedent as (
  select m.id as match_id,
         (select m2.id from matchs m2
           where m2.saison_id = m.saison_id and m2.date_heure < m.date_heure
           order by m2.date_heure desc limit 1) as match_precedent_id
  from matchs m
),
lignes as (
  -- diffusions individuelles (hors slides)
  select d.match_id, d.match_numero, d.date_heure, d.adversaire, d.support, d.produit,
         d.moment, d.tiers, d.sponsor, d.nom_visuel, d.variante, d.duree_s, d.occurrences,
         d.avec_son, d.emplacements, d.consignes, d.suspendue, d.saisi_colosseo, d.passage_id,
         d.ordre,
         case
           when prev.passage_id is null                   then 'ajout'
           when prev.asset_id is distinct from d.asset_id then 'nouveau_visuel'
         end as changement
  from v_diffusions d
  join precedent pc on pc.match_id = d.match_id
  left join v_diffusions prev
         on prev.match_id = pc.match_precedent_id and prev.ligne_id = d.ligne_id
  where d.famille <> 'slide'
  union all
  -- une entrée par produit « slides » : durée = nombre de slides x durée d'une slide
  select d.match_id, d.match_numero, d.date_heure, d.adversaire,
         coalesce(cible.support, d.support), d.produit, coalesce(cible.moment_defaut, d.moment), null,
         'HCFG', d.produit || ' (' || ceil(count(*)::numeric / pr.logos_par_slide) || ' slides, '
                 || count(*) || ' logos)',
         null, ceil(count(*)::numeric / pr.logos_par_slide) * coalesce(pr.duree_par_slide_s, 0), 1,
         false, null, null, false, bool_and(d.saisi_colosseo), null, null,
         case when count(*) filter (where prev.passage_id is null) > 0
              then 'logos_modifies' end
  from v_diffusions d
  join produits pr on pr.id = d.produit_id
  left join produits cible on cible.id = pr.diffuse_dans_produit_id
  join precedent pc on pc.match_id = d.match_id
  left join v_diffusions prev
         on prev.match_id = pc.match_precedent_id and prev.ligne_id = d.ligne_id
  where d.famille = 'slide' and not d.suspendue
  group by d.match_id, d.match_numero, d.date_heure, d.adversaire, cible.support, d.support,
           d.produit, cible.moment_defaut, d.moment, pr.logos_par_slide, pr.duree_par_slide_s
)
select match_id, match_numero, date_heure, adversaire, support, produit, moment, tiers,
       row_number() over (partition by match_id, support
                          order by avec_son desc, ordre nulls last, sponsor, produit) as ordre_saisie,
       sponsor, nom_visuel, variante, duree_s, occurrences, avec_son, emplacements, consignes,
       suspendue, saisi_colosseo, passage_id, changement
from lignes;

-- Ce qui passait au match précédent et ne passe plus
create or replace view v_colosseo_retraits with (security_invoker = true) as
with precedent as (
  select m.id as match_id,
         (select m2.id from matchs m2
           where m2.saison_id = m.saison_id and m2.date_heure < m.date_heure
           order by m2.date_heure desc limit 1) as match_precedent_id
  from matchs m
)
select pc.match_id, prev.support, prev.produit, prev.sponsor, prev.nom_visuel
from precedent pc
join v_diffusions prev on prev.match_id = pc.match_precedent_id
where not exists (select 1 from passages p
                  where p.match_id = pc.match_id and p.ligne_id = prev.ligne_id);

-- Occupation des emplacements LED (plan de la patinoire)
create or replace view v_plan_emplacements with (security_invoker = true) as
select e.id as emplacement_id, e.bande, e.anneau, e.zone, e.position, e.reserve_club,
       s.nom as sponsor, pr.nom as produit, l.id as ligne_id, l.statut,
       sd.libelle as saison_debut, sf.libelle as saison_fin
from emplacements e
left join lignes_emplacements le on le.emplacement_id = e.id
left join lignes_vendues l on l.id = le.ligne_id and l.statut not in ('annule', 'termine')
left join produits pr on pr.id = l.produit_id
left join contrats c on c.id = l.contrat_id
left join sponsors s on s.id = c.sponsor_id
left join saisons sd on sd.id = c.saison_debut_id
left join saisons sf on sf.id = c.saison_fin_id;


-- #####################################################################
-- 02_securite.sql
-- #####################################################################
-- =====================================================================
-- Outil Sponsoring <-> Régie — 02_securite.sql
-- Comptes, rôles, règles d'accès (RLS) et stockage des fichiers
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Création automatique du profil à la première connexion
--    Seules les adresses @fribourg-gotteron.ch sont acceptées.
--    Le rôle reste vide : un admin l'attribue avant tout accès.
-- ---------------------------------------------------------------------
create or replace function handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if lower(new.email) not like '%@fribourg-gotteron.ch' then
    raise exception 'Adresse non autorisée : %', new.email;
  end if;
  insert into profiles (id, email) values (new.id, lower(new.email));
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function handle_new_user();

-- ---------------------------------------------------------------------
-- 2. Fonctions d'aide (security definer pour éviter la récursion RLS)
-- ---------------------------------------------------------------------
create or replace function mon_role() returns role_app
language sql stable security definer set search_path = public as $$
  select role from profiles where id = auth.uid()
$$;

create or replace function est_membre() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and role is not null)
$$;

create or replace function a_role(variadic roles role_app[]) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select role = any (roles) from profiles where id = auth.uid()), false)
$$;

-- Un utilisateur ne peut pas changer son propre rôle
create or replace function tg_profil_role() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- auth.uid() est vide dans le SQL Editor / service role : utile pour nommer le premier admin
  if new.role is distinct from old.role and auth.uid() is not null and not a_role('admin') then
    raise exception 'Seul un admin peut modifier un rôle';
  end if;
  return new;
end $$;
create trigger profiles_role before update on profiles
  for each row execute function tg_profil_role();

-- ---------------------------------------------------------------------
-- 3. RLS : tout le monde (membre actif) lit tout ;
--    l'écriture dépend du rôle.
-- ---------------------------------------------------------------------
alter table profiles            enable row level security;
alter table saisons             enable row level security;
alter table matchs              enable row level security;
alter table produits            enable row level security;
alter table emplacements        enable row level security;
alter table sponsors            enable row level security;
alter table contrats            enable row level security;
alter table demandes            enable row level security;
alter table demandes_produits   enable row level security;
alter table lignes_vendues      enable row level security;
alter table lignes_matchs       enable row level security;
alter table lignes_emplacements enable row level security;
alter table assets              enable row level security;
alter table passages            enable row level security;
alter table journal             enable row level security;

-- Profils : chacun voit son profil ; les membres voient l'équipe ; l'admin gère
create policy profiles_lecture on profiles for select to authenticated
  using (id = auth.uid() or est_membre());
create policy profiles_maj_soi on profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());
create policy profiles_admin on profiles for all to authenticated
  using (a_role('admin')) with check (a_role('admin'));

-- Lecture pour tous les membres actifs
do $$
declare t text;
begin
  foreach t in array array['saisons','matchs','produits','emplacements','sponsors','contrats',
                           'demandes','demandes_produits','lignes_vendues','lignes_matchs',
                           'lignes_emplacements','assets','passages','journal']
  loop
    execute format('create policy %1$s_lecture on %1$I for select to authenticated using (est_membre())', t);
  end loop;
end $$;

-- Référentiels : admin uniquement
do $$
declare t text;
begin
  foreach t in array array['saisons','matchs','produits','emplacements']
  loop
    execute format('create policy %1$s_admin on %1$I for all to authenticated
                    using (a_role(''admin'')) with check (a_role(''admin''))', t);
  end loop;
end $$;

-- Données commerciales : Sponsoring, Régie et admin créent et modifient ;
-- seul l'admin supprime (on préfère « annulé » / « terminé » à la suppression).
do $$
declare t text;
begin
  foreach t in array array['sponsors','contrats','demandes','demandes_produits',
                           'lignes_vendues','lignes_matchs','lignes_emplacements','assets']
  loop
    execute format('create policy %1$s_insert on %1$I for insert to authenticated
                    with check (a_role(''sponsoring'',''regie'',''admin''))', t);
    execute format('create policy %1$s_update on %1$I for update to authenticated
                    using (a_role(''sponsoring'',''regie'',''admin''))
                    with check (a_role(''sponsoring'',''regie'',''admin''))', t);
    execute format('create policy %1$s_delete on %1$I for delete to authenticated
                    using (a_role(''admin''))', t);
  end loop;
end $$;

-- Les liaisons produits / matchs / emplacements d'une demande ou d'une ligne
-- doivent pouvoir être décochées par les équipes.
create policy demandes_produits_delete_equipe on demandes_produits for delete to authenticated
  using (a_role('sponsoring', 'regie'));
create policy lignes_matchs_delete_equipe on lignes_matchs for delete to authenticated
  using (a_role('sponsoring', 'regie'));
create policy lignes_emplacements_delete_equipe on lignes_emplacements for delete to authenticated
  using (a_role('sponsoring', 'regie'));

-- Passages : générés automatiquement ; la Régie ordonne, pointe et coche Colosseo
create policy passages_update on passages for update to authenticated
  using (a_role('regie', 'admin')) with check (a_role('regie', 'admin'));
create policy passages_admin on passages for all to authenticated
  using (a_role('admin')) with check (a_role('admin'));

-- Journal : écrit uniquement par les triggers (security definer), jamais à la main

-- Valider / refuser un fichier : contrôlé dans le trigger assets_avant (Régie ou admin).

-- ---------------------------------------------------------------------
-- 4. Stockage des fichiers : bucket privé « assets »
--    Chemin conseillé : <sponsor_id>/<ligne_id>/<nom_du_fichier>
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('assets', 'assets', false)
on conflict (id) do nothing;

create policy assets_fichiers_lecture on storage.objects for select to authenticated
  using (bucket_id = 'assets' and est_membre());
create policy assets_fichiers_depot on storage.objects for insert to authenticated
  with check (bucket_id = 'assets' and a_role('sponsoring', 'regie', 'admin'));
create policy assets_fichiers_maj on storage.objects for update to authenticated
  using (bucket_id = 'assets' and a_role('regie', 'admin'));
create policy assets_fichiers_suppr on storage.objects for delete to authenticated
  using (bucket_id = 'assets' and a_role('admin'));


-- #####################################################################
-- 03_donnees_depart.sql
-- #####################################################################
-- =====================================================================
-- Outil Sponsoring <-> Régie — 03_donnees_depart.sql
-- Saison, catalogue produits et emplacements LED, d'après Airtable
-- et les réponses du cahier des charges (septembre 2026).
-- Les valeurs marquées « À CONFIRMER » sont des estimations.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Saison
-- ---------------------------------------------------------------------
insert into saisons (libelle, debut, fin, active)
values ('2026-27', '2026-08-01', '2027-04-30', true);

-- ---------------------------------------------------------------------
-- Temps d'antenne
-- ---------------------------------------------------------------------
insert into produits (nom, categorie, famille, support, mode_vente, moment_defaut,
                      capacite_s, largeur_px, hauteur_px, formats)
values
  ('Anneau LED',            'Anneau LED', 'temps', 'Anneau LED',    'les_deux', 'pendant_jeu',
     null, null, 80, '{png,jpg,mp4,mov}'),           -- capacité variable ; largeur À CONFIRMER
  ('Pub pause tiers',       'Vidéotron',  'temps', 'Vidéotron',     'les_deux', 'pause_tiers',
     17 * 60, 1920, 1080, '{mp4,mov}'),              -- 17 min maximum
  ('Pub après warm-up',     'Vidéotron',  'temps', 'Vidéotron',     'saison',   'apres_echauffement',
     null, 1920, 1080, '{mp4,mov}'),
  ('Pub arrêt de jeu',      'Vidéotron',  'temps', 'Vidéotron',     'les_deux', 'arret_de_jeu',
     null, 1920, 1080, '{mp4,mov}'),
  ('Pub warm-up',           'Vidéotron',  'temps', 'Vidéotron',     'les_deux', 'echauffement',
     null, 1920, 1080, '{mp4,mov}'),
  ('Angles match',          'Angles',     'temps', 'Angles',        'les_deux', 'continu',
     20 * 60, 256, 558, '{png,jpg,mp4,mov}'),        -- 20 min maximum
  ('LED Sportcafé (9M)',    'Sportcafé',  'temps', 'LED Sportcafé', 'les_deux', 'pendant_jeu',
     null, 1344, 96, '{png,jpg,mp4,mov}');

-- vidéotron <-> anneau LED (couplage inclus ou non selon la ligne vendue)
update produits set lie_a_produit_id = (select id from produits where nom = 'Anneau LED')
where nom = 'Pub pause tiers';

-- ---------------------------------------------------------------------
-- Emplacements fixes (bandes LED)
-- ---------------------------------------------------------------------
insert into produits (nom, categorie, famille, support, mode_vente, emplacements_requis, formats)
values
  ('LED 3M', 'LED bandes', 'emplacement', 'Bande LED', 'les_deux', 1, '{png,jpg}'),
  ('LED 6M', 'LED bandes', 'emplacement', 'Bande LED', 'les_deux', 2, '{png,jpg}');

-- ---------------------------------------------------------------------
-- Logos sur slides (diffusées dans la pub pause tiers)
-- duree_par_slide_s = 5 s : estimé d'après Airtable (Honorary ≈ 1 min 50) — À CONFIRMER
-- ---------------------------------------------------------------------
insert into produits (nom, categorie, famille, support, mode_vente, logos_par_slide, duree_par_slide_s,
                      formats, diffuse_dans_produit_id)
select v.nom, v.cat, 'slide', 'Vidéotron', 'saison', v.logos, 5,
       '{png,jpg,svg,eps,ai,pdf}', (select id from produits where nom = 'Pub pause tiers')
from (values
  ('Young Dragons Golden',          'Young Dragons', 4),
  ('Young Dragons Active',          'Young Dragons', 6),
  ('Young Dragons Honorary',        'Young Dragons', 12),
  ('Young Dragons Club de soutien', 'Young Dragons', 4),
  ('Ladies Legend Members',         'Ladies',        4),
  ('Ladies Ailes du Dragon',        'Ladies',        6),
  ('Ladies Founder Members',        'Ladies',        12)
) as v(nom, cat, logos);

-- ---------------------------------------------------------------------
-- Moments exclusifs
-- ---------------------------------------------------------------------
insert into produits (nom, categorie, famille, support, mode_vente, moment_defaut, formats)
values
  ('Sponsor du match', 'Sponsor du match', 'exclusif', 'Multi-supports', 'match',  null,      '{png,jpg,mp4,mov}'),
  ('Top Ring',         'Rings',            'exclusif', 'Top Ring',       'saison', 'continu', '{png,jpg,mp4,mov}'),
  ('Bottom Ring',      'Rings',            'exclusif', 'Bottom Ring',    'saison', 'continu', '{png,jpg,mp4,mov}');

-- Action scenes : un produit exclusif par scène (liste Airtable)
insert into produits (nom, categorie, famille, support, mode_vente, moment_defaut, formats)
select 'Action scene – ' || s, 'Action scenes', 'exclusif', 'Vidéotron', 'saison', 'pendant_jeu', '{mp4,mov,png}'
from unnest(array[
  'BCF Pregame','Boxplay','Challenge','Classement','Dernière minute','Echauffement',
  'Entrée Joueurs (Pause)','Faites du bruit','Fermeture Restos','Goal Home','Goal Neutre',
  'Goal Visitor','Logo','Match du jour','Merci et à bientôt','MVP','Pénalité Home',
  'Pénalité Visitor','Powerplay','Prochain Match','Puck de match','Reprise du match','Roster',
  'Spectateurs','Sponsor du match','Statistiques','Timeout','TopScorer','Totomat',
  'Totomat Young','Video Review','Shootout','Overtime','Goal SON','Son Entrée','Speed',
  'Efforts','Distance','NL - Jingle']) as s;

-- ---------------------------------------------------------------------
-- 148 emplacements LED de 300 x 80 px
--   bande 3M : anneaux A et B ; bande 6M : anneaux C et D ; 74 emplacements par bande.
--   Répartition par zone reprise des feuilles LED 3M / LED 6M d'Airtable.
--   Les 5 emplacements NORD-OUEST de chaque bande sont réservés au club (Banner HCFG).
--   À CONFIRMER : « 74 espaces en tout » = par bande (comme dans Airtable) ou au total.
-- ---------------------------------------------------------------------
insert into emplacements (bande, anneau, zone, position, reserve_club)
select z.bande, z.anneau, z.zone, z.debut + g - 1, z.zone = 'NORD-OUEST'
from (values
  ('3M', 'A', 'OUEST',       1,  9), ('3M', 'A', 'NORD-OUEST', 10, 5),
  ('3M', 'A', 'NORD',       15, 18), ('3M', 'A', 'NORD-EST',   33, 5),
  ('3M', 'B', 'EST',         1,  9), ('3M', 'B', 'SUD-EST',    10, 5),
  ('3M', 'B', 'SUD',        15, 18), ('3M', 'B', 'SUD-OUEST',  33, 5),
  ('6M', 'C', 'OUEST',       1,  9), ('6M', 'C', 'NORD-OUEST', 10, 5),
  ('6M', 'C', 'NORD',       15, 18), ('6M', 'C', 'NORD-EST',   33, 5),
  ('6M', 'D', 'EST',         1,  9), ('6M', 'D', 'SUD-EST',    10, 5),
  ('6M', 'D', 'SUD',        15, 18), ('6M', 'D', 'SUD-OUEST',  33, 5)
) as z(bande, anneau, zone, debut, nb)
cross join lateral generate_series(1, z.nb) as g;

-- ---------------------------------------------------------------------
-- Sponsor « club » pour le contenu HCFG (Banner, Fanshop, WhatsApp…)
-- ---------------------------------------------------------------------
insert into sponsors (nom, origine, alias) values
  ('HCFG', 'club', '{"Banner HCFG","HC Fribourg-Gottéron","Gottéron"}'),
  ('National League', 'ligue', '{"NationalLeague","NL"}');

-- ---------------------------------------------------------------------
-- Premier admin : remplacer l'adresse, après sa première connexion
-- ---------------------------------------------------------------------
-- update profiles set role = 'admin', nom = 'Léa Talon'
-- where email = 'lea.talon@fribourg-gotteron.ch';


-- #####################################################################
-- 04_temps_reel.sql
-- #####################################################################
-- =====================================================================
-- Outil Sponsoring <-> Régie — 04_temps_reel.sql
-- Active la mise à jour en direct de la liste des demandes
-- (quand un collègue crée ou traite une demande, l'écran se rafraîchit seul).
-- =====================================================================
alter publication supabase_realtime add table demandes;


-- #####################################################################
-- 05_demandes_saison_ou_matchs.sql
-- #####################################################################
-- =====================================================================
-- 05 — Demandes : « Saison » ou « Au match » (une ou plusieurs dates)
-- À exécuter une fois dans Supabase > SQL Editor, après 01 → 04.
-- =====================================================================
-- Remplace, pour les nouvelles demandes, le choix « dès que possible /
-- à partir d'un match / à partir d'une date ». Les anciennes colonnes
-- date_effet et match_effet_id restent pour les demandes déjà saisies.

alter table demandes
  add column if not exists type_vente   type_vente,                          -- 'saison' ou 'match'
  add column if not exists saison_id    uuid references saisons (id),
  add column if not exists dates_matchs date[];                              -- jours de match choisis (vente au match)

alter table demandes drop constraint if exists demandes_dates_si_match;
alter table demandes add constraint demandes_dates_si_match
  check (type_vente is distinct from 'match' or coalesce(cardinality(dates_matchs), 0) > 0);

-- Saison active par défaut
create or replace function tg_demande_saison() returns trigger language plpgsql as $$
begin
  if new.saison_id is null and new.type_vente is not null then
    select id into new.saison_id from saisons where active limit 1;
  end if;
  return new;
end $$;

drop trigger if exists demandes_saison on demandes;
create trigger demandes_saison before insert on demandes
  for each row execute function tg_demande_saison();


-- #####################################################################
-- 06_calendrier.sql
-- #####################################################################
-- =====================================================================
-- 06 — Calendrier des matchs : import en lot et numérotation automatique
-- À exécuter une fois dans Supabase > SQL Editor, après 01 → 05.
-- =====================================================================
-- Les matchs sont numérotés 1, 2, 3… dans l'ordre chronologique de la saison
-- (le numéro sert à « 1 match sur 2 » et à l'affichage). La numérotation est
-- refaite après chaque ajout, modification de date ou suppression.
-- Les fonctions sont « security invoker » : les droits (admin) s'appliquent.

-- Renumérote les matchs d'une saison par ordre chronologique ------------
create or replace function renumeroter_matchs(p_saison uuid)
returns void
language plpgsql
set search_path = public
as $$
begin
  -- 1) numéros provisoires négatifs pour éviter les conflits d'unicité
  with ordre as (
    select id, row_number() over (order by date_heure, created_at) as n
    from matchs where saison_id = p_saison
  )
  update matchs m set numero = -o.n
  from ordre o where o.id = m.id and m.numero <> o.n;

  -- 2) numéros définitifs
  update matchs set numero = -numero where saison_id = p_saison and numero < 0;
end $$;

-- Import d'une liste de matchs --------------------------------------------
-- p_matchs = [{"date_heure": "2026-10-03T17:45:00Z", "adversaire": "SC Bern", "type": "saison"}, …]
-- Un match déjà présent le même jour (heure de Suisse) est mis à jour au lieu d'être doublé.
create or replace function importer_matchs(p_saison uuid, p_matchs jsonb)
returns jsonb
language plpgsql
set search_path = public
as $$
declare
  x        jsonb;
  v_id     uuid;
  v_quand  timestamptz;
  n_ajout  int := 0;
  n_maj    int := 0;
  v_base   int;
begin
  select coalesce(max(abs(numero)), 0) + 1000 into v_base from matchs where saison_id = p_saison;

  for x in select * from jsonb_array_elements(p_matchs) loop
    v_quand := (x->>'date_heure')::timestamptz;

    select id into v_id from matchs
    where saison_id = p_saison
      and (date_heure at time zone 'Europe/Zurich')::date = (v_quand at time zone 'Europe/Zurich')::date
    limit 1;

    if v_id is null then
      v_base := v_base + 1;
      insert into matchs (saison_id, numero, date_heure, adversaire, type)
      values (p_saison, v_base, v_quand, trim(x->>'adversaire'),
              coalesce(nullif(x->>'type', ''), 'saison')::type_match);
      n_ajout := n_ajout + 1;
    else
      update matchs set date_heure = v_quand,
                        adversaire = trim(x->>'adversaire'),
                        type       = coalesce(nullif(x->>'type', ''), 'saison')::type_match
      where id = v_id
        and (date_heure, adversaire, type) is distinct from
            (v_quand, trim(x->>'adversaire'), coalesce(nullif(x->>'type', ''), 'saison')::type_match);
      if found then n_maj := n_maj + 1; end if;
    end if;
  end loop;

  perform renumeroter_matchs(p_saison);
  return jsonb_build_object('ajoutes', n_ajout, 'mis_a_jour', n_maj);
end $$;


-- #####################################################################
-- 07_demandes_details_produits.sql
-- #####################################################################
-- =====================================================================
-- 07 — Demandes : détails par produit
-- À exécuter une fois dans Supabase > SQL Editor, après 01 → 06.
-- =====================================================================
-- Chaque produit d'une demande a son propre « Quand ? » (saison ou
-- certains matchs), une durée de spot facultative et deux remarques :
-- celle du Sponsoring et celle de la Régie.
-- Le « Quand ? » global de la demande (migration 05) n'est plus rempli
-- par le formulaire ; il reste pour les demandes déjà saisies.

alter table demandes_produits
  add column if not exists type_vente          type_vente not null default 'saison',
  add column if not exists dates_matchs        date[],          -- jours de match (vente au match)
  add column if not exists duree_s             int check (duree_s is null or duree_s > 0),
  add column if not exists remarque_sponsoring text,
  add column if not exists remarque_regie      text;

alter table demandes_produits drop constraint if exists demandes_produits_dates_si_match;
alter table demandes_produits add constraint demandes_produits_dates_si_match
  check (type_vente <> 'match' or coalesce(cardinality(dates_matchs), 0) > 0);

-- La saison active est rattachée à toute nouvelle demande
create or replace function tg_demande_saison() returns trigger language plpgsql as $$
begin
  if new.saison_id is null then
    select id into new.saison_id from saisons where active limit 1;
  end if;
  return new;
end $$;


-- #####################################################################
-- 08_produits_au_match.sql
-- #####################################################################
-- =====================================================================
-- 08 — Produits proposés « au match » par défaut
-- À exécuter une fois dans Supabase > SQL Editor, après 01 → 07.
-- =====================================================================
-- Tout produit peut être pris à la saison OU pour un ou plusieurs matchs
-- (le choix se fait dans la demande). produits.mode_vente ne sert plus
-- qu'à pré-cocher le choix : 'match' = « Seulement certains matchs ».
-- Les Action scenes se prennent en principe à la saison, sauf celles qui
-- se prennent pour un match, comme le Sponsor du match.

update produits set mode_vente = 'match'
where nom in ('Sponsor du match', 'Action scene – Sponsor du match');


-- #####################################################################
-- 09_demandes_son_anneau.sql
-- #####################################################################
-- =====================================================================
-- 09 — Demandes : son et anneau LED pour les pubs vidéotron
-- À exécuter une fois dans Supabase > SQL Editor, après 01 → 08.
-- =====================================================================
-- Pub pause tiers : vidéotron avec ou sans son, avec ou sans anneau LED
-- (4 combinaisons). Le son est demandé pour toutes les pubs vidéotron ;
-- l'anneau pour les produits reliés à l'anneau (produits.lie_a_produit_id).
-- Au traitement, « avec anneau » créera une ligne Anneau LED couplée
-- (lignes_vendues.ligne_couplee_id) et avec_son alimentera la ligne vendue.

alter table demandes_produits
  add column if not exists avec_son    boolean,   -- null = sans objet pour ce produit
  add column if not exists avec_anneau boolean;   -- null = sans objet pour ce produit


-- #####################################################################
-- 10_noms_categories.sql
-- #####################################################################
-- =====================================================================
-- 10 — Noms des catégories de produits (vocabulaire de la Régie)
-- À exécuter une fois dans Supabase > SQL Editor, après 01 → 09.
-- =====================================================================
-- Les catégories servent à regrouper les produits dans le formulaire de demande.

update produits set categorie = 'Anneau LED 3M & 6M'   where categorie = 'LED bandes';
update produits set categorie = 'LED Sportcafé'        where categorie = 'Sportcafé';
update produits set categorie = 'Slides Ladies'        where categorie = 'Ladies';
update produits set categorie = 'Slides Young Dragons' where categorie = 'Young Dragons';
update produits set categorie = 'Vidéotron pub (warm-up, après warm-up, pause tiers, arrêt de jeu)'
where categorie = 'Vidéotron';


-- #####################################################################
-- 11_traiter_demande.sql
-- #####################################################################
-- =====================================================================
-- 11 — Ajouter les demandes depuis les fiches produit
-- À exécuter une fois dans Supabase > SQL Editor, après 01 → 10.
-- (Remplace une première version de ce fichier : on peut l'exécuter même
--  si l'ancienne version a déjà été exécutée.)
-- =====================================================================
-- Sur la fiche d'un produit, la Régie voit les demandes « à ajouter » et
-- clique « Ajouter » (ou « Mettre le nouveau visuel », « Retirer »,
-- « Ignorer »). traiter_produit() fait tout en une transaction : sponsor
-- créé si nouveau, contrat retrouvé ou créé (invisible à l'écran), ligne
-- vendue (+ ligne Anneau LED couplée), matchs, emplacements LED, visuels à
-- valider (qui pointent vers les fichiers déposés avec la demande).
-- Quand tous les produits d'une demande sont traités, la demande passe
-- automatiquement en « traitée ».
-- Fonctions « security invoker » : les droits (RLS) de la personne s'appliquent.

drop function if exists traiter_demande(uuid, jsonb, jsonb, text);

-- Suivi par produit d'une demande ------------------------------------------
alter table demandes_produits
  add column if not exists suite      text check (suite in ('ajoute', 'visuel', 'retire', 'ignore')),
  add column if not exists traite_le  timestamptz,
  add column if not exists traite_par uuid references profiles (id),
  add column if not exists ligne_id   uuid references lignes_vendues (id) on delete set null;

create index if not exists demandes_produits_a_traiter on demandes_produits (produit_id) where traite_le is null;

-- Contrat du sponsor qui couvre la saison ; créé s'il n'existe pas ---------
create or replace function contrat_pour(p_sponsor uuid, p_saison uuid)
returns uuid
language plpgsql
set search_path = public
as $$
declare v_id uuid;
begin
  select c.id into v_id
  from contrats c
  join saisons sd on sd.id = c.saison_debut_id
  join saisons sf on sf.id = c.saison_fin_id
  join saisons s  on s.id = p_saison
  where c.sponsor_id = p_sponsor and sd.debut <= s.debut and sf.fin >= s.fin
  order by c.created_at
  limit 1;

  if v_id is null then
    insert into contrats (sponsor_id, saison_debut_id, saison_fin_id)
    values (p_sponsor, p_saison, p_saison)
    returning id into v_id;
  end if;
  return v_id;
end $$;

-- Sponsor d'une demande : repris s'il existe (même nom), sinon créé ---------
create or replace function sponsor_de_demande(p_demande uuid)
returns uuid
language plpgsql
set search_path = public
as $$
declare
  d demandes;
  v_id uuid;
begin
  select * into d from demandes where id = p_demande;
  if d.sponsor_id is not null then return d.sponsor_id; end if;
  if coalesce(trim(d.sponsor_nom_saisi), '') = '' then raise exception 'La demande n''indique pas de sponsor'; end if;

  select id into v_id from sponsors where lower(nom) = lower(trim(d.sponsor_nom_saisi));
  if v_id is null then
    insert into sponsors (nom) values (trim(d.sponsor_nom_saisi)) returning id into v_id;
  end if;
  update demandes set sponsor_id = v_id where id = p_demande;
  return v_id;
end $$;

-- Traiter UN produit d'une demande ------------------------------------------
-- p_suite   = 'ajoute' | 'visuel' | 'retire' | 'ignore'
-- p_options = { "ligne_id": "<uuid>",            -- visuel / retire : la diffusion existante
--               "date_fin": "2026-10-03",         -- retire
--               "emplacements": ["<uuid>", …],    -- LED 3M / 6M (facultatif)
--               "fichiers": [{ "role": "visuel" | "anneau", "storage_path": "…", "nom_visuel": "…",
--                              "mime": "…", "taille_octets": 123, "largeur_px": 1920,
--                              "hauteur_px": 1080, "duree_s": 15.2 }] }
create or replace function traiter_produit(p_demande uuid, p_produit uuid, p_suite text, p_options jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
set search_path = public
as $$
declare
  d          demandes;
  dp         demandes_produits;
  pr         produits;
  f          jsonb;
  v_sponsor  uuid;
  v_saison   uuid;
  v_contrat  uuid;
  v_ligne    uuid;
  v_anneau   uuid;
  n_assets   int := 0;
  v_traitee  boolean := false;
begin
  if not a_role('regie', 'admin') then
    raise exception 'Seule la Régie peut ajouter une demande à un produit';
  end if;

  select * into d from demandes where id = p_demande for update;
  if not found then raise exception 'Demande introuvable'; end if;
  select * into dp from demandes_produits where demande_id = p_demande and produit_id = p_produit;
  if not found then raise exception 'Ce produit ne fait pas partie de la demande'; end if;
  if dp.traite_le is not null then raise exception 'Ce produit a déjà été traité pour cette demande'; end if;
  select * into pr from produits where id = p_produit;
  p_options := coalesce(p_options, '{}'::jsonb);

  if p_suite = 'ajoute' then
    v_sponsor := sponsor_de_demande(p_demande);
    v_saison  := coalesce(d.saison_id, (select id from saisons where active limit 1));
    v_contrat := contrat_pour(v_sponsor, v_saison);

    insert into lignes_vendues (contrat_id, produit_id, demande_id, type_vente, duree_s, avec_son, consignes, statut)
    values (v_contrat, pr.id, p_demande, dp.type_vente, dp.duree_s, coalesce(dp.avec_son, false),
            nullif(concat_ws(E'\n', dp.remarque_sponsoring, dp.remarque_regie), ''), 'vendu')
    returning id into v_ligne;

    insert into lignes_matchs (ligne_id, match_id)
    select v_ligne, m.id from matchs m
    where dp.type_vente = 'match'
      and (m.date_heure at time zone 'Europe/Zurich')::date = any (dp.dates_matchs);

    insert into lignes_emplacements (ligne_id, emplacement_id)
    select v_ligne, e::uuid from jsonb_array_elements_text(coalesce(p_options->'emplacements', '[]'::jsonb)) e;

    -- Pub pause tiers « avec anneau LED » : ligne Anneau LED couplée
    if dp.avec_anneau and pr.lie_a_produit_id is not null then
      insert into lignes_vendues (contrat_id, produit_id, demande_id, type_vente, duree_s, avec_son,
                                  consignes, statut, ligne_couplee_id)
      values (v_contrat, pr.lie_a_produit_id, p_demande, dp.type_vente, dp.duree_s, false,
              'Couplé à : ' || pr.nom, 'vendu', v_ligne)
      returning id into v_anneau;

      insert into lignes_matchs (ligne_id, match_id)
      select v_anneau, match_id from lignes_matchs where ligne_id = v_ligne;

      update lignes_vendues set ligne_couplee_id = v_anneau where id = v_ligne;
    end if;

  elsif p_suite = 'visuel' then
    v_ligne := nullif(p_options->>'ligne_id', '')::uuid;
    select ligne_couplee_id into v_anneau from lignes_vendues where id = v_ligne and produit_id = p_produit;
    if not found then raise exception 'Diffusion introuvable pour « % »', pr.nom; end if;

  elsif p_suite = 'retire' then
    v_ligne := nullif(p_options->>'ligne_id', '')::uuid;
    update lignes_vendues
    set date_fin = coalesce(nullif(p_options->>'date_fin', '')::date, current_date)
    where id = v_ligne
       or id = (select ligne_couplee_id from lignes_vendues where id = v_ligne);
    if not found then raise exception 'Diffusion introuvable pour « % »', pr.nom; end if;

  elsif p_suite <> 'ignore' then
    raise exception 'Action inconnue : %', p_suite;
  end if;

  -- Visuels à valider
  if p_suite in ('ajoute', 'visuel') then
    for f in select * from jsonb_array_elements(coalesce(p_options->'fichiers', '[]'::jsonb)) loop
      insert into assets (ligne_id, demande_id, nom_visuel, storage_path, mime, taille_octets,
                          largeur_px, hauteur_px, duree_s, avec_son)
      values (case when f->>'role' = 'anneau' then coalesce(v_anneau, v_ligne) else v_ligne end,
              p_demande,
              coalesce(nullif(trim(f->>'nom_visuel'), ''), f->>'storage_path'),
              f->>'storage_path', f->>'mime', (f->>'taille_octets')::bigint,
              (f->>'largeur_px')::int, (f->>'hauteur_px')::int, (f->>'duree_s')::numeric,
              case when f->>'role' = 'anneau' then false else dp.avec_son end);
      n_assets := n_assets + 1;
    end loop;
  end if;

  update demandes_produits
  set suite = p_suite, traite_le = now(), traite_par = auth.uid(), ligne_id = v_ligne
  where demande_id = p_demande and produit_id = p_produit;

  -- Tous les produits traités : la demande est traitée
  if d.statut <> 'traitee'
     and not exists (select 1 from demandes_produits where demande_id = p_demande and traite_le is null) then
    update demandes set statut = 'traitee' where id = p_demande;
    v_traitee := true;
  end if;

  return jsonb_build_object('ligne_id', v_ligne, 'visuels', n_assets, 'demande_traitee', v_traitee);
end $$;


-- #####################################################################
-- 12_ordre_produits.sql
-- #####################################################################
-- =====================================================================
-- 12 — Ordre des produits par importance
-- À exécuter une fois dans Supabase > SQL Editor, après 01 → 11.
-- =====================================================================
-- produits.ordre : plus petit = plus important. Sert au menu, à la vue
-- d'ensemble des produits et au formulaire de demande. Une catégorie se
-- place selon son produit le plus important ; à égalité (100), ordre
-- alphabétique.

alter table produits add column if not exists ordre int not null default 100;

update produits set ordre = 100;
update produits set ordre = 1 where categorie = 'Action scenes';
update produits set ordre = 2 where nom = 'Angles match';
update produits set ordre = 3 where nom = 'Anneau LED';
update produits set ordre = 4 where nom in ('LED 3M', 'LED 6M');
update produits set ordre = 5 where nom = 'Pub pause tiers';
update produits set ordre = 6 where nom like 'LED Sportcaf%';
update produits set ordre = 7 where categorie in ('Slides Young Dragons', 'Young Dragons');
update produits set ordre = 8 where categorie in ('Slides Ladies', 'Ladies');


-- #####################################################################
-- 13_ajouter_valide_visuel.sql
-- #####################################################################
-- =====================================================================
-- 13 — « Ajouter » valide directement le visuel
-- À exécuter une fois dans Supabase > SQL Editor, après 01 → 12.
-- =====================================================================
-- Pour la Régie, ajouter une demande sur la fiche produit = valider son
-- visuel (le fichier et le contrôle des dimensions sont visibles avant
-- de cliquer). traiter_produit() crée donc les visuels directement
-- « validés » : la ligne passe en « programmé » et les passages reçoivent
-- le visuel. Pour « Mettre le nouveau visuel », l'ancien est archivé.
-- (Même fonction que dans 11, seul le bloc « Visuels » change.)

-- Traiter UN produit d'une demande ------------------------------------------
-- p_suite   = 'ajoute' | 'visuel' | 'retire' | 'ignore'
-- p_options = { "ligne_id": "<uuid>",            -- visuel / retire : la diffusion existante
--               "date_fin": "2026-10-03",         -- retire
--               "emplacements": ["<uuid>", …],    -- LED 3M / 6M (facultatif)
--               "fichiers": [{ "role": "visuel" | "anneau", "storage_path": "…", "nom_visuel": "…",
--                              "mime": "…", "taille_octets": 123, "largeur_px": 1920,
--                              "hauteur_px": 1080, "duree_s": 15.2 }] }
create or replace function traiter_produit(p_demande uuid, p_produit uuid, p_suite text, p_options jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
set search_path = public
as $$
declare
  d          demandes;
  dp         demandes_produits;
  pr         produits;
  f          jsonb;
  v_sponsor  uuid;
  v_saison   uuid;
  v_contrat  uuid;
  v_ligne    uuid;
  v_anneau   uuid;
  v_asset    uuid;
  n_assets   int := 0;
  v_traitee  boolean := false;
begin
  if not a_role('regie', 'admin') then
    raise exception 'Seule la Régie peut ajouter une demande à un produit';
  end if;

  select * into d from demandes where id = p_demande for update;
  if not found then raise exception 'Demande introuvable'; end if;
  select * into dp from demandes_produits where demande_id = p_demande and produit_id = p_produit;
  if not found then raise exception 'Ce produit ne fait pas partie de la demande'; end if;
  if dp.traite_le is not null then raise exception 'Ce produit a déjà été traité pour cette demande'; end if;
  select * into pr from produits where id = p_produit;
  p_options := coalesce(p_options, '{}'::jsonb);

  if p_suite = 'ajoute' then
    v_sponsor := sponsor_de_demande(p_demande);
    v_saison  := coalesce(d.saison_id, (select id from saisons where active limit 1));
    v_contrat := contrat_pour(v_sponsor, v_saison);

    insert into lignes_vendues (contrat_id, produit_id, demande_id, type_vente, duree_s, avec_son, consignes, statut)
    values (v_contrat, pr.id, p_demande, dp.type_vente, dp.duree_s, coalesce(dp.avec_son, false),
            nullif(concat_ws(E'\n', dp.remarque_sponsoring, dp.remarque_regie), ''), 'vendu')
    returning id into v_ligne;

    insert into lignes_matchs (ligne_id, match_id)
    select v_ligne, m.id from matchs m
    where dp.type_vente = 'match'
      and (m.date_heure at time zone 'Europe/Zurich')::date = any (dp.dates_matchs);

    insert into lignes_emplacements (ligne_id, emplacement_id)
    select v_ligne, e::uuid from jsonb_array_elements_text(coalesce(p_options->'emplacements', '[]'::jsonb)) e;

    -- Pub pause tiers « avec anneau LED » : ligne Anneau LED couplée
    if dp.avec_anneau and pr.lie_a_produit_id is not null then
      insert into lignes_vendues (contrat_id, produit_id, demande_id, type_vente, duree_s, avec_son,
                                  consignes, statut, ligne_couplee_id)
      values (v_contrat, pr.lie_a_produit_id, p_demande, dp.type_vente, dp.duree_s, false,
              'Couplé à : ' || pr.nom, 'vendu', v_ligne)
      returning id into v_anneau;

      insert into lignes_matchs (ligne_id, match_id)
      select v_anneau, match_id from lignes_matchs where ligne_id = v_ligne;

      update lignes_vendues set ligne_couplee_id = v_anneau where id = v_ligne;
    end if;

  elsif p_suite = 'visuel' then
    v_ligne := nullif(p_options->>'ligne_id', '')::uuid;
    select ligne_couplee_id into v_anneau from lignes_vendues where id = v_ligne and produit_id = p_produit;
    if not found then raise exception 'Diffusion introuvable pour « % »', pr.nom; end if;

  elsif p_suite = 'retire' then
    v_ligne := nullif(p_options->>'ligne_id', '')::uuid;
    update lignes_vendues
    set date_fin = coalesce(nullif(p_options->>'date_fin', '')::date, current_date)
    where id = v_ligne
       or id = (select ligne_couplee_id from lignes_vendues where id = v_ligne);
    if not found then raise exception 'Diffusion introuvable pour « % »', pr.nom; end if;

  elsif p_suite <> 'ignore' then
    raise exception 'Action inconnue : %', p_suite;
  end if;

  -- Visuels : ajouter = valider (la Régie a vu le fichier et le contrôle sur la fiche produit).
  -- Valider archive automatiquement l'ancien visuel de la ligne (trigger assets_apres).
  if p_suite in ('ajoute', 'visuel') then
    for f in select * from jsonb_array_elements(coalesce(p_options->'fichiers', '[]'::jsonb)) loop
      insert into assets (ligne_id, demande_id, nom_visuel, storage_path, mime, taille_octets,
                          largeur_px, hauteur_px, duree_s, avec_son)
      values (case when f->>'role' = 'anneau' then coalesce(v_anneau, v_ligne) else v_ligne end,
              p_demande,
              coalesce(nullif(trim(f->>'nom_visuel'), ''), f->>'storage_path'),
              f->>'storage_path', f->>'mime', (f->>'taille_octets')::bigint,
              (f->>'largeur_px')::int, (f->>'hauteur_px')::int, (f->>'duree_s')::numeric,
              case when f->>'role' = 'anneau' then false else dp.avec_son end)
      returning id into v_asset;
      update assets set statut = 'valide' where id = v_asset;
      n_assets := n_assets + 1;
    end loop;
  end if;

  update demandes_produits
  set suite = p_suite, traite_le = now(), traite_par = auth.uid(), ligne_id = v_ligne
  where demande_id = p_demande and produit_id = p_produit;

  -- Tous les produits traités : la demande est traitée
  if d.statut <> 'traitee'
     and not exists (select 1 from demandes_produits where demande_id = p_demande and traite_le is null) then
    update demandes set statut = 'traitee' where id = p_demande;
    v_traitee := true;
  end if;

  return jsonb_build_object('ligne_id', v_ligne, 'visuels', n_assets, 'demande_traitee', v_traitee);
end $$;


-- #####################################################################
-- 14_ordre_diffusion.sql
-- #####################################################################
-- =====================================================================
-- 14 — Ordre de diffusion des sponsors dans chaque produit
-- À exécuter une fois dans Supabase > SQL Editor, après 01 → 13.
-- =====================================================================
-- lignes_vendues.priorite = rang de diffusion dans le produit (1, 2, 3…).
-- L'import Airtable a créé les diffusions dans l'ordre des feuilles Airtable
-- (= ordre de diffusion) ; cet ordre est retrouvé grâce au journal (numéro
-- d'enregistrement croissant). Les nouvelles diffusions se placent à la fin.

-- 1) Ordre actuel, retrouvé dans le journal (ordre de création)
with ordre as (
  select l.id,
         row_number() over (partition by l.produit_id
                            order by coalesce(j.premier, 9223372036854775807), l.created_at, l.id) as rang
  from lignes_vendues l
  left join (select ligne_id, min(id) as premier
             from journal where table_nom = 'lignes_vendues' and action = 'insert'
             group by ligne_id) j on j.ligne_id = l.id
)
update lignes_vendues l set priorite = o.rang
from ordre o
where o.id = l.id and l.priorite is distinct from o.rang;

-- 2) Toute nouvelle diffusion se place à la fin de son produit
create or replace function tg_ligne_priorite() returns trigger language plpgsql as $$
begin
  if new.priorite is null then
    select coalesce(max(priorite), 0) + 1 into new.priorite
    from lignes_vendues where produit_id = new.produit_id;
  end if;
  return new;
end $$;

drop trigger if exists lignes_priorite on lignes_vendues;
create trigger lignes_priorite before insert on lignes_vendues
  for each row execute function tg_ligne_priorite();

select 'Ordre de diffusion enregistré pour ' || count(*) || ' diffusions.' as "Résultat"
from lignes_vendues where priorite is not null;


-- #####################################################################
-- 16_diffusion_validee.sql
-- #####################################################################
-- =====================================================================
-- 16 — Case « Validé » sur chaque diffusion
-- À exécuter une fois dans Supabase > SQL Editor, après 01 → 15.
-- =====================================================================
-- « Validé » = la diffusion passe à l'écran cette saison (colonne « Validation
-- saison 26/27 » d'Airtable). Quand un nouveau visuel est attendu, la diffusion
-- reste validée et l'ancien visuel est diffusé en attendant.
-- La Régie / l'admin cochent ou décochent directement dans la fiche produit.

alter table lignes_vendues
  add column if not exists validee    boolean not null default true,
  add column if not exists validee_le timestamptz,
  add column if not exists validee_par uuid references profiles (id);

-- Import Airtable : « ⚠ Non validé saison 26/27 » devient la case décochée
update lignes_vendues
set validee = false,
    consignes = nullif(trim(both E'\n ' from replace(consignes, '⚠ Non validé saison 26/27 dans Airtable', '')), '')
where consignes like '%⚠ Non validé saison 26/27 dans Airtable%';

-- Qui a coché / décoché, et quand
create or replace function tg_ligne_validee() returns trigger language plpgsql as $$
begin
  if new.validee is distinct from old.validee then
    new.validee_le  := now();
    new.validee_par := auth.uid();
  end if;
  return new;
end $$;

drop trigger if exists lignes_validee on lignes_vendues;
create trigger lignes_validee before update of validee on lignes_vendues
  for each row execute function tg_ligne_validee();

select count(*) filter (where validee) || ' diffusions validées, '
       || count(*) filter (where not validee) || ' non validées.' as "Résultat"
from lignes_vendues;


-- #####################################################################
-- 17_anneau_pause_tiers.sql
-- #####################################################################
-- =====================================================================
-- 17 — « Anneau LED pause tiers » séparé de l'« Anneau LED » (pendant le match)
-- À exécuter une fois dans Supabase > SQL Editor, après 01 → 16.
-- =====================================================================
-- Deux choses différentes :
--   - Anneau LED = bandeaux pendant le match (feuille « LED match » d'Airtable), un produit à part ;
--   - l'anneau de la Pub pause tiers = COMPRIS dans la Pub pause tiers (option « Avec anneau LED »).
-- Pour la base, l'anneau de la pause tiers garde sa propre ligne couplée (son visuel, son temps),
-- rattachée à un produit technique « Anneau LED pause tiers » INACTIF : il n'apparaît ni dans le
-- menu, ni dans les produits, ni dans le formulaire ; il s'affiche dans la fiche Pub pause tiers.
-- Peut être exécuté plusieurs fois.

do $anneau$
declare
  v_anneau  uuid := (select id from produits where nom = 'Anneau LED');
  v_ppt     uuid := (select id from produits where nom = 'Pub pause tiers');
  v_nouveau uuid;
begin
  -- 1) Le produit technique, inactif (mêmes formats que l'Anneau LED)
  insert into produits (nom, categorie, famille, support, mode_vente, moment_defaut,
                        largeur_px, hauteur_px, formats, ordre, actif)
  select 'Anneau LED pause tiers', ppt.categorie, 'temps', 'Anneau LED', 'saison', 'pause_tiers',
         a.largeur_px, a.hauteur_px, a.formats, ppt.ordre, false
  from produits ppt, produits a
  where ppt.id = v_ppt and a.id = v_anneau
    and not exists (select 1 from produits where nom = 'Anneau LED pause tiers');
  update produits set actif = false where nom = 'Anneau LED pause tiers';
  select id into v_nouveau from produits where nom = 'Anneau LED pause tiers';

  -- 2) La Pub pause tiers est désormais couplée à ce produit
  update produits set lie_a_produit_id = v_nouveau where id = v_ppt;

  -- 3) Les anneaux couplés aux Pub pause tiers changent de produit (ordre conservé)
  update lignes_vendues a set produit_id = v_nouveau
  from lignes_vendues p
  where a.produit_id = v_anneau
    and p.id = a.ligne_couplee_id and p.produit_id = v_ppt;

  -- 4) Renumérotation de l'ordre de diffusion dans les deux produits
  with rangs as (
    select id, row_number() over (partition by produit_id order by priorite nulls last, created_at, id) as rang
    from lignes_vendues where produit_id in (v_anneau, v_nouveau)
  )
  update lignes_vendues l set priorite = r.rang
  from rangs r where r.id = l.id and l.priorite is distinct from r.rang;
end $anneau$;

select p.nom as "Produit", count(l.id) as "Diffusions"
from produits p left join lignes_vendues l on l.produit_id = p.id
where p.nom in ('Anneau LED', 'Anneau LED pause tiers')
group by p.nom order by p.nom;


-- #####################################################################
-- 18_visuel_attendu.sql
-- #####################################################################
-- =====================================================================
-- 18 — « Nouveau visuel attendu » sur une diffusion
-- À exécuter une fois dans Supabase > SQL Editor, après 01 → 17.
-- =====================================================================
-- Ce que la Régie doit voir d'une diffusion : passe-t-elle à l'écran ? est-elle
-- désactivée ? attend-on un nouveau visuel ? Ce dernier point est une information
-- à part : l'ancien visuel continue souvent de passer en attendant.
-- La case s'enlève toute seule dès qu'un nouveau visuel est validé.

alter table lignes_vendues add column if not exists visuel_attendu boolean not null default false;

-- Reprise des remarques d'Airtable (« en attente de nouvelle vidéo », « nouveaux visuels à mettre »…)
update lignes_vendues set visuel_attendu = true
where not visuel_attendu
  and (consignes ~* 'en attente|en attende|nouveaux? visuels? a mettre|nouveau arrive|modifier logo|changer logo');

-- Un visuel validé sur la ligne (ou sur son anneau couplé) = plus rien d'attendu
create or replace function tg_asset_visuel_recu() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.statut = 'valide' and (tg_op = 'INSERT' or old.statut is distinct from 'valide') then
    update lignes_vendues set visuel_attendu = false
    where id = new.ligne_id and visuel_attendu;
  end if;
  return null;
end $$;

drop trigger if exists assets_visuel_recu on assets;
create trigger assets_visuel_recu after insert or update of statut on assets
  for each row execute function tg_asset_visuel_recu();

select count(*) filter (where visuel_attendu) || ' diffusions en attente d''un nouveau visuel.' as "Résultat"
from lignes_vendues;


-- #####################################################################
-- 19_dossiers_sponsors.sql
-- #####################################################################
-- =====================================================================
-- 19 — Dossier par sponsor : tous les documents reçus pour une entreprise
-- À exécuter une fois dans Supabase > SQL Editor, après 01 → 18.
-- =====================================================================
-- Chaque fichier reçu (joint à une demande, ou déposé directement sur la page
-- du sponsor) est inscrit ici : on garde une trace de qui l'a donné et quand.
-- Les fichiers restent dans le bucket « assets » (pas de copie) :
--   demandes/<demande_id>/<produit_id>/<role>__<fichier>   (joints à une demande)
--   demandes/<demande_id>/<fichier>                         (autres fichiers d'une demande)
--   sponsors/<sponsor_id>/<horodatage>__<fichier>          (déposés sur la page du sponsor)

create table if not exists documents_sponsors (
  id             uuid primary key default gen_random_uuid(),
  sponsor_id     uuid references sponsors (id) on delete cascade,  -- null tant qu'un nouveau sponsor n'est pas créé
  demande_id     uuid references demandes (id) on delete set null,
  produit_id     uuid references produits (id),
  role           text not null default 'autre',   -- visuel | anneau | autre
  nom            text not null,                   -- nom du fichier tel que reçu
  storage_path   text not null unique,
  mime           text,
  taille_octets  bigint,
  notes          text,
  depose_par     uuid references profiles (id) default auth.uid(),
  depose_le      timestamptz not null default now(),
  check (sponsor_id is not null or demande_id is not null)
);
create index if not exists documents_sponsors_sponsor on documents_sponsors (sponsor_id);
create index if not exists documents_sponsors_demande on documents_sponsors (demande_id);

alter table documents_sponsors enable row level security;
drop policy if exists documents_sponsors_lecture on documents_sponsors;
drop policy if exists documents_sponsors_insert on documents_sponsors;
drop policy if exists documents_sponsors_update on documents_sponsors;
drop policy if exists documents_sponsors_delete on documents_sponsors;
create policy documents_sponsors_lecture on documents_sponsors for select to authenticated using (est_membre());
create policy documents_sponsors_insert on documents_sponsors for insert to authenticated
  with check (a_role('sponsoring', 'regie', 'admin'));
create policy documents_sponsors_update on documents_sponsors for update to authenticated
  using (a_role('sponsoring', 'regie', 'admin')) with check (a_role('sponsoring', 'regie', 'admin'));
create policy documents_sponsors_delete on documents_sponsors for delete to authenticated using (a_role('admin'));

-- Nouveau sponsor : quand la demande est rattachée au sponsor créé, ses documents le suivent
create or replace function tg_demande_sponsor_documents() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.sponsor_id is not null and new.sponsor_id is distinct from old.sponsor_id then
    update documents_sponsors set sponsor_id = new.sponsor_id where demande_id = new.id;
  end if;
  return null;
end $$;

drop trigger if exists demandes_sponsor_documents on demandes;
create trigger demandes_sponsor_documents after update of sponsor_id on demandes
  for each row execute function tg_demande_sponsor_documents();

-- Reprise des fichiers déjà joints aux demandes
insert into documents_sponsors (sponsor_id, demande_id, produit_id, role, nom, storage_path,
                                mime, taille_octets, depose_par, depose_le)
select d.sponsor_id, d.id,
       case when array_length(p.parts, 1) = 4 and p.parts[3] ~ '^[0-9a-f-]{36}$'
            then p.parts[3]::uuid end,
       case when p.fichier ~ '^(visuel|anneau)__' then split_part(p.fichier, '__', 1) else 'autre' end,
       regexp_replace(p.fichier, '^(visuel|anneau)__', ''),
       o.name, o.metadata->>'mimetype', (o.metadata->>'size')::bigint, d.cree_par, o.created_at
from storage.objects o
cross join lateral (select string_to_array(o.name, '/') as parts,
                           (string_to_array(o.name, '/'))[array_length(string_to_array(o.name, '/'), 1)] as fichier) p
join demandes d on d.id::text = p.parts[2]
where o.bucket_id = 'assets' and p.parts[1] = 'demandes'
  and array_length(p.parts, 1) in (3, 4)
  and p.fichier <> '.emptyFolderPlaceholder'
on conflict (storage_path) do nothing;

select count(*) || ' documents dans les dossiers sponsors ('
       || count(*) filter (where sponsor_id is null) || ' en attente d''un nouveau sponsor).' as "Résultat"
from documents_sponsors;


-- #####################################################################
-- 20_emplacements_liberes.sql
-- #####################################################################
-- =====================================================================
-- 20 — Emplacements LED 3M / 6M libérés quand un sponsor est retiré
-- À exécuter une fois dans Supabase > SQL Editor, après 01 → 19.
-- =====================================================================
-- Un emplacement LED existe toujours : quand le sponsor est retiré, il redevient
-- libre (Banner HCFG) et peut être revendu.
--   • « Retirer de ce produit » (fiche produit) : diffusion terminée -> libre tout de suite ;
--   • demande « Suppression » traitée (date de fin) : libre dès le lendemain de la date de fin.
-- Correction : un emplacement libéré puis revendu n'apparaît plus deux fois sur le plan
-- (une fois « libre » + une fois avec le nouveau sponsor).

create or replace view v_plan_emplacements with (security_invoker = true) as
select e.id as emplacement_id, e.bande, e.anneau, e.zone, e.position, e.reserve_club,
       s.nom as sponsor, pr.nom as produit, l.id as ligne_id, l.statut,
       sd.libelle as saison_debut, sf.libelle as saison_fin
from emplacements e
left join (lignes_emplacements le
           join lignes_vendues l on l.id = le.ligne_id
                                and l.statut not in ('annule', 'termine')
                                and (l.date_fin is null or l.date_fin >= current_date))
       on le.emplacement_id = e.id
left join produits pr on pr.id = l.produit_id
left join contrats c on c.id = l.contrat_id
left join sponsors s on s.id = c.sponsor_id
left join saisons sd on sd.id = c.saison_debut_id
left join saisons sf on sf.id = c.saison_fin_id;

select count(*) filter (where sponsor is null and not reserve_club) || ' emplacements libres (Banner HCFG) sur '
       || count(distinct emplacement_id) || '.' as "Résultat"
from v_plan_emplacements;


-- #####################################################################
-- 21_led_a_l_ecran.sql
-- #####################################################################
-- =====================================================================
-- 21 — LED 3M / 6M : tous les sponsors « À l'écran », sauf ce qui est réservé au club
-- À exécuter une fois dans Supabase > SQL Editor, après 01 → 20.
-- =====================================================================
-- Décidé par Léa le 28.09.2026 : dans Airtable, la case « Validation saison 26/27 »
-- n'était pas cochée partout, alors que les logos LED passent. On met donc « À l'écran »
-- toutes les diffusions LED 3M / 6M en cours, SAUF :
--   • celles placées sur un emplacement réservé au club (NORD-OUEST) ;
--   • le contenu du club (sponsors d'origine « club », ex. HCFG) ;
--   • celles désactivées (⏸), qui gardent leur état.

update lignes_vendues l
set validee = true
from produits p, contrats c, sponsors s
where p.id = l.produit_id and p.famille = 'emplacement'
  and c.id = l.contrat_id and s.id = c.sponsor_id and s.origine <> 'club'
  and l.statut not in ('annule', 'termine')
  and not l.validee
  and not l.suspendue
  and not exists (select 1 from lignes_emplacements le
                  join emplacements e on e.id = le.emplacement_id
                  where le.ligne_id = l.id and e.reserve_club);

select p.nom as "Produit",
       count(*) filter (where l.validee and not l.suspendue) as "À l'écran",
       count(*) filter (where not l.validee and not l.suspendue) as "Pas à l'écran",
       count(*) filter (where l.suspendue) as "Désactivé"
from lignes_vendues l join produits p on p.id = l.produit_id
where p.famille = 'emplacement' and l.statut not in ('annule', 'termine')
group by p.nom order by p.nom;


-- #####################################################################
-- 22_match_du_jour.sql
-- #####################################################################
-- =====================================================================
-- 22 — « Match du jour » : ce que la Régie doit changer dans Colosseo
-- À exécuter une fois dans Supabase > SQL Editor, après 01 → 21.
-- =====================================================================
-- Les playlists Colosseo restent d'un match à l'autre : le jour du match, la Régie
-- ne fait que les CHANGEMENTS depuis le match précédent (ajouter, enlever, nouveau visuel).
--
-- 1. Les passages (une diffusion x un match) suivent maintenant l'état de la diffusion :
--    « À l'écran » et pas désactivée -> 'prevu' ; sinon -> 'suspendu'.
--    Seuls les matchs à venir changent : les matchs passés gardent ce qui a vraiment passé
--    (c'est ce qui permet de comparer avec le match précédent).
-- 2. Table colosseo_fait : les cases « Fait dans Colosseo » cochées par la Régie, par match.

-- 1. Passages ---------------------------------------------------------------
create or replace function generer_passages(p_ligne uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_statut statut_ligne;
  v_passe  boolean;
begin
  select statut, (validee and not suspendue) into v_statut, v_passe from lignes_vendues where id = p_ligne;

  -- ligne pas (ou plus) active : on retire les passages futurs non pointés
  if v_statut in ('brouillon', 'annule') then
    delete from passages p using matchs m
    where p.ligne_id = p_ligne and m.id = p.match_id
      and p.statut in ('prevu', 'suspendu') and m.date_heure >= now();
    return;
  end if;

  -- retirer les passages futurs de matchs qui ne sont plus couverts
  delete from passages p using matchs m
  where p.ligne_id = p_ligne and m.id = p.match_id
    and p.statut in ('prevu', 'suspendu') and m.date_heure >= now()
    and p.match_id not in (select match_id from matchs_de_ligne(p_ligne));

  -- créer les passages manquants
  insert into passages (ligne_id, match_id, asset_id, statut)
  select p_ligne, x.match_id, choisir_asset(p_ligne, x.match_id),
         case when v_passe then 'prevu' else 'suspendu' end::statut_passage
  from matchs_de_ligne(p_ligne) x
  on conflict (ligne_id, match_id) do nothing;

  -- matchs à venir : visuel à jour et état « passe / ne passe pas »
  update passages p
  set asset_id = case when p.saisi_colosseo then p.asset_id else choisir_asset(p.ligne_id, p.match_id) end,
      statut   = case when v_passe then 'prevu' else 'suspendu' end::statut_passage
  from matchs m
  where p.ligne_id = p_ligne and m.id = p.match_id
    and p.statut in ('prevu', 'suspendu') and m.date_heure >= now();
end $$;

-- « À l'écran » / désactivée changent aussi les passages
drop trigger if exists lignes_passages on lignes_vendues;
create trigger lignes_passages after insert or update of
  statut, type_vente, inclut_playoffs, date_debut, date_fin, un_match_sur, regle_rotation, contrat_id,
  validee, suspendue
  on lignes_vendues for each row execute function tg_ligne_passages();

-- Point de départ : tous les passages non pointés (y compris les matchs passés) prennent l'état actuel,
-- pour que la première comparaison ne signale pas de faux changements.
update passages p
set statut = case when l.validee and not l.suspendue then 'prevu' else 'suspendu' end::statut_passage
from lignes_vendues l
where l.id = p.ligne_id and p.statut in ('prevu', 'suspendu');

-- 2. Cases « Fait dans Colosseo » ---------------------------------------------
create table if not exists colosseo_fait (
  match_id  uuid not null references matchs (id) on delete cascade,
  ligne_id  uuid not null references lignes_vendues (id) on delete cascade,
  action    text not null,                -- ajouter | enlever | visuel
  fait_par  uuid references profiles (id) default auth.uid(),
  fait_le   timestamptz not null default now(),
  primary key (match_id, ligne_id, action)
);

alter table colosseo_fait enable row level security;
drop policy if exists colosseo_fait_lecture on colosseo_fait;
drop policy if exists colosseo_fait_insert on colosseo_fait;
drop policy if exists colosseo_fait_delete on colosseo_fait;
create policy colosseo_fait_lecture on colosseo_fait for select to authenticated using (est_membre());
create policy colosseo_fait_insert on colosseo_fait for insert to authenticated with check (a_role('regie', 'admin'));
create policy colosseo_fait_delete on colosseo_fait for delete to authenticated using (a_role('regie', 'admin'));

select count(*) filter (where statut = 'prevu') || ' passages à l''écran, '
       || count(*) filter (where statut = 'suspendu') || ' qui ne passent pas.' as "Résultat"
from passages;


-- #####################################################################
-- 24_droits_sponsoring.sql
-- #####################################################################
-- =====================================================================
-- 24 — Rôle Sponsoring : faire des demandes et consulter, rien d'autre
-- À exécuter une fois dans Supabase > SQL Editor (après 01 → 22 ; 23 = remise à zéro, facultative).
-- =====================================================================
-- Décidé par Léa : le Sponsoring peut
--   • créer ses demandes, y joindre des fichiers, répondre aux questions de la Régie ;
--   • CONSULTER tous les onglets (produits, sponsors, match du jour…).
-- Il ne peut plus modifier directement ce qui est diffusé : sponsors, contrats, diffusions,
-- matchs / emplacements des diffusions, visuels, dossiers sponsors. C'est la Régie (ou l'admin)
-- qui le fait, en traitant les demandes.
-- Peut être exécuté plusieurs fois.

do $droits$
declare t text;
begin
  foreach t in array array['sponsors', 'contrats', 'lignes_vendues', 'lignes_matchs', 'lignes_emplacements', 'assets']
  loop
    execute format('drop policy if exists %1$s_insert on %1$I', t);
    execute format('drop policy if exists %1$s_update on %1$I', t);
    execute format('create policy %1$s_insert on %1$I for insert to authenticated
                    with check (a_role(''regie'', ''admin''))', t);
    execute format('create policy %1$s_update on %1$I for update to authenticated
                    using (a_role(''regie'', ''admin'')) with check (a_role(''regie'', ''admin''))', t);
  end loop;
end $droits$;

-- Décocher un match / un emplacement d'une diffusion : Régie seulement
drop policy if exists lignes_matchs_delete_equipe on lignes_matchs;
drop policy if exists lignes_emplacements_delete_equipe on lignes_emplacements;
create policy lignes_matchs_delete_equipe on lignes_matchs for delete to authenticated using (a_role('regie'));
create policy lignes_emplacements_delete_equipe on lignes_emplacements for delete to authenticated using (a_role('regie'));

-- Dossiers sponsors : le Sponsoring y inscrit les fichiers de SES demandes (automatique à l'envoi) ;
-- déposer un document hors demande ou modifier le dossier = Régie / admin
drop policy if exists documents_sponsors_insert on documents_sponsors;
drop policy if exists documents_sponsors_update on documents_sponsors;
create policy documents_sponsors_insert on documents_sponsors for insert to authenticated
  with check (a_role('regie', 'admin') or (a_role('sponsoring') and demande_id is not null));
create policy documents_sponsors_update on documents_sponsors for update to authenticated
  using (a_role('regie', 'admin')) with check (a_role('regie', 'admin'));

-- Inchangé : demandes et produits des demandes (créer, compléter, répondre), dépôt de fichiers
-- dans le stockage, lecture de tout.

select coalesce(role::text, 'en attente') as "Rôle", count(*) as "Comptes"
from profiles group by role order by role;


-- #####################################################################
-- 25_regie_egal_admin.sql
-- #####################################################################
-- =====================================================================
-- 25 — Régie et admin : les mêmes droits
-- À exécuter une fois dans Supabase > SQL Editor, après 24.
-- =====================================================================
-- Décidé par Léa : « régie et admin, c'est les mêmes droits en vrai ».
-- Toutes les règles de sécurité passent par a_role(...) : on la redéfinit pour que
-- « regie » et « admin » soient interchangeables (calendrier, produits, emplacements,
-- suppressions… aussi pour la Régie). Le Sponsoring ne change pas.
-- Les deux rôles restent affichés séparément (Léa = admin), mais ouvrent les mêmes portes.

create or replace function a_role(variadic roles role_app[]) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select role = any (roles)
        or (role in ('regie', 'admin') and roles && array['regie', 'admin']::role_app[])
    from profiles where id = auth.uid()), false)
$$;

select coalesce(role::text, 'en attente') as "Rôle", count(*) as "Comptes"
from profiles group by role order by role;


-- #####################################################################
-- 26_notes_match.sql
-- #####################################################################
-- =====================================================================
-- 26 — « Pour ce soir » : infos générales et tâches d'un match (hors sponsors)
-- À exécuter une fois dans Supabase > SQL Editor, après 25.
-- =====================================================================
-- Dans Match du jour, la Régie note pour l'équipe :
--   • des infos (« match télévisé, pause tiers raccourcie », « arrivée 17h ») ;
--   • des tâches à cocher (« tester le micro », « charger la vidéo de l'hommage »).
-- Écrire / cocher : Régie et admin. Lire : tous les membres.

create table if not exists notes_match (
  id         uuid primary key default gen_random_uuid(),
  match_id   uuid not null references matchs (id) on delete cascade,
  type       text not null default 'info' check (type in ('info', 'tache')),
  texte      text not null check (length(trim(texte)) > 0),
  fait       boolean not null default false,
  fait_par   uuid references profiles (id),
  fait_le    timestamptz,
  cree_par   uuid references profiles (id) default auth.uid(),
  cree_le    timestamptz not null default now()
);
create index if not exists notes_match_match on notes_match (match_id);

-- Qui a coché la tâche, et quand
create or replace function tg_note_faite() returns trigger language plpgsql as $$
begin
  if new.fait is distinct from old.fait then
    new.fait_par := case when new.fait then auth.uid() end;
    new.fait_le  := case when new.fait then now() end;
  end if;
  return new;
end $$;
drop trigger if exists notes_match_fait on notes_match;
create trigger notes_match_fait before update of fait on notes_match
  for each row execute function tg_note_faite();

alter table notes_match enable row level security;
drop policy if exists notes_match_lecture on notes_match;
drop policy if exists notes_match_ecriture on notes_match;
create policy notes_match_lecture on notes_match for select to authenticated using (est_membre());
create policy notes_match_ecriture on notes_match for all to authenticated
  using (a_role('regie', 'admin')) with check (a_role('regie', 'admin'));

select 'Table notes_match prête.' as "Résultat";


-- #####################################################################
-- 27_comptes_externes.sql
-- #####################################################################
-- =====================================================================
-- 27 — Comptes pour des personnes hors @fribourg-gotteron.ch
-- À exécuter sur LES DEUX bases (test puis vraie base), dans Supabase > SQL Editor, après 26.
-- =====================================================================
-- Décidé par Léa (30.09.2026) : on peut créer un compte pour quelqu'un d'extérieur au club.
-- La sécurité reste la même :
--   • les comptes sont créés par un admin (Authentication > Users) — l'inscription publique doit
--     rester DÉSACTIVÉE dans Authentication > Sign In / Providers (« Allow new users to sign up » : off) ;
--   • un nouveau compte n'a AUCUN rôle : il ne voit rien tant qu'un admin ne lui a pas donné
--     sponsoring / regie / admin (update profiles set role = …).

create or replace function handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into profiles (id, email) values (new.id, lower(new.email));
  return new;
end $$;

select 'Toutes les adresses e-mail sont acceptées (compte sans rôle tant qu''un admin ne l''a pas activé).' as "Résultat";


-- #####################################################################
-- 28_fichier_ajoute_apres.sql
-- #####################################################################
-- =====================================================================
-- 28 — Le Sponsoring complète sa demande avec un fichier arrivé plus tard
-- À exécuter une fois dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Décidé par Léa (01.10.2026) : quand le visuel arrive après la demande, le Sponsoring l'ajoute
-- lui-même dans la demande (« Ajouter un fichier » sur le produit). Le fichier va dans le dossier
-- de la demande (demandes/<demande>/<produit>/<role>__<nom>), puis cette fonction :
--   • produit déjà ajouté par la Régie : il revient « à traiter » (la Régie voit « Mettre le nouveau
--     visuel » sur la diffusion déjà créée, ligne_id gardé) ;
--   • demande déjà traitée : elle repasse en « Nouvelle » (la Régie la voit dans « À traiter ») ;
--   • une ligne « Fichier ajouté le … » est ajoutée à la remarque (historique de la demande).

create or replace function fichier_ajoute_demande(p_demande uuid, p_produit uuid, p_fichier text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_produit text;
begin
  if not a_role('sponsoring', 'regie', 'admin') then
    raise exception 'Accès refusé';
  end if;
  if not exists (select 1 from demandes_produits where demande_id = p_demande and produit_id = p_produit) then
    raise exception 'Ce produit ne fait pas partie de la demande';
  end if;
  select nom into v_produit from produits where id = p_produit;

  -- déjà ajouté sur la fiche : à retraiter (nouveau visuel sur la même diffusion)
  update demandes_produits
  set traite_le = null, traite_par = null, suite = null
  where demande_id = p_demande and produit_id = p_produit
    and suite in ('ajoute', 'visuel') and ligne_id is not null;

  update demandes
  set statut = case when statut = 'traitee' then 'nouvelle'::statut_demande else statut end,
      remarque_sponsoring = concat_ws(E'\n\n', remarque_sponsoring,
        '— Fichier ajouté le ' || to_char(now() at time zone 'Europe/Zurich', 'DD.MM.YYYY HH24:MI')
        || ' : ' || coalesce(nullif(trim(p_fichier), ''), 'fichier') || ' (' || coalesce(v_produit, '?') || ')')
  where id = p_demande;
end $$;

grant execute on function fichier_ajoute_demande(uuid, uuid, text) to authenticated;

select 'Migration 28 OK : fichier_ajoute_demande()' as "Résultat";


-- #####################################################################
-- 29_ordre_produits_soiree.sql
-- #####################################################################
-- =====================================================================
-- 29 — Ordre des produits = déroulé de la soirée
-- À exécuter une fois dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Décidé par Léa (01.10.2026) : onglets, menu et listes dans l'ordre de la soirée.
--   1 Action scenes, 2 Pub warm-up (pendant le warm-up), 3 Pub après warm-up, 4 Pub pause tiers,
--   puis l'ordre d'avant : Angles match, Anneau LED, LED 3M / 6M, LED Sportcafé, Slides Young Dragons,
--   Slides Ladies ; le reste (ex. Pub arrêt de jeu) à 100, par ordre alphabétique.

update produits set ordre = 100;
update produits set ordre = 1  where categorie = 'Action scenes';
update produits set ordre = 2  where nom = 'Pub warm-up';
update produits set ordre = 3  where nom = 'Pub après warm-up';
update produits set ordre = 4  where nom = 'Pub pause tiers';
update produits set ordre = 5  where nom = 'Angles match';
update produits set ordre = 6  where nom = 'Anneau LED';
update produits set ordre = 7  where nom in ('LED 3M', 'LED 6M');
update produits set ordre = 8  where nom like 'LED Sportcaf%';
update produits set ordre = 9  where categorie in ('Slides Young Dragons', 'Young Dragons');
update produits set ordre = 10 where categorie in ('Slides Ladies', 'Ladies');

select ordre as "Ordre", string_agg(nom, ', ' order by nom) as "Produits"
from produits where actif and categorie is distinct from 'Action scenes'
group by ordre order by ordre;


-- #####################################################################
-- 30_run_of_show.sql
-- #####################################################################
-- =====================================================================
-- 30 — Run of show : déroulé minuté de chaque match + rôle « Chrono & animation »
-- À exécuter une fois dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Demandé par Léa (01.10.2026), sur le modèle du « Jumbotron Operator Rundown » de la CHL :
--   • un run of show par match : des lignes minutées par rapport au face-off (heure du calendrier),
--     aux pauses ou à la fin du match, ou « à la suite » de la ligne précédente ;
--   • des modèles (ex. « CHL standard », « National League standard ») copiés pour un match puis ajustés ;
--   • la Régie (et l'admin) crée et modifie ; tout le monde consulte ;
--   • nouveau rôle « animation » (Chrono & animation) : voit UNIQUEMENT le run of show.
-- Les heures des pauses ne sont connues que le soir même : la Régie clique « Pause 1 commence »
-- (ros_matchs.reperes = { "pause1": "<horodatage>", … }).

-- Nouveau rôle. Une valeur d'enum ajoutée ne peut pas être utilisée dans la même transaction :
-- tout ce qui suit la compare en texte (role::text = 'animation').
alter type role_app add value if not exists 'animation';

-- « Membre » = voit l'outil (demandes, produits, sponsors…) : le rôle animation n'en fait pas partie
create or replace function est_membre() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and role is not null and role::text <> 'animation')
$$;

-- Le rôle animation lit les matchs (date, heure, adversaire) pour le run of show
drop policy if exists matchs_lecture_animation on matchs;
create policy matchs_lecture_animation on matchs for select to authenticated
  using (mon_role()::text = 'animation');

-- Modèles ---------------------------------------------------------------------
create table if not exists ros_modeles (
  id          uuid primary key default gen_random_uuid(),
  nom         text not null,
  created_at  timestamptz not null default now(),
  created_by  uuid default auth.uid()
);

-- Run of show d'un match ------------------------------------------------------
create table if not exists ros_matchs (
  id          uuid primary key default gen_random_uuid(),
  match_id    uuid not null unique references matchs (id) on delete cascade,
  modele_id   uuid references ros_modeles (id) on delete set null,
  face_off    timestamptz,                         -- null = heure du match au calendrier
  reperes     jsonb not null default '{}'::jsonb,  -- heures réelles : pause1, pause2, fin_match
  remarque    text,
  maj_le      timestamptz not null default now(),
  maj_par     uuid default auth.uid()
);

-- Lignes (d'un run of show OU d'un modèle) -----------------------------------
create table if not exists ros_lignes (
  id            uuid primary key default gen_random_uuid(),
  ros_id        uuid references ros_matchs (id) on delete cascade,
  modele_id     uuid references ros_modeles (id) on delete cascade,
  rang          int not null default 0,
  repere        text not null default 'face_off'
                check (repere in ('face_off', 'pause1', 'pause2', 'fin_match', 'suite')),
  decalage_s    int not null default 0,              -- secondes par rapport au repère (négatif = avant)
  duree_s       int,
  type          text,                                -- couleur : compte, video, speaker, intro, sponsor, lumiere, autre
  action        text,
  video         text,                                -- vidéotron (« Cube »)
  audio         text,
  speaker       text,
  led           text,
  instructions  text,
  lien          text,
  check ((ros_id is null) <> (modele_id is null))
);
create index if not exists ros_lignes_ros on ros_lignes (ros_id, rang);
create index if not exists ros_lignes_modele on ros_lignes (modele_id, rang);

-- Droits : tout compte avec un rôle lit ; Régie / admin écrivent -------------
alter table ros_modeles enable row level security;
alter table ros_matchs  enable row level security;
alter table ros_lignes  enable row level security;

do $droits$
declare t text;
begin
  foreach t in array array['ros_modeles', 'ros_matchs', 'ros_lignes'] loop
    execute format('drop policy if exists %1$s_lecture on %1$I', t);
    execute format('drop policy if exists %1$s_ecriture on %1$I', t);
    execute format('create policy %1$s_lecture on %1$I for select to authenticated using (mon_role() is not null)', t);
    execute format('create policy %1$s_ecriture on %1$I for all to authenticated
                    using (a_role(''regie'', ''admin'')) with check (a_role(''regie'', ''admin''))', t);
  end loop;
end $droits$;

-- Mise à jour en direct (chrono / animation voient les changements et les pauses sans recharger)
do $rt$
begin
  begin alter publication supabase_realtime add table ros_matchs; exception when others then null; end;
  begin alter publication supabase_realtime add table ros_lignes; exception when others then null; end;
end $rt$;

select 'Migration 30 OK : run of show + rôle animation' as "Résultat";


-- #####################################################################
-- 31_run_of_show_rundown.sql
-- #####################################################################
-- =====================================================================
-- 31 — Run of show comme le rundown de la Régie + modèle « NL Regular Season 26/27 »
-- À exécuter une fois dans Supabase > SQL Editor, APRÈS la 30, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois (le modèle n'est créé qu'une fois).
-- =====================================================================
-- Revu avec Léa le 02.10.2026 d'après le rundown du dernier match (Excel « Rundown 2026/27 NL Regular Season ») :
--   • avant le match, chaque élément a une HEURE réelle (18:00, 19:05…) ; le compte à rebours se calcule.
--     L'heure est gardée comme un décalage par rapport au face-off (decalage_s) : si le face-off change, tout suit ;
--   • pendant le match, « quand » = texte libre (arrêt de jeu, 00:01:00, 0:18:00, à la suite…) : decalage_s vide ;
--   • des sections (1er tiers, 1ère pause…) ; des lignes importantes (face-off) en rouge ;
--   • colonnes : Durée, Action, Cube, Light, Audio, Speaker, Instructions.
-- Fichier généré (script dans le scratchpad de Claude) à partir de la capture du rundown envoyée par Léa.

alter table ros_lignes alter column decalage_s drop not null;
alter table ros_lignes alter column decalage_s drop default;
alter table ros_lignes add column if not exists quand text;
alter table ros_lignes add column if not exists light text;
alter table ros_lignes add column if not exists important boolean not null default false;
alter table ros_lignes add column if not exists est_section boolean not null default false;

-- Lignes créées avec la 1re version (repères pause / fin / à la suite) : plus d'heure, le repère devient le texte « quand »
update ros_lignes
set quand = coalesce(quand, case repere when 'suite' then 'à la suite' when 'pause1' then 'Pause 1'
                                       when 'pause2' then 'Pause 2' when 'fin_match' then 'Fin du match' end),
    decalage_s = null, repere = 'face_off'
where repere <> 'face_off';

-- Modèle « NL Regular Season 26/27 » (rundown du dernier match, face-off 19:45)
do $modele$
declare m uuid;
begin
  if exists (select 1 from ros_modeles where nom = 'NL Regular Season 26/27') then return; end if;
  insert into ros_modeles (nom) values ('NL Regular Season 26/27') returning id into m;
  insert into ros_lignes (modele_id, rang, est_section, important, decalage_s, quand, duree_s,
                          action, video, light, audio, speaker, instructions)
  select m, v.rang, v.est_section, v.important, v.decalage_s, v.quand, v.duree_s,
         v.action, v.cube, v.light, v.audio, v.speaker, v.instructions
  from (values
    (10, true, false, null, null, null, 'AVANT-MATCH', null, null, null, null, null),
    (20, false, false, -6300, null, 3900, 'Ouverture des portes de la patinoire', 'PUB AVANT MATCH', 'GLACE FULL', 'SPOTIFY', null, null),
    (30, false, false, -2400, null, 20, 'Début du Warm-Up', 'ÉCHAUFFEMENT', null, 'DJ', null, null),
    (40, false, false, null, 'à la suite', null, 'Warm-Up', 'LIVE FEED', null, 'DJ', null, null),
    (50, false, false, -1313, null, 113, 'Pub Durant Warm-Up', 'PUB DURANT WARMUP', null, 'VIDEO / DJ', null, 'La dernière PUB n''a pas de musique, le DJ peut mettre de la musique'),
    (60, false, false, -1200, null, 203, 'Pub Après Warm-Up', 'PUBS WARMUP', 'PAUSE', 'VIDEO', null, 'Allumer les lumières en mode pause lorsque tous les joueurs sont sortis'),
    (70, false, false, null, 'à la suite', null, 'Présentation du Match du Jour', 'MATCH DU JOUR', null, 'SPEAKER', 'TEXTE', 'Présentation de l''équipe adverse par le speaker'),
    (80, false, false, null, 'à la suite', null, 'Logo', 'LOGO', null, 'DJ', null, null),
    (90, false, false, -780, null, 90, 'Démarrage Procédure Roster', null, 'LIGHTS OFF', 'DJ', null, 'Couloir West OFF + Réduire la lumière Couloir 1ère Equipe'),
    (100, false, false, -660, null, 9, 'Vidéo UpperView', 'UPPERVIEW', null, 'VIDEO', null, null),
    (110, false, false, null, 'à la suite', 14, 'Vidéo BCF Pregame', 'BCF PREGAME', null, 'VIDEO', null, null),
    (120, false, false, null, 'à la suite', 37, 'Vidéo Roster / ByTheWay', 'ROSTER', null, 'DECO', 'DECO', '"Bonsoir Fribourg" de DECO à partir du Logo ByTheWay'),
    (130, false, false, null, 'à la suite', 150, 'Présentation des Joueurs HCFG (timing approx.)', 'PRÉSENTATION ÉQUIPE', null, 'DJ / DECO', 'DECO', 'Présentation de l''équipe de Gottéron avec les visuels présentation des joueurs / Fond Sonore DJ / Armement des Lasers'),
    (140, false, false, -450, null, 210, 'Début du Show Avant-Match', 'SHOW AVANT MATCH 26-27', null, 'VIDEO', null, null),
    (150, false, false, null, 'à la suite', null, 'Attente Entrée des Joueurs', 'ÉTINCELLES SHOW AVANT MATCH', null, 'DJ', null, 'Lancement d''un musique d''attente avant l''entrée des joueurs s''ils ne sont pas prêt'),
    (160, false, false, null, 'à la suite', null, 'Caméra Couloir Joueurs', 'CAM MOBILE TOP', null, 'DJ', null, null),
    (170, false, false, -240, null, null, 'Entrée des Joueurs (timing approx.)', 'SON ENTREE', 'ENTREE', 'SON COLOSSEO', 'DECO', 'Annonce "Bienvenue aux Dragons" par Deco'),
    (180, false, false, null, 'à la suite', null, 'Caméra Couloir Joueurs OFF', 'STOP CAM TOP', null, null, null, 'Modifier le positionnement de la caméra'),
    (190, false, false, null, 'à la suite', null, 'Caméra Couloir Joueurs', 'CAM MOBILE TOP', null, null, null, null),
    (200, false, false, null, 'à la suite', null, 'Caméra Couloir Joueurs OFF', 'STOP CAM TOP', null, null, null, null),
    (210, false, false, -165, null, null, 'Fin Entrée des Joueurs / Début Top Scorer (timing approx.)', 'TOPSCORER', 'ENTREE / LIGHTS ON', 'DJ / POSTFINANCE', 'TEXTE', 'Début de présentation des PostFinances TopScorer'),
    (220, false, false, null, 'à la suite', null, 'Stop Son Entrée', 'STOP ENTREE', null, null, null, 'Couper le Son Entrée une fois que le son PostFinances Top Scorer est lancé'),
    (230, false, false, null, 'à la suite', null, 'Présentation des Arbitres', 'ARBITRES', null, null, 'TEXTE', null),
    (240, false, false, null, 'à la suite', 20, 'National League Jingle', 'NL-JINGLE', null, 'VIDEO', null, null),
    (250, false, false, null, 'à la suite', null, 'Sponsor du Match', 'SPONSOR DU MATCH', null, 'VIDEO / SPEAKER', 'TEXTE', 'Présentation du Sponsor du Match par le Speaker si la PUB à du SON attendre la fin du Speaker avant de lancer la vidéo'),
    (260, false, false, null, 'à la suite', null, 'Attente Début du Match', 'FULLSCREEN TV FEED', null, 'DJ', null, null),
    (270, false, false, -16, null, 16, 'Puck de Match (timing approx.)', 'MTL / POLYGRAVIA', null, 'VIDEO', null, null),
    (280, false, true, 0, null, null, 'Face-Off (Début 1er Tiers)', 'LIVE FEED', null, 'SPEAKER', 'TEXTE', 'Présentation par le Speaker du Puck de Match (Polygravia)'),
    (290, true, false, null, null, null, '1er TIERS', null, null, null, null, null),
    (300, false, false, null, 'arrêt de jeu', 10, 'Publicité Bellarena', 'BELLARENA', null, 'VIDEO', null, null),
    (310, false, false, null, 'arrêt de jeu', 20, 'Totomat Ladies Junior', 'TOTOMATLADIESJUNIORS', null, 'DJ', null, null),
    (320, false, false, null, 'arrêt de jeu', 28, 'Totomat', 'TOTOMAT', null, 'VIDEO / DJ', null, null),
    (330, false, false, null, 'arrêt de jeu', null, 'Sponsor du Match', 'SPONSOR DU MATCH', null, 'VIDEO / SPEAKER', 'TEXTE', 'Présentation du Sponsor du Match par le Speaker si la PUB à du SON attendre la fin du Speaker avant de lancer la vidéo'),
    (340, false, false, null, 'arrêt de jeu', 12, 'Speed (Statistiques)', 'SPEED', null, 'DJ', null, null),
    (350, false, false, null, 'arrêt de jeu', 28, 'Totomat', 'TOTOMAT', null, 'VIDEO / DJ', null, null),
    (360, false, false, null, '00:01:00', 15, 'Dernière Minute', 'DERNIERE MINUTES', null, 'SPEAKER', 'TEXTE', 'Durant le match'),
    (370, true, false, null, null, null, 'FIN DU 1er TIERS / 1ère PAUSE', null, null, null, null, null),
    (380, false, false, null, '0:18:00', 900, 'Publicités pour la pause', 'FULL PUB', 'PAUSE / GRADIN ON', 'VIDEO / DJ', null, 'Allumer les lumières en mode pause lorsque tous les joueurs sont sortis / Première parties des Publicités avec du SON et ensuite DJ'),
    (390, false, false, null, '0:03:00', null, 'Reprise du Match (timing approx.)', 'REPRISE DE MATCH', 'PAUSE', 'DJ', null, null),
    (400, false, false, null, 'à la suite', null, 'Attente Retour des Joueurs', 'LOGO', null, 'DJ', null, null),
    (410, false, false, null, 'à la suite', 90, 'Retour des Joueurs (Caméra Vestiaire, Décompte 10 / 9 / 8 / …)', 'ENTRER JOUEURS', null, 'VIDEO / DJ', null, 'Musique de la vidéo, directement reprise par les DJ dès que le 1er joueurs est sur la glace'),
    (420, false, false, null, 'à la suite', 30, 'Sponsor du Match', 'SPONSOR DU MATCH', null, 'VIDEO / SPEAKER', 'TEXTE', 'Présentation du Sponsor du Match par le Speaker si la PUB à du SON attendre la fin du Speaker avant de lancer la vidéo'),
    (430, false, false, null, '00:00:16', 16, 'Puck de Match (timing approx.)', 'MTL / POLYGRAVIA', null, 'VIDEO', null, null),
    (440, false, true, null, '00:00:00', null, 'Face-Off (Début 2ème Tiers)', 'LIVE FEED', 'GRADIN OFF', 'SPEAKER', 'TEXTE', 'Présentation par le Speaker du Puck de Match (Polygravia)'),
    (450, true, false, null, null, null, '2ème TIERS', null, null, null, null, null),
    (460, false, false, null, '1er arrêt de jeu', 21, 'Statistiques', 'STATISTIQUES', null, 'VIDEO', null, '1er Arrêt de Jeu du Tiers'),
    (470, false, false, null, 'arrêt de jeu', 10, 'Publicité Bellarena', 'BELLARENA', null, 'VIDEO', null, null),
    (480, false, false, null, 'arrêt de jeu', 20, 'Totomat Ladies Junior', 'TOTOMATLADIESJUNIORS', null, 'DJ', null, null),
    (490, false, false, null, 'arrêt de jeu', 28, 'Totomat', 'TOTOMAT', null, 'VIDEO / DJ', null, null),
    (500, false, false, null, 'arrêt de jeu', null, 'Sponsor du Match', 'SPONSOR DU MATCH', null, 'VIDEO / SPEAKER', 'TEXTE', 'Présentation du Sponsor du Match par le Speaker si la PUB à du SON attendre la fin du Speaker avant de lancer la vidéo'),
    (510, false, false, null, 'arrêt de jeu', 24, 'Effort (Statistiques)', 'EFFORT', null, 'VIDEO', null, null),
    (520, false, false, null, 'arrêt de jeu', 28, 'Totomat', 'TOTOMAT', null, 'VIDEO / DJ', null, null),
    (530, false, false, null, '00:01:00', 15, 'Dernière Minute', 'DERNIERE MINUTES', null, 'SPEAKER', 'TEXTE', 'Durant le match'),
    (540, true, false, null, null, null, 'FIN DU 2ème TIERS / 2ème PAUSE', null, null, null, null, null),
    (550, false, false, null, '0:18:00', 900, 'Publicités pour la pause', 'FULL PUB', 'PAUSE / GRADIN ON', 'VIDEO / DJ', null, 'Allumer les lumières en mode pause lorsque tous les joueurs sont sortis / Première parties des Publicités avec du SON et ensuite DJ'),
    (560, false, false, null, 'durant la pause', null, 'Canon à T-Shirt Groupe E', 'GROUPEE-TSHIRT', null, 'DJ', 'DECO', 'Dès que les publicités n''ont plus de SON'),
    (570, false, false, null, 'à la suite', null, 'Stop de l''anneau LED Groupe E T-Shirt', 'STOP GROUPE-TSHIRT', null, 'DJ', null, null),
    (580, false, false, null, '0:03:00', null, 'Reprise du Match (timing approx.)', 'REPRISE DE MATCH', 'PAUSE', 'DJ', null, null),
    (590, false, false, null, 'à la suite', null, 'Attente Retour des Joueurs', 'LOGO', null, 'DJ', null, null),
    (600, false, false, null, 'à la suite', 90, 'Retour des Joueurs (Caméra Vestiaire, Décompte 10 / 9 / 8 / …)', 'ENTRER JOUEURS', null, 'VIDEO / DJ', null, 'Musique de la vidéo, directement reprise par les DJ dès que le 1er joueurs est sur la glace'),
    (610, false, false, null, 'à la suite', 30, 'Sponsor du Match', 'SPONSOR DU MATCH', null, 'VIDEO / SPEAKER', 'TEXTE', 'Présentation du Sponsor du Match par le Speaker si la PUB à du SON attendre la fin du Speaker avant de lancer la vidéo'),
    (620, false, false, null, '00:00:16', 16, 'Puck de Match (timing approx.)', 'MTL / POLYGRAVIA', null, 'VIDEO', null, null),
    (630, false, true, null, '00:00:00', null, 'Face-Off (Début 3ème Tiers)', 'LIVE FEED', 'GRADIN OFF', 'SPEAKER', 'TEXTE', 'Présentation par le Speaker du Puck de Match (Polygravia)'),
    (640, true, false, null, null, null, '3ème TIERS', null, null, null, null, null),
    (650, false, false, null, '1er arrêt de jeu', 21, 'Statistiques', 'STATISTIQUES', null, 'VIDEO', null, '1er Arrêt de Jeu du Tiers'),
    (660, false, false, null, 'arrêt de jeu', 10, 'Publicité Bellarena', 'BELLARENA', null, 'VIDEO', null, null),
    (670, false, false, null, 'arrêt de jeu', 20, 'Totomat Ladies Junior', 'TOTOMATLADIESJUNIORS', null, 'DJ', null, null),
    (680, false, false, null, 'arrêt de jeu', 28, 'Totomat', 'TOTOMAT', null, 'VIDEO / DJ', null, null),
    (690, false, false, null, 'arrêt de jeu', null, 'Sponsor du Match', 'SPONSOR DU MATCH', null, 'VIDEO / SPEAKER', 'TEXTE', 'Présentation du Sponsor du Match par le Speaker si la PUB à du SON attendre la fin du Speaker avant de lancer la vidéo'),
    (700, false, false, null, '00:10:00', 23, 'Affichage du nombre de spectateurs', 'SPECTATEURS', null, 'SPEAKER', 'TEXTE', 'Présentation du nombre de spectateurs par le Speaker'),
    (710, false, false, null, 'arrêt de jeu suivant', 21, 'Prochain Match', 'PROCHAIN MATCH', null, 'DJ', null, null),
    (720, false, false, null, 'arrêt de jeu', 24, 'Distance (Statistiques)', 'DISTANCE', null, 'DJ', null, null),
    (730, false, false, null, 'arrêt de jeu', 28, 'Totomat', 'TOTOMAT', null, 'VIDEO / DJ', null, null),
    (740, false, false, null, '00:01:00', 15, 'Dernière Minute', 'DERNIERE MINUTES', null, null, 'TEXTE', 'Durant le match'),
    (750, true, false, null, null, null, 'FIN DU MATCH', null, null, null, null, null),
    (760, false, false, null, 'à la suite', null, 'Début de la Cérémonie MVP (timing approx.)', 'MVP', 'MVP / GRADIN ON', 'VIDEO', null, 'Dès que les joueurs sont en places sur les lignes bleues'),
    (770, false, false, null, 'à la suite', null, 'Présentation du MVP', 'PRÉSENTATION MVP', null, 'SPEAKER', 'TEXTE', 'Présentation du MVP adverse suivi du MVP HCFG avec image au vidéotron'),
    (780, false, false, null, 'à la suite', null, 'Fin Cérémonie MVP', 'LIVE FEED', 'MVP', 'SPEAKER', 'TEXTE', 'Le speaker clôture le match'),
    (790, false, false, null, 'à la suite', 21, 'Annonce du prochain match à domicile', 'PROCHAIN MATCH', null, 'SPEAKER', 'TEXTE', 'Annonce du prochain match par le speaker'),
    (800, false, false, null, 'à la suite', 20, 'Publicité des TPF (2x)', 'TPF', null, 'DJ', null, 'S''il n''y pas d''interview passé directement à "Merci et à Bientôt"'),
    (810, false, false, null, 'à la suite', null, 'Attente Interview Joueurs HCFG (Si Victoire)', 'LOGO', null, 'DJ', null, null),
    (820, false, false, null, 'à la suite', null, 'Interview Joueur HCFG (Si Victoire)', 'FULLSCREEN CAM MOBILE', null, 'DECO', 'DECO', 'Stopper l''action avant le "Merci et à Bientôt"'),
    (830, false, false, null, 'à la suite', null, 'Clôture du Match', 'MERCI ET À BIENTÔT', null, 'SPOTIFY', null, 'Laisser léger un fond sonore durant les interviews TV'),
    (840, true, false, null, null, null, 'OVERTIME', null, null, null, null, null),
    (850, false, false, null, 'avant début overtime', 20, 'Début Overtime Redbull (timing approx.)', 'OVERTIME', null, 'VIDEO', null, null),
    (860, false, false, null, 'à la suite', null, 'Durant l''Overtime', 'LIVE FEED', null, null, null, 'En cas d''arrêt de jeu, le DJ gère le son'),
    (870, false, false, null, 'fin overtime', null, 'Fin Overtime RedBull (Si Victoire)', 'REDBULL FIN OVERTIME', null, 'DJ', null, 'En cas de victoire afficher le visuel, en cas de défaite passer directement à la procédure de fin du match'),
    (880, true, false, null, null, null, 'SHOOTOUT', null, null, null, null, null),
    (890, false, false, null, 'avant début overtime', null, 'Passer le Scoreboard en mode Shootout (timing approx.)', 'SHOOTOUT', null, 'DJ', null, null),
    (900, false, false, null, 'avant début overtime', null, 'Début Shootout (timing approx.)', 'SHOOTOUT(2)', null, 'DJ', null, null),
    (910, false, false, null, 'à la suite', null, 'Durant le Shootout', 'LIVE FEED', null, 'DJ', null, 'Le DJ gère le son durant le shootout'),
    (920, false, false, null, 'fin shootout', null, 'Passer à la procédure de fin du match', null, null, null, null, null)
  ) as v(rang, est_section, important, decalage_s, quand, duree_s, action, cube, light, audio, speaker, instructions);
end $modele$;

select m.nom as "Modèle", count(l.id) as "Lignes"
from ros_modeles m left join ros_lignes l on l.modele_id = m.id
group by m.nom order by m.nom;


-- #####################################################################
-- 32_formats_produits.sql
-- #####################################################################
-- =====================================================================
-- 32 — Formats des produits (media kit HCFG sur brandboard)
-- À exécuter une fois dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Formats donnés par Léa le 02.10.2026 (media kit https://hcfg.brandboard.app/media-kit-hcfg) :
--   Vidéotron (full screen)  1920 × 1080 px · PNG, JPEG · MP4, MOV
--   Angles                     256 × 558 px · PNG, JPEG · MP4, MOV
--   Anneau LED               12512 × 80 px  · MP4, JPEG
--   LED 3M                     300 × 80 px  · PNG, JPEG   (souvent un logo seul : accepté, la Régie adapte)
--   LED 6M                     600 × 80 px  · PNG, JPEG   (idem)
--   LED Sportcafé (9M)        1344 × 96 px  · PNG, JPEG
-- Les colonnes existaient déjà (largeur_px, hauteur_px, formats, duree_max_s) ; on ajoute une remarque.
-- Le contrôle reste une ALERTE (jamais un blocage), dans la demande et dans la fenêtre de traitement.
-- La Régie peut ensuite modifier les formats sur la fiche de chaque produit (« ✏️ Format »).

alter table produits add column if not exists remarque_format text;

update produits set largeur_px = 1920, hauteur_px = 1080, formats = '{png,jpg,jpeg,mp4,mov}'
where famille = 'temps' and support = 'Vidéotron';

update produits set largeur_px = 256, hauteur_px = 558, formats = '{png,jpg,jpeg,mp4,mov}'
where nom = 'Angles match';

update produits set largeur_px = 12512, hauteur_px = 80, formats = '{mp4,jpg,jpeg}'
where nom in ('Anneau LED', 'Anneau LED pause tiers');

update produits set largeur_px = 300 * coalesce(emplacements_requis, 1), hauteur_px = 80, formats = '{png,jpg,jpeg}',
       remarque_format = 'Souvent un logo seul : accepté, la Régie l''adapte au format.'
where nom in ('LED 3M', 'LED 6M');

update produits set largeur_px = 1344, hauteur_px = 96, formats = '{png,jpg,jpeg}'
where nom like 'LED Sportcaf%';

select nom as "Produit", largeur_px || ' × ' || hauteur_px || ' px' as "Dimension",
       array_to_string(formats, ', ') as "Formats", coalesce(remarque_format, '') as "Remarque"
from produits
where largeur_px is not null and actif
order by ordre, nom;


-- #####################################################################
-- 33_supprimer_fichier.sql
-- #####################################################################
-- =====================================================================
-- 33 — Supprimer un fichier qui n'est pas le bon (mauvais visuel envoyé par le Sponsoring)
-- À exécuter une fois dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Demandé par Léa le 02.10.2026 : on supprime LE FICHIER, pas la demande.
-- Bouton « Supprimer » à côté du fichier (Match du jour, détail d'une demande, fiche produit).
-- L'outil enlève le fichier du stockage (Storage API) ; cette fonction nettoie la base avant :
--   • visuel mis sur une diffusion avec ce fichier : refusé (« Mauvais fichier »), sans fichier ;
--     s'il était le visuel en cours, l'ancien visuel revient (s'il y en avait un) et la diffusion
--     passe en « ⏳ visuel attendu » ;
--   • ligne du dossier sponsor (documents_sponsors) supprimée.
-- Le bon fichier s'ajoute ensuite avec « + Ajouter un fichier » (migration 28 : le produit revient
-- « à traiter » → « Mettre le nouveau visuel »).

create or replace function supprimer_fichier(p_chemin text)
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
  v_ancien uuid;
  v_lignes uuid[] := '{}';
begin
  if not a_role('regie', 'admin') then
    raise exception 'Seule la Régie peut supprimer un fichier';
  end if;
  if coalesce(trim(p_chemin), '') = '' then
    raise exception 'Fichier manquant';
  end if;

  for r in select id, ligne_id, variante, match_id, statut from assets
           where storage_path = p_chemin and statut <> 'archive'
  loop
    update assets set statut = 'refuse', motif_refus = 'Mauvais fichier : supprimé', storage_path = null
    where id = r.id;
    -- c'était le visuel en cours : l'ancien revient en attendant le bon
    if r.statut = 'valide' then
      select id into v_ancien from assets
      where ligne_id = r.ligne_id and id <> r.id and statut = 'archive'
        and coalesce(variante, '') = coalesce(r.variante, '')
        and coalesce(match_id::text, '') = coalesce(r.match_id::text, '')
      order by version desc limit 1;
      if v_ancien is not null then
        update assets set statut = 'valide' where id = v_ancien;
      end if;
    end if;
    v_lignes := v_lignes || r.ligne_id;
  end loop;

  -- anciennes versions qui pointaient sur ce fichier : plus de fichier
  update assets set storage_path = null where storage_path = p_chemin;

  -- après le retour éventuel de l'ancien visuel (qui enlève « visuel attendu »)
  update lignes_vendues set visuel_attendu = true where id = any (v_lignes);

  delete from documents_sponsors where storage_path = p_chemin;

  return coalesce(array_length(v_lignes, 1), 0);
end $$;

grant execute on function supprimer_fichier(text) to authenticated;

select 'Migration 33 OK : supprimer_fichier()' as "Résultat";


-- #####################################################################
-- 34_versions_visuels.sql
-- #####################################################################
-- =====================================================================
-- 34 — Visuels qui changent selon le match
-- À exécuter une fois dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- FR / DE un match sur deux (expliqué par Léa le 02.10.2026, une minorité de sponsors) : le Sponsoring donne
-- tous les fichiers (VF et DE), la Régie les a tous dans Colosseo et active / désactive selon la langue du match.
-- La demande contient plusieurs fichiers, chacun avec sa version, et la version du premier match. La diffusion
-- passe en règle « alterner » : ordre des versions (ordre_variantes) + match de départ (alternance_depart) ;
-- ensuite, une version par match à tour de rôle. Match du jour dit quelle langue activer ce soir.
-- (La vidéo spéciale de certains matchs — ex. vidéo du chef — sera traitée plus tard.)

-- 1. Colonnes ------------------------------------------------------------------
alter table demandes_produits
  add column if not exists rotation       text check (rotation is null or rotation = 'alterner'),
  add column if not exists versions       jsonb,      -- { "<nom du fichier>": "FR", … }
  add column if not exists ordre_versions text[];     -- [version du premier match, puis les suivantes]

alter table lignes_vendues
  add column if not exists ordre_variantes   text[],
  add column if not exists alternance_depart uuid references matchs (id) on delete set null;

-- 2. Visuel d'un passage ---------------------------------------------------------
create or replace function choisir_asset(p_ligne uuid, p_match uuid)
returns uuid
language plpgsql stable
set search_path = public
as $$
declare
  l        lignes_vendues;
  v_id     uuid;
  v_nb     int;
  v_rang   int;
  v_depart int;
  v_num    int;
begin
  select * into l from lignes_vendues where id = p_ligne;

  if l.regle_rotation = 'par_match' then
    select id into v_id from assets
    where ligne_id = p_ligne and statut = 'valide' and match_id = p_match
    order by version desc limit 1;
    if v_id is not null then return v_id; end if;
  end if;

  if l.regle_rotation in ('alterner', 'equilibrer') then
    v_nb := coalesce(array_length(l.ordre_variantes, 1), 0);
    if v_nb >= 2 then
      -- rang du match parmi les matchs de la diffusion ; le match de départ a la 1re version
      with r as (
        select x.match_id, row_number() over (order by m.date_heure) as n
        from matchs_de_ligne(p_ligne) x join matchs m on m.id = x.match_id
      )
      select (select n from r where match_id = p_match),
             coalesce((select n from r where match_id = l.alternance_depart), 1)
      into v_rang, v_depart;
      if v_rang is not null then
        select id into v_id from assets
        where ligne_id = p_ligne and statut = 'valide' and match_id is null
          and variante = l.ordre_variantes[1 + (((v_rang - v_depart) % v_nb) + v_nb) % v_nb]
        order by version desc, depose_le desc limit 1;
        if v_id is not null then return v_id; end if;
      end if;
    else
      -- ancienne règle : variantes par ordre alphabétique, selon le numéro du match
      select numero into v_num from matchs where id = p_match;
      select count(*) into v_nb from assets where ligne_id = p_ligne and statut = 'valide' and match_id is null;
      if v_nb > 0 and v_num is not null then
        select id into v_id from assets
        where ligne_id = p_ligne and statut = 'valide' and match_id is null
        order by coalesce(variante, ''), version
        offset ((v_num - 1) % v_nb) limit 1;
        return v_id;
      end if;
    end if;
  end if;

  -- un seul visuel (ou repli) : le dernier validé
  select id into v_id from assets
  where ligne_id = p_ligne and statut = 'valide' and match_id is null
  order by version desc, depose_le desc limit 1;
  return v_id;
end $$;

-- l'ordre des versions et le match de départ changent aussi les passages
drop trigger if exists lignes_passages on lignes_vendues;
create trigger lignes_passages after insert or update of
  statut, type_vente, inclut_playoffs, date_debut, date_fin, un_match_sur, regle_rotation, contrat_id,
  validee, suspendue, ordre_variantes, alternance_depart
  on lignes_vendues for each row execute function tg_ligne_passages();

-- 3. Traiter UN produit d'une demande (reprend 13 ; nouveau : version de chaque visuel, un match sur deux)
-- p_options.fichiers[] reçoit en plus "variante" (FR, DE…)
create or replace function traiter_produit(p_demande uuid, p_produit uuid, p_suite text, p_options jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
set search_path = public
as $$
declare
  d          demandes;
  dp         demandes_produits;
  pr         produits;
  f          jsonb;
  v_sponsor  uuid;
  v_saison   uuid;
  v_contrat  uuid;
  v_ligne    uuid;
  v_anneau   uuid;
  v_asset    uuid;
  n_assets   int := 0;
  v_traitee  boolean := false;
begin
  if not a_role('regie', 'admin') then
    raise exception 'Seule la Régie peut ajouter une demande à un produit';
  end if;

  select * into d from demandes where id = p_demande for update;
  if not found then raise exception 'Demande introuvable'; end if;
  select * into dp from demandes_produits where demande_id = p_demande and produit_id = p_produit;
  if not found then raise exception 'Ce produit ne fait pas partie de la demande'; end if;
  if dp.traite_le is not null then raise exception 'Ce produit a déjà été traité pour cette demande'; end if;
  select * into pr from produits where id = p_produit;
  p_options := coalesce(p_options, '{}'::jsonb);

  if p_suite = 'ajoute' then
    v_sponsor := sponsor_de_demande(p_demande);
    v_saison  := coalesce(d.saison_id, (select id from saisons where active limit 1));
    v_contrat := contrat_pour(v_sponsor, v_saison);

    insert into lignes_vendues (contrat_id, produit_id, demande_id, type_vente, duree_s, avec_son, consignes, statut)
    values (v_contrat, pr.id, p_demande, dp.type_vente, dp.duree_s, coalesce(dp.avec_son, false),
            nullif(concat_ws(E'\n', dp.remarque_sponsoring, dp.remarque_regie), ''), 'vendu')
    returning id into v_ligne;

    insert into lignes_matchs (ligne_id, match_id)
    select v_ligne, m.id from matchs m
    where dp.type_vente = 'match'
      and (m.date_heure at time zone 'Europe/Zurich')::date = any (dp.dates_matchs);

    insert into lignes_emplacements (ligne_id, emplacement_id)
    select v_ligne, e::uuid from jsonb_array_elements_text(coalesce(p_options->'emplacements', '[]'::jsonb)) e;

    -- Pub pause tiers « avec anneau LED » : ligne Anneau LED couplée
    if dp.avec_anneau and pr.lie_a_produit_id is not null then
      insert into lignes_vendues (contrat_id, produit_id, demande_id, type_vente, duree_s, avec_son,
                                  consignes, statut, ligne_couplee_id)
      values (v_contrat, pr.lie_a_produit_id, p_demande, dp.type_vente, dp.duree_s, false,
              'Couplé à : ' || pr.nom, 'vendu', v_ligne)
      returning id into v_anneau;

      insert into lignes_matchs (ligne_id, match_id)
      select v_anneau, match_id from lignes_matchs where ligne_id = v_ligne;

      update lignes_vendues set ligne_couplee_id = v_anneau where id = v_ligne;
    end if;

  elsif p_suite = 'visuel' then
    v_ligne := nullif(p_options->>'ligne_id', '')::uuid;
    select ligne_couplee_id into v_anneau from lignes_vendues where id = v_ligne and produit_id = p_produit;
    if not found then raise exception 'Diffusion introuvable pour « % »', pr.nom; end if;

  elsif p_suite = 'retire' then
    v_ligne := nullif(p_options->>'ligne_id', '')::uuid;
    update lignes_vendues
    set date_fin = coalesce(nullif(p_options->>'date_fin', '')::date, current_date)
    where id = v_ligne
       or id = (select ligne_couplee_id from lignes_vendues where id = v_ligne);
    if not found then raise exception 'Diffusion introuvable pour « % »', pr.nom; end if;

  elsif p_suite <> 'ignore' then
    raise exception 'Action inconnue : %', p_suite;
  end if;

  if p_suite in ('ajoute', 'visuel') then
    -- FR / DE un match sur deux : la diffusion alterne ses versions, à partir du prochain match
    if dp.rotation = 'alterner' and coalesce(array_length(dp.ordre_versions, 1), 0) >= 2 then
      update lignes_vendues
      set regle_rotation = 'alterner', ordre_variantes = dp.ordre_versions,
          alternance_depart = (select x.match_id from matchs_de_ligne(v_ligne) x join matchs m on m.id = x.match_id
                               where m.date_heure >= now() order by m.date_heure limit 1)
      where id = v_ligne;
    end if;

    -- Visuels : ajouter = valider (la Régie a vu le fichier et le contrôle). Valider archive l'ancien visuel
    -- de la même version seulement (trigger assets_apres) : FR et DE restent tous les deux.
    for f in select * from jsonb_array_elements(coalesce(p_options->'fichiers', '[]'::jsonb)) loop
      insert into assets (ligne_id, demande_id, nom_visuel, storage_path, mime, taille_octets,
                          largeur_px, hauteur_px, duree_s, avec_son, variante)
      values (case when f->>'role' = 'anneau' then coalesce(v_anneau, v_ligne) else v_ligne end,
              p_demande,
              coalesce(nullif(trim(f->>'nom_visuel'), ''), f->>'storage_path'),
              f->>'storage_path', f->>'mime', (f->>'taille_octets')::bigint,
              (f->>'largeur_px')::int, (f->>'hauteur_px')::int, (f->>'duree_s')::numeric,
              case when f->>'role' = 'anneau' then false else dp.avec_son end,
              case when f->>'role' = 'anneau' then null else nullif(trim(f->>'variante'), '') end)
      returning id into v_asset;
      update assets set statut = 'valide' where id = v_asset;
      n_assets := n_assets + 1;
    end loop;
  end if;

  update demandes_produits
  set suite = p_suite, traite_le = now(), traite_par = auth.uid(), ligne_id = v_ligne
  where demande_id = p_demande and produit_id = p_produit;

  -- Tous les produits traités : la demande est traitée
  if d.statut <> 'traitee'
     and not exists (select 1 from demandes_produits where demande_id = p_demande and traite_le is null) then
    update demandes set statut = 'traitee' where id = p_demande;
    v_traitee := true;
  end if;

  return jsonb_build_object('ligne_id', v_ligne, 'visuels', n_assets, 'demande_traitee', v_traitee);
end $$;

select 'Migration 34 OK : versions des visuels (FR / DE un match sur deux)' as "Résultat";


-- #####################################################################
-- 35_anneau_tous_videotron.sql
-- #####################################################################
-- =====================================================================
-- 35 — « Avec / sans anneau LED » pour tous les produits du vidéotron
-- À exécuter une fois dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Demandé par Léa (02.10.2026) : comme la Pub pause tiers, toute pub du vidéotron (warm-up, après warm-up,
-- arrêt de jeu…) et chaque action scene peut avoir, ou non, un visuel sur l'anneau LED en même temps.
-- Ce n'est PAS le produit « Anneau LED » (bandeaux pendant le match) : l'anneau est compris dans le produit.
-- Même mécanisme que la migration 17 : la ligne de l'anneau est rattachée à un produit technique INACTIF
-- (jamais affiché), ici « Anneau LED couplé », partagé par tous ces produits. La Pub pause tiers garde le sien.
-- Concernés : produits actifs du vidéotron (support « Vidéotron »), sauf les slides, qui n'ont pas encore d'anneau.

do $anneau$
declare
  v_anneau  uuid := (select id from produits where nom = 'Anneau LED');
  v_couple  uuid;
begin
  -- 1) Le produit technique, inactif (mêmes formats que l'Anneau LED)
  insert into produits (nom, categorie, famille, support, mode_vente, largeur_px, hauteur_px, formats, ordre, actif)
  select 'Anneau LED couplé', a.categorie, 'temps', 'Anneau LED', 'saison', a.largeur_px, a.hauteur_px, a.formats, 100, false
  from produits a
  where a.id = v_anneau
    and not exists (select 1 from produits where nom = 'Anneau LED couplé');
  update produits set actif = false where nom = 'Anneau LED couplé';
  select id into v_couple from produits where nom = 'Anneau LED couplé';
  if v_couple is null then
    raise exception 'Produit « Anneau LED » introuvable : impossible de créer « Anneau LED couplé »';
  end if;

  -- 2) Les produits du vidéotron sont couplés à ce produit (la Pub pause tiers garde son anneau à elle)
  update produits
  set lie_a_produit_id = v_couple
  where actif and support = 'Vidéotron' and famille <> 'slide' and lie_a_produit_id is null;
end $anneau$;

select p.nom as "Produits qui proposent maintenant « Avec / sans anneau LED »", a.nom as "Anneau (technique, jamais affiché)"
from produits p join produits a on a.id = p.lie_a_produit_id
where p.actif
order by p.ordre, p.categorie, p.nom;


-- #####################################################################
-- 36_versions_anneau.sql
-- #####################################################################
-- =====================================================================
-- 36 — FR / DE un match sur deux aussi pour le visuel de l'anneau LED
-- À exécuter une fois dans Supabase > SQL Editor, APRÈS la 34, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Demandé par Léa (02.10.2026) : chez certains sponsors (ex. la Mobilière), c'est SEULEMENT l'anneau LED qui
-- change VF / DE, pas la vidéo. Chaque zone de fichiers de la demande (vidéo, anneau) a donc sa propre question
-- « un match sur deux » ; l'anneau a sa propre diffusion (ligne couplée), qui alterne comme la vidéo.
--   demandes_produits.rotation_anneau / ordre_versions_anneau : comme rotation / ordre_versions (34), pour l'anneau.
--   demandes_produits.versions : clés « <role>__<nom du fichier> » (anciennes clés sans rôle = vidéo).

-- 1. Colonnes ------------------------------------------------------------------
alter table demandes_produits
  add column if not exists rotation_anneau       text check (rotation_anneau is null or rotation_anneau = 'alterner'),
  add column if not exists ordre_versions_anneau text[];

-- 2. Traiter UN produit d'une demande (reprend 34 ; nouveau : versions de l'anneau)
create or replace function traiter_produit(p_demande uuid, p_produit uuid, p_suite text, p_options jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
set search_path = public
as $$
declare
  d          demandes;
  dp         demandes_produits;
  pr         produits;
  f          jsonb;
  v_sponsor  uuid;
  v_saison   uuid;
  v_contrat  uuid;
  v_ligne    uuid;
  v_anneau   uuid;
  v_asset    uuid;
  n_assets   int := 0;
  v_traitee  boolean := false;
begin
  if not a_role('regie', 'admin') then
    raise exception 'Seule la Régie peut ajouter une demande à un produit';
  end if;

  select * into d from demandes where id = p_demande for update;
  if not found then raise exception 'Demande introuvable'; end if;
  select * into dp from demandes_produits where demande_id = p_demande and produit_id = p_produit;
  if not found then raise exception 'Ce produit ne fait pas partie de la demande'; end if;
  if dp.traite_le is not null then raise exception 'Ce produit a déjà été traité pour cette demande'; end if;
  select * into pr from produits where id = p_produit;
  p_options := coalesce(p_options, '{}'::jsonb);

  if p_suite = 'ajoute' then
    v_sponsor := sponsor_de_demande(p_demande);
    v_saison  := coalesce(d.saison_id, (select id from saisons where active limit 1));
    v_contrat := contrat_pour(v_sponsor, v_saison);

    insert into lignes_vendues (contrat_id, produit_id, demande_id, type_vente, duree_s, avec_son, consignes, statut)
    values (v_contrat, pr.id, p_demande, dp.type_vente, dp.duree_s, coalesce(dp.avec_son, false),
            nullif(concat_ws(E'\n', dp.remarque_sponsoring, dp.remarque_regie), ''), 'vendu')
    returning id into v_ligne;

    insert into lignes_matchs (ligne_id, match_id)
    select v_ligne, m.id from matchs m
    where dp.type_vente = 'match'
      and (m.date_heure at time zone 'Europe/Zurich')::date = any (dp.dates_matchs);

    insert into lignes_emplacements (ligne_id, emplacement_id)
    select v_ligne, e::uuid from jsonb_array_elements_text(coalesce(p_options->'emplacements', '[]'::jsonb)) e;

    -- produit « avec anneau LED » : ligne de l'anneau couplée
    if dp.avec_anneau and pr.lie_a_produit_id is not null then
      insert into lignes_vendues (contrat_id, produit_id, demande_id, type_vente, duree_s, avec_son,
                                  consignes, statut, ligne_couplee_id)
      values (v_contrat, pr.lie_a_produit_id, p_demande, dp.type_vente, dp.duree_s, false,
              'Couplé à : ' || pr.nom, 'vendu', v_ligne)
      returning id into v_anneau;

      insert into lignes_matchs (ligne_id, match_id)
      select v_anneau, match_id from lignes_matchs where ligne_id = v_ligne;

      update lignes_vendues set ligne_couplee_id = v_anneau where id = v_ligne;
    end if;

  elsif p_suite = 'visuel' then
    v_ligne := nullif(p_options->>'ligne_id', '')::uuid;
    select ligne_couplee_id into v_anneau from lignes_vendues where id = v_ligne and produit_id = p_produit;
    if not found then raise exception 'Diffusion introuvable pour « % »', pr.nom; end if;

  elsif p_suite = 'retire' then
    v_ligne := nullif(p_options->>'ligne_id', '')::uuid;
    update lignes_vendues
    set date_fin = coalesce(nullif(p_options->>'date_fin', '')::date, current_date)
    where id = v_ligne
       or id = (select ligne_couplee_id from lignes_vendues where id = v_ligne);
    if not found then raise exception 'Diffusion introuvable pour « % »', pr.nom; end if;

  elsif p_suite <> 'ignore' then
    raise exception 'Action inconnue : %', p_suite;
  end if;

  if p_suite in ('ajoute', 'visuel') then
    -- FR / DE un match sur deux, à partir du prochain match : la vidéo…
    if dp.rotation = 'alterner' and coalesce(array_length(dp.ordre_versions, 1), 0) >= 2 then
      update lignes_vendues
      set regle_rotation = 'alterner', ordre_variantes = dp.ordre_versions,
          alternance_depart = (select x.match_id from matchs_de_ligne(v_ligne) x join matchs m on m.id = x.match_id
                               where m.date_heure >= now() order by m.date_heure limit 1)
      where id = v_ligne;
    end if;
    -- … et / ou l'anneau LED (sa propre diffusion)
    if v_anneau is not null and dp.rotation_anneau = 'alterner'
       and coalesce(array_length(dp.ordre_versions_anneau, 1), 0) >= 2 then
      update lignes_vendues
      set regle_rotation = 'alterner', ordre_variantes = dp.ordre_versions_anneau,
          alternance_depart = (select x.match_id from matchs_de_ligne(v_anneau) x join matchs m on m.id = x.match_id
                               where m.date_heure >= now() order by m.date_heure limit 1)
      where id = v_anneau;
    end if;

    -- Visuels : ajouter = valider (la Régie a vu le fichier et le contrôle). Valider archive l'ancien visuel
    -- de la même version seulement (trigger assets_apres) : FR et DE restent tous les deux.
    for f in select * from jsonb_array_elements(coalesce(p_options->'fichiers', '[]'::jsonb)) loop
      insert into assets (ligne_id, demande_id, nom_visuel, storage_path, mime, taille_octets,
                          largeur_px, hauteur_px, duree_s, avec_son, variante)
      values (case when f->>'role' = 'anneau' then coalesce(v_anneau, v_ligne) else v_ligne end,
              p_demande,
              coalesce(nullif(trim(f->>'nom_visuel'), ''), f->>'storage_path'),
              f->>'storage_path', f->>'mime', (f->>'taille_octets')::bigint,
              (f->>'largeur_px')::int, (f->>'hauteur_px')::int, (f->>'duree_s')::numeric,
              case when f->>'role' = 'anneau' then false else dp.avec_son end,
              nullif(trim(f->>'variante'), ''))
      returning id into v_asset;
      update assets set statut = 'valide' where id = v_asset;
      n_assets := n_assets + 1;
    end loop;
  end if;

  update demandes_produits
  set suite = p_suite, traite_le = now(), traite_par = auth.uid(), ligne_id = v_ligne
  where demande_id = p_demande and produit_id = p_produit;

  -- Tous les produits traités : la demande est traitée
  if d.statut <> 'traitee'
     and not exists (select 1 from demandes_produits where demande_id = p_demande and traite_le is null) then
    update demandes set statut = 'traitee' where id = p_demande;
    v_traitee := true;
  end if;

  return jsonb_build_object('ligne_id', v_ligne, 'visuels', n_assets, 'demande_traitee', v_traitee);
end $$;

select 'Migration 36 OK : FR / DE un match sur deux aussi pour l''anneau LED' as "Résultat";


-- #####################################################################
-- 37_fichier_a_refaire.sql
-- #####################################################################
-- =====================================================================
-- 37 — « Fichier à refaire » : le fichier reçu n'est pas utilisable (ex. LED au mauvais format)
-- À exécuter une fois dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Demandé par Léa (03.10.2026, idée A) : dans la carte de traitement, la Régie clique « Fichier à refaire… » à côté
-- du fichier, avec un motif (pré-rempli avec l'alerte de format). En une fois :
--   • le fichier est marqué refusé (pas effacé : on garde la trace) et ne sera pas ajouté ;
--   • le produit est « à corriger » (motif, affiché en rouge sur le produit), la demande passe en « Question »
--     chez le Sponsoring ;
--   • quand le Sponsoring dépose le bon fichier (« + Ajouter un fichier »), le produit n'est plus à corriger et la
--     demande revient « Nouvelle » chez la Régie (s'il ne reste rien à corriger).
-- Pas d'e-mail : le Sponsoring le voit dans l'outil (onglet Questions / sa liste de demandes).

-- 1. Colonnes ------------------------------------------------------------------
alter table demandes_produits
  add column if not exists a_corriger       text,                       -- motif ; null = rien à corriger
  add column if not exists a_corriger_le    timestamptz,
  add column if not exists a_corriger_par   uuid references profiles (id),
  add column if not exists fichiers_refuses text[] not null default '{}'; -- chemins des fichiers refusés (bucket assets)

-- 2. La Régie demande un nouveau fichier ------------------------------------------
create or replace function fichier_a_refaire(p_demande uuid, p_produit uuid, p_chemin text, p_motif text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_motif   text := coalesce(nullif(trim(p_motif), ''), 'Fichier à refaire');
begin
  if not a_role('regie', 'admin') then
    raise exception 'Seule la Régie peut demander un nouveau fichier';
  end if;

  update demandes_produits
  set a_corriger = v_motif, a_corriger_le = now(), a_corriger_par = auth.uid(),
      fichiers_refuses = case when nullif(p_chemin, '') is null or p_chemin = any (fichiers_refuses)
                              then fichiers_refuses else array_append(fichiers_refuses, p_chemin) end
  where demande_id = p_demande and produit_id = p_produit;
  if not found then raise exception 'Ce produit ne fait pas partie de la demande'; end if;

  -- (05.10.2026 : plus rien dans « reponse_regie », remplacée par la Remarque Régie par produit ; le motif
  --  s'affiche sur le produit via a_corriger)
  update demandes set statut = 'question' where id = p_demande;
end $$;

grant execute on function fichier_a_refaire(uuid, uuid, text, text) to authenticated;

-- 3. Fichier ajouté après la demande (reprend 28) : le bon fichier arrive -------------
create or replace function fichier_ajoute_demande(p_demande uuid, p_produit uuid, p_fichier text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_produit  text;
  v_corrige  boolean;
begin
  if not a_role('sponsoring', 'regie', 'admin') then
    raise exception 'Accès refusé';
  end if;
  if not exists (select 1 from demandes_produits where demande_id = p_demande and produit_id = p_produit) then
    raise exception 'Ce produit ne fait pas partie de la demande';
  end if;
  select nom into v_produit from produits where id = p_produit;

  -- c'était un fichier à refaire : le produit n'est plus « à corriger » (les fichiers refusés restent notés)
  select a_corriger is not null into v_corrige from demandes_produits where demande_id = p_demande and produit_id = p_produit;
  update demandes_produits set a_corriger = null
  where demande_id = p_demande and produit_id = p_produit and a_corriger is not null;

  -- déjà ajouté sur la fiche : à retraiter (nouveau visuel sur la même diffusion)
  update demandes_produits
  set traite_le = null, traite_par = null, suite = null
  where demande_id = p_demande and produit_id = p_produit
    and suite in ('ajoute', 'visuel') and ligne_id is not null;

  update demandes
  set statut = case
        when statut = 'traitee' then 'nouvelle'::statut_demande
        when statut = 'question' and v_corrige
             and not exists (select 1 from demandes_produits where demande_id = p_demande and a_corriger is not null)
          then 'nouvelle'::statut_demande
        else statut end,
      remarque_sponsoring = concat_ws(E'\n\n', remarque_sponsoring,
        '— Fichier ajouté le ' || to_char(now() at time zone 'Europe/Zurich', 'DD.MM.YYYY HH24:MI')
        || ' : ' || coalesce(nullif(trim(p_fichier), ''), 'fichier') || ' (' || coalesce(v_produit, '?') || ')')
  where id = p_demande;
end $$;

grant execute on function fichier_ajoute_demande(uuid, uuid, text) to authenticated;

select 'Migration 37 OK : « Fichier à refaire »' as "Résultat";


-- #####################################################################
-- 38_champions_league.sql
-- #####################################################################
-- =====================================================================
-- 38 — Type de match « Champions League »
-- À exécuter une fois dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Demandé par Léa (05.10.2026) : importer les matchs de Champions League (CHL) au calendrier.
-- Ce qu'on affiche en CHL n'est PAS la playlist de la saison : un sponsor pris « à la saison » n'y passe pas
-- (matchs_de_ligne ne prend que les matchs « saison », et les playoffs si la diffusion les inclut) ; seuls les
-- produits vendus pour ces matchs (« Seulement certains matchs ») y passent. Rien d'autre à changer en base.
-- (Playoffs : même playlist que la saison + des produits en plus — à voir plus tard avec Léa.)

alter type type_match add value if not exists 'champions_league';

select 'Migration 38 OK : type de match « Champions League »' as "Résultat";


-- #####################################################################
-- 39_matchs_plus_rapides.sql
-- #####################################################################
-- =====================================================================
-- 39 — Enregistrer un match sans « statement timeout »
-- À exécuter une fois dans Supabase > SQL Editor, APRÈS la 38, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Signalé par Léa (05.10.2026) : « Enregistrement impossible : canceling statement due to statement timeout » en
-- ajoutant un match de Champions League. Cause : chaque match ajouté / modifié relançait le calcul des passages de
-- TOUTES les diffusions à la saison (600+), puis la renumérotation des matchs (renumeroter_matchs) le relançait
-- encore une fois PAR match renuméroté (2 mises à jour par match) → des dizaines de milliers de calculs.
-- Désormais :
--   • numéro seul changé (renumérotation) : seulement les diffusions « 1 match sur N » et l'ancienne rotation par
--     numéro (le reste ne dépend pas du numéro) ;
--   • match qui n'est ni « saison » ni « playoffs » (Champions League, amical), avant comme après : rien à faire,
--     aucune diffusion à la saison n'y passe ;
--   • match de playoffs : seulement les diffusions qui incluent les playoffs.

create or replace function tg_match_passages() returns trigger
language plpgsql
as $$
begin
  -- renumérotation : la date et le type n'ont pas changé
  if tg_op = 'UPDATE' and new.date_heure = old.date_heure and new.type = old.type then
    perform generer_passages(l.id)
    from lignes_vendues l
    where l.type_vente = 'saison' and l.statut not in ('brouillon', 'annule')
      and (l.un_match_sur > 1 or l.regle_rotation in ('alterner', 'equilibrer'));
    return null;
  end if;

  -- Champions League, amical… : pas concerné par les diffusions à la saison
  if new.type not in ('saison', 'playoffs')
     and (tg_op = 'INSERT' or old.type not in ('saison', 'playoffs')) then
    return null;
  end if;

  perform generer_passages(l.id)
  from lignes_vendues l
  where l.type_vente = 'saison' and l.statut not in ('brouillon', 'annule')
    and (new.type = 'saison'
         or (tg_op = 'UPDATE' and old.type = 'saison')
         or l.inclut_playoffs);
  return null;
end $$;

select 'Migration 39 OK : enregistrer un match ne recalcule plus que le nécessaire' as "Résultat";


-- #####################################################################
-- 40_run_of_show_modele_chl.sql
-- #####################################################################
-- =====================================================================
-- 40 — Modèle de run of show « CHL Regular Season 26/27 »
-- À exécuter une fois dans Supabase > SQL Editor, APRÈS la 31, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois (le modèle n'est créé qu'une fois).
-- =====================================================================
-- Transcrit le 05.10.2026 du « Jumbotron Operator Rundown - 2026/27 CHL Regular Season - Fribourg Gottéron -
-- HC Pilsen » collé par Léa (face-off 19:45). Textes laissés en anglais (rundown officiel de la CHL).
--   • REAL TIME → heure liée au face-off (decalage_s) ; « following » → quand = « à la suite » ;
--   • pendant le match : « +0:06:00 » (power break, temps de jeu) et « 0:18:00 » (temps restant de la pause) → quand ;
--   • sections en français (1ER TIERS, 1ÈRE PAUSE…) pour le bouton « Lancer » et l'avance automatique des pauses ;
--   • DOWNLOAD LINK → colonne Lien ; CUBE → colonne Cube (video) ; lignes « Timing is fix! » et face-off en rouge.
-- Lignes propres au 1er match (cérémonie 100 CHL Games, « For GD1 ») gardées : à adapter dans le run of show du match.

do $modele$
declare m uuid;
begin
  if exists (select 1 from ros_modeles where nom = 'CHL Regular Season 26/27') then return; end if;
  insert into ros_modeles (nom) values ('CHL Regular Season 26/27') returning id into m;
  insert into ros_lignes (modele_id, rang, est_section, important, decalage_s, quand, duree_s,
                          action, video, audio, speaker, instructions, lien)
  select m, v.rang, v.est_section, v.important, v.decalage_s, v.quand, v.duree_s,
         v.action, v.cube, v.audio, v.speaker, v.instructions, v.lien
  from (values
    (10, true, false, null::int, null::text, null::int, 'AVANT-MATCH', null::text, null::text, null::text, null::text, null::text),
    (20, false, false, null, 'dès l''ouverture', null, 'From Arena Opening until the specified content starts as outlined below, please use the CHL Key Visuals on Jumbotron and LED Boards according to the Jumbotron Guidelines Pages 7-11', 'CHL KEY VISUALS', 'CLUB DJ', null, null, 'https://chl-club-hub.com/brand?cat=16267'),
    (30, false, false, -3600, null, null, 'Lights on full strength', null, null, null, null, null),
    (40, false, false, -3600, null, 1200, 'Countdown to warm-up on clock', null, 'CLUB DJ', null, null, null),
    (50, false, false, -3000, null, null, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'VIDEO', 'VIDEO', 'From Club', 'Club sponsor video loop to be played AFTER CHL commercial video loop', 'Provided by Infront'),
    (60, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB CONTENT', 'CLUB CONTENT', null, 'after commercial video loop is finished (if applicable)', null),
    (70, false, false, -2520, null, 75, 'CHL Intro Video', 'VIDEO', 'VIDEO', null, null, 'https://chl-club-hub.com/brand?cat=16243'),
    (80, false, false, -2400, null, 1200, 'Countdown warm-up on clock; warm-up music played', 'LIVE FEED / KEY VISUALS', 'CLUB DJ', null, 'Warm-up duration: 20min', null),
    (90, false, false, -2400, null, 1200, 'Warm-up players', 'LIVE FEED / KEY VISUALS', 'CLUB DJ', null, null, null),
    (100, false, false, -1350, null, 90, 'CHL Fan activity - Intermission game (Match-it)', 'GRAPHIC', 'SPEAKER / CLUB DJ', 'TEXT 1', 'Please show the Match-it Call to Action graphic during which the speaker makes the announcement according to Speaker Text 1', 'https://chl-club-hub.com/brand?cat=56131'),
    (110, false, false, -1260, null, null, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'VIDEO', 'VIDEO', null, 'To be played out right after warm-up is finished; Club sponsor video loop to be played AFTER CHL commercial video loop', 'Provided by Infront'),
    (120, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB CONTENT', 'SPEAKER / VIDEO', null, 'after commercial video loop is finished (if applicable)', null),
    (130, false, false, -1200, null, 1200, 'Countdown to Face-Off on clock', null, null, null, null, null),
    (140, false, false, null, 'à la suite', 60, 'CHL club promotion video away team', 'VIDEO', 'VIDEO', 'TEXT 2', 'MANDATORY: To be announced by speaker --> introduction of away team; to be obtained from CHL Club Hub', 'https://chl-club-hub.com/brand?cat=16245'),
    (150, false, false, null, 'à la suite', null, 'PA Speaker to announce roster of both teams - Right after CHL club promotion video of away team', 'According Player Cards', 'SPEAKER / CLUB DJ', 'TEXT 3', 'Incl. showing the player cards of both teams on the jumbotron; to be obtained from CHL Club Hub. If Home team roster announcement is part of Club Intro Show, it can also be done then.', 'https://chl-club-hub.com/brand?cat=16229 (Choose Respective Club Folder)'),
    (160, false, false, null, 'à la suite', null, 'PA Speaker to announce TopScorer of both teams - Right after roster of both teams', 'CHL TOP SCORER GRAPHIC', 'SPEAKER', 'TEXT 4', 'Plese show the respective graphic on the jumbotron (provided by CHL on Game Day); Speaker to announce Top Scorers according to Speaker Text 4', 'Provided by CHL on Game Day!'),
    (170, false, false, null, 'à la suite', 30, 'CHL on-ice rule innovations - Explainer video', 'VIDEO', 'VIDEO', null, '--> For GD1: Team captains will wear the CHL TopScorer jersey!', 'https://chl-club-hub.com/brand?cat=56171'),
    (180, false, false, -600, null, 75, 'CHL Intro Video', 'VIDEO', 'VIDEO', null, null, 'https://chl-club-hub.com/brand?cat=16243'),
    (190, false, false, -525, null, null, 'Intro Home Club', 'CLUB CONTENT', 'CLUB CONTENT', null, 'The Intro Home Club timing can vary between -07:45 and -04:45, depending on whether the player entrance is included. If the Intro Video before the player entrance (-06:30) is longer than 01:15, adjust the rundown accordingly and start the CHL Fan Activity on the Jumbotron (-21:30) earlier to ensure players are on the blue line by -04:45.', null),
    (200, false, false, -480, null, null, 'PA Speaker to announce Game Officials (approx. timing only)', 'LIVE FEED', 'SPEAKER', 'TEXT 5', 'If home team intro duration does not allow for proper intro of Game Officials at this stage, please do so between FO -2:00 and face-off', null),
    (210, false, false, -450, null, 105, 'Players depart on ice; intro home club (approx. timing only)', 'Club Intro', null, null, 'Timing of the intro to be adapted according to the duration of the intro show of the home team! The home team is allowed to do his regular intro show, NO regulations for this except: No helmets!', null),
    (220, false, true, -345, null, null, 'Players to line up on blue lines', null, null, null, 'Timing is fix! All players to be lined up on their respective blue line at FO -4:45! No helmets! Please avoid completely dark arenas. Players shall be visible in broadcasting.', null),
    (230, false, false, -345, null, 15, 'Award Ceremony 100 CHL Games Roger Rönnberg', 'GRAPHIC 100 CHL GAMES', 'SPEAKER', 'TEXT 6a', 'Introduction of Award Ceremony by speaker according to Text 6a. During Speaker Announcement please show the Graphic on the Jumbotron.', null),
    (240, false, false, -330, null, 15, 'Award Ceremony: highlight video', 'VIDEO 100 CHL Games', 'VIDEO', null, 'Video "100 CHL Games_Roger-Rönnberg Highlight Video" to be played on Jumbotron', null),
    (250, false, false, -315, null, 30, 'Award Ceremony: handover', 'GRAPHIC 100 CHL GAMES', 'SPEAKER', 'TEXT 6b', 'Speaker to announce handover of Award presented by John Gobbi and Gerd Zenhäusern according to Speaker Text 6b. Afterwards big applause and everyone leaving the ice', null),
    (260, false, true, -285, null, 38, 'CHL anthem to be played via jumbotron/video sreens OR PA system.', 'VIDEO', 'SPEAKER / VIDEO', 'TEXT 7', 'Timing is fix! All players to be lined up on their respective blue line at FO -4:45! Speaker to Announce CHL Anthem', 'https://chl-club-hub.com/brand?cat=16286'),
    (270, false, false, -240, null, 60, 'National anthem of away team to be played out via jumbotron/video sreens OR PA system', 'VIDEO', 'SPEAKER / VIDEO', 'TEXT 8', 'Speaker to Announce both National Anthems according To Speaker Text 7. After announcement both anthems to be played one after another.', 'https://chl-club-hub.com/brand?cat=16288'),
    (280, false, false, -180, null, 60, 'National anthem of home team to be played out via jumbotron/video sreens OR PA system', 'VIDEO', 'VIDEO', null, null, null),
    (290, false, false, -120, null, null, 'Lights on full power (if lights need some time to be on full power: timing to be adapted so the lights are on full power at FO -2:00)', null, 'CLUB DJ', null, null, null),
    (300, false, false, -60, null, 10, 'Starting Six Graphic of Away Team followed by Home Team', 'GRAPHIC', 'SPEAKER', 'TEXT 9', 'PA Speaker to announce Starting Six with Starting Six graphic on video screen/jumbotron (to be obtained from CHL Club Hub); Teams to huddle around goalie --> Players NOT to line-up again', 'https://chl-club-hub.com/brand?cat=16273'),
    (310, false, false, -10, null, null, 'CHL Key Visual on jumbotron/video screens', 'GRAPHIC', 'CLUB DJ', null, 'Please see the CHL Jumbotron Guidelines Pages 7-8 for more information', 'https://chl-club-hub.com/brand?cat=16267'),
    (320, false, true, 0, null, null, 'Face-Off (1st Period)', null, null, null, null, null),

    (330, true, false, null, null, null, '1ER TIERS', null, null, null, null, null),
    (340, false, false, null, '+0:06:00', 5, '1ST POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (350, false, false, null, 'à la suite', 33, '1st power break: CHL Rules Explainer Video', 'CHL RULES EXPLAINER VIDEO', 'VIDEO', null, 'About 5 Seconds into the PB, please show the CHL Rules Explainer Video', 'https://chl-club-hub.com/brand?cat=56171'),
    (360, false, false, null, 'à la suite', 20, '1st power break: CHL Top Scorer', 'CHL TOP SCORER GRAPHIC', 'SPEAKER', 'TEXT 10', 'Plese show the respective graphic on the jumbotron (provided by CHL on Game Day); Speaker to announce Top Scorers according to Speaker Text 9', 'Provided by CHL on Game Day!'),
    (370, false, false, null, '+0:12:00', 5, '2ND POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (380, false, false, null, 'à la suite', 40, '2nd power break: CHL Predictor Promo', 'CHL PREDICTOR PROMO', 'VIDEO', null, 'About 5 Seconds into the PB, please show the CHL Predictor Game promotion video', 'https://chl-club-hub.com/brand?cat=33005'),
    (390, false, false, null, 'à la suite', 26, '2nd power break: CHL TikTok Promo', 'CHL TIKTOK PROMO', 'VIDEO', null, 'After CHL Predictor Game promotion video, show the CHL TikTok promotion video', 'https://chl-club-hub.com/brand?cat=33937'),

    (400, true, false, null, null, null, '1ÈRE PAUSE', null, null, null, null, null),
    (410, false, false, null, '0:18:00', 10, 'CHL Intermission Video on jumbotron/video screens', 'INTERMISSION VIDEO', 'VIDEO', null, 'Please show the CHL Intermission Video', 'https://chl-club-hub.com/brand?cat=16267'),
    (420, false, false, null, '0:17:50', null, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'COMMERCIAL VIDEO LOOP', 'VIDEO', null, 'Club sponsor video loop to be played AFTER CHL commercial video loop', 'Provided by Infront'),
    (430, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB SPONSORS', 'CLUB CONTENT', null, 'Max. 6 club sponsors/partners', null),
    (440, false, false, null, 'à la suite', 90, 'CHL Fan activity - Intermission game (Match-it)', 'GRAPHIC', 'SPEAKER / CLUB DJ', 'TEXT 11', 'Please show the Match-it Call to Action graphic during which the speaker makes the announcement according to Speaker Text 10', 'https://chl-club-hub.com/brand?cat=56131'),
    (450, false, false, null, 'à la suite', 30, 'CHL on-ice rule innovations - Explainer video', 'CHL RULES EXPLAINER VIDEO', 'VIDEO', null, 'Please show the Rule Innovations Explainer Video', 'https://chl-club-hub.com/brand?cat=56171'),
    (460, false, false, null, '0:03:00', 180, 'Arena to full-lights', null, 'CLUB DJ', null, 'Arena lights on full power for player entrance!', null),
    (470, false, false, null, '0:00:10', 10, 'CHL Key Visual on jumbotron/video screens', 'GRAPHIC', 'CLUB DJ', null, 'Please see the CHL Jumbotron Guidelines Pages 7-8 for more information', 'https://chl-club-hub.com/brand?cat=16267'),

    (480, true, false, null, null, null, '2E TIERS', null, null, null, null, null),
    (490, false, false, null, '+0:06:00', 5, '1ST POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (500, false, false, null, 'à la suite', 33, '1st power break: CHL Live Scores', 'CHL LIVE SCORES', 'URL', null, 'About 5 Seconds into the PB, Please show the live scores. DO NOT FORGET TO UPDATE THE URL EVERY TIME BEFORE THE LIVE SCORES ARE SHOWN! Once on the URL, click anywhere on the screen to start the sound, which is in a loop.', 'https://www.chl-fan-challenge.com/live-scores'),
    (510, false, false, null, 'à la suite', 20, '1st power break: CHL Stats Video', 'CHL STATS VIDEO', 'VIDEO', null, 'Please show the CHL Stats Promotion Video', 'https://chl-club-hub.com/brand?cat=51954'),
    (520, false, false, null, '+0:12:00', 5, '2ND POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (530, false, false, null, 'à la suite', 40, '2nd power break: CHL Win Prediction Widget', 'CHL WIN PREDICTION WIDGET', 'URL', 'TEXT 12', 'About 5 Seconds into the PB, Please show the win prediction graphic through the URL. DO NOT FORGET TO UPDATE THE URL EVERY TIME BEFORE THE WIN PREDICTION GRAPHIC IS SHOWN! Speaker to make the announcement according to Speaker Text 11.', 'https://chlstats.esports.cz/prediction/ (CLICK ON YOUR GAME)'),
    (540, false, false, null, 'à la suite', 26, '2nd power break: Warrior CHL Webshop', 'WARRIOR CHL WEBSHOP', 'Club DJ', null, 'Please show the CHL Warrior Webshop Video. Currently the file has no sound, why we ask your Club DJ to play some music while showing it.', 'https://chl-club-hub.com/brand?cat=48637'),

    (550, true, false, null, null, null, '2E PAUSE', null, null, null, null, null),
    (560, false, false, null, '0:18:00', 10, 'CHL Intermission Video on jumbotron/video screens', 'INTERMISSION VIDEO', 'VIDEO', null, 'Please show the CHL Intermission Video', 'https://chl-club-hub.com/brand?cat=16267'),
    (570, false, false, null, '0:17:50', null, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'COMMERCIAL VIDEO LOOP', 'VIDEO', null, 'Club sponsor video loop to be played AFTER CHL commercial video loop', 'Provided by Infront'),
    (580, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB SPONSORS', 'CLUB CONTENT', null, 'Max. 6 club sponsors/partners', null),
    (590, false, false, null, 'à la suite', 90, 'CHL Fan activity - Intermission game (Match-it)', 'GRAPHIC', 'SPEAKER', 'TEXT 13', 'Please show the Match-it Call to Action graphic during which the speaker makes the announcement according to Speaker Text 12', 'https://chl-club-hub.com/brand?cat=56131'),
    (600, false, false, null, 'à la suite', 30, 'CHL on-ice rule innovations - Explainer video', 'CHL RULES EXPLAINER VIDEO', 'VIDEO', null, 'Please show the Rule Innovations Explainer Video', 'https://chl-club-hub.com/brand?cat=56171'),
    (610, false, false, null, '0:03:00', 180, 'Arena to full-lights', null, 'CLUB DJ', null, 'Arena lights on full power for player entrance!', null),
    (620, false, false, null, '0:00:10', 10, 'CHL Key Visual on jumbotron/video screens', 'GRAPHIC', 'CLUB DJ', null, 'Please see the CHL Jumbotron Guidelines Pages 7-8 for more information', 'https://chl-club-hub.com/brand?cat=16267'),

    (630, true, false, null, null, null, '3E TIERS', null, null, null, null, null),
    (640, false, false, null, '+0:06:00', 5, '1ST POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (650, false, false, null, 'à la suite', 40, '1st power break: CHL Predictor Promo', 'CHL PREDICTOR PROMO', 'VIDEO', null, 'About 5 Seconds into the PB, please show the CHL Predictor Game promotion video', 'https://chl-club-hub.com/brand?cat=33005'),
    (660, false, false, null, 'à la suite', 26, '1st power break: CHL TikTok Promo', 'CHL TIKTOK PROMO', 'VIDEO', null, 'After CHL Predictor Game promotion video, show the CHL TikTok promotion video', 'https://chl-club-hub.com/brand?cat=33937'),
    (670, false, false, null, '+0:12:00', 5, '2ND POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (680, false, false, null, 'à la suite', 30, '2nd power break: Win Prediction Widget', 'WIN PREDICTION WIDGET', 'URL', 'TEXT 14', 'About 5 sec into the PB, please show the Win Prediction graphic through the URL. DO NOT FORGET TO UPDATE THE URL EVERY TIME BEFORE THE WIN PREDICTION GRAPHIC IS SHOWN! Speaker to make the announcement according to Seaker Text 13', 'https://chlstats.esports.cz/prediction/ (CLICK ON YOUR GAME)'),
    (690, false, false, null, 'à la suite', 30, '2nd power break: CHL Live Scores', 'CHL LIVE SCORES', 'URL', null, 'Please show the live scores. DO NOT FORGET TO UPDATE THE URL EVERY TIME BEFORE THE LIVE SCORES ARE SHOWN! Once on the URL, click anywhere on the screen to start the sound, which is in a loop.', 'https://www.chl-fan-challenge.com/live-scores'),

    (700, true, false, null, null, null, 'FIN DU MATCH', null, null, null, null, null),
    (710, false, false, null, '+0:05:00', null, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'VIDEO', 'VIDEO', 'From Club', 'Club sponsor video loop to be played AFTER CHL commercial video loop', 'Provided by Infront'),
    (720, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB CONTENT', 'CLUB CONTENT', null, 'Max. 6 club sponsors/partners', null),

    (730, true, false, null, null, null, 'OVERTIME', null, null, null, null, null),
    (740, false, false, null, '0:00:00', 60, 'OT "NO RETURN" RULE', 'NO RETURN RULE GRAPHIC', 'CLUB DJ', null, 'If a game goes into overtime, please display the OT No Return Rule Graphic for 60 seconds during the short 70-second intermission between the end of regulation and the start of OT', 'https://chl-club-hub.com/brand?cat=29578'),
    (750, false, false, null, '0:01:00', 10, 'CHL Overtime Video', 'CHL OVERTIME VIDEO', 'VIDEO', null, 'Show the video 10 seconds before the overtime starts. Show the animated LED board file simultaneously with the Jumbotron File', 'https://chl-club-hub.com/brand?cat=16267')
  ) as v(rang, est_section, important, decalage_s, quand, duree_s, action, cube, audio, speaker, instructions, lien);
end $modele$;

select m.nom as "Modèle", count(l.id) as "Lignes"
from ros_modeles m left join ros_lignes l on l.modele_id = m.id
group by m.nom order by m.nom;


-- #####################################################################
-- 41_fichiers_notes_match.sql
-- #####################################################################
-- =====================================================================
-- 41 — Fichiers joints aux tâches et infos « Pour ce soir » (Match du jour)
-- À exécuter une fois dans Supabase > SQL Editor, APRÈS la 26, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Demandé par Léa (05.10.2026) : des visuels à faire qui ne viennent pas du Sponsoring (pour l'un ou l'autre) →
-- en ajoutant une tâche ou une info, on peut glisser des fichiers (ou un dossier) avec la ligne.
-- Fichiers dans le bucket « assets » : notes/<match>/<note>/<horodatage>__<nom>. Ici, la liste :
-- [{ "chemin": "notes/…", "nom": "visuel hommage.png", "taille": 123456 }, …]

alter table notes_match add column if not exists fichiers jsonb not null default '[]';

select 'Migration 41 OK : fichiers joints aux notes « Pour ce soir »' as "Résultat";


-- #####################################################################
-- 42_ajouter_sans_demande.sql
-- #####################################################################
-- =====================================================================
-- 42 — La Régie ajoute un sponsor sur un produit SANS demande
-- À exécuter une fois dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Demandé par Léa (06.10.2026) : des choses passent (ex. Pub warm-up) sans être passées par Airtable, décidées
-- en discussion. Bouton « + Ajouter un sponsor » sur la fiche produit (Régie / admin) -> ajouter_diffusion().
-- Comme « Ajouter » d'une demande (traiter_produit), mais sans demande :
--   sponsor repris par nom (ou créé), contrat de la saison, diffusion « À l'écran », anneau LED couplé,
--   matchs, visuels (fichier déposé et / ou simple nom du visuel dans Colosseo) directement validés.
-- « deja_dans_colosseo » = true : passe déjà -> rien à faire dans Match du jour (passages aussi sur les matchs passés) ;
-- false : à mettre dans Colosseo -> date_debut = aujourd'hui, Match du jour affiche « Ajouter » au prochain match.
--
-- p_options = { "ligne_id": "<uuid>" (facultatif, choisi par la page pour ranger les fichiers),
--               "sponsor_id": "<uuid>" | "sponsor_nom": "…", "type_vente": "saison" | "match",
--               "dates": ["2026-10-08", …], "avec_son": bool, "avec_anneau": bool, "duree_s": 15,
--               "consignes": "…", "deja_dans_colosseo": bool,
--               "visuels": [{ "role": "visuel" | "anneau", "nom_visuel": "…", "storage_path": "…", "nom": "…",
--                             "mime": "…", "taille_octets": 123, "largeur_px": 1920, "hauteur_px": 1080, "duree_s": 15 }] }

create or replace function ajouter_diffusion(p_produit uuid, p_options jsonb)
returns jsonb
language plpgsql
set search_path = public
as $$
declare
  pr         produits;
  o          jsonb := coalesce(p_options, '{}'::jsonb);
  f          jsonb;
  v_sponsor  uuid;
  v_nom      text;
  v_saison   uuid;
  v_contrat  uuid;
  v_ligne    uuid;
  v_anneau   uuid;
  v_asset    uuid;
  v_type     type_vente := coalesce(nullif(o->>'type_vente', ''), 'saison')::type_vente;
  v_son      boolean := coalesce((o->>'avec_son')::boolean, false);
  v_debut    date := case when coalesce((o->>'deja_dans_colosseo')::boolean, true) then null else current_date end;
begin
  if not a_role('regie', 'admin') then
    raise exception 'Seule la Régie peut ajouter un sponsor sur un produit';
  end if;
  select * into pr from produits where id = p_produit;
  if not found then raise exception 'Produit introuvable'; end if;

  -- sponsor : choisi dans la liste, sinon repris par nom, sinon créé
  v_sponsor := nullif(o->>'sponsor_id', '')::uuid;
  if v_sponsor is null then
    v_nom := trim(coalesce(o->>'sponsor_nom', ''));
    if v_nom = '' then raise exception 'Indiquez le sponsor'; end if;
    select id into v_sponsor from sponsors where lower(nom) = lower(v_nom);
    if v_sponsor is null then
      insert into sponsors (nom) values (v_nom) returning id into v_sponsor;
    end if;
  end if;

  v_saison := (select id from saisons where active limit 1);
  if v_saison is null then raise exception 'Aucune saison active'; end if;
  v_contrat := contrat_pour(v_sponsor, v_saison);

  if v_type = 'match' and jsonb_array_length(coalesce(o->'dates', '[]'::jsonb)) = 0 then
    raise exception 'Cochez au moins un match';
  end if;

  insert into lignes_vendues (id, contrat_id, produit_id, type_vente, date_debut, duree_s, avec_son, consignes, statut)
  values (coalesce(nullif(o->>'ligne_id', '')::uuid, gen_random_uuid()), v_contrat, pr.id, v_type, v_debut,
          nullif(o->>'duree_s', '')::numeric::int, v_son, nullif(trim(coalesce(o->>'consignes', '')), ''), 'vendu')
  returning id into v_ligne;

  insert into lignes_matchs (ligne_id, match_id)
  select v_ligne, m.id from matchs m
  where v_type = 'match'
    and (m.date_heure at time zone 'Europe/Zurich')::date in
        (select d::date from jsonb_array_elements_text(o->'dates') d);

  -- anneau LED couplé (même mécanisme que la demande, migrations 17 et 35)
  if coalesce((o->>'avec_anneau')::boolean, false) and pr.lie_a_produit_id is not null then
    insert into lignes_vendues (contrat_id, produit_id, type_vente, date_debut, duree_s, avec_son,
                                consignes, statut, ligne_couplee_id)
    values (v_contrat, pr.lie_a_produit_id, v_type, v_debut, nullif(o->>'duree_s', '')::numeric::int, false,
            'Couplé à : ' || pr.nom, 'vendu', v_ligne)
    returning id into v_anneau;
    insert into lignes_matchs (ligne_id, match_id)
    select v_anneau, match_id from lignes_matchs where ligne_id = v_ligne;
    update lignes_vendues set ligne_couplee_id = v_anneau where id = v_ligne;
  end if;

  -- visuels : validés tout de suite (la Régie sait ce qui passe)
  for f in select * from jsonb_array_elements(coalesce(o->'visuels', '[]'::jsonb)) loop
    continue when coalesce(nullif(trim(f->>'nom_visuel'), ''), nullif(f->>'storage_path', '')) is null;
    insert into assets (ligne_id, nom_visuel, storage_path, mime, taille_octets, largeur_px, hauteur_px, duree_s, avec_son)
    values (case when f->>'role' = 'anneau' then coalesce(v_anneau, v_ligne) else v_ligne end,
            coalesce(nullif(trim(f->>'nom_visuel'), ''), f->>'nom', f->>'storage_path'),
            nullif(f->>'storage_path', ''), f->>'mime', (f->>'taille_octets')::bigint,
            (f->>'largeur_px')::int, (f->>'hauteur_px')::int, (f->>'duree_s')::numeric,
            case when f->>'role' = 'anneau' then false else v_son end)
    returning id into v_asset;
    update assets set statut = 'valide' where id = v_asset;
    -- fichier déposé : aussi dans le dossier du sponsor
    if nullif(f->>'storage_path', '') is not null then
      insert into documents_sponsors (sponsor_id, produit_id, role, nom, storage_path, mime, taille_octets, notes)
      values (v_sponsor, pr.id, coalesce(f->>'role', 'visuel'), coalesce(f->>'nom', f->>'storage_path'),
              f->>'storage_path', f->>'mime', (f->>'taille_octets')::bigint, 'Ajouté par la Régie sur la fiche produit')
      on conflict (storage_path) do nothing;
    end if;
  end loop;

  return jsonb_build_object('ligne_id', v_ligne, 'sponsor_id', v_sponsor);
end $$;

select 'Migration 42 OK : la Régie peut ajouter un sponsor sur un produit sans demande' as "Résultat";


-- #####################################################################
-- 43_run_of_show_chl_gd5.sql
-- #####################################################################
-- =====================================================================
-- 43 — Modèle « CHL Regular Season 26/27 » remplacé par le bon rundown (Game Day 5)
-- À exécuter dans Supabase > SQL Editor, APRÈS la 40, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois (les lignes du modèle sont remplacées à chaque fois).
-- =====================================================================
-- Léa (06.10.2026) : la 40 venait du rundown du 1er match (HC Pilsen, cérémonie 100 CHL Games). Bon rundown =
-- « Jumbotron Operator Rundown - 2026/27 CHL Regular Season - Game Day 5 - Fribourg-Gottéron - HK Nitra » (FO 19:45).
-- Changements principaux : plus de cérémonie, heures avant le match décalées (Fan activity -21:30, vidéo en boucle
-- -20:00, Intro -9:00, alignement sur la ligne bleue -4:45), numéros des textes du speaker (TEXT 1 à 12),
-- pauses : vidéo en boucle des sponsors à -8:00 (nouveau), 3e tiers : CHL Live Standings.
-- Colonnes Cube / Instructions / Lien : pas dans la capture, reprises de la 40 quand la ligne est la même.
-- Seul le MODÈLE change : un run of show de match déjà créé garde ses lignes (le supprimer puis le recréer).

do $modele$
declare m uuid;
begin
  select id into m from ros_modeles where nom = 'CHL Regular Season 26/27';
  if m is null then
    insert into ros_modeles (nom) values ('CHL Regular Season 26/27') returning id into m;
  end if;
  delete from ros_lignes where modele_id = m;

  insert into ros_lignes (modele_id, rang, est_section, important, decalage_s, quand, duree_s,
                          action, video, audio, speaker, instructions, lien)
  select m, v.rang, v.est_section, v.important, v.decalage_s, v.quand, v.duree_s,
         v.action, v.cube, v.audio, v.speaker, v.instructions, v.lien
  from (values
    (10, true, false, null::int, null::text, null::int, 'AVANT-MATCH', null::text, null::text, null::text, null::text, null::text),
    (20, false, false, null, 'dès l''ouverture', null, 'From Arena Opening until the specified content starts as outlined below, please use the CHL Key Visuals on Jumbotron and LED Boards according to the Jumbotron Guidelines Pages 7-11', 'CHL KEY VISUALS', 'CLUB DJ', null, null, 'https://chl-club-hub.com/brand?cat=16267'),
    (30, false, false, -3600, null, null, 'Lights on full strength', null, null, null, null, null),
    (40, false, false, -3600, null, 1200, 'Countdown to warm-up on clock', null, 'CLUB DJ', null, null, null),
    (50, false, false, -3000, null, null, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'VIDEO', 'VIDEO', 'From Club', 'Club sponsor video loop to be played AFTER CHL commercial video loop', 'Provided by Infront'),
    (60, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB CONTENT', 'CLUB CONTENT', null, 'after commercial video loop is finished (if applicable)', null),
    (70, false, false, -2520, null, 75, 'CHL Intro Video', 'VIDEO', 'VIDEO', null, null, 'https://chl-club-hub.com/brand?cat=16243'),
    (80, false, false, -2400, null, 1200, 'Countdown warm-up on clock; warm-up music played', 'LIVE FEED / KEY VISUALS', 'CLUB DJ', null, 'Warm-up duration: 20min', null),
    (90, false, false, -2400, null, 1200, 'Warm-up players', 'LIVE FEED / KEY VISUALS', 'CLUB DJ', null, null, null),
    (100, false, false, -1290, null, 90, 'CHL Fan activity - Intermission game (Match-it)', 'GRAPHIC', 'SPEAKER / CLUB DJ', 'TEXT 1', 'Please show the Match-it Call to Action graphic during which the speaker makes the announcement according to Speaker Text 1', 'https://chl-club-hub.com/brand?cat=56131'),
    (110, false, false, -1200, null, 1200, 'Countdown to Face-Off on clock', null, null, null, null, null),
    (120, false, false, -1200, null, null, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'VIDEO', 'VIDEO', null, 'Club sponsor video loop to be played AFTER CHL commercial video loop', 'Provided by Infront'),
    (130, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB CONTENT', 'SPEAKER / VIDEO', null, 'after commercial video loop is finished (if applicable)', null),
    (140, false, false, null, 'à la suite', 60, 'CHL club promotion video away team', 'VIDEO', 'VIDEO', 'TEXT 2', 'MANDATORY: To be announced by speaker --> introduction of away team; to be obtained from CHL Club Hub', 'https://chl-club-hub.com/brand?cat=16245'),
    (150, false, false, null, 'à la suite', null, 'Right after CHL club promotion video of away team. PA Speaker to announce roster of both teams while showing Player Cards on the Jumbotron', 'According Player Cards', 'SPEAKER / CLUB DJ', 'TEXT 3', 'Player cards of both teams to be obtained from CHL Club Hub. If Home team roster announcement is part of Club Intro Show, it can also be done then.', 'https://chl-club-hub.com/brand?cat=16229 (Choose Respective Club Folder)'),
    (160, false, false, null, 'à la suite', null, 'PA Speaker to announce TopScorer of both teams - Right after roster of both teams', 'CHL TOP SCORER GRAPHIC', 'SPEAKER', 'TEXT 4', 'Please show the respective graphic on the jumbotron (provided by CHL on Game Day); Speaker to announce Top Scorers according to Speaker Text 4', 'Provided by CHL on Game Day!'),
    (170, false, false, null, 'à la suite', 30, 'CHL on-ice rule innovations - Explainer video', 'VIDEO', 'VIDEO', null, null, 'https://chl-club-hub.com/brand?cat=56171'),
    (180, false, false, -540, null, 75, 'CHL Intro Video', 'VIDEO', 'VIDEO', null, null, 'https://chl-club-hub.com/brand?cat=16243'),
    (190, false, false, -465, null, null, 'Intro Home Club', 'CLUB CONTENT', 'CLUB CONTENT', null, 'Players must be on the blue line by -04:45: adjust the start of the Fan Activity (-21:30) if the intro is longer.', null),
    (200, false, false, -420, null, null, 'PA Speaker to announce Game Officials (approx. timing only)', 'LIVE FEED', 'SPEAKER', 'TEXT 5', 'If home team intro duration does not allow for proper intro of Game Officials at this stage, please do so between FO -2:00 and face-off', null),
    (210, false, false, -390, null, 105, 'Players depart on ice; intro home club (approx. timing only)', 'Club Intro', null, null, 'Timing of the intro to be adapted according to the duration of the intro show of the home team. No helmets!', null),
    (220, false, true, -285, null, null, 'Players to line up on blue lines', null, null, null, 'Timing is fix! All players to be lined up on their respective blue line at FO -4:45! No helmets!', null),
    (230, false, false, -285, null, 38, 'CHL anthem to be played via jumbotron/video sreens OR PA system.', 'VIDEO', 'SPEAKER / VIDEO', 'TEXT 6', 'Speaker to announce CHL Anthem according to Speaker Text 6', 'https://chl-club-hub.com/brand?cat=16286'),
    (240, false, false, -240, null, 60, 'National anthem of away team to be played out via jumbotron/video sreens OR PA system', 'VIDEO', 'SPEAKER / VIDEO', 'TEXT 7', 'Speaker to announce both National Anthems according to Speaker Text 7. After announcement both anthems to be played one after another.', 'https://chl-club-hub.com/brand?cat=16288'),
    (250, false, false, -180, null, 60, 'National anthem of home team to be played out via jumbotron/video sreens OR PA system', 'VIDEO', 'VIDEO', 'TEXT 7', null, null),
    (260, false, false, -120, null, null, 'Lights on full power (if lights need some time to be on full power: timing to be adapted so the lights are on full power at FO -2:00)', null, 'CLUB DJ', null, null, null),
    (270, false, false, -60, null, 10, 'Starting Six Graphic of Away Team followed by Home Team', 'GRAPHIC', 'SPEAKER', 'TEXT 8', 'PA Speaker to announce Starting Six with Starting Six graphic on video screen/jumbotron (to be obtained from CHL Club Hub); Teams to huddle around goalie --> Players NOT to line-up again', 'https://chl-club-hub.com/brand?cat=16273'),
    (280, false, false, -10, null, null, 'CHL Key Visual on jumbotron/video screens', 'GRAPHIC', 'CLUB DJ', null, 'Please see the CHL Jumbotron Guidelines Pages 7-8 for more information', 'https://chl-club-hub.com/brand?cat=16267'),
    (290, false, true, 0, null, null, 'Face-Off (1st Period)', null, null, null, null, null),

    (300, true, false, null, null, null, '1ER TIERS', null, null, null, null, null),
    (310, false, false, null, '+0:06:00', 5, '1ST POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (320, false, false, null, 'à la suite', 33, '1st power break: CHL Rules Explainer Video', 'CHL RULES EXPLAINER VIDEO', 'VIDEO', null, 'About 5 Seconds into the PB, please show the CHL Rules Explainer Video', 'https://chl-club-hub.com/brand?cat=56171'),
    (330, false, false, null, 'à la suite', 20, '1st power break: CHL Top Scorer Graphic', 'CHL TOP SCORER GRAPHIC', 'SPEAKER', 'TEXT 9', 'Please show the respective graphic on the jumbotron (provided by CHL on Game Day); Speaker to announce Top Scorers according to Speaker Text 9', 'Provided by CHL on Game Day!'),
    (340, false, false, null, '+0:12:00', 5, '2ND POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (350, false, false, null, 'à la suite', 40, '2nd power break: CHL Predictor Promo Video', 'CHL PREDICTOR PROMO', 'VIDEO', null, 'About 5 Seconds into the PB, please show the CHL Predictor Game promotion video', 'https://chl-club-hub.com/brand?cat=33005'),
    (360, false, false, null, 'à la suite', 26, '2nd power break: CHL TikTok Promo Video', 'CHL TIKTOK PROMO', 'VIDEO', null, 'After CHL Predictor Game promotion video, show the CHL TikTok promotion video', 'https://chl-club-hub.com/brand?cat=33937'),

    (370, true, false, null, null, null, '1ÈRE PAUSE', null, null, null, null, null),
    (380, false, false, null, '0:18:00', 10, 'CHL Intermission Video on jumbotron/video screens', 'INTERMISSION VIDEO', 'VIDEO', null, 'Please show the CHL Intermission Video', 'https://chl-club-hub.com/brand?cat=16267'),
    (390, false, false, null, 'à la suite', 90, 'CHL Fan activity - Intermission game (Match-it)', 'GRAPHIC', 'SPEAKER / CLUB DJ', 'TEXT 10', 'Please show the Match-it Call to Action graphic during which the speaker makes the announcement according to Speaker Text 10', 'https://chl-club-hub.com/brand?cat=56131'),
    (400, false, false, null, 'à la suite', 30, 'CHL on-ice rule innovations - Explainer video', 'CHL RULES EXPLAINER VIDEO', 'VIDEO', null, 'Please show the Rule Innovations Explainer Video', 'https://chl-club-hub.com/brand?cat=56171'),
    (410, false, false, null, '0:08:00', null, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'COMMERCIAL VIDEO LOOP', 'VIDEO', null, 'New at -8:00! Club sponsor video loop to be played AFTER CHL commercial video loop', 'Provided by Infront'),
    (420, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB SPONSORS', 'CLUB CONTENT', null, 'Max. 6 club sponsors/partners', null),
    (430, false, false, null, '0:03:00', 180, 'Arena to full-lights', null, 'CLUB DJ', null, 'Arena lights on full power for player entrance!', null),
    (440, false, false, null, '0:00:10', 10, 'CHL Key Visual on jumbotron/video screens', 'GRAPHIC', 'CLUB DJ', null, 'Please see the CHL Jumbotron Guidelines Pages 7-8 for more information', 'https://chl-club-hub.com/brand?cat=16267'),

    (450, true, false, null, null, null, '2E TIERS', null, null, null, null, null),
    (460, false, false, null, '+0:06:00', 5, '1ST POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (470, false, false, null, 'à la suite', 30, '1st power break: CHL Live Scores', 'CHL LIVE SCORES', 'URL', null, 'About 5 Seconds into the PB, please show the live scores. DO NOT FORGET TO UPDATE THE URL EVERY TIME BEFORE THE LIVE SCORES ARE SHOWN! Once on the URL, click anywhere on the screen to start the sound, which is in a loop.', 'https://www.chl-fan-challenge.com/live-scores'),
    (480, false, false, null, 'à la suite', 32, '1st power break: CHL Stats Video', 'CHL STATS VIDEO', 'VIDEO', null, 'Please show the CHL Stats Promotion Video', 'https://chl-club-hub.com/brand?cat=51954'),
    (490, false, false, null, '+0:12:00', 5, '2ND POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (500, false, false, null, 'à la suite', 30, '2nd power break: CHL Win Prediction Widget (click on your game)', 'CHL WIN PREDICTION WIDGET', 'SPEAKER', 'TEXT 11', 'About 5 Seconds into the PB, please show the win prediction graphic through the URL. DO NOT FORGET TO UPDATE THE URL EVERY TIME BEFORE THE WIN PREDICTION GRAPHIC IS SHOWN! Speaker to make the announcement according to Speaker Text 11.', 'https://chlstats.esports.cz/prediction/ (CLICK ON YOUR GAME)'),
    (510, false, false, null, 'à la suite', 30, '2nd power break: Warrior CHL Webshop', 'WARRIOR CHL WEBSHOP', 'Club DJ', null, 'Please show the CHL Warrior Webshop Video. The file has no sound: Club DJ to play some music while showing it.', 'https://chl-club-hub.com/brand?cat=48637'),

    (520, true, false, null, null, null, '2E PAUSE', null, null, null, null, null),
    (530, false, false, null, '0:18:00', 10, 'CHL Intermission Video on jumbotron/video screens', 'INTERMISSION VIDEO', 'VIDEO', null, 'Please show the CHL Intermission Video', 'https://chl-club-hub.com/brand?cat=16267'),
    (540, false, false, null, 'à la suite', 90, 'CHL Fan activity - Intermission game (Match-it)', 'GRAPHIC', 'SPEAKER', 'TEXT 12', 'Please show the Match-it Call to Action graphic during which the speaker makes the announcement according to Speaker Text 12', 'https://chl-club-hub.com/brand?cat=56131'),
    (550, false, false, null, 'à la suite', 30, 'CHL on-ice rule innovations - Explainer video', 'CHL RULES EXPLAINER VIDEO', 'VIDEO', null, 'Please show the Rule Innovations Explainer Video', 'https://chl-club-hub.com/brand?cat=56171'),
    (560, false, false, null, '0:08:00', null, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'COMMERCIAL VIDEO LOOP', 'VIDEO', null, 'New at -08:00! Club sponsor video loop to be played AFTER CHL commercial video loop', 'Provided by Infront'),
    (570, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB SPONSORS', 'CLUB CONTENT', null, 'Max. 6 club sponsors/partners', null),
    (580, false, false, null, '0:03:00', 180, 'Arena to full-lights', null, 'CLUB DJ', null, 'Arena lights on full power for player entrance!', null),
    (590, false, false, null, '0:00:10', 10, 'CHL Key Visual on jumbotron/video screens', 'GRAPHIC', 'CLUB DJ', null, 'Please see the CHL Jumbotron Guidelines Pages 7-8 for more information', 'https://chl-club-hub.com/brand?cat=16267'),

    (600, true, false, null, null, null, '3E TIERS', null, null, null, null, null),
    (610, false, false, null, '+0:06:00', 5, '1ST POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (620, false, false, null, 'à la suite', 40, '1st power break: CHL Predictor Promo', 'CHL PREDICTOR PROMO', 'VIDEO', null, 'About 5 Seconds into the PB, please show the CHL Predictor Game promotion video', 'https://chl-club-hub.com/brand?cat=33005'),
    (630, false, false, null, 'à la suite', 26, '1st power break: CHL TikTok Promo', 'CHL TIKTOK PROMO', 'VIDEO', null, 'After CHL Predictor Game promotion video, show the CHL TikTok promotion video', 'https://chl-club-hub.com/brand?cat=33937'),
    (640, false, false, null, '+0:12:00', 5, '2ND POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (650, false, false, null, 'à la suite', 45, '2nd power break: CHL Live Standings', 'CHL LIVE STANDINGS', 'CLUB DJ OR PB VIDEO CLIP', null, 'Please show the CHL live standings (link in the CHL rundown).', null),

    (660, true, false, null, null, null, 'FIN DU MATCH', null, null, null, null, null),
    (670, false, false, null, '+0:05:00', null, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'VIDEO', 'VIDEO', 'From Club', 'Club sponsor video loop to be played AFTER CHL commercial video loop', 'Provided by Infront'),
    (680, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB CONTENT', 'CLUB CONTENT', null, 'Max. 6 club sponsors/partners', null),

    (690, true, false, null, null, null, 'OVERTIME', null, null, null, null, null),
    (700, false, false, null, '0:00:00', 60, 'OT "NO RETURN" RULE', 'NO RETURN RULE GRAPHIC', 'CLUB DJ', null, 'If a game goes into overtime, please display the OT No Return Rule Graphic for 60 seconds during the short 70-second intermission between the end of regulation and the start of OT', 'https://chl-club-hub.com/brand?cat=29578'),
    (710, false, false, null, '0:01:00', 10, 'CHL Overtime Video', 'CHL OVERTIME VIDEO', 'VIDEO', null, 'Show the video 10 seconds before the overtime starts. Show the animated LED board file simultaneously with the Jumbotron File', 'https://chl-club-hub.com/brand?cat=16267')
  ) as v(rang, est_section, important, decalage_s, quand, duree_s, action, cube, audio, speaker, instructions, lien);
end $modele$;

select m.nom as "Modèle", count(l.id) as "Lignes"
from ros_modeles m left join ros_lignes l on l.modele_id = m.id
group by m.nom order by m.nom;


-- #####################################################################
-- 44_fichiers_travail.sql
-- #####################################################################
-- =====================================================================
-- 44 — Fichiers de travail de la Régie : PSD des LED et designs Canva des slides
-- À exécuter une fois dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Demandé par Léa (08.10.2026) : la Régie tient UN fichier PSD (calques) pour les bandes LED 3M et 6M, et un design
-- Canva par série de slides (Honorary, Golden…). Sur la fiche produit : le dernier PSD / le lien Canva, et la liste
-- de ce qui a changé depuis la dernière mise à jour (logos à ajouter, à enlever).
-- Une ligne = une mise à jour : « cle » = 'led' (PSD commun aux LED 3M et 6M) ou l'id du produit (slides).
-- Fichier (bucket assets, travail/<cle>/…) OU lien (OneDrive si le PSD dépasse 50 Mo, design Canva), ou rien
-- (« ✓ à jour » seulement : sert de point de départ à la liste des changements).

create table if not exists fichiers_travail (
  id             uuid primary key default gen_random_uuid(),
  cle            text not null,
  storage_path   text,
  nom            text,
  taille_octets  bigint,
  lien           text,
  note           text,
  fait_par       uuid references profiles (id) default auth.uid(),
  fait_le        timestamptz not null default now()
);
create index if not exists fichiers_travail_cle on fichiers_travail (cle, fait_le desc);

alter table fichiers_travail enable row level security;
drop policy if exists fichiers_travail_lecture on fichiers_travail;
drop policy if exists fichiers_travail_ajout on fichiers_travail;
drop policy if exists fichiers_travail_suppr on fichiers_travail;
create policy fichiers_travail_lecture on fichiers_travail for select to authenticated using (est_membre());
create policy fichiers_travail_ajout on fichiers_travail for insert to authenticated with check (a_role('regie', 'admin'));
create policy fichiers_travail_suppr on fichiers_travail for delete to authenticated using (a_role('regie', 'admin'));

select 'Migration 44 OK : fichiers de travail (PSD des LED, Canva des slides)' as "Résultat";


-- #####################################################################
-- 45_fusionner_sponsors.sql
-- #####################################################################
-- =====================================================================
-- 45 — Fusionner deux sponsors (doublon) : Verbier → Téléverbier
-- À exécuter dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois (s'il n'y a plus de « Verbier », la fusion ne fait rien).
-- =====================================================================
-- Demandé par Léa (09.10.2026) : « Televerbier » et « Verbier » sont le même sponsor.
-- fusionner_sponsors(garder, absorbe) : tout ce qui appartient au sponsor absorbé passe au sponsor gardé
-- (contrats → diffusions, demandes, documents du dossier, « remplace »), son nom et ses alias deviennent des alias
-- du sponsor gardé (la recherche et les prochaines demandes « Verbier » retrouvent Téléverbier), puis il est supprimé.
-- Réutilisable pour d'autres doublons : select fusionner_sponsors('<id à garder>', '<id à absorber>');

create or replace function fusionner_sponsors(p_garder uuid, p_absorbe uuid)
returns text
language plpgsql
set search_path = public
as $$
declare
  g sponsors;
  a sponsors;
begin
  if auth.uid() is not null and not a_role('regie', 'admin') then
    raise exception 'Seules la Régie et l''admin peuvent fusionner des sponsors';
  end if;
  if p_garder = p_absorbe then raise exception 'Deux sponsors différents sont nécessaires'; end if;
  select * into g from sponsors where id = p_garder;
  select * into a from sponsors where id = p_absorbe;
  if g.id is null or a.id is null then raise exception 'Sponsor introuvable'; end if;

  update contrats set sponsor_id = g.id where sponsor_id = a.id;
  update demandes set sponsor_id = g.id where sponsor_id = a.id;
  update documents_sponsors set sponsor_id = g.id where sponsor_id = a.id;
  update sponsors set remplace_sponsor_id = g.id where remplace_sponsor_id = a.id;
  update sponsors set
    alias   = (select coalesce(array_agg(distinct x), '{}') from unnest(g.alias || a.alias || a.nom) x
               where lower(x) <> lower(g.nom)),
    notes   = nullif(concat_ws(E'\n', g.notes, a.notes), ''),
    email   = coalesce(g.email, a.email),
    telephone = coalesce(g.telephone, a.telephone),
    contact_nom = coalesce(g.contact_nom, a.contact_nom)
  where id = g.id;
  delete from sponsors where id = a.id;
  return format('« %s » fusionné dans « %s »', a.nom, g.nom);
end $$;

-- Verbier → Téléverbier (noms cherchés sans tenir compte des accents ni des majuscules)
do $fusion$
declare
  v_garder  uuid;
  v_absorbe uuid;
  n int;
begin
  select count(*), min(id::text)::uuid into n, v_garder from sponsors
  where translate(lower(nom), 'éèê', 'eee') in ('televerbier', 'tele verbier', 'tele-verbier', 'televerbier sa');
  if n = 0 then return; end if;          -- base de test : pas de Téléverbier, rien à fusionner
  if n > 1 then raise exception 'Téléverbier : % sponsors trouvés au lieu de 1 — dites-le à Claude', n; end if;

  select id into v_absorbe from sponsors where lower(trim(nom)) = 'verbier';
  if v_absorbe is not null then
    perform fusionner_sponsors(v_garder, v_absorbe);
  end if;
  -- demandes pas encore traitées où « Verbier » a été tapé comme nouveau sponsor
  update demandes set sponsor_id = v_garder
  where sponsor_id is null and lower(trim(sponsor_nom_saisi)) = 'verbier';
end $fusion$;

select nom as "Sponsor", array_to_string(alias, ', ') as "Aussi appelé",
       (select count(*) from contrats c join lignes_vendues l on l.contrat_id = c.id
        where c.sponsor_id = s.id and l.statut not in ('annule', 'termine')) as "Diffusions"
from sponsors s
where translate(lower(nom), 'éèê', 'eee') like '%verbier%';


-- #####################################################################
-- 46_recherche_sans_accents.sql
-- #####################################################################
-- =====================================================================
-- 46 — Recherche de sponsors sans tenir compte des accents
-- À exécuter une fois dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Signalé par Léa (09.10.2026) : « televerbier » ne trouvait pas « Téléverbier ». rechercher_sponsors (demande,
-- « est aussi sur » de la fiche produit, sponsors proches au traitement) compare maintenant les noms sans accents
-- ni majuscules (noms et autres noms / alias).

create or replace function sans_accent(t text)
returns text
language sql immutable
as $$
  select lower(translate(coalesce(t, ''),
    'àâäáãåçéèêëíìîïñóòôöõúùûüýÿÀÂÄÁÃÅÇÉÈÊËÍÌÎÏÑÓÒÔÖÕÚÙÛÜÝœŒæÆ''’',
    'aaaaaaceeeeiiiinooooouuuuyyAAAAAACEEEEIIIINOOOOOUUUUYoOaA  '))
$$;

create or replace function rechercher_sponsors(q text, nb int default 10)
returns table (id uuid, nom text, score real)
language sql stable
set search_path = public
as $$
  with r as (select sans_accent(trim(q)) as q)
  select s.id, s.nom,
         greatest(similarity(sans_accent(s.nom), r.q),
                  coalesce((select max(similarity(sans_accent(a), r.q)) from unnest(s.alias) a), 0)) as score
  from sponsors s, r
  where sans_accent(s.nom) like '%' || r.q || '%'
     or sans_accent(s.nom) % r.q
     or exists (select 1 from unnest(s.alias) a where sans_accent(a) like '%' || r.q || '%' or sans_accent(a) % r.q)
  order by score desc, s.nom
  limit nb
$$;

select nom as "Recherche « televerbier »" from rechercher_sponsors('televerbier', 5);


-- #####################################################################
-- 47_fritennis.sql
-- #####################################################################
-- =====================================================================
-- 47 — Fritennis = Restaurant l'Agy (Pub pause tiers jusqu'au 27.10.2026)
-- À exécuter dans Supabase > SQL Editor, sur la VRAIE base (sur la base de test, rien ne se passe), APRÈS la 45.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Airtable avait deux noms : « Fritennis » (Emplacement au match, Pub pause tiers, remarque « Restaurant Agy c'est
-- pareil ») et « Restaurant l'Agy » (feuille Pub pause tiers, 11 s, avec son, sans anneau). L'import en a fait
-- deux sponsors. Léa (09.10.2026) : c'est le même, nommé « Fritennis (Restaurant l'Agy) » ; contrat attendu, mais
-- d'après ce qu'elle voit : diffusion UNIQUEMENT jusqu'au 27 octobre compris.
--   1. Restaurant l'Agy fusionné dans Fritennis, renommé « Fritennis (Restaurant l'Agy) » (anciens noms = autres noms) ;
--   2. sa diffusion à la saison dans la Pub pause tiers s'arrête après le 27.10.2026 (date_fin, + anneau couplé) ;
--   3. ses diffusions au match de janvier : 11 s, avec son (feuille Pub pause tiers), mais décochées « À l'écran »
--      (raison : en attente du contrat) — rien n'est effacé, il suffit de recocher si le contrat les prévoit ;
--   4. tâche « Pour ce soir » au premier match après le 27.10 : l'enlever de Colosseo (un changement à la saison
--      n'apparaît pas dans « À changer dans Colosseo »). « Centre Tennis Agy » (slides Honorary) : pas touché.

do $fritennis$
declare
  v_f     uuid;
  v_a     uuid;
  v_pause uuid;
  v_match uuid;
begin
  select id into v_f from sponsors where lower(trim(nom)) in ('fritennis', 'fritennis (restaurant l''agy)');
  select id into v_a from sponsors where nom ilike 'restaurant%agy%';
  if v_f is null and v_a is null then return; end if;             -- base de test
  if v_f is null then
    v_f := v_a;
  elsif v_a is not null then
    perform fusionner_sponsors(v_f, v_a);
  end if;
  -- nom choisi par Léa ; l'ancien nom reste un « autre nom » pour la recherche
  update sponsors set alias = (select coalesce(array_agg(distinct x), '{}') from unnest(alias || nom) x
                               where x <> 'Fritennis (Restaurant l''Agy)'),
                      nom = 'Fritennis (Restaurant l''Agy)'
  where id = v_f and nom <> 'Fritennis (Restaurant l''Agy)';

  select id into v_pause from produits where nom = 'Pub pause tiers';

  -- 2. à la saison : jusqu'au 27.10 (la ligne et son anneau couplé)
  update lignes_vendues l set date_fin = date '2026-10-27'
  from contrats c
  where c.id = l.contrat_id and c.sponsor_id = v_f and l.type_vente = 'saison'
    and l.statut not in ('annule', 'termine')
    and (l.produit_id = v_pause
         or l.id in (select ligne_couplee_id from lignes_vendues where produit_id = v_pause and ligne_couplee_id is not null));

  -- 3. au match : durée et son de la feuille Pub pause tiers ; après le 27.10 : pas à l'écran (en attente du contrat)
  update lignes_vendues l set duree_s = coalesce(l.duree_s, 11), avec_son = true
  from contrats c
  where c.id = l.contrat_id and c.sponsor_id = v_f and l.produit_id = v_pause and l.type_vente = 'match'
    and l.statut not in ('annule', 'termine');
  update lignes_vendues l set validee = false, suspendue = false,
         motif_suspension = 'Diffusion jusqu''au 27.10 : en attente du contrat (recocher si le contrat prévoit ces matchs)'
  from contrats c
  where c.id = l.contrat_id and c.sponsor_id = v_f and l.produit_id = v_pause and l.type_vente = 'match'
    and l.statut not in ('annule', 'termine') and l.validee
    and not exists (select 1 from lignes_matchs lm join matchs m on m.id = lm.match_id
                    where lm.ligne_id = l.id and (m.date_heure at time zone 'Europe/Zurich')::date <= date '2026-10-27'
                      and m.date_heure >= now());

  -- 4. tâche au premier match de saison après le 27.10
  select id into v_match from matchs
  where (date_heure at time zone 'Europe/Zurich')::date > date '2026-10-27' and type = 'saison'
  order by date_heure limit 1;
  if v_match is not null and to_regclass('public.notes_match') is not null
     and not exists (select 1 from notes_match where match_id = v_match and texte like 'Enlever Fritennis%') then
    insert into notes_match (match_id, type, texte)
    values (v_match, 'tache', 'Enlever Fritennis (Restaurant l''Agy) de la Pub pause tiers dans Colosseo : fini le 27.10 (vérifier le contrat)');
  end if;
end $fritennis$;

select s.nom as "Sponsor", array_to_string(s.alias, ', ') as "Aussi appelé", p.nom as "Produit",
       l.type_vente as "Quand", l.date_fin as "Jusqu'au", l.duree_s as "Durée (s)", l.avec_son as "Son",
       l.validee as "À l'écran"
from sponsors s
join contrats c on c.sponsor_id = s.id
join lignes_vendues l on l.contrat_id = c.id and l.statut not in ('annule', 'termine')
join produits p on p.id = l.produit_id
where s.nom ilike 'fritennis%'
order by p.nom, l.type_vente;


-- #####################################################################
-- 48_fritennis_au_match.sql
-- #####################################################################
-- =====================================================================
-- 48 — Fritennis (Restaurant l'Agy) : Pub pause tiers « au match », chaque match jusqu'au 27.10.2026 compris
-- À exécuter dans Supabase > SQL Editor, sur la VRAIE base, APRÈS la 47 (sur la base de test, rien ne se passe).
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (09.10.2026) : Fritennis n'est PAS « toute la saison » dans la Pub pause tiers ; il passe à chaque match
-- jusqu'au 27 octobre compris (contrat attendu). L'import l'avait mis « à la saison » (ligne « Restaurant l'Agy »).
--   1. sa diffusion « à la saison » devient « au match », rattachée à chaque match de saison jusqu'au 27.10 compris
--      (matchs passés compris : historique cohérent) → visible dans « Par match », et Match du jour affiche tout seul
--      « ➖ Enlever » au premier match après le 27.10 ;
--   2. sa diffusion « au match » de janvier (en attente du contrat, migration 47) ne garde que ses matchs après le
--      27.10 (les 29.09 et 03.10 sont maintenant sur la ligne ci-dessus) ;
--   3. la tâche « Enlever Fritennis… » ajoutée par la 47 est retirée (Match du jour le fait maintenant).

do $fritennis$
declare
  v_f     uuid;
  v_pause uuid;
  l       record;
begin
  select id into v_f from sponsors where nom ilike 'fritennis%' order by length(nom) desc limit 1;
  if v_f is null then return; end if;                              -- base de test
  select id into v_pause from produits where nom = 'Pub pause tiers';

  -- 1. « à la saison » → « au match », chaque match de saison jusqu'au 27.10 compris (+ son anneau s'il en a un)
  for l in
    select lv.id, lv.ligne_couplee_id from lignes_vendues lv join contrats c on c.id = lv.contrat_id
    where c.sponsor_id = v_f and lv.produit_id = v_pause and lv.type_vente = 'saison'
      and lv.statut not in ('annule', 'termine')
  loop
    update lignes_vendues set type_vente = 'match', date_fin = null
    where id in (l.id, l.ligne_couplee_id);
    insert into lignes_matchs (ligne_id, match_id)
    select x.ligne, m.id
    from matchs m
    cross join (select l.id as ligne union all select l.ligne_couplee_id where l.ligne_couplee_id is not null) x
    join saisons s on s.id = m.saison_id and s.active
    where m.type = 'saison' and (m.date_heure at time zone 'Europe/Zurich')::date <= date '2026-10-27'
    on conflict do nothing;
  end loop;

  -- 2. la ligne « au match » de janvier ne garde que ses matchs après le 27.10
  delete from lignes_matchs lm
  using lignes_vendues lv, contrats c, matchs m
  where lm.ligne_id = lv.id and c.id = lv.contrat_id and m.id = lm.match_id
    and c.sponsor_id = v_f and lv.produit_id = v_pause and lv.type_vente = 'match'
    and lv.validee = false                                           -- celle « en attente du contrat » (47)
    and (m.date_heure at time zone 'Europe/Zurich')::date <= date '2026-10-27';

  -- 3. tâche manuelle de la 47 : plus utile
  if to_regclass('public.notes_match') is not null then
    delete from notes_match where texte like 'Enlever Fritennis%' and not fait;
  end if;
end $fritennis$;

select p.nom as "Produit", l.type_vente as "Quand", l.validee as "À l'écran", l.duree_s as "Durée (s)", l.avec_son as "Son",
       count(m.id) as "Matchs",
       string_agg(to_char(m.date_heure at time zone 'Europe/Zurich', 'DD.MM'), ', ' order by m.date_heure) as "Dates"
from sponsors s
join contrats c on c.sponsor_id = s.id
join lignes_vendues l on l.contrat_id = c.id and l.statut not in ('annule', 'termine')
join produits p on p.id = l.produit_id
left join lignes_matchs lm on lm.ligne_id = l.id
left join matchs m on m.id = lm.match_id
where s.nom ilike 'fritennis%'
group by p.nom, l.id, l.type_vente, l.validee, l.duree_s, l.avec_son
order by l.validee desc;


-- #####################################################################
-- 49_un_match_sur_deux.sql
-- #####################################################################
-- =====================================================================
-- 49 — « Un match sur deux » réglable par la Régie : présence (Villars) et langue FR / DE (la Mobilière)
-- À exécuter une fois dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (09.10.2026) : Villars doit passer un match sur deux (pas au prochain match) ; la Mobilière change de langue
-- un match sur deux (VF au prochain match). Dans Airtable, c'était écrit en remarque : l'import ne l'a pas compris.
--   1. lignes_vendues.un_match_sur_depart = 1er match où une diffusion « un match sur N » passe. matchs_de_ligne
--      compte alors les matchs de SAISON à partir de là (les matchs CHL / amicaux ne décalent rien). Sans départ :
--      ancienne règle (numéro du match).
--   2. RPC un_match_sur_deux(ligne, actif, passe_au_prochain) : règle la présence un match sur deux (+ anneau couplé).
--   3. RPC langue_un_match_sur_deux(ligne, cible, versions, premiere) : la vidéo ou l'anneau LED alterne ses versions
--      (noms des visuels dans Colosseo) ; Match du jour affiche alors « 🔁 Activer DE · désactiver FR ».

-- 1. Colonne + matchs couverts --------------------------------------------------
alter table lignes_vendues add column if not exists un_match_sur_depart uuid references matchs (id) on delete set null;

create or replace function matchs_de_ligne(p_ligne uuid)
returns table (match_id uuid)
language sql stable
set search_path = public
as $$
  with l as (
    select lv.*, c.saison_debut_id, c.saison_fin_id
    from lignes_vendues lv join contrats c on c.id = lv.contrat_id
    where lv.id = p_ligne
  ),
  bornes as (
    select l.*, sd.debut as contrat_debut, sf.fin as contrat_fin,
           (select count(*) from matchs x where x.type = 'saison'
              and x.date_heure < (select date_heure from matchs where id = l.un_match_sur_depart)) as rang_depart
    from l
    join saisons sd on sd.id = l.saison_debut_id
    join saisons sf on sf.id = l.saison_fin_id
  )
  -- vente par match : les matchs cochés
  select lm.match_id
  from bornes b join lignes_matchs lm on lm.ligne_id = b.id
  where b.type_vente = 'match'
  union
  -- vente à la saison : tous les matchs à domicile de la période
  select m.id
  from bornes b
  join matchs m on m.date_heure::date between b.contrat_debut and b.contrat_fin
  where b.type_vente = 'saison'
    and (m.type = 'saison' or (m.type = 'playoffs' and b.inclut_playoffs))
    and (b.date_debut is null or m.date_heure::date >= b.date_debut)
    and (b.date_fin   is null or m.date_heure::date <= b.date_fin)
    and (b.un_match_sur <= 1
         or (b.un_match_sur_depart is null and ((m.numero - 1) % b.un_match_sur) = 0)
         or (b.un_match_sur_depart is not null
             and ((((select count(*) from matchs x where x.type = 'saison' and x.date_heure < m.date_heure)
                    - b.rang_depart) % b.un_match_sur) + b.un_match_sur) % b.un_match_sur = 0))
$$;

drop trigger if exists lignes_passages on lignes_vendues;
create trigger lignes_passages after insert or update of
  statut, type_vente, inclut_playoffs, date_debut, date_fin, un_match_sur, regle_rotation, contrat_id,
  validee, suspendue, ordre_variantes, alternance_depart, un_match_sur_depart
  on lignes_vendues for each row execute function tg_ligne_passages();

-- 2. Présence un match sur deux -----------------------------------------------------
create or replace function un_match_sur_deux(p_ligne uuid, p_actif boolean, p_passe_au_prochain boolean default true)
returns text
language plpgsql
set search_path = public
as $$
declare
  l       lignes_vendues;
  v_dep   uuid;
begin
  if not a_role('regie', 'admin') then raise exception 'Seule la Régie peut changer la fréquence d''une diffusion'; end if;
  select * into l from lignes_vendues where id = p_ligne;
  if not found then raise exception 'Diffusion introuvable'; end if;
  if l.type_vente <> 'saison' then
    raise exception 'Diffusion vendue pour certains matchs : cochez / décochez plutôt ses matchs';
  end if;
  if p_actif then
    -- 1er match où elle passe : le prochain match de saison, ou celui d'après
    select id into v_dep from matchs
    where type = 'saison' and date_heure >= date_trunc('day', now())
    order by date_heure offset case when p_passe_au_prochain then 0 else 1 end limit 1;
    if v_dep is null then raise exception 'Plus de match de saison au calendrier'; end if;
  end if;
  update lignes_vendues set un_match_sur = case when p_actif then 2 else 1 end,
                            un_match_sur_depart = case when p_actif then v_dep end
  where id = p_ligne or id = l.ligne_couplee_id;
  return case when not p_actif then 'Passe de nouveau à chaque match'
              when p_passe_au_prochain then 'Un match sur deux : passe au prochain match'
              else 'Un match sur deux : ne passe pas au prochain match' end;
end $$;

-- 3. Langue un match sur deux (versions déjà dans Colosseo) ------------------------
-- p_cible = 'video' (la diffusion) | 'anneau' (son anneau LED couplé)
-- p_versions = [{ "variante": "FR", "nom": "La Mobilière VF" }, { "variante": "DE", "nom": "La Mobilière DE" }] ;
-- null ou [] = arrêter l'alternance. p_premiere = version du prochain match.
create or replace function langue_un_match_sur_deux(p_ligne uuid, p_cible text, p_versions jsonb, p_premiere text)
returns text
language plpgsql
set search_path = public
as $$
declare
  l       lignes_vendues;
  v_cible uuid;
  v       jsonb;
  v_asset uuid;
  v_ordre text[];
begin
  if not a_role('regie', 'admin') then raise exception 'Seule la Régie peut régler les versions d''une diffusion'; end if;
  select * into l from lignes_vendues where id = p_ligne;
  if not found then raise exception 'Diffusion introuvable'; end if;
  v_cible := case when p_cible = 'anneau' then l.ligne_couplee_id else p_ligne end;
  if v_cible is null then raise exception 'Cette diffusion n''a pas d''anneau LED'; end if;

  if p_versions is null or jsonb_array_length(p_versions) < 2 then
    update lignes_vendues set regle_rotation = 'unique', ordre_variantes = null, alternance_depart = null where id = v_cible;
    return 'Plus d''alternance de langue';
  end if;

  for v in select * from jsonb_array_elements(p_versions) loop
    if coalesce(trim(v->>'variante'), '') = '' or coalesce(trim(v->>'nom'), '') = '' then
      raise exception 'Chaque version a besoin d''une langue et d''un nom';
    end if;
    -- visuel déjà connu sous ce nom : il reçoit la langue ; sinon on le crée (sans fichier, comme l'import)
    select id into v_asset from assets
    where ligne_id = v_cible and lower(trim(nom_visuel)) = lower(trim(v->>'nom')) and statut in ('valide', 'archive')
    order by (statut = 'valide') desc, version desc limit 1;
    if v_asset is null then
      insert into assets (ligne_id, nom_visuel, variante) values (v_cible, trim(v->>'nom'), upper(trim(v->>'variante')))
      returning id into v_asset;
    else
      update assets set variante = upper(trim(v->>'variante')) where id = v_asset;
    end if;
    update assets set statut = 'valide' where id = v_asset and statut <> 'valide';
  end loop;

  select array_agg(x order by (x = upper(trim(p_premiere))) desc, n)
  into v_ordre
  from (select upper(trim(e->>'variante')) as x, n from jsonb_array_elements(p_versions) with ordinality t(e, n)) s;

  update lignes_vendues set
    regle_rotation = 'alterner', ordre_variantes = v_ordre,
    alternance_depart = (select x.match_id from matchs_de_ligne(v_cible) x join matchs m on m.id = x.match_id
                         where m.date_heure >= date_trunc('day', now()) order by m.date_heure limit 1)
  where id = v_cible;
  return format('Un match sur deux : %s au prochain match', v_ordre[1]);
end $$;

select 'Migration 49 OK : un match sur deux (présence et langue) réglable par la Régie' as "Résultat";


-- #####################################################################
-- 50_langue_prochain_match.sql
-- #####################################################################
-- =====================================================================
-- 50 — Langue du prochain match (un match sur deux) : la Régie la choisit directement
-- À exécuter une fois dans Supabase > SQL Editor, APRÈS la 49, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (09.10.2026) : la Mobilière était annoncée en allemand au prochain match alors que c'est la VF, sans moyen
-- de corriger. langue_au_prochain_match(ligne, langue) : la langue donnée passe au prochain match de la diffusion,
-- puis les autres à tour de rôle (ordre_variantes réordonné, alternance_depart = prochain match).

create or replace function langue_au_prochain_match(p_ligne uuid, p_variante text)
returns text
language plpgsql
set search_path = public
as $$
declare
  l       lignes_vendues;
  v_ordre text[];
  v_prochain uuid;
begin
  if not a_role('regie', 'admin') then raise exception 'Seule la Régie peut changer la langue d''une diffusion'; end if;
  select * into l from lignes_vendues where id = p_ligne;
  if not found then raise exception 'Diffusion introuvable'; end if;
  if l.regle_rotation <> 'alterner' or coalesce(array_length(l.ordre_variantes, 1), 0) < 2 then
    raise exception 'Cette diffusion ne change pas de langue un match sur deux';
  end if;
  if not upper(trim(p_variante)) = any (l.ordre_variantes) then
    raise exception 'Langue inconnue pour cette diffusion : %', p_variante;
  end if;

  -- même cycle, en commençant par la langue choisie
  select array_agg(l.ordre_variantes[1 + ((i - 1 + array_position(l.ordre_variantes, upper(trim(p_variante))) - 1)
                                          % array_length(l.ordre_variantes, 1))] order by i)
  into v_ordre
  from generate_series(1, array_length(l.ordre_variantes, 1)) i;

  select x.match_id into v_prochain
  from matchs_de_ligne(p_ligne) x join matchs m on m.id = x.match_id
  where m.date_heure >= date_trunc('day', now()) order by m.date_heure limit 1;

  update lignes_vendues set ordre_variantes = v_ordre, alternance_depart = v_prochain where id = p_ligne;
  return format('%s au prochain match, puis un match sur deux', v_ordre[1]);
end $$;

select 'Migration 50 OK : langue du prochain match réglable' as "Résultat";


-- #####################################################################
-- 51_animation_pour_le_match.sql
-- #####################################################################
-- =====================================================================
-- 51 — « Pour ce soir » ouvert au rôle animation (Stéphane) dans Match du jour
-- À exécuter une fois dans Supabase > SQL Editor, APRÈS la 41, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (13.10.2026) : Stéphane (animation) glisse souvent des choses pour les matchs, dont les visuels des
-- anniversaires (images et vidéos, 3-4 au plus, à tout moment). Il les met directement dans « Pour ce soir » de
-- Match du jour (il ne voit que ce bloc) : il voit toutes les infos / tâches du match, en ajoute (avec fichiers),
-- supprime les siennes tant qu'elles ne sont pas faites. La Régie et l'admin gardent tout (voir, ajouter, cocher,
-- supprimer) : leurs droits ne changent pas.

drop policy if exists notes_match_animation_lecture on notes_match;
drop policy if exists notes_match_animation_ajout on notes_match;
drop policy if exists notes_match_animation_maj on notes_match;
drop policy if exists notes_match_animation_suppr on notes_match;
create policy notes_match_animation_lecture on notes_match for select to authenticated
  using (mon_role()::text = 'animation');
create policy notes_match_animation_ajout on notes_match for insert to authenticated
  with check (mon_role()::text = 'animation' and cree_par = auth.uid() and not fait);
create policy notes_match_animation_maj on notes_match for update to authenticated          -- rattacher ses fichiers
  using (mon_role()::text = 'animation' and cree_par = auth.uid() and not fait)
  with check (mon_role()::text = 'animation' and cree_par = auth.uid() and not fait);
create policy notes_match_animation_suppr on notes_match for delete to authenticated
  using (mon_role()::text = 'animation' and cree_par = auth.uid() and not fait);

-- fichiers des notes (bucket assets, notes/…) : il les télécharge tous, dépose et supprime les siens
drop policy if exists assets_notes_animation_depot on storage.objects;
drop policy if exists assets_notes_animation_lecture on storage.objects;
drop policy if exists assets_notes_animation_suppr on storage.objects;
create policy assets_notes_animation_depot on storage.objects for insert to authenticated
  with check (bucket_id = 'assets' and name like 'notes/%' and mon_role()::text = 'animation');
create policy assets_notes_animation_lecture on storage.objects for select to authenticated
  using (bucket_id = 'assets' and name like 'notes/%' and mon_role()::text = 'animation');
create policy assets_notes_animation_suppr on storage.objects for delete to authenticated
  using (bucket_id = 'assets' and name like 'notes/%' and mon_role()::text = 'animation' and owner = auth.uid());

select 'Migration 51 OK : « Pour ce soir » ouvert au rôle animation' as "Résultat";


-- #####################################################################
-- 52_matchs_ladies.sql
-- #####################################################################
-- =====================================================================
-- 52 — Matchs Ladies : type de match « Ladies » + modèle de run of show « Ladies 26/27 »
-- À exécuter une fois dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois (le modèle est remplacé à chaque fois).
-- =====================================================================
-- Léa (13.10.2026) : la Régie fait aussi les matchs Ladies ; on n'y change aucun visuel, il faut surtout le run of show.
-- Menu Jour de match → « Ladies » : Match du jour (Ladies) = le match + « Pour ce soir » ; Run of show (Ladies).
-- Les matchs Ladies n'apparaissent JAMAIS dans le Match du jour NL / CHL (ni Par match, demandes, fiches produit) ;
-- aucune diffusion à la saison n'y passe (matchs_de_ligne ne prend que « saison » / playoffs ; tg_match_passages ne
-- recalcule rien pour un type autre que saison / playoffs, comme la CHL).
-- Modèle transcrit de la capture du « Rundown - 2026/27 Ladies - HC Fribourg Gottéron SA » (face-off 14:45, 38 éléments).

alter type type_match add value if not exists 'ladies';

do $modele$
declare m uuid;
begin
  select id into m from ros_modeles where nom = 'Ladies 26/27';
  if m is null then insert into ros_modeles (nom) values ('Ladies 26/27') returning id into m; end if;
  delete from ros_lignes where modele_id = m;

  insert into ros_lignes (modele_id, rang, est_section, important, decalage_s, quand, duree_s,
                          action, video, light, audio, speaker, instructions)
  select m, v.rang, v.est_section, v.important, v.decalage_s, v.quand, v.duree_s,
         v.action, v.cube, v.light, v.audio, v.speaker, v.instructions
  from (values
    (10, true, false, null::int, null::text, null::int, 'AVANT-MATCH', null::text, null::text, null::text, null::text, null::text),
    (20, false, false, -5400, null, 3900, 'Ouverture des portes de la patinoire', 'SCOREBOARD MATCH LADIES', 'GLACE FULL / GRADIN ON', 'DJ', null, null),
    (30, false, false, -2400, null, 20, 'Début du Warm-Up', 'WARM-UP LADIES', null, 'DJ', null, null),
    (40, false, false, null, 'à la suite', null, 'Warm-Up', 'PUB LADIES (SCOREBOARD)', null, 'DJ', null, null),
    (50, false, false, -1200, null, null, 'Présentation du Match du Jour (timing approx.)', 'LOGO', 'PAUSE', 'SPEAKER', null, null),
    (60, false, false, null, 'à la suite', null, 'Logo', 'LOGO', null, 'DJ', 'TEXTE', null),
    (70, false, false, -780, null, 14, 'Vidéo BCF Pregame', 'BCF PREGAME', null, 'VIDEO', null, null),
    (80, false, false, null, 'à la suite', 10, 'Vidéo Roster / ByTheWay', 'ROSTER LADIES', null, 'SPEAKER', 'TEXTE', null),
    (90, false, false, null, 'à la suite', 90, 'Présentation des Joueuses HCFG (timing approx.)', 'PRÉSENTATION ÉQUIPE LADIES', null, 'SPEAKER', 'TEXTE', 'Présentation du Roster HCFG Ladies avec les visuels présentation des joueuses'),
    (100, false, false, null, 'à la suite', null, 'Attente Début du Show Avant-Match', 'LOGO', 'GRADIN OFF', 'DJ', null, null),
    (110, false, false, -565, null, 210, 'Début du Show Avant-Match', 'SHOW AVANT MATCH 26-27 LADIES', null, 'VIDEO', null, null),
    (120, false, false, null, 'à la suite', null, 'Attente Entrée des Joueuses', 'ÉTINCELLES SHOW AVANT MATCH LADIES', null, 'DJ', null, 'Lancement d''une musique d''attente avant l''entrée des joueuses si elles ne sont pas prêtes'),
    (130, false, false, -360, null, null, 'Entrée des Joueuses (timing approx.)', 'SON ENTREE', 'ENTREE BANC', 'SON COLOSSEO', 'TEXTE', 'Annonce « Bienvenue aux Ladies » par Speaker'),
    (140, false, false, -300, null, null, 'Fin Entrée des Joueuses / Début Top Scorer (timing approx.)', 'TOPSCORER LADIES', 'ENTREE BANC', 'DJ / POSTFINANCE', 'TEXTE', 'Début de présentation des PostFinance TopScorer'),
    (150, false, false, null, 'à la suite', null, 'Stop Son Entrée', 'STOP SON', null, null, null, 'Couper le Son Entrée une fois que le son PostFinance Top Scorer est lancé par DJ'),
    (160, false, false, null, 'à la suite', null, 'Attente Début du Match', 'PUB LADIES (SCOREBOARD)', null, 'DJ', null, null),
    (170, false, true, 0, null, null, 'Face-Off (Début 1er Tiers)', 'PUB LADIES (SCOREBOARD)', 'GRADIN OFF', null, null, null),

    (180, true, false, null, null, null, '1ER TIERS', null, null, null, null, null),
    (190, false, false, null, '0:01:00', 15, 'Dernière Minute', 'DERNIERE MINUTES LADIES', null, 'SPEAKER', 'TEXTE', 'Durant le match'),

    (200, true, false, null, null, null, '1ÈRE PAUSE', null, null, null, null, null),
    (210, false, false, null, '0:18:00', 900, 'Début de la pause', 'PUB LADIES (SCOREBOARD)', 'PAUSE / GRADIN ON', 'DJ', null, 'Allumer les lumières en mode pause lorsque toutes les joueuses sont sorties'),
    (220, false, false, null, '0:03:00', null, 'Allumage de la Glace', null, 'PAUSE', 'DJ', null, null),
    (230, false, false, null, '0:01:30', null, 'Reprise du Match (timing approx.)', 'REPRISE DE MATCH LADIES', null, 'DJ', null, null),
    (240, false, true, null, '0:00:00', null, 'Face-Off (Début 2ème Tiers)', 'PUB LADIES (SCOREBOARD)', 'GRADIN OFF', null, null, null),

    (250, true, false, null, null, null, '2E TIERS', null, null, null, null, null),
    (260, false, false, null, '0:01:00', 15, 'Dernière Minute', 'DERNIERE MINUTES LADIES', null, 'SPEAKER', 'TEXTE', 'Durant le match'),

    (270, true, false, null, null, null, '2E PAUSE', null, null, null, null, null),
    (280, false, false, null, '0:18:00', 900, 'Début de la pause', 'PUB LADIES (SCOREBOARD)', 'PAUSE / GRADIN ON', 'DJ', null, 'Allumer les lumières en mode pause lorsque toutes les joueuses sont sorties'),
    (290, false, false, null, '0:03:00', null, 'Allumage de la Glace', null, 'PAUSE', 'DJ', null, null),
    (300, false, false, null, '0:01:30', null, 'Reprise du Match (timing approx.)', 'REPRISE DE MATCH LADIES', null, 'DJ', null, null),
    (310, false, true, null, '0:00:00', null, 'Face-Off (Début 3ème Tiers)', 'PUB LADIES (SCOREBOARD)', 'GRADIN OFF', null, null, null),

    (320, true, false, null, null, null, '3E TIERS', null, null, null, null, null),
    (330, false, false, null, '0:01:00', 15, 'Dernière Minute', 'DERNIERE MINUTES LADIES', null, null, null, 'Durant le match'),

    (340, true, false, null, null, null, 'FIN DU MATCH', null, null, null, null, null),
    (350, false, false, null, 'à la suite', null, 'Début de la Cérémonie MVP (timing approx.)', null, 'GRADIN ON', null, null, null),
    (360, false, false, null, 'à la suite', null, 'Présentation du MVP', 'PRÉSENTATION ÉQUIPE LADIES', null, 'SPEAKER', 'TEXTE', 'Présentation de la MVP adverse suivie de la MVP HCFG avec image au vidéotron'),
    (370, false, false, null, 'à la suite', null, 'Fin Cérémonie MVP', 'PUB LADIES (SCOREBOARD)', null, 'SPEAKER', 'TEXTE', 'Le speaker clôture le match'),
    (380, false, false, null, 'à la suite', null, 'Clôture du Match', 'MERCI ET À BIENTÔT LADIES', null, 'DJ / SPOTIFY', null, null),

    (390, true, false, null, null, null, 'PROLONGATION (OVERTIME)', null, null, null, null, null),
    (400, false, false, null, 'avant début overtime', 20, 'Début Overtime (timing approx.)', 'OVERTIME', null, 'VIDEO', null, null),
    (410, false, false, null, 'à la suite', null, 'Durant l''Overtime', 'PUB LADIES (SCOREBOARD)', null, null, null, 'En cas d''arrêt de jeu, le DJ gère le son'),
    (420, false, false, null, 'fin overtime', null, 'Fin Overtime', 'PUB LADIES (SCOREBOARD)', null, null, null, null),

    (430, true, false, null, null, null, 'TIRS AU BUT (SHOOTOUT)', null, null, null, null, null),
    (440, false, false, null, 'avant début shootout', null, 'Passer le Scoreboard en mode Shootout (timing approx.)', 'SCOREBOARD SHOOTOUT LADIES', null, 'DJ', null, null),
    (450, false, false, null, 'avant début shootout', null, 'Début Shootout (timing approx.)', 'SHOOTOUT(2)', null, 'DJ', null, null),
    (460, false, false, null, 'à la suite', null, 'Durant le Shootout', 'LIVE FEED', null, 'DJ', null, 'Le DJ gère le son durant le shootout'),
    (470, false, false, null, 'fin shootout', null, 'Passer à la procédure de fin du match', null, null, null, null, null)
  ) as v(rang, est_section, important, decalage_s, quand, duree_s, action, cube, light, audio, speaker, instructions);
end $modele$;

select m.nom as "Modèle", count(l.id) as "Lignes"
from ros_modeles m left join ros_lignes l on l.modele_id = m.id
where m.nom = 'Ladies 26/27' group by m.nom;


-- #####################################################################
-- 53_import_ladies.sql
-- #####################################################################
-- =====================================================================
-- 53 — Importer les matchs Ladies sans toucher aux matchs NL (et sans « statement timeout »)
-- À exécuter une fois dans Supabase > SQL Editor, APRÈS la 52, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (13.10.2026) : « Import impossible : canceling statement due to statement timeout » en important les matchs
-- Ladies. Deux problèmes (l'erreur a tout annulé : rien n'a été modifié) :
--   1. importer_matchs prenait un match déjà présent LE MÊME JOUR pour le même match et le mettait à jour : un match
--      Ladies le jour d'un match NL aurait remplacé le match NL (adversaire, heure, type) → et ce changement de type
--      relançait le calcul de toutes les diffusions à la saison. Maintenant : même jour ET même famille
--      (Ladies avec Ladies, le reste avec le reste).
--   2. la renumérotation qui suit l'import relançait des calculs pour chaque match renuméroté. Maintenant :
--      les matchs Ladies sont numérotés à part (1001, 1002… : ils ne décalent plus les numéros NL), et une
--      renumérotation ne recalcule plus que les rares diffusions qui dépendent encore du numéro du match.

-- 1. Numéros : NL / CHL / playoffs… 1, 2, 3… ; Ladies 1001, 1002…
create or replace function renumeroter_matchs(p_saison uuid)
returns void
language plpgsql
set search_path = public
as $$
begin
  -- numéros provisoires négatifs pour éviter les conflits d'unicité
  with ordre as (
    select id, (case when type::text = 'ladies' then 1000 else 0 end)
               + row_number() over (partition by type::text = 'ladies' order by date_heure, created_at) as n
    from matchs where saison_id = p_saison
  )
  update matchs m set numero = -o.n
  from ordre o where o.id = m.id and m.numero <> o.n;

  update matchs set numero = -numero where saison_id = p_saison and numero < 0;
end $$;

-- 2. Import : un match du même jour n'est mis à jour que s'il est de la même famille (Ladies / pas Ladies)
create or replace function importer_matchs(p_saison uuid, p_matchs jsonb)
returns jsonb
language plpgsql
set search_path = public
as $$
declare
  x        jsonb;
  v_id     uuid;
  v_quand  timestamptz;
  v_type   type_match;
  n_ajout  int := 0;
  n_maj    int := 0;
  v_base   int;
begin
  select coalesce(max(abs(numero)), 0) + 2000 into v_base from matchs where saison_id = p_saison;

  for x in select * from jsonb_array_elements(p_matchs) loop
    v_quand := (x->>'date_heure')::timestamptz;
    v_type  := coalesce(nullif(x->>'type', ''), 'saison')::type_match;

    select id into v_id from matchs
    where saison_id = p_saison
      and (date_heure at time zone 'Europe/Zurich')::date = (v_quand at time zone 'Europe/Zurich')::date
      and (type::text = 'ladies') = (v_type::text = 'ladies')
    limit 1;

    if v_id is null then
      v_base := v_base + 1;
      insert into matchs (saison_id, numero, date_heure, adversaire, type)
      values (p_saison, v_base, v_quand, trim(x->>'adversaire'), v_type);
      n_ajout := n_ajout + 1;
    else
      update matchs set date_heure = v_quand, adversaire = trim(x->>'adversaire'), type = v_type
      where id = v_id
        and (date_heure, adversaire, type) is distinct from (v_quand, trim(x->>'adversaire'), v_type);
      if found then n_maj := n_maj + 1; end if;
    end if;
  end loop;

  perform renumeroter_matchs(p_saison);
  return jsonb_build_object('ajoutes', n_ajout, 'mis_a_jour', n_maj);
end $$;

-- 3. Match ajouté / modifié / renuméroté : recalculer le strict nécessaire (reprend la 39)
create or replace function tg_match_passages() returns trigger
language plpgsql
as $$
begin
  -- renumérotation seule : seules les diffusions qui dépendent encore du NUMÉRO (un match sur N sans match de départ,
  -- ancienne rotation sans ordre de versions) ; les matchs autres que saison / playoffs (CHL, Ladies…) : rien
  if tg_op = 'UPDATE' and new.date_heure = old.date_heure and new.type = old.type then
    if new.type::text not in ('saison', 'playoffs') then return null; end if;
    perform generer_passages(l.id)
    from lignes_vendues l
    where l.type_vente = 'saison' and l.statut not in ('brouillon', 'annule')
      and ((l.un_match_sur > 1 and l.un_match_sur_depart is null)
           or (l.regle_rotation in ('alterner', 'equilibrer') and coalesce(array_length(l.ordre_variantes, 1), 0) < 2));
    return null;
  end if;

  -- Champions League, Ladies, amical… : pas concerné par les diffusions à la saison
  if new.type::text not in ('saison', 'playoffs')
     and (tg_op = 'INSERT' or old.type::text not in ('saison', 'playoffs')) then
    return null;
  end if;

  perform generer_passages(l.id)
  from lignes_vendues l
  where l.type_vente = 'saison' and l.statut not in ('brouillon', 'annule')
    and (new.type = 'saison'
         or (tg_op = 'UPDATE' and old.type = 'saison')
         or l.inclut_playoffs);
  return null;
end $$;

select 'Migration 53 OK : import des matchs Ladies séparé des matchs NL' as "Résultat";


-- #####################################################################
-- 54_leguriviera_spots.sql
-- #####################################################################
-- =====================================================================
-- 54 — Leguriviera : « Spot chef » / « Spot normal » visibles dans Match du jour
-- À exécuter dans Supabase > SQL Editor, sur la VRAIE base (sur la base de test, rien ne se passe).
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (15.10.2026, option A) : Leguriviera a deux diffusions « au match » dans la Pub pause tiers (dates du chef,
-- dates normales, feuille « Emplacement au match » d'Airtable). L'import ne leur a donné aucun nom de visuel : Match du
-- jour affichait « ➕ Ajouter · leguriviera » / « ➖ Enlever · leguriviera » sans dire lequel est le chef.
-- Chaque diffusion reçoit un visuel (sans fichier, comme l'import) : « Spot chef » ou « Spot normal », reconnue par
-- sa remarque (« … dates spot chef » / « … dates spot normal »). Les matchs à venir l'affichent tout de suite.

do $leguriviera$
declare
  l record;
  v_nom text;
begin
  -- visuel validé directement (dans le SQL Editor il n'y a pas d'utilisateur « Régie » : contrôle désactivé le temps
  -- de l'ajout, comme pour l'import Airtable)
  alter table assets disable trigger assets_avant;
  for l in
    select lv.id, lv.consignes
    from lignes_vendues lv
    join contrats c on c.id = lv.contrat_id
    join sponsors s on s.id = c.sponsor_id
    join produits p on p.id = lv.produit_id
    where s.nom ilike '%leguriviera%' and p.nom = 'Pub pause tiers' and lv.type_vente = 'match'
      and lv.statut not in ('annule', 'termine')
  loop
    v_nom := case when l.consignes ilike '%chef%' then 'Spot chef'
                  when l.consignes ilike '%normal%' then 'Spot normal' end;
    continue when v_nom is null
      or exists (select 1 from assets where ligne_id = l.id and nom_visuel = v_nom and statut = 'valide');
    insert into assets (ligne_id, nom_visuel, statut, valide_le, version)
    values (l.id, v_nom, 'valide', now(),
            coalesce((select max(version) from assets where ligne_id = l.id and variante is null), 0) + 1);
  end loop;
  alter table assets enable trigger assets_avant;
end $leguriviera$;

select s.nom as "Sponsor", lv.consignes as "Remarque", a.nom_visuel as "Visuel", count(lm.match_id) as "Matchs"
from lignes_vendues lv
join contrats c on c.id = lv.contrat_id
join sponsors s on s.id = c.sponsor_id
join produits p on p.id = lv.produit_id and p.nom = 'Pub pause tiers'
left join assets a on a.ligne_id = lv.id and a.statut = 'valide'
left join lignes_matchs lm on lm.ligne_id = lv.id
where s.nom ilike '%leguriviera%' and lv.type_vente = 'match'
group by s.nom, lv.consignes, a.nom_visuel;


-- #####################################################################
-- 55_espace_digital.sql
-- #####################################################################
-- =====================================================================
-- 55 — Espace « Digital » : Programme de match, Bannière app, Parrainage joueur
-- À exécuter une fois dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (16.10.2026) : en plus de la Régie, Léa gère le digital (avant dans Airtable), toujours reçu du Sponsoring.
-- Le Sponsoring passe par la MÊME demande ; les 3 produits Digital ont leurs propres questions :
--   • Programme de match : un ou plusieurs matchs, page pleine / demi-page, visuel (alerte au-delà de 3 pubs par
--     programme, quelle que soit la taille) ;
--   • Bannière app : du … au …, visuel / logo ;
--   • Parrainage joueur : joueur (liste des joueurs), logo — toute la saison ; puis cases Vidéotron / App / Site /
--     Programme cochées par Léa quand c'est mis.
-- La Régie ne voit pas ces produits (fiches, onglets, Match du jour, Par match). Ajouter un produit Digital ne crée
-- AUCUNE diffusion (pas de passages) : une ligne dans digital_elements, une par match pour le programme.

-- 1. Produits : espace « regie » (par défaut) ou « digital » ----------------------------
alter table produits add column if not exists espace text not null default 'regie' check (espace in ('regie', 'digital'));

insert into produits (nom, categorie, famille, support, mode_vente, ordre, espace, formats)
select v.nom, 'Digital', 'exclusif', v.support, v.mode::mode_vente, v.ordre, 'digital', v.formats::text[]
from (values
  ('Programme de match', 'Programme', 'match', 200, '{pdf,png,jpg,jpeg}'),
  ('Bannière app',       'App',       'saison', 201, '{png,jpg,jpeg,gif}'),
  ('Parrainage joueur',  'Joueur',    'saison', 202, '{png,jpg,jpeg,pdf,svg,eps,ai}')
) as v(nom, support, mode, ordre, formats)
where not exists (select 1 from produits p where p.nom = v.nom);
update produits set espace = 'digital' where nom in ('Programme de match', 'Bannière app', 'Parrainage joueur');

-- 2. Joueurs (contingent 26/27, site du club) --------------------------------------------
create table if not exists joueurs (
  id          uuid primary key default gen_random_uuid(),
  numero      int,
  prenom      text not null,
  nom         text not null,
  position    text,                       -- gardien / défenseur / attaquant
  actif       boolean not null default true,
  created_at  timestamptz not null default now(),
  unique (prenom, nom)
);
alter table joueurs enable row level security;
drop policy if exists joueurs_lecture on joueurs;
drop policy if exists joueurs_ecriture on joueurs;
create policy joueurs_lecture on joueurs for select to authenticated using (est_membre());
create policy joueurs_ecriture on joueurs for all to authenticated using (a_role('regie', 'admin')) with check (a_role('regie', 'admin'));

insert into joueurs (numero, prenom, nom, position) values
  (1, 'Loic', 'Galley', 'gardien'), (35, 'Ludovic', 'Waeber', 'gardien'), (81, 'Elijah', 'Neuenschwander', 'gardien'),
  (3, 'Michael', 'Kapla', 'défenseur'), (5, 'Simon', 'Seiler', 'défenseur'), (7, 'Benoit', 'Jecker', 'défenseur'),
  (12, 'Patrik', 'Nemeth', 'défenseur'), (26, 'Alessio', 'Guignard', 'défenseur'), (27, 'Yannick', 'Rathgeb', 'défenseur'),
  (33, 'Ludvig', 'Johnson', 'défenseur'), (77, 'Maximilian', 'Streule', 'défenseur'), (96, 'Andrea', 'Glauser', 'défenseur'),
  (9, 'Marcus', 'Sörensen', 'attaquant'), (11, 'Lucas', 'Hedlund', 'attaquant'), (21, 'Henrik', 'Borgström', 'attaquant'),
  (22, 'Christoph', 'Bertschy', 'attaquant'), (23, 'Samuel', 'Walser', 'attaquant'), (29, 'Anthony', 'Richard', 'attaquant'),
  (37, 'Kevin', 'Nicolet', 'attaquant'), (39, 'Jamiro', 'Reber', 'attaquant'), (40, 'Jonas', 'Taibel', 'attaquant'),
  (45, 'Yannik', 'Boppart', 'attaquant'), (73, 'Sandro', 'Schmid', 'attaquant'), (88, 'Thierry', 'Schild', 'attaquant'),
  (93, 'Jan', 'Dorthe', 'attaquant'), (95, 'Jacob', 'De la Rose', 'attaquant'), (97, 'Nathan', 'Marchon', 'attaquant')
on conflict (prenom, nom) do nothing;

-- 3. Ce que le Sponsoring remplit dans la demande ------------------------------------------
alter table demandes_produits
  add column if not exists format    text check (format is null or format in ('pleine', 'demi')),   -- programme
  add column if not exists du        date,                                                         -- bannière app
  add column if not exists au        date,
  add column if not exists joueur_id uuid references joueurs (id);                                  -- parrainage

-- 4. Ce que Léa gère (créé quand elle « ajoute » le produit de la demande) -----------------
create table if not exists digital_elements (
  id           uuid primary key default gen_random_uuid(),
  produit_id   uuid not null references produits (id),
  sponsor_id   uuid references sponsors (id) on delete set null,
  demande_id   uuid references demandes (id) on delete set null,
  match_id     uuid references matchs (id) on delete cascade,   -- programme : une ligne par match
  format       text,                                            -- programme : pleine / demi
  du           date, au date,                                   -- bannière app
  joueur_id    uuid references joueurs (id),                    -- parrainage
  fichiers     jsonb not null default '[]',                     -- [{ chemin, nom, taille }]
  remarque     text,
  -- « c'est mis » : { "programme": {le, par}, "app": …, "site": …, "videotron": …, "retiree": … }
  fait         jsonb not null default '{}',
  statut       text not null default 'actif' check (statut in ('actif', 'retire')),
  created_by   uuid references profiles (id) default auth.uid(),
  created_at   timestamptz not null default now()
);
-- commentaire libre (ajouté par la 56 sur les bases déjà installées ; ici pour une installation neuve)
alter table digital_elements add column if not exists commentaire text;
create index if not exists digital_elements_produit on digital_elements (produit_id);
alter table digital_elements enable row level security;
drop policy if exists digital_elements_lecture on digital_elements;
drop policy if exists digital_elements_ecriture on digital_elements;
create policy digital_elements_lecture on digital_elements for select to authenticated using (est_membre());
create policy digital_elements_ecriture on digital_elements for all to authenticated
  using (a_role('regie', 'admin')) with check (a_role('regie', 'admin'));

-- 5. Qui voit l'espace Digital : admin + Sponsoring (la Régie seule ne le voit pas) -------
alter table profiles add column if not exists espaces text[] not null default '{regie}';
update profiles set espaces = '{regie,digital}' where role::text in ('admin', 'sponsoring') and not ('digital' = any (espaces));

-- 6. Traiter un produit Digital d'une demande (comme traiter_produit, mais sans diffusion ni passages) --------
--   ajoute : un élément (programme : un par match coché) · visuel : nouveaux fichiers sur ses éléments en cours
--   (« c'est mis » remis à zéro) · retire : éléments passés en « retire » (à enlever) · ignore : rien
--   p_fichiers : [{ chemin, nom, taille }] (fichiers de la demande, pas de copie)
create or replace function traiter_digital(p_demande uuid, p_produit uuid, p_suite text, p_fichiers jsonb default '[]')
returns jsonb
language plpgsql
set search_path = public
as $$
declare
  d          demandes;
  dp         demandes_produits;
  pr         produits;
  v_sponsor  uuid;
  n          int := 0;
  v_traitee  boolean := false;
begin
  if not a_role('regie', 'admin') then raise exception 'Seule la Régie / l''admin peut traiter une demande'; end if;
  select * into d from demandes where id = p_demande for update;
  if not found then raise exception 'Demande introuvable'; end if;
  select * into dp from demandes_produits where demande_id = p_demande and produit_id = p_produit;
  if not found then raise exception 'Ce produit ne fait pas partie de la demande'; end if;
  if dp.traite_le is not null then raise exception 'Ce produit a déjà été traité pour cette demande'; end if;
  select * into pr from produits where id = p_produit and espace = 'digital';
  if not found then raise exception 'Ce n''est pas un produit Digital'; end if;
  p_fichiers := coalesce(p_fichiers, '[]'::jsonb);

  if p_suite = 'ajoute' then
    v_sponsor := sponsor_de_demande(p_demande);
    if dp.type_vente = 'match' then
      insert into digital_elements (produit_id, sponsor_id, demande_id, match_id, format, fichiers, remarque)
      select pr.id, v_sponsor, p_demande, m.id, dp.format, p_fichiers,
             nullif(concat_ws(E'\n', dp.remarque_sponsoring, dp.remarque_regie), '')
      from matchs m where (m.date_heure at time zone 'Europe/Zurich')::date = any (dp.dates_matchs);
    else
      insert into digital_elements (produit_id, sponsor_id, demande_id, du, au, joueur_id, fichiers, remarque)
      values (pr.id, v_sponsor, p_demande, dp.du, dp.au, dp.joueur_id, p_fichiers,
              nullif(concat_ws(E'\n', dp.remarque_sponsoring, dp.remarque_regie), ''));
    end if;
    get diagnostics n = row_count;
    if n = 0 then raise exception 'Aucun match du calendrier ne correspond aux dates de la demande'; end if;

  elsif p_suite in ('visuel', 'retire') then
    v_sponsor := d.sponsor_id;
    update digital_elements e
    set fichiers = case when p_suite = 'visuel' then p_fichiers else e.fichiers end,
        fait     = case when p_suite = 'visuel' then '{}'::jsonb else e.fait end,
        statut   = case when p_suite = 'retire' then 'retire' else e.statut end
    where e.produit_id = pr.id and e.sponsor_id = v_sponsor and e.statut = 'actif'
      and (dp.type_vente <> 'match' or e.match_id is null
           or e.match_id in (select m.id from matchs m
                             where (m.date_heure at time zone 'Europe/Zurich')::date = any (dp.dates_matchs)));
    get diagnostics n = row_count;
    if n = 0 then raise exception '% n''a pas « % » en cours (ou pas pour ces matchs)', coalesce((select nom from sponsors where id = v_sponsor), 'Ce sponsor'), pr.nom; end if;

  elsif p_suite <> 'ignore' then
    raise exception 'Action inconnue : %', p_suite;
  end if;

  update demandes_produits set suite = p_suite, traite_le = now(), traite_par = auth.uid()
  where demande_id = p_demande and produit_id = p_produit;

  if d.statut <> 'traitee'
     and not exists (select 1 from demandes_produits where demande_id = p_demande and traite_le is null) then
    update demandes set statut = 'traitee' where id = p_demande;
    v_traitee := true;
  end if;
  return jsonb_build_object('elements', n, 'demande_traitee', v_traitee);
end $$;

select (select count(*) from produits where espace = 'digital') as "Produits Digital",
       (select count(*) from joueurs where actif) as "Joueurs",
       (select count(*) from profiles where 'digital' = any (espaces)) as "Comptes avec l'espace Digital";


-- #####################################################################
-- 58_lettres_slides.sql
-- #####################################################################
-- =====================================================================
-- 58 — Slides : lettre de la slide (A, B, C…) de chaque sponsor, comme dans Airtable (19.10.2026, option A de Léa)
-- À exécuter sur la base de TEST puis sur la vraie base. Peut être exécuté plusieurs fois.
-- (Généré par node outils/lettres-slides.mjs depuis les feuilles Airtable Slide Ladies / Slide Young Dragons.)
-- =====================================================================
-- La Régie choisit la slide sur la fiche (colonne « Slide ») ; nouveau sponsor = « à placer » (vide).
alter table lignes_vendues add column if not exists slide text;

-- Lettres d'Airtable : seulement les diffusions encore sans lettre (ne remplace pas un choix fait dans l'outil)
update lignes_vendues l
set slide = v.lettre
from (values
  ('Ladies Legend Members', 'Groupe E', 'A'),
  ('Ladies Legend Members', 'BCF', 'A'),
  ('Ladies Legend Members', 'Interprofession du Gruyère', 'A'),
  ('Ladies Legend Members', 'SOS Surveillance', 'A'),
  ('Ladies Legend Members', 'AHG Cars', 'B'),
  ('Ladies Legend Members', 'Horner', 'B'),
  ('Ladies Legend Members', 'Gyso', 'B'),
  ('Ladies Legend Members', 'HFR', 'B'),
  ('Ladies Legend Members', 'wenger bike', 'C'),
  ('Ladies Legend Members', 'Suzuki', 'C'),
  ('Ladies Legend Members', 'McDonald''s', 'C'),
  ('Ladies Legend Members', 'condis', 'C'),
  ('Ladies Legend Members', 'TPF', 'D'),
  ('Ladies Legend Members', 'EUREX', 'D'),
  ('Ladies Legend Members', 'Chip Sport', 'D'),
  ('Ladies Ailes du Dragon', 'Papaux Construction SA', 'A'),
  ('Ladies Ailes du Dragon', 'ALL4CARE SA', 'A'),
  ('Ladies Ailes du Dragon', 'Adecco', 'A'),
  ('Ladies Ailes du Dragon', 'BDO', 'A'),
  ('Ladies Ailes du Dragon', 'Hubert Etter', 'A'),
  ('Ladies Ailes du Dragon', 'Wild Saumon', 'A'),
  ('Ladies Ailes du Dragon', 'Bringhen', 'B'),
  ('Ladies Ailes du Dragon', 'Max poulet', 'B'),
  ('Ladies Ailes du Dragon', 'Zurich Assurances', 'B'),
  ('Ladies Ailes du Dragon', 'P''tit Gourmet', 'B'),
  ('Ladies Ailes du Dragon', 'Holzteam', 'B'),
  ('Ladies Ailes du Dragon', 'swisspor', 'B'),
  ('Ladies Ailes du Dragon', 'Fidelytis SA', 'C'),
  ('Ladies Ailes du Dragon', 'J''entretiens SA', 'C'),
  ('Ladies Founder Members', 'Trans-Auto', 'A'),
  ('Ladies Founder Members', 'Fidutrust', 'A'),
  ('Ladies Founder Members', 'Buillard Immo', 'A'),
  ('Ladies Founder Members', 'Wago', 'A'),
  ('Ladies Founder Members', 'Alves Etancheité', 'A'),
  ('Ladies Founder Members', 'AZM Ventes', 'A'),
  ('Ladies Founder Members', 'Big Pet', 'A'),
  ('Ladies Founder Members', 'Gétaz Miauton', 'A'),
  ('Ladies Founder Members', 'AGZ', 'A'),
  ('Ladies Founder Members', 'Indalo Space', 'A'),
  ('Ladies Founder Members', 'Ortho Concept', 'A'),
  ('Ladies Founder Members', 'Padea', 'A'),
  ('Ladies Founder Members', 'Radio Fribourg', 'B'),
  ('Ladies Founder Members', 'Sanitas Troesch', 'B'),
  ('Ladies Founder Members', 'HELVETIA RECYCLING', 'B'),
  ('Ladies Founder Members', 'Go Permis', 'B'),
  ('Ladies Founder Members', 'Media Parc Frapp', 'B'),
  ('Ladies Founder Members', 'XXL Group', 'B'),
  ('Ladies Founder Members', 'Ateliers Firmann', 'B'),
  ('Ladies Founder Members', 'Art tisons', 'B'),
  ('Ladies Founder Members', 'Honegger', 'B'),
  ('Ladies Founder Members', 'Aebitech', 'B'),
  ('Ladies Founder Members', 'Les Petites Bulloises (KDB Buchs)', 'B'),
  ('Ladies Founder Members', 'Coro - Handels AG', 'B'),
  ('Ladies Founder Members', 'Gwaffor Kerstin', 'C'),
  ('Ladies Founder Members', 'BS Reinigungen', 'C'),
  ('Ladies Founder Members', 'OCSA (charrière)', 'C'),
  ('Ladies Founder Members', 'VONLANTHEN CONSULTING', 'C'),
  ('Ladies Founder Members', 'Dally bureau', 'C'),
  ('Ladies Founder Members', 'Mapei', 'C'),
  ('Ladies Founder Members', 'MS Tolerie', 'C'),
  ('Ladies Founder Members', 'WOMEN''S LEADERSHIP ACADEMY', 'C'),
  ('Ladies Founder Members', 'Guillet Constructions Générales', 'C'),
  ('Ladies Founder Members', 'Garage Lacilla', 'C'),
  ('Ladies Founder Members', 'Produits Epagny', 'C'),
  ('Ladies Founder Members', 'Hemmer Coaching', 'C'),
  ('Ladies Founder Members', 'Saudan', 'D'),
  ('Ladies Founder Members', 'la feuille verte Ebneter', 'D'),
  ('Ladies Founder Members', 'Erbatec', 'D'),
  ('Ladies Founder Members', 'Pro Paysages', 'D'),
  ('Ladies Founder Members', 'Cinelec', 'D'),
  ('Ladies Founder Members', 'Idéales Tecnhnologie', 'D'),
  ('Ladies Founder Members', 'ASD fiduciaire', 'D'),
  ('Ladies Founder Members', 'Bersier Immo', 'D'),
  ('Ladies Founder Members', 'Authentik Communication Sàrl', 'D'),
  ('Ladies Founder Members', 'Swissmeca', 'D'),
  ('Ladies Founder Members', 'freetache', 'D'),
  ('Ladies Founder Members', 'Cabinet Vétérinaire Gauderon', 'D'),
  ('Ladies Founder Members', 'Glas Trösch', 'E'),
  ('Ladies Founder Members', 'Fleisch und Brau', 'E'),
  ('Ladies Founder Members', 'Iptek', 'E'),
  ('Young Dragons Golden', 'Henniez', 'A'),
  ('Young Dragons Golden', 'Interprofession du Gruyère', 'A'),
  ('Young Dragons Golden', 'SOS Surveillance', 'A'),
  ('Young Dragons Golden', 'Realdeals', 'A'),
  ('Young Dragons Golden', 'BCF', 'B'),
  ('Young Dragons Golden', 'Fondation Bykov', 'B'),
  ('Young Dragons Golden', 'Groupe E', 'B'),
  ('Young Dragons Golden', 'Chip Sport', 'B'),
  ('Young Dragons Golden', 'Ochsner Hockey', 'C'),
  ('Young Dragons Golden', 'AHG Cars', 'C'),
  ('Young Dragons Golden', 'Gyso', 'C'),
  ('Young Dragons Golden', 'Vile de Fribourg', 'C'),
  ('Young Dragons Golden', 'condis', 'D'),
  ('Young Dragons Active', 'Alloboissons', 'A'),
  ('Young Dragons Active', 'Best Pellet', 'A'),
  ('Young Dragons Active', 'InfoTeam', 'A'),
  ('Young Dragons Active', 'Greenhope', 'A'),
  ('Young Dragons Active', 'Motorex', 'A'),
  ('Young Dragons Active', 'Zurich Assurances', 'A'),
  ('Young Dragons Active', 'Fribourg Gottéron SporCafé', 'B'),
  ('Young Dragons Active', 'Ready to brand', 'B'),
  ('Young Dragons Active', 'Micarna', 'B'),
  ('Young Dragons Active', 'Technogrues', 'B'),
  ('Young Dragons Active', 'Richard Conseils', 'B'),
  ('Young Dragons Active', 'La Mobilière', 'B'),
  ('Young Dragons Active', 'TPF', 'D'),
  ('Young Dragons Active', 'Cinelec', 'D'),
  ('Young Dragons Honorary', 'Auberge St Claude', 'A'),
  ('Young Dragons Honorary', 'LBG', 'A'),
  ('Young Dragons Honorary', 'Boucherie Yerly', 'A'),
  ('Young Dragons Honorary', 'Bringhen', 'A'),
  ('Young Dragons Honorary', 'Conception Technique du Bois', 'A'),
  ('Young Dragons Honorary', 'Guggiari gestion', 'A'),
  ('Young Dragons Honorary', 'VRD INGENIEURS-CONSEILS SARL', 'A'),
  ('Young Dragons Honorary', 'Radio Fribourg', 'A'),
  ('Young Dragons Honorary', 'Garage Ansermet', 'A'),
  ('Young Dragons Honorary', 'Jambor SA', 'A'),
  ('Young Dragons Honorary', 'Adecco', 'A'),
  ('Young Dragons Honorary', 'CSS', 'A'),
  ('Young Dragons Honorary', 'Ateliers Firmann', 'B'),
  ('Young Dragons Honorary', 'Allianz Blanchette', 'B'),
  ('Young Dragons Honorary', 'Meringues Gruyère Meier', 'B'),
  ('Young Dragons Honorary', 'Aubry MJ', 'B'),
  ('Young Dragons Honorary', 'ALL4CARE SA', 'B'),
  ('Young Dragons Honorary', 'Hubert Etter', 'B'),
  ('Young Dragons Honorary', 'AltraJob', 'B'),
  ('Young Dragons Honorary', 'CSD JB Pavillon Beauregard', 'B'),
  ('Young Dragons Honorary', 'Giroud Constructions Métalliques', 'B'),
  ('Young Dragons Honorary', 'BDO', 'B'),
  ('Young Dragons Honorary', 'Redzo & Fils', 'B'),
  ('Young Dragons Honorary', 'Groupevents', 'B'),
  ('Young Dragons Honorary', 'Architecture 360', 'C'),
  ('Young Dragons Honorary', 'Maxcars', 'C'),
  ('Young Dragons Honorary', 'Alves Etancheité', 'C'),
  ('Young Dragons Honorary', 'elsa', 'C'),
  ('Young Dragons Honorary', 'DORTHE & MONNARD AVOCATS', 'C'),
  ('Young Dragons Honorary', 'riedo mobile', 'C'),
  ('Young Dragons Honorary', 'Menuiserie Barras', 'C'),
  ('Young Dragons Honorary', 'Cuisinox', 'C'),
  ('Young Dragons Honorary', 'Hayoz & Brulhart', 'C'),
  ('Young Dragons Honorary', 'Ernest Gabella', 'C'),
  ('Young Dragons Honorary', 'Bugnon Frères', 'C'),
  ('Young Dragons Honorary', 'VONLANTHEN CONSULTING', 'C'),
  ('Young Dragons Honorary', 'Wago', 'D'),
  ('Young Dragons Honorary', '3C Services', 'D'),
  ('Young Dragons Honorary', 'La Pati', 'D'),
  ('Young Dragons Honorary', 'Lilinet', 'D'),
  ('Young Dragons Honorary', 'XXL Group', 'D'),
  ('Young Dragons Honorary', 'M. Hayoz SA', 'D'),
  ('Young Dragons Honorary', 'HGC', 'D'),
  ('Young Dragons Honorary', 'MG Service et vente', 'D'),
  ('Young Dragons Honorary', 'Sols Ambiance', 'D'),
  ('Young Dragons Honorary', 'Riedo Baucenter', 'D'),
  ('Young Dragons Honorary', 'Roland', 'D'),
  ('Young Dragons Honorary', 'Ideas Emploi', 'E'),
  ('Young Dragons Honorary', 'lamy', 'E'),
  ('Young Dragons Honorary', 'Megagest', 'E'),
  ('Young Dragons Honorary', 'Padea', 'E'),
  ('Young Dragons Honorary', 'Big Pet', 'E'),
  ('Young Dragons Honorary', 'Centre Tennis Agy', 'E'),
  ('Young Dragons Honorary', 'Regis SA', 'E'),
  ('Young Dragons Honorary', 'Aux 3 petits cochons', 'E'),
  ('Young Dragons Honorary', 'G.Ducrest & Fils', 'E'),
  ('Young Dragons Honorary', 'Boccard & Partenaires SA', 'E'),
  ('Young Dragons Honorary', 'Waeber HMS', 'E'),
  ('Young Dragons Honorary', 'Protablettes', 'E'),
  ('Young Dragons Honorary', 'Honegger', 'F'),
  ('Young Dragons Honorary', 'Pepe Neuhaus', 'F'),
  ('Young Dragons Honorary', 'Go Permis', 'F'),
  ('Young Dragons Honorary', 'Myrtha Pools', 'F'),
  ('Young Dragons Honorary', 'Von Bergen', 'F'),
  ('Young Dragons Honorary', 'FBI Informatique', 'F'),
  ('Young Dragons Honorary', 'S.Waeber Peinture', 'F'),
  ('Young Dragons Honorary', 'Antama', 'F'),
  ('Young Dragons Honorary', 'Froval (mafondue.ch)', 'F'),
  ('Young Dragons Honorary', 'Dally bureau', 'F'),
  ('Young Dragons Honorary', 'Art tisons', 'F'),
  ('Young Dragons Honorary', 'Fidubulle', 'F'),
  ('Young Dragons Honorary', 'Bugnon échafaudages', 'G'),
  ('Young Dragons Honorary', 'Baechler Racing', 'G'),
  ('Young Dragons Honorary', 'Bull Jardin', 'G'),
  ('Young Dragons Honorary', 'Carrosserie des chavannes', 'G'),
  ('Young Dragons Honorary', 'CVT Mécanique', 'G'),
  ('Young Dragons Honorary', 'Banderet Fasel', 'G'),
  ('Young Dragons Honorary', 'Barnes suisse SA', 'G'),
  ('Young Dragons Honorary', 'Carrosserie Bovet', 'G'),
  ('Young Dragons Honorary', 'BH Sàrl', 'G'),
  ('Young Dragons Honorary', 'ETSA', 'G'),
  ('Young Dragons Honorary', 'BT Technique', 'G'),
  ('Young Dragons Honorary', 'Baechler & Fils Carrosserie', 'G'),
  ('Young Dragons Honorary', 'Bultech Precision', 'H'),
  ('Young Dragons Honorary', 'Boschung Mobel', 'H'),
  ('Young Dragons Honorary', 'Catellani', 'H'),
  ('Young Dragons Honorary', 'Charmag', 'H'),
  ('Young Dragons Honorary', 'Fiduconsult', 'H'),
  ('Young Dragons Honorary', 'OK Peinture', 'H'),
  ('Young Dragons Honorary', 'Ingeni', 'H'),
  ('Young Dragons Honorary', 'asset Ingénieurs', 'H'),
  ('Young Dragons Honorary', 'AZM Ventes', 'H'),
  ('Young Dragons Honorary', 'Carrosserie Suard', 'H'),
  ('Young Dragons Honorary', 'Metals distribution', 'H'),
  ('Young Dragons Honorary', 'Boucherie de Marsens', 'H'),
  ('Young Dragons Honorary', 'Reflex', 'I'),
  ('Young Dragons Honorary', 'Baechler Transport', 'I'),
  ('Young Dragons Honorary', 'Yannick paysages', 'I'),
  ('Young Dragons Honorary', 'Vial Charpente', 'I'),
  ('Young Dragons Honorary', 'Sanitas Troesch', 'I'),
  ('Young Dragons Honorary', 'Espace Bureau', 'I'),
  ('Young Dragons Honorary', 'Garage Yerly Fils', 'I'),
  ('Young Dragons Honorary', 'la feuille verte Ebneter', 'I'),
  ('Young Dragons Honorary', 'Biol conseil', 'I'),
  ('Young Dragons Honorary', 'Auberge de Tilleul', 'I'),
  ('Young Dragons Honorary', 'Crisco Formtechnik', 'I'),
  ('Young Dragons Honorary', 'Optic 2000', 'I'),
  ('Young Dragons Honorary', 'Allianz Stefan Burri', 'J'),
  ('Young Dragons Honorary', 'Air Passion', 'J'),
  ('Young Dragons Honorary', 'Berninvest', 'J'),
  ('Young Dragons Honorary', 'CSD Ingenieurs / Pavillon Beauregard new', 'J'),
  ('Young Dragons Honorary', 'Swisslife', 'J'),
  ('Young Dragons Honorary', 'Schenker Storen', 'J'),
  ('Young Dragons Honorary', 'Yves Schafer', 'J'),
  ('Young Dragons Honorary', 'Zweifel', 'J'),
  ('Young Dragons Honorary', 'BWT Aqua', 'J'),
  ('Young Dragons Honorary', 'Fracheboud', 'J'),
  ('Young Dragons Honorary', 'Carrosserie Pharisa', 'J'),
  ('Young Dragons Honorary', 'G.Risse SA', 'J'),
  ('Young Dragons Honorary', 'Gruyère Immo', 'K'),
  ('Young Dragons Honorary', 'Elcotherm', 'K'),
  ('Young Dragons Honorary', 'Er Coaching', 'K'),
  ('Young Dragons Honorary', 'Evooq', 'K'),
  ('Young Dragons Honorary', 'G. Kolly SA', 'K'),
  ('Young Dragons Honorary', 'Garage Girard', 'K'),
  ('Young Dragons Honorary', 'Menuiserie Francois Pasquier & fils', 'K'),
  ('Young Dragons Honorary', 'FS Agence Bois', 'K'),
  ('Young Dragons Honorary', 'Garage Spring Bächler', 'K'),
  ('Young Dragons Honorary', 'Geosud', 'K'),
  ('Young Dragons Honorary', 'Gérance Hirt', 'K'),
  ('Young Dragons Honorary', 'Gérard Mauron Auto électricité', 'K'),
  ('Young Dragons Honorary', 'InnoService Ag', 'L'),
  ('Young Dragons Honorary', 'ferme des cerisier', 'L'),
  ('Young Dragons Honorary', 'Klafs', 'L'),
  ('Young Dragons Honorary', 'Celsa Charmette', 'L'),
  ('Young Dragons Honorary', 'Iptek', 'L'),
  ('Young Dragons Honorary', 'Levingo', 'L'),
  ('Young Dragons Honorary', 'Buvette du lac', 'L'),
  ('Young Dragons Honorary', 'Luceed', 'L'),
  ('Young Dragons Honorary', 'Zbinden', 'L'),
  ('Young Dragons Honorary', 'Copré', 'L'),
  ('Young Dragons Honorary', 'Michelin', 'L'),
  ('Young Dragons Honorary', 'MPS Constructions', 'L'),
  ('Young Dragons Honorary', 'MS Laser Technologie', 'M'),
  ('Young Dragons Honorary', 'Ortho Concept', 'M'),
  ('Young Dragons Honorary', 'Nissen', 'M'),
  ('Young Dragons Honorary', 'RP Technique', 'M'),
  ('Young Dragons Honorary', 'Noyer Electricité', 'M'),
  ('Young Dragons Honorary', 'MySoft', 'M'),
  ('Young Dragons Honorary', 'Produits Epagny', 'M'),
  ('Young Dragons Honorary', 'Sech', 'M'),
  ('Young Dragons Honorary', 'Dootix / Dynapps', 'M'),
  ('Young Dragons Honorary', 'Tholos', 'M'),
  ('Young Dragons Honorary', 'Ecobion', 'M'),
  ('Young Dragons Honorary', 'SenseLan', 'M'),
  ('Young Dragons Honorary', 'MY-ACT', 'N'),
  ('Young Dragons Honorary', 'W Gestion', 'N'),
  ('Young Dragons Honorary', 'Studio Musicale', 'N'),
  ('Young Dragons Honorary', 'AvescoRent', 'N'),
  ('Young Dragons Honorary', 'Swissmeca', 'N'),
  ('Young Dragons Honorary', 'tdm.ch', 'N'),
  ('Young Dragons Honorary', 'VCS Maintenance SA', 'N'),
  ('Young Dragons Honorary', 'Ecomanif', 'N'),
  ('Young Dragons Honorary', 'AMS Construction Métallique', 'N'),
  ('Young Dragons Honorary', 'swiss ventures groupe', 'N'),
  ('Young Dragons Honorary', 'L''ATELIER - VOTRE ARTISAN EBENISTE SARL', 'N'),
  ('Young Dragons Honorary', 'Transvoirie', 'N'),
  ('Young Dragons Honorary', 'Garage Julmy', 'O'),
  ('Young Dragons Honorary', 'AB Electronics', 'O'),
  ('Young Dragons Honorary', 'Topfel Clément', 'O'),
  ('Young Dragons Honorary', 'Fromagerie Moléson', 'O'),
  ('Young Dragons Honorary', 'ETA Fragnière', 'O'),
  ('Young Dragons Honorary', 'ImmoSeeker', 'O'),
  ('Young Dragons Honorary', 'Gugler (mechanique)', 'O'),
  ('Young Dragons Honorary', 'Emmental versicherung', 'O'),
  ('Young Dragons Honorary', 'Carrosserie Warpel', 'O'),
  ('Young Dragons Honorary', 'Schranz', 'O'),
  ('Young Dragons Honorary', 'Gaillard Paysagisme', 'O'),
  ('Young Dragons Honorary', 'Builtronics (builtec)', 'O'),
  ('Young Dragons Honorary', 'Idéales Tecnhnologie', 'P'),
  ('Young Dragons Honorary', 'L''estampille', 'P'),
  ('Young Dragons Honorary', 'Clément peinture', 'P'),
  ('Young Dragons Honorary', 'Mauroux Robatel', 'P'),
  ('Young Dragons Honorary', 'Commune de Granges Paccot', 'P'),
  ('Young Dragons Honorary', 'Sables et Graviers', 'P'),
  ('Young Dragons Honorary', 'Les Petites Bulloises (KDB Buchs)', 'P'),
  ('Young Dragons Honorary', 'Frutiger', 'P'),
  ('Young Dragons Honorary', 'Gainerie Moderne', 'P'),
  ('Young Dragons Honorary', 'Guillet Constructions Générales', 'P'),
  ('Young Dragons Honorary', 'Jacques Klaus', 'P'),
  ('Young Dragons Honorary', 'Mollard Immo SA', 'P'),
  ('Young Dragons Honorary', 'Lanthmann', 'Q'),
  ('Young Dragons Honorary', 'Leteam', 'Q'),
  ('Young Dragons Honorary', 'Leman Stores', 'Q'),
  ('Young Dragons Honorary', 'Camping Muntelier', 'Q'),
  ('Young Dragons Honorary', 'Metalis', 'Q'),
  ('Young Dragons Honorary', 'Sottas', 'Q'),
  ('Young Dragons Honorary', 'Magtrol', 'Q'),
  ('Young Dragons Honorary', 'Bioz Sarl', 'Q'),
  ('Young Dragons Honorary', 'Progins Sols SA', 'Q'),
  ('Young Dragons Honorary', 'Open-ing', 'Q'),
  ('Young Dragons Honorary', 'Vaudoise Assurance', 'Q'),
  ('Young Dragons Honorary', 'Swica', 'Q'),
  ('Young Dragons Honorary', 'TSG', 'R'),
  ('Young Dragons Honorary', 'Comat Releco', 'R'),
  ('Young Dragons Honorary', 'Helveticun Inkasso', 'R'),
  ('Young Dragons Honorary', 'Garage Klaus', 'R'),
  ('Young Dragons Honorary', 'Trans-Auto', 'R'),
  ('Young Dragons Honorary', 'Proman', 'R'),
  ('Young Dragons Honorary', 'Rasco', 'R'),
  ('Young Dragons Honorary', 'AD architecture', 'R'),
  ('Young Dragons Honorary', 'Meubles Kolly', 'R'),
  ('Young Dragons Honorary', 'HFR Sport', 'R'),
  ('Young Dragons Honorary', 'Holzteam', 'R'),
  ('Young Dragons Honorary', 'Fideco', 'R'),
  ('Young Dragons Honorary', 'Color Centre', 'S'),
  ('Young Dragons Honorary', 'Garage Lacilla', 'S'),
  ('Young Dragons Honorary', 'Gilgen Door', 'S'),
  ('Young Dragons Honorary', 'La Détente', 'S'),
  ('Young Dragons Honorary', 'KidsCare', 'S'),
  ('Young Dragons Honorary', 'Emmar', 'S'),
  ('Young Dragons Honorary', 'Commune de Corminboeuf', 'S'),
  ('Young Dragons Honorary', 'Frienergie', 'S'),
  ('Young Dragons Honorary', 'Max poulet', 'S'),
  ('Young Dragons Honorary', 'Ready to brand', 'S'),
  ('Young Dragons Honorary', 'Pro Paysages', 'S'),
  ('Young Dragons Honorary', 'Régie de Fribourg', 'S'),
  ('Young Dragons Honorary', 'Restaurant l''équinoxe', 'T'),
  ('Young Dragons Honorary', 'Romag', 'T'),
  ('Young Dragons Honorary', 'Let''s Grow Up', 'T'),
  ('Young Dragons Honorary', 'Erbatec', 'T'),
  ('Young Dragons Honorary', 'STRITT & FORLIN SA', 'T'),
  ('Young Dragons Honorary', 'Helvetia', 'T'),
  ('Young Dragons Honorary', 'Be Sanitaire', 'T'),
  ('Young Dragons Honorary', 'Coro Textile', 'T'),
  ('Young Dragons Honorary', 'Gwaffor Kerstin', 'T'),
  ('Young Dragons Honorary', 'Cardiologie Fribourg', 'T'),
  ('Young Dragons Honorary', 'Cédric Vuarnoz,plâtrerie-peinture SA', 'T'),
  ('Young Dragons Honorary', 'Tanner Pumpen', 'T'),
  ('Young Dragons Honorary', 'Hostettler - ramoneur', 'U'),
  ('Young Dragons Honorary', 'Chez Sommer', 'U'),
  ('Young Dragons Honorary', 'Dupasquier & Ruga', 'U'),
  ('Young Dragons Honorary', 'Elivic', 'U'),
  ('Young Dragons Honorary', 'Deck D by Doutaz', 'U'),
  ('Young Dragons Honorary', 'Gex Enseignes SA', 'U'),
  ('Young Dragons Honorary', 'Fribourg Tourisme', 'U'),
  ('Young Dragons Honorary', 'Epiney construction', 'U'),
  ('Young Dragons Honorary', 'Bersier Immo', 'U'),
  ('Young Dragons Honorary', 'Fasel G & Partner', 'U'),
  ('Young Dragons Honorary', 'Mayday', 'U'),
  ('Young Dragons Honorary', 'AgriSwiss', 'U'),
  ('Young Dragons Honorary', 'BSB', 'V'),
  ('Young Dragons Honorary', 'Volery Frères', 'V'),
  ('Young Dragons Honorary', 'Clément Architekten AG', 'V'),
  ('Young Dragons Honorary', 'Dubey Constructions', 'V'),
  ('Young Dragons Honorary', 'Frigestion / SGF', 'V'),
  ('Young Dragons Honorary', 'Tyrolit', 'V'),
  ('Young Dragons Honorary', 'WTX', 'V'),
  ('Young Dragons Honorary', 'Winiger', 'V'),
  ('Young Dragons Honorary', 'Singer Menuiserie', 'V'),
  ('Young Dragons Honorary', 'Cabinet Vétérinaire Gauderon', 'V'),
  ('Young Dragons Honorary', 'OLF', 'V'),
  ('Young Dragons Honorary', 'Werner Forrer AG', 'W'),
  ('Young Dragons Honorary', 'GS Global', 'W'),
  ('Young Dragons Honorary', 'YB Conseils & Solutions Sàrl', 'W'),
  ('Young Dragons Honorary', 'J''entretiens SA', 'W'),
  ('Young Dragons Honorary', 'Helvetia Assurances SA (Broye Nord Vaudois)', 'W'),
  ('Young Dragons Honorary', 'Garage Bifang Trachsel AG', 'W'),
  ('Young Dragons Honorary', 'KBD parquets', 'W'),
  ('Young Dragons Club de soutien', 'Le Puck d''or', 'A'),
  ('Young Dragons Club de soutien', 'La Crosse d''or', 'A'),
  ('Young Dragons Club de soutien', 'See-Lac', 'A'),
  ('Young Dragons Club de soutien', 'Le Gotteron', 'A')
) as v(produit, sponsor, lettre), produits p, contrats c, sponsors s
where p.id = l.produit_id and p.nom = v.produit
  and c.id = l.contrat_id and s.id = c.sponsor_id
  and (lower(sans_accent(s.nom)) = lower(sans_accent(v.sponsor))
       or exists (select 1 from unnest(s.alias) a where lower(sans_accent(a)) = lower(sans_accent(v.sponsor))))
  and l.slide is null and l.statut not in ('annule', 'termine');

-- Résultat : logos par slide (et ceux encore « à placer »)
select p.nom as "Produit", coalesce(l.slide, 'à placer') as "Slide", count(*) as "Logos",
       string_agg(s.nom, ', ' order by s.nom) as "Sponsors"
from lignes_vendues l join produits p on p.id = l.produit_id join contrats c on c.id = l.contrat_id
join sponsors s on s.id = c.sponsor_id
where p.famille = 'slide' and l.statut not in ('annule', 'termine')
group by p.ordre, p.nom, l.slide
order by p.ordre, p.nom, l.slide nulls last;


-- #####################################################################
-- 59_intercalaire_anneau.sql
-- #####################################################################
-- =====================================================================
-- 59 — Anneau LED : intercalaire après chaque sponsor (fond transparent, 5 s)
-- À exécuter une fois dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (20.10.2026, capture de la playlist Colosseo) : après chaque sponsor de l'Anneau LED, on met le nôtre,
-- « fond_Transparent.png » de 5 s. Affiché dans la liste de la fiche (ligne grise après chaque sponsor) et compté
-- dans la durée totale. Nom et durée réglés par produit (un admin peut les changer sur la fiche).
alter table produits
  add column if not exists intercalaire_nom text,      -- ex. fond_Transparent.png
  add column if not exists intercalaire_s   int check (intercalaire_s is null or intercalaire_s > 0);

update produits set intercalaire_nom = 'fond_Transparent.png', intercalaire_s = 5
where nom = 'Anneau LED' and intercalaire_s is null;

select nom as "Produit", intercalaire_nom as "Intercalaire", intercalaire_s as "Durée (s)"
from produits where intercalaire_s is not null;


-- #####################################################################
-- 60_anneau_play_count.sql
-- #####################################################################
-- =====================================================================
-- 60 — Anneau LED : durée d'UN passage + nombre de passages, comme dans Colosseo (« Play Count »)
-- À exécuter sur la VRAIE base (sur la base de test : ne trouve rien, sans danger). Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (20.10.2026, playlist Colosseo) : « garde comme dans Colosseo ». Airtable notait 0:30 « 2 x 15 s » ;
-- Colosseo : 15 s joué 2 fois. ITS : Airtable « 3 x 10 sec », Colosseo 10 s joué 1 fois.
-- duree_s = durée d'un passage ; occurrences = nombre de passages par match (la durée totale fait duree × occurrences).
do $x$
declare
  v_produit uuid := (select id from produits where nom = 'Anneau LED');
begin
  update lignes_vendues l set duree_s = 15, occurrences = 2
  where l.produit_id = v_produit and l.statut not in ('annule', 'termine')
    and exists (select 1 from assets a where a.ligne_id = l.id
                and (a.nom_visuel ilike 'FRAPP-2025-LED%' or a.nom_visuel ilike 'LL_2026_Play_off_Ribbon%'));

  update lignes_vendues l set duree_s = 10, occurrences = 1
  where l.produit_id = v_produit and l.statut not in ('annule', 'termine')
    and exists (select 1 from assets a where a.ligne_id = l.id
                and (a.nom_visuel ilike 'LED-ITS%' or a.nom_visuel ilike 'ITS-LED%'));
end $x$;

select s.nom as "Sponsor", a.nom_visuel as "Visuel", l.duree_s as "Durée (s)", l.occurrences as "Passages"
from lignes_vendues l join contrats c on c.id = l.contrat_id join sponsors s on s.id = c.sponsor_id
join assets a on a.ligne_id = l.id and a.statut <> 'archive'
where l.produit_id = (select id from produits where nom = 'Anneau LED')
  and (a.nom_visuel ilike 'FRAPP%' or a.nom_visuel ilike 'LL_2026%' or a.nom_visuel ilike '%ITS%');


-- #####################################################################
-- 61_anneau_a_l_ecran.sql
-- #####################################################################
-- =====================================================================
-- 61 — Anneau LED : tout ce qui passe dans Colosseo est « À l'écran »
-- À exécuter sur la VRAIE base (après la 60). Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (20.10.2026) : la playlist Colosseo dure 14:30, l'outil n'en comptait que ~8:40. Cause : 9 lignes de la feuille
-- Airtable « LED match » n'avaient pas « Validation saison 26/27 » cochée → importées « Pas à l'écran » (LED_3M / LED_6M
-- HCFG ×4, BCF, TCS, BLS, UPCF, BCF Arena location de salles), alors qu'elles passent toutes dans Colosseo.
-- Version 2 (même jour) : visées par le nom de leur visuel (la 1re version cherchait « ⚠ Non validé » dans les
-- remarques et ne trouvait rien). Les désactivées (La Berra, Dieci, Fischer) ne bougent pas.
-- Les passages des matchs à venir suivent (trigger sur validee).
update lignes_vendues l
set validee = true,
    consignes = nullif(trim(both E' \n' from replace(coalesce(l.consignes, ''), '⚠ Non validé', '')), '')
where l.produit_id = (select id from produits where nom = 'Anneau LED')
  and l.statut not in ('annule', 'termine')
  and not l.suspendue
  and not l.validee
  and exists (select 1 from assets a where a.ligne_id = l.id and a.statut <> 'archive'
              and a.nom_visuel in ('LED_3M', 'LED_6M', 'BCF-Ribbon-SA', 'TCS_Ribbon-SA',
                                   'BLS-Kampagne-Hockey-26-LED-Ribbon-FR', 'UPCFxGotteron_frise_complete',
                                   '260310_v3_BCFArena_Ring_LocationSalles_FR-DE'));

-- Doublon BLS (Léa : « ça doit correspondre à Colosseo », un seul BLS) : la ligne ajoutée après l'import, sans visuel
-- ni durée, est retirée comme « Retirer de ce produit » (terminée, reste dans l'historique) ; celle d'Airtable reste.
update lignes_vendues l
set statut = 'termine', date_fin = current_date - 1
where l.produit_id = (select id from produits where nom = 'Anneau LED')
  and l.statut not in ('annule', 'termine')
  and l.contrat_id in (select c.id from contrats c join sponsors s on s.id = c.sponsor_id where s.nom = 'BLS')
  and l.duree_s is null
  and not exists (select 1 from assets a where a.ligne_id = l.id and a.statut <> 'archive')
  and exists (select 1 from lignes_vendues autre join contrats c2 on c2.id = autre.contrat_id join sponsors s2 on s2.id = c2.sponsor_id
              where autre.produit_id = l.produit_id and autre.id <> l.id and s2.nom = 'BLS'
                and autre.statut not in ('annule', 'termine'));

select l.priorite as "Ordre", s.nom as "Sponsor",
       case when l.suspendue then 'désactivé' when l.validee then 'à l''écran' else 'PAS à l''écran' end as "État",
       l.duree_s as "Durée (s)", l.occurrences as "×"
from lignes_vendues l join contrats c on c.id = l.contrat_id join sponsors s on s.id = c.sponsor_id
where l.produit_id = (select id from produits where nom = 'Anneau LED') and l.statut not in ('annule', 'termine')
order by l.priorite nulls last;


-- #####################################################################
-- 62_pause_tiers_colosseo.sql
-- #####################################################################
-- =====================================================================
-- 62 — Pub pause tiers : comme la playlist Colosseo (captures de Léa du 20.10.2026)
-- À exécuter sur la VRAIE base, en un seul bloc. Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa : « ça doit correspondre à Colosseo ». Groupes et ordre déjà justes, sauf :
--   Payerneland après Gysi · Aligro avec anneau LED (fin du groupe 1) · Téléverbier sans son + anneau (tête du
--   groupe 3, 11 s) · à l'écran : Bluefactory, Everpearl, La Liberté, BCF Arena, Respect the Ice FR / DE (16 s) ·
--   MySport pas à l'écran (désactivé dans Colosseo) · doublon BLS sans visuel retiré · Enfin-Endlich ajouté
--   (avec son, sans anneau, 10 s, après Villars).
do $x$
declare
  v_pt      uuid := (select id from produits where nom = 'Pub pause tiers');
  v_anneau  uuid := (select lie_a_produit_id from produits where nom = 'Pub pause tiers');
  v_saison  uuid := (select id from saisons where active limit 1);
  l         record;
  v_id      uuid;
  v_sponsor uuid;
begin
  if v_pt is null or v_anneau is null then raise exception 'Pub pause tiers ou son anneau introuvable'; end if;

  -- lignes de la Pub pause tiers d'un sponsor (encore actives)
  create or replace function pt_ligne(p_sponsor text) returns setof lignes_vendues language sql as $f$
    select l.* from lignes_vendues l join contrats c on c.id = l.contrat_id join sponsors s on s.id = c.sponsor_id
    where l.produit_id = (select id from produits where nom = 'Pub pause tiers')
      and l.statut not in ('annule', 'termine') and lower(sans_accent(s.nom)) = lower(sans_accent(p_sponsor))
  $f$;

  -- 1. Payerneland juste après Gysi (70)
  update lignes_vendues set priorite = 75 where id in (select id from pt_ligne('payerneland'));

  -- 2. Aligro et Téléverbier : anneau LED couplé (comme une demande « avec anneau »), s'ils n'en ont pas encore
  for l in select * from pt_ligne('Aligro') union all select * from pt_ligne('Téléverbier') loop
    continue when l.ligne_couplee_id is not null;
    insert into lignes_vendues (contrat_id, produit_id, type_vente, duree_s, avec_son, consignes, statut, validee, ligne_couplee_id)
    values (l.contrat_id, v_anneau, l.type_vente, l.duree_s, false,
            'Couplé à : Pub pause tiers · anneau Colosseo : '
              || case when l.id in (select id from pt_ligne('Aligro')) then 'ALIGRO_Gotteron_LED_12512x80' else 'anneau_mv0pdypv-Verbier_Video' end,
            'vendu', true, l.id)
    returning id into v_id;
    update lignes_vendues set ligne_couplee_id = v_id where id = l.id;
  end loop;
  update lignes_vendues set priorite = 265 where id in (select id from pt_ligne('Aligro'));            -- après TCS (260)
  update lignes_vendues set priorite = 405, duree_s = 11, avec_son = false
  where id in (select id from pt_ligne('Téléverbier'));                                                  -- avant La Liberté (410)
  update lignes_vendues set duree_s = 11 where produit_id = v_anneau
    and ligne_couplee_id in (select id from pt_ligne('Téléverbier'));

  -- 3. À l'écran comme dans Colosseo
  update lignes_vendues set validee = true, suspendue = false, motif_suspension = null,
         consignes = nullif(trim(both E' \n' from replace(coalesce(consignes, ''), '⚠ Non validé', '')), '')
  where id in (select id from pt_ligne('Bluefactory') union all select id from pt_ligne('Everpearl')
               union all select id from pt_ligne('La Liberté') union all select id from pt_ligne('BCF Arena'));
  update lignes_vendues set validee = true, suspendue = false, motif_suspension = null, duree_s = 16
  where id in (select p.id from pt_ligne('HCFG') p
               where exists (select 1 from assets a where a.ligne_id = p.id and a.nom_visuel ilike 'RESPECT_THE_ICE%'));

  -- 4. MySport : désactivé dans Colosseo
  update lignes_vendues set validee = false, suspendue = false, motif_suspension = 'désactivé dans Colosseo'
  where id in (select id from pt_ligne('MySport'));

  -- 5. Doublon BLS : la ligne sans visuel ni durée (celle d'Airtable reste)
  update lignes_vendues set statut = 'termine', date_fin = current_date - 1
  where id in (select p.id from pt_ligne('BLS') p
               where p.duree_s is null and not exists (select 1 from assets a where a.ligne_id = p.id and a.statut <> 'archive'))
    and (select count(*) from pt_ligne('BLS')) > 1;

  -- 6. Enfin-Endlich : avec son, sans anneau, 10 s, après Villars (370)
  if not exists (select 1 from lignes_vendues lv join contrats c on c.id = lv.contrat_id join sponsors s on s.id = c.sponsor_id
                 where lv.produit_id = v_pt and lv.statut not in ('annule', 'termine')
                   and replace(lower(sans_accent(s.nom)), '-', ' ') like '%enfin endlich%') then
    select id into v_sponsor from sponsors where replace(lower(sans_accent(nom)), '-', ' ') like '%enfin endlich%' limit 1;
    if v_sponsor is null then insert into sponsors (nom) values ('Enfin-Endlich') returning id into v_sponsor; end if;
    insert into lignes_vendues (contrat_id, produit_id, type_vente, duree_s, avec_son, consignes, statut, validee, priorite)
    values (contrat_pour(v_sponsor, v_saison), v_pt, 'saison', 10, true,
            'Visuel Colosseo : Enfin-Endlich_Video_16-9_SON_OK (ajouté d''après la playlist Colosseo)', 'vendu', true, 375);
  end if;

  drop function pt_ligne(text);
end $x$;

-- Résultat : la liste dans l'ordre de la fiche (groupes son / anneau, puis ordre de diffusion)
select l.priorite as "Ordre", s.nom as "Sponsor",
       case when l.avec_son then 'son' else '-' end as "Son",
       case when l.ligne_couplee_id is not null then 'anneau' else '-' end as "Anneau",
       case when l.suspendue then 'désactivé' when l.validee then 'à l''écran' else 'PAS à l''écran' end as "État",
       l.type_vente as "Quand", l.duree_s as "Durée"
from lignes_vendues l join contrats c on c.id = l.contrat_id join sponsors s on s.id = c.sponsor_id
where l.produit_id = (select id from produits where nom = 'Pub pause tiers') and l.statut not in ('annule', 'termine')
order by l.avec_son desc, (l.ligne_couplee_id is null), l.priorite nulls last;


-- #####################################################################
-- 63_leguriviera_nettoyage.sql
-- #####################################################################
-- =====================================================================
-- 63 — Leguriviera (Pub pause tiers) : seulement « Spot chef » et « Spot normal »
-- À exécuter sur la VRAIE base, en un seul bloc. Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (20.10.2026) : « leguriviera c'est soit spot chef soit spot normal ». Il y avait 4 lignes :
--   · au match, 10 matchs, « dates spot chef »    → gardée, visuel « Spot chef »
--   · au match, 13 matchs, « dates spot normal »  → gardée, visuel « Spot normal »
--   · au match, 1 match (29.09, passé), sans durée, venue d'une demande → retirée
--   · saison, pas à l'écran, aucun match, venue d'une demande          → retirée
-- Retirée = comme « Retirer de ce produit » (terminée, reste dans l'historique ; la demande n'est pas touchée).
-- Les noms de visuels reprennent la migration 54 (pas exécutée ou sans effet : les lignes n'avaient aucun visuel).
do $x$
declare
  l record;
  v_nom text;
begin
  -- 1. lignes en trop : ni « chef » ni « normal » dans les remarques
  update lignes_vendues lv set statut = 'termine', date_fin = least(coalesce(lv.date_fin, current_date - 1), current_date - 1)
  from contrats c, sponsors s
  where c.id = lv.contrat_id and s.id = c.sponsor_id and s.nom ilike '%leguriviera%'
    and lv.produit_id = (select id from produits where nom = 'Pub pause tiers')
    and lv.statut not in ('annule', 'termine')
    and coalesce(lv.consignes, '') not ilike '%spot chef%' and coalesce(lv.consignes, '') not ilike '%spot normal%';

  -- 2. visuels « Spot chef » / « Spot normal » (sans fichier, validés : contrôle désactivé le temps de l'ajout)
  alter table assets disable trigger assets_avant;
  for l in
    select lv.id, lv.consignes from lignes_vendues lv
    join contrats c on c.id = lv.contrat_id join sponsors s on s.id = c.sponsor_id
    where s.nom ilike '%leguriviera%' and lv.produit_id = (select id from produits where nom = 'Pub pause tiers')
      and lv.statut not in ('annule', 'termine')
  loop
    v_nom := case when l.consignes ilike '%spot chef%' then 'Spot chef' when l.consignes ilike '%spot normal%' then 'Spot normal' end;
    continue when v_nom is null
      or exists (select 1 from assets where ligne_id = l.id and nom_visuel = v_nom and statut = 'valide');
    insert into assets (ligne_id, nom_visuel, statut, valide_le, version)
    values (l.id, v_nom, 'valide', now(),
            coalesce((select max(version) from assets where ligne_id = l.id and variante is null), 0) + 1);
  end loop;
  alter table assets enable trigger assets_avant;
end $x$;

select l.priorite as "Ordre", a.nom_visuel as "Visuel", l.duree_s as "Durée",
       (select count(*) from lignes_matchs lm where lm.ligne_id = l.id) as "Matchs"
from lignes_vendues l
join contrats c on c.id = l.contrat_id join sponsors s on s.id = c.sponsor_id
left join assets a on a.ligne_id = l.id and a.statut = 'valide'
where s.nom ilike '%leguriviera%' and l.produit_id = (select id from produits where nom = 'Pub pause tiers')
  and l.statut not in ('annule', 'termine')
order by l.priorite;


-- #####################################################################
-- 64_video_par_match.sql
-- #####################################################################
-- =====================================================================
-- 64 — Vidéo différente à chaque match (Spot chef de Leguriviera), déposée le jour même
-- À exécuter sur la base de TEST puis sur la VRAIE base. Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (21.10.2026) : « spot chef, il nous donne le spot le jour même et il change selon les chefs » ; c'est le
-- Sponsoring qui transmet la vidéo. Une diffusion en `regle_rotation = 'par_match'` reçoit UNE vidéo par match
-- (assets.match_id) : choisir_asset la prend pour ce match (sinon le visuel général, ex. « Spot chef »).
-- Le Sponsoring (page Demandes) et la Régie (Match du jour) la déposent via la RPC deposer_video_match :
-- seulement sur une diffusion « par match », pour un de SES matchs. Validée tout de suite (la Régie la voit et la
-- met dans Colosseo), aussi dans le dossier du sponsor.

-- 1. Validation d'un visuel : aussi permise quand c'est la RPC deposer_video_match qui le fait
create or replace function tg_asset_avant() returns trigger
language plpgsql security definer set search_path = public as $$
declare r role_app;
begin
  select role into r from profiles where id = auth.uid();

  if tg_op = 'INSERT' then
    select coalesce(max(version), 0) + 1 into new.version
    from assets where ligne_id = new.ligne_id and coalesce(variante, '') = coalesce(new.variante, '');
    new.statut := 'a_valider';
  end if;

  if tg_op = 'UPDATE' and new.statut is distinct from old.statut then
    if new.statut in ('valide', 'refuse') and coalesce(r::text, '') not in ('regie', 'admin')
       and coalesce(current_setting('outil.depot_video_match', true), '') <> 'oui' then
      raise exception 'Seule la Régie peut valider ou refuser un fichier';
    end if;
    if new.statut = 'refuse' and coalesce(new.motif_refus, '') = '' then
      raise exception 'Un motif est obligatoire pour refuser un fichier';
    end if;
    if new.statut in ('valide', 'refuse') then
      new.valide_par := auth.uid();
      new.valide_le  := now();
    end if;
  end if;

  new.conformite := controler_asset(new);
  return new;
end $$;

-- 2. Déposer la vidéo d'un match (Sponsoring, Régie, admin)
create or replace function deposer_video_match(p_ligne uuid, p_match uuid, p_chemin text, p_nom text,
                                               p_mime text default null, p_taille bigint default null,
                                               p_duree numeric default null, p_son boolean default null)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  l       lignes_vendues;
  v_asset uuid;
  v_sponsor uuid;
begin
  if not a_role('sponsoring', 'regie', 'admin') then raise exception 'Accès refusé'; end if;
  select * into l from lignes_vendues where id = p_ligne;
  if not found or l.regle_rotation <> 'par_match' then
    raise exception 'Cette diffusion n''a pas de vidéo par match';
  end if;
  if not exists (select 1 from matchs_de_ligne(p_ligne) x where x.match_id = p_match) then
    raise exception 'Ce match ne fait pas partie de cette diffusion';
  end if;
  if coalesce(p_chemin, '') = '' then raise exception 'Fichier manquant'; end if;

  insert into assets (ligne_id, match_id, nom_visuel, storage_path, mime, taille_octets, duree_s, avec_son)
  values (p_ligne, p_match, regexp_replace(p_nom, '\.[^.]+$', ''), p_chemin, p_mime, p_taille, p_duree,
          coalesce(p_son, l.avec_son))
  returning id into v_asset;
  perform set_config('outil.depot_video_match', 'oui', true);     -- le temps de cette transaction seulement
  update assets set statut = 'valide' where id = v_asset;          -- archive la vidéo précédente de CE match
  perform set_config('outil.depot_video_match', '', true);

  select c.sponsor_id into v_sponsor from contrats c where c.id = l.contrat_id;
  begin
    insert into documents_sponsors (sponsor_id, produit_id, role, nom, storage_path, mime, taille_octets, notes)
    values (v_sponsor, l.produit_id, 'visuel', p_nom, p_chemin, p_mime, p_taille,
            'Vidéo du match du ' || (select to_char(date_heure at time zone 'Europe/Zurich', 'DD.MM.YYYY') from matchs where id = p_match));
  exception when others then null;                                  -- dossier sponsor : facultatif
  end;
  return v_asset;
end $$;
grant execute on function deposer_video_match(uuid, uuid, text, text, text, bigint, numeric, boolean) to authenticated;

-- 3. Leguriviera « Spot chef » : une vidéo par match
update lignes_vendues lv set regle_rotation = 'par_match'
from contrats c, sponsors s
where c.id = lv.contrat_id and s.id = c.sponsor_id and s.nom ilike '%leguriviera%'
  and lv.produit_id = (select id from produits where nom = 'Pub pause tiers')
  and lv.statut not in ('annule', 'termine') and lv.consignes ilike '%spot chef%'
  and lv.regle_rotation <> 'par_match';

select s.nom as "Sponsor", lv.consignes as "Remarque", lv.regle_rotation as "Règle",
       (select count(*) from lignes_matchs lm where lm.ligne_id = lv.id) as "Matchs"
from lignes_vendues lv join contrats c on c.id = lv.contrat_id join sponsors s on s.id = c.sponsor_id
where lv.regle_rotation = 'par_match' and lv.statut not in ('annule', 'termine');


-- #####################################################################
-- 65_reseaux_sociaux.sql
-- #####################################################################
-- =====================================================================
-- 65 — Digital : « Réseaux sociaux » (posts sponsorisés : GAMEDAY, MVP, STATISTIQUES, FIN DE TIERS, LINEUP)
-- À exécuter sur la base de TEST puis sur la VRAIE base (après la 55). Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (22.10.2026, capture d'Airtable) : à chaque match, des types de posts ; chacun peut avoir un sponsor (ou rester
-- libre), vendu à la saison (Alloboissons GAMEDAY, Rouvinez MVP) ou pour certains matchs. Traité par une personne hors
-- Régie : pas dans Match du jour. Accès « reseaux » (profiles.espaces) : voit la page Réseaux sociaux.

-- 1. Le produit ------------------------------------------------------------------------
insert into produits (nom, categorie, famille, support, mode_vente, ordre, espace, formats)
select 'Réseaux sociaux', 'Digital', 'exclusif', 'Réseaux sociaux', 'saison'::mode_vente, 203, 'digital',
       '{png,jpg,jpeg,svg,pdf,ai,eps}'::text[]
where not exists (select 1 from produits where nom = 'Réseaux sociaux');
update produits set espace = 'digital' where nom = 'Réseaux sociaux';

-- 2. Types de posts (réglables) -----------------------------------------------------------
create table if not exists types_posts (
  id     uuid primary key default gen_random_uuid(),
  nom    text not null unique,
  ordre  int not null default 100,
  actif  boolean not null default true
);
alter table types_posts enable row level security;
drop policy if exists types_posts_lecture on types_posts;
drop policy if exists types_posts_ecriture on types_posts;
create policy types_posts_lecture on types_posts for select to authenticated using (est_membre());
create policy types_posts_ecriture on types_posts for all to authenticated
  using (a_role('regie', 'admin')) with check (a_role('regie', 'admin'));
insert into types_posts (nom, ordre) values
  ('GAMEDAY', 10), ('MVP', 20), ('STATISTIQUES', 30), ('FIN DE TIERS', 40), ('LINEUP', 50)
on conflict (nom) do nothing;

-- 3. Colonnes : type de post d'un élément, types demandés -------------------------------------
alter table digital_elements add column if not exists type_post text;
alter table demandes_produits add column if not exists types_posts text[];

-- 4. Qui a l'accès « Réseaux sociaux » : les admins (à ajouter à la personne qui publie) ---------
-- (pas de case « Publié » ni de lien : retirés à la demande de Léa le 22.10.2026)
update profiles set espaces = array_append(espaces, 'reseaux')
where role::text = 'admin' and not ('reseaux' = any (espaces));

-- 6. Traiter une demande « Réseaux sociaux » : un élément par type de post (saison : sans match ; au match : par match)
create or replace function traiter_digital(p_demande uuid, p_produit uuid, p_suite text, p_fichiers jsonb default '[]')
returns jsonb
language plpgsql
set search_path = public
as $$
declare
  d          demandes;
  dp         demandes_produits;
  pr         produits;
  v_sponsor  uuid;
  n          int := 0;
  v_traitee  boolean := false;
  v_reseaux  boolean;
begin
  if not a_role('regie', 'admin') then raise exception 'Seule la Régie / l''admin peut traiter une demande'; end if;
  select * into d from demandes where id = p_demande for update;
  if not found then raise exception 'Demande introuvable'; end if;
  select * into dp from demandes_produits where demande_id = p_demande and produit_id = p_produit;
  if not found then raise exception 'Ce produit ne fait pas partie de la demande'; end if;
  if dp.traite_le is not null then raise exception 'Ce produit a déjà été traité pour cette demande'; end if;
  select * into pr from produits where id = p_produit and espace = 'digital';
  if not found then raise exception 'Ce n''est pas un produit Digital'; end if;
  p_fichiers := coalesce(p_fichiers, '[]'::jsonb);
  v_reseaux := pr.nom ilike 'r_seaux%';

  if p_suite = 'ajoute' then
    v_sponsor := sponsor_de_demande(p_demande);
    if v_reseaux then
      if coalesce(array_length(dp.types_posts, 1), 0) = 0 then raise exception 'Aucun type de post dans la demande'; end if;
      if dp.type_vente = 'match' then
        insert into digital_elements (produit_id, sponsor_id, demande_id, match_id, type_post, fichiers, remarque)
        select pr.id, v_sponsor, p_demande, m.id, t, p_fichiers,
               nullif(concat_ws(E'\n', dp.remarque_sponsoring, dp.remarque_regie), '')
        from matchs m, unnest(dp.types_posts) t
        where (m.date_heure at time zone 'Europe/Zurich')::date = any (dp.dates_matchs);
      else
        insert into digital_elements (produit_id, sponsor_id, demande_id, type_post, fichiers, remarque)
        select pr.id, v_sponsor, p_demande, t, p_fichiers,
               nullif(concat_ws(E'\n', dp.remarque_sponsoring, dp.remarque_regie), '')
        from unnest(dp.types_posts) t;
      end if;
    elsif dp.type_vente = 'match' then
      insert into digital_elements (produit_id, sponsor_id, demande_id, match_id, format, fichiers, remarque)
      select pr.id, v_sponsor, p_demande, m.id, dp.format, p_fichiers,
             nullif(concat_ws(E'\n', dp.remarque_sponsoring, dp.remarque_regie), '')
      from matchs m where (m.date_heure at time zone 'Europe/Zurich')::date = any (dp.dates_matchs);
    else
      insert into digital_elements (produit_id, sponsor_id, demande_id, du, au, joueur_id, fichiers, remarque)
      values (pr.id, v_sponsor, p_demande, dp.du, dp.au, dp.joueur_id, p_fichiers,
              nullif(concat_ws(E'\n', dp.remarque_sponsoring, dp.remarque_regie), ''));
    end if;
    get diagnostics n = row_count;
    if n = 0 then raise exception 'Aucun match du calendrier ne correspond aux dates de la demande'; end if;

  elsif p_suite in ('visuel', 'retire') then
    v_sponsor := d.sponsor_id;
    update digital_elements e
    set fichiers = case when p_suite = 'visuel' then p_fichiers else e.fichiers end,
        fait     = case when p_suite = 'visuel' and not v_reseaux then '{}'::jsonb else e.fait end,
        statut   = case when p_suite = 'retire' then 'retire' else e.statut end
    where e.produit_id = pr.id and e.sponsor_id = v_sponsor and e.statut = 'actif'
      and (not v_reseaux or coalesce(array_length(dp.types_posts, 1), 0) = 0 or e.type_post = any (dp.types_posts))
      and (dp.type_vente <> 'match' or e.match_id is null
           or e.match_id in (select m.id from matchs m
                             where (m.date_heure at time zone 'Europe/Zurich')::date = any (dp.dates_matchs)));
    get diagnostics n = row_count;
    if n = 0 then raise exception '% n''a pas « % » en cours (ou pas pour ces matchs)', coalesce((select nom from sponsors where id = v_sponsor), 'Ce sponsor'), pr.nom; end if;

  elsif p_suite <> 'ignore' then
    raise exception 'Action inconnue : %', p_suite;
  end if;

  update demandes_produits set suite = p_suite, traite_le = now(), traite_par = auth.uid()
  where demande_id = p_demande and produit_id = p_produit;

  if d.statut <> 'traitee'
     and not exists (select 1 from demandes_produits where demande_id = p_demande and traite_le is null) then
    update demandes set statut = 'traitee' where id = p_demande;
    v_traitee := true;
  end if;
  return jsonb_build_object('elements', n, 'demande_traitee', v_traitee);
end $$;

-- 7. Ce qui existe déjà (capture Airtable) : Alloboissons GAMEDAY et Rouvinez MVP, à la saison (vraie base)
do $x$
declare
  v_pr uuid := (select id from produits where nom = 'Réseaux sociaux');
  r record;
  v_sponsor uuid;
begin
  for r in select * from (values ('Alloboissons', 'GAMEDAY'), ('Rouvinez', 'MVP')) as v(sponsor, type_post) loop
    select id into v_sponsor from sponsors where lower(sans_accent(nom)) like lower(sans_accent(r.sponsor)) || '%' order by created_at limit 1;
    continue when v_sponsor is null;                                          -- base de test : rien
    insert into digital_elements (produit_id, sponsor_id, type_post, remarque)
    select v_pr, v_sponsor, r.type_post, 'Repris d''Airtable'
    where not exists (select 1 from digital_elements where produit_id = v_pr and sponsor_id = v_sponsor
                        and type_post = r.type_post and statut = 'actif');
  end loop;
end $x$;

select t.nom as "Type de post",
       coalesce(string_agg(s.nom || case when e.match_id is null then ' (saison)' else '' end, ', '), 'libre') as "Sponsors"
from types_posts t
left join digital_elements e on e.type_post = t.nom and e.statut = 'actif'
  and e.produit_id = (select id from produits where nom = 'Réseaux sociaux')
left join sponsors s on s.id = e.sponsor_id
group by t.nom, t.ordre order by t.ordre;


-- #####################################################################
-- 66_jeux_app.sql
-- #####################################################################
-- =====================================================================
-- 66 — Digital : « Jeux app » (Jeu MVP, Pronostics, Quiz, Sondage… sponsorisés dans l'app)
-- À exécuter APRÈS la 65, sur la base de TEST puis sur la VRAIE base. Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (22.10.2026, option A) : comme les Réseaux sociaux — des emplacements dans l'app, un sponsor chacun, vendus
-- plutôt à la saison (ou pour certains matchs). Rouvinez a le Jeu MVP à la saison (en plus de son post MVP).
-- La liste réglable `types_posts` sert aux deux produits : colonne `liste` = 'reseaux' ou 'app'.

-- 1. Le produit ------------------------------------------------------------------------------
update produits set nom = 'Jeux app' where nom = 'Jeux et onglets app';   -- ancien nom (si déjà exécutée)
insert into produits (nom, categorie, famille, support, mode_vente, ordre, espace, formats)
select 'Jeux app', 'Digital', 'exclusif', 'App', 'saison'::mode_vente, 204, 'digital',
       '{png,jpg,jpeg,svg,pdf,ai,eps}'::text[]
where not exists (select 1 from produits where nom = 'Jeux app');
update produits set espace = 'digital' where nom = 'Jeux app';

-- 2. Une liste par produit -------------------------------------------------------------------
alter table types_posts add column if not exists liste text not null default 'reseaux';
insert into types_posts (nom, ordre, liste) values
  ('Jeu MVP', 10, 'app'), ('Pronostics', 20, 'app'), ('Quiz', 30, 'app'), ('Sondage', 40, 'app')
on conflict (nom) do nothing;

-- 3. traiter_digital : « Jeux app » se traite comme les Réseaux sociaux (un élément par emplacement)
do $x$
declare src text;
begin
  select pg_get_functiondef('traiter_digital(uuid, uuid, text, jsonb)'::regprocedure) into src;
  if position('jeux%' in src) = 0 then
    src := replace(src, $r$v_reseaux := pr.nom ilike 'r_seaux%';$r$,
                        $r$v_reseaux := pr.nom ilike 'r_seaux%' or pr.nom ilike 'jeux%';$r$);
    execute src;
  end if;
end $x$;

-- 4. Rouvinez : Jeu MVP à la saison (vraie base ; base de test : rien)
do $x$
declare
  v_pr uuid := (select id from produits where nom = 'Jeux app');
  v_sponsor uuid := (select id from sponsors where lower(sans_accent(nom)) like 'rouvinez%' order by created_at limit 1);
begin
  if v_sponsor is not null then
    insert into digital_elements (produit_id, sponsor_id, type_post, remarque)
    select v_pr, v_sponsor, 'Jeu MVP', 'Repris (Léa, 22.10.2026)'
    where not exists (select 1 from digital_elements where produit_id = v_pr and sponsor_id = v_sponsor
                        and type_post = 'Jeu MVP' and statut = 'actif');
  end if;
end $x$;

select t.liste as "Liste", t.nom as "Emplacement",
       coalesce(string_agg(s.nom || case when e.match_id is null then ' (saison)' else '' end, ', '), 'libre') as "Sponsors"
from types_posts t
left join digital_elements e on e.type_post = t.nom and e.statut = 'actif'
left join sponsors s on s.id = e.sponsor_id
group by t.liste, t.nom, t.ordre order by t.liste, t.ordre;


-- #####################################################################
-- 67_visuels_manquants.sql
-- #####################################################################
-- =====================================================================
-- 67 — Visuels manquants : le Sponsoring dépose le visuel d'une diffusion qui n'en a pas
-- À exécuter sur la base de TEST puis sur la VRAIE base. Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (26.10.2026, option B) : des diffusions importées d'Airtable n'ont jamais reçu leur visuel (ex. Garage Klaus,
-- Sponsor du match). La page Demandes liste ces « visuels manquants » ; le Sponsoring y dépose le fichier sans faire
-- de demande. Le visuel est validé tout de suite (comme le Spot chef, migration 64 : même réglage de transaction
-- `outil.depot_video_match` lu par tg_asset_avant), rangé dans le dossier du sponsor, et si la diffusion passe déjà
-- (à la saison), une tâche « Pour ce soir » prévient la Régie au prochain match (sinon : son « Ajouter » de Match du
-- jour montre déjà le visuel).

create or replace function deposer_visuel_manquant(p_ligne uuid, p_chemin text, p_nom text,
                                                   p_mime text default null, p_taille bigint default null,
                                                   p_largeur int default null, p_hauteur int default null,
                                                   p_duree numeric default null, p_son boolean default null)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  l         lignes_vendues;
  v_asset   uuid;
  v_sponsor uuid;
  v_nom_sp  text;
  v_produit text;
  v_match   uuid;
begin
  if not a_role('sponsoring', 'regie', 'admin') then raise exception 'Accès refusé'; end if;
  select * into l from lignes_vendues where id = p_ligne;
  if not found or l.statut in ('annule', 'termine') then raise exception 'Cette diffusion n''est plus en cours'; end if;
  if coalesce(p_chemin, '') = '' then raise exception 'Fichier manquant'; end if;

  insert into assets (ligne_id, nom_visuel, storage_path, mime, taille_octets, largeur_px, hauteur_px, duree_s, avec_son)
  values (p_ligne, regexp_replace(p_nom, '\.[^.]+$', ''), p_chemin, p_mime, p_taille, p_largeur, p_hauteur, p_duree,
          coalesce(p_son, l.avec_son))
  returning id into v_asset;
  perform set_config('outil.depot_video_match', 'oui', true);     -- le temps de cette transaction seulement
  update assets set statut = 'valide' where id = v_asset;          -- archive l'ancien, enlève « visuel attendu »
  perform set_config('outil.depot_video_match', '', true);

  -- durée / son lus dans la vidéo : repris sur la diffusion s'ils n'étaient pas connus
  update lignes_vendues set duree_s = coalesce(duree_s, p_duree), avec_son = coalesce(avec_son, p_son)
  where id = p_ligne and (duree_s is null or avec_son is null);

  select c.sponsor_id, s.nom into v_sponsor, v_nom_sp
  from contrats c join sponsors s on s.id = c.sponsor_id where c.id = l.contrat_id;
  select nom into v_produit from produits where id = l.produit_id;
  begin
    insert into documents_sponsors (sponsor_id, produit_id, role, nom, storage_path, mime, taille_octets, notes)
    values (v_sponsor, l.produit_id, 'visuel', p_nom, p_chemin, p_mime, p_taille, 'Visuel manquant déposé');
  exception when others then null;                                  -- dossier sponsor : facultatif
  end;

  -- passe déjà (un match passé où il était prévu / diffusé) : la Régie doit le changer dans Colosseo → tâche
  -- au prochain match (aujourd'hui compris) où cette diffusion passe
  if exists (select 1 from passages p join matchs m on m.id = p.match_id
             where p.ligne_id = p_ligne and m.date_heure < now() and p.statut in ('prevu', 'diffuse')) then
    select m.id into v_match from passages p join matchs m on m.id = p.match_id
    where p.ligne_id = p_ligne and m.date_heure >= date_trunc('day', now()) and p.statut in ('prevu', 'diffuse')
    order by m.date_heure limit 1;
    if v_match is not null then
      begin
        insert into notes_match (match_id, type, texte)
        values (v_match, 'tache', 'Nouveau visuel reçu : ' || coalesce(v_nom_sp, '?') || ' · ' || coalesce(v_produit, '?')
                || ' (« ' || p_nom || ' ») — à mettre dans Colosseo (fichier sur la fiche du produit)');
      exception when others then null;                                -- « Pour ce soir » : facultatif
      end;
    end if;
  end if;
  return v_asset;
end $$;
grant execute on function deposer_visuel_manquant(uuid, text, text, text, bigint, int, int, numeric, boolean) to authenticated;

select 'deposer_visuel_manquant installée' as "Résultat";


-- #####################################################################
-- 68_sponsor_du_match_anneau.sql
-- #####################################################################
-- =====================================================================
-- 68 — Sponsor du match : vidéo vidéotron + anneau LED complet (facultatif), comme la Pub pause tiers
-- À exécuter APRÈS la 67, sur la base de TEST puis sur la VRAIE base. Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (27.10.2026) : le sponsor du match a une vidéo sur le vidéotron, plus l'anneau LED complet (pas obligatoire),
-- « comme pour la Pub pause tiers ». Le produit était « Multi-supports » : la migration 35 (avec / sans anneau LED
-- pour tout le vidéotron) ne l'avait pas pris. Il devient « Vidéotron » (question du son, durée lue dans la vidéo)
-- et propose « Avec / sans anneau LED » dans la demande, avec le visuel de l'anneau (produit technique inactif
-- « Anneau LED couplé », jamais affiché). L'action scene « Sponsor du match » n'est pas touchée.

-- 1. Le produit ------------------------------------------------------------------------------
update produits
set support = 'Vidéotron',
    lie_a_produit_id = (select id from produits where nom = 'Anneau LED couplé'),
    formats = '{png,jpg,jpeg,mp4,mov}'::text[]
where nom = 'Sponsor du match'
  and exists (select 1 from produits where nom = 'Anneau LED couplé');

-- 2. Visuels manquants (67) : visuel de l'anneau LED déposé → la tâche « Pour ce soir » et le dossier du sponsor
--    parlent du produit de base (« Sponsor du match · anneau LED »), jamais du produit technique de l'anneau
create or replace function deposer_visuel_manquant(p_ligne uuid, p_chemin text, p_nom text,
                                                   p_mime text default null, p_taille bigint default null,
                                                   p_largeur int default null, p_hauteur int default null,
                                                   p_duree numeric default null, p_son boolean default null)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  l         lignes_vendues;
  v_asset   uuid;
  v_sponsor uuid;
  v_nom_sp  text;
  v_produit text;
  v_prod_id uuid;
  v_match   uuid;
begin
  if not a_role('sponsoring', 'regie', 'admin') then raise exception 'Accès refusé'; end if;
  select * into l from lignes_vendues where id = p_ligne;
  if not found or l.statut in ('annule', 'termine') then raise exception 'Cette diffusion n''est plus en cours'; end if;
  if coalesce(p_chemin, '') = '' then raise exception 'Fichier manquant'; end if;

  insert into assets (ligne_id, nom_visuel, storage_path, mime, taille_octets, largeur_px, hauteur_px, duree_s, avec_son)
  values (p_ligne, regexp_replace(p_nom, '\.[^.]+$', ''), p_chemin, p_mime, p_taille, p_largeur, p_hauteur, p_duree,
          coalesce(p_son, l.avec_son))
  returning id into v_asset;
  perform set_config('outil.depot_video_match', 'oui', true);     -- le temps de cette transaction seulement
  update assets set statut = 'valide' where id = v_asset;          -- archive l'ancien, enlève « visuel attendu »
  perform set_config('outil.depot_video_match', '', true);

  -- durée / son lus dans la vidéo : repris sur la diffusion s'ils n'étaient pas connus
  update lignes_vendues set duree_s = coalesce(duree_s, p_duree), avec_son = coalesce(avec_son, p_son)
  where id = p_ligne and (duree_s is null or avec_son is null);

  select c.sponsor_id, s.nom into v_sponsor, v_nom_sp
  from contrats c join sponsors s on s.id = c.sponsor_id where c.id = l.contrat_id;
  -- anneau couplé (produit inactif) : on nomme le produit de base
  select case when p.actif then p.nom else coalesce(b.nom || ' · anneau LED', 'Anneau LED') end,
         case when p.actif then p.id else b.produit_id end
  into v_produit, v_prod_id
  from produits p
  left join lateral (select pb.nom, lb.produit_id from lignes_vendues lb join produits pb on pb.id = lb.produit_id
                     where lb.id = l.ligne_couplee_id) b on true
  where p.id = l.produit_id;
  begin
    insert into documents_sponsors (sponsor_id, produit_id, role, nom, storage_path, mime, taille_octets, notes)
    values (v_sponsor, coalesce(v_prod_id, l.produit_id), 'visuel', p_nom, p_chemin, p_mime, p_taille,
            'Visuel manquant déposé');
  exception when others then null;                                  -- dossier sponsor : facultatif
  end;

  -- passe déjà (un match passé où il était prévu / diffusé) : la Régie doit le changer dans Colosseo → tâche
  -- au prochain match (aujourd'hui compris) où cette diffusion passe
  if exists (select 1 from passages p join matchs m on m.id = p.match_id
             where p.ligne_id = p_ligne and m.date_heure < now() and p.statut in ('prevu', 'diffuse')) then
    select m.id into v_match from passages p join matchs m on m.id = p.match_id
    where p.ligne_id = p_ligne and m.date_heure >= date_trunc('day', now()) and p.statut in ('prevu', 'diffuse')
    order by m.date_heure limit 1;
    if v_match is not null then
      begin
        insert into notes_match (match_id, type, texte)
        values (v_match, 'tache', 'Nouveau visuel reçu : ' || coalesce(v_nom_sp, '?') || ' · ' || coalesce(v_produit, '?')
                || ' (« ' || p_nom || ' ») — à mettre dans Colosseo (fichier sur la fiche du produit)');
      exception when others then null;                                -- « Pour ce soir » : facultatif
      end;
    end if;
  end if;
  return v_asset;
end $$;
grant execute on function deposer_visuel_manquant(uuid, text, text, text, bigint, int, int, numeric, boolean) to authenticated;

-- 3. Téléverbier : sponsor du match vendredi, avec l'anneau LED (Léa, 27.10.2026) → anneau couplé créé sur ses
--    Sponsor du match à venir qui n'en ont pas ; son visuel se dépose ensuite dans Demandes → « Visuels manquants »
do $x$
declare
  v_anneau_pr uuid := (select id from produits where nom = 'Anneau LED couplé');
  r record;
  v_anneau uuid;
begin
  if v_anneau_pr is null then return; end if;
  for r in
    select lv.* from lignes_vendues lv
    join contrats c on c.id = lv.contrat_id join sponsors s on s.id = c.sponsor_id
    where lower(sans_accent(s.nom)) like '%verbier%'
      and lv.produit_id = (select id from produits where nom = 'Sponsor du match')
      and lv.statut not in ('annule', 'termine') and lv.ligne_couplee_id is null
      and exists (select 1 from lignes_matchs lm join matchs m on m.id = lm.match_id
                  where lm.ligne_id = lv.id and m.date_heure >= date_trunc('day', now()))
  loop
    insert into lignes_vendues (contrat_id, produit_id, type_vente, duree_s, avec_son, consignes, statut,
                                ligne_couplee_id, validee)
    values (r.contrat_id, v_anneau_pr, r.type_vente, r.duree_s, false, 'Couplé à : Sponsor du match', 'vendu',
            r.id, true)
    returning id into v_anneau;
    insert into lignes_matchs (ligne_id, match_id) select v_anneau, match_id from lignes_matchs where ligne_id = r.id;
    update lignes_vendues set ligne_couplee_id = v_anneau where id = r.id;
  end loop;
end $x$;

select p.nom as "Produit", p.support as "Écran",
       (select nom from produits a where a.id = p.lie_a_produit_id) as "Anneau LED",
       (select string_agg(s.nom || ' · ' || to_char(m.date_heure at time zone 'Europe/Zurich', 'DD.MM')
                          || case when lv.ligne_couplee_id is not null then ' · avec anneau LED' else '' end, ', ')
        from lignes_vendues lv join contrats c on c.id = lv.contrat_id join sponsors s on s.id = c.sponsor_id
        join lignes_matchs lm on lm.ligne_id = lv.id join matchs m on m.id = lm.match_id
        where lv.produit_id = p.id and lv.statut not in ('annule', 'termine')
          and m.date_heure >= date_trunc('day', now())) as "Sponsors du match à venir"
from produits p where p.nom = 'Sponsor du match';


-- #####################################################################
-- 69_visuels_manquants_plusieurs.sql
-- #####################################################################
-- =====================================================================
-- 69 — Visuels manquants : plusieurs fichiers d'un coup (une version par fichier)
-- À exécuter APRÈS la 68, sur la base de TEST puis sur la VRAIE base. Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (27.10.2026) : pouvoir glisser plusieurs fichiers dans « Visuels manquants » (ex. vidéo FR + DE). Valider un
-- visuel archive l'ancien de la MÊME version (tg_asset_apres) : chaque fichier reçoit donc sa version (FR / DE lue
-- dans le nom, sinon V1, V2…) pour qu'ils restent tous. Un seul fichier : pas de version (comme avant).
-- Nouvelle signature (p_variante) : l'ancienne est supprimée pour éviter deux fonctions du même nom.

drop function if exists deposer_visuel_manquant(uuid, text, text, text, bigint, int, int, numeric, boolean);

create or replace function deposer_visuel_manquant(p_ligne uuid, p_chemin text, p_nom text,
                                                   p_mime text default null, p_taille bigint default null,
                                                   p_largeur int default null, p_hauteur int default null,
                                                   p_duree numeric default null, p_son boolean default null,
                                                   p_variante text default null)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  l         lignes_vendues;
  v_asset   uuid;
  v_sponsor uuid;
  v_nom_sp  text;
  v_produit text;
  v_prod_id uuid;
  v_match   uuid;
begin
  if not a_role('sponsoring', 'regie', 'admin') then raise exception 'Accès refusé'; end if;
  select * into l from lignes_vendues where id = p_ligne;
  if not found or l.statut in ('annule', 'termine') then raise exception 'Cette diffusion n''est plus en cours'; end if;
  if coalesce(p_chemin, '') = '' then raise exception 'Fichier manquant'; end if;

  insert into assets (ligne_id, nom_visuel, variante, storage_path, mime, taille_octets, largeur_px, hauteur_px,
                      duree_s, avec_son)
  values (p_ligne, regexp_replace(p_nom, '\.[^.]+$', ''), nullif(trim(p_variante), ''), p_chemin, p_mime, p_taille,
          p_largeur, p_hauteur, p_duree, coalesce(p_son, l.avec_son))
  returning id into v_asset;
  perform set_config('outil.depot_video_match', 'oui', true);     -- le temps de cette transaction seulement
  update assets set statut = 'valide' where id = v_asset;          -- archive l'ancien de cette version
  perform set_config('outil.depot_video_match', '', true);

  -- durée / son lus dans la vidéo : repris sur la diffusion s'ils n'étaient pas connus
  update lignes_vendues set duree_s = coalesce(duree_s, p_duree), avec_son = coalesce(avec_son, p_son)
  where id = p_ligne and (duree_s is null or avec_son is null);

  select c.sponsor_id, s.nom into v_sponsor, v_nom_sp
  from contrats c join sponsors s on s.id = c.sponsor_id where c.id = l.contrat_id;
  -- anneau couplé (produit inactif) : on nomme le produit de base
  select case when p.actif then p.nom else coalesce(b.nom || ' · anneau LED', 'Anneau LED') end,
         case when p.actif then p.id else b.produit_id end
  into v_produit, v_prod_id
  from produits p
  left join lateral (select pb.nom, lb.produit_id from lignes_vendues lb join produits pb on pb.id = lb.produit_id
                     where lb.id = l.ligne_couplee_id) b on true
  where p.id = l.produit_id;
  begin
    insert into documents_sponsors (sponsor_id, produit_id, role, nom, storage_path, mime, taille_octets, notes)
    values (v_sponsor, coalesce(v_prod_id, l.produit_id), 'visuel', p_nom, p_chemin, p_mime, p_taille,
            'Visuel manquant déposé');
  exception when others then null;                                  -- dossier sponsor : facultatif
  end;

  -- passe déjà : tâche « Pour ce soir » au prochain match (une seule par diffusion et par match)
  if exists (select 1 from passages p join matchs m on m.id = p.match_id
             where p.ligne_id = p_ligne and m.date_heure < now() and p.statut in ('prevu', 'diffuse')) then
    select m.id into v_match from passages p join matchs m on m.id = p.match_id
    where p.ligne_id = p_ligne and m.date_heure >= date_trunc('day', now()) and p.statut in ('prevu', 'diffuse')
    order by m.date_heure limit 1;
    if v_match is not null then
      begin
        insert into notes_match (match_id, type, texte)
        select v_match, 'tache', 'Nouveau visuel reçu : ' || coalesce(v_nom_sp, '?') || ' · ' || coalesce(v_produit, '?')
               || ' — à mettre dans Colosseo (fichier(s) sur la fiche du produit)'
        where not exists (select 1 from notes_match n where n.match_id = v_match and not n.fait
                          and n.texte = 'Nouveau visuel reçu : ' || coalesce(v_nom_sp, '?') || ' · ' || coalesce(v_produit, '?')
                                        || ' — à mettre dans Colosseo (fichier(s) sur la fiche du produit)');
      exception when others then null;                                -- « Pour ce soir » : facultatif
      end;
    end if;
  end if;
  return v_asset;
end $$;
grant execute on function deposer_visuel_manquant(uuid, text, text, text, bigint, int, int, numeric, boolean, text) to authenticated;

select 'deposer_visuel_manquant : plusieurs fichiers possibles' as "Résultat";


-- #####################################################################
-- 70_suppression_digital.sql
-- #####################################################################
-- =====================================================================
-- 70 — Digital : une demande « Suppression » traitée supprime vraiment le produit
-- À exécuter sur la base de TEST puis sur la VRAIE base. Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (27.10.2026, Solsystems sur Jamiro Reber) : « quand il y a une suppression et que tu mets demande traitée, il
-- faut que ça supprime ; on garde juste l'historique sur le sponsor ». Avant : « Marquer comme traitée » ne touchait
-- pas aux éléments Digital (le sponsor restait), et « Retirer » les laissait affichés « retiré : à enlever ».
-- Maintenant : quand une demande « Suppression » passe en « Traitée » (bouton « Supprimer le produit » ou « Marquer
-- comme traitée »), ses produits Digital pas encore traités sont retirés (statut = retire, plus affichés dans les
-- pages Digital ; toujours dans le dossier du sponsor). Les suppressions déjà traitées sont rattrapées ci-dessous.

create or replace function retirer_digital_demande(p_demande uuid)
returns int
language plpgsql security definer set search_path = public as $$
declare
  d  demandes;
  dp record;
  n  int := 0;
  k  int;
begin
  select * into d from demandes where id = p_demande;
  if not found or d.type <> 'suppression' or d.sponsor_id is null then return 0; end if;
  for dp in
    select x.* from demandes_produits x join produits p on p.id = x.produit_id
    where x.demande_id = p_demande and x.traite_le is null and p.espace = 'digital'
  loop
    update digital_elements e set statut = 'retire'
    where e.produit_id = dp.produit_id and e.sponsor_id = d.sponsor_id and e.statut = 'actif'
      and (dp.type_vente is distinct from 'match' or e.match_id is null
           or e.match_id in (select m.id from matchs m
                             where (m.date_heure at time zone 'Europe/Zurich')::date = any (dp.dates_matchs)));
    get diagnostics k = row_count;
    n := n + k;
    update demandes_produits set suite = 'retire', traite_le = now(), traite_par = auth.uid()
    where demande_id = p_demande and produit_id = dp.produit_id;
  end loop;
  return n;
end $$;

create or replace function tg_demande_suppression_traitee()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform retirer_digital_demande(new.id);
  return new;
end $$;

drop trigger if exists demande_suppression_traitee on demandes;
create trigger demande_suppression_traitee
  after update of statut on demandes
  for each row when (new.statut = 'traitee' and old.statut is distinct from 'traitee' and new.type = 'suppression')
  execute function tg_demande_suppression_traitee();

-- rattrapage : suppressions déjà marquées « Traitée » sans avoir retiré le produit (ex. Solsystems · Jamiro Reber)
do $x$
declare r record;
begin
  for r in select distinct d.id from demandes d
           join demandes_produits x on x.demande_id = d.id join produits p on p.id = x.produit_id
           where d.type = 'suppression' and d.statut = 'traitee' and x.traite_le is null and p.espace = 'digital'
  loop
    perform retirer_digital_demande(r.id);
  end loop;
end $x$;

select count(*) || ' élément(s) Digital retiré(s) au total' as "Résultat" from digital_elements where statut = 'retire';


-- #####################################################################
-- 71_ordre_des_versions.sql
-- #####################################################################
-- =====================================================================
-- 71 — Versions à tour de rôle (3 versions ou plus) : le cycle garde l'ordre V1 → V2 → V3
-- À exécuter sur la base de TEST puis sur la VRAIE base. Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (27.10.2026, AHG Cars · Angles match, V1 / V2 / V3) : Match du jour disait « Activer V3 · désactiver V1 » alors
-- qu'après V1 vient V2, et elle avait demandé V2 pour ce soir. Cause : le cycle était construit en mettant la version
-- du premier match en tête, puis les autres dans l'ordre (V2 choisie → V2, V1, V3 : après V1 venait V3).
-- Maintenant : le cycle part de la version choisie et continue dans l'ordre (V2 → V3 → V1 → V2…).
-- 1. langue_un_match_sur_deux corrigée (formulaire « Langue / version » du détail d'une diffusion)
-- 2. AHG Cars · Angles match : V2 ce soir (prochain match), puis V3, puis V1
-- Le résultat liste toutes les diffusions à 3 versions ou plus : ordre, version du prochain match.

create or replace function langue_un_match_sur_deux(p_ligne uuid, p_cible text, p_versions jsonb, p_premiere text)
returns text
language plpgsql
set search_path = public
as $$
declare
  l       lignes_vendues;
  v_cible uuid;
  v       jsonb;
  v_asset uuid;
  v_ordre text[];
  v_i     int;
begin
  if not a_role('regie', 'admin') then raise exception 'Seule la Régie peut régler les versions d''une diffusion'; end if;
  select * into l from lignes_vendues where id = p_ligne;
  if not found then raise exception 'Diffusion introuvable'; end if;
  v_cible := case when p_cible = 'anneau' then l.ligne_couplee_id else p_ligne end;
  if v_cible is null then raise exception 'Cette diffusion n''a pas d''anneau LED'; end if;

  if p_versions is null or jsonb_array_length(p_versions) < 2 then
    update lignes_vendues set regle_rotation = 'unique', ordre_variantes = null, alternance_depart = null where id = v_cible;
    return 'Plus d''alternance de langue';
  end if;

  for v in select * from jsonb_array_elements(p_versions) loop
    if coalesce(trim(v->>'variante'), '') = '' or coalesce(trim(v->>'nom'), '') = '' then
      raise exception 'Chaque version a besoin d''une langue et d''un nom';
    end if;
    select id into v_asset from assets
    where ligne_id = v_cible and lower(trim(nom_visuel)) = lower(trim(v->>'nom')) and statut in ('valide', 'archive')
    order by (statut = 'valide') desc, version desc limit 1;
    if v_asset is null then
      insert into assets (ligne_id, nom_visuel, variante) values (v_cible, trim(v->>'nom'), upper(trim(v->>'variante')))
      returning id into v_asset;
    else
      update assets set variante = upper(trim(v->>'variante')) where id = v_asset;
    end if;
    update assets set statut = 'valide' where id = v_asset and statut <> 'valide';
  end loop;

  -- versions dans l'ordre saisi (version 1, 2, 3…), cycle qui commence par celle du prochain match
  select array_agg(upper(trim(e->>'variante')) order by n) into v_ordre
  from jsonb_array_elements(p_versions) with ordinality t(e, n);
  v_i := coalesce(array_position(v_ordre, upper(trim(p_premiere))), 1);
  v_ordre := v_ordre[v_i:] || v_ordre[:v_i - 1];

  update lignes_vendues set
    regle_rotation = 'alterner', ordre_variantes = v_ordre,
    alternance_depart = (select x.match_id from matchs_de_ligne(v_cible) x join matchs m on m.id = x.match_id
                         where m.date_heure >= date_trunc('day', now()) order by m.date_heure limit 1)
  where id = v_cible;
  return format('Un match sur deux : %s au prochain match', v_ordre[1]);
end $$;

-- AHG Cars · Angles match : V2 au prochain match (ce soir), puis V3, puis V1
do $x$
declare r record;
begin
  for r in select l.id from lignes_vendues l
           join produits p on p.id = l.produit_id
           join contrats c on c.id = l.contrat_id join sponsors s on s.id = c.sponsor_id
           where sans_accent(s.nom) ilike '%ahg%' and p.nom ilike 'Angles%'
             and l.regle_rotation = 'alterner' and l.statut not in ('annule', 'termine')
             and l.ordre_variantes @> array['V1', 'V2', 'V3']
  loop
    -- une version sans visuel validé (archivé) : choisir_asset prenait le dernier visuel validé (V3) à la place
    -- de V2 → on remet en service le dernier visuel archivé de chaque version qui n'en a plus
    perform set_config('outil.depot_video_match', 'oui', true);
    update assets a set statut = 'valide'
    where a.id in (select distinct on (x.variante) x.id from assets x
                   where x.ligne_id = r.id and x.match_id is null and x.statut = 'archive'
                     and x.variante in ('V1', 'V2', 'V3')
                     and not exists (select 1 from assets y where y.ligne_id = r.id and y.match_id is null
                                     and y.statut = 'valide' and y.variante = x.variante)
                   order by x.variante, x.version desc);
    perform set_config('outil.depot_video_match', '', true);
    update lignes_vendues set
      ordre_variantes = array['V2', 'V3', 'V1'] || array(select x from unnest(ordre_variantes) x
                                                         where x not in ('V1', 'V2', 'V3') order by x),
      alternance_depart = (select x.match_id from matchs_de_ligne(r.id) x join matchs m on m.id = x.match_id
                           where m.date_heure >= date_trunc('day', now()) order by m.date_heure limit 1)
    where id = r.id;
  end loop;
end $x$;

-- contrôle : diffusions à 3 versions ou plus, version prévue au prochain match
select s.nom as sponsor, p.nom as produit, array_to_string(l.ordre_variantes, ' → ') as cycle,
       to_char(m.date_heure at time zone 'Europe/Zurich', 'DD.MM.YYYY') as prochain_match,
       a.variante as version_au_prochain_match, a.nom_visuel as visuel,
       (select string_agg(coalesce(v.variante, '?') || ' : ' || v.nom_visuel, ' | ' order by v.variante)
        from assets v where v.ligne_id = l.id and v.statut = 'valide' and v.match_id is null) as visuels_valides
from lignes_vendues l
join produits p on p.id = l.produit_id
join contrats c on c.id = l.contrat_id join sponsors s on s.id = c.sponsor_id
left join lateral (select x.match_id from matchs_de_ligne(l.id) x join matchs mm on mm.id = x.match_id
                   where mm.date_heure >= date_trunc('day', now()) order by mm.date_heure limit 1) pm on true
left join matchs m on m.id = pm.match_id
left join passages ps on ps.ligne_id = l.id and ps.match_id = pm.match_id
left join assets a on a.id = ps.asset_id
where l.regle_rotation = 'alterner' and coalesce(array_length(l.ordre_variantes, 1), 0) >= 3
  and l.statut not in ('annule', 'termine')
order by s.nom, p.nom;


-- #####################################################################
-- 72_ordre_versions_toutes.sql
-- #####################################################################
-- =====================================================================
-- 72 — Versions à tour de rôle : TOUTES les diffusions dans l'ordre V1 → V2 → V3 → V4…
-- À exécuter sur la base de TEST puis sur la VRAIE base, APRÈS la 71. Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (27.10.2026) : « c'est V1, V2, V3, etc. et on recommence ». La 71 ne corrigeait qu'AHG Cars ; ECAB (Pub pause
-- tiers) restait V2 → V1 → V3 → V4. Pour chaque diffusion qui alterne 3 versions ou plus : versions triées
-- (V1, V2, V3…), le cycle commence par la version DÉJÀ prévue au prochain match (rien ne change ce soir), puis
-- continue dans l'ordre. Les diffusions à 2 versions (FR / DE) ne sont pas touchées.

do $x$
declare
  r         record;
  v_tri     text[];
  v_prochain uuid;
  v_version text;
  v_i       int;
begin
  for r in select l.id, l.ordre_variantes from lignes_vendues l
           where l.regle_rotation = 'alterner' and coalesce(array_length(l.ordre_variantes, 1), 0) >= 3
             and l.statut not in ('annule', 'termine')
  loop
    -- V1, V2, … V10 dans l'ordre des chiffres (puis le reste par ordre alphabétique)
    select array_agg(x order by nullif(regexp_replace(x, '\D', '', 'g'), '')::int nulls last, x) into v_tri
    from unnest(r.ordre_variantes) x;

    select x.match_id into v_prochain from matchs_de_ligne(r.id) x join matchs m on m.id = x.match_id
    where m.date_heure >= date_trunc('day', now()) order by m.date_heure limit 1;

    -- version prévue au prochain match (son passage) ; sinon la première du cycle actuel
    select a.variante into v_version from passages p join assets a on a.id = p.asset_id
    where p.ligne_id = r.id and p.match_id = v_prochain;
    v_i := coalesce(array_position(v_tri, v_version), array_position(v_tri, r.ordre_variantes[1]), 1);

    update lignes_vendues set ordre_variantes = v_tri[v_i:] || v_tri[:v_i - 1], alternance_depart = v_prochain
    where id = r.id;
  end loop;
end $x$;

select s.nom as sponsor, p.nom as produit, array_to_string(l.ordre_variantes, ' → ') as "cycle (à partir du prochain match)",
       to_char(m.date_heure at time zone 'Europe/Zurich', 'DD.MM.YYYY') as prochain_match,
       a.variante as version_au_prochain_match
from lignes_vendues l
join produits p on p.id = l.produit_id
join contrats c on c.id = l.contrat_id join sponsors s on s.id = c.sponsor_id
left join matchs m on m.id = l.alternance_depart
left join passages ps on ps.ligne_id = l.id and ps.match_id = l.alternance_depart
left join assets a on a.id = ps.asset_id
where l.regle_rotation = 'alterner' and coalesce(array_length(l.ordre_variantes, 1), 0) >= 3
  and l.statut not in ('annule', 'termine')
order by s.nom, p.nom;


-- #####################################################################
-- 73_une_version_par_visuel.sql
-- #####################################################################
-- =====================================================================
-- 73 — Versions à tour de rôle : chaque version a SON visuel (même si le nom dans Colosseo est le même)
-- À exécuter sur la base de TEST puis sur la VRAIE base, APRÈS la 72. Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (27.10.2026, AHG Cars · Angles match) : V2 choisie pour ce soir, Match du jour disait toujours V3. Cause : les
-- versions V1 / V2 / V3 ont le même nom de visuel ; langue_un_match_sur_deux retrouvait le visuel par son nom et
-- réutilisait LE MÊME pour chaque version (V1, puis V2, puis V3 : il n'en restait qu'un, en V3). choisir_asset ne
-- trouvait pas de V2 et prenait le dernier visuel (V3).
-- 1. langue_un_match_sur_deux : un visuel déjà pris par une version de la liste n'est pas réutilisé
-- 2. toutes les diffusions qui alternent : chaque version du cycle sans visuel validé en reçoit un (même nom,
--    sans fichier, comme l'import), puis les passages sont recalculés → ce soir AHG Cars = V2

create or replace function langue_un_match_sur_deux(p_ligne uuid, p_cible text, p_versions jsonb, p_premiere text)
returns text
language plpgsql
set search_path = public
as $$
declare
  l       lignes_vendues;
  v_cible uuid;
  v       jsonb;
  v_asset uuid;
  v_pris  uuid[] := '{}';
  v_ordre text[];
  v_i     int;
begin
  if not a_role('regie', 'admin') then raise exception 'Seule la Régie peut régler les versions d''une diffusion'; end if;
  select * into l from lignes_vendues where id = p_ligne;
  if not found then raise exception 'Diffusion introuvable'; end if;
  v_cible := case when p_cible = 'anneau' then l.ligne_couplee_id else p_ligne end;
  if v_cible is null then raise exception 'Cette diffusion n''a pas d''anneau LED'; end if;

  if p_versions is null or jsonb_array_length(p_versions) < 2 then
    update lignes_vendues set regle_rotation = 'unique', ordre_variantes = null, alternance_depart = null where id = v_cible;
    return 'Plus d''alternance de langue';
  end if;

  for v in select * from jsonb_array_elements(p_versions) loop
    if coalesce(trim(v->>'variante'), '') = '' or coalesce(trim(v->>'nom'), '') = '' then
      raise exception 'Chaque version a besoin d''une langue et d''un nom';
    end if;
    -- visuel de cette version : d'abord celui qui a déjà cette version, puis un visuel du même nom pas encore pris
    select id into v_asset from assets
    where ligne_id = v_cible and match_id is null and statut in ('valide', 'archive') and not (id = any (v_pris))
      and (variante = upper(trim(v->>'variante')) or lower(trim(nom_visuel)) = lower(trim(v->>'nom')))
    order by (variante = upper(trim(v->>'variante'))) desc nulls last, (statut = 'valide') desc, version desc limit 1;
    if v_asset is null then
      insert into assets (ligne_id, nom_visuel, variante) values (v_cible, trim(v->>'nom'), upper(trim(v->>'variante')))
      returning id into v_asset;
    else
      update assets set variante = upper(trim(v->>'variante')), nom_visuel = trim(v->>'nom') where id = v_asset;
    end if;
    v_pris := v_pris || v_asset;
    update assets set statut = 'valide' where id = v_asset and statut <> 'valide';
  end loop;

  select array_agg(upper(trim(e->>'variante')) order by n) into v_ordre
  from jsonb_array_elements(p_versions) with ordinality t(e, n);
  v_i := coalesce(array_position(v_ordre, upper(trim(p_premiere))), 1);
  v_ordre := v_ordre[v_i:] || v_ordre[:v_i - 1];

  update lignes_vendues set
    regle_rotation = 'alterner', ordre_variantes = v_ordre,
    alternance_depart = (select x.match_id from matchs_de_ligne(v_cible) x join matchs m on m.id = x.match_id
                         where m.date_heure >= date_trunc('day', now()) order by m.date_heure limit 1)
  where id = v_cible;
  return format('Un match sur deux : %s au prochain match', v_ordre[1]);
end $$;

-- 2. versions sans visuel : on en crée un (même nom que le visuel actuel de la diffusion, sans fichier)
do $x$
declare
  r     record;
  v_ver text;
  v_nom text;
  v_id  uuid;
begin
  perform set_config('outil.depot_video_match', 'oui', true);    -- validation directe (comme le dépôt)
  for r in select l.id, l.ordre_variantes from lignes_vendues l
           where l.regle_rotation = 'alterner' and coalesce(array_length(l.ordre_variantes, 1), 0) >= 2
             and l.statut not in ('annule', 'termine')
  loop
    select nom_visuel into v_nom from assets
    where ligne_id = r.id and match_id is null and statut in ('valide', 'archive')
    order by (statut = 'valide') desc, version desc limit 1;
    foreach v_ver in array r.ordre_variantes loop
      if not exists (select 1 from assets where ligne_id = r.id and match_id is null and statut = 'valide'
                     and variante = v_ver) then
        -- d'abord un ancien visuel archivé de cette version, sinon un nouveau
        select id into v_id from assets
        where ligne_id = r.id and match_id is null and statut = 'archive' and variante = v_ver
        order by version desc limit 1;
        if v_id is null then
          insert into assets (ligne_id, nom_visuel, variante) values (r.id, coalesce(v_nom, v_ver), v_ver)
          returning id into v_id;
        end if;
        update assets set statut = 'valide' where id = v_id;
        v_id := null;
      end if;
    end loop;
    perform generer_passages(r.id);
  end loop;
  perform set_config('outil.depot_video_match', '', true);
end $x$;

-- contrôle : version prévue au prochain match + visuels de chaque version
select s.nom as sponsor, p.nom as produit, array_to_string(l.ordre_variantes, ' → ') as "cycle (à partir du prochain match)",
       to_char(m.date_heure at time zone 'Europe/Zurich', 'DD.MM.YYYY') as prochain_match,
       a.variante as version_au_prochain_match,
       (select string_agg(v.variante || ' : ' || v.nom_visuel, ' | ' order by v.variante)
        from assets v where v.ligne_id = l.id and v.statut = 'valide' and v.match_id is null) as visuels_valides
from lignes_vendues l
join produits p on p.id = l.produit_id
join contrats c on c.id = l.contrat_id join sponsors s on s.id = c.sponsor_id
left join lateral (select x.match_id from matchs_de_ligne(l.id) x join matchs mm on mm.id = x.match_id
                   where mm.date_heure >= date_trunc('day', now()) order by mm.date_heure limit 1) pm on true
left join matchs m on m.id = pm.match_id
left join passages ps on ps.ligne_id = l.id and ps.match_id = pm.match_id
left join assets a on a.id = ps.asset_id
where l.regle_rotation = 'alterner' and l.statut not in ('annule', 'termine')
order by s.nom, p.nom;


-- #####################################################################
-- 74_droits_reseaux_sociaux.sql
-- #####################################################################
-- =====================================================================
-- 74 — Accès « reseaux » : la personne gère la page Réseaux sociaux (Mathys, community manager)
-- À exécuter sur la base de TEST puis sur la VRAIE base. Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (30.10.2026, option A) : Mathys a les droits du Sponsoring (rôle sponsoring) + sur le produit Réseaux sociaux
-- seulement : « + Ajouter », traiter les demandes, commentaires, créer un sponsor. Pas les Jeux app (Léa les gère).
-- Il ne supprime pas de demande ni de fichier (Régie / admin).

-- 1. Qui a l'accès --------------------------------------------------------------------------
create or replace function gere_reseaux() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select role is not null and 'reseaux' = any (espaces) from profiles where id = auth.uid()), false)
$$;

-- 2. Seul un admin change un rôle OU des accès (avant : chacun pouvait modifier ses propres espaces)
create or replace function tg_profil_role() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (new.role is distinct from old.role or new.espaces is distinct from old.espaces)
     and auth.uid() is not null and not a_role('admin') then
    raise exception 'Seul un admin peut modifier un rôle ou des accès';
  end if;
  return new;
end $$;

-- 3. Droits, en plus de ceux du rôle ---------------------------------------------------------
drop policy if exists digital_elements_reseaux on digital_elements;
create policy digital_elements_reseaux on digital_elements for all to authenticated
  using (gere_reseaux() and produit_id in (select id from produits where nom ilike 'r_seaux%'))
  with check (gere_reseaux() and produit_id in (select id from produits where nom ilike 'r_seaux%'));

drop policy if exists sponsors_insert_reseaux on sponsors;
create policy sponsors_insert_reseaux on sponsors for insert to authenticated with check (gere_reseaux());

drop policy if exists documents_sponsors_insert_reseaux on documents_sponsors;
create policy documents_sponsors_insert_reseaux on documents_sponsors for insert to authenticated
  with check (gere_reseaux());

-- 4. traiter_digital : aussi pour lui, sur les Réseaux sociaux seulement
do $x$
declare src text;
begin
  select pg_get_functiondef('traiter_digital(uuid, uuid, text, jsonb)'::regprocedure) into src;
  if position('gere_reseaux' in src) = 0 then
    if position($r$if not a_role('regie', 'admin') then$r$ in src) = 0 then
      raise exception 'traiter_digital : contrôle du rôle introuvable, rien n''a été modifié';
    end if;
    src := replace(src, $r$if not a_role('regie', 'admin') then$r$,
      $r$if not (a_role('regie', 'admin')
             or (gere_reseaux() and exists (select 1 from produits where id = p_produit and nom ilike 'r_seaux%'))) then$r$);
    execute src;
  end if;
end $x$;

select 'Migration 74 OK : accès Réseaux sociaux' as "Résultat",
       (select count(*) from profiles where 'reseaux' = any (espaces)) as "Comptes avec cet accès";


-- #####################################################################
-- 75_deplacer_led.sql
-- #####################################################################
-- =====================================================================
-- 75 — LED 3M / 6M : déplacer un sponsor sur un autre emplacement (ou l'échanger avec un autre sponsor)
-- À exécuter une fois dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (16.11.2026) : ce qui passe sur les LED 3M ne correspond pas à ce qui est noté dans l'outil ; il faut pouvoir
-- changer l'emplacement des logos. Avant, l'emplacement ne se choisissait qu'en ajoutant la demande.
--
-- RPC deplacer_emplacement(ligne, emplacement) :
--   * LED 3M = 1 emplacement, LED 6M = 2 emplacements qui se suivent dans le même anneau (à partir de celui choisi) ;
--   * emplacement libre (Banner HCFG) → le sponsor y va, son ancien emplacement redevient libre ;
--   * emplacement occupé → ÉCHANGE : le(s) sponsor(s) qui y étaient prennent l'ancienne place ;
--   * refusé : emplacement réservé club, LED 6M hors de la bande 6M, échange impossible (ex. un 3M sur la moitié
--     d'un 6M : déplacer plutôt le 6M).
-- Tout ou rien (une seule fonction).

create or replace function deplacer_emplacement(p_ligne uuid, p_emplacement uuid)
returns text
language plpgsql
set search_path = public
as $$
declare
  l          lignes_vendues;
  v_produit  text;
  v_sponsor  text;
  v_depart   emplacements;
  v_n        int;
  v_cibles   uuid[];
  v_anciens  uuid[];
  v_libres   uuid[];
  v_occ      record;
  v_besoin   int := 0;
  v_i        int := 1;
  v_noms     text[] := '{}';
  v_occ_ids  uuid[] := '{}';
  v_occ_nb   int[]  := '{}';
  v_code     text;
begin
  if not a_role('regie', 'admin') then raise exception 'Seule la Régie peut changer un emplacement LED'; end if;

  select * into l from lignes_vendues where id = p_ligne;
  if not found then raise exception 'Diffusion introuvable'; end if;
  select pr.nom, s.nom into v_produit, v_sponsor
  from produits pr, contrats c join sponsors s on s.id = c.sponsor_id
  where pr.id = l.produit_id and c.id = l.contrat_id;

  select * into v_depart from emplacements where id = p_emplacement;
  if not found then raise exception 'Emplacement introuvable'; end if;

  -- emplacements actuels de la diffusion, dans l'ordre
  select coalesce(array_agg(e.id order by e.anneau, e.position), '{}') into v_anciens
  from lignes_emplacements le join emplacements e on e.id = le.emplacement_id
  where le.ligne_id = p_ligne;

  v_n := case when v_produit ilike '%6M%' then 2 else greatest(cardinality(v_anciens), 1) end;
  if v_produit ilike '%6M%' and v_depart.bande <> '6M' then
    raise exception 'Une LED 6M ne peut aller que sur la bande 6M (anneaux C / D)';
  end if;

  -- emplacements visés : celui choisi (+ le suivant du même anneau pour une LED 6M)
  select array_agg(id order by position) into v_cibles
  from emplacements
  where anneau = v_depart.anneau and position >= v_depart.position and position < v_depart.position + v_n;
  if cardinality(v_cibles) < v_n then
    raise exception 'Pas assez de place après %-%-% (une LED 6M prend 2 emplacements qui se suivent)',
      v_depart.anneau, v_depart.zone, v_depart.position;
  end if;
  if exists (select 1 from emplacements where id = any (v_cibles) and reserve_club) then
    raise exception 'Emplacement réservé au club';
  end if;
  if v_cibles = v_anciens then return 'Déjà à cet emplacement'; end if;

  -- places libérées pour un échange
  select coalesce(array_agg(x order by o), '{}') into v_libres
  from unnest(v_anciens) with ordinality as t(x, o) where x <> all (v_cibles);

  -- sponsors qui occupent les emplacements visés (diffusions en cours), dans l'ordre des emplacements
  for v_occ in
    select lv.id as ligne_id, s.nom,
           (select array_agg(e2.id order by e2.anneau, e2.position)
              from lignes_emplacements x join emplacements e2 on e2.id = x.emplacement_id
             where x.ligne_id = lv.id) as empls
    from lignes_emplacements le
    join emplacements e on e.id = le.emplacement_id
    join lignes_vendues lv on lv.id = le.ligne_id
    join contrats c on c.id = lv.contrat_id
    join sponsors s on s.id = c.sponsor_id
    where le.emplacement_id = any (v_cibles) and lv.id <> p_ligne
      and lv.statut not in ('annule', 'termine')
      and (lv.date_fin is null or lv.date_fin >= current_date)
    group by lv.id, s.nom
    order by min(e.position)
  loop
    if not (v_occ.empls <@ v_cibles) then
      raise exception '% occupe aussi un emplacement à côté : déplacez plutôt %', v_occ.nom, v_occ.nom;
    end if;
    v_occ_ids := v_occ_ids || v_occ.ligne_id;
    v_occ_nb := v_occ_nb || cardinality(v_occ.empls);
    v_noms := v_noms || v_occ.nom;
    v_besoin := v_besoin + cardinality(v_occ.empls);
  end loop;
  if v_besoin > cardinality(v_libres) then
    if cardinality(v_anciens) = 0 then
      raise exception 'Emplacement occupé : % n''a pas encore d''emplacement à échanger', v_sponsor;
    end if;
    raise exception 'Échange impossible : il n''y a pas la même place des deux côtés (LED 3M ↔ LED 6M ?)';
  end if;

  -- 1. la diffusion et les occupants quittent leurs emplacements
  delete from lignes_emplacements where ligne_id = p_ligne or ligne_id = any (v_occ_ids);
  -- 2. les occupants prennent les places libérées, dans l'ordre
  for j in 1 .. cardinality(v_occ_ids) loop
    insert into lignes_emplacements (ligne_id, emplacement_id)
    select v_occ_ids[j], v_libres[i] from generate_series(v_i, v_i + v_occ_nb[j] - 1) as i;
    v_i := v_i + v_occ_nb[j];
  end loop;
  -- 3. la diffusion prend les emplacements visés
  insert into lignes_emplacements (ligne_id, emplacement_id) select p_ligne, unnest(v_cibles);

  select string_agg(anneau || '-' || zone || '-' || position, ' + ' order by position) into v_code
  from emplacements where id = any (v_cibles);
  return coalesce(v_sponsor, 'Sponsor') || ' déplacé en ' || v_code
    || case when cardinality(v_noms) > 0 then ' · échangé avec ' || array_to_string(v_noms, ', ') else '' end;
end;
$$;

grant execute on function deplacer_emplacement(uuid, uuid) to authenticated;

select 'Migration 75 OK : déplacer un sponsor LED' as "Résultat";


-- #####################################################################
-- 76_format_action_scenes.sql
-- #####################################################################
-- =====================================================================
-- 76 — Action scenes et Sponsor du match : même format que le vidéotron (1920 × 1080, ou toute autre taille en 16:9)
-- À exécuter une fois dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (17.11.2026) : Spot_Gotteron.mp4 en 2560 × 1440 était « juste » sur une Action scene et « faux » sur la Pub
-- pause tiers. La migration 32 n'avait mis les dimensions que sur les pubs vidéotron (famille temps) : les produits
-- « un seul sponsor » du vidéotron (Action scenes, Sponsor du match) n'avaient rien → aucun contrôle des dimensions.
-- Même règle partout maintenant : 1920 × 1080 attendu, tout fichier en 16:9 accepté (2560 × 1440, 4K…), le reste signalé (alerte, jamais bloquant).
-- Seulement les produits sans dimension (une dimension déjà réglée avec « ✏️ Format » est gardée).

update produits set largeur_px = 1920, hauteur_px = 1080
where support = 'Vidéotron' and famille = 'exclusif' and largeur_px is null;

select nom as "Produit", largeur_px || ' × ' || hauteur_px || ' px' as "Dimension",
       array_to_string(formats, ', ') as "Formats"
from produits
where support = 'Vidéotron' and actif and espace is distinct from 'digital'
order by ordre, nom;


-- #####################################################################
-- 77_run_of_show_chl_round16.sql
-- #####################################################################
-- =====================================================================
-- 77 — Modèle de run of show « CHL Round of 16 – Return game 26/27 »
-- À exécuter dans Supabase > SQL Editor, sur la base de TEST puis sur la vraie base.
-- Peut être exécuté plusieurs fois (les lignes du modèle sont remplacées à chaque fois).
-- =====================================================================
-- Léa (17.11.2026) : capture du « Jumbotron Operator Rundown - 2026/27 CHL Round of 16 - SEYU,
-- Fribourg-Gottéron - Genève-Servette » (FO 19:00, 70 éléments). Différences avec le modèle Game Day 5 (43) :
-- SEYU CTA + SEYU URL (TEXT 1, 11, 12, 14, 16, 18), Fan activity « Tricky Cups », un seul hymne national
-- (deux équipes suisses), boucle sponsors dès 0:17:50 dans les pauses, Warrior Webshop au 3e tiers.
-- Heures avant le match = écart avec le face-off (suit le face-off du match : capture à 19:00, match de retour à
-- 19:45 d'après Léa → tout se décale de 45 min, ex. lumières à 18:45). Liens / instructions repris de la 43
-- quand la ligne est la même ; liens SEYU : pas dans la capture (à ajouter en mode Modifier).
-- La capture s'arrête à l'élément 70 (Overtime) : s'il y a une suite (tirs au but), l'ajouter en mode Modifier.

do $modele$
declare m uuid;
begin
  select id into m from ros_modeles where nom = 'CHL Round of 16 – Return game 26/27';
  if m is null then
    insert into ros_modeles (nom) values ('CHL Round of 16 – Return game 26/27') returning id into m;
  end if;
  delete from ros_lignes where modele_id = m;

  insert into ros_lignes (modele_id, rang, est_section, important, decalage_s, quand, duree_s,
                          action, video, audio, speaker, instructions, lien)
  select m, v.rang, v.est_section, v.important, v.decalage_s, v.quand, v.duree_s,
         v.action, v.cube, v.audio, v.speaker, v.instructions, v.lien
  from (values
    (10, true, false, null::int, null::text, null::int, 'AVANT-MATCH', null::text, null::text, null::text, null::text, null::text),
    (20, false, false, null, 'dès l''ouverture', null, 'From Arena Opening until the specified content starts as outlined below, please use the CHL Key Visuals on Jumbotron and LED Boards according to the Jumbotron Guidelines Pages 7-11', 'CHL KEY VISUALS', 'CLUB DJ', null, null, 'https://chl-club-hub.com/brand?cat=16267'),
    (30, false, false, -3600, null, null, 'Lights on full strength', null, null, null, null, null),
    (40, false, false, -3600, null, 1200, 'Countdown to warm-up on clock', null, 'CLUB DJ', null, null, null),
    (50, false, false, -3000, null, null, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'VIDEO', 'VIDEO', 'From Club', 'Club sponsor video loop to be played AFTER CHL commercial video loop', 'Provided by Infront'),
    (60, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB CONTENT', 'CLUB CONTENT', null, 'after commercial video loop is finished (if applicable)', null),
    (70, false, false, -2520, null, 75, 'CHL Intro Video', 'VIDEO', 'VIDEO', null, null, 'https://chl-club-hub.com/brand?cat=16243'),
    (80, false, false, -2400, null, 1200, 'Countdown warm-up on clock; warm-up music played', 'LIVE FEED / KEY VISUALS', 'CLUB DJ', null, 'Warm-up duration: 20min', null),
    (90, false, false, -2400, null, 1200, 'Warm-up players', 'LIVE FEED / KEY VISUALS', 'CLUB DJ', null, null, null),
    (100, false, false, -1330, null, 10, 'SEYU CTA', null, 'SPEAKER', 'TEXT 1', null, null),
    (105, false, false, null, 'à la suite', 30, 'SEYU URL', 'SEYU URL', 'CLUB DJ', null, null, null),
    (110, false, false, -1290, null, 90, 'CHL Fan activity - Intermission game (Tricky Cups)', 'GRAPHIC', 'SPEAKER / CLUB DJ', 'TEXT 2', null, null),
    (120, false, false, -1200, null, 1200, 'Countdown to Face-Off on clock', null, null, null, null, null),
    (130, false, false, -1200, null, null, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'VIDEO', 'VIDEO', null, 'Club sponsor video loop to be played AFTER CHL commercial video loop', 'Provided by Infront'),
    (140, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB CONTENT', 'SPEAKER / VIDEO', null, 'after commercial video loop is finished (if applicable)', null),
    (150, false, false, null, 'à la suite', 60, 'CHL club promotion video away team', 'VIDEO', 'VIDEO', 'TEXT 3', 'MANDATORY: To be announced by speaker --> introduction of away team; to be obtained from CHL Club Hub', 'https://chl-club-hub.com/brand?cat=16245'),
    (160, false, false, null, 'à la suite', null, 'Right after CHL club promotion video of away team. PA Speaker to announce roster of both teams while showing Player Cards on the Jumbotron', 'According Player Cards', 'SPEAKER / CLUB DJ', 'TEXT 4', 'Player cards of both teams to be obtained from CHL Club Hub. If Home team roster announcement is part of Club Intro Show, it can also be done then.', 'https://chl-club-hub.com/brand?cat=16229 (Choose Respective Club Folder)'),
    (170, false, false, null, 'à la suite', null, 'Right after roster of both teams: PA Speaker to announce TopScorer of both teams - while showing Top Scorer Graphic on the Jumbotron', 'CHL TOP SCORER GRAPHIC', 'SPEAKER', 'TEXT 5', 'Please show the respective graphic on the jumbotron (provided by CHL on Game Day)', 'Provided by CHL on Game Day!'),
    (180, false, false, null, 'à la suite', 30, 'CHL on-ice rule innovations - Explainer video', 'VIDEO', 'VIDEO', null, null, 'https://chl-club-hub.com/brand?cat=56171'),
    (190, false, false, -540, null, 75, 'CHL Intro Video', 'VIDEO', 'VIDEO', null, null, 'https://chl-club-hub.com/brand?cat=16243'),
    (200, false, false, -465, null, null, 'Intro Home Club', 'CLUB CONTENT', 'CLUB CONTENT', null, null, null),
    (210, false, false, -360, null, null, 'PA Speaker to announce Game Officials (approx. timing only)', 'LIVE FEED', 'SPEAKER', 'TEXT 6', 'If home team intro duration does not allow for proper intro of Game Officials at this stage, please do so between FO -2:00 and face-off', null),
    (220, false, false, -330, null, 105, 'Players depart on ice; intro home club (approx. timing only)', 'Club Intro', null, null, 'Timing of the intro to be adapted according to the duration of the intro show of the home team. No helmets!', null),
    (230, false, true, -225, null, null, 'Players to line up on blue lines', null, null, null, 'Timing is fix! All players to be lined up on their respective blue line at FO -3:45! No helmets!', null),
    (240, false, false, -225, null, 38, 'CHL anthem to be played via jumbotron/video sreens OR PA system.', 'VIDEO', 'SPEAKER / VIDEO', 'TEXT 7', null, 'https://chl-club-hub.com/brand?cat=16286'),
    (250, false, false, -180, null, 60, 'Swiss National anthem to be played out via jumbotron/video sreens OR PA system', 'VIDEO', 'SPEAKER / VIDEO', 'TEXT 8', null, 'https://chl-club-hub.com/brand?cat=16288'),
    (260, false, false, -120, null, null, 'Lights on full power (if lights need some time to be on full power: timing to be adapted so the lights are on full power at FO -2:00)', null, 'CLUB DJ', null, null, null),
    (270, false, false, -60, null, 10, 'Starting Six Graphic on Jumbotron of Away Team followed by Home Team', 'GRAPHIC', 'SPEAKER', 'TEXT 9', 'Starting Six graphic to be obtained from CHL Club Hub; Teams to huddle around goalie --> Players NOT to line-up again', 'https://chl-club-hub.com/brand?cat=16273'),
    (280, false, false, -10, null, null, 'CHL Key Visual on jumbotron/video screens', 'GRAPHIC', 'CLUB DJ', null, 'Please see the CHL Jumbotron Guidelines Pages 7-8 for more information', 'https://chl-club-hub.com/brand?cat=16267'),
    (290, false, true, 0, null, null, 'Face-Off (1st Period)', null, null, null, null, null),

    (300, true, false, null, null, null, '1ER TIERS', null, null, null, null, null),
    (310, false, false, null, '+0:06:00', 5, '1ST POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (320, false, false, null, 'à la suite', 40, '1st power break: CHL Predictor Promo', 'CHL PREDICTOR PROMO', 'VIDEO', null, null, 'https://chl-club-hub.com/brand?cat=33005'),
    (330, false, false, null, 'à la suite', 20, '1st power break: CHL Top Scorer Graphic', 'CHL TOP SCORER GRAPHIC', 'SPEAKER', 'TEXT 10', 'Please show the respective graphic on the jumbotron (provided by CHL on Game Day)', 'Provided by CHL on Game Day!'),
    (340, false, false, null, '+0:12:00', 5, '2ND POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (350, false, false, null, 'à la suite', 26, '2nd power break: CHL TikTok Promo', 'CHL TIKTOK PROMO', 'VIDEO', null, null, 'https://chl-club-hub.com/brand?cat=33937'),
    (360, false, false, null, 'à la suite', 10, '2nd power break: SEYU CTA', 'SEYU CTA', 'SPEAKER', 'TEXT 11', null, null),
    (365, false, false, null, 'à la suite', 30, '2nd power break: SEYU URL', 'SEYU URL', 'CLUB DJ', null, null, null),

    (370, true, false, null, null, null, '1ÈRE PAUSE', null, null, null, null, null),
    (380, false, false, null, '0:18:00', 10, 'CHL Intermission Video on jumbotron/video screens', 'INTERMISSION VIDEO', 'VIDEO', null, null, 'https://chl-club-hub.com/brand?cat=16267'),
    (390, false, false, null, '0:17:50', null, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'COMMERCIAL VIDEO LOOP', 'VIDEO', null, 'Club sponsor video loop to be played AFTER CHL commercial video loop', 'Provided by Infront'),
    (400, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB SPONSORS', 'CLUB CONTENT', null, 'Max. 6 club sponsors/partners', null),
    (410, false, false, null, 'à la suite', 10, 'SEYU CTA', 'SEYU CTA', 'SPEAKER', 'TEXT 12', null, null),
    (415, false, false, null, 'à la suite', 30, 'SEYU URL', 'SEYU URL', 'CLUB DJ', null, null, null),
    (420, false, false, null, 'à la suite', 90, 'CHL Fan activity - Intermission game (Tricky Cups)', 'GRAPHIC', 'SPEAKER / CLUB DJ', 'TEXT 13', null, null),
    (430, false, false, null, 'à la suite', 30, 'CHL on-ice rule innovations - Explainer video', 'CHL RULES EXPLAINER VIDEO', 'VIDEO', null, null, 'https://chl-club-hub.com/brand?cat=56171'),
    (440, false, false, null, '0:08:00', null, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'COMMERCIAL VIDEO LOOP', 'VIDEO', null, 'New at -8:00! Club sponsor video loop to be played AFTER CHL commercial video loop', 'Provided by Infront'),
    (450, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB SPONSORS', 'CLUB CONTENT', null, 'Max. 6 club sponsors/partners', null),
    (460, false, false, null, '0:03:00', 180, 'Arena to full-lights', null, 'CLUB DJ', null, 'Arena lights on full power for player entrance!', null),
    (470, false, false, null, '0:00:10', 10, 'CHL Key Visual on jumbotron/video screens', 'GRAPHIC', 'CLUB DJ', null, 'Please see the CHL Jumbotron Guidelines Pages 7-8 for more information', 'https://chl-club-hub.com/brand?cat=16267'),

    (480, true, false, null, null, null, '2E TIERS', null, null, null, null, null),
    (490, false, false, null, '+0:06:00', 5, '1ST POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (500, false, false, null, 'à la suite', 32, '1st power break: CHL Stats Video', 'CHL STATS VIDEO', 'VIDEO', null, null, 'https://chl-club-hub.com/brand?cat=51954'),
    (510, false, false, null, 'à la suite', 30, '1st power break: CHL Live Scores', 'CHL LIVE SCORES', 'URL', null, 'DO NOT FORGET TO UPDATE THE URL EVERY TIME BEFORE THE LIVE SCORES ARE SHOWN! Once on the URL, click anywhere on the screen to start the sound, which is in a loop.', 'https://www.chl-fan-challenge.com/live-scores'),
    (520, false, false, null, '+0:12:00', 5, '2ND POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (530, false, false, null, 'à la suite', 10, '2nd power break: SEYU CTA', 'SEYU CTA', 'SPEAKER', 'TEXT 14', null, null),
    (535, false, false, null, 'à la suite', 20, '2nd power break: SEYU URL', 'SEYU URL', 'CLUB DJ', null, null, null),
    (540, false, false, null, 'à la suite', 30, '2nd power break: CHL Win Prediction Widget (click on your game)', 'CHL WIN PREDICTION WIDGET', 'URL', 'TEXT 15', 'DO NOT FORGET TO UPDATE THE URL EVERY TIME BEFORE THE WIN PREDICTION GRAPHIC IS SHOWN!', 'https://chlstats.esports.cz/prediction/ (CLICK ON YOUR GAME)'),

    (550, true, false, null, null, null, '2E PAUSE', null, null, null, null, null),
    (560, false, false, null, '0:18:00', 10, 'CHL Intermission Video on jumbotron/video screens', 'INTERMISSION VIDEO', 'VIDEO', null, null, 'https://chl-club-hub.com/brand?cat=16267'),
    (570, false, false, null, '0:17:50', null, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'COMMERCIAL VIDEO LOOP', 'VIDEO', null, 'Club sponsor video loop to be played AFTER CHL commercial video loop', 'Provided by Infront'),
    (580, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB SPONSORS', 'CLUB CONTENT', null, 'Max. 6 club sponsors/partners', null),
    (590, false, false, null, 'à la suite', 10, 'SEYU CTA', 'SEYU CTA', 'SPEAKER', 'TEXT 16', null, null),
    (595, false, false, null, 'à la suite', 30, 'SEYU URL', 'SEYU URL', 'CLUB DJ', null, null, null),
    (600, false, false, null, 'à la suite', 90, 'CHL Fan activity - Intermission game (Tricky Cups)', 'GRAPHIC', 'SPEAKER', 'TEXT 17', null, null),
    (610, false, false, null, 'à la suite', 30, 'CHL on-ice rule innovations - Explainer video', 'CHL RULES EXPLAINER VIDEO', 'VIDEO', null, null, 'https://chl-club-hub.com/brand?cat=56171'),
    (620, false, false, null, '0:08:00', null, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'COMMERCIAL VIDEO LOOP', 'VIDEO', null, 'New at -8:00! Club sponsor video loop to be played AFTER CHL commercial video loop', 'Provided by Infront'),
    (630, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB SPONSORS', 'CLUB CONTENT', null, 'Max. 6 club sponsors/partners', null),
    (640, false, false, null, '0:03:00', 180, 'Arena to full-lights', null, 'CLUB DJ', null, 'Arena lights on full power for player entrance!', null),
    (650, false, false, null, '0:00:10', 10, 'CHL Key Visual on jumbotron/video screens', 'GRAPHIC', 'CLUB DJ', null, 'Please see the CHL Jumbotron Guidelines Pages 7-8 for more information', 'https://chl-club-hub.com/brand?cat=16267'),

    (660, true, false, null, null, null, '3E TIERS', null, null, null, null, null),
    (670, false, false, null, '+0:06:00', 5, '1ST POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (680, false, false, null, 'à la suite', 30, '1st power break: Warrior CHL Webshop', 'WARRIOR CHL WEBSHOP', 'VIDEO', null, 'The file has no sound: Club DJ to play some music while showing it.', 'https://chl-club-hub.com/brand?cat=48637'),
    (690, false, false, null, 'à la suite', 30, '1st power break: CHL Live Scores', 'CHL LIVE SCORES', 'URL', null, 'DO NOT FORGET TO UPDATE THE URL EVERY TIME BEFORE THE LIVE SCORES ARE SHOWN! Once on the URL, click anywhere on the screen to start the sound, which is in a loop.', 'https://www.chl-fan-challenge.com/live-scores'),
    (700, false, false, null, '+0:12:00', 5, '2ND POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (710, false, false, null, 'à la suite', 10, '2nd power break: SEYU CTA', 'SEYU CTA', 'SPEAKER', 'TEXT 18', null, null),
    (715, false, false, null, 'à la suite', 20, '2nd power break: SEYU URL', 'SEYU URL', 'CLUB DJ', null, null, null),
    (720, false, false, null, 'à la suite', 30, '2nd power break: CHL Win Prediction Widget (click on your game)', 'CHL WIN PREDICTION WIDGET', 'URL', 'TEXT 19', 'DO NOT FORGET TO UPDATE THE URL EVERY TIME BEFORE THE WIN PREDICTION GRAPHIC IS SHOWN!', 'https://chlstats.esports.cz/prediction/ (CLICK ON YOUR GAME)'),

    (730, true, false, null, null, null, 'FIN DU MATCH', null, null, null, null, null),
    (740, false, false, null, '+0:05:00', null, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'VIDEO', 'VIDEO', 'From Club', 'Club sponsor video loop to be played AFTER CHL commercial video loop', 'Provided by Infront'),
    (750, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB CONTENT', 'CLUB CONTENT', null, 'Max. 6 club sponsors/partners', null),

    (760, true, false, null, null, null, 'OVERTIME', null, null, null, null, null),
    (770, false, false, null, '0:00:00', 60, 'OT "NO RETURN" RULE', 'NO RETURN RULE GRAPHIC', 'CLUB DJ', null, 'If a game goes into overtime, please display the OT No Return Rule Graphic for 60 seconds during the short 70-second intermission between the end of regulation and the start of OT', 'https://chl-club-hub.com/brand?cat=29578'),
    (780, false, false, null, '0:01:00', 10, 'CHL Overtime Video', 'CHL OVERTIME VIDEO', 'VIDEO', null, 'Show the video 10 seconds before the overtime starts. Show the animated LED board file simultaneously with the Jumbotron File', 'https://chl-club-hub.com/brand?cat=16267')
  ) as v(rang, est_section, important, decalage_s, quand, duree_s, action, cube, audio, speaker, instructions, lien);
end $modele$;

select m.nom as "Modèle", count(l.id) as "Lignes"
from ros_modeles m left join ros_lignes l on l.modele_id = m.id
group by m.nom order by m.nom;


-- #####################################################################
-- 78_rouvrir_demandes_marquees.sql
-- #####################################################################
-- =====================================================================
-- 78 — Demandes « marquées traitées » sans que le produit ait été ajouté : on fait le travail du bouton
-- À exécuter sur la VRAIE base (la base de test n'a pas ces demandes ; sans effet si rien ne correspond).
-- Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (23.11.2026) : l'ancien bouton « Marquer comme traitée » (bas de la demande) changeait seulement le statut :
-- rien dans l'outil (JPF, Red Bull…). 45 produits dans ce cas, contrôlés un par un. Léa : « tu peux pas mettre toi
-- comme traité ? » → la migration fait ce que fait le bouton « ✓ Marquer comme traitée » (RPC traiter_produit) :
--   · déjà en ordre dans l'outil (12) → produit simplement noté traité (« Ajouté », « Nouveau visuel mis », « Retiré ») ;
--   · nouveau sponsor / ajout (11) → ajouté au produit (fichiers de la demande = visuels validés ; LED : « à placer »,
--     emplacement à choisir ensuite dans le détail → « Emplacement », migration 75) ;
--   · changement de visuel (20) → les fichiers de la demande deviennent les visuels de la diffusion en cours ;
--   · suppression (2) → diffusion arrêtée (dernier jour = hier).
-- Fait au nom du compte admin de Léa (dans le SQL Editor personne n'est connecté : traiter_produit le refuserait).
-- Durée / son ne sont pas relus dans les vidéos (fait par le navigateur) : ceux de la demande sont gardés.
-- Une erreur sur un produit n'arrête pas les autres : elle est notée dans sa « Remarque Régie » et listée à la fin.

do $x$
declare
  r        record;
  v_moi    uuid;
  v_ligne  uuid;
  v_ok     boolean;
  v_suite  text;
  v_fich   jsonb;
begin
  -- se connecter « comme Léa » (admin) le temps de la migration : auth.uid() lit ces réglages
  select id into v_moi from profiles where role = 'admin' order by coalesce(nom ilike 'Léa%' or email ilike 'lea.%', false) desc, created_at limit 1;
  if v_moi is null then raise exception 'Aucun compte admin trouvé'; end if;
  perform set_config('request.jwt.claim.sub', v_moi::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_moi, 'role', 'authenticated')::text, true);

  for r in
    select d.id as demande_id, d.type::text as type, d.created_at, d.traite_le, d.traite_par,
           dp.produit_id, dp.avec_anneau, pr.lie_a_produit_id,
           (select array_agg(sp.id) from sponsors sp
             where sp.id = d.sponsor_id or lower(sp.nom) = lower(coalesce(s.nom, d.sponsor_nom_saisi))) as sps
    from demandes d
    join demandes_produits dp on dp.demande_id = d.id and dp.traite_le is null
    join produits pr on pr.id = dp.produit_id and pr.espace is distinct from 'digital'
    left join sponsors s on s.id = d.sponsor_id
    where d.statut = 'traitee'
    order by d.created_at
  loop
    -- diffusion en cours de ce sponsor sur ce produit
    v_ligne := null;
    select lv.id into v_ligne
    from lignes_vendues lv join contrats c on c.id = lv.contrat_id
    where lv.produit_id = r.produit_id and c.sponsor_id = any (coalesce(r.sps, '{}'))
      and lv.statut not in ('annule', 'termine') and (lv.date_fin is null or lv.date_fin >= current_date)
    order by lv.created_at desc limit 1;

    v_ok := case
      when r.type = 'suppression' then v_ligne is null
      when r.type = 'changement_visuel' then v_ligne is not null and exists (
        select 1 from assets a where a.ligne_id = v_ligne and a.depose_le >= r.created_at)
      else v_ligne is not null
    end;

    if v_ok then
      -- déjà en ordre : on note seulement le produit comme traité
      update demandes_produits
      set traite_le = coalesce(r.traite_le, now()), traite_par = coalesce(r.traite_par, v_moi),
          suite = case r.type when 'suppression' then 'retire' when 'changement_visuel' then 'visuel' else 'ajoute' end,
          ligne_id = coalesce(ligne_id, v_ligne)
      where demande_id = r.demande_id and produit_id = r.produit_id;
      continue;
    end if;

    -- fichiers de la demande pour ce produit (« <role>__<nom> »), pas encore utilisés comme visuel
    select coalesce(jsonb_agg(jsonb_build_object(
             'role', case when position('__' in f.nom) > 0 then split_part(f.nom, '__', 1) else 'visuel' end,
             'storage_path', o.name,
             'nom_visuel', regexp_replace(case when position('__' in f.nom) > 0
                                               then substr(f.nom, position('__' in f.nom) + 2) else f.nom end,
                                          '\.[^.]+$', ''),
             'mime', o.metadata->>'mimetype',
             'taille_octets', (o.metadata->>'size')::bigint)), '[]'::jsonb)
    into v_fich
    from storage.objects o
    cross join lateral (select substr(o.name, length('demandes/' || r.demande_id || '/' || r.produit_id || '/') + 1) as nom) f
    where o.bucket_id = 'assets'
      and o.name like 'demandes/' || r.demande_id || '/' || r.produit_id || '/%'
      and not exists (select 1 from assets a where a.storage_path = o.name)
      and (position('__' in f.nom) = 0 or split_part(f.nom, '__', 1) <> 'anneau'
           or (r.avec_anneau and r.lie_a_produit_id is not null));

    v_suite := case
      when r.type = 'suppression' then case when v_ligne is null then 'ignore' else 'retire' end
      when r.type = 'changement_visuel' then 'visuel'
      else 'ajoute' end;

    begin
      perform traiter_produit(r.demande_id, r.produit_id, v_suite, jsonb_build_object(
        'ligne_id', v_ligne,
        'date_fin', (current_date - 1)::text,
        'emplacements', '[]'::jsonb,
        'fichiers', v_fich));
    exception when others then
      update demandes_produits
      set remarque_regie = concat_ws(E'\n', remarque_regie, 'Migration 78 : pas fait automatiquement (' || sqlerrm || ')')
      where demande_id = r.demande_id and produit_id = r.produit_id;
    end;
  end loop;
end $x$;

-- Résultat : ce qui a été fait (dernière heure) et ce qui reste à faire à la main
select coalesce(s.nom, d.sponsor_nom_saisi) as "Sponsor", pr.nom as "Produit", d.type as "Demande",
       case when dp.traite_le is null then '⚠ À FAIRE À LA MAIN : ' || coalesce(dp.remarque_regie, '')
            when dp.suite = 'ajoute' then '✓ ajouté' || case when pr.famille = 'emplacement'
                 and not exists (select 1 from lignes_emplacements le where le.ligne_id = dp.ligne_id)
                 then ' · LED à placer (détail → Emplacement)' else '' end
            when dp.suite = 'visuel' then '✓ nouveau visuel mis ('
                 || (select count(*) from assets a where a.ligne_id = dp.ligne_id and a.demande_id = d.id) || ' fichier(s))'
            when dp.suite = 'retire' then '✓ retiré'
            else '✓ rien à faire (' || dp.suite || ')' end as "Fait"
from demandes_produits dp
join demandes d on d.id = dp.demande_id
join produits pr on pr.id = dp.produit_id and pr.espace is distinct from 'digital'
left join sponsors s on s.id = d.sponsor_id
where (dp.traite_le > now() - interval '1 hour')
   or (d.statut = 'traitee' and dp.traite_le is null)
order by dp.traite_le is not null, pr.nom, 1;


-- #####################################################################
-- 79_anneau_video_match.sql
-- #####################################################################
-- =====================================================================
-- 79 — Spot chef (vidéo par match) : on peut aussi déposer l'ANNEAU LED du match avec la vidéo
-- À exécuter sur la base de TEST puis sur la VRAIE base (APRÈS la 64). Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (24.11.2026) : « pour Leguriviera il faut aussi que le Sponsoring puisse mettre un anneau LED avec la vidéo ».
-- La carte « 🎬 Spot chef » (Demandes / Match du jour) a une 2e zone « anneau LED ». Le fichier va sur l'anneau LED
-- couplé à la diffusion (créé s'il n'existe pas), lui aussi « un visuel par match » (regle_rotation = par_match) :
-- choisir_asset prend l'anneau de CE match. Facultatif : sans anneau déposé, rien ne change.

-- 1. RPC : même dépôt, + p_role ('visuel' = vidéo, 'anneau' = anneau LED du match)
drop function if exists deposer_video_match(uuid, uuid, text, text, text, bigint, numeric, boolean);

create or replace function deposer_video_match(p_ligne uuid, p_match uuid, p_chemin text, p_nom text,
                                               p_mime text default null, p_taille bigint default null,
                                               p_duree numeric default null, p_son boolean default null,
                                               p_role text default 'visuel')
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  l         lignes_vendues;
  v_cible   uuid;
  v_anneau  uuid;
  v_lie     uuid;
  v_asset   uuid;
  v_sponsor uuid;
begin
  if not a_role('sponsoring', 'regie', 'admin') then raise exception 'Accès refusé'; end if;
  select * into l from lignes_vendues where id = p_ligne;
  if not found or l.regle_rotation <> 'par_match' then
    raise exception 'Cette diffusion n''a pas de vidéo par match';
  end if;
  if not exists (select 1 from matchs_de_ligne(p_ligne) x where x.match_id = p_match) then
    raise exception 'Ce match ne fait pas partie de cette diffusion';
  end if;
  if coalesce(p_chemin, '') = '' then raise exception 'Fichier manquant'; end if;

  v_cible := p_ligne;
  if p_role = 'anneau' then
    v_anneau := l.ligne_couplee_id;
    if v_anneau is null then
      -- pas encore d'anneau couplé : on le crée (produit technique lié au produit de la diffusion)
      select lie_a_produit_id into v_lie from produits where id = l.produit_id;
      if v_lie is null then raise exception 'Ce produit n''a pas d''anneau LED'; end if;
      insert into lignes_vendues (contrat_id, produit_id, demande_id, type_vente, duree_s, avec_son, consignes,
                                  statut, ligne_couplee_id, regle_rotation, validee)
      select l.contrat_id, v_lie, l.demande_id, l.type_vente, l.duree_s, false,
             'Couplé à : ' || (select nom from produits where id = l.produit_id), 'vendu', l.id, 'par_match', l.validee
      returning id into v_anneau;
      insert into lignes_matchs (ligne_id, match_id) select v_anneau, match_id from lignes_matchs where ligne_id = l.id;
      update lignes_vendues set ligne_couplee_id = v_anneau where id = l.id;
    elsif (select regle_rotation from lignes_vendues where id = v_anneau) <> 'par_match' then
      update lignes_vendues set regle_rotation = 'par_match' where id = v_anneau;
    end if;
    v_cible := v_anneau;
  end if;

  insert into assets (ligne_id, match_id, nom_visuel, storage_path, mime, taille_octets, duree_s, avec_son)
  values (v_cible, p_match, regexp_replace(p_nom, '\.[^.]+$', ''), p_chemin, p_mime, p_taille, p_duree,
          case when p_role = 'anneau' then false else coalesce(p_son, l.avec_son) end)
  returning id into v_asset;
  perform set_config('outil.depot_video_match', 'oui', true);     -- le temps de cette transaction seulement
  update assets set statut = 'valide' where id = v_asset;          -- archive le fichier précédent de CE match
  perform set_config('outil.depot_video_match', '', true);

  select c.sponsor_id into v_sponsor from contrats c where c.id = l.contrat_id;
  begin
    insert into documents_sponsors (sponsor_id, produit_id, role, nom, storage_path, mime, taille_octets, notes)
    values (v_sponsor, l.produit_id, case when p_role = 'anneau' then 'anneau' else 'visuel' end, p_nom, p_chemin,
            p_mime, p_taille,
            case when p_role = 'anneau' then 'Anneau LED du match du ' else 'Vidéo du match du ' end
            || (select to_char(date_heure at time zone 'Europe/Zurich', 'DD.MM.YYYY') from matchs where id = p_match));
  exception when others then null;                                  -- dossier sponsor : facultatif
  end;
  return v_asset;
end $$;
grant execute on function deposer_video_match(uuid, uuid, text, text, text, bigint, numeric, boolean, text) to authenticated;

-- 2. Anneau LED déjà couplé à une diffusion « par match » : lui aussi un visuel par match
update lignes_vendues a set regle_rotation = 'par_match'
from lignes_vendues l
where l.regle_rotation = 'par_match' and l.statut not in ('annule', 'termine')
  and a.id = l.ligne_couplee_id and a.regle_rotation <> 'par_match';

select s.nom as "Sponsor", lv.consignes as "Diffusion",
       case when lv.ligne_couplee_id is null then 'sera créé au 1er dépôt' else 'oui' end as "Anneau LED"
from lignes_vendues lv join contrats c on c.id = lv.contrat_id join sponsors s on s.id = c.sponsor_id
join produits pr on pr.id = lv.produit_id and pr.actif
where lv.regle_rotation = 'par_match' and lv.statut not in ('annule', 'termine');


-- #####################################################################
-- 80_led_comme_ecran.sql
-- #####################################################################
-- =====================================================================
-- 80 — LED 3M / 6M : l'outil remis comme ce qui passe sur les LED (PNG du 26.11.2026)
-- À exécuter sur la VRAIE base (sans effet sur la base de test). Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (26.11.2026) a donné les PNG des 4 anneaux ; comparaison case par case avec l'outil :
-- 144 emplacements identiques, 5 différents (4 sponsors mal placés dans l'outil) :
--   A-9   outil RM Montage            → LED media f imprimerie
--   C-24  outil UPCF                  → LED Sagérime (1re case)
--   C-26  outil Sagérime (2e case)    → LED RM Montage
--   C-27  outil media f imprimerie    → LED libre (Banner HCFG)
--   UPCF est aussi en B-36 (juste) : son lien C-24 est un doublon, retiré. Si sa diffusion n'a plus aucun emplacement,
--   elle est arrêtée (hier) comme « Retirer de ce produit » ; elle reste dans l'historique.
-- Résultat : A-9 media f · C-24 + C-25 Sagérime (LED 6M) · C-26 RM Montage · C-27 libre.

do $x$
declare
  v_media uuid; v_rm uuid; v_sag uuid; v_upcf uuid;
  e_a9 uuid; e_c24 uuid; e_c25 uuid; e_c26 uuid;
  -- diffusion en cours d'un sponsor sur un produit LED, qui occupe l'emplacement donné
  q text := $q$
    select lv.id from lignes_vendues lv
    join contrats c on c.id = lv.contrat_id join sponsors s on s.id = c.sponsor_id
    join lignes_emplacements le on le.ligne_id = lv.id join emplacements e on e.id = le.emplacement_id
    where s.nom ilike $1 and e.anneau || '-' || e.position = $2
      and lv.statut not in ('annule', 'termine') limit 1 $q$;
begin
  select id into e_a9  from emplacements where anneau = 'A' and position = 9;
  select id into e_c24 from emplacements where anneau = 'C' and position = 24;
  select id into e_c25 from emplacements where anneau = 'C' and position = 25;
  select id into e_c26 from emplacements where anneau = 'C' and position = 26;

  execute q into v_media using 'media f%', 'C-27';
  execute q into v_rm    using 'RM Montage%', 'A-9';
  execute q into v_sag   using 'Sag%rime%', 'C-25';
  execute q into v_upcf  using 'UPCF%', 'C-24';

  if v_media is null and v_rm is null and v_sag is null and v_upcf is null then
    raise notice 'Rien à corriger (déjà fait ?)';
    return;
  end if;

  -- 1. on libère les emplacements concernés de ces 4 diffusions
  delete from lignes_emplacements
  where (ligne_id = v_media) or (ligne_id = v_rm) or (ligne_id = v_sag)
     or (ligne_id = v_upcf and emplacement_id = e_c24);

  -- 2. on remet chacun à sa place sur la LED
  if v_media is not null then insert into lignes_emplacements values (v_media, e_a9) on conflict do nothing; end if;
  if v_rm    is not null then insert into lignes_emplacements values (v_rm, e_c26) on conflict do nothing; end if;
  if v_sag   is not null then
    insert into lignes_emplacements values (v_sag, e_c24) on conflict do nothing;
    insert into lignes_emplacements values (v_sag, e_c25) on conflict do nothing;
  end if;

  -- 3. UPCF : plus d'emplacement du tout → diffusion arrêtée (doublon de B-36)
  if v_upcf is not null and not exists (select 1 from lignes_emplacements where ligne_id = v_upcf) then
    update lignes_vendues set statut = 'termine', date_fin = current_date - 1,
           consignes = concat_ws(E'\n', consignes, 'Doublon retiré le 26.11.2026 (UPCF est en B-36)')
    where id = v_upcf;
  end if;
end $x$;

-- Contrôle : les cases corrigées
select e.anneau || '-' || e.position as "Empl", coalesce(v.sponsor, 'Banner HCFG') as "Sponsor", coalesce(v.produit, '') as "Produit"
from emplacements e
left join lateral (select * from v_plan_emplacements p where p.emplacement_id = e.id and p.ligne_id is not null limit 1) v on true
where (e.anneau, e.position) in (('A', 9), ('B', 36), ('C', 24), ('C', 25), ('C', 26), ('C', 27))
order by e.anneau, e.position;


-- #####################################################################
-- 81_run_of_show_chl_01_12.sql
-- #####################################################################
-- =====================================================================
-- 81 — Run of show du match CHL du 01.12.2026 (rundown CHL reçu le jour même, FO 19:45)
-- À exécuter sur la VRAIE base (sur la base de test : seul le modèle change). Peut être exécuté plusieurs fois.
-- =====================================================================
-- Léa (01.12.2026, « c'est important ») : capture du « Jumbotron Operator Rundown » CHL (61 éléments + 16b).
-- Nouveautés : Tricky Cups à -23:00, boucle commerciale -21:30 (5:30), Stéphane présente l'équipe locale (16b),
-- intro FG à -10:00 (3:20), lien boucle commerciale cat=42431, Top Scorer cat=58116.
-- 1. Le modèle « CHL Round of 16 – Return game 26/27 » reçoit ces lignes (remplace celles de la 77).
-- 2. Le run of show du match du 01.12.2026 (créé s'il n'existe pas) reçoit les mêmes lignes ; face-off 19:45.
--    ⚠ Ses lignes sont remplacées : ce qui y avait été modifié à la main est perdu (repères / lancements gardés).
-- Overtime : pas dans la capture (elle s'arrête à l'élément 61) → repris de la 77.

do $x$
declare
  m     uuid;
  v_mt  uuid;
  v_ros uuid;
begin
  select id into m from ros_modeles where nom = 'CHL Round of 16 – Return game 26/27';
  if m is null then
    insert into ros_modeles (nom) values ('CHL Round of 16 – Return game 26/27') returning id into m;
  end if;
  delete from ros_lignes where modele_id = m;

  insert into ros_lignes (modele_id, rang, est_section, important, decalage_s, quand, duree_s,
                          action, video, audio, speaker, instructions, lien)
  select m, v.rang, v.est_section, v.important, v.decalage_s, v.quand, v.duree_s,
         v.action, v.cube, v.audio, v.speaker, v.instructions, v.lien
  from (values
    (10, true, false, null::int, null::text, null::int, 'AVANT-MATCH', null::text, null::text, null::text, null::text, null::text),
    (20, false, false, null, 'dès l''ouverture', null, 'From Arena Opening until the specified content starts as outlined below, please use the CHL Key Visuals on Jumbotron and LED Boards according to the Jumbotron Guidelines Pages 7-11', 'CHL KEY VISUALS', 'CLUB DJ', null, null, 'https://chl-club-hub.com/brand?cat=16267'),
    (30, false, false, -3600, null, null, 'Lights on full strength', null, null, null, null, null),
    (40, false, false, -3600, null, 1200, 'Countdown to warm-up on clock', null, 'CLUB DJ', null, null, null),
    (50, false, false, -3000, null, null, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'VIDEO', 'VIDEO', 'From Club', 'Club sponsor video loop to be played AFTER CHL commercial video loop', 'https://chl-club-hub.com/brand?cat=42431'),
    (60, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB CONTENT', 'CLUB CONTENT', null, 'after commercial video loop is finished (if applicable)', null),
    (70, false, false, -2520, null, 75, 'CHL Intro Video', 'VIDEO', 'VIDEO', null, null, 'https://chl-club-hub.com/brand?cat=16243'),
    (80, false, false, -2400, null, 1200, 'Countdown warm-up on clock; warm-up music played', 'LIVE FEED / KEY VISUALS', 'CLUB DJ', null, 'Warm-up duration: 20min', null),
    (90, false, false, -2400, null, 1200, 'Warm-up players', 'LIVE FEED / KEY VISUALS', 'CLUB DJ', null, null, null),
    (100, false, false, -1380, null, 90, 'CHL Fan activity - Intermission game (Tricky Cups)', 'GRAPHIC', 'SPEAKER / CLUB DJ', 'TEXT 1', 'Please show the Tricky Cups Call to Action graphic during which the speaker makes the announcement according to Speaker Text 1', 'https://chl-club-hub.com/brand?cat=56131'),
    (110, false, false, -1200, null, 1200, 'Countdown to Face-Off on clock', null, null, null, null, null),
    (120, false, false, -1290, null, 330, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'VIDEO', 'VIDEO', null, 'To be played out right after warm-up is finished; Club sponsor video loop to be played AFTER CHL commercial video loop', 'https://chl-club-hub.com/brand?cat=42431'),
    (130, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB CONTENT', 'SPEAKER / VIDEO', null, 'after commercial video loop is finished (if applicable)', null),
    (140, false, false, null, 'à la suite', 60, 'CHL club promotion video away team', 'VIDEO', 'VIDEO', 'TEXT 2', 'MANDATORY: To be announced by speaker --> introduction of away team; to be obtained from CHL Club Hub', 'https://chl-club-hub.com/brand?cat=16245'),
    (150, false, false, null, 'à la suite', 75, 'PA Speaker to announce roster of away team - Right after CHL club promotion video of away team', 'According Player Cards', 'SPEAKER / CLUB DJ', 'TEXT 3', 'Incl. showing the player cards of the away team on the jumbotron; to be obtained from CHL Club Hub. The home team roster is presented by Stéphane after the CHL Intro Video (item 16b).', 'https://chl-club-hub.com/brand?cat=16229 (Choose Respective Club Folder)'),
    (160, false, false, null, 'à la suite', 30, 'PA Speaker to announce TopScorer of both teams - Right after roster of away team', 'CHL TOP SCORER GRAPHIC', 'SPEAKER', 'TEXT 4', 'Please show the respective graphic on the jumbotron; to be obtained from CHL Club Hub; Speaker to announce Top Scorers according to Speaker Text 4', 'https://chl-club-hub.com/brand?cat=58116'),
    (170, false, false, null, 'à la suite', 30, 'CHL on-ice rule innovations - Explainer video', 'VIDEO', 'VIDEO', null, '--> For GD1: Team captains will wear the CHL TopScorer jersey!', 'https://chl-club-hub.com/brand?cat=56171'),
    (180, false, false, -765, null, 75, 'CHL Intro Video', 'VIDEO', 'VIDEO', null, null, 'https://chl-club-hub.com/brand?cat=16243'),
    (185, false, false, -690, null, 90, 'Stéphane to announce roster of home team (not PA Speaker)', 'According Player Cards', 'STÉPHANE', null, null, null),
    (190, false, false, -600, null, 200, 'Intro Home Club', 'CLUB CONTENT', 'CLUB CONTENT', null, 'Fribourg-Gottéron uses its own intro show: start at -10:00, duration 03:20 (ends -06:40), followed by the player entrance at -06:30 (duration 01:45). The CHL Intro Video (-12:45) and the home team roster by Stéphane (-11:30, 01:30) are moved forward accordingly, and the content block before starts at -21:30 (Tricky Cups at -23:00). All players must be on the blue line by -04:45.', null),
    (200, false, false, -390, null, 105, 'Players depart on ice; intro home club (approx. timing only)', 'Club Intro', null, null, 'Timing of the intro to be adapted according to the duration of the intro show of the home team! The home team is allowed to do his regular intro show, NO regulations for this except: No helmets!', null),
    (210, false, false, null, 'à la suite', null, 'PA Speaker to announce Game Officials (approx. timing only)', 'LIVE FEED', 'SPEAKER', 'TEXT 5', 'If home team intro duration does not allow for proper intro of Game Officials at this stage, please do so between FO -2:00 and face-off', null),
    (220, false, true, -285, null, null, 'Players to line up on blue lines', null, null, null, 'Timing is fix! All players to be lined up on their respective blue line at FO -4:45! No helmets! Please avoid completely dark arenas. Players shall be visible in broadcasting.', null),
    (230, false, false, -285, null, 38, 'CHL anthem to be played via jumbotron/video sreens OR PA system.', 'VIDEO', 'SPEAKER / VIDEO', 'TEXT 6', 'Timing is fix! All players to be lined up on their respective blue line at FO -4:45! Speaker to Announce CHL Anthem', 'https://chl-club-hub.com/brand?cat=16286'),
    (240, false, false, -240, null, 60, 'National anthem of away team to be played out via jumbotron/video sreens OR PA system', 'VIDEO', 'SPEAKER / VIDEO', 'TEXT 7', 'Speaker to Announce both National Anthems according To Speaker Text 7. After announcement both anthems to be played one after another.', 'https://chl-club-hub.com/brand?cat=16288'),
    (250, false, false, -180, null, 60, 'National anthem of home team to be played out via jumbotron/video sreens OR PA system', 'VIDEO', 'VIDEO', 'TEXT 7', null, 'https://chl-club-hub.com/brand?cat=16288'),
    (260, false, false, -120, null, null, 'Lights on full power (if lights need some time to be on full power: timing to be adapted so the lights are on full power at FO -2:00)', null, 'CLUB DJ', null, null, null),
    (270, false, false, -60, null, 10, 'Starting Six Graphic of Away Team followed by Home Team', 'GRAPHIC', 'SPEAKER', 'TEXT 8', 'PA Speaker to announce Starting Six with Starting Six graphic on video screen/jumbotron (to be obtained from CHL Club Hub); Teams to huddle around goalie --> Players NOT to line-up again', 'https://chl-club-hub.com/brand?cat=16273'),
    (280, false, false, -10, null, null, 'CHL Key Visual on jumbotron/video screens', 'GRAPHIC', 'CLUB DJ', null, 'Please see the CHL Jumbotron Guidelines Pages 7-8 for more information', 'https://chl-club-hub.com/brand?cat=16267'),
    (290, false, true, 0, null, null, 'Face-Off (1st Period)', null, null, null, null, null),

    (300, true, false, null, null, null, '1ER TIERS', null, null, null, null, null),
    (310, false, false, null, '+0:06:00', 5, '1ST POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (320, false, false, null, 'à la suite', 32, '1st power break: CHL Stats Video', 'CHL STATS VIDEO', 'VIDEO', null, 'About 5 seconds into the PB, please show the CHL Stats Promotion Video', 'https://chl-club-hub.com/brand?cat=51954'),
    (330, false, false, null, 'à la suite', 20, '1st power break: CHL Top Scorer Graphic', 'CHL TOP SCORER GRAPHIC', 'SPEAKER', 'TEXT 9', 'Please show the respective graphic on the jumbotron; to be obtained on CHL Club Hub; Speaker to announce Top Scorers according to Speaker Text 9', 'https://chl-club-hub.com/brand?cat=58116'),
    (340, false, false, null, '+0:12:00', 5, '2ND POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (350, false, false, null, 'à la suite', 40, '2nd power break: CHL Predictor Promo', 'CHL PREDICTOR PROMO', 'VIDEO', null, 'About 5 Seconds into the PB, please show the CHL Predictor Game promotion video', 'https://chl-club-hub.com/brand?cat=33005'),
    (360, false, false, null, 'à la suite', 26, '2nd power break: CHL TikTok Promo', 'CHL TIKTOK PROMO', 'VIDEO', null, 'Please show the CHL TikTok Promotion Video', 'https://chl-club-hub.com/brand?cat=33937'),

    (370, true, false, null, null, null, '1ÈRE PAUSE', null, null, null, null, null),
    (380, false, false, null, '0:18:00', 10, 'CHL Intermission Video on jumbotron/video screens', 'INTERMISSION VIDEO', 'VIDEO', null, 'Please show the CHL Intermission Video', 'https://chl-club-hub.com/brand?cat=16267'),
    (390, false, false, null, 'à la suite', 90, 'CHL Fan activity - Intermission game (Tricky Cups)', 'GRAPHIC', 'SPEAKER / CLUB DJ', 'TEXT 10', 'Please show the Tricky Cups Call to Action graphic during which the speaker makes the announcement according to Speaker Text 10', 'https://chl-club-hub.com/brand?cat=56131'),
    (400, false, false, null, 'à la suite', 30, 'CHL on-ice rule innovations - Explainer video', 'CHL RULES EXPLAINER VIDEO', 'VIDEO', null, 'Please show the Rule Innovations Explainer Video', 'https://chl-club-hub.com/brand?cat=56171'),
    (410, false, false, null, '0:08:00', null, 'At -08:00: CHL commercial and club sponsor video loop on jumbotron/video screen', 'COMMERCIAL VIDEO LOOP', 'VIDEO', null, 'Club sponsor video loop to be played AFTER CHL commercial video loop', 'https://chl-club-hub.com/brand?cat=42431'),
    (420, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB SPONSORS', 'CLUB CONTENT', null, 'Max. 6 club sponsors/partners', null),
    (430, false, false, null, '0:03:00', 180, 'Arena to full-lights', null, 'CLUB DJ', null, 'Arena lights on full power for player entrance!', null),
    (440, false, false, null, '0:00:10', 10, 'CHL Key Visual on jumbotron/video screens', 'GRAPHIC', 'CLUB DJ', null, 'Please see the CHL Jumbotron Guidelines Pages 7-8 for more information', 'https://chl-club-hub.com/brand?cat=16267'),

    (450, true, false, null, null, null, '2E TIERS', null, null, null, null, null),
    (460, false, false, null, '+0:06:00', 5, '1ST POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (470, false, false, null, 'à la suite', 30, '1st power break: Warrior CHL Webshop', 'WARRIOR CHL WEBSHOP', 'VIDEO', null, 'About 5 seconds into the PB, please show the CHL Warrior Webshop Video', 'https://chl-club-hub.com/brand?cat=48637'),
    (480, false, false, null, 'à la suite', 30, '1st power break: CHL Live Scores', 'CHL LIVE SCORES', 'URL', null, 'Please show the live scores. DO NOT FORGET TO UPDATE THE URL EVERY TIME BEFORE THE LIVE SCORES ARE SHOWN! Once on the URL, click anywhere on the screen to start the sound, which is in a loop.', 'https://www.chl-fan-challenge.com/live-scores'),
    (490, false, false, null, '+0:12:00', 5, '2ND POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (500, false, false, null, 'à la suite', 32, '2nd power break: CHL Stats Video', 'CHL STATS VIDEO', 'VIDEO', null, 'About 5 seconds into the PB, please show the CHL Stats Promotion Video', 'https://chl-club-hub.com/brand?cat=51954'),
    (510, false, false, null, 'à la suite', 30, '2nd power break: CHL Win Prediction Widget (click on your game)', 'CHL WIN PREDICTION WIDGET', 'URL', 'TEXT 11', 'Please show the win prediction graphic through the URL. DO NOT FORGET TO UPDATE THE URL EVERY TIME BEFORE THE WIN PREDICTION GRAPHIC IS SHOWN! Speaker to make the announcement according to Speaker Text 11.', 'https://chlstats.esports.cz/prediction/ (CLICK ON YOUR GAME)'),

    (520, true, false, null, null, null, '2E PAUSE', null, null, null, null, null),
    (530, false, false, null, '0:18:00', 10, 'CHL Intermission Video on jumbotron/video screens', 'INTERMISSION VIDEO', 'VIDEO', null, 'Please show the CHL Intermission Video', 'https://chl-club-hub.com/brand?cat=16267'),
    (540, false, false, null, 'à la suite', 90, 'CHL Fan activity - Intermission game (Tricky Cups)', 'GRAPHIC', 'SPEAKER', 'TEXT 12', 'Please show the Tricky Cups Call to Action graphic during which the speaker makes the announcement according to Speaker Text 12', 'https://chl-club-hub.com/brand?cat=56131'),
    (550, false, false, null, 'à la suite', 30, 'CHL on-ice rule innovations - Explainer video', 'CHL RULES EXPLAINER VIDEO', 'VIDEO', null, 'Please show the Rule Innovations Explainer Video', 'https://chl-club-hub.com/brand?cat=56171'),
    (560, false, false, null, '0:08:00', null, 'At -08:00: CHL commercial and club sponsor video loop on jumbotron/video screen', 'COMMERCIAL VIDEO LOOP', 'VIDEO', null, 'Club sponsor video loop to be played AFTER CHL commercial video loop', 'https://chl-club-hub.com/brand?cat=42431'),
    (570, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB SPONSORS', 'CLUB CONTENT', null, 'Max. 6 club sponsors/partners', null),
    (580, false, false, null, '0:03:00', 180, 'Arena to full-lights', null, 'CLUB DJ', null, 'Arena lights on full power for player entrance!', null),
    (590, false, false, null, '0:00:10', 10, 'CHL Key Visual on jumbotron/video screens', 'GRAPHIC', 'CLUB DJ', null, 'Please see the CHL Jumbotron Guidelines Pages 7-8 for more information', 'https://chl-club-hub.com/brand?cat=16267'),

    (600, true, false, null, null, null, '3E TIERS', null, null, null, null, null),
    (610, false, false, null, '+0:06:00', 5, '1ST POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (620, false, false, null, 'à la suite', 26, '1st power break: CHL TikTok Promo', 'CHL TIKTOK PROMO', 'VIDEO', null, 'About 5 seconds into the PB, please show the CHL TikTok Promotion Video', 'https://chl-club-hub.com/brand?cat=33937'),
    (630, false, false, null, 'à la suite', 30, '1st power break: CHL Live Scores', 'CHL LIVE SCORES', 'URL', null, 'Please show the live scores. DO NOT FORGET TO UPDATE THE URL EVERY TIME BEFORE THE LIVE SCORES ARE SHOWN! Once on the URL, click anywhere on the screen to start the sound, which is in a loop.', 'https://www.chl-fan-challenge.com/live-scores'),
    (640, false, false, null, '+0:12:00', 5, '2ND POWER BREAK', 'POWER BREAK VIDEO CLIP', 'VIDEO', null, 'Show the first five seconds of the power break video clip, which lasts 70 seconds. See Jumbotron Guidelines Page 27 for detailed instructions', 'https://chl-club-hub.com/brand?cat=16267'),
    (650, false, false, null, 'à la suite', 30, '2nd power break: Warrior CHL Webshop', 'WARRIOR CHL WEBSHOP', 'VIDEO', null, 'About 5 seconds into the PB, please show the CHL Warrior Webshop Video', 'https://chl-club-hub.com/brand?cat=48637'),
    (660, false, false, null, 'à la suite', 30, '2nd power break: CHL Win Prediction Widget (click on your game)', 'CHL WIN PREDICTION WIDGET', 'URL', 'TEXT 13', 'Please show the win prediction graphic through the URL. DO NOT FORGET TO UPDATE THE URL EVERY TIME BEFORE THE WIN PREDICTION GRAPHIC IS SHOWN! Speaker to make the announcement according to Speaker Text 13.', 'https://chlstats.esports.cz/prediction/ (CLICK ON YOUR GAME)'),

    (670, true, false, null, null, null, 'FIN DU MATCH', null, null, null, null, null),
    (680, false, false, null, '+0:05:00', null, 'CHL commercial and club sponsor video loop on jumbotron/video screen', 'VIDEO', 'VIDEO', 'From Club', 'Club sponsor video loop to be played AFTER CHL commercial video loop', 'https://chl-club-hub.com/brand?cat=42431'),
    (690, false, false, null, 'à la suite', null, 'Club sponsor arena announcement (if applicable)', 'CLUB CONTENT', 'CLUB CONTENT', null, 'Max. 6 club sponsors/partners', null),

    (700, true, false, null, null, null, 'OVERTIME', null, null, null, null, null),
    (710, false, false, null, '0:00:00', 60, 'OT "NO RETURN" RULE', 'NO RETURN RULE GRAPHIC', 'CLUB DJ', null, 'If a game goes into overtime, please display the OT No Return Rule Graphic for 60 seconds during the short 70-second intermission between the end of regulation and the start of OT', 'https://chl-club-hub.com/brand?cat=29578'),
    (720, false, false, null, '0:01:00', 10, 'CHL Overtime Video', 'CHL OVERTIME VIDEO', 'VIDEO', null, 'Show the video 10 seconds before the overtime starts. Show the animated LED board file simultaneously with the Jumbotron File', 'https://chl-club-hub.com/brand?cat=16267')
  ) as v(rang, est_section, important, decalage_s, quand, duree_s, action, cube, audio, speaker, instructions, lien);

  -- 2. Le match d'aujourd'hui (01.12.2026) : son run of show reçoit les mêmes lignes, face-off 19:45
  select id into v_mt from matchs
  where (date_heure at time zone 'Europe/Zurich')::date = date '2026-12-01' and type <> 'ladies'
  order by date_heure limit 1;
  if v_mt is null then
    raise notice 'Pas de match le 01.12.2026 au calendrier : seul le modèle a été mis à jour';
    return;
  end if;
  select id into v_ros from ros_matchs where match_id = v_mt;
  if v_ros is null then
    insert into ros_matchs (match_id, modele_id) values (v_mt, m) returning id into v_ros;
  end if;
  update ros_matchs set modele_id = m,
         face_off = (timestamp '2026-12-01 19:45' at time zone 'Europe/Zurich'), maj_le = now()
  where id = v_ros;
  delete from ros_lignes where ros_id = v_ros;
  insert into ros_lignes (ros_id, rang, est_section, important, decalage_s, quand, duree_s, action, video, audio,
                          speaker, instructions, lien, light)
  select v_ros, rang, est_section, important, decalage_s, quand, duree_s, action, video, audio,
         speaker, instructions, lien, light
  from ros_lignes where modele_id = m;
end $x$;

select m.adversaire as "Match", to_char(coalesce(r.face_off, m.date_heure) at time zone 'Europe/Zurich', 'DD.MM HH24:MI') as "Face-off",
       (select count(*) from ros_lignes l where l.ros_id = r.id) as "Lignes"
from matchs m join ros_matchs r on r.match_id = m.id
where (m.date_heure at time zone 'Europe/Zurich')::date = date '2026-12-01';


-- Après avoir créé ton compte dans Authentication > Users, lance ceci séparément :
-- update profiles set role = 'admin', nom = 'Léa Talon' where email = 'lea.talon@fribourg-gotteron.ch';
select 'Installation terminée : 77 fichiers.' as "Résultat";
