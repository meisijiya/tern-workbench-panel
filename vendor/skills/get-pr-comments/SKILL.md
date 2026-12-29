---
name: get-pr-comments
description: "Fetch and summarize review comments from the active pull request. Use when the user asks for PR feedback, comments, or requested changes."
---

# Get PR comments

## Trigger

Need a concise, actionable summary of feedback on the active pull request.

## Workflow

1. Resolve the active PR for the current branch. If there is no PR or several candidates, stop and ask which PR to inspect.
2. Fetch review bodies and decisions, inline comments, and discussion threads:
   - `gh pr view --json reviews,comments` for review body, review state (`APPROVED`, `CHANGES_REQUESTED`, `COMMENTED`), and issue comments.
   - `gh api repos/{owner}/{repo}/pulls/{number}/comments --paginate` for inline comments with path and line.
   - GraphQL `reviewThreads` for `isResolved` and `isOutdated` so outdated or resolved threads are not treated as open work.
3. Classify each item: P0 blocking correctness or security, P1 must fix before merge, P2 follow-up, P3 optional. Mark whether it is actionable now.
4. Return a concise action list.

## Output

- Grouped feedback summary with review states and open or outdated thread status
- Action list ordered by priority and actionability
- Open questions that still need clarification