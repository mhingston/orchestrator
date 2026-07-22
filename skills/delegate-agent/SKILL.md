---
name: delegate-agent
archetype: coordinator
purpose: Create the attempt, invoke the host-native subagent, validate the result, and persist it.
binds: queries/start-attempt.sql, queries/submit-attempt-result.sql
user-invocable: false
---

# delegate-agent

The coordinator's bridge to the host-native subagent primitive.
This skill composes `select-specialist` and `evaluate-result` and is
the only place the coordinator invokes a subagent.

## When to use

A leaf task has a strategy and a specialist. The coordinator is
ready to call a subagent.

## Inputs

- Task contract (id + JSON).
- Specialist spec (from `select-specialist`).
- Strategy hint (from `route-outcome`).
- Coordinator session id.

## Procedure

1. **Create the attempt.**
   - Execute `queries/start-attempt.sql` with the specialist spec,
     the requested capabilities, the requested model class, and a
     fresh `idempotency_key`.
   - The recipe computes the granted capability intersection and
     writes the attempt row.
   - Read `attempt_capability_delta` to confirm what was granted
     and what was denied. If `denied` is non-empty, surface it to
     the operator; the coordinator will not silently invoke the
     subagent with reduced capabilities.

2. **Build the child prompt.**
   The child prompt must contain:

   - `task_id`, `attempt_id`, the resolved `specialist_spec_hash`.
   - The task contract (verbatim, from `tasks.contract_json`).
   - The specialist spec (verbatim, from
     `attempts.specialist_spec_json`).
   - The agent template:
     - for a built-in archetype, the matching `agents/<name>.md`
       content (identity, system prompt, prohibitions, output
       contract);
     - for a spec that pins `agent` (a dynamic agent), the promoted
       row's `content` from the `agents` table, read by
       `name`/`version`/`content_hash` at delegation time. Re-read
       and re-verify the hash on every delegation; a row that is
       not `promoted` or whose hash drifts fails the delegation —
       record `failure_code = invalid-specialist` on the attempt
       instead of invoking.
   - The granted capability set, as a positive list.
   - Explicit prohibitions:
     - "You may not edit files, run mutating commands, call mutating
       APIs, send messages, create or update tickets, apply patches,
       mark tasks complete, approve escalations, or promote skills.
       You may only propose effects as structured data."
     - "You may not create a sub-subagent. The `agent.delegate`
       capability is not in your granted set; do not attempt it."
     - "If you need something you cannot do, return a structured
       `escalation_request`."
     - "Return one JSON result conforming to
       `schemas/attempt-result.schema.json`."
   - The schema URL or path, so the child can self-validate.

3. **Invoke the host-native subagent.**
   - Use the host's primitive. Do not wrap it in an adapter.
   - If the host is unavailable, mark the attempt `interrupted`
     (the next startup will reconcile) and stop. Do not retry
     automatically — the operator decides.

4. **Validate the response.**
   - Validate against `schemas/attempt-result.schema.json`.
   - Validate the `task_id` and `attempt_id` match the bound
     attempt.
   - Validate the escalation_request, if present, against
     `schemas/escalation-request.schema.json`.
   - Validate any effect_proposals against
     `schemas/effect-proposal.schema.json`.
   - Reject free-form prose. A response that is not valid JSON
     becomes `failure_code = invalid-result`.

5. **Inspect the capability delta after invocation.**
   - If the child attempted any capability it was not granted
     (e.g. by suggesting a file edit in `artifacts`), record this
     as `failure_code = capability-misuse`.
   - If the child attempted to delegate (`agent.delegate`), record
     `failure_code = delegation-attempted`.
   - If the child claimed to have applied an effect, record
     `failure_code = effect-attempted`.

6. **Inspect the model observation.**
   - The result's `model_observation.model_verification` is the
     authoritative answer. Persist it on the attempt row.
   - If `model_verification = unsupported-by-host`, the requested
     model class was not honoured. The coordinator treats this as
     a soft failure — the result is still valid if its content is
     valid.

7. **Persist the result.**
   - Execute `queries/submit-attempt-result.sql` with the outcome,
     progress classification, failure code (if any), and the
     validated `result_json`.

8. **Return control to the coordinator.**
   - The coordinator invokes `evaluate-result` for an independent
     pass, then `route-outcome` for the next decision.

## Output

- One `attempts` row in a terminal status.
- One or more `escalations` rows (if the child escalated).
- Zero or more `effects` rows in `proposed` status.
- An audit event trail.

## Exit conditions

- The result is persisted and the next coordinator step can read it.
- The child returned invalid output — handled as a failed attempt
  with `failure_code = invalid-result`.

## What this skill must not do

- It must not invoke a subagent without a persisted attempt row.
- It must not build a prompt from an un-promoted or hash-drifting
  dynamic agent — re-verify `status` and `content_hash` on every
  delegation.
- It must not reinterpret free-form text as success.
- It must not silently accept a child that exceeded its granted
  capabilities — this is recorded as `capability-misuse`.
- It must not bypass schema validation.
- It must not claim a stronger model was used when the host
  reported `requested-only` or `unknown`.