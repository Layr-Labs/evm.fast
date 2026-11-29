import InitECandidate.Solver.Tight.Chunk.P1
import InitECandidate.Solver.Tight.Chunk.D1
import InitECandidate.Solver.Tight.Chunk.D2

/-! Replay chunk 2: the accepted table step over these functions maps table `d1` to `d2`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names2 : List String :=
  ["_decode_witness_node", "_delete_ext_finish", "_insert_into_leaf", "_mpt_delete_node_body", "_mpt_delete_node", "_split_extension", "_mpt_insert_node", "node_hash_cached", "node_write_ref", "rlp_encode_bytes", "_node_rlp_finish", "_node_rlp_fill", "htab_has", "is_warm_address", "access_gas_cost", "htab_grow", "htab_new_node", "htab_new_internal", "htab_new_leaf"]

theorem p2 : (ThirdNamedCostReplay.entries names2).foldl InitECandidate.Solver.Tight.mstep d1 = d2 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
