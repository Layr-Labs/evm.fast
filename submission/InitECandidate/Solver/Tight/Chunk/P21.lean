import InitECandidate.Solver.Tight.Chunk.P20
import InitECandidate.Solver.Tight.Chunk.D20
import InitECandidate.Solver.Tight.Chunk.D21

/-! Replay chunk 21: the accepted table step over these functions maps table `d20` to `d21`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names21 : List String :=
  ["signing_hash_155", "signing_hash_1559", "signing_hash_2930", "signing_hash_4844", "signing_hash_7702", "signing_hash_pre155", "signature_recovery_parameters", "recover_transaction_public_key", "sender_address_from_public_key", "recover_sender_with_chain_id", "set_account_balance", "calculate_intrinsic_cost", "validate_transaction", "process_transaction", "process_withdrawals", "validate_block_access_list_gas_limit", "execute_block", "encode_header", "header_hash"]

theorem p21 : (ThirdNamedCostReplay.entries names21).foldl InitECandidate.Solver.Tight.mstep d20 = d21 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
