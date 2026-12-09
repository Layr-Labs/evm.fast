import InitECandidate.Solver.Bnm.BalE

/-!
# Stride-divided domain loop bounds (`HitDiv`)

Strengthens `Bnm.cost_while_hit` and `Bnm.cost_while_hitX` from `(2 ^ 35 + 9) * (B + 1)` to
`((2 ^ 35 + 8) / k + 2) * (B + 1)` by using the measure `(Lw - 1 - (w - lo).toNat) / k + 1`
(the increasing-address counterpart of `Restore.cost_while_hitA_decK`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.TxAl
open InitECandidate.Solver.AddrDec

variable {σ : Type} {X : Ctx 64}

/-- Increasing-address stride-divided domain loop bound for any `DomBounded X`. -/
theorem cost_while_hitX_div (hX : DomBounded X) {c : ExpHOL 64} {base i : MlS} {k : Nat}
    {body : ProgHOL 64} {B : Nat} (hk1 : 1 ≤ k) (hk2 : k ≤ 4096)
    (hb : Cost σ X body B)
    (hhit : HitsAtX (σ := σ) X base i k body)
    (hsteps : stepsB i true body = true)
    (hkeeps : keepsB base body = true) :
    Cost σ X (.while c body) (((2 ^ 35 + 8) / k + 2) * (B + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := hX
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  have hkN : (BitVec.ofNat 64 k).toNat = k := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  let Lw := L + alignSlack 64
  let addr := strideAddr (σ := σ) base i k
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match addr s with
    | some w => if (w - lo).toNat < Lw then (Lw - 1 - (w - lo).toNat) / k + 1 else 0
    | none => 0
  have hkp : 0 < k := by omega
  have hLw : Lw ≤ 2 ^ 35 + 8 := by simp only [Lw]; rw [hsl]; omega
  refine Cost.mono (cost_while μ ((2 ^ 35 + 8) / k + 1) hb (fun s _ _ => ?_) ?_) (le_refl _)
  · simp only [μ]; split
    · rename_i w _
      split
      · rename_i hlt
        have : (Lw - 1 - (w - lo).toNat) / k ≤ (2 ^ 35 + 8) / k := Nat.div_le_div_right (by omega)
        omega
      · exact Nat.zero_le _
    · exact Nat.zero_le _
  · intro s hs _ _ hexit
    obtain ⟨R, I, hR, hI, hm⟩ := hhit (decClockHOLFinite s) hs hexit
    have hw : addr (decClockHOLFinite s) = some (R + I * BitVec.ofNat 64 k) := by
      unfold addr strideAddr wordLocal; rw [hR, hI]
    have hw0 : addr s = some (R + I * BitVec.ofNat 64 k) := hw
    have hoff := hit_offset hdom hLs hm
    have hI' := stepsB_sound (σ := σ) i true _ hsteps (decClockHOLFinite s) I hI hexit
    have hR' := keepsB_sound (σ := σ) base _ hkeeps (decClockHOLFinite s)
      (by rcases hexit with h | h <;> simp [LoopExit, h])
    have hw1 : addr (evaluateHOLFiniteState (decClockHOLFinite s) body).2 =
        some ((R + I * BitVec.ofNat 64 k) + BitVec.ofNat 64 k) := by
      unfold addr strideAddr wordLocal
      rw [hR', hR, hI']
      simp only [stepFun, if_true]
      congr 1
      rw [BitVec.add_mul, BitVec.add_assoc]
      congr 2; simp
    simp only [μ, hw0, hw1]
    rw [if_pos hoff]
    set w := R + I * BitVec.ofNat 64 k
    have e : w + BitVec.ofNat 64 k - lo = (w - lo) + BitVec.ofNat 64 k := by bv_omega
    have hadd_lt : (w - lo).toNat + k < 2 ^ 64 := by unfold addrStepMax at hL; omega
    have htoNat : (w + BitVec.ofNat 64 k - lo).toNat = (w - lo).toNat + k := by
      rw [e, BitVec.toNat_add, hkN, Nat.mod_eq_of_lt hadd_lt]
    split
    · rename_i hlt
      rw [htoNat] at hlt ⊢
      have hge : k ≤ Lw - 1 - (w - lo).toNat := by omega
      have hsub : Lw - 1 - ((w - lo).toNat + k) = (Lw - 1 - (w - lo).toNat) - k := by omega
      rw [hsub]
      have h1 : ((Lw - 1 - (w - lo).toNat) - k + k) / k =
          ((Lw - 1 - (w - lo).toNat) - k) / k + 1 := Nat.add_div_right _ hkp
      rw [Nat.sub_add_cancel hge] at h1
      omega
    · exact Nat.succ_pos _

/-- Guest-context specialization of `cost_while_hitX_div`. -/
theorem cost_while_hit_div {c : ExpHOL 64} {base i : MlS} {k : Nat} {body : ProgHOL 64} {B : Nat}
    (hk1 : 1 ≤ k) (hk2 : k ≤ 4096)
    (hb : Cost σ guestCtx body B)
    (hhit : HitsAt (σ := σ) base i k body)
    (hsteps : stepsB i true body = true)
    (hkeeps : keepsB base body = true) :
    Cost σ guestCtx (.while c body) (((2 ^ 35 + 8) / k + 2) * (B + 1)) :=
  cost_while_hitX_div guestCtx_bounded hk1 hk2 hb hhit hsteps hkeeps

#print axioms cost_while_hitX_div
#print axioms cost_while_hit_div

end InitECandidate.Solver.Bnm
