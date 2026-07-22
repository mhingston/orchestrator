# State model

This document describes every durable table, the legal transitions for
each, the trigger that enforces them, and the append-only audit trail.

## Tables (summary)

| Table                  | Purpose                                              |
| ---------------------- | ---------------------------------------------------- |
| `schema_migrations`    | Applied schema versions                              |
| `root_policy`          | Singleton root policy (capabilities, ceilings)       |
| `coordinator_sessions` | One row per coordinator session                      |
| `tasks`                | The contract-bound unit of work                      |
| `attempts`             | One row per subagent invocation                      |
| `escalations`          | Subagent requests the coordinator decides            |
| `decisions`            | Open operator decisions                              |
| `effects`              | Proposed and applied mutations                       |
| `skills`               | Coordinator-proposed, operator-decided dynamic skills |
| `agents`               | Coordinator-proposed, operator-decided dynamic bounded-subagent archetypes |
| `events`               | Append-only audit log of every accepted state change |

Full DDL is in `schema/001_initial.sql` (core tables),
`schema/006_dynamic_skills.sql` (skills), and
`schema/008_dynamic_agents.sql` (agents).

## IDs

All IDs are generated inside SQLite using `randomblob(16)` plus a type
prefix. No external UUID library is required.

```sql
'task-'     || lower(hex(randomblob(16)))
'attempt-'  || lower(hex(randomblob(16)))
'escalation-'|| lower(hex(randomblob(16)))
'decision-' || lower(hex(randomblob(16)))
'effect-'   || lower(hex(randomblob(16)))
'session-'  || lower(hex(randomblob(16)))
```

## Task lifecycle

Statuses:

```
ready
active
verifying
blocked
needs-decision
completed
failed
cancelled
```

Allowed transitions are seeded by `schema/004_seed_transitions.sql` and
enforced by `tasks_status_transition` trigger. The legal graph:

```
ready             -> active, cancelled
active            -> verifying, blocked, needs-decision, completed, failed, cancelled
verifying         -> active, completed, failed, needs-decision
blocked           -> ready, cancelled
needs-decision    -> ready, failed, cancelled
```

`completed`, `failed`, `cancelled` are terminal.

## Attempt lifecycle

Statuses:

```
created
running
succeeded
failed
blocked
needs-decision
needs-escalation
interrupted
cancelled
```

Allowed transitions are seeded by the same file and enforced by the
`attempts_status_transition` trigger:

```
created               -> running
running               -> succeeded, failed, blocked, needs-decision,
                         needs-escalation, interrupted, cancelled
```

`succeeded`, `failed`, `blocked`, `needs-decision`, `interrupted`,
`cancelled` are terminal.

A second trigger `attempts_terminal_immutable` rejects any `UPDATE` on a
row already in a terminal status.

## Effect lifecycle

Statuses:

```
proposed
approved
rejected
applying
applied
observed
failed
reconciliation-required
needs-decision
```

Allowed transitions:

```
proposed                     -> approved, rejected
approved                      -> applying
applying                      -> applied, failed, reconciliation-required
applied                       -> observed
reconciliation-required      -> observed, failed, needs-decision
```

`rejected`, `applied`, `observed`, `failed` (from `applying`),
`rejected` are terminal with respect to ordinary flow. `observed` and
`failed` (from `reconciliation-required`) are also terminal. The only
edge that returns a row to an open state is `reconciliation-required`,
which only exists to surface uncertain effects on restart.

## Escalation lifecycle

```
pending
approved
modified
rejected
needs-operator
```

`approved`, `modified`, `rejected` are terminal. `needs-operator`
becomes a `decisions` row once the coordinator records the human answer;
the escalation row itself becomes `rejected` if the operator declined.

## Decision lifecycle

```
open
resolved
cancelled
```

`resolved` and `cancelled` are terminal.

## Skill and agent lifecycles

Dynamic skills (`skills` table) and dynamic agents (`agents` table)
share the same lifecycle:

```
proposed
promoted
rejected
```

Allowed transitions are seeded in their own tables
(`allowed_skill_transitions`, `allowed_agent_transitions`):

```
proposed  -> promoted, rejected
promoted  -> rejected      (unreachable in practice: promoted rows are
                            immutable to UPDATE, enforced by trigger)
```

