-- reconcile-on-startup.sql
--
-- Idempotent startup reconciliation. Use this when the coordinator
-- wants to surface state without opening a brand-new session, or when
-- it is run as part of an automation that already has an active
-- session open. The `start-coordinator-session.sql` recipe already
-- does the same thing inline; this file is the standalone version.
--
-- No parameters.

UPDATE attempts
SET status = 'interrupted',
    ended_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now'),
    failure_code = COALESCE(failure_code,'interrupted-by-restart')
WHERE status = 'running';

UPDATE effects
SET status = 'reconciliation-required',
    failure_detail = COALESCE(failure_detail,'interrupted-by-restart')
WHERE status = 'applying';

SELECT 'attempts_interrupted' AS section, COUNT(*) AS n
FROM attempts WHERE status = 'interrupted';

SELECT 'effects_reconciliation' AS section, COUNT(*) AS n
FROM effects WHERE status = 'reconciliation-required';

SELECT 'blocked_tasks' AS section, task_id, status
FROM tasks WHERE status IN ('blocked','needs-decision','verifying');