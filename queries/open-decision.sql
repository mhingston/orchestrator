-- open-decision.sql
--
-- Records an open operator decision. The coordinator routes an
-- open question to the operator by inserting a `decisions` row with
-- status `open`. The operator answers via `resolve-decision.sql`.
--
-- Parameters:
--   :decision_id     TEXT
--   :task_id         TEXT
--   :attempt_id      TEXT  '' if not bound to an attempt
--   :decision_type   TEXT  short name of the question
--   :request_json    TEXT  structured question
--   :now             TEXT


BEGIN IMMEDIATE;

INSERT INTO decisions (
    decision_id, task_id, attempt_id, decision_type,
    request_json, status, created_at
) VALUES (
    :decision_id, :task_id, NULLIF(:attempt_id, ''), :decision_type,
    :request_json, 'open', :now
);

COMMIT;

SELECT * FROM decisions WHERE decision_id = :decision_id;