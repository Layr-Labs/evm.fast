import InitECandidate.Solver.Improvements.CompactFrameAccounts
import InitECandidate.Solver.Tight.Find
import InitECandidate.Solver.AuthorizationWork.CompactHtabPrices
set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
namespace CompactSelfdestruct
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules
private def rows : TblState := ([(nm "warm_address", 36893490140283929151),
    (nm "u256_is_zero", 0),
    (nm "to_address_masked", 9),
    (nm "stack_pop", 0),
    (nm "require_not_static", 0),
    (nm "move_ether", 1361133772625196492258250644381927362947),
    (nm "memeq", 137438953508),
    (nm "is_warm_address", 18446744211148505128),
    (nm "is_account_alive", 2110638251499440614529576365793340),
    (nm "htab_set", 110680466263323443733),
    (nm "htab_has", 18446744211148505127),
    (nm "get_account", 2110638251499440614529438926839834),
    (nm "emit_transfer_log", 824633721090),
    (nm "charge_state_gas", 1),
    (nm "charge_gas", 0)], [], [])
private theorem sound {σ : Type} : StateSound σ guestCtx rows := by
  unfold rows
  exact (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty (CompactCostReplay.accepted (f := nm "charge_gas") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "charge_state_gas") (B := 1) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "emit_transfer_log") (B := 824633721090) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "get_account") (B := 2110638251499440614529438926839834) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "htab_has") (B := 18446744211148505127) (by decide_cbv))) CompactHtabPrices.set_cost) (InitECandidate.Solver.Tight.tFind_cost (f := nm "is_account_alive") (B := 2110638251499440614529576365793340) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "is_warm_address") (B := 18446744211148505128) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "memeq") (B := 137438953508) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "move_ether") (B := 1361133772625196492258250644381927362947) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "require_not_static") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "stack_pop") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "to_address_masked") (B := 9) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "u256_is_zero") (B := 0) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "warm_address") (B := 36893490140283929151) (by decide_cbv)))
private def entry := declPair Guest.Software.guestFn_op_selfdestruct
#eval CompactCostReplay.price rows entry.2.2
theorem cost {σ : Type} : CalleeCost σ guestCtx (nm "op_selfdestruct") 1361140104539950990764561678624123893719 :=
  CompactCostReplay.callee_cost (p := entry) sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 570) (by decide)) ⟨_,rfl⟩)
    (by decide_cbv)
#print axioms cost
end CompactSelfdestruct
