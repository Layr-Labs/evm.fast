import InitECandidate.Solver.Walk.HP9
import InitECandidate.Solver.Walk.HD10

/-! RLP / trie-lookup replay chunk 10: the table step over these functions maps `hd9` to `hd10`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames10 : List String :=
  ["op_delegatecall", "op_extcodecopy", "op_extcodehash", "op_extcodesize", "op_selfbalance", "op_selfdestruct", "set_storage", "op_staticcall", "check_transaction", "clear_account_preserving_balance", "create_ether", "set_account_balance", "is_valid_versioned_hashes", "hdr_bytes_field", "hdr_raw_field", "hdr_uint_field", "hdr_u256_field", "hdr_word_field", "decode_header", "validate_headers"]

theorem hp10 : (ThirdNamedCostReplay.entries hnames10).foldl InitECandidate.Solver.Tight.mstep hd9 = hd10 := by
  decide_cbv

theorem hd10_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd10 := by
  rw [← hp10]
  exact InitECandidate.Solver.Tight.replay_sound hnames10 hd9_sound

end InitECandidate.Solver.Walk.HChunk
