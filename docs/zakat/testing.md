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

## Wadee Boolean Search work
Ruby 3.4.13: `rbenv exec ruby test/checkmate_sharia/services_test.rb` — 33 runs, 170 assertions, 0 failures, 0 errors, 0 skips. Added nested Boolean expressions, mixed Arabic/English terms, normalization variants, exact phrase boundaries, duplicate suppression, searchable source/comparison metadata, unsupported operators, invalid encodings, and continued ContextService compatibility.

The same service suite was run through `rbenv exec bundle exec bin/rails test test/checkmate_sharia/services_test.rb` — 33 runs, 170 assertions, 0 failures, 0 errors, 0 skips. A Rails runner check confirmed Rails 8.1.4.1 boots and autoloads both `CheckmateSharia::SearchService` and `CheckmateSharia::ContextService`. No database-backed integration or full Sure regression tests were run.
