import InitECandidate.Solver.Walk.HP3
import InitECandidate.Solver.Walk.HD4

/-! htab replay chunk 4: the table step over these functions maps `hd3` to `hd4`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames4 : List String :=
  ["get_pre_state_account", "is_account_alive", "warm_address", "prepare_dispatch", "validate_authorization_checks", "set_delegation", "depth0_prepare", "move_ether", "frame_prologue", "frame_start", "incorporate_child_on_success", "state_restore", "frame_epilogue", "warm_after_charge", "op_balance"]

theorem hp4 : (ThirdNamedCostReplay.entries hnames4).foldl InitECandidate.Solver.Tight.mstep hd3 = hd4 := by
  decide_cbv

theorem hd4_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd4 := by
  rw [← hp4]
  exact InitECandidate.Solver.Tight.replay_sound hnames4 hd3_sound

end InitECandidate.Solver.Walk.HChunk
