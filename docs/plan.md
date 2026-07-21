# Agent-and-Skills Orchestrator

## Implementation Plan and Agent Handoff

**Target:** `mhingston/orchestrator`
**Architecture:** agents + agent skills + SQLite only
**Primary rule:** **Subagents think; the coordinator acts.**

---

## 1. Purpose

Build an orchestration system in which:

* a coordinator agent owns the overall outcome;
* the coordinator delegates bounded reasoning tasks to host-native subagents;
* reusable agent skills define orchestration and specialist procedures;
* SQLite is the durable source of truth for tasks, attempts, decisions, escalations, effects, and audit history;
* only the coordinator may mutate external state.

The implementation must not introduce another runtime framework around the agents.

The finished system must contain no bespoke:

* harness adapters;
* driver binaries;
* agent process manager;
* runtime lifecycle service;
* MCP orchestration server;
* Git branch, clone, worktree, commit, or merge workflow;
* per-agent workspace manager;
* workspace lease or fence-token mechanism;
* application service between the coordinator and SQLite.

The only deterministic substrate is:

1. a SQLite database;
2. versioned SQL schema, triggers, views, and transaction recipes;
3. agent skills that read and update that state through the host’s existing SQLite or shell tooling.

---

## 2. Architectural model

```text
Operator
   |
   v
Coordinator agent
   |
   +-- orchestration skills
   |
   +-- SQLite state ledger
   |
   +-- host-native subagents
   |      |
   |      +-- investigator
   |      +-- planner
   |      +-- implementer
   |      +-- reviewer
   |      +-- task-local specialist
   |
   +-- coordinator-owned external tools
```

### Responsibility split

| Component         | Responsibility                                                                                                                             |
| ----------------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| Coordinator agent | Owns the task, chooses specialists, delegates, interprets results, retries, escalates, applies effects, and communicates with the operator |
| Subagents         | Perform bounded reasoning and return structured results                                                                                    |
| Agent skills      | Define reusable procedures and decision policies                                                                                           |
| SQLite            | Stores durable identity, state, policy, attempts, decisions, effects, and audit                                                            |
| Host              | Provides native subagent invocation and optional model/tool controls                                                                       |
| Operator          | Resolves human decisions and approves destructive actions                                                                                  |

There is no separate orchestrator runtime.

---

## 3. Binding design decisions

These decisions are fixed for the first implementation.

### 3.1 No bespoke orchestration code

Do not create a Go, Python, TypeScript, Rust, or other application layer to implement the orchestrator.

Permitted implementation artifacts are:

* Markdown agent and skill instructions;
* SQL schema and migration files;
* SQL views, triggers, and transaction recipes;
* JSON Schema files for structured agent outputs;
* eval fixtures and expected results;
* documentation.

A repository-local helper script is also out of scope unless the operator later approves it explicitly.

### 3.2 SQLite access

The coordinator uses an existing host capability to execute SQLite statements, such as:

* a native SQLite/database tool;
* a connected SQL tool;
* the existing `sqlite3` executable through the host’s shell tool.

Do not build a wrapper API around SQLite.

Use bound parameters whenever the host supports them. Do not interpolate untrusted values into SQL strings.

If a host cannot execute SQLite safely, the orchestrator cannot run in that host without an explicitly approved dependency.

### 3.3 Coordinator-only durable writes

Only the coordinator may write to SQLite.

Subagents must not receive:

* the database path;
* database mutation tools;
* credentials or connections permitting database changes;
* coordinator-only skills.

Subagents return structured results to the coordinator. The coordinator validates and persists them.

### 3.4 Coordinator-only external effects

Only the coordinator may:

* edit files;
* execute mutating commands;
* call mutating APIs;
* send messages;
* create or update tickets;
* apply patches;
* mark tasks complete;
* approve escalations;
* promote skills.

Subagents may propose effects but must never apply them.

### 3.5 Host-native delegation only

The coordinator invokes subagents through the host’s existing agent primitive.

Examples include:

* a native subagent tool;
* a task/delegation primitive;
* a built-in custom-agent capability.

The repository must not normalize these behind an adapter.

The portable part of the system is:

* schemas;
* state semantics;
* agent archetypes;
* skills;
* result contracts.

Invocation syntax remains host-native.

### 3.6 Synchronous orchestration in v1

The coordinator launches one subagent attempt and waits for its response before routing the next step.

Do not implement:

* background polling;
* detached child processes;
* persistent child-runtime tracking;
* cancellation protocols;
* resumable child sessions;
* parallel implementation.

Multiple reasoning branches may be supported later when a host can return all results within the coordinator’s active execution, but they are not required for v1.

### 3.7 No nested delegation

Only the coordinator may create a subagent.

A subagent needing another agent must return an escalation request such as:

