#!/usr/bin/env python3
"""A compact Markdown summary of tournament shards: paired differences and declared games.

    python3 scripts/summary.py [--base NAME] [--vs NAME,NAME] SHARD.json [SHARD.json ...]

For every submission against the house agent: its mean per seat-game with a 95% interval,
and the games it declared by kind (count, share won, mean points of the declarer), from shards
that keep every game. With `--base NAME`, every other submission minus NAME, paired via the
house agent on the common deals (as `paired.py`); with `--vs X,Y`, the head-to-head result of
X against Y from their own job. The shards of several tournaments of the same seed and league
can be mixed (e.g. committed shards of a baseline).
"""
import json
import math
import sys
from collections import defaultdict

HOUSE = "house agent"


def interval(ds):
    n = len(ds)
    m = sum(ds) / n
    se = math.sqrt(sum((v - m) ** 2 for v in ds) / max(1, n - 1) / n)
    return f"{m:+.2f} [{m - 1.96 * se:+.2f}, {m + 1.96 * se:+.2f}]"


def kind(contract):
    base = contract.split("-")[0]
    k = base if base in ("grand", "null") else "suit"
    if "ouvert" in contract:
        return k + " ouvert"
    return k + (" hand" if "-hand" in contract else "")


def main(argv):
    base, vs, files = None, None, []
    while argv:
        a = argv.pop(0)
        if a == "--base":
            base = argv.pop(0)
        elif a == "--vs":
            vs = argv.pop(0).split(",")
        else:
            files.append(a)
    res = defaultdict(dict)  # (league, name) -> {deal: per seat-game vs house}
    h2h = defaultdict(dict)  # (league, a, b) -> {deal: a - b}
    declared = defaultdict(lambda: defaultdict(lambda: [0, 0, 0]))  # name -> kind -> n, won, points
    for f in files:
        with open(f) as fh:
            for j in json.load(fh)["jobs"]:
                if j.get("league") == "open":
                    continue
                league = j["league"]
                for dl in j["deals"]:
                    i, ap, bp, asg, bsg = dl[:5]
                    d = ap / max(1, asg) - bp / max(1, bsg)
                    if j["b"] == HOUSE:
                        res[(league, j["a"])][i] = d
                    elif j["a"] == HOUSE:
                        res[(league, j["b"])][i] = -d
                    else:
                        h2h[(league, j["a"], j["b"])][i] = d
                        h2h[(league, j["b"], j["a"])][i] = -d
                if HOUSE not in (j["a"], j["b"]):
                    continue
                me, side = (j["a"], "a") if j["b"] == HOUSE else (j["b"], "b")
                for g in j.get("games", []):
                    dec = g[4]
                    if dec is None or g[1 + dec] != side:
                        continue
                    st = declared[(league, me)][kind(g[6])]
                    st[0] += 1
                    st[1] += 1 if g[7] else 0
                    st[2] += g[10 + dec]
    leagues = sorted({l for l, _ in res})
    for league in leagues:
        names = sorted(n for l, n in res if l == league)
        print(f"League `{league}`, deals against the house agent:\n")
        print("| submission | − house agent | deals | declared (won, mean points) |")
        print("|---|---|---|---|")
        for n in names:
            r = res[(league, n)]
            dec = declared[(league, n)]
            total = sum(v[0] for v in dec.values())
            won = sum(v[1] for v in dec.values())
            parts = ", ".join(f"{k} {v[0]} ({100 * v[1] // max(1, v[0])}%, {v[2] / max(1, v[0]):.0f})"
                              for k, v in sorted(dec.items()))
            head = f"{total} ({100 * won // max(1, total)}%): " if total else ""
            print(f"| {n} | {interval(list(r.values()))} | {len(r)} | {head}{parts} |")
        print()
        if base and (league, base) in res:
            print(f"| paired via the house agent | Δ | deals |\n|---|---|---|")
            rb = res[(league, base)]
            for n in names:
                if n == base:
                    continue
                rx = res[(league, n)]
                common = sorted(set(rx) & set(rb))
                if common:
                    print(f"| {n} − {base} | {interval([rx[i] - rb[i] for i in common])} | {len(common)} |")
            print()
        if vs and (league, vs[0], vs[1]) in h2h:
            r = h2h[(league, vs[0], vs[1])]
            print(f"Head-to-head {vs[0]} − {vs[1]}: {interval(list(r.values()))} over {len(r)} deals\n")


if __name__ == "__main__":
    main(sys.argv[1:])
