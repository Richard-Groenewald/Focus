-- v7.10.124 — Files tab: only the newest invoice(s) / proposal(s) at the top, earlier ones in an
-- "Older" sub-folder, filed automatically; sub-folders under every main folder.
-- Richard 2026-12-29: "under files, only want to see the most recent invoice(s), older ones on
-- request. same with proposals. would like the ability to create sub folders. older
-- invoices/proposals will be in sub folders. move automatically when new ones are created".
--
--   attachment_folders.archive_older  a MAIN standard folder that shows only its newest items;
--   attachment_folders.keep_mode      'count' = the newest keep_newest stay at the top;
--                                     'month' = everything from the latest month stays (Invoices —
--                                     Richard 2026-12-29: "everything from the latest month"; the
--                                     month is the upload date);
--   attachment_folders.keep_newest    how many stay at the top when keep_mode = 'count' (default 1);
--   attachment_folders.is_archive     the per-deal "Older" sub-folder Focus makes under such a
--                                     folder on first need (deal_id + parent_id set, name 'Older').
--   attachments.doc_ref / doc_date      the invoice number and invoice date read from the file
--                                       (or typed) when a file goes into Invoices;
--   attachments.original_name           the file's own name once Focus stored it under the
--                                       standard name  {number} - {client} - {invoice date}.pdf;
--   attachments.name_kind               'loaded' (a file someone attached) or 'generated' (an
--                                       invoice Focus itself raises, one day) — Richard 2026-12-29:
--                                       "make loaded standard names different from generated".
--   allows_custom becomes true on every main standard folder, so "+ Folder" is offered on each
--   (an admin may untick one under Site Admin → File Folders).
--
-- Additive and re-runnable; no DROP / DELETE. Run on DEV and PROD with the release.
\set ON_ERROR_STOP on
BEGIN;

ALTER TABLE attachment_folders
  ADD COLUMN IF NOT EXISTS archive_older BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS keep_newest   INTEGER NOT NULL DEFAULT 1,
  ADD COLUMN IF NOT EXISTS keep_mode     TEXT NOT NULL DEFAULT 'count',
  ADD COLUMN IF NOT EXISTS is_archive    BOOLEAN NOT NULL DEFAULT false;

ALTER TABLE attachments
  ADD COLUMN IF NOT EXISTS doc_ref       TEXT,
  ADD COLUMN IF NOT EXISTS doc_date      DATE,
  ADD COLUMN IF NOT EXISTS original_name TEXT,
  ADD COLUMN IF NOT EXISTS name_kind     TEXT,
  ADD COLUMN IF NOT EXISTS hand_filed    BOOLEAN NOT NULL DEFAULT false;   -- v7.10.126: moved by hand, the archive pass leaves it

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'attachments_name_kind_chk') THEN
    ALTER TABLE attachments ADD CONSTRAINT attachments_name_kind_chk CHECK (name_kind IS NULL OR name_kind IN ('loaded', 'generated'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'attachment_folders_keep_mode_chk') THEN
    ALTER TABLE attachment_folders ADD CONSTRAINT attachment_folders_keep_mode_chk CHECK (keep_mode IN ('count', 'month'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'attachment_folders_keep_newest_chk') THEN
    ALTER TABLE attachment_folders ADD CONSTRAINT attachment_folders_keep_newest_chk CHECK (keep_newest >= 1);
  END IF;
END $$;

-- Proposals and Invoices keep the newest one at the top (set once: a folder that already archives is left as the admin has it).
UPDATE attachment_folders
   SET archive_older = true
 WHERE deal_id IS NULL AND parent_id IS NULL AND auto_source IN ('Proposals', 'Invoices')
   AND NOT EXISTS (SELECT 1 FROM attachment_folders x WHERE x.archive_older);

-- Invoices: everything from the latest month stays at the top (set once, while no folder has been set to month).
UPDATE attachment_folders SET keep_mode = 'month'
 WHERE deal_id IS NULL AND parent_id IS NULL AND auto_source = 'Invoices'
   AND NOT EXISTS (SELECT 1 FROM attachment_folders x WHERE x.keep_mode = 'month');

-- Every main standard folder may take a deal's own sub-folders.
UPDATE attachment_folders SET allows_custom = true
 WHERE deal_id IS NULL AND parent_id IS NULL AND active AND NOT allows_custom;

COMMIT;

NOTIFY pgrst, 'reload schema';

-- Verify
SELECT id, name, allows_custom, archive_older, keep_mode, keep_newest, auto_source
  FROM attachment_folders WHERE deal_id IS NULL AND parent_id IS NULL ORDER BY sort_order, id;
