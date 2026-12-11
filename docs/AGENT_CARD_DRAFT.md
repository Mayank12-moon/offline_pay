# Agent Card draft (copy into the official one-page template; keep it matching the deck)
I have not seen the official template, so field names below are generic. Rename to match.

- Name: Offline Pay Fraud Triage Agent
- Purpose: scores settled offline payments for risk and holds risky ones for human review.
- Users: shopkeepers, first-time digital payers, the review team.
- Model: logistic regression, 8 features, about 10 numbers in model.json. Why: tiny, explainable, runs
  on a phone offline, no cost, no data leaves the system.
- Training data: synthetic only.
- Inputs: payment amount, wallet size, daily and total spent, payment count, burst and shops-today counts.
- Outputs: risk score, band (ok, review, high) and up to 3 plain-language reasons.
- Tools and APIs: its own server only. No external APIs.
- Autonomy: it can only HOLD a payment. It can never reject, block, or move money.
- Human oversight: a person approves or rejects every held payment before it is final.
- Consent: optional. Without it, payments over Rs 200 go to a person instead.
- Logging: every decision is in a hash-chained audit log.
- Known failure modes: false alarms, missed fraud, unproven on real data.
- Limits: no real bank, no real UPI, synthetic accuracy numbers only.
