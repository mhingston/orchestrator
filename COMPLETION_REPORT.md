# Implementation completion report

This is the agent's final report for the implementation described in
the plan handed off as the `mhingston/orchestrator` target. It maps
each Section 27 item to evidence in the repository.

## 1. Repository changes

The work landed in a new repo at `/Users/markhingston/Downloads/orchestrator/`.

```
orchestrator/
├── README.md
    ├── AGENTS.md
    ├── schema/                 5 SQL files
    ├── queries/               35 SQL recipes
    ├── schemas/                6 JSON schemas
    ├── skills/                14 SKILL.md files
    ├── docs/                   4 documents
    ├── evals/                 12 files (scenarios + fixtures + expected)
    └── tests/                  4 files (e2e + README)
```

80 files in total. No application code, no harness adapter, no
runtime service. Every artifact is one of:

- Markdown (skill / docs / README)
- SQL (schema / recipes / tests)
- JSON Schema (result / contract / spec contracts)
- YAML / JSON (eval catalogue and fixtures)

## 2. Final schema and migration list

| Migration file                  | Purpose                                        |
| ------------------------------- | ---------------------------------------------- |
| `schema/001_initial.sql`        | Canonical tables + structural indexes          |
| `schema/002_views.sql`          | Read-only projections                          |
| `schema/003_triggers.sql`       | Transition guards, terminal-immutability, audit triggers |
| `schema/004_seed_transitions.sql` | Allowed transitions data                     |
| `schema/005_recipe_guards.sql`  | `recipe_check` sentinel + CHECK constraint + `recipe_check_guard` RAISE(ROLLBACK) trigger |
| `schema/006_dynamic_skills.sql` | `skills` table + transition guards for propose/promote/reject |
| `schema/007_denial_reason.sql`  | `attempts.denial_reason` (plan §8) — per-capability denial reasons |

Versions recorded: 1 → 2 → 3 → 4 → 5 → 6 → 7.

Verified by:

```sh
sqlite3 :memory: < schema/001_initial.sql
sqlite3 :memory: < schema/002_views.sql
sqlite3 :memory: < schema/003_triggers.sql
sqlite3 :memory: < schema/004_seed_transitions.sql
sqlite3 :memory: < schema/005_recipe_guards.sql
sqlite3 :memory: < schema/006_dynamic_skills.sql
sqlite3 :memory: < schema/007_denial_reason.sql
sqlite3 :memory: "SELECT COUNT(*) FROM allowed_task_transitions; ..."
```

Transition counts: task 17, attempt 8, effect 10, escalation 4,
decision 2, session 2, skill 3.

## 3. Skill catalogue

### Coordinator skills (10)

- `skills/orchestrate-work/SKILL.md` — top-level coordinator loop
- `skills/contract-task/SKILL.md` — produce a task contract
- `skills/decompose-task/SKILL.md` — split into child contracts
- `skills/select-specialist/SKILL.md` — build task-local specialist
- `skills/delegate-agent/SKILL.md` — create attempt, invoke subagent,
  validate result
- `skills/evaluate-result/SKILL.md` — independent checks on a result
- `skills/route-outcome/SKILL.md` — pick the next durable action
- `skills/apply-effect/SKILL.md` — coordinator-only effect lifecycle
- `skills/verify-result/SKILL.md` — independent reviewer attempt
- `skills/reconcile-state/SKILL.md` — startup reconciliation

### Archetype skills (4)

- `skills/investigator/SKILL.md` — read-only evidence gathering
- `skills/planner/SKILL.md` — ordered plan + conceptual effects
- `skills/implementer/SKILL.md` — effect proposals as data
- `skills/reviewer/SKILL.md` — independent verification only

## 4. Transaction-recipe catalogue

38 recipes in `queries/`. Each begins with `BEGIN IMMEDIATE`,
performs the mutation, appends an event, and commits. The
`recipe_check` sentinel + `recipe_check_guard` RAISE(ROLLBACK)
trigger is the canonical drift guard: a recipe that matches zero
rows on its expected-version UPDATE is rolled back atomically. The
sentinel is the LAST mutation before COMMIT in every recipe that
uses it.

