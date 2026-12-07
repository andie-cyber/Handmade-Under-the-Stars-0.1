-- Handmade Under the Stars Business Manager
-- Initial multi-tenant schema for Supabase PostgreSQL.
-- Apply only to a NEW Supabase project after reviewing the migration.
-- Do not paste a service-role/secret key into the browser or GitHub.

begin;
create extension if not exists pgcrypto;
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
grant usage on schema private to authenticated;

-- Accounts are Supabase Auth users. Profiles contain non-auth display details only.
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.businesses (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 160),
  legal_name text,
  currency_code char(3) not null default 'CAD',
  country_code char(2) not null default 'CA',
  timezone text not null default 'America/Vancouver',
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- One person can own several businesses and be invited into other businesses.
create table public.business_members (
  business_id uuid not null references public.businesses(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('owner','admin','manager','staff','viewer')),
  status text not null default 'active' check (status in ('active','suspended')),
  joined_at timestamptz not null default now(),
  primary key (business_id, user_id)
);
create index business_members_user_id_idx on public.business_members(user_id);

create table public.business_invitations (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  email text not null,
  role text not null check (role in ('admin','manager','staff','viewer')),
  invited_by uuid not null references auth.users(id),
  token_hash text not null unique,
  status text not null default 'pending' check (status in ('pending','accepted','revoked','expired')),
  expires_at timestamptz not null,
  created_at timestamptz not null default now(),
  accepted_at timestamptz
);
create index business_invitations_business_idx on public.business_invitations(business_id);

create table public.business_settings (
  business_id uuid primary key references public.businesses(id) on delete cascade,
  tax_mode text not null default 'separate' check (tax_mode in ('separate','inclusive','none')),
  default_tax_rate numeric(7,4) not null default 0 check (default_tax_rate >= 0),
  updated_at timestamptz not null default now()
);

-- Membership helpers. SECURITY DEFINER avoids recursive RLS checks on business_members.
create or replace function private.is_business_member(p_business_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.business_members bm
    where bm.business_id = p_business_id
      and bm.user_id = (select auth.uid())
      and bm.status = 'active'
  );
$$;
create or replace function private.has_business_role(p_business_id uuid, p_roles text[])
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.business_members bm
    where bm.business_id = p_business_id
      and bm.user_id = (select auth.uid())
      and bm.status = 'active'
      and bm.role = any(p_roles)
  );
$$;
revoke all on function private.is_business_member(uuid) from public;
revoke all on function private.has_business_role(uuid,text[]) from public;
grant execute on function private.is_business_member(uuid) to authenticated;
grant execute on function private.has_business_role(uuid,text[]) to authenticated;

-- Atomic business creation: caller becomes its first owner.
create or replace function public.create_business(p_name text, p_currency_code char(3) default 'CAD')
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_business_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if p_name is null or length(trim(p_name)) = 0 then raise exception 'Business name required'; end if;
  insert into public.businesses(name, currency_code, created_by)
  values (trim(p_name), coalesce(p_currency_code, 'CAD'), auth.uid())
  returning id into v_business_id;
  insert into public.business_members(business_id, user_id, role)
  values (v_business_id, auth.uid(), 'owner');
  insert into public.business_settings(business_id) values (v_business_id);
  return v_business_id;
end;
$$;
revoke all on function public.create_business(text,char) from public, anon;
grant execute on function public.create_business(text,char) to authenticated;

-- Core operational tables. All quantities use decimal numeric fields; currency uses CAD-compatible precision.
create table public.materials (
  id uuid primary key default gen_random_uuid(), business_id uuid not null references public.businesses(id) on delete cascade,
  name text not null, category text, unit text not null, opening_quantity numeric(16,4) not null default 0,
  opening_cost numeric(14,4) not null default 0, reorder_level numeric(16,4), notes text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (business_id, id), check (opening_quantity >= 0), check (opening_cost >= 0)
);
create index materials_business_idx on public.materials(business_id);

create table public.suppliers (
  id uuid primary key default gen_random_uuid(), business_id uuid not null references public.businesses(id) on delete cascade,
  name text not null, contact_name text, phone text, email text, website text, notes text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (business_id, id)
);
create index suppliers_business_idx on public.suppliers(business_id);

