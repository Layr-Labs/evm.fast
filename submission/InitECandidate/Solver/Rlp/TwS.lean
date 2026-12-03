import InitECandidate.Solver.Rlp.Tw
import InitECandidate.Solver.KeyL.Memeq
import InitECandidate.Solver.SortAddr.Base
import InitECandidate.Solver.Band.Rules

/-!
# `trie_walk` with short `memeq` calls

`trie_walk(node, nibs, nlen)` keeps `pos ≤ nlen`:
* an extension step adds `sl` only after the test `sl ≤ nlen - pos`;
* a branch step adds one only when `pos ≠ nlen`.

With `nlen ≤ 64` (as in `trie_lookup`), both `memeq` calls therefore compare at most 64 bytes:
* the leaf call passes `rl` with `rl = nlen - pos`;
* the extension call passes `sl ≤ nlen - pos`.

So they take the short price `Bm` (`memeq_small`) instead of the table price
`137438953508`. `tw_callee'` is `Rlp.tw_callee` with this body price.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Rlp
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.SortAddr (Lk lk_upd lk_res lk_new ev_lk)

variable {σ : Type}

/-- The position invariant of the walk. -/
def TI (m : HolFiniteMapExact MlS (ValueHOL 64)) : Prop :=
  ∃ P N : BitVec 64, Lk (nm "pos") P m ∧ Lk (nm "nlen") N m ∧ P.toNat ≤ N.toNat ∧ N.toNat ≤ 64

theorem ti_upd {m : HolFiniteMapExact MlS (ValueHOL 64)} {x : MlS} {w : ValueHOL 64}
    (h1 : x ≠ nm "pos") (h2 : x ≠ nm "nlen") (h : TI m) : TI (m.update (x, w)) :=
  let ⟨P, N, hp, hn, h3, h4⟩ := h; ⟨P, N, lk_upd h1 hp, lk_upd h2 hn, h3, h4⟩

theorem ti_res {m : HolFiniteMapExact MlS (ValueHOL 64)} {x : MlS} {o : Option (ValueHOL 64)}
    (h1 : x ≠ nm "pos") (h2 : x ≠ nm "nlen") (h : TI m) : TI (m.resVarEq (x, o)) :=
  let ⟨P, N, hp, hn, h3, h4⟩ := h; ⟨P, N, lk_res h1 hp, lk_res h2 hn, h3, h4⟩

theorem sub_small {P N : BitVec 64} (h : P.toNat ≤ N.toNat) : (N - P).toNat = N.toNat - P.toNat := by
  rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; exact h)]

/-- The third argument of a three-argument call is the value of the third expression. -/
theorem evs3_third {s : PanSemStateFiniteExact 64 σ} {a b c : ExpHOL 64} {vs : List (ValueHOL 64)}
    (h : evs s [a, b, c] = some vs) : ∃ v, ev s c = some v ∧ vs[2]? = some v := by
  obtain ⟨v1, r1, rfl, -, h1⟩ := evs_cons_inv h
  obtain ⟨v2, r2, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨v3, r3, rfl, h3, h4⟩ := evs_cons_inv h2
  exact ⟨v3, h3, rfl⟩

/-! ## The body cost under `TI` -/

