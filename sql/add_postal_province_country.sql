-- v7.10.108 — POSTAL PROVINCE AND COUNTRY (Richard 2026-12-28: "ad provnice and country to postal").
-- The postal address of an organisation / client gets its own province and country beside the four lines
-- and the code, so the copy buttons on the form carry the whole address both ways.
-- Additive and re-runnable, SQL-editor safe; run on BOTH databases. Code before SQL: the form shows the
-- two fields but leaves them out of the write while the rows lack the column (a typed value is refused
-- naming this file).

ALTER TABLE organisations ADD COLUMN IF NOT EXISTS postal_province TEXT;
ALTER TABLE organisations ADD COLUMN IF NOT EXISTS postal_country  TEXT;

COMMENT ON COLUMN organisations.postal_province IS 'Province of the postal address (the physical address uses province)';
COMMENT ON COLUMN organisations.postal_country  IS 'Country of the postal address (the physical address uses country)';

NOTIFY pgrst, 'reload schema';
