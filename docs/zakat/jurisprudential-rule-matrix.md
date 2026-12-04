# CHK-02 — source comparison, research draft
Reviewed 2026-12-04. Three institutions; supporting pages are separate source records. No rule is active.

| Rule | Category | Source-specific findings | Status |
|---|---|---|---|
| R01 | nisab | MA: 87.48 g gold; 612.36 g silver.; ZC: Approximately 85 g gold or 595 g silver; selectable standard.; IR: 87.48 g gold or 612.36 g silver. | Draft |
| R02 | hawl | MA: Calculator describes assets held over a lunar year.; ZC: Hanafi endpoint exception to the maintained-threshold requirement; full exceptions need review.; IR: Describes a Hijri year after attaining the threshold. | Draft |
| R03 | cash | MA: Cash in bank, on hand and earmarked savings are listed.; ZC: Includes cash and banking balances, including business accounts.; IR: Cash is assessed alongside other eligible wealth. | Draft |
| R04 | liabilities | MA: Calculator lists borrowing, credit purchases and immediately due expenses.; ZC: Limits the input to debts intended to be repaid at Zakat payment.; IR: Discusses eligible upcoming principal and overdue payments; mortgage/student loan wording is narrower. Interest excluded from deductions. | Draft |
| R05 | rate | IR: Cash/net eligible wealth example uses 2.5%. | Draft |
| R06 | ownership | Engineering classification/safeguard; no religious determination asserted. | Draft |
| R07 | external_assets | Engineering classification/safeguard; no religious determination asserted. | Draft |
| R08 | missing_data | Engineering classification/safeguard; no religious determination asserted. | Draft |
| R09 | bullion | MA: Calculator includes gold and silver.; ZC: Bullion is a separate asset input.; IR: Gold and silver appear in eligible-wealth examples. | Draft |
| R10 | jewelry | ZC: Calculator includes used and unused gold/silver jewelry, excluding gemstones and other metals.; IR-JEWELRY: Describes Hanafi inclusion of gold/silver jewelry and differing exemptions for personal adornment in other schools. | Draft |
| R11 | property | IR-PROPERTY: Personal-use property is exempt; trade property is assessed on value; leased property on rental income. Long-term investment and changed intentions need separate review. | Draft |
| R12 | investments | ZC: Stocks and retirement funds have separate inputs; specific deduction guidance for retirement funds.; IR-INVESTMENT: Distinguishes resale shares from long-term shares; discusses underlying eligible assets and a conditional 25% proxy. | Draft |
| R13 | business | MA: Trade stock is an input.; ZC: Distinguishes regularly sold goods from non-rotating goods. | Draft |
| R14 | receivables | ZC: Includes due overdue amounts expected soon.; IR: Discusses debts owed to the user that are expected to be paid. | Draft |
| R15 | vehicle | Engineering classification/safeguard; no religious determination asserted. | Draft |
| R16 | crypto | IR-CRYPTO: Distinguishes monetary coins and resale tokens from utility tokens; uses anniversary valuation for eligible holdings. | Draft |
| R17 | pension | ZC: Retirement funds are an input; estimated taxes and conditional withdrawal penalties are discussed.; IR-PENSION: Distinguishes defined contribution arrangements from defined benefit/state pensions during employment. | Draft |
| R18 | other_assets | Engineering classification/safeguard; no religious determination asserted. | Draft |
| R19 | payments | Engineering classification/safeguard; no religious determination asserted. | Draft |

