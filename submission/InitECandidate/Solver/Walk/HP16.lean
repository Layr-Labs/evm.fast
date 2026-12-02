import InitECandidate.Solver.Walk.HP15
import InitECandidate.Solver.Walk.HD16

/-! Replay chunk 16: the table step over these functions maps `hd15` to `hd16`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames16 : List String :=
  ["prepare_dispatch", "validate_authorization_checks", "set_delegation", "depth0_prepare", "move_ether", "frame_prologue", "frame_start", "op_balance", "calculate_delegation_cost", "start_child", "generic_call", "op_call", "op_callcode", "generic_create", "op_create", "op_create2", "op_delegatecall", "op_extcodecopy"]

theorem hp16 : (ThirdNamedCostReplay.entries hnames16).foldl InitECandidate.Solver.Tight.mstep hd15 = hd16 := by
  decide_cbv

theorem hd16_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd16 := by
  rw [← hp16]
  exact InitECandidate.Solver.Tight.replay_sound hnames16 hd15_sound

end InitECandidate.Solver.Walk.HChunk
