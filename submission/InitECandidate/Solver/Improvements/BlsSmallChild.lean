import InitECandidate.Solver.Improvements.CompactFrameAccounts
import InitECandidate.Solver.Improvements.BlsSmallStart
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.Tight.Find
set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
namespace BlsCompactChild
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules
private def small : TblState := ([(nm "frame_start", 31905857969919073789951621194554975240), (nm "frame_open", 18446744486026412185), (nm "increment_nonce", 2193035540546225286390908161446176), (nm "mark_account_created", 4191888082559), (nm "destroy_storage", 82397289046932245793855384849870), (nm "state_snapshot", 0)], [], [])

private theorem small_sound {σ : Type} : StateSound σ guestCtx small := by
  unfold small
  exact (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty (CompactCostReplay.accepted (f := nm "state_snapshot") (B := 0) (by decide_cbv))) (InitECandidate.Solver.Walk.hFind_cost (f := nm "destroy_storage") (B := 82397289046932245793855384849870) (by decide_cbv))) (InitECandidate.Solver.Walk.hFind_cost (f := nm "mark_account_created") (B := 4191888082559) (by decide_cbv))) (InitECandidate.Solver.Walk.hFind_cost (f := nm "increment_nonce") (B := 2193035540546225286390908161446176) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "frame_open") (B := 18446744486026412185) (by decide_cbv))) BlsCompactStart.start_cost)

theorem child_cost {σ : Type} : CalleeCost σ guestCtx (nm "start_child") 31908133402748666965930554636015766037 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_start_child) small_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 585) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)
#print axioms child_cost
end BlsCompactChild
