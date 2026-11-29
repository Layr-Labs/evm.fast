import InitECandidate.Solver.Tight.Chunk.P21
import InitECandidate.Solver.Tight.Chunk.D21
import InitECandidate.Solver.Tight.Chunk.D22

/-! Replay chunk 22: the accepted table step over these functions maps table `d21` to `d22`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names22 : List String :=
  ["is_valid_versioned_hashes", "nodedb_build", "block_rlp_length", "encode_execution_requests", "encode_withdrawal_rlp", "payload_header", "state_init", "validate_header", "hdr_bytes_field", "hdr_raw_field", "hdr_uint_field", "hdr_u256_field", "hdr_word_field", "decode_header", "validate_headers", "run_attempt", "attempt_l1", "attempt_l2", "attempt_l3"]

theorem p22 : (ThirdNamedCostReplay.entries names22).foldl InitECandidate.Solver.Tight.mstep d21 = d22 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
