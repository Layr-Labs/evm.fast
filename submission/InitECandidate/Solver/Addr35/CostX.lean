import InitECandidate.Solver.Addr35.StepX

/-! `costAX` over a sound table state prices a program in the guest context. -/

set_option autoImplicit false

namespace InitECandidate.Solver.AddrX
open Flapjack.Pancake.PanLang (ProgHOL MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

theorem cost_of_costAX {σ : Type} {st : TblState} (hs : StateSound σ guestCtx st) {p : ProgHOL 64} {B : Nat}
    (h : costAX (fun g => st.1.lookup g) (fun g => st.2.1.contains g)
      (fun g => st.2.1.contains g || st.2.2.contains g) p = some B) : Cost σ guestCtx p B := by
  obtain ⟨ht, hef, hefz⟩ := hs
  have hefz' : ∀ g, (st.2.1.contains g || st.2.2.contains g) = true → EfArgZero σ guestCtx.code g 1 := by
    intro g hg
    rcases Bool.or_eq_true_iff.mp hg with hg | hg
    · exact efArgZero_of_ef hef hg 1
    · exact hefz g hg
  exact costAX_sound ht hef hefz' guestCtx_bounded (Arith.guestArithTbls guestCtx_code)
    (InitECandidate.Solver.Spec.p256Rule guestCtx_code) p B h

end InitECandidate.Solver.AddrX
