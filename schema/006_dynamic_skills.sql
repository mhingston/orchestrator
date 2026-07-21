-- 006_dynamic_skills.sql
--
-- Dynamic skill creation: a coordinator-proposed, operator-decided
-- workflow for registering new skills at runtime. The repository's
-- static skills under skills/<name>/SKILL.md remain the source of
-- truth for shared skills; this table records proposals and the
-- operator's decision so the lifecycle is auditable.
--
-- Lifecycle:
--
--   coordinator drafts content
--         │
--         ▼
--   propose-skill.sql
--         │  INSERT skills (status='proposed')
--         │  INSERT decisions (decision_type='approve-skill-promotion')
--         │
--         ▼
--   operator reviews content via the decisions row
--         │
--         ├──► resolve-decision.sql (decision='promote')
--         │           │
--         │           ▼
--         │     promote-skill.sql
--         │           │  UPDATE skills SET status='promoted'
--         │           │  (only succeeds if linked decision resolved with promote)
--         │           ▼
--         │     skills.status = 'promoted'
--         │
--         └──► resolve-decision.sql (decision='reject')
--                     │
--                     ▼
--               reject-skill.sql
--                     │  UPDATE skills SET status='rejected'
--                     ▼
--               skills.status = 'rejected'
--
-- Hard invariants (enforced by triggers + recipe guards):
--
--   * Skills are inserted only in 'proposed' state.
--   * Status transitions are data-driven (allowed_skill_transitions).
--   * The promote and reject recipes REQUIRE a resolved decision row
--     whose resolution_json contains decision = 'promote' or 'reject'.
--   * The coordinator cannot promote or reject without the operator's
--     decision. Promotion is operator-authorised.

PRAGMA foreign_keys = ON;

-- ---------------------------------------------------------------------------
-- Skills table
-- ---------------------------------------------------------------------------

CREATE TABLE skills (
    skill_id        TEXT PRIMARY KEY,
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

CREATE INDEX skills_scope_idx     ON skills(scope);
CREATE INDEX skills_status_idx    ON skills(status);
CREATE INDEX skills_task_idx      ON skills(task_id);
CREATE INDEX skills_decision_idx  ON skills(decision_id);

-- ---------------------------------------------------------------------------
-- Allowed transitions
-- ---------------------------------------------------------------------------

CREATE TABLE allowed_skill_transitions (
    from_status TEXT NOT NULL,
    to_status   TEXT NOT NULL,
    PRIMARY KEY (from_status, to_status)
);

INSERT INTO allowed_skill_transitions (from_status, to_status) VALUES
    ('proposed', 'promoted'),
    ('proposed', 'rejected'),
    ('promoted', 'rejected');

-- ---------------------------------------------------------------------------
-- Transition guard
-- ---------------------------------------------------------------------------

CREATE TRIGGER skills_status_transition
BEFORE UPDATE OF status ON skills
FOR EACH ROW
WHEN OLD.status IS NOT NEW.status
     AND NOT EXISTS (
         SELECT 1 FROM allowed_skill_transitions
         WHERE from_status = OLD.status AND to_status = NEW.status
     )
BEGIN
    SELECT RAISE(ABORT, 'invalid skill transition: '
                       || OLD.status || ' -> ' || NEW.status);
END;

-- Promoted skills are not silently rewritable. Their content is part
-- of the durable record and may be referenced by future specialist
-- specs. Any UPDATE on a promoted skill is rejected — use a fresh
-- proposal (with a new version) for revisions.
CREATE TRIGGER skills_promoted_immutable
BEFORE UPDATE ON skills
FOR EACH ROW
WHEN OLD.status = 'promoted'
BEGIN
    SELECT RAISE(ABORT, 'promoted skill is immutable: '
                       || OLD.skill_id
                       || ' (propose a new version to revise)');
END;

-- ---------------------------------------------------------------------------
-- Audit triggers
-- ---------------------------------------------------------------------------

CREATE TRIGGER skills_audit_insert
AFTER INSERT ON skills
FOR EACH ROW
BEGIN
    INSERT INTO events (task_id, session_id, kind, detail_json, created_at)
    VALUES (
        NEW.task_id,
        NULL,
        'skill.proposed',
        json_object(
            'skill_id',     NEW.skill_id,
            'name',         NEW.name,
            'scope',        NEW.scope,
            'version',      NEW.version,
            'content_hash', NEW.content_hash,
            'proposed_by',  NEW.proposed_by
        ),
        strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    );
END;

CREATE TRIGGER skills_audit_update
AFTER UPDATE OF status ON skills
FOR EACH ROW
WHEN OLD.status IS NOT NEW.status
BEGIN
    INSERT INTO events (task_id, session_id, kind, detail_json, created_at)
    VALUES (
        NEW.task_id,
        NULL,
        'skill.' || NEW.status,
        json_object(
            'skill_id',     NEW.skill_id,
            'from_status',   OLD.status,
            'to_status',     NEW.status,
            'content_hash',  NEW.content_hash
        ),
        strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    );
END;

-- ---------------------------------------------------------------------------
-- Schema version
-- ---------------------------------------------------------------------------

INSERT INTO schema_migrations (version, applied_at)
VALUES (6, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));