-- reconcile-session.sql
--
-- Re-runs the reconciliation steps without opening a new session.
-- Useful when the coordinator wants to surface uncertain state without
-- closing the current session (e.g. an operator asks "what is open?").
--
-- Parameters:
--   :now           TEXT   ISO-8601 UTC timestamp


BEGIN IMMEDIATE;

UPDATE attempts
SET status = 'interrupted', ended_at = :now, failure_code = COALESCE(failure_code,'interrupted-by-restart')
WHERE status = 'running';

UPDATE effects
SET status = 'reconciliation-required', failure_detail = COALESCE(failure_detail,'interrupted-by-restart')
WHERE status = 'applying';

COMMIT;

SELECT 'interrupted_attempts' AS section, attempt_id, task_id
FROM attempts
WHERE status = 'interrupted' AND ended_at = :now;

SELECT 'effects_to_reconcile' AS section, effect_id, task_id
FROM effects
WHERE status = 'reconciliation-required';