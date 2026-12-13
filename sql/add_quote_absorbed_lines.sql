-- v7.10.77 (Richard 2026-12-13): a quote may ABSORB a non-post price line (a uniform type, a support item, a vehicle
-- line) into its post rates — the line's monthly amount spread equally over the officers of the posts it relates to.
-- The ticks live here as a list of line keys ("u:<uniform type id>", "w:<accessory id>" workforce, "c:<accessory id>"
-- contract, "s:<accessory id>" service, "m:<quote_vehicles id>"). Additive, re-runnable, SQL-editor safe. The client
-- runs before this file: without the column the tick boxes are disabled and name this file.
ALTER TABLE quote_quotes ADD COLUMN IF NOT EXISTS absorbed_lines JSONB NOT NULL DEFAULT '[]'::jsonb;
COMMENT ON COLUMN quote_quotes.absorbed_lines IS 'v7.10.77: price lines absorbed into the post rates, as line keys (u:/w:/c:/s:/m: + id)';
NOTIFY pgrst, 'reload schema';
SELECT column_name, data_type, column_default FROM information_schema.columns WHERE table_name = 'quote_quotes' AND column_name = 'absorbed_lines';
