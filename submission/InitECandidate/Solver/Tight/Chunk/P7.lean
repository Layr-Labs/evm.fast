import InitECandidate.Solver.Tight.Chunk.P6
import InitECandidate.Solver.Tight.Chunk.D6
import InitECandidate.Solver.Tight.Chunk.D7

/-! Replay chunk 7: the accepted table step over these functions maps table `d6` to `d7`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names7 : List String :=
  ["idx_start_storage", "htab_del", "remove_storage_write", "update_builder_from_tx", "incorporate_tx_into_block", "msg_new", "jset", "jdel", "destroy_storage", "set_account", "destroy_account", "modify_state_commit", "set_code", "create_finish", "increment_nonce", "mark_account_created", "compute_jumpdests", "get_pre_state_account", "is_account_alive"]

theorem p7 : (ThirdNamedCostReplay.entries names7).foldl InitECandidate.Solver.Tight.mstep d6 = d7 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
