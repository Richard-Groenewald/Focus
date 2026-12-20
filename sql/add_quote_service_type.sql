-- Focus v7.10.98 — a quote carries its service type (the proposal type follows it),
-- a site name and an expected order date; a service type carries validity defaults.
-- Additive and re-runnable. No DROP, no DELETE. Run on DEV and PROD, before or with the code.

alter table public.quote_quotes
  add column if not exists service_sub_id bigint references public.service_sub(id),
  add column if not exists site_name text,
  add column if not exists expected_order_date date;

create index if not exists quote_quotes_service_sub_idx on public.quote_quotes (service_sub_id);

alter table public.service_sub
  add column if not exists default_validity_days integer check (default_validity_days is null or default_validity_days >= 1),
  add column if not exists min_validity_days integer check (min_validity_days is null or min_validity_days >= 1),
  add column if not exists max_validity_days integer check (max_validity_days is null or max_validity_days >= 1);

-- A deal's quote takes the deal's service type where it has none yet.
update public.quote_quotes q
   set service_sub_id = d.service_sub_id
  from public.deals d
 where d.id = q.deal_id
   and q.service_sub_id is null
   and d.service_sub_id is not null;

notify pgrst, 'reload schema';
