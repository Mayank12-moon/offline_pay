import base64
import itertools
import os
import tempfile
import unittest
from datetime import date

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from fastapi.testclient import TestClient

from server import b64, create_app, sign, verify

PHONES = itertools.count(9000000000)
SERVER_PUBLIC = None


def auth(token):
    return {"Authorization": "Bearer " + token}


class Customer:
    """Does what the phone app does."""

    def __init__(self, http, headers, amount=500, upi="1234"):
        self.http, self.headers = http, headers
        self.key = Ed25519PrivateKey.generate()
        pub = self.key.public_key().public_bytes(
            serialization.Encoding.Raw, serialization.PublicFormat.Raw)
        r = http.post("/wallet/create", headers=headers, json={
            "public_key": b64(pub), "amount": amount, "upi_pin": upi})
        assert r.status_code == 200, r.text
        self.cert = r.json()["cert"]
        self.loaded, self.seq, self.spent, self.day_spent = amount, 0, 0, 0
        self.wallet = verify(SERVER_PUBLIC, self.cert)["wallet"]

    def pay(self, shop, amount, **change):
        self.seq += 1
        self.spent += amount
        self.day_spent += amount
        data = {"wallet": self.wallet, "seq": self.seq, "previous": "", "shop": shop,
                "nonce": b64(os.urandom(6)), "amount": amount,
                "day": date.today().isoformat(), "day_spent": self.day_spent,
                "total_spent": self.spent}
        data.update(change)
        return {"cert": self.cert, "pay": sign(self.key, data)}

    def copy_state_reset(self):
        self.seq, self.spent, self.day_spent = 0, 0, 0


