# Zakat prototype

The first interactive prototype is available at `/zakat`. It demonstrates the
introduction, individual/family scope, asset review, clarification prompts and
calculation screens. Every amount is mock USD data. It does not read or change
Sure accounts.

## Research notes

- [Muslim Aid's Zakat guidance](https://www.muslimaid.org/what-we-do/religious-dues/zakat/)
  describes gold and silver Nisab measures, a lunar year, 2.5% for eligible
  wealth, and distinctions such as a home used for living versus a second home.
- [Islamic Relief's Zakat FAQ](https://islamic-relief.org/zakat-faq/) describes
  the gold and silver Nisab choices, includes cash-equivalent assets, explains
  that jewelry treatment varies by school, and distinguishes trade shares from
  long-term investment shares.
- [Islamic Relief's 2026 calculation guide](https://islamic-relief.org/news/how-to-calculate-and-pay-zakat/)
  describes calculating on the Hawl date, 2.5% for qualifying wealth, and
  examples of near-term debt deductions.
- [Zaytuna College's Zakat distribution policy](https://zaytuna.edu/files/galleries/zakat-external-policy.pdf)
  uses its own gold and silver Nisab weights. It is an institutional policy,
  not a complete personal-wealth calculator, so the prototype does not infer
  household rules from it.

These sources do not make every method identical. In particular, Nisab weights,
jewelry, investment shares, property and debt treatment can vary. The prototype
therefore asks the user to enter eligible amounts instead of silently choosing
a ruling. Its sample Nisab values ($5,000 gold and $1,000 silver) are arbitrary
demo values and must not be used for a real calculation.

## Prototype behavior and limits

- The individual choice labels the signed-in profile; the family choice uses a
  separate sample total. Neither option reads account records yet.
- Cash is marked ready. The other categories ask the user to choose a treatment
  and, where needed, enter a qualifying amount. The demo offers jewelry, trading
  versus long-term investment, property purpose, and near-term debt choices.
- The final screen applies 2.5% only when the entered net amount meets the
  selected sample threshold and the user confirms a full lunar year.
- This prototype does not fetch live commodity prices, calculate lunar dates,
  validate historic balances, or decide whether an asset remained above Nisab
  throughout the year. It does not cover business inventory, livestock,
  agriculture, retirement/pension assets, money owed to the user, or detailed
  company-level share screening.
- Real account integration and a final rule set are intentionally deferred
  until the owner chooses account visibility, Nisab basis, jewelry, investment,
  property and debt policies.
