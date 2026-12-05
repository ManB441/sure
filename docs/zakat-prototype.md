# Zakat calculator

The Zakat calculator is available at `/zakat`. It reads the current Sure
accounts that the signed-in user is allowed to access and that are included in
reports and finances. The individual scope includes the selected profile's
accessible accounts. The family scope aggregates accounts visible to the
signed-in user; it cannot reveal accounts that Sure permissions hide.

## Method and sources

This first implementation follows the Shafi'i preset in
[ZakatFlow's open-source calculator](https://github.com/naheed/zakah), rather
than presenting multiple schools as interchangeable options. The mapping is
informed by the preset source files:

- [`shafii.ts`](https://github.com/naheed/zakah/blob/main/packages/core/src/config/presets/shafii.ts)
  defines the preset's 85 g gold Nisab, personal-use jewelry exemption,
  investment treatment, property treatment, liability policy, and rates.
- [`zakatCalculations.ts`](https://github.com/naheed/zakah/blob/main/packages/core/src/zakatCalculations.ts)
  shows the calculator's Nisab comparison and lunar rate. Sure does not invoke
  its browser bundle; it maps Sure records to the relevant Shafi'i rules to
  avoid shipping an unbuilt dependency and to keep account visibility in Rails.
- [`useNisab.ts`](https://github.com/naheed/zakah/blob/main/apps/web/src/hooks/useNisab.ts)
  and the [public Nisab table migration](https://github.com/naheed/zakah/blob/main/apps/web/supabase/migrations/20260214000000_create_nisab_values.sql)
  describe the daily spot-price source. Sure reads its public table without
  sending account information or asking that service to write/seed data.
- [ZakatFlow's methodology contribution notes](https://github.com/naheed/zakah/blob/main/apps/web/docs/CONTRIBUTING_METHODOLOGY.md)
  say methodology presets are awaiting audit. The UI discloses this; this
  feature is not a fatwa or scholar-certified calculator.
- [Muslim Aid's Zakat guidance](https://www.muslimaid.org/what-we-do/religious-dues/zakat/)
  and [Islamic Relief's Zakat FAQ](https://islamic-relief.org/zakat-faq/)
  provide additional context on Nisab, the lunar year, eligible wealth, and
  differences in jewelry and investment treatment. They do not establish that
  every school uses one identical rule.

## Implemented rules and Sure mapping

- The default Nisab is 85 g of gold, as in the Shafi'i preset. Users may select
  the preset's 595 g silver alternative. ZakatFlow publishes gold and silver
  prices per troy ounce; Sure converts each to grams and converts the threshold
  to the family's primary currency with Sure's exchange-rate model. The dated
  row is cached for one hour. If the live feed is unavailable, Sure uses
  ZakatFlow's published fallback defaults ($4,900 gold and $73 silver per troy
  ounce), converts them to the family currency, and labels the estimate as
  approximate. These values are not current market quotes. If currency
  conversion is unavailable too, no threshold/result is shown.
- The rate is 2.5% when the user confirms a lunar year (hawl) and wealth at or
  above Nisab. Sure currently asks the user to confirm hawl; it does not infer
  it from historical balances.
- Depository accounts (Sure's Cash) and Crypto accounts count at their current
  account balance. Investment accounts count at their current market value,
  except recognized gold and retirement subtypes that need a user answer.
- Gold is classified per account as investment/savings gold, personal-use
  jewelry, or a split. The user enters the included amount for a split. Under
  this preset, investment gold counts and personal-use jewelry is excluded.
- Retirement and trust accounts prompt for access/ownership. A user enters the
  accessible amount for a partial balance; inaccessible amounts are excluded.
  Retirement taxes, withdrawal penalties, and trust legal terms are not
  calculated automatically.
- Property is classified per account. A personal home and rental-property
  principal are excluded; rent already held in cash is counted in that cash
  account. Property held for sale and land banking are included at the recorded
  value. For another purpose the user chooses to include its recorded value or
  ignore it, with a scholar-review note in the UI.
- Every Vehicle account asks whether it is for personal use or trade/resale.
  Personal vehicles are excluded; trade/resale vehicles are included at their
  recorded value.
- Other Asset has no direct calculator input. The user chooses to include its
  current value as a general eligible asset or ignore it.
- Credit Card, Loan, and Other Liability accounts are shown in the review but
  not deducted. This follows the Shafi'i preset's `no_deduction` policy for
  liabilities; Sure does not ask for a debt deduction amount.
- Only account types that exist in the selected Sure scope appear. Import is
  not an asset type and is not shown as a category.

## Assumptions and known limits

- Account values use Sure's current account balance and family-currency
  conversion. This is a current estimate, not a historical Hawl ledger. A past
  import/edit is reflected when it changes the account data Sure exposes, but
  the app does not yet prove the balance stayed above Nisab for a lunar year.
- The calculator has no separate Sure account type for business inventory,
  receivables, livestock, agricultural output, debt owed to the user, or
  detailed company-share screening. Those are not inferred from unrelated
  account balances.
- Crypto is included at current balance according to this preset; staking,
  restricted crypto, purification, and coin-level screening are not assessed.
- Investment subtypes outside the recognized gold, retirement, and trust list are
  treated as market-valued investments under the preset. A mixed portfolio
  inside one account cannot be split by holding in this first version.
- Retirement questions are a simple accessible/partly accessible/inaccessible
  estimate; fees, tax on withdrawal, plan-specific restrictions, and the
  detailed ZakatFlow retirement inputs are not modeled.
- Property and vehicle purpose are self-reported. Joint ownership, ownership
  shares, business vehicles/property, rental expenses, and disputed cases are
  not modeled.
- Household totals are a report aggregation over accounts accessible to the
  signed-in user. They do not establish how Zakat liability should be divided
  among family members.
- Monthly estimates, scheduled payment tracking, Arabic translations, and
  scholar review are out of scope for this version.

## Technical behavior

The calculation and ZakatFlow Nisab read adapter live under
`app/models/zakats/`. The controller scopes account records through Sure's
existing accessibility, reporting, and finance-inclusion scopes. Per-account
answers are request parameters, so editing/importing account data is reflected
on the next visit without maintaining a duplicate Zakat balance table. No
account values or user identifiers are sent to ZakatFlow's price endpoint.

