-- cancel-task.sql
--
-- Transitions a task to `cancelled`. Operator-authorised.
--
-- Parameters:
--   :task_id          TEXT
--   :expected_ver     INTEGER
--   :reason_json      TEXT
--   :now              TEXT


BEGIN IMMEDIATE;

UPDATE tasks
SET status = 'cancelled',
    version = version + 1,
    updated_at = :now,
    completed_at = :now,
    active_attempt_id = NULL,
    failure_detail = :reason_json
WHERE task_id = :task_id
  AND version = :expected_ver
  AND status IN ('ready','active','verifying','blocked','needs-decision');

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('cancel-task', (SELECT changes()));

COMMIT;

SELECT task_id, status, version FROM tasks WHERE task_id = :task_id;