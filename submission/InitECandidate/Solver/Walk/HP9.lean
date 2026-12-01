import InitECandidate.Solver.Walk.HP8
import InitECandidate.Solver.Walk.HD9

/-! RLP / trie-lookup replay chunk 9: the table step over these functions maps `hd8` to `hd9`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames9 : List String :=
  ["increment_nonce", "get_pre_state_account", "is_account_alive", "prepare_dispatch", "validate_authorization_checks", "set_delegation", "depth0_prepare", "move_ether", "frame_prologue", "frame_start", "op_balance", "calculate_delegation_cost", "start_child", "generic_call", "op_call", "op_callcode", "generic_create", "op_create", "op_create2"]

theorem hp9 : (ThirdNamedCostReplay.entries hnames9).foldl InitECandidate.Solver.Tight.mstep hd8 = hd9 := by
  decide_cbv

theorem hd9_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd9 := by
  rw [← hp9]
  exact InitECandidate.Solver.Tight.replay_sound hnames9 hd8_sound

end InitECandidate.Solver.Walk.HChunk
