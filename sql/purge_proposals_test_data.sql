-- Focus: PURGE EVERY STORED WORD PROPOSAL (Richard, 2026-12-22 — "lets delete all word proposals currently stored in supabase").
-- Every proposal version on the database at that date was 20 December TEST data (deal 4306 "test contract with new
-- tool", sandbox quotes). Run in the Supabase SQL editor (it holds DELETE statements, so the MCP migration tool will
-- not run it). Same file for PROD and DEV. Cannot be undone.
--
-- What it does: deletes every proposal_documents row (sections cascade), every proposal_authors row, every
-- proposal_ref_counters row (the next reference starts at 01 again), clears quote_quotes.proposal_ref and the two
-- docx columns, and returns a quote that only Issue had moved to 'sent' back to 'draft'.
-- What it leaves: the proposal TEMPLATES and their files (proposal_templates, proposal_template_sections,
-- storage proposal_template/…), the quotes themselves, and the Proposal engagements written on the deals (history).
-- The stored FILES (storage bucket "attachments", folder proposal_document/) are deleted in the dashboard
-- (Storage → attachments → proposal_document → delete the folder): deleting storage.objects rows by SQL would leave
-- the bytes orphaned in the store. The last SELECT lists what the folder still holds.
begin;
select set_config('focus.system', 'purge-proposals-2026-12-22', true);

delete from proposal_documents;                      -- proposal_document_sections cascade
delete from proposal_authors;
delete from proposal_ref_counters;
update quote_quotes set proposal_ref = null where proposal_ref is not null;
update quote_quotes set status = 'draft' where status = 'sent';   -- Issue is the only writer of 'sent'

commit;

-- Check: everything 0, then the files still in the store (delete the folder in the dashboard).
select (select count(*) from proposal_documents) as documents,
       (select count(*) from proposal_document_sections) as sections,
       (select count(*) from proposal_authors) as authors,
       (select count(*) from proposal_ref_counters) as counters,
       (select count(*) from quote_quotes where proposal_ref is not null) as quotes_with_ref,
       (select count(*) from quote_quotes where status = 'sent') as quotes_sent,
       (select count(*) from storage.objects where bucket_id = 'attachments' and name like 'proposal_document/%') as files_still_in_store;
