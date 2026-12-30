#!/usr/bin/env python3
"""Break the games of a local `skat-league tournament` down by who declared what.

    python3 scripts/records.py SHARD.json [SHARD.json ...] [--league bidding]

Reads the raw results of the shards (`tournament --shard K/N --json FILE`; they keep every
game) and prints, for every pair of participants and league:

* the mean difference in Seeger-Fabian points per seat-game (a minus b, 95% interval
  over deals), and its decomposition by who declared which kind of game: the
  contribution of a category is the sum over its games of a's minus b's points, per
  deal and seat-game (9 seat-games per side and deal), so the contributions add up
  to the difference;
* for each side, its games as declarer: count, won, overbid, mean declarer score.
"""
import json
import math
import sys
from collections import defaultdict


def kind(contract):
    base = contract.split("-")[0]
    k = base if base in ("grand", "null") else "suit"
    return k + ("-hand" if "-hand" in contract or "ouvert" in contract else "")


def main(argv):
    league_filter = None
    files = []
    it = iter(argv)
    for a in it:
        if a == "--league":
            league_filter = next(it)
        else:
            files.append(a)
    jobs = []
    for f in files:
        with open(f) as fh:
            d = json.load(fh)
        jobs.extend(j for j in d.get("jobs", []) if j.get("league") != "open")
    pairs = defaultdict(list)
    for j in jobs:
        if league_filter and j["league"] != league_filter:
            continue
        pairs[(j["league"], j["a"], j["b"])].append(j)
    for (league, a, b), js in sorted(pairs.items()):
        diffs = []
        contrib = defaultdict(float)
        decl = {a: defaultdict(lambda: [0, 0, 0, 0.0]), b: defaultdict(lambda: [0, 0, 0, 0.0])}
        for j in js:
            for dl in j["deals"]:
                i, ap, bp, asg, bsg = dl[:5]
                diffs.append(ap / max(1, asg) - bp / max(1, bsg))
            ndeals = len(j["deals"])
            for g in j["games"]:
                seats = g[1:4]
                declarer, bid, contract, won, overbid, cp = g[4:10]
                pts = g[10:13]
                sa = sum(p for s, p in zip(seats, pts) if s == "a")
                sb = sum(p for s, p in zip(seats, pts) if s == "b")
                if declarer is None:
                    cat = "passed"
                else:
                    side = a if seats[declarer] == "a" else b
                    cat = f"{'a' if side == a else 'b'} declares {kind(contract)}"
                    st = decl[side][kind(contract)]
                    st[0] += 1
                    st[1] += 1 if won else 0
                    st[2] += 1 if overbid else 0
                    st[3] += pts[declarer]
                contrib[cat] += (sa - sb) / 9.0
        n = len(diffs)
        if n == 0:
            continue
        mean = sum(diffs) / n
        sd = math.sqrt(sum((x - mean) ** 2 for x in diffs) / max(1, n - 1))
        se = sd / math.sqrt(n)
        print(f"== {league}: a = {a}, b = {b}, {n} deals")
        print(f"   diff a - b: {mean:.2f} [{mean - 1.96 * se:.2f}, {mean + 1.96 * se:.2f}]")
        for cat, v in sorted(contrib.items()):
            print(f"   {cat:28s} {v / n:+7.2f}")
        for side in (a, b):
            print(f"   {side} as declarer:")
            for k, (c, w, o, s) in sorted(decl[side].items()):
                print(f"     {k:12s} {c:4d} games, won {w / c:5.1%}, overbid {o:3d}, mean score {s / c:7.1f}")


if __name__ == "__main__":
    main(sys.argv[1:])