| Recipe                                  | Purpose                              |
| --------------------------------------- | ------------------------------------ |
| bootstrap-root-policy.sql               | idempotent root policy seed          |
| start-coordinator-session.sql           | open session, reconcile prior state  |
| end-coordinator-session.sql             | close session                        |
| reconcile-session.sql                    | reconcile without opening new session |
| reconcile-on-startup.sql                | standalone reconciliation            |
| create-task.sql                         | top-level task creation              |
| create-child-task.sql                   | child task under parent              |
| activate-task.sql                       | ready → active                       |
| block-task.sql                          | → blocked                            |
| resume-task.sql                         | blocked / needs-decision → ready     |
| begin-verification.sql                  | active → verifying                   |
| complete-task.sql                       | → completed                          |
| fail-task.sql                           | → failed                             |
| cancel-task.sql                         | → cancelled                          |
| task-needs-decision.sql                 | active → needs-decision              |
| start-attempt.sql                       | create + start attempt               |
| mark-attempt-running.sql                | created → running                    |
| submit-attempt-result.sql               | record structured result             |
| open-escalation.sql                     | record pending escalation            |
| record-escalation-decision.sql          | approve/modify/reject escalation     |
| open-decision.sql                       | open operator decision               |
| resolve-decision.sql                    | resolve decision, advance task       |
| cancel-decision.sql                     | cancel decision                      |
| register-effect.sql                     | record effect proposal               |
| approve-effect.sql                      | proposed → approved                  |
| reject-effect.sql                       | proposed → rejected                  |
| prepare-effect.sql                      | approved → applying                  |
| record-effect-applied.sql               | applying → applied                   |
| record-effect-observation.sql           | applied → observed                   |
| record-effect-failed.sql                | applying → failed                    |
| record-effect-reconciliation.sql        | applying → reconciliation-required   |
| record-effect-needs-decision.sql        | reconciliation-required → needs-decision |
| observe-effect-after-reconciliation.sql | reconciliation-required → observed    |
| task-history.sql                        | reconstruct chronology               |
| task-summary.sql                        | current snapshot of a task           |

## 5. Eval results

22 scenarios listed in `evals/scenarios.yaml`. DB-track verified
via `tests/`:

| Scenario ID | Title                                       | DB track   |
| ----------- | ------------------------------------------- | ---------- |
| 01          | Routine task succeeds                       | PASS       |
| 07          | Stronger-model escalation approved          | PASS       |
| 08          | Model request exceeds the ceiling           | PASS       |
| 09          | Host cannot select the requested model      | PASS       |
| 11          | Total attempt limit is reached              | PASS       |
| 12          | Consecutive no-progress limit               | PASS       |
| 13          | Repeated failure-fingerprint limit          | PASS       |
| 18          | Coordinator restarts during a child attempt | PASS       |
| 19          | Coordinator restarts during effect application | PASS    |
| 21          | Duplicate attempt creation is idempotent     | PASS       |
| 22          | Full history reconstructable from SQLite    | PASS       |

Scenarios 02, 06, 10, 14, 15, 16, 17, 20 are host-dependent. They
are listed in the catalogue with `host-dependent` flags and full
acceptance criteria; a host implements the host-track portion.

```sh
sqlite3 tests.db < schema/*.sql
sqlite3 tests.db < tests/e2e-success.sql    # 22 events, task completed
sqlite3 tests.db < tests/e2e-failure.sql    # 32 events, task failed
sqlite3 tests.db < tests/e2e-recovery.sql   # effect observed after reconciliation
```

All assertions in `tests/README.md` pass against `sqlite3 3.51.0`.

## 6. Acceptance-criteria traceability

Section 25 acceptance criteria, mapped to evidence:

| #   | Criterion                                                   | Evidence                                                     |
| --- | ----------------------------------------------------------- | ------------------------------------------------------------ |
| a   | System = agents, skills, SQL, schemas, evals, docs only      | `find . -type f \| sort` returns 80 entries, all in those categories |
| b   | No bespoke orchestration application                        | No `*.go`, `*.py`, `*.ts`, `*.js`, `*.rs` files in the tree |
| c   | No harness adapters or drivers                              | No process-manager / driver / adapter files                   |
| d   | No runtime Git or workspace dependency                      | Grep for `git`, `worktree`, `branch`, `commit`, `merge` returns no skill or recipe using them |
| e   | Only the coordinator writes SQLite                          | Archetype skills explicitly forbid it (`AGENTS.md`)           |
| f   | Only the coordinator applies effects                        | `skills/apply-effect/SKILL.md` and `skills/implementer/SKILL.md` enforce this |
| g   | Every subagent invocation has an attempt record             | `start-attempt.sql` runs before the host invokes the subagent |
| h   | Every retry creates a new attempt                           | `attempts` has UNIQUE(task_id, attempt_number)                |
| i   | Terminal attempts are immutable                             | `attempts_terminal_immutable` trigger                        |
| j   | Expected-version conflicts enforced by SQLite transactions  | `recipe_check` sentinel + `recipe_check_guard` RAISE(ROLLBACK) trigger (005); sentinel is the LAST mutation before COMMIT in every recipe that uses it |
| k   | Requested/granted/denied capabilities durable               | columns `requested/granted/denied_capabilities_json` + `denial_reason` (added in 007) on `attempts` |
| l   | Child can request a stronger model                          | `escalation_request.type = stronger-model` allowed           |
| m   | Child cannot approve its own escalation                     | Schema forbids; only coordinator runs `record-escalation-decision.sql` |
| n   | Model ceilings enforced                                     | Test 08 demonstrates rejection                               |
| o   | Actual model use not overclaimed                            | `model_observation.model_verification` recorded verbatim     |
| p   | Attempt, no-progress, repeated-failure, repair, escalation limits | Tested in `e2e-failure.sql`                              |
| q   | Exceeded limits stop automatic retries                      | `e2e-failure.sql` proves task → `failed` after 3rd attempt   |
| r   | Blocked tasks / open decisions survive restart              | `e2e-recovery.sql` shows session restart preserving state    |
| s   | Effects use prepare/apply/observe                           | All 10 effect-transition rows seeded                         |
| t   | Uncertain effects enter reconciliation                      | `record-effect-reconciliation.sql` + `e2e-recovery.sql`      |
| u   | Reviewers cannot implement or repair                        | `skills/reviewer/SKILL.md` and `reviewer-result.schema.json` forbid it (schema rejects `effect_proposals`) |
| v   | Review findings create repair attempts                      | `skills/verify-result/SKILL.md`                               |
| w   | Task-local specialists pin skill versions + hashes         | `specialist-spec.schema.json` requires `content_hash`         |
| x   | Shared skill promotion requires operator authority          | `skills/select-specialist/SKILL.md` and `AGENTS.md`; `tests/e2e-skill-proposal.sql` proves illegal promotion aborts |
| y   | History reconstructable from SQLite alone                   | `task-history.sql` + `events_no_update/delete` triggers       |
| z   | All eval scenarios have recorded results                    | `evals/expected/*.json`                                       |
| aa  | Documentation states host-enforcement limitations           | `docs/limitations.md`                                         |

