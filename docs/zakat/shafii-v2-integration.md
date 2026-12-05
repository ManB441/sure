# Checkmate — Shafi'i calculation workstream v2

Pure Ruby, BigDecimal, Date, JSON metadata. Not a scholarly certification; source-backed prototype estimates only. No AI/search dependency at runtime.

## Install
The service, two config files and tests are in their corresponding Sure paths. Run `ruby test/shafii_calculator_test.rb`. The API below replaces the earlier starter signature; do not mix them. Existing UI and authentication remain unchanged. JSON is documentation/question metadata, not a dynamic interpreter. Use explicit allowlisted field mapping, not arbitrary browser input or arbitrary symbolization.

## Exact API example (fictional price and verified facts for demonstration)
```ruby
CheckmateSharia::ShafiiCalculator.call(
  assets: [{id: 'account-1', kind: 'cash', ownership: 'sole',
    currency: 'USD', balance: '20000', accessible: true,
    interest_free: true, pool_id: 'cash-1'}],
  pools: [{id: 'cash-1', kind: 'cash', history_complete: true,
    lunar_anniversary_verified: true, hawl_method: 'continuous',
    hawl_status: 'satisfied'}],
  currency: 'USD', valuation_date: '2026-12-05',
  prices: {'gold' => {verified: true, date: '2026-12-05', currency: 'USD',
    unit: 'gram_pure', value: '100'}},
  scope_complete: true, allocation_verified: true,
  historical_obligations_resolved: true
)
```
Returns amount `500.0`, status `due`, pool nisab `8500.0`, source rule IDs and asset breakdown. Output decimal strings. Metals return native pure-gram obligations in pools; monetary amount is an estimate of their equivalent, not a ruling permitting payment in currency. Incomplete output has `amount: nil` and `reason`; do not display it as zero. Never expose internal exception details to the user without filtering. Currency rounding is display-only.

## Classification and fields
All assets need id, kind, currency and confirmed sole beneficial ownership (except liabilities); included assets need pool_id. Asset values represent owned amount as of valuation date. Do not drop unsupported assets.

| Kind | Fields beyond common fields | Result |
|---|---|---|
| cash | balance, accessible=true, interest_free=true | cash pool |
| property, vehicle, equipment, inventory | purpose=personal/operations | excluded |
| property, vehicle, equipment | purpose=rental, income_accounted=true | exclude asset; separately assess rent |
| property, vehicle, equipment, inventory | purpose=resale, acquired_for_trade=true, wholesale_value | trade pool |
| trade_cash | balance, trade_origin_verified=true, interest_free=true | trade pool |
| gold, silver, metal | metal if kind=metal; purpose=savings/bullion; purity_fraction, metal_weight_grams | respective metal pool |
| gold, silver, metal | purpose=personal_jewelry, customary_lawful_used=true | excluded |
| gold, silver, metal | purpose=personal_jewelry, customary_lawful_used=false, zakatable_jewelry_confirmed=true, weight and purity | metal pool |
| gold, silver, metal | purpose=trade, acquired_for_trade=true, wholesale_value | trade pool |
| receivable | recoverability=recoverable, origin=cash/trade, balance | applicable pool |
| investment | permissible_verified=true, company_zakat_resolved=true, purpose=resale, acquired_for_trade=true, market_value | trade pool |
| investment | permissible_verified=true, company_zakat_resolved=true, purpose=long_term, underlying_verified=true, dividends_accounted=true, allocation_reviewed=true, pool_kind=cash/trade, zakatable_underlying_value | reviewed applicable pool |
| liability | currency, id | no deduction |

No automatic joint ownership handling, doubtful/deferred debts, pensions, crypto, complex funds, agriculture, livestock, or unknown asset handling. They intentionally block a definitive total. Long-term share route is conditional contemporary guidance; no assumed 25% proxy. For company-paid zakat or prior payments, do not assert resolved until treatment has been reviewed and double payment ruled out. No payment subtraction in this service.

## Server integration responsibilities
- Authorize accounts using Sure's actual user permissions; distinguish permissions from ownership. Resolve outside assets and duplicate account/holding representations before setting scope_complete. Never pass browser-controlled verification flags. Do not set a flag just to make a demo return a number.
- Map assets into legally appropriate assessment cohorts. Pool types are cash, trade, gold, silver; these are not automatically inferred from account ID. Aggregation, mixed wealth, independent additions, trade profit, shared wealth and multiple anniversaries require a coherent reviewed allocation; if unresolved, allocation_verified=false. Do not split a single threshold-bearing wealth pool by bank account, or blindly sum all pools. The service validates pool membership but cannot establish its religious correctness.
- Hawl is an input from the server, not calculated here: continuous threshold for cash/metal versus trade-specific end-threshold rule, with trade continuity and other conditions checked separately. Determine actual lunar anniversary from a documented calendar; do not assume 365 or a fixed 354 days. Check dated balances and prices, new wealth cohorts, resets, and historic obligations; no daily snapshots as proof of intraday continuity when material gaps exist. not_satisfied must be established, never substituted for missing history. If history or allocation uncertain, return incomplete. Do not assume every new deposit has same hawl. Historic overdue obligations must be resolved separately before setting historical_obligations_resolved.
- Gold API quote: normalize confirmed troy-ounce quotes by 31.1034768 and use dated FX if necessary. The caller must verify date, unit, purity and currency and retain source/time. No current quote substitution for historical assessment. Metals use 85g/595g thresholds separately under selected conversion; cash/trade uses 85g pure gold as documented contemporary standard, not the only Shafi'i view.
- Multiple-choice config is a new schema; adapt existing UI. Amounts/weights/dates come from verified records or explicit user inputs; ask only missing relevant facts. Unanswered or uncertain facts must not be treated as no. Preserve evidence IDs and display links from rules JSON. Recompute on add/edit/delete/import including old records; full Rails integration, authorization, history and market services remain team integration work.

## Sources and limitations
- Jordan Iftaa 3712: trade valuation at wholesale price, trade-related cash and recoverable debts, no outstanding debt deduction, personal/operational property and rental asset treatment. The fatwa also reports a Maliki view for doubtful debt; we do NOT use it.
- SeekersGuidance, Shafi'i: When Should Zakat be Paid? Individual lunar periods and customary lawful jewelry; excessive jewelry subject to assessment.
- SeekersGuidance, Shafi'i: How Is Zakat on Wealth Calculated? 85g/595g and disagreement on cash standard.
- SeekersGuidance, Shafi'i: Do I Have to Pay Zakat on Land? Trade acquisition intention and end-of-year valuation.
- Jordan Iftaa 3279: contemporary shares treatment; verify applicability with a Shafi'i reviewer, especially underlying assets, company payments and profit timing.

This kit implements conditional arithmetic and classification, not autonomous fiqh or a complete religious assessment of every asset. The team must not claim independent scholarly approval or verified production integration. Local tests cover 24 scenarios, not live Rails/market/history or complete jurisprudence.
