---
name: verify-result
archetype: coordinator
purpose: Spawn an independent reviewer attempt and route on its verdict.
binds: queries/start-attempt.sql, queries/submit-attempt-result.sql, queries/complete-task.sql, queries/fail-task.sql
user-invocable: false
---

# verify-result

The coordinator's check on a completed implementer attempt. Creates
a reviewer attempt with a different specialist spec and routes on
the verdict.

## When to use

An implementer attempt succeeded, all `acceptance_evidence` is
`supported`, all effects have reached `observed`, and the task's
`verification_policy.required = true`.

## Inputs

- The implementer attempt row.
- The task contract (especially `verification_policy`).
- The full observed state (file hashes, command outputs, API
  responses).

## Procedure

1. **Compose the reviewer specialist spec.**
   - `archetype = reviewer`.
   - Skills: any verifier skills the operator has authorised.
     Default: none (the reviewer reads the contract and observed
     state directly).
   - `requested_capabilities`:
     `["context.read", "result.submit", "decision.request"]`.
      Notably absent: `effect.propose`, `effect.apply`,
      `agent.delegate`, `task.complete`, `skill.promote`,
      `agent.promote`.
   - `model_policy.initial_class` and `ceiling_class` follow
     the task's policy.
   - `delegation.allowed = false`.

2. **Create the reviewer attempt.**
   - Execute `queries/start-attempt.sql` with the reviewer spec.
   - The reviewer is bound to the same `task_id` but is a new
     attempt with its own id.

3. **Build the reviewer prompt.**
   The reviewer receives:

   - The immutable task contract (from `tasks.contract_json`).
   - The original implementer attempt's `result_json`.
   - The observed post-effect state (file hashes, command
     outputs, ticket ids).
   - The schema for the reviewer result
     (`schemas/reviewer-result.schema.json`).
   - Explicit prohibition: "You are a reviewer. You must not edit
     files, run mutating commands, propose effects, delegate, or
     perform repairs. Return one JSON reviewer result."

4. **Invoke the host-native subagent** for the reviewer (same
   primitive as for the implementer).

5. **Validate the response.**
   - Validate against `schemas/reviewer-result.schema.json`.
   - The schema forbids `effect_proposals` on a reviewer result.

6. **Persist the result.**
   - Execute `queries/submit-attempt-result.sql` with the
     `outcome` derived from the verdict:
     - `pass` → `succeeded`,
     - `fail` → `failed`,
     - `unverifiable` → `needs-decision`,
     - `needs-decision` → `needs-decision`.

7. **Route on the verdict.**
   - `pass`: complete the task via `queries/complete-task.sql`.
   - `fail`: create a repair attempt. Do not let the reviewer
     perform the repair.
   - `unverifiable`: open a `decisions` row asking the operator.
   - `needs-decision`: open a `decisions` row with the
     reviewer's question.

## Output

- One reviewer attempt row in a terminal status.
- A `decisions` row if the verdict is `unverifiable` or
  `needs-decision`.
- A repair attempt row if the verdict is `fail`.

## Exit conditions

- The task completes (verdict `pass`).
- A repair attempt is started (verdict `fail`).
- An operator decision is required (verdict `unverifiable` or
  `needs-decision`).

## What this skill must not do

- It must not let the reviewer perform the repair. A failed
  review creates a *new* implementer attempt.
- It must not allow the reviewer to apply effects.
- It must not allow the reviewer to delegate.
- It must not consider a `pass` valid without independent
  evidence. A reviewer that just repeats the implementer's
  claims is failing the review, not passing it.
- It must not retry on `unverifiable`. The operator decides.