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
  best game and discard for each. skat-ai bids up to the highest value with a positive
  expected score (`--bid-margin`) and plays hand when the best hand game is worth more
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
| `--bid-margin N` | −40 | minimum expected score for bidding on |
| `--calibrate-skat 0\|1` | 0 | calibrate the solved deals of the skat (only with `--skat-net 0`) |
| `--verbose` | | every decision's evaluation and time on stderr |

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
`scripts/roles.py` the play league's points by role.

## Measurements

Local tournaments of the full league (auction, skat and card play), one CPU per process
(`taskset`), the weights of `weights-v1`, seed 11, 100 deals in 40–48 shards. Δ is in Seeger-Fabian points per seat-game, with a
95% interval over deals; "paired" compares two configurations by their results against the
house agent on the same deals (`scripts/paired.py`), "head-to-head" by their duplicate match
against each other.

| comparison | Δ | deals |
|---|---|---|
| defaults − first release (`--skat-view 0 --skat-net 0 --anytime 0`), head-to-head | +6.40 [−0.61, +13.40] | 100 |
| the same, paired against the house agent | +5.37 [−0.62, +11.36] | 100 |
| defaults − house agent | +14.02 [+8.89, +19.15] | 100 |
| first release − house agent | +8.65 [+1.93, +15.37] | 100 |
| defaults − stammtisch (registry `c3ce10f`), head-to-head | −0.52 [−6.78, +5.75] | 100 |
| the same, paired against the house agent | −2.44 [−9.34, +4.46] | 100 |

With the defaults skat-ai declares fewer games against the house agent and loses fewer of
them: 231 games of which 88% won, against 298 games and 76% for the first release. The
longest answer was 6.50 s in card play and 0.08 s in the auction (first release: 7.0 s in
both, where the deadline answered by the rule of thumb). stammtisch declares many more games
on the same deals: 356 against the house agent, 82% won.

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
