import InitECandidate.Solver.Walk.HP6
import InitECandidate.Solver.Rlp.Tw
import InitECandidate.Solver.Walk.HD7

/-! RLP / trie-lookup replay chunk 7: the table step over these functions maps `hd6r` to `hd7`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

open AcceptedCostOverrideRules in
/-- The walk table with the proved `rlp_item_header ≤ 32` (`Rlp.hdr_callee`) and
`trie_lookup ≤ tlP` (`Rlp.tl_callee`) in front. -/
def hd6r : InitECandidate.Solver.SourceCost.TblState :=
  overrideCost (overrideCost hd6 (InitECandidate.Solver.Spec.nm "rlp_item_header") 32)
    (InitECandidate.Solver.Spec.nm "trie_lookup") 613944536466672532334236

open AcceptedCostOverrideRules in
theorem hd6r_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd6r :=
  overrideCost_sound (overrideCost_sound hd6_sound InitECandidate.Solver.Rlp.hdr_callee)
    (InitECandidate.Solver.Rlp.tlP_eq ▸ InitECandidate.Solver.Rlp.tl_callee)

def hnames7 : List String :=
  ["_rlp_validate_items_body", "rlp_validate_items", "rlp_item_total", "rlp_list_count", "rlp_item", "rlp_decode_fully", "rlp_list_to_slices", "_decode_step", "_resolve_step", "decode_account_from_leaf", "ws_account_leaf", "ws_get_account_optional", "ws_storage_root_of", "ws_account_has_storage", "account_has_storage", "get_pre_state_account_optional", "get_account_optional", "get_account", "account_deployable"]

theorem hp7 : (ThirdNamedCostReplay.entries hnames7).foldl InitECandidate.Solver.Tight.mstep hd6r = hd7 := by
  decide_cbv

theorem hd7_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd7 := by
  rw [← hp7]
  exact InitECandidate.Solver.Tight.replay_sound hnames7 hd6r_sound

end InitECandidate.Solver.Walk.HChunk
