import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Improvements.CompactFrameAccounts
import InitECandidate.Solver.Improvements.BlsSmallChild
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.Improvements.RetReplay
import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.Tight.Find
set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
namespace BlsCompactGeneric
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules
private def small : TblState := ([(nm "start_child", 14749664385569693712955311938652), (nm "increment_nonce", 3684110178734588028891139455485), (nm "account_deployable", 1234271646670138932030001), (nm "charge_state_gas", 1), (nm "is_account_alive", 617135823335249854641654), (nm "warm_address", 180388626655), (nm "u256_lt", 0), (nm "get_account", 617135823335240190965227), (nm "child_message", 137438953513), (nm "frame_mem_mark", 0), (nm "scratch_mark", 0), (nm "stack_push", 137438953512), (nm "credit_state_gas_refund", 1), (nm "set_retdata", 137438953512)], [], [])

private theorem small_sound {σ : Type} : StateSound σ guestCtx small := by
  unfold small
  exact (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty (InitECandidate.Solver.Tight.tFind_cost (f := nm "set_retdata") (B := 137438953512) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "credit_state_gas_refund") (B := 1) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "stack_push") (B := 137438953512) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "scratch_mark") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "frame_mem_mark") (B := 0) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "child_message") (B := 137438953513) (by decide_cbv))) (InitECandidate.Solver.Walk.hFind23_cost (f := nm "get_account") (B := 617135823335240190965227) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "u256_lt") (B := 0) (by decide_cbv))) (InitECandidate.Solver.Walk.hFind23_cost (f := nm "warm_address") (B := 180388626655) (by decide_cbv))) (InitECandidate.Solver.Walk.hFind23_cost (f := nm "is_account_alive") (B := 617135823335249854641654) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "charge_state_gas") (B := 1) (by decide_cbv))) (InitECandidate.Solver.Walk.hFind23_cost (f := nm "account_deployable") (B := 1234271646670138932030001) (by decide_cbv))) (InitECandidate.Solver.Walk.hFind23_cost (f := nm "increment_nonce") (B := 3684110178734588028891139455485) (by decide_cbv))) BlsCompactChild.child_cost)

theorem generic_call_cost {σ : Type} : CalleeCost σ guestCtx (nm "generic_call") 14749664385569693713367628799197 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_generic_call) small_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 601) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)
#print axioms generic_call_cost
/-- `generic_create` over `RetReplay.priceR`: its `deployable == 0` branch (`increment_nonce`, then `return 0`) and the
`start_child` tail are alternatives, not a sum. -/
theorem generic_create_cost {σ : Type} : CalleeCost σ guestCtx (nm "generic_create") 18433777032847575082930695564712 :=
  RetReplay.callee_costR (p := declPair Guest.Software.guestFn_generic_create) small_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 598) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)
#print axioms generic_create_cost
end BlsCompactGeneric
