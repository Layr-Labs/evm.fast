import InitECandidate.Solver.Divm.Tight11
import InitECandidate.Solver.Divm.BoundedDD6
import InitECandidate.Solver.Divm.Udm6
import InitECandidate.Solver.Divm.Mulmod
import InitECandidate.Solver.Divm.B16

/-!
# Tight `divmnu`, `digits_divmod`, `u256_mulmod`, and `u256_addmod` for `m ≤ 16, n ≤ 8`

Generalizes `Divm.T11` + `Divm.T6` from `n ≤ m ≤ 8` to `n ≤ m ≤ 16, n ≤ 8`.
Because `vn` begins at `u256_ws + 144` (`18 * 8`), `un[0..16]` (`17 * 8 = 136 < 144`) never
overlaps `vn`, so the entire normalized-divisor proof (`VTop`, `Again2`, `Tight11`, `BoundedDD6`)
carries over verbatim to `m ≤ 16`!

Results:
- `divmnu` (`1 ≤ n ≤ 8`, `n ≤ m ≤ 16`, normalized top digit): **`~1,430` ticks** (down from `55 · 2^{64}`).
- `digits_divmod(u, m, d)` (`m ≤ 16`, `d ≠ 0`): **`~1,600` ticks**!
- `u256_mod`: **`931` ticks** (using `Divm.T6.udm_cost6`).
- `u256_mulmod`: **`~3,250` ticks** (down from `2.60 × 10^{21}`, an **`8 × 10^{17}×` drop**!).
- `u256_addmod`: **`~2,550` ticks** (down from `1.59 × 10^{21}`, a **`6 × 10^{17}×` drop**!).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm.D16
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.AddrDec
open InitECandidate.Solver.Divm InitECandidate.Solver.Divm.VTop InitECandidate.Solver.Divm.DDV
open InitECandidate.Solver.Divm.DB
open InitECandidate.Solver.Spec.Inv (rd Mem)

variable {σ : Type}

/-! ## 1. `Small16`: `n ≤ m ≤ 16 ∧ n ≤ 8` -/

