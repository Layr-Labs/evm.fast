import InitECandidate.Solver.Tight.Chunk.P11
import InitECandidate.Solver.Tight.Chunk.D11
import InitECandidate.Solver.Tight.Chunk.D12

/-! Replay chunk 12: the accepted table step over these functions maps table `d11` to `d12`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names12 : List String :=
  ["fp6_copy", "fp12_conj", "fp12_copy", "fp6_mul_v", "fp12_mul", "fp6_set_one", "fp6_set_zero", "fp12_set_one", "fp12_pow_absx", "fp12_exp_x", "fp12_inv", "fp12_final_exp", "fp12_is_one", "pair_addition_step", "pair_doubling_step", "pair_ell", "pair_miller_loop", "pair_accumulate", "bls_pairing_exec"]

theorem p12 : (ThirdNamedCostReplay.entries names12).foldl InitECandidate.Solver.Tight.mstep d11 = d12 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