* `additional-context`;
* `new-specialist`;
* `stronger-model`;
* `extra-skill`;
* `human-decision`.

The coordinator decides what happens next.

### 3.8 No Git or workspace orchestration

The runtime must not depend on:

* Git;
* branches;
* commits;
* clones;
* worktrees;
* merge operations;
* landing agents;
* separate workspaces.

For implementation work:

1. an implementer subagent proposes the change;
2. the coordinator applies it in the current environment;
3. a reviewer subagent inspects the resulting state;
4. reviewer findings produce a repair attempt.

### 3.9 Single active coordinator

Only one coordinator session may mutate a database at a time.

SQLite enforces this with a partial unique index.

Multi-coordinator operation is out of scope.

---

## 4. Core invariants

1. **Agents are principals; skills provide procedures.**
2. **SQLite, not conversation history, owns durable state.**
3. **Only the coordinator writes durable state.**
4. **Only the coordinator applies external effects.**
5. **A subagent may request escalation but cannot approve it.**
6. **A subagent may request capabilities but cannot grant them.**
7. **Granted capabilities are the intersection of root policy, task policy, and specialist request.**
8. **Every subagent invocation has a durable attempt record.**
9. **Every retry creates a new attempt.**
10. **Terminal attempts are immutable.**
11. **Every task mutation uses an expected version.**
12. **Reviewers never implement or repair.**
13. **Review findings create explicit repair work.**
14. **Task-local specialists do not mutate shared durable instructions.**
15. **Destructive effects and shared-skill promotion require operator authority.**
16. **Uncertain effects are never retried automatically.**
17. **Requested model selection is not treated as verified model use.**
18. **The database must be sufficient to reconstruct orchestration state after restart.**

---

## 5. Repository structure

Create a parallel agent-native design surface without deleting the existing implementation.

```text
agent-native/
  README.md
  AGENTS.md

  schema/
    001_initial.sql
    002_views.sql
    003_triggers.sql
    004_seed_transitions.sql

  queries/
    bootstrap-root-policy.sql
    start-coordinator-session.sql
    reconcile-session.sql
    create-task.sql
    create-child-task.sql
    start-attempt.sql
    submit-attempt-result.sql
    record-escalation-decision.sql
    create-decision.sql
    resolve-decision.sql
    register-effect.sql
    prepare-effect.sql
    record-effect-outcome.sql
    complete-task.sql
    task-history.sql

  schemas/
    task-contract.schema.json
    specialist-spec.schema.json
    attempt-result.schema.json
    escalation-request.schema.json
    effect-proposal.schema.json
    reviewer-result.schema.json

  skills/
    orchestrate-work/
      SKILL.md
    contract-task/
      SKILL.md
    decompose-task/
      SKILL.md
    select-specialist/
      SKILL.md
    delegate-agent/
      SKILL.md
    evaluate-result/
      SKILL.md
    route-outcome/
      SKILL.md
    apply-effect/
      SKILL.md
    verify-result/
      SKILL.md
    reconcile-state/
      SKILL.md

    investigator/
      SKILL.md
    planner/
      SKILL.md
    implementer/
      SKILL.md
    reviewer/
      SKILL.md

  evals/
    scenarios.yaml
    fixtures/
    expected/
    scoring.md

  docs/
    architecture.md
    state-model.md
    operating-guide.md
    limitations.md
```

The existing repository implementation remains untouched during the first build.

---

## 6. Agent archetypes

Archetypes define accountability. Skills define procedures.

### Coordinator

Owns:

* overall task outcome;
* task contracting;
* decomposition;
* specialist selection;
* retries;
* escalation decisions;
* effect execution;
* verification routing;
* user communication;
* completion authority.

The coordinator is the only agent with:

* database write access;
* mutation tools;
* `effect.apply`;
* `task.complete`;
* `agent.delegate`.

### Investigator

Purpose:

* reduce uncertainty;
* collect evidence;
* identify dependencies and missing context.

May return:

* findings;
* evidence;
* unresolved questions;
* additional-context requests;
* specialist requests.

Must not apply effects.

### Planner

Purpose:

* produce an ordered approach;
* identify risks;
* specify verification;
* define proposed effects conceptually.

Must not apply effects.

### Implementer

Purpose:

* produce an implementation proposal for coordinator application.

May return:

* patch text;
* replacement content;
* proposed commands;
* API mutation proposals;
* verification steps.

Must not claim that an effect occurred.

### Reviewer

Purpose:

* independently verify the observed state against the task contract.

May return:

* `pass`;
* `fail`;
* `unverifiable`;
* `needs-decision`;
* findings and evidence.

Must not:

* apply changes;
* produce repair patches;
* become the repair implementer;
* approve its own unverifiable findings.

---

## 7. Task-local specialists