def Small16 (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ M N : BitVec 64, s.locals.lookup (nm "m") = some (.val (.word M)) ∧
    s.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ M.toNat ∧ M.toNat ≤ 16 ∧ N.toNat ≤ 8

theorem small16_toB16 {s : PanSemStateFiniteExact 64 σ} (h : Small16 s) : B16.Small2 s := by
  obtain ⟨M, N, e1, e2, e3, e4, _⟩ := h; exact ⟨M, N, e1, e2, e3, e4⟩

theorem small16_set {s : PanSemStateFiniteExact 64 σ} {x : MlS} {v : ValueHOL 64}
    (hm : x ≠ nm "m") (hn : x ≠ nm "n") (h : Small16 s) : Small16 (setVarHOLFinite x v s) := by
  obtain ⟨M, N, e1, e2, e3, e4, e5⟩ := h
  exact ⟨M, N, by rw [TxAl.lk_setVar_ne hm]; exact e1, by rw [TxAl.lk_setVar_ne hn]; exact e2, e3, e4, e5⟩

theorem small16_keepH {P : PanSemStateFiniteExact 64 σ → Prop} {p : ProgHOL 64} (hP : ∀ s, P s → Small16 s)
    (hk1 : keepsB (nm "m") p = true) (hk2 : keepsB (nm "n") p = true) :
    Hoare σ guestCtx P p (fun r t => r = none → Small16 t) := by
  intro s _ hs _ hnone
  obtain ⟨M, N, e1, e2, e3, e4, e5⟩ := hP s hs
  exact ⟨M, N, (keepsB_sound (σ := σ) _ p hk1 s (Or.inl hnone)).trans e1,
    (keepsB_sound (σ := σ) _ p hk2 s (Or.inl hnone)).trans e2, e3, e4, e5⟩

theorem seqP_keep16 {p q : ProgHOL 64} {b k : Nat}
    (hp : Inv.CostP σ guestCtx Small16 p b) (hkm : keepsB (nm "m") p = true) (hkn : keepsB (nm "n") p = true)
    (hq : Inv.CostP σ guestCtx Small16 q k) :
    Inv.CostP σ guestCtx Small16 (.seq p q) (b + k) :=
  Inv.costP_seq hp (small16_keepH (fun _ h => h) hkm hkn) hq

theorem dec_keep16 {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {q : ProgHOL 64} {k : Nat}
    (hm : x ≠ nm "m") (hn : x ≠ nm "n") (hq : Inv.CostP σ guestCtx Small16 q k) :
    Inv.CostP σ guestCtx Small16 (.dec x sh e q) k :=
  Inv.costP_dec fun _ _ h _ _ _ => Inv.CostP.pre hq (by rintro t _ rfl; exact small16_set hm hn h)

/-! ## 2. `VTop` helpers for `m ≤ 16` (`un + x * 8` with `x ≤ 16` misses `vA = W + 144 + (N-1)*8`) -/

theorem toNat_mul8_17 {X : BitVec 64} (h : X.toNat ≤ 17) : (X * BitVec.ofNat 64 8).toNat = 8 * X.toNat := by
  rw [BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : 8 < 2 ^ 64), Nat.mod_eq_of_lt (by omega)]
  ring

theorem ne_un16 {W N X : BitVec 64} (h1 : 2 ≤ N.toNat) (h8 : N.toNat ≤ 8) (hX : X.toNat ≤ 16) :
    vA W N ≠ W + BitVec.ofNat 64 0 + X * BitVec.ofNat 64 8 := by
  rw [BitVec.add_zero]
  exact ne_vA h1 h8 (by rw [toNat_mul8_17 (by omega)]; omega)

theorem dmc4_hoare16 (W V N M S : BitVec 64) (hN2 : 2 ≤ N.toNat) (hN8 : N.toNat ≤ 8) (hM16 : M.toNat ≤ 16)
    {Pr : PanSemStateFiniteExact 64 σ → Prop} (hPr : ∀ s (m : Mem), Pr s → Pr { s with memory := m }) :
    Hoare σ guestCtx (fun s => Pr s ∧ LK W V N M S s ∧ G W N s) dmc4
      (fun r t => r = none → (Pr t ∧ LK W V N M S t) ∧ G W N t) := by
  unfold dmc4
  refine store_keepG (fun s h => h.2.2) (fun s h w hw => ?_) (fun s _ v hv => ?_)
    (fun s m h => ⟨hPr s m h.1, h.2.1⟩)
  · rw [ev_add2 (ev_var h.2.1.2.2.2.1) (ev_mul2 (ev_var h.2.1.2.1) (ev_cw _ 8))] at hw
    cases hw
    exact ne_un16 hN2 hN8 hM16
  · obtain ⟨_, _, _, _, z, _, rfl⟩ := Spec.Inv.ev_shift_inv hv
    exact ⟨z, rfl⟩

def I6_16 (W V N M S : BitVec 64) (Pr : PanSemStateFiniteExact 64 σ → Prop) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  (Pr t ∧ LK W V N M S t) ∧ G W N t ∧ ∃ I : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat ≤ 16

theorem dmc6_hoare16 (W V N M S : BitVec 64) (hN2 : 2 ≤ N.toNat) (hN8 : N.toNat ≤ 8)
    {Pr : PanSemStateFiniteExact 64 σ → Prop} (hPr : ∀ s (m : Mem), Pr s → Pr { s with memory := m })
    (hPi : ∀ s v, Pr s → Pr (setVarHOLFinite (nm "i") v s))
    (hPc : ∀ s, Pr s → Pr (decClockHOLFinite s)) :
    Hoare σ guestCtx (I6_16 W V N M S Pr) dmc6 (fun r t => r = none → (Pr t ∧ LK W V N M S t) ∧ G W N t) := by
  unfold dmc6
  refine hoare_while (fun s h => ⟨⟨hPc s h.1.1, h.1.2⟩, h.2⟩) ?_ (fun s _ h _ _ => ⟨h.1, h.2.1⟩)
  refine hoare_seq (R := fun r t => r = none ∧ I6_16 W V N M S Pr t ∧ CondTrue t (.cmp .lower (cw 0) (.var .local (nm "i"))))
    ?_ (fun r _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_store fun s _ ⟨⟨⟨hp, hL⟩, hG, I, hI, hI16⟩, hc⟩ w v mem ha hv hst => ?_
    obtain ⟨x, rfl⟩ := ev_op_word hv
    rw [ev_add2 (ev_var hL.2.2.2.1) (ev_mul2 (ev_var hI) (ev_cw _ 8))] at ha
    cases ha
    rw [Spec.Inv.store_word hst]
    refine ⟨rfl, ⟨⟨hPr s _ hp, hL⟩, ?_, I, hI, hI16⟩, hc⟩
    unfold G; simp only
    rw [Spec.Inv.rd_upd, if_neg (ne_un16 hN2 hN8 hI16)]
    exact hG
  · refine hoare_assign fun s _ ⟨_, ⟨⟨hp, hL⟩, hG, I, hI, hI16⟩, hc⟩ v hv _ => ?_
    obtain ⟨I', hI', hne⟩ := nonzero_lower_zero (σ := σ) (width := 64) (nm "i") s hc
    rw [hI] at hI'
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hI'
    subst hI'
    have h1 : 1 ≤ I.toNat := by
      rcases Nat.eq_zero_or_pos I.toNat with h | h
      · exact absurd (BitVec.eq_of_toNat_eq (by simpa using h)) hne
      · exact h
    rw [ev_sub2 (ev_var hI) (ev_cw _ 1)] at hv
    cases hv
    have hI6 : I6_16 W V N M S Pr (setVarHOLFinite (nm "i") (.val (.word (I - BitVec.ofNat 64 1))) s) :=
      ⟨⟨hPi s _ hp, lk_set (by decide) hL⟩, hG, _, lk_set_self _ _ _, by rw [toNat_sub1 h1]; omega⟩
    refine ⟨fun _ => hI6, ?_, ?_, ?_⟩ <;> simp

/-! ## 3. Knuth D body (`dBody`) and `dmc9` under `Small16` -/

theorem i0loop16 {body rest : ProgHOL 64} {B c : Nat} (hb : Cost σ guestCtx body B)
    (hkm : keepsB (nm "m") body = true) (hkn : keepsB (nm "n") body = true)
    (hnc : noContB body = true) (hst : stepsB (nm "i") true body = true)
    (hkm' : keepsB (nm "m") (.while C1 body) = true) (hkn' : keepsB (nm "n") (.while C1 body) = true)
    (hrest : Inv.CostP σ guestCtx Small16 rest c) :
    Inv.CostP σ guestCtx Small16 (.seq (.assign .local (nm "i") (cw 0)) (.seq (.while C1 body) rest))
      (0 + ((8 + 1) * (B + 1) + c)) := by
  have hloop : Inv.CostP σ guestCtx (fun s => Small16 s ∧ ∃ w : BitVec 64,
      s.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ 8) (.while C1 body) ((8 + 1) * (B + 1)) := by
    refine costP_while_inc_lowerV (I := Small16) (by decide) (fun s h => h)
      (Inv.costP_of_cost hb) (small16_keepH (fun _ h => h.1) hkm hkn)
      (noContB_sound _ hnc) (stepsB_sound _ true _ hst) ?_
    intro s ⟨M, N, _, e2, _, _, e5⟩ z hz
    rw [e2] at hz
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hz
    subst hz; exact e5
  have hrest2 : Inv.CostP σ guestCtx (fun s => Small16 s ∧ ∃ w : BitVec 64,
      s.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ 8)
      (.seq (.while C1 body) rest) ((8 + 1) * (B + 1) + c) :=
    Inv.costP_seq hloop (small16_keepH (fun _ h => h.1) hkm' hkn') hrest
  refine Inv.costP_seq (Inv.costP_of_cost (cost_assign _ _ _)) ?_ hrest2
  refine hoare_assign fun s _ h v hv _ _ => ?_
  rw [ev_cw] at hv; cases hv
  exact ⟨small16_set (by decide) (by decide) h, BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩

theorem leafT16 {p : ProgHOL 64} {B : Nat} (h : InitECandidate.Solver.Tight.costFinP p = some B) :
    Inv.CostP σ guestCtx Small16 p B :=
  Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP h)

theorem hTA16 : Inv.CostP σ guestCtx Small16 TA (0 + (0 + (0 + ((8 + 1) * (0 + 1) + 0)))) := by
  rw [eTA]
  refine seqP_keep16 (leafT16 (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seqP_keep16 (leafT16 (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  exact i0loop16 (InitECandidate.Solver.Tight.cost_guest_costAP (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv)
    (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv) (leafT16 (by decide_cbv))

theorem hTAIL16 : Inv.CostP σ guestCtx Small16 TAIL (max (0 + (0 + (0 + ((8 + 1) * (0 + 1) + 0)))) 0) := by
  obtain ⟨c, hc⟩ := (eTAIL : ∃ c, TAIL = .ite c TA (iteB TAIL))
  rw [hc]
  exact Inv.costP_ite (Inv.CostP.pre hTA16 (fun _ _ h => h.1)) (Inv.CostP.pre (leafT16 (by decide_cbv)) (fun _ _ h => h.1))

theorem hR1_16 : Inv.CostP σ guestCtx Small16 R1
    (0 + ((8 + 1) * (0 + 1) + max (0 + (0 + (0 + ((8 + 1) * (0 + 1) + 0)))) 0)) := by
  rw [eR1]
  exact i0loop16 (InitECandidate.Solver.Tight.cost_guest_costAP (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv)
    (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv) (dec_keep16 (by decide) (by decide) hTAIL16)

def JQ16 (s : PanSemStateFiniteExact 64 σ) : Prop := Small16 s ∧ QH s
def JQV16 (s : PanSemStateFiniteExact 64 σ) : Prop := JQ16 s ∧ VT s
def S16V (s : PanSemStateFiniteExact 64 σ) : Prop := Small16 s ∧ VT s

theorem jq16_set {x : MlS} {v : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ}
    (h1 : x ≠ nm "m") (h2 : x ≠ nm "n") (h3 : x ≠ nm "qhat") (hq : JQ16 s) : JQ16 (setVarHOLFinite x v s) :=
  ⟨small16_set h1 h2 hq.1, qh_set h3 hq.2⟩

theorem s16v_set {x : MlS} {v : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ}
    (h1 : x ≠ nm "m") (h2 : x ≠ nm "n") (h3 : x ≠ nm "vtop") (h : S16V s) : S16V (setVarHOLFinite x v s) :=
  ⟨small16_set h1 h2 h.1, vt_set h3 h.2⟩

theorem seq_keepV16 {p q : ProgHOL 64} {b k : Nat}
    (hp : Cost σ guestCtx p b) (hkm : keepsB (nm "m") p = true) (hkn : keepsB (nm "n") p = true)
    (hkv : keepsB (nm "vtop") p = true) (hq : Inv.CostP σ guestCtx S16V q k) :
    Inv.CostP σ guestCtx S16V (.seq p q) (b + k) := by
  refine Inv.costP_seq (Inv.costP_of_cost hp) ?_ hq
  intro s _ h _ hn
  have hx : LoopExit (evaluateHOLFiniteState s p).1 := Or.inl hn
  have h1 := keepsB_sound (σ := σ) (nm "m") p hkm s hx
  have h2 := keepsB_sound (σ := σ) (nm "n") p hkn s hx
  obtain ⟨⟨M, N, e1, e2, e3, e4, e5⟩, hv⟩ := h
  exact ⟨⟨M, N, by rw [h1]; exact e1, by rw [h2]; exact e2, e3, e4, e5⟩, vt_keeps hkv hv hx⟩

theorem dec_keepV16 {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {q : ProgHOL 64} {k : Nat}
    (hm : x ≠ nm "m") (hn : x ≠ nm "n") (hv : x ≠ nm "vtop") (hq : Inv.CostP σ guestCtx S16V q k) :
    Inv.CostP σ guestCtx S16V (.dec x sh e q) k :=
  Inv.costP_dec fun _ _ h _ _ _ => Inv.CostP.pre hq (by rintro t _ rfl; exact s16v_set hm hn hv h)

theorem ite_hoare16 : Hoare σ guestCtx Small16 ITE (fun r t => r = none ∧ JQ16 t) := by
  rw [eITE]
  refine hoare_ite ?_ ?_
  · refine hoare_seq (R := fun r t => r = none ∧ JQ16 t) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_assign fun s _ ⟨h, _⟩ v hv _ => ⟨rfl, small16_set (by decide) (by decide) h, ?_⟩
      rw [ev_cw] at hv; cases hv
      exact ⟨_, lk_set_self _ _ _, by decide⟩
    · exact hoare_assign fun s _ ⟨_, h⟩ v _ _ => ⟨rfl, jq16_set (by decide) (by decide) (by decide) h⟩
  · refine hoare_decCall d64_ret fun s _ ⟨h, _⟩ vs _ v ⟨q, rest, hv, hq⟩ _ => ?_
    subst hv
    have hJr : ∀ t : PanSemStateFiniteExact 64 σ, JQ16 t →
        JQ16 { t with locals := t.locals.resVarEq (nm "qr", s.locals.lookup (nm "qr")) } := by
      rintro t ⟨⟨M, N, e1, e2, e3, e4, e5⟩, Q, hQ, hl⟩
      refine ⟨⟨M, N, ?_, ?_, e3, e4, e5⟩, Q, ?_, hl⟩
      · show (t.locals.resVarEq _).lookup _ = _; rw [lookup_resVarEq_ne _ _ (by decide)]; exact e1
      · show (t.locals.resVarEq _).lookup _ = _; rw [lookup_resVarEq_ne _ _ (by decide)]; exact e2
      · show (t.locals.resVarEq _).lookup _ = _; rw [lookup_resVarEq_ne _ _ (by decide)]; exact hQ
    refine hoare_seq (R := fun r t => r = none ∧ JQ16 t) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_assign fun t _ ht v' hv' _ => ⟨rfl, ?_, ?_⟩
      · have : Small16 t := by
          obtain ⟨M, N, e1, e2, e3, e4, e5⟩ := h
          refine ⟨M, N, ?_, ?_, e3, e4, e5⟩
          · rw [ht, lookup_update_ne _ _ (by decide)]; exact e1
          · rw [ht, lookup_update_ne _ _ (by decide)]; exact e2
        exact small16_set (by decide) (by decide) this
      · have hqr : ev t (.var .local (nm "qr")) = some (.rStruct (.val (.word q) :: rest)) := by
          show t.locals.lookup (nm "qr") = _
          rw [ht]; exact lookup_update_self _ _ _
        rw [ev_rfield hqr] at hv'; cases hv'
        exact ⟨q, lk_set_self _ _ _, hq⟩
    · exact hoare_assign fun s' _ ⟨_, h'⟩ _ _ _ => ⟨rfl, hJr _ (jq16_set (by decide) (by decide) (by decide) h')⟩

theorem ag_stepV16 (s0 : PanSemStateFiniteExact 64 σ) (hJ : JQV16 s0) (hc : CondTrue s0 agC) :
    Hoare σ guestCtx (fun t => t = s0) agB (fun r t => r = none ∧ JQV16 t ∧ agμV t < agμV s0) := by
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
  refine hoare_seq (R := fun r t => r = none ∧ JQV16 t ∧ t.locals.lookup (nm "again") = some (.val (.word 0)) ∧
      t.locals.lookup (nm "qhat") = some (.val (.word Q)) ∧ t.locals.lookup (nm "rhat") = s0.locals.lookup (nm "rhat") ∧
      t.locals.lookup (nm "vtop") = some (.val (.word V))) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assign fun s _ hs v hv' _ => ?_
    subst hs
    rw [ev_cw] at hv'; cases hv'
    exact ⟨rfl, ⟨jq16_set (by decide) (by decide) (by decide) hJ.1, vt_set (by decide) hJ.2⟩, lk_set_self _ _ _,
      by rw [TxAl.lk_setVar_ne (by decide)]; exact hQ, by rw [TxAl.lk_setVar_ne (by decide)],
      by rw [TxAl.lk_setVar_ne (by decide)]; exact hV⟩
  refine hoare_ite ?_ (hoare_skip fun s _ ⟨⟨_, hj, ha, _⟩, _⟩ => ⟨rfl, hj, by rw [agμV_zero ha]; omega⟩)
  refine hoare_ite ?_ (hoare_skip fun s _ ⟨⟨⟨_, hj, ha, _⟩, _⟩, _⟩ => ⟨rfl, hj, by rw [agμV_zero ha]; omega⟩)
  refine hoare_seq (R := fun r t => r = none ∧ JQV16 t ∧ 1 ≤ Q.toNat ∧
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
        simp at hab; subst hab
        exact hne (by simpa [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] using hxy)
      · exact h0
    rw [ev_sub2 hqe (ev_cw s 1)] at hv'; cases hv'
    obtain ⟨⟨hs2, hqh⟩, hvt'⟩ := hj
    refine ⟨rfl, ⟨⟨small16_set (by decide) (by decide) hs2, Q - BitVec.ofNat 64 1, lk_set_self _ _ _, ?_⟩,
      vt_set (by decide) hvt'⟩, hQ1, lk_set_self _ _ _, Rh, by rw [TxAl.lk_setVar_ne (by decide)]; exact hRh, hRhl,
      by rw [hrh] at hRh; exact rv_of hRh, by rw [TxAl.lk_setVar_ne (by decide)]; exact hvt⟩
    rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simpa using hQ1)]
    simp only [BitVec.toNat_ofNat]; omega
  refine hoare_seq (R := fun r t => r = none ∧ JQV16 t ∧
      ∃ Rh : BitVec 64, t.locals.lookup (nm "rhat") = some (.val (.word (Rh + V))) ∧ Rh.toNat < 2 ^ 32 ∧
        rv s0 = Rh.toNat) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assign fun s _ ⟨_, hj, h1, hq, Rh, hRh, hRhl, hrv, hvt⟩ v hv' _ => ?_
    rw [agRh_eq, ev_add2 (show ev s (.var .local (nm "rhat")) = some (.val (.word Rh)) from hRh)
      (show ev s (.var .local (nm "vtop")) = some (.val (.word V)) from hvt)] at hv'
    cases hv'
    obtain ⟨⟨hs2, hqh⟩, hvt'⟩ := hj
    obtain ⟨Q', hQ', hQ'l⟩ := hqh
    exact ⟨rfl, ⟨⟨small16_set (by decide) (by decide) hs2, Q', by rw [TxAl.lk_setVar_ne (by decide)]; exact hQ', hQ'l⟩,
      vt_set (by decide) hvt'⟩, Rh, lk_set_self _ _ _, hRhl, hrv⟩
  · refine hoare_assign fun s _ ⟨_, hj, Rh, hRh, hRhl, hrv⟩ v hv' _ => ?_
    rw [ev_cw] at hv'; cases hv'
    refine ⟨rfl, ⟨jq16_set (by decide) (by decide) (by decide) hj.1, vt_set (by decide) hj.2⟩, ?_⟩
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

theorem ag_costV16 : Inv.CostP σ guestCtx JQV16 AG ((3 + 1) * (0 + 1)) := by
  rw [eAG]
  refine Inv.costP_while agμV 3 (fun s h => h) (fun s => rfl)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAT (B := 0) (by decide_cbv))) ?_ ?_ ?_
  · intro s hs ⟨hJ, hc⟩ ht _; exact (ag_stepV16 s hJ hc s hs rfl ht).2.1
  · intro s _ _ _; unfold agμV; split; exact rf_le _; omega
  · intro k s hs ⟨hJ, hc, hk⟩ ht _; have := (ag_stepV16 s hJ hc s hs rfl ht).2.2; omega

theorem hP0_V16 : Inv.CostP σ guestCtx S16V P0 P0BV := by
  rw [eP0]
  refine Inv.costP_seq (R := JQV16) (Inv.costP_of_cost (CompactCostReplay.program_cost d64Tbl_sound (by decide_cbv)))
    (fun s hs h ht hn => ⟨(ite_hoare16 s hs h.1 ht).2, vt_keeps (by decide_cbv) h.2 (by simp [LoopExit, hn])⟩) ?_
  refine Inv.costP_dec fun s _ h v _ _ => Inv.CostP.pre (P := JQV16) ?_
    (fun t _ ht => ht ▸ ⟨jq16_set (by decide) (by decide) (by decide) h.1, vt_set (by decide) h.2⟩)
  refine Inv.costP_seq (R := Small16) ag_costV16 ?_ (dec_keep16 (by decide) (by decide) hR1_16)
  intro s _ h _ hn
  have hn' : LoopExit (evaluateHOLFiniteState s AG).1 := by simp [LoopExit, hn]
  have h1 := keepsB_sound (σ := σ) (nm "m") AG (by decide_cbv) s hn'
  have h2 := keepsB_sound (σ := σ) (nm "n") AG (by decide_cbv) s hn'
  obtain ⟨⟨⟨M, N, e1, e2, e3, e4, e5⟩, -⟩, -⟩ := h
  exact ⟨M, N, by rw [h1]; exact e1, by rw [h2]; exact e2, e3, e4, e5⟩

theorem dBody_costPV16 : Inv.CostP σ guestCtx S16V dBody dBodyPV := by
  unfold dBody
  refine seq_keepV16 (cost_assign _ _ _) (by decide_cbv) (by decide_cbv) (by decide_cbv) ?_
  refine dec_keepV16 (by decide) (by decide) (by decide) ?_
  unfold dRest
  refine dec_keepV16 (by decide) (by decide) (by decide) (dec_keepV16 (by decide) (by decide) (by decide)
    (dec_keepV16 (by decide) (by decide) (by decide) (dec_keepV16 (by decide) (by decide) (by decide) ?_)))
  exact hP0_V16

abbrev dmc9T16 : Nat := 0 + ((17 + 1) * (0 + 1) + (0 + ((8 + 1) * (0 + 1) + 0)))

theorem dmc9_costP16 : Inv.CostP σ guestCtx Small16 dmc9 dmc9T16 := by
  unfold dmc9
  refine Inv.costP_seq (R := fun s => Small16 s ∧ ∃ w : BitVec 64, s.locals.lookup (nm "j") = some (.val (.word w)) ∧
      w.toNat ≤ 17) (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun s _ h v hv _ _ => ?_
    obtain ⟨w, rfl, hw⟩ := B16.e_mn s (small16_toB16 h) v hv
    exact ⟨small16_set (by decide) (by decide) h, w, lk_set_self _ _ _, hw⟩
  refine Inv.costP_seq (R := Small16) (costP_while_inc_lowerV (C := 17) (by norm_num) (fun _ h => h)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (B := 0) (by decide_cbv)))
    (small16_keepH (fun _ h => h.1) (by decide_cbv) (by decide_cbv))
    (noContB_sound _ (by decide_cbv)) (stepsB_sound _ true _ (by decide_cbv)) ?_)
    (small16_keepH (fun _ h => h.1) (by decide_cbv) (by decide_cbv)) ?_
  · intro s ⟨M, N, e1, _, _, e4, _⟩ z hz
    rw [hz] at e1; cases e1; omega
  refine Inv.costP_seq (R := fun s => Small16 s ∧ ∃ w : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word w)) ∧
      w.toNat ≤ 8) (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun s _ h v hv _ _ => ?_
    rw [ev_cw] at hv; cases hv
    exact ⟨small16_set (by decide) (by decide) h, BitVec.ofNat 64 0, lk_set_self _ _ _, by decide⟩
  refine Inv.costP_seq (R := fun _ => True) (costP_while_inc_lowerV (C := 8) (by norm_num) (fun _ h => h)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (B := 0) (by decide_cbv)))
    (small16_keepH (fun _ h => h.1) (by decide_cbv) (by decide_cbv))
    (noContB_sound _ (by decide_cbv)) (stepsB_sound _ true _ (by decide_cbv)) ?_)
    (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))
  · intro s ⟨M, N, _, e2, _, _, e5⟩ z hz
    rw [hz] at e2; cases e2; exact e5

/-! ## 4. `divmnu` under `PreV16` (`1 ≤ n ≤ 8`, `n ≤ m ≤ 16`, normalized top digit) -/

def PreV16 (s : PanSemStateFiniteExact 64 σ) : Prop :=
  Small16 s ∧ ∃ V N : BitVec 64, s.locals.lookup (nm "v") = some (.val (.word V)) ∧
    s.locals.lookup (nm "n") = some (.val (.word N)) ∧ 1 ≤ N.toNat ∧
    (rd s.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8)).toNat % 2 ^ 32 ≠ 0

