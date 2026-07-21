# tests/

End-to-end SQL exercises that prove the canonical recipes and schema
triggers compose into the workflows the plan requires. These tests
are pure SQL — no scripts, no harness adapters, no host-side
judgement. They run against `sqlite3` with parameter bindings inline.

## Running

```sh
# Pick a fresh database file. The path is arbitrary.
DB=/tmp/orch_e2e.db

# 1. Apply the schema (order matters).
for f in ../schema/*.sql; do
    sqlite3 "$DB" < "$f" || { echo "FAIL: $f"; exit 1; }
done

# 2. Run a flow from this directory (so .read paths resolve).
sqlite3 "$DB" < e2e-success.sql    # section 26 success path
sqlite3 "$DB" < e2e-failure.sql    # section 26 failure path
sqlite3 "$DB" < e2e-recovery.sql   # section 26 recovery path

# 3. Inspect state.
sqlite3 "$DB" "SELECT task_id, status, version FROM tasks;"
sqlite3 "$DB" "SELECT attempt_id, attempt_number, status FROM attempts;"
sqlite3 "$DB" "SELECT effect_id, status FROM effects;"
sqlite3 "$DB" "SELECT session_id, status FROM coordinator_sessions;"
sqlite3 "$DB" "SELECT decision_id, status FROM decisions;"
sqlite3 "$DB" "SELECT COUNT(*) FROM events;"
```

## Files

| File                  | What it proves                                          |
| --------------------- | ------------------------------------------------------- |
| `e2e-success.sql`     | Section 26 success path; task ends `completed`.         |
| `e2e-failure.sql`     | Section 26 failure path; above-ceiling escalation rejected; budget exhausted; task `failed`. |
| `e2e-recovery.sql`    | Effect in `applying` survives restart; reconciliation recorded. |

## Conventions

- Each test file uses `.parameter init` and `.parameter set` inline
  to bind `:name` placeholders in the recipes under `queries/`.
- The recipes themselves contain no `.parameter` directives; they
  are pure canonical SQL.
- Tests are read from the current working directory, which is
  `tests/`, so `.read ../queries/foo.sql` resolves correctly.

## What the tests do *not* prove

- Real model selection — the host supplies it.
- Real file edit — the recipes record what happened, they do not
  touch the file system.
- Real network calls — out of scope.

These host-side actions are recorded as proposals in the result
JSON and applied by the coordinator's own tools in a real run. The
DB-side evidence is what the tests verify.