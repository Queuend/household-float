-- Run once in a NEW Supabase project using SQL Editor.
begin;
create table public.float_members (
  user_id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (char_length(display_name) between 1 and 80),
  role text not null check (role in ('admin','carer'))
);
create table public.float_accounts (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 1 and 80),
  created_at timestamptz not null default now()
);
create table public.float_access (
  account_id uuid not null references public.float_accounts(id),
  user_id uuid not null references public.float_members(user_id) on delete cascade,
  primary key (account_id,user_id)
);
create table public.float_ledger (
  account_id uuid not null references public.float_accounts(id),
  id uuid primary key,
  created_at timestamptz not null default now(),
  kind text not null check (kind in ('expense','topup','reversal')),
  amount_pence integer not null check (amount_pence between -10000000 and 10000000 and amount_pence <> 0),
  description text not null check (char_length(description) between 1 and 500),
  entered_by uuid not null,
  entered_name text not null,
  reverses uuid unique references public.float_ledger(id),
  check ((kind='expense' and amount_pence<0 and reverses is null) or
         (kind='topup' and amount_pence>0 and reverses is null) or
         (kind='reversal' and reverses is not null))
);
alter table public.float_members enable row level security;
alter table public.float_accounts enable row level security;
alter table public.float_access enable row level security;
alter table public.float_ledger enable row level security;
revoke all on public.float_members, public.float_accounts, public.float_access, public.float_ledger from public, anon, authenticated;
grant select on public.float_members, public.float_accounts, public.float_access, public.float_ledger to authenticated;
create policy own_membership on public.float_members for select to authenticated using (user_id = (select auth.uid()));
create function public.float_can_access(p_account uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.float_members m where m.user_id=auth.uid() and
    (m.role='admin' or exists(select 1 from public.float_access a where a.user_id=m.user_id and a.account_id=p_account)));
$$;
create function public.float_is_admin() returns boolean language sql stable security definer set search_path = '' as $$
  select exists(select 1 from public.float_members where user_id=auth.uid() and role='admin');
$$;
revoke all on function public.float_can_access(uuid), public.float_is_admin() from public, anon, authenticated;
grant execute on function public.float_can_access(uuid), public.float_is_admin() to authenticated;
create policy visible_accounts on public.float_accounts for select to authenticated using (public.float_can_access(id));
create policy visible_access on public.float_access for select to authenticated using (user_id=(select auth.uid()) or public.float_is_admin());
create policy visible_ledger on public.float_ledger for select to authenticated using (public.float_can_access(account_id));
create index float_ledger_account_date on public.float_ledger(account_id, created_at desc, id desc);
create index float_access_user on public.float_access(user_id);

-- Security-invoker: both tables' RLS policies still apply to this aggregate.
create function public.list_float_accounts() returns table(id uuid, name text, balance_pence bigint)
language sql stable security invoker set search_path = '' as $$
  select a.id,a.name,coalesce(sum(l.amount_pence),0)::bigint
  from public.float_accounts a left join public.float_ledger l on l.account_id=a.id
  group by a.id,a.name order by a.name,a.id;
$$;
create function public.create_float_account(p_name text) returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if not public.float_is_admin() then raise exception 'Administrator access required'; end if;
  if p_name is null or char_length(btrim(p_name)) not between 1 and 80 then raise exception 'Enter an account name (1–80 characters)'; end if;
  insert into public.float_accounts(name) values(btrim(p_name)) returning id into v_id;
  return v_id;