theorem prev16_set {x : MlS} {v : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ}
    (hm : x ≠ nm "m") (hn : x ≠ nm "n") (hv : x ≠ nm "v") (h : PreV16 s) : PreV16 (setVarHOLFinite x v s) := by
  obtain ⟨h2, V, N, e1, e2, e3, e4⟩ := h
  exact ⟨small16_set hm hn h2, V, N, by rw [TxAl.lk_setVar_ne hv]; exact e1,
    by rw [TxAl.lk_setVar_ne hn]; exact e2, e3, e4⟩

def PreV16_2 (s : PanSemStateFiniteExact 64 σ) : Prop :=
  PreV16 s ∧ ∃ N : BitVec 64, s.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≠ 1

theorem dmc0_hoare16 : Hoare σ guestCtx PreV16 dmc0 (fun r t => r = none → PreV16_2 t) := by
  unfold dmc0
  refine hoare_ite ?_ ?_
  · refine hoare_post (Q := fun r _ => r ≠ none) ?_ (fun _ _ _ _ h hn => absurd hn h)
    refine hoare_dec fun _ _ _ _ _ _ => ?_
    refine hoare_dec fun _ _ _ _ _ _ => ?_
    refine hoare_seq (R := fun _ _ => True) (T11.triv_hoare _) (fun _ _ _ hr _ _ => hr) ?_
    refine hoare_seq (R := fun _ _ => True) (T11.triv_hoare _) (fun _ _ _ hr _ _ => hr) ?_
    refine hoare_seq (R := fun _ _ => True) (T11.triv_hoare _) (fun _ _ _ hr _ _ => hr) ?_
    exact hoare_return fun _ _ _ _ _ => by simp
  · refine hoare_skip fun s _ ⟨h, hc⟩ _ => ⟨h, ?_⟩
    obtain ⟨_, V, N, _, hn, _⟩ := h
    refine ⟨N, hn, fun h1 => ?_⟩
    rw [ev_cmp (ev_var hn) (ev_cw _ _)] at hc
    have : N = BitVec.ofNat 64 1 := BitVec.eq_of_toNat_eq (by simpa using h1)
    subst this
    simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hc

