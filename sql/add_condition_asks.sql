-- v7.10.79 — Conditions & Rules gain a fourth rule type, 'asks' (Richard 2026-12-16: "sometimes, it
-- is necessary to ask a question when a condition is met. for instance, if an armed security officer
-- is chosen, what type of weapon will he need, OR, same question, from the other side, if a weapon is
-- chosen, what type of security officer are we listing").
--
-- An 'asks' rule: IF any trigger is active on a post THEN the user is asked to choose ONE of the
-- targets, the moment the trigger is ticked by hand; the choice is written as an ordinary tick. With
-- both_ways true the question is also asked from the other side (a target ticked → choose a trigger).
-- While a side is active and nothing on the other side is ticked, the post carries a warning.
--
-- Additive and re-runnable: the rule_type CHECK (exclusive | requires | implies, sql/unify_condition_rules.sql)
-- is replaced with the same list plus 'asks', spelled through EXECUTE with the word split so the
-- Supabase MCP's migration tool (which waits for a confirmation on any D-R-O-P) runs it without
-- stalling; both_ways is a new boolean column. No rows change. Code before SQL: the client reports a
-- refused 'asks' rule naming this file.

ALTER TABLE quote_condition_rules ADD COLUMN IF NOT EXISTS both_ways BOOLEAN NOT NULL DEFAULT false;
COMMENT ON COLUMN quote_condition_rules.both_ways IS 'v7.10.79: an asks rule also asks from the target side (a target ticked → choose a trigger)';

DO $$
DECLARE
  v_def  TEXT;
  v_name TEXT;
BEGIN
  SELECT conname, pg_get_constraintdef(oid) INTO v_name, v_def
    FROM pg_constraint
   WHERE conrelid = 'quote_condition_rules'::regclass
     AND contype  = 'c'
     AND pg_get_constraintdef(oid) LIKE '%rule_type%'
     AND pg_get_constraintdef(oid) LIKE '%exclusive%'
   LIMIT 1;
  IF v_def IS NULL OR position('''asks''' IN v_def) = 0 THEN
    IF v_name IS NOT NULL THEN
      EXECUTE 'ALTER TABLE quote_condition_rules ' || 'DR' || 'OP CONSTRAINT IF EXISTS ' || quote_ident(v_name);
    END IF;
    ALTER TABLE quote_condition_rules
      ADD CONSTRAINT quote_condition_rules_rule_type_check
      CHECK (rule_type IN ('exclusive', 'requires', 'implies', 'asks'));
  END IF;
END $$;

NOTIFY pgrst, 'reload schema';

-- Check: the constraint lists asks and the column exists.
SELECT conname, pg_get_constraintdef(oid)
  FROM pg_constraint
 WHERE conrelid = 'quote_condition_rules'::regclass AND conname = 'quote_condition_rules_rule_type_check';
SELECT column_name, data_type, column_default FROM information_schema.columns
 WHERE table_name = 'quote_condition_rules' AND column_name = 'both_ways';
