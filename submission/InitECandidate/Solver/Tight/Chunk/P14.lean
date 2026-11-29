import InitECandidate.Solver.Tight.Chunk.P13
import InitECandidate.Solver.Tight.Chunk.D13
import InitECandidate.Solver.Tight.Chunk.D14

/-! Replay chunk 14: the accepted table step over these functions maps table `d13` to `d14`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names14 : List String :=
  ["frame_start", "incorporate_child_on_success", "htab_truncate", "rollback_child_access", "set_retdata", "stack_push", "state_restore", "finish_child", "frame_epilogue", "op_add", "op_addmod", "op_address", "op_and", "warm_after_charge", "op_balance", "op_basefee", "op_blobbasefee", "op_blobhash", "op_blockhash"]

theorem p14 : (ThirdNamedCostReplay.entries names14).foldl InitECandidate.Solver.Tight.mstep d13 = d14 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
