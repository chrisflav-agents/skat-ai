#!/usr/bin/env python3
"""Where two submissions' bidding differs, on the same deals against the house agent.

    python3 scripts/compare.py X Y SHARD.json [SHARD.json ...]

Reads tournament shards of X against the house agent and of Y against the house agent
(same seed and league, so the same deals) and pairs up the games of the same deal and
seating. Every game of a deal is put into a category by what X and Y did as the only
copy at the table (seating a/b/b) or as the two copies (a/a/b), e.g. "X passes, Y
declares suit": the count, X's and Y's mean points of their seats in these games, and
the contribution of the category to the mean difference of X minus Y in points per
seat-game (9 seat-games per deal and side, as in the leaderboard).
"""
import json
import sys
from collections import defaultdict


def kind(contract):
    if contract is None:
        return "pass"
    base = contract.split("-")[0]
    k = base if base in ("grand", "null") else "suit"
    return k + ("-hand" if "-hand" in contract or "ouvert" in contract else "")


def load(name, files):
    games = {}  # (league, deal, game index) -> record
    for f in files:
        with open(f) as fh:
            for j in json.load(fh)["jobs"]:
                if j["a"] != name or j.get("league") == "open":
                    continue
                for k, g in enumerate(j["games"]):
                    games[(j["league"], j["stratum"], g[0], k % 6)] = g
    return games


def describe(g):
    seats = g[1:4]
    declarer = g[4]
    if declarer is None:
        return "all pass"
    who = "sub" if seats[declarer] == "a" else "house"
    return f"{who} {kind(g[6])}"


def main(argv):
    x, y = argv[:2]
    files = argv[2:]
    gx, gy = load(x, files), load(y, files)
    keys = sorted(set(gx) & set(gy))
    deals = {k[:3] for k in keys}
    stats = defaultdict(lambda: [0, 0.0, 0.0])
    for k in keys:
        a, b = gx[k], gy[k]
        seats = a[1:4]
        pa = sum(p for s, p in zip(seats, a[10:13]) if s == "a")
        pb = sum(p for s, p in zip(seats, b[10:13]) if s == "a")
        alone = seats.count("a") == 1
        cat = ("alone " if alone else "pair  ") + f"{describe(a):18s} | {describe(b)}"
        st = stats[cat]
        st[0] += 1
        st[1] += pa
        st[2] += pb
    n = len(deals)
    print(f"{x} (X) vs {y} (Y), {n} deals; games where X and Y did the same are included")
    print(f"{'seating, X ':26s}| {'Y':18s} {'games':>6s} {'X pts':>7s} {'Y pts':>7s} {'X-Y per seat-game':>18s}")
    total = 0.0
    for cat, (c, pa, pb) in sorted(stats.items(), key=lambda kv: (kv[1][1] - kv[1][2]) / 9.0 / n):
        contrib = (pa - pb) / 9.0 / n
        total += contrib
        if abs(contrib) >= 0.05:
            print(f"{cat:45s} {c:6d} {pa / c:7.1f} {pb / c:7.1f} {contrib:+18.2f}")
    print(f"total X - Y: {total:+.2f} points per seat-game")


if __name__ == "__main__":
    main(sys.argv[1:])
