import InitECandidate.Solver.Improvements.CompactFrameAccounts
import InitECandidate.Solver.Improvements.BlsSmallGeneric
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.Tight.Find
set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
namespace BlsCompactOpCall
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules
private def small : TblState := ([(nm "warm_address", 36893490140283929151), (nm "u256_lt", 0), (nm "u256_is_zero", 0), (nm "to_address_masked", 9), (nm "stack_push", 137438953512), (nm "stack_pop", 0), (nm "set_retdata", 137438953512), (nm "sat_word", 0), (nm "pc_add", 0), (nm "is_warm_address", 18446744211148505128), (nm "is_account_alive", 2110638251499440614529576365793340), (nm "get_account", 2110638251499440614529438926839834), (nm "generic_call", 207238889489268319850530152522906153311052), (nm "extend_memory_cost2", 42), (nm "extend_memory", 274877907021), (nm "ext_code_of", 2110638251499532848252762412098410), (nm "credit_state_gas_refund", 1), (nm "charge_state_gas", 1), (nm "charge_gas", 0), (nm "calculate_message_call_gas", 4), (nm "calculate_delegation_cost", 2110638251499551294997110999557053), (nm "add_sat", 0)], [], [])

private theorem small_sound {σ : Type} : StateSound σ guestCtx small := by
  unfold small
  exact (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty (CompactCostReplay.accepted (f := nm "add_sat") (B := 0) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "calculate_delegation_cost") (B := 2110638251499551294997110999557053) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "calculate_message_call_gas") (B := 4) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "charge_gas") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "charge_state_gas") (B := 1) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "credit_state_gas_refund") (B := 1) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "ext_code_of") (B := 2110638251499532848252762412098410) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "extend_memory") (B := 274877907021) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "extend_memory_cost2") (B := 42) (by decide_cbv))) BlsCompactGeneric.generic_call_cost) (InitECandidate.Solver.Tight.tFind_cost (f := nm "get_account") (B := 2110638251499440614529438926839834) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "is_account_alive") (B := 2110638251499440614529576365793340) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "is_warm_address") (B := 18446744211148505128) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "pc_add") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "sat_word") (B := 0) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "set_retdata") (B := 137438953512) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "stack_pop") (B := 0) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "stack_push") (B := 137438953512) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "to_address_masked") (B := 9) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "u256_is_zero") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "u256_lt") (B := 0) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "warm_address") (B := 36893490140283929151) (by decide_cbv)))

theorem op_cost {σ : Type} : CalleeCost σ guestCtx (nm "op_call") 207238897931821325848587758556561451870228 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_op_call) small_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 603) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)
#print axioms op_cost
end BlsCompactOpCall
