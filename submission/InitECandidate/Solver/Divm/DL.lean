import InitECandidate.Solver.MemSafe.Helpers.Digits
import InitECandidate.Solver.Improvements.BoundedCountdown
import InitECandidate.Solver.Tight.Analyzer

/-!
# `digits_len(p, n)` with a small digit count

`while 0 <+ n { if ld(p + (n - 1)·8) != 0 { return n }; n = n - 1 }` counts the parameter `n` down; when the
caller passes `n ≤ C` the loop runs at most `C` times (`BoundedCountdown.loop_cost`) instead of `2^64 + 1`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers

variable {σ : Type}

def dlLoopBody : ProgHOL 64 := match dlBody with | .seq (.while _ b) _ => b | p => p

theorem dlBody_eq : dlBody = .seq (.while (.cmp .lower (.const 0) (.var .local (nm "n"))) dlLoopBody) (.return (cw 0)) := rfl

def DLPre (C : Nat) (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, vs[1]? = some (.val (.word N)) ∧ N.toNat ≤ C

abbrev dlIt : Nat := 0

theorem dl_callee (C : Nat) : Inv.CalleeCostP σ guestCtx (nm "digits_len") (DLPre C) (C * (dlIt + 1) + 0) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, -, hlb⟩ := lookupCode_two code_digits_len (by decide) hl
  rw [dlBody_eq]
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  refine Inv.CostP.pre (BoundedCountdown.loop_cost (cap := C) (nonzero_lower_zero _)
    (stepsB_sound _ false _ (by decide_cbv)) (InitECandidate.Solver.Tight.cost_guest_costAP (B := dlIt) (by decide_cbv))) ?_
  rintro s _ ⟨hloc, N, hN, hle⟩
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  simp only [wordOf, hloc, hlb]
  exact hle

end InitECandidate.Solver.Divm

#print axioms InitECandidate.Solver.Divm.dl_callee
