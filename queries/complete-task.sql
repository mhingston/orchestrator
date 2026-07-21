-- complete-task.sql
--
-- Transitions a task to `completed`. Requires all acceptance criteria
-- to have been verified by a reviewer attempt (the recipe does not
-- itself enforce that — the host's `verify-result` skill does, and
-- supplies the evidence in :evidence_json).
--
-- Parameters:
--   :task_id          TEXT
--   :expected_ver     INTEGER
--   :evidence_json    TEXT   verifier evidence the host already validated
--   :now              TEXT


BEGIN IMMEDIATE;

UPDATE tasks
SET status = 'completed',
    version = version + 1,
    updated_at = :now,
    completed_at = :now,
    active_attempt_id = NULL
WHERE task_id = :task_id
  AND version = :expected_ver
  AND status IN ('active','verifying');

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('complete-task', (SELECT changes()));

COMMIT;

SELECT task_id, status, version, completed_at FROM tasks WHERE task_id = :task_id;