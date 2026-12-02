import InitECandidate.Solver.Walk.HP10
import InitECandidate.Solver.Rlp.Slices
import InitECandidate.Solver.Walk.HD11

/-! Replay chunk 11: the table step over these functions maps `hd10r` to `hd11`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

open AcceptedCostOverrideRules in
def hd10r : InitECandidate.Solver.SourceCost.TblState :=
  overrideCost hd10 (InitECandidate.Solver.Spec.nm "rlp_list_to_slices") InitECandidate.Solver.Rlp.lsP

open AcceptedCostOverrideRules in
theorem hd10r_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd10r :=
  overrideCost_sound hd10_sound InitECandidate.Solver.Rlp.ls_callee

def hnames11 : List String :=
  ["_decode_step", "decode_account_from_leaf", "ws_get_account_optional", "ws_storage_root_of", "ws_account_has_storage", "account_has_storage", "get_pre_state_account_optional", "get_account_optional", "get_account", "account_deployable", "account_exists", "account_exists_and_is_empty", "cache_get_root", "decode_access_list", "decode_authorizations", "decode_blob_hashes", "decode_transaction_rlp", "decode_transaction", "ext_code_of"]

theorem hp11 : (ThirdNamedCostReplay.entries hnames11).foldl InitECandidate.Solver.Tight.mstep hd10r = hd11 := by
  decide_cbv

theorem hd11_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd11 := by
  rw [← hp11]
  exact InitECandidate.Solver.Tight.replay_sound hnames11 hd10r_sound

end InitECandidate.Solver.Walk.HChunk
