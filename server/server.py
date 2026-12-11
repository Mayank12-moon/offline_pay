"""Offline Pay server, AI-for-Bharat edition (prototype). SIMULATED BANK: no real money moves.

Adds: consent records, an AI fraud-triage step with a human review queue,
a hash-chained audit log, and data export / deletion.

Run:  python server.py     (listens on port 8000)
Admin page: http://localhost:8000/admin?key=admin
"""
import base64
import hashlib
import hmac
import html
import json
import os
import re
import secrets
import socket
import sqlite3
import threading
import time
from contextlib import closing
from datetime import date, datetime, timedelta, timezone

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import (
    Ed25519PrivateKey, Ed25519PublicKey)
from collections import defaultdict, deque
from fastapi import FastAPI, Header, HTTPException, Request
from fastapi.responses import HTMLResponse
from pydantic import BaseModel

import agent

PER_PAYMENT_LIMIT = 500
DAILY_LIMIT = 1000
WALLET_LIMIT = 2000          # most money that can be outstanding in one wallet
VALID_SECONDS = 7 * 24 * 3600
MAX_BATCH = 500
SIM_BANK_START = 10000       # fake starting balance of every new account
LOGIN_TRIES, UPI_TRIES, LOCK_SECONDS = 10, 5, 300

SCHEMA = """
CREATE TABLE IF NOT EXISTS users(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT,
    phone TEXT UNIQUE, pw_salt TEXT, pw_hash TEXT, upi_salt TEXT, upi_hash TEXT,
    bank_balance INTEGER, token_hash TEXT, fails INTEGER DEFAULT 0,
    locked_until INTEGER DEFAULT 0, upi_fails INTEGER DEFAULT 0,
    upi_locked_until INTEGER DEFAULT 0);
CREATE TABLE IF NOT EXISTS bank_tx(id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER, ts INTEGER, text TEXT, amount INTEGER);
CREATE TABLE IF NOT EXISTS wallets(wallet TEXT PRIMARY KEY, user_id INTEGER,
    owner TEXT, loaded INTEGER, blocked INTEGER);
CREATE TABLE IF NOT EXISTS settled(wallet TEXT, seq INTEGER, data TEXT,
    shop TEXT, amount INTEGER, day TEXT, PRIMARY KEY(wallet, seq));
CREATE TABLE IF NOT EXISTS shops(name TEXT PRIMARY KEY, owner_user INTEGER,
    earned INTEGER, paid_out INTEGER);
CREATE TABLE IF NOT EXISTS events(ts INTEGER, text TEXT);
CREATE TABLE IF NOT EXISTS consents(user_id INTEGER, purpose TEXT, version INTEGER,
    granted_ts INTEGER, withdrawn_ts INTEGER, PRIMARY KEY(user_id, purpose));
CREATE TABLE IF NOT EXISTS cases(id INTEGER PRIMARY KEY AUTOINCREMENT, ts INTEGER,
    kind TEXT, wallet TEXT, shop TEXT, amount INTEGER, seq INTEGER, score REAL,
    band TEXT, reasons TEXT, payment TEXT, status TEXT, decided_by TEXT,
    decided_ts INTEGER, note TEXT);
CREATE TABLE IF NOT EXISTS reports(id INTEGER PRIMARY KEY AUTOINCREMENT, ts INTEGER,
    user_id INTEGER, via TEXT, text TEXT, status TEXT, decided_ts INTEGER, note TEXT);
CREATE TABLE IF NOT EXISTS audit(id INTEGER PRIMARY KEY AUTOINCREMENT, ts INTEGER,
    actor TEXT, action TEXT, subject TEXT, detail TEXT, prev TEXT, hash TEXT);
"""

CONSENT_VERSION = 1
# purpose -> (required to use the service, plain-language text shown to the user)
PURPOSES = {
    "payments": (True, "We store your name, phone, wallet and payment records to run "
                       "your wallet and settle shop payments. Only you and the review "
                       "team can see them."),
    "fraud_check": (False, "We score your payment patterns (amounts, how fast, how many "
                           "shops) to catch fraud. A person decides on anything risky. "
                           "If you say no, larger payments are checked by a person instead."),
}
NO_AI_REVIEW_ABOVE = 200      # without fraud_check consent, bigger payments go to a person


class Rejected(Exception):
    pass


def b64(raw):
    return base64.b64encode(raw).decode()


def sign(key, data):
    text = json.dumps(data, separators=(",", ":"), sort_keys=True)
    return {"d": text, "s": b64(key.sign(text.encode()))}


def verify(public_key, message):
    try:
        Ed25519PublicKey.from_public_bytes(public_key).verify(
            base64.b64decode(message["s"]), message["d"].encode())
        data = json.loads(message["d"])
    except (InvalidSignature, KeyError, TypeError, ValueError, AttributeError):
        raise Rejected("invalid signature")
    if not isinstance(data, dict):
        raise Rejected("invalid signature")
    return data


def check_int(value, low, high):
    return type(value) is int and low <= value <= high


def check_payment(server_public, payment):
    """Verifies both signatures and the numbers inside a payment."""
    try:
        cert = verify(server_public, payment["cert"])
        data = verify(base64.b64decode(cert["key"]), payment["pay"])
        amount = data["amount"]
        if not check_int(amount, 1, PER_PAYMENT_LIMIT):
            raise Rejected("bad amount")
        if data["wallet"] != cert["wallet"]:
            raise Rejected("wallet does not match certificate")
        if not check_int(data["seq"], 1, 10 ** 9):
            raise Rejected("bad payment number")
        if not check_int(data["total_spent"], amount, cert["loaded"]):
            raise Rejected("spends more than was loaded")
        if not check_int(data["day_spent"], amount, DAILY_LIMIT):
            raise Rejected("over the daily offline limit")
        date.fromisoformat(data["day"])
        int(cert["expires"])
    except Rejected:
        raise
    except (KeyError, TypeError, ValueError):
        raise Rejected("malformed payment")
    return data, cert


