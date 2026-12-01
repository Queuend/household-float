-- Receipt upgrade for a project with V2 already installed. Run once.
begin;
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
