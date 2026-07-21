-- begin-verification.sql
--
-- Transitions an active task to `verifying` so the coordinator can
-- spawn the independent reviewer attempt. The recipe records the
-- attempt id of the attempt that produced the artifact being verified.
--
-- Parameters:
--   :task_id              TEXT
--   :expected_ver         INTEGER
--   :artifact_attempt_id  TEXT   the implementer attempt being verified
--   :now                  TEXT


BEGIN IMMEDIATE;

UPDATE tasks
SET status = 'verifying',
    version = version + 1,
    updated_at = :now
WHERE task_id = :task_id
  AND version = :expected_ver
  AND status = 'active';

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('begin-verification', (SELECT changes()));

COMMIT;

SELECT task_id, status, version FROM tasks WHERE task_id = :task_id;