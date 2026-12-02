import InitECandidate.Solver.Walk.HP12
import InitECandidate.Solver.Walk.HD13

/-! Replay chunk 13: the table step over these functions maps `hd12` to `hd13`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames13 : List String :=
  ["op_callcode", "generic_create", "op_create", "op_create2", "op_delegatecall", "op_extcodecopy", "op_extcodehash", "op_extcodesize", "op_selfbalance", "op_selfdestruct", "set_storage", "op_staticcall", "check_transaction", "clear_account_preserving_balance", "create_ether", "set_account_balance", "is_valid_versioned_hashes", "decode_header", "validate_headers"]

theorem hp13 : (ThirdNamedCostReplay.entries hnames13).foldl InitECandidate.Solver.Tight.mstep hd12 = hd13 := by
  decide_cbv

theorem hd13_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd13 := by
  rw [← hp13]
  exact InitECandidate.Solver.Tight.replay_sound hnames13 hd12_sound

end InitECandidate.Solver.Walk.HChunk
