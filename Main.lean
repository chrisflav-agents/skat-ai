import SkatAi

/-!
# skat-ai

Serves the leaderboard protocol (`bidding` and `play`, all game types) on stdin and stdout.

    skat-ai [--weights DIR] [--worlds N] [--samples N] [--tasks N] [--budget MS] [--deadline MS] [--bid-margin N] [--shift-suit|--shift-grand|--shift-null N] [--calibrate-skat 0|1] [--skat-view 0|1] [--skats N] [--skat-net 0|1] [--anytime 0|1] [--stop MS] [--solvers N] [--verbose]

The weights are read from `DIR/auction.bin`, `DIR/value.bin` and `DIR/joint.bin`
(default `weights`, relative to the working directory).
-/

open SkatAi Skat

def usage : String :=
  "usage: skat-ai [--weights DIR] [--worlds N] [--samples N] [--tasks N] [--budget MS] [--deadline MS] [--bid-margin N] [--shift-suit|--shift-grand|--shift-null N] [--calibrate-skat 0|1] [--skat-view 0|1] [--skats N] [--skat-net 0|1] [--anytime 0|1] [--stop MS] [--solvers N] [--verbose]"

/-- `--shift-suit N` etc.: the calibration of `kind` shifted by `N / 100` in the logit. -/
def shifted (s : Settings) (kind : GameKind) (value : String) : Except String Settings := do
  let some n := value.toInt? | throw "--shift-suit, --shift-grand and --shift-null expect an integer"
  return { s with calibration := s.calibration.shift kind (Float.ofInt n / 100.0) }

def parseArgs : List String → Settings × System.FilePath → Except String (Settings × System.FilePath)
  | [], acc => .ok acc
  | "--verbose" :: rest, (s, d) => parseArgs rest ({ s with verbose := true }, d)
  | "--weights" :: dir :: rest, (s, _) => parseArgs rest (s, dir)
  | "--bid-margin" :: value :: rest, (s, d) => do
    let some n := value.toInt? | throw "--bid-margin expects an integer"
    parseArgs rest ({ s with bidMargin := Float.ofInt n }, d)
  | "--shift-suit" :: value :: rest, (s, d) => do parseArgs rest (← shifted s (.suit .clubs) value, d)
  | "--shift-grand" :: value :: rest, (s, d) => do parseArgs rest (← shifted s .grand value, d)
  | "--shift-null" :: value :: rest, (s, d) => do parseArgs rest (← shifted s .null value, d)
  | flag :: value :: rest, (s, d) => do
    let some n := value.toNat? | throw s!"{flag} expects a number"
    let s ← match flag with
      | "--worlds" => pure { s with worlds := max 1 n }
      | "--samples" => pure { s with samples := max 1 n }
      | "--tasks" => pure { s with tasks := max 1 n }
      | "--budget" => pure { s with budgetMs := n }
      | "--deadline" => pure { s with deadlineMs := n }
      | "--calibrate-skat" => pure { s with calibrateSkat := n != 0 }
      | "--skat-view" => pure { s with skatView := n != 0 }
      | "--skats" => pure { s with skats := max 1 n }
      | "--skat-net" => pure { s with skatNet := n != 0 }
      | "--anytime" => pure { s with anytime := n != 0 }
      | "--stop" => pure { s with stopMs := n }
      | "--solvers" => pure { s with solvers := max 1 n }
      | _ => throw s!"unknown option {flag}"
    parseArgs rest (s, d)
  | [flag], _ => .error s!"unknown or incomplete option {flag}"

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
