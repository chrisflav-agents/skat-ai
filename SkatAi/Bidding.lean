import Skat

/-!
# Bidding from the value network with calibrated win rates and the skat in view

The value network (`Skat.AI.valueOptions`) predicts, from a seat's ten cards and the auction,
the open-hand outcome of every game kind, played hand or after picking up the skat. Two things
about how the engine uses it cost points at the table:

* **Calibration.** Its last layer maps open-hand outcomes to real results by how often real
  declarers won games that open-hand play ends so. Real games are a selected set (people
  declare good hands), so this sets a floor: a hand whose games open-hand play loses for sure
  still wins its grand hand or its null in more than half of the cases. skat-ai played hand
  grands with one jack. Here the open-hand win probability `p` is mapped to the real one by
  a logistic curve `σ(a + b · logit p)` per game kind, fitted to games of random hands played
  out by the house agent (`Calibration`): no floor, and hopeless games stay hopeless.
* **The skat.** After picking up, the declarer chooses the game and the discard knowing the
  skat. The network's prediction for "game kind `k` after picking up" is the expectation of
  each kind on its own, so the best of them underrates picking up (the maximum of the
  expectations is below the expectation of the maximum). Here a pickup is evaluated by
  sampling skats (weighted by the auction network, where the skat cards are, given the
  auction), choosing for each the best game kind and discard (the kept ten cards predicted as
  a hand game, its value with the twelve cards) and averaging (`Pickup`).
-/

namespace SkatAi

open Skat Skat.AI Skat.Solver

/--
`σ(a + b · logit p)` per game kind, hand or after picking up: open-hand win probability to
real win probability.
-/
structure Calibration where
  suitHand : Float × Float
  suit : Float × Float
  grandHand : Float × Float
  grand : Float × Float
  null : Float × Float
deriving Repr, Inhabited

/-- The curve of a game kind, hand or after picking up. -/
def Calibration.coeffs (c : Calibration) (kind : GameKind) (hand : Bool) : Float × Float :=
  match kind, hand with
  | .null, _ => c.null
  | .grand, true => c.grandHand
  | .grand, false => c.grand
  | .suit _, true => c.suitHand
  | .suit _, false => c.suit

def Calibration.apply (c : Calibration) (kind : GameKind) (hand : Bool) (p : Float) : Float :=
  let (a, b) := c.coeffs kind hand
  let p := min (1.0 - 1.0e-4) (max 1.0e-4 p)
  let z := a + b * Float.log (p / (1.0 - p))
  1.0 / (1.0 + Float.exp (-z))

/-- The open-hand win probability that `apply` maps to `q`. -/
def Calibration.invert (c : Calibration) (kind : GameKind) (hand : Bool) (q : Float) : Float :=
  let (a, b) := c.coeffs kind hand
  let q := min (1.0 - 1.0e-6) (max 1.0e-6 q)
  let z := (Float.log (q / (1.0 - q)) - a) / b
  1.0 / (1.0 + Float.exp (-z))

/--
Shift the logit of the calibrated win rates of a game kind (hand and after picking up) by
`d`: positive values bid and declare that kind more readily.
-/
def Calibration.shift (c : Calibration) (kind : GameKind) (d : Float) : Calibration :=
  let up (ab : Float × Float) := (ab.1 + d, ab.2)
  match kind with
  | .null => { c with null := up c.null }
  | .grand => { c with grandHand := up c.grandHand, grand := up c.grand }
  | .suit _ => { c with suitHand := up c.suitHand, suit := up c.suit }

/-- Fitted to games of random hands played out by the house agent (see the README). -/
def defaultCalibration : Calibration :=
  { suitHand := (0.67, 0.77), suit := (0.16, 0.84), grandHand := (0.92, 0.79)
    grand := (1.07, 0.67), null := (1.72, 0.77) }

/--
Minimum calibrated win rates of null games, per kind: after picking up, hand, and ouvert (hand
or not). A null below its gate is not considered, neither in the auction nor at the
declaration; the other kinds have no gate.
-/
structure NullGates where
  pickup : Float := 0.0
  hand : Float := 0.0
  ouvert : Float := 0.0
deriving Repr, Inhabited

/-- Whether the gates let the option `o` through. -/
def NullGates.allows (g : NullGates) (o : OptionEval) : Bool :=
  let c := o.contract
  c.kind != .null || o.winRate ≥ (if c.ouvert then g.ouvert else if c.hand then g.hand else g.pickup)

