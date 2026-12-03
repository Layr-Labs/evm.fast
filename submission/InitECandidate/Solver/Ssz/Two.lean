import InitECandidate.Solver.Spec.Inv.CostI
import Mathlib.Tactic.Linarith

/-!
# A two-tier loop rule

`costP_while_two`: under an invariant `I`, every iteration costs at most `Bb`, and at most `Bs` from a state that is
not `Big`. Every completed iteration lowers the measure `μ2 ≤ M2`, and does not raise the measure `μ1 ≤ M1`,
lowering it from a `Big` state. So at most `M1 + 1` iterations are dear and at most `M2 + 1` in all:
the loop costs at most `(M1 + 1) · (Bb + 1) + (M2 + 1) · (Bs + 1)` (potential `μ1 · (Bb + 1) + μ2 · (Bs + 1)`).
-/

set_option autoImplicit false
set_option maxHeartbeats 0

namespace InitECandidate.Solver.Ssz.Two
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

theorem pot_step {Bb Bs a1 a2 b1 b2 cost : Nat} (_ : Bs ≤ Bb) (h2 : b2 < a2) (h1 : b1 ≤ a1)
    (hc : cost ≤ Bb ∧ b1 < a1 ∨ cost ≤ Bs) :
    1 + cost + (b1 * (Bb + 1) + b2 * (Bs + 1)) ≤ a1 * (Bb + 1) + a2 * (Bs + 1) := by
  have e2 : (b2 + 1) * (Bs + 1) ≤ a2 * (Bs + 1) := Nat.mul_le_mul_right _ h2
  have e1 : b1 * (Bb + 1) ≤ a1 * (Bb + 1) := Nat.mul_le_mul_right _ h1
  rw [Nat.add_mul] at e2
  rcases hc with ⟨hc, h1'⟩ | hc
  · have e1' : (b1 + 1) * (Bb + 1) ≤ a1 * (Bb + 1) := Nat.mul_le_mul_right _ h1'
    rw [Nat.add_mul] at e1'
    omega
  · omega

