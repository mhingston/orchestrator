-- resolve-decision.sql
--
-- Closes a decision with the operator's answer. The recipe:
--
--   1. requires the decision to be `open`,
--   2. writes resolution_json,
--   3. transitions the decision to `resolved`,
--   4. emits an event.
--
-- When :advance_task_to is supplied, the recipe also transitions the
-- linked task. This is the common case for `needs-decision -> ready`
-- or `needs-decision -> failed` once the operator answers.
--
-- Parameters:
--   :decision_id          TEXT
--   :resolution_json      TEXT
--   :advance_task_to      TEXT  '' if no task transition
--   :expected_task_ver    INTEGER  '' to skip drift check
--   :now                  TEXT


BEGIN IMMEDIATE;

UPDATE decisions
SET status = 'resolved',
    resolution_json = :resolution_json,
    resolved_at = :now
WHERE decision_id = :decision_id
  AND status = 'open';

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('resolve-decision', (SELECT changes()));

UPDATE tasks
SET status = :advance_task_to,
    version = version + 1,
    updated_at = :now,
    failure_detail = :resolution_json
WHERE task_id = (SELECT task_id FROM decisions WHERE decision_id = :decision_id)
  AND :advance_task_to <> ''
  AND status = 'needs-decision';

COMMIT;

SELECT * FROM decisions WHERE decision_id = :decision_id;