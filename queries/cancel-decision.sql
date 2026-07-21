-- cancel-decision.sql
--
-- Cancels an open operator decision (e.g. the task has been cancelled
-- outright or the question is no longer relevant).
--
-- Parameters:
--   :decision_id     TEXT
--   :reason_json     TEXT
--   :now             TEXT


BEGIN IMMEDIATE;

UPDATE decisions
SET status = 'cancelled',
    resolution_json = :reason_json,
    resolved_at = :now
WHERE decision_id = :decision_id AND status = 'open';

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('cancel-decision', (SELECT changes()));

COMMIT;

SELECT * FROM decisions WHERE decision_id = :decision_id;