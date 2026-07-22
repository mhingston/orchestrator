---
name: select-specialist
archetype: coordinator
purpose: Build the task-local specialist specification the subagent will run under.
binds: queries/start-attempt.sql (consumed via the attempt row)
user-invocable: false
---

# select-specialist

The coordinator composes a *task-local* specialist for the next
attempt. The specialist is not a persistent role; it is the
combination of an archetype, selected skills, the task contract, and
the bounded policy the attempt will run under.

## When to use

A leaf task is about to receive its next attempt. The coordinator
has chosen an archetype (e.g. `implementer`) and now needs to pick
skills and policy.

## Inputs

- Task contract (id + JSON).
- Chosen archetype.
- Strategy from `route-outcome` (e.g. retry with stronger model,
  retry with different specialist, repair attempt).

## Procedure

1. **Confirm the archetype.**
   - `investigator` for read-only evidence-gathering,
   - `planner` for ordered approach + risk identification,
   - `implementer` for producing an effect proposal,
   - `reviewer` for independent verification.
   - Or a **dynamic agent**: a promoted row in the `agents` table.
     Resolve it by `name`, `version`, and `content_hash`; require
     `status = 'promoted'` — selection fails on a proposed,
     rejected, missing, or hash-drifting agent. Set the spec's
     `archetype` to the agent's `base_archetype` and pin the
     reference in the spec's `agent` field. The base archetype
     drives the capability subtractions below.

2. **Select skills.**
   - Skills are referenced by `name`, `version`, and `content_hash`.
   - The version and hash pin the skill exactly. The hash is computed
     by the host over the canonical content of the skill file.
   - Skills listed in the specialist spec are *task-local* until
     explicitly promoted. Promotion is operator-authorised.

3. **Compute requested capabilities.**
   - Start from the task's `permitted_capabilities`.
   - Subtract any capability the archetype must never hold:
     - investigator: `effect.propose`
     - planner: `effect.apply`
     - implementer: same as planner (cannot apply)
     - reviewer: `effect.propose`, `effect.apply`, `agent.delegate`,
       `task.complete`, `skill.promote`, `agent.promote`

4. **Set the model policy.**
   - `initial_class`: the model class the *first* attempt under
     this specialist will request.
   - `ceiling_class`: the strongest model class the specialist
     may request. Must be ≤ task ceiling and ≤ root ceiling.

5. **Set `delegation.allowed` to `false`.**
   - This is a hard invariant: specialists cannot nest.

6. **Pin the task id and version.**
   - The specialist is bound to a specific `task_id` and the task's
     current `task_version`. The host's `start-attempt.sql` will
     fail atomically if the version has drifted.

7. **Compute the specialist spec hash.**
   - sha256 over the canonicalised specialist spec JSON.
   - Persist both the JSON and the hash on the attempt row.

8. **Hand off to `delegate-agent`.**
   - The specialist spec is consumed by `delegate-agent` to build
     the child prompt.

## Output

A `SpecialistSpec` document conforming to
`schemas/specialist-spec.schema.json`. Its hash is recorded on the
attempt.

## Exit conditions

- The specialist spec is validated against the schema.
- The requested capabilities, model class, and task version are
  persisted on the new attempt row.

## What this skill must not do

- It must not include `agent.delegate = true`. Specialists cannot
  nest.
- It must not request `effect.apply`, `task.complete`,
  `skill.promote`, or `agent.promote` for any specialist.
- It must not promote a task-local skill. Promotion is a separate
  workflow owned by the operator.
- It must not reference a dynamic agent that is not `promoted`,
  nor one whose `content_hash` does not match the promoted row.
- It must not exceed the task ceiling or the root ceiling.
- It must not silently pin a skill or agent without a content_hash.