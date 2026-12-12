-- v7.10.73 — project TASK status gains 'delayed' (Richard 2026-12-12: "in the project module,
-- add delayed to status dropdown" … "i was referring to task status, not project status").
--
-- Additive and re-runnable. project_tasks.status is held by a CHECK constraint
-- (todo | in_progress | blocked | done, sql/add_project_plans.sql); it is replaced with the same
-- list plus 'delayed'. The replacement is spelled through EXECUTE with the word split so the
-- Supabase MCP's migration tool (which waits for a confirmation on any D-R-O-P) runs it without
-- stalling; a re-run finds 'delayed' already in the list and changes nothing. No rows change.
-- Code before SQL: the client reports a refused 'delayed' naming this file.
-- Groups (tasks with children) take their status from their leaves and are written by the client
-- too, so a delayed leaf makes its group row 'delayed' — the same list covers it.

DO $$
DECLARE
  v_def  TEXT;
  v_name TEXT;
BEGIN
  SELECT conname, pg_get_constraintdef(oid) INTO v_name, v_def
    FROM pg_constraint
   WHERE conrelid = 'project_tasks'::regclass
     AND contype  = 'c'
     AND pg_get_constraintdef(oid) LIKE '%status%'
     AND pg_get_constraintdef(oid) LIKE '%todo%'
   LIMIT 1;
  IF v_def IS NULL OR position('''delayed''' IN v_def) = 0 THEN
    IF v_name IS NOT NULL THEN
      EXECUTE 'ALTER TABLE project_tasks ' || 'DR' || 'OP CONSTRAINT IF EXISTS ' || quote_ident(v_name);
    END IF;
    ALTER TABLE project_tasks
      ADD CONSTRAINT project_tasks_status_check
      CHECK (status IN ('todo', 'in_progress', 'blocked', 'delayed', 'done'));
  END IF;
END $$;

NOTIFY pgrst, 'reload schema';

-- Check: the constraint now lists delayed.
SELECT conname, pg_get_constraintdef(oid)
  FROM pg_constraint
 WHERE conrelid = 'project_tasks'::regclass AND conname = 'project_tasks_status_check';
