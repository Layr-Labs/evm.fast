import InitECandidate.Solver.Tight.Chunk.P19
import InitECandidate.Solver.Tight.Chunk.D19
import InitECandidate.Solver.Tight.Chunk.D20

/-! Replay chunk 20: the accepted table step over these functions maps table `d19` to `d20`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names20 : List String :=
  ["te_new", "process_unchecked_system_transaction", "process_checked_system_transaction", "requests_append", "process_general_purpose_requests", "check_transaction", "clear_account_preserving_balance", "create_ether", "rlp_finish_list", "encode_logs", "encode_receipt", "tx_put_access_list", "tx_put_u256", "tx_put_authorizations", "tx_put_blob_hashes", "tx_put_to", "tx_encode_generic", "encode_transaction", "tx_signing_hash_mode"]

theorem p20 : (ThirdNamedCostReplay.entries names20).foldl InitECandidate.Solver.Tight.mstep d19 = d20 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
