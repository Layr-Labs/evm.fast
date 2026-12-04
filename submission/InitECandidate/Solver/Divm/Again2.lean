import InitECandidate.Solver.Divm.Tight10

/-!
# Knuth D's `qhat` correction loop runs at most 4 times when `vtop` is normalised

With `vtop ∈ [2^31, 2^32)` (the local `vtop`, `VT`), each pass of
`while again == 1 { again = 0; if rhat <+ 2^32 { if … { qhat = qhat - 1; rhat = rhat + vtop; again = 1 } } }`
that repeats starts from `rhat < 2^32` and adds `vtop ≥ 2^31`: `rhat` moves from `< 2^31` to `[2^31, 2^33)` or
from `[2^31, 2^32)` to `≥ 2^32`, and the loop stops at the next test. The measure `agμV` (3 / 2 / 1 by the range of
`rhat` while `again = 1`, else 0) drops on every pass: at most 4 iterations instead of `2^32 + 2`.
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
open DB

variable {σ : Type}

/-- The local `vtop` holds a normalised digit. -/
def VT (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ V : BitVec 64, s.locals.lookup (nm "vtop") = some (.val (.word V)) ∧ 2 ^ 31 ≤ V.toNat ∧ V.toNat < 2 ^ 32

def JQV (s : PanSemStateFiniteExact 64 σ) : Prop := JQ s ∧ VT s

theorem vt_set {x : MlS} {v : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ} (h : x ≠ nm "vtop") (hv : VT s) :
    VT (setVarHOLFinite x v s) := by
  obtain ⟨V, hV, h1, h2⟩ := hv; exact ⟨V, by rw [TxAl.lk_setVar_ne h]; exact hV, h1, h2⟩

theorem vt_keeps {p : ProgHOL 64} (hk : keepsB (nm "vtop") p = true) {s : PanSemStateFiniteExact 64 σ}
    (hv : VT s) (hx : LoopExit (evaluateHOLFiniteState s p).1) : VT (evaluateHOLFiniteState s p).2 := by
  obtain ⟨V, hV, h1, h2⟩ := hv
  exact ⟨V, by rw [keepsB_sound (σ := σ) (nm "vtop") p hk s hx]; exact hV, h1, h2⟩

def rv (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup (nm "rhat") with
  | some (.val (.word R)) => R.toNat
  | _ => 2 ^ 32

def rf (r : Nat) : Nat := if r < 2 ^ 31 then 3 else if r < 2 ^ 32 then 2 else 1

def agμV (s : PanSemStateFiniteExact 64 σ) : Nat := if aw s = 1 then rf (rv s) else 0

theorem rv_of {s : PanSemStateFiniteExact 64 σ} {R : BitVec 64}
    (h : s.locals.lookup (nm "rhat") = some (.val (.word R))) : rv s = R.toNat := by
  unfold rv; rw [h]

theorem agμV_zero {s : PanSemStateFiniteExact 64 σ} (h : s.locals.lookup (nm "again") = some (.val (.word 0))) :
    agμV s = 0 := by
  unfold agμV; rw [aw_of h]; simp

theorem rf_pos (r : Nat) : 1 ≤ rf r := by unfold rf; split <;> (try split) <;> omega

theorem rf_le (r : Nat) : rf r ≤ 3 := by unfold rf; split <;> (try split) <;> omega

theorem agC1_eq : (agC1 : ExpHOL 64) = .cmp .lower (.var .local (nm "rhat")) (cw 4294967296) := rfl
theorem agRh_eq : (agRh : ExpHOL 64) = .op .add [.var .local (nm "rhat"), .var .local (nm "vtop")] := rfl

/-- One iteration: `JQV` is kept and `agμV` drops. -/
theorem ag_stepV (s0 : PanSemStateFiniteExact 64 σ) (hJ : JQV s0) (hc : CondTrue s0 agC) :
    Hoare σ guestCtx (fun t => t = s0) agB (fun r t => r = none ∧ JQV t ∧ agμV t < agμV s0) := by
  obtain ⟨v, hv, hv1⟩ := cond_var_const hc
  have hv1' : v = 1 := by
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, beq_iff_eq] at hv1
    simpa using hv1
  subst hv1'
  obtain ⟨Q, hQ, hQl⟩ := hJ.1.2
  obtain ⟨V, hV, hV1, hV2⟩ := hJ.2
  have hμ0 : agμV s0 = rf (rv s0) := by unfold agμV; rw [aw_of hv]; simp
  have hpos := rf_pos (rv s0)
  rw [eagB]
  refine hoare_seq (R := fun r t => r = none ∧ JQV t ∧ t.locals.lookup (nm "again") = some (.val (.word 0)) ∧
      t.locals.lookup (nm "qhat") = some (.val (.word Q)) ∧ t.locals.lookup (nm "rhat") = s0.locals.lookup (nm "rhat") ∧
      t.locals.lookup (nm "vtop") = some (.val (.word V))) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assign fun s _ hs v hv' _ => ?_
    subst hs
    rw [ev_cw] at hv'; cases hv'
    exact ⟨rfl, ⟨jq_set (by decide) (by decide) (by decide) hJ.1, vt_set (by decide) hJ.2⟩, lk_set_self _ _ _,
      by rw [TxAl.lk_setVar_ne (by decide)]; exact hQ, by rw [TxAl.lk_setVar_ne (by decide)],
      by rw [TxAl.lk_setVar_ne (by decide)]; exact hV⟩
  refine hoare_ite ?_ (hoare_skip fun s _ ⟨⟨_, hj, ha, _⟩, _⟩ => ⟨rfl, hj, by rw [agμV_zero ha]; omega⟩)
  refine hoare_ite ?_ (hoare_skip fun s _ ⟨⟨⟨_, hj, ha, _⟩, _⟩, _⟩ => ⟨rfl, hj, by rw [agμV_zero ha]; omega⟩)
  -- the decrement branch: `qhat · vsec` exceeded a word, so `qhat ≠ 0`; `rhat < 2^32`
  refine hoare_seq (R := fun r t => r = none ∧ JQV t ∧ 1 ≤ Q.toNat ∧
      t.locals.lookup (nm "qhat") = some (.val (.word (Q - 1))) ∧
      ∃ Rh : BitVec 64, t.locals.lookup (nm "rhat") = some (.val (.word Rh)) ∧ Rh.toNat < 2 ^ 32 ∧
        rv s0 = Rh.toNat ∧ t.locals.lookup (nm "vtop") = some (.val (.word V))) ?_
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assign fun s _ ⟨⟨⟨_, hj, _, hq, hrh, hvt⟩, hc1⟩, w, hw, hne⟩ v hv' _ => ?_
    have hc1' : CondTrue s (.cmp .lower (.var .local (nm "rhat")) (cw 4294967296)) := hc1
    obtain ⟨Rh, hRh, hRh1⟩ := cond_var_const hc1'
    have hRhl : Rh.toNat < 2 ^ 32 := by
      simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hRh1
      have := BitVec.lt_def.mp (by simpa using hRh1)
      simpa using this
    rw [eagC2] at hw
    obtain ⟨x, y, -, hy, hxy⟩ := ev_cmp_inv hw
    obtain ⟨a, b, ha, hb, hab⟩ := InitECandidate.Solver.Spec.Inv.ev_mul2_inv hy
    have hqe : ev s (.var .local (nm "qhat")) = some (.val (.word Q)) := hq
    rw [hqe] at ha; cases ha
    have hQ1 : 1 ≤ Q.toNat := by
      rcases Nat.eq_zero_or_pos Q.toNat with h0 | h0
      · exfalso
        have hQ0 : Q = 0 := BitVec.eq_of_toNat_eq (by simpa using h0)
        subst hQ0
        simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hab
        simp at hab
        subst hab
        exact hne (by simpa [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] using hxy)
      · exact h0
    rw [ev_sub2 hqe (ev_cw s 1)] at hv'
    cases hv'
    obtain ⟨⟨hs2, hqh⟩, hvt'⟩ := hj
    refine ⟨rfl, ⟨⟨small2_set (by decide) (by decide) hs2, Q - BitVec.ofNat 64 1, lk_set_self _ _ _, ?_⟩,
      vt_set (by decide) hvt'⟩, hQ1, lk_set_self _ _ _, Rh, by rw [TxAl.lk_setVar_ne (by decide)]; exact hRh, hRhl,
      by rw [hrh] at hRh; exact rv_of hRh, by rw [TxAl.lk_setVar_ne (by decide)]; exact hvt⟩
    rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simpa using hQ1)]
    simp only [BitVec.toNat_ofNat]
    omega
  refine hoare_seq (R := fun r t => r = none ∧ JQV t ∧
      ∃ Rh : BitVec 64, t.locals.lookup (nm "rhat") = some (.val (.word (Rh + V))) ∧ Rh.toNat < 2 ^ 32 ∧
        rv s0 = Rh.toNat) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assign fun s _ ⟨_, hj, h1, hq, Rh, hRh, hRhl, hrv, hvt⟩ v hv' _ => ?_
    rw [agRh_eq, ev_add2 (show ev s (.var .local (nm "rhat")) = some (.val (.word Rh)) from hRh)
      (show ev s (.var .local (nm "vtop")) = some (.val (.word V)) from hvt)] at hv'
    cases hv'
    obtain ⟨⟨hs2, hqh⟩, hvt'⟩ := hj
    obtain ⟨Q', hQ', hQ'l⟩ := hqh
    exact ⟨rfl, ⟨⟨small2_set (by decide) (by decide) hs2, Q', by rw [TxAl.lk_setVar_ne (by decide)]; exact hQ', hQ'l⟩,
      vt_set (by decide) hvt'⟩, Rh, lk_set_self _ _ _, hRhl, hrv⟩
  · refine hoare_assign fun s _ ⟨_, hj, Rh, hRh, hRhl, hrv⟩ v hv' _ => ?_
    rw [ev_cw] at hv'; cases hv'
    refine ⟨rfl, ⟨jq_set (by decide) (by decide) (by decide) hj.1, vt_set (by decide) hj.2⟩, ?_⟩
    have hμ1 : agμV (setVarHOLFinite (nm "again") (.val (.word (BitVec.ofNat 64 1))) s) = rf (Rh + V).toNat := by
      unfold agμV
      rw [aw_of (lk_set_self _ _ _), rv_of (by rw [TxAl.lk_setVar_ne (by decide)]; exact hRh)]
      simp
    rw [hμ1, hμ0, hrv]
    have hsum : (Rh + V).toNat = Rh.toNat + V.toNat := by
      rw [BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
    rw [hsum]
    unfold rf
    split <;> split <;> (try split) <;> (try split) <;> omega

theorem ag_costV : Inv.CostP σ guestCtx JQV AG ((3 + 1) * (0 + 1)) := by
  rw [eAG]
  refine Inv.costP_while agμV 3 (fun s h => h) (fun s => rfl)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAT (B := 0) (by decide_cbv))) ?_ ?_ ?_
  · intro s hs ⟨hJ, hc⟩ ht hr
    obtain ⟨hn, hj, -⟩ := ag_stepV s hJ hc s hs rfl ht
    exact hj
  · intro s _ _ _
    unfold agμV; split
    · exact rf_le _
    · omega
  · intro k s hs ⟨hJ, hc, hk⟩ ht hr
    obtain ⟨-, -, hlt⟩ := ag_stepV s hJ hc s hs rfl ht
    omega

