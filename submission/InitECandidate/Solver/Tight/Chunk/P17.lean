import InitECandidate.Solver.Tight.Chunk.P16
import InitECandidate.Solver.Tight.Chunk.D16
import InitECandidate.Solver.Tight.Chunk.D17

/-! Replay chunk 17: the accepted table step over these functions maps table `d16` to `d17`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names17 : List String :=
  ["op_gasprice", "op_gt", "op_iszero", "op_keccak", "op_log", "op_lt", "op_mcopy", "charge_with_memory", "op_mload", "op_mod", "op_msize", "op_mstore", "op_mstore8", "op_mul", "op_mulmod", "op_not", "op_number", "op_or", "op_origin"]

theorem p17 : (ThirdNamedCostReplay.entries names17).foldl InitECandidate.Solver.Tight.mstep d16 = d17 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
