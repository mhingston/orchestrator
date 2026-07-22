-- reject-agent.sql
--
-- Coordinator-side, after the operator has resolved the linked decision
-- with `decision = 'reject'`. Transitions the agent from `proposed` to
-- `rejected`. The recipe refuses to run if the decision has not resolved
-- with the rejection choice.
--
-- Parameters:
--   :agent_id        TEXT
--   :decision_id     TEXT
--   :now             TEXT


BEGIN IMMEDIATE;

UPDATE agents
SET status = 'rejected',
    decided_at = :now
WHERE agent_id = :agent_id
  AND decision_id = :decision_id
  AND status = 'proposed'
  AND EXISTS (
      SELECT 1 FROM decisions
      WHERE decision_id = :decision_id
        AND status = 'resolved'
        AND json_extract(resolution_json, '$.decision') = 'reject'
  );

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('reject-agent', (SELECT changes()));

COMMIT;

SELECT agent_id, name, scope, status, decided_at FROM agents WHERE agent_id = :agent_id;
