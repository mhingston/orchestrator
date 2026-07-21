-- fail-task.sql
--
-- Transitions a task to `failed`. Used when retries are exhausted or
-- the operator has decided to stop. Requires a failure_detail that
-- records *why* the task failed and what was tried.
--
-- Parameters:
--   :task_id          TEXT
--   :expected_ver     INTEGER
--   :failure_detail   TEXT
--   :now              TEXT


BEGIN IMMEDIATE;

UPDATE tasks
SET status = 'failed',
    version = version + 1,
    updated_at = :now,
    completed_at = :now,
    active_attempt_id = NULL,
    failure_detail = :failure_detail
WHERE task_id = :task_id
  AND version = :expected_ver
  AND status IN ('active','verifying','blocked','needs-decision','ready');

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('fail-task', (SELECT changes()));

COMMIT;

SELECT task_id, status, version, failure_detail FROM tasks WHERE task_id = :task_id;