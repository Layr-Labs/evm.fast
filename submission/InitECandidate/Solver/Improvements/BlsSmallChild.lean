import InitECandidate.Solver.Improvements.CompactFrameAccounts
import InitECandidate.Solver.Improvements.BlsSmallStart
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.Tight.Find
set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
namespace BlsCompactChild
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules
private def small : TblState := ([(nm "frame_start", 205877757827281374857767856642177146268670), (nm "frame_open", 18446744486026412185), (nm "increment_nonce", 680566886312598246129125322190963681472), (nm "mark_account_created", 36893490140283929151), (nm "destroy_storage", 680564775674346746577830323499416159022), (nm "state_snapshot", 0)], [], [])

private theorem small_sound {σ : Type} : StateSound σ guestCtx small := by
  unfold small
  exact (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty (CompactCostReplay.accepted (f := nm "state_snapshot") (B := 0) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "destroy_storage") (B := 680564775674346746577830323499416159022) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "mark_account_created") (B := 36893490140283929151) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "increment_nonce") (B := 680566886312598246129125322190963681472) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "frame_open") (B := 18446744486026412185) (by decide_cbv))) BlsCompactStart.start_cost)

theorem child_cost {σ : Type} : CalleeCost σ guestCtx (nm "start_child") 207238889489268319850530152522493836450507 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_start_child) small_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 585) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)
#print axioms child_cost
end BlsCompactChild
