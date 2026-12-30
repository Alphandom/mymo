-- Esquema inicial de mymo en Supabase: el espejo de la base del celular
-- (esquema local v4), con dueño por fila y seguridad por usuario.
--
-- Decisiones:
-- * Los ids son texto y la llave primaria es (owner_id, id): el celular crea
--   los ids (UUID) sin conexión, y las categorías del sistema usan ids fijos
--   ('rendimientos', 'por-asignar-gasto'...) que se repiten en cada usuario.
-- * Las llaves foráneas incluyen owner_id: una fila solo puede apuntar a filas
--   del mismo dueño.
-- * Nada se borra: deleted_at marca el borrado, como en el celular.
-- * synced_at lo pone el servidor en cada escritura; el celular lo usa para
--   bajar solo lo que cambió desde la última sincronización.
-- * Dinero en centavos (bigint) y tasas en centésimas de punto, como en la app.

-- ---------------------------------------------------------------------------
-- Perfiles: uno por usuario de Supabase Auth.
-- ---------------------------------------------------------------------------

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null default '' check (char_length(display_name) <= 60),
  created_at timestamptz not null default now()
);

-- Crea el perfil al registrarse.
create function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'display_name', ''));
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------------
-- Marca de sincronización
-- ---------------------------------------------------------------------------

create function public.touch_synced_at()
returns trigger
language plpgsql
as $$
begin
  new.synced_at = now();
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Cuentas (las inversiones también tienen su cuenta)
-- ---------------------------------------------------------------------------

create table public.accounts (
  owner_id uuid not null default auth.uid()
    references auth.users (id) on delete cascade,
  id text not null,
  created_at timestamptz not null,
  updated_at timestamptz not null,
  deleted_at timestamptz,
  synced_at timestamptz not null default now(),
  name text not null check (char_length(name) between 1 and 60),
  initial_cents bigint not null default 0,
  primary key (owner_id, id)
);

-- ---------------------------------------------------------------------------
-- Categorías con subcategorías sin límite de niveles
-- ---------------------------------------------------------------------------

create table public.categories (
  owner_id uuid not null default auth.uid()
    references auth.users (id) on delete cascade,
  id text not null,
  created_at timestamptz not null,
  updated_at timestamptz not null,
  deleted_at timestamptz,
  synced_at timestamptz not null default now(),
  name text not null check (char_length(name) between 1 and 60),
  kind text not null check (kind in ('expense', 'income')),
  parent_id text,
  primary key (owner_id, id),
  foreign key (owner_id, parent_id) references public.categories (owner_id, id),
  check (parent_id is null or parent_id <> id)
);

-- ---------------------------------------------------------------------------
-- Movimientos
-- ---------------------------------------------------------------------------

create table public.movements (
  owner_id uuid not null default auth.uid()
    references auth.users (id) on delete cascade,
  id text not null,
  created_at timestamptz not null,
  updated_at timestamptz not null,
  deleted_at timestamptz,
  synced_at timestamptz not null default now(),
  type text not null check (type in ('expense', 'income', 'transfer')),
  -- Monto en centavos de currency, siempre positivo.
  amount_cents bigint not null check (amount_cents > 0),
  currency text not null check (currency in ('cop', 'usd', 'eur')),
  -- Centavos de COP por unidad de currency ese día (100 para COP).
  rate_cents bigint not null check (rate_cents > 0),
  -- Valor en COP congelado con la tasa de ese día.
  cop_cents bigint not null check (cop_cents > 0),
  account_id text not null,
  to_account_id text,
  category_id text,
  note text not null default '',
  occurred_on date not null,
  primary key (owner_id, id),
  foreign key (owner_id, account_id) references public.accounts (owner_id, id),
  foreign key (owner_id, to_account_id) references public.accounts (owner_id, id),
  foreign key (owner_id, category_id) references public.categories (owner_id, id),
  check (currency <> 'cop' or rate_cents = 100),
  -- Una transferencia va a otra cuenta y no tiene categoría.
  check (
    (type = 'transfer' and to_account_id is not null
      and to_account_id <> account_id and category_id is null)
    or (type <> 'transfer' and to_account_id is null)
  )
);

create index movements_owner_occurred_on on public.movements (owner_id, occurred_on);

-- ---------------------------------------------------------------------------
-- Inversiones y préstamos: la ficha de una cuenta
-- ---------------------------------------------------------------------------

create table public.investments (
  owner_id uuid not null default auth.uid()
    references auth.users (id) on delete cascade,
  id text not null,
  created_at timestamptz not null,
  updated_at timestamptz not null,
  deleted_at timestamptz,
  synced_at timestamptz not null default now(),
  account_id text not null,
  type text not null
    check (type in ('cdt', 'highYield', 'fund', 'other', 'loan')),
  -- Banco, entidad o persona.
  counterparty text not null default '',
  -- Tasa efectiva anual en centésimas de punto (12,5 % → 1250).
  rate_bp integer check (rate_bp between 0 and 100000),
  -- Inicio del plazo actual: cambia al renovar.
  start_on date not null,
  maturity_on date,
  payout text check (payout in ('atMaturity', 'monthly')),
  note text not null default '',
  closed_on date,
  primary key (owner_id, id),
  unique (owner_id, account_id),
  foreign key (owner_id, account_id) references public.accounts (owner_id, id),
  check (maturity_on is null or maturity_on > start_on),
  check (payout is null or type = 'cdt')
);

-- ---------------------------------------------------------------------------
-- Sincronización y seguridad, iguales en las cuatro tablas
-- ---------------------------------------------------------------------------

do $$
declare
  t text;
begin
  foreach t in array array['accounts', 'categories', 'movements', 'investments']
  loop
    -- Para bajar lo que cambió: WHERE owner_id = ? AND synced_at > ?
    execute format(
      'create index %1$s_owner_synced_at on public.%1$s (owner_id, synced_at)', t);
    execute format(
      'create trigger %1$s_touch_synced_at before insert or update on public.%1$s '
      'for each row execute function public.touch_synced_at()', t);

    -- Cada usuario ve y escribe solo sus filas. No hay política de DELETE:
    -- los borrados son lógicos (deleted_at).
    execute format('alter table public.%s enable row level security', t);
    execute format(
      'create policy "Leer lo propio" on public.%s for select '
      'to authenticated using (owner_id = (select auth.uid()))', t);
    execute format(
      'create policy "Crear lo propio" on public.%s for insert '
      'to authenticated with check (owner_id = (select auth.uid()))', t);
    execute format(
      'create policy "Editar lo propio" on public.%s for update '
      'to authenticated using (owner_id = (select auth.uid())) '
      'with check (owner_id = (select auth.uid()))', t);
  end loop;
end;
$$;

alter table public.profiles enable row level security;

create policy "Leer su perfil" on public.profiles for select
  to authenticated using (id = (select auth.uid()));

create policy "Editar su perfil" on public.profiles for update
  to authenticated using (id = (select auth.uid()))
  with check (id = (select auth.uid()));