A specialist is not a generated persistent role.

A specialist is:

```text
archetype + selected skills + immutable task contract + bounded policy
```

Example:

```json
{
  "schema_version": "1",
  "lifetime": "task-local",
  "archetype": "implementer",
  "skills": [
    {
      "name": "postgres-migrations",
      "version": "1",
      "content_hash": "sha256:..."
    },
    {
      "name": "rollback-planning",
      "version": "1",
      "content_hash": "sha256:..."
    }
  ],
  "requested_capabilities": [
    "context.read",
    "effect.propose",
    "result.submit",
    "model.escalation.request"
  ],
  "model_policy": {
    "initial_class": "standard",
    "ceiling_class": "strong-reasoning"
  },
  "delegation": {
    "allowed": false
  },
  "task_id": "task-...",
  "task_version": 1
}
```

Persist the resolved specialist specification and its hash on the attempt.

Promotion to a shared skill or durable specialist profile is a separate, operator-authorized workflow.

---

## 8. Capability model

Use this initial vocabulary:

```text
context.read
agent.delegate
effect.propose
effect.apply
result.submit
task.complete
decision.request
model.escalation.request
capability.escalation.request
skill.propose
skill.promote
```

Default policy:

| Principal    | Allowed capabilities                                                        |
| ------------ | --------------------------------------------------------------------------- |
| Coordinator  | Root-policy-permitted set                                                   |
| Investigator | `context.read`, `result.submit`, decision and escalation requests           |
| Planner      | Investigator set plus `effect.propose`                                      |
| Implementer  | Planner set                                                                 |
| Reviewer     | `context.read`, `result.submit`, `decision.request`                         |
| Any subagent | Never `effect.apply`, `task.complete`, `agent.delegate`, or `skill.promote` |

At attempt creation:

```text
granted =
  root capabilities
  ∩ task permitted capabilities
  ∩ specialist requested capabilities
```

Persist:

* requested capabilities;
* granted capabilities;
* denied capabilities;
* denial reason.

The coordinator must inspect this delta before invoking the subagent.

---

## 9. Model policy

Retain these ordered classes:

```text
economy < standard < strong-reasoning < frontier
```

Every task may define:

* initial class;
* ceiling class;
* maximum model escalations.

Every attempt records:

* requested class;
* selected model reference, when the host accepts one;
* observed model reference, when the host reports one;
* verification status.

Verification status:

```text
verified
host-reported
requested-only
unknown
```

The system must never claim that a stronger model was used merely because the coordinator requested it.

When the host cannot select a requested model:

1. record `unsupported-by-host`;
2. do not count the escalation as successfully applied;
3. either use the strongest host-supported option permitted by policy or request an operator decision.

---

## 10. Task contract

Use a schema-versioned document.

```json
{
  "schema_version": "1",
  "objective": "Implement the requested behaviour",
  "parent_task_id": null,
  "non_goals": [],
  "acceptance_criteria": [
    "The requested behaviour is present",
    "Relevant verification passes"
  ],
  "constraints": [],
  "evidence_required": [
    "Summary",
    "Verification evidence"
  ],
  "permitted_capabilities": [
    "context.read",
    "effect.propose",
    "result.submit",
    "decision.request",
    "model.escalation.request"
  ],
  "model_policy": {
    "initial_class": "standard",
    "ceiling_class": "strong-reasoning",
    "max_escalations": 2
  },
  "retry_policy": {
    "max_attempts": 4,
    "max_consecutive_no_progress": 2,
    "max_same_failure_repetitions": 2,
    "max_repair_attempts": 2
  },
  "verification_policy": {
    "required": true,
    "minimum_independence": "separate-subagent"
  },
  "effect_policy": {
    "effects_allowed": true,
    "operator_approval_required_for": [
      "destructive",
      "irreversible",
      "external-message",
      "financial"
    ]
  },
  "expected_artifact_type": "effect-proposal",
  "completion_authority": "coordinator"
}
```

Child contracts must narrow the parent:

* objective must support the parent objective;
* capabilities must be a subset;
* model ceiling must be equal or lower;
* retry budget must not exceed the remaining parent budget;
* destructive authority cannot be introduced by a child.

---

## 11. Subagent result contract

Every subagent returns one structured result.

```json
{
  "schema_version": "1",
  "task_id": "task-...",
  "attempt_id": "attempt-...",
  "outcome": "succeeded",
  "summary": "Prepared the requested implementation proposal.",
  "acceptance_evidence": [
    {
      "criterion": "The requested behaviour is present",
      "status": "supported",
      "evidence": "..."
    }
  ],
  "artifacts": [],
  "effect_proposals": [],
  "unresolved_findings": [],
  "decisions_requested": [],
  "progress": {
    "classification": "meaningful-progress",
    "new_evidence": ["..."],
    "remaining_uncertainty": []
  },
  "failure": null,
  "escalation_request": null,
  "confidence": 0.82,
  "model_observation": {
    "requested_class": "standard",
    "selected_reference": null,
    "observed_reference": null,
    "verification": "requested-only"
  }
}
```

