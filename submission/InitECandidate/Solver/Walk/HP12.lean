import InitECandidate.Solver.Walk.HP11
import InitECandidate.Solver.Walk.HD12

/-! Replay chunk 12: the table step over these functions maps `hd11` to `hd12`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames12 : List String :=
  ["get_pre_tx_account", "idx_start_account", "set_code", "create_finish", "increment_nonce", "get_pre_state_account", "is_account_alive", "prepare_dispatch", "validate_authorization_checks", "set_delegation", "depth0_prepare", "move_ether", "frame_prologue", "frame_start", "op_balance", "calculate_delegation_cost", "start_child", "generic_call", "op_call"]

theorem hp12 : (ThirdNamedCostReplay.entries hnames12).foldl InitECandidate.Solver.Tight.mstep hd11 = hd12 := by
  decide_cbv

theorem hd12_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd12 := by
  rw [← hp12]
  exact InitECandidate.Solver.Tight.replay_sound hnames12 hd11_sound

end InitECandidate.Solver.Walk.HChunk
