import InitECandidate.Solver.Walk.HP23B
import InitECandidate.Solver.Walk.HD23C
import InitECandidate.Solver.Addr35.StepX

/-! Replay chunk 23C with `AddrX.stepX` over `hd23B`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames23C : List String :=
  ["rlp_put_u256", "sort_elems", "sorted_keys32", "bal_encode_account", "build_block_access_list_rlp", "node_rlp", "node_hash", "mpt_root", "mpt_nibble_key", "mpt_set", "build_mpt_indexed", "sha256", "compute_requests_hash", "cache_get_root", "encode_account", "htab_copy", "decode_witness_to_mpt", "mpt_from_witness", "compute_state_root", "decode_access_list", "decode_blob_hashes", "decode_transaction_rlp", "decode_transaction", "logs_bloom", "extract_deposit_data", "sk_make", "ws_get_code", "get_code", "ext_code_of", "htab_union_into", "merge_tx_into_block", "bal_list_remove_idx", "bal_remove_change", "get_pre_tx_account", "idx_start_account", "stor_lookup", "ws_storage_trie", "ws_get_storage", "get_pre_tx_storage", "idx_start_storage", "htab_del", "remove_storage_write", "update_builder_from_tx", "incorporate_tx_into_block", "msg_new", "jset", "jdel", "destroy_storage", "set_account", "destroy_account", "modify_state_commit", "set_code", "create_finish", "increment_nonce"]

theorem hp23C : (ThirdNamedCostReplay.entries hnames23C).foldl InitECandidate.Solver.AddrX.stepX hd23B = hd23C := by
  decide_cbv

theorem hd23C_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd23C := by
  rw [← hp23C]
  exact InitECandidate.Solver.AddrX.replayX_sound hnames23C hd23B_sound

end InitECandidate.Solver.Walk.HChunk