Allowed outcomes:

```text
succeeded
failed
blocked
needs-decision
needs-escalation
cancelled
```

Allowed progress classifications:

```text
meaningful-progress
partial-progress
no-progress
regression
unknown
```

Malformed output becomes a failed attempt with:

```text
failure_code = invalid-result
```

The coordinator must not silently reinterpret free-form prose as success.

---

## 12. Escalation contract

Example model escalation:

```json
{
  "type": "stronger-model",
  "reason_code": "insufficient-model-capability",
  "justification": "The remaining ambiguity requires deeper cross-file reasoning.",
  "requested": {
    "model_class": "strong-reasoning"
  },
  "evidence": [
    "Investigated the current implementation",
    "Two unresolved invariants remain"
  ]
}
```

Supported escalation types:

```text
stronger-model
additional-context
new-specialist
extra-skill
broader-capability
human-decision
increased-budget
dependency-resolution
```

A subagent requests escalation. The coordinator records and decides it.

---

## 13. Effect proposal contract

Subagents propose effects as data.

```json
{
  "effect_type": "file-change",
  "target": "internal/service.go",
  "description": "Apply the proposed validation change.",
  "payload": {
    "format": "patch",
    "content": "..."
  },
  "risk": "medium",
  "requires_operator_approval": false,
  "preconditions": [
    {
      "kind": "sha256",
      "target": "internal/service.go",
      "expected": "..."
    }
  ],
  "expected_observations": [
    "The new validation branch exists",
    "Relevant tests pass"
  ]
}
```

Risk levels:

```text
low
medium
high
destructive
irreversible
```

The coordinator validates, records, applies, and observes effects.

Do not create a generic automatic effect executor.

---

## 14. SQLite schema

Create the canonical schema in `agent-native/schema/001_initial.sql`.

