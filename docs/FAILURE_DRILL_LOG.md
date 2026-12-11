# Failure drill log (fill in during testing; attach to the pitch as evidence)
Date: ____  Tester: ____  Build: ____  Server: http / LAN

| # | Drill | Steps | Expected | What happened | Pass? |
|---|---|---|---|---|---|
| 1 | Network drops mid-sync | Shop has 2 pending payments. Tap Sync, switch on airplane mode while it runs. Turn network on, Sync again. | Nothing lost; no double credit; second sync settles | | |
| 2 | Double spend | Customer pays shop A and shop B from one wallet while offline, then both sync | Second payment rejected; wallet blocked; audit entry | | |
| 3 | Wrong PIN x3 | Enter a wrong PIN three times | Wallet locks; failure screen explains in plain words | | |
| 4 | Expired wallet | Use a wallet past its expiry (set clock or use test) | Payment refused; screen says renew; Renew works online | | |
| 5 | AI consent declined | Sign up with only required consent; pay over Rs 200; sync | Payment goes to a person (no_ai_consent) | | |
| 6 | Risky payment | New wallet pays Rs 500 round amount | Shop warns; sync says held; admin approves; customer sees decision | | |
| 7 | Report a problem | Trigger a failure, tap Report a problem | Appears under Admin > reports; text hidden after account delete | | |
| 8 | Camera / QR fails | Pay using the typed Bill ID | Payment accepted by shop | | |
| 9 | Server restore | Run backup.py backup, delete DB, restore | Same accounts and balances | | |
| 10 | Too many logins | 31 login attempts in a minute | HTTP 429 | | |

Notes / bugs found:
