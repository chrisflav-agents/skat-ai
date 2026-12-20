import Skat

/-!
# The skat-ai agent

The engine player of `Skat.AI.engineAgent` in its strongest configuration:

* Bidding, hand game and declaration from the learned value network
  (`Skat.AI.valueOptions`): the expected score of every contract at every bid.
* Skat: every promising game kind with its best discards played out in deals
  sampled by the open-hand solver, the deals weighted by the learned auction
  model (where the other cards are, given the auction).
* Card play: PIMC whose worlds are drawn from the learned joint model of the
  hidden cards (`Skat.AI.jointWorlds`), in batches until the number of worlds or
  the time budget of the decision is reached (`timedChoose`).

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
  /--
  Parallel tasks per decision. The worlds drawn from the joint model depend on it, so it is
  fixed rather than taken from the machine: the answers are deterministic for a seed.
  -/
  tasks : Nat := 4
  /-- Worlds drawn and solved at a time; after every batch the time budget is checked. -/
  batch : Nat := 8
  /--
  Milliseconds of a card decision after which no further batch of worlds is started (nor one
  that the last batch's time says would end after it); at least one batch is always solved.
  -/
  budgetMs : Nat := 4000
  /-- Milliseconds a decision may take before the rule of thumb answers instead. -/
  deadlineMs : Nat := 7000
  /-- Print every decision's evaluation and timing on stderr. -/
  verbose : Bool := false
deriving Repr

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
               tasks := s.tasks } }
  | none =>
    { pimc := { worlds := s.worlds, inference := true, tasks := s.tasks }
      bid := { samples := s.samples, tasks := s.tasks } }

/--
PIMC (`Skat.AI.pimcChoose`) with the worlds drawn and solved in batches of `s.batch`, until
`cfg.worlds` worlds are solved or the next batch would end after `s.budgetMs` milliseconds.
Batch `k` draws its worlds with its own generator, so the answer only depends on `g` while
the budget is not reached.
-/
def timedChoose (s : Settings) (cfg : PimcConfig) (v : PlayView) (g : Rng) : IO Card := do
  let legal := v.legalMoves
  if legal.size == 1 then return legal.min
  let done := v.tricks.foldl (fun acc t => acc ∪ CardSet.ofArray t.cards) ∅
  let moves := representatives v.rules legal (CardSet.full.diff done) (v.contract.kind == .null)
  if moves.size == 1 then return moves[0]!
  let start ← IO.monoMsNow
  let mut rows : Array (Array Float) := #[]
  let mut g := g
  let mut last := 0
  while rows.size < cfg.worlds do
    let elapsed := (← IO.monoMsNow) - start
    if !rows.isEmpty && elapsed + last > s.budgetMs then break
    let (gb, g') := g.split
    g := g'
    let n := min (max 1 s.batch) (cfg.worlds - rows.size)
    let (worlds, _) := drawWorlds { cfg with worlds := n } v gb
    if worlds.isEmpty then break
    let chunk := (worlds.size + cfg.tasks - 1) / max 1 cfg.tasks
    let tasks := (Array.range (max 1 cfg.tasks)).filterMap fun t =>
      let part := worlds.extract (t * chunk) ((t + 1) * chunk)
      if part.isEmpty then none else some (Task.spawn fun _ => evalWorlds v moves part)
    rows := rows ++ tasks.flatMap Task.get
    last := (← IO.monoMsNow) - start - elapsed
  if rows.isEmpty then return legal.min
  let sign : Float := if v.seat == v.declarer then 1.0 else -1.0
  let avg := (Array.range moves.size).map fun i => sign * rows.foldl (· + ·[i]!) 0.0
  let mut best := 0
  for i in [1:moves.size] do
    if avg[i]! > avg[best]! then best := i
  if s.verbose then
    IO.eprintln s!"[skat-ai] play: {rows.size} worlds in {(← IO.monoMsNow) - start} ms"
  return moves[best]!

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

/-- The agent of a seat at a table with the seed of the table's `start`. -/
def agent (s : Settings) (nets : Option Networks) (seed : Nat) : IO Agent := do
  let cfg := engineConfig s nets
  let engine ← engineAgent "skat-ai" cfg seed
  let rng ← IO.mkRef (Rng.ofSeed (seed + 1))
  let rough ← simpleAgent "skat-ai (rule of thumb)" .firstLegal seed
  let guard {α : Type} (what : String) (main fallback : IO α) : IO α :=
    withDeadline s.deadlineMs what s.verbose main fallback
  return { engine with
    bid := fun v m => guard "bid" (engine.bid v m) (rough.bid v m)
    hold := fun v m => guard "hold" (engine.hold v m) (rough.hold v m)
    playHand := fun v b => guard "hand game" (engine.playHand v b) (rough.playHand v b)
    discard := fun v t b => guard "discard" (engine.discard v t b) (rough.discard v t b)
    declare := fun v b h => guard "declare" (engine.declare v b h) (rough.declare v b h)
    play := fun v => do
      let g ← rng.modifyGet fun g => g.split
      guard "play" (timedChoose s cfg.pimc v g) (rough.play v) }

end SkatAi
