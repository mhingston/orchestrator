-- register-effect.sql
--
-- Records a subagent's effect proposal as a `proposed` effect row.
-- The coordinator never auto-approves; the `apply-effect` skill does
-- that after inspecting the proposal against the task's effect_policy
-- and the root policy.
--
-- Parameters:
--   :effect_id        TEXT
--   :task_id          TEXT
--   :attempt_id       TEXT  '' if unattached
--   :proposal_json    TEXT  full effect proposal (validated by host)
--   :proposal_hash    TEXT  sha256 of proposal_json
--   :authority        TEXT  'coordinator' (only authority in v1)
--   :now              TEXT


BEGIN IMMEDIATE;

INSERT INTO effects (
    effect_id, task_id, attempt_id, proposal_json,
    proposal_hash, status, authority, prepared_at
) VALUES (
    :effect_id, :task_id, NULLIF(:attempt_id, ''), :proposal_json,
    :proposal_hash, 'proposed', :authority, NULL
);

COMMIT;

SELECT * FROM effects WHERE effect_id = :effect_id;