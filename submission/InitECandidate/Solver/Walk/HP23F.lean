import InitECandidate.Solver.Walk.HP23E
import InitECandidate.Solver.Walk.HD23F
import InitECandidate.Solver.Addr35.StepX

/-! Replay chunk 23F with `AddrX.stepX` over `hd23E`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames23F : List String :=
  ["pre_kzg_point_evaluation", "bn_mod", "modexp", "pre_modexp", "pre_p256verify", "ripemd160", "pre_ripemd160", "pre_sha256", "run_precompile", "frame_prologue", "frame_start", "incorporate_child_on_success", "htab_truncate", "rollback_child_access", "set_retdata", "stack_push", "state_restore", "finish_child", "frame_epilogue", "op_add", "op_addmod", "op_address", "op_and", "warm_after_charge", "op_balance", "op_basefee", "op_blobbasefee", "op_blobhash", "op_blockhash", "stack_push_word", "op_byte", "calculate_delegation_cost", "extend_memory", "msg_new_scratch", "child_message", "start_child", "generic_call", "op_call", "op_callcode", "copy_from_buffer", "op_calldatacopy", "op_calldataload", "op_calldatasize", "op_caller", "op_callvalue", "op_chainid", "op_clz", "op_codecopy", "op_codesize", "op_coinbase", "compute_contract_address", "generic_create", "op_create", "compute_create2_contract_address"]

theorem hp23F : (ThirdNamedCostReplay.entries hnames23F).foldl InitECandidate.Solver.AddrX.stepX hd23E = hd23F := by
  decide_cbv

theorem hd23F_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd23F := by
  rw [← hp23F]
  exact InitECandidate.Solver.AddrX.replayX_sound hnames23F hd23E_sound

end InitECandidate.Solver.Walk.HChunk
