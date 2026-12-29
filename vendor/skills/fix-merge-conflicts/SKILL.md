---
name: fix-merge-conflicts
description: "Resolve merge conflicts non-interactively, validate build and tests, and finalize conflict resolution. Use when a merge or rebase leaves unresolved conflicts."
---

# Fix merge conflicts

## Trigger

Branch has unresolved merge conflicts and needs a reliable path to a buildable state.

## Workflow

1. Detect all conflicting files from git status and conflict markers.
2. Resolve each conflict with minimal, correctness-first edits.
3. Prefer preserving both sides when safe. Otherwise, choose the variant that compiles and keeps public behavior stable.
4. Regenerate lockfiles with package manager tools instead of hand-editing.
5. Run compile, lint, and the smallest tests that cover the resolved files. Treat a failure as unresolved and fix it or report the exact command and output.
6. Stage resolved files, then finish the operation with `git rebase --continue` or `git merge --continue` until it completes. Stop before committing only when the user asked to review the staged resolution. Summarize key decisions.

## Guardrails

- Keep changes minimal and readable.
- Do not leave conflict markers in any file.
- Avoid broad refactors while resolving conflicts.
- Do not push or tag during conflict resolution.

## Output

- Files resolved
- Notable resolution choices
- Build/test outcome