theorem leaf_costP {Bm : Nat} (hm : Inv.CalleeCostP σ guestCtx (nm "memeq") KeyL.EqPre Bm) :
    Inv.CostP σ guestCtx (fun s => TI s.locals) twLeaf (1 + Bm + 1 + 1) := by
  unfold twLeaf
  refine Inv.costP_dec fun s _ hT v _ _ => ?_
  refine (Inv.costP_seq (Ba := 1 + Bm + 1) (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))).mono (by omega)
  refine (Inv.costP_ite (Ba := 1 + Bm + 1) ?_ (Inv.costP_of_cost cost_skip)).mono (by omega)
  refine Band.costP_decCall (Pre := KeyL.EqPre) (Bk := 1) hm ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)).mono
      (by omega))
  rintro t _ ⟨rfl, hc⟩ vs hvs callee
  obtain ⟨P, N, hp, hn, hPN, hN⟩ := hT
  obtain ⟨w3, hw3, h3⟩ := evs3_third hvs
  obtain ⟨w, hw, hw0⟩ := hc
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
  have hy' := ev_sub2 (s := setVarHOLFinite (nm "rl") v s)
    (ev_lk (lk_upd (by decide) hn)) (ev_lk (lk_upd (by decide) hp))
  rw [hy'] at hy
  cases hy
  rw [hx] at hw3
  cases hw3
  refine ⟨x, h3, ?_⟩
  have : x = N - P := by simpa [wordCmpHOL] using hxy
  rw [this, sub_small hPN]
  omega

theorem ext_costP {Bm : Nat} (hm : Inv.CalleeCostP σ guestCtx (nm "memeq") KeyL.EqPre Bm) :
    Inv.CostP σ guestCtx (fun s => TI s.locals) twExt (1 + Bm + 1) := by
  unfold twExt
  refine Inv.costP_dec fun s _ hT v _ _ => ?_
  obtain ⟨P, N, hp, hn, hPN, hN⟩ := hT
  refine (Inv.costP_seq (Ba := 0) (Bb := 1 + Bm + 1) (R := fun t => t = setVarHOLFinite (nm "sl") v s ∧
      ev t (.cmp .lower (.op .sub [lv (nm "nlen"), lv (nm "pos")]) (lv (nm "sl"))) =
        some (.val (.word 0)))
    ((Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)).mono (by omega)) ?_ ?_).mono (by omega)
  · refine hoare_ite (hoare_return fun _ _ _ _ _ h => by simp at h) ?_
    exact hoare_skip fun t _ h _ => h
  refine Band.costP_decCall (Pre := KeyL.EqPre) (Bk := 1) hm ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => (Inv.costP_of_cost
      (cost_seq (cost_ite (cost_return _) cost_skip) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))).mono
        (by omega))
  rintro t _ ⟨rfl, hc⟩ vs hvs callee
  obtain ⟨w3, hw3, h3⟩ := evs3_third hvs
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
  have hx' := ev_sub2 (s := setVarHOLFinite (nm "sl") v s)
    (ev_lk (lk_upd (by decide) hn)) (ev_lk (lk_upd (by decide) hp))
  rw [hx'] at hx
  cases hx
  rw [hy] at hw3
  cases hw3
  refine ⟨y, h3, ?_⟩
  have := sub_small hPN
  simp [wordCmpHOL, BitVec.lt_def] at hxy
  omega

theorem twBody_costP {Bf Bm : Nat} (hf : CalleeCost σ guestCtx (nm "mpt_fail") Bf)
    (hm : Inv.CalleeCostP σ guestCtx (nm "memeq") KeyL.EqPre Bm) :
    Inv.CostP σ guestCtx (fun s => TI s.locals) twLoopBody (1 + Bf + ((1 + Bm + 2) + (1 + Bm + 1))) := by
  unfold twLoopBody
  refine Inv.costP_dec fun s _ hT v _ _ => ?_
  have hT' : TI (setVarHOLFinite (nm "k") v s).locals := ti_upd (by decide) (by decide) hT
  refine Inv.costP_seq (Ba := 1 + Bf) (R := fun t => TI t.locals)
    ((Inv.costP_of_cost (cost_ite (cost_call (Bh := 0) hf (fun _ _ _ _ h => by simp at h)) cost_skip)).mono
      (by omega)) ?_ ?_
  · refine hoare_pre (P := fun t => TI t.locals) ?_ (fun t _ h => by subst h; exact hT')
    refine hoare_ite ?_ (hoare_skip fun t _ h _ => h.1)
    exact hoare_callD (funSpec_true _) fun t _ h _ _ _ _ _ _ _ => fun _ => h.1
  refine Inv.costP_seq (Ba := 1 + Bm + 2) (R := fun t => TI t.locals)
    ((Inv.costP_ite (Inv.CostP.pre (leaf_costP hm) (fun t _ h => h.1)) (Inv.costP_of_cost cost_skip)).mono
      (by omega)) ?_ ?_
  · refine hoare_ite ?_ (hoare_skip fun t _ h _ => h.1)
    -- the leaf branch never completes normally
    unfold twLeaf
    refine hoare_dec fun t _ _ w _ _ => ?_
    refine hoare_seq (R := fun _ _ => True) (fun _ _ _ _ => trivial)
      (fun _ _ _ hr _ _ h => absurd h hr) ?_
    exact hoare_return fun _ _ _ _ _ h => by simp at h
  refine (Inv.costP_ite (Inv.CostP.pre (ext_costP hm) (fun t _ h => h.1))
    (Inv.CostP.pre (Inv.costP_of_cost ?_) (fun _ _ _ => trivial))).mono (Nat.le_of_eq (Nat.max_eq_left
      (Nat.zero_le _)))
  unfold twBranch
  exact (cost_seq (cost_ite (cost_dec (cost_seq (cost_ite (cost_return _) cost_skip)
    (cost_return _))) cost_skip) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))).mono (by omega)

/-! ## The body keeps `TI` -/

