# Full league, seed 51, 200 deals: the grand bid margin and the wider skat evaluation

`skat-league tournament --leagues full --deals 200 --chunk 1 --seed 51` (harness chrisflav/skat
`e3e8e84`), each configuration alone against the house agent in 50 shards (`scripts/shards.sh`),
one core per process, weights `weights-v1`. `def` is the defaults (`--bid-margin -40`); g80 adds
`--bid-margin-grand -80`; wdb adds `--discard-bonus 10 --skat-kinds 6 --skat-discards 4`; wdbg80
adds both.

`python3 scripts/summary.py --base def results/full-s51/*/*.json`:

League `full`, deals against the house agent:

| submission | − house agent | deals | declared (won, mean points) |
|---|---|---|---|
| def | +9.74 [+5.52, +13.96] | 200 | 686 (77%): grand 109 (81%, 67), grand hand 42 (92%, 113), null 75 (57%, 1), null hand 11 (90%, 66), suit 353 (75%, 36), suit hand 96 (86%, 62) |
| g80 | +9.28 [+5.05, +13.51] | 200 | 700 (76%): grand 118 (77%, 56), grand hand 43 (93%, 113), null 74 (58%, 2), null hand 11 (90%, 66), suit 359 (74%, 35), suit hand 95 (85%, 59) |
| wdb | +9.92 [+5.59, +14.26] | 200 | 780 (75%): grand 155 (78%, 56), grand hand 33 (100%, 144), null 95 (56%, 0), null hand 7 (71%, 26), suit 427 (73%, 32), suit hand 63 (92%, 75) |
| wdbg80 | +9.05 [+4.47, +13.63] | 200 | 788 (74%): grand 169 (76%, 51), grand hand 35 (91%, 114), null 93 (56%, 0), null hand 5 (80%, 44), suit 429 (73%, 32), suit hand 57 (91%, 74) |

| paired via the house agent | Δ | deals |
|---|---|---|
| g80 − def | -0.47 [-1.42, +0.49] | 200 |
| wdb − def | +0.18 [-2.50, +2.85] | 200 |
| wdbg80 − def | -0.70 [-3.71, +2.32] | 200 |


None of the three is significantly better than the defaults, so none is a default. The grand
margin declares a few more grands after picking up (118 instead of 109) that are won less
often (77% instead of 81%). The wider skat evaluation with the discard bonus declares 780 games
instead of 686, with 155 grands after picking up instead of 109 (78% won) and fewer suit hand
games. No deadline was missed in any of the 200 shards.
