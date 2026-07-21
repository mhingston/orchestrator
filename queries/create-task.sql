-- create-task.sql
--
-- Creates a top-level task. The recipe writes the task with status
-- `ready`. The coordinator is expected to transition it to `active`
-- in the same transaction as the first attempt (or as a separate
-- `begin-attempt` recipe) so the operator never sees an unbound
-- `ready` task sit idle for long.
--
-- Parameters:
--   :task_id           TEXT  new task id (host-generated)
--   :objective         TEXT  short objective (one sentence)
--   :contract_json     TEXT  full task contract JSON
--   :contract_hash     TEXT  sha256 of contract_json
--   :parent_task_id    TEXT  NULL for top-level
--   :now               TEXT  ISO-8601 UTC timestamp


BEGIN IMMEDIATE;

INSERT INTO tasks (
    task_id, parent_task_id, objective, contract_json,
    contract_hash, status, version,
    created_at, updated_at
) VALUES (
    :task_id, NULLIF(:parent_task_id, ''), :objective, :contract_json,
    :contract_hash, 'ready', 1,
    :now, :now
);

COMMIT;

SELECT * FROM tasks WHERE task_id = :task_id;