import InitECandidate.Solver.Tight.Chunk.P14
import InitECandidate.Solver.Tight.Chunk.D14
import InitECandidate.Solver.Tight.Chunk.D15

/-! Replay chunk 15: the accepted table step over these functions maps table `d14` to `d15`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names15 : List String :=
  ["stack_push_word", "op_byte", "calculate_delegation_cost", "extend_memory", "msg_new_scratch", "child_message", "start_child", "generic_call", "op_call", "op_callcode", "copy_from_buffer", "op_calldatacopy", "op_calldataload", "op_calldatasize", "op_caller", "op_callvalue", "op_chainid", "op_clz", "op_codecopy"]

theorem p15 : (ThirdNamedCostReplay.entries names15).foldl InitECandidate.Solver.Tight.mstep d14 = d15 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
