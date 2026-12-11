# Offline Pay

**A QR payment wallet that works with no network, for small vendors and first-time digital payers.**
Shops verify payments offline and settle later. A small, explainable AI model can only *hold* a risky
payment, and a person decides. Built for CodeRelay 5.0 (IIT Bhubaneswar), **AI for Bharat**, sub-track
**03 FinTech & Financial Inclusion**.

> **This is a simulation.** The bank, the UPI PIN and the money are fake. There is no real money, no real
> personal data, no API keys and no paid service anywhere in this repository.

---

## Contents
1. [The problem and the last user](#1-the-problem-and-the-last-user)
2. [What Offline Pay does](#2-what-offline-pay-does)
3. [How it works](#3-how-it-works)
4. [The AI: what it does and does not do](#4-the-ai-what-it-does-and-does-not-do)
5. [Pillars](#5-pillars-privacy--consent-is-compulsory)
6. [Failure design](#6-failure-design)
7. [Run it](#7-run-it-windows)
8. [Project layout](#8-project-layout)
9. [Server API](#9-server-api)
10. [Testing](#10-testing)
11. [Scale and cost](#11-scale-and-cost)
12. [Security notes and known limits](#12-security-notes-and-known-limits)
13. [Roadmap to a real pilot](#13-roadmap-to-a-real-pilot)
14. [Docs](#14-docs)
15. [Credits](#15-credits)

---

## 1. The problem and the last user

The last user in the line is the **small vendor**: a canteen owner or stall keeper, and the first-time
digital payer who buys from them. They often have a basic phone, a weak signal and a language most apps
do not speak.

What we heard from **2 canteen owners and 5 other vendors**:
- They take payment by UPI or cash.
- Cash is sometimes misplaced, and totals are sometimes miscalculated by hand.
- UPI fails when the network does, so the sale is lost or taken in cash.
- They asked for a system that can replace cash and still work on a low network.

Offline Pay is built around that brief. It is a first step for **small sales within limits**
(Rs 500 per payment), not a replacement for banks or UPI.

## 2. What Offline Pay does

**For the customer**
- Create a wallet from a (simulated) bank account. Pay a shop by scanning its QR, or by typing a short
  **Bill ID** if the camera or QR fails.
- Works with **no internet on either phone**.
- Assisted mode (**Help me pay**): a helper can stand by, the bill is read aloud, and the customer always
  types their own PIN.
- 7 languages: English, Hindi, Odia, Bengali, Tamil, Telugu, Marathi, with read-aloud where the phone has a voice.
- A plain-language failure screen in the user's language ("not enough balance", "wrong PIN", "wallet
  expired", ...) with a **Report a problem** button.
- See why a payment was held and what the reviewer decided (**My payment reviews**).
- Consent controls, data export and account deletion (**My privacy and data**).

**For the vendor**
- Show a bill QR. See "Payment received" instantly, with no network.
- **Today summary**: total received, number of payments, number waiting to sync. No hand counting.
- Sync later when the network is back. Repeating a sync is safe.
- An advisory on-device warning if a payment looks unusual (the shop owner decides).

**For the reviewer (admin web page)**
- Queue of held payments with the AI's plain-language reasons. Approve or reject. Unblock wallets.
- Reports from users, the audit log and a feedback export.

## 3. How it works

```
 Customer phone                 Shop phone                       Server (simulated bank)
 ┌────────────────┐  bill QR   ┌────────────────┐   sync later   ┌──────────────────────────┐
 │ wallet + key   │◄───────────│ shows bill     │───────────────►│ verifies signatures      │
 │ (PIN-encrypted)│  payment   │ verifies the   │                │ settles, checks limits   │
 │ pays offline   │───────────►│ payment OFFLINE│◄───────────────│ AI scores → hold / pass  │
 └────────────────┘    QR      └────────────────┘  blocklist +   │ human reviews held cases │
                                                    decisions     │ hash-chained audit log   │
                                                                  └──────────────────────────┘
```

1. **Wallet certificate.** When a wallet is created, the server signs a certificate (owner, wallet public key,
   amount loaded, expiry). The wallet's private key stays on the phone, encrypted under the user's PIN
   (and kept in the Android Keystore through `flutter_secure_storage`, with a fallback).
2. **Pay.** The customer scans the shop's bill (shop, bill number, amount). The wallet signs a payment
   that links to its previous payment (a hash chain) and shows it as a QR.
3. **Verify offline.** The shop checks the server's signature on the certificate, the wallet's signature on
   the payment, expiry, limits and the bill. No network is needed.
4. **Settle.** On sync, the server re-checks everything using **its own records**, not the customer app's
   numbers, then credits the shop or holds the payment.
5. **Double spending.** Spending the same money twice offline cannot be fully prevented, only limited and
   detected. Shops exchange signed evidence, the server catches it at sync, blocks the wallet and rejects the
   second payment. Exposure is capped by the limits below.

**Limits:** Rs 500 per payment, Rs 1,000 per day, Rs 2,000 wallet maximum, 7-day wallet expiry.

## 4. The AI: what it does and does not do

- A small **logistic regression** (8 features, about 10 numbers) scores each payment at settlement.
  Features: amount vs the per-payment limit, amount vs the day's total, wallet usage, round amount, near the
  cap, new wallet, burst of payments, many shops.
- It returns up to 3 **plain-language reasons** ("the amount is high for this wallet", ...), shown in the
  user's language.
- It **never blocks or rejects a payment by itself.** A risky score holds the payment and opens a case; a
  person approves or rejects it. Every step is written to a hash-chained audit log.
- The same model file runs on the shop's phone (`risk.dart`) as an **offline, advisory** warning.
- **Why this model:** it is tiny, explainable, free, runs on a basic phone and keeps data inside the system.
- **Thresholds:** hold for review at score ≥ 0.35; flagged high at ≥ 0.75.
- **Consent:** the AI check is optional. Without that consent, payments over Rs 200 go to a person instead.
- **Learning:** human decisions can be exported (`export_feedback.py`) for a later retraining. The model is
  **not** retrained automatically.

> The model is trained on **synthetic data only**. On that data it catches about 99% of the risky cases it
> was built to find, at about 9 false alarms per 1,000 normal payments. These numbers are **not** evidence of
> real-world accuracy. A real pilot needs real, labelled cases.

## 5. Pillars (Privacy & Consent is compulsory)

| Pillar | Where in the journey | Why it fails without it |
|---|---|---|
| **Privacy & Consent** | Sign-up, Account > My privacy and data. We keep name, phone, wallet and payment records. Payments consent is required; AI check is optional; export, delete and withdraw at any time. Reviewers see only case details. | The AI would profile people who never agreed. If someone declines, payments over Rs 200 go to a person. |
| **Inclusive Access** | Pay tab > Help me pay. 7 languages, read-aloud, typed Bill ID, assisted mode (the helper never sees the PIN). | A low-literacy or non-English payer cannot finish a payment or cannot tell if it worked. |
| **Low-bandwidth & Offline** | Pay and Shop tabs. Pay and verify with no data; queue on the shop phone; sync later without loss. | The sale is lost the moment the network drops, which is the problem we start with. |
| **Auditability & Human Oversight** | Sync and review. The AI can only hold; a person decides; hash-chained log; the user sees the reason. | A wrongly blocked real payment could not be explained or undone, and vendors would stop trusting it. |
| **Scale & Operations** | Server. Rate limits, backup and restore, measured throughput, Rs 0 pilot cost, rollout plan. | A lunch rush or a lost server file would stall every stall at once. |
| *Interoperability* | **Not built.** The bank and UPI are simulated. | n/a. We say so plainly. |

## 6. Failure design

| Likely failure | What the system does | What the user sees |
|---|---|---|
| Network drops during sync | Payments stay queued on the shop phone. Sync can be repeated; duplicates are ignored, so nothing is lost or paid twice. | "Try again"; the queue still shows the waiting payments. |
| AI wrongly flags a real payment | The payment is held, never rejected. A person decides; an admin can unblock a wallet. Every step is logged. | The customer sees the reason and decision in My payment reviews; the vendor sees "held". |
| Same wallet spent twice offline | Shops catch it; the server catches it at sync, blocks the wallet and rejects the second payment. Exposure is capped at Rs 500 per sale and Rs 2,000 per wallet. | A plain-language failure screen with Report a problem. |

Also handled: wrong PIN (3 tries, then lock), expired wallet (renew online), declined AI consent (a person
checks bigger payments), camera or QR failure (typed Bill ID). The drills to run and record are in
[`docs/FAILURE_DRILL_LOG.md`](docs/FAILURE_DRILL_LOG.md).

## 7. Run it (Windows)

Requirements: Python 3.10+, Flutter (stable) with the Android SDK, an Android phone on the same Wi-Fi.

**Server** (Command Prompt):

```
cd /d C:\offline_pay\server
python -m pip install -r requirements.txt
python -m unittest test_bharat test_server
set OFFLINE_PAY_ADMIN_KEY=choose-a-long-secret
python server.py
```

It prints an address such as `http://192.168.1.5:8000`. Admin page: `http://localhost:8000/admin?key=<your key>`.
**Set your own admin key** before demoing on any shared network. The default `admin` prints a warning.

**App:**

```
cd /d C:\offline_pay\app
setup_windows.bat
flutter build apk --release
```

`setup_windows.bat` creates the Android project, adds the packages, allows camera/internet/voice, sets
minSdk 24 and runs `flutter test`. The APK is at `app\build\app\outputs\flutter-apk\app-release.apk`; send
it to the phone and install it. In the app: Account tab, enter the server address, Connect.

Build from `C:` if the project sits on another drive; a Kotlin incremental-cache error can appear when the
project and the Flutter cache are on different drives. Details are in [`app/SETUP.md`](app/SETUP.md).

**Optional server tools:**

| Tool | Command |
|---|---|
| Backup / restore (integrity-checked) | `python backup.py backup` / `python backup.py restore <file>` |
| Test HTTPS (self-signed) | `python make_cert.py` then `python server.py --https` |
| Export human decisions | `python export_feedback.py` (writes `feedback.csv`) |
| Regenerate the Dart model | `python make_dart_model.py` |
| Load test (local) | `python bench_scale.py` |

## 8. Project layout

```
offline_pay/
├── server/                 Python FastAPI + SQLite (simulated bank, settlement, AI, admin)
│   ├── server.py           API, settlement, consent, audit log, admin page, rate limits
│   ├── agent.py, model.json   the triage model and its weights
│   ├── backup.py, make_cert.py, export_feedback.py, make_dart_model.py, bench_scale.py
│   └── test_server.py, test_bharat.py   49 tests
├── app/                    Flutter Android app (package: offline_pay)
│   ├── lib/core.dart       wallet, shop, signatures, limits, Bill ID, ledger
│   ├── lib/main.dart       screens: Pay, Shop, Account, failure and report flows
│   ├── lib/screens.dart    assisted mode, privacy, payment reviews
│   ├── lib/ui.dart         theme and widgets (earthy design)
│   ├── lib/i18n*.dart      7 languages
│   ├── lib/risk*.dart      the same model, running on the shop phone
│   ├── lib/store.dart      Android Keystore storage for the wallet
│   ├── lib/voice.dart      read-aloud
│   ├── setup_windows.bat, patch_android.py, SETUP.md
│   └── test/               unit and widget tests
└── docs/                   pitch text, agent card, demo script, vendor sheet, drills, checklist
```

## 9. Server API

| Area | Endpoints |
|---|---|
| Account | `POST /signup`, `POST /login`, `GET /info`, `GET /bank` |
| Wallet | `POST /wallet/create`, `POST /wallet/topup`, `POST /renew` |
| Shop | `POST /sync`, `POST /payout` |
| AI | `GET /model` |
| Privacy | `GET /consent`, `POST /consent/{purpose}/{action}`, `GET /me/export`, `POST /me/delete` |
| Support | `POST /report`, `GET /reports`, `POST /sms/simulate` (HELP, STATUS, REPORT; simulated, no SMS gateway) |
| Admin | `GET /admin`, `GET /admin/cases`, `POST /admin/cases/{id}/decide`, `POST /admin/wallets/{wallet}/unblock`, `GET /admin/audit`, `GET /admin/reports`, `POST /admin/reports/{id}/resolve`, `GET /admin/feedback` |

Sign-up, login, report and SMS routes are rate-limited per client address.

## 10. Testing

- **Server:** `python -m unittest test_bharat test_server` runs 49 tests (signatures, limits, double spend,
  consent, deletion, audit chain, reports, rate limits, backup and restore).
- **App:** `flutter test` runs unit tests for the wallet, Bill ID, model parity with the server, and widget
  tests.
- **Status:** all server tests pass. In the last app test run **3 widget tests failed** (the logic tests
  passed). Check `flutter test` output on your machine; the APK can still be built.
- **Failure drills** (airplane mode mid-sync, double spend, wrong PIN, expired wallet, declined consent):
  [`docs/FAILURE_DRILL_LOG.md`](docs/FAILURE_DRILL_LOG.md).

## 11. Scale and cost

`bench_scale.py` settled 1,200 payments in about 0.5 s on one laptop (single process, SQLite), roughly
2,600 payments per second including signature checks and AI scoring. It uses an in-process test client with
no network, so treat it as a local benchmark, not a capacity claim. A campus of 5,000 people paying 5 times a
day is 25,000 payments, which is seconds of work. Round 1 cost is Rs 0 (a laptop or a free-tier host).

**Rollout idea:** one canteen with 3 to 5 vendors, then the whole campus, then a nearby market, with a person
reviewing held payments every day.

## 12. Security notes and known limits

Read these before you trust anything here.

- **Simulation only.** The bank, UPI and KYC are fake. Interoperability with real systems is not built.
- **Plain http** on a local network by default. Tokens and the simulated PIN are readable by anyone on the
  same network. Use a private hotspot for demos. A pilot needs real TLS.
- **Admin page:** protect it with your own `OFFLINE_PAY_ADMIN_KEY`; the key is passed in the URL in this
  prototype.
- **Wallet PIN:** the wallet key is encrypted under a PIN-derived key (PBKDF2, 20,000 rounds) and stored in
  the Android Keystore through `flutter_secure_storage`. A short PIN can still be brute-forced if the phone's
  data is extracted. The Rs 2,000 wallet cap limits the damage.
- **Offline limits are self-reported by the customer app.** The server re-checks at sync, but until then the
  vendor carries the risk. Maximum exposure: Rs 500 per sale, Rs 2,000 per wallet.
- **Shop names are first-come.** A pilot needs server-issued shop ids.
- **SMS desk** trusts the phone number and is a simulation.
- **Audit log** is tamper-evident (hash chain), not tamper-proof; it lives in the same database.
- **Model:** trained on synthetic data; about 9 false alarms per 1,000 normal payments; not retrained
  automatically.
- **Translations** (Hindi, Odia, Bengali, Tamil, Telugu, Marathi) were written by an AI and need review by
  native speakers. Read-aloud depends on voices installed on the phone (Odia often has none).
- Some error messages from `core.dart` and the server are still English.
- If a shop declines a payment after the customer has paid, the customer has to pay again.
- Not legal or financial advice. Real money needs RBI-authorised or sponsor-bank arrangements.

## 13. Roadmap to a real pilot

1. Run under a **sponsor bank or an RBI-authorised partner**; this project would not hold customer funds.
2. Real TLS, short-lived tokens, a stronger PIN scheme and server-issued shop ids.
3. Real UPI/bank APIs (Interoperability), and a real SMS gateway with sender verification.
4. Collect real, consented, labelled cases and retrain the model; review the false-alarm rate with vendors.
5. Native-speaker review of all languages; test on low-end phones.
6. A vendor-side exposure limit and a reserve for rejected payments.

## 14. Docs

| File | What it is |
|---|---|
| [`docs/PITCH_DECK_TEXT.md`](docs/PITCH_DECK_TEXT.md) | Text for the five required pitch slides |
| [`docs/AGENT_CARD_DRAFT.md`](docs/AGENT_CARD_DRAFT.md) | Draft for the one-page Agent Card |
| [`docs/DEMO_SCRIPT.md`](docs/DEMO_SCRIPT.md) | 3-minute demo: one journey and one failure path |
| [`docs/VENDOR_INTERVIEW_SHEET.md`](docs/VENDOR_INTERVIEW_SHEET.md) | Questions for vendor interviews |
| [`docs/FAILURE_DRILL_LOG.md`](docs/FAILURE_DRILL_LOG.md) | Failure drills to run and record |
| [`docs/REPO_CHECKLIST.md`](docs/REPO_CHECKLIST.md) | Checks before making the repo public |

## 15. Credits

- Team: **[your team name]**: [names]
- Built for CodeRelay 5.0, Web and Design Society, IIT Bhubaneswar (AI for Bharat).
- Built with AI assistance (Claude by Anthropic) for code and documentation, then tested and reviewed by the team.
  *(Keep this line only if it is true for you, and follow the event's rules on AI use.)*
- Libraries: Flutter, `mobile_scanner`, `qr_flutter`, `cryptography`, `flutter_secure_storage`,
  `shared_preferences`, `flutter_tts`; Python FastAPI, `cryptography`, SQLite.

**License:** add a license file before making the repo public (MIT is a common choice for a hackathon).
