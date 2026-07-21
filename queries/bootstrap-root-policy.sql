-- bootstrap-root-policy.sql
--
-- Idempotent seed for the singleton root_policy row.
-- A fresh database must run this exactly once before any coordinator
-- session is opened.
--
-- Parameters:
--   :policy_json   TEXT   root policy JSON, validated by the host before binding
--   :now           TEXT   ISO-8601 UTC timestamp
--
-- The recipe writes version 1 of root_policy. Subsequent updates are
-- applied by a separate migration-style recipe (not provided in v1;
-- root policy updates are operator-authorised).


BEGIN IMMEDIATE;

INSERT OR IGNORE INTO root_policy (singleton, version, policy_json, created_at)
VALUES (1, 1, :policy_json, :now);

INSERT INTO events (kind, detail_json, created_at)
VALUES (
    'root_policy.bootstrap',
    json_object('singleton', 1, 'version', 1),
    :now
);

COMMIT;

SELECT * FROM root_policy;