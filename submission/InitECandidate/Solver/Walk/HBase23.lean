import InitECandidate.Solver.Walk.HtabSet2
import InitECandidate.Solver.Walk.HP22
import InitECandidate.Solver.Copy.Memeq
import InitECandidate.Solver.Walk.FirstDiff

/-!
# `hd23a`: `hd22` with the strided `memcpy` / `memzero` / `memeq` (`Copy/Stride`, `Copy/Tail`, `Copy/Memeq`) and the
residue-class walk price of `htab_find_leaf` (`Walk/WalkS2`) and the once-charged bit search of
`htab_first_diff` (`Walk/FirstDiff`) in front
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.Walk.HChunk
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

def hd23a : TblState :=
  overrideCost (overrideCost (overrideCost (overrideCost (overrideCost hd22 (nm "memcpy") 9663676429) (nm "memzero") 9663676429)
    (nm "memeq") 9663676429) (nm "htab_find_leaf") 34359738401) (nm "htab_first_diff") 34359738386

theorem hd23a_sound {σ : Type} : StateSound σ guestCtx hd23a :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound hd22_sound
      (InitECandidate.Solver.CopyS.copyPriceT_eq ▸ InitECandidate.Solver.CopyS.memcpy_costT))
      (InitECandidate.Solver.CopyS.copyPriceT_eq ▸ InitECandidate.Solver.CopyS.memzero_costT))
      (InitECandidate.Solver.CopyS.copyPriceT_eq ▸ InitECandidate.Solver.CopyS.memeq_costT))
    ((by decide : InitECandidate.Solver.Walk.flP2 = 34359738401) ▸ InitECandidate.Solver.Walk.fl_cost2))
    (InitECandidate.Solver.Walk.fdP_eq ▸ InitECandidate.Solver.Walk.fd_cost)

end InitECandidate.Solver.Walk.HChunk
