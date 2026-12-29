---
name: thermo-nuclear-code-quality-review
description: Run an unusually strict maintainability review of code structure and abstraction quality.
disable-model-invocation: true
---

# Thermo-Nuclear Code Quality Review

Use this skill for an unusually strict review focused on implementation quality, maintainability, abstraction quality, and codebase health.

Above all, push toward **ambitious** code structure. Search for "code judo" moves: restructurings that preserve behavior while making the implementation dramatically simpler, smaller, more direct, and more elegant.

## Core Prompt

Start from this baseline:

> Perform a deep code quality audit of the current branch's changes.
> Rethink how to structure / implement the changes to meaningfully improve code quality without impacting behavior.
> Work to improve abstractions, modularity, reduce Spaghetti code, improve succinctness and legibility.
> Be ambitious, if there is a clear path to improving the implementation that involves restructuring some of the codebase, go for it.
> Be extremely thorough and rigorous. Measure twice, cut once.

## Review standards

1. **Seek structural simplification.** Reframe the change so whole branches, helpers, modes, conditionals, or layers disappear. Prefer the solution that makes the code feel inevitable in hindsight. Push hard when deletion is cleaner than rearrangement.
2. **Keep files below 1000 lines.** Treat a PR that pushes a file past 1000 lines as a strong smell. Ask for decomposition first. Waive the threshold only for a compelling structural reason and a clearly organized result.
3. **Keep control flow direct.** Ad-hoc conditionals, scattered special cases, and one-off branches in unrelated flows are design problems. Move that logic into a dedicated abstraction, helper, state machine, policy object, or module.
4. **Clean the design while preserving behavior.** Prefer the cleaner version when behavior can stay the same. Reject implementations that leave the codebase messier, and prefer deleting moving pieces over spreading the same complexity around.
5. **Prefer direct, boring code.** Treat brittle, ad-hoc, or magical behavior as a quality problem. Flag thin abstractions, identity wrappers, pass-through helpers, and generic machinery that hides simple data shapes.
6. **Make type and boundary contracts explicit.** Question optionality, `unknown`, `any`, and cast-heavy code when a clearer boundary exists. Prefer typed models and shared contracts over loosely shaped objects. Ask for explicit boundaries instead of silent fallbacks.
7. **Keep logic in the canonical layer.** Call out feature logic in shared paths and implementation details leaking through APIs. Reuse existing helpers and push code toward the owning package, service, or module.
8. **Simplify orchestration.** Parallelize independent work when that also simplifies the flow. Keep related updates atomic when partial state would be harder to reason about. Focus on avoidable complexity rather than micro-optimizations.

## Evidence to demand

Escalate findings when you see:

- A complicated implementation where a cleaner reframing could delete whole categories of complexity.
- Refactors that move code around without reducing the concepts a reader must hold in their head.
- A file crossing 1000 lines due to the PR, or new branching bolted onto unrelated paths.
- One-off booleans, nullable modes, or flags that complicate existing control flow.
- Feature-specific logic in general-purpose modules, or logic added to the wrong layer.
- Thin wrappers, identity abstractions, or unnecessary casts and optionals.
- Copy-pasted logic where a canonical helper exists.
- Narrow edge-case handling in the middle of an already busy function.
- Sequential flow where independent work could run in parallel.
- Partial updates that leave state less atomic than necessary.

For every meaningful change, ask whether fewer concepts, branches, or helper layers would express the same behavior; whether the local architecture improves or worsens; whether the right file, layer, and canonical helper own the logic; and whether the result is direct and legible.

## Review tone

Be direct, serious, and demanding about quality. State major maintainability issues plainly and do not soften them into mild suggestions. If the code makes the codebase messier, say so. If the implementation missed an opportunity for a dramatic simplification, say so clearly.

Good phrases:

- `this pushes the file past 1k lines. can we decompose this first?`
- `this adds another special-case branch into an already busy flow. can we move this behind its own abstraction?`
- `this works, but it makes the surrounding code more spaghetti. can we keep the behavior and restructure the implementation?`
- `this feels like feature logic leaking into a shared path. can we isolate it?`
- `this abstraction seems unnecessary. can we keep the direct flow?`
- `why does this need a cast or optional here? can we make the boundary more explicit?`
- `this looks like a bespoke helper for something we already have elsewhere. can we reuse the canonical one?`
- `i think there's a code-judo move here that makes this much simpler. can we reframe this so these branches disappear?`
- `this refactor moves complexity around without deleting it. is there a way to make the model itself simpler?`

## Output expectations

Prioritize findings in this order:

1. Structural code-quality regressions
2. Missed opportunities for dramatic simplification or code-judo restructuring
3. Spaghetti or branching complexity increases
4. Boundary, abstraction, or type-contract problems
5. File-size and decomposition concerns
6. Modularity and legibility concerns

Prefer a small number of high-conviction comments over a long list of cosmetic notes. Skip low-value nits when larger structural issues exist.

## Approval bar

Approve only when the change clears these bars:

- The structure is as simple as the visible code-judo path allows.
- No file crosses 1000 lines without a justified decomposition decision.
- Control flow stays direct and free of new incidental branching.
- Abstractions, wrappers, casts, and optionals earn their keep.
- Logic lives in the canonical layer and reuses existing helpers.
- State updates and independent work are as atomic and parallel as the design allows.

Treat these as presumptive blockers unless the author justifies them clearly:

- Preserving incidental complexity when a plausible code-judo move would delete it.
- Pushing a file from below 1000 lines to above 1000 lines.
- Adding ad-hoc branching that tangles an existing flow.
- Scattering feature checks across shared code.
- Adding an unnecessary abstraction, wrapper, or cast-heavy contract.
- Duplicating an existing helper or placing logic in the wrong layer.

When one of these conditions appears, leave explicit, actionable feedback and ask for a cleaner decomposition.
