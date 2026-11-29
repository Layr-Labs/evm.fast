import InitECandidate.Solver.Divm.Cost
import InitECandidate.Solver.Improvements.ModexpLocalRules
import InitECandidate.Solver.Improvements.BoundedCountdown

/-!
# `divmnu` with small digit counts

From an entry with `n ≤ m ≤ 8` (the digit counts of `u256_divmod`'s operands), the two countdown loops of
`divmnu` start at `j := m ≤ 8` (single-digit divisor) and `j := m - n + 1 ≤ 9` (Knuth D main loop); neither loop
body assigns `m` or `n`, so `BoundedCountdown.loop_cost` bounds them by `8` and `9` iterations instead of the
memory-domain bound `2 ^ 35 + 9` (`bdm_costP`). The other loops keep the stage-5 bounds.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

/-- `n ≤ m ≤ 8` in the locals. -/
def Small2 (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ M N : BitVec 64, s.locals.lookup (nm "m") = some (.val (.word M)) ∧
    s.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ M.toNat ∧ M.toNat ≤ 8

theorem small2_set {s : PanSemStateFiniteExact 64 σ} {x : MlS} {v : ValueHOL 64}
    (hm : x ≠ nm "m") (hn : x ≠ nm "n") (h : Small2 s) : Small2 (setVarHOLFinite x v s) := by
  obtain ⟨M, N, h1, h2, h3, h4⟩ := h
  refine ⟨M, N, ?_, ?_, h3, h4⟩
  · rw [TxAl.lk_setVar_ne hm]; exact h1
  · rw [TxAl.lk_setVar_ne hn]; exact h2

theorem seq_keep2 {p q : ProgHOL 64} {b k : Nat}
    (hp : Cost σ guestCtx p b) (hkm : keepsB (nm "m") p = true) (hkn : keepsB (nm "n") p = true)
    (hq : Inv.CostP σ guestCtx Small2 q k) :
    Inv.CostP σ guestCtx Small2 (.seq p q) (b + k) := by
  refine Inv.costP_seq (Inv.costP_of_cost hp) ?_ hq
  intro s _ h _ hn
  have h1 := keepsB_sound (σ := σ) (nm "m") p hkm s (Or.inl hn)
  have h2 := keepsB_sound (σ := σ) (nm "n") p hkn s (Or.inl hn)
  obtain ⟨M, N, e1, e2, e3, e4⟩ := h
  exact ⟨M, N, by rw [h1]; exact e1, by rw [h2]; exact e2, e3, e4⟩

theorem dec_keep2 {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {q : ProgHOL 64} {k : Nat}
    (hm : x ≠ nm "m") (hn : x ≠ nm "n") (hq : Inv.CostP σ guestCtx Small2 q k) :
    Inv.CostP σ guestCtx Small2 (.dec x sh e q) k := by
  refine Inv.costP_dec fun s _ h v _ _ => Inv.CostP.pre hq ?_
  rintro t _ rfl
  exact small2_set hm hn h

theorem decCall_keep2 {x f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {q : ProgHOL 64} {b k : Nat}
    (hm : x ≠ nm "m") (hn : x ≠ nm "n") (hf : CalleeCost σ guestCtx f b)
    (hq : Inv.CostP σ guestCtx Small2 q k) :
    Inv.CostP σ guestCtx Small2 (.decCall x sh f args q) (1 + b + k) := by
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hf)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s _ h vs hvs cl v st hR hst hsh
  apply Inv.CostP.pre hq
  rintro t _ rfl
  obtain ⟨M, N, e1, e2, e3, e4⟩ := h
  refine ⟨M, N, ?_, ?_, e3, e4⟩
  · rw [TxAl.lk_setVar_ne hm]; exact e1
  · rw [TxAl.lk_setVar_ne hn]; exact e2

/-- After `j := e`, the counter is at most `c`. -/
theorem assign_small {e : ExpHOL 64} {c : Nat}
    (he : ∀ s : PanSemStateFiniteExact 64 σ, Small2 s → ∀ v, ev s e = some v →
      ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ c) :
    Hoare σ guestCtx Small2 (.assign .local (nm "j") e)
      (fun r t => r = none → wordOf t (nm "j") ≤ c) := by
  refine InitECandidate.Solver.Spec.hoare_assign fun s _ h v hv _ => ?_
  intro _
  obtain ⟨w, rfl, hw⟩ := he s h v hv
  simpa [wordOf, setVarHOLFinite, FUPDATE, HolFiniteMapExact.lookup_update] using hw

theorem e_m (s : PanSemStateFiniteExact 64 σ) (h : Small2 s) (v : ValueHOL 64)
    (hv : ev s (ExpHOL.var .local (nm "m")) = some v) : ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ 8 := by
  obtain ⟨M, N, e1, -, -, e4⟩ := h
  have : ev s (ExpHOL.var .local (nm "m")) = some (.val (.word M)) := e1
  rw [this] at hv; cases hv
  exact ⟨M, rfl, e4⟩

theorem e_mn (s : PanSemStateFiniteExact 64 σ) (h : Small2 s) (v : ValueHOL 64)
    (hv : ev s (ExpHOL.op .add [ExpHOL.op .sub [ExpHOL.var .local (nm "m"), ExpHOL.var .local (nm "n")], (cw 1)]) = some v) :
    ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ 9 := by
  obtain ⟨M, N, e1, e2, e3, e4⟩ := h
  have h1 : ev s (ExpHOL.var .local (nm "m")) = some (.val (.word M)) := e1
  have h2 : ev s (ExpHOL.var .local (nm "n")) = some (.val (.word N)) := e2
  rw [ev_add2 (ev_sub2 h1 h2) (ev_cw s 1)] at hv
  cases hv
  refine ⟨_, rfl, ?_⟩
  have hM : M.toNat < 2 ^ 64 := M.isLt
  rw [BitVec.toNat_add, BitVec.toNat_sub]
  simp only [BitVec.toNat_ofNat]
  have : (2 ^ 64 - N.toNat + M.toNat) % 2 ^ 64 = M.toNat - N.toNat := by
    rw [show 2 ^ 64 - N.toNat + M.toNat = (M.toNat - N.toNat) + 2 ^ 64 by omega, Nat.add_mod_right,
      Nat.mod_eq_of_lt (by omega)]
  rw [this, Nat.mod_eq_of_lt (by omega)]
  omega

/-- The single-digit-divisor branch. -/
theorem chunk0_costP : Inv.CostP σ guestCtx Small2 dmc0 (max (0 + ((8 * (aPrice + 1)) + 0)) 0) := by
  unfold dmc0
  refine Inv.costP_ite ?_ (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dma0) (B := 0) (by decide_cbv)))
  refine Inv.CostP.pre (dec_keep2 (by decide) (by decide) (dec_keep2 (by decide) (by decide) ?_)) (fun s _ h => h.1)
  refine Inv.costP_seq (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dma1) (B := 0) (by decide_cbv)))
    (assign_small (c := 8) e_m) ?_
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dma2) (B := 0) (by decide_cbv)))
  exact BoundedCountdown.loop_cost (cap := 8) (nonzero_lower_zero _)
    (stepsB_sound _ false aBody (by decide_cbv)) aBody_cost

abbrev bdmExact : Nat := (max (0 + ((8 * (aPrice + 1)) + 0)) 0 + (1 + 0 + (0 + (18446744073709551617 + (0 + (0 + (0 + (18446744073709551617 + (0 + (0 + ((9 * (dPrice + 1)) + 36893488147419103234)))))))))))

theorem bdm_costP : Inv.CostP σ guestCtx Small2 dmBody bdmExact := by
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
  refine seq_keep2 (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc2) (B := 18446744073709551617) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc3) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc4) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc5) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc6) (B := 18446744073709551617) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc7) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine dec_keep2 (by decide) (by decide) (dec_keep2 (by decide) (by decide) ?_)
  refine Inv.costP_seq (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc8) (B := 0) (by decide_cbv)))
    (assign_small (c := 9) e_mn) ?_
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc9) (B := 36893488147419103234) (by decide_cbv)))
  exact BoundedCountdown.loop_cost (cap := 9) (nonzero_lower_zero _)
    (stepsB_sound _ false dBody steps_j) dBody_cost

#print axioms bdm_costP

end InitECandidate.Solver.Divm
