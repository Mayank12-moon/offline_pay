"""Fraud triage agent for Offline Pay (prototype).

A tiny logistic-regression model trained on SYNTHETIC data only. It scores a
payment at settlement time and explains the score with plain reason codes.
It never blocks or rejects anything by itself: a risky score only opens a case
for a human reviewer (human approval before any irreversible action).

The weights are small enough to run on the shop's phone, offline: the same
model.json is downloaded by the app (GET /model).

Retrain:  python agent.py train      (writes model.json)
"""
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
MODEL_PATH = os.path.join(HERE, "model.json")

PER_PAYMENT_LIMIT = 500
DAILY_LIMIT = 1000

# Feature order is part of the model file. The app uses the same order.
FEATURES = ["amount_ratio", "day_ratio", "total_ratio", "round_amount",
            "near_cap", "new_wallet", "burst", "many_shops"]

# plain-language reason for each feature (the app translates the codes)
REASONS = {
    "amount_ratio": "This payment is a large part of the wallet",
    "day_ratio": "Most of today's limit is being used",
    "total_ratio": "The wallet is almost empty after this payment",
    "round_amount": "A round, large amount",
    "near_cap": "The amount is close to the per-payment limit",
    "new_wallet": "A very new wallet",
    "burst": "Many payments arrived together",
    "many_shops": "Used at several shops in one day",
}

REVIEW_AT = 0.35      # at or above this a human looks at it
HIGH_AT = 0.75        # marked high priority for the reviewer


def features(amount, loaded, day_spent, total_spent, seq, batch_count=1, shops_today=1):
    """All inputs are numbers the payment itself carries, except batch_count and
    shops_today, which only the server knows (the phone uses 1 and 1)."""
    loaded = max(loaded, 1)
    return [
        min(amount / loaded, 1.0),
        min(day_spent / DAILY_LIMIT, 1.0),
        min(total_spent / loaded, 1.0),
        1.0 if amount >= 100 and amount % 100 == 0 else 0.0,
        1.0 if amount >= 0.9 * PER_PAYMENT_LIMIT else 0.0,
        1.0 if seq <= 2 else 0.0,
        min(max(batch_count - 1, 0) / 5.0, 1.0),
        min(max(shops_today - 1, 0) / 4.0, 1.0),
    ]


def sigmoid(z):
    z = max(-30.0, min(30.0, z))
    return 1.0 / (1.0 + math.exp(-z))


def load_model(path=MODEL_PATH):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def score(model, x):
    """Returns (probability 0..1, reasons list of (code, text)) for feature list x."""
    w, b = model["weights"], model["bias"]
    contrib = [wi * xi for wi, xi in zip(w, x)]
    p = sigmoid(sum(contrib) + b)
    ranked = sorted(range(len(x)), key=lambda i: contrib[i], reverse=True)
    reasons = [(FEATURES[i], REASONS[FEATURES[i]]) for i in ranked
               if contrib[i] > 0.4][:3]
    return p, reasons


def band(p):
    return "high" if p >= HIGH_AT else "review" if p >= REVIEW_AT else "ok"


# ---- training on synthetic data ------------------------------------------------

def synthetic(n, seed):
    import numpy as np
    rng = np.random.default_rng(seed)
    X, y = [], []
    for _ in range(n):
        fraud = rng.random() < 0.25
        loaded = float(rng.choice([200, 300, 500, 1000, 2000]))
        if not fraud:                                   # everyday canteen-style use
            amount = float(np.clip(rng.lognormal(3.6, 0.7), 5, 300))
            amount = round(amount / 5) * 5 or 5
            spent_before = float(rng.uniform(0, 0.6)) * loaded
            seq = int(rng.integers(1, 40))
            batch = int(rng.integers(1, 4))
            shops = int(rng.integers(1, 3))
        else:
            kind = rng.integers(0, 3)
            if kind == 0:                               # drain the wallet fast
                amount = float(rng.choice([400, 450, 500]))
                spent_before = float(rng.uniform(0.3, 0.8)) * loaded
                seq = int(rng.integers(1, 5)); batch = int(rng.integers(1, 3)); shops = int(rng.integers(1, 3))
            elif kind == 1:                             # burst across shops
                amount = float(rng.choice([100, 200, 300]))
                spent_before = float(rng.uniform(0.1, 0.6)) * loaded
                seq = int(rng.integers(2, 12)); batch = int(rng.integers(4, 9)); shops = int(rng.integers(3, 6))
            else:                                       # near-limit day
                amount = float(rng.choice([250, 300, 400]))
                spent_before = float(rng.uniform(0.5, 0.9)) * loaded
                seq = int(rng.integers(1, 10)); batch = int(rng.integers(2, 6)); shops = int(rng.integers(2, 5))
        amount = min(amount, loaded, PER_PAYMENT_LIMIT)
        day_spent = min(spent_before + amount, DAILY_LIMIT)
        X.append(features(amount, loaded, day_spent, spent_before + amount, seq, batch, shops))
        y.append(1.0 if fraud else 0.0)
    return np.array(X), np.array(y)


def train(path=MODEL_PATH, seed=7):
    import numpy as np
    X, y = synthetic(6000, seed)
    w = np.zeros(X.shape[1]); b = 0.0
    for _ in range(3000):                               # plain gradient descent
        p = 1 / (1 + np.exp(-(X @ w + b)))
        g = p - y
        w -= 0.5 * (X.T @ g) / len(y) + 0.001 * w
        b -= 0.5 * g.mean()
    Xt, yt = synthetic(3000, seed + 1)                  # fresh synthetic test set
    pt = 1 / (1 + np.exp(-(Xt @ w + b)))
    review = pt >= REVIEW_AT
    metrics = {"synthetic_test_recall": float(review[yt == 1].mean()),
               "synthetic_test_false_alarm": float(review[yt == 0].mean()),
               "note": "Measured on SYNTHETIC data only. Not evidence for real-world accuracy."}
    model = {"version": "synthetic-lr-1", "features": FEATURES, "weights": [round(float(v), 4) for v in w],
             "bias": round(float(b), 4), "review_at": REVIEW_AT, "high_at": HIGH_AT, "metrics": metrics}
    with open(path, "w", encoding="utf-8") as f:
        json.dump(model, f, indent=2)
    return model


if __name__ == "__main__":
    if sys.argv[1:] == ["train"]:
        m = train()
        print(json.dumps(m, indent=2))
    else:
        print("usage: python agent.py train")
