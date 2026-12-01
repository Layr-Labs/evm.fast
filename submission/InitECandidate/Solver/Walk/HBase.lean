import InitECandidate.Solver.Walk.HtabSet
import InitECandidate.Solver.Tight.Replay

/-!
# The tight table with the walk-bounded `htab_find_leaf` / `htab_set`

`hd0` is the tight table (`Tight.state = Chunk.d24`) with the proved prices `htab_find_leaf ≤ flP` and
`htab_set ≤ hsP` in front. The chunks `Walk/HP1 … HP6` replay the 88 transitive callers whose price changes
(callee-first order, minimum-keeping `Tight.mstep`) into the literal tables `Walk/HD1 … HD6`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

def hd0 : TblState :=
  overrideCost (overrideCost InitECandidate.Solver.Tight.Chunk.d24 (nm "htab_find_leaf") 1099511628321)
    (nm "htab_set") 4191888082558

theorem hd0_sound {σ : Type} : StateSound σ guestCtx hd0 :=
  overrideCost_sound (overrideCost_sound InitECandidate.Solver.Tight.state_sound
      ((by decide : InitECandidate.Solver.Walk.flP = 1099511628321) ▸ InitECandidate.Solver.Walk.fl_cost))
    ((by decide : InitECandidate.Solver.Walk.hsP = 4191888082558) ▸ InitECandidate.Solver.Walk.hs_cost)

end InitECandidate.Solver.Walk.HChunk