#print axioms ag_costV

/-! ## `dBody` with `VT` -/

def S2V (s : PanSemStateFiniteExact 64 σ) : Prop := Small2 s ∧ VT s

theorem s2v_set {x : MlS} {v : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ} (h1 : x ≠ nm "m") (h2 : x ≠ nm "n")
    (h3 : x ≠ nm "vtop") (h : S2V s) : S2V (setVarHOLFinite x v s) :=
  ⟨small2_set h1 h2 h.1, vt_set h3 h.2⟩

theorem seq_keepV {p q : ProgHOL 64} {b k : Nat}
    (hp : Cost σ guestCtx p b) (hkm : keepsB (nm "m") p = true) (hkn : keepsB (nm "n") p = true)
    (hkv : keepsB (nm "vtop") p = true)
    (hq : Inv.CostP σ guestCtx S2V q k) :
    Inv.CostP σ guestCtx S2V (.seq p q) (b + k) := by
  refine Inv.costP_seq (Inv.costP_of_cost hp) ?_ hq
  intro s _ h _ hn
  have hx : LoopExit (evaluateHOLFiniteState s p).1 := Or.inl hn
  have h1 := keepsB_sound (σ := σ) (nm "m") p hkm s hx
  have h2 := keepsB_sound (σ := σ) (nm "n") p hkn s hx
  obtain ⟨⟨M, N, e1, e2, e3, e4⟩, hv⟩ := h
  exact ⟨⟨M, N, by rw [h1]; exact e1, by rw [h2]; exact e2, e3, e4⟩, vt_keeps hkv hv hx⟩

