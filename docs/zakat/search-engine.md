# CHK-06 — ShariaScope Boolean search engine (Task 1, V4.1)

Owner: Wadee (search). Consumer: Yazan (`ContextService`, Zakat backend).
Baseline: `backend/shariascope-task1` @ 80660fd (V4 + ContextService); registry schema_version 2.

Internal, read-only Ruby retrieval over the local registry
(`config/checkmate_sharia/registry.json`). Not a product, UI, chatbot, public API
or live web search. Candidate discovery only: **a search hit never selects a
religious obligation, activates a policy or authorizes a calculation.** Applied
rules come from `Registry#active_policy!` + explicit rule IDs/versions; citations
come from `EvidenceService#lookup` (owned by the evidence workstream).

## Contract

```ruby
search = CheckmateSharia::SearchService.new(registry: CheckmateSharia::Registry.new)

search.search(
  query:,              # String (required). "" or whitespace = no text constraint.
  category: nil,       # String|Symbol, must be a RULE category (search.known_categories)
  source_id: nil,      # String|Symbol, registry source ID (e.g. "ZC")
  policy_id: nil,      # String|Symbol, registry profile ID (draft membership only)
  match: :substring    # :substring (V4 default) | :whole_word  — optional, new
) # => Array<Hash> frozen registry rule records, ordered by [rule_id, version]

CheckmateSharia::SearchService.parse(query)      # => AST with normalized terms, or nil
CheckmateSharia::SearchService.normalize(text)   # => normalized String
search.known_categories                          # => sorted rule categories (== registry.rule_categories)
```

Backward compatible with V4: same constructor, same `search` keywords and return
type, same `InvalidQuery` class and messages for the V4 error cases.

### Errors (all subclasses of `SearchService::InvalidQuery`)
| Condition | Class | Message |
|---|---|---|
| query not a String / invalid or unconvertible encoding | InvalidQuery | `Query must be text` |
| > 512 characters (characters, not bytes) | InvalidQuery | `Query too long` |
| > 80 tokens (terms, operators, parentheses) | InvalidQuery | `Too many tokens` |
| C0 control characters / DEL (tab, CR, LF allowed) | InvalidQuery | `Query contains control characters` |
| term or phrase that normalizes to empty | InvalidQuery | `Empty search term` |
| unterminated phrase / phrase spanning a newline | InvalidQuery | `Malformed quoted phrase` |
| stray closing quote, other untokenizable input | InvalidQuery | `Malformed query` |
| dangling operator, `()`, unbalanced parens | InvalidQuery | `Expected search term` / `Expected closing parenthesis` / `Unexpected token` |
| unknown `match:` | InvalidQuery | `Unknown match mode` |
| unknown category / source / policy | **InvalidFilter** | `Unknown category` / `Unknown source` / `Unknown policy` |
| filter not String/Symbol | **InvalidFilter** | `Invalid <name> filter` |

Messages never contain query text. The service does no I/O and no logging.

## Query language
- Operators `AND`, `OR`, `NOT` — case-insensitive, English keywords only.
- Precedence `NOT > AND > OR`; parentheses override. Adjacent terms = implicit AND;
  `a NOT b` = `a AND NOT b`.
- Phrases: `"…"`, `“…”`, `«…»` — contiguous, ordered, inside a single field.
  A quoted operator word (`"and"`) is a term.
- Fields searched (unchanged from V4): `rule_id`, `category`, `explanation_en`,
  `keywords_ar`, `keywords_en`, evidence `summary`.
- `:substring` (default): normalized substring, so `rate` also hits "separate".
- `:whole_word`: Unicode word boundaries; Arabic terms may carry the proclitics
  و/ف + ب/ك/ل/ال/بال/كال/لل (so `ذهب` finds `الذهب`). Recommended for
  backend-generated queries.

## Normalization (applied identically to fields and queries)
NFKC (full-width → ASCII, NBSP → space, presentation forms → base letters), lower-case,
remove zero-width/bidi marks (U+200B–200F, U+202A–202E, U+2066–2069, U+061C, U+FEFF, soft hyphen),
remove harakat/Quranic marks/superscript alef/tatweel, fold أ إ آ ٱ → ا, ى → ي, ة → ه,
ؤ → و, ئ → ي, Persian ی → ي, ک → ك, Arabic-Indic and Persian digits → 0–9, collapse whitespace.

