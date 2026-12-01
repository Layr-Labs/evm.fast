import InitECandidate.Solver.Improvements.CompactFrameAccounts
import InitECandidate.Solver.Improvements.BlsSmallChild
import InitECandidate.Solver.Improvements.CompactCostReplay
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
private def small : TblState := ([(nm "start_child", 31908133402748666965930554636015766037), (nm "increment_nonce", 2193035540546225286390908161446176), (nm "account_deployable", 4221276502998586081163181788648829), (nm "charge_state_gas", 1), (nm "is_account_alive", 2110638251499293040585782782406972), (nm "warm_address", 4191888082559), (nm "u256_lt", 0), (nm "get_account", 2110638251499293040585645343453466), (nm "child_message", 137438953513), (nm "frame_mem_mark", 0), (nm "scratch_mark", 0), (nm "stack_push", 137438953512), (nm "credit_state_gas_refund", 1), (nm "set_retdata", 137438953512)], [], [])

private theorem small_sound {σ : Type} : StateSound σ guestCtx small := by
  unfold small
  exact (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty (InitECandidate.Solver.Tight.tFind_cost (f := nm "set_retdata") (B := 137438953512) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "credit_state_gas_refund") (B := 1) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "stack_push") (B := 137438953512) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "scratch_mark") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "frame_mem_mark") (B := 0) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "child_message") (B := 137438953513) (by decide_cbv))) (InitECandidate.Solver.Walk.hFind_cost (f := nm "get_account") (B := 2110638251499293040585645343453466) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "u256_lt") (B := 0) (by decide_cbv))) (InitECandidate.Solver.Walk.hFind_cost (f := nm "warm_address") (B := 4191888082559) (by decide_cbv))) (InitECandidate.Solver.Walk.hFind_cost (f := nm "is_account_alive") (B := 2110638251499293040585782782406972) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "charge_state_gas") (B := 1) (by decide_cbv))) (InitECandidate.Solver.Walk.hFind_cost (f := nm "account_deployable") (B := 4221276502998586081163181788648829) (by decide_cbv))) (InitECandidate.Solver.Walk.hFind_cost (f := nm "increment_nonce") (B := 2193035540546225286390908161446176) (by decide_cbv))) BlsCompactChild.child_cost)

theorem generic_call_cost {σ : Type} : CalleeCost σ guestCtx (nm "generic_call") 31908133402748666965930555048332626582 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_generic_call) small_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 601) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)
#print axioms generic_call_cost
theorem generic_create_cost {σ : Type} : CalleeCost σ guestCtx (nm "generic_create") 31920962026835756588665675803897064282 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_generic_create) small_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 598) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)
#print axioms generic_create_cost
end BlsCompactGeneric
