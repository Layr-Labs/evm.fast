import InitECandidate.Solver.Tight.Chunk.P5
import InitECandidate.Solver.Tight.Chunk.D5
import InitECandidate.Solver.Tight.Chunk.D6

/-! Replay chunk 6: the accepted table step over these functions maps table `d5` to `d6`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names6 : List String :=
  ["tx_to_item", "decode_transaction_rlp", "decode_transaction", "logs_bloom", "extract_deposit_data", "sk_make", "ws_get_code", "get_code", "ext_code_of", "htab_union_into", "merge_tx_into_block", "bal_list_remove_idx", "bal_remove_change", "get_pre_tx_account", "idx_start_account", "stor_lookup", "ws_storage_trie", "ws_get_storage", "get_pre_tx_storage"]

theorem p6 : (ThirdNamedCostReplay.entries names6).foldl InitECandidate.Solver.Tight.mstep d5 = d6 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
