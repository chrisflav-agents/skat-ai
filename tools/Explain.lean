import SkatAi
import Skat.League.Tournament

/-!
The bidding evaluation of skat-ai for seats of tournament deals, to see why it bid or passed.

    skat-ai-explain SEED LEAGUE DEAL:SEAT [DEAL:SEAT ...] [-- SKAT-AI-OPTIONS]

For every deal `DEAL` of the tournament with seed `SEED` in `LEAGUE` (`full` or `bidding`,
stratum `deals`) and seat `SEAT` (0 forehand): the ten cards and the skat, the calibrated
hand games and the pickup at 18 and at the value of the best game, the highest bid
(`maxBidWith`, without any auction so far) and the best game after picking up the real
skat.
-/

open Skat Skat.AI SkatAi

def kindName : GameKind → String
  | .null => "null" | .grand => "grand" | .suit s => toString s

def explain (s : Settings) (raw auction : Network) (seed : Nat) (league : String) (i : Nat)
    (seat : Seat) : IO Unit := do
  let deal := League.Tournament.dealOf seed league "deals" i
  let hand := deal.hands[seat]
  let v : AuctionView := { seat, hand, history := #v[0, 0, 0] }
  let hands := handOptions raw s.calibration v false s.nullGates
  let pickup := pickupOf raw (some auction) s.calibration v s.skats s.skatKinds s.skatDiscards 0.5 s.nullGates
  let top := maxBidWith hands pickup s.bidMargin
  IO.println s!"deal {i} seat {seat}: {hand} | skat {deal.skat} | max bid {top}"
  for b in [18, 24, 48] do
    let hs := hands.map fun o => s!"{kindName o.contract.kind}{if o.contract.schneiderAnnounced || o.contract.ouvert then "+" else ""} {(o.ev b).round} ({(o.winRate * 100).round}%)"
    -- per kind: the mean over skats of that kind's best option
    let kinds := GameKind.all.map fun k =>
      let per := pickup.samples.map fun opts =>
        (opts.filter (·.contract.kind == k)).foldl (fun m o => max m (o.ev b)) (-1.0e9)
      let ok := per.filter (· > -1.0e8)
      s!"{kindName k} {if ok.isEmpty then "-" else toString ((ok.foldl (· + ·) 0.0) / ok.size.toFloat).round} ×{ok.size}"
    IO.println s!"  at {b}: pickup {(pickup.ev b).round} [{", ".intercalate kinds.toList}]"
    IO.println s!"         hand {", ".intercalate hs.toList}"
  let real := skatOptions raw s.calibration v deal.skat 6 s.netDiscards s.nullGates
  let best := real.foldl (init := (none : Option OptionEval)) fun b o =>
    match b with | some x => if o.ev 18 > x.ev 18 then some o else b | none => some o
  if let some o := best then
    IO.println s!"  real skat: {kindName o.contract.kind} discard {o.discard}, {(o.winRate * 100).round}%, ev at 18 {(o.ev 18).round}"

def parseDS (a : String) : Option (Nat × Seat) :=
  match a.splitOn ":" with
  | [d, s] => do
    let d ← d.toNat?
    let s ← s.toNat?
    if s < 3 then some (d, Fin.ofNat 3 s) else none
  | _ => none

def main (args : List String) : IO UInt32 := do
  let (rest, flags) := match args.idxOf? "--" with
    | some k => (args.take k, args.drop (k + 1))
    | none => (args, [])
  let .ok (s, dir) := parseArgs flags ({}, "weights") | IO.eprintln "bad options"; return 2
  let seed :: league :: items := rest
    | IO.eprintln "usage: skat-ai-explain SEED LEAGUE DEAL:SEAT ... [-- SKAT-AI-OPTIONS]"; return 2
  let some seed := seed.toNat? | return 2
  let .ok nets ← loadNetworks (.inDir dir) | IO.eprintln "cannot load the weights"; return 1
  let raw := rawNet nets.value
  for it in items do
    let some (i, seat) := parseDS it | IO.eprintln s!"bad DEAL:SEAT {it}"; return 2
    explain s raw nets.auction seed league i seat
  return 0
