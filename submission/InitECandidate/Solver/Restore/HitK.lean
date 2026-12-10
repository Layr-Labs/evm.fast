import InitECandidate.Solver.Restore.Hit
import InitECandidate.Solver.Walk.HtabSet3
import InitECandidate.Solver.Walk.HFind23

/-!
# `state_restore`'s journal loop, bounded by the memory domain divided by the stride

`cost_while_hitA_decK` is `cost_while_hitA_dec` with the measure `(w - lo) / k + 1` instead of
`(w - lo) + 1`: every completed iteration moves the hit address `k` bytes down, so the loop runs at most
`(2^35 + 8) / k + 2` times. For the journal (`k = 32`) that is `2^30 + 2` iterations instead of `2^35 + 9`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Restore
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.AddrDec

variable {σ : Type}

theorem cost_while_hitA_decK {c : ExpHOL 64} {body : ProgHOL 64} {B k : Nat}
    (addr : PanSemStateFiniteExact 64 σ → Option (BitVec 64))
    (hk1 : 1 ≤ k) (hk2 : k ≤ 4096)
    (hb : Cost σ guestCtx body B)
    (hdecA : ∀ s, addr (decClockHOLFinite s) = addr s)
    (hacc : ∀ t, InCtx t guestCtx → Completes t body →
      ∃ w, addr t = some w ∧ Hit guestCtx.memaddrs w ∧
        addr (evaluateHOLFiniteState t body).2 = some (w - BitVec.ofNat 64 k)) :
    Cost σ guestCtx (.while c body) (((2 ^ 35 + 8) / k + 2) * (B + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  have hkN : (BitVec.ofNat 64 k).toNat = k := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  let Lw := L + alignSlack 64
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match addr s with
    | some w => if (w - lo).toNat < Lw then (w - lo).toNat / k + 1 else 0
    | none => 0
  have hkp : 0 < k := by omega
  have hLw : Lw ≤ 2 ^ 35 + 8 := by simp only [Lw]; rw [hsl]; omega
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
    obtain ⟨w, hw, hm, hw1⟩ := hacc (decClockHOLFinite s) hs hexit
    have hoff := hit_offset hdom hLs hm
    rw [hdecA] at hw
    simp only [μ, hw, hw1]
    rw [if_pos hoff]
    split
    · rename_i hlt
      have e : w - BitVec.ofNat 64 k - lo = (w - lo) - BitVec.ofNat 64 k := by
        rw [BitVec.sub_sub, BitVec.sub_sub, BitVec.add_comm (BitVec.ofNat 64 k) lo]
      by_cases hge : k ≤ (w - lo).toNat
      · rw [e, BitVec.toNat_sub_of_le (by rw [BitVec.le_def, hkN]; exact hge), hkN]
        have h1 : ((w - lo).toNat - k + k) / k = ((w - lo).toNat - k) / k + 1 :=
          Nat.add_div_right _ hkp
        rw [Nat.sub_add_cancel hge] at h1
        omega
      · exfalso
        rw [e, BitVec.toNat_sub, hkN] at hlt
        have := (w - lo).isLt
        rw [Nat.mod_eq_of_lt (by omega)] at hlt
        omega
    · exact Nat.succ_pos _

abbrev restoreP3 : Nat := ((2 ^ 35 + 8) / 32 + 2) * (0 + max (1 + setP + 0) (1 + delP + 0) + 1) + 0

private theorem restore_cost_of {Bset Bdel : Nat}
    (hset : CalleeCost σ guestCtx (nm "htab_set") Bset)
    (hdel : CalleeCost σ guestCtx (nm "htab_del") Bdel) :
    CalleeCost σ guestCtx (nm "state_restore")
      (((2 ^ 35 + 8) / 32 + 2) * (0 + max (1 + Bset + 0) (1 + Bdel + 0) + 1) + 0) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := lookupCode_one code_state_restore hl
  have hb : Cost σ guestCtx restoreLoopBody (0 + max (1 + Bset + 0) (1 + Bdel + 0)) :=
    cost_seq (cost_assign _ _ _) (cost_dec (cost_dec (cost_dec (cost_ite
      (cost_call (Bh := 0) hset (by intro _ _ _ _ h; cases h))
      (cost_call (Bh := 0) hdel (by intro _ _ _ _ h; cases h))))))
  exact cost_seq (cost_while_hitA_decK (c := restoreCond) rAddr (k := 32) (by decide) (by decide) hb
    (fun _ => rfl) restore_acc) (cost_return _)

theorem restore_cost3 : CalleeCost σ guestCtx (nm "state_restore") restoreP3 :=
  restore_cost_of (InitECandidate.Solver.Tight.tFind_cost (by decide_cbv))
    (InitECandidate.Solver.Tight.tFind_cost (by decide_cbv))

abbrev restoreWalkPrice : Nat := 193690813375245713856

theorem restore_walk_cost : CalleeCost σ guestCtx (nm "state_restore") restoreWalkPrice := by
  have hdel : CalleeCost σ guestCtx (nm "htab_del") 44023414832 :=
    Walk.hFind23_cost (by decide_cbv)
  exact (restore_cost_of Walk.hs_cost3 hdel).mono' (by decide +kernel)

end InitECandidate.Solver.Restore

#eval InitECandidate.Solver.Restore.restoreP3
#print axioms InitECandidate.Solver.Restore.restore_cost3
