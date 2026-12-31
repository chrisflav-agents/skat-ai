import SkatAi

/-!
# skat-ai

Serves the leaderboard protocol (`bidding` and `play`, all game types) on stdin and stdout.

    skat-ai [--weights DIR] [--worlds N] [--samples N] [--tasks N] [--budget MS] [--deadline MS] [--bid-margin N] [--bid-margin-grand N] [--shift-suit|--shift-grand|--shift-null|--shift-grand-hand N] [--calibrate-skat 0|1] [--skat-view 0|1] [--skats N] [--skat-net 0|1] [--anytime 0|1] [--stop MS] [--solvers N] [--discard-bonus N] [--skat-kinds N] [--skat-discards N] [--null-gate|--null-hand-gate|--null-ouvert-gate PERCENT] [--verbose]

The weights are read from `DIR/auction.bin`, `DIR/value.bin` and `DIR/joint.bin`
(default `weights`, relative to the working directory).
-/

open SkatAi Skat

def main (args : List String) : IO UInt32 := do
  if args.contains "--help" || args.contains "-h" then
    IO.println usage
    return 0
  let (settings, dir) ← match parseArgs args ({}, "weights") with
    | .ok r => pure r
    | .error e => IO.eprintln s!"{e}\n{usage}"; return 2
  let nets ← match ← loadNetworks (.inDir dir) with
    | .ok n => pure (some n)
    | .error e =>
      IO.eprintln s!"[skat-ai] {e}"
      IO.eprintln "[skat-ai] playing without networks: sampled bidding evaluation and PIMC with the hand-written inference"
      pure none
  Skat.Sdk.serve
    { name := "skat-ai", author := "Christian Merten", capabilities := #["bidding", "play"]
      games := #["suit", "grand", "null"]
      agent := some fun _ seed => agent settings nets seed }
  return 0
