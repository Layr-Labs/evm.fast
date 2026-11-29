import InitECandidate.Solver.Tight.Chunk.D0
import InitECandidate.Solver.Tight.Chunk.D1

/-! Replay chunk 1: the accepted table step over these functions maps table `d0` to `d1`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names1 : List String :=
  ["nibbles_concat", "_collapse_branch", "node_new_branch", "_create_branch_from_two_leaves", "rlp_item_header", "_rlp_validate_items_body", "rlp_validate_items", "rlp_item_total", "rlp_list_count", "rlp_item", "rlp_decode_fully", "rlp_item_total_unchecked", "rlp_list_to_slices", "_decode_step", "htab_get", "nodedb_lookup", "_resolve_step", "_decode_witness_node_body", "_decode_witness_node_mpt"]

theorem p1 : (ThirdNamedCostReplay.entries names1).foldl InitECandidate.Solver.Tight.mstep d0 = d1 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
