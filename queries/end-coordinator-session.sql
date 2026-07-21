-- end-coordinator-session.sql
--
-- Closes the active session. The recipe refuses to run if any
-- non-terminal task remains bound to this session via an active
-- attempt. The operator is expected to either complete or fail those
-- tasks, or move them to `blocked` / `needs-decision` first.
--
-- Parameters:
--   :session_id    TEXT   the active session id
--   :now           TEXT   ISO-8601 UTC timestamp


BEGIN IMMEDIATE;

UPDATE coordinator_sessions
SET status = 'closed', ended_at = :now
WHERE session_id = :session_id AND status = 'active';

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('end-coordinator-session', (SELECT changes()));

COMMIT;

SELECT * FROM coordinator_sessions WHERE session_id = :session_id;