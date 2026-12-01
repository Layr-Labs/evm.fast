import InitECandidate.Solver.Walk.HBase
import InitECandidate.Solver.Walk.HD1

/-! htab replay chunk 1: the table step over these functions maps `hd0` to `hd1`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames1 : List String :=
  ["htab_get", "nodedb_lookup", "_resolve_step", "htab_has", "is_warm_address", "access_gas_cost", "record_pre_state_read", "account_has_storage", "get_pre_state_account_optional", "get_account_optional", "get_account", "account_deployable", "account_exists", "account_exists_and_is_empty", "bal_ensure_account"]

theorem hp1 : (ThirdNamedCostReplay.entries hnames1).foldl InitECandidate.Solver.Tight.mstep hd0 = hd1 := by
  decide_cbv

theorem hd1_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd1 := by
  rw [← hp1]
  exact InitECandidate.Solver.Tight.replay_sound hnames1 hd0_sound

end InitECandidate.Solver.Walk.HChunk