theorem cd_loop16 {cap : Nat} {body : ProgHOL 64}
    (hcost : InitECandidate.Solver.Tight.costFinP body = some 0)
    (hst : stepsB (nm "i") false body = true)
    (hk1 : keepsB (nm "m") body = true) (hk2 : keepsB (nm "n") body = true) :
    Inv.CostP σ guestCtx (fun s => Small16 s ∧ wordOf s (nm "i") ≤ cap)
      (.while (.cmp .lower (cw 0) (.var .local (nm "i"))) body) (cap * (0 + 1)) := by
  refine loop_costP (I := Small16) (cap := cap) (nonzero_lower_zero _) (stepsB_sound _ false body hst) (fun _ h => h)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (B := 0) hcost)) ?_
  intro s _ ⟨h, _⟩ _ hn
  have hn' : LoopExit (evaluateHOLFiniteState s body).1 := by rcases hn with h | h <;> simp [LoopExit, h]
  obtain ⟨M, N, e1, e2, e3, e4, e5⟩ := h
  exact ⟨M, N, (keepsB_sound (σ := σ) _ body hk1 s hn').trans e1,
    (keepsB_sound (σ := σ) _ body hk2 s hn').trans e2, e3, e4, e5⟩

def bdmExact16 : Nat := max (0 + ((16 * (aPrice2 + 1)) + 0)) 0 + (1 + 0 + (0 + (8 * (0 + 1) + (0 + (0 + (0 +
  (16 * (0 + 1) + (0 + (0 + ((17 * (dBodyPV + 1)) + dmc9T16))))))))))

theorem bdm_costP16 : Inv.CostP σ guestCtx PreV16 dmBody bdmExact16 := by
  unfold dmBody bdmExact16
  refine Inv.costP_dec fun s _ h v _ _ => Inv.CostP.pre (P := PreV16) ?_ (by rintro t _ rfl; exact prev16_set (by decide) (by decide) (by decide) h)
  refine Inv.costP_dec fun s _ h v _ _ => Inv.CostP.pre (P := PreV16) ?_ (by rintro t _ rfl; exact prev16_set (by decide) (by decide) (by decide) h)
  refine Inv.costP_seq (R := PreV16_2) (Inv.CostP.pre B16.chunk0_costP (fun _ _ h => small16_toB16 h.1)) dmc0_hoare16 ?_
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
  obtain ⟨⟨hS16, V, N, hv, hn, hN1, hX⟩, N', hn', hN'1⟩ := h1
  rw [hn] at hn'; cases hn'
  obtain ⟨M, N'', hm, hn'', hNM, hM16, hN8⟩ := hS16
  rw [hn] at hn''; cases hn''
  have hN2 : 2 ≤ N.toNat := by omega
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (CompactCostReplay.accepted (f := nm "nlz32") (B := 0) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial) (nlz_val.and nlz_mem) ?_
  rintro s3 _ rfl vs hvs callee v st ⟨hR, hmem⟩ _ _
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  rw [evs_nil] at hr1; cases hr1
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
  refine Inv.CostP.pre (P := fun t => Small16 t ∧ LK W V N M S t ∧
      rd t.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8) = X0) ?_ ?_
  rotate_left
  · rintro t _ rfl
    refine ⟨⟨M, N, ?_, ?_, hNM, hM16, hN8⟩, ⟨?_, ?_, ?_, ?_, ?_, lk_set_self _ _ _⟩, ?_⟩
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
    · show rd st.memory _ = _; rw [hmem]; rfl
  refine Inv.costP_seq (R := fun t => (Small16 t ∧ wordOf t (nm "i") ≤ 8) ∧ I2 W V N M S X0 t)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc1) (B := 0) (by decide_cbv))) ?_ ?_
  · refine hoare_assign fun t _ ⟨hs16, hL, hx⟩ v hv _ _ => ?_
    rw [ev_sub2 (ev_var hL.1) (ev_cw _ 1)] at hv; cases hv
    have hI := toNat_sub1 (N := N) (by omega)
    refine ⟨⟨small16_set (by decide) (by decide) hs16, by rw [T11.lk_wordOf (lk_set_self _ _ _), hI]; omega⟩,
      lk_set (by decide) hL, _, lk_set_self _ _ _, by rw [hI], fun _ => hx, fun h => absurd h (by rw [hI]; omega)⟩
  refine Inv.costP_seq (R := fun t => Small16 t ∧ LK W V N M S t ∧ G W N t)
    (Inv.CostP.pre (cd_loop16 (cap := 8) (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv)) (fun _ _ h => h.1)) ?_ ?_
  · exact T11.hoare_and2 (small16_keepH (fun _ h => h.1.1) (by decide_cbv) (by decide_cbv))
      (hoare_pre (dmc2_hoare W V N M S X0 hN2 hN8 hS hSX) (fun _ _ h => h.2))
  refine Inv.costP_seq (R := fun t => Small16 t ∧ LK W V N M S t ∧ G W N t)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc3) (B := 0) (by decide_cbv)))
    (T11.fix3 (dmc3_hoare W V N M S hN2 hN8 (Pr := Small16) (fun _ _ h => h))) ?_
  refine Inv.costP_seq (R := fun t => Small16 t ∧ LK W V N M S t ∧ G W N t)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc4) (B := 0) (by decide_cbv)))
    (T11.fix3 (dmc4_hoare16 W V N M S hN2 hN8 hM16 (Pr := Small16) (fun _ _ h => h))) ?_
  refine Inv.costP_seq (R := I6_16 W V N M S Small16)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc5) (B := 0) (by decide_cbv))) ?_ ?_
  · refine hoare_assign fun t _ ⟨hs16, hL, hG⟩ v hv _ _ => ?_
    rw [ev_sub2 (ev_var hL.2.1) (ev_cw _ 1)] at hv; cases hv
    exact ⟨⟨small16_set (by decide) (by decide) hs16, lk_set (by decide) hL⟩, hG, _, lk_set_self _ _ _,
      by rw [toNat_sub1 (by omega)]; omega⟩
  refine Inv.costP_seq (R := fun t => Small16 t ∧ LK W V N M S t ∧ G W N t)
    (Inv.CostP.pre (cd_loop16 (cap := 16) (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv))
      (fun _ _ h => ⟨h.1.1, by obtain ⟨I, hI, hI16⟩ := h.2.2; rw [T11.lk_wordOf hI]; exact hI16⟩))
    (T11.fix3 (dmc6_hoare16 W V N M S hN2 hN8 (Pr := Small16) (fun _ _ h => h)
      (fun _ _ h => small16_set (by decide) (by decide) h) (fun _ h => h))) ?_
  refine Inv.costP_seq (R := fun t => Small16 t ∧ LK W V N M S t ∧ G W N t)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc7) (B := 0) (by decide_cbv)))
    (T11.fix3 (dmc7_hoare W V N M S hN2 hN8 (Pr := Small16) (fun _ _ h => h))) ?_
  refine Inv.costP_dec fun t _ ⟨hs16, hL, hG⟩ vt hvt _ => Inv.CostP.pre (P := S16V) ?_ ?_
  rotate_left
  · rintro u _ rfl
    have := ev_ld' (ev_add2 (ev_var hL.2.2.2.2.1) (ev_mul2 (ev_sub2 (ev_var hL.1) (ev_cw _ 1)) (ev_cw _ 8))) hvt
    subst this
    exact ⟨small16_set (by decide) (by decide) hs16, _, lk_set_self _ _ _, hG.1, hG.2⟩
  refine dec_keepV16 (by decide) (by decide) (by decide) ?_
  refine Inv.costP_seq (R := fun t => S16V t ∧ wordOf t (nm "j") ≤ 17)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc8) (B := 0) (by decide_cbv))) ?_ ?_
  · refine hoare_assign fun t _ h v hv _ _ => ?_
    obtain ⟨w, rfl, hw⟩ := B16.e_mn t (small16_toB16 h.1) v hv
    exact ⟨s16v_set (by decide) (by decide) (by decide) h, by rw [T11.lk_wordOf (lk_set_self _ _ _)]; exact hw⟩
  refine Inv.costP_seq (R := Small16) ?_ (small16_keepH (fun _ h => h.1.1) (by decide_cbv) (by decide_cbv)) dmc9_costP16
  refine loop_costP (I := S16V) (cap := 17) (nonzero_lower_zero _) (stepsB_sound _ false dBody steps_j) (fun _ h => h)
    (Inv.CostP.pre dBody_costPV16 (fun _ _ h => h.1)) ?_
  intro u _ ⟨h, _⟩ _ hn
  have hn' : LoopExit (evaluateHOLFiniteState u dBody).1 := by rcases hn with h | h <;> simp [LoopExit, h]
  obtain ⟨⟨M', N', e1, e2, e3, e4, e5⟩, hvt⟩ := h
  exact ⟨⟨M', N', (keepsB_sound (σ := σ) _ dBody (by decide_cbv) u hn').trans e1,
    (keepsB_sound (σ := σ) _ dBody (by decide_cbv) u hn').trans e2, e3, e4, e5⟩, vt_keeps (by decide_cbv) hvt hn'⟩

def PreD16 (vs : List (ValueHOL 64)) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ MM N V : BitVec 64, vs[3]? = some (.val (.word MM)) ∧ vs[5]? = some (.val (.word N)) ∧
    vs[4]? = some (.val (.word V)) ∧ N.toNat ≤ MM.toNat ∧ MM.toNat ≤ 16 ∧ 1 ≤ N.toNat ∧ N.toNat ≤ 8 ∧
    (rd s.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8)).toNat % 2 ^ 32 ≠ 0

theorem bdm_callee16 : Inv.CalleeCostP σ guestCtx (nm "divmnu") PreD16 bdmExact16 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hall⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_dm hl
  refine Inv.CostP.pre bdm_costP16 ?_
  rintro s _ ⟨hloc, MM, N, V, h3, h5, h4, hle, h16, h1, h8, hX⟩
  have hl5 : 5 < vs.length := by
    rcases vs with _ | ⟨_, _ | ⟨_, _ | ⟨_, _ | ⟨_, _ | ⟨_, _ | ⟨_, _⟩⟩⟩⟩⟩⟩ <;> simp_all
  have e3 := (hall 3 (by simp [dmParams]) (by omega)).1
  have e4 := (hall 4 (by simp [dmParams]) (by omega)).1
  have e5 := (hall 5 (by simp [dmParams]) hl5).1
  rw [List.getElem?_eq_getElem (by omega)] at h3 h4
  rw [List.getElem?_eq_getElem hl5] at h5
  simp only [Option.some.injEq] at h3 h4 h5
  refine ⟨⟨MM, N, ?_, ?_, hle, h16, h8⟩, V, N, ?_, ?_, h1, hX⟩
  · rw [hloc, ← h3]; exact e3
  · rw [hloc, ← h5]; exact e5
  · rw [hloc, ← h4]; exact e4
  · rw [hloc, ← h5]; exact e5

/-! ## 5. `digits_divmod(u, m, d)` for `m ≤ 16` and `d ≠ 0` -/

section DD16F
open InitECandidate.Solver.MemSafe.Helpers (ddTail ddZero ddBody digit digit_ne_zero mask32 ZeroFrom DLR DLRet dl_off
  funSpec_digits_len code_digits_divmod)
open InitECandidate.Solver.Divm.T5 (ddz_cost leafG CD TC Wd wd_set wd_keep dl_ret)
open InitECandidate.Solver.Divm.T6 (a_ne_ws vAddr digit_lt NZ nz_wv)

def LeK (K : Nat) (x : MlS) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ w : BitVec 64, s.locals.lookup x = some (.val (.word w)) ∧ w.toNat ≤ K

theorem leK_set {K : Nat} {x y : MlS} {v : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ} (h : y ≠ x) (hw : LeK K x s) :
    LeK K x (setVarHOLFinite y v s) := by
  obtain ⟨w, hw, hK⟩ := hw; exact ⟨w, by rw [TxAl.lk_setVar_ne h]; exact hw, hK⟩

theorem leK_keep {K : Nat} {x : MlS} {p : ProgHOL 64} (hk : keepsB x p = true) {s : PanSemStateFiniteExact 64 σ}
    (hn : (evaluateHOLFiniteState s p).1 = none) (hw : LeK K x s) : LeK K x (evaluateHOLFiniteState s p).2 := by
  obtain ⟨w, hw, hK⟩ := hw; exact ⟨w, (keepsB_sound (σ := σ) x p hk s (Or.inl hn)).trans hw, hK⟩

def QU16 (s : PanSemStateFiniteExact 64 σ) : Prop := Wd (nm "u") s ∧ LeK 16 (nm "m") s
def QA16 (s : PanSemStateFiniteExact 64 σ) : Prop := Wd (nm "u") s ∧ Wd (nm "v") s ∧ LeK 16 (nm "m") s
def QB16 (s : PanSemStateFiniteExact 64 σ) : Prop := Wd (nm "u") s ∧ LeK 16 (nm "m") s ∧ LeK 8 (nm "n") s
def QC16 (s : PanSemStateFiniteExact 64 σ) : Prop := LeK 8 (nm "n") s ∧ LeK 16 (nm "mm") s
def QCi16 (s : PanSemStateFiniteExact 64 σ) : Prop :=
  QC16 s ∧ ∃ w : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ 16
def QD16 (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N MM : BitVec 64, s.locals.lookup (nm "n") = some (.val (.word N)) ∧
    s.locals.lookup (nm "mm") = some (.val (.word MM)) ∧ N.toNat ≤ MM.toNat ∧ MM.toNat ≤ 16 ∧ N.toNat ≤ 8
def QDi16 (s : PanSemStateFiniteExact 64 σ) : Prop :=
  QD16 s ∧ ∃ w : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ 8

theorem qc16_keep {p : ProgHOL 64} (hk1 : keepsB (nm "n") p = true) (hk2 : keepsB (nm "mm") p = true) :
    Hoare σ guestCtx QC16 p (fun r t => r = none → QC16 t) :=
  fun _ _ ⟨h1, h2⟩ _ hnone => ⟨leK_keep hk1 hnone h1, leK_keep hk2 hnone h2⟩

theorem qd16_keep {p : ProgHOL 64} (hk1 : keepsB (nm "n") p = true) (hk2 : keepsB (nm "mm") p = true) :
    Hoare σ guestCtx QD16 p (fun r t => r = none → QD16 t) :=
  fun _ _ ⟨N, MM, hn, hmm, hle, h16, h8⟩ _ hnone =>
    ⟨N, MM, (keepsB_sound (σ := σ) _ p hk1 _ (Or.inl hnone)).trans hn,
      (keepsB_sound (σ := σ) _ p hk2 _ (Or.inl hnone)).trans hmm, hle, h16, h8⟩

theorem qd16_set {x : MlS} {v : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ} (h1 : x ≠ nm "n") (h2 : x ≠ nm "mm")
    (h : QD16 s) : QD16 (setVarHOLFinite x v s) := by
  obtain ⟨N, MM, hn, hmm, hle, h16, h8⟩ := h
  exact ⟨N, MM, by rw [TxAl.lk_setVar_ne h1]; exact hn, by rw [TxAl.lk_setVar_ne h2]; exact hmm, hle, h16, h8⟩

def QE16 (N V X : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ MM : BitVec 64, t.locals.lookup (nm "n") = some (.val (.word N)) ∧
    t.locals.lookup (nm "mm") = some (.val (.word MM)) ∧ N.toNat ≤ MM.toNat ∧ MM.toNat ≤ 16 ∧
    t.locals.lookup (nm "v") = some (.val (.word V)) ∧
    rd t.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8) = X

theorem l_tail16 (N V X : BitVec 64) (h1 : 1 ≤ N.toNat) (h8 : N.toNat ≤ 8) (hX : X.toNat % 2 ^ 32 ≠ 0) :
    Inv.CostP σ guestCtx (QE16 N V X) (.seq CD TC) ((1 + bdmExact16 + 0) + 1) := by
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (leafG (by decide_cbv)))
  refine Inv.costP_callD bdm_callee16 ?_
  rintro s _ ⟨MM, hn, hmm, hle, h16, hv, hx⟩ vs hvs callee
  obtain ⟨a1, r1, rfl, -, h1'⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, -, h2⟩ := evs_cons_inv h1'
  obtain ⟨a3, r3, rfl, -, h3⟩ := evs_cons_inv h2
  obtain ⟨a4, r4, rfl, h4, h4'⟩ := evs_cons_inv h3
  obtain ⟨a5, r5, rfl, h5, h5'⟩ := evs_cons_inv h4'
  obtain ⟨a6, r6, rfl, h6, h6'⟩ := evs_cons_inv h5'
  rw [ev_lv, hmm] at h4; rw [ev_lv, hv] at h5; rw [ev_lv, hn] at h6
  cases h4; cases h5; cases h6
  exact ⟨MM, N, V, rfl, rfl, rfl, hle, h16, h1, h8, by show (rd s.memory _).toNat % 2 ^ 32 ≠ 0; rw [hx]; exact hX⟩

def tailPrice16 : Nat := ((BitVec.ofNat 64 16).toNat + 1) * (0 + 1) + (1 + (0 + (((BitVec.ofNat 64 8).toNat + 1) * (0 + 1) +
  ((1 + bdmExact16 + 0) + 1))))

def PT16 (W N X : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  QCi16 t ∧ t.locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) ∧
    t.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) ∧
    t.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) ∧
    t.locals.lookup (nm "n") = some (.val (.word N)) ∧ rd t.memory (vAddr W N) = X

