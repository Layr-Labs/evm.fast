import InitECandidate.Solver.Walk.HP21
import InitECandidate.Solver.Walk.HD22
import InitECandidate.Solver.Addr35.StepX

/-! Replay chunk 22 with `AddrX.stepX` (`costAX`: strided-address loops found through expressions and declaration
prefixes, downward byte stores, shift loops): the table step over these functions maps `hd21` to `hd22`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames22 : List String :=
  ["bn_to_be", "be_top_bit", "modexp", "pre_modexp", "bn254_parse_g2", "bn254_parse_g1", "bn254_pairing_check", "pre_alt_bn128_pairing_check", "bn254_g1_mul", "pre_alt_bn128_mul", "bn254_g1_add", "pre_alt_bn128_add", "pre_ecrecover", "run_precompile", "frame_prologue", "frame_start", "frame_open", "start_child", "generic_call", "op_staticcall", "generic_create", "op_create2", "op_delegatecall", "op_callcode", "op_call", "compute_contract_address", "op_create", "depth0_prepare", "add_to_bloom", "logs_bloom", "rlp_finish_list", "encode_logs", "encode_receipt", "withdrawal_rlp_len", "encode_withdrawal_rlp", "block_rlp_length", "is_valid_versioned_hashes"]

theorem hp22 : (ThirdNamedCostReplay.entries hnames22).foldl InitECandidate.Solver.AddrX.stepX hd21 = hd22 := by
  decide_cbv

theorem hd22_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd22 := by
  rw [← hp22]
  exact InitECandidate.Solver.AddrX.replayX_sound hnames22 hd21_sound

end InitECandidate.Solver.Walk.HChunk
