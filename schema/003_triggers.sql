-- 003_triggers.sql
--
-- Data-driven enforcement of state transitions, immutability, and audit.
-- The triggers read from the allowed_*_transitions tables seeded by
-- 004_seed_transitions.sql. To add a new transition, insert a row into
-- the corresponding table; no trigger rewrite is required.

-- ---------------------------------------------------------------------------
-- Generic transition guard
--
-- Used by table-specific triggers below. Raises an error when an UPDATE
-- would move a row to a status that is not in the transition table.
-- ---------------------------------------------------------------------------

CREATE TRIGGER tasks_status_transition
BEFORE UPDATE OF status ON tasks
FOR EACH ROW
WHEN OLD.status IS NOT NEW.status
     AND NOT EXISTS (
         SELECT 1 FROM allowed_task_transitions
         WHERE from_status = OLD.status AND to_status = NEW.status
     )
BEGIN
    SELECT RAISE(ABORT, 'invalid task transition: '
                       || OLD.status || ' -> ' || NEW.status);
END;

CREATE TRIGGER attempts_status_transition
BEFORE UPDATE OF status ON attempts
FOR EACH ROW
WHEN OLD.status IS NOT NEW.status
     AND NOT EXISTS (
         SELECT 1 FROM allowed_attempt_transitions
         WHERE from_status = OLD.status AND to_status = NEW.status
     )
BEGIN
    SELECT RAISE(ABORT, 'invalid attempt transition: '
                       || OLD.status || ' -> ' || NEW.status);
END;

CREATE TRIGGER effects_status_transition
BEFORE UPDATE OF status ON effects
FOR EACH ROW
WHEN OLD.status IS NOT NEW.status
     AND NOT EXISTS (
         SELECT 1 FROM allowed_effect_transitions
         WHERE from_status = OLD.status AND to_status = NEW.status
     )
BEGIN
    SELECT RAISE(ABORT, 'invalid effect transition: '
                       || OLD.status || ' -> ' || NEW.status);
END;

CREATE TRIGGER escalations_status_transition
BEFORE UPDATE OF status ON escalations
FOR EACH ROW
WHEN OLD.status IS NOT NEW.status
     AND NOT EXISTS (
         SELECT 1 FROM allowed_escalation_transitions
         WHERE from_status = OLD.status AND to_status = NEW.status
     )
BEGIN
    SELECT RAISE(ABORT, 'invalid escalation transition: '
                       || OLD.status || ' -> ' || NEW.status);
END;

CREATE TRIGGER decisions_status_transition
BEFORE UPDATE OF status ON decisions
FOR EACH ROW
WHEN OLD.status IS NOT NEW.status
     AND NOT EXISTS (
         SELECT 1 FROM allowed_decision_transitions
         WHERE from_status = OLD.status AND to_status = NEW.status
     )
BEGIN
    SELECT RAISE(ABORT, 'invalid decision transition: '
                       || OLD.status || ' -> ' || NEW.status);
END;

CREATE TRIGGER sessions_status_transition
BEFORE UPDATE OF status ON coordinator_sessions
FOR EACH ROW
WHEN OLD.status IS NOT NEW.status
     AND NOT EXISTS (
         SELECT 1 FROM allowed_session_transitions
         WHERE from_status = OLD.status AND to_status = NEW.status
     )
BEGIN
    SELECT RAISE(ABORT, 'invalid session transition: '
                       || OLD.status || ' -> ' || NEW.status);
END;

-- ---------------------------------------------------------------------------
-- Terminal immutability
--
-- Once an attempt is terminal, it cannot be re-opened. This is a hard
-- invariant: every retry creates a new attempt row.
-- ---------------------------------------------------------------------------

CREATE TRIGGER attempts_terminal_immutable
BEFORE UPDATE ON attempts
FOR EACH ROW
WHEN OLD.status IN ('succeeded', 'failed', 'blocked',
                    'needs-decision', 'interrupted', 'cancelled')
     AND OLD.status IS NOT NEW.status
BEGIN
    SELECT RAISE(ABORT, 'attempt is terminal: '
                       || OLD.attempt_id
                       || ' (status=' || OLD.status || ')');
END;

-- A completed / failed / cancelled task is also terminal at the task
-- level. The transition table already forbids leaving these statuses, so
-- this trigger guards against accidental in-place field mutation that
-- would change the visible state.
CREATE TRIGGER tasks_terminal_immutable_status
BEFORE UPDATE OF status ON tasks
FOR EACH ROW
WHEN OLD.status IN ('completed', 'failed', 'cancelled')
     AND OLD.status IS NOT NEW.status
BEGIN
    SELECT RAISE(ABORT, 'task is terminal: '
                       || OLD.task_id
                       || ' (status=' || OLD.status || ')');
