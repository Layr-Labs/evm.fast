import InitECandidate.Solver.Spec.Mpt.Measure
import InitECandidate.Solver.Spec.Inv.CostI

/-!
# `costP_while_doomed` with a conditional body cost

The loop rule of `Spec.Mpt.Measure` where the body's cost is only needed from states satisfying the loop invariant
and the loop condition.
-/

set_option autoImplicit false

namespace InitECandidate.Solver.Spec.Mpt
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

theorem costP_while_doomedP {c : ExpHOL 64} {body : ProgHOL 64} {Bb : Nat}
    (I : PanSemStateFiniteExact 64 σ → Prop) (μ : PanSemStateFiniteExact 64 σ → Nat) (M : Nat)
    (Doomed : PanSemStateFiniteExact 64 σ → Prop)
    (hbody : InitECandidate.Solver.Spec.Inv.CostP σ X (fun s => I s ∧ CondTrue s c) body Bb)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hM : ∀ s : PanSemStateFiniteExact 64 σ, InCtx s X → I s → CondTrue s c → ¬ Doomed s →
      μ s ≤ M)
    (hdec : ∀ s : PanSemStateFiniteExact 64 σ, InCtx s X → I s → CondTrue s c → 0 < s.clock →
      ¬ Doomed s →
      ((evaluateHOLFiniteState (decClockHOLFinite s) body).1 = none ∨
        (evaluateHOLFiniteState (decClockHOLFinite s) body).1 = some .continue) →
      I (evaluateHOLFiniteState (decClockHOLFinite s) body).2 ∧
        μ (evaluateHOLFiniteState (decClockHOLFinite s) body).2 < μ s)
    (hdoom : ∀ s : PanSemStateFiniteExact 64 σ, Doomed s → CondTrue s c ∧
      (Good (evaluateHOLFiniteState (decClockHOLFinite s) body).1 →
        ((evaluateHOLFiniteState (decClockHOLFinite s) body).1 = none ∨
          (evaluateHOLFiniteState (decClockHOLFinite s) body).1 = some .continue) ∧
        Doomed (evaluateHOLFiniteState (decClockHOLFinite s) body).2)) :
    CostP σ X I (.while c body) ((M + 1) * (Bb + 1)) := by
  have never : ∀ k (s : PanSemStateFiniteExact 64 σ), s.clock = k → Doomed s →
      ¬ Good (evaluateHOLFiniteState s (.while c body)).1 := by
    intro k
    induction k using Nat.strongRecOn with
    | _ k ih =>
    intro s hk hd
    obtain ⟨⟨w, hw, hne⟩, hstep⟩ := hdoom s hd
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
    dsimp only
    rw [hw]
    simp only [ne_eq, hne, not_false_eq_true, if_true]
    split
    · simp [Good]
    · have hlt : (evaluateHOLFiniteState (decClockHOLFinite s) body).2.clock < k := by
        have := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) body
        simp only [decClockHOLFinite] at this ⊢
        omega
      by_cases hg : Good (evaluateHOLFiniteState (decClockHOLFinite s) body).1
      · obtain ⟨hex, hd'⟩ := hstep hg
        rcases hex with h | h
        · rw [h]; exact ih _ hlt _ rfl hd'
        · rw [h]; exact ih _ hlt _ rfl hd'
      · cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
        | none => rw [ho] at hg; exact absurd good_none hg
        | some r =>
            rw [ho] at hg
            cases r with
            | «continue» => exact absurd (by simp [Good]) hg
            | «break» => exact absurd (by simp [Good]) hg
            | _ => simpa using hg
  suffices H : ∀ n (s : PanSemStateFiniteExact 64 σ), InCtx s X → I s →
      (CondTrue s c → ¬ Doomed s → μ s < n) →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock + n * (Bb + 1) ∧
        InCtx (evaluateHOLFiniteState s (.while c body)).2 X by
    intro s hs hI hg
    exact H (M + 1) s hs hI (fun h hd => by have := hM s hs hI h hd; omega) hg
  intro n
  induction n with
  | zero =>
      intro s hs hI hμ hg
      have hnd : ¬ Doomed s := fun hd => never _ s rfl hd hg
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
      dsimp only
      split
      · rename_i w hw
        split
        · rename_i hne
          exact absurd (hμ ⟨w, hw, hne⟩ hnd) (Nat.not_lt_zero _)
        · intro _; exact ⟨by (try dsimp only); omega, hs⟩
      · intro _; exact ⟨by (try dsimp only); omega, hs⟩
  | succ n ih =>
      intro s hs hI hμ hg
      have hnd : ¬ Doomed s := fun hd => never _ s rfl hd hg
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
      dsimp only
      split
      · rename_i w hw
        split
        · rename_i hne
          have hcond : CondTrue s c := ⟨w, hw, hne⟩
          split
          · intro hto; exact absurd rfl hto.1
          · rename_i hclock
            have hpos : 0 < s.clock := Nat.pos_of_ne_zero hclock
            have hdecs : InCtx (decClockHOLFinite s) X := hs
            have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by
              simp [decClockHOLFinite]; omega
            have hμs : μ s < n + 1 := hμ hcond hnd
            cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
            | none =>
              simp only []
              intro hto
              have b1 := hbody _ hdecs ⟨hclk s hI, condTrue_decClock.mpr hcond⟩ (by rw [ho]; simp [Good])
              have b2 := inCtx_eval hdecs body
              obtain ⟨hI', hlt⟩ := hdec s hs hI hcond hpos hnd (Or.inl ho)
              obtain ⟨r1, r2⟩ := ih _ b2 hI' (fun _ _ => by omega) hto
              exact ⟨by rw [Nat.succ_mul]; omega, r2⟩
            | some r =>
              cases r with
              | «continue» =>
                simp only []
                intro hto
                have b1 := hbody _ hdecs ⟨hclk s hI, condTrue_decClock.mpr hcond⟩ (by rw [ho]; simp [Good])
                have b2 := inCtx_eval hdecs body
                obtain ⟨hI', hlt⟩ := hdec s hs hI hcond hpos hnd (Or.inr ho)
                obtain ⟨r1, r2⟩ := ih _ b2 hI' (fun _ _ => by omega) hto
                exact ⟨by rw [Nat.succ_mul]; omega, r2⟩
              | «break» =>
                simp only []
                intro _
                have b1 := hbody _ hdecs ⟨hclk s hI, condTrue_decClock.mpr hcond⟩ (by rw [ho]; simp [Good])
                have b2 := inCtx_eval hdecs body
                exact ⟨by (try dsimp only); rw [Nat.succ_mul]; omega, b2⟩
              | _ =>
                simp only []
                intro hto
                have b1 := hbody _ hdecs ⟨hclk s hI, condTrue_decClock.mpr hcond⟩ (by rw [ho]; exact hto)
                have b2 := inCtx_eval hdecs body
                exact ⟨by (try dsimp only); rw [Nat.succ_mul]; omega, b2⟩
        · intro _; exact ⟨by (try dsimp only); omega, hs⟩
      · intro _; exact ⟨by (try dsimp only); omega, hs⟩


end InitECandidate.Solver.Spec.Mpt
