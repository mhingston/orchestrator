-- open-escalation.sql
--
-- Records a subagent escalation request before the coordinator has
-- decided it. The recipe writes a `pending` escalation row. The
-- coordinator's `route-outcome` skill reads `pending_escalations` and
-- calls `record-escalation-decision.sql`.
--
-- Parameters:
--   :escalation_id      TEXT
--   :task_id            TEXT
--   :attempt_id         TEXT
--   :escalation_type    TEXT  one of stronger-model / additional-context /
--                              new-specialist / extra-skill /
--                              broader-capability / human-decision /
--                              increased-budget / dependency-resolution
--   :request_json       TEXT
--   :now                TEXT


BEGIN IMMEDIATE;

INSERT INTO escalations (
    escalation_id, task_id, attempt_id, escalation_type,
    request_json, status, created_at
) VALUES (
    :escalation_id, :task_id, :attempt_id, :escalation_type,
    :request_json, 'pending', :now
);

COMMIT;

SELECT * FROM escalations WHERE escalation_id = :escalation_id;