# Offline Pay: offline payments with human-checked AI fraud triage (prototype)

Track: AI for Bharat, sub-track 03 FinTech and Financial Inclusion.
Everything here is a SIMULATION. The bank, the UPI PIN and the money are fake. No real money,
no real personal data, no API keys, no paid services.

## The problem and the last user
A small shopkeeper or street vendor in a place with weak or no mobile data, and a first-time digital
payer who is afraid of being cheated, can lose a sale because a payment cannot be confirmed, or lose
money to fraud. Offline Pay lets a customer pay by QR with no internet on either phone. The shop checks
the payment offline and settles it later when a network is back. First pilot: canteens and shops on
one campus Wi-Fi.

## What the AI does (and does not do)
- A small logistic-regression model scores each payment at settlement (8 features, synthetic training data).
- It explains its score with up to 3 plain-language reasons, shown in 7 languages.
- It NEVER blocks or rejects a payment by itself. A risky score holds the payment and opens a case. A person
  approves or rejects it on the admin page. Every step goes into a hash-chained audit log.
- The same model file is on the shop's phone, so it can warn "this looks unusual, accept anyway?" offline.
  That warning is advisory. The shop owner decides.
- Metrics from the synthetic data (recall about 0.99, false alarms about 0.9%) are NOT evidence of
  real-world accuracy. A real pilot would need real labelled cases.

## Pillars (Privacy and Consent is compulsory)
| Pillar | Where in the journey | What happens without it |
|---|---|---|
| Privacy and Consent | Signup, Account > My privacy and data | Required consent for payments, optional consent for AI checks. Without the AI consent, payments over Rs 200 go to a person. Export and delete my data. |
| Inclusive Access | Pay tab > Help me pay | 7 languages (English, Hindi, Odia, Bengali, Tamil, Telugu, Marathi), read-aloud, pay by typing a Bill ID when the camera fails, assisted mode where the helper may stand by but the person types their own PIN, and the helper is logged where the person can see it. |
| Low-bandwidth and Offline | Pay and Shop tabs | Verification and the risk warning work with no internet. Payments queue on the shop's phone and sync later without loss. Repeated sync is safe (duplicates are ignored). |
| Auditability and Human Oversight | Server admin page, Account > My payment reviews | A person decides every held payment. The user can see why and what was decided. Hash-chained audit log. |
| Scale and Operations | Server | See "Scale" below. |
| Interoperability | Not built | Future: UPI and bank APIs. The bank here is simulated. We say this plainly. |

## Run it (Windows, Command Prompt)
Server:

    cd /d D:\offline_pay\server
    python -m pip install -r requirements.txt
    python -m unittest test_bharat test_server
    python server.py

It prints an address like http://192.168.1.5:8000. Admin page: http://localhost:8000/admin?key=admin
(change the admin key before any real use; see server.py).

App: see app\SETUP.md (run app\setup_windows.bat).

## Scale (measured on one laptop, single process, SQLite)
bench_scale.py settled 1,200 payments in about 0.5 s (about 2,600 payments per second including
signature checks and AI scoring). A campus of 5,000 people paying 5 times a day is 25,000 payments,
a few seconds of work for this server. These are rough numbers from one machine, not a promise.
Running cost for the pilot: Rs 0 (college PC or a free-tier VM). Rollout idea: one canteen,
then one campus, then one nearby market, with a person reviewing held payments daily.

## Known limits (please read)
- Bank, UPI and KYC are fake. Interoperability with real systems is not built.
- The app code for Hindi, Odia, voice, assisted mode and the new screens was written without being
  compiled by the author's tools. It must be built and tested on a real phone. Error messages that
  come from core.dart and the server are still English.
- Hindi, Odia, Bengali, Tamil, Telugu and Marathi text was written by an AI and needs review by native
  speakers. Read-aloud depends on the voices installed on the phone (Odia often has none); the text still shows.
- Paying with a typed Bill ID or a pasted payment code still needs the same offline checks, but the paste
  route needs some way to move text between phones (for example Bluetooth sharing); the QR route needs none.
- The model was trained on synthetic data only.
- Offline double spending is limited and detected, not prevented. The server catches it at sync.
- If a shop declines a payment after the customer paid, the customer has to pay again.
- Plain http on a local network. The wallet key is PIN-encrypted, not in Android Keystore.
- This is not legal or financial advice. Real money needs RBI authorisation or a licensed partner.

## Added in this version
- Earthy design: brand mark, serif amounts, one main action per screen, drawn stall illustration, success animation with haptics and sound.
- Vendor daily summary (Shop tab: today's total, payment count, waiting to sync).
- Failed-payment screen in plain language (7 languages) with a Report a problem button; reports go to Admin > reports (`/admin/reports`).
- Simulated SMS help desk: `POST /sms/simulate` (HELP, STATUS, REPORT). No real SMS gateway.
- Wallet key stored in the Android Keystore (flutter_secure_storage), with fallback.
- Server: per-IP rate limits, `backup.py` (backup/restore with integrity check), optional `--https` (`make_cert.py`), `OFFLINE_PAY_ADMIN_KEY`, `export_feedback.py` (human decisions to CSV; the model is not auto-retrained).
- Model limits: trained on synthetic data; about 9 false alarms per 1000 normal payments; not real-world evidence.
- Docs: vendor interview sheet, repo checklist, failure drill log, demo script, pitch text, agent card.

## Honest status
The Python server is tested (49 tests). The Dart app has not been compiled by me; run `app\setup_windows.bat`, then `flutter test` and `flutter build apk --release`. Translations need native-speaker review.
