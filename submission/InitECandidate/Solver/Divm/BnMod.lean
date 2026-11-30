import InitECandidate.Solver.Divm.Bn
import InitECandidate.Solver.Improvements.ThirdNamedCostReplay
import InitECandidate.Solver.SourceCost.Shards.All

/-! `bn_mod` re-analyzed over the accepted table with the new `bn_divmnu` price. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

def bnModEntry := declPair Guest.Software.guestFn_bn_mod
def bnModState : TblState :=
  replayStep (overrideCost Shards.finalState (nm "bn_divmnu") dmPrice) bnModEntry

theorem bnModState_sound {σ : Type} : StateSound σ guestCtx bnModState := by
  have hm : Guest.Software.guestFn_bn_mod ∈ Guest.Software.guestAst :=
    List.getElem_mem (l := Guest.Software.guestAst) (n := 628) (by decide +kernel)
  exact replayStep_sound guestCtx_code guestCtx_bounded (declPair_valid hm ⟨_, rfl⟩)
    (overrideCost_sound Shards.finalState_sound_guest bn_cost)

abbrev bnModPrice : Nat := 10141204804648187056075820761317

theorem bnmod_cost {σ : Type} : CalleeCost σ guestCtx (nm "bn_mod") bnModPrice :=
  calleeCost_of_tbl (bnModState_sound (σ := σ)).1 (by decide_cbv)

#print axioms bnmod_cost

end InitECandidate.Solver.Divm
