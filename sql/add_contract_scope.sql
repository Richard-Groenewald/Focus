-- v7.10.107 — POSTS AND SUPPORT ITEMS ON A MANPOWER CONTRACT (Richard 2026-12-26: "different contract types
-- will likely have different tabs. Manpower based contracts will have Posts/Resources, Support items....
-- initially populated from quote, thereafter subject to changes based upon variations" → his rulings: two
-- tabs (vehicles inside Support items); figures from the ISSUED proposal; both a variation order and a plain
-- correction with a reason; the revenue stream follows a variation; technical contracts wait).
--
-- Additive and re-runnable, SQL-editor safe; run on BOTH databases (a database without these tables shows the
-- two tabs with a line naming this file and no rows):
--   1. contract_posts — the contract's OWN copy of its posts, seeded from the issued proposal's frozen pricing
--      at securing (or by "Load from the issued proposal"), then changed only by a variation order (a change
--      closes the old row and opens a new one, so the history is kept) or corrected in place with a reason.
--   2. contract_items — the same for the non-post lines: uniforms, workforce / contract / service support
--      items, site mobility (vehicles live here — Richard's rule — inside the Support items tab).
--   3. deal_variations gains: correction (a plain edit with a reason, no money), changes (the change list the
--      variation applied, as JSON), source_doc_id (the issued proposal a quoted variation was loaded from),
--      stream_written (the revenue stream was revised from this variation).

-- 1. Posts ───────────────────────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS contract_posts (
  id                    BIGSERIAL      PRIMARY KEY,
  deal_id               BIGINT         NOT NULL REFERENCES deals(id) ON DELETE CASCADE,
  group_name            TEXT,
  name                  TEXT           NOT NULL,
  grade                 TEXT,
  area                  TEXT,
  officers              NUMERIC(10,2)  NOT NULL DEFAULT 0,
  qty                   NUMERIC(10,2),
  unit                  NUMERIC(18,2),                 -- price per officer per month
  monthly               NUMERIC(18,2)  NOT NULL DEFAULT 0,
  shift_rows            JSONB,                         -- the shift pattern as the proposal printed it
  source_post_id        BIGINT,                        -- quote_posts.id it came from (not a foreign key: the quote may go)
  source_doc_id         BIGINT         REFERENCES proposal_documents(id) ON DELETE SET NULL,
  status                TEXT           NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'removed')),
  effective_from        DATE,
  effective_to          DATE,
  variation_id          BIGINT         REFERENCES deal_variations(id) ON DELETE SET NULL,   -- the variation that brought this row
  removed_variation_id  BIGINT         REFERENCES deal_variations(id) ON DELETE SET NULL,   -- the variation that closed it
  note                  TEXT,
  created_at            TIMESTAMPTZ    NOT NULL DEFAULT now(),
  created_by            BIGINT         REFERENCES people(id),
  updated_at            TIMESTAMPTZ,
  updated_by            BIGINT         REFERENCES people(id)
);
COMMENT ON TABLE contract_posts IS 'A manpower contract''s own posts: seeded from the issued proposal, changed by variation orders (close + reopen) or corrected in place with a reason.';
CREATE INDEX IF NOT EXISTS contract_posts_deal_idx ON contract_posts(deal_id, status);
ALTER TABLE contract_posts ENABLE ROW LEVEL SECURITY;
GRANT ALL ON contract_posts TO service_role;
GRANT USAGE, SELECT ON SEQUENCE contract_posts_id_seq TO service_role;

