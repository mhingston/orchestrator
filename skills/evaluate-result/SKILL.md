---
name: evaluate-result
archetype: coordinator
purpose: Independent pass over a subagent result before the coordinator routes on it.
binds: queries/submit-attempt-result.sql, queries/task-summary.sql
user-invocable: false
---

# evaluate-result

After `delegate-agent` has produced a structured result, the
coordinator runs this skill to confirm the result is *trustable*
before acting on it. This is in addition to the schema validation
`delegate-agent` already performed.

## When to use

A subagent result has just been persisted on an attempt and the
coordinator is about to route on it.

## Inputs

- The validated `result_json` from the attempt row.
- The attempt row itself.
- The task contract.

## Checks

For each item below, *fail* the check by setting a structured
finding that the coordinator will surface.

### 1. Schema validity

- Already enforced by `delegate-agent`. If it slips through, the
  result is malformed.

### 2. Identity binding

- `task_id` matches `attempts.task_id`.
- `attempt_id` matches the persisted attempt id.
- Any escalation_request refers to the same `attempt_id`.
- Any effect_proposal refers to a `target` that exists in the
  current filesystem if and only if `effect_type = file-change`
  with `preconditions[].kind = sha256`.

### 3. Evidence quality

- Each `acceptance_evidence` item has a `status` and a non-empty
  `evidence` string.
- A `succeeded` outcome must include at least one
  `acceptance_evidence` with `status = supported`.
- A `failed` outcome must include a non-null `failure` block.

### 4. Unsupported claims

- If the result asserts the child has edited a file, but no
  effect_proposal exists with `effect_type = file-change` for that
  file, the claim is unsupported. Record `failure_code =
  effect-attempted` (or augment the failure block).
- If the result asserts delegation happened, no other subagent
  record exists. Record `failure_code = delegation-attempted`.

### 5. Effect proposal validity

- Every effect_proposal validates against
  `schemas/effect-proposal.schema.json`.
- `risk` is one of the allowed values.
- `requires_operator_approval` is `true` for any proposal whose
  `risk` is `destructive` or `irreversible`, or whose
  `effect_type` is `message-send` or `api-mutation` against
  external systems.

### 6. Progress classification

- `progress.classification` is one of the allowed values.
- `succeeded` requires `meaningful-progress` or
  `partial-progress` (a `succeeded` with `no-progress` is suspect).
- `failed` with `regression` is a strong signal to stop auto-retries.

### 7. Escalation justification

- If the result includes an `escalation_request`, the `justification`
  must reference concrete evidence from the result or attempt.
- An escalation that exceeds the task ceiling is rejected by the
  coordinator's `route-outcome`, but here we just record the
  finding.

### 8. Confidence calibration

- If `confidence < 0.4`, the result is flagged for human review
  even on `succeeded`.
- If `confidence > 0.95` but progress is `no-progress`, the
  result is flagged.

### 9. Model observation

- The result's `model_observation.model_verification` is recorded
  verbatim on the attempt.
- `requested-only` is recorded as such. The coordinator does not
  re-label it.

## Output

A pass/fail decision plus a list of findings. Failures are recorded
on the attempt row in `failure_code` / `failure_fingerprint`. The
result is then routed by `route-outcome`.

## Exit conditions

- All checks pass — the coordinator proceeds to `route-outcome`.
- Any check fails — the result is treated as a failed attempt
  with the most informative `failure_code` set.

## What this skill must not do

- It must not silently reinterpret a malformed result as success.
- It must not invent evidence that the child did not provide.
- It must not bypass `delegation-agent`'s schema validation —
  this skill *adds* checks on top, it does not replace them.
- It must not allow a subagent to claim a stronger model was used
  than the host actually reported.