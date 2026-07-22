---
name: contract-task
archetype: coordinator
purpose: Produce a complete task contract from operator input. The contract is the durable spec the coordinator and subagents agree to.
binds: queries/create-task.sql
user-invocable: false
---

# contract-task

The coordinator uses this skill once per top-level task. The skill's
output is a JSON document that conforms to
`schemas/task-contract.schema.json`. The coordinator persists it via
`queries/create-task.sql`.

## When to use

The operator has asked for something. Before persisting a task, the
coordinator must produce a contract that defines what "done" means.

## Inputs

- Operator request (string or already-structured dict).
- (Optional) parent contract, when this task is a child of an
  existing one.

## Procedure

1. **Extract the objective.**
   - One sentence. If the operator gave several sentences, condense
     to the canonical goal.

2. **List acceptance criteria.**
   - Concrete, falsifiable statements. Every criterion should map
     to evidence the reviewer can check.
   - If the operator didn't list any, surface this and ask before
     persisting a contract.

3. **List non-goals.**
   - Things explicitly out of scope. This protects against scope
     creep during long task lifetimes.

4. **List constraints.**
   - Hard limits: time budgets, technology restrictions, dependency
     floors, secrecy levels, etc.

5. **List evidence required.**
   - What the reviewer must produce. A summary alone is rarely
     sufficient; require verification evidence.

6. **Set the capability policy.**
   - `permitted_capabilities` is a subset of the root policy's
     capabilities. Default for an ordinary implementer task is:
     ```
     ["context.read", "effect.propose", "result.submit",
      "decision.request", "model.escalation.request"]
     ```
   - Reviewer tasks drop `effect.propose` and `decision.request`.
   - Read-only investigation tasks drop everything except
     `context.read`, `result.submit`, and the escalation requests.

7. **Set the model policy.**
   - `initial_class` is the cheapest class that can plausibly do
     the work.
   - `ceiling_class` is the strongest class the operator has
     authorised. Must not exceed the root policy's `model_ceiling`.
   - `max_escalations` is the number of model upgrades the
     coordinator may approve without operator re-consent. Default 2.

8. **Set the retry policy.**
   - `max_attempts` total attempts before failing the task. Default 4.
   - `max_consecutive_no_progress` is the run of attempts with
     `progress.classification = no-progress` before failing. Default 2.
   - `max_same_failure_repetitions` is the count of attempts sharing
     the same `failure_fingerprint` before failing. Default 2.
   - `max_repair_attempts` is the number of review-driven repair
     attempts before failing. Default 2.

9. **Set the verification policy.**
   - `required` is `true` for any task that mutates external state
     or produces an artifact the operator will use.
   - `minimum_independence` defaults to `separate-subagent` for
     implementer tasks, `external-verifier` for tasks whose outcome
     materially affects users.

10. **Set the effect policy.**
    - `effects_allowed` defaults to `true` for implementer tasks.
    - `operator_approval_required_for` defaults to
      `["destructive", "irreversible", "external-message",
      "financial"]`. Adjust per task as needed.

11. **Set completion authority.**
    - Always `"coordinator"` in v1.

12. **Compute the contract hash.**
    - sha256 over the canonicalised contract JSON. The host provides
      the hash function. The hash is persisted as
      `tasks.contract_hash`.

13. **Validate against the schema.**
    - Validate against `schemas/task-contract.schema.json` before
      persisting.

14. **Persist.**
    - Execute `queries/create-task.sql` with the canonicalised JSON
      and hash.

## Output

A new task row in SQLite with:

- `status = 'ready'`
- `version = 1`
- `contract_hash = sha256(canonicalised contract JSON)`
- A `task.created` event in the audit log.

## Exit conditions

- The contract is persisted and the new task_id is returned.
- The host could not bind a required field — surface the
  validation error to the operator and stop.

## What this skill must not do

- It must not write SQLite directly. The recipe does that.
- It must not include forbidden capabilities. `effect.apply`,
  `task.complete`, `agent.delegate`, `skill.promote`, `agent.promote`
  are coordinator capabilities and must never appear in a subagent's
  `permitted_capabilities`.
- It must not allow the task's `model_policy.ceiling_class` to
  exceed the root policy's `model_ceiling`.
- It must not silently drop the operator's non-goals or constraints.

## Failure handling

- If schema validation fails, surface the validator error verbatim
  and stop. Do not attempt to repair the contract silently.
- If `create-task.sql` fails (duplicate `task_id`, FK violation,
  etc.), surface the SQLite error verbatim and stop. Do not retry
  with a different id without operator confirmation — a duplicate id
  is symptomatic of a real bug.