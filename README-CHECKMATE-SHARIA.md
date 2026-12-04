# Checkmate — Sharia workstream handoff
Copy these files into the existing team Sure fork, preserving paths and reviewing conflicts. This is a locally tested Ruby implementation, not a complete Rails feature or an approved religious calculator.

Run from the Sure repository root using the repository's Ruby version: `ruby test/checkmate_sharia/services_test.rb`

See `docs/zakat/integration-handoff.md` for team integration and `docs/zakat/calculation-policies.md` for activation blockers. The registry is the machine-readable questionnaire catalogue; draft and unsupported cases must not be displayed as executable religious rules.

## V2 integration handoff
This package supersedes the earlier workstream ZIP. Review against existing team code before copying; do not overwrite team changes. Both calculation profiles are deliberately disabled. The package includes a local answer validator and explicit candidate composite schemas, not the production questionnaire controller or calculator. See docs/zakat/calculation-policies.md and integration-handoff.md for activation blockers and interfaces. Run `ruby test/checkmate_sharia/services_test.rb` (16 runs, 63 assertions in the isolated environment). Commit only these feature files and coordinate a PR to the agreed integration branch.

## V3 — current package
Supersedes V2; includes updated registry, version-aware evidence/search, activation-evidence guard, corrected external asset follow-up and PolicyReadiness preflight. Run the same test command; latest local result: 21 runs, 86 assertions, no failures/errors/skips. Both policies remain disabled. Read the V3 section of integration-handoff.md before integrating. This package does not include the team's calculator, Rails controllers, live API adapter, or final scholarly approval.

## V4 — Task 1 local integration
Three institutions, common-ground-first, no mandatory Madhhab and no default policy. Q-GEN-01 is a guided/compare onboarding preference, not an executable policy ID. Both candidates remain disabled and unranked. ShariaScope is internal retrieval only. `ContextService#retrieve` provides the structured backend handoff and marks calculation unauthorized. The isolated test result on Ruby 3.4.13 is 29 runs, 131 assertions, zero failures/errors/skips. This is not a Rails boot or database integration test. Production policy approval, calculator integration and historical market data remain unresolved. These changes are submitted for review on `backend/shariascope-task1`.
