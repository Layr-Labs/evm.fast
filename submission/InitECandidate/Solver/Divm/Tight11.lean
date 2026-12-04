import InitECandidate.Solver.Divm.Again2
import InitECandidate.Solver.Divm.VTop

/-!
# `divmnu` with a normalised divisor: tight prefix loops and the `qhat` correction loop

With `PreV` (the divisor's top digit has nonzero low 32 bits, `1 ≤ n ≤ m ≤ 8`):
* the normalisation loops `dmc2`, `dmc6` count `i` down from `n - 1`, `m - 1` (`≤ 7`): `8` iterations each;
* `vtop` is normalised (`VTop`), so the `qhat` correction loop runs at most `3` times (`Again2.dBody_costPV`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm.T11
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.AddrDec
open InitECandidate.Solver.Divm InitECandidate.Solver.Divm.VTop
open InitECandidate.Solver.Spec.Inv (rd Mem)

variable {σ : Type}

def PreV (s : PanSemStateFiniteExact 64 σ) : Prop :=
  Small2 s ∧ ∃ V N : BitVec 64, s.locals.lookup (nm "v") = some (.val (.word V)) ∧
    s.locals.lookup (nm "n") = some (.val (.word N)) ∧ 1 ≤ N.toNat ∧
    (rd s.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8)).toNat % 2 ^ 32 ≠ 0

theorem prev_set {x : MlS} {v : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ}
    (hm : x ≠ nm "m") (hn : x ≠ nm "n") (hv : x ≠ nm "v") (h : PreV s) : PreV (setVarHOLFinite x v s) := by
  obtain ⟨h2, V, N, e1, e2, e3, e4⟩ := h
  exact ⟨small2_set hm hn h2, V, N, by rw [TxAl.lk_setVar_ne hv]; exact e1,
    by rw [TxAl.lk_setVar_ne hn]; exact e2, e3, e4⟩

theorem triv_hoare {P : PanSemStateFiniteExact 64 σ → Prop} (p : ProgHOL 64) :
    Hoare σ guestCtx P p (fun _ _ => True) := fun _ _ _ _ => trivial

def PreV2 (s : PanSemStateFiniteExact 64 σ) : Prop :=
  PreV s ∧ ∃ N : BitVec 64, s.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≠ 1

theorem dmc0_hoare : Hoare σ guestCtx PreV dmc0 (fun r t => r = none → PreV2 t) := by
  unfold dmc0
  refine hoare_ite ?_ ?_
  · refine hoare_post (Q := fun r _ => r ≠ none) ?_ (fun r t _ _ h hn => absurd hn h)
    refine hoare_dec fun s _ _ v _ _ => ?_
    refine hoare_dec fun s _ _ v _ _ => ?_
    refine hoare_seq (R := fun _ _ => True) (triv_hoare _) (fun r _ _ hr _ _ => hr) ?_
    refine hoare_seq (R := fun _ _ => True) (triv_hoare _) (fun r _ _ hr _ _ => hr) ?_
    refine hoare_seq (R := fun _ _ => True) (triv_hoare _) (fun r _ _ hr _ _ => hr) ?_
    exact hoare_return fun _ _ _ _ _ => by simp
  · refine hoare_skip fun s _ ⟨h, hc⟩ _ => ⟨h, ?_⟩
    obtain ⟨_, V, N, _, hn, _⟩ := h
    refine ⟨N, hn, fun h1 => ?_⟩
    rw [ev_cmp (ev_var hn) (ev_cw _ _)] at hc
    have : N = BitVec.ofNat 64 1 := BitVec.eq_of_toNat_eq (by simpa using h1)
    subst this
    simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hc


theorem lk_wordOf {t : PanSemStateFiniteExact 64 σ} {x : MlS} {I : BitVec 64}
    (h : t.locals.lookup x = some (.val (.word I))) : wordOf t x = I.toNat := by
  unfold wordOf; rw [h]

/-- A countdown loop `while 0 <+ i { …; i = i - 1 }` with a call-free straight-line body, from `i ≤ 8`. -/
theorem cd_loop {body : ProgHOL 64}
    (hcost : InitECandidate.Solver.Tight.costFinP body = some 0)
    (hst : stepsB (nm "i") false body = true)
    (hk1 : keepsB (nm "m") body = true) (hk2 : keepsB (nm "n") body = true) :
    Inv.CostP σ guestCtx (fun s => Small2 s ∧ wordOf s (nm "i") ≤ 8)
      (.while (.cmp .lower (cw 0) (.var .local (nm "i"))) body) (8 * (0 + 1)) := by
  refine loop_costP (I := Small2) (cap := 8) (nonzero_lower_zero _) (stepsB_sound _ false body hst) (fun _ h => h)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (B := 0) hcost)) ?_
  intro s _ ⟨h, _⟩ _ hn
  have hn' : LoopExit (evaluateHOLFiniteState s body).1 := by
    rcases hn with h | h <;> simp [LoopExit, h]
  obtain ⟨M, N, e1, e2, e3, e4⟩ := h
  exact ⟨M, N, (keepsB_sound (σ := σ) _ body hk1 s hn').trans e1, (keepsB_sound (σ := σ) _ body hk2 s hn').trans e2, e3, e4⟩


