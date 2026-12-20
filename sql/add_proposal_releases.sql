-- Focus v7.10.100 — proposal RELEASES (phase 1 of "Proposal releases, approval and distribution").
-- Richard 2026-12-20: a proposal is revised freely until its first release; after that every change is a
-- new release, numbered 001, 002 …; every release is recorded with a summary of changes; the document
-- reference stays the same across releases (P-26-<client>-<service type>-<seq>); authors are recorded.
-- Additive and re-runnable; nothing removed. Run on DEV and PROD with the code (the code runs before it).

-- 1. Columns
alter table public.proposal_documents
  add column if not exists release_no integer,
  add column if not exists change_summary text;
alter table public.quote_quotes
  add column if not exists proposal_ref text;
alter table public.service_sub
  add column if not exists proposal_code text;
alter table public.organisations
  add column if not exists proposal_code text;

-- 2. Authors of a quote's proposal (carried across releases, frozen into content_json at issue)
create table if not exists public.proposal_authors (
  id bigserial primary key,
  quote_id bigint not null references public.quote_quotes(id) on delete cascade,
  person_id bigint not null references public.people(id),
  role text not null default 'co_author' check (role in ('author', 'co_author')),
  added_by bigint references public.people(id),
  added_at timestamptz not null default now(),
  unique (quote_id, person_id)
);
alter table public.proposal_authors enable row level security;
grant select, insert, update, delete on public.proposal_authors to service_role;
grant usage, select on sequence public.proposal_authors_id_seq to service_role;
do $$ begin
  if not exists (select 1 from pg_policies where tablename = 'proposal_authors' and policyname = 'service_role_all') then
    create policy service_role_all on public.proposal_authors for all to service_role using (true) with check (true);
  end if;
end $$;

-- 3. One counter per reference prefix (P-26-ACME-G-), so the sequence is per client, type and year
create table if not exists public.proposal_ref_counters (
  prefix text primary key,
  n integer not null default 0
);
grant select, insert, update on public.proposal_ref_counters to service_role;

-- 4. Backfill: existing issued / superseded / withdrawn versions become releases 1, 2 … per quote in issue
--    order, and each quote's reference is the latest one it was given (Richard: "yes").
update public.proposal_documents d
   set release_no = s.rn
  from (select id, row_number() over (partition by quote_id order by issued_at nulls last, version, id) as rn
          from public.proposal_documents where status in ('issued', 'superseded', 'withdrawn')) s
 where d.id = s.id and d.release_no is null;
update public.proposal_documents set change_summary = 'Original Issue'
 where release_no = 1 and change_summary is null;
update public.quote_quotes q
   set proposal_ref = s.proposal_ref
  from (select distinct on (quote_id) quote_id, proposal_ref
          from public.proposal_documents
         where status in ('issued', 'superseded', 'withdrawn') and proposal_ref is not null
         order by quote_id, release_no desc nulls last, version desc) s
 where q.id = s.quote_id and q.proposal_ref is null;

-- 5. issue_proposal(): the same transaction, plus the release number, the stable reference and the summary.
--    Called with the three extra parameters by v7.10.100; the old four-argument call still works.
create or replace function public.issue_proposal(
  p_document_id bigint, p_actor_id bigint, p_content jsonb, p_html text,
  p_ref_prefix text default null, p_seq_width integer default 2, p_summary text default null)
returns setof public.proposal_documents
language plpgsql security definer as $$
declare
  d           public.proposal_documents%rowtype;
  q           public.quote_quotes%rowtype;
  v_snapshot  bigint;
  v_ref       text;
  v_valid     date;
  v_days      int;
  v_release   int;
  v_n         int;
begin
  if not public.person_has_permission(p_actor_id, 'issue_proposal') then
    raise exception 'You do not have permission to issue proposals';
  end if;

  select * into d from public.proposal_documents where id = p_document_id for update;
  if not found then raise exception 'Proposal document % not found', p_document_id; end if;
  if d.status <> 'draft' then raise exception 'Only a draft can be issued (this one is %)', d.status; end if;

  select * into q from public.quote_quotes where id = d.quote_id for update;
  if q.is_sandbox then raise exception 'Sandbox quotes cannot be issued'; end if;

  select id into v_snapshot from public.quote_snapshots where quote_id = q.id order by snapshot_at desc limit 1;
  if v_snapshot is null then
    raise exception 'Calculate the quote first — a proposal cannot be issued without a pricing snapshot';
  end if;

  select coalesce(nullif(value, '')::int, 30) into v_days from public.settings where key = 'proposal_default_validity_days';
  v_valid := coalesce(q.valid_until, current_date + coalesce(v_days, 30));

  -- The release number: one more than the highest this quote's proposal has had (never reused).
  select coalesce(max(release_no), 0) + 1 into v_release from public.proposal_documents
   where quote_id = q.id and status in ('issued', 'superseded', 'withdrawn');
  if v_release = 1 and p_summary is null then p_summary := 'Original Issue'; end if;
  if v_release > 1 and nullif(trim(coalesce(p_summary, '')), '') is null then
    raise exception 'Release % needs a summary of the changes', lpad(v_release::text, 3, '0');
  end if;

  -- The reference: the quote's, once it has one; else built from the prefix and its own counter; else as before.
  if q.proposal_ref is not null and q.proposal_ref <> '' then
    v_ref := q.proposal_ref;
  elsif p_ref_prefix is not null and p_ref_prefix <> '' then
    insert into public.proposal_ref_counters (prefix, n) values (p_ref_prefix, 1)
      on conflict (prefix) do update set n = public.proposal_ref_counters.n + 1
      returning n into v_n;
    v_ref := p_ref_prefix || lpad(v_n::text, greatest(coalesce(p_seq_width, 2), 1), '0');
  else
    v_ref := 'P-' || to_char(now(), 'YYYY') || '-' || lpad(nextval('public.proposal_ref_seq')::text, 4, '0');
  end if;

  update public.proposal_documents set status = 'superseded', updated_at = now()
   where quote_id = d.quote_id and status = 'issued';

  update public.proposal_documents
     set status = 'issued', proposal_ref = v_ref, issued_at = now(), issued_by = p_actor_id,
         valid_until = v_valid, snapshot_id = v_snapshot, release_no = v_release, change_summary = p_summary,
         content_json = coalesce(p_content, '{}'::jsonb), rendered_html = p_html, updated_at = now()
   where id = d.id;

  update public.quote_quotes set status = 'sent', valid_until = v_valid, proposal_ref = v_ref, updated_at = now()
   where id = q.id;

  return query select * from public.proposal_documents where id = d.id;
end;
$$;
grant execute on function public.issue_proposal(bigint, bigint, jsonb, text, text, integer, text) to service_role;

notify pgrst, 'reload schema';