/-- The loop post: normal and `continue` completions end in `TI`. -/
def QT (r : Option (PanSemResultExact 64)) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  r = none ∨ r = some .continue → TI t.locals

theorem qt_res {r : Option (PanSemResultExact 64)} {t : PanSemStateFiniteExact 64 σ} {x : MlS}
    {o : Option (ValueHOL 64)} (h1 : x ≠ nm "pos") (h2 : x ≠ nm "nlen") (h : QT r t) :
    QT r { t with locals := t.locals.resVarEq (x, o) } :=
  fun hr => ti_res h1 h2 (h hr)

theorem leaf_hoareT :
    Hoare σ guestCtx (fun s => TI s.locals) twLeaf (fun r t => QT r t) := by
  unfold twLeaf
  refine hoare_dec fun s _ _ w _ _ => ?_
  refine hoare_seq (R := fun r _ => r ≠ some .continue) ?_
    (fun r t _ hr _ hc h => by rcases h with h | h; exact absurd h hr; exact absurd h hc) ?_
  · refine hoare_ite ?_ (hoare_skip fun _ _ _ => by simp)
    refine hoare_decCall (funRet_true _) fun _ _ _ _ _ _ _ _ => ?_
    refine hoare_ite (hoare_return fun _ _ _ _ _ => by simp) (hoare_skip fun _ _ _ => by simp)
  · exact hoare_return fun _ _ _ _ _ h => by rcases h with h | h <;> simp at h

