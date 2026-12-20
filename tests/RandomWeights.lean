import Skat

/-!
Writes networks with random weights in the shapes of the trained ones (two hidden layers of
512 units) to `DIR/auction.bin`, `DIR/value.bin` and `DIR/joint.bin`. They play badly but
exercise the network path of skat-ai and take as long as the real networks.

    skat-ai-random-weights DIR
-/

open Skat

def pushU32 (b : ByteArray) (n : Nat) : ByteArray :=
  (List.range 4).foldl (fun b k => b.push ((n >>> (8 * k)) % 256).toUInt8) b

def pushF64 (b : ByteArray) (x : Float) : ByteArray :=
  let bits := x.toBits
  (List.range 8).foldl (fun b k => b.push ((bits >>> (8 * k).toUInt64) &&& 255).toUInt8) b

/-- A network with layers of the given sizes, weights uniform in ±1/√inputs. -/
def network (sizes : List Nat) (g : Rng) : ByteArray × Rng := Id.run do
  let mut b := ByteArray.empty
  let mut g := g
  for (n, m) in sizes.zip sizes.tail do
    let scale := 1.0 / Float.sqrt n.toFloat
    b := pushU32 (pushU32 b n) m
    for _ in [0:n * m] do
      let (u, g') := g.unit
      g := g'
      b := pushF64 b ((2.0 * u - 1.0) * scale)
    b := pushU32 (pushU32 b 1) m
    for _ in [0:m] do b := pushF64 b 0.0
  return (b, g)

def main (args : List String) : IO UInt32 := do
  let [dir] := args | IO.eprintln "usage: skat-ai-random-weights DIR"; return 2
  IO.FS.createDirAll dir
  let mut g := Rng.ofSeed 1
  for (name, sizes) in [("auction", [72, 512, 512, 96]), ("value", [72, 512, 512, 48]),
                        ("joint", [575, 512, 512, 96])] do
    let (b, g') := network sizes g
    g := g'
    IO.FS.writeBinFile (System.FilePath.mk dir / s!"{name}.bin") b
  return 0
