import InitECandidate.Solver.Walk.HP20
import InitECandidate.Solver.Walk.HD21
import InitECandidate.Solver.Addr35.StepX

/-! Replay chunk 21 with `AddrX.stepX` (`costAX`: strided-address loops found through expressions and declaration
prefixes, downward byte stores, shift loops): the table step over these functions maps `hd20` to `hd21`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames21 : List String :=
  ["recover_transaction_public_key", "recover_sender", "recover_sender_with_chain_id", "bal_sort_gt", "sort_elems", "sorted_keys32", "bal_encode_account", "build_block_access_list_rlp", "address_to_u256", "compute_jumpdests", "frame_new", "op_keccak", "op_mload", "op_push", "op_address", "op_origin", "op_caller", "op_calldataload", "op_extcodehash", "op_blobhash", "op_blockhash", "op_coinbase", "op_prevrandao", "recover_authority", "set_delegation", "prepare_dispatch", "p256_verify", "pre_p256verify", "bls_g2_msm_exec", "pre_bls_g2_msm", "bls_g1_msm_exec", "pre_bls_g1_msm", "kzg_neg_scalar", "kzg_verify", "kzg_point_evaluation_exec", "pre_kzg_point_evaluation"]

theorem hp21 : (ThirdNamedCostReplay.entries hnames21).foldl InitECandidate.Solver.AddrX.stepX hd20 = hd21 := by
  decide_cbv

theorem hd21_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd21 := by
  rw [← hp21]
  exact InitECandidate.Solver.AddrX.replayX_sound hnames21 hd20_sound

end InitECandidate.Solver.Walk.HChunk
