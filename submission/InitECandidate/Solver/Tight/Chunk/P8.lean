import InitECandidate.Solver.Tight.Chunk.P7
import InitECandidate.Solver.Tight.Chunk.D7
import InitECandidate.Solver.Tight.Chunk.D8

/-! Replay chunk 8: the accepted table step over these functions maps table `d7` to `d8`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names8 : List String :=
  ["warm_address", "prepare_dispatch", "recover_authority", "validate_authorization_checks", "set_delegation", "depth0_prepare", "frame_new", "frame_open", "log_append", "emit_transfer_log", "move_ether", "bn254_g1_to_bytes", "fe_set_one", "fe_set_zero", "ecp_set_inf", "bn254_parse_g1", "fq12_mul", "fe_mul", "fq12_sqr"]

theorem p8 : (ThirdNamedCostReplay.entries names8).foldl InitECandidate.Solver.Tight.mstep d7 = d8 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
