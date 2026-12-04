import InitECandidate.Solver.KeyF.T16

/-!
# The final `costF` table
-/

set_option autoImplicit false

namespace InitECandidate.Solver.KeyF
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

abbrev sF : TblState := s64
abbrev cF : Cond := c241

theorem sF_sound : StateSound σ guestCtx sF := s64_sound
theorem cF_ok : CondOk σ cF := c241_ok

def tUF (g : MlS) : Option Nat := sF.1.lookup g

/-- A statement priced by `costF` over the final tables. -/
theorem costT {p : ProgHOL 64} {B : Nat} (h : (costF tUF (tCL cF) [] p).map Prod.fst = some B) :
    Cost σ guestCtx p B := by
  obtain ⟨⟨B', L'⟩, hc, rfl⟩ := Option.map_eq_some_iff.mp h
  exact Inv.cost_of_costP_true (Inv.CostP.pre
    (costF_sound tUF (tCL cF) sF_sound.1 (tCL_sound cF_ok) p [] B' L' hc).1 (fun _ _ _ f hf => by simp at hf))

/-- A callee price from the final unconditional table. -/
theorem tblF {f : MlS} {B : Nat} (h : sF.1.lookup f = some B) : CalleeCost σ guestCtx f B :=
  calleeCost_of_tbl sF_sound.1 h

end InitECandidate.Solver.KeyF
