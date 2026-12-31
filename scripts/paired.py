#!/usr/bin/env python3
"""Paired comparison of two submissions that met the same opponent on the same deals.

    python3 scripts/paired.py X Y OPPONENT SHARD.json [SHARD.json ...]

For every league and deal where both X and Y played OPPONENT (same seed, same deals), the
difference of their per-deal results against it (points per seat-game); prints the mean with
a 95% interval. Pairs of a tournament or of several tournaments' shards can be mixed.
"""
import json
import math
import sys
from collections import defaultdict


def main(argv):
    x, y, opp = argv[:3]
    res = defaultdict(dict)  # (league, stratum, name) -> {deal: diff vs opp}
    for f in argv[3:]:
        with open(f) as fh:
            for j in json.load(fh)["jobs"]:
                if j.get("league") == "open":
                    continue
                for dl in j["deals"]:
                    i, ap, bp, asg, bsg = dl[:5]
                    d = ap / max(1, asg) - bp / max(1, bsg)
                    if j["b"] == opp:
                        res[(j["league"], j["stratum"], j["a"])][i] = d
                    elif j["a"] == opp:
                        res[(j["league"], j["stratum"], j["b"])][i] = -d
    for (league, stratum, name) in sorted({(l, s) for (l, s, _) in res} and res):
        pass
    for league, stratum in sorted({(l, s) for (l, s, _) in res}):
        rx, ry = res.get((league, stratum, x), {}), res.get((league, stratum, y), {})
        common = sorted(set(rx) & set(ry))
        if not common:
            continue
        ds = [rx[i] - ry[i] for i in common]
        n = len(ds)
        m = sum(ds) / n
        se = math.sqrt(sum((v - m) ** 2 for v in ds) / max(1, n - 1) / n)
        print(f"{league}/{stratum}: {x} - {y} vs {opp}: {m:+.2f} [{m - 1.96 * se:+.2f}, {m + 1.96 * se:+.2f}] over {n} deals")


if __name__ == "__main__":
    main(sys.argv[1:])
