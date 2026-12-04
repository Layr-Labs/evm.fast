import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Improvements.CompactFrameAccounts
import InitECandidate.Solver.Improvements.BlsSmallGeneric
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.Tight.Find
set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
namespace BlsCompactOpCreate
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules
private def small : TblState := ([(nm "words_of", 2), (nm "stack_pop", 0), (nm "sat_word", 0), (nm "require_not_static", 0), (nm "pc_add", 0), (nm "get_account", 617135823335240190965227), (nm "generic_create", 18433777032847575082930695564712), (nm "extend_memory_cost1", 20), (nm "extend_memory", 274877907021), (nm "compute_contract_address", 3283520445670056002049), (nm "charge_gas", 0), (nm "alloc", 2), (nm "add_sat", 0)], [], [])

private theorem small_sound {σ : Type} : StateSound σ guestCtx small := by
  unfold small
  exact (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty (CompactCostReplay.accepted (f := nm "add_sat") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "charge_gas") (B := 0) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "compute_contract_address") (B := 3283520445670056002049) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "extend_memory") (B := 274877907021) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "extend_memory_cost1") (B := 20) (by decide_cbv))) BlsCompactGeneric.generic_create_cost) (InitECandidate.Solver.Walk.hFind23_cost (f := nm "get_account") (B := 617135823335240190965227) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "pc_add") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "require_not_static") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "sat_word") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "stack_pop") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "words_of") (B := 2) (by decide_cbv)))

theorem op_cost {σ : Type} : CalleeCost σ guestCtx (nm "op_create") 18433777653266918864115820439049 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_op_create) small_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 599) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)
#print axioms op_cost
end BlsCompactOpCreate
