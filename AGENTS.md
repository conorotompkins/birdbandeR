# Writing code

- Use tidyverse packages and syntax by default. Only use base R if there is a significant benefit in terms of performance or readability. For example, instead of vapply, use purrr::map.
- Use rlang to emit errors in functions.

# git development practices

- Always do work on a feature/fix branch, never on main
- When you make commit/PR messages, make them very terse and succinct
- Work on one issue per branch. Call out when a branch is going beyond the issue.
- Suggest very concise commit messages and PR titles/descriptions when we have completed a logical chunk of work.

# Tests

- Test only critical code paths that will actuall execute. Do make tests for hypothetical scenarios that are extremely unlikely to happen.
- Tests must not be tautological.