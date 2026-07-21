-- activate-task.sql
--
-- Transitions a task from `ready` to `active` and bumps its version.
-- The coordinator calls this right before the first attempt, or as
-- part of the same recipe that creates the first attempt.
--
-- Parameters:
--   :task_id       TEXT
--   :expected_ver  INTEGER
--   :now           TEXT


BEGIN IMMEDIATE;

UPDATE tasks
SET status = 'active',
    version = version + 1,
    updated_at = :now
WHERE task_id = :task_id
  AND version = :expected_ver
  AND status = 'ready';

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('activate-task', (SELECT changes()));

COMMIT;

SELECT task_id, status, version FROM tasks WHERE task_id = :task_id;