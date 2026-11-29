import InitECandidate.Solver.Improvements.CompactFrameAccounts
import InitECandidate.Solver.Improvements.BlsSmallChild
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.Tight.Find
set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
namespace BlsCompactGeneric
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules
private def small : TblState := ([(nm "start_child", 207238889489268319850530152522493836450507), (nm "increment_nonce", 680566886312598246129125322190963681472), (nm "account_deployable", 4221276502998807442078872163728381), (nm "charge_state_gas", 1), (nm "is_account_alive", 2110638251499440614529576365793340), (nm "warm_address", 36893490140283929151), (nm "u256_lt", 0), (nm "get_account", 2110638251499440614529438926839834), (nm "child_message", 137438953513), (nm "frame_mem_mark", 0), (nm "scratch_mark", 0), (nm "stack_push", 137438953512), (nm "credit_state_gas_refund", 1), (nm "set_retdata", 137438953512)], [], [])

private theorem small_sound {σ : Type} : StateSound σ guestCtx small := by
  unfold small
  exact (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty (InitECandidate.Solver.Tight.tFind_cost (f := nm "set_retdata") (B := 137438953512) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "credit_state_gas_refund") (B := 1) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "stack_push") (B := 137438953512) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "scratch_mark") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "frame_mem_mark") (B := 0) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "child_message") (B := 137438953513) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "get_account") (B := 2110638251499440614529438926839834) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "u256_lt") (B := 0) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "warm_address") (B := 36893490140283929151) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "is_account_alive") (B := 2110638251499440614529576365793340) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "charge_state_gas") (B := 1) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "account_deployable") (B := 4221276502998807442078872163728381) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "increment_nonce") (B := 680566886312598246129125322190963681472) (by decide_cbv))) BlsCompactChild.child_cost)

theorem generic_call_cost {σ : Type} : CalleeCost σ guestCtx (nm "generic_call") 207238889489268319850530152522906153311052 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_generic_call) small_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 601) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)
#print axioms generic_call_cost
theorem generic_create_cost {σ : Type} : CalleeCost σ guestCtx (nm "generic_create") 208600031704446522340513967795453259918224 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_generic_create) small_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 598) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)
#print axioms generic_create_cost
end BlsCompactGeneric