def load_key(path):
    if os.path.exists(path):
        with open(path, "rb") as f:
            seed = f.read()
    else:
        seed = secrets.token_bytes(32)
        with open(path, "wb") as f:
            f.write(seed)
        try:
            os.chmod(path, 0o600)
        except OSError:
            pass
    return Ed25519PrivateKey.from_private_bytes(seed)


def hash_secret(secret, salt):
    return hashlib.pbkdf2_hmac("sha256", secret.encode(), bytes.fromhex(salt),
                               100_000).hex()


def new_secret(secret):
    salt = secrets.token_hex(16)
    return salt, hash_secret(secret, salt)


def log(db, text):
    db.execute("INSERT INTO events VALUES(?,?)", (int(time.time()), text))


def block(db, wallet, why):
    db.execute("UPDATE wallets SET blocked=1 WHERE wallet=?", (wallet,))
    log(db, f"BLOCKED {wallet}: {why}")


def audit_log(db, actor, action, subject, detail=None):
    """Append-only, hash-chained record. Changing an old row breaks every later hash."""
    last = db.execute("SELECT hash FROM audit ORDER BY id DESC LIMIT 1").fetchone()
    prev = last[0] if last else "0" * 64
    ts = int(time.time())
    body = json.dumps(detail or {}, sort_keys=True)
    digest = hashlib.sha256(f"{prev}|{ts}|{actor}|{action}|{subject}|{body}".encode()).hexdigest()
    db.execute("INSERT INTO audit(ts, actor, action, subject, detail, prev, hash) "
               "VALUES(?,?,?,?,?,?,?)", (ts, actor, action, subject, body, prev, digest))


def audit_check(db):
    """Returns (ok, rows_checked, first_bad_id)."""
    prev, n = "0" * 64, 0
    for id_, ts, actor, action, subject, detail, p, h in db.execute(
            "SELECT id, ts, actor, action, subject, detail, prev, hash FROM audit ORDER BY id"):
        want = hashlib.sha256(f"{prev}|{ts}|{actor}|{action}|{subject}|{detail}".encode()).hexdigest()
        if p != prev or h != want:
            return False, n, id_
        prev, n = h, n + 1
    return True, n, None


def has_consent(db, user_id, purpose):
    row = db.execute("SELECT withdrawn_ts FROM consents WHERE user_id=? AND purpose=?",
                     (user_id, purpose)).fetchone()
    return row is not None and row[0] is None


def set_consent(db, user_id, purpose, granted):
    now = int(time.time())
    if granted:
        db.execute("INSERT INTO consents VALUES(?,?,?,?,NULL) ON CONFLICT(user_id, purpose) "
                   "DO UPDATE SET version=?, granted_ts=?, withdrawn_ts=NULL",
                   (user_id, purpose, CONSENT_VERSION, now, CONSENT_VERSION, now))
    else:
        db.execute("UPDATE consents SET withdrawn_ts=? WHERE user_id=? AND purpose=?",
                   (now, user_id, purpose))
    audit_log(db, f"user:{user_id}", "consent_granted" if granted else "consent_withdrawn",
              f"user:{user_id}", {"purpose": purpose, "version": CONSENT_VERSION})


def bank_entry(db, user_id, text, amount):
    db.execute("INSERT INTO bank_tx(user_id, ts, text, amount) VALUES(?,?,?,?)",
               (user_id, int(time.time()), text, amount))
    db.execute("UPDATE users SET bank_balance = bank_balance + ? WHERE id=?",
               (amount, user_id))


# column names for the two secrets; fixed strings, never user input
KINDS = {"pw": ("pw_salt", "pw_hash", "fails", "locked_until", LOGIN_TRIES),
         "upi": ("upi_salt", "upi_hash", "upi_fails", "upi_locked_until", UPI_TRIES)}


def check_secret(db, user_id, kind, secret):
    """Raises HTTPException 401/429. Failed tries are saved even on error."""
    salt_c, hash_c, fails_c, lock_c, limit = KINDS[kind]
    salt, expected, fails, locked = db.execute(
        f"SELECT {salt_c}, {hash_c}, {fails_c}, {lock_c} FROM users WHERE id=?",
        (user_id,)).fetchone()
    if locked > time.time():
        raise HTTPException(429, "Too many wrong attempts. Try again in a few minutes")
    if hmac.compare_digest(hash_secret(secret, salt), expected):
        db.execute(f"UPDATE users SET {fails_c}=0 WHERE id=?", (user_id,))
        return
    fails += 1
    if fails >= limit:
        db.execute(f"UPDATE users SET {fails_c}=0, {lock_c}=? WHERE id=?",
                   (int(time.time()) + LOCK_SECONDS, user_id))
    else:
        db.execute(f"UPDATE users SET {fails_c}=? WHERE id=?", (fails, user_id))
    db.commit()
    raise HTTPException(401, "Wrong password" if kind == "pw" else "Wrong UPI PIN")


def current_user(db, authorization):
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(401, "Please log in")
    digest = hashlib.sha256(authorization[7:].encode()).hexdigest()
    row = db.execute("SELECT id, name FROM users WHERE token_hash=?", (digest,)).fetchone()
    if row is None:
        raise HTTPException(401, "Please log in again")
    return row


class SignupRequest(BaseModel):
    name: str
    phone: str
    password: str
    upi_pin: str
    consent_payments: bool = False
    consent_fraud_check: bool = False


class DeleteRequest(BaseModel):
    password: str


class LoginRequest(BaseModel):
    phone: str
    password: str


class CreateWalletRequest(BaseModel):
    public_key: str
    amount: int
    upi_pin: str


class TopupRequest(BaseModel):
    cert: dict
    amount: int
    upi_pin: str


class RenewRequest(BaseModel):
    cert: dict


class SyncRequest(BaseModel):
    shop: str
    payments: list[dict] = []
    proofs: list[list[dict]] = []


class PayoutRequest(BaseModel):
    shop: str