- Rows are inserted only in `proposed` state, always together with a
  `decisions` row (`approve-skill-promotion` or
  `approve-agent-promotion`).
- The `promote-*` / `reject-*` recipes refuse to run unless the linked
  decision resolved with the matching choice — promotion and rejection
  are operator-authorised at the data layer.
- `promoted` rows are immutable: a trigger rejects any `UPDATE`.
  Revisions are new versions under `UNIQUE(scope, name, version)`.
- Dynamic agents carry two extra constraints: `archetype_kind` is
  fixed to `bounded-subagent` (a dynamic agent can never be a
  principal, and is never user-invocable) and `base_archetype` pins
  one of the four built-in accountability profiles so
  `select-specialist`'s capability subtractions apply unchanged.

## Coordinator session lifecycle

```
active
closed
interrupted
```

Only one row may be in `active` at a time, enforced by the
`one_active_coordinator` partial unique index.

## Capability delta on attempt creation

Each attempt persists three capability sets and a per-capability denial
reason:

```
requested_capabilities_json
granted_capabilities_json
denied_capabilities_json
denial_reason        (TEXT; NULL if no denial;
                      otherwise JSON object {cap: reason})
```

The intersection is computed *inside the recipe*:

```sql
granted = root ∩ task ∩ specialist
```

The `denial_reason` value is a JSON object whose keys are the denied
capabilities and whose values are a comma-joined subset of
`not_in_root` and `not_in_task`. Example:

```json
{"effect.apply":"not_in_root,not_in_task","result.submit":"not_in_task"}
```

The coordinator inspects this delta before invoking the subagent and
again after the attempt completes (a subagent that *attempts* to use a
capability it does not have is recorded as `invalid-result`).

## Model policy fields on an attempt

```
requested_model_class       TEXT NOT NULL
selected_model_reference    TEXT
observed_model_reference    TEXT
model_verification          TEXT NOT NULL
```

`model_verification` is one of `verified`, `host-reported`,
`requested-only`, `unknown`. When the host cannot honour a request, the
recipe also writes `failure_detail` containing `unsupported-by-host` and
does not count it as a successful escalation.

## Expected-version enforcement

SQLite triggers cannot know the caller's *expected* version
independently — the caller may be working off a stale snapshot. Expected
version checks therefore live inside the canonical transaction
recipes:

```sql
BEGIN IMMEDIATE;
SELECT ... FROM tasks WHERE task_id = :id AND version = :expected_version;
-- 0 rows means someone else moved the task; abort.
UPDATE tasks SET ..., version = version + 1 WHERE task_id = :id;
INSERT INTO events (...);
COMMIT;
```

If the version has changed, the recipe aborts the transaction and the
coordinator re-reads the task before deciding what to do.

## Append-only audit

`events` is append-only. Every recipe that mutates state inserts an
`events` row with:

- `task_id` (nullable for session-level events)
- `attempt_id` (nullable)
- `session_id` (nullable)
- `kind` (e.g. `task.created`, `attempt.started`,
  `effect.applied`, `task.completed`)
- `detail_json` (the full diff or context)
- `created_at`

The events trigger `events_no_update` rejects `UPDATE` on the table.
There is no `DELETE` policy because nothing in the orchestrator deletes
events.

## Single-writer guarantee

A SQLite partial unique index:

```sql
CREATE UNIQUE INDEX one_active_coordinator
ON coordinator_sessions(status)
WHERE status = 'active';
```

ensures exactly one active coordinator. This is the only multi-writer
guard the system has. Combined with `BEGIN IMMEDIATE` and the recipe
discipline above, it is sufficient for v1.

## Restart and reconciliation

`reconcile-state` runs at every coordinator startup. The recipe:

1. Marks any active session `interrupted`.
2. Marks all attempts in `running` for that session `interrupted`.
3. Marks all effects in `applying` for that session
   `reconciliation-required`.
4. Lists blocked tasks.
5. Lists open decisions.
6. Lists uncertain effects.
7. Refuses automatic retries.

This is the only recovery story the system has. There is no heartbeat,
no watchdog, no orphan-cleaner daemon — because the host is the only
process manager in scope, and the host already restarts the
coordinator.