import InitECandidate.Solver.Walk.HP1
import InitECandidate.Solver.Walk.HD2

/-! htab replay chunk 2: the table step over these functions maps `hd1` to `hd2`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames2 : List String :=
  ["add_balance_change", "add_code_change", "add_nonce_change", "add_storage_read", "add_storage_write", "add_touched_account", "bal_encode_account", "build_block_access_list_rlp", "cache_get_root", "ws_get_code", "get_code", "ext_code_of", "htab_union_into", "merge_tx_into_block", "bal_remove_change"]

theorem hp2 : (ThirdNamedCostReplay.entries hnames2).foldl InitECandidate.Solver.Tight.mstep hd1 = hd2 := by
  decide_cbv

theorem hd2_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd2 := by
  rw [← hp2]
  exact InitECandidate.Solver.Tight.replay_sound hnames2 hd1_sound

end InitECandidate.Solver.Walk.HChunk
