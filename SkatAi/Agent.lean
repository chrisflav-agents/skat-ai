import Skat
import SkatAi.Bidding

/-!
# The skat-ai agent

The engine's players with the learned networks, by default:

* Bidding and hand game from the value network without its calibration layer, its
  open-hand win rates calibrated per game kind, a pickup valued over sampled skats
  (`SkatAi.Bidding`, `skatView`).
* Skat: game and discard by the same calibrated value network, the kept ten cards
  predicted as a hand game (`SkatAi.skatOptions`, `skatNet`); otherwise every
  promising game kind with its best discards played out by the open-hand solver
  in deals weighted by the learned auction model.
* Card play: PIMC whose worlds are drawn from the learned joint model of the
  hidden cards (`Skat.AI.jointWorlds`), solved one at a time until all are solved,
  no further one fits into the time budget, or the decision stops with the worlds
  solved so far (`timedChoose`, `anytime`).

With `skatView` and `skatNet` off, bidding, hand game and declaration come from
the engine's `Skat.AI.valueOptions` and the skat from the solved deals.

Without the three weights files the agent plays the engine's configuration
without networks: sampled bidding evaluation and PIMC with the hand-written
inference.

Every decision also runs against a deadline below the harness's limit (10 s per
answer); a decision that misses it is answered by a rule of thumb instead.
-/

namespace SkatAi

open Skat Skat.AI

/-- The weights files, relative to the submission directory. -/
structure WeightsPaths where
  auction : System.FilePath
  value : System.FilePath
  joint : System.FilePath

def WeightsPaths.inDir (dir : System.FilePath) : WeightsPaths :=
  { auction := dir / "auction.bin", value := dir / "value.bin", joint := dir / "joint.bin" }

def WeightsPaths.toList (w : WeightsPaths) : List System.FilePath := [w.auction, w.value, w.joint]

