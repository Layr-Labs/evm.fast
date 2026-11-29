import InitECandidate.Solver.Tight.Chunk.P18
import InitECandidate.Solver.Tight.Chunk.D18
import InitECandidate.Solver.Tight.Chunk.D19

/-! Replay chunk 19: the accepted table step over these functions maps table `d18` to `d19`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names19 : List String :=
  ["op_slotnum", "op_slt", "op_smod", "get_storage_original", "set_storage", "op_sstore", "op_staticcall", "op_sub", "op_timestamp", "get_transient_storage", "op_tload", "set_transient_storage", "op_tstore", "op_xor", "op_dispatch", "run_frames", "process_message", "process_create_message", "process_message_call"]

theorem p19 : (ThirdNamedCostReplay.entries names19).foldl InitECandidate.Solver.Tight.mstep d18 = d19 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
