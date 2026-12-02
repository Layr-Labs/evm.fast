import InitECandidate.Solver.Walk.HBase23b
import InitECandidate.Solver.Walk.HD23B
import InitECandidate.Solver.Addr35.StepX

/-! Replay chunk 23B with `AddrX.stepX` over `hd23b`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames23B : List String :=
  ["nibbles_concat", "_collapse_branch", "node_new_branch", "_create_branch_from_two_leaves", "_decode_step", "htab_get", "nodedb_lookup", "_resolve_step", "_decode_witness_node_body", "_decode_witness_node_mpt", "_decode_witness_node", "_delete_ext_finish", "_insert_into_leaf", "_mpt_delete_node_body", "_mpt_delete_node", "_split_extension", "_mpt_insert_node", "keccak256", "node_hash_cached", "node_write_ref", "rlp_encode_bytes", "_node_rlp_finish", "_node_rlp_fill", "htab_has", "is_warm_address", "access_gas_cost", "record_pre_state_read", "decode_account_from_leaf", "trie_walk", "trie_lookup", "ws_account_leaf", "ws_get_account_optional", "ws_storage_root_of", "ws_account_has_storage", "account_has_storage", "get_pre_state_account_optional", "get_account_optional", "get_account", "account_deployable", "account_exists", "acct_is_empty", "account_exists_and_is_empty", "acct_copy", "bal_ensure_account", "lst_push", "lst_upsert_idx", "add_balance_change", "add_code_change", "add_nonce_change", "add_storage_read", "add_storage_write", "add_to_bloom", "add_touched_account", "htab_keys"]

theorem hp23B : (ThirdNamedCostReplay.entries hnames23B).foldl InitECandidate.Solver.AddrX.stepX hd23b = hd23B := by
  decide_cbv

theorem hd23B_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd23B := by
  rw [← hp23B]
  exact InitECandidate.Solver.AddrX.replayX_sound hnames23B hd23b_sound

end InitECandidate.Solver.Walk.HChunk
