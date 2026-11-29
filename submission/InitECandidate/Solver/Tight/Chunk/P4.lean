import InitECandidate.Solver.Tight.Chunk.P3
import InitECandidate.Solver.Tight.Chunk.D3
import InitECandidate.Solver.Tight.Chunk.D4

/-! Replay chunk 4: the accepted table step over these functions maps table `d3` to `d4`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names4 : List String :=
  ["lst_push", "lst_upsert_idx", "add_balance_change", "add_code_change", "add_nonce_change", "add_storage_read", "add_storage_write", "add_to_bloom", "add_touched_account", "htab_keys", "rlp_put_u256", "sort_elems", "sorted_keys32", "bal_encode_account", "build_block_access_list_rlp", "node_rlp", "node_hash", "mpt_root", "mpt_nibble_key"]

theorem p4 : (ThirdNamedCostReplay.entries names4).foldl InitECandidate.Solver.Tight.mstep d3 = d4 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
