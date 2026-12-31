import SkatAi.Agent

/-! # The command-line options of skat-ai -/

namespace SkatAi

open Skat

def usage : String :=
  "usage: skat-ai [--weights DIR] [--worlds N] [--samples N] [--tasks N] [--budget MS] [--deadline MS] [--bid-margin N] [--bid-margin-grand N] [--shift-suit|--shift-grand|--shift-null|--shift-grand-hand N] [--calibrate-skat 0|1] [--skat-view 0|1] [--skats N] [--skat-net 0|1] [--anytime 0|1] [--stop MS] [--solvers N] [--discard-bonus N] [--skat-kinds N] [--skat-discards N] [--null-gate|--null-hand-gate|--null-ouvert-gate PERCENT] [--verbose]"

/-- `--shift-suit N` etc.: the calibration of `kind` shifted by `N / 100` in the logit. -/
def shifted (s : Settings) (kind : GameKind) (value : String) : Except String Settings := do
  let some n := value.toInt? | throw "--shift-suit, --shift-grand, --shift-null and --shift-grand-hand expect an integer"
  return { s with calibration := s.calibration.shift kind (Float.ofInt n / 100.0) }

def parseArgs : List String → Settings × System.FilePath → Except String (Settings × System.FilePath)
  | [], acc => .ok acc
  | "--verbose" :: rest, (s, d) => parseArgs rest ({ s with verbose := true }, d)
  | "--weights" :: dir :: rest, (s, _) => parseArgs rest (s, dir)
  | "--bid-margin" :: value :: rest, (s, d) => do
    let some n := value.toInt? | throw "--bid-margin expects an integer"
    parseArgs rest ({ s with bidMargin := Float.ofInt n }, d)
  | "--bid-margin-grand" :: value :: rest, (s, d) => do
    let some n := value.toInt? | throw "--bid-margin-grand expects an integer"
    parseArgs rest ({ s with bidMarginGrand := some (Float.ofInt n) }, d)
  | "--shift-suit" :: value :: rest, (s, d) => do parseArgs rest (← shifted s (.suit .clubs) value, d)
  | "--shift-grand" :: value :: rest, (s, d) => do parseArgs rest (← shifted s .grand value, d)
  | "--shift-null" :: value :: rest, (s, d) => do parseArgs rest (← shifted s .null value, d)
  | "--shift-grand-hand" :: value :: rest, (s, d) => do
    let some n := value.toInt? | throw "--shift-grand-hand expects an integer"
    let (a, b) := s.calibration.grandHand
    parseArgs rest ({ s with calibration.grandHand := (a + Float.ofInt n / 100.0, b) }, d)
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
      | "--skat-kinds" => pure { s with skatKinds := max 1 n }
      | "--skat-discards" => pure { s with skatDiscards := max 1 n }
      | "--discard-bonus" => pure { s with discardBonus := n.toFloat / 10.0 }
      | "--null-gate" => pure { s with nullGates.pickup := n.toFloat / 100.0 }
      | "--null-hand-gate" => pure { s with nullGates.hand := n.toFloat / 100.0 }
      | "--null-ouvert-gate" => pure { s with nullGates.ouvert := n.toFloat / 100.0 }
      | _ => throw s!"unknown option {flag}"
    parseArgs rest (s, d)
  | [flag], _ => .error s!"unknown or incomplete option {flag}"

end SkatAi
