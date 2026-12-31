# Full league, seed 31, 100 deals: bid margin and calibration

f0: `--bid-margin 0`; fm40: `--bid-margin -40` (now the default); fs30: `--bid-margin 0 --shift-suit 30 --shift-grand 30`; fmr: `--shift-suit 70 --shift-grand 70 --shift-null -90`. `python3 scripts/summary.py --base f0 results/full-s31/*/*.json`:

League `full`, deals against the house agent:

| submission | − house agent | deals | declared (won, mean points) |
|---|---|---|---|
| f0 | +10.92 [+6.26, +15.58] | 100 | 245 (89%): grand 44 (100%, 137), grand hand 23 (91%, 137), null 18 (55%, -2), null hand 7 (85%, 56), null ouvert 3 (100%, 109), suit 121 (90%, 66), suit hand 29 (93%, 76) |
| fm40 | +15.19 [+10.33, +20.05] | 100 | 343 (85%): grand 60 (90%, 103), grand hand 26 (92%, 138), null 29 (72%, 26), null hand 6 (83%, 51), null ouvert 3 (100%, 109), suit 184 (83%, 54), suit hand 35 (91%, 71) |
| fmr | +14.50 [+8.95, +20.05] | 100 | 361 (83%): grand 82 (86%, 89), grand hand 42 (90%, 120), null 13 (76%, 34), null hand 5 (100%, 85), null ouvert 1 (100%, 109), suit 172 (79%, 45), suit hand 46 (84%, 60) |
| fs30 | +10.61 [+5.68, +15.53] | 100 | 275 (85%): grand 61 (93%, 115), grand hand 33 (93%, 138), null 21 (61%, 9), null hand 7 (71%, 26), null ouvert 3 (100%, 109), suit 110 (83%, 52), suit hand 40 (82%, 51) |

| paired via the house agent | Δ | deals |
|---|---|---|
| fm40 − f0 | +4.27 [+0.21, +8.33] | 100 |
| fmr − f0 | +3.58 [-2.21, +9.37] | 100 |
| fs30 − f0 | -0.32 [-3.27, +2.64] | 100 |

