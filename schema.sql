-- AFRONT Workspace: executar no SQL Editor do projeto Supabase.
-- Acesso fechado por convite: não atives o registo público de utilizadores.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  display_name text not null default '',
  role text not null check (role in ('ceo','cofounder','professional','client')),
  client_brand_id uuid,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  constraint client_profile_has_brand check (role <> 'client' or client_brand_id is not null)
);

create table if not exists public.brands (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  description text not null default '',
  status text not null default 'Ativa',
  created_at timestamptz not null default now()
);

alter table public.profiles drop constraint if exists profiles_client_brand_id_fkey;
alter table public.profiles add constraint profiles_client_brand_id_fkey foreign key (client_brand_id) references public.brands(id) on delete set null;

create table if not exists public.brand_members (
  brand_id uuid not null references public.brands(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  can_upload boolean not null default true,
  created_at timestamptz not null default now(),
  primary key (brand_id,user_id)
);

create table if not exists public.assets (
  id uuid primary key default gen_random_uuid(),
  brand_id uuid not null references public.brands(id) on delete cascade,
  title text not null,
  kind text not null check (kind in ('file','link')),
  file_name text,
  storage_path text,
  external_url text,
  status text not null default 'received' check (status in ('received','review','approved')),
  uploaded_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  constraint asset_has_source check (
    (kind='file' and storage_path is not null and external_url is null)
    or (kind='link' and external_url ~ '^https?://' and storage_path is null)
  )
);

create index if not exists brand_members_user_idx on public.brand_members(user_id);
create index if not exists assets_brand_created_idx on public.assets(brand_id,created_at desc);

create or replace function public.afront_is_exec()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.active and p.role in ('ceo','cofounder')
  );
$$;

create or replace function public.afront_can_upload(target_brand uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select public.afront_is_exec() or exists (
    select 1 from public.brand_members bm
    join public.profiles p on p.id=bm.user_id
    where bm.brand_id=target_brand and bm.user_id=(select auth.uid()) and bm.can_upload and p.active
  ) or exists (
    select 1 from public.profiles p
    where p.id=(select auth.uid()) and p.active and p.role='client' and p.client_brand_id=target_brand
  );
$$;

create or replace function public.afront_has_brand_access(target_brand uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select public.afront_is_exec() or exists (
    select 1 from public.brand_members bm
    join public.profiles p on p.id=bm.user_id
    where bm.brand_id=target_brand and bm.user_id=(select auth.uid()) and p.active
  ) or exists (
    select 1 from public.profiles p
    where p.id=(select auth.uid()) and p.active and p.role='client' and p.client_brand_id=target_brand
  );
$$;

revoke all on function public.afront_is_exec() from public;
revoke all on function public.afront_can_upload(uuid) from public;
revoke all on function public.afront_has_brand_access(uuid) from public;
grant execute on function public.afront_is_exec() to authenticated;
grant execute on function public.afront_can_upload(uuid) to authenticated;
grant execute on function public.afront_has_brand_access(uuid) to authenticated;

alter table public.profiles enable row level security;
alter table public.brands enable row level security;
alter table public.brand_members enable row level security;
alter table public.assets enable row level security;

-- Explicit grants; RLS below remains the source of row-level authorization.
grant usage on schema public to authenticated;
grant select on public.profiles to authenticated;
grant select,insert,update,delete on public.brands to authenticated;
grant select,insert,update,delete on public.brand_members to authenticated;
grant select,insert,update,delete on public.assets to authenticated;

-- Users can read their own profile. Executives can read the team directory.
drop policy if exists profiles_read_self_or_exec on public.profiles;
create policy profiles_read_self_or_exec on public.profiles for select to authenticated
using (id=(select auth.uid()) or public.afront_is_exec());
-- No self-service profile insert/update/delete. Create profiles in the SQL Editor as project owner.
revoke insert, update, delete on public.profiles from authenticated;

drop policy if exists brands_read_accessible on public.brands;
create policy brands_read_accessible on public.brands for select to authenticated
using (public.afront_has_brand_access(id));
drop policy if exists brands_exec_manage on public.brands;
create policy brands_exec_manage on public.brands for all to authenticated
using (public.afront_is_exec()) with check (public.afront_is_exec());

drop policy if exists brand_members_read_accessible on public.brand_members;
create policy brand_members_read_accessible on public.brand_members for select to authenticated
using (public.afront_is_exec() or user_id=(select auth.uid()) or public.afront_has_brand_access(brand_id));
drop policy if exists brand_members_exec_manage on public.brand_members;
create policy brand_members_exec_manage on public.brand_members for all to authenticated
using (public.afront_is_exec()) with check (public.afront_is_exec());

-- Read assets only inside a brand the authenticated profile can access.
drop policy if exists assets_read_accessible on public.assets;
create policy assets_read_accessible on public.assets for select to authenticated
using (public.afront_has_brand_access(brand_id));
-- Members and clients can add materials only to brands explicitly assigned to them.
drop policy if exists assets_add_to_assigned_brand on public.assets;
create policy assets_add_to_assigned_brand on public.assets for insert to authenticated
with check (
  uploaded_by=(select auth.uid())
  and public.afront_can_upload(brand_id)
  and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.active)
);
-- Only CEO/co-founder can update approval status or remove metadata.
drop policy if exists assets_exec_update on public.assets;
create policy assets_exec_update on public.assets for update to authenticated
using (public.afront_is_exec()) with check (public.afront_is_exec());
drop policy if exists assets_exec_delete on public.assets;
create policy assets_exec_delete on public.assets for delete to authenticated
using (public.afront_is_exec());

-- Private file bucket: clients/team can read only files for their assigned brand.
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('afront-assets','afront-assets',false,52428800,array[
 'image/jpeg','image/png','image/webp','image/gif','video/mp4','video/quicktime','video/webm',
 'application/pdf','application/zip','application/msword',
 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
])
on conflict (id) do update set public=false,file_size_limit=52428800;

drop policy if exists afront_storage_read_access on storage.objects;
create policy afront_storage_read_access on storage.objects for select to authenticated
using (bucket_id='afront-assets' and public.afront_has_brand_access(
  (select b.id from public.brands b where b.id::text=split_part(name,'/',1))
));
drop policy if exists afront_storage_upload_assigned on storage.objects;
create policy afront_storage_upload_assigned on storage.objects for insert to authenticated
with check (
  bucket_id='afront-assets'
  and split_part(name,'/',2)=(select auth.uid())::text
  and public.afront_can_upload((select b.id from public.brands b where b.id::text=split_part(name,'/',1)))
);
drop policy if exists afront_storage_update_exec on storage.objects;
create policy afront_storage_update_exec on storage.objects for update to authenticated
using (bucket_id='afront-assets' and public.afront_is_exec())
with check (bucket_id='afront-assets' and public.afront_is_exec());
drop policy if exists afront_storage_delete_exec on storage.objects;
create policy afront_storage_delete_exec on storage.objects for delete to authenticated
using (bucket_id='afront-assets' and public.afront_is_exec());

-- Exemplo de primeiro perfil executivo (substitui UID, e-mail e nome pelos reais):
-- insert into public.profiles(id,email,display_name,role)
-- values ('UID_DO_AUTH_USER','julia@afront.pt','Júlia Sampaio','ceo');
