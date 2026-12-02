import InitECandidate.Solver.Walk.HP23D
import InitECandidate.Solver.Walk.HD23E
import InitECandidate.Solver.Addr35.StepX

/-! Replay chunk 23E with `AddrX.stepX` over `hd23D`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames23E : List String :=
  ["fp2_copy", "g2_copy", "g2_double", "fp2_set_zero", "g2_set_inf", "g2_add", "g2_decode", "g2_normalize", "g2_encode", "bls_g2_add_exec", "pre_bls_g2_add", "g2_mul", "g2_subgroup_check", "bls_g2_msm_exec", "pre_bls_g2_msm", "iso_horner_fp2", "iso_map_g2", "fp2_pow", "swu_sqrt_division_fp2", "swu_g2", "map_fp2_to_g2", "bls_map_fp2_to_g2_exec", "pre_bls_map_fp2_to_g2", "map_fp_to_g1", "bls_map_fp_to_g1_exec", "pre_bls_map_fp_to_g1", "fp6_copy", "fp12_conj", "fp12_copy", "fp6_mul_v", "fp12_mul", "fp6_set_one", "fp6_set_zero", "fp12_set_one", "fp12_pow_absx", "fp12_exp_x", "fp12_inv", "fp12_final_exp", "fp12_is_one", "pair_addition_step", "pair_doubling_step", "pair_ell", "pair_miller_loop", "pair_accumulate", "bls_pairing_exec", "pre_bls_pairing", "secp256k1_address_of_point", "secp256k1_ecrecover", "pre_ecrecover", "kzg_decompress_g1", "kzg_load_g1", "g2_neg", "kzg_verify", "kzg_point_evaluation_exec"]

theorem hp23E : (ThirdNamedCostReplay.entries hnames23E).foldl InitECandidate.Solver.AddrX.stepX hd23D = hd23E := by
  decide_cbv

theorem hd23E_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd23E := by
  rw [← hp23E]
  exact InitECandidate.Solver.AddrX.replayX_sound hnames23E hd23D_sound

end InitECandidate.Solver.Walk.HChunk
