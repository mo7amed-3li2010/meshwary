-- مشواري: schema + RLS. Run in Supabase SQL Editor.
create extension if not exists pgcrypto;

create type public.app_role as enum ('customer','courier','admin');
create type public.order_status as enum ('waiting','accepted','pickup','on_way','delivered','cancelled');
create type public.application_status as enum ('pending','approved','rejected');
create type public.delivery_method as enum ('walking','cycling');

create table public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 full_name text,
 phone text,
 role public.app_role not null default 'customer',
 created_at timestamptz not null default now()
);
create table public.courier_applications (
 user_id uuid primary key references public.profiles(id) on delete cascade,
 id_document_path text not null,
 delivery_method public.delivery_method not null,
 status public.application_status not null default 'pending',
 adult_confirmed boolean not null default false check (adult_confirmed = true),
 terms_accepted_at timestamptz not null,
 review_note text,
 reviewed_at timestamptz,
 created_at timestamptz not null default now()
);
create table public.courier_presence (
 user_id uuid primary key references public.profiles(id) on delete cascade,
 is_online boolean not null default false,
 updated_at timestamptz not null default now()
);
create table public.orders (
 id uuid primary key default gen_random_uuid(),
 customer_id uuid not null references public.profiles(id),
 courier_id uuid references public.profiles(id),
 pickup_location text not null,
 dropoff_location text not null,
 details text not null,
 fee numeric(10,2) not null check (fee >= 15),
 status public.order_status not null default 'waiting',
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 delivered_at timestamptz
);
create index orders_status_created_idx on public.orders(status,created_at desc);
create index orders_customer_idx on public.orders(customer_id,created_at desc);
create index orders_courier_idx on public.orders(courier_id,created_at desc);

-- Create a profile from auth signup metadata. Role metadata is intentionally ignored:
-- every new account starts as customer. Admin must promote trusted couriers separately.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path=public as $$
begin
 insert into public.profiles(id,full_name,phone,role)
 values(new.id,coalesce(new.raw_user_meta_data->>'full_name',''),new.phone,'customer')
 on conflict(id) do nothing;
 return new;
end; $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users for each row execute procedure public.handle_new_user();

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.profiles where id=auth.uid() and role='admin');
$$;
create or replace function public.is_approved_courier()
returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.courier_applications where user_id=auth.uid() and status='approved')
 and exists(select 1 from public.profiles where id=auth.uid() and role='courier');
$$;

-- Role is not user-editable. Admin promotion is a trusted SQL operation only.
create or replace function public.prevent_profile_privilege_escalation()
returns trigger language plpgsql as $$
begin
 if auth.uid() is not null and (new.role is distinct from old.role) and not public.is_admin() then
   raise exception 'Role changes are admin-only';
 end if;
 return new;
end; $$;
create trigger profile_role_guard before update on public.profiles for each row execute function public.prevent_profile_privilege_escalation();

alter table public.profiles enable row level security;
alter table public.courier_applications enable row level security;
alter table public.courier_presence enable row level security;
alter table public.orders enable row level security;

create policy "profiles readable by self admin and order counterpart" on public.profiles for select to authenticated
 using (id=auth.uid() or public.is_admin() or exists(select 1 from public.orders o where (o.customer_id=auth.uid() and o.courier_id=profiles.id) or (o.courier_id=auth.uid() and o.customer_id=profiles.id)));
create policy "profiles insert self" on public.profiles for insert to authenticated with check(id=auth.uid() and role='customer');
create policy "profiles update self non-role" on public.profiles for update to authenticated using(id=auth.uid()) with check(id=auth.uid() and role=(select p.role from public.profiles p where p.id=auth.uid()));

create policy "application owner or admin read" on public.courier_applications for select to authenticated using(user_id=auth.uid() or public.is_admin());
create policy "owner submits application" on public.courier_applications for insert to authenticated with check(user_id=auth.uid() and adult_confirmed=true and status='pending');
create policy "owner updates pending application" on public.courier_applications for update to authenticated using(user_id=auth.uid() and status in ('pending','rejected')) with check(user_id=auth.uid() and status='pending' and adult_confirmed=true);
create policy "admin reviews application" on public.courier_applications for update to authenticated using(public.is_admin()) with check(public.is_admin());

create policy "presence visible to authenticated" on public.courier_presence for select to authenticated using(true);
create policy "courier manages own presence" on public.courier_presence for all to authenticated using(user_id=auth.uid() and public.is_approved_courier()) with check(user_id=auth.uid() and public.is_approved_courier());

create policy "customer sees own orders and courier sees assigned or waiting" on public.orders for select to authenticated
 using(customer_id=auth.uid() or courier_id=auth.uid() or (status='waiting' and public.is_approved_courier()) or public.is_admin());
create policy "customer creates own order" on public.orders for insert to authenticated
 with check(customer_id=auth.uid() and courier_id is null and status='waiting' and fee>=15);
create policy "courier accepts available order" on public.orders for update to authenticated
 using((courier_id=auth.uid() or (courier_id is null and status='waiting' and public.is_approved_courier())) or public.is_admin())
 with check(public.is_admin() or courier_id=auth.uid());
create policy "admin can delete orders" on public.orders for delete to authenticated using(public.is_admin());

-- Atomic acceptance prevents two couriers from accepting the same request.
create or replace function public.accept_order(order_id uuid)
returns void language plpgsql security definer set search_path=public as $$
begin
 if not public.is_approved_courier() then raise exception 'Courier account is not approved'; end if;
 update public.orders set courier_id=auth.uid(),status='accepted',updated_at=now()
 where id=order_id and status='waiting' and courier_id is null;
 if not found then raise exception 'Order is no longer available'; end if;
end; $$;
revoke all on function public.accept_order(uuid) from public;
grant execute on function public.accept_order(uuid) to authenticated;

-- Private bucket for sensitive National ID documents (never make this bucket public).
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('courier-ids','courier-ids',false,5242880,array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict(id) do nothing;
create policy "courier uploads own ID" on storage.objects for insert to authenticated
 with check(bucket_id='courier-ids' and (storage.foldername(name))[1]=auth.uid()::text);
create policy "courier reads own ID and admin reads all" on storage.objects for select to authenticated
 using(bucket_id='courier-ids' and ((storage.foldername(name))[1]=auth.uid()::text or public.is_admin()));
create policy "owner can replace own ID" on storage.objects for update to authenticated
 using(bucket_id='courier-ids' and (storage.foldername(name))[1]=auth.uid()::text)
 with check(bucket_id='courier-ids' and (storage.foldername(name))[1]=auth.uid()::text);

-- Enable realtime for order updates.
alter publication supabase_realtime add table public.orders;

-- IMPORTANT: After creating your first account, promote the intended administrator manually:
-- update public.profiles set role='admin' where id='AUTH_USER_UUID';
-- To approve a courier, the admin UI updates courier_applications.status. Then promote the role:
-- update public.profiles set role='courier' where id='COURIER_USER_UUID';
-- Keep service_role keys server-side only. Never put them in VITE_ environment variables.