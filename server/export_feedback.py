"""Writes reviewer decisions on AI flags to feedback.csv, so a better model can be trained later.
(The model is NOT retrained automatically. Real data would also need consent and anonymising.)"""
import csv
import json
import os
import sqlite3

here = os.path.dirname(os.path.abspath(__file__))
db = sqlite3.connect(os.path.join(here, "offline_pay.db"))
rows = db.execute("SELECT id, ts, amount, score, band, reasons, status FROM cases "
                  "WHERE status IN ('approved','rejected') ORDER BY id").fetchall()
with open(os.path.join(here, "feedback.csv"), "w", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    w.writerow(["case_id", "ts", "amount", "score", "band", "reasons", "human_decision"])
    for i, t, a, sc, b, r, st in rows:
        w.writerow([i, t, a, sc, b, ";".join(json.loads(r)), st])
print(f"Wrote feedback.csv with {len(rows)} decided cases.")