def create_app(db_path=None, key_path=None, admin_key=None, ai=True, auth_per_minute=30):
    here = os.path.dirname(os.path.abspath(__file__))
    db_path = db_path or os.path.join(here, "offline_pay.db")
    key = load_key(key_path or os.path.join(here, "offline_pay.key"))
    admin_key = admin_key or os.environ.get("OFFLINE_PAY_ADMIN_KEY") or os.environ.get("CAMPUSPAY_ADMIN_KEY", "admin")
    public = key.public_key().public_bytes(
        serialization.Encoding.Raw, serialization.PublicFormat.Raw)
    lock = threading.Lock()
    hits = defaultdict(deque)

    def limiter(request, bucket, per_minute):
        """Simple per-address limit so signup, login and SMS cannot be hammered."""
        who = request.client.host if request.client else "unknown"
        q = hits[(bucket, who)]
        now = time.time()
        while q and q[0] < now - 60:
            q.popleft()
        if len(q) >= per_minute:
            raise HTTPException(429, "Too many requests. Wait a minute and try again")
        q.append(now)
    app = FastAPI(title="Offline Pay server (prototype, simulated bank)")
    try:
        model = agent.load_model()
    except OSError:
        model = agent.train()

    def connect():
        db = sqlite3.connect(db_path, timeout=10)
        db.executescript(SCHEMA)
        return db

    connect().close()

    def make_cert(wallet, owner, wallet_key, loaded):
        return sign(key, {"type": "wallet", "wallet": wallet, "owner": owner,
                          "key": wallet_key, "loaded": loaded,
                          "expires": int(time.time()) + VALID_SECONDS})

    def settled_total(db, wallet):
        return db.execute("SELECT COALESCE(SUM(amount),0) FROM settled WHERE wallet=?",
                          (wallet,)).fetchone()[0]

    def own_wallet(db, user_id, cert_msg):
        """Returns (cert, loaded, blocked) if this user owns the wallet."""
        try:
            cert = verify(public, cert_msg)
            wallet = cert["wallet"]
        except (Rejected, KeyError):
            raise HTTPException(400, "Invalid certificate")
        row = db.execute("SELECT user_id, loaded, blocked FROM wallets WHERE wallet=?",
                         (wallet,)).fetchone()
        if row is None:
            raise HTTPException(404, "Unknown wallet")
        if row[0] != user_id:
            raise HTTPException(403, "This wallet belongs to another account")
        return cert, row[1], row[2]

    def triage(db, shop, data, cert, amount, loaded, day_total, ctx):
        """AI step. Returns a message if the payment is held for a person, else None.
        It never rejects or blocks by itself."""
        wallet, seq = data["wallet"], data["seq"]
        user_id = db.execute("SELECT user_id FROM wallets WHERE wallet=?", (wallet,)).fetchone()[0]
        ctx[wallet] = ctx.get(wallet, 0) + 1
        if has_consent(db, user_id, "fraud_check"):
            shops_today = db.execute(
                "SELECT COUNT(DISTINCT shop) FROM settled WHERE wallet=? AND day=?",
                (wallet, data["day"])).fetchone()[0] + 1
            x = agent.features(amount, loaded, day_total + amount,
                               settled_total(db, wallet) + amount, seq, ctx[wallet], shops_today)
            p, reasons = agent.score(model, x)
            band = agent.band(p)
            codes = [c for c, _ in reasons]
        else:                                   # no profiling: a person checks bigger payments
            p, band = None, ("review" if amount > NO_AI_REVIEW_ABOVE else "ok")
            codes = ["no_ai_consent"] if band == "review" else []
        audit_log(db, "agent", "risk_check", f"wallet:{wallet}",
                  {"seq": seq, "amount": amount, "band": band, "model": model["version"],
                   "score": None if p is None else round(p, 3), "reasons": codes})
        if band == "ok":
            return None
        return band, p, codes

    def settle_one(db, shop, payment, skip_ai=False, ctx=None):
        data, cert = check_payment(public, payment)
        if data["shop"] != shop:
            raise Rejected("payment belongs to another shop")
        wallet, seq, owner = data["wallet"], data["seq"], cert["owner"]
        if db.execute("SELECT 1 FROM wallets WHERE wallet=?", (wallet,)).fetchone() is None:
            raise Rejected("unknown wallet")
        open_case = db.execute("SELECT payment FROM cases WHERE wallet=? AND seq=? "
                               "AND status='open'", (wallet, seq)).fetchone()
        if open_case and not skip_ai:
            if json.loads(open_case[0])["pay"]["d"] == payment["pay"]["d"]:
                return "held", "waiting for a person to review"
            block(db, wallet, f"double spend by {owner} (payment {seq})")
            audit_log(db, "server", "wallet_blocked", f"wallet:{wallet}",
                      {"why": "double spend with a held payment", "seq": seq})
            raise Rejected(f"double spend by {owner}, wallet blocked")
        old = db.execute("SELECT data FROM settled WHERE wallet=? AND seq=?",
                         (wallet, seq)).fetchone()
        if old:
            if old[0] == payment["pay"]["d"]:
                return "duplicate", "already settled"
            block(db, wallet, f"double spend by {owner} (payment {seq})")
            audit_log(db, "server", "wallet_blocked", f"wallet:{wallet}",
                      {"why": "double spend", "seq": seq})
            raise Rejected(f"double spend by {owner}, wallet blocked")
        amount = data["amount"]
        loaded = db.execute("SELECT loaded FROM wallets WHERE wallet=?", (wallet,)).fetchone()[0]
        if settled_total(db, wallet) + amount > loaded:
            block(db, wallet, f"overspend by {owner}")
            raise Rejected(f"overspend by {owner}, wallet blocked")
        day = date.fromisoformat(data["day"])
        expiry = datetime.fromtimestamp(int(cert["expires"]), timezone.utc).date()
        latest = min(date.today(), expiry) + timedelta(days=1)  # 1 day for time zones
        if day > latest:
            block(db, wallet, f"impossible payment date from {owner}")
            raise Rejected(f"impossible payment date from {owner}, wallet blocked")
        day_total = db.execute(
            "SELECT COALESCE(SUM(amount),0) FROM settled WHERE wallet=? AND day=?",
            (wallet, data["day"])).fetchone()[0]
        if day_total + amount > DAILY_LIMIT:
            block(db, wallet, f"daily limit broken by {owner}")
            raise Rejected(f"daily limit broken by {owner}, wallet blocked")
        if ai and not skip_ai:
            held = triage(db, shop, data, cert, amount, loaded, day_total,
                          ctx if ctx is not None else {})
            if held:
                band, p, codes = held
                cur = db.execute(
                    "INSERT INTO cases(ts, kind, wallet, shop, amount, seq, score, band, "
                    "reasons, payment, status) VALUES(?,?,?,?,?,?,?,?,?,?,'open')",
                    (int(time.time()), "payment_review", wallet, shop, amount, seq, p, band,
                     json.dumps(codes), json.dumps(payment)))
                audit_log(db, "agent", "case_opened", f"case:{cur.lastrowid}",
                          {"band": band, "reasons": codes})
                return "held", "waiting for a person to review"
        db.execute("INSERT INTO settled VALUES(?,?,?,?,?,?)",
                   (wallet, seq, payment["pay"]["d"], shop, amount, data["day"]))
        db.execute("UPDATE shops SET earned = earned + ? WHERE name=?", (amount, shop))
        return "settled", f"Rs {amount} from {owner}"

    def report(db, pair):
        """Two different signed payments with one number prove a double spend."""
        if len(pair) != 2:
            raise Rejected("bad proof")
        a, cert = check_payment(public, pair[0])
        b, _ = check_payment(public, pair[1])
        if (a["wallet"], a["seq"]) == (b["wallet"], b["seq"]) and \
                pair[0]["pay"]["d"] != pair[1]["pay"]["d"]:
            block(db, a["wallet"], f"offline proof of double spend by {cert['owner']}")
            audit_log(db, "server", "wallet_blocked", f"wallet:{a['wallet']}",
                      {"why": "offline proof of double spend", "seq": a["seq"]})

    # ---- public ------------------------------------------------------------

    @app.get("/info")
    def info():
        return {"public_key": b64(public), "simulated": True,
                "limits": {"per_payment": PER_PAYMENT_LIMIT, "daily": DAILY_LIMIT,
                           "wallet": WALLET_LIMIT, "valid_days": VALID_SECONDS // 86400}}

    @app.post("/signup")
    def signup(req: SignupRequest, request: Request):
        limiter(request, "auth", auth_per_minute)
        name = req.name.strip()
        if not 1 <= len(name) <= 40:
            raise HTTPException(400, "Name must be 1 to 40 characters")
        if not re.fullmatch(r"\d{10}", req.phone):
            raise HTTPException(400, "Phone must be 10 digits")
        if len(req.password) < 8:
            raise HTTPException(400, "Password must be at least 8 characters")
        if not re.fullmatch(r"\d{4,6}", req.upi_pin):
            raise HTTPException(400, "UPI PIN must be 4 to 6 digits")
        if not req.consent_payments:
            raise HTTPException(400, "You must agree to payment processing to open an account")
        token = secrets.token_urlsafe(24)
        pw_salt, pw_hash = new_secret(req.password)
        upi_salt, upi_hash = new_secret(req.upi_pin)
        with lock, closing(connect()) as db, db:
            if db.execute("SELECT 1 FROM users WHERE phone=?", (req.phone,)).fetchone():
                raise HTTPException(409, "This phone number already has an account")
            cur = db.execute(
                "INSERT INTO users(name, phone, pw_salt, pw_hash, upi_salt, upi_hash, "
                "bank_balance, token_hash) VALUES(?,?,?,?,?,?,0,?)",
                (name, req.phone, pw_salt, pw_hash, upi_salt, upi_hash,
                 hashlib.sha256(token.encode()).hexdigest()))
            bank_entry(db, cur.lastrowid, "Simulated bank account opened", SIM_BANK_START)
            set_consent(db, cur.lastrowid, "payments", True)
            if req.consent_fraud_check:
                set_consent(db, cur.lastrowid, "fraud_check", True)
            log(db, f"account created for {name}")
        return {"token": token, "name": name}

    @app.post("/login")
    def login(req: LoginRequest, request: Request):
        limiter(request, "auth", auth_per_minute)
        token = secrets.token_urlsafe(24)
        with lock, closing(connect()) as db, db:
            row = db.execute("SELECT id, name FROM users WHERE phone=?", (req.phone,)).fetchone()
            if row is None:
                raise HTTPException(401, "Wrong phone or password")
            check_secret(db, row[0], "pw", req.password)
            db.execute("UPDATE users SET token_hash=? WHERE id=?",
                       (hashlib.sha256(token.encode()).hexdigest(), row[0]))
        return {"token": token, "name": row[1]}

    # ---- needs login ---------------------------------------------------------

    @app.get("/bank")
    def bank(authorization: str | None = Header(default=None)):
        with closing(connect()) as db:
            uid, name = current_user(db, authorization)
            balance = db.execute("SELECT bank_balance FROM users WHERE id=?", (uid,)).fetchone()[0]
            tx = db.execute("SELECT ts, text, amount FROM bank_tx WHERE user_id=? "
                            "ORDER BY id DESC LIMIT 15", (uid,)).fetchall()
            shops = db.execute("SELECT name, earned, paid_out FROM shops WHERE owner_user=?",
                               (uid,)).fetchall()
        return {"name": name, "simulated": True, "bank_balance": balance,
                "transactions": [{"ts": t, "text": x, "amount": a} for t, x, a in tx],
                "shops": [{"name": n, "earned": e, "paid_out": p} for n, e, p in shops]}

    @app.post("/wallet/create")
    def wallet_create(req: CreateWalletRequest,
                      authorization: str | None = Header(default=None)):
        try:
            raw = base64.b64decode(req.public_key, validate=True)
        except ValueError:
            raw = b""
        if len(raw) != 32:
            raise HTTPException(400, "Bad public key")
        if not check_int(req.amount, 1, WALLET_LIMIT):
            raise HTTPException(400, f"Amount must be 1 to {WALLET_LIMIT}")
        wallet = secrets.token_urlsafe(9)
        with lock, closing(connect()) as db, db:
            uid, name = current_user(db, authorization)
            if not has_consent(db, uid, "payments"):
                raise HTTPException(403, "Consent to payment processing is needed")
            check_secret(db, uid, "upi", req.upi_pin)
            balance = db.execute("SELECT bank_balance FROM users WHERE id=?", (uid,)).fetchone()[0]
            if req.amount > balance:
                raise HTTPException(400, "Not enough money in the simulated bank account")
            bank_entry(db, uid, "Added to wallet", -req.amount)
            db.execute("INSERT INTO wallets VALUES(?,?,?,?,0)", (wallet, uid, name, req.amount))
            log(db, f"wallet {wallet} created for {name} with Rs {req.amount}")
        return {"cert": make_cert(wallet, name, req.public_key, req.amount)}

    @app.post("/wallet/topup")
    def wallet_topup(req: TopupRequest,
                     authorization: str | None = Header(default=None)):
        if not check_int(req.amount, 1, WALLET_LIMIT):
            raise HTTPException(400, f"Amount must be 1 to {WALLET_LIMIT}")
        with lock, closing(connect()) as db, db:
            uid, name = current_user(db, authorization)
            cert, loaded, blocked = own_wallet(db, uid, req.cert)
            if blocked:
                raise HTTPException(403, "Wallet is blocked")
            check_secret(db, uid, "upi", req.upi_pin)
            new_loaded = loaded + req.amount
            if new_loaded - settled_total(db, cert["wallet"]) > WALLET_LIMIT:
                raise HTTPException(400, f"A wallet can hold at most Rs {WALLET_LIMIT}")
            balance = db.execute("SELECT bank_balance FROM users WHERE id=?", (uid,)).fetchone()[0]
            if req.amount > balance:
                raise HTTPException(400, "Not enough money in the simulated bank account")
            bank_entry(db, uid, "Added to wallet", -req.amount)
            db.execute("UPDATE wallets SET loaded=? WHERE wallet=?", (new_loaded, cert["wallet"]))
            log(db, f"wallet {cert['wallet']} topped up by Rs {req.amount}")
        return {"cert": make_cert(cert["wallet"], cert["owner"], cert["key"], new_loaded)}

    @app.post("/renew")
    def renew(req: RenewRequest, authorization: str | None = Header(default=None)):
        with closing(connect()) as db:
            uid, _ = current_user(db, authorization)
            cert, loaded, blocked = own_wallet(db, uid, req.cert)
        if blocked:
            raise HTTPException(403, "Wallet is blocked")
        return {"cert": make_cert(cert["wallet"], cert["owner"], cert["key"], loaded)}

    @app.post("/sync")
    def sync(req: SyncRequest, authorization: str | None = Header(default=None)):
        if not 1 <= len(req.shop) <= 40:
            raise HTTPException(400, "Shop name must be 1 to 40 characters")
        results = []
        with lock, closing(connect()) as db, db:
            uid, _ = current_user(db, authorization)
            if not has_consent(db, uid, "payments"):
                raise HTTPException(403, "Consent to payment processing is needed")
            ctx = {}
            owner = db.execute("SELECT owner_user FROM shops WHERE name=?", (req.shop,)).fetchone()
            if owner is None:
                db.execute("INSERT INTO shops VALUES(?,?,0,0)", (req.shop, uid))
            elif owner[0] != uid:
                raise HTTPException(403, "This shop name belongs to another account")
            for payment in req.payments[:MAX_BATCH]:
                try:
                    status, message = settle_one(db, req.shop, payment, ctx=ctx)
                except Rejected as error:
                    status, message = "rejected", str(error)
                except (KeyError, TypeError):
                    status, message = "rejected", "malformed payment"
                results.append({"status": status, "message": message})
            for pair in req.proofs[:MAX_BATCH]:
                try:
                    report(db, pair)
                except (Rejected, KeyError, TypeError):
                    pass
            blocked = [r[0] for r in db.execute("SELECT wallet FROM wallets WHERE blocked=1")]
        return {"results": results, "blocked": blocked}

    @app.post("/payout")
    def payout(req: PayoutRequest, authorization: str | None = Header(default=None)):
        with lock, closing(connect()) as db, db:
            uid, _ = current_user(db, authorization)
            row = db.execute("SELECT owner_user, earned, paid_out FROM shops WHERE name=?",
                             (req.shop,)).fetchone()
            if row is None or row[0] != uid:
                raise HTTPException(403, "You do not own this shop. Sync it first")
            amount = row[1] - row[2]
            if amount <= 0:
                raise HTTPException(400, "Nothing to withdraw. Sync first to settle payments")
            db.execute("UPDATE shops SET paid_out = earned WHERE name=?", (req.shop,))
            bank_entry(db, uid, f"Earnings of {req.shop}", amount)
            balance = db.execute("SELECT bank_balance FROM users WHERE id=?", (uid,)).fetchone()[0]
        return {"amount": amount, "bank_balance": balance}

    # ---- consent, status, my data ----------------------------------------------

    @app.get("/model")
    def get_model():
        """The small risk model, so the phone can also score payments offline."""
        return model

    @app.get("/consent")
    def consent_list(authorization: str | None = Header(default=None)):
        with closing(connect()) as db:
            uid, _ = current_user(db, authorization)
            out = []
            for purpose, (required, text) in PURPOSES.items():
                row = db.execute("SELECT granted_ts, withdrawn_ts FROM consents "
                                 "WHERE user_id=? AND purpose=?", (uid, purpose)).fetchone()
                out.append({"purpose": purpose, "required": required, "text": text,
                            "granted": bool(row and row[1] is None),
                            "since": row[0] if row else None,
                            "withdrawn": row[1] if row else None})
        return {"version": CONSENT_VERSION, "purposes": out}

    @app.post("/consent/{purpose}/{action}")
    def consent_change(purpose: str, action: str,
                       authorization: str | None = Header(default=None)):
        if purpose not in PURPOSES or action not in ("grant", "withdraw"):
            raise HTTPException(404, "Unknown consent")
        with lock, closing(connect()) as db, db:
            uid, _ = current_user(db, authorization)
            set_consent(db, uid, purpose, action == "grant")
        return {"purpose": purpose, "granted": action == "grant"}

    def my_cases(db, uid):
        rows = db.execute(
            "SELECT c.id, c.ts, c.kind, c.amount, c.band, c.reasons, c.status, c.note, "
            "c.decided_ts, CASE WHEN w.user_id=? THEN 'payer' ELSE 'shop' END "
            "FROM cases c LEFT JOIN wallets w ON w.wallet=c.wallet "
            "LEFT JOIN shops s ON s.name=c.shop "
            "WHERE w.user_id=? OR s.owner_user=? ORDER BY c.id DESC LIMIT 50",
            (uid, uid, uid)).fetchall()
        return [{"id": i, "ts": ts, "kind": k, "amount": a, "priority": b,
                 "reason_codes": json.loads(r), "status": st, "note": n,
                 "decided_ts": d, "role": role}
                for i, ts, k, a, b, r, st, n, d, role in rows]

    @app.get("/cases")
    def cases(authorization: str | None = Header(default=None)):
        """What happened to my held payments, and why. Status view for the user."""
        with closing(connect()) as db:
            uid, _ = current_user(db, authorization)
            return {"cases": my_cases(db, uid)}

    @app.get("/me/export")
    def me_export(authorization: str | None = Header(default=None)):
        with lock, closing(connect()) as db, db:
            uid, _ = current_user(db, authorization)
            user = db.execute("SELECT name, phone, bank_balance FROM users WHERE id=?",
                              (uid,)).fetchone()
            data = {
                "profile": {"name": user[0], "phone": user[1], "bank_balance": user[2]},
                "bank_transactions": [{"ts": t, "text": x, "amount": a} for t, x, a in db.execute(
                    "SELECT ts, text, amount FROM bank_tx WHERE user_id=? ORDER BY id", (uid,))],
                "problem_reports": [{"ts": t, "via": v, "text": x, "status": st} for t, v, x, st in db.execute(
                    "SELECT ts, via, text, status FROM reports WHERE user_id=? ORDER BY id", (uid,))],
                "wallets": [{"wallet": w, "loaded": l, "blocked": bool(b)} for w, l, b in db.execute(
                    "SELECT wallet, loaded, blocked FROM wallets WHERE user_id=?", (uid,))],
                "shops": [{"name": n, "earned": e, "paid_out": p} for n, e, p in db.execute(
                    "SELECT name, earned, paid_out FROM shops WHERE owner_user=?", (uid,))],
                "consents": [{"purpose": p, "version": v, "granted": g, "withdrawn": w}
                             for p, v, g, w in db.execute(
                    "SELECT purpose, version, granted_ts, withdrawn_ts FROM consents WHERE user_id=?",
                    (uid,))],
                "cases": my_cases(db, uid),
            }
            audit_log(db, f"user:{uid}", "data_exported", f"user:{uid}")
        return data

    @app.post("/me/delete")
    def me_delete(req: DeleteRequest, authorization: str | None = Header(default=None)):
        """Erases name, phone, login and consents. Refuses while money is still in play."""
        with lock, closing(connect()) as db, db:
            uid, _ = current_user(db, authorization)
            check_secret(db, uid, "pw", req.password)
            open_wallet = db.execute(
                "SELECT 1 FROM wallets w WHERE w.user_id=? AND w.loaded > "
                "COALESCE((SELECT SUM(amount) FROM settled s WHERE s.wallet=w.wallet),0)",
                (uid,)).fetchone()
            unpaid = db.execute("SELECT 1 FROM shops WHERE owner_user=? AND earned > paid_out",
                                (uid,)).fetchone()
            open_case = db.execute(
                "SELECT 1 FROM cases c LEFT JOIN wallets w ON w.wallet=c.wallet "
                "LEFT JOIN shops s ON s.name=c.shop WHERE c.status='open' AND "
                "(w.user_id=? OR s.owner_user=?)", (uid, uid)).fetchone()
            if open_wallet or unpaid or open_case:
                raise HTTPException(409, "Finish pending money first: unspent wallet balance, "
                                         "unpaid shop earnings or payments under review")
            name = db.execute("SELECT name FROM users WHERE id=?", (uid,)).fetchone()[0]
            # the plain event log and decided cases also hold the name: scrub them too
            db.execute("UPDATE events SET text=REPLACE(text, ?, 'deleted user')", (name,))
            db.execute("UPDATE cases SET payment='{}' WHERE status!='open' AND wallet IN "
                       "(SELECT wallet FROM wallets WHERE user_id=?)", (uid,))
            db.execute("UPDATE users SET name='deleted', phone=?, pw_salt='', pw_hash='', "
                       "upi_salt='', upi_hash='', token_hash=NULL, bank_balance=0 WHERE id=?",
                       (f"deleted-{uid}", uid))
            db.execute("DELETE FROM consents WHERE user_id=?", (uid,))
            db.execute("UPDATE reports SET text='[deleted by user]' WHERE user_id=?", (uid,))
            db.execute("DELETE FROM bank_tx WHERE user_id=?", (uid,))
            db.execute("UPDATE wallets SET owner='deleted' WHERE user_id=?", (uid,))
            audit_log(db, f"user:{uid}", "account_deleted", f"user:{uid}",
                      {"kept": "pseudonymous ledger rows needed by shops"})
        return {"deleted": True}

    # ---- reports ("report a problem") and the simulated SMS desk -----------------

    class ReportRequest(BaseModel):
        text: str

    def add_report(db, uid, via, text):
        text = text.strip()[:500]
        if not text:
            raise HTTPException(400, "Please say what went wrong")
        cur = db.execute("INSERT INTO reports(ts, user_id, via, text, status) VALUES(?,?,?,?, 'open')",
                         (int(time.time()), uid, via, text))
        audit_log(db, f"user:{uid}", "report_opened", f"report:{cur.lastrowid}", {"via": via})
        return cur.lastrowid

    @app.post("/report")
    def report_problem(req: ReportRequest, request: Request,
               authorization: str | None = Header(default=None)):
        limiter(request, "report", 20)
        with lock, closing(connect()) as db, db:
            uid, _ = current_user(db, authorization)
            return {"report_id": add_report(db, uid, "app", req.text), "status": "open"}

    @app.get("/reports")
    def my_reports(authorization: str | None = Header(default=None)):
        with closing(connect()) as db:
            uid, _ = current_user(db, authorization)
            rows = db.execute("SELECT id, ts, via, text, status, note FROM reports "
                              "WHERE user_id=? ORDER BY id DESC LIMIT 50", (uid,)).fetchall()
        return {"reports": [{"id": i, "ts": t, "via": v, "text": x, "status": st, "note": n or ""}
                            for i, t, v, x, st, n in rows]}

    class SmsRequest(BaseModel):
        phone: str
        text: str

    @app.post("/sms/simulate")
    def sms_desk(req: SmsRequest, request: Request):
        """SIMULATED SMS desk for people with no data. A real one would sit behind a licensed
        SMS gateway and could not trust the sender number alone, so it gives out only
        non-sensitive counts, never balances or personal details."""
        limiter(request, "sms", 20)
        words = req.text.strip().split(None, 1)
        command = words[0].upper() if words else ""
        with lock, closing(connect()) as db, db:
            row = db.execute("SELECT id FROM users WHERE phone=?", (req.phone.strip(),)).fetchone()
            if command == "HELP" or row is None:
                return {"simulated": True,
                        "reply": "Offline Pay. Send STATUS to hear about held payments, "
                                 "or REPORT and your problem. Not a real bank."}
            uid = row[0]
            if command == "STATUS":
                held = db.execute(
                    "SELECT COUNT(*) FROM cases WHERE status='open' AND (wallet IN "
                    "(SELECT wallet FROM wallets WHERE user_id=?) OR shop IN "
                    "(SELECT name FROM shops WHERE owner_user=?))", (uid, uid)).fetchone()[0]
                reports = db.execute("SELECT COUNT(*) FROM reports WHERE user_id=? AND status='open'",
                                     (uid,)).fetchone()[0]
                return {"simulated": True,
                        "reply": f"{held} payment(s) waiting for a person to check. "
                                 f"{reports} problem report(s) open."}
            if command == "REPORT" and len(words) == 2:
                rid = add_report(db, uid, "sms", words[1])
                return {"simulated": True, "reply": f"Thank you. Problem noted, number {rid}. A person will look."}
            return {"simulated": True, "reply": "Not understood. Send HELP."}

    # ---- human review (admin) ---------------------------------------------------

    def need_admin(key):
        if not hmac.compare_digest((key or "").encode(), admin_key.encode()):
            raise HTTPException(403, "Add ?key=YOUR_ADMIN_KEY to the address")

    @app.get("/admin/cases")
    def admin_cases(key: str = "", status: str = "open"):
        need_admin(key)
        with closing(connect()) as db:
            rows = db.execute(
                "SELECT id, ts, wallet, shop, amount, score, band, reasons, status, note "
                "FROM cases WHERE status=? ORDER BY id", (status,)).fetchall()
        return [{"id": i, "ts": t, "wallet": w, "shop": sh, "amount": a, "score": sc,
                 "priority": b, "reason_codes": json.loads(r), "status": st, "note": n}
                for i, t, w, sh, a, sc, b, r, st, n in rows]

    @app.post("/admin/cases/{case_id}/decide")
    def admin_decide(case_id: int, key: str = "", decision: str = "", note: str = ""):
        """A person approves or rejects a held payment. Only they can make it final."""
        need_admin(key)
        if decision not in ("approve", "reject"):
            raise HTTPException(400, "decision must be approve or reject")
        with lock, closing(connect()) as db, db:
            row = db.execute("SELECT shop, payment, status FROM cases WHERE id=?",
                             (case_id,)).fetchone()
            if row is None:
                raise HTTPException(404, "Unknown case")
            if row[2] != "open":
                raise HTTPException(409, "Case already decided")
            status = "rejected"
            if decision == "approve":
                try:
                    settle_one(db, row[0], json.loads(row[1]), skip_ai=True)
                    status = "approved"
                except Rejected as error:
                    status, note = "failed_rules", f"{note} (rules: {error})".strip()
            db.execute("UPDATE cases SET status=?, decided_by='admin', decided_ts=?, note=? "
                       "WHERE id=?", (status, int(time.time()), note, case_id))
            audit_log(db, "admin", "case_decided", f"case:{case_id}",
                      {"decision": decision, "result": status})
        return {"id": case_id, "status": status}

    @app.post("/admin/wallets/{wallet}/unblock")
    def admin_unblock(wallet: str, key: str = "", note: str = ""):
        """Appeal path: a person can lift a block after checking."""
        need_admin(key)
        with lock, closing(connect()) as db, db:
            if db.execute("SELECT 1 FROM wallets WHERE wallet=?", (wallet,)).fetchone() is None:
                raise HTTPException(404, "Unknown wallet")
            db.execute("UPDATE wallets SET blocked=0 WHERE wallet=?", (wallet,))
            audit_log(db, "admin", "wallet_unblocked", f"wallet:{wallet}", {"note": note})
        return {"wallet": wallet, "blocked": False}

    @app.get("/admin/audit")
    def admin_audit(key: str = "", limit: int = 50):
        need_admin(key)
        with closing(connect()) as db:
            ok, n, bad = audit_check(db)
            rows = db.execute("SELECT id, ts, actor, action, subject, detail FROM audit "
                              "ORDER BY id DESC LIMIT ?", (max(1, min(limit, 500)),)).fetchall()
        return {"chain_ok": ok, "rows_checked": n, "first_bad_row": bad,
                "latest": [{"id": i, "ts": t, "actor": a, "action": ac, "subject": su,
                            "detail": json.loads(d)} for i, t, a, ac, su, d in rows]}

    @app.get("/admin/reports")
    def admin_reports(key: str = "", status: str = "open"):
        need_admin(key)
        with closing(connect()) as db:
            rows = db.execute("SELECT id, ts, user_id, via, text, status, note FROM reports "
                              "WHERE status=? ORDER BY id", (status,)).fetchall()
        return [{"id": i, "ts": t, "user": u, "via": v, "text": x, "status": st, "note": n or ""}
                for i, t, u, v, x, st, n in rows]

    @app.post("/admin/reports/{report_id}/resolve")
    def admin_resolve_report(report_id: int, key: str = "", note: str = ""):
        need_admin(key)
        with lock, closing(connect()) as db, db:
            cur = db.execute("UPDATE reports SET status='resolved', decided_ts=?, note=? "
                             "WHERE id=? AND status='open'", (int(time.time()), note[:300], report_id))
            if cur.rowcount == 0:
                raise HTTPException(404, "No such open report")
            audit_log(db, "admin", "report_resolved", f"report:{report_id}", {})
        return {"resolved": report_id}

    @app.get("/admin/feedback")
    def admin_feedback(key: str = ""):
        """What reviewers decided on AI flags. Rows kept so the model could be retrained later
        (it is NOT retrained automatically)."""
        need_admin(key)
        with closing(connect()) as db:
            rows = db.execute("SELECT score, band, reasons, status FROM cases "
                              "WHERE status IN ('approved','rejected')").fetchall()
        approved = sum(1 for r in rows if r[3] == "approved")
        return {"decided": len(rows), "approved_by_person": approved,
                "rejected_by_person": len(rows) - approved,
                "share_approved": round(approved / len(rows), 3) if rows else None,
                "note": "Approved flags are probably false alarms. Not retrained automatically.",
                "rows": [{"score": sc, "band": b, "reason_codes": json.loads(r), "decision": st}
                         for sc, b, r, st in rows]}

    @app.get("/admin", response_class=HTMLResponse)
    def admin(key: str = ""):
        if not hmac.compare_digest(key.encode(), admin_key.encode()):
            raise HTTPException(403, "Add ?key=YOUR_ADMIN_KEY to the address")
        with closing(connect()) as db:
            users = [(n, ("******" + p[-4:]) if len(p) >= 4 else p, b) for n, p, b in db.execute(
                "SELECT name, phone, bank_balance FROM users ORDER BY name")]
            cases_open = db.execute(
                "SELECT id, shop, amount, band, reasons, score FROM cases WHERE status='open' "
                "ORDER BY id").fetchall()
            audit_ok, audit_n, _ = audit_check(db)
            wallets = db.execute(
                "SELECT w.wallet, w.owner, w.loaded, w.blocked, "
                "COALESCE((SELECT SUM(amount) FROM settled s WHERE s.wallet=w.wallet),0) "
                "FROM wallets w ORDER BY w.owner").fetchall()
            shops = db.execute("SELECT name, earned, paid_out FROM shops ORDER BY name").fetchall()
            events = db.execute("SELECT ts, text FROM events ORDER BY ts DESC, rowid DESC LIMIT 30").fetchall()

        def table(head, rows):
            body = "".join("<tr>" + "".join(f"<td>{html.escape(str(c))}</td>" for c in r) + "</tr>"
                           for r in rows)
            return ("<table border=1 cellpadding=6><tr>" +
                    "".join(f"<th>{h}</th>" for h in head) + "</tr>" + body + "</table>")

        stamp = lambda t: datetime.fromtimestamp(t).strftime("%d-%m %H:%M:%S")
        return ("<html><body style='font-family:sans-serif'>"
                "<h1>Offline Pay admin (SIMULATED bank, no real money)</h1>"
                f"<h2>Payments waiting for a person ({len(cases_open)})</h2>" +
                "".join(
                    f"<form method=post style='margin:6px 0' action='/admin/cases/{i}/decide?key={html.escape(key)}&decision=approve'>"
                    f"#{i} shop {html.escape(sh)}: Rs {a}, priority {b}, reasons {html.escape(r)} "
                    f"<button>Approve</button>"
                    f"<button formaction='/admin/cases/{i}/decide?key={html.escape(key)}&decision=reject'>Reject</button></form>"
                    for i, sh, a, b, r, sc in cases_open) +
                f"<p>Audit log chain: {'OK' if audit_ok else 'BROKEN'} ({audit_n} rows)</p>"
                "<h2>Accounts (phones masked)</h2>" + table(["Name", "Phone", "Bank balance"], users) +
                "<h2>Wallets</h2>" +
                table(["Wallet", "Owner", "Loaded", "Blocked", "Settled so far"],
                      [(w, o, l, "YES" if b else "no", s) for w, o, l, b, s in wallets]) +
                "<h2>Shops</h2>" + table(["Shop", "Earned", "Withdrawn"], shops) +
                "<h2>Recent events</h2>" + table(["Time", "Event"], [(stamp(t), x) for t, x in events]) +
                "</body></html>")

    return app


def lan_address():
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.connect(("10.255.255.255", 1))
            return s.getsockname()[0]
    except OSError:
        return "YOUR-PC-IP"


if __name__ == "__main__":
    import uvicorn
    print(f"\nSIMULATED BANK. No real money moves.\n"
          f"In the phone app, use:  http://{lan_address()}:8000\n"
          "Admin page on this PC:  http://localhost:8000/admin?key=admin\n")
    import sys
    if not (os.environ.get("OFFLINE_PAY_ADMIN_KEY") or os.environ.get("CAMPUSPAY_ADMIN_KEY")):
        print("WARNING: the admin key is the default 'admin'. Before anyone else can reach this\n"
              "server, set your own:  set OFFLINE_PAY_ADMIN_KEY=something-long   (Windows)\n")
    here = os.path.dirname(os.path.abspath(__file__))
    ssl_args = {}
    if "--https" in sys.argv:
        cert, keyfile = os.path.join(here, "offline_pay_cert.pem"), os.path.join(here, "offline_pay_cert.key")
        if not (os.path.exists(cert) and os.path.exists(keyfile)):
            raise SystemExit("Run  python make_cert.py  first to make a test certificate.")
        ssl_args = {"ssl_certfile": cert, "ssl_keyfile": keyfile}
        print("HTTPS is on with a self-signed test certificate. The phone app will refuse it "
              "until the certificate is trusted on the phone; plain http stays the default for the demo.\n")
    uvicorn.run(create_app(), host="0.0.0.0", port=8000, **ssl_args)
