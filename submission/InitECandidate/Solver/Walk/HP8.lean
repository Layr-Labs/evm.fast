import InitECandidate.Solver.Walk.HP7
import InitECandidate.Solver.Walk.HD8

/-! RLP / trie-lookup replay chunk 8: the table step over these functions maps `hd7` to `hd8`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames8 : List String :=
  ["account_exists", "account_exists_and_is_empty", "cache_get_root", "tx_fixed_bytes", "tx_list_item", "decode_access_list", "tx_scalar_item", "tx_scalar_u256", "tx_scalar_word", "decode_authorizations", "decode_blob_hashes", "tx_bytes_item", "tx_to_item", "decode_transaction_rlp", "decode_transaction", "ext_code_of", "get_pre_tx_account", "idx_start_account", "set_code", "create_finish"]

theorem hp8 : (ThirdNamedCostReplay.entries hnames8).foldl InitECandidate.Solver.Tight.mstep hd7 = hd8 := by
  decide_cbv

theorem hd8_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd8 := by
  rw [← hp8]
  exact InitECandidate.Solver.Tight.replay_sound hnames8 hd7_sound

end InitECandidate.Solver.Walk.HChunk
