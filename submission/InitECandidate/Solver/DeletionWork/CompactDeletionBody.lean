import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.AuthorizationWork.CompactAccountPricesFast
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.MemSafe.Ptx.PtCode
import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.Tight.Find

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace CompactDeletionBody
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Ptx
open AcceptedCostOverrideRules

private def clearPrice : Nat := 7368219740333352722054609157026

private theorem clear_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "clear_account_preserving_balance") clearPrice :=
  InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)

private def costs : TblState :=
  ([(nm "htab_item", 0), (nm "clear_account_preserving_balance", clearPrice)], [], [])

private theorem costs_sound {σ : Type} : StateSound σ guestCtx costs :=
  overrideCost_sound (overrideCost_sound stateSound_empty clear_cost)
    (CompactCostReplay.accepted (f := nm "htab_item") (B := 0) (by decide_cbv))

theorem body_cost {σ : Type} :
    Cost σ guestCtx ptS179 7368219740333352722054609157028 :=
  CompactCostReplay.program_cost costs_sound (by decide_cbv)

#print axioms body_cost
end CompactDeletionBody
