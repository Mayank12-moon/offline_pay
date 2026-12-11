"""Tests for the AI-for-Bharat additions: consent, AI triage, human review, audit, my data."""
import base64
import itertools
import os
import sqlite3
import tempfile
import unittest

from fastapi.testclient import TestClient

import agent
import test_server
from server import create_app
from test_server import Customer, auth

PHONES = itertools.count(8000000000)


class Base(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.db_path = os.path.join(self.folder.name, "t.db")
        app = create_app(self.db_path, os.path.join(self.folder.name, "t.key"), admin_key="k", ai=True)
        self.http = TestClient(app)
        test_server.SERVER_PUBLIC = base64.b64decode(self.http.get("/info").json()["public_key"])

    def tearDown(self):
        self.folder.cleanup()

    def user(self, name="Ravi", fraud=True, payments=True):
        phone = str(next(PHONES))
        r = self.http.post("/signup", json={
            "name": name, "phone": phone, "password": "password1", "upi_pin": "1234",
            "consent_payments": payments, "consent_fraud_check": fraud})
        return r, auth(r.json().get("token", "")), phone

    def sync(self, headers, shop, *payments):
        return self.http.post("/sync", headers=headers, json={"shop": shop, "payments": list(payments)})

    def admin(self, path, method="get", **params):
        params = {"key": "k", **params}
        return getattr(self.http, method)(path, params=params)

    def setup_pair(self, fraud=True, amount=500):
        _, payer, _ = self.user("Payer", fraud=fraud)
        _, shop_owner, _ = self.user("Shopkeeper")
        return Customer(self.http, payer, amount=amount), payer, shop_owner


class ConsentTests(Base):
    def test_signup_needs_payment_consent(self):
        r, _, _ = self.user(payments=False)
        self.assertEqual(r.status_code, 400)

    def test_consent_can_be_withdrawn_and_is_audited(self):
        _, h, _ = self.user()
        c = self.http.get("/consent", headers=h).json()
        self.assertEqual({p["purpose"]: p["granted"] for p in c["purposes"]},
                         {"payments": True, "fraud_check": True})
        self.http.post("/consent/fraud_check/withdraw", headers=h)
        c = self.http.get("/consent", headers=h).json()
        self.assertFalse([p for p in c["purposes"] if p["purpose"] == "fraud_check"][0]["granted"])
        actions = [a["action"] for a in self.admin("/admin/audit").json()["latest"]]
        self.assertIn("consent_withdrawn", actions)
        self.assertEqual(self.http.post("/consent/nonsense/grant", headers=h).status_code, 404)

    def test_no_wallet_without_payment_consent(self):
        _, h, _ = self.user()
        self.http.post("/consent/payments/withdraw", headers=h)
        key = base64.b64encode(bytes(32)).decode()
        r = self.http.post("/wallet/create", headers=h, json={"public_key": key, "amount": 10, "upi_pin": "1234"})
        self.assertEqual(r.status_code, 403)


class TriageTests(Base):
    def test_ordinary_payment_settles_without_a_person(self):
        c, payer, shop = self.setup_pair()
        r = self.sync(shop, "Canteen", c.pay("Canteen", 30)).json()
        self.assertEqual(r["results"][0]["status"], "settled")
        actions = [a["action"] for a in self.admin("/admin/audit").json()["latest"]]
        self.assertIn("risk_check", actions)             # the decision is on record

    def test_risky_payment_is_held_for_a_person_and_both_sides_can_see_why(self):
        c, payer, shop = self.setup_pair()
        r = self.sync(shop, "Canteen", c.pay("Canteen", 400)).json()
        self.assertEqual(r["results"][0]["status"], "held")
        self.assertEqual(self.http.get("/bank", headers=shop).json()["shops"][0]["earned"], 0)
        for h, role in ((payer, "payer"), (shop, "shop")):
            case = self.http.get("/cases", headers=h).json()["cases"][0]
            self.assertEqual((case["status"], case["role"]), ("open", role))
            self.assertTrue(case["reason_codes"])
            self.assertEqual(case["priority"], "high")

    def test_person_approves_then_shop_is_paid(self):
        c, payer, shop = self.setup_pair()
        self.sync(shop, "Canteen", c.pay("Canteen", 400))
        case = self.admin("/admin/cases").json()[0]
        r = self.admin(f"/admin/cases/{case['id']}/decide", "post", decision="approve", note="known student").json()
        self.assertEqual(r["status"], "approved")
        self.assertEqual(self.http.get("/bank", headers=shop).json()["shops"][0]["earned"], 400)
        self.assertEqual(self.admin(f"/admin/cases/{case['id']}/decide", "post", decision="approve").status_code, 409)

    def test_person_rejects_then_shop_is_not_paid(self):
        c, payer, shop = self.setup_pair()
        self.sync(shop, "Canteen", c.pay("Canteen", 400))
        case = self.admin("/admin/cases").json()[0]
        self.admin(f"/admin/cases/{case['id']}/decide", "post", decision="reject", note="looks wrong")
        self.assertEqual(self.http.get("/bank", headers=shop).json()["shops"][0]["earned"], 0)
        self.assertEqual(self.http.get("/cases", headers=payer).json()["cases"][0]["status"], "rejected")

    def test_ai_never_blocks_a_wallet_on_its_own(self):
        c, payer, shop = self.setup_pair()
        self.sync(shop, "Canteen", c.pay("Canteen", 400))
        wallets = self.http.get("/admin", params={"key": "k"}).text
        self.assertNotIn(">YES<", wallets)

    def test_resending_a_held_payment_is_not_a_double_spend(self):
        c, payer, shop = self.setup_pair()
        p = c.pay("Canteen", 400)
        self.sync(shop, "Canteen", p)
        self.assertEqual(self.sync(shop, "Canteen", p).json()["results"][0]["status"], "held")
        self.assertEqual(len(self.admin("/admin/cases").json()), 1)

    def test_a_different_payment_with_the_same_number_is_still_a_double_spend(self):
        c, payer, shop = self.setup_pair()
        self.sync(shop, "Canteen", c.pay("Canteen", 400))
        c.seq -= 1; c.spent -= 400; c.day_spent -= 400   # replay the number with other data
        r = self.sync(shop, "Canteen", c.pay("Canteen", 350)).json()["results"][0]
        self.assertEqual(r["status"], "rejected")
        self.assertIn("double spend", r["message"])

    def test_without_ai_consent_a_person_checks_bigger_payments(self):
        c, payer, shop = self.setup_pair(fraud=False, amount=1000)
        small = self.sync(shop, "Canteen", c.pay("Canteen", 150)).json()["results"][0]
        big = self.sync(shop, "Canteen", c.pay("Canteen", 250)).json()["results"][0]
        self.assertEqual((small["status"], big["status"]), ("settled", "held"))
        case = self.http.get("/cases", headers=payer).json()["cases"][0]
        self.assertEqual(case["reason_codes"], ["no_ai_consent"])
        decisions = self.admin("/admin/audit").json()["latest"]
        for d in decisions:                               # no score was computed for this user
            if d["action"] == "risk_check":
                self.assertIsNone(d["detail"]["score"])

    def test_appeal_path_lifts_a_block(self):
        c, payer, shop = self.setup_pair()
        self.sync(shop, "Canteen", c.pay("Canteen", 20))
        c.seq, c.spent, c.day_spent = 0, 0, 0
        self.sync(shop, "Canteen", c.pay("Canteen", 21))   # different data, same number
        page = self.http.get("/admin", params={"key": "k"}).text
        self.assertIn(">YES<", page)
        self.admin(f"/admin/wallets/{c.wallet}/unblock", "post", note="checked in person")
        self.assertNotIn(">YES<", self.http.get("/admin", params={"key": "k"}).text)


class AuditTests(Base):
    def test_chain_is_valid_and_tampering_is_detected(self):
        c, payer, shop = self.setup_pair()
        self.sync(shop, "Canteen", c.pay("Canteen", 30))
        a = self.admin("/admin/audit").json()
        self.assertTrue(a["chain_ok"])
        self.assertGreater(a["rows_checked"], 3)
        db = sqlite3.connect(self.db_path)
        db.execute("UPDATE audit SET detail='{\"amount\": 1}' WHERE id=(SELECT MIN(id) + 2 FROM audit)")
        db.commit(); db.close()
        a = self.admin("/admin/audit").json()
        self.assertFalse(a["chain_ok"])
        self.assertIsNotNone(a["first_bad_row"])

    def test_admin_endpoints_need_the_key(self):
        for path in ("/admin/cases", "/admin/audit"):
            self.assertEqual(self.http.get(path, params={"key": "wrong"}).status_code, 403)

    def test_admin_page_masks_phone_numbers(self):
        _, _, phone = self.user("Masked")
        page = self.http.get("/admin", params={"key": "k"}).text
        self.assertNotIn(phone, page)
        self.assertIn(phone[-4:], page)


class MyDataTests(Base):
    def test_export_has_my_data_and_is_audited(self):
        _, h, phone = self.user("Asha")
        e = self.http.get("/me/export", headers=h).json()
        self.assertEqual(e["profile"]["phone"], phone)
        self.assertEqual({c["purpose"] for c in e["consents"]}, {"payments", "fraud_check"})
        self.assertNotIn("pw_hash", str(e))
        self.assertIn("data_exported", [a["action"] for a in self.admin("/admin/audit").json()["latest"]])

    def test_delete_is_refused_while_money_is_in_a_wallet(self):
        _, h, _ = self.user("Asha")
        Customer(self.http, h, amount=100)
        r = self.http.post("/me/delete", headers=h, json={"password": "password1"})
        self.assertEqual(r.status_code, 409)

    def test_delete_erases_personal_data(self):
        _, h, phone = self.user("Asha")
        self.assertEqual(self.http.post("/me/delete", headers=h, json={"password": "wrong-pass"}).status_code, 401)
        self.assertEqual(self.http.post("/me/delete", headers=h, json={"password": "password1"}).status_code, 200)
        self.assertEqual(self.http.post("/login", json={"phone": phone, "password": "password1"}).status_code, 401)
        page = self.http.get("/admin", params={"key": "k"}).text
        self.assertNotIn("Asha", page)
        self.assertIn("account_deleted", [a["action"] for a in self.admin("/admin/audit").json()["latest"]])


class DeleteAfterSpendingTests(Base):
    def test_name_is_scrubbed_from_events_and_decided_cases(self):
        _, payer, phone = self.user("Meena Kumari")
        _, shop, _ = self.user("Shopkeeper")
        c = Customer(self.http, payer, amount=100)
        self.sync(shop, "Canteen", c.pay("Canteen", 100))         # held, then approved
        case = self.admin("/admin/cases").json()[0]
        self.admin(f"/admin/cases/{case['id']}/decide", "post", decision="approve")
        r = self.http.post("/me/delete", headers=payer, json={"password": "password1"})
        self.assertEqual(r.status_code, 200, r.text)
        self.assertNotIn("Meena", self.http.get("/admin", params={"key": "k"}).text)
        db = sqlite3.connect(self.db_path)
        self.assertEqual(db.execute("SELECT payment FROM cases").fetchone()[0], "{}")
        db.close()


class AgentTests(unittest.TestCase):
    def setUp(self):
        self.model = agent.load_model()

    def f(self, **kw):
        base = dict(amount=40, loaded=500, day_spent=40, total_spent=40, seq=12, batch_count=1, shops_today=1)
        base.update(kw)
        return agent.features(**base)

    def test_everyday_payment_is_ok(self):
        p, reasons = agent.score(self.model, self.f())
        self.assertEqual(agent.band(p), "ok")
        self.assertEqual(reasons, [])

    def test_draining_a_new_wallet_is_high_with_reasons(self):
        p, reasons = agent.score(self.model, self.f(amount=450, day_spent=450, total_spent=450, seq=1))
        self.assertEqual(agent.band(p), "high")
        self.assertGreaterEqual(len(reasons), 2)

    def test_burst_across_shops_is_flagged(self):
        p, _ = agent.score(self.model, self.f(amount=200, day_spent=600, total_spent=600, batch_count=7, shops_today=4))
        self.assertNotEqual(agent.band(p), "ok")

    def test_feature_order_matches_model_file(self):
        self.assertEqual(self.model["features"], agent.FEATURES)
        self.assertEqual(len(self.model["weights"]), len(agent.FEATURES))


if __name__ == "__main__":
    unittest.main()


class ReportAndSmsTests(Base):
    def test_report_problem_is_saved_audited_and_resolved(self):
        r, h, phone = self.user("Meena")
        out = self.http.post("/report", headers=h, json={"text": "Paid but shop says no"})
        self.assertEqual(out.status_code, 200)
        self.assertEqual(self.http.post("/report", headers=h, json={"text": "  "}).status_code, 400)
        mine = self.http.get("/reports", headers=h).json()["reports"]
        self.assertEqual([x["status"] for x in mine], ["open"])
        rid = out.json()["report_id"]
        self.assertEqual(len(self.http.get("/admin/reports?key=k").json()), 1)
        self.assertEqual(self.http.post(f"/admin/reports/{rid}/resolve?key=k&note=done").status_code, 200)
        self.assertEqual(self.http.post(f"/admin/reports/{rid}/resolve?key=k").status_code, 404)
        self.assertEqual(self.http.get("/reports", headers=h).json()["reports"][0]["status"], "resolved")
        self.assertTrue(self.http.get("/admin/audit?key=k").json()["chain_ok"])

    def test_report_needs_login_and_admin_needs_key(self):
        self.assertEqual(self.http.post("/report", json={"text": "x"}).status_code, 401)
        self.assertEqual(self.http.get("/admin/reports?key=wrong").status_code, 403)
        self.assertEqual(self.http.get("/admin/feedback?key=wrong").status_code, 403)

    def test_sms_desk_gives_only_counts(self):
        r, h, phone = self.user("Meena")
        s = lambda t, p=phone: self.http.post("/sms/simulate", json={"phone": p, "text": t}).json()
        self.assertTrue(s("HELP")["simulated"])
        self.assertIn("0 payment(s)", s("status")["reply"])
        self.assertIn("noted", s("REPORT shop closed early")["reply"])
        self.assertIn("1 problem report", s("STATUS")["reply"])
        self.assertNotIn("balance", s("STATUS")["reply"].lower())
        # an unknown number learns nothing about anyone
        self.assertIn("Send STATUS", s("STATUS", "9999999999")["reply"])
        self.assertEqual(self.http.get("/reports", headers=h).json()["reports"][0]["via"], "sms")

    def test_feedback_counts_human_decisions(self):
        out = self.http.get("/admin/feedback?key=k").json()
        self.assertEqual((out["decided"], out["share_approved"]), (0, None))


class RateLimitTests(unittest.TestCase):
    def test_signup_and_login_are_limited_per_address(self):
        with tempfile.TemporaryDirectory() as d:
            app = create_app(os.path.join(d, "t.db"), os.path.join(d, "t.key"), admin_key="k",
                             auth_per_minute=3)
            http = TestClient(app)
            codes = [http.post("/login", json={"phone": "1", "password": "x"}).status_code
                     for _ in range(5)]
            self.assertEqual(codes[:3], [401, 401, 401])
            self.assertEqual(codes[3:], [429, 429])


class BackupTests(unittest.TestCase):
    def test_backup_then_restore_round_trip(self):
        import backup
        with tempfile.TemporaryDirectory() as d:
            live = os.path.join(d, "live.db")
            db = sqlite3.connect(live)
            db.execute("CREATE TABLE t(x)"); db.execute("INSERT INTO t VALUES (42)"); db.commit(); db.close()
            out = backup.backup(live, os.path.join(d, "b"))
            sqlite3.connect(live).execute("DROP TABLE t")
            damaged = os.path.join(d, "junk.db")
            open(damaged, "wb").write(b"not a database at all" * 50)
            with self.assertRaises((SystemExit, sqlite3.DatabaseError)):
                backup.restore(damaged, os.path.join(d, "x.db"))
            backup.restore(out, os.path.join(d, "restored.db"))
            self.assertEqual(sqlite3.connect(os.path.join(d, "restored.db")).execute("SELECT x FROM t").fetchone()[0], 42)


class ReportPrivacyTests(Base):
    def test_reports_are_exported_and_scrubbed_on_delete(self):
        r, h, phone = self.user("Meena")
        self.http.post("/report", headers=h, json={"text": "my private complaint"})
        self.assertEqual(self.http.get("/me/export", headers=h).json()["problem_reports"][0]["text"],
                         "my private complaint")
        self.assertEqual(self.http.post("/me/delete", headers=h, json={"password": "password1"}).status_code, 200)
        with sqlite3.connect(self.db_path) as db:
            self.assertEqual(db.execute("SELECT text FROM reports").fetchone()[0], "[deleted by user]")
