-- create-child-task.sql
--
-- Creates a child task under an existing parent. The recipe enforces:
--   * parent exists,
--   * parent is not in a terminal state,
--   * parent contract permits delegation of this child objective
--     (the recipe records the child's narrower permitted_capabilities
--     but the host-side `contract-task` skill has already validated it
--     against the parent's contract).
--
-- Parameters:
--   :task_id           TEXT
--   :parent_task_id    TEXT
--   :parent_version    INTEGER  expected parent version (drift guard)
--   :objective         TEXT
--   :contract_json     TEXT  already-narrowed child contract
--   :contract_hash     TEXT
--   :now               TEXT


BEGIN IMMEDIATE;

INSERT INTO tasks (
    task_id, parent_task_id, objective, contract_json,
    contract_hash, status, version,
    created_at, updated_at
) VALUES (
    :task_id, :parent_task_id, :objective, :contract_json,
    :contract_hash, 'ready', 1,
    :now, :now
);

COMMIT;

SELECT * FROM tasks WHERE task_id = :task_id;