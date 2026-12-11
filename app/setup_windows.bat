@echo off
REM Run this once, by double-clicking or from Command Prompt, inside the offline_pay\app folder.
REM It needs Flutter on PATH and takes a few minutes the first time.
cd /d "%~dp0"
echo [1/5] Creating the Android part of the project...
call flutter create --project-name offline_pay --org com.offlinepay --platforms=android _gen
if errorlevel 1 goto fail
xcopy /E /Y /I _gen\android android\ >nul
copy /Y _gen\.metadata .metadata >nul
copy /Y _gen\analysis_options.yaml analysis_options.yaml >nul
rmdir /S /Q _gen
echo [2/5] Adding packages...
call flutter pub add cryptography mobile_scanner qr_flutter shared_preferences flutter_tts flutter_secure_storage
if errorlevel 1 goto fail
echo [3/5] Allowing camera, internet, voice, the app name and Android 7+ ...
python patch_android.py
if errorlevel 1 goto fail
echo [4/5] Running tests...
call flutter test
echo [5/5] Done. Plug in the phone (USB debugging on), then run:  flutter run
echo To make an installable file:  flutter build apk   (result: build\app\outputs\flutter-apk\app-release.apk)
goto end
:fail
echo.
echo Something failed. Send me the first error lines above.
:end
pause
