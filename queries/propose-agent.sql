-- propose-agent.sql
--
-- Coordinator-side. Drafts a new bounded-subagent archetype and opens
-- the operator decision that authorises its promotion. Inserts the
-- agent in `proposed` state and inserts a `decisions` row of type
-- `approve-agent-promotion`.
--
-- Hard invariants:
--   * The agent is inserted only in `proposed` state.
--   * The agent is always a `bounded-subagent` — a dynamic agent can
--     never be a principal/coordinator and is never user-invocable.
--   * `base_archetype` pins one of the four built-in accountability
--     profiles so select-specialist's capability subtractions apply.
--   * A new decision row is created in the same transaction.
--   * The coordinator cannot promote or reject the agent without the
--     operator's resolution of that decision.
--
-- Parameters:
--   :agent_id        TEXT
--   :name            TEXT
--   :scope           TEXT  'shared' | 'task-local'
--   :version         TEXT  semver-like
--   :content_hash    TEXT  sha256:<hex>
--   :content         TEXT  full agent body (Markdown: identity, system
--                          prompt, tool binding, capability ceiling,
--                          required skill, output contract)
--   :description     TEXT  one-sentence summary
--   :base_archetype  TEXT  'investigator'|'planner'|'implementer'|'reviewer'
--   :task_id         TEXT  '' if scope='shared'
--   :decision_id     TEXT  the decision this proposal opens
--   :now             TEXT


BEGIN IMMEDIATE;

INSERT INTO agents (
    agent_id, name, scope, status, version,
    content_hash, content, description,
    archetype_kind, base_archetype,
    task_id, decision_id, proposed_by, proposed_at
) VALUES (
    :agent_id, :name, :scope, 'proposed', :version,
    :content_hash, :content, :description,
    'bounded-subagent', :base_archetype,
    NULLIF(:task_id, ''), :decision_id, 'coordinator', :now
);

INSERT INTO decisions (
    decision_id, task_id, attempt_id, decision_type,
    request_json, status, created_at
) VALUES (
    :decision_id, NULLIF(:task_id, ''), NULL,
    'approve-agent-promotion',
    json_object(
        'agent_id',       :agent_id,
        'name',           :name,
        'scope',          :scope,
        'version',        :version,
        'content_hash',   :content_hash,
        'description',    :description,
        'archetype_kind', 'bounded-subagent',
        'base_archetype', :base_archetype,
        'task_id',        NULLIF(:task_id, ''),
        'question',       'Promote agent "' || :name || '" v' || :version || ' (' || :scope || ', base: ' || :base_archetype || ')?'
    ),
    'open', :now
);

COMMIT;

SELECT agent_id, name, scope, status, version, archetype_kind, base_archetype, decision_id FROM agents WHERE agent_id = :agent_id;
SELECT decision_id, status, decision_type FROM decisions WHERE decision_id = :decision_id;
