-- propose-skill.sql
--
-- Coordinator-side. Drafts a new skill and opens the operator decision
-- that authorises its promotion. Inserts the skill in `proposed` state
-- and inserts a `decisions` row of type `approve-skill-promotion`.
--
-- Hard invariants:
--   * The skill is inserted only in `proposed` state.
--   * A new decision row is created in the same transaction.
--   * The coordinator cannot promote or reject the skill without the
--     operator's resolution of that decision.
--
-- Parameters:
--   :skill_id        TEXT
--   :name            TEXT
--   :scope           TEXT  'shared' | 'task-local'
--   :version         TEXT  semver-like
--   :content_hash    TEXT  sha256:<hex>
--   :content         TEXT  full skill body (Markdown)
--   :description     TEXT  one-sentence summary
--   :task_id         TEXT  '' if scope='shared'
--   :decision_id     TEXT  the decision this proposal opens
--   :now             TEXT


BEGIN IMMEDIATE;

INSERT INTO skills (
    skill_id, name, scope, status, version,
    content_hash, content, description,
    task_id, decision_id, proposed_by, proposed_at
) VALUES (
    :skill_id, :name, :scope, 'proposed', :version,
    :content_hash, :content, :description,
    NULLIF(:task_id, ''), :decision_id, 'coordinator', :now
);

INSERT INTO decisions (
    decision_id, task_id, attempt_id, decision_type,
    request_json, status, created_at
) VALUES (
    :decision_id, NULLIF(:task_id, ''), NULL,
    'approve-skill-promotion',
    json_object(
        'skill_id',     :skill_id,
        'name',         :name,
        'scope',        :scope,
        'version',      :version,
        'content_hash', :content_hash,
        'description',  :description,
        'task_id',      NULLIF(:task_id, ''),
        'question',     'Promote skill "' || :name || '" v' || :version || ' (' || :scope || ')?'
    ),
    'open', :now
);

COMMIT;

SELECT skill_id, name, scope, status, version, decision_id FROM skills WHERE skill_id = :skill_id;
SELECT decision_id, status, decision_type FROM decisions WHERE decision_id = :decision_id;