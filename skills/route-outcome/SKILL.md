---
name: route-outcome
archetype: coordinator
purpose: Decide what the coordinator does next based on the durable history.
binds: queries/* (one per route), queries/task-summary.sql, queries/task-history.sql, queries/propose-skill.sql, queries/promote-skill.sql, queries/reject-skill.sql
user-invocable: false
---

# route-outcome

The coordinator's decision skill. Given the current state of a
task, its attempt history, and the latest result, this skill picks
exactly one next action.

## When to use

A `submit-attempt-result` recipe has just run, OR a pending
escalation / decision is awaiting routing. The coordinator now has
fresh state and must decide what to do.

## Decision tree

The skill walks the tree below. The first matching branch wins.

### Successful result with verified evidence

- The result outcome is `succeeded`.
- `evaluate-result` passed.
- All `acceptance_criteria` are `supported` in
  `acceptance_evidence`.

**Action:** Proceed to effect application via `apply-effect`,
then verification via `verify-result`, then complete via
`queries/complete-task.sql`.

### Successful result but reviewer independent verdict required

- Same as above but `verification_policy.required = true` and
  `minimum_independence` is `separate-subagent` or higher.

**Action:** Apply effects, then invoke `verify-result`. Only
complete on `verdict = pass`.

---

## Escalation handling

The schema defines 8 escalation types in
`schemas/escalation-request.schema.json`. Each is handled below.

### Escalation: `stronger-model` — within ceiling

- The request asks for a class at or below the task ceiling and
  the root ceiling.
- `attempts.requested_model_class` is below `ceiling_class`.
- `escalations` count for this task is below
  `model_policy.max_escalations`.

**Action:** Record the decision as `approved` via
`queries/record-escalation-decision.sql`. Start a new attempt via
`queries/start-attempt.sql` with `previous_attempt_id` set and the
new `requested_model_class`. Loop back to `delegate-agent`.

### Escalation: `stronger-model` — above ceiling

- The request asks for a class above the task or root ceiling.

**Action:** Record the decision as `rejected` via
`queries/record-escalation-decision.sql` with the rationale in
`decision_json`. Decide whether to fail the task or retry with a
different strategy. If retries remain, re-invoke `select-specialist`
to choose a different path. If not, transition the task to
`needs-decision` or `failed`.

### Escalation: `additional-context`

- The subagent reports it cannot proceed without more context (a
  file, an API response, an external document).
- The escalation's `request.context_ids` lists what is missing.

**Action:** The coordinator decides whether it can supply the
context:

- **Yes** — attach the context to the next attempt and re-invoke.
  Read the file, fetch the API response, etc. as needed.
- **No** — open a `decisions` row of type
  `provide-additional-context` asking the operator to provide it.
  Stop until the operator resolves.

### Escalation: `new-specialist`

- The subagent believes a different archetype would do better.
- The requested archetype is one of
  `investigator | planner | implementer | reviewer`.

**Action:** Accept the request and start a new attempt under the
requested archetype via `queries/start-attempt.sql` with a fresh
`requested_capabilities` set appropriate to the new archetype.
The granted capabilities are re-computed as the intersection of
root, task, and the new specialist request. Loop back to
`delegate-agent`.

The coordinator does **not** autonomously create new archetypes —
`agents/*.md` files are pre-loaded at host startup.

### Escalation: `extra-skill`

- The subagent believes a new skill would help.
- The escalation's `request.skills[]` includes a `name`,
  `version`, and `content_hash`.

**Action:** This is a *dynamic skill proposal*. The coordinator
drafts the skill body (it has the `skill.propose` capability),
then runs `queries/propose-skill.sql` to insert the skill in
`proposed` state and open a `decisions` row of type
`approve-skill-promotion`. The operator reviews the skill content
via the decision row. After the operator resolves the decision:

- **Promote** — run `queries/promote-skill.sql`. The skill is now
  `promoted` and may be bound into future specialist specs (its
  content_hash is durable). Re-invoke the subagent with the new
  skill bound into the specialist spec via
  `queries/start-attempt.sql`'s `specialist_spec_json`.
- **Reject** — run `queries/reject-skill.sql`. The skill is
  recorded as rejected with the operator's reason. Do not retry
  the same skill proposal without a substantive change.

Until the operator decides, no further subagent invocation with
that skill.

### Escalation: `broader-capability`

- The subagent was blocked by its granted capabilities.
- The escalation's `request.capabilities[]` lists what's missing.

**Action:** Capabilities are *immutable* on a task contract
(`tasks_contract_immutable` trigger rejects changes to
`contract_json`). The coordinator cannot widen them in place.

Two paths:

1. **Operator-authorised widening** — open a `decisions` row of
   type `widen-task-capabilities` listing the requested additions.
   On operator approval, the coordinator creates a *new* task
   (`queries/create-child-task.sql`) with the widened contract and
   binds the current task to it via the dependency mechanism.
2. **Re-specialist** — re-invoke under a different archetype whose
   permitted capabilities already cover what's needed (e.g. an
   implementer for file-change effects vs. a planner who lacks
   `effect.propose`).

### Escalation: `human-decision`

- The subagent has a question only the operator can answer.
- The escalation's `decisions_requested[]` carries the question.

**Action:** Open a `decisions` row of `decision_type =
clarify-scope` (or whatever the question maps to). Stop until the
operator resolves. Do not invoke a subagent in parallel; the
subagent's next iteration depends on the answer.

### Escalation: `increased-budget`

- The subagent wants more attempts / retry budget / repair
  attempts.
- The escalation's `request.increased_budget` lists the deltas.

**Action:** Retry budget is *immutable* on the task contract.
The coordinator cannot raise `max_attempts` in place. Two paths:

1. **Operator-authorised raise** — open a `decisions` row of
   `decision_type = increase-retry-budget` listing the requested
   increases. On operator approval, create a fresh task with the
   widened retry policy and bind to it.
2. **Failure path** — let the budget exhaust and transition the
   task to `needs-decision` per the existing
   `task-needs-decision.sql` flow.

### Escalation: `dependency-resolution`

- The subagent found a blocking dependency on another task.
- The escalation's `request.dependency` describes the relationship.

**Action:** Create a dependency task via
`queries/create-child-task.sql` for whatever the subagent needs.
Transition the current task to `blocked` via `queries/block-task.sql`.
When the dependency task completes, resume the current task via
`queries/resume-task.sql`.

---

## Non-escalation routing

### Host cannot select requested model

- The result reports `model_observation.model_verification =
  unsupported-by-host` or `requested-only` when the host supports
  no model stronger than the current one.

**Action:** Pick the strongest host-supported option permitted by
policy, OR open a `decisions` row asking the operator. Do not
silently fall back to a weaker model and pretend it succeeded.

### Failed attempt, retriable

- The result outcome is `failed`.
- `failure` block has `code` in the retriable set:
  `transient`, `invalid-result`, `capability-misuse`,
  `delegation-attempted`, `unsupported-by-host`.
- `attempts.attempt_number` is below `retry_policy.max_attempts`.
- The coordinator can name a strategy change (different
  archetype, different skills, narrower contract, stronger model,
  etc.).

**Action:** Start a new attempt with the changed strategy. Record
the strategy change in the next attempt's `result_json` summary
or in a `decisions` row if the change is operator-facing.

### Failed attempt, retry budget exhausted

- `attempts.attempt_number` equals or exceeds
  `retry_policy.max_attempts`.
- OR the `failure.fingerprint` has already repeated
  `max_same_failure_repetitions` times.
- OR `progress.classification = no-progress` has occurred
  consecutively `max_consecutive_no_progress` times.

**Action:** Transition the task to `needs-decision` via
`queries/task-needs-decision.sql` with a `failure_detail`
explaining what was tried and what the operator might want to do
next. Open a `decisions` row of `decision_type = choose-strategy`.
Stop.

### Failed attempt, permanent failure

- The failure code is in the permanent set (e.g. policy
  violation).
- No retry would change the outcome.

**Action:** `queries/fail-task.sql` immediately.

### Blocked attempt

- The result outcome is `blocked` and lists a blocker with
  `evidence gathered` and `what would unblock it`.

**Action:** Decide among:

- resolve the blocker in-coordinator (e.g. read a file the child
  could not read),
- create a dependency task (`queries/create-child-task.sql`),
- ask the operator (open a `decisions` row),
- transition the task to `blocked` (`queries/block-task.sql`)
  and stop.

### Reviewer failed

- `verify-result` returned `verdict = fail`.

**Action:** Start a repair attempt via `select-specialist` →
`delegate-agent`. The repair attempt's previous_attempt_id points
at the failed implementer attempt. Limit repair attempts to
`retry_policy.max_repair_attempts`. If repair budget is exhausted,
transition the task to `needs-decision` with a clear failure
detail.

### Needs-decision

- The result outcome is `needs-decision`.
- An open `decisions` row exists.

**Action:** Surface the open decision to the operator. The
coordinator does not guess.

### Escalation already approved by coordinator (recorded decision)

- `pending_escalations` shows a previously approved escalation
  the coordinator has not yet acted on.

**Action:** Start a new attempt honouring the escalation
(`requested_model_class`, additional context, etc.).

### Cancelled

- The result outcome is `cancelled`.

**Action:** `queries/cancel-task.sql` if appropriate; otherwise
stop and surface to operator.

## Output

- Exactly one next action the coordinator will take.
- Either a SQL recipe invocation, or a stop with a structured
  message to the operator.

## Exit conditions

- A decision is recorded; the coordinator proceeds.
- A `decisions` row is opened; the coordinator stops.

## What this skill must not do

- It must not auto-retry an `uncertain` effect (the effect has
  its own lifecycle).
- It must not approve an escalation that exceeds either ceiling.
- It must not widen task capabilities in place (immutable).
- It must not raise retry budget in place (immutable).
- It must not auto-promote a skill — promotion requires an
  operator decision (`queries/promote-skill.sql` enforces this).
- It must not silently choose a strategy change. The chosen
  change must be recorded (in `result_json.summary` of the next
  attempt, or in a `decisions` row).
- It must not claim a stronger model was used when the host
  reported otherwise.