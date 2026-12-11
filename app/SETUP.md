# Offline Pay: setup (Windows). Everything is a SIMULATION: no real money.

Folder layout:  offline_pay\server  (Python)   offline_pay\app  (Flutter)   offline_pay\docs

## 1. Server (Command Prompt window 1)
    cd /d D:\offline_pay\server
    python -m pip install -r requirements.txt
    python -m unittest test_bharat test_server
    python server.py
Note the address it prints (for example http://192.168.1.5:8000). Allow Python through the firewall
(Private networks) if Windows asks. Keep the window open.
Admin page: http://localhost:8000/admin?key=admin

## 2. App (Command Prompt window 2)
    cd /d D:\offline_pay\app
    setup_windows.bat
This creates the Android part, adds the packages, sets the app name to "Offline Pay", runs the tests.
Then, with the phone plugged in (USB debugging on):
    flutter run
For a file to send to a second phone:
    flutter build apk
    (result: build\app\outputs\flutter-apk\app-release.apk)
If the phone has an older app, clear its data first: Settings, Apps, Offline Pay, Storage, Clear data.

## 3. Demo
1. Both phones, Account tab: type the server address, Connect.
2. Phone A: Sign up as the customer. Tick the required consent. Tick the second box to let the AI check
   (leave it unticked to see payments over Rs 200 go to a person).
   Phone B: Sign up as the shop (different phone number).
3. Phone A, Pay tab: create a wallet. Try Help me pay. Switch language with the translate icon (7 languages).
4. Airplane mode on both. Phone B, Shop tab: Show bill QR. Phone A: pay. Phone B: Scan customer payment.
4b. No camera? Phone A, Pay tab: Pay with bill ID. Type the shop name, the Bill ID shown under the QR, and the amount.
5. Network on. Phone B: Sync. A risky payment says held.
6. PC: open the admin page, approve or reject. Phone A: Account, My payment reviews.

## If something fails
- flutter test fails on a risk test: run  python ..\server\make_dart_model.py  from the server folder.
- minSdk error: set minSdk = 24 in android\app\build.gradle.kts (setup does this; the wallet key is kept in the Android Keystore through flutter_secure_storage).
- Kotlin cache error: add  kotlin.incremental=false  to android\gradle.properties, run flutter clean.
- Send me the first error lines.

## Optional server tools (run in the server folder)
- Test HTTPS: python make_cert.py  then  python server.py --https   (self-signed: the phone app will refuse it; use http on the LAN demo).
- Admin key: set OFFLINE_PAY_ADMIN_KEY before starting (the default "admin" prints a warning).
- Backup / restore: python backup.py backup   and   python backup.py restore <file>
- Export human decisions for the next model: python export_feedback.py  (writes feedback.csv; the model is NOT retrained automatically).
- Simulated SMS desk: POST /sms/simulate (HELP, STATUS, REPORT). No real SMS gateway.