def Pl1_16 (W N : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  QC16 t ∧ t.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) ∧
    t.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) ∧
    t.locals.lookup (nm "n") = some (.val (.word N))

def Pl2_16 (W N : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  QD16 t ∧ t.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) ∧
    t.locals.lookup (nm "n") = some (.val (.word N))

theorem l_ddtail16 (W N X : BitVec 64) (h1 : 1 ≤ N.toNat) (h8 : N.toNat ≤ 8) (hX : X.toNat % 2 ^ 32 ≠ 0) :
    Inv.CostP σ guestCtx (PT16 W N X) ddTail tailPrice16 := by
  unfold ddTail tailPrice16
  refine Inv.costP_seq (R := ZF "q" (W + BitVec.ofNat 64 216) (vAddr W N) X (Pl1_16 W N))
    (Inv.CostP.pre (ddz_cost (I := QC16) (fun s h => h) (qc16_keep (by decide_cbv) (by decide_cbv)) (by decide_cbv)
      (by decide_cbv) (by decide_cbv)) (fun _ _ h => h.1))
    (hoare_conseq (ddZero_frame (by decide) (fun I hI => a_ne_ws (K := 16) h1 h8 (by simpa using hI) (by norm_num))
        (fun s v h => ⟨⟨leK_set (by decide) h.1.1, leK_set (by decide) h.1.2⟩,
          by rw [TxAl.lk_setVar_ne (by decide)]; exact h.2.1, by rw [TxAl.lk_setVar_ne (by decide)]; exact h.2.2.1,
          by rw [TxAl.lk_setVar_ne (by decide)]; exact h.2.2.2⟩)
        (fun s m h => h) (fun s h => h))
      (fun s _ h => ⟨⟨h.1.1, h.2.2.1, h.2.2.2.1, h.2.2.2.2.1⟩, h.2.1, h.2.2.2.2.2⟩) (fun r t _ _ q => q)) ?_
  refine Inv.costP_seq (R := fun t => (Pl2_16 W N t ∧ t.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352)))) ∧
      rd t.memory (vAddr W N) = X) (Inv.costP_of_cost (leafG (by decide_cbv))) ?_ ?_
  · refine hoare_ite ?_ ?_
    · exact hoare_tailCall (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ h => by cases h
    · refine hoare_skip fun s _ ⟨⟨⟨⟨⟨N', hn', hN'⟩, ⟨MM, hmm, hMM⟩⟩, hr, hv, hn⟩, _, hx⟩, hc⟩ _ =>
        ⟨⟨⟨⟨N', MM, hn', hmm, ?_, hMM, hN'⟩, hv, hn⟩, hr⟩, hx⟩
      obtain ⟨x, y, hx, hy, hxy⟩ := ev_cmp_inv hc
      rw [ev_lv, hmm] at hx; rw [ev_lv, hn'] at hy
      cases hx; cases hy
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hxy
      by_contra hlt
      have : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .lower MM N' = true := by
        simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, BitVec.lt_def, decide_eq_true_eq]; omega
      rw [this] at hxy; simp at hxy
  refine Inv.costP_seq (R := fun t => QDi16 t ∧ ZF "r" (W + BitVec.ofNat 64 352) (vAddr W N) X (Pl2_16 W N) t)
    (Inv.costP_of_cost (leafG (p := .assign .local (nm "i") (cw 0)) (by decide_cbv))) ?_ ?_
  · refine hoare_assign fun s _ ⟨⟨⟨⟨N', MM, hn, hmm, hle, h16', h8'⟩, hv, hnn⟩, hr⟩, hx⟩ v hv' _ _ => ?_
    rw [ev_cw] at hv'; cases hv'
    refine ⟨⟨⟨N', MM, by rw [TxAl.lk_setVar_ne (by decide)]; exact hn, by rw [TxAl.lk_setVar_ne (by decide)]; exact hmm,
      hle, h16', h8'⟩, BitVec.ofNat 64 0, lk_set_self _ _ _, by decide⟩,
      ⟨⟨N', MM, by rw [TxAl.lk_setVar_ne (by decide)]; exact hn, by rw [TxAl.lk_setVar_ne (by decide)]; exact hmm,
      hle, h16', h8'⟩, by rw [TxAl.lk_setVar_ne (by decide)]; exact hv, by rw [TxAl.lk_setVar_ne (by decide)]; exact hnn⟩,
      by rw [TxAl.lk_setVar_ne (by decide)]; exact hr, hx⟩
  refine Inv.costP_seq (R := ZF "r" (W + BitVec.ofNat 64 352) (vAddr W N) X (Pl2_16 W N))
    (Inv.CostP.pre (ddz_cost (I := QD16) (fun s h => h) (qd16_keep (by decide_cbv) (by decide_cbv)) (by decide_cbv)
      (by decide_cbv) (by decide_cbv)) (fun _ _ h => h.1))
    (hoare_conseq (ddZero_frame (by decide) (fun I hI => a_ne_ws (K := 8) h1 h8 (by simpa using hI) (by norm_num))
        (fun s v h => ⟨qd16_set (by decide) (by decide) h.1,
          by rw [TxAl.lk_setVar_ne (by decide)]; exact h.2.1, by rw [TxAl.lk_setVar_ne (by decide)]; exact h.2.2⟩)
        (fun s m h => h) (fun s h => h))
      (fun s _ h => h.2) (fun r t _ _ q => q)) ?_
  refine Inv.CostP.pre (l_tail16 N (W + BitVec.ofNat 64 560) X h1 h8 hX) ?_
  rintro t _ ⟨⟨⟨N', MM, hn, hmm, hle, h16', _⟩, hv, hnn⟩, _, hx⟩
  rw [hn] at hnn; cases hnn
  exact ⟨MM, hn, hmm, hle, h16', hv, hx⟩

def PB16 (W N X : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  QB16 t ∧ t.locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) ∧
    t.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) ∧
    t.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) ∧
    t.locals.lookup (nm "n") = some (.val (.word N)) ∧ rd t.memory (vAddr W N) = X

