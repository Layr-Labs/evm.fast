import InitECandidate.Solver.Fe.Ecp

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Fe
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

abbrev dblP : Nat := 412316871305

theorem ecp_double_c : Inv.CalleeCostP σ guestCtx (nm "ecp_double") PreF dblP :=
  callee_of code_ecp_double ⟨by decide, rfl⟩
    (costC_sound tU tC1 tU_sound tC1_sound b_ecp_double dblP (by decide_cbv))

def listD : List (MlS × Nat) := (nm "ecp_double", dblP) :: listF

theorem listD_ok : ListOk σ listD := by
  intro p hp
  rcases List.mem_cons.mp hp with rfl | hp
  · exact ecp_double_c
  · exact listF_ok p hp

def tC2 (g : MlS) : Option Nat := listD.lookup g

theorem tC2_sound : ∀ f B, tC2 f = some B → Inv.CalleeCostP σ guestCtx f PreF B := lookup_ok listD_ok

end InitECandidate.Solver.Fe
