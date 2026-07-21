-- task-history.sql
--
-- Reconstructs a full chronology of one task from the database
-- alone — no conversation history, no scratchpad, no host memory.
-- This is the canonical "what happened to this task?" query and the
-- proof that the database is the source of truth.
--
-- Returns one row per event. Joins are minimal: the audit trail in
-- `events` already carries task_id and attempt_id.
--
-- Parameters:
--   :task_id   TEXT


SELECT
    e.event_id,
    e.kind,
    e.detail_json,
    e.created_at,
    e.attempt_id,
    e.session_id
FROM events e
WHERE e.task_id = :task_id
ORDER BY e.event_id ASC;