end;
$$;
create function public.rename_float_account(p_account uuid,p_name text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.float_is_admin() then raise exception 'Administrator access required'; end if;
  if p_name is null or char_length(btrim(p_name)) not between 1 and 80 then raise exception 'Enter an account name (1–80 characters)'; end if;
  update public.float_accounts set name=btrim(p_name) where id=p_account;
  if not found then raise exception 'Account not found'; end if;
end;
$$;
create function public.assign_float_carer(p_account uuid,p_email text,p_name text) returns void language plpgsql security definer set search_path = '' as $$
declare v_user uuid;
begin
  if not public.float_is_admin() then raise exception 'Administrator access required'; end if;
  if not exists(select 1 from public.float_accounts where id=p_account) then raise exception 'Account not found'; end if;
  if p_name is null or char_length(btrim(p_name)) not between 1 and 80 then raise exception 'Enter a name (1–80 characters)'; end if;
  select id into v_user from auth.users where lower(email)=lower(btrim(p_email));
  if not found then raise exception 'Create this carer login in Supabase Authentication first'; end if;
  insert into public.float_members(user_id,display_name,role) values(v_user,btrim(p_name),'carer') on conflict(user_id) do nothing;
  if not exists(select 1 from public.float_members where user_id=v_user and role='carer') then raise exception 'Administrators already have access to all accounts'; end if;
  insert into public.float_access(account_id,user_id) values(p_account,v_user) on conflict do nothing;
end;
$$;
create function public.list_float_carers(p_account uuid) returns table(user_id uuid,display_name text,email text)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.float_is_admin() then raise exception 'Administrator access required'; end if;
  return query select m.user_id,m.display_name,u.email::text from public.float_access a
    join public.float_members m on m.user_id=a.user_id join auth.users u on u.id=m.user_id
    where a.account_id=p_account order by m.display_name;
end;
$$;
create function public.remove_float_carer(p_account uuid,p_user uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.float_is_admin() then raise exception 'Administrator access required'; end if;
  perform pg_advisory_xact_lock(782641);
  delete from public.float_access where account_id=p_account and user_id=p_user;
end;
$$;
revoke all on function public.list_float_accounts(), public.create_float_account(text), public.rename_float_account(uuid,text), public.assign_float_carer(uuid,text,text), public.list_float_carers(uuid), public.remove_float_carer(uuid,uuid) from public, anon, authenticated;
grant execute on function public.list_float_accounts(), public.create_float_account(text), public.rename_float_account(uuid,text), public.assign_float_carer(uuid,text,text), public.list_float_carers(uuid), public.remove_float_carer(uuid,uuid) to authenticated;

create function public.record_float_entry(p_account uuid, p_id uuid, p_kind text, p_pence integer, p_description text, p_reverses uuid default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  m public.float_members%rowtype;
  old_entry public.float_ledger%rowtype;
  existing public.float_ledger%rowtype;
  v_amount integer;
  v_description text := btrim(p_description);
begin
  perform pg_advisory_xact_lock(782641);
  select * into m from public.float_members where user_id=auth.uid();
  if not found or not public.float_can_access(p_account) or not exists(select 1 from public.float_accounts where id=p_account) then raise exception 'Account not authorised'; end if;
  if p_id is null or p_kind is null or p_kind not in ('expense','topup','reversal') then raise exception 'Invalid transaction'; end if;
  if p_kind <> 'expense' and m.role <> 'admin' then raise exception 'Administrator access required'; end if;
  if v_description is null or char_length(v_description) not between 1 and 500 then raise exception 'Enter a description (1–500 characters)'; end if;
  -- A repeated request cannot create a second entry.
  select * into existing from public.float_ledger where id=p_id;
  if found then
    if existing.account_id=p_account and existing.entered_by=auth.uid() and existing.kind=p_kind and existing.description=v_description
       and existing.reverses is not distinct from p_reverses
       and (p_kind='reversal' or abs(existing.amount_pence)=p_pence) then return p_id; end if;
    raise exception 'Transaction ID already used';
  end if;
  if p_kind='reversal' then
    if p_reverses is null then raise exception 'Choose an entry to reverse'; end if;
    select * into old_entry from public.float_ledger where id=p_reverses and account_id=p_account;
    if not found or old_entry.kind='reversal' then raise exception 'Invalid original entry'; end if;
    if exists(select 1 from public.float_ledger where reverses=p_reverses) then raise exception 'Already reversed'; end if;
    v_amount := -old_entry.amount_pence;
  else
    if p_reverses is not null or p_pence is null or p_pence not between 1 and 10000000 then raise exception 'Invalid amount'; end if;
    v_amount := case when p_kind='expense' then -p_pence else p_pence end;
  end if;
  insert into public.float_ledger(account_id,id,kind,amount_pence,description,entered_by,entered_name,reverses)
  values(p_account,p_id,p_kind,v_amount,v_description,auth.uid(),m.display_name,p_reverses);
  return p_id;
end;
$$;
revoke all on function public.record_float_entry(uuid,uuid,text,integer,text,uuid) from public, anon, authenticated;
grant execute on function public.record_float_entry(uuid,uuid,text,integer,text,uuid) to authenticated;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('float-receipts', 'float-receipts', false, 3000000, array['image/jpeg']);
-- One immutable photograph per expense, at account UUID/transaction UUID.jpg.
-- The ledger's own RLS policy restricts the rows visible in these checks.
create policy float_receipt_read on storage.objects for select to authenticated
using (bucket_id='float-receipts' and exists (
  select 1 from public.float_ledger l where l.kind='expense'
  and storage.objects.name = l.account_id::text || '/' || l.id::text || '.jpg'
  and public.float_can_access(l.account_id)
));
create policy float_receipt_insert on storage.objects for insert to authenticated
with check (bucket_id='float-receipts' and exists (
  select 1 from public.float_ledger l where l.kind='expense'
  and storage.objects.name = l.account_id::text || '/' || l.id::text || '.jpg'
  and public.float_can_access(l.account_id)
  and (l.entered_by=auth.uid() or public.float_is_admin())
));
-- No client UPDATE or DELETE policies: receipts cannot be replaced or deleted.
create function public.list_float_receipts(p_account uuid) returns table(entry_id uuid)
language sql stable security definer set search_path = '' as $$
  select l.id from public.float_ledger l join storage.objects o
    on o.bucket_id='float-receipts' and o.name=l.account_id::text || '/' || l.id::text || '.jpg'
  where l.account_id=p_account and l.kind='expense' and public.float_can_access(p_account);
$$;
revoke all on function public.list_float_receipts(uuid) from public, anon, authenticated;
grant execute on function public.list_float_receipts(uuid) to authenticated;
commit;