END;

-- ---------------------------------------------------------------------------
-- Immutable task-contract fields
--
-- objective, contract_json, contract_hash, parent_task_id are immutable
-- after creation. To change a contract, create a new task.
-- ---------------------------------------------------------------------------

CREATE TRIGGER tasks_contract_immutable
BEFORE UPDATE ON tasks
FOR EACH ROW
WHEN OLD.objective      IS NOT NEW.objective
     OR OLD.contract_json IS NOT NEW.contract_json
     OR OLD.contract_hash IS NOT NEW.contract_hash
     OR (OLD.parent_task_id IS NOT NEW.parent_task_id)
BEGIN
    SELECT RAISE(ABORT, 'task contract fields are immutable');
END;

-- ---------------------------------------------------------------------------
-- One active attempt per task
--
-- The coordinator is allowed to flip active_attempt_id between attempts
-- but never to point two attempts at "active" status simultaneously.
-- Enforced at INSERT and at status change.
-- ---------------------------------------------------------------------------

CREATE TRIGGER attempts_one_active_per_task_insert
BEFORE INSERT ON attempts
FOR EACH ROW
WHEN NEW.status = 'running'
     AND EXISTS (
         SELECT 1 FROM attempts
         WHERE task_id = NEW.task_id AND status = 'running'
     )
BEGIN
    SELECT RAISE(ABORT, 'task already has an active attempt');
END;

CREATE TRIGGER attempts_one_active_per_task_update
BEFORE UPDATE OF status ON attempts
FOR EACH ROW
WHEN NEW.status = 'running'
     AND OLD.status IS NOT 'running'
     AND EXISTS (
         SELECT 1 FROM attempts
         WHERE task_id = NEW.task_id
           AND status = 'running'
           AND attempt_id IS NOT NEW.attempt_id
     )
BEGIN
    SELECT RAISE(ABORT, 'task already has an active attempt');
END;

-- ---------------------------------------------------------------------------
-- One active coordinator
--
-- The partial unique index handles INSERT. This trigger handles UPDATE
-- to keep the guarantee in place across status flips.
-- ---------------------------------------------------------------------------

CREATE TRIGGER sessions_one_active_update
BEFORE UPDATE OF status ON coordinator_sessions
FOR EACH ROW
WHEN NEW.status = 'active'
     AND OLD.status IS NOT 'active'
     AND EXISTS (
         SELECT 1 FROM coordinator_sessions
         WHERE status = 'active' AND session_id IS NOT NEW.session_id
     )
BEGIN
    SELECT RAISE(ABORT, 'a coordinator session is already active');
END;

-- ---------------------------------------------------------------------------
-- Append-only audit
--
-- Every accepted mutation on a tracked table inserts an events row.
-- Events is itself append-only: an UPDATE trigger rejects modifications.
-- ---------------------------------------------------------------------------

CREATE TRIGGER tasks_audit
AFTER UPDATE ON tasks
FOR EACH ROW
WHEN OLD.status IS NOT NEW.status
     OR OLD.active_attempt_id IS NOT NEW.active_attempt_id
     OR OLD.version IS NOT NEW.version
BEGIN
    INSERT INTO events (task_id, kind, detail_json, created_at)
    VALUES (
        NEW.task_id,
        'task.' || NEW.status,
        json_object(
            'from_status',         OLD.status,
            'to_status',           NEW.status,
            'version',             NEW.version,
            'active_attempt_id',   NEW.active_attempt_id,
            'failure_detail',      NEW.failure_detail
        ),
        strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    );
END;

CREATE TRIGGER tasks_audit_insert
AFTER INSERT ON tasks
FOR EACH ROW
BEGIN
    INSERT INTO events (task_id, kind, detail_json, created_at)
    VALUES (
        NEW.task_id,
        'task.created',
        json_object(
            'objective',      NEW.objective,
            'parent_task_id', NEW.parent_task_id,
            'version',        NEW.version
        ),
        strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    );
END;

CREATE TRIGGER attempts_audit
AFTER UPDATE OF status ON attempts
FOR EACH ROW
WHEN OLD.status IS NOT NEW.status
BEGIN
    INSERT INTO events (task_id, attempt_id, kind, detail_json, created_at)
    VALUES (
        NEW.task_id,
        NEW.attempt_id,
        'attempt.' || NEW.status,
        json_object(
            'from_status',            OLD.status,
            'to_status',              NEW.status,
            'failure_code',           NEW.failure_code,
            'progress_classification',NEW.progress_classification,
            'model_verification',     NEW.model_verification,
            'requested_model_class',  NEW.requested_model_class,
            'observed_model_reference',NEW.observed_model_reference
        ),
        strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    );
END;