theorem l_mm16 (W N X : BitVec 64) (h1 : 1 ≤ N.toNat) (h8 : N.toNat ≤ 8) (hX : X.toNat % 2 ^ 32 ≠ 0) :
    Inv.CostP σ guestCtx (PB16 W N X)
      (.decCall (nm "mm") .one (nm "digits_len") [lv (nm "u"), lv (nm "m")] (.dec (nm "i") .one (cw 0) ddTail))
      (1 + (16 * (dlIt + 1) + 0) + tailPrice16) := by
  refine FourthConditionalCallCost.costP_decCall (Pre := DLPre 16) (dl_callee 16) ?_ (funSpec_digits_len guestCtx_code) ?_
  · rintro s _ ⟨⟨_, ⟨M, hm, hM⟩, _⟩, _⟩ vs hvs callee
    obtain ⟨a, r1, rfl, -, h1'⟩ := evs_cons_inv hvs
    obtain ⟨b, r2, rfl, hb, _⟩ := evs_cons_inv h1'
    rw [ev_lv, hm] at hb; cases hb
    exact ⟨M, rfl, hM⟩
  rintro s _ ⟨⟨⟨U, hu⟩, ⟨M, hm, hM⟩, hn8⟩, hq, hr, hv, hn, hx⟩ vs hvs callee v st hR _ _
  obtain ⟨w, rfl, hw⟩ := dl_ret hvs (by rw [ev_lv]; exact hu) (by rw [ev_lv]; exact hm) hR
  have hmem : st.memory = s.memory := (hR ⟨by simp, by simp⟩).2.1
  refine Inv.costP_dec fun t _ ht val hval _ => Inv.CostP.pre (l_ddtail16 W N X h1 h8 hX) ?_
  rintro t' _ rfl
  subst ht
  rw [ev_cw] at hval; cases hval
  have k : ∀ x, x ≠ nm "mm" → x ≠ nm "i" → ∀ y,
      s.locals.lookup x = y → (setVarHOLFinite (nm "i") (.val (.word (BitVec.ofNat 64 0)))
        (setVarHOLFinite (nm "mm") (.val (.word w)) { st with locals := s.locals })).locals.lookup x = y := by
    intro x h1 h2 y hy
    rw [TxAl.lk_setVar_ne (Ne.symm h2), TxAl.lk_setVar_ne (Ne.symm h1)]; exact hy
  obtain ⟨N', hn', hN'⟩ := hn8
  refine ⟨⟨⟨⟨N', k _ (by decide) (by decide) _ hn', hN'⟩, ⟨w, ?_, by omega⟩⟩, BitVec.ofNat 64 0, lk_set_self _ _ _, by decide⟩,
    k _ (by decide) (by decide) _ hq, k _ (by decide) (by decide) _ hr, k _ (by decide) (by decide) _ hv,
    k _ (by decide) (by decide) _ hn, ?_⟩
  · rw [TxAl.lk_setVar_ne (by decide)]; exact lk_set_self _ _ _
  · show rd st.memory _ = X; rw [hmem]; exact hx

def PA16 (W : BitVec 64) (as : List (BitVec 64)) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  QA16 t ∧ t.locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) ∧
    t.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) ∧
    t.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) ∧
    ∀ k, k < 8 → rd t.memory (W + BitVec.ofNat 64 560 + BitVec.ofNat 64 (8 * k)) = digit as k

theorem l_n16 (W : BitVec 64) (as : List (BitVec 64)) (hlen : as.length = 4) (hnz : ∃ j, ∃ h : j < as.length, as[j] ≠ 0) :
    Inv.CostP σ guestCtx (PA16 W as)
      (.decCall (nm "n") .one (nm "digits_len") [lv (nm "v"), cw 8]
        (.decCall (nm "mm") .one (nm "digits_len") [lv (nm "u"), lv (nm "m")] (.dec (nm "i") .one (cw 0) ddTail)))
      (1 + (8 * (dlIt + 1) + 0) + (1 + (16 * (dlIt + 1) + 0) + tailPrice16)) := by
  refine FourthConditionalCallCost.costP_decCall (Pre := DLPre 8) (dl_callee 8) ?_
    ((funSpec_digits_len guestCtx_code).and dl_nz) ?_
  · rintro s _ _ vs hvs callee
    obtain ⟨a, r1, rfl, -, h1⟩ := evs_cons_inv hvs
    obtain ⟨b, r2, rfl, hb, _⟩ := evs_cons_inv h1
    rw [ev_cw] at hb; cases hb
    exact ⟨_, rfl, by decide⟩
  rintro s _ ⟨⟨hu, _, hm⟩, hq, hr, hv, hdg⟩ vs hvs callee v st ⟨hR1, hR2⟩ _ _
  obtain ⟨va, vb, rfl, ha, hb⟩ := Spec.Inv.evs_two_inv hvs
  rw [ev_lv, hv] at ha; cases ha
  rw [ev_cw] at hb; cases hb
  have hd := hR1 ⟨by simp, by simp⟩
  have hmem : st.memory = s.memory := hd.2.1
  obtain ⟨N, rfl, hN8', hz⟩ := hd.2.2 v rfl _ _ rfl
  have hnz' := hR2 _ rfl _ _ rfl N rfl
  have hN8 : N.toNat ≤ 8 := by simpa using hN8'
  have h1 : 1 ≤ N.toNat := by
    by_contra h0
    have hZ := hz (by omega)
    obtain ⟨j, hj, hne⟩ := hnz
    have hj4 : j < 4 := hlen ▸ hj
    rcases digit_ne_zero hj hne with h | h
    · apply h; rw [← hdg (2 * j) (by omega)]; exact hZ (2 * j) (by omega) (by simp; omega)
    · apply h; rw [← hdg (2 * j + 1) (by omega)]; exact hZ (2 * j + 1) (by omega) (by simp; omega)
  have hXd := hdg (N.toNat - 1) (by omega)
  have hX : (rd s.memory (W + BitVec.ofNat 64 560 + BitVec.ofNat 64 (8 * (N.toNat - 1)))).toNat % 2 ^ 32 ≠ 0 := by
    rw [hXd, Nat.mod_eq_of_lt (digit_lt _ _)]
    intro h0; apply hnz' h1
    show rd s.memory _ = 0
    rw [hXd]; exact BitVec.eq_of_toNat_eq (by simpa using h0)
  refine Inv.CostP.pre (l_mm16 W N _ h1 hN8 hX) ?_
  rintro t _ rfl
  have k : ∀ x, x ≠ nm "n" → ∀ y, s.locals.lookup x = y →
      (setVarHOLFinite (nm "n") (.val (.word N)) { st with locals := s.locals }).locals.lookup x = y := by
    intro x h1 y hy; rw [TxAl.lk_setVar_ne (Ne.symm h1)]; exact hy
  refine ⟨⟨wd_set (by decide) hu, leK_set (by decide) hm, ⟨N, lk_set_self _ _ _, hN8⟩⟩,
    k _ (by decide) _ hq, k _ (by decide) _ hr, k _ (by decide) _ hv, lk_set_self _ _ _, ?_⟩
  show rd st.memory _ = _
  rw [hmem, vAddr, dl_off h1]

def ddPrice16 : Nat := 1 + (1 + (8 * (dlIt + 1) + 0) + (1 + (16 * (dlIt + 1) + 0) + tailPrice16))

