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
- [Gold API](https://gold-api.com/docs) supplies the live XAU (gold) and XAG
  (silver) spot prices used for Nisab. Sure calls only the public symbol
  endpoints and does not send account information.
- [ZakatFlow's methodology contribution notes](https://github.com/naheed/zakah/blob/main/apps/web/docs/CONTRIBUTING_METHODOLOGY.md)
  say methodology presets are awaiting audit. The UI discloses this; this
  feature is not a fatwa or scholar-certified calculator.
- [Muslim Aid's Zakat guidance](https://www.muslimaid.org/what-we-do/religious-dues/zakat/)
  and [Islamic Relief's Zakat FAQ](https://islamic-relief.org/zakat-faq/)
  provide additional context on Nisab, the lunar year, eligible wealth, and
  differences in jewelry and investment treatment. They do not establish that
  every school uses one identical rule.
- [SeekersGuidance's Shafi'i answer on the Zakat date](https://seekersguidance.org/answers/zakat-shafii-fiqh/can-a-persons-zakat-date-change-is-zakat-due-before-puberty-shafii/)
  explains that the Zakat year begins when Nisab is reached. The Shafi'i
  treatment used here restarts the estimate if eligible wealth falls below
  Nisab during the year.
- [SeekersGuidance's Shafi'i answer on debts](https://islamqa.org/shafii/qibla-shafii/33932/zakat-debts-zakat-and-sadaqa/)
  describes the relied-upon Shafi'i position that debts do not exempt a person
  from Zakat on qualifying wealth. The calculator's default therefore does not
  deduct liabilities.

## Implemented rules and Sure mapping

- The default Nisab is 85 g of gold, as in the Shafi'i preset. Users may select
  the preset's 595 g silver alternative. Sure reads live XAU/XAG prices from
  Gold API per troy ounce in USD, converts each to grams with
  1 troy ounce = 31.1034768 grams, and converts the threshold to the family's
  primary currency with Sure's dated exchange-rate model. The provider does not
  quote ILS directly, so USD/ILS conversion always goes through Sure's own
  rates. `Zakat::MetalPriceService` maintains independent shared gold and
  silver caches in Redis. Sidekiq refreshes prices every five minutes by
  default. Only source timestamps strictly less than three hours old are
  usable, including weekends and market closures. Failed requests preserve
  the last valid quote without renewing its timestamp. A missing or expired
  metal blocks only calculations using that metal. Users may enter a current
  price with explicit currency and unit for their own calculation session;
  these prices never enter the shared cache. Completed assessments retain
  exact price and calculation snapshots. See [metal-price integration and
  configuration](zakat-metal-prices.md).
- The rate is 2.5% when eligible wealth is at or above Nisab and the recorded
  history establishes a Hawl. Sure estimates one lunar year as 354 days. It
  reads stored daily `Balance` snapshots for every currently included asset,
  reconstructs the combined eligible value day by day, and restarts the count
  after any recorded day below the selected Nisab. It shows the history start
  for each included account and automatically withholds a due amount when
  history is too short or incomplete.
- The Hawl estimate compares historical balances with the Nisab value as of
  today. It does not fetch a daily historical gold/silver price series, convert
  the estimate to an exact Hijri anniversary, or model every movement of
  separately acquired wealth. A 354-day count and today's Nisab are stated
  estimates, not a definitive religious ruling.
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
- Credit Card, Loan, and Other Liability accounts each show a multiple-choice
  question. The Shafi'i preset's default is to leave the liability undeducted.
  Users may instead apply a personal adjustment for the full recorded balance
  or an amount they enter. Any chosen deduction is subtracted from eligible
  wealth and included as a negative line in the breakdown. This override is not
  the preset rule; the UI asks users to verify it with a qualified scholar.
- Only account types that exist in the selected Sure scope appear. Import is
  not an asset type and is not shown as a category.

## Assumptions and known limits

- Current account values use Sure's latest balance and family-currency
  conversion. The Hawl check uses stored account balance snapshots. If an
  account has no snapshot at least 354 days ago, a required currency conversion
  is missing, or the latest stored value no longer matches the current account
  balance, Sure reports insufficient history and withholds the due estimate.
- The estimate treats the currently selected account-purpose choice and any
  custom debt adjustment as applying proportionally to that account's past
  balance history. It cannot distinguish when individual deposits, new
  holdings, or partial ownership portions were acquired.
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
- Multiple-choice asset clarifications are shown for categories present in the
  selected scope and for individual accounts that need a purpose/access answer.
  An empty profile scope has no asset questions to display; users can select a
  different profile or family view.
- Monthly estimates, scheduled payment tracking, Arabic translations, and
  scholar review are out of scope for this version.

## Technical behavior

The calculation and metal-price adapters live under `app/models/zakats/`. The
controller scopes account records through Sure's existing accessibility,
reporting, and finance-inclusion scopes. Per-account answers are request
parameters, so editing/importing account data is reflected on the next visit
without maintaining a duplicate Zakat balance table. The only outbound price
requests are the symbol-only `/price/XAU` and `/price/XAG` calls; no account
values or user identifiers are sent to the price provider.
