import InitECandidate.Solver.Walk.HP16
import InitECandidate.Solver.Walk.HD17

/-! Replay chunk 17: the table step over these functions maps `hd16` to `hd17`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames17 : List String :=
  ["op_extcodehash", "op_extcodesize", "op_selfbalance", "op_selfdestruct", "set_storage", "op_staticcall", "check_transaction", "clear_account_preserving_balance", "create_ether", "set_account_balance", "is_valid_versioned_hashes", "hdr_bytes_field", "hdr_raw_field", "hdr_uint_field", "hdr_u256_field", "hdr_word_field", "decode_header", "validate_headers"]

theorem hp17 : (ThirdNamedCostReplay.entries hnames17).foldl InitECandidate.Solver.Tight.mstep hd16 = hd17 := by
  decide_cbv

theorem hd17_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd17 := by
  rw [← hp17]
  exact InitECandidate.Solver.Tight.replay_sound hnames17 hd16_sound

end InitECandidate.Solver.Walk.HChunk
