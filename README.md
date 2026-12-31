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
| `--bid-margin N` | 0 | minimum expected score for bidding on |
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

## CI

GitHub Actions (`.github/workflows/ci.yml`, read-only token, actions pinned by commit): build,
the conformance suite of the pinned chrisflav/skat against `tests/fallback` and
`tests/random-weights` (every message checked against the protocol's JSON Schema), and a short
league run without weights.

## License

Apache License 2.0, see [LICENSE](LICENSE).
