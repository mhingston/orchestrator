-- block-task.sql
--
-- Transitions a task to `blocked`. The recipe records the blocker and
-- emits a structured event.
--
-- Parameters:
--   :task_id        TEXT
--   :expected_ver   INTEGER
--   :blocker_json   TEXT   structured description of the blocker
--   :now            TEXT


BEGIN IMMEDIATE;

UPDATE tasks
SET status = 'blocked',
    version = version + 1,
    updated_at = :now,
    failure_detail = :blocker_json
WHERE task_id = :task_id
  AND version = :expected_ver
  AND status IN ('active','verifying','ready');

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('block-task', (SELECT changes()));

COMMIT;

SELECT task_id, status, version, failure_detail FROM tasks WHERE task_id = :task_id;