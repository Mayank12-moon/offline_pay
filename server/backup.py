"""Safe backup and restore of the database (works while the server runs).

    python backup.py backup            makes backups\\offline_pay-YYYYMMDD-HHMMSS.db
    python backup.py restore FILE      copies FILE over offline_pay.db (stop the server first)
Keep backups somewhere private: they hold the same data as the live database.
"""
import os
import shutil
import sqlite3
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
LIVE = os.path.join(HERE, "offline_pay.db")


def backup(src=LIVE, folder=os.path.join(HERE, "backups")):
    os.makedirs(folder, exist_ok=True)
    out = os.path.join(folder, time.strftime("offline_pay-%Y%m%d-%H%M%S.db"))
    s, d = sqlite3.connect(src), sqlite3.connect(out)
    with d:
        s.backup(d)
    s.close(); d.close()
    return out


def restore(file, dest=LIVE):
    check = sqlite3.connect(file)
    ok = check.execute("PRAGMA integrity_check").fetchone()[0]
    check.close()
    if ok != "ok":
        raise SystemExit(f"Backup is damaged ({ok}). Not restored.")
    shutil.copyfile(file, dest)
    return dest


if __name__ == "__main__":
    if len(sys.argv) >= 2 and sys.argv[1] == "backup":
        print("Backup written:", backup())
    elif len(sys.argv) == 3 and sys.argv[1] == "restore":
        print("Restored to:", restore(sys.argv[2]))
    else:
        print(__doc__)