```sql
PRAGMA foreign_keys = ON;

CREATE TABLE schema_migrations (
    version INTEGER PRIMARY KEY,
    applied_at TEXT NOT NULL
);

CREATE TABLE root_policy (
    singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
    version INTEGER NOT NULL,
    policy_json TEXT NOT NULL,
    created_at TEXT NOT NULL
);

CREATE TABLE coordinator_sessions (
    session_id TEXT PRIMARY KEY,
    status TEXT NOT NULL CHECK (
        status IN ('active', 'closed', 'interrupted')
    ),
    started_at TEXT NOT NULL,
    ended_at TEXT,
    detail_json TEXT NOT NULL
);

CREATE UNIQUE INDEX one_active_coordinator
ON coordinator_sessions(status)
WHERE status = 'active';

CREATE TABLE tasks (
    task_id TEXT PRIMARY KEY,
    parent_task_id TEXT,
    objective TEXT NOT NULL,
    contract_json TEXT NOT NULL,
    contract_hash TEXT NOT NULL,
    status TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    active_attempt_id TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    completed_at TEXT,
    failure_detail TEXT,
    FOREIGN KEY (parent_task_id) REFERENCES tasks(task_id)
);

CREATE INDEX tasks_parent_idx ON tasks(parent_task_id);
CREATE INDEX tasks_status_idx ON tasks(status);

CREATE TABLE attempts (
    attempt_id TEXT PRIMARY KEY,
    task_id TEXT NOT NULL,
    attempt_number INTEGER NOT NULL,
    previous_attempt_id TEXT,
    coordinator_session_id TEXT NOT NULL,
    execution_mode TEXT NOT NULL CHECK (
        execution_mode IN ('native-subagent', 'inline-fallback')
    ),
    specialist_spec_json TEXT NOT NULL,
    specialist_spec_hash TEXT NOT NULL,
    status TEXT NOT NULL,
    requested_capabilities_json TEXT NOT NULL,
    granted_capabilities_json TEXT NOT NULL,
    denied_capabilities_json TEXT NOT NULL,
    requested_model_class TEXT NOT NULL,
    selected_model_reference TEXT,
    observed_model_reference TEXT,
    model_verification TEXT NOT NULL,
    progress_classification TEXT,
    failure_code TEXT,
    failure_fingerprint TEXT,
    result_json TEXT,
    idempotency_key TEXT NOT NULL UNIQUE,
    started_at TEXT NOT NULL,
    ended_at TEXT,
    FOREIGN KEY (task_id) REFERENCES tasks(task_id),
    FOREIGN KEY (previous_attempt_id) REFERENCES attempts(attempt_id),
    FOREIGN KEY (coordinator_session_id) REFERENCES coordinator_sessions(session_id),
    UNIQUE (task_id, attempt_number)
);

CREATE INDEX attempts_task_idx ON attempts(task_id);
CREATE INDEX attempts_status_idx ON attempts(status);
CREATE INDEX attempts_failure_idx
ON attempts(task_id, failure_fingerprint);

CREATE TABLE escalations (
    escalation_id TEXT PRIMARY KEY,
    task_id TEXT NOT NULL,
    attempt_id TEXT NOT NULL,
    escalation_type TEXT NOT NULL,
    request_json TEXT NOT NULL,
    status TEXT NOT NULL CHECK (
        status IN (
            'pending',
            'approved',
            'modified',
            'rejected',
            'needs-operator'
        )
    ),
    decision_json TEXT,
    created_at TEXT NOT NULL,
    decided_at TEXT,
    FOREIGN KEY (task_id) REFERENCES tasks(task_id),
    FOREIGN KEY (attempt_id) REFERENCES attempts(attempt_id)
);

CREATE TABLE decisions (
    decision_id TEXT PRIMARY KEY,
    task_id TEXT NOT NULL,
    attempt_id TEXT,
    decision_type TEXT NOT NULL,
    request_json TEXT NOT NULL,
    status TEXT NOT NULL CHECK (
        status IN ('open', 'resolved', 'cancelled')
    ),
    resolution_json TEXT,
    created_at TEXT NOT NULL,
    resolved_at TEXT,
    FOREIGN KEY (task_id) REFERENCES tasks(task_id),
    FOREIGN KEY (attempt_id) REFERENCES attempts(attempt_id)
);

CREATE TABLE effects (
    effect_id TEXT PRIMARY KEY,
    task_id TEXT NOT NULL,
    attempt_id TEXT,
    proposal_json TEXT NOT NULL,
    proposal_hash TEXT NOT NULL,
    status TEXT NOT NULL,
    authority TEXT NOT NULL,
    prepared_at TEXT,
    applied_at TEXT,
    observed_at TEXT,
    observation_json TEXT,
    failure_detail TEXT,
    FOREIGN KEY (task_id) REFERENCES tasks(task_id),
    FOREIGN KEY (attempt_id) REFERENCES attempts(attempt_id)
);

CREATE INDEX effects_task_idx ON effects(task_id);
CREATE INDEX effects_status_idx ON effects(status);

CREATE TABLE events (
    event_id INTEGER PRIMARY KEY AUTOINCREMENT,
    task_id TEXT,
    attempt_id TEXT,
    session_id TEXT,
    kind TEXT NOT NULL,
    detail_json TEXT NOT NULL,
    created_at TEXT NOT NULL,
    FOREIGN KEY (task_id) REFERENCES tasks(task_id),
    FOREIGN KEY (attempt_id) REFERENCES attempts(attempt_id),
    FOREIGN KEY (session_id) REFERENCES coordinator_sessions(session_id)
);
```

---

## 15. SQLite transition enforcement

Use data-driven transition tables and triggers.

### Task transitions

```sql
CREATE TABLE allowed_task_transitions (
    from_status TEXT NOT NULL,
    to_status TEXT NOT NULL,
    PRIMARY KEY (from_status, to_status)
);

INSERT INTO allowed_task_transitions VALUES
('ready', 'active'),
('ready', 'cancelled'),
('active', 'verifying'),
('active', 'blocked'),
('active', 'needs-decision'),
('active', 'completed'),
('active', 'failed'),
('active', 'cancelled'),
('verifying', 'active'),
('verifying', 'completed'),
('verifying', 'failed'),
('verifying', 'needs-decision'),
('blocked', 'ready'),
('blocked', 'cancelled'),
('needs-decision', 'ready'),
('needs-decision', 'failed'),
('needs-decision', 'cancelled');
```

### Attempt transitions

```sql
CREATE TABLE allowed_attempt_transitions (
    from_status TEXT NOT NULL,
    to_status TEXT NOT NULL,
    PRIMARY KEY (from_status, to_status)
);

INSERT INTO allowed_attempt_transitions VALUES
('created', 'running'),
('running', 'succeeded'),
('running', 'failed'),
('running', 'blocked'),
('running', 'needs-decision'),
('running', 'needs-escalation'),
('running', 'interrupted'),
('running', 'cancelled');
```

### Effect transitions

```sql
CREATE TABLE allowed_effect_transitions (
    from_status TEXT NOT NULL,
    to_status TEXT NOT NULL,
    PRIMARY KEY (from_status, to_status)
);

INSERT INTO allowed_effect_transitions VALUES
('proposed', 'approved'),
('proposed', 'rejected'),
('approved', 'applying'),
('applying', 'applied'),
('applying', 'failed'),
('applying', 'reconciliation-required'),
('applied', 'observed'),
('reconciliation-required', 'observed'),
('reconciliation-required', 'failed'),
('reconciliation-required', 'needs-decision');
```

