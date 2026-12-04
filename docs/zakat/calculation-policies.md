# CHK-29 — Candidate policies
Both cash_endpoint_v1 and cash_continuous_v1 are draft, disabled profiles, anchored in Zaytuna's published distinction for cash Hawl. Endpoint references Hanafi guidance; continuous references the maintained-Nisab requirement in its calculator. They are not full Madhhab implementations. The approximately 85 g/595 g weights and intended-payment debt input are candidate Zaytuna parameters, not mixed with Muslim Aid or Islamic Relief weights. The 2.5% candidate rate requires confirmation within the selected coherent policy.

Before activation: review exact lunar-year calendar and start/reset conditions, total depletion, new wealth, liabilities, scope/aggregation, permitted threshold weight and rate; implement and test the selected rule set, including required price history and ownership. Limit initial scope to cash-only portfolios with no unresolved relevant assets or debts; never issue definitive cash-only results where other wealth affects eligibility. If neither policy passes, return incomplete/unsupported, not zero. Additional asset evidence remains searchable only.

## Implementation freeze proposal — 2026-12-04
Keep `cash_endpoint_v1` and `cash_continuous_v1` as equally unranked research candidates. Neither is a default. Zaytuna's calculator explicitly differentiates endpoint and maintained-threshold tests, allows gold or silver, and describes cash and intended debt payments. Its displayed weights are approximate. Source: https://zakatcalculator.zaytuna.edu/ (Nisab Standard, Madhab, Savings, Debts Owed; rechecked 2026-12-04).

For a first release restrict definitive cash calculations to portfolios with verified sole ownership, no relevant other assets, no unresolved or outstanding liabilities, no interest component, sufficient historical coverage and verified lunar anniversary. This is an engineering scope restriction, not an exemption for excluded categories. A user with gold, trade assets or other potentially relevant wealth cannot be declared below Nisab based on cash alone. Return incomplete when the scope cannot be established.

For an eligible simple cash-only fixture, compute dated Nisab from the selected Zaytuna approximate weight and normalized price per gram. Compare at policy-required dates; do not use today's price for previous dates. The shared candidate cash rate is 0.025, corroborated by Islamic Relief's cash example (https://www.islamic-relief.org.uk/giving/islamic-giving/zakat/zakat-calculator/). The team must review its use in the coherent profile before activation. Do not treat a temporary dip and complete depletion as interchangeable. The calendar, reset/depletion, new wealth and evidentiary coverage conventions remain activation blockers. No live executable policy is enabled in this package.

### Synthetic acceptance examples (not rulings)
Assume a completed lunar interval, verified ownership, no other relevant assets/debt, and fictional dated Nisab of 10,000 units throughout. These are arithmetic and policy-condition fixtures for Backend, not actual market observations.

| Case | Start | Intermediate | End | Expected conditional behavior |
|---|---:|---:|---:|---|
| A | 12,000 | 11,000 | 14,000 | Both candidate threshold checks pass; conditional cash estimate 350 |
| B | 12,000 | 7,000 | 14,000 | Endpoint check passes subject to exceptions; continuous check interrupted |
| C | 12,000 | unknown | 14,000 | Incomplete when required coverage cannot be established |
| D | 12,000 | 0 | 14,000 | Do not apply ordinary intermediate-dip shortcut; reset rule needs review |
| E | 12,000 | 11,000 | 10,000 | Equality threshold check passes; conditional estimate 250 |
| F | 12,000 | 11,000 | 9,000 | End threshold check fails for this fully resolved cash-only fixture |
| G | 12,000 | 11,000 | 14,000 | If unresolved other wealth/debt exists, no definitive total |

The actual assessment engine and historical market adapter are Backend tasks. These fixtures are not executed calculator tests.

## V3 source recheck and activation decision (2026-12-04)
Zaytuna's live calculator confirms the approximate 85g/595g standards, endpoint versus maintained-threshold distinction, savings input and intended-payment liability input. Islamic Relief's calculator confirms its own 87.48g/612.36g weights, lunar-year framing and 2.5% cash example. Muslim Aid's indexed excerpts confirm its weights; full guide access failed, so detailed rules remain unverified in this pass. Source links are in source-selection.md. No institution has reviewed or endorsed our code.

The V3 endpoint-first proposal is superseded. Both narrow cash-only candidates are unranked. Do not activate either profile without the documented religious review, actual implementation tests and integration tests. An engineering preflight now reports scope blockers; it does not determine religious eligibility. The exact reset, lunar anniversary and new-wealth conditions are still unresolved. No deductions are enabled in the narrow no-liabilities scope; the Zaytuna intended-repayment input is recorded for subsequent review, not executed.

## V4 decision
No mandatory school selection, no default profile. Guided or compare is an onboarding preference, not authorization to execute a policy. Offer only active profiles and obtain explicit consent to a coherent methodology. If none exists, return incomplete. An identical result under two draft candidates is not a verified obligation. No activation in this package.