theorem hoare_and2 {P : PanSemStateFiniteExact 64 σ → Prop} {p : ProgHOL 64} {A B : PanSemStateFiniteExact 64 σ → Prop}
    (h1 : Hoare σ guestCtx P p (fun r t => r = none → A t)) (h2 : Hoare σ guestCtx P p (fun r t => r = none → B t)) :
    Hoare σ guestCtx P p (fun r t => r = none → A t ∧ B t) :=
  fun s hs hp ht hn => ⟨h1 s hs hp ht hn, h2 s hs hp ht hn⟩

theorem fix3 {P : PanSemStateFiniteExact 64 σ → Prop} {p : ProgHOL 64} {A B C : PanSemStateFiniteExact 64 σ → Prop}
    (h : Hoare σ guestCtx P p (fun r t => r = none → (A t ∧ B t) ∧ C t)) :
    Hoare σ guestCtx P p (fun r t => r = none → A t ∧ B t ∧ C t) :=
  fun s hs hp ht hn => (fun ⟨⟨a, b⟩, c⟩ => ⟨a, b, c⟩) (h s hs hp ht hn)

abbrev bdmExact6 : Nat := max (0 + ((8 * (aPrice2 + 1)) + 0)) 0 + (1 + 0 + (0 + (8 * (0 + 1) + (0 + (0 + (0 +
  (8 * (0 + 1) + (0 + (0 + ((9 * (dBodyPV + 1)) + dmc9T))))))))))

