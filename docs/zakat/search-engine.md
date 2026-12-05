# CHK-06 — ShariaScope Boolean Search

`CheckmateSharia::SearchService` is an in-process Ruby retrieval service over the local knowledge registry. It is not a user-facing search feature, a public API, a generative answer system, or a religious ruling. Search results preserve the rule record, review status, comparison metadata, source IDs, and evidence references. A match never activates a policy or authorizes a Zakat calculation.

## Query syntax

- Boolean operators are case-insensitive: `AND`, `OR`, and unary `NOT`.
- Precedence is `NOT`, then `AND`, then `OR`; parentheses can group and nest expressions.
- Adjacent terms imply `AND`, so `rental property` has the same Boolean meaning as `rental AND property`.
- An unquoted term uses case-insensitive substring matching against each searchable field. AND terms may match different fields of the same rule.
- A quoted phrase, such as `"rental property"`, must occur as contiguous normalized words in one field. Phrase boundaries cannot split a letter, digit, or underscore. Quotes do not support escape sequences.
- Operators inside quoted phrases are ordinary phrase text. `XOR`, `NEAR`, `&&`, `||`, `!`, and `^` are unsupported operators and raise `SearchService::InvalidQuery` outside quotes, including when the symbols are embedded in a token.
- Empty and whitespace-only queries return all records that pass the supplied filters.

Examples:

```text
gold AND nisab
gold OR silver
property AND NOT personal_use
(gold OR silver) AND nisab
((gold OR silver) AND (nisab OR threshold))
"rental property"
الذهب AND gold
```

## Searchable fields and language behavior

Search covers rule IDs, category, kind, review/comparison metadata, English explanation, English and Arabic keywords, required input names, source IDs, source institutions/sections, and evidence summaries. It returns registry records in deterministic rule-ID/version order and removes duplicate rule-ID/version results.

Both query text and indexed fields are normalized using Unicode NFKC, lowercasing, whitespace collapsing, removal of Arabic diacritics/tatweel, and common alef and ya variants. This supports queries such as `الذَّهَب` matching `الذهب`, and Arabic and English terms can be combined with Boolean operators. The registry's original wording and source records are unchanged by normalization. Normalization is a retrieval aid, not translation or religious validation.

## Filters and errors

`search(query:, category: nil, source_id: nil, policy_id: nil)` returns an array of matching rule records. Category uses a rule's registry category; source uses a source ID such as `ZC`; policy limits results to rule versions listed by that registry profile. Policy membership is not endorsement, and inactive profiles remain inactive. Filters combine with AND semantics.

Unknown categories, source IDs, or policy IDs, non-text/invalidly encoded queries, overlong queries, more than 80 tokens, malformed phrases, unsupported operators, missing operands, and unbalanced parentheses raise `CheckmateSharia::SearchService::InvalidQuery`. The parser never silently rewrites an invalid Boolean expression. Query length is limited to 512 characters.

## ContextService compatibility

`ContextService` continues to call `SearchService#search(query: '', category: rule_category)` for deterministic category-scoped candidate retrieval, then intersects the result with its explicit financial-category mapping. The service interface and returned rule objects are unchanged. Tests verify that ContextService still retrieves candidates through the Boolean search service; candidate retrieval remains non-authoritative.

## Limitations

Search is in-memory and uses substring matching rather than stemming, morphology, transliteration, semantic ranking, or fuzzy matching. Arabic keywords are curated registry metadata; full Arabic translations and explanations are not provided. Phrase matches require contiguous words in one field. A result is evidence for review, not proof that a rule applies to a person's circumstances.

Run the isolated ShariaScope suite from the repository root with the repository Ruby version:

```sh
rbenv exec ruby test/checkmate_sharia/services_test.rb
```
