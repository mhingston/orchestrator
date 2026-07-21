-- 002_views.sql
--
-- Read-only projections used by the coordinator skills and the eval suite.
-- Views do not enforce policy; they only shape durable state into the form
-- the recipes need.

-- Most recent attempt per task. Used by route-outcome.
CREATE VIEW latest_attempt_per_task AS
SELECT
    a.task_id,
    a.attempt_id,
    a.attempt_number,
    a.status            AS attempt_status,
    a.progress_classification,
    a.failure_code,
    a.failure_fingerprint,
    a.started_at,
    a.ended_at
FROM attempts a
JOIN (
    SELECT task_id, MAX(attempt_number) AS max_n
    FROM attempts
    GROUP BY task_id
) m
ON a.task_id = m.task_id AND a.attempt_number = m.max_n;

-- Open escalations awaiting a coordinator decision.
CREATE VIEW pending_escalations AS
SELECT
    e.escalation_id,
    e.task_id,
    e.attempt_id,
    e.escalation_type,
    e.request_json,
    e.created_at,
    t.status AS task_status,
    t.version AS task_version
FROM escalations e
JOIN tasks t ON t.task_id = e.task_id
WHERE e.status = 'pending';

-- Open operator decisions.
CREATE VIEW open_decisions AS
SELECT
    d.decision_id,
    d.task_id,
    d.attempt_id,
    d.decision_type,
    d.request_json,
    d.created_at,
    t.status AS task_status,
    t.version AS task_version
FROM decisions d
JOIN tasks t ON t.task_id = d.task_id
WHERE d.status = 'open';

-- Effects that are still mutable in the ordinary lifecycle.
CREATE VIEW open_effects AS
SELECT
    effect_id,
    task_id,
    attempt_id,
    status,
    authority,
    proposal_json,
    proposal_hash,
    prepared_at,
    applied_at,
    observed_at
FROM effects
WHERE status NOT IN ('applied', 'observed',
                     'rejected', 'failed',
                     'reconciliation-required', 'needs-decision');

-- Effects left in `applying` on startup. The reconcile-state recipe moves
-- these to `reconciliation-required`.
CREATE VIEW effects_requiring_reconciliation AS
SELECT
    effect_id,
    task_id,
    attempt_id,
    status,
    prepared_at,
    applied_at
FROM effects
WHERE status = 'applying';

-- Capability delta visible to the coordinator before delegation.
CREATE VIEW attempt_capability_delta AS
SELECT
    a.attempt_id,
    a.task_id,
    a.requested_capabilities_json,
    a.granted_capabilities_json,
    a.denied_capabilities_json,
    a.failure_code
FROM attempts a
WHERE a.status = 'created';

-- Audit trail for a task, in chronological order.
CREATE VIEW task_history AS
SELECT
    e.event_id,
    e.task_id,
    e.attempt_id,
    e.session_id,
    e.kind,
    e.detail_json,
    e.created_at
FROM events e
ORDER BY e.event_id ASC;

-- A flattened summary of an attempt for the operating guide.
CREATE VIEW attempt_summary AS
SELECT
    a.attempt_id,
    a.task_id,
    a.attempt_number,
    a.status,
    a.execution_mode,
    a.requested_model_class,
    a.observed_model_reference,
    a.model_verification,
    a.progress_classification,
    a.failure_code,
    a.started_at,
    a.ended_at
FROM attempts a;

-- Active sessions (should be at most one at any time).
CREATE VIEW active_sessions AS
SELECT
    session_id,
    status,
    started_at,
    detail_json
FROM coordinator_sessions
WHERE status = 'active';

-- Tasks blocked or waiting on something the coordinator cannot decide.
CREATE VIEW tasks_needing_attention AS
SELECT
    task_id,
    status,
    version,
    objective,
    failure_detail,
    updated_at
FROM tasks
WHERE status IN ('blocked', 'needs-decision', 'verifying')
   OR (status = 'active' AND active_attempt_id IS NULL);

-- Record that views were applied as schema version 2.
INSERT INTO schema_migrations (version, applied_at)
VALUES (2, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));