theorem two_aux {I Big : PanSemStateFiniteExact 64 σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    (μ1 μ2 : PanSemStateFiniteExact 64 σ → Nat) (Bb Bs : Nat) (hBs : Bs ≤ Bb)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hμ1 : ∀ s, μ1 (decClockHOLFinite s) = μ1 s) (hμ2 : ∀ s, μ2 (decClockHOLFinite s) = μ2 s)
    (hbig : Inv.CostP σ X (fun s => I s ∧ CondTrue s c) body Bb)
    (hsmall : Inv.CostP σ X (fun s => I s ∧ CondTrue s c ∧ ¬ Big s) body Bs)
    (hstep : ∀ s0, Hoare σ X (fun t => t = s0 ∧ I s0 ∧ CondTrue s0 c) body
      (fun r t => r = none ∨ r = some .continue →
        I t ∧ μ2 t < μ2 s0 ∧ μ1 t ≤ μ1 s0 ∧ (Big s0 → μ1 t < μ1 s0))) :
    ∀ n (s : PanSemStateFiniteExact 64 σ), InCtx s X → I s → μ1 s * (Bb + 1) + μ2 s * (Bs + 1) < n →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock +
        (μ1 s * (Bb + 1) + μ2 s * (Bs + 1) + Bb + 1) := by
  intro n
  induction n with
  | zero => intro s _ _ h; omega
  | succ n ih =>
      intro s hs hi hΦ hto
      revert hto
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
            have hdecs : InCtx (decClockHOLFinite s) X := hs
            have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by
              simp [decClockHOLFinite]; omega
            have hI' := hclk s hi
            have hc' : CondTrue (decClockHOLFinite s) c := Inv.condTrue_decClock.mpr hcond
            have hctx := inCtx_eval hdecs body
            obtain ⟨cost, hcostP, hdisj⟩ : ∃ cost, Inv.CostP σ X (fun t => t = decClockHOLFinite s) body cost ∧
                (cost ≤ Bb ∧ Big (decClockHOLFinite s) ∨ cost ≤ Bs) := by
              by_cases hB : Big (decClockHOLFinite s)
              · exact ⟨Bb, hbig.pre (fun t _ ht => ht ▸ ⟨hI', hc'⟩), Or.inl ⟨le_refl _, hB⟩⟩
              · exact ⟨Bs, hsmall.pre (fun t _ ht => ht ▸ ⟨hI', hc', hB⟩), Or.inr (le_refl _)⟩
            have hcb : cost ≤ Bb := by rcases hdisj with ⟨h, _⟩ | h <;> omega
            have hhoare := hstep (decClockHOLFinite s)
            rw [hμ1, hμ2] at hhoare
            cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
            | none =>
              simp only []
              intro hto
              have b1 := hcostP _ hdecs rfl (by rw [ho]; simp [Good])
              have hp := hhoare _ hdecs ⟨rfl, hI', hc'⟩ (by rw [ho]; trivial)
              rw [ho] at hp
              obtain ⟨hIt, h2, h1, h1s⟩ := hp (Or.inl rfl)
              have hk := pot_step hBs h2 h1 (by
                rcases hdisj with ⟨h, hB⟩ | h
                · exact Or.inl ⟨h, h1s hB⟩
                · exact Or.inr h)
              have r1 := ih _ hctx hIt (by omega) hto
              omega
            | some r =>
              cases r with
              | «continue» =>
                simp only []
                intro hto
                have b1 := hcostP _ hdecs rfl (by rw [ho]; simp [Good])
                have hp := hhoare _ hdecs ⟨rfl, hI', hc'⟩ (by rw [ho]; trivial)
                rw [ho] at hp
                obtain ⟨hIt, h2, h1, h1s⟩ := hp (Or.inr rfl)
                have hk := pot_step hBs h2 h1 (by
                  rcases hdisj with ⟨h, hB⟩ | h
                  · exact Or.inl ⟨h, h1s hB⟩
                  · exact Or.inr h)
                have r1 := ih _ hctx hIt (by omega) hto
                omega
              | «break» =>
                simp only []
                intro _
                have b1 := hcostP _ hdecs rfl (by rw [ho]; simp [Good])
                (try dsimp only); omega
              | _ =>
                simp only []
                intro hto
                have b1 := hcostP _ hdecs rfl (by rw [ho]; exact hto)
                (try dsimp only); omega
        · intro _; (try dsimp only); omega
      · intro _; (try dsimp only); omega

theorem costP_while_two {I Big : PanSemStateFiniteExact 64 σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    (μ1 μ2 : PanSemStateFiniteExact 64 σ → Nat) (M1 M2 Bb Bs : Nat) (hBs : Bs ≤ Bb)
    (hM1 : ∀ s, μ1 s ≤ M1) (hM2 : ∀ s, μ2 s ≤ M2)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hμ1 : ∀ s, μ1 (decClockHOLFinite s) = μ1 s) (hμ2 : ∀ s, μ2 (decClockHOLFinite s) = μ2 s)
    (hbig : Inv.CostP σ X (fun s => I s ∧ CondTrue s c) body Bb)
    (hsmall : Inv.CostP σ X (fun s => I s ∧ CondTrue s c ∧ ¬ Big s) body Bs)
    (hstep : ∀ s0, Hoare σ X (fun t => t = s0 ∧ I s0 ∧ CondTrue s0 c) body
      (fun r t => r = none ∨ r = some .continue →
        I t ∧ μ2 t < μ2 s0 ∧ μ1 t ≤ μ1 s0 ∧ (Big s0 → μ1 t < μ1 s0))) :
    Inv.CostP σ X I (.while c body) ((M1 + 1) * (Bb + 1) + (M2 + 1) * (Bs + 1)) := by
  intro s hs hi hg
  have h := two_aux (Big := Big) μ1 μ2 Bb Bs hBs hclk hμ1 hμ2 hbig hsmall hstep
    (μ1 s * (Bb + 1) + μ2 s * (Bs + 1) + 1) s hs hi (by omega) hg
  have e1 := Nat.mul_le_mul_right (Bb + 1) (hM1 s)
  have e2 := Nat.mul_le_mul_right (Bs + 1) (hM2 s)
  rw [Nat.succ_mul M1, Nat.succ_mul M2]
  omega

end InitECandidate.Solver.Ssz.Two

#print axioms InitECandidate.Solver.Ssz.Two.costP_while_two
