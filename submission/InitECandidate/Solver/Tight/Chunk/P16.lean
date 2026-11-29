import InitECandidate.Solver.Tight.Chunk.P15
import InitECandidate.Solver.Tight.Chunk.D15
import InitECandidate.Solver.Tight.Chunk.D16

/-! Replay chunk 16: the accepted table step over these functions maps table `d15` to `d16`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names16 : List String :=
  ["op_codesize", "op_coinbase", "compute_contract_address", "generic_create", "op_create", "compute_create2_contract_address", "op_create2", "op_delegatecall", "op_div", "op_dup", "op_dupn", "stack_push_bool", "op_eq", "op_exp", "op_extcodecopy", "op_extcodehash", "op_extcodesize", "op_gas", "op_gaslimit"]

theorem p16 : (ThirdNamedCostReplay.entries names16).foldl InitECandidate.Solver.Tight.mstep d15 = d16 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
