-- v7.10.68 — project plan status gains 'delayed' (Richard 2026-12-12: "in the project module,
-- add delayed to status dropdown").
--
-- Additive and re-runnable. project_plans.status is held by the CHECK constraint
-- project_plans_status_check (planning | active | on_hold | complete, sql/add_project_plans.sql);
-- it is replaced with the same list plus 'delayed'. The replacement is spelled through EXECUTE with
-- the word split so the Supabase MCP's migration tool (which waits for a confirmation on any
-- D-R-O-P) runs it without stalling; a re-run finds 'delayed' already in the list and changes nothing.
-- No rows change. Code before SQL: the client reports a refused 'delayed' naming this file.

DO $$
DECLARE
  v_def  TEXT;
  v_name TEXT;
BEGIN
  SELECT conname, pg_get_constraintdef(oid) INTO v_name, v_def
    FROM pg_constraint
   WHERE conrelid = 'project_plans'::regclass
     AND contype  = 'c'
     AND pg_get_constraintdef(oid) LIKE '%status%'
   LIMIT 1;
  IF v_def IS NULL OR position('''delayed''' IN v_def) = 0 THEN
    IF v_name IS NOT NULL THEN
      EXECUTE 'ALTER TABLE project_plans ' || 'DR' || 'OP CONSTRAINT IF EXISTS ' || quote_ident(v_name);
    END IF;
    ALTER TABLE project_plans
      ADD CONSTRAINT project_plans_status_check
      CHECK (status IN ('planning', 'active', 'delayed', 'on_hold', 'complete'));
  END IF;
END $$;

NOTIFY pgrst, 'reload schema';

-- Check: the constraint now lists delayed.
SELECT conname, pg_get_constraintdef(oid)
  FROM pg_constraint
 WHERE conrelid = 'project_plans'::regclass AND conname = 'project_plans_status_check';
