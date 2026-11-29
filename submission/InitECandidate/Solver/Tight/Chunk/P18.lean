import InitECandidate.Solver.Tight.Chunk.P17
import InitECandidate.Solver.Tight.Chunk.D17
import InitECandidate.Solver.Tight.Chunk.D18

/-! Replay chunk 18: the accepted table step over these functions maps table `d17` to `d18`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names18 : List String :=
  ["op_pc", "op_prevrandao", "op_push", "op_return", "op_returndatacopy", "op_returndatasize", "op_revert", "op_sar", "op_sdiv", "op_selfbalance", "op_selfdestruct", "op_sgt", "op_shl", "op_shr", "op_signextend", "get_storage", "is_warm_storage_key", "warm_storage_key", "op_sload"]

theorem p18 : (ThirdNamedCostReplay.entries names18).foldl InitECandidate.Solver.Tight.mstep d17 = d18 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
