import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Improvements.CompactFrameAccounts
import InitECandidate.Solver.Improvements.BlsSmallRun
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.Tight.Find
set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
namespace BlsCompactFrame
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules
private def small : TblState := ([(nm "run_precompile", 13224287730271443416226605581), (nm "precompile_index", 18446744073709551618), (nm "emit_transfer_log", 824633721090), (nm "memeq", 137438953508), (nm "move_ether", 7368220357469176057782278910973), (nm "u256_is_zero", 0)], [], [])

private theorem small_sound {σ : Type} : StateSound σ guestCtx small := by
  unfold small
  exact (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty (CompactCostReplay.accepted (f := nm "u256_is_zero") (B := 0) (by decide_cbv))) (InitECandidate.Solver.Walk.hFind23_cost (f := nm "move_ether") (B := 7368220357469176057782278910973) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "memeq") (B := 137438953508) (by decide_cbv))) (InitECandidate.Solver.Tight.tFind_cost (f := nm "emit_transfer_log") (B := 824633721090) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "precompile_index") (B := 18446744073709551618) (by decide_cbv))) (BlsCompactRun.run_cost.mono' (by decide)))

theorem prologue_cost {σ : Type} : CalleeCost σ guestCtx (nm "frame_prologue") 7381444645217894246234287742776 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_frame_prologue) small_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 580) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)
#print axioms prologue_cost
end BlsCompactFrame
