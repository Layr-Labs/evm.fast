import InitECandidate.Solver.Bnm.Rule

/-!
# Loops whose accessed address moves down by a fixed stride

As `Bnm.cost_while_hit`, but the index steps by `-1`, so the hit address `base + i·k` falls by `k`. The measure is
`offset + 1` while the address offset from the domain start is below `L` (and `0` once it wrapped below the start):
at most `L + 1` iterations.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Divm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.AddrDec

variable {σ : Type}

theorem cost_while_hit_dec {c : ExpHOL 64} {base i : MlS} {k : Nat} {body : ProgHOL 64} {B : Nat}
    (hk1 : 1 ≤ k) (hk2 : k ≤ 4096)
    (hb : Cost σ guestCtx body B)
    (hhit : Bnm.HitsAt (σ := σ) base i k body)
    (hsteps : stepsB i false body = true)
    (hkeeps : keepsB base body = true) :
    Cost σ guestCtx (.while c body) ((2 ^ 35 + 9) * (B + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  have hkN : (BitVec.ofNat 64 k).toNat = k := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  let Lw := L + alignSlack 64
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match strideAddr base i k s with
    | some w => if (w - lo).toNat < Lw then (w - lo).toNat + 1 else 0
    | none => 0
  refine Cost.mono (cost_while μ Lw hb (fun s _ _ => ?_) ?_) ?_
  · simp only [μ]; split
    · split <;> omega
    · omega
  · intro s hs _ _ hexit
    obtain ⟨R, I, hR, hI, hm⟩ := hhit (decClockHOLFinite s) hs hexit
    have hoff := hit_offset hdom hLs hm
    have hR' := keepsB_sound (σ := σ) base _ hkeeps (decClockHOLFinite s)
      (by rcases hexit with h | h <;> simp [LoopExit, h])
    have hI' := stepsB_sound (σ := σ) i false _ hsteps (decClockHOLFinite s) I hI hexit
    have hw0 : strideAddr base i k s = some (R + I * BitVec.ofNat 64 k) := by
      unfold strideAddr wordLocal
      rw [show s.locals.lookup base = (decClockHOLFinite s).locals.lookup base from rfl,
        show s.locals.lookup i = (decClockHOLFinite s).locals.lookup i from rfl, hR, hI]
    have hw1 : strideAddr base i k (evaluateHOLFiniteState (decClockHOLFinite s) body).2 =
        some (R + I * BitVec.ofNat 64 k - BitVec.ofNat 64 k) := by
      unfold strideAddr wordLocal
      rw [hR', hR, hI']
      simp only [stepFun, Bool.false_eq_true, if_false]
      congr 1
      have h : (I - 1) * BitVec.ofNat 64 k + BitVec.ofNat 64 k = I * BitVec.ofNat 64 k := by
        calc (I - 1) * BitVec.ofNat 64 k + BitVec.ofNat 64 k
            = (I - 1) * BitVec.ofNat 64 k + 1 * BitVec.ofNat 64 k := by simp
          _ = (I - 1 + 1) * BitVec.ofNat 64 k := by rw [BitVec.add_mul]
          _ = I * BitVec.ofNat 64 k := by rw [BitVec.sub_add_cancel]
      rw [← h, ← BitVec.add_assoc, BitVec.add_sub_cancel]
    simp only [μ, hw0, hw1]
    rw [if_pos hoff]
    split
    · rename_i hlt
      have : (R + I * BitVec.ofNat 64 k - BitVec.ofNat 64 k - lo).toNat + k =
          (R + I * BitVec.ofNat 64 k - lo).toNat ∨
          (R + I * BitVec.ofNat 64 k - lo).toNat < k := by
        by_cases hge : k ≤ (R + I * BitVec.ofNat 64 k - lo).toNat
        · left
          have e : R + I * BitVec.ofNat 64 k - BitVec.ofNat 64 k - lo =
              (R + I * BitVec.ofNat 64 k - lo) - BitVec.ofNat 64 k := by
            rw [BitVec.sub_sub, BitVec.sub_sub, BitVec.add_comm (BitVec.ofNat 64 k) lo]
          rw [e, BitVec.toNat_sub_of_le (by rw [BitVec.le_def, hkN]; exact hge), hkN]
          omega
        · right; omega
      rcases this with h | h
      · omega
      · exfalso
        have e : R + I * BitVec.ofNat 64 k - BitVec.ofNat 64 k - lo =
            (R + I * BitVec.ofNat 64 k - lo) - BitVec.ofNat 64 k := by
          rw [BitVec.sub_sub, BitVec.sub_sub, BitVec.add_comm (BitVec.ofNat 64 k) lo]
        rw [e, BitVec.toNat_sub, hkN] at hlt
        have := (R + I * BitVec.ofNat 64 k - lo).isLt
        rw [Nat.mod_eq_of_lt (by omega)] at hlt
        omega
    · omega
  · exact Nat.mul_le_mul_right _ (by simp only [Lw]; rw [hsl]; omega)

#print axioms cost_while_hit_dec

end InitECandidate.Solver.Divm
