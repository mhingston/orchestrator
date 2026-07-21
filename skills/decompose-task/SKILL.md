---
name: decompose-task
archetype: coordinator
purpose: Split a parent task into narrower child contracts when the parent warrants it.
binds: queries/create-child-task.sql
user-invocable: false
---

# decompose-task

Some tasks are best executed as a small DAG of narrower tasks. This
skill decides whether to decompose, drafts the children, and persists
them.

## When to use

A contract has just been persisted, or the coordinator is resuming a
parent task that should have been decomposed earlier. The skill is
pure policy — it does not write SQL itself; it invokes the
`queries/create-child-task.sql` recipe.

## Inputs

- Parent task contract (id + JSON).
- Operator request (recalled for context).

## When *not* to use

- The task is trivial enough to fit in a single implementer attempt.
- The task has already failed and is being repaired — decomposition
  is for forward planning, not for triage of a stuck task.

## Procedure

1. **Decide whether decomposition is warranted.**
   Decompose when:

   - investigation is needed before implementation,
   - implementation and verification should be independent tasks,
   - the parent's risk warrants a separate reviewer task,
   - the parent's acceptance criteria span multiple subsystems that
     have different specialists.

   Do **not** decompose when:

   - the parent is a read-only investigation,
   - the parent has a single acceptance criterion that one specialist
     can verify,
   - the operator explicitly asked for a single end-to-end attempt,
   - the parent already has child tasks persisted (decomposition is
     not recursive by default).

2. **Draft the child contracts.**
   Each child must:

   - inherit the parent's objective (its own objective must support
     the parent's),
   - have `permitted_capabilities` ⊆ parent's `permitted_capabilities`,
   - have `model_policy.ceiling_class` ≤ parent's ceiling,
   - have a `retry_policy` whose budget does not exceed the parent's
     remaining budget,
   - not introduce destructive authority that the parent lacks.

   Document this narrowing in each child contract's
   `inherited_from` field if the schema supports it.

3. **Order the children.**
   Use the parent's contract or operator input to derive the
   dependency order. A child may declare a `blocks` relationship on
   another child; the coordinator will respect that by reading
   children in topological order before activating any of them.

4. **Persist the children.**
   For each child, execute `queries/create-child-task.sql`.

5. **Update the parent's status.**
   The parent stays in `ready` until all blocking children are
   `completed`. The coordinator's `route-outcome` skill checks this
   on each child completion.

## Output

- Zero or more child task rows.
- For each child, an `events.task.created` row.

## Exit conditions

- All children persisted, parent unchanged.
- Decomposition aborted because no decomposition was warranted —
  return early.

## What this skill must not do

- It must not create child tasks that violate parent narrowing.
- It must not create implementation authority from a read-only
  parent.
- It must not skip ordering — the coordinator depends on the
  ordering this skill records.
- It must not mutate the parent's `objective`, `contract_json`, or
  `contract_hash`. The schema forbids it; the trigger would reject
  it even if attempted.