class ServerTests(unittest.TestCase):
    AI = False               # the original behaviour tests run with the AI step off
    fraud_consent = True

    def setUp(self):
        global SERVER_PUBLIC
        self.folder = tempfile.TemporaryDirectory()
        app = create_app(os.path.join(self.folder.name, "t.db"),
                         os.path.join(self.folder.name, "t.key"), admin_key="k", ai=self.AI)
        self.http = TestClient(app)
        SERVER_PUBLIC = base64.b64decode(self.http.get("/info").json()["public_key"])

    def tearDown(self):
        self.folder.cleanup()

    def user(self, name="Ravi", password="password1", upi="1234"):
        phone = str(next(PHONES))
        r = self.http.post("/signup", json={"name": name, "phone": phone,
                                            "password": password, "upi_pin": upi,
                                            "consent_payments": True,
                                            "consent_fraud_check": self.fraud_consent})
        self.assertEqual(r.status_code, 200, r.text)
        return auth(r.json()["token"]), phone

    def balance(self, headers):
        return self.http.get("/bank", headers=headers).json()["bank_balance"]

    def sync(self, headers, shop, *payments, proofs=()):
        return self.http.post("/sync", headers=headers, json={
            "shop": shop, "payments": list(payments), "proofs": list(proofs)})

    # ---- accounts -------------------------------------------------------------

    def test_signup_gives_simulated_balance(self):
        headers, _ = self.user()
        self.assertEqual(self.balance(headers), 10000)

    def test_signup_validation_and_duplicates(self):
        bad = [{"name": "", "phone": "9999999999", "password": "password1", "upi_pin": "1234"},
               {"name": "R", "phone": "123", "password": "password1", "upi_pin": "1234"},
               {"name": "R", "phone": "9999999999", "password": "short", "upi_pin": "1234"},
               {"name": "R", "phone": "9999999999", "password": "password1", "upi_pin": "12"}]
        for body in bad:
            self.assertEqual(self.http.post("/signup", json=body).status_code, 400)
        _, phone = self.user()
        again = {"name": "R", "phone": phone, "password": "password1", "upi_pin": "1234",
                 "consent_payments": True}
        self.assertEqual(self.http.post("/signup", json=again).status_code, 409)

    def test_login_and_lockout(self):
        _, phone = self.user()
        ok = self.http.post("/login", json={"phone": phone, "password": "password1"})
        self.assertEqual(self.balance(auth(ok.json()["token"])), 10000)
        for _ in range(10):
            r = self.http.post("/login", json={"phone": phone, "password": "wrong-one"})
            self.assertEqual(r.status_code, 401)
        r = self.http.post("/login", json={"phone": phone, "password": "password1"})
        self.assertEqual(r.status_code, 429)

    def test_login_required(self):
        self.assertEqual(self.http.get("/bank").status_code, 401)
        self.assertEqual(self.http.get("/bank", headers=auth("nonsense")).status_code, 401)

    # ---- adding money ---------------------------------------------------------

    def test_wallet_create_debits_bank(self):
        headers, _ = self.user()
        c = Customer(self.http, headers, 500)
        self.assertEqual(self.balance(headers), 9500)
        self.assertEqual(verify(SERVER_PUBLIC, c.cert)["loaded"], 500)

    def test_wrong_upi_pin_and_lockout(self):
        headers, _ = self.user()
        pub = b64(Ed25519PrivateKey.generate().public_key().public_bytes(
            serialization.Encoding.Raw, serialization.PublicFormat.Raw))
        body = {"public_key": pub, "amount": 100, "upi_pin": "0000"}
        for _ in range(5):
            self.assertEqual(self.http.post("/wallet/create", headers=headers, json=body).status_code, 401)
        body["upi_pin"] = "1234"
        self.assertEqual(self.http.post("/wallet/create", headers=headers, json=body).status_code, 429)
        self.assertEqual(self.balance(headers), 10000)

    def test_not_enough_bank_money(self):
        headers, _ = self.user()
        for _ in range(5):
            Customer(self.http, headers, 2000)
        pub = b64(Ed25519PrivateKey.generate().public_key().public_bytes(
            serialization.Encoding.Raw, serialization.PublicFormat.Raw))
        r = self.http.post("/wallet/create", headers=headers, json={
            "public_key": pub, "amount": 1, "upi_pin": "1234"})
        self.assertEqual(r.status_code, 400)

    def test_topup(self):
        headers, _ = self.user()
        c = Customer(self.http, headers, 500)
        r = self.http.post("/wallet/topup", headers=headers, json={
            "cert": c.cert, "amount": 300, "upi_pin": "1234"})
        self.assertEqual(r.status_code, 200, r.text)
        self.assertEqual(verify(SERVER_PUBLIC, r.json()["cert"])["loaded"], 800)
        self.assertEqual(self.balance(headers), 9200)
        over = self.http.post("/wallet/topup", headers=headers, json={
            "cert": r.json()["cert"], "amount": 1300, "upi_pin": "1234"})
        self.assertEqual(over.status_code, 400)

    def test_topup_of_someone_elses_wallet_refused(self):
        a, _ = self.user("Ravi")
        b, _ = self.user("Priya")
        c = Customer(self.http, a, 500)
        r = self.http.post("/wallet/topup", headers=b, json={
            "cert": c.cert, "amount": 100, "upi_pin": "1234"})
        self.assertEqual(r.status_code, 403)

    # ---- payments -------------------------------------------------------------

    def test_settle_payout_and_duplicate(self):
        cust, _ = self.user("Ravi")
        shop, _ = self.user("Owner")
        c = Customer(self.http, cust)
        p = c.pay("Canteen", 50)
        out = self.sync(shop, "Canteen", p).json()
        self.assertEqual(out["results"][0]["status"], "settled")
        self.assertEqual(self.sync(shop, "Canteen", p).json()["results"][0]["status"], "duplicate")
        r = self.http.post("/payout", headers=shop, json={"shop": "Canteen"})
        self.assertEqual(r.json(), {"amount": 50, "bank_balance": 10050})
        again = self.http.post("/payout", headers=shop, json={"shop": "Canteen"})
        self.assertEqual(again.status_code, 400)
        self.assertEqual(self.balance(shop), 10050)

    def test_shop_name_belongs_to_one_account(self):
        a, _ = self.user("A")
        b, _ = self.user("B")
        self.assertEqual(self.sync(a, "Canteen").status_code, 200)
        self.assertEqual(self.sync(b, "Canteen").status_code, 403)
        self.assertEqual(self.http.post("/payout", headers=b, json={"shop": "Canteen"}).status_code, 403)

    def test_tampered_payment_rejected(self):
        cust, _ = self.user()
        shop, _ = self.user("Owner")
        p = Customer(self.http, cust).pay("Canteen", 50)
        p["pay"]["d"] = p["pay"]["d"].replace('"amount":50', '"amount":5')
        self.assertEqual(self.sync(shop, "Canteen", p).json()["results"][0]["status"], "rejected")

    def test_other_shop_cannot_collect(self):
        cust, _ = self.user()
        shop, _ = self.user("Owner")
        p = Customer(self.http, cust).pay("Canteen", 50)
        self.assertEqual(self.sync(shop, "Stationery", p).json()["results"][0]["status"], "rejected")

    def test_double_spend_blocks_wallet(self):
        cust, _ = self.user()
        s1, _ = self.user("Shop1")
        s2, _ = self.user("Shop2")
        c = Customer(self.http, cust)
        p1 = c.pay("Canteen", 400)
        c.copy_state_reset()
        p2 = c.pay("Stationery", 400)
        self.assertEqual(self.sync(s1, "Canteen", p1).json()["results"][0]["status"], "settled")
        out = self.sync(s2, "Stationery", p2).json()
        self.assertIn("double spend", out["results"][0]["message"])
        self.assertEqual(out["blocked"], [c.wallet])

    def test_daily_limit_enforced_by_server(self):
        cust, _ = self.user()
        shop, _ = self.user("Owner")
        c = Customer(self.http, cust, 2000)
        payments = []
        for _ in range(3):
            c.day_spent = 0                                # tampered app
            payments.append(c.pay("Canteen", 500))
        results = self.sync(shop, "Canteen", *payments).json()["results"]
        self.assertEqual([r["status"] for r in results], ["settled", "settled", "rejected"])

    def test_future_date_rejected(self):
        cust, _ = self.user()
        shop, _ = self.user("Owner")
        p = Customer(self.http, cust).pay("Canteen", 50, day="2999-01-01")
        self.assertEqual(self.sync(shop, "Canteen", p).json()["results"][0]["status"], "rejected")

    def test_offline_proof_blocks_wallet_and_renew(self):
        cust, _ = self.user()
        shop, _ = self.user("Owner")
        c = Customer(self.http, cust)
        self.assertEqual(self.http.post("/renew", headers=cust, json={"cert": c.cert}).status_code, 200)
        a = c.pay("Canteen", 100)
        c.copy_state_reset()
        b = c.pay("Stationery", 100)
        self.assertEqual(self.sync(shop, "Canteen", proofs=[[a, b]]).json()["blocked"], [c.wallet])
        self.assertEqual(self.http.post("/renew", headers=cust, json={"cert": c.cert}).status_code, 403)

    def test_fake_proof_ignored(self):
        cust, _ = self.user()
        shop, _ = self.user("Owner")
        a = Customer(self.http, cust).pay("Canteen", 100)
        forged = {"cert": a["cert"], "pay": {"d": a["pay"]["d"].replace("100", "101"),
                                              "s": a["pay"]["s"]}}
        self.assertEqual(self.sync(shop, "Canteen", proofs=[[a, forged]]).json()["blocked"], [])

    def test_admin_needs_key(self):
        self.user("Ravi")
        self.assertEqual(self.http.get("/admin").status_code, 403)
        page = self.http.get("/admin?key=k")
        self.assertEqual(page.status_code, 200)
        self.assertIn("Ravi", page.text)


if __name__ == "__main__":
    unittest.main()
