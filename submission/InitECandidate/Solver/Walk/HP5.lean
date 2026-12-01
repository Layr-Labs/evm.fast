import InitECandidate.Solver.Walk.HP4
import InitECandidate.Solver.Walk.HD5

/-! htab replay chunk 5: the table step over these functions maps `hd4` to `hd5`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames5 : List String :=
  ["calculate_delegation_cost", "start_child", "generic_call", "op_call", "op_callcode", "generic_create", "op_create", "op_create2", "op_delegatecall", "op_extcodecopy", "op_extcodehash", "op_extcodesize", "op_selfbalance", "op_selfdestruct", "is_warm_storage_key"]

theorem hp5 : (ThirdNamedCostReplay.entries hnames5).foldl InitECandidate.Solver.Tight.mstep hd4 = hd5 := by
  decide_cbv

theorem hd5_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd5 := by
  rw [← hp5]
  exact InitECandidate.Solver.Tight.replay_sound hnames5 hd4_sound

end InitECandidate.Solver.Walk.HChunk
