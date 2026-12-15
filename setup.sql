-- ============================================================
-- LIBS Referral Map: database setup
-- Run once in Supabase: SQL Editor -> New query -> paste -> Run.
-- Safe to re-run. Before running, set the passcode on the LAST line.
-- ============================================================

create extension if not exists pgcrypto with schema extensions;

-- Providers (chiropractors, physical therapists, other)
create table if not exists public.rm_providers (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (char_length(name) between 1 and 120),
  type        text not null default 'chiro' check (type in ('chiro','pt','pcp','neuro','ortho','acu','other')),
  practice    text, addr text, zip text, town text,
  phone       text, fax text, email text,
  pref        boolean not null default false,
  notes       text check (char_length(notes) <= 2000),
  lat         double precision,
  lon         double precision,
  pin_source  text not null default 'zip' check (pin_source in ('zip','address','manual')),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- Referral log. No patient identifiers are stored here.
create table if not exists public.rm_referrals (
  id          uuid primary key default gen_random_uuid(),
  provider_id uuid not null references public.rm_providers(id) on delete cascade,
  date        date not null,
  n           int  not null default 1 check (n between 1 and 500),
  dir         text not null default 'in' check (dir in ('in','out')),
  note        text check (char_length(note) <= 140),
  created_at  timestamptz not null default now()
);
-- Provider types (PCP and neurology added Dec 2026; safe to re-run)
alter table public.rm_providers drop constraint if exists rm_providers_type_check;
alter table public.rm_providers add constraint rm_providers_type_check check (type in ('chiro','pt','pcp','neuro','ortho','acu','other'));
alter table public.rm_referrals add column if not exists patient text check (char_length(patient) <= 120);
alter table public.rm_referrals add column if not exists letter jsonb;
create index if not exists rm_referrals_provider_idx on public.rm_referrals(provider_id);

create table if not exists public.rm_settings (k text primary key, v text not null);

-- Lock the tables: the web page can't read or write them directly.
-- Everything goes through the passcode-checked functions below.
alter table public.rm_providers enable row level security;
alter table public.rm_referrals enable row level security;
alter table public.rm_settings  enable row level security;
revoke all on public.rm_providers, public.rm_referrals, public.rm_settings from anon, authenticated;

-- ---------- internal helpers (not callable from the page) ----------
create or replace function public.rm_guard(p text) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  if exists (select 1 from rm_settings where k = 'passcode' and v = crypt('TYPE-YOUR-PASSCODE-HERE', v)) then
    raise exception 'The office passcode has not been set yet (see the last line of setup.sql)' using errcode = '28000';
  end if;
  if not exists (select 1 from rm_settings where k = 'passcode' and v = crypt(coalesce(p,''), v)) then
    perform pg_sleep(1);  -- slows down guessing
    raise exception 'Incorrect passcode' using errcode = '28P01';
  end if;
end $$;
revoke execute on function public.rm_guard(text) from public, anon, authenticated;

-- ---------- functions the page calls ----------
create or replace function public.rm_check(p text) returns boolean
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform rm_guard(p);
  return true;
end $$;

create or replace function public.rm_get(p text) returns json
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform rm_guard(p);
  return json_build_object(
    'providers', coalesce((select json_agg(x order by x.name) from rm_providers x), '[]'::json),
    'referrals', coalesce((select json_agg(r order by r.date desc) from rm_referrals r), '[]'::json)
  );
end $$;

create or replace function public.rm_save_provider(p text, d jsonb) returns uuid
language plpgsql security definer set search_path = public, extensions as $$
declare v_id uuid;
begin
  perform rm_guard(p);
  v_id := nullif(d->>'id','')::uuid;
  if v_id is not null and exists (select 1 from rm_providers where id = v_id) then
    update rm_providers set
      name = d->>'name', type = coalesce(d->>'type','chiro'), practice = d->>'practice',
      addr = d->>'addr', zip = d->>'zip', town = d->>'town', phone = d->>'phone',
      fax = d->>'fax', email = d->>'email', pref = coalesce((d->>'pref')::boolean, false),
      notes = d->>'notes', lat = (d->>'lat')::double precision, lon = (d->>'lon')::double precision,
      pin_source = coalesce(d->>'pin_source','zip'), updated_at = now()
    where id = v_id;
  else
    insert into rm_providers (name, type, practice, addr, zip, town, phone, fax, email, pref, notes, lat, lon, pin_source)
    values (d->>'name', coalesce(d->>'type','chiro'), d->>'practice', d->>'addr', d->>'zip', d->>'town',
            d->>'phone', d->>'fax', d->>'email', coalesce((d->>'pref')::boolean, false), d->>'notes',
            (d->>'lat')::double precision, (d->>'lon')::double precision, coalesce(d->>'pin_source','zip'))
    returning id into v_id;
  end if;
  return v_id;
end $$;

create or replace function public.rm_delete_provider(p text, id uuid) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform rm_guard(p);
  delete from rm_providers where rm_providers.id = rm_delete_provider.id;
end $$;

create or replace function public.rm_add_referral(p text, d jsonb) returns uuid
language plpgsql security definer set search_path = public, extensions as $$
declare v_id uuid;
begin
  perform rm_guard(p);
  insert into rm_referrals (provider_id, date, n, dir, note, patient, letter)
  values ((d->>'provider_id')::uuid, (d->>'date')::date, coalesce((d->>'n')::int, 1),
          coalesce(d->>'dir','in'), left(d->>'note', 140), nullif(left(trim(d->>'patient'), 120), ''),
          case when jsonb_typeof(d->'letter') = 'object' and length((d->'letter')::text) <= 6000 then d->'letter' end)
  returning id into v_id;
  return v_id;
end $$;

create or replace function public.rm_delete_referral(p text, id uuid) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform rm_guard(p);
  delete from rm_referrals where rm_referrals.id = rm_delete_referral.id;
end $$;

revoke execute on function public.rm_check(text), public.rm_get(text),
  public.rm_save_provider(text, jsonb), public.rm_delete_provider(text, uuid),
  public.rm_add_referral(text, jsonb), public.rm_delete_referral(text, uuid) from public;
grant execute on function public.rm_check(text), public.rm_get(text),
  public.rm_save_provider(text, jsonb), public.rm_delete_provider(text, uuid),
  public.rm_add_referral(text, jsonb), public.rm_delete_referral(text, uuid) to anon, authenticated;

-- ---------- signature image for referral letters (added Dec 2026) ----------
create or replace function public.rm_get_signature(p text) returns text
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform rm_guard(p);
  return (select v from rm_settings where k = 'signature');
end $$;

create or replace function public.rm_set_signature(p text, img text) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform rm_guard(p);
  if img is null or img = '' then
    delete from rm_settings where k = 'signature';
  elsif left(img, 22) <> 'data:image/png;base64,' or length(img) > 600000 then
    raise exception 'Signature must be a PNG image under 450 KB';
  else
    insert into rm_settings (k, v) values ('signature', img) on conflict (k) do update set v = excluded.v;
  end if;
end $$;

revoke execute on function public.rm_get_signature(text), public.rm_set_signature(text, text) from public;
grant execute on function public.rm_get_signature(text), public.rm_set_signature(text, text) to anon, authenticated;

-- ---------- Google Maps API key for "Search Google" (added Dec 2026) ----------
create or replace function public.rm_get_gkey(p text) returns text
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform rm_guard(p);
  return (select v from rm_settings where k = 'gkey');
end $$;

create or replace function public.rm_set_gkey(p text, k text) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform rm_guard(p);
  if k is null or k = '' then
    delete from rm_settings where rm_settings.k = 'gkey';
  elsif k !~ '^AIza[A-Za-z0-9_-]{20,60}$' then
    raise exception 'That is not a Google API key';
  else
    insert into rm_settings (k, v) values ('gkey', rm_set_gkey.k) on conflict on constraint rm_settings_pkey do update set v = excluded.v;
  end if;
end $$;

revoke execute on function public.rm_get_gkey(text), public.rm_set_gkey(text, text) from public;
grant execute on function public.rm_get_gkey(text), public.rm_set_gkey(text, text) to anon, authenticated;

-- ---------- office passcode ----------
-- Type your passcode between the quotes, then run. To change it later, edit and run just this line again.
insert into public.rm_settings (k, v) values ('passcode', extensions.crypt('TYPE-YOUR-PASSCODE-HERE', extensions.gen_salt('bf'))) on conflict (k) do update set v = excluded.v;
