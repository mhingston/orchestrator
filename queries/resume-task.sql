-- resume-task.sql
--
-- Transitions a task from `blocked` or `needs-decision` back to
-- `ready`. The operator's resolution is captured in
-- `failure_detail` for audit.
--
-- Parameters:
--   :task_id          TEXT
--   :expected_ver     INTEGER
--   :resolution_json  TEXT
--   :now              TEXT


BEGIN IMMEDIATE;

UPDATE tasks
SET status = 'ready',
    version = version + 1,
    updated_at = :now,
    failure_detail = :resolution_json
WHERE task_id = :task_id
  AND version = :expected_ver
  AND status IN ('blocked','needs-decision');

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('resume-task', (SELECT changes()));

COMMIT;

SELECT task_id, status, version FROM tasks WHERE task_id = :task_id;