create table public.purchases (
  id uuid primary key default gen_random_uuid(), business_id uuid not null references public.businesses(id) on delete cascade,
  supplier_id uuid, purchase_date date not null default current_date, currency_code char(3) not null default 'CAD',
  subtotal numeric(14,2) not null default 0, tax_total numeric(14,2) not null default 0,
  receipt_reference text, payment_method text, notes text, created_by uuid not null default auth.uid() references auth.users(id),
  created_at timestamptz not null default now(),
  unique (business_id, id),
  foreign key (business_id, supplier_id) references public.suppliers(business_id, id),
  check (subtotal >= 0 and tax_total >= 0)
);
create index purchases_business_date_idx on public.purchases(business_id, purchase_date desc);

create table public.purchase_items (
  id uuid primary key default gen_random_uuid(), business_id uuid not null,
  purchase_id uuid not null, material_id uuid not null, description text,
  quantity numeric(16,4) not null check (quantity > 0), unit text not null,
  unit_cost numeric(14,6) not null check (unit_cost >= 0), line_subtotal numeric(14,2) not null check (line_subtotal >= 0),
  tax_amount numeric(14,2) not null default 0 check (tax_amount >= 0),
  foreign key (business_id, purchase_id) references public.purchases(business_id, id) on delete cascade,
  foreign key (business_id, material_id) references public.materials(business_id, id)
);
create index purchase_items_business_idx on public.purchase_items(business_id);

create table public.products (
  id uuid primary key default gen_random_uuid(), business_id uuid not null references public.businesses(id) on delete cascade,
  name text not null, product_type text not null check (product_type in ('crochet','baked_good','other')),
  description text, selling_price numeric(14,2), is_active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (business_id, id), check (selling_price is null or selling_price >= 0)
);
create index products_business_idx on public.products(business_id);

create table public.product_components (
  id uuid primary key default gen_random_uuid(), business_id uuid not null,
  product_id uuid not null, material_id uuid not null, quantity numeric(16,4) not null check (quantity > 0), unit text not null,
  foreign key (business_id, product_id) references public.products(business_id, id) on delete cascade,
  foreign key (business_id, material_id) references public.materials(business_id, id)
);

create table public.production_batches (
  id uuid primary key default gen_random_uuid(), business_id uuid not null,
  product_id uuid not null, batch_date date not null default current_date,
  quantity_made numeric(16,4) not null check (quantity_made > 0), notes text,
  created_by uuid not null default auth.uid() references auth.users(id), created_at timestamptz not null default now(),
  foreign key (business_id, product_id) references public.products(business_id, id)
);

create table public.inventory_movements (
  id uuid primary key default gen_random_uuid(), business_id uuid not null references public.businesses(id) on delete cascade,
  material_id uuid, product_id uuid, movement_type text not null check (movement_type in ('opening','purchase','production_use','production_output','sale','adjustment','waste','return')),
  quantity_delta numeric(16,4) not null check (quantity_delta <> 0), unit text not null,
  reference_type text, reference_id uuid, occurred_at timestamptz not null default now(),
  created_by uuid not null default auth.uid() references auth.users(id), notes text,
  check ((material_id is not null)::int + (product_id is not null)::int = 1),
  foreign key (business_id, material_id) references public.materials(business_id, id),
  foreign key (business_id, product_id) references public.products(business_id, id)
);
create index inventory_movements_material_idx on public.inventory_movements(business_id, material_id, occurred_at);
create index inventory_movements_product_idx on public.inventory_movements(business_id, product_id, occurred_at);

create table public.sales (
  id uuid primary key default gen_random_uuid(), business_id uuid not null references public.businesses(id) on delete cascade,
  sale_date timestamptz not null default now(), channel text, subtotal numeric(14,2) not null default 0,
  tax_total numeric(14,2) not null default 0, discount_total numeric(14,2) not null default 0,
  payment_method text, notes text, created_by uuid not null default auth.uid() references auth.users(id),
  check (subtotal >= 0 and tax_total >= 0 and discount_total >= 0)
);
create table public.sale_items (
  id uuid primary key default gen_random_uuid(), business_id uuid not null,
  sale_id uuid not null, product_id uuid not null, quantity numeric(16,4) not null check (quantity > 0),
  unit_price numeric(14,2) not null check (unit_price >= 0), tax_amount numeric(14,2) not null default 0 check (tax_amount >= 0),
  foreign key (business_id, sale_id) references public.sales(business_id, id) on delete cascade,
  foreign key (business_id, product_id) references public.products(business_id, id)
);

