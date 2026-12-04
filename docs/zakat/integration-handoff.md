# CHK-16 — Backend and frontend handoff
Use existing team fork of we-promise/sure. Copy app/services/checkmate_sharia, config/checkmate_sharia, test/checkmate_sharia and docs/zakat after reviewing conflicts. Do not overwrite existing files blindly. No new dependencies beyond Ruby JSON and Minitest for isolated tests.

Suggested mapping, verify against team fork: Depository -> cash; Investment -> investments (route retirement to pension, metal holdings to metal where appropriate); Property -> property; Vehicle -> vehicle; Crypto -> crypto; CreditCard -> credit_card; Loan -> loan; OtherLiability -> liabilities; OtherAsset -> other_assets then route by answers. Ownership questions apply to assets, not automatically to liabilities: Backend should exclude them when irrelevant using required_fields. General assessment questions use scope assessment. Map existing facts before asking. Some questions contain composite objects requiring agreed field schemas, and optional policy-dependent questions (e.g. proxy preference) must be suppressed unless permitted. No current or historical market API integration is included in this workstream.

Backend must resolve only active_policy!, derive required fields from a reviewed implementation, and calculate itself. The policy draft objects are visible for research only. Frontend should show draft/unsupported states; no claims of calculated obligation. Integrate read-only evidence and search first. HTTP controller and authorization remain team integration tasks.

## V2 questionnaire contract
`AnswerValidator` validates option membership, exclusive multi-select states, decimal bounds, ISO dates and provided composite fields. Composite schemas are proposed integration contracts, not complete policy-specific validation. Backend must enforce required fields, cross-field totals, supported currency/unit codes, dated provenance, asset ownership and account/assessment authorization. Never use `unknown`, an empty object or an absent field as zero. `questions_for` is a metadata filter: the caller provides policy-relevant required fields and known normalized facts. Do not display all 85 questions to all users. Draft policies must not appear as active calculation options.

```ruby
registry = CheckmateSharia::Registry.new
questions = registry.questions_for(category: 'property', facts: {}, required_fields: ['property_purpose'])
answer = CheckmateSharia::AnswerValidator.new(registry: registry).validate!(question_id: 'Q-PROP-01', answer: 'rental')
evidence = CheckmateSharia::EvidenceService.new(registry: registry).lookup(rule_id: 'R11')
results = CheckmateSharia::SearchService.new(registry: registry).search(query: 'gold OR silver')
```

Frontend should render `input_type`, `options`, and `fields` from the response. The account/holding-specific question instance identifier and persisted answer ownership must be supplied by Backend. `registry.active_policy!` rejects both drafts; never bypass it to demonstrate a definitive obligation.

## ShariaScope context contract (Task 1)
`CheckmateSharia::ContextService#retrieve` is the internal, in-process entry point for the future Zakat Backend. It accepts only authorized, server-derived facts keyed with registry field names, plus the backend's required fields. Do not pass raw client params or use this service as a calculation authority.

```ruby
result = CheckmateSharia::ContextService.new.retrieve(
  category: 'property',
  facts: { 'property_purpose' => 'rental' },
  required_fields: %w[property_purpose rental_income_recorded]
)
```

The version 1 result contains `category`, `scope`, `status`, `candidate_rules`, engineering `classifications`, `candidate_rule_ids`, `required_fields`, `missing_fields`, `unmapped_required_fields`, relevant `questions`, `evidence`, `policy_applicability`, `calculation_authorized: false`, and `limitations`. It intentionally does not echo facts. Status only indicates retrieval completeness; it does not determine whether Zakat is due. The caller is responsible for account authorization, facts normalization, policy-specific required fields, answer persistence, and calculating only under a separately reviewed and explicitly active backend policy. No profile is active in this registry.

For questions stored under the assessment category, pass their explicit questionnaire mapping: for example `category: 'external_assets', question_category: 'general', scope: 'assessment'`. Credit card and loan categories retrieve under the shared `liabilities` rule classification. Unknown categories and malformed context are rejected. The service is a Ruby backend service, not an HTTP endpoint, standalone application, or UI.

## V3 integration gate (2026-12-04)
`Registry#active_policies` is the only list of selectable executable policies. Both shipped profiles remain drafts. Policy activation requires explicit rule-version mappings and nonempty references to religious review, implementation tests and integration tests; these references are metadata, not independently authenticated approvals. A team reviewer must verify them before editing activation flags. Evidence and policy-filtered search now use the selected rule version.

`CheckmateSharia::PolicyReadiness.new(registry: registry).check(policy_id:, assessment:, assets:, liabilities:)` returns scope blockers or `ready_for_backend_validation`. It is not a calculation or a sufficient authorization gate. Only server-derived authorized facts may populate verified_history, verified_dated_prices, verified_lunar_interval, assets_checked and liabilities_checked. The narrow cash-only candidate requires known lunar anniversary, selected permitted metal, complete history, no external assets/liabilities, no outstanding liabilities, sole accessible cash without interest, and personal/savings/emergency/future-purchase purpose. Other cases remain incomplete, not exempt. Backend validates dates, ownership, actual balance and price series, new wealth/reset conditions, rates and the final calculation. Never accept verified flags from clients.

For questionnaire follow-ups, multi-choice conditions now match any declared category. Q-EXT-02 is in the `general` assessment category and appears only for actual selected external asset types, not none/unknown. Repeat the question per external asset using authorized instance IDs. Composite field completeness, repeatable instances, currency/unit checks and persistence remain integration responsibilities. The registry schema version is 2; question and rule IDs are preserved.

## V4 update
V4: Q-GEN-01 now collects guided/compare/unknown onboarding preference only. Do not pass its answer as a policy ID. Use Registry#active_policies for executable choices; require explicit selection. No default, no school inference. Existing saved V3 policy preference values must be handled as legacy research preferences, not consent; re-confirm before execution.
