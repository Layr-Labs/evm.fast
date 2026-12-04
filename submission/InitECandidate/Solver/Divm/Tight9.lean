import InitECandidate.Solver.Divm.Again

/-!
# `divmnu`'s copy-out loops bounded by the digit counts

The two loops of `dmc9` (`j = m - n + 1; while j <+ m { st q + 8 j, 0; j = j + 1 }` and
`i = 0; while i <+ n { st r + 8 i, …; i = i + 1 }`) count up to the locals `m` and `n`, which `Small2` pins to at
most `8`. `costP_while_inc_lowerV` bounds them by `10` and `9` iterations, instead of the `2^35 + 9`
memory-domain bound of `dmc9_cost`.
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

variable {σ : Type}

theorem small2_keepH {P : PanSemStateFiniteExact 64 σ → Prop} {p : ProgHOL 64} (hP : ∀ s, P s → Small2 s)
    (hk1 : keepsB (nm "m") p = true) (hk2 : keepsB (nm "n") p = true) :
    Hoare σ guestCtx P p (fun r t => r = none → Small2 t) := by
  intro s _ hs _ hnone
  obtain ⟨M, N, e1, e2, e3, e4⟩ := hP s hs
  exact ⟨M, N, (keepsB_sound (σ := σ) _ p hk1 s (Or.inl hnone)).trans e1,
    (keepsB_sound (σ := σ) _ p hk2 s (Or.inl hnone)).trans e2, e3, e4⟩

abbrev dmc9T : Nat := 0 + ((9 + 1) * (0 + 1) + (0 + ((8 + 1) * (0 + 1) + 0)))

theorem dmc9_costP : Inv.CostP σ guestCtx Small2 dmc9 dmc9T := by
  unfold dmc9
  refine Inv.costP_seq (R := fun s => Small2 s ∧ ∃ w : BitVec 64, s.locals.lookup (nm "j") = some (.val (.word w)) ∧
      w.toNat ≤ 9) (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun s _ h v hv _ => fun _ => ?_
    obtain ⟨w, rfl, hw⟩ := e_mn s h v hv
    exact ⟨small2_set (by decide) (by decide) h, w, lk_set_self _ _ _, hw⟩
  refine Inv.costP_seq (R := Small2) (costP_while_inc_lowerV (C := 9) (by norm_num) (fun _ h => h)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (B := 0) (by decide_cbv)))
    (small2_keepH (fun _ h => h.1) (by decide_cbv) (by decide_cbv))
    (noContB_sound _ (by decide_cbv)) (stepsB_sound _ true _ (by decide_cbv)) ?_)
    (small2_keepH (fun _ h => h.1) (by decide_cbv) (by decide_cbv)) ?_
  · intro s h z hz
    obtain ⟨M, N, e1, e2, e3, e4⟩ := h
    rw [hz] at e1; cases e1; omega
  refine Inv.costP_seq (R := fun s => Small2 s ∧ ∃ w : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word w)) ∧
      w.toNat ≤ 8) (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun s _ h v hv _ => fun _ => ?_
    rw [ev_cw] at hv; cases hv
    exact ⟨small2_set (by decide) (by decide) h, BitVec.ofNat 64 0, lk_set_self _ _ _, by decide⟩
  refine Inv.costP_seq (R := fun _ => True) (costP_while_inc_lowerV (C := 8) (by norm_num) (fun _ h => h)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (B := 0) (by decide_cbv)))
    (small2_keepH (fun _ h => h.1) (by decide_cbv) (by decide_cbv))
    (noContB_sound _ (by decide_cbv)) (stepsB_sound _ true _ (by decide_cbv)) ?_)
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  · intro s h z hz
    obtain ⟨M, N, e1, e2, e3, e4⟩ := h
    rw [hz] at e2; cases e2; omega

#print axioms dmc9_costP

abbrev bdmExact4 : Nat := (max (0 + ((8 * (aPrice2 + 1)) + 0)) 0 + (1 + 0 + (0 + ((2 ^ 35 + 9) * (0 + 1) + (0 + (0 + (0 + ((2 ^ 35 + 9) * (0 + 1) + (0 + (0 + ((9 * (dBodyP3 + 1)) + dmc9T)))))))))))

theorem bdm_costP4 : Inv.CostP σ guestCtx Small2 dmBody bdmExact4 := by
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
  refine seq_keep2 dmc2_cost (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc3) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc4) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc5) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 dmc6_cost (by decide_cbv) (by decide_cbv) ?_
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

#print axioms bdm_costP4

end InitECandidate.Solver.Divm
