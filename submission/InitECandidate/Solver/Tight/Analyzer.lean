import InitECandidate.Solver.Tight.Find
import InitECandidate.Solver.Spec.P256Fold
import InitECandidate.Solver.SourceCost.LoopExtra.Arith.GuestPure

/-! The table analyzer over the accepted table with the improved prices of `Tight.tList` in
front (`tFind`), the effect sets of the accepted table. Evaluating it does not replay. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def tblT (g : MlS) : Option Nat :=
  match tFind g with
  | some B => some B
  | none => Shards.finalState.1.lookup g

theorem tblT_sound : TblSound σ guestCtx tblT := by
  intro g B hg
  unfold tblT at hg
  cases hf : tFind g with
  | some B' =>
    rw [hf] at hg
    cases hg
    exact tFind_cost hf
  | none =>
    rw [hf] at hg
    exact (Shards.finalState_sound_guest (σ := σ)).1 g B hg

def costFinT (p : ProgHOL 64) : Option Nat :=
  costA tblT (fun g => Shards.finalState.2.1.contains g)
    (fun g => (Shards.finalState.2.1.contains g || Shards.finalState.2.2.contains g)) p

theorem cost_guest_costAT {p : ProgHOL 64} {B : Nat} (h : costFinT p = some B) : Cost σ guestCtx p B := by
  obtain ⟨-, hef, hefz⟩ := Shards.finalState_sound_guest (σ := σ)
  have hefz' : ∀ g, (Shards.finalState.2.1.contains g || Shards.finalState.2.2.contains g) = true →
      EfArgZero σ guestCtx.code g 1 := by
    intro g hg
    rcases Bool.or_eq_true_iff.mp hg with hg | hg
    · exact efArgZero_of_ef hef hg 1
    · exact hefz g hg
  exact costA_sound tblT_sound hef hefz' guestCtx_bounded (Arith.guestArithTbls guestCtx_code)
    (InitECandidate.Solver.Spec.p256Rule guestCtx_code) p B h

#print axioms cost_guest_costAT

end InitECandidate.Solver.Tight