CREATE TRIGGER attempts_audit_insert
AFTER INSERT ON attempts
FOR EACH ROW
BEGIN
    INSERT INTO events (task_id, attempt_id, kind, detail_json, created_at)
    VALUES (
        NEW.task_id,
        NEW.attempt_id,
        'attempt.created',
        json_object(
            'attempt_number',         NEW.attempt_number,
            'execution_mode',         NEW.execution_mode,
            'requested_model_class',  NEW.requested_model_class,
            'model_verification',     NEW.model_verification
        ),
        strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    );
END;

CREATE TRIGGER effects_audit
AFTER UPDATE OF status ON effects
FOR EACH ROW
WHEN OLD.status IS NOT NEW.status
BEGIN
    INSERT INTO events (task_id, attempt_id, kind, detail_json, created_at)
    VALUES (
        NEW.task_id,
        NEW.attempt_id,
        'effect.' || NEW.status,
        json_object(
            'from_status',  OLD.status,
            'to_status',    NEW.status,
            'effect_id',    NEW.effect_id,
            'authority',    NEW.authority
        ),
        strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    );
END;

CREATE TRIGGER effects_audit_insert
AFTER INSERT ON effects
FOR EACH ROW
BEGIN
    INSERT INTO events (task_id, attempt_id, kind, detail_json, created_at)
    VALUES (
        NEW.task_id,
        NEW.attempt_id,
        'effect.proposed',
        json_object(
            'effect_id',     NEW.effect_id,
            'authority',     NEW.authority,
            'proposal_hash', NEW.proposal_hash
        ),
        strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    );
END;

CREATE TRIGGER escalations_audit_insert
AFTER INSERT ON escalations
FOR EACH ROW
BEGIN
    INSERT INTO events (task_id, attempt_id, kind, detail_json, created_at)
    VALUES (
        NEW.task_id,
        NEW.attempt_id,
        'escalation.requested',
        json_object(
            'escalation_id',   NEW.escalation_id,
            'escalation_type', NEW.escalation_type
        ),
        strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    );
END;

CREATE TRIGGER escalations_audit_update
AFTER UPDATE OF status ON escalations
FOR EACH ROW
WHEN OLD.status IS NOT NEW.status
BEGIN
    INSERT INTO events (task_id, attempt_id, kind, detail_json, created_at)
    VALUES (
        NEW.task_id,
        NEW.attempt_id,
        'escalation.' || NEW.status,
        json_object(
            'escalation_id', NEW.escalation_id,
            'from_status',   OLD.status,
            'to_status',     NEW.status
        ),
        strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    );
END;

CREATE TRIGGER decisions_audit_insert
AFTER INSERT ON decisions
FOR EACH ROW
BEGIN
    INSERT INTO events (task_id, attempt_id, kind, detail_json, created_at)
    VALUES (
        NEW.task_id,
        NEW.attempt_id,
        'decision.opened',
        json_object(
            'decision_id',   NEW.decision_id,
            'decision_type', NEW.decision_type
        ),
        strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    );
END;

CREATE TRIGGER decisions_audit_update
AFTER UPDATE OF status ON decisions
FOR EACH ROW
WHEN OLD.status IS NOT NEW.status
BEGIN
    INSERT INTO events (task_id, attempt_id, kind, detail_json, created_at)
    VALUES (
        NEW.task_id,
        NEW.attempt_id,
        'decision.' || NEW.status,
        json_object(
            'decision_id', NEW.decision_id,
            'from_status', OLD.status,
            'to_status',   NEW.status
        ),
        strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    );
END;

CREATE TRIGGER sessions_audit_insert
AFTER INSERT ON coordinator_sessions
FOR EACH ROW
BEGIN
    INSERT INTO events (session_id, kind, detail_json, created_at)
    VALUES (
        NEW.session_id,
        'session.opened',
        json_object('status', NEW.status),
        strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    );
END;

CREATE TRIGGER sessions_audit_update
AFTER UPDATE OF status ON coordinator_sessions
FOR EACH ROW
WHEN OLD.status IS NOT NEW.status
BEGIN
    INSERT INTO events (session_id, kind, detail_json, created_at)
    VALUES (
        NEW.session_id,
        'session.' || NEW.status,
        json_object('from_status', OLD.status,
                    'to_status',   NEW.status),
        strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    );
END;

-- events is append-only.
CREATE TRIGGER events_no_update
BEFORE UPDATE ON events
FOR EACH ROW
BEGIN
    SELECT RAISE(ABORT, 'events is append-only');
END;

CREATE TRIGGER events_no_delete
BEFORE DELETE ON events
FOR EACH ROW
BEGIN
    SELECT RAISE(ABORT, 'events is append-only');
END;

-- Record that triggers were applied as schema version 3.
INSERT INTO schema_migrations (version, applied_at)
VALUES (3, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));