theorem dec_keepV {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {q : ProgHOL 64} {k : Nat}
    (hm : x ≠ nm "m") (hn : x ≠ nm "n") (hv : x ≠ nm "vtop") (hq : Inv.CostP σ guestCtx S2V q k) :
    Inv.CostP σ guestCtx S2V (.dec x sh e q) k := by
  refine Inv.costP_dec fun s _ h v _ _ => Inv.CostP.pre hq ?_
  rintro t _ rfl
  exact s2v_set hm hn hv h

abbrev P0BV : Nat := 33 + ((3 + 1) * (0 + 1) +
    (0 + ((8 + 1) * (0 + 1) + max (0 + (0 + (0 + ((8 + 1) * (0 + 1) + 0)))) 0)))

theorem hP0_V : Inv.CostP σ guestCtx S2V P0 P0BV := by
  rw [eP0]
  refine Inv.costP_seq (R := JQV) (Inv.costP_of_cost (CompactCostReplay.program_cost d64Tbl_sound (by decide_cbv)))
    (fun s hs h ht hn => ⟨(ite_hoare s hs h.1 ht).2, vt_keeps (by decide_cbv) h.2 (by simp [LoopExit, hn])⟩) ?_
  refine Inv.costP_dec fun s _ h v _ _ => Inv.CostP.pre (P := JQV) ?_
    (fun t _ ht => ht ▸ ⟨jq_set (by decide) (by decide) (by decide) h.1, vt_set (by decide) h.2⟩)
  refine Inv.costP_seq (R := Small2) ag_costV ?_ (dec_keep2 (by decide) (by decide) hR1)
  intro s _ h _ hn
  have hn' : LoopExit (evaluateHOLFiniteState s AG).1 := by simp [LoopExit, hn]
  have h1 := keepsB_sound (σ := σ) (nm "m") AG (by decide_cbv) s hn'
  have h2 := keepsB_sound (σ := σ) (nm "n") AG (by decide_cbv) s hn'
  obtain ⟨⟨⟨M, N, e1, e2, e3, e4⟩, -⟩, -⟩ := h
  exact ⟨M, N, by rw [h1]; exact e1, by rw [h2]; exact e2, e3, e4⟩

abbrev dBodyPV : Nat := 0 + P0BV

theorem dBody_costPV : Inv.CostP σ guestCtx S2V dBody dBodyPV := by
  unfold dBody
  refine seq_keepV (cost_assign _ _ _) (by decide_cbv) (by decide_cbv) (by decide_cbv) ?_
  refine dec_keepV (by decide) (by decide) (by decide) ?_
  unfold dRest
  refine dec_keepV (by decide) (by decide) (by decide) (dec_keepV (by decide) (by decide) (by decide)
    (dec_keepV (by decide) (by decide) (by decide) (dec_keepV (by decide) (by decide) (by decide) ?_)))
  exact hP0_V

#print axioms dBody_costPV

end InitECandidate.Solver.Divm

#eval InitECandidate.Solver.Divm.dBodyPV