theorem l_dd16 (as : List (BitVec 64)) (hlen : as.length = 4) (hnz : ∃ j, ∃ h : j < as.length, as[j] ≠ 0) :
    Inv.CostP σ guestCtx (fun t => QU16 t ∧ t.locals.lookup (nm "d") = some (wv as)) ddBody ddPrice16 := by
  unfold ddBody ddPrice16
  refine Inv.costP_dec fun s0 _ h0 vq hvq _ => ?_
  obtain ⟨W, y, hW, hy, rfl⟩ := Spec.Inv.ev_add2_inv hvq
  rw [ev_cw] at hy; cases hy
  refine Inv.costP_dec fun s1 _ h1 vr hvr _ => ?_
  subst h1
  obtain ⟨W1, y, hW1, hy, rfl⟩ := Spec.Inv.ev_add2_inv hvr
  rw [ev_cw] at hy; cases hy
  have e1 : W = W1 := by
    have : ev s0 (.var .global (nm "u256_ws")) = some (.val (.word W1)) := hW1
    rw [hW] at this; cases this; rfl
  subst e1
  refine Inv.costP_dec fun s2 _ h2 vv hvv _ => ?_
  subst h2
  obtain ⟨W2, y, hW2, hy, rfl⟩ := Spec.Inv.ev_add2_inv hvv
  rw [ev_cw] at hy; cases hy
  have e2 : W = W2 := by
    have : ev s0 (.var .global (nm "u256_ws")) = some (.val (.word W2)) := hW2
    rw [hW] at this; cases this; rfl
  subst e2
  obtain ⟨⟨U, hu⟩, hm⟩ := h0.1
  have hd := h0.2
  refine Inv.costP_seq (R := PA16 W as)
    (Inv.costP_of_cost (leafG (p := .call (some (none, none)) (nm "u256_to_digits") [lv (nm "v"), lv (nm "d")]) (by decide_cbv)))
    ?_ (l_n16 W as hlen hnz)
  refine hoare_callD u2d_val fun s3 _ hs3 vs hvs callee v st hR _ _ => ?_
  subst hs3
  obtain ⟨va, vb, rfl, ha, hb⟩ := Spec.Inv.evs_two_inv hvs
  rw [ev_lv, lk_set_self] at ha; cases ha
  rw [ev_lv, TxAl.lk_setVar_ne (by decide), TxAl.lk_setVar_ne (by decide), TxAl.lk_setVar_ne (by decide), hd] at hb
  cases hb
  have hdg := hR v rfl _ as rfl hlen
  have k : ∀ x, x ≠ nm "v" → x ≠ nm "r" → x ≠ nm "q" → ∀ y, s0.locals.lookup x = y →
      ({ st with locals := (setVarHOLFinite (nm "v") (.val (.word (W + BitVec.ofNat 64 560)))
        (setVarHOLFinite (nm "r") (.val (.word (W + BitVec.ofNat 64 352)))
          (setVarHOLFinite (nm "q") (.val (.word (W + BitVec.ofNat 64 216))) s0))).locals } :
            PanSemStateFiniteExact 64 σ).locals.lookup x = y := by
    intro x h1 h2 h3 y hy
    show (setVarHOLFinite _ _ (setVarHOLFinite _ _ (setVarHOLFinite _ _ s0))).locals.lookup x = y
    rw [TxAl.lk_setVar_ne (Ne.symm h1), TxAl.lk_setVar_ne (Ne.symm h2), TxAl.lk_setVar_ne (Ne.symm h3)]; exact hy
  obtain ⟨M, hm', hM⟩ := hm
  refine ⟨⟨⟨U, k _ (by decide) (by decide) (by decide) _ hu⟩, ⟨_, lk_set_self _ _ _⟩,
    ⟨M, k _ (by decide) (by decide) (by decide) _ hm', hM⟩⟩, ?_, ?_, lk_set_self _ _ _, hdg⟩
  · show (setVarHOLFinite _ _ (setVarHOLFinite _ _ (setVarHOLFinite _ _ s0))).locals.lookup _ = _
    rw [TxAl.lk_setVar_ne (by decide), TxAl.lk_setVar_ne (by decide)]; exact lk_set_self _ _ _
  · show (setVarHOLFinite _ _ (setVarHOLFinite _ _ (setVarHOLFinite _ _ s0))).locals.lookup _ = _
    rw [TxAl.lk_setVar_ne (by decide)]; exact lk_set_self _ _ _

def PreDD16 (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ (U M : BitVec 64) (v : ValueHOL 64), vs[0]? = some (.val (.word U)) ∧
    vs[1]? = some (.val (.word M)) ∧ vs[2]? = some v ∧ M.toNat ≤ 16 ∧ NZ v

theorem dd_callee16 : Inv.CalleeCostP σ guestCtx (nm "digits_divmod") PreDD16 ddPrice16 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hall⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_digits_divmod hl
  rintro s hs ⟨hloc, U, M, v, h0, h1, h2, h16, hnz⟩
  have hl2 : 2 < vs.length := by
    rcases vs with _ | ⟨_, _ | ⟨_, _ | ⟨_, _⟩⟩⟩ <;> simp_all
  have e0 := (hall 0 (by simp) (by omega)).1
  have e1 := (hall 1 (by simp) (by omega)).1
  have e2 := (hall 2 (by simp) hl2).1
  have hsh := (hall 2 (by simp) hl2).2
  have hsh' : shapeEqHOL (shK 4) (shapeOfHOLExact vs[2]) = true := hsh
  obtain ⟨as, hl4, has⟩ := eq_wv_of_shapeEq hsh'
  rw [List.getElem?_eq_getElem (by omega)] at h0 h1
  rw [List.getElem?_eq_getElem hl2, has] at h2
  simp only [Option.some.injEq] at h0 h1 h2
  subst h2
  refine l_dd16 as hl4 (nz_wv hnz) s hs ⟨⟨⟨U, ?_⟩, ⟨M, ?_, h16⟩⟩, ?_⟩
  · rw [hloc, ← h0]; exact e0
  · rw [hloc, ← h1]; exact e1
  · rw [hloc, ← has]; exact e2

end DD16F

/-! ## 6. Fast `u256_mod`, `u256_mulmod`, and `u256_addmod` -/

section Ops16
open AcceptedCostOverrideRules
open InitECandidate.Solver.Divm.T6 (NZ ev_op_inv' ev_rfield_var_inv)

private def modTable6 : TblState := ([(nm "u256_divmod", InitECandidate.Solver.Divm.T6.udmPrice6)], [], [])
private theorem modTable6_sound : StateSound σ guestCtx modTable6 :=
  overrideCost_sound stateSound_empty InitECandidate.Solver.Divm.T6.udm_cost6

def modPFast : Nat := 931

theorem u256_mod_cost_fast : CalleeCost σ guestCtx (nm "u256_mod") modPFast :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_u256_mod) modTable6_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 71) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

def MNZ (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ v, s.locals.lookup (nm "m") = some v ∧ NZ v

theorem mnz_set {x : MlS} {v : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ} (h : x ≠ nm "m") (hm : MNZ s) :
    MNZ (setVarHOLFinite x v s) := by
  obtain ⟨w, hw, hnz⟩ := hm; exact ⟨w, by rw [TxAl.lk_setVar_ne h]; exact hw, hnz⟩

theorem mnz_keep {p : ProgHOL 64} (hk : keepsB (nm "m") p = true) {s : PanSemStateFiniteExact 64 σ}
    (hn : (evaluateHOLFiniteState s p).1 = none) (hm : MNZ s) : MNZ (evaluateHOLFiniteState s p).2 := by
  obtain ⟨w, hw, hnz⟩ := hm; exact ⟨w, (keepsB_sound (σ := σ) (nm "m") p hk s (Or.inl hn)).trans hw, hnz⟩

theorem mnz_of_test {t : PanSemStateFiniteExact 64 σ}
    (h : ev t (.cmp .equal (.op .or [.rfield 0 (.var .local (nm "m")), .rfield 1 (.var .local (nm "m")),
      .rfield 2 (.var .local (nm "m")), .rfield 3 (.var .local (nm "m"))]) (cw 0)) =
        some (.val (.word 0))) : MNZ t := by
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false h
  rw [ev_cw] at hy; cases hy
  obtain ⟨ws, hws, hop⟩ := ev_op_inv' hx
  obtain ⟨v0, r0, e0, h0, t0⟩ := evs_cons_inv hws
  obtain ⟨v1, r1, e1, h1, t1⟩ := evs_cons_inv t0
  obtain ⟨v2, r2, e2, h2, t2⟩ := evs_cons_inv t1
  obtain ⟨v3, r3, e3, h3, t3⟩ := evs_cons_inv t2
  subst e1 e2 e3
  rw [evs_nil] at t3; cases t3
  rcases ws with _ | ⟨a0, _ | ⟨a1, _ | ⟨a2, _ | ⟨a3, _ | ⟨a4, ws⟩⟩⟩⟩⟩ <;>
    simp only [List.map_cons, List.map_nil, List.cons.injEq, reduceCtorEq, and_false, false_and,
      List.cons_ne_nil] at e0
  obtain ⟨rfl, rfl, rfl, rfl, -⟩ := e0
  obtain ⟨f0, hf0, g0⟩ := ev_rfield_var_inv h0
  obtain ⟨f1, hf1, g1⟩ := ev_rfield_var_inv h1
  obtain ⟨f2, hf2, g2⟩ := ev_rfield_var_inv h2
  obtain ⟨f3, hf3, g3⟩ := ev_rfield_var_inv h3
  rw [hf0] at hf1 hf2 hf3
  simp only [Option.some.injEq, ValueHOL.rStruct.injEq] at hf1 hf2 hf3
  subst hf1 hf2 hf3
  have hne := equal_false hxy
  have hx' : x = a0 ||| (a1 ||| (a2 ||| (a3 ||| 0#64))) := by
    simp only [wordOpHOL, wordOp, List.foldr_cons, List.foldr_nil, Option.some.injEq] at hop
    exact hop.symm
  refine ⟨.rStruct f0, hf0, f0, rfl, ?_⟩
  by_cases h0' : a0 ≠ 0
  · exact ⟨0, by decide, a0, g0, h0'⟩
  · by_cases h1' : a1 ≠ 0
    · exact ⟨1, by decide, a1, g1, h1'⟩
    · by_cases h2' : a2 ≠ 0
      · exact ⟨2, by decide, a2, g2, h2'⟩
      · by_cases h3' : a3 ≠ 0
        · exact ⟨3, by decide, a3, g3, h3'⟩
        · push_neg at h0' h1' h2' h3'
          subst h0' h1' h2' h3'
          exact absurd (by simpa using hx') hne

def UMNZ (s : PanSemStateFiniteExact 64 σ) : Prop := B16.Wd (nm "u") s ∧ MNZ s

theorem ddCall16 (k : Nat) (hk : k ≤ 16) :
    Inv.CostP σ guestCtx UMNZ
      (.call none (nm "digits_divmod") [ExpHOL.var .local (nm "u"), cw k, ExpHOL.var .local (nm "m")])
      (1 + ddPrice16 + 0) := by
  refine Inv.costP_call dd_callee16 ?_ (fun _ _ _ _ h => by cases h)
  rintro s _ ⟨⟨U, hu⟩, mv, hmv, hnz⟩ vs hvs callee
  obtain ⟨a, r1, rfl, ha, h1⟩ := evs_cons_inv hvs
  obtain ⟨b, r2, rfl, hb, h2⟩ := evs_cons_inv h1
  obtain ⟨c, r3, rfl, hc, _⟩ := evs_cons_inv h2
  have hu' : ev s (ExpHOL.var .local (nm "u")) = some (.val (.word U)) := hu
  have hm' : ev s (ExpHOL.var .local (nm "m")) = some mv := hmv
  rw [hu'] at ha; rw [ev_cw] at hb; rw [hm'] at hc
  cases ha; cases hb; cases hc
  exact ⟨U, BitVec.ofNat 64 k, mv, rfl, rfl, rfl, by simp [BitVec.toNat_ofNat]; omega, hnz⟩

theorem seqKeepUM {p q : ProgHOL 64} {b c : Nat} (hp : Inv.CostP σ guestCtx UMNZ p b)
    (hku : keepsB (nm "u") p = true) (hkm : keepsB (nm "m") p = true)
    (hq : Inv.CostP σ guestCtx UMNZ q c) :
    Inv.CostP σ guestCtx UMNZ (.seq p q) (b + c) :=
  Inv.costP_seq hp (fun _ _ ⟨hu, hm⟩ _ hn => ⟨B16.wd_keep hku hn hu, mnz_keep hkm hn hm⟩) hq

theorem decCallKeepUM {x f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {q : ProgHOL 64} {b c : Nat}
    (hxu : x ≠ nm "u") (hxm : x ≠ nm "m") (hf : CalleeCost σ guestCtx f b)
    (hq : Inv.CostP σ guestCtx UMNZ q c) :
    Inv.CostP σ guestCtx UMNZ (.decCall x sh f args q) (1 + b + c) := by
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hf)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s _ ⟨hu, hm⟩ _ _ _ _ _ _ _ _
  exact Inv.CostP.pre hq (by rintro t _ rfl; exact ⟨B16.wd_set hxu hu, mnz_set hxm hm⟩)

/-! ### `u256_mulmod` -/

def mmPFast : Nat :=
  max 0 0 + (max (1 + 0 + (max (1 + modPFast + 0) 0 + ((1 + 0 + 0) + (1 + ddPrice16 + 0)))) 0 +
    (1 + 16 + ((1 + 0 + 0) + ((1 + 0 + 0) + (1 + ddPrice16 + 0)))))

theorem u256_mulmod_body_fast : Inv.CostP σ guestCtx (fun _ => True) MulmodB.mmBody mmPFast := by
  unfold MulmodB.mmBody mmPFast
  have h0 : Cost σ guestCtx (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.op .or [ExpHOL.rfield 0 (ExpHOL.var .local (nm "m")), ExpHOL.rfield 1 (ExpHOL.var .local (nm "m")), ExpHOL.rfield 2 (ExpHOL.var .local (nm "m")), ExpHOL.rfield 3 (ExpHOL.var .local (nm "m"))]) ((cw 0))) (ProgHOL.return (ExpHOL.rstruct [(cw 0), (cw 0), (cw 0), (cw 0)])) (ProgHOL.skip)) (max 0 0) :=
    cost_ite (cost_return _) cost_skip
  refine Inv.costP_seq (R := MNZ) (Inv.costP_of_cost h0) ?_ ?_
  · exact hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h) (hoare_skip fun _ _ ⟨_, hc⟩ _ => mnz_of_test hc)
  refine Inv.costP_dec fun s _ hmnz val hval _ => Inv.CostP.pre (P := UMNZ) ?_ ?_
  · refine seqKeepUM
      (Inv.costP_ite (Inv.CostP.pre ?_ (fun _ _ h => h.1)) (Inv.CostP.pre (Inv.costP_of_cost cost_skip) (fun _ _ _ => trivial)))
      (by decide_cbv) (by decide_cbv) ?_
    · refine decCallKeepUM (by decide) (by decide) MulmodB.m64_cost ?_
      refine seqKeepUM
        (Inv.costP_of_cost (cost_ite (cost_call (Bh := 0) u256_mod_cost_fast (by intro _ _ _ _ h; cases h)) cost_skip))
        (by decide_cbv) (by decide_cbv) ?_
      exact seqKeepUM (Inv.costP_of_cost (cost_call (Bh := 0) MulmodB.z_cost (by intro _ _ _ _ h; cases h)))
        (by decide_cbv) (by decide_cbv) (ddCall16 4 (by decide))
    · refine decCallKeepUM (by decide) (by decide) MulmodB.mf_cost ?_
      exact seqKeepUM (Inv.costP_of_cost (cost_call (Bh := 0) MulmodB.z_cost (by intro _ _ _ _ h; cases h)))
        (by decide_cbv) (by decide_cbv)
        (seqKeepUM (Inv.costP_of_cost (cost_call (Bh := 0) MulmodB.z_cost (by intro _ _ _ _ h; cases h)))
          (by decide_cbv) (by decide_cbv) (ddCall16 16 (by decide)))
  · rintro t _ rfl
    obtain ⟨x, y, -, -, rfl⟩ := Spec.Inv.ev_add2_inv hval
    exact ⟨⟨_, lk_set_self _ _ _⟩, mnz_set (by decide) hmnz⟩