-- 2. Items ───────────────────────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS contract_items (
  id                    BIGSERIAL      PRIMARY KEY,
  deal_id               BIGINT         NOT NULL REFERENCES deals(id) ON DELETE CASCADE,
  kind                  TEXT           NOT NULL DEFAULT 'contract' CHECK (kind IN ('uniform', 'workforce', 'contract', 'service', 'mobility', 'other')),
  source_key            TEXT,                          -- the quote line key (u:12, c:4, m:7 …) it came from
  name                  TEXT           NOT NULL,
  quantity              NUMERIC(12,2)  NOT NULL DEFAULT 0,
  unit                  NUMERIC(18,2),                 -- monthly per unit
  monthly               NUMERIC(18,2)  NOT NULL DEFAULT 0,
  once_off              NUMERIC(18,2)  NOT NULL DEFAULT 0,
  source_doc_id         BIGINT         REFERENCES proposal_documents(id) ON DELETE SET NULL,
  status                TEXT           NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'removed')),
  effective_from        DATE,
  effective_to          DATE,
  variation_id          BIGINT         REFERENCES deal_variations(id) ON DELETE SET NULL,
  removed_variation_id  BIGINT         REFERENCES deal_variations(id) ON DELETE SET NULL,
  note                  TEXT,
  created_at            TIMESTAMPTZ    NOT NULL DEFAULT now(),
  created_by            BIGINT         REFERENCES people(id),
  updated_at            TIMESTAMPTZ,
  updated_by            BIGINT         REFERENCES people(id)
);
COMMENT ON TABLE contract_items IS 'A manpower contract''s own support items, uniforms and vehicles: seeded from the issued proposal, changed by variation orders or corrected with a reason.';
CREATE INDEX IF NOT EXISTS contract_items_deal_idx ON contract_items(deal_id, status);
ALTER TABLE contract_items ENABLE ROW LEVEL SECURITY;
GRANT ALL ON contract_items TO service_role;
GRANT USAGE, SELECT ON SEQUENCE contract_items_id_seq TO service_role;

-- 3. The variation log carries the change list, the correction flag and the stream mark ─────────────────
ALTER TABLE deal_variations ADD COLUMN IF NOT EXISTS correction     BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE deal_variations ADD COLUMN IF NOT EXISTS changes        JSONB;
ALTER TABLE deal_variations ADD COLUMN IF NOT EXISTS source_doc_id  BIGINT REFERENCES proposal_documents(id) ON DELETE SET NULL;
ALTER TABLE deal_variations ADD COLUMN IF NOT EXISTS stream_written BOOLEAN NOT NULL DEFAULT false;
COMMENT ON COLUMN deal_variations.correction IS 'A plain edit with a reason: no money, no stream change, kept in the history so nothing changes silently.';
COMMENT ON COLUMN deal_variations.changes IS 'The change list this variation applied to contract_posts / contract_items, as the modal built it.';

-- Statement-level audit on both tables, as every record table carries (perf_tier1_audit_statement_level.sql).
DO $$
DECLARE t TEXT;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'audit_stmt') THEN
    FOREACH t IN ARRAY ARRAY['contract_posts', 'contract_items'] LOOP
      IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = t::regclass AND tgname = 'audit_ins_' || t) THEN
        EXECUTE format('CREATE TRIGGER audit_ins_%1$I AFTER INSERT ON %1$I REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION audit_stmt()', t);
      END IF;
      IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = t::regclass AND tgname = 'audit_upd_' || t) THEN
        EXECUTE format('CREATE TRIGGER audit_upd_%1$I AFTER UPDATE ON %1$I REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION audit_stmt()', t);
      END IF;
      IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = t::regclass AND tgname = 'audit_del_' || t) THEN
        EXECUTE format('CREATE TRIGGER audit_del_%1$I AFTER DELETE ON %1$I REFERENCING OLD TABLE AS old_rows FOR EACH STATEMENT EXECUTE FUNCTION audit_stmt()', t);
      END IF;
    END LOOP;
  END IF;
END $$;

NOTIFY pgrst, 'reload schema';

-- Check (the SQL editor shows these last):
SELECT 'contract_posts' AS what, count(*) AS rows FROM contract_posts
UNION ALL SELECT 'contract_items', count(*) FROM contract_items
UNION ALL SELECT 'deal_variations.changes column', count(*) FROM information_schema.columns WHERE table_name = 'deal_variations' AND column_name = 'changes';
