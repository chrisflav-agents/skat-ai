# skat-ai

Christian Merten's Skat engine as a submission to the
[Skat engine leaderboard](https://github.com/chrisflav/skat#skat-engine-leaderboard): the engine
of [chrisflav/skat](https://github.com/chrisflav/skat) (`Skat/AI/`) in its strongest
configuration, served through the Lean SDK (`Skat.Sdk`) of the leaderboard protocol.

- **Capabilities** `bidding` and `play`, all game types (suit, grand, null).
- **Bidding, hand game and declaration**: the learned value network (`Skat.AI.valueOptions`)
  predicts the outcome of every game kind from the hand and the auction so far; the engine bids
  up to the highest value with a positive expected score.
- **Skat**: every promising game kind with its best discards is played out by the open-hand
  solver in up to 24 sampled deals, the deals weighted by the learned auction network (where
  the other cards are, given the auction).
- **Card play**: perfect information Monte Carlo with up to 32 worlds per card, drawn from the
  learned joint network of the hidden cards (`Skat.AI.jointWorlds`), each solved by the
  open-hand solver for every candidate card.
- **Time**: the harness allows 10 s per answer on one CPU. Card play, the skat (and, without
  the value network, the hand in the auction) solve their worlds and deals in batches and start no batch that would end after 4 s (`--budget`), so
  early decisions, where the solves are expensive, may use fewer of them. On top, every
  decision has a deadline of 7 s (`--deadline`); one that misses it is answered by the
  engine's rule of thumb (and reported on stderr). The answers are deterministic for the seed
  of the table unless the budget or the deadline is reached.

The source is `SkatAi/Agent.lean` (the agent: the engine player of `Skat.AI.engineAgent` with time budgets) and `Main.lean` (options and the SDK); the engine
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
2. Put their download URLs and `sha256sum` hashes into `assets` (until the first release, the
   entries hold placeholders marked TODO).

**Without weights**: if any of the three files is missing (or cannot be read) at start, skat-ai
says so on stderr and plays the engine's configuration without networks: bidding by solving
up to 24 sampled deals per hand (under the same time budget), the skat as above, PIMC with
the hand-written inference. CI and the local tests below use this.

## Building and testing locally

```sh
lake build skat-ai
.lake/build/bin/skat-ai --help   # options: --weights DIR, --worlds N, --samples N, --tasks N, --budget MS, --deadline MS, --verbose
```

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