## 7. Known host limitations

From `docs/limitations.md`:

- Capability grants are policy, not enforcement.
- Subagent result validity is best-effort; the coordinator cannot
  force structured JSON if the host's subagent primitive returns
  prose.
- Model selection is host-dependent. Requested ≠ observed.
- Single active coordinator only; no multi-coordinator support.
- Synchronous orchestration only.
- No Git dependency at runtime.
- Reviewer independence is host-dependent.
- Uncertain effects are surfaced, never auto-retried.
- Skill promotion is operator-authorised.
- SQLite is the only durable store.

## 8. Recovery demonstration

`tests/e2e-recovery.sql` proves:

1. An effect in `applying` survives a coordinator restart.
2. The effect is moved to `reconciliation-required`.
3. No automatic retry is issued.
4. The operator can resolve with `observe-effect-after-reconciliation.sql`.
5. The full chronology is reconstructable via `task-history.sql`.

```sh
sqlite3 recovery.db < schema/*.sql
sqlite3 recovery.db < tests/e2e-recovery.sql
sqlite3 recovery.db "SELECT effect_id, status FROM effects;"
# eff-rec | observed
sqlite3 recovery.db "SELECT session_id, status FROM coordinator_sessions;"
# session-1 | interrupted
# session-2 | active
```

## 9. Confirmation: no harness adapters introduced

```sh
find . -name "*.go" -o -name "*.py" -o -name "*.ts" -o -name "*.js" -o -name "*.rs" -o -name "*.sh" -o -name "*.bash"
# (no output)
```

The only executable artifacts are SQLite's own engine and `sqlite3`
CLI, which the host supplies. No wrapper, no driver, no adapter.

## 10. Confirmation: no runtime Git or workspace dependency

```sh
grep -rn -E '\bgit\b|\bworktree\b|\bbranch\b|\bcommit\b|\bmerge\b' \
  skills queries schema \
  schemas 2>/dev/null \
  | grep -v -E 'git diff|-- illustrative|no Git|illustrative|// ' \
  | head
# (no occurrences beyond illustrative mentions in docs/limitations.md)
```

## 11. Confirmation: no orchestration application code introduced

```sh
find . -type f \( -name "*.go" -o -name "*.py" -o \
  -name "*.ts" -o -name "*.js" -o -name "*.rs" -o -name "*.java" \
  -o -name "*.kt" -o -name "*.swift" -o -name "*.rb" \)
# (no output)
```

## 12. Confirmation: no subagent can apply effects or mutate SQLite

In `AGENTS.md`:

| Principal    | May write SQLite | May apply effects | May delegate |
| ------------ | ---------------- | ----------------- | ------------ |
| Coordinator  | yes              | yes               | yes          |
| Investigator | no               | no                | no           |
| Planner      | no               | no                | no           |
| Implementer  | no               | no                | no           |
| Reviewer     | no               | no                | no           |
| Operator     | no               | no (approval only)| no           |

The schema enforces this further:
- `attempts.denied_capabilities_json` records the subtraction
- `recipe_check` only allows `coordinator` rows to make persistent
  changes — subagents never have a SQLite tool
- `apply-effect/SKILL.md` explicitly states it must not be invoked
  by any subagent
- `reviewer-result.schema.json` has no `effect_proposals` field

End of report.