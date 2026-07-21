-- start-coordinator-session.sql
--
-- Opens a new coordinator session. If a previous session is still
-- marked active, this recipe marks it `interrupted` and moves its
-- running attempts to `interrupted` and its `applying` effects to
-- `reconciliation-required`. This is the only place the system does
-- stale-state cleanup on startup.
--
-- Parameters:
--   :session_id    TEXT   new session id (host may generate via
--                          'session-' || lower(hex(randomblob(16))))
--   :detail_json   TEXT   free-form detail (operator tag, host info)
--   :now           TEXT   ISO-8601 UTC timestamp
--
-- Returns: the new session row plus lists of interrupted state.


BEGIN IMMEDIATE;

-- 1. Reconcile prior active session.
UPDATE coordinator_sessions
SET status = 'interrupted', ended_at = :now
WHERE status = 'active';

-- 2. Mark running attempts interrupted (terminal, immutable).
UPDATE attempts
SET status = 'interrupted', ended_at = :now, failure_code = COALESCE(failure_code,'interrupted-by-restart')
WHERE status = 'running';

-- 3. Move applying effects to reconciliation-required.
UPDATE effects
SET status = 'reconciliation-required', failure_detail = COALESCE(failure_detail,'interrupted-by-restart')
WHERE status = 'applying';

-- 4. Open the new session.
INSERT INTO coordinator_sessions (session_id, status, started_at, detail_json)
VALUES (:session_id, 'active', :now, :detail_json);

-- Audit.
INSERT INTO events (session_id, kind, detail_json, created_at)
VALUES (
    :session_id,
    'session.reconciled',
    json_object(
        'previous_session_count',
        (SELECT COUNT(*) FROM coordinator_sessions WHERE status = 'interrupted' AND ended_at = :now),
        'attempts_interrupted',
        (SELECT COUNT(*) FROM attempts WHERE status = 'interrupted' AND ended_at = :now),
        'effects_reconciliation',
        (SELECT COUNT(*) FROM effects WHERE status = 'reconciliation-required' AND failure_detail = 'interrupted-by-restart')
    ),
    :now
);

COMMIT;

-- Return the new session row plus the things the operator should look at.
SELECT 'session' AS section, session_id, status, started_at FROM coordinator_sessions WHERE session_id = :session_id;

SELECT 'interrupted_tasks' AS section, task_id, status
FROM tasks
WHERE status IN ('blocked','needs-decision','verifying');

SELECT 'open_decisions' AS section, decision_id, task_id, decision_type
FROM decisions
WHERE status = 'open';

SELECT 'effects_to_reconcile' AS section, effect_id, task_id, status
FROM effects
WHERE status = 'reconciliation-required';