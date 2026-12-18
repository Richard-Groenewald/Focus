-- v7.10.85 — REVENUE STREAM AND DEFAULT DURATION PER PROPOSAL TEMPLATE (Richard, 2026-12-18: "proposal
-- templates under site admin should allow for project vs annuity revenue stream and duration default for
-- the template type if annuity").
--
-- A proposal template is written for ONE revenue stream — annuity (a recurring contract) or project
-- (once-off) — and an annuity template carries the contract duration a quote made on it starts at. The
-- Proposal tab offers a deal only the templates of its own revenue stream (dealRevenueType in the app);
-- a project template has no duration. A hybrid of the two may join the list later: widen the CHECK and
-- PG_STREAMS in the app — nothing else keys on the pair.
--
-- Additive, re-runnable, SQL-editor safe. Code before SQL: without the columns every template is offered
-- on every deal as before, new quotes start at 12 months, and the two controls on the Proposal Templates
-- page are disabled naming this file. Every existing template reads as annuity (today's templates are
-- the manpower proposals) with no default duration — Richard sets each on the admin page.

ALTER TABLE proposal_templates
  ADD COLUMN IF NOT EXISTS revenue_stream          TEXT    NOT NULL DEFAULT 'annuity',
  ADD COLUMN IF NOT EXISTS default_duration_months INTEGER;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'proposal_templates'::regclass AND conname = 'proposal_templates_revenue_stream_check') THEN
    ALTER TABLE proposal_templates ADD CONSTRAINT proposal_templates_revenue_stream_check CHECK (revenue_stream IN ('annuity', 'project'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'proposal_templates'::regclass AND conname = 'proposal_templates_default_duration_check') THEN
    ALTER TABLE proposal_templates ADD CONSTRAINT proposal_templates_default_duration_check CHECK (default_duration_months IS NULL OR default_duration_months >= 1);
  END IF;
END $$;

COMMENT ON COLUMN proposal_templates.revenue_stream IS 'The revenue stream this template is written for: annuity | project. The Proposal tab offers a deal the templates of its own stream.';
COMMENT ON COLUMN proposal_templates.default_duration_months IS 'Annuity templates: the contract duration (months) a quote made on this template starts at; NULL = none. Always NULL on a project template.';

NOTIFY pgrst, 'reload schema';

SELECT id, name, revenue_stream, default_duration_months, is_default, active FROM proposal_templates ORDER BY is_default DESC, name;
