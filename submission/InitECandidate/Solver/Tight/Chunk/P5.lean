import InitECandidate.Solver.Tight.Chunk.P4
import InitECandidate.Solver.Tight.Chunk.D4
import InitECandidate.Solver.Tight.Chunk.D5

/-! Replay chunk 5: the accepted table step over these functions maps table `d4` to `d5`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names5 : List String :=
  ["mpt_set", "build_mpt_indexed", "sha256", "compute_requests_hash", "cache_get_root", "encode_account", "htab_copy", "decode_witness_to_mpt", "mpt_from_witness", "compute_state_root", "tx_fixed_bytes", "tx_list_item", "decode_access_list", "tx_scalar_item", "tx_scalar_u256", "tx_scalar_word", "decode_authorizations", "decode_blob_hashes", "tx_bytes_item"]

theorem p5 : (ThirdNamedCostReplay.entries names5).foldl InitECandidate.Solver.Tight.mstep d4 = d5 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
