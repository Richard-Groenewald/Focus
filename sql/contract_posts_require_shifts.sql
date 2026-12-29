-- v7.10.125 (2026-12-29). Richard: "posts and shift schedule for that post is always linked. one does not exist
-- without the other." The database backstop: a contract post row must carry a non-empty shift schedule (shift_rows,
-- the rows the proposal prints). Focus writes the rows on every path (seeding from an issued proposal, a variation
-- order's add or change of a post, a correction); this refuses anything that slips past. Additive: no data changes.
-- Before running: SELECT count(*) FROM contract_posts WHERE shift_rows IS NULL OR jsonb_typeof(shift_rows) <> 'array' OR jsonb_array_length(shift_rows) = 0;  -- must be 0 (PROD and DEV: 0 on 2026-12-29)
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'contract_posts_shift_rows_chk') THEN
    ALTER TABLE contract_posts ADD CONSTRAINT contract_posts_shift_rows_chk
      CHECK (jsonb_typeof(shift_rows) = 'array' AND jsonb_array_length(shift_rows) > 0);
  END IF;
END $$;
COMMENT ON CONSTRAINT contract_posts_shift_rows_chk ON contract_posts IS 'A post and its shift schedule are one thing (Richard, 2026-12-29): every contract post carries its shift rows.';
NOTIFY pgrst, 'reload schema';