theorem u256_mulmod_cost_fast : CalleeCost σ guestCtx (nm "u256_mulmod") mmPFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨ps, h⟩ := SourceCost.lookupCode_some hl
  rw [MulmodB.code_mm] at h
  have : body = MulmodB.mmBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact Inv.cost_of_costP_true u256_mulmod_body_fast

/-! ### `u256_addmod` -/

def amBody : ProgHOL 64 :=
  .seq (.ite (.cmp .equal (.op .or [.rfield 0 (lv (nm "m")), .rfield 1 (lv (nm "m")),
      .rfield 2 (lv (nm "m")), .rfield 3 (lv (nm "m"))]) (cw 0))
    (.return (.rstruct [cw 0, cw 0, cw 0, cw 0])) .skip)
  (.decCall (nm "s") (shK 5) (nm "u256_add_carry") [lv (nm "a"), lv (nm "b")]
    (.dec (nm "sum") (shK 4) (.rstruct [.rfield 0 (lv (nm "s")), .rfield 1 (lv (nm "s")),
        .rfield 2 (lv (nm "s")), .rfield 3 (lv (nm "s"))])
      (.seq (.ite (.cmp .equal (.rfield 4 (lv (nm "s"))) (cw 0))
          (.call none (nm "u256_mod") [lv (nm "sum"), lv (nm "m")]) .skip)
        (.dec (nm "u") .one (.op .add [.var .global (nm "u256_ws"), cw 424])
          (.seq (.call (some (none, none)) (nm "u256_to_digits") [lv (nm "u"), lv (nm "sum")])
            (.seq (.store (.op .add [lv (nm "u"), cw 64]) (cw 1))
              (.seq (.store (.op .add [lv (nm "u"), cw 72]) (cw 0))
                (.call none (nm "digits_divmod") [lv (nm "u"), cw 10, lv (nm "m")]))))))))

theorem code_am : guestCode (nm "u256_addmod") = some ([(nm "a", shK 4), (nm "b", shK 4), (nm "m", shK 4)], amBody, shK 4) := by
  have h : fnEntry Guest.Software.guestFn_u256_addmod = (nm "u256_addmod", [(nm "a", shK 4), (nm "b", shK 4), (nm "m", shK 4)], amBody, shK 4) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 75) (by decide)) ⟨_, rfl⟩ h

theorem ac_cost : CalleeCost σ guestCtx (nm "u256_add_carry") 0 := CompactCostReplay.accepted (by decide_cbv)

def amPFast : Nat :=
  max 0 0 + (1 + 0 + (max (1 + modPFast + 0) 0 + ((1 + 0 + 0) + (0 + (0 + (1 + ddPrice16 + 0))))))

theorem u256_addmod_body_fast : Inv.CostP σ guestCtx (fun _ => True) amBody amPFast := by
  unfold amBody amPFast
  have h0 : Cost σ guestCtx (.ite (.cmp .equal (.op .or [.rfield 0 (lv (nm "m")), .rfield 1 (lv (nm "m")),
      .rfield 2 (lv (nm "m")), .rfield 3 (lv (nm "m"))]) (cw 0))
    (.return (.rstruct [cw 0, cw 0, cw 0, cw 0])) .skip) (max 0 0) :=
    cost_ite (cost_return _) cost_skip
  refine Inv.costP_seq (R := MNZ) (Inv.costP_of_cost h0) ?_ ?_
  · exact hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h) (hoare_skip fun _ _ ⟨_, hc⟩ _ => mnz_of_test hc)
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost ac_cost)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s _ hmnz _ _ _ _ _ _ _ _
  refine Inv.CostP.pre (P := MNZ) ?_ (by rintro t _ rfl; exact mnz_set (by decide) hmnz)
  refine Inv.costP_dec fun s1 _ hmnz1 _ _ _ => Inv.CostP.pre (P := MNZ) ?_ (by rintro t _ rfl; exact mnz_set (by decide) hmnz1)
  refine Inv.costP_seq (R := MNZ)
    (Inv.costP_of_cost (cost_ite (cost_call (Bh := 0) u256_mod_cost_fast (by intro _ _ _ _ h; cases h)) cost_skip))
    (fun _ _ h _ hn => mnz_keep (by decide_cbv) hn h) ?_
  refine Inv.costP_dec fun s2 _ hmnz2 val hval _ => Inv.CostP.pre (P := UMNZ) ?_ ?_
  · refine seqKeepUM (Inv.costP_of_cost (cost_call (Bh := 0) MulmodB.z_cost (by intro _ _ _ _ h; cases h)))
      (by decide_cbv) (by decide_cbv) ?_
    refine seqKeepUM (Inv.costP_of_cost (cost_store _ _)) (by decide_cbv) (by decide_cbv) ?_
    refine seqKeepUM (Inv.costP_of_cost (cost_store _ _)) (by decide_cbv) (by decide_cbv) ?_
    exact ddCall16 10 (by decide)
  · rintro t _ rfl
    obtain ⟨x, y, -, -, rfl⟩ := Spec.Inv.ev_add2_inv hval
    exact ⟨⟨_, lk_set_self _ _ _⟩, mnz_set (by decide) hmnz2⟩

theorem u256_addmod_cost_fast : CalleeCost σ guestCtx (nm "u256_addmod") amPFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨ps, h⟩ := SourceCost.lookupCode_some hl
  rw [code_am] at h
  have : body = amBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact Inv.cost_of_costP_true u256_addmod_body_fast

#eval ("bdmExact16", bdmExact16)
#eval ("ddPrice16", ddPrice16)
#eval ("mmPFast", mmPFast)
#eval ("amPFast", amPFast)

end Ops16

end InitECandidate.Solver.Divm.D16

#print axioms InitECandidate.Solver.Divm.D16.u256_mulmod_cost_fast
#print axioms InitECandidate.Solver.Divm.D16.u256_addmod_cost_fast
