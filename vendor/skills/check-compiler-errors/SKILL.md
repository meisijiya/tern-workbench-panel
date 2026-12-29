---
name: check-compiler-errors
description: "Run compile and type-check commands and report failures. Use when a build or type check fails, or before claiming code compiles; not for CI watch loops (use fix-ci or loop-on-ci)."
---

# Check compiler errors

## Trigger

Compile or type-check failures are blocking local validation or CI.

## Workflow

1. Run the repo's compile and type-check commands.
2. Summarize errors by file and type.
3. Report the highest-confidence fixes first. Edit code only when the user asks for fixes.
4. Re-run checks until clean or blocked.

## Output

- Current compile and type-check status
- Error summary grouped by file and category
- Fixes requested or applied, and remaining blockers
