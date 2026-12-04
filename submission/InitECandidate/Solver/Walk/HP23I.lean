import InitECandidate.Solver.Walk.HP23H
import InitECandidate.Solver.Walk.HD23I
import InitECandidate.Solver.Addr35.StepX

/-! Replay chunk 23I with `AddrX.stepX` over `hd23H`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames23I : List String :=
  ["is_valid_versioned_hashes", "nodedb_build", "block_rlp_length", "encode_execution_requests", "encode_withdrawal_rlp", "payload_header", "state_init", "validate_header", "validate_headers", "run_attempt", "attempt_l1", "attempt_l2", "attempt_l3", "attempt_l4", "attempt_l5", "attempt_l6", "attempt_l7", "bn254_pairing", "evm_init", "fork_init", "fp12_sqr", "get_transaction_hash", "header_init", "htab_copy_scratch", "merkleize", "pack_bytes", "htr_bytes_vector", "htr_u64_at", "htr_bdep", "htr_bexit", "mix_in_length", "htr_bytes_list", "htr_cons", "htr_deposit", "htr_list_roots", "merkleize_progressive", "htr_plist_chunks", "htr_pbytes", "htr_pcontainer", "htr_withdrawal", "htr_payload", "htr_wdreq", "htr_request_list", "htr_requests", "htr_new_payload_request", "mpt_init", "serialize_result", "verify_stateless_new_payload", "main", "mpt_get", "recover_sender"]

theorem hp23I : (ThirdNamedCostReplay.entries hnames23I).foldl InitECandidate.Solver.AddrX.stepX hd23H = hd23I := by
  decide_cbv

theorem hd23I_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd23I := by
  rw [← hp23I]
  exact InitECandidate.Solver.AddrX.replayX_sound hnames23I hd23H_sound

end InitECandidate.Solver.Walk.HChunk
