-- ============================================================
-- NAMAK RESERVATION SYSTEM — Supabase schema
-- Run this once in: Supabase Dashboard → SQL Editor → New query
-- ============================================================

-- ---------- SETTINGS (single row) ----------
create table public.settings (
  id int primary key default 1 check (id = 1),
  restaurant_name text not null default 'Namak Restaurant',
  total_seats int not null default 60 check (total_seats > 0),
  online_seats int not null default 48 check (online_seats >= 0),
  open_min int not null default 720,          -- 12:00 PM
  last_seating_min int not null default 1260, -- 9:00 PM
  slot_interval int not null default 30,
  seating_duration int not null default 60,
  updated_at timestamptz not null default now(),
  check (online_seats <= total_seats),
  check (last_seating_min > open_min)
);
insert into public.settings (id) values (1);

-- ---------- RESERVATIONS (one row per booking — never overwritten) ----------
create table public.reservations (
  id uuid primary key default gen_random_uuid(),
  date date not null,
  time_min int not null,                       -- minutes from midnight (e.g. 780 = 1:00 PM)
  guests int not null check (guests > 0),
  name text not null,
  phone text,
  notes text,
  status text not null default 'confirmed'
    check (status in ('confirmed','seated','completed','cancelled','no_show')),
  source text not null default 'online' check (source in ('online','phone','walk_in')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index reservations_date_idx on public.reservations (date);
create index reservations_status_idx on public.reservations (date, status);

-- ---------- AVAILABILITY (public, but exposes NO personal data) ----------
-- Returns seats already occupied per slot for a date. Only counts active bookings.
create or replace function public.get_occupancy(p_date date)
returns table (slot_min int, seats_taken bigint)
language sql
security definer
set search_path = public
as $$
  with s as (select * from settings where id = 1),
  slots as (
    select generate_series(s.open_min, s.last_seating_min, s.slot_interval) as slot_min
    from s
  )
  select
    slots.slot_min,
    coalesce(sum(r.guests) filter (
      where slots.slot_min >= r.time_min
        and slots.slot_min <  r.time_min + (select seating_duration from s)
        and r.status in ('confirmed','seated')
    ), 0) as seats_taken
  from slots
  left join reservations r on r.date = p_date
  group by slots.slot_min
  order by slots.slot_min;
$$;

-- ---------- SAFE BOOKING (race-proof: capacity checked inside the transaction) ----------
create or replace function public.book_reservation(
  p_date date, p_time_min int, p_guests int,
  p_name text, p_phone text default null, p_notes text default null,
  p_source text default 'online'
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_settings settings%rowtype;
  v_cap int;
  v_slot int;
  v_taken int;
  v_id uuid;
begin
  select * into v_settings from settings where id = 1;

  -- Online bookings respect the walk-in reserve; staff can use the full room.
  v_cap := case when p_source = 'online' then v_settings.online_seats
                else v_settings.total_seats end;

  if p_time_min < v_settings.open_min or p_time_min > v_settings.last_seating_min then
    raise exception 'Requested time is outside seating hours.';
  end if;

  -- Serialize concurrent bookings for the same date so two parties
  -- can never both squeeze into the last seats.
  perform pg_advisory_xact_lock(hashtext('resv-' || p_date::text));

  v_slot := p_time_min;
  while v_slot < p_time_min + v_settings.seating_duration loop
    select coalesce(sum(guests), 0) into v_taken
    from reservations
    where date = p_date
      and status in ('confirmed','seated')
      and v_slot >= time_min
      and v_slot <  time_min + v_settings.seating_duration;

    if v_taken + p_guests > v_cap then
      raise exception 'Not enough seats at that time. Only % remain.', greatest(v_cap - v_taken, 0);
    end if;
    v_slot := v_slot + v_settings.slot_interval;
  end loop;

  insert into reservations (date, time_min, guests, name, phone, notes, source)
  values (p_date, p_time_min, p_guests, p_name, p_phone, p_notes, p_source)
  returning id into v_id;

  return v_id;
end;
$$;

-- ---------- ROW LEVEL SECURITY ----------
alter table public.reservations enable row level security;
alter table public.settings enable row level security;

-- The PUBLIC (anon key, used by the booking page) gets NO direct table access.
-- It can only call get_occupancy() and book_reservation() — so guest names
-- and phone numbers are never sent to the customer's browser.
revoke all on public.reservations from anon;
revoke all on public.settings from anon;
-- ...but the booking page must READ settings (hours, capacity) to draw slots.
-- An RLS policy alone is not enough: the role also needs a table-level GRANT.
grant select on public.settings to anon;
grant execute on function public.get_occupancy(date) to anon;
grant execute on function public.book_reservation(date, int, int, text, text, text, text) to anon;

-- Anyone may read the non-sensitive parts of settings (hours, capacity)
create policy "settings readable" on public.settings
  for select to anon, authenticated using (true);

-- STAFF (logged in via Supabase Auth) can see and manage all reservations
create policy "staff read reservations" on public.reservations
  for select to authenticated using (true);
create policy "staff insert reservations" on public.reservations
  for insert to authenticated with check (true);
create policy "staff update reservations" on public.reservations
  for update to authenticated using (true);
-- Note: no DELETE policy on purpose — cancel by setting status = 'cancelled'
-- so your history is never lost.

-- ADMINS: users listed here may change settings
create table public.admins (
  user_id uuid primary key references auth.users (id) on delete cascade
);
alter table public.admins enable row level security;
create policy "admins visible to staff" on public.admins
  for select to authenticated using (true);

create policy "admins update settings" on public.settings
  for update to authenticated
  using (exists (select 1 from admins where user_id = auth.uid()));

-- ---------- keep updated_at fresh ----------
create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin new.updated_at = now(); return new; end; $$;
create trigger reservations_touch before update on public.reservations
  for each row execute function public.touch_updated_at();
