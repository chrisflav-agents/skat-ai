# Bidding league, seed 41, 200 deals: a bid margin of its own for grands

`skat-league tournament --leagues bidding --deals 200 --chunk 1 --seed 41` (harness chrisflav/skat
`e3e8e84`), each configuration alone against the house agent in 40 shards (`scripts/shards.sh`),
one core per process, weights `weights-v1`. `def` is the defaults (`--bid-margin -40`); g60, g80 and
g100 add `--bid-margin-grand -60`, `-80` and `-100`.

`python3 scripts/summary.py --base def results/bidding-s41/*/*.json`:

League `bidding`, deals against the house agent:

| submission | − house agent | deals | declared (won, mean points) |
|---|---|---|---|
| def | +6.36 [+1.59, +11.13] | 200 | 700 (77%): grand 117 (80%, 72), grand hand 57 (92%, 118), null 84 (64%, 13), null hand 11 (27%, -64), suit 369 (76%, 39), suit hand 62 (82%, 57) |
| g100 | +6.79 [+1.90, +11.68] | 200 | 715 (77%): grand 120 (80%, 70), grand hand 59 (91%, 113), null 80 (65%, 14), null hand 10 (30%, -58), suit 384 (76%, 39), suit hand 62 (83%, 61) |
| g60 | +6.93 [+2.13, +11.74] | 200 | 709 (77%): grand 121 (80%, 73), grand hand 57 (92%, 118), null 84 (63%, 11), null hand 10 (30%, -58), suit 375 (77%, 40), suit hand 62 (83%, 60) |
| g80 | +7.08 [+2.27, +11.88] | 200 | 711 (77%): grand 120 (80%, 72), grand hand 57 (92%, 118), null 82 (63%, 11), null hand 10 (30%, -58), suit 380 (77%, 41), suit hand 62 (83%, 60) |

| paired via the house agent | Δ | deals |
|---|---|---|
| g100 − def | +0.42 [-0.68, +1.53] | 200 |
| g60 − def | +0.57 [-0.27, +1.41] | 200 |
| g80 − def | +0.71 [-0.17, +1.60] | 200 |

