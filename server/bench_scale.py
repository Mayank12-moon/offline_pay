"""Rough load test (single process, SQLite, this machine). Run: python bench_scale.py
Gives an order-of-magnitude figure for the Scale & Operations slide, not a promise."""
import base64
import os
import tempfile
import time

from fastapi.testclient import TestClient

import test_server
from server import create_app
from test_server import Customer, auth


def main(customers=20, per_customer=60):
    folder = tempfile.mkdtemp()
    http = TestClient(create_app(os.path.join(folder, "b.db"), os.path.join(folder, "b.key"), admin_key="k"))
    test_server.SERVER_PUBLIC = base64.b64decode(http.get("/info").json()["public_key"])
    owner = http.post("/signup", json={"name": "Shop", "phone": "7000000000", "password": "password1",
                                       "upi_pin": "1234", "consent_payments": True}).json()["token"]
    pays = []
    for i in range(customers):
        t = http.post("/signup", json={"name": f"C{i}", "phone": str(7100000000 + i), "password": "password1",
                                       "upi_pin": "1234", "consent_payments": True,
                                       "consent_fraud_check": True}).json()["token"]
        c = Customer(http, auth(t), amount=500)
        pays += [c.pay("Canteen", 5) for _ in range(per_customer)]
    start = time.time()
    done = held = 0
    for i in range(0, len(pays), 200):
        r = http.post("/sync", headers=auth(owner), json={"shop": "Canteen", "payments": pays[i:i + 200]}).json()
        done += sum(x["status"] == "settled" for x in r["results"])
        held += sum(x["status"] == "held" for x in r["results"])
    secs = time.time() - start
    print(f"{len(pays)} payments: settled {done}, held {held}, in {secs:.1f} s "
          f"= {len(pays) / secs:.0f} payments/second (includes signature checks and AI scoring)")


if __name__ == "__main__":
    main()