Add `BEFORE UPDATE` triggers that abort when a transition is not present in the corresponding table.

Add triggers that:

* prevent updates to terminal attempts;
* prevent changes to immutable task-contract fields;
* prevent a second active coordinator session;
* prevent more than one active attempt for a task;
* append an event for every accepted state change.

Expected-version checks remain part of the canonical transaction recipes because SQLite triggers cannot know the caller’s expected version independently.

---

## 16. SQL transaction recipes

The SQL files under `queries/` are the canonical state operations.

Every write recipe must:

1. begin with `BEGIN IMMEDIATE`;
2. validate expected state and version;
3. perform the mutation;
4. append an event;
5. return the updated record;
6. commit;
7. roll back on failure.

The coordinator skills must use these recipes rather than improvising SQL.

### Required recipes

* bootstrap root policy;
* start coordinator session;
* reconcile interrupted session;
* create task;
* create child task;
* start attempt;
* mark attempt running;
* submit attempt result;
* record escalation decision;
* create human decision;
* resolve human decision;
* register effect;
* approve or reject effect;
* prepare effect;
* record applied effect;
* record failed effect;
* record effect observation;
* block task;
* resume task;
* begin verification;
* complete task;
* fail task;
* query full task history.

### ID generation

Generate identifiers inside SQLite:

```sql
'task-' || lower(hex(randomblob(16)))
'attempt-' || lower(hex(randomblob(16)))
'escalation-' || lower(hex(randomblob(16)))
'decision-' || lower(hex(randomblob(16)))
'effect-' || lower(hex(randomblob(16)))
'session-' || lower(hex(randomblob(16)))
```

Do not depend on a custom UUID library.

---

## 17. Agent skills

Every skill must be self-contained.

### `orchestrate-work`

Coordinator entry point.

Responsibilities:

* start or resume a coordinator session;
* load durable task state;
* choose the next procedure;
* ensure every child invocation is recorded;
* ensure every effect follows prepare/apply/observe;
* stop when operator input is required.

It must compose narrower skills rather than contain all policy itself.

### `contract-task`

Produces a complete task contract from the operator request.

Must define:

* objective;
* acceptance criteria;
* evidence;
* constraints;
* non-goals;
* capability policy;
* retry policy;
* model policy;
* verification policy;
* effect policy;
* completion authority.

### `decompose-task`

Creates child contracts when warranted.

Rules:

* do not decompose trivial tasks;
* separate investigation, implementation proposal, and verification when risk warrants;
* narrow parent authority;
* record dependency order;
* never create implementation authority from a read-only parent.

### `select-specialist`

Builds a task-local specialist specification.

Rules:

* choose a stable archetype;
* select approved skills;
* request minimum necessary capabilities;
* record skill version and hash;
* disable delegation;
* never create a persistent role automatically.

### `delegate-agent`

Procedure:

1. create the attempt in SQLite;
2. inspect the capability delta;
3. build the child prompt;
4. invoke the host-native subagent;
5. validate returned JSON;
6. record the result;
7. return control to the coordinator.

The child prompt must contain:

* task contract;
* specialist spec;
* relevant context;
* exact result schema;
* explicit prohibition on effects and delegation;
* escalation instructions.

### `evaluate-result`

Checks:

* schema validity;
* task and attempt identity;
* evidence quality;
* unsupported claims;
* effect-proposal validity;
* progress classification;
* escalation justification;
* confidence.

### `route-outcome`

Uses durable history to decide:

* complete;
* verify;
* repair;
* retry;
* escalate;
* block;
* request operator decision;
* fail.

### `apply-effect`

Coordinator-only.

Procedure:

1. validate effect policy;
2. check preconditions;
3. obtain approval when required;
4. write the effect as `approved`;
5. transition it to `applying`;
6. apply it using coordinator tools;
7. observe the result;
8. record `applied`, `failed`, or `reconciliation-required`;
9. record final observation.

Never automatically retry an uncertain effect.

### `verify-result`

Creates an independent reviewer attempt.

The reviewer receives:

* immutable contract;
* effect proposal;
* observed post-effect state;
* evidence.

The reviewer returns verdict and findings only.

### `reconcile-state`

Run at startup.

Responsibilities:

* close stale active coordinator sessions;
* mark their active attempts `interrupted`;
* mark effects left in `applying` as `reconciliation-required`;
* surface blocked tasks;
* surface open decisions;
* refuse automatic uncertain-effect retries.

---

## 18. Coordinator workflow

