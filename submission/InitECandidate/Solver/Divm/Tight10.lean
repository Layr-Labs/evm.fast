import InitECandidate.Solver.Divm.Tight9

/-!
# `divmnu`'s normalisation loops counted by the 8-byte stride

`cost_while_hit_decK` is `cost_while_hit_dec` with the measure `offset / k + 1`: each completed iteration lowers
the hit address `base + i·k` by `k`, so the loop runs at most `(2^35 + 8) / k + 2` times. For the normalisation
loops `dmc2`, `dmc6` (`k = 8`) that is `2^32 + 3` iterations instead of `2^35 + 9`. `bdm_costP5` is `bdm_costP4`
with these two loop bounds.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.AddrDec

variable {σ : Type}

theorem cost_while_hit_decK {c : ExpHOL 64} {base i : MlS} {k : Nat} {body : ProgHOL 64} {B : Nat}
    (hk1 : 1 ≤ k) (hk2 : k ≤ 4096)
    (hb : Cost σ guestCtx body B)
    (hhit : Bnm.HitsAt (σ := σ) base i k body)
    (hsteps : stepsB i false body = true)
    (hkeeps : keepsB base body = true) :
    Cost σ guestCtx (.while c body) (((2 ^ 35 + 8) / k + 2) * (B + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  have hkN : (BitVec.ofNat 64 k).toNat = k := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  have hkp : 0 < k := by omega
  let Lw := L + alignSlack 64
  have hLw : Lw ≤ 2 ^ 35 + 8 := by simp only [Lw]; rw [hsl]; omega
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match strideAddr base i k s with
    | some w => if (w - lo).toNat < Lw then (w - lo).toNat / k + 1 else 0
    | none => 0
  refine Cost.mono (cost_while μ ((2 ^ 35 + 8) / k + 1) hb (fun s _ _ => ?_) ?_) (le_refl _)
  · simp only [μ]; split
    · rename_i w _
      split
      · rename_i hlt
        have : (w - lo).toNat / k ≤ (2 ^ 35 + 8) / k := Nat.div_le_div_right (by omega)
        omega
      · exact Nat.zero_le _
    · exact Nat.zero_le _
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
      have e : R + I * BitVec.ofNat 64 k - BitVec.ofNat 64 k - lo =
          (R + I * BitVec.ofNat 64 k - lo) - BitVec.ofNat 64 k := by
        rw [BitVec.sub_sub, BitVec.sub_sub, BitVec.add_comm (BitVec.ofNat 64 k) lo]
      by_cases hge : k ≤ (R + I * BitVec.ofNat 64 k - lo).toNat
      · rw [e, BitVec.toNat_sub_of_le (by rw [BitVec.le_def, hkN]; exact hge), hkN]
        have h1 : ((R + I * BitVec.ofNat 64 k - lo).toNat - k + k) / k =
            ((R + I * BitVec.ofNat 64 k - lo).toNat - k) / k + 1 := Nat.add_div_right _ hkp
        rw [Nat.sub_add_cancel hge] at h1
        omega
      · exfalso
        rw [e, BitVec.toNat_sub, hkN] at hlt
        have := (R + I * BitVec.ofNat 64 k - lo).isLt
        rw [Nat.mod_eq_of_lt (by omega)] at hlt
        omega
    · exact Nat.succ_pos _

theorem dmc2_costK : Cost σ guestCtx dmc2 (((2 ^ 35 + 8) / 8 + 2) * (0 + 1)) :=
  cost_while_hit_decK (base := nm "vn") (i := nm "i") (k := 8) (by decide) (by decide)
    (InitECandidate.Solver.Tight.cost_guest_costAP (p := wb dmc2) (by decide_cbv))
    (Bnm.stBody_hits (σ := σ) (fun t x h => Bnm.val_and t _ _ x h)) (by decide_cbv) (by decide_cbv)

theorem dmc6_costK : Cost σ guestCtx dmc6 (((2 ^ 35 + 8) / 8 + 2) * (0 + 1)) :=
  cost_while_hit_decK (base := nm "un") (i := nm "i") (k := 8) (by decide) (by decide)
    (InitECandidate.Solver.Tight.cost_guest_costAP (p := wb dmc6) (by decide_cbv))
    (Bnm.stBody_hits (σ := σ) (fun t x h => Bnm.val_and t _ _ x h)) (by decide_cbv) (by decide_cbv)

abbrev bdmExact5 : Nat := (max (0 + ((8 * (aPrice2 + 1)) + 0)) 0 + (1 + 0 + (0 + (((2 ^ 35 + 8) / 8 + 2) * (0 + 1) + (0 + (0 + (0 + (((2 ^ 35 + 8) / 8 + 2) * (0 + 1) + (0 + (0 + ((9 * (dBodyP3 + 1)) + dmc9T)))))))))))

theorem bdm_costP5 : Inv.CostP σ guestCtx Small2 dmBody bdmExact5 := by
  unfold dmBody
  refine dec_keep2 (by decide) (by decide) (dec_keep2 (by decide) (by decide) ?_)
  refine Inv.costP_seq (R := Small2) chunk0_costP ?_ ?_
  · intro s _ h _ hn
    have h1 := keepsB_sound (σ := σ) (nm "m") dmc0 (by decide_cbv) s (Or.inl hn)
    have h2 := keepsB_sound (σ := σ) (nm "n") dmc0 (by decide_cbv) s (Or.inl hn)
    obtain ⟨M, N, e1, e2, e3, e4⟩ := h
    exact ⟨M, N, h1.trans e1, h2.trans e2, e3, e4⟩
  refine dec_keep2 (by decide) (by decide) (dec_keep2 (by decide) (by decide) ?_)
  refine decCall_keep2 (by decide) (by decide)
    (calleeCost_of_tbl (B := 0) (Shards.finalState_sound_guest (σ := σ)).1 (by rfl)) ?_
  refine seq_keep2 (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc1) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 dmc2_costK (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc3) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc4) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc5) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 dmc6_costK (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc7) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine dec_keep2 (by decide) (by decide) (dec_keep2 (by decide) (by decide) ?_)
  refine Inv.costP_seq (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc8) (B := 0) (by decide_cbv)))
    (assign_small2 (c := 9) e_mn) ?_
  refine Inv.costP_seq (R := Small2) ?_ (small2_keepH (fun _ h => h.1) (by decide_cbv) (by decide_cbv))
    dmc9_costP
  exact loop_costP (I := Small2) (cap := 9) (nonzero_lower_zero _)
    (stepsB_sound _ false dBody steps_j) (fun _ h => h) (Inv.CostP.pre dBody_costP3 (fun _ _ h => h.1)) (by
      intro s _ ⟨h, _⟩ _ hn
      have hn' : LoopExit (evaluateHOLFiniteState s dBody).1 := by
        rcases hn with h | h <;> simp [LoopExit, h]
      have h1 := keepsB_sound (σ := σ) (nm "m") dBody (by decide_cbv) s hn'
      have h2 := keepsB_sound (σ := σ) (nm "n") dBody (by decide_cbv) s hn'
      obtain ⟨M, N, e1, e2, e3, e4⟩ := h
      exact ⟨M, N, by rw [h1]; exact e1, by rw [h2]; exact e2, e3, e4⟩)

#print axioms bdm_costP5

end InitECandidate.Solver.Divm

#eval InitECandidate.Solver.Divm.bdmExact5
