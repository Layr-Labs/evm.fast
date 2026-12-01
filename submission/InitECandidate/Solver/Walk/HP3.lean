import InitECandidate.Solver.Walk.HP2
import InitECandidate.Solver.Walk.HD3

/-! htab replay chunk 3: the table step over these functions maps `hd2` to `hd3`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames3 : List String :=
  ["get_pre_tx_account", "idx_start_account", "stor_lookup", "htab_del", "remove_storage_write", "jset", "jdel", "destroy_storage", "set_account", "destroy_account", "modify_state_commit", "set_code", "create_finish", "increment_nonce", "mark_account_created"]

theorem hp3 : (ThirdNamedCostReplay.entries hnames3).foldl InitECandidate.Solver.Tight.mstep hd2 = hd3 := by
  decide_cbv

theorem hd3_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd3 := by
  rw [← hp3]
  exact InitECandidate.Solver.Tight.replay_sound hnames3 hd2_sound

end InitECandidate.Solver.Walk.HChunk