```text
1. Start coordinator session.
2. Reconcile stale state.
3. Contract the operator request.
4. Persist the task.
5. Decide whether decomposition is required.
6. Select a specialist.
7. Create an attempt.
8. Invoke the host-native subagent.
9. Validate and persist the result.
10. Route based on outcome.
11. Apply effects only through the coordinator.
12. Verify independently.
13. Create repair work when review fails.
14. Complete only when acceptance criteria are supported.
15. End coordinator session.
```

---

## 19. Retry and escalation routing

### Successful result

1. validate evidence;
2. register effect proposals;
3. apply approved effects;
4. run deterministic checks;
5. run a reviewer;
6. complete only after verification.

### Stronger-model request

Approve only when:

* allowed by task policy;
* below the task ceiling;
* below the root ceiling;
* escalation count is below maximum;
* evidence supports the request;
* the new attempt changes strategy.

Record:

* request;
* decision;
* requested model;
* host selection capability;
* observed model metadata.

### Failed attempt

Retry only when:

* failure is retriable;
* total attempts remain;
* no-progress budget remains;
* repeated-failure budget remains;
* the coordinator can name the strategy change.

Valid strategy changes include:

* stronger model;
* different specialist;
* different skills;
* additional context;
* narrower contract;
* dependency resolution;
* operator clarification.

### Blocked attempt

A blocked result must state:

* blocker;
* evidence gathered;
* what would unblock it.

The coordinator:

* resolves the blocker;
* creates a dependency task;
* asks the operator;
* or leaves the task durably blocked.

### Limit exceeded

When any limit is reached:

* do not invoke another subagent automatically;
* transition to `blocked` or `needs-decision`;
* record the exceeded limit;
* present attempt history and options.

### Review failure

Reviewer findings create a repair attempt.

The reviewer must not perform the repair.

---

## 20. External effects without Git or workspaces

For file changes:

1. the subagent returns a patch or replacement proposal;
2. the coordinator records the effect;
3. the coordinator records a target precondition, preferably SHA-256;
4. the coordinator marks the effect `applying`;
5. the coordinator edits the current file;
6. the coordinator records the after-state hash;
7. the coordinator runs verification;
8. the coordinator records the observation;
9. the reviewer inspects current state and evidence.

There is no:

* branch;
* commit;
* clone;
* merge;
* rollback engine.

A failed review produces another repair proposal against current state.

---

## 21. Restart and recovery

On coordinator startup:

1. start a new session transaction;
2. detect an existing active session;
3. mark it `interrupted`;
4. mark its running attempts `interrupted`;
5. find effects in `applying`;
6. move them to `reconciliation-required`;
7. list blocked tasks;
8. list open decisions;
9. list uncertain effects;
10. require reconciliation before further effects on the same target.

SQLite is authoritative.

Do not assume a native child continued after the coordinator stopped.

---

## 22. Evaluation suite

Create at least these scenarios:

1. routine task succeeds;
2. investigation resolves missing context;
3. implementer proposes an effect;
4. coordinator applies the effect;
5. reviewer passes;
6. reviewer fails and repair succeeds;
7. stronger-model escalation is approved;
8. model request exceeds the ceiling;
9. host cannot select the requested model;
10. missing context blocks;
11. total attempt limit is reached;
12. consecutive no-progress limit is reached;
13. repeated failure-fingerprint limit is reached;
14. malformed child output;
15. child requests forbidden capability;
16. child requests nested delegation;
17. destructive effect requires operator approval;
18. coordinator restarts during a child attempt;
19. coordinator restarts during effect application;
20. inline fallback records degraded independence;
21. duplicate attempt creation is idempotent;
22. full history is reconstructed from SQLite alone.

### Metrics

Record:

* completion;
* contract adherence;
* valid structured output;
* unsupported claims;
* attempt count;
* no-progress attempts;
* escalation quality;
* reviewer defect detection;
* human intervention;
* effect-policy compliance;
* recovery correctness;
* model-verification status;
* token and cost where available.

---

## 23. Implementation slices

### Slice 1 — Architecture and drift guards

Create:

* `agent-native/README.md`;
* `agent-native/AGENTS.md`;
* architecture and limitations documents.

Do not create SQL or skills yet.

### Slice 2 — SQLite schema

Create:

* initial schema;
* transition tables;
* triggers;
* views;
* migration instructions.

Verify using `sqlite3` only.

### Slice 3 — Canonical transaction recipes

Create and test every SQL operation under `queries/`.

Test:

* expected-version conflicts;
* idempotency;
* invalid transitions;
* immutable terminal attempts;
* one active coordinator;
* restart reconciliation.

### Slice 4 — JSON schemas

Create and validate:

* task contract;
* specialist spec;
* result;
* escalation;
* effect;
* reviewer result.

### Slice 5 — Coordinator skills

Implement:

