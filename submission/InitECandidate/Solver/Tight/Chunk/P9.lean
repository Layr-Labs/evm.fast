import InitECandidate.Solver.Tight.Chunk.P8
import InitECandidate.Solver.Tight.Chunk.D8
import InitECandidate.Solver.Tight.Chunk.D9

/-! Replay chunk 9: the accepted table step over these functions maps table `d8` to `d9`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names9 : List String :=
  ["fe_sqr", "ecp_double", "fe_eq", "ecp_add", "bn254_g1_add", "buffer_read", "pre_alt_bn128_add", "ecp_mul", "bn254_g1_mul", "pre_alt_bn128_mul", "ecp_linefunc", "bn254_miller_raw", "bn254_parse_g2", "fq12_cast", "fq12_inv", "fq12_pow_words", "fq12_twist", "bn254_pairing_check", "pre_alt_bn128_pairing_check"]

theorem p9 : (ThirdNamedCostReplay.entries names9).foldl InitECandidate.Solver.Tight.mstep d8 = d9 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
