# skat-ai

Christian Merten's Skat engine as a submission to the
[Skat engine leaderboard](https://github.com/chrisflav/skat#skat-engine-leaderboard): the engine
of [chrisflav/skat](https://github.com/chrisflav/skat) (`Skat/AI/`) in its strongest
configuration, served through the Lean SDK (`Skat.Sdk`) of the leaderboard protocol.

- **Capabilities** `bidding` and `play`, all game types (suit, grand, null).
- **Bidding and hand game**: the learned value network predicts, from the hand and the
  auction so far, the open-hand outcome of every game kind (`SkatAi/Bidding.lean`). Its
  win rates are calibrated per game kind by a logistic curve fitted to games of random
  hands played out by the house agent (the network's own calibration layer sets a floor
  on the win rate: hopeless hand grands still "won" 69% of the time). Picking up is
  valued by sampling skats (weighted by the learned auction network) and choosing the
  best game and discard for each. skat-ai bids up to the highest value whose best game
  has an expected score of at least −40 (`--bid-margin`; a slightly losing game is still
  better than leaving the deal to the opponents) and plays hand when the best hand game is worth more
  than picking up.
- **Skat**: game and discard by the same calibrated value network, every game kind with
  its most promising discards, the kept ten cards predicted as a hand game
  (`--skat-net`).
- **Card play**: perfect information Monte Carlo with up to 32 worlds per card, drawn from the
  learned joint network of the hidden cards (`Skat.AI.jointWorlds`), each solved by the
  open-hand solver for every candidate card.
- **Time**: the harness allows 10 s per answer on one CPU. Card play solves its worlds one
  at a time (`--anytime`): it starts no world that would end after 4 s (`--budget`) and
  stops at 6.5 s (`--stop`) with the worlds solved by then, so early decisions in grand,
  where the solves are expensive, use fewer of them. On top, every decision has a
  deadline of 7 s (`--deadline`); one that misses it is answered by the engine's rule of
  thumb (and reported on stderr). The answers are deterministic for the seed of the table
  unless the budget, the stop or the deadline is reached.

The source is `SkatAi/Agent.lean` (the agent and its time budgets), `SkatAi/Bidding.lean` (the calibrated bidding) and `Main.lean` (options and the SDK); the engine
itself is the dependency chrisflav/skat, pinned to a commit in `lakefile.toml`.

## Weights

The three networks are read at start from `weights/auction.bin`, `weights/value.bin` and
`weights/joint.bin` (relative to the working directory, `--weights DIR` to change it). They
are not in the repository: they are assets of a GitHub release of this repository, declared in
`assets` of [`skat-submission.toml`](skat-submission.toml) with their URL and SHA-256, and the
harness downloads, checks and places them before the build.

To publish (new) weights:

1. Create a release of this repository (e.g. tag `weights-v1`) and attach `auction.bin`,
   `value.bin` and `joint.bin`.
2. Put their download URLs, `sha256sum` hashes and sizes into `assets`. The current entries
   point at the release `weights-v1`.

**Without weights**: if any of the three files is missing (or cannot be read) at start, skat-ai
says so on stderr and plays the engine's configuration without networks: bidding by solving
up to 24 sampled deals per hand (under the same time budget), the skat as above, PIMC with
the hand-written inference. CI and the local tests below use this.

## Building and testing locally

```sh
lake build skat-ai
.lake/build/bin/skat-ai --help
```

Options (numbers; `0`/`1` for switches):

| option | default | meaning |
|---|---|---|
| `--weights DIR` | `weights` | directory of the three networks |
| `--worlds N` | 32 | PIMC worlds per card |
| `--samples N` | 24 | deals of the solver-based skat evaluation |
| `--budget MS`, `--stop MS`, `--deadline MS` | 4000, 6500, 7000 | time budget, stop of card play, deadline per decision |
| `--skat-view 0\|1` | 1 | calibrated bidding and hand game with sampled skats; `0`: the engine's `valueOptions` |
| `--skat-net 0\|1` | 1 | game and discard by the calibrated value network; `0`: solved sampled deals |
| `--skats N` | 24 | skats sampled to value a pickup |
| `--anytime 0\|1` | 1 | card play solves its worlds one at a time and stops at `--stop`; `0`: batches of 8 |
| `--solvers N` | 1 | tasks solving the worlds with `--anytime` |
| `--bid-margin N` | −40 | minimum expected score for bidding on; applies with the value network, the solver-only fallback without weights bids at 0 |
| `--bid-margin-grand N` | `--bid-margin` | the same when the best game (hand or, per sampled skat, after picking up) is a grand |
| `--shift-suit N`, `--shift-grand N`, `--shift-null N` | 0 | shift the calibrated win rate of a game kind by N/100 in the logit (positive: bid and declare it more readily) |
| `--shift-grand-hand N` | 0 | the same for hand grands only |
| `--skat-kinds N`, `--skat-discards N` | 3, 2 | game kinds and discards per kind valued for every sampled skat in the auction |
| `--null-gate P`, `--null-hand-gate P`, `--null-ouvert-gate P` | 0 | minimum calibrated win rate in percent of a null game after picking up, of a hand null, of a null ouvert (in the auction and at the declaration) |
| `--discard-bonus N` | 0 | expected score added per card point of the discard in suit and grand, in tenths, when choosing the game and discard (by the value network or, with `--skat-net 0`, by solved sampled deals) |
| `--calibrate-skat 0\|1` | 0 | calibrate the solved deals of the skat (only with `--skat-net 0`) |
| `--verbose` | | every decision's evaluation and time on stderr, and every declared game's predicted win rate |

`--skat-view 0 --skat-net 0 --anytime 0` is the configuration of the first release.

With a checkout of chrisflav/skat next to this repository (or the dependency itself, in
`.lake/packages/skat` after the build):

```sh
cd ../skat && lake build skat-league
# without weights (a copy of the manifest without assets)
.lake/build/bin/skat-league conformance --path ../skat-ai/tests/fallback
.lake/build/bin/skat-league run --path ../skat-ai/tests/fallback
# random networks of the trained shapes: the network path and its answer times
.lake/build/bin/skat-league conformance --path ../skat-ai/tests/random-weights
# the submission itself, with the weights of the release (once they are published)
.lake/build/bin/skat-league run --path ../skat-ai
```

`--path` runs the build and run commands as local processes; add `--sandbox docker` to build and
run it in the leaderboard's container (1 CPU, 2 GiB, no network). The submission directories
under `tests/` exist because the harness fetches the declared assets before every run: the
root manifest only works once the weights are published.

To compare configurations, give each a submission directory of its own (a manifest with its
own `name`, `build = "true"` and a `run` with the options) and play a tournament in shards,
each with `--shard K/N --json K.json`:

```sh
.lake/build/bin/skat-league tournament --path A --path B --leagues full --deals 100 --chunk 1 \
  --seed 11 --shard 0/48 --json shards/0.json --no-build --quiet
python3 ../skat-ai/scripts/paired.py A-name B-name "house agent" shards/*.json   # paired via the house agent
```

`scripts/records.py` breaks results down by declarer and game kind (from shards that keep
every game), `scripts/compare.py` compares two submissions' bidding game by game and
`scripts/roles.py` the play league's points by role. `scripts/shards.sh` plays the shards of a
tournament a few at a time, each on a core of its own, and `scripts/calibration.py` fits the
bidding calibration to the games skat-ai declared in shards played with `--verbose`. `scripts/summary.py` prints the paired differences and the declared games of a set of
shards as Markdown tables (the `summary.md` files in `results/`), and
`lake build skat-ai-explain` builds a tool that prints skat-ai's bidding evaluation of seats of
tournament deals (`.lake/build/bin/skat-ai-explain SEED LEAGUE DEAL:SEAT ... [-- OPTIONS]`): the
hand games, the pickup per game kind and the highest bid, to see why it bid or passed.

## Measurements

Local tournaments of the full league (auction, skat and card play), one CPU per process
(`taskset`), the weights of `weights-v1`, 100 deals in 40–48 shards (`scripts/shards.sh`). Δ is
in Seeger-Fabian points per seat-game, with a 95% interval over deals; "paired" compares two
configurations by their results against the house agent on the same deals
(`scripts/paired.py`), "head-to-head" by their duplicate match against each other. The shards
of seeds 51, 41, 31 and 21 are in `results/`.

Seed 31, the bid margin (now −40) and the calibration (`results/full-s31`, `results/stammtisch-s31`):

| comparison | Δ | deals |
|---|---|---|
| defaults − stammtisch (registry `c3ce10f`), head-to-head | −3.76 [−10.00, +2.48] | 100 |
| the same, paired against the house agent | −3.98 [−10.17, +2.21] | 100 |
| defaults − house agent | +14.79 [+10.01, +19.56] | 100 |
| stammtisch − house agent | +18.77 [+13.55, +23.98] | 100 |
| `--bid-margin -40` − `--bid-margin 0`, paired | +4.27 [+0.21, +8.33] | 100 |
| `--bid-margin 0` − stammtisch, paired | −7.84 [−14.22, −1.46] | 100 |
| `--bid-margin 0 --shift-suit 30 --shift-grand 30` − `--bid-margin 0`, paired | −0.32 [−3.27, +2.64] | 100 |
| `--shift-suit 70 --shift-grand 70 --shift-null -90` − defaults, paired | −0.69 [−4.79, +3.41] | 100 |

Against the house agent, skat-ai declares 343 games with the margin −40 (85% won: suit 219,
grand 86, null 38) against 245 with 0 (90% won); stammtisch declares 362 (86% won: suit 235,
grand 112, null 15). The shifts of the last row are the calibration refitted to the games
skat-ai declared with the margin 0 (`scripts/calibration.py`: its suit and grand games were won
more often than predicted, its null games less often); they declare more grands and fewer
nulls but do not score better. In the bidding league (seed 21, 100 deals, paired against
the margin 0) the margins −20, −40 and −60 were even: −0.02 [−3.27, +3.24], +0.99
[−3.64, +5.63], −1.80 [−8.19, +4.59]. The longest answer with the defaults was 6.50 s in card
play and 0.11 s in the auction; no deadline was missed and every card decision had solved
worlds.

Seed 51, the full league over 200 deals in 50 shards (`results/full-s51/summary.md`), and seed 41,
the bidding league over 200 deals in 40 shards (`results/bidding-s41/summary.md`): options
that are not on by default, each paired against the defaults. None is significantly better, so
none is a default:

| option | league | Δ | declared games |
|---|---|---|---|
| `--bid-margin-grand -60` | bidding | +0.57 [−0.27, +1.41] | 121 grands after picking up instead of 117 |
| `--bid-margin-grand -80` | bidding | +0.71 [−0.17, +1.60] | 120 grands after picking up instead of 117 |
| `--bid-margin-grand -100` | bidding | +0.42 [−0.68, +1.53] | 120 grands after picking up instead of 117 |
| `--bid-margin-grand -80` | full | −0.47 [−1.42, +0.49] | 118 grands after picking up instead of 109, won 77% instead of 81% |
| `--discard-bonus 10 --skat-kinds 6 --skat-discards 4` | full | +0.18 [−2.50, +2.85] | 780 games instead of 686 (75% won instead of 77%), 155 grands after picking up |
| both | full | −0.70 [−3.71, +2.32] | 788 games, 169 grands after picking up (76% won) |

With the defaults skat-ai scores +9.74 [+5.52, +13.96] against the house agent in the full
league of seed 51. No deadline was missed.

Seed 21, the bidding league (auction, skat and declaration by skat-ai, card play by the
house agent), options that are not on by default, each paired against the defaults on 100 deals
(`results/bidding-s21/summary.md`); none is significantly better, so none is a default:

| option | Δ | declared games |
|---|---|---|
| `--discard-bonus 10` | +0.72 [−0.78, +2.21] | 9 of the 42 nulls after picking up become suit games |
| `--discard-bonus 5` | +0.69 [−0.73, +2.10] | 3 nulls become suit games |
| `--skat-kinds 6 --skat-discards 4` | +1.26 [−2.90, +5.42] | 385 games instead of 325 (82% won instead of 85%); auction answers up to 0.25 s |
| `--shift-grand 50 --shift-grand-hand -50` (grands after picking up) | −0.82 [−4.74, +3.09] | 101 grands after picking up instead of 43, fewer suit games |
| `--null-gate 70` | −2.76 [−5.68, +0.16] | 13 nulls after picking up instead of 42 (92% won), the others become suit games won 80% |
| `--null-gate 70 --null-hand-gate 70 --null-ouvert-gate 80` | −3.11 [−6.12, −0.10] | as above, and 3 hand nulls instead of 8 |

The nulls after picking up that the gates remove are won only about 52% of the time (15 of the 29 that the gate removes; all 42 nulls after picking up are won 64%), but the suit games
played instead score less.

Seed 11, before the bid margin of −40 (the calibrated bidding, the skat by the value network
and the anytime card play against the first release):

| comparison | Δ | deals |
|---|---|---|
| `--bid-margin 0` − first release (`--skat-view 0 --skat-net 0 --anytime 0`), head-to-head | +6.40 [−0.61, +13.40] | 100 |
| the same, paired against the house agent | +5.37 [−0.62, +11.36] | 100 |
| `--bid-margin 0` − house agent | +14.02 [+8.89, +19.15] | 100 |
| first release − house agent | +8.65 [+1.93, +15.37] | 100 |
| `--bid-margin 0` − stammtisch, head-to-head | −0.52 [−6.78, +5.75] | 100 |
| the same, paired against the house agent | −2.44 [−9.34, +4.46] | 100 |

Earlier measurements of the single changes (bidding league or the game type alone):
the calibrated bidding with the skat by the value network +5.05 [+0.08, +10.02] (bidding,
200 deals); the anytime solver in grand +2.80 [−3.4, +9.0] (100 deals, no deadline
answers instead of frequent ones); more worlds in null +0.74 [−2.4, +3.9] (not taken).

The calibration of `SkatAi/Bidding.lean` (`defaultCalibration`) was fitted by logistic
regression of the outcome of games of random hands, played out by the house agent, on the
logit of the network's open-hand win probability, per game kind.

## CI

GitHub Actions (`.github/workflows/ci.yml`, read-only token, actions pinned by commit): build,
the conformance suite of the pinned chrisflav/skat against `tests/fallback` and
`tests/random-weights` (every message checked against the protocol's JSON Schema), and a short
league run without weights.

## License

Apache License 2.0, see [LICENSE](LICENSE).
