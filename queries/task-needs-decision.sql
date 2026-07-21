-- task-needs-decision.sql
--
-- Transitions an active task to `needs-decision` so the coordinator
-- can open a `decisions` row and surface the question to the operator.
-- Use this when retry budget is exhausted, an attempt was blocked, or
-- the operator must weigh in before further work.
--
-- Parameters:
--   :task_id        TEXT
--   :expected_ver   INTEGER
--   :reason_json    TEXT   structured description of the limit / blocker
--   :now            TEXT


BEGIN IMMEDIATE;

UPDATE tasks
SET status = 'needs-decision',
    version = version + 1,
    updated_at = :now,
    failure_detail = :reason_json,
    active_attempt_id = NULL
WHERE task_id = :task_id
  AND version = :expected_ver
  AND status IN ('active','verifying','blocked','ready');

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('task-needs-decision', (SELECT changes()));

COMMIT;

SELECT task_id, status, version, failure_detail FROM tasks WHERE task_id = :task_id;