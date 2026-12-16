import InitECandidate.Solver.Improvements.ThirdCombinedSmallCryptoTable
import InitECandidate.Solver.Walk.HFind23

/-! Actual accepted source-callee costs from the min-preserving replayed table.
These proofs do not change source code, memory premises, or compiler facts. -/
set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
namespace EntryFreshCallees
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

def foB : Nat := 63350767708
def d0B : Nat :=
  231584178474632496591197857072379107619544296283500456949374176308916539776252
def fsB : Nat := 1519058619963580483919569147301215169394811446181349804834174

theorem frame_open_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "frame_open") foB :=
  InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)

theorem depth0_prepare_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "depth0_prepare") d0B :=
  calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl)

theorem frame_start_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "frame_start") fsB :=
  ThirdCombinedSmallCryptoTable.callee_cost (by decide_cbv)

#print axioms frame_open_cost
#print axioms depth0_prepare_cost
#print axioms frame_start_cost
end EntryFreshCallees
