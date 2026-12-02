import InitECandidate.Solver.Walk.HP23G
import InitECandidate.Solver.Walk.HD23H
import InitECandidate.Solver.Addr35.StepX

/-! Replay chunk 23H with `AddrX.stepX` over `hd23G`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames23H : List String :=
  ["get_storage_original", "set_storage", "op_sstore", "op_staticcall", "op_sub", "op_timestamp", "get_transient_storage", "op_tload", "set_transient_storage", "op_tstore", "op_xor", "op_dispatch", "run_frames", "process_message", "process_create_message", "process_message_call", "te_new", "process_unchecked_system_transaction", "process_checked_system_transaction", "requests_append", "process_general_purpose_requests", "check_transaction", "clear_account_preserving_balance", "create_ether", "rlp_finish_list", "encode_logs", "encode_receipt", "tx_put_access_list", "tx_put_u256", "tx_put_authorizations", "tx_put_blob_hashes", "tx_put_to", "tx_encode_generic", "encode_transaction", "tx_signing_hash_mode", "signing_hash_155", "signing_hash_1559", "signing_hash_2930", "signing_hash_4844", "signing_hash_7702", "signing_hash_pre155", "signature_recovery_parameters", "recover_transaction_public_key", "sender_address_from_public_key", "recover_sender_with_chain_id", "set_account_balance", "calculate_intrinsic_cost", "validate_transaction", "process_transaction", "process_withdrawals", "validate_block_access_list_gas_limit", "execute_block", "encode_header", "header_hash"]

theorem hp23H : (ThirdNamedCostReplay.entries hnames23H).foldl InitECandidate.Solver.AddrX.stepX hd23G = hd23H := by
  decide_cbv

theorem hd23H_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd23H := by
  rw [← hp23H]
  exact InitECandidate.Solver.AddrX.replayX_sound hnames23H hd23G_sound

end InitECandidate.Solver.Walk.HChunk
