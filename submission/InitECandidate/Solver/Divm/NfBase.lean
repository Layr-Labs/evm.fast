import InitECandidate.Solver.Divm.BnBFast

set_option autoImplicit false

namespace InitECandidate.Solver.Divm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers

variable {σ : Type}

theorem ret_ne_none (s : PanSemStateFiniteExact 64 σ) (e : ExpHOL 64) :
    (evaluateHOLFiniteState s (.return e)).1 ≠ none := by
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  split
  · simp
  · split <;> simp

theorem seq_none_right {s : PanSemStateFiniteExact 64 σ} {a k : ProgHOL 64}
    (h : (evaluateHOLFiniteState s (.seq a k)).1 = none) :
    (evaluateHOLFiniteState (evaluateHOLFiniteState s a).2 k).1 = none := by
  revert h
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq a k)]
  dsimp only
  cases h1 : (evaluateHOLFiniteState s a).1 with
  | none => intro h; exact h
  | some r => intro h; simp [h1] at h

end InitECandidate.Solver.Divm