## Empty query / empty result semantics
- Empty or whitespace-only query: every rule record that passes the filters (filters are still validated).
- No match: `[]` (not an error, not "exempt", not zero).
- Questionnaire-only categories (`metal`, `loan`, `credit_card`, `general`) are **rejected with
  `InvalidFilter`**, not answered with `[]`, so an empty list is never read as "no rule applies".
  Their rule mappings are explicit in `ContextService::CATEGORY_RULE_IDS`
  (`metal`→R09,R10; `loan`/`credit_card`→R04 via `liabilities`); call `ContextService#retrieve`
  for financial categories instead of passing them to `search`.

## Usage examples (actual output on the V4 registry)
```ruby
search.search(query: 'gold').map { _1['rule_id'] }                       # ["R01", "R09", "R10"]
search.search(query: 'الذهب').map { _1['rule_id'] }                      # ["R01", "R09", "R10"]
search.search(query: 'rate').map { _1['rule_id'] }                       # ["R05", "R09", "R11", "R12", "R19"]
search.search(query: 'rate', match: :whole_word).map { _1['rule_id'] }   # ["R05"]
search.search(query: 'nisab').map { _1['rule_id'] }                      # ["R01", "R02"]  (R02 keyword "maintained nisab")
search.search(query: 'nisab', category: 'nisab', source_id: 'ZC',
              policy_id: 'cash_endpoint_v1').map { _1['rule_id'] }      # ["R01"]
search.search(query: '', policy_id: 'cash_endpoint_v1').map { _1['rule_id'] }
# ["R01", "R02", "R03", "R04", "R05", "R06", "R07", "R08"]  (draft membership, NOT approval)
CheckmateSharia::SearchService.parse('cash OR gold AND NOT silver')
# [:or, [:term, "cash"], [:and, [:term, "gold"], [:not, [:term, "silver"]]]]
search.search(query: 'rental', category: 'property').map { _1['rule_id'] }  # ["R11"]
search.search(query: 'gold', category: 'bogus')   # raises SearchService::InvalidFilter
search.search(query: '', category: 'metal')       # raises InvalidFilter (use ContextService)
```

Integration guidance: `ContextService` (Yazan) uses `search(query: '', category: <rule category>)`
for candidate retrieval and stays unchanged. Pass server-generated structured terms; never put private
financial values, account names or user text into `query`. Use search results only
as candidate IDs, then call `EvidenceService#lookup(rule_id:, version:, policy_id:)`
for the exact rule version, and check `applied_eligible` / `Registry#active_policy!`
before anything executes.

## Changes from V4
Fixed: terms that normalize to empty (`"   "`, a lone diacritic or tatweel) matched every
record; binary/non-UTF-8 queries raised an uncaught `Encoding::CompatibilityError`;
symbol filters silently returned `[]`; unknown category silently returned `[]`; bidi marks
broke Arabic matching; NUL was silently stripped. Added: smart/guillemet quotes,
whole-word mode, extended Arabic folding, `InvalidFilter`, `parse`, `known_categories`,
deterministic `[rule_id, version]` ordering independent of file order, precomputed normalized index.

## Tests
- `ruby test/checkmate_sharia/services_test.rb` — V4 + ContextService suite (unchanged).
- `ruby test/checkmate_sharia/search_service_test.rb` — dedicated search suite (synthetic fixture
  registry + production registry).
- `bin/rails test test/services/checkmate_sharia/search_service_integration_test.rb` — Rails/Zeitwerk
  loading and in-process invocation (search → evidence, ContextService → search).

Actual results are recorded in `testing.md` ("Task 1 search integration run").

## Integration fixes applied on top of V4.1
- Category filter accepts rule categories only (fail closed for questionnaire-only categories), matching
  the baseline's stricter behaviour that `ContextService` and its tests rely on.
- Synthetic test fixture updated for the stricter baseline registry validation
  (`required_inputs`, evidence `verification_status`, question `input_type`).
- Production-registry expectation for `nisab` updated to `R01, R02` after the baseline keyword enrichment.

## Known limitations
No ranking/relevance scores (deterministic ID order only); no Arabic stemming beyond
proclitics, no suffix/plural handling, no English stemming; Arabic operator words
(أو، و، ليس) are not operators; no field-scoped syntax; whole-word English does not match
plurals (`rate` ≠ `rates`); `comparison_summary` is not searched (V4 field list kept). Search is a candidate-discovery
tool only: results never set `applied_eligible`, never pass `Registry#active_policy!` and never
authorize a calculation; both shipped profiles are inactive drafts.