create table public.expenses (
  id uuid primary key default gen_random_uuid(), business_id uuid not null references public.businesses(id) on delete cascade,
  expense_date date not null default current_date, category text not null, description text,
  subtotal numeric(14,2) not null default 0, tax_amount numeric(14,2) not null default 0,
  receipt_reference text, created_by uuid not null default auth.uid() references auth.users(id), created_at timestamptz not null default now(),
  check (subtotal >= 0 and tax_amount >= 0)
);

-- RLS: business membership is the single authorization boundary.
-- Every tenant-owned table receives the same membership-scoped policy.
do $$
declare t text;
begin
  foreach t in array array[
    'businesses','business_members','business_invitations','business_settings','materials','suppliers',
    'purchases','purchase_items','products','product_components','production_batches',
    'inventory_movements','sales','sale_items','expenses'
  ] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from anon, authenticated', t);
    execute format('grant select, insert, update, delete on table public.%I to authenticated', t);
  end loop;
end $$;

-- Profiles are strictly self-readable/editable.
alter table public.profiles enable row level security;
revoke all on public.profiles from anon, authenticated;
grant select, insert, update on public.profiles to authenticated;
create policy profile_select_self on public.profiles for select to authenticated using (id = (select auth.uid()));
create policy profile_insert_self on public.profiles for insert to authenticated with check (id = (select auth.uid()));
create policy profile_update_self on public.profiles for update to authenticated using (id = (select auth.uid())) with check (id = (select auth.uid()));

-- Business metadata: members can read; owner/admin can update. Creation happens via create_business().
create policy business_select_member on public.businesses for select to authenticated using (private.is_business_member(id));
create policy business_update_admin on public.businesses for update to authenticated using (private.has_business_role(id, array['owner','admin'])) with check (private.has_business_role(id, array['owner','admin']));
create policy business_delete_owner on public.businesses for delete to authenticated using (private.has_business_role(id, array['owner']));

-- Membership list is visible to workspace members. Client-side membership changes are restricted;
-- invitation acceptance and role changes must be performed by trusted server functions.
create policy members_select_member on public.business_members for select to authenticated using (private.is_business_member(business_id));
create policy members_update_owner on public.business_members for update to authenticated using (private.has_business_role(business_id, array['owner'])) with check (private.has_business_role(business_id, array['owner']));
create policy members_delete_owner on public.business_members for delete to authenticated using (private.has_business_role(business_id, array['owner']) and role <> 'owner');

-- Invitation records are readable by workspace owners/admins; all writes go through trusted server functions.
create policy invitations_select_admin on public.business_invitations for select to authenticated using (private.has_business_role(business_id, array['owner','admin']));

-- Shared tenant policy for ordinary business data.
do $$
declare t text;
begin
  foreach t in array array['business_settings','materials','suppliers','purchases','purchase_items','products','product_components','production_batches','inventory_movements','sales','sale_items','expenses'] loop
    execute format('create policy tenant_select_%I on public.%I for select to authenticated using (private.is_business_member(business_id))', t, t);
    execute format('create policy tenant_insert_%I on public.%I for insert to authenticated with check (private.has_business_role(business_id, array[''owner'',''admin'',''manager'',''staff'']))', t, t);
    execute format('create policy tenant_update_%I on public.%I for update to authenticated using (private.has_business_role(business_id, array[''owner'',''admin'',''manager''])) with check (private.has_business_role(business_id, array[''owner'',''admin'',''manager'']))', t, t);
    execute format('create policy tenant_delete_%I on public.%I for delete to authenticated using (private.has_business_role(business_id, array[''owner'',''admin'']))', t, t);
  end loop;
end $$;

-- Do not allow anonymous access to any application table.
commit;
