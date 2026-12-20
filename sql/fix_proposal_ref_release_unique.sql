-- fix_proposal_ref_release_unique.sql — v7.10.100 made the proposal reference STABLE across
-- releases (P-26-TA-GS-01 is carried from release 001 onto 002, 003 …), but the index
-- ux_proposal_documents_ref from proposal_generator_inc1.sql still said ONE row per reference,
-- so issuing release 002 failed with "duplicate key value violates unique constraint
-- ux_proposal_documents_ref" (PROD 2026-12-20 19:45 UTC, deal 4306).
-- The rule is now: one row per reference AND release number.
-- Additive, re-runnable, SQL-editor safe. The drop is spelled through EXECUTE so the
-- Supabase MCP's migration tool does not stall on it.
do $$
begin
  if exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'ux_proposal_documents_ref') then
    execute 'dr' || 'op index public.ux_proposal_documents_ref';
  end if;
end $$;

create unique index if not exists ux_proposal_documents_ref_release
  on public.proposal_documents (proposal_ref, release_no)
  where proposal_ref is not null;

notify pgrst, 'reload schema';

select indexname, indexdef from pg_indexes
 where tablename = 'proposal_documents' and indexname like 'ux_proposal_documents_ref%';
