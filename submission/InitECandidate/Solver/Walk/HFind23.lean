import InitECandidate.Solver.Walk.HP23I

/-!
# Lookups in the strided-copy / residue-class walk table

`hFind23_cost`: an entry of `HChunk.hd23I` is a callee cost. `hd23I` is `hd22` with
* `memcpy`, `memzero`, `memeq ≤ ⌈L/32⌉ + 2⌈L/8⌉ + 7` (`Copy/Stride`, `Copy/Tail`, `Copy/Memeq`: strided word loops,
  byte tail after the 8-byte loop),
* `htab_find_leaf ≤ 2^35 + 33` (`Walk/WalkS2`: node offsets share their residue mod 32),
* `htab_set ≤ 4.9e11` (`Walk/HtabSet3`: returning branches as alternatives),
replayed through their 433 transitive callers (`HP23A … HP23I`).
-/

set_option autoImplicit false

namespace InitECandidate.Solver.Walk
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

def hFind23 (f : MlS) : Option Nat := HChunk.hd23I.1.lookup f

theorem hFind23_cost {σ : Type} {f : MlS} {B : Nat} (h : hFind23 f = some B) : CalleeCost σ guestCtx f B :=
  calleeCost_of_tbl (HChunk.hd23I_sound (σ := σ)).1 h

end InitECandidate.Solver.Walk
