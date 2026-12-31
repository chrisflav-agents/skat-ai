# Bidding league, seed 21, 100 deals: options of the auction, the skat and the declaration

`skat-league tournament --leagues bidding --deals 100 --chunk 1 --seed 21` (harness chrisflav/skat
`e3e8e84`), each configuration alone against the house agent in 20 shards (`scripts/shards.sh`),
one core per process, weights `weights-v1`. `def` is the defaults; the others add:

| name | options |
|---|---|
| db10, db5 | `--discard-bonus 10`, `--discard-bonus 5` |
| ng70 | `--null-gate 70` |
| ngall | `--null-gate 70 --null-hand-gate 70 --null-ouvert-gate 80` |
| gp50 | `--shift-grand 50 --shift-grand-hand -50` (grands after picking up only) |
| wide | `--skat-kinds 6 --skat-discards 4` |

The defaults reproduce the earlier run of `--bid-margin -40` (`m-40`) deal for deal. Longest auction
answer: 0.13 s with the defaults, 0.25 s with `wide`.

`python3 scripts/summary.py --base def results/bidding-s21/{def,db10,db5,ng70,ngall,gp50,wide}/*.json`:

League `bidding`, deals against the house agent:

| submission | − house agent | deals | declared (won, mean points) |
|---|---|---|---|
| db10 | +10.46 [+4.51, +16.42] | 100 | 325 (86%): grand 43 (88%, 99), grand hand 23 (91%, 108), null 33 (66%, 17), null hand 8 (100%, 85), suit 171 (88%, 60), suit hand 47 (87%, 57) |
| db5 | +10.43 [+4.49, +16.37] | 100 | 325 (86%): grand 43 (88%, 99), grand hand 23 (91%, 108), null 39 (69%, 21), null hand 8 (100%, 85), suit 165 (88%, 61), suit hand 47 (87%, 57) |
| def | +9.75 [+3.82, +15.68] | 100 | 325 (85%): grand 43 (88%, 99), grand hand 23 (91%, 108), null 42 (64%, 13), null hand 8 (100%, 85), suit 162 (88%, 60), suit hand 47 (87%, 57) |
| gp50 | +8.92 [+2.02, +15.82] | 100 | 338 (83%): grand 101 (85%, 83), grand hand 17 (88%, 90), null 39 (61%, 8), null hand 8 (100%, 85), suit 130 (86%, 53), suit hand 43 (86%, 52) |
| ng70 | +6.99 [+0.75, +13.22] | 100 | 311 (83%): grand 42 (88%, 98), grand hand 24 (87%, 94), null 13 (92%, 60), null hand 8 (100%, 85), suit 180 (80%, 46), suit hand 44 (86%, 54) |
| ngall | +6.64 [+0.43, +12.84] | 100 | 309 (83%): grand 42 (88%, 97), grand hand 24 (87%, 94), null 15 (93%, 62), null hand 3 (100%, 85), suit 181 (80%, 46), suit hand 44 (86%, 54) |
| wide | +11.00 [+4.74, +17.27] | 100 | 385 (82%): grand 61 (86%, 91), grand hand 17 (88%, 90), null 53 (66%, 16), null hand 7 (100%, 85), suit 219 (85%, 55), suit hand 28 (78%, 33) |

| paired via the house agent | Δ | deals |
|---|---|---|
| db10 − def | +0.72 [-0.78, +2.21] | 100 |
| db5 − def | +0.69 [-0.73, +2.10] | 100 |
| gp50 − def | -0.82 [-4.74, +3.09] | 100 |
| ng70 − def | -2.76 [-5.68, +0.16] | 100 |
| ngall − def | -3.11 [-6.12, -0.10] | 100 |
| wide − def | +1.26 [-2.90, +5.42] | 100 |

