-- v7.10.106 — THE CONTRACT TAB (Richard 2026-12-21: "under contracts the first tab should provide basic
-- contract information, start and finish, if variation or extension, original start. variation history to be
-- available. contract type, responsible owner for delivery, colloquial client name, site or sites, site or
-- sites addresses. service categories included in contract" → the layout shown 2026-12-21, his "build this"
-- 2026-12-26).
--
-- Three additions, all additive and re-runnable, SQL-editor safe; run on BOTH databases before or after the
-- code (a database without them shows the tab with the one site the deal row names and no history entry):
--   1. deal_sites — a contract may be delivered at several sites. One row per deal and site; the deal row's
--      own site_id is backfilled as the primary row, so nothing is lost and the pickers that write site_id
--      still work.
--   2. deal_variations — the variation and extension history of a contract as a LOG: a variation order, an
--      extension, an escalation or another change, with its date, description, reference, monthly change
--      and term. An extension that is its own deal (opportunity_type extension, parent_deal_id) is read from
--      the deal chain and needs no row here; linked_deal_id may point a row at such a deal.
--   3. deals.notice_period_days — the contract's notice period, a contract term beside the start and finish.

-- 1. Sites of a contract ───────────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS deal_sites (
  id          BIGSERIAL    PRIMARY KEY,
  deal_id     BIGINT       NOT NULL REFERENCES deals(id) ON DELETE CASCADE,
  site_id     BIGINT       NOT NULL REFERENCES sites(id),
  is_primary  BOOLEAN      NOT NULL DEFAULT false,
  note        TEXT,
  added_at    TIMESTAMPTZ  NOT NULL DEFAULT now(),
  added_by    BIGINT       REFERENCES people(id),
  UNIQUE (deal_id, site_id)
);
COMMENT ON TABLE deal_sites IS 'The sites a contract (deal) is delivered at; one row per deal and site. deals.site_id stays the primary site for the pickers that write it.';
CREATE INDEX IF NOT EXISTS deal_sites_deal_idx ON deal_sites(deal_id);
CREATE INDEX IF NOT EXISTS deal_sites_site_idx ON deal_sites(site_id);
ALTER TABLE deal_sites ENABLE ROW LEVEL SECURITY;
GRANT ALL ON deal_sites TO service_role;
GRANT USAGE, SELECT ON SEQUENCE deal_sites_id_seq TO service_role;

-- Backfill: every deal that names a site gets it as its primary row (once; a re-run adds nothing).
INSERT INTO deal_sites (deal_id, site_id, is_primary)
SELECT d.id, d.site_id, true
  FROM deals d
  JOIN sites s ON s.id = d.site_id
 WHERE d.site_id IS NOT NULL
ON CONFLICT (deal_id, site_id) DO NOTHING;

-- 2. Variation and extension history ─────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS deal_variations (
  id              BIGSERIAL     PRIMARY KEY,
  deal_id         BIGINT        NOT NULL REFERENCES deals(id) ON DELETE CASCADE,
  kind            TEXT          NOT NULL DEFAULT 'variation' CHECK (kind IN ('variation', 'extension', 'escalation', 'other')),
  effective_date  DATE          NOT NULL,
  description     TEXT          NOT NULL,
  reference       TEXT,
  monthly_change  NUMERIC(18,2),
  monthly_after   NUMERIC(18,2),
  term_start      DATE,
  term_end        DATE,
  linked_deal_id  BIGINT        REFERENCES deals(id) ON DELETE SET NULL,
  created_at      TIMESTAMPTZ   NOT NULL DEFAULT now(),
  created_by      BIGINT        REFERENCES people(id),
  updated_at      TIMESTAMPTZ,
  updated_by      BIGINT        REFERENCES people(id),
  CHECK (term_end IS NULL OR term_start IS NULL OR term_end >= term_start)
);
COMMENT ON TABLE deal_variations IS 'A contract''s variation and extension log: what changed, when, by which reference, and what it did to the monthly amount and the term. Extensions that are their own deals are read from the deal chain as well.';
CREATE INDEX IF NOT EXISTS deal_variations_deal_idx ON deal_variations(deal_id, effective_date);
ALTER TABLE deal_variations ENABLE ROW LEVEL SECURITY;
GRANT ALL ON deal_variations TO service_role;
GRANT USAGE, SELECT ON SEQUENCE deal_variations_id_seq TO service_role;

-- Statement-level audit on both tables, as every record table carries (perf_tier1_audit_statement_level.sql).
DO $$
DECLARE t TEXT;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'audit_stmt') THEN
    FOREACH t IN ARRAY ARRAY['deal_sites', 'deal_variations'] LOOP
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

-- 3. Notice period ───────────────────────────────────────────────────────────────────────────────────────
ALTER TABLE deals ADD COLUMN IF NOT EXISTS notice_period_days INTEGER;
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'deals_notice_period_days_check') THEN
    ALTER TABLE deals ADD CONSTRAINT deals_notice_period_days_check CHECK (notice_period_days IS NULL OR notice_period_days >= 0);
  END IF;
END $$;
COMMENT ON COLUMN deals.notice_period_days IS 'The contract''s notice period in days (a contract term, Contract tab).';

NOTIFY pgrst, 'reload schema';

-- Check (the SQL editor shows these last):
SELECT 'deal_sites' AS what, count(*) AS rows FROM deal_sites
UNION ALL SELECT 'deal_variations', count(*) FROM deal_variations
UNION ALL SELECT 'notice_period_days column', count(*) FROM information_schema.columns WHERE table_name = 'deals' AND column_name = 'notice_period_days';
