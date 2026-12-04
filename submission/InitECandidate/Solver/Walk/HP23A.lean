import InitECandidate.Solver.Walk.HBase23
import InitECandidate.Solver.Walk.HD23A
import InitECandidate.Solver.Addr35.StepX

/-! Replay chunk 23A with `AddrX.stepX` over `hd23a`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames23A : List String :=
  ["htab_grow", "htab_new_node", "htab_new_internal", "htab_new_leaf"]

theorem hp23A : (ThirdNamedCostReplay.entries hnames23A).foldl InitECandidate.Solver.AddrX.stepX hd23a = hd23A := by
  decide_cbv

theorem hd23A_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd23A := by
  rw [← hp23A]
  exact InitECandidate.Solver.AddrX.replayX_sound hnames23A hd23a_sound

end InitECandidate.Solver.Walk.HChunk
