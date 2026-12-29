---
name: loop-on-ci
description: "Monitor PR checks and fix failures until green. Use when asked to watch CI until every check passes; not for one immediate failure (use fix-ci)."
---

# Loop on CI

## Trigger

Need to watch a pull request and iterate on CI failures until all required checks are green. For one immediate failure, use `fix-ci`.

Use `gh pr checks` as the source of truth. It includes all PR-attached checks, while `gh run list` only covers GitHub Actions.

## Workflow

1. Resolve the PR for the current branch.
2. Inspect current PR checks before waiting.
3. If checks already failed, diagnose those failures first.
4. If checks are pending, watch with `gh pr checks --watch --fail-fast`.
5. After each push, re-check the full PR check set and repeat until green.

## Commands

```bash
# Resolve the active PR
gh pr view --json number,url,headRefName

# Inspect all attached checks
gh pr checks --json name,bucket,state,workflow,link

# Watch pending checks and fail fast
gh pr checks --watch --fail-fast

# GitHub Actions logs, when the failing check links to a GHA run
gh run view <run-id> --log-failed
```

## Guardrails

- Keep each fix scoped to a single failure cause when possible.
- Keep git hooks enabled and fix the underlying failure before declaring checks green.
- If the failure is clearly unrelated to the PR and appears fixed on main, merge latest main instead of bloating the PR with unrelated fixes.
- If failures are flaky, retry once and report flake evidence.

## Output

- Current CI status
- Failure summary and fixes applied
- PR URL once checks are green