theorem ext_hoareT :
    Hoare σ guestCtx (fun s => TI s.locals) twExt (fun r t => QT r t) := by
  unfold twExt
  refine hoare_dec fun s _ hT v _ _ => ?_
  obtain ⟨P, N, hp, hn, hPN, hN⟩ := hT
  refine hoare_post (Q := fun r t => QT r t) ?_ (fun r t _ _ h => qt_res (by decide) (by decide) h)
  refine hoare_seq (R := fun r t => r ≠ some .continue ∧ (r = none → t = setVarHOLFinite (nm "sl") v s ∧
      ev t (.cmp .lower (.op .sub [lv (nm "nlen"), lv (nm "pos")]) (lv (nm "sl"))) =
        some (.val (.word 0)))) ?_
    (fun r t _ hr _ h hq => by rcases hq with hq | hq; exact absurd hq hr; exact absurd hq h.1) ?_
  · refine hoare_ite (hoare_return fun _ _ _ _ _ => by simp) ?_
    exact hoare_skip fun t _ h => ⟨by simp, fun _ => h⟩
  refine hoare_decCall (funRet_true _) fun t _ hR vs _ w _ _ => ?_
  obtain ⟨rfl, hc⟩ := hR.2 rfl
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
  have hx' := ev_sub2 (s := setVarHOLFinite (nm "sl") v s)
    (ev_lk (lk_upd (by decide) hn)) (ev_lk (lk_upd (by decide) hp))
  rw [hx'] at hx
  cases hx
  have hyN : y.toNat ≤ N.toNat - P.toNat := by
    have := sub_small hPN
    simp [wordCmpHOL, BitVec.lt_def] at hxy
    omega
  have hys : Lk (nm "sl") y (setVarHOLFinite (nm "sl") v s).locals := hy
  refine hoare_post (Q := fun r t => QT r t) ?_ (fun r t _ _ h => qt_res (by decide) (by decide) h)
  refine hoare_seq (R := fun r t' => r ≠ some .continue ∧ (r = none →
      Lk (nm "pos") P t'.locals ∧ Lk (nm "nlen") N t'.locals ∧ Lk (nm "sl") y t'.locals)) ?_
    (fun r t _ hr _ h hq => by rcases hq with hq | hq; exact absurd hq hr; exact absurd hq h.1) ?_
  · refine hoare_ite (hoare_return fun _ _ _ _ _ => by simp) ?_
    refine hoare_skip fun t' _ h => ⟨by simp, fun _ => ?_⟩
    have hl := h.1
    refine ⟨?_, ?_, ?_⟩ <;> unfold Lk <;> rw [hl, lookup_update_ne _ _ (by decide)]
    · exact lk_upd (by decide) hp
    · exact lk_upd (by decide) hn
    · exact hys
  refine hoare_seq (R := fun r t' => r = none ∧ TI t'.locals ∧
      Lk (nm "pos") (P + y) t'.locals) ?_ (fun r t _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assign fun t' _ h u hu _ => ?_
    obtain ⟨-, h⟩ := h
    obtain ⟨h1, h2, h3⟩ := h rfl
    rw [ev_add2 (ev_lk h1) (ev_lk h3)] at hu
    cases hu
    have hPy : (P + y).toNat = P.toNat + y.toNat := by
      rw [BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
    exact ⟨rfl, ⟨P + y, N, lk_new _ _ _, lk_upd (by decide) h2, by omega, hN⟩, lk_new _ _ _⟩
  · refine hoare_assign fun t' _ h u _ _ => fun _ => ti_upd (by decide) (by decide) h.2.1

theorem branch_hoareT :
    Hoare σ guestCtx (fun s => TI s.locals) twBranch (fun r t => QT r t) := by
  unfold twBranch
  refine hoare_seq (R := fun r t => r ≠ some .continue ∧ (r = none → TI t.locals ∧
      ev t (.cmp .equal (lv (nm "pos")) (lv (nm "nlen"))) = some (.val (.word 0)))) ?_
    (fun r t _ hr _ h hq => by rcases hq with hq | hq; exact absurd hq hr; exact absurd hq h.1) ?_
  · refine hoare_ite ?_ (hoare_skip fun t _ h => ⟨by simp, fun _ => h⟩)
    refine hoare_dec fun _ _ _ _ _ _ => ?_
    refine hoare_seq (R := fun r _ => r ≠ some .continue) ?_
      (fun r t _ hr _ hc => ⟨by simpa using hc, fun h => absurd h hr⟩) ?_
    · exact hoare_ite (hoare_return fun _ _ _ _ _ => by simp) (hoare_skip fun _ _ _ => by simp)
    · exact hoare_return fun _ _ _ _ _ => ⟨by simp, fun h => by simp at h⟩
  refine hoare_seq (R := fun r t => r = none ∧ ∃ P N : BitVec 64, Lk (nm "pos") P t.locals ∧
      Lk (nm "nlen") N t.locals ∧ P.toNat < N.toNat ∧ N.toNat ≤ 64) ?_
    (fun r t _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assign fun t _ h u _ _ => ?_
    obtain ⟨⟨P, N, hp, hn, hPN, hN⟩, hc⟩ := h.2 rfl
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc
    rw [ev_lk hp] at ha; cases ha
    rw [ev_lk hn] at hb; cases hb
    have hne : P ≠ N := by simpa [wordCmpHOL] using hab
    have hlt : P.toNat < N.toNat := by
      have : P.toNat ≠ N.toNat := fun h => hne (BitVec.eq_of_toNat_eq h)
      omega
    exact ⟨rfl, P, N, lk_upd (by decide) hp, lk_upd (by decide) hn, hlt, hN⟩
  · refine hoare_assign fun t _ h u hu _ => fun _ => ?_
    obtain ⟨-, P, N, hp, hn, hPN, hN⟩ := h
    rw [ev_add2 (ev_lk hp) (ev_cw _ 1)] at hu
    cases hu
    have h1 : (P + BitVec.ofNat 64 1).toNat = P.toNat + 1 := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 1 < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega)]
    exact ⟨P + BitVec.ofNat 64 1, N, lk_new _ _ _, lk_upd (by decide) hn, by omega, hN⟩

theorem tw_hoareT :
    Hoare σ guestCtx (fun s => TI s.locals) twLoopBody (fun r t => QT r t) := by
  unfold twLoopBody
  refine hoare_dec fun s _ hT v _ _ => ?_
  refine hoare_post (Q := fun r t => QT r t) ?_ (fun r t _ _ h => qt_res (by decide) (by decide) h)
  refine hoare_pre (P := fun t => TI t.locals) ?_
    (fun t _ h => by subst h; exact ti_upd (by decide) (by decide) hT)
  refine hoare_seq (R := fun _ t => TI t.locals) ?_ (fun r t _ _ _ h _ => h) ?_
  · refine hoare_ite ?_ (hoare_skip fun t _ h => h.1)
    exact hoare_callD (funSpec_true _) fun t _ h _ _ _ _ _ _ _ => h.1
  refine hoare_seq (R := fun r t => QT r t) ?_ (fun r t _ _ _ h => h) ?_
  · exact hoare_ite (hoare_pre leaf_hoareT fun t _ h => h.1) (hoare_skip fun t _ h _ => h.1)
  exact hoare_ite (hoare_pre ext_hoareT fun t _ h => h.1 (Or.inl rfl))
    (hoare_pre branch_hoareT fun t _ h => h.1 (Or.inl rfl))

end InitECandidate.Solver.Rlp
#print axioms InitECandidate.Solver.Rlp.tw_hoareT
#print axioms InitECandidate.Solver.Rlp.twBody_costP
