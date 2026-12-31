#!/usr/bin/env python3
"""Points of a submission against the house agent in the play league, by role.

    python3 scripts/roles.py SHARD.json [SHARD.json ...]

For every participant and stratum (game type) of the shards: the games in which the
submission is the declarer (against two house agents) and in which it defends (one or both
defenders), with the number of games, the declarer's win rate and the submission's mean
points per game in the role, next to the house agent's in the same seats of the same deals.
"""
import json
import sys
from collections import defaultdict


def main(files):
    stats = defaultdict(lambda: [0, 0, 0.0])  # (name, stratum, role, side) -> games, won, points
    for f in files:
        with open(f) as fh:
            for j in json.load(fh)["jobs"]:
                if j["league"] != "play":
                    continue
                for g in j["games"]:
                    seats, declarer, won, pts = g[1:4], g[4], g[7], g[10:13]
                    if declarer is None:
                        continue
                    for side in ("a", "b"):
                        mine = [s for s in range(3) if seats[s] == side]
                        if not mine:
                            continue
                        role = "declarer" if declarer in mine else ("defenders" if len(mine) == 2 else "defender")
                        st = stats[(j["a"], j["stratum"], role, side)]
                        st[0] += 1
                        st[1] += 1 if won else 0
                        st[2] += sum(pts[s] for s in mine) / len(mine)
    for (name, stratum, role, side), (n, w, p) in sorted(stats.items()):
        who = name if side == "a" else "house agent"
        print(f"{stratum:6s} {name:20s} {role:10s} {who:20s} {n:5d} games, declarer won {w / n:6.1%}, {p / n:7.1f} points per seat")


if __name__ == "__main__":
    main(sys.argv[1:])