private def outcomes : Array Outcome := #[.lostSchneider, .lost, .won, .wonSchneider]

/-- The network without its calibration layer (if it has one): open-hand outcome logits. -/
def rawNet (value : Network) : Network :=
  if (value.layers.back?.filter (·.outputs == 12)).isSome then { layers := value.layers.pop }
  else value

/-- Outcome probabilities (lost schneider, lost, won, won schneider) of a kind, hand or not. -/
def outcomeProbs (z : FloatArray) (kindIndex : Nat) (hand : Bool) : Array Float :=
  let o := if hand then 0 else 4
  let top := (Array.range 4).foldl (fun t k => max t z[8 * kindIndex + o + k]!) (-1.0e30)
  let es := (Array.range 4).map fun k => Float.exp (z[8 * kindIndex + o + k]! - top)
  let total := es.foldl (· + ·) 0.0
  es.map (· / total)

/-- Rescale outcome probabilities to the win probability `q`, keeping the ratios within won and lost. -/
def withWinRate (ps : Array Float) (q : Float) : Array Float :=
  let p := min (1.0 - 1.0e-6) (max 1.0e-6 (ps[2]! + ps[3]!))
  (Array.range 4).map fun k => ps[k]! * (if k ≥ 2 then q / p else (1.0 - q) / (1.0 - p))

/-- How many of the possible skats give each number of matadors. -/
def matadorCounts (kind : GameKind) (hand : CardSet) : Array (Nat × Nat) := Id.run do
  let rest := (CardSet.full.diff hand).toArray
  let mut counts : Array (Nat × Nat) := #[]
  for i in [0:rest.size] do
    for j in [i + 1:rest.size] do
      let m := matadors kind ((hand.insert rest[i]!).insert rest[j]!)
      counts := match counts.findIdx? (·.1 == m) with
        | some k => counts.modify k fun (m, n) => (m, n + 1)
        | none => counts.push (m, 1)
  return counts

/-- Trials of outcome probabilities `ps` over the matador counts `mats` (weights summing to 1). -/
def trialsOf (ps : Array Float) (mats : Array (Nat × Nat)) : Array Trial := Id.run do
  let skats := mats.foldl (· + ·.2) 0
  let mut ts := #[]
  for k in [0:4] do
    for (mt, n) in mats do
      ts := ts.push { outcome := outcomes[k]!, matadors := mt
                      weight := ps[k]! * n.toFloat / skats.toFloat }
  return ts

/--
The hand games of a seat: for every kind the hand game, and the announcements the engine
also considers (schneider for suit and grand, ouvert for null), with calibrated win rates.
-/
def handOptions (raw : Network) (cal : Calibration) (v : AuctionView) (over : Bool)
    (gates : NullGates := {}) : Array OptionEval := Id.run do
  let z := raw.forward (bidInputs (encodeBid v over))
  let mut options := #[]
  for i in [0:GameKind.all.size] do
    let kind := GameKind.all[i]!
    let mats := if kind == .null then #[(0, 1)] else matadorCounts kind v.hand
    let ps := outcomeProbs z i true
    let ps := withWinRate ps (cal.apply kind true (ps[2]! + ps[3]!))
    let trials := trialsOf ps mats
    options := options.push { contract := { kind, hand := true }, trials }
    if kind == .null then
      options := options.push { contract := { kind, hand := true, ouvert := true }, trials }
    else
      let announced := trials.map fun t =>
        { t with outcome := if t.outcome == .lostSchneider then .lostSchneider
                            else if t.outcome == .wonSchneider then .wonSchneider else .lost }
      options := options.push
        { contract := { kind, hand := true, schneiderAnnounced := true }, trials := announced }
  return options.filter gates.allows

/-- Skats in view: for every sampled skat the best games after picking it up. -/
structure Pickup where
  /-- Per sampled skat (equally weighted): the options of the twelve cards. -/
  samples : Array (Array OptionEval) := #[]
deriving Inhabited

/-- Expected score of picking up at `bid`: per skat the best option, averaged over skats. -/
def Pickup.ev (p : Pickup) (bid : Nat) : Float :=
  if p.samples.isEmpty then -1.0e9 else
  let total := p.samples.foldl (init := 0.0) fun acc opts =>
    acc + (opts.foldl (fun b o => max b (o.ev bid)) (-1.0e9))
  total / p.samples.size.toFloat

/--
`n` skats out of the cards the seat does not hold, by systematic sampling with weights from
the auction network (`P(c₁ in the skat) · P(c₂ in the skat)`), or uniform without it.
-/
def sampleSkats (auction : Option Network) (v : AuctionView) (n : Nat) (u : Float) :
    Array CardSet := Id.run do
  let rest := (CardSet.full.diff v.hand).toArray
  let probs := auction.map fun m => auctionProbs m v false
  let mut pairs : Array (CardSet × Float) := #[]
  for i in [0:rest.size] do
    for j in [i + 1:rest.size] do
      let w := match probs with
        | some ps => ps[64 + rest[i]!.idx.toNat]! * ps[64 + rest[j]!.idx.toNat]!
        | none => 1.0
      pairs := pairs.push ((CardSet.single rest[i]!).insert rest[j]!, w)
  let total := pairs.foldl (· + ·.2) 0.0
  if total ≤ 0.0 || n == 0 then return #[]
  let step := total / n.toFloat
  let mut target := u * step
  let mut acc := 0.0
  let mut out := #[]
  for (s, w) in pairs do
    acc := acc + w
    while out.size < n && target < acc do
      out := out.push s
      target := target + step
  return out

/--
The options after picking up `skat`: the `kinds` most promising kinds of the twelve cards with
their `discards` best discards, each predicted as the hand game of the kept ten cards
(calibrated), worth the value of the twelve cards without hand.
-/
def skatOptions (raw : Network) (cal : Calibration) (v : AuctionView) (skat : CardSet)
    (kinds discards : Nat) (gates : NullGates := {}) : Array OptionEval := Id.run do
  let twelve := v.hand ∪ skat
  let mut out := #[]
  for kind in promisingKinds twelve kinds do
    let i := (GameKind.all.findIdx? (· == kind)).getD 0
    let mats := if kind == .null then #[(0, 1)] else #[(matadors kind twelve, 1)]
    for d in bestDiscards kind twelve discards do
      let z := raw.forward (bidInputs (encodeBid { v with hand := twelve.diff d } true))
      let ps := outcomeProbs z i true
      let ps := withWinRate ps (cal.apply kind false (ps[2]! + ps[3]!))
      out := out.push { contract := { kind }, discard := d, trials := trialsOf ps mats }
  return out.filter gates.allows

/-- The pickup of a seat in the auction, over `n` sampled skats. -/
def pickupOf (raw : Network) (auction : Option Network) (cal : Calibration) (v : AuctionView)
    (n kinds discards : Nat) (u : Float) (gates : NullGates := {}) : Pickup :=
  { samples := (sampleSkats auction v n u).map fun s => skatOptions raw cal v s kinds discards gates }

/-- The best hand game at `bid` and its expected score. -/
def bestHand (options : Array OptionEval) (bid : Nat) : Option (OptionEval × Float) :=
  (bestOption options bid).map fun o => (o, o.ev bid)

/--
Minimum expected score of the best option for bidding on: `grand` for grands, `other` for suit
and null games.
-/
structure Margins where
  other : Float := 0.0
  grand : Float := 0.0
deriving Repr

def Margins.of (m : Margins) : GameKind → Float
  | .grand => m.grand
  | _ => m.other

/--
Expected score of picking up at `bid` above the margin: per skat the best option's expected
score less the margin of its game kind, averaged over skats (`Pickup.ev` less the margin if the
margins of the kinds are equal).
-/
def Pickup.excess (p : Pickup) (bid : Nat) (margins : Margins) : Float :=
  if p.samples.isEmpty then -1.0e9 else
  let total := p.samples.foldl (init := 0.0) fun acc opts =>
    let best := opts.foldl (init := none) fun (b : Option OptionEval) o =>
      match b with
      | some b => if o.ev bid > b.ev bid then some o else some b
      | none => some o
    acc + ((best.map fun o => o.ev bid - margins.of o.contract.kind).getD (-1.0e9))
  total / p.samples.size.toFloat

/--
Highest bid at which the best hand game or the pickup has an expected score above the margin
of the game kind it would be played as.
-/
def maxBidWith (hands : Array OptionEval) (pickup : Pickup) (margins : Margins) : Nat :=
  bidValues.foldl (init := 0) fun acc b =>
    let h := ((bestHand hands b).map fun (o, e) => e - margins.of o.contract.kind).getD (-1.0e9)
    if max h (pickup.excess b margins) > 0.0 then b else acc

end SkatAi