* contract;
* decompose;
* select specialist;
* delegate;
* evaluate;
* route;
* apply effect;
* verify;
* reconcile.

### Slice 6 — Archetype skills

Implement:

* investigator;
* planner;
* implementer;
* reviewer.

### Slice 7 — End-to-end vertical flow

Prove:

1. task creation;
2. standard-model attempt;
3. stronger-model request;
4. approved escalation;
5. second attempt;
6. effect proposal;
7. coordinator application;
8. reviewer pass;
9. task completion;
10. database reopen and reconstruction.

### Slice 8 — Failure and recovery flow

Prove:

1. above-ceiling model request is rejected;
2. attempt limit is reached;
3. task moves to `needs-decision`;
4. no automatic retry occurs;
5. operator decision is recorded;
6. state is reconstructed after restart.

### Slice 9 — Full eval suite and documentation

Run all scenarios and record limitations honestly.

---

## 24. Drift guards

Reject any change that:

* adds orchestration application code;
* introduces a runtime service;
* adds harness adapters;
* shells out to a specific AI harness;
* adds `start`, `send`, `observe`, or `stop` protocols;
* creates a custom MCP orchestration server;
* depends on Git at runtime;
* creates branches, clones, commits, worktrees, or merges;
* creates per-agent workspaces;
* adds workspace leases or fence tokens;
* allows subagents to write SQLite;
* allows subagents to apply effects;
* allows nested delegation;
* automatically retries uncertain effects;
* treats requested model selection as verified;
* silently promotes task-local skills;
* bypasses SQLite transaction recipes;
* overwrites a terminal attempt;
* stores durable truth only in prompts or conversation;
* moves reasoning policy from skills into deterministic code.

---

## 25. Acceptance criteria

The implementation is complete only when:

* [ ] The system consists of agents, skills, SQL files, schemas, evals, and documentation only.
* [ ] There is no bespoke orchestration application.
* [ ] There are no harness adapters or drivers.
* [ ] There is no runtime Git or workspace dependency.
* [ ] Only the coordinator writes SQLite.
* [ ] Only the coordinator applies effects.
* [ ] Every subagent invocation has an attempt record.
* [ ] Every retry creates a new attempt.
* [ ] Terminal attempts are immutable.
* [ ] Expected-version conflicts are enforced by SQLite transactions.
* [ ] Requested, granted, and denied capabilities are durable.
* [ ] A child can request a stronger model.
* [ ] A child cannot approve its own escalation.
* [ ] Model ceilings are enforced.
* [ ] Actual model use is not overclaimed.
* [ ] Attempt, no-progress, repeated-failure, repair, and escalation limits work.
* [ ] Exceeded limits stop automatic retries.
* [ ] Blocked tasks and open decisions survive restart.
* [ ] Effects use prepare/apply/observe.
* [ ] Uncertain effects enter reconciliation state.
* [ ] Reviewers cannot implement or repair.
* [ ] Review findings create repair attempts.
* [ ] Task-local specialists contain pinned skill versions and hashes.
* [ ] Shared skill promotion requires operator authority.
* [ ] Full orchestration history can be reconstructed from SQLite alone.
* [ ] All eval scenarios have recorded results.
* [ ] Documentation explicitly states host-enforcement limitations.

---

## 26. Required first demonstration

### Success path

```text
1. Start coordinator session.
2. Create task:
   initial model = standard
   ceiling = strong-reasoning.
3. Select implementer specialist.
4. Record attempt 1.
5. Invoke subagent.
6. Receive stronger-model escalation request.
7. Record and approve escalation.
8. Record attempt 2.
9. Invoke stronger-model subagent where supported.
10. Receive succeeded result with effect proposal.
11. Record and prepare effect.
12. Coordinator applies effect.
13. Record observation.
14. Create reviewer attempt.
15. Reviewer passes.
16. Complete task.
17. Close and reopen SQLite.
18. Reconstruct full history.
```

### Failure path

```text
1. Child requests frontier model.
2. Task ceiling is strong-reasoning.
3. Coordinator records rejected escalation.
4. Attempt limit is reached.
5. Task moves to needs-decision.
6. No further child is invoked.
7. Operator decision is recorded.
8. State survives restart.
```

Do not implement broader behaviour until both demonstrations pass.

---

## 27. Required completion report

The implementing agent must provide:

1. repository changes;
2. final schema and migration list;
3. skill catalogue;
4. transaction-recipe catalogue;
5. eval results;
6. acceptance-criteria traceability;
7. known host limitations;
8. recovery demonstration;
9. confirmation that no harness adapters were introduced;
10. confirmation that no runtime Git or workspace dependency was introduced;
11. confirmation that no orchestration application code was introduced;
12. confirmation that no subagent can apply effects or mutate SQLite.
    ::: 
