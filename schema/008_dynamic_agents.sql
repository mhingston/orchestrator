-- 008_dynamic_agents.sql
--
-- Dynamic agent creation: a coordinator-proposed, operator-decided
-- workflow for registering new bounded-subagent archetypes at runtime.
-- The repository's static agents under agents/<name>.md remain the
-- source of truth for the four built-in archetypes; this table records
-- coordinator-proposed extensions and the operator's decision so the
-- lifecycle is auditable.
--
-- A dynamic agent is *not* a new principal. It is a named, hash-pinned
-- prompt-and-policy template that a specialist spec may reference in
-- place of a built-in archetype. The coordinator splices the promoted
-- content into the child prompt at delegation time, exactly as it does
-- with built-in archetype files — no host reload is required because
-- the child prompt is built dynamically per attempt (see
-- skills/delegate-agent/SKILL.md).
--
-- Hard constraints encoded at the data layer:
--
--   * archetype_kind is fixed to 'bounded-subagent'. A dynamic agent
--     can never be a principal/coordinator, and is never user-invocable:
--     it is only reachable through a specialist spec on an attempt row.
--   * base_archetype pins one of the four built-in accountability
--     profiles (investigator, planner, implementer, reviewer), so the
--     capability-subtraction rules in select-specialist keep working
--     unchanged.
--   * Promotion is operator-authorised: the promote/reject recipes
--     refuse to run without a resolved decision of type
--     'approve-agent-promotion'.
--
-- Lifecycle (mirrors the dynamic-skill lifecycle):
--
--   coordinator drafts content
--         │
--         ▼
--   propose-agent.sql
--         │  INSERT agents (status='proposed')
--         │  INSERT decisions (decision_type='approve-agent-promotion')
--         ▼
--   operator reviews content via the decisions row
--         │
--         ├──► resolve-decision.sql (decision='promote')
--         │           │
--         │           ▼
--         │     promote-agent.sql
--         │           │  UPDATE agents SET status='promoted'
--         │           │  (only succeeds if linked decision resolved with promote)
--         │           ▼
--         │     agents.status = 'promoted'
--         │
--         └──► resolve-decision.sql (decision='reject')
--                     │
--                     ▼
--               reject-agent.sql
--                     │  UPDATE agents SET status='rejected'
--                     ▼
--               agents.status = 'rejected'
--
-- Hard invariants (enforced by triggers + recipe guards):
--
--   * Agents are inserted only in 'proposed' state.
--   * Status transitions are data-driven (allowed_agent_transitions).
--   * The promote and reject recipes REQUIRE a resolved decision row
--     whose resolution_json contains decision = 'promote' or 'reject'.
--   * The coordinator cannot promote or reject without the operator's
--     decision. Promotion is operator-authorised.
--   * Promoted agents are immutable; revisions are new versions.

PRAGMA foreign_keys = ON;

-- ---------------------------------------------------------------------------
-- Agents table
-- ---------------------------------------------------------------------------

CREATE TABLE agents (
    agent_id        TEXT PRIMARY KEY,
    name            TEXT NOT NULL,
    scope           TEXT NOT NULL CHECK (
        scope IN ('shared', 'task-local')
    ),
    status          TEXT NOT NULL CHECK (
        status IN ('proposed', 'promoted', 'rejected')
    ),
    version         TEXT NOT NULL DEFAULT '1',
    content_hash    TEXT NOT NULL,
    content         TEXT NOT NULL,
    description     TEXT,
    archetype_kind  TEXT NOT NULL DEFAULT 'bounded-subagent' CHECK (
        archetype_kind IN ('bounded-subagent')
    ),
    base_archetype  TEXT NOT NULL CHECK (
        base_archetype IN ('investigator', 'planner', 'implementer', 'reviewer')
    ),
    task_id         TEXT,
    decision_id     TEXT,
    proposed_by     TEXT NOT NULL CHECK (
        proposed_by IN ('coordinator', 'operator')
    ),
    proposed_at     TEXT NOT NULL,
    decided_at      TEXT,
    FOREIGN KEY (task_id)     REFERENCES tasks(task_id),
    FOREIGN KEY (decision_id) REFERENCES decisions(decision_id),
    UNIQUE (scope, name, version)
);

CREATE INDEX agents_scope_idx     ON agents(scope);
CREATE INDEX agents_status_idx    ON agents(status);
CREATE INDEX agents_task_idx      ON agents(task_id);
CREATE INDEX agents_decision_idx  ON agents(decision_id);

-- ---------------------------------------------------------------------------
-- Allowed transitions
-- ---------------------------------------------------------------------------

CREATE TABLE allowed_agent_transitions (
    from_status TEXT NOT NULL,
    to_status   TEXT NOT NULL,
    PRIMARY KEY (from_status, to_status)
);

INSERT INTO allowed_agent_transitions (from_status, to_status) VALUES
    ('proposed', 'promoted'),
    ('proposed', 'rejected'),
    ('promoted', 'rejected');

-- ---------------------------------------------------------------------------
-- Transition guard
-- ---------------------------------------------------------------------------

CREATE TRIGGER agents_status_transition
BEFORE UPDATE OF status ON agents
FOR EACH ROW
WHEN OLD.status IS NOT NEW.status
     AND NOT EXISTS (
         SELECT 1 FROM allowed_agent_transitions
         WHERE from_status = OLD.status AND to_status = NEW.status
     )
BEGIN
    SELECT RAISE(ABORT, 'invalid agent transition: '
                       || OLD.status || ' -> ' || NEW.status);
END;

-- Promoted agents are not silently rewritable. Their content is part
-- of the durable record and may be referenced by future specialist
-- specs. Any UPDATE on a promoted agent is rejected — use a fresh
-- proposal (with a new version) for revisions.
CREATE TRIGGER agents_promoted_immutable
BEFORE UPDATE ON agents
FOR EACH ROW
WHEN OLD.status = 'promoted'
BEGIN
    SELECT RAISE(ABORT, 'promoted agent is immutable: '
                       || OLD.agent_id
                       || ' (propose a new version to revise)');
END;

-- ---------------------------------------------------------------------------
-- Audit triggers
-- ---------------------------------------------------------------------------

CREATE TRIGGER agents_audit_insert
AFTER INSERT ON agents
FOR EACH ROW
BEGIN
    INSERT INTO events (task_id, session_id, kind, detail_json, created_at)
    VALUES (
        NEW.task_id,
        NULL,
        'agent.proposed',
        json_object(
            'agent_id',       NEW.agent_id,
            'name',           NEW.name,
            'scope',          NEW.scope,
            'version',        NEW.version,
            'content_hash',   NEW.content_hash,
            'archetype_kind', NEW.archetype_kind,
            'base_archetype', NEW.base_archetype,
            'proposed_by',    NEW.proposed_by
        ),
        strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    );
END;

CREATE TRIGGER agents_audit_update
AFTER UPDATE OF status ON agents
FOR EACH ROW
WHEN OLD.status IS NOT NEW.status
BEGIN
    INSERT INTO events (task_id, session_id, kind, detail_json, created_at)
    VALUES (
        NEW.task_id,
        NULL,
        'agent.' || NEW.status,
        json_object(
            'agent_id',     NEW.agent_id,
            'from_status',  OLD.status,
            'to_status',    NEW.status,
            'content_hash', NEW.content_hash
        ),
        strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    );
END;

-- ---------------------------------------------------------------------------
-- Schema version
-- ---------------------------------------------------------------------------

INSERT INTO schema_migrations (version, applied_at)
VALUES (8, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
