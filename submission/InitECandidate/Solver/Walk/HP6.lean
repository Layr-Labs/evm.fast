import InitECandidate.Solver.Walk.HP5
import InitECandidate.Solver.Walk.HD6

/-! htab replay chunk 6: the table step over these functions maps `hd5` to `hd6`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames6 : List String :=
  ["warm_storage_key", "set_storage", "op_staticcall", "get_transient_storage", "op_tload", "set_transient_storage", "op_tstore", "check_transaction", "clear_account_preserving_balance", "create_ether", "set_account_balance", "validate_block_access_list_gas_limit", "nodedb_build"]

theorem hp6 : (ThirdNamedCostReplay.entries hnames6).foldl InitECandidate.Solver.Tight.mstep hd5 = hd6 := by
  decide_cbv

theorem hd6_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd6 := by
  rw [← hp6]
  exact InitECandidate.Solver.Tight.replay_sound hnames6 hd5_sound

end InitECandidate.Solver.Walk.HChunk
