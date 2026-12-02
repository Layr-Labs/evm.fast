import InitECandidate.Solver.Walk.HP23F
import InitECandidate.Solver.Walk.HD23G
import InitECandidate.Solver.Addr35.StepX

/-! Replay chunk 23G with `AddrX.stepX` over `hd23F`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames23G : List String :=
  ["op_create2", "op_delegatecall", "op_div", "op_dup", "op_dupn", "stack_push_bool", "op_eq", "op_exp", "op_extcodecopy", "op_extcodehash", "op_extcodesize", "op_gas", "op_gaslimit", "op_gasprice", "op_gt", "op_iszero", "op_keccak", "op_log", "op_lt", "op_mcopy", "charge_with_memory", "op_mload", "op_mod", "op_msize", "op_mstore", "op_mstore8", "op_mul", "op_mulmod", "op_not", "op_number", "op_or", "op_origin", "op_pc", "op_prevrandao", "op_push", "op_return", "op_returndatacopy", "op_returndatasize", "op_revert", "op_sar", "op_sdiv", "op_selfbalance", "op_selfdestruct", "op_sgt", "op_shl", "op_shr", "op_signextend", "get_storage", "is_warm_storage_key", "warm_storage_key", "op_sload", "op_slotnum", "op_slt", "op_smod"]

theorem hp23G : (ThirdNamedCostReplay.entries hnames23G).foldl InitECandidate.Solver.AddrX.stepX hd23F = hd23G := by
  decide_cbv

theorem hd23G_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd23G := by
  rw [← hp23G]
  exact InitECandidate.Solver.AddrX.replayX_sound hnames23G hd23F_sound

end InitECandidate.Solver.Walk.HChunk
