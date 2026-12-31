# Full league, seed 31, 100 deals: skat-ai (defaults with `--bid-margin -40`) against stammtisch (registry `c3ce10f`)

`python3 scripts/summary.py --base stammtisch --vs skat-ai,stammtisch results/stammtisch-s31/*.json`:

League `full`, deals against the house agent:

| submission | − house agent | deals | declared (won, mean points) |
|---|---|---|---|
| skat-ai | +14.79 [+10.01, +19.56] | 100 | 343 (84%): grand 60 (90%, 103), grand hand 26 (92%, 138), null 29 (72%, 26), null hand 6 (83%, 51), null ouvert 3 (100%, 109), suit 184 (83%, 54), suit hand 35 (85%, 60) |
| stammtisch | +18.77 [+13.55, +23.98] | 100 | 362 (86%): grand 110 (94%, 124), grand hand 2 (100%, 218), null 13 (84%, 47), null hand 2 (100%, 85), suit 227 (81%, 48), suit hand 8 (100%, 84) |

| paired via the house agent | Δ | deals |
|---|---|---|
| skat-ai − stammtisch | -3.98 [-10.17, +2.21] | 100 |

Head-to-head skat-ai − stammtisch: -3.76 [-10.00, +2.48] over 100 deals

