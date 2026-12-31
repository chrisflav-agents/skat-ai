#!/usr/bin/env python3
"""Fit the calibration of skat-ai's bidding (`SkatAi/Bidding.lean`) to games it played itself.

    python3 scripts/calibration.py NAME SHARD_DIR [SHARD_DIR ...]

Data: shards of a local tournament (`scripts/shards.sh`, full league, without `--quiet`) in
which the submission NAME runs skat-ai with `--verbose`. A shard is `K.json` (the harness's
record of every game) and `K.err` (the submissions' stderr). For every game skat-ai declares
it prints, at the declaration,

    [skat-ai] declare KIND hand H announced A bid B: win rate Q, open-hand P

where P is the value network's open-hand win probability of the declared game (for a pickup:
of the kept ten cards as a hand game) and Q the calibrated one it bid with. The shards play
their games one after the other, so the k-th such line of `K.err` belongs to the k-th game of
`K.json` that NAME declares; a shard where the kinds do not match up (e.g. a declaration
answered by the rule of thumb, which prints no line) is left out.

Per curve (suit and grand, hand or after picking up, null; games with an announcement left
out) it prints the games, the mean predicted and the real win rate, the logistic regression
`won ~ sigma(a + b * logit P)` and the intercept `a` refitted with `b` kept from the current
curve (steadier with few games). The selection of the games (skat-ai declares the hands it
predicts to win) depends on P only, so it does not bias these conditional fits, but they only
describe the range of P that skat-ai declares.
"""
import glob
import json
import math
import os
import re
import sys

# defaultCalibration of SkatAi/Bidding.lean
CURRENT = {"suit-hand": (0.67, 0.77), "suit": (0.16, 0.84), "grand-hand": (0.92, 0.79),
           "grand": (1.07, 0.67), "null": (1.72, 0.77)}

LINE = re.compile(r"\[skat-ai\] declare (\w+) hand (\w+) announced (\w+) bid \d+: "
                  r"win rate ([0-9.e+-]+), open-hand ([0-9.e+-]+)")


def kind_of(contract):
    base = contract.split("-")[0]
    return base if base in ("grand", "null") else "suit"


def curve(kind, hand):
    if kind == "null":
        return "null"
    return kind + ("-hand" if hand else "")


def logit(p):
    p = min(1 - 1e-4, max(1e-4, p))
    return math.log(p / (1 - p))


def sigmoid(z):
    return 1 / (1 + math.exp(-z))


def fit(xs, ys, b_fixed=None, steps=50):
    """Logistic regression y ~ sigma(a + b x) by Newton's method (b fixed if given)."""
    a, b = 0.0, (b_fixed if b_fixed is not None else 1.0)
    for _ in range(steps):
        ga = gb = haa = hab = hbb = 0.0
        for x, y in zip(xs, ys):
            p = sigmoid(a + b * x)
            w = p * (1 - p) + 1e-9
            ga += y - p
            gb += (y - p) * x
            haa += w
            hab += w * x
            hbb += w * x * x
        if b_fixed is not None:
            a += ga / haa
        else:
            det = haa * hbb - hab * hab
            if det <= 1e-12:
                break
            a += (hbb * ga - hab * gb) / det
            b += (haa * gb - hab * ga) / det
    return a, b


def games(name, dirs):
    out = []
    skipped = 0
    for d in dirs:
        for jf in sorted(glob.glob(os.path.join(d, "*.json"))):
            ef = jf[:-len(".json")] + ".err"
            if not os.path.exists(ef):
                continue
            lines = [m.groups() for m in map(LINE.search, open(ef)) if m]
            declared = []
            for j in json.load(open(jf))["jobs"]:
                side = "a" if j["a"] == name else "b" if j["b"] == name else None
                if side is None:
                    continue
                for g in j.get("games", []):
                    declarer, contract, won = g[4], g[6], g[7]
                    if declarer is not None and g[1 + declarer] == side:
                        declared.append((contract, won))
            ok = len(lines) == len(declared) and all(
                k == kind_of(c) and (h == "true") == ("-hand" in c)
                for (k, h, _, _, _), (c, _) in zip(lines, declared))
            if not ok:
                skipped += 1
                continue
            for (k, h, ann, q, p), (_, won) in zip(lines, declared):
                if ann == "true":
                    continue
                out.append((curve(k, h == "true"), float(p), float(q), bool(won)))
    return out, skipped


def main(argv):
    name, dirs = argv[0], argv[1:]
    data, skipped = games(name, dirs)
    print(f"{len(data)} declared games of {name}, {skipped} shards left out")
    print(f"{'curve':11} {'games':>5} {'predicted':>9} {'real':>6}   fit (a, b)        a with b kept   current")
    for c in ["suit", "suit-hand", "grand", "grand-hand", "null"]:
        rows = [(p, q, w) for (cc, p, q, w) in data if cc == c]
        if not rows:
            continue
        xs = [logit(p) for p, _, _ in rows]
        ys = [1.0 if w else 0.0 for _, _, w in rows]
        n = len(rows)
        pred = sum(q for _, q, _ in rows) / n
        real = sum(ys) / n
        a0, b0 = CURRENT[c]
        a, b = fit(xs, ys) if 0 < real < 1 else (float("nan"), float("nan"))
        ak, _ = fit(xs, ys, b_fixed=b0) if 0 < real < 1 else (float("nan"), b0)
        print(f"{c:11} {n:5} {pred:9.3f} {real:6.3f}   ({a:+.2f}, {b:.2f})    {ak:+.2f}          ({a0:+.2f}, {b0:.2f})")


if __name__ == "__main__":
    main(sys.argv[1:])
