import InitECandidate.Solver.Tight.Chunk.P10
import InitECandidate.Solver.Tight.Chunk.D10
import InitECandidate.Solver.Tight.Chunk.D11

/-! Replay chunk 11: the accepted table step over these functions maps table `d10` to `d11`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names11 : List String :=
  ["g2_normalize", "g2_encode", "bls_g2_add_exec", "pre_bls_g2_add", "g2_mul", "g2_subgroup_check", "bls_g2_msm_exec", "pre_bls_g2_msm", "iso_horner_fp2", "iso_map_g2", "fp2_pow", "swu_sqrt_division_fp2", "swu_g2", "map_fp2_to_g2", "bls_map_fp2_to_g2_exec", "pre_bls_map_fp2_to_g2", "map_fp_to_g1", "bls_map_fp_to_g1_exec", "pre_bls_map_fp_to_g1"]

theorem p11 : (ThirdNamedCostReplay.entries names11).foldl InitECandidate.Solver.Tight.mstep d10 = d11 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