theorem bdm_costP6 : Inv.CostP σ guestCtx PreV dmBody bdmExact6 := by
  unfold dmBody
  refine Inv.costP_dec fun s _ h v _ _ => Inv.CostP.pre (P := PreV) ?_ (by rintro t _ rfl; exact prev_set (by decide) (by decide) (by decide) h)
  refine Inv.costP_dec fun s _ h v _ _ => Inv.CostP.pre (P := PreV) ?_ (by rintro t _ rfl; exact prev_set (by decide) (by decide) (by decide) h)
  refine Inv.costP_seq (R := PreV2) (Inv.CostP.pre chunk0_costP (fun _ _ h => h.1)) dmc0_hoare ?_
  -- `un`, `vn`
  refine Inv.costP_dec fun s1 _ h1 vu hvu _ => ?_
  obtain ⟨W, y, hW, hy, rfl⟩ := Spec.Inv.ev_add2_inv hvu
  rw [ev_cw] at hy; cases hy
  refine Inv.costP_dec fun s2 _ h2 vv hvv _ => ?_
  subst h2
  obtain ⟨W', y', hW', hy', rfl⟩ := Spec.Inv.ev_add2_inv hvv
  rw [ev_cw] at hy'; cases hy'
  have hWW : W = W' := by
    have : ev s1 (.var .global (nm "u256_ws")) = some (.val (.word W')) := hW'
    rw [hW] at this; cases this; rfl
  subst hWW
  obtain ⟨⟨hS2, V, N, hv, hn, hN1, hX⟩, N', hn', hN'1⟩ := h1
  rw [hn] at hn'; cases hn'
  obtain ⟨M, N'', hm, hn'', hNM, hM8⟩ := hS2
  rw [hn] at hn''; cases hn''
  have hN2 : 2 ≤ N.toNat := by omega
  have hN8 : N.toNat ≤ 8 := by omega
  -- `s = nlz32(lds(v + (n-1)*8))`
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (calleeCost_of_tbl (B := 0) (Shards.finalState_sound_guest (σ := σ)).1 (by rfl)))
    (fun _ _ _ _ _ _ => trivial) (nlz_val.and nlz_mem) ?_
  rintro s3 _ rfl vs hvs callee v st ⟨hR, hmem⟩ _ _
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  rw [evs_nil] at hr1
  cases hr1
  have hv3 : (setVarHOLFinite (nm "vn") (.val (.word (W + BitVec.ofNat 64 144)))
      (setVarHOLFinite (nm "un") (.val (.word (W + BitVec.ofNat 64 0))) s1)).locals.lookup (nm "v") =
      some (.val (.word V)) := by
    rw [TxAl.lk_setVar_ne (by decide), TxAl.lk_setVar_ne (by decide)]; exact hv
  have hn3 : (setVarHOLFinite (nm "vn") (.val (.word (W + BitVec.ofNat 64 144)))
      (setVarHOLFinite (nm "un") (.val (.word (W + BitVec.ofNat 64 0))) s1)).locals.lookup (nm "n") =
      some (.val (.word N)) := by
    rw [TxAl.lk_setVar_ne (by decide), TxAl.lk_setVar_ne (by decide)]; exact hn
  have ha1' := ev_ld' (ev_add2 (ev_var hv3) (ev_mul2 (ev_sub2 (ev_var hn3) (ev_cw _ 1)) (ev_cw _ 8))) ha1
  subst ha1'
  obtain ⟨S, rfl, hS, hSX⟩ := hR v rfl _ rfl hX
  set X0 := rd s1.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8) with hX0def
  refine Inv.CostP.pre (P := fun t => Small2 t ∧ LK W V N M S t ∧
      rd t.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8) = X0) ?_ ?_
  rotate_left
  · rintro t _ rfl
    refine ⟨⟨M, N, ?_, ?_, hNM, hM8⟩, ⟨?_, ?_, ?_, ?_, ?_, lk_set_self _ _ _⟩, ?_⟩
    · rw [TxAl.lk_setVar_ne (by decide)]; show (setVarHOLFinite _ _ (setVarHOLFinite _ _ s1)).locals.lookup _ = _
      rw [TxAl.lk_setVar_ne (by decide), TxAl.lk_setVar_ne (by decide)]; exact hm
    · rw [TxAl.lk_setVar_ne (by decide)]; exact hn3
    · rw [TxAl.lk_setVar_ne (by decide)]; exact hn3
    · rw [TxAl.lk_setVar_ne (by decide)]; show (setVarHOLFinite _ _ (setVarHOLFinite _ _ s1)).locals.lookup _ = _
      rw [TxAl.lk_setVar_ne (by decide), TxAl.lk_setVar_ne (by decide)]; exact hm
    · rw [TxAl.lk_setVar_ne (by decide)]; exact hv3
    · rw [TxAl.lk_setVar_ne (by decide)]; show (setVarHOLFinite _ _ (setVarHOLFinite _ _ s1)).locals.lookup _ = _
      rw [TxAl.lk_setVar_ne (by decide)]; exact lk_set_self _ _ _
    · rw [TxAl.lk_setVar_ne (by decide)]; exact lk_set_self _ _ _
    · show rd st.memory _ = _
      rw [hmem]; rfl
  -- `i = n - 1`
  refine Inv.costP_seq (R := fun t => (Small2 t ∧ wordOf t (nm "i") ≤ 8) ∧ I2 W V N M S X0 t)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc1) (B := 0) (by decide_cbv))) ?_ ?_
  · refine hoare_assign fun t _ ⟨hs2, hL, hx⟩ v hv _ => fun _ => ?_
    rw [ev_sub2 (ev_var hL.1) (ev_cw _ 1)] at hv
    cases hv
    have hI := toNat_sub1 (N := N) (by omega)
    refine ⟨⟨small2_set (by decide) (by decide) hs2, by rw [lk_wordOf (lk_set_self _ _ _), hI]; omega⟩,
      lk_set (by decide) hL, _, lk_set_self _ _ _, by rw [hI], fun _ => hx, fun h => absurd h (by rw [hI]; omega)⟩
  -- the `vn` loop
  refine Inv.costP_seq (R := fun t => Small2 t ∧ LK W V N M S t ∧ G W N t)
    (Inv.CostP.pre (cd_loop (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv)) (fun _ _ h => h.1)) ?_ ?_
  · exact hoare_and2 (small2_keepH (fun _ h => h.1.1) (by decide_cbv) (by decide_cbv))
      (hoare_pre (dmc2_hoare W V N M S X0 hN2 hN8 hS hSX) (fun _ _ h => h.2))
  refine Inv.costP_seq (R := fun t => Small2 t ∧ LK W V N M S t ∧ G W N t)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc3) (B := 0) (by decide_cbv)))
    (fix3 (dmc3_hoare W V N M S hN2 hN8 (Pr := Small2) (fun _ _ h => h))) ?_
  refine Inv.costP_seq (R := fun t => Small2 t ∧ LK W V N M S t ∧ G W N t)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc4) (B := 0) (by decide_cbv)))
    (fix3 (dmc4_hoare W V N M S hN2 hN8 hM8 (Pr := Small2) (fun _ _ h => h))) ?_
  -- `i = m - 1`
  refine Inv.costP_seq (R := I6 W V N M S Small2)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc5) (B := 0) (by decide_cbv))) ?_ ?_
  · refine hoare_assign fun t _ ⟨hs2, hL, hG⟩ v hv _ => fun _ => ?_
    rw [ev_sub2 (ev_var hL.2.1) (ev_cw _ 1)] at hv
    cases hv
    exact ⟨⟨small2_set (by decide) (by decide) hs2, lk_set (by decide) hL⟩, hG, _, lk_set_self _ _ _,
      by rw [toNat_sub1 (by omega)]; omega⟩
  -- the `un` loop
  refine Inv.costP_seq (R := fun t => Small2 t ∧ LK W V N M S t ∧ G W N t)
    (Inv.CostP.pre (cd_loop (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv))
      (fun _ _ h => ⟨h.1.1, by obtain ⟨I, hI, hI8⟩ := h.2.2; rw [lk_wordOf hI]; exact hI8⟩))
    (fix3 (dmc6_hoare W V N M S hN2 hN8 (Pr := Small2) (fun _ _ h => h)
      (fun _ _ h => small2_set (by decide) (by decide) h) (fun _ h => h))) ?_
  refine Inv.costP_seq (R := fun t => Small2 t ∧ LK W V N M S t ∧ G W N t)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc7) (B := 0) (by decide_cbv)))
    (fix3 (dmc7_hoare W V N M S hN2 hN8 (Pr := Small2) (fun _ _ h => h))) ?_
  -- `var vtop = lds(vn + (n-1)*8)`
  refine Inv.costP_dec fun t _ ⟨hs2, hL, hG⟩ vt hvt _ => Inv.CostP.pre (P := S2V) ?_ ?_
  rotate_left
  · rintro u _ rfl
    have := ev_ld' (ev_add2 (ev_var hL.2.2.2.2.1) (ev_mul2 (ev_sub2 (ev_var hL.1) (ev_cw _ 1)) (ev_cw _ 8))) hvt
    subst this
    exact ⟨small2_set (by decide) (by decide) hs2, _, lk_set_self _ _ _, hG.1, hG.2⟩
  refine dec_keepV (by decide) (by decide) (by decide) ?_
  refine Inv.costP_seq (R := fun t => S2V t ∧ wordOf t (nm "j") ≤ 9)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc8) (B := 0) (by decide_cbv))) ?_ ?_
  · refine hoare_assign fun t _ h v hv _ => fun _ => ?_
    obtain ⟨w, rfl, hw⟩ := e_mn t h.1 v hv
    exact ⟨s2v_set (by decide) (by decide) (by decide) h, by rw [lk_wordOf (lk_set_self _ _ _)]; exact hw⟩
  refine Inv.costP_seq (R := Small2) ?_ (small2_keepH (fun _ h => h.1.1) (by decide_cbv) (by decide_cbv)) dmc9_costP
  refine loop_costP (I := S2V) (cap := 9) (nonzero_lower_zero _) (stepsB_sound _ false dBody steps_j) (fun _ h => h)
    (Inv.CostP.pre dBody_costPV (fun _ _ h => h.1)) ?_
  intro u _ ⟨h, _⟩ _ hn
  have hn' : LoopExit (evaluateHOLFiniteState u dBody).1 := by
    rcases hn with h | h <;> simp [LoopExit, h]
  obtain ⟨⟨M', N', e1, e2, e3, e4⟩, hvt⟩ := h
  exact ⟨⟨M', N', (keepsB_sound (σ := σ) _ dBody (by decide_cbv) u hn').trans e1,
    (keepsB_sound (σ := σ) _ dBody (by decide_cbv) u hn').trans e2, e3, e4⟩, vt_keeps (by decide_cbv) hvt hn'⟩

#print axioms bdm_costP6

end InitECandidate.Solver.Divm.T11
