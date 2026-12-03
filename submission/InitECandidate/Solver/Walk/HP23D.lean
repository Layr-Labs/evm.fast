import InitECandidate.Solver.Walk.HP23C
import InitECandidate.Solver.Walk.HD23D
import InitECandidate.Solver.Addr35.StepX

/-! Replay chunk 23D with `AddrX.stepX` over `hd23C`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames23D : List String :=
  ["mark_account_created", "compute_jumpdests", "get_pre_state_account", "is_account_alive", "warm_address", "prepare_dispatch", "recover_authority", "validate_authorization_checks", "set_delegation", "depth0_prepare", "frame_new", "frame_open", "log_append", "emit_transfer_log", "move_ether", "bn254_g1_to_bytes", "fe_set_one", "fe_set_zero", "ecp_set_inf", "bn254_parse_g1", "fq12_mul", "fe_mul", "fq12_sqr", "fe_sqr", "ecp_double", "fe_eq", "ecp_add", "bn254_g1_add", "buffer_read", "pre_alt_bn128_add", "ecp_mul", "bn254_g1_mul", "pre_alt_bn128_mul", "ecp_linefunc", "bn254_miller_raw", "bn254_parse_g2", "fq12_cast", "fq12_inv", "fq12_pow_words", "fq12_twist", "bn254_pairing_check", "pre_alt_bn128_pairing_check", "blake2b_f", "pre_blake2f", "g1_copy", "g1_add", "bls_fp_encode64", "g1_encode", "bls_g1_add_exec", "pre_bls_g1_add", "g1_mul", "g1_subgroup_check", "bls_g1_msm_exec", "pre_bls_g1_msm"]

theorem hp23D : (ThirdNamedCostReplay.entries hnames23D).foldl InitECandidate.Solver.AddrX.stepX hd23C = hd23D := by
  decide_cbv

theorem hd23D_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd23D := by
  rw [← hp23D]
  exact InitECandidate.Solver.AddrX.replayX_sound hnames23D hd23C_sound

end InitECandidate.Solver.Walk.HChunk
