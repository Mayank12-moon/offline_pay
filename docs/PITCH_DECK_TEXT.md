# Pitch deck text (5 slides for the official template, max 10). Fill the template with this.

## Slide 1. Problem and last user
- Last user: a small canteen/stall vendor on a weak network who loses sales when payments cannot be confirmed, and the first-time digital payer who pays them. (Add one number from your vendor interviews.)
- Today: a payment cannot be confirmed without data, so the sale is lost or done in cash. Fraud and
  mistakes have no clear review path, and many people cannot read the app's language.
- Pilot: canteens and shops on one campus.

## Slide 2. User journey (with assisted mode)
1. Sign up, read consent in your language (required payments consent, optional AI-check consent).
2. Load a wallet from a (simulated) bank account.
3. Shop shows a bill QR. Customer scans and pays offline. Shop verifies offline. The shop's phone may warn
   "unusual payment".
4. Assisted mode: a helper stands by, the bill is read aloud, the customer types their own PIN, the helper
   is logged.
5. Later with a network: shop syncs. Normal payments settle. Risky ones are held for a person.
6. Customer sees "My payment reviews": why, and what a person decided.

## Slide 3. Pillar map (5 pillars; Interoperability is not claimed)
- Privacy and Consent (compulsory): signup and Account. Fails without it because the AI check would use
  data people never agreed to. Export, delete, withdraw.
- Inclusive Access: 7 languages, read-aloud, Help me pay, and a typed Bill ID when the camera or QR fails. Fails without it because low-literacy users cannot complete a payment.
- Low-bandwidth and Offline: pay and verify with no data; sync without loss. Fails without it because the
  sale is lost.
- Auditability and Human Oversight: the AI only holds, a person approves; hash-chained log; user status
  view. Fails without it because an automatic rejection of a real payment cannot be undone.
- Scale and Operations: about 2,600 payments per second measured on one laptop; Rs 0 pilot cost; rate limits, DB backup/restore (tested), optional HTTPS, vendor daily summary, in-app Report a problem, simulated SMS help desk.

## Slide 4. Failure drill (3 likeliest failures)
1. Network drops mid-sync: payments stay queued on the shop's phone; repeating sync is safe (duplicates
   ignored).
2. Fraud model wrongly flags a real payment (it is wrong sometimes): payment is held, not rejected; a person
   decides; the user sees why; wallet appeals can be unblocked by an admin.
3. Someone spends the same wallet twice offline: detected by shops that meet both payments, or at sync;
   wallet is flagged and blocked; the second payment is rejected with an audit record.
4. Customer's payment fails (wrong PIN, expired wallet, no balance): a plain-language screen in their language says what to do and offers Report a problem; a person sees it in the admin queue.
Also: user declines AI consent, so payments over Rs 200 go to a person.

## Slide 5. Architecture and feasibility
- Phone: Flutter app, Ed25519-signed offline payments, small risk model on device, 7 languages, TTS, wallet key in Android Keystore.
- Server: Python FastAPI + SQLite, Ed25519 certificates, logistic-regression triage on SYNTHETIC data,
  case queue with human decision, audit chain.
- Cost: free tools only. Data: synthetic only.
- Build first: one campus canteen. Risks: model accuracy unproven on real data; no real UPI link yet;
  translations need native review. Model limits: about 9 false alarms per 1000 normal payments on synthetic data; human decisions are exported for later retraining, not auto-retrained.
- Regulation: Round 1 is a simulation. A pilot would run under a sponsor bank or RBI-authorised partner; we would not hold customer funds.
- Rollout: canteen, then campus, then a nearby market, with daily human review of held payments.
