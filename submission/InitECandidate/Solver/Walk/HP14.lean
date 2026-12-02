import InitECandidate.Solver.Walk.HP13
import InitECandidate.Solver.Rlp.Slices2
import InitECandidate.Solver.Walk.HD14

/-! Replay chunk 14: the table step over these functions maps `hd13r` to `hd14`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

open AcceptedCostOverrideRules in
def hd13r : InitECandidate.Solver.SourceCost.TblState :=
  overrideCost (overrideCost (overrideCost hd13 (InitECandidate.Solver.Spec.nm "rlp_list_count") InitECandidate.Solver.Rlp.lcP) (InitECandidate.Solver.Spec.nm "rlp_item_total_unchecked") InitECandidate.Solver.Rlp.ituP) (InitECandidate.Solver.Spec.nm "rlp_list_to_slices") InitECandidate.Solver.Rlp.lsP2

open AcceptedCostOverrideRules in
theorem hd13r_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd13r :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound hd13_sound InitECandidate.Solver.Rlp.lc_guest) InitECandidate.Solver.Rlp.itu_callee) InitECandidate.Solver.Rlp.ls_callee2

def hnames14 : List String :=
  ["rlp_item", "rlp_decode_fully", "_decode_step", "_resolve_step", "decode_account_from_leaf", "ws_get_account_optional", "ws_storage_root_of", "ws_account_has_storage", "account_has_storage", "get_pre_state_account_optional", "get_account_optional", "get_account", "account_deployable", "account_exists", "account_exists_and_is_empty", "cache_get_root", "tx_fixed_bytes", "tx_list_item"]

theorem hp14 : (ThirdNamedCostReplay.entries hnames14).foldl InitECandidate.Solver.Tight.mstep hd13r = hd14 := by
  decide_cbv

theorem hd14_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd14 := by
  rw [← hp14]
  exact InitECandidate.Solver.Tight.replay_sound hnames14 hd13r_sound

end InitECandidate.Solver.Walk.HChunk
