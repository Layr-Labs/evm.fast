import InitECandidate.Solver.Tight.Chunk.P9
import InitECandidate.Solver.Tight.Chunk.D9
import InitECandidate.Solver.Tight.Chunk.D10

/-! Replay chunk 10: the accepted table step over these functions maps table `d9` to `d10`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names10 : List String :=
  ["blake2b_f", "pre_blake2f", "g1_copy", "g1_add", "bls_fp_encode64", "g1_encode", "bls_g1_add_exec", "pre_bls_g1_add", "g1_mul", "g1_subgroup_check", "bls_g1_msm_exec", "pre_bls_g1_msm", "fp2_copy", "g2_copy", "g2_double", "fp2_set_zero", "g2_set_inf", "g2_add", "g2_decode"]

theorem p10 : (ThirdNamedCostReplay.entries names10).foldl InitECandidate.Solver.Tight.mstep d9 = d10 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
