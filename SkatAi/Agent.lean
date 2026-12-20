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
  hidden cards (`Skat.AI.jointWorlds`).

Without the three weights files the agent plays the engine's configuration
without networks: sampled bidding evaluation and PIMC with the hand-written
inference.

Every decision runs against a deadline below the harness's limit (10 s per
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
  let engine ← engineAgent "skat-ai" { engineConfig s nets with verbose := false } seed
  let rough ← simpleAgent "skat-ai (rule of thumb)" .firstLegal seed
  let guard {α : Type} (what : String) (main fallback : IO α) : IO α :=
    withDeadline s.deadlineMs what s.verbose main fallback
  return { engine with
    bid := fun v m => guard "bid" (engine.bid v m) (rough.bid v m)
    hold := fun v m => guard "hold" (engine.hold v m) (rough.hold v m)
    playHand := fun v b => guard "hand game" (engine.playHand v b) (rough.playHand v b)
    discard := fun v t b => guard "discard" (engine.discard v t b) (rough.discard v t b)
    declare := fun v b h => guard "declare" (engine.declare v b h) (rough.declare v b h)
    play := fun v => guard "play" (engine.play v) (rough.play v) }

end SkatAi
