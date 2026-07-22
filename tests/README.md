# tests/

End-to-end SQL exercises that prove the canonical recipes and schema
triggers compose into the workflows the plan requires. These tests
are pure SQL — no scripts, no harness adapters, no host-side
judgement. They run against `sqlite3` with parameter bindings inline.

## Running

Run everything from the **repository root** — the test files reference
the recipes as `.read queries/<name>.sql`, so the working directory
must be the repo root for those paths to resolve.

```sh
# Pick a fresh database file. The path is arbitrary.
DB=/tmp/orch_e2e.db
rm -f "$DB"

# 1. Apply the schema (order matters — glob order is numeric here).
for f in schema/*.sql; do
    sqlite3 "$DB" < "$f" || { echo "FAIL: $f"; exit 1; }
done

# 2. Run a flow.
sqlite3 "$DB" < tests/e2e-success.sql    # section 26 success path
sqlite3 "$DB" < tests/e2e-failure.sql    # section 26 failure path
sqlite3 "$DB" < tests/e2e-recovery.sql   # section 26 recovery path

# 3. Inspect state.
sqlite3 "$DB" "SELECT task_id, status, version FROM tasks;"
sqlite3 "$DB" "SELECT attempt_id, attempt_number, status FROM attempts;"
sqlite3 "$DB" "SELECT effect_id, status FROM effects;"
sqlite3 "$DB" "SELECT session_id, status FROM coordinator_sessions;"
sqlite3 "$DB" "SELECT decision_id, status FROM decisions;"
sqlite3 "$DB" "SELECT COUNT(*) FROM events;"
```

Each flow expects a fresh database — create a new file (or `rm` the
old one) per flow, as shown in the main `README.md` quickstart.

Note on expected output: `e2e-skill-proposal.sql` deliberately
triggers two aborts as negative assertions — an illegal promotion
without an operator decision, and a tamper attempt against a promoted
skill. `sqlite3` prints `Runtime error` for both and continues; the
flow still completes and ends in the asserted final state. The same
applies to any recipe abort: the `recipe_check` sentinel rolls the
transaction back, so a later `COMMIT` reports "no transaction is
active". Both messages are expected on the negative paths.

## Files

| File                      | What it proves                                          |
| ------------------------- | ------------------------------------------------------- |
| `e2e-success.sql`         | Section 26 success path; task ends `completed`.         |
| `e2e-failure.sql`         | Section 26 failure path; above-ceiling escalation rejected; budget exhausted; task `failed`. |
| `e2e-recovery.sql`        | Effect in `applying` survives restart; reconciliation recorded. |
| `e2e-skill-proposal.sql`  | Dynamic-skill flow: propose / illegal-promote abort / operator decision / promote / reject; promoted skills are immutable. |
| `e2e-agent-proposal.sql`  | Dynamic-agent flow: propose / illegal-promote abort / operator decision / promote / reject; promoted agents are immutable; a promoted agent binds into a specialist spec while the capability intersection still denies overreach. |

## Conventions

- Each test file uses `.parameter init` and `.parameter set` inline
  to bind `:name` placeholders in the recipes under `queries/`.
- The recipes themselves contain no `.parameter` directives; they
  are pure canonical SQL.
- Tests are read from the repository root, so `.read queries/foo.sql`
  resolves correctly.

## What the tests do *not* prove

- Real model selection — the host supplies it.
- Real file edit — the recipes record what happened, they do not
  touch the file system.
- Real network calls — out of scope.

These host-side actions are recorded as proposals in the result
JSON and applied by the coordinator's own tools in a real run. The
DB-side evidence is what the tests verify.