## Source register
- MA: https://www.muslimaid.org/what-we-do/religious-dues/zakah-guide-summary/ (search_result_reviewed)
- ZC: https://zakatcalculator.zaytuna.edu/ (page_reviewed)
- IR: https://www.islamic-relief.org.uk/giving/islamic-giving/zakat/zakat-calculator/ (page_reviewed)
- IR-PROPERTY: https://www.islamic-relief.org.uk/giving/islamic-giving/zakat/zakat-on-property/ (page_reviewed)
- IR-JEWELRY: https://www.islamic-relief.org.uk/giving/islamic-giving/zakat/zakat-on-jewellery/ (page_reviewed)
- IR-INVESTMENT: https://www.islamic-relief.org.uk/giving/islamic-giving/zakat/zakat-and-investment/ (page_reviewed)
- IR-CRYPTO: https://www.islamic-relief.org.uk/giving/islamic-giving/zakat/zakat-and-cryptocurrency/ (page_reviewed)
- IR-PENSION: https://www.islamic-relief.org.uk/giving/islamic-giving/zakat/zakat-and-pensions/ (page_reviewed)

## V3 verification note
2026-12-04: rechecked Zaytuna and Islamic Relief main calculators. Muslim Aid weights corroborated via indexed excerpts; full page unavailable. The exact policy-level rules for new wealth, total depletion and calendar/reset remain open. Asset-specific entries are research candidates, not executable rules. See calculation-policies.md for restricted implementation scope and activation conditions.

## V4 comparative disposition (supersedes earlier summaries where inconsistent)

| Rule | Evidence disposition | Comparison |
|---|---|---|
| R01 | disputed_parameters | MA and IR use 87.48/612.36 g; ZC uses approximately 85/595 g. No averaging. |
| R02 | disputed_conditions | ZC describes endpoint exception and maintained threshold; MA and IR describe lunar-year threshold. Reset and new wealth need review. |
| R03 | shared_principle | All three identify cash and bank savings as relevant; ownership, aggregation and Hawl still apply. |
| R04 | disputed_conditions | MA lists debts and due expenses; ZC limits debt input to intended payment; IR has short-term liability guidance. No universal deduction. |
| R05 | partially_corroborated | MA and IR publish 2.5% for qualifying wealth; ZC visible page does not explicitly state rate. |
| R09 | shared_principle | All three list gold/silver; purity, valuation and aggregation remain policy-specific. |
| R10 | disputed_conditions | ZC lists used and unused gold/silver jewelry; IR distinguishes personal adornment by school. MA calculator lists jewelry but not a full school comparison. |
| R11 | source_specific | IR differentiates personal residence, rental income and resale property; its long-term investment wording needs clarification. MA broad investment property statement is not sufficient to resolve this; ZC calculator does not specify property. |
| R12 | disputed_conditions | ZC lists permissible stocks at current value; IR distinguishes trading and long-term holdings, with conditional proxy; MA lists investments generally. |
| R13 | shared_principle | All three list trade stock; ZC distinguishes rotating goods from occasional sales. Valuation details not harmonized. |
| R14 | disputed_conditions | ZC specifies overdue amounts due and expected soon; IR lists expected receivables; MA calculator details require further review. |
| R15 | insufficient_evidence | Vehicle-specific treatment not established across sources. Collect purpose; no automatic inclusion or exclusion. |
| R16 | source_specific | IR distinguishes monetary coins, resale tokens and utility tokens; no matching three-source rule verified. |
| R17 | disputed_or_incomplete | ZC describes retirement assets and conditional deductions; IR pension guidance requires recheck; MA lists pension funds broadly. |
| R18 | unsupported | Specialized agricultural, livestock and other assets require separate research. |
| R19 | engineering_only | Record payments separately; no automatic religious payment allocation. |
| R06 | engineering_only | Verify beneficial ownership separately from access permissions. |
| R07 | engineering_only | Collect external assets and prevent duplicate counting. |
| R08 | engineering_only | Unknown is not zero; block unsupported definitive totals. |

Sources: https://www.muslimaid.org/zakat-calculator/ (accessible official alternative); https://zakatcalculator.zaytuna.edu/; https://www.islamic-relief.org.uk/giving/islamic-giving/zakat/zakat-calculator/ and asset pages in registry. The MA full guide still failed to open. No claim of unanimous jurisprudential consensus or external approval. All religious execution remains disabled.
