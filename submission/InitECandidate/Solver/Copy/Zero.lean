import InitECandidate.Solver.Copy.Small
import InitECandidate.Solver.Spec.Exec

/-!
# `memzero` with a short length

The `memcpy` argument of `Copy.Small` for `memzero(dst, n)` (the same skeleton with zero stores):
`memzero_small : CalleeCostP … "memzero" (n ≤ 4096) smallCopy`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Copy
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers

variable {σ : Type} {X : Ctx 64}

theorem zero_small {N : BitVec 64} (hN : N.toNat ≤ 4096) :
    Inv.CostP σ X (fun s => s.locals.lookup nN = some (.val (.word N))) memzeroBody smallCopy := by
  unfold memzeroBody memSkel
  refine Inv.costP_dec fun s _ hn v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine Inv.CostP.pre (P := J N) ?_ ?_
  · have l32 := loopK (σ := σ) (X := X) hN (K := 32) (by decide) (by decide) (zL .w [0, 8, 16, 24]) (by decide_cbv)
    have l8 := loopK (σ := σ) (X := X) hN (K := 8) (by decide) (by decide) (zL .w [0]) (by decide_cbv)
    have l8b := loopK (σ := σ) (X := X) hN (K := 8) (by decide) (by decide) (zL .b [0, 1, 2, 3, 4, 5, 6, 7]) (by decide_cbv)
    have l1 := loop1 (σ := σ) (X := X) hN (zL .b [0]) (by decide_cbv)
    refine Inv.costP_seq (R := J N) (Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)) ?_ ?_
    · exact Inv.CostP.pre (seqJ l32 l8.1) (fun t _ h => h.1)
    · exact hoare_ite (hoare_pre (hseqJ l32.2 l8.2) (fun t _ h => h.1)) (hoare_skip fun t _ h _ => h.1)
    · exact seqJ l8b (seqJ l1 (Inv.costP_of_cost (cost_return _)))
  · rintro t _ rfl
    exact ⟨by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hn, BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩

def ZeroPre (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, vs[1]? = some (.val (.word N)) ∧ N.toNat ≤ 4096

theorem memzero_small (hC : X.code.lookup = guestCode) :
    Inv.CalleeCostP σ X (nm "memzero") ZeroPre smallCopy := by
  intro vs body callee rs hl
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, -, hB⟩ := lookupCode_two code_memzero (by decide) hl
  intro s hs ⟨hloc, N, hN, hle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  exact zero_small hle s hs (show s.locals.lookup nN = _ by rw [hloc]; exact hB) hg

end InitECandidate.Solver.Copy
