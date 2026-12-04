# CHK-20 — Isolated tests
Run from repository root: `ruby test/checkmate_sharia/services_test.rb`.

Executed in Ruby 3.3.8 on 2026-12-04: 16 runs, 63 assertions, zero failures, zero errors, zero skips. Tests cover registry, draft policy protection, evidence lookup, Boolean search/precedence, Arabic normalization, filters, malformed queries, adaptive conditions, known zero, missing empty values, choice validation, exclusive multiselect, numeric limits, dates and composite field validation.

Not run: Rails integration, persistence, cross-user authorization, live API/historical pricing, end-to-end questionnaire or calculator, and existing Sure regression tests. Synthetic arithmetic examples in calculation-policies.md are acceptance fixtures, not executed calculator tests.

## V3 actual local run
Command: `ruby test/checkmate_sharia/services_test.rb` (Ruby 3.3.8).
Result: 21 runs, 86 assertions, 0 failures, 0 errors, 0 skips.
Added coverage: external multi-select follow-up, inactive policies excluded from executable selection, invalid rule-version mapping rejected, missing approval references prevent activation and applied evidence, scope preflight rejects unresolved assets/liabilities and missing verification. An initial new test failed because the test used the wrong category; corrected to the registry's general assessment category and reran. No Rails or live historical-price integration tests were executed.

## V4 actual run
Ruby 3.3.8: `ruby test/checkmate_sharia/services_test.rb` — 24 runs, 100 assertions, 0 failures, 0 errors, 0 skips. Initial V4 run failed on the old evidence document count (4 rather than 3); updated the test to verify four documents from three distinct institutions. Added tests for no default, no mandatory school, guided preference not executable, and research disposition not activating a rule. No Rails integration or actual calculation tests executed.

## ShariaScope Task 1 integration run
Ruby 3.4.13: `rbenv exec ruby test/checkmate_sharia/services_test.rb` — 29 runs, 131 assertions, 0 failures, 0 errors, 0 skips. Added coverage for unknown search categories, empty-query filter determinism, enriched evidence metadata, questionnaire policy defaults, and the structured context retrieval contract. Rails boot, database integration, authorization, live pricing, and Zakat calculation remain untested.

## Task 1 search integration run (V4.1 on 80660fd)
Ruby 3.4.13, PostgreSQL 16, run on 2026-12-04 in a clean checkout of the `backend/shariascope-task1` baseline plus the V4.1 search changes:
- `ruby test/checkmate_sharia/services_test.rb` — 29 runs, 131 assertions, 0 failures, 0 errors, 0 skips (V4 + ContextService suite, unmodified).
- `ruby test/checkmate_sharia/search_service_test.rb` — 67 runs, 555 assertions, 0 failures, 0 errors, 0 skips.
- `bin/rails test test/services/checkmate_sharia/search_service_integration_test.rb` — 7 runs, 28 assertions, 0 failures: Zeitwerk `eager_load_dir`, constant source location, search → exact evidence (R11 v1, `calculation_authorized: false`), ContextService → search, fail-closed filters, no `sharia` route.
- `bin/rails test test/checkmate_sharia test/services/checkmate_sharia` — 103 runs, 714 assertions, 0 failures; no constant-redefinition warnings with `-w`.

First integration attempt: 57 errors + 1 failure in the V4.1 suite against this baseline (synthetic fixture lacked `required_inputs`, evidence `verification_status`, question `input_type`; `nisab` now also matches R02). Fixed in the test fixture/expectations; registry and other services untouched. RuboCop is clean on the three search files; the other baseline files still carry style offenses (not changed here).
Not run: authorization, persistence, live pricing, calculation, system tests.
