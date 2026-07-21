-- mark-attempt-running.sql
--
-- Explicit `created -> running` transition. Most recipes use
-- `start-attempt.sql` which performs this transition inline. This
-- separate recipe exists for the rare case where the coordinator
-- wants to commit the row first and run the subagent later (e.g. a
-- host that requires a ticket id to be issued before invocation).
--
-- Parameters:
--   :attempt_id    TEXT
--   :now           TEXT


BEGIN IMMEDIATE;

UPDATE attempts
SET status = 'running'
WHERE attempt_id = :attempt_id AND status = 'created';

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('mark-attempt-running', (SELECT changes()));

COMMIT;

SELECT attempt_id, status FROM attempts WHERE attempt_id = :attempt_id;