structure Settings where
  /-- PIMC worlds per card. -/
  worlds : Nat := 32
  /-- Sampled deals per evaluation of the skat (and of a hand without the value network). -/
  samples : Nat := 24
  /-- Sampled deals per evaluation of a hand in the auction, without the value network. -/
  handSamples : Nat := 24
  /--
  Parallel tasks per decision. The worlds drawn from the joint model depend on it, so it is
  fixed rather than taken from the machine: the answers are deterministic for a seed.
  -/
  tasks : Nat := 4
  /-- Worlds solved at a time; after every batch the time budget is checked. -/
  batch : Nat := 8
  /--
  Milliseconds of a card or skat decision after which no further batch of worlds or deals is
  started (nor one that the last batch's time says would end after it).
  -/
  budgetMs : Nat := 4000
  /-- Milliseconds a decision may take before the rule of thumb answers instead. -/
  deadlineMs : Nat := 7000
  /--
  Solve the worlds of a card decision one at a time, keeping every result, and stop at
  `stopMs` with the worlds solved by then (`solveTimed`), instead of in batches whose first
  one is always solved (`solveBatches`).
  -/
  anytime : Bool := true
  /-- Milliseconds of a card decision after which it uses the worlds solved so far (`anytime`). -/
  stopMs : Nat := 6500
  /-- Tasks solving the worlds of a card decision (`anytime`); the harness gives one CPU. -/
  solvers : Nat := 1
  /-- Print every decision's evaluation and timing on stderr. -/
  verbose : Bool := false
  /--
  Minimum expected score of the best option for bidding on (`BidConfig.threshold`). Below
  zero: bid on with a slightly losing best option (the auction's value forgoes the games the
  opponents would win): -40 scored best in the full league against the house agent. Only
  with the networks; without them the threshold stays 0.
  -/
  bidMargin : Float := -40.0
  /--
  The same for a best option that is a grand (`none`: `bidMargin`); a grand's expected score
  hardly depends on the bid, so this bids on with a promising grand without bidding suit games
  higher.
  -/
  bidMarginGrand : Option Float := none
  /--
  Calibrate the win rates of the solved deals of the skat evaluation (open-hand play) to
  real ones (`calibration`).
  -/
  calibrateSkat : Bool := false
  /--
  Bidding and the hand game from the value network with calibrated win rates and sampled
  skats (`SkatAi.Bidding`), instead of the engine's `valueOptions`.
  -/
  skatView : Bool := true
  /-- Skats sampled per evaluation of a pickup (`skatView`). -/
  skats : Nat := 24
  /-- Game kinds and discards per sampled skat (`skatView`). -/
  skatKinds : Nat := 3
  skatDiscards : Nat := 2
  /--
  Choose game and discard after picking up by the calibrated value network (the kept ten
  cards as a hand game, `SkatAi.skatOptions`) instead of solving sampled deals (`skatView`).
  -/
  skatNet : Bool := true
  /-- Discards per game kind with `skatNet`. -/
  netDiscards : Nat := 4
  /--
  Expected score added per card point of the discard in suit and grand when choosing it with
  `skatNet`, in tenths. The network predicts the kept ten cards as a hand game, so it takes the
  discarded cards for unknown ones that the opponents may hold.
  -/
  discardBonus : Float := 0.0
  /-- Minimum calibrated win rates of null games per kind (`skatView`). -/
  nullGates : NullGates := {}
  /-- Open-hand to real win probability, per game kind (`skatView`, `calibrateSkat`). -/
  calibration : Calibration := defaultCalibration
deriving Repr

/-- The margins of bidding on per game kind (`bidMargin`, `bidMarginGrand`). -/
def Settings.margins (s : Settings) : Margins :=
  { other := s.bidMargin, grand := s.bidMarginGrand.getD s.bidMargin }

/-- The networks, or why they could not be loaded. -/
structure Networks where
  auction : Network
  value : Network
  joint : Network

/-- Load the three networks; `none` and a message for stderr if a file is missing or broken. -/
def loadNetworks (w : WeightsPaths) : IO (Except String Networks) := do
  let missing ← w.toList.filterM fun p => return !(← p.pathExists)
  unless missing.isEmpty do
    return .error s!"missing weights file(s): {", ".intercalate (missing.map toString)}"
  try
    return .ok { auction := ← Network.load w.auction.toString, value := ← Network.load w.value.toString
                 joint := ← Network.load w.joint.toString }
  catch e => return .error s!"cannot load the weights: {e}"

/-- The engine configuration: with the networks the strongest one, else the one without. -/
def engineConfig (s : Settings) (nets : Option Networks) : EngineConfig :=
  match nets with
  | some n =>
    { pimc := { worlds := s.worlds, joint := some n.joint, tasks := s.tasks }
      bid := { samples := s.samples, value := some n.value, auction := some n.auction
               tasks := s.tasks, threshold := s.bidMargin } }
  | none =>
    { pimc := { worlds := s.worlds, inference := true, tasks := s.tasks }
      -- the margin of `bidMargin` was measured with the networks only: the solver-based
      -- evaluation keeps the engine's threshold of 0
      bid := { samples := s.handSamples, tasks := s.tasks } }

/--
Solve `items` in batches of `batch`, each batch split over `tasks` parallel tasks (`solve`
gets a part of the batch), until all are solved or the next batch would end after `budgetMs`
milliseconds (judged by the time of the last one). At least one batch is solved; the
results are those of a prefix of `items`.
-/
def solveBatches {α β : Type} (items : Array α) (batch tasks budgetMs : Nat)
    (solve : Array α → Array β) : IO (Array β) := do
  let start ← IO.monoMsNow
  let batch := max 1 batch
  let mut out := #[]
  let mut i := 0
  let mut last := 0
  while i < items.size do
    let elapsed := (← IO.monoMsNow) - start
    if i > 0 && elapsed + last > budgetMs then break
    let part := items.extract i (i + batch)
    let chunk := (part.size + tasks - 1) / max 1 tasks
    let ts := (Array.range (max 1 tasks)).filterMap fun t =>
      let p := part.extract (t * chunk) ((t + 1) * chunk)
      if p.isEmpty then none else some (Task.spawn fun _ => solve p)
    out := out ++ ts.flatMap Task.get
    i := i + part.size
    last := (← IO.monoMsNow) - start - elapsed
  return out

/--
Solve `items` with `workers` tasks, each taking the next unsolved item and carrying its own
state (`init`, e.g. a solver table), until all are solved, or until no worker starts another
item after `budgetMs` milliseconds since `start` (nor one that its last solve says would
end after it), or `stopMs` milliseconds have passed. `solve` gets a test whether the stop
has come and gives up its item (`none`) when it says so. The results solved by then, in the
order of `items`; `late` is told how long after the stop the last worker ended.
-/
def solveTimed {α β σ : Type} (items : Array α) (workers start budgetMs stopMs : Nat)
    (init : σ) (solve : IO Bool → σ → α → IO (Option β × σ)) (late : Nat → IO Unit := fun _ => pure ()) :
    IO (Array β) := do
  let next ← IO.mkRef 0
  let stop ← IO.mkRef false
  let results ← IO.mkRef (Array.replicate items.size (none : Option β))
  let worker : IO Unit := do
    let mut state := init
    let mut last := 0
    repeat
      if ← stop.get then break
      let t0 ← IO.monoMsNow
      if t0 - start + last > budgetMs then break
      let i ← next.modifyGet fun i => (i, i + 1)
      if h : i < items.size then
        let (r, state') ← solve stop.get state items[i]
        state := state'
        let some r := r | break
        results.modify (·.set! i (some r))
        last := (← IO.monoMsNow) - t0
      else break
  let ts ← (List.range (max 1 workers)).mapM fun _ => IO.asTask worker (prio := .dedicated)
  let finished : IO Bool := ts.allM fun t => (IO.hasFinished t : IO Bool)
  while !(← finished) do
    if (← IO.monoMsNow) - start ≥ stopMs then break
    IO.sleep 2
  stop.set true
  unless ← finished do
    let t1 ← IO.monoMsNow
    let _ ← IO.asTask (prio := .dedicated) do
      for t in ts do let _ ← IO.wait t
      late ((← IO.monoMsNow) - t1)
  return (← results.get).filterMap id

/--
`Skat.AI.evalWorld` one candidate card at a time, asking `stopped` before each: `none` once
it says so. A solve cannot be interrupted, so a decision's stop ends the solving at most one
card's solve later, rather than a whole world's (which kept the CPU busy into the next
decision).
-/
def evalWorldUntil (stopped : IO Bool) (v : PlayView) (moves : Array Card) (w : World)
    (tt : Solver.TT) : IO (Option (Array Float) × Solver.TT) := do
  let pos := positionOf v w
  let mats := matadors v.contract.kind (w.hands[v.declarer] ∪ v.playedBy[v.declarer] ∪ w.skat)
  let mut tt := tt
  let mut row := #[]
  for m in moves do
    if ← stopped then return (none, tt)
    -- the first card bumps the table's generation, the others reuse its entries (as `evalWorld`)
    let x := Solver.outcome (pos.play m)
    let (o, tt') := if row.isEmpty then Solver.runReusing tt x else x.run tt
    tt := tt'
    row := row.push (outcomeScore v.contract mats o)
  return (some row, tt)

/--
PIMC (`Skat.AI.pimcChoose`) with the worlds solved within the time budget `s.budgetMs` of
the decision: one at a time until `s.stopMs` (`solveTimed`, with `s.anytime`), or in batches
of `s.batch` (`solveBatches`). All `cfg.worlds` worlds are drawn first, so the answer only
depends on `g` while the budget is not reached.
-/
def timedChoose (s : Settings) (cfg : PimcConfig) (v : PlayView) (g : Rng) : IO Card := do
  let legal := v.legalMoves
  if legal.size == 1 then return legal.min
  let done := v.tricks.foldl (fun acc t => acc ∪ CardSet.ofArray t.cards) ∅
  let moves := representatives v.rules legal (CardSet.full.diff done) (v.contract.kind == .null)
  if moves.size == 1 then return moves[0]!
  let start ← IO.monoMsNow
  let (worlds, _) := drawWorlds cfg v g
  let rows ← if s.anytime then
      let cards := (v.hand.size * 3) + v.trick.cards.size
      solveTimed worlds s.solvers start s.budgetMs s.stopMs (Solver.emptyTable cards)
        (fun stopped tt w => evalWorldUntil stopped v moves w tt)
        (late := fun ms => if s.verbose then
          IO.eprintln s!"[skat-ai] play: the last solve ended {ms} ms after the stop" else pure ())
    else solveBatches worlds s.batch cfg.tasks s.budgetMs (evalWorlds v moves)
  if rows.isEmpty then
    IO.eprintln s!"[skat-ai] play: no world solved (of {worlds.size}) in {(← IO.monoMsNow) - start} ms, answering with the lowest legal card"
    return legal.min
  let sign : Float := if v.seat == v.declarer then 1.0 else -1.0
  let avg := (Array.range moves.size).map fun i => sign * rows.foldl (· + ·[i]!) 0.0
  let mut best := 0
  for i in [1:moves.size] do
    if avg[i]! > avg[best]! then best := i
  if s.verbose then
    IO.eprintln s!"[skat-ai] play: {rows.size} of {worlds.size} worlds in {(← IO.monoMsNow) - start} ms"
  return moves[best]!

/-- Reweight the trials of an option so that its win rate is the calibrated one. -/
def calibrateOption (cal : Calibration) (o : OptionEval) : OptionEval :=
  let p := min (1.0 - 1.0e-6) (max 1.0e-6 o.winRate)
  let q := cal.apply o.contract.kind o.contract.hand p
  { o with trials := o.trials.map fun t =>
      let won := t.outcome == .won || t.outcome == .wonSchneider
      { t with weight := t.weight * (if won then q / p else (1.0 - q) / (1.0 - p)) } }

/--
The options after picking up the skat (`Skat.AI.evaluateSkat`): the promising game kinds
with their best discards, played out by the solver in `cfg.samples` deals (weighted by the
auction model if there is one), solved in batches within the time budget.
-/
def timedSkat (s : Settings) (cfg : BidConfig) (v : AuctionView) (twelve : CardSet) (g : Rng) :
    IO (Array OptionEval) := do
  let start ← IO.monoMsNow
  let kinds := promisingKinds twelve cfg.kinds
  let combos := kinds.flatMap fun kind => (bestDiscards kind twelve cfg.discards).map (kind, ·)
  let (deals, _) := drawDeals cfg v.seat twelve (some v) true g
  let rows ← solveBatches deals s.tasks s.tasks s.budgetMs fun part =>
    (part.foldl (init := (#[], Solver.emptyTable 30)) fun (acc, tt) (hands, _) => Id.run do
      let mut row := #[]
      let mut tt := tt
      for (kind, d) in combos do
        let (a, tt') := trial { kind } v.seat (hands.set v.seat (twelve.diff d)) d twelve tt
        tt := tt'
        row := row.push a
      return (acc.push row, tt)).1
  if s.verbose then
    IO.eprintln s!"[skat-ai] skat: {rows.size} of {deals.size} deals in {(← IO.monoMsNow) - start} ms"
  return (Array.range combos.size).map fun i =>
    let (kind, d) := combos[i]!
    let o : OptionEval := { contract := { kind }, discard := d, trials := rows.map (·[i]!) }
    if s.calibrateSkat then calibrateOption s.calibration o else o

/--
The options of a hand in the auction without the value network (`Skat.AI.evaluateHand`): the
hand is evaluated on `s.tasks` sampled deals at a time, and the trials of the batches are
merged, until `cfg.samples` deals or the time budget is reached.
-/
def timedHand (s : Settings) (cfg : BidConfig) (v : AuctionView) (g : Rng) :
    IO (Array OptionEval) := do
  let start ← IO.monoMsNow
  let per := max 1 s.tasks
  let mut options : Array OptionEval := #[]
  let mut g := g
  let mut n := 0
  let mut last := 0
  while n < cfg.samples do
    let elapsed := (← IO.monoMsNow) - start
    if n > 0 && elapsed + last > s.budgetMs then break
    let (gb, g') := g.split
    g := g'
    let k := min per (cfg.samples - n)
    let (opts, _) := evaluateHand { cfg with samples := k } v.seat v.hand gb (some v)
    for o in opts do
      options := match options.findIdx? (·.contract == o.contract) with
        | some i => options.modify i fun p => { p with trials := p.trials ++ o.trials }
        | none => options.push o
    n := n + k
    last := (← IO.monoMsNow) - start - elapsed
  if s.verbose then
    IO.eprintln s!"[skat-ai] hand: {n} of {cfg.samples} deals in {(← IO.monoMsNow) - start} ms"
  return options

/--
Run `main`; if it has no answer after `ms` milliseconds, answer with `fallback` (the
computation of `main` cannot be stopped and finishes in the background).
-/
def withDeadline {α : Type} (ms : Nat) (what : String) (verbose : Bool) (main : IO α)
    (fallback : IO α) : IO α := do
  let start ← IO.monoMsNow
  let t ← IO.asTask main (prio := .dedicated)
  while !(← IO.hasFinished t) && (← IO.monoMsNow) - start < ms do
    IO.sleep 2
  if ← IO.hasFinished t then
    if verbose then IO.eprintln s!"[skat-ai] {what}: {(← IO.monoMsNow) - start} ms"
    IO.ofExcept t.get
  else
    IO.eprintln s!"[skat-ai] {what}: no answer after {ms} ms, answering by rule of thumb"
    fallback

private structure DealState where
  /-- The evaluation of the hand in the auction (without the value network), once per deal. -/
  hand : Option (Task (Except IO.Error (Array OptionEval))) := none
  /-- The contract chosen with the hand game or the discard, and its predicted win rate. -/
  choice : Option (Contract × Float) := none

/--
The agent of a seat at a table with the seed of the table's `start`: the engine player of
`Skat.AI.engineAgent`, with the evaluations under the time budget and every decision under
the deadline.
-/
def agent (s : Settings) (nets : Option Networks) (seed : Nat) : IO Agent := do
  let cfg := engineConfig s nets
  let rng ← IO.mkRef (Rng.ofSeed seed)
  let fresh : IO Rng := rng.modifyGet fun g => g.split
  let st ← IO.mkRef ({} : DealState)
  let rough ← simpleAgent "skat-ai (rule of thumb)" .firstLegal seed
  let guard {α : Type} (what : String) (main fallback : IO α) : IO α :=
    withDeadline s.deadlineMs what s.verbose main fallback
  let options (v : AuctionView) (over : Bool) : IO (Array OptionEval) := do
    if let some m := cfg.bid.value then return valueOptions m v over
    -- evaluated once per deal; a decision after a missed deadline waits for the same task
    let t ← match (← st.get).hand with
      | some t => pure t
      | none =>
        let t ← IO.asTask (timedHand s cfg.bid v (← fresh)) (prio := .dedicated)
        st.modify ({ · with hand := some t })
        pure t
    IO.ofExcept (← IO.wait t)
  -- the bidding of `SkatAi.Bidding`: calibrated hand games and the pickup over sampled skats
  let skatView := if s.skatView then nets.map fun n => (rawNet n.value, n.auction) else none
  let viewed (raw : Network) (auction : Network) (v : AuctionView) (over : Bool) :
      Array OptionEval × Pickup :=
    (handOptions raw s.calibration v over s.nullGates,
     pickupOf raw (some auction) s.calibration v s.skats s.skatKinds s.skatDiscards 0.5 s.nullGates)
  let willBid (v : AuctionView) (value : Nat) : IO Bool := do
    if let some (raw, auction) := skatView then
      let (hands, pickup) := viewed raw auction v false
      return value ≤ maxBidWith hands pickup s.margins
    return value ≤ maxBid cfg.bid (← options v false)
  return {
    name := "skat-ai"
    newDeal := fun _ _ => st.set {}
    bid := fun v value => guard "bid"
      (do return if ← willBid v value then some value else none) (rough.bid v value)
    hold := fun v value => guard "hold" (willBid v value) (rough.hold v value)
    playHand := fun v bid => do
      let main := do
        if let some (raw, auction) := skatView then
          let (hands, pickup) := viewed raw auction v true
          if s.verbose then
            IO.eprintln s!"[skat-ai] hand game at {bid}: pickup {pickup.ev bid}, {(hands.map fun o =>
              s!"{repr o.contract.kind} {if o.contract.schneiderAnnounced || o.contract.ouvert then "+" else ""}{(o.ev bid).round}").toList}"
          return match bestHand hands bid with
            | some (o, e) => if e > pickup.ev bid then (true, some (o.contract, o.winRate)) else (false, none)
            | none => (false, none)
        match bestOption (← options v true) bid with
        | some o => return if o.contract.hand then (true, some (o.contract, o.winRate)) else (false, none)
        | none => return (false, none)
      -- only an answer in time sets the contract (a late one finishes in the background)
      let (hand, c) ← guard "hand game" main (return (← rough.playHand v bid, none))
      st.modify ({ · with choice := c })
      return hand
    discard := fun v twelve bid => do
      let g ← fresh
      let main := do
        let opts ← match skatView, s.skatNet with
          | some (raw, _), true =>
            pure (skatOptions raw s.calibration { v with hand := twelve } ∅ 6 s.netDiscards s.nullGates)
          | _, _ => timedSkat s { cfg.bid with samples := s.samples } v twelve g
        let bonus (o : OptionEval) : Float :=
          if o.contract.kind == .null then 0.0 else s.discardBonus * o.discard.points.toFloat
        -- like `bestOption`, only the options that are admissible (`bestOption` of one option)
        let best := (opts.filter fun o => (bestOption #[o] bid).isSome).foldl (init := (none : Option OptionEval)) fun b o =>
          match b with
          | some x => if o.ev bid + bonus o > x.ev bid + bonus x then some o else b
          | none => some o
        match if s.discardBonus == 0.0 then bestOption opts bid else best with
        | some o => return (o.discard, some (o.contract, o.winRate))
        | none => return (← rough.discard v twelve bid, none)
      let (d, c) ← guard "discard" main (return (← rough.discard v twelve bid, none))
      st.modify ({ · with choice := c })
      return d
    declare := fun v bid handGame => do
      match (← st.get).choice with
      | some (c, q) =>
        -- the data for fitting the calibration to skat-ai's own play (`scripts/calibration.py`)
        if s.verbose then
          let kind := match c.kind with | .null => "null" | .grand => "grand" | .suit _ => "suit"
          let p := s.calibration.invert c.kind c.hand q
          IO.eprintln s!"[skat-ai] declare {kind} hand {c.hand} announced {c.schneiderAnnounced || c.ouvert} bid {bid}: win rate {q}, open-hand {p}"
        return { c with hand := handGame }
      | none => return { kind := heuristicKind v.hand bid handGame, hand := handGame }
    play := fun v => do
      let g ← fresh
      guard "play" (timedChoose s cfg.pimc v g) (rough.play v) }

end SkatAi
