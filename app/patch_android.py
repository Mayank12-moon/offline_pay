"""Run once inside the Flutter project folder: python patch_android.py

Allows internet, camera and plain http (the demo server has no https).
"""
import os
import sys

PATH = os.path.join("android", "app", "src", "main", "AndroidManifest.xml")
PERMISSIONS = ["android.permission.INTERNET", "android.permission.CAMERA"]

if not os.path.exists(PATH):
    sys.exit("Run this from the offline_pay\\app folder after flutter create (setup_windows.bat does this).")
text = open(PATH, encoding="utf-8").read()
start = text.find("<application")
if start < 0:
    sys.exit("Could not find <application> in AndroidManifest.xml")
added = []
for name in PERMISSIONS:
    if name not in text:
        added.append(f'    <uses-permission android:name="{name}"/>\n')
text = text[:start].rstrip(" ") + "".join(added) + "    " + text[start:]
if "usesCleartextTraffic" not in text:
    text = text.replace("<application", '<application\n        android:usesCleartextTraffic="true"', 1)
if "TTS_SERVICE" not in text:
    q = ('    <queries>\n        <intent>\n            <action android:name="android.intent.action.TTS_SERVICE"/>\n'
         '        </intent>\n    </queries>\n')
    i = text.find("<application")
    text = text[:i].rstrip(" ") + q + "    " + text[i:]
import re
text = re.sub(r'android:label="[^"]*"', 'android:label="Offline Pay"', text, count=1)
open(PATH, "w", encoding="utf-8").write(text)
print("Patched", PATH)

# flutter_secure_storage (Android Keystore) needs minSdk 24 or higher.
for name in ("build.gradle.kts", "build.gradle"):
    g = os.path.join("android", "app", name)
    if not os.path.exists(g):
        continue
    t = open(g, encoding="utf-8").read()
    n = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 24", t)
    n = re.sub(r"minSdkVersion\s+flutter\.minSdkVersion", "minSdkVersion 24", n)
    if n != t:
        open(g, "w", encoding="utf-8").write(n)
        print("minSdk set to 24 in", g)
    break
