import InitECandidate.Solver.SortAddr.Final

/-!
# Stride-divided `sort_elems` (`SortAddr/FastE.lean`)

When `Emin ≤ esz ≤ M ≤ 4096`:
1. Every merge step increases `off(dst + k * esz)` by `esz ≥ Emin`, so the divided measure
   `(Lh + 4096 - off(dst + k * esz)) / esz` drops by 1 per step and each merge loop runs at most
   `QSE Emin = (2^35 + 8 + 4096) / Emin + 2` times (`Emin×` tighter than `QS`).
2. In `pLoop`, the divided amortized potential `Cc * ((Lh + 4096 - off(dst + left * esz)) / esz)`
   drops by `Cc * d` on a segment of length `d` (`(T - a) / E = (T - b) / E + d`), cutting
   `BPassA` by **`Emin×`**.
3. After pass 0 (`width = 1`), `N * E < Lh + E`, so `N ≤ QSE Emin` and `width` doubles at most
   `Nat.log2 (QSE Emin) + 2` times instead of `65` (`~2×` tighter again).

Combined for `E = 40`: **`~85×` smaller** (`665.6T → ~7.8T`)!
-/

set_option autoImplicit false
set_option maxHeartbeats 2000000
set_option maxRecDepth 100000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.SortAddr.FastE
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.SortAddr

variable {σ : Type} {X : Ctx 64}

/-- Stride-divided per-loop iteration allowance for `Emin ≤ E`. -/
def QSE (Emin : Nat) : Nat := (2 ^ 35 + alignSlack 64 + 4096) / Emin + 2

theorem lh_div_le (d : Dom X) {Emin E : Nat} (hEmin : 1 ≤ Emin) (hE : Emin ≤ E) :
    (d.Lh + 4096) / E + 1 ≤ QSE Emin := by
  have h1 : d.Lh + 4096 ≤ 2 ^ 35 + alignSlack 64 + 4096 := by
    unfold Dom.Lh; have := d.hL35; omega
  have h2 : (d.Lh + 4096) / E ≤ (d.Lh + 4096) / Emin := Nat.div_le_div_left hE (by omega)
  have h3 : (d.Lh + 4096) / Emin ≤ (2 ^ 35 + alignSlack 64 + 4096) / Emin := Nat.div_le_div_right h1
  unfold QSE; omega

/-! ## 1. Stride-divided merge loops (`BInnerE`) -/

def muE (c : MC X) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup qK with
  | some (.val (.word K)) => (c.d.Lh + 4096 - c.d.off (c.D + K * c.E)) / c.E.toNat
  | _ => 0

private theorem muE_eq (c : MC X) {s : PanSemStateFiniteExact 64 σ} {K : BitVec 64}
    (h : Lk qK K s.locals) :
    muE c s = (c.d.Lh + 4096 - c.d.off (c.D + K * c.E)) / c.E.toNat := by
  unfold muE; rw [h]

private theorem muE_lt (c : MC X) {s : PanSemStateFiniteExact 64 σ} {K : BitVec 64}
    (hh : c.d.off (c.D + K * c.E) < c.d.Lh) (h : Lk qK (K + 1) s.locals) :
    muE c s < (c.d.Lh + 4096 - c.d.off (c.D + K * c.E)) / c.E.toNat := by
  rw [muE_eq c h, addr_succ, c.d.off_add hh c.hE2]
  have hE1 := c.hE1
  have hE2 := c.hE2
  have heq : c.d.Lh + 4096 - c.d.off (c.D + K * c.E) =
      (c.d.Lh + 4096 - (c.d.off (c.D + K * c.E) + c.E.toNat)) + c.E.toNat := by omega
  rw [heq, Nat.add_div_right _ (by omega)]
  omega

private theorem costP_kloopP_E (c : MC X) {cond : ExpHOL 64} {body : ProgHOL 64} {Bb : Nat}
    (Iv : BitVec 64 → Lcl → Prop) (hIk : ∀ K m, Iv K m → Lk qK K m)
    (hb : Inv.CostP σ X (fun s => (∃ K, Iv K s.locals) ∧ CondTrue s cond) body Bb)
    (hspec : ∀ K, Hoare σ X (fun s => Iv K s.locals ∧ CondTrue s cond) body
      (fun r t => r = none ∧ Iv (K + 1) t.locals ∧ c.d.off (c.D + K * c.E) < c.d.Lh)) :
    Inv.CostP σ X (fun s => ∃ K, Iv K s.locals) (.while cond body)
      (((c.d.Lh + 4096) / c.E.toNat + 1) * (Bb + 1)) := by
  refine Inv.costP_while (I := fun s => ∃ K, Iv K s.locals) (muE c) ((c.d.Lh + 4096) / c.E.toNat)
    (fun s h => h) (fun s => rfl) hb ?_ ?_ ?_
  · intro s hs ⟨⟨K, hk⟩, hc⟩ ht _
    exact ⟨K + 1, (hspec K s hs ⟨hk, hc⟩ ht).2.1⟩
  · intro s _ _ _
    unfold muE
    split
    · exact Nat.div_le_div_right (Nat.sub_le _ _)
    · exact Nat.zero_le _
  · intro k s hs ⟨⟨K, hk⟩, hc, hm⟩ ht _
    obtain ⟨-, hk', hh⟩ := hspec K s hs ⟨hk, hc⟩ ht
    rw [← hm, muE_eq c (hIk K _ hk)]
    exact muE_lt c hh (hIk _ _ hk')

private theorem chn_kloopP_E (c : MC X) {Emin : Nat} (hEmin : 1 ≤ Emin) (hEe : Emin ≤ c.E.toNat)
    {cond : ExpHOL 64} {body : ProgHOL 64} {Bb : Nat}
    (Iv : BitVec 64 → Lcl → Prop) {Ex : Lcl → Prop} (hIk : ∀ K m, Iv K m → Lk qK K m)
    (hb : Inv.CostP σ X (fun s => (∃ K, Iv K s.locals) ∧ CondTrue s cond) body Bb)
    (hspec : ∀ K, Hoare σ X (fun s => Iv K s.locals ∧ CondTrue s cond) body
      (fun r t => r = none ∧ Iv (K + 1) t.locals ∧ c.d.off (c.D + K * c.E) < c.d.Lh))
    (hex : ∀ s : PanSemStateFiniteExact 64 σ, ∀ K, Iv K s.locals →
      ev s cond = some (.val (.word 0)) → Ex s.locals) :
    CHn σ X (fun s => ∃ K, Iv K s.locals) (.while cond body) (QSE Emin * (Bb + 1))
      (fun t => Ex t.locals) :=
  ⟨(costP_kloopP_E c Iv hIk hb hspec).mono (Nat.mul_le_mul_right _ (lh_div_le c.d hEmin hEe)),
    hoare_kloop c Iv hspec hex⟩

def BMergeE (Emin Cm Cg : Nat) : Nat :=
  QSE Emin * (BM Cm Cg + 1) + (QSE Emin * (BT Cm + 1) + (QSE Emin * (BT Cm + 1) + 0))

def BInnerE (Emin Cm Cg : Nat) : Nat := max 0 0 + (max 0 0 + BMergeE Emin Cm Cg)

private theorem chn_mMergeE (hC : X.code.lookup = guestCode) (c : MC X)
    {Emin M Cm Cg : Nat} (hEmin : 1 ≤ Emin) (hEe : Emin ≤ c.E.toNat) (hEM : c.E.toNat ≤ M)
    (hcm : Inv.CalleeCostP σ X (nm "memcpy") (Copy.Tiny.CopyPreM M) Cm) (hcg : CalleeCost σ X (nm "bal_sort_gt") Cg) :
    CHn σ X (fun s => ∃ K, Iv1 c K s.locals) mMerge (BMergeE Emin Cm Cg) (fun t => MOut c t.locals) := by
  unfold mMerge mLoop tLoop BMergeE
  refine chn_seq (chn_kloopP_E c hEmin hEe (Iv1 c) (Ex := fun m => ∃ K, Iv1 c K m) iv1_k
    (Inv.CostP.pre (mStep_costS hcm hcg hEM) (fun s _ ⟨⟨K, I, J, hm⟩, _⟩ => agree_lk (by decide) hm.1 c.hE))
    (spec_mLoop hC c) (fun _ K h _ => ⟨K, h⟩)) ?_
  refine chn_seq (chn_kloopP_E c hEmin hEe (Iv1 c) (Ex := fun m => ∃ K, Iv2 c K m) iv1_k
    (Inv.CostP.pre (tStep_costS hcm hEM qI) (fun s _ ⟨⟨K, I, J, hm⟩, _⟩ => agree_lk (by decide) hm.1 c.hE))
    (spec_tLoopI hC c) ?_) ?_
  · intro s K ⟨I, J, hm⟩ h0
    obtain ⟨hI, -, hM⟩ := minv_small hm
    have := cond_less_false hm.2.1 (agree_lk (by decide) hm.1 c.hM) hI hM h0
    have hIM : I = c.M := BitVec.eq_of_toNat_eq (by have := hm.2.2.2.2.1; omega)
    subst hIM; exact ⟨K, J, hm⟩
  refine chn_seq (chn_kloopP_E c hEmin hEe (Iv2 c) (Ex := fun m => ∃ K, MInv c c.M c.R K m) iv2_k
    (Inv.CostP.pre (tStep_costS hcm hEM qJ) (fun s _ ⟨⟨K, J, hm⟩, _⟩ => agree_lk (by decide) hm.1 c.hE))
    (spec_tLoopJ hC c) ?_) ?_
  · intro s K ⟨J, hm⟩ h0
    obtain ⟨-, hJ, -⟩ := minv_small hm
    have := cond_less_false hm.2.2.1 (agree_lk (by decide) hm.1 c.hR) hJ c.hR63 h0
    have hJR : J = c.R := BitVec.eq_of_toNat_eq (by have := hm.2.2.2.2.2.2.1; omega)
    subst hJR; exact ⟨K, hm⟩
  refine chn_assign fun s _ ⟨K, hm⟩ v hv _ => ?_
  rw [ev_lk (agree_lk (by decide) hm.1 c.hR)] at hv; cases hv
  obtain ⟨hA, -, -, -, -, -, -, h4, h5, h6⟩ := hm
  have hKR : K = c.R := BitVec.eq_of_toNat_eq (by omega)
  subst hKR
  exact ⟨agree_upd (by decide) (agree_mono (by decide) hA), lk_new _ _ _, h5, h6⟩

private theorem chn_mInnerE (hC : X.code.lookup = guestCode) (pc : PC X)
    {Emin M Cm Cg : Nat} (hEmin : 1 ≤ Emin) (hEe : Emin ≤ pc.E.toNat) (hEM : pc.E.toNat ≤ M)
    (hcm : Inv.CalleeCostP σ X (nm "memcpy") (Copy.Tiny.CopyPreM M) Cm) (hcg : CalleeCost σ X (nm "bal_sort_gt") Cg)
    {Lf : BitVec 64} (hLf : Lf.toNat < pc.N.toNat) :
    CHn σ X (fun s => PInv pc Lf s.locals) mInner (BInnerE Emin Cm Cg) (fun t => PPost pc Lf t.locals) := by
  have hN63 := pc.hN63
  have hW1 := pc.hW1
  have hWN := pc.hWN
  unfold mInner BInnerE
  refine chn_dec fun s _ hs v hv _ => ?_
  obtain ⟨hs1, hs2, hLN, hoff, hor⟩ := hs
  rw [ev_add2 (ev_lk hs2) (ev_lk (agree_lk (by decide) hs1 pc.hW))] at hv; cases hv
  have hM0 : (Lf + pc.W).toNat = Lf.toNat + pc.W.toNat := toNat_add_small (by omega)
  refine CHn.post (Q := fun t => PPost pc Lf t.locals) ?_
    (fun t _ h => ppost_res (by decide) (by decide) h)
  refine CHn.pre (P := fun t => A1 pc Lf (Lf + pc.W) t.locals) ?_ (fun t _ ht => by
    subst ht; exact ⟨agree_upd (by decide) hs1, lk_upd (by decide) hs2, lk_new _ _ _⟩)
  refine chn_seq (R := fun t => ∃ Mv : BitVec 64, A1 pc Lf Mv t.locals ∧
      Lf.toNat < Mv.toNat ∧ Mv.toNat ≤ pc.N.toNat) (chn_ite ?_ ?_) ?_
  · refine chn_assign fun s _ ⟨ha, hc⟩ v hv _ => ?_
    rw [ev_lk (agree_lk (by decide) ha.1 pc.hN)] at hv; cases hv
    exact ⟨pc.N, ⟨agree_upd (by decide) ha.1, lk_upd (by decide) ha.2.1, lk_new _ _ _⟩, hLf, Nat.le_refl _⟩
  · refine chn_skip fun s _ ⟨ha, hc⟩ => ⟨Lf + pc.W, ha, by omega, ?_⟩
    have := cond_lower_false (agree_lk (by decide) ha.1 pc.hN) ha.2.2 hc
    omega
  refine chn_exists fun Mv => ?_
  refine CHn.pre (P := fun s => A1 pc Lf Mv s.locals ∧ Lf.toNat < Mv.toNat ∧
    Mv.toNat ≤ pc.N.toNat) ?_ (fun s _ h => h)
  refine chn_dec fun s _ ⟨ha, hLM, hMN⟩ v hv _ => ?_
  rw [ev_add2 (ev_lk ha.2.2) (ev_lk (agree_lk (by decide) ha.1 pc.hW))] at hv; cases hv
  have hR0 : (Mv + pc.W).toNat = Mv.toNat + pc.W.toNat := toNat_add_small (by omega)
  refine CHn.post (Q := fun t => PPost pc Lf t.locals) ?_
    (fun t _ h => ppost_res (by decide) (by decide) h)
  refine CHn.pre (P := fun t => A2 pc Lf Mv (Mv + pc.W) t.locals) ?_ (fun t _ ht => by
    subst ht
    exact ⟨⟨agree_upd (by decide) ha.1, lk_upd (by decide) ha.2.1, lk_upd (by decide) ha.2.2⟩,
      lk_new _ _ _⟩)
  refine chn_seq (R := fun t => ∃ Rv : BitVec 64, A2 pc Lf Mv Rv t.locals ∧
      Mv.toNat ≤ Rv.toNat ∧ Rv.toNat ≤ pc.N.toNat) (chn_ite ?_ ?_) ?_
  · refine chn_assign fun s _ ⟨ha, hc⟩ v hv _ => ?_
    rw [ev_lk (agree_lk (by decide) ha.1.1 pc.hN)] at hv; cases hv
    exact ⟨pc.N, ⟨⟨agree_upd (by decide) ha.1.1, lk_upd (by decide) ha.1.2.1,
      lk_upd (by decide) ha.1.2.2⟩, lk_new _ _ _⟩, hMN, Nat.le_refl _⟩
  · refine chn_skip fun s _ ⟨ha, hc⟩ => ⟨Mv + pc.W, ha, by omega, ?_⟩
    have := cond_lower_false (agree_lk (by decide) ha.1.1 pc.hN) ha.2 hc
    omega
  refine chn_exists fun Rv => ?_
  refine CHn.pre (P := fun s => A2 pc Lf Mv Rv s.locals ∧ Mv.toNat ≤ Rv.toNat ∧
    Rv.toNat ≤ pc.N.toNat) ?_ (fun s _ h => h)
  refine chn_dec fun s1 _ ⟨ha1, hMR, hRN⟩ v1 hv1 _ => ?_
  rw [ev_lk ha1.1.2.1] at hv1; cases hv1
  refine CHn.post (Q := fun t => PPost pc Lf t.locals) ?_
    (fun t _ h => ppost_res (by decide) (by decide) h)
  refine chn_dec fun s2 _ hs2 v2 hv2 _ => ?_
  subst hs2
  rw [ev_lk (s := setVarHOLFinite qI (.val (.word Lf)) s1)
    (lk_upd (by decide) ha1.1.2.2)] at hv2; cases hv2
  refine CHn.post (Q := fun t => PPost pc Lf t.locals) ?_
    (fun t _ h => ppost_res (by decide) (by decide) h)
  refine chn_dec fun s3 _ hs3 v3 hv3 _ => ?_
  subst hs3
  rw [ev_lk (s := setVarHOLFinite qJ (.val (.word Mv)) (setVarHOLFinite qI (.val (.word Lf)) s1))
    (lk_upd (by decide) (lk_upd (by decide) ha1.1.2.1))] at hv3; cases hv3
  refine CHn.post (Q := fun t => PPost pc Lf t.locals) ?_
    (fun t _ h => ppost_res (by decide) (by decide) h)
  let st := setVarHOLFinite qK (.val (.word Lf))
    (setVarHOLFinite qJ (.val (.word Mv)) (setVarHOLFinite qI (.val (.word Lf)) s1))
  have hag : Agree pNames pc.m0 st.locals :=
    agree_upd (by decide) (agree_upd (by decide) (agree_upd (by decide) ha1.1.1))
  have hsub : ∀ x ∈ pNames, x ∈ mNamesL := by decide
  let c : MC X :=
    { d := pc.d, m0 := st.locals, O0 := pc.O0, D := pc.D, E := pc.E, M := Mv, R := Rv
      hD := wd_agree (by decide) hag pc.hD
      hE := agree_lk (by decide) hag pc.hE
      hM := lk_upd (by decide) (lk_upd (by decide) (lk_upd (by decide) ha1.1.2.2))
      hR := lk_upd (by decide) (lk_upd (by decide) (lk_upd (by decide) ha1.2))
      hE1 := pc.hE1, hE2 := pc.hE2, hR63 := by omega, hO0 := pc.hO0 }
  refine CHn.post (CHn.pre (chn_mMergeE hC c hEmin hEe hEM hcm hcg) ?_) ?_
  · intro t _ ht; subst ht
    exact ⟨Lf, Lf, Mv, agree_refl _ _, lk_upd (by decide) (lk_upd (by decide) (lk_new _ _ _)),
      lk_upd (by decide) (lk_new _ _ _), lk_new _ _ _, (show Lf.toNat ≤ Mv.toNat by omega),
      Nat.le_refl _, hMR, rfl, hoff, hor⟩
  · intro t _ ⟨hA, hL, hoffR, horR⟩
    exact ⟨Rv, ⟨fun x hx => (hA x (hsub x hx)).trans (hag x hx), hL, hRN, hoffR, horR⟩, by omega⟩

/-! ## 2. Stride-divided amortized pass (`BPassAE`) -/

private theorem amort_arith_E (Z d E T a b : Nat) (hd : 1 ≤ d) (hE : 1 ≤ E) (hb : b = a + d * E)
    (hT : b ≤ T) :
    (2 * Z + 1) * ((T - b) / E) + (d + 1) * Z + 1 ≤ (2 * Z + 1) * ((T - a) / E) := by
  have h1 : T - a = (T - b) + d * E := by omega
  rw [h1, Nat.add_mul_div_right _ _ (by omega), Nat.mul_add]
  have h4 : (d + 1) * Z + 1 ≤ (2 * Z + 1) * d := by
    obtain ⟨e, rfl⟩ : ∃ e, d = e + 1 := ⟨d - 1, by omega⟩
    have e1 : (e + 1 + 1) * Z = e * Z + 2 * Z := by rw [Nat.add_mul, Nat.add_mul]; omega
    have e2 : (2 * Z + 1) * (e + 1) = 2 * (e * Z) + 2 * Z + e + 1 := by
      rw [Nat.mul_add, Nat.add_mul, Nat.mul_assoc, Nat.mul_comm Z e]; omega
    rw [e1, e2]; omega
  omega

def fSegE (pc : PC X) (Emin Cm Cg : Nat) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup qL with
  | some (.val (.word Lf)) => min (BInnerA pc Cm Cg Lf.toNat) (BInnerE Emin Cm Cg)
  | _ => 0

private theorem fSegE_eq (pc : PC X) (Emin Cm Cg : Nat) {s : PanSemStateFiniteExact 64 σ} {Lf : BitVec 64}
    (h : Lk qL Lf s.locals) :
    fSegE pc Emin Cm Cg s = min (BInnerA pc Cm Cg Lf.toNat) (BInnerE Emin Cm Cg) := by
  unfold fSegE; rw [h]

def BPassAE (Emin Cm Cg : Nat) : Nat := Cc Cm Cg * QSE Emin + BInnerE Emin Cm Cg

private theorem chn_pLoopAE (hC : X.code.lookup = guestCode) (pc : PC X)
    {Emin M Cm Cg : Nat} (hEmin : 1 ≤ Emin) (hEe : Emin ≤ pc.E.toNat) (hEM : pc.E.toNat ≤ M)
    (hcm : Inv.CalleeCostP σ X (nm "memcpy") (Copy.Tiny.CopyPreM M) Cm) (hcg : CalleeCost σ X (nm "bal_sort_gt") Cg) :
    CHn σ X (fun s => ∃ Lf, PInv pc Lf s.locals) pLoop (BPassAE Emin Cm Cg)
      (fun t => PInv pc pc.N t.locals) := by
  have hN63 := pc.hN63
  have hE1 := pc.hE1
  have hE2 := pc.hE2
  let F := BInnerE Emin Cm Cg
  refine CHn.mono (B := Cc Cm Cg * ((pc.d.Lh + 4096) / pc.E.toNat) + 1 + F) ?_ ?_
  swap
  · unfold BPassAE
    have hdiv := lh_div_le pc.d hEmin hEe
    have hmul : Cc Cm Cg * ((pc.d.Lh + 4096) / pc.E.toNat) + Cc Cm Cg ≤ Cc Cm Cg * QSE Emin := by
      rw [← Nat.mul_succ]; exact Nat.mul_le_mul_left _ hdiv
    have hcc : 1 ≤ Cc Cm Cg := by unfold Cc; omega
    omega
  unfold pLoop
  have hZ : BInnerA pc Cm Cg = fun L => (segLen pc L + 1) * ZM Cm Cg := by
    funext L; unfold BInnerA; rw [bMergeA_eq]; simp
  refine CHn.pre (P := fun s => (∃ Lf, PInv pc Lf s.locals) ∧
      Cc Cm Cg * (mup pc s / pc.E.toNat) ≤ Cc Cm Cg * ((pc.d.Lh + 4096) / pc.E.toNat)) ?_ ?_
  · refine chn_while_amort (I := fun s => ∃ Lf, PInv pc Lf s.locals)
      (fun s => Cc Cm Cg * (mup pc s / pc.E.toNat)) (fSegE pc Emin Cm Cg) _ F
      (fun s h => h) (fun s => rfl) (fun s => rfl) ?_ ?_ ?_
    · intro s0
      refine ⟨fun s hs ⟨hs0, ⟨Lf, hp⟩, hc⟩ hg => ?_, fun s hs ⟨hs0, ⟨Lf, hp⟩, hc⟩ ht => ?_⟩
      · subst hs0
        have hLf := (cond_less hp.2.1 (agree_lk (by decide) hp.1 pc.hN)
          (by have := hp.2.2.1; omega) hc).2
        rw [fSegE_eq pc Emin Cm Cg hp.2.1]
        have h1 := (chn_mInnerA hC pc hEM hcm hcg hLf).1 s hs hp hg
        have h2 := (chn_mInnerE hC pc hEmin hEe hEM hcm hcg hLf).1 s hs hp hg
        omega
      · subst hs0
        have hLf := (cond_less hp.2.1 (agree_lk (by decide) hp.1 pc.hN)
          (by have := hp.2.2.1; omega) hc).2
        obtain ⟨hr, Lf', hp', hseg, hlt⟩ := (chn_mInnerA hC pc hEM hcm hcg hLf).2 s hs hp ht
        refine ⟨hr, ⟨Lf', hp'⟩, ?_⟩
        rw [fSegE_eq pc Emin Cm Cg hp.2.1, mup_eq pc hp.2.1, mup_eq pc hp'.2.1, hp.2.2.2.1,
          hp'.2.2.2.1]
        have hmin : min (BInnerA pc Cm Cg Lf.toNat) (BInnerE Emin Cm Cg) ≤
            (segLen pc Lf.toNat + 1) * ZM Cm Cg := by
          rw [hZ]; exact Nat.min_le_left _ _
        have hb : pc.O0 + Lf'.toNat * pc.E.toNat ≤ pc.d.Lh + 4096 := by
          rcases hp'.2.2.2.2 with h0 | h0 <;> omega
        have hA := amort_arith_E (ZM Cm Cg) (segLen pc Lf.toNat) pc.E.toNat (pc.d.Lh + 4096)
          (pc.O0 + Lf.toNat * pc.E.toNat) (pc.O0 + Lf'.toNat * pc.E.toNat) (by omega) hE1
          (by rw [hseg, Nat.add_mul]; omega) hb
        unfold Cc; omega
    · intro s _ _ _
      unfold fSegE; split
      · exact Nat.min_le_right _ _
      · exact Nat.zero_le _
    · intro s _ ⟨Lf, hp⟩ h0
      have := cond_less_false hp.2.1 (agree_lk (by decide) hp.1 pc.hN)
        (by have := hp.2.2.1; omega) hN63 h0
      have hLN : Lf = pc.N := BitVec.eq_of_toNat_eq (by have := hp.2.2.1; omega)
      subst hLN; exact hp
  · intro s _ h
    refine ⟨h, Nat.mul_le_mul_left _ (Nat.div_le_div_right ?_)⟩
    unfold mup; split <;> omega

/-! ## 3. Tight `log2 (QSE Emin) + 2` width loop (`BWidthE`, `BSortE`) -/

def BOuterE (Emin Cm Cg : Nat) : Nat := BPassAE Emin Cm Cg + (0 + (0 + 0))

def WCap (Emin : Nat) : Nat := Nat.log2 (QSE Emin) + 2

def BWidthE (Emin Cm Cg : Nat) : Nat := (WCap Emin + 1) * (BOuterE Emin Cm Cg + 1)

def BSortE (Emin Cm Cs Cg Cmk Cal Crl : Nat) : Nat :=
  max 0 0 + (1 + Cmk + (1 + Cal + (BWidthE Emin Cs Cg + BEnd Cm Crl)))

private theorem pinv_N_div {pc : PC X} {m : Lcl} {Emin : Nat} (hEmin : 1 ≤ Emin) (hEe : Emin ≤ pc.E.toNat)
    (h : PInv pc pc.N m) : pc.N.toNat < QSE Emin := by
  have hW1 := pc.hW1
  have hWN := pc.hWN
  have hE1 := pc.hE1
  have hE2 := pc.hE2
  have hdiv := lh_div_le pc.d hEmin hEe
  rcases h.2.2.2.2 with h0 | h0
  · omega
  · have hNE : pc.N.toNat * pc.E.toNat < pc.d.Lh + pc.E.toNat := by omega
    have hq : pc.N.toNat ≤ (pc.d.Lh + pc.E.toNat) / pc.E.toNat := by
      have := (Nat.le_div_iff_mul_le (by omega : 0 < pc.E.toNat)).mpr (Nat.le_of_lt hNE)
      exact this
    have hq2 : (pc.d.Lh + pc.E.toNat) / pc.E.toNat ≤ (pc.d.Lh + 4096) / pc.E.toNat :=
      Nat.div_le_div_right (by omega)
    omega

private def OInvE (Emin : Nat) (oc : OC X) (W : BitVec 64) (m : Lcl) : Prop :=
  Agree oNames oc.m0 m ∧ Lk qW W m ∧ 1 ≤ W.toNat ∧
    (W.toNat = 1 ∨ (oc.N.toNat < QSE Emin ∧ W.toNat ≤ 2 * QSE Emin))

private theorem qse_lt (Emin : Nat) (_hEmin : 1 ≤ Emin) : QSE Emin < 2 ^ 36 := by
  unfold QSE
  have h8 : alignSlack 64 = 8 := by decide
  have hdiv : (2 ^ 35 + alignSlack 64 + 4096) / Emin ≤ 2 ^ 35 + alignSlack 64 + 4096 :=
    Nat.div_le_self _ _
  omega

private theorem oinvE_small {Emin : Nat} (hEmin : 1 ≤ Emin) {oc : OC X} {W : BitVec 64} {m : Lcl}
    (h : OInvE Emin oc W m) : W.toNat < 2 ^ 62 := by
  have hq := qse_lt Emin hEmin
  rcases h.2.2.2 with h | h <;> omega

private theorem oinvE_res {Emin : Nat} {oc : OC X} {W : BitVec 64} {m : Lcl} {x : MlS}
    {o : Option (ValueHOL 64)} (h1 : x ∉ oNames) (h2 : x ≠ qW) (h : OInvE Emin oc W m) :
    OInvE Emin oc W (m.resVarEq (x, o)) :=
  ⟨agree_res h1 h.1, lk_res h2 h.2.1, h.2.2⟩

private def OPostE (Emin : Nat) (oc : OC X) (W : BitVec 64) (m : Lcl) : Prop :=
  ∃ W', OInvE Emin oc W' m ∧ W'.toNat = 2 * W.toNat

private theorem opostE_res {Emin : Nat} {oc : OC X} {W : BitVec 64} {m : Lcl} {x : MlS}
    {o : Option (ValueHOL 64)} (h1 : x ∉ oNames) (h2 : x ≠ qW) (h : OPostE Emin oc W m) :
    OPostE Emin oc W (m.resVarEq (x, o)) :=
  let ⟨W', ho, hw⟩ := h; ⟨W', oinvE_res h1 h2 ho, hw⟩

private theorem chn_mOuterE (hC : X.code.lookup = guestCode) (oc : OC X)
    {Emin M Cm Cg : Nat} (hEmin : 1 ≤ Emin) (hEe : Emin ≤ oc.E.toNat) (hEM : oc.E.toNat ≤ M)
    (hcm : Inv.CalleeCostP σ X (nm "memcpy") (Copy.Tiny.CopyPreM M) Cm) (hcg : CalleeCost σ X (nm "bal_sort_gt") Cg)
    {W : BitVec 64} (hWN : W.toNat < oc.N.toNat) (hN63 : oc.N.toNat < 2 ^ 63) :
    CHn σ X (fun s => OInvE Emin oc W s.locals) mOuter (BOuterE Emin Cm Cg) (fun t => OPostE Emin oc W t.locals) := by
  unfold mOuter BOuterE
  refine chn_dec fun s _ hs v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine CHn.post (Q := fun t => OPostE Emin oc W t.locals) ?_
    (fun t _ h => opostE_res (by decide) (by decide) h)
  let s1 := setVarHOLFinite qL (.val (.word (BitVec.ofNat 64 0))) s
  obtain ⟨D, hD⟩ := wd_exists s1.locals
  have hag1 : Agree oNames oc.m0 s1.locals := agree_upd (by decide) hs.1
  let pc : PC X :=
    { d := oc.d, m0 := s1.locals, O0 := oc.d.off D, D := D, E := oc.E, N := oc.N, W := W
      hD := hD
      hE := agree_lk (by decide) hag1 oc.hE
      hN := agree_lk (by decide) hag1 oc.hN
      hW := lk_upd (by decide) hs.2.1
      hE1 := oc.hE1, hE2 := oc.hE2, hN63 := hN63, hW1 := hs.2.2.1, hWN := hWN, hO0 := rfl }
  have hsub : ∀ x ∈ oNames, x ∈ pNames := by decide
  refine chn_seq (R := fun t => PInv pc pc.N t.locals)
    ((chn_pLoopAE hC pc hEmin hEe hEM hcm hcg).pre (fun t _ ht => ?_)) ?_
  · subst ht
    refine ⟨0, agree_refl _ _, lk_new _ _ _, Nat.zero_le _, ?_, Or.inl rfl⟩
    show oc.d.off (D + 0 * oc.E) = oc.d.off D + (0 : BitVec 64).toNat * oc.E.toNat; simp
  refine chn_dec fun s2 _ hp v2 _ _ => ?_
  have hNs : oc.N.toNat < QSE Emin := pinv_N_div hEmin hEe hp
  have hag2 : Agree oNames oc.m0 s2.locals := fun x hx => (hp.1 x (hsub x hx)).trans (hag1 x hx)
  have hW2 : Lk qW W s2.locals := agree_lk (by decide) hp.1 pc.hW
  refine CHn.post (Q := fun t => OPostE Emin oc W t.locals) ?_
    (fun t _ h => opostE_res (by decide) (by decide) h)
  refine CHn.pre (P := fun t => Agree oNames oc.m0 t.locals ∧ Lk qW W t.locals) ?_
    (fun t _ ht => by subst ht; exact ⟨agree_upd (by decide) hag2, lk_upd (by decide) hW2⟩)
  refine chn_seq (R := fun t => Agree oNames oc.m0 t.locals ∧ Lk qW W t.locals)
    (chn_assign fun s _ h v _ _ => ⟨agree_upd (by decide) h.1, lk_upd (by decide) h.2⟩) ?_
  refine chn_seq (R := fun t => Agree oNames oc.m0 t.locals ∧ Lk qW W t.locals)
    (chn_assign fun s _ h v _ _ => ⟨agree_upd (by decide) h.1, lk_upd (by decide) h.2⟩) ?_
  refine chn_assign fun s _ h v hv _ => ?_
  rw [ev_mul2 (ev_lk h.2) (ev_cw _ 2)] at hv; cases hv
  have hq := qse_lt Emin hEmin
  have hW2v : (W * BitVec.ofNat 64 2).toNat = 2 * W.toNat := by
    rw [BitVec.toNat_mul]; simp only [BitVec.toNat_ofNat]; omega
  have hW1 := hs.2.2.1
  refine ⟨W * BitVec.ofNat 64 2, ⟨agree_upd (by decide) h.1, lk_new _ _ _, by omega,
    Or.inr ⟨hNs, by omega⟩⟩, hW2v⟩

private def muwE (Emin : Nat) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup qW with
  | some (.val (.word W)) => WCap Emin - Nat.log2 W.toNat
  | _ => 0

private theorem muwE_eq {Emin : Nat} {s : PanSemStateFiniteExact 64 σ} {W : BitVec 64}
    (h : Lk qW W s.locals) : muwE Emin s = WCap Emin - Nat.log2 W.toNat := by
  unfold muwE; rw [h]

private theorem chn_wLoopE (hC : X.code.lookup = guestCode) (oc : OC X)
    {Emin M Cm Cg : Nat} (hEmin : 1 ≤ Emin) (hEe : Emin ≤ oc.E.toNat) (hEM : oc.E.toNat ≤ M)
    (hcm : Inv.CalleeCostP σ X (nm "memcpy") (Copy.Tiny.CopyPreM M) Cm) (hcg : CalleeCost σ X (nm "bal_sort_gt") Cg) :
    CHn σ X (fun s => ∃ W, OInvE Emin oc W s.locals) wLoop (BWidthE Emin Cm Cg)
      (fun t => ∃ W, OInvE Emin oc W t.locals) := by
  unfold wLoop BWidthE
  refine chn_while (μ := muwE Emin) (WCap Emin) (fun s h => h) (fun s => rfl) ?_ ?_ ?_
  · intro s _ _ _; unfold muwE; split <;> omega
  · intro k
    refine CHn.pre (P := fun s => ∃ W, OInvE Emin oc W s.locals ∧ ((W.toNat < oc.N.toNat ∧
      oc.N.toNat < 2 ^ 63) ∧ k = WCap Emin - Nat.log2 W.toNat)) ?_ ?_
    · refine chn_exists fun W => chn_pure fun ⟨⟨hWN, hN63⟩, hk⟩ => ?_
      refine (chn_mOuterE hC oc hEmin hEe hEM hcm hcg hWN hN63).post fun t _ ⟨W', ho, hw⟩ => ⟨⟨W', ho⟩, ?_⟩
      rw [muwE_eq ho.2.1, hk, hw]
      have h1 : W.toNat ≠ 0 := by have := ho.2.2.1; omega
      rw [Nat.log2_two_mul h1]
      have hlog : Nat.log2 W.toNat < WCap Emin := by
        unfold WCap
        rcases ho.2.2.2 with h1' | ⟨hNQ, _⟩
        · omega
        · have hle : W.toNat ≤ QSE Emin := by omega
          have hqpos : QSE Emin ≠ 0 := by unfold QSE; exact Nat.succ_ne_zero _
          have hpow : QSE Emin < 2 ^ (Nat.log2 (QSE Emin) + 1) :=
            (Nat.log2_lt hqpos).mp (Nat.lt_succ_self (Nat.log2 (QSE Emin)))
          have hlt2 : W.toNat < 2 ^ (Nat.log2 (QSE Emin) + 1) := Nat.lt_of_le_of_lt hle hpow
          have hlt3 : Nat.log2 W.toNat < Nat.log2 (QSE Emin) + 1 := (Nat.log2_lt h1).mpr hlt2
          omega
      omega
    · intro s _ ⟨⟨W, ho⟩, hc, hk⟩
      have hs := oinvE_small hEmin ho
      obtain ⟨hN, hlt⟩ := cond_less ho.2.1 (agree_lk (by decide) ho.1 oc.hN) (by omega) hc
      exact ⟨W, ho, ⟨hlt, hN⟩, by rw [← hk, muwE_eq ho.2.1]⟩
  · intro s _ h _; exact h

private theorem sBody_costE (hC : X.code.lookup = guestCode) (d : Dom X)
    {Emin M Cm Cs Cg Cmk Cal Crl : Nat} (hEmin : 1 ≤ Emin) (hM : M ≤ 4096)
    (hcm : CalleeCost σ X (nm "memcpy") Cm) (hcs : Inv.CalleeCostP σ X (nm "memcpy") (Copy.Tiny.CopyPreM M) Cs)
    (hcg : CalleeCost σ X (nm "bal_sort_gt") Cg)
    (hmk : CalleeCost σ X (nm "heap_mark") Cmk) (hal : CalleeCost σ X (nm "alloc") Cal)
    (hrl : CalleeCost σ X (nm "heap_release") Crl) {E : BitVec 64} (hEe : Emin ≤ E.toNat)
    (hE2 : E.toNat ≤ M) :
    Inv.CostP σ X (fun s => Lk qE E s.locals) sBody (BSortE Emin Cm Cs Cg Cmk Cal Crl) := by
  unfold sBody BSortE
  refine Inv.costP_seq (R := fun t => Lk qE E t.locals ∧ ∃ N, Lk qN N t.locals)
    (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)) ?_ ?_
  · refine hoare_ite (hoare_return fun _ _ _ _ _ h => by simp at h) ?_
    refine hoare_skip fun s _ ⟨hE, hc⟩ _ => ⟨hE, ?_⟩
    obtain ⟨x, -, hx, -, -⟩ := cmp_false hc; exact ⟨x, hx⟩
  refine Spec.Mpt.costP_decCall hmk (funSpec_true _) fun s _ ⟨hE, N, hN⟩ _ _ _ v st _ _ => ?_
  refine Inv.CostP.pre (P := fun t => Lk qE E t.locals ∧ Lk qN N t.locals) ?_
    (fun t _ ht => by subst ht; exact ⟨lk_upd (by decide) hE, lk_upd (by decide) hN⟩)
  refine Spec.Mpt.costP_decCall hal (funSpec_true _) fun s _ ⟨hE, hN⟩ _ _ _ v st _ _ => ?_
  refine Inv.CostP.pre (P := fun t => Lk qE E t.locals ∧ Lk qN N t.locals) ?_
    (fun t _ ht => by subst ht; exact ⟨lk_upd (by decide) hE, lk_upd (by decide) hN⟩)
  refine Inv.costP_dec fun s _ ⟨hE, hN⟩ v _ _ => ?_
  refine Inv.CostP.pre (P := fun t => Lk qE E t.locals ∧ Lk qN N t.locals) ?_
    (fun t _ ht => by subst ht; exact ⟨lk_upd (by decide) hE, lk_upd (by decide) hN⟩)
  refine Inv.costP_dec fun s _ ⟨hE, hN⟩ v _ _ => ?_
  refine Inv.CostP.pre (P := fun t => Lk qE E t.locals ∧ Lk qN N t.locals) ?_
    (fun t _ ht => by subst ht; exact ⟨lk_upd (by decide) hE, lk_upd (by decide) hN⟩)
  refine Inv.costP_dec fun s _ ⟨hE, hN⟩ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  let s1 := setVarHOLFinite qW (.val (.word (BitVec.ofNat 64 1))) s
  let oc : OC X :=
    { d := d, m0 := s1.locals, E := E, N := N, hE := lk_upd (by decide) hE,
      hN := lk_upd (by decide) hN, hE1 := by omega, hE2 := by omega }
  have hw := chn_wLoopE (σ := σ) hC oc hEmin hEe hE2 hcs hcg
  refine Inv.costP_seq hw.1 (hoare_post hw.2 fun _ _ _ _ h _ => h.2)
    (Inv.costP_of_cost (mEnd_cost hcm hrl)) |>.pre ?_
  intro t _ ht; subst ht
  exact ⟨1, agree_refl _ _, lk_new _ _ _, by decide, Or.inl (by decide)⟩

theorem sort_costP_E (hC : X.code.lookup = guestCode) (hX : DomBounded X)
    {Emin M Cm Cs Cg Cmk Cal Crl : Nat} (hEmin : 1 ≤ Emin) (hM : M ≤ 4096)
    (hcm : CalleeCost σ X (nm "memcpy") Cm) (hcs : Inv.CalleeCostP σ X (nm "memcpy") (Copy.Tiny.CopyPreM M) Cs)
    (hcg : CalleeCost σ X (nm "bal_sort_gt") Cg)
    (hmk : CalleeCost σ X (nm "heap_mark") Cmk) (hal : CalleeCost σ X (nm "alloc") Cal)
    (hrl : CalleeCost σ X (nm "heap_release") Crl) :
    Inv.CalleeCostP σ X (nm "sort_elems")
      (fun vs _ => ∃ E : BitVec 64, vs[2]? = some (.val (.word E)) ∧ Emin ≤ E.toNat ∧ E.toNat ≤ M)
      (BSortE Emin Cm Cs Cg Cmk Cal Crl) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := hX
  have hL' : L + alignSlack 64 + 4096 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  let d : Dom X := { lo := lo, L := L, hin := hdom, hL := hL', hL35 := hL35 }
  intro vs body callee rs hl
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, C, D, F, rfl, -, -, -, -, -, -, -, hc, -, -⟩ :=
    MemSafe.Helpers.lookupCode_five code_sort (by decide) hl
  intro s hs ⟨hloc, E, hE, hEe, hE2⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hE
  subst hE
  exact sBody_costE hC d hEmin hM hcm hcs hcg hmk hal hrl hEe hE2 s hs
    (show Lk qE E s.locals by rw [hloc]; exact hc) hg

/-! ## 4. Guest instances for `E = 40, 32, 24, 16` -/

abbrev sortPriceE (Emin M : Nat) : Nat :=
  BSortE Emin InitECandidate.Solver.CopyS.copyPriceT (InitECandidate.Solver.Copy.Tiny.tinyCopy M) 32 0 2 0

theorem sortCall_costE {σ : Type} {a b k t : ExpHOL 64} {Emin M E : Nat}
    (hEmin : 1 ≤ Emin) (hM : M ≤ 4096) (h1 : Emin ≤ E) (h2 : E ≤ M) :
    Cost σ guestCtx (.call (some (none, none)) (nm "sort_elems") [a, b, cw E, k, t])
      (1 + sortPriceE Emin M) := by
  have hs := sort_costP_E (σ := σ) (Emin := Emin) (M := M) guestCtx_code guestCtx_bounded hEmin hM
    InitECandidate.Solver.CopyS.memcpy_costT
    (InitECandidate.Solver.Copy.Tiny.memcpy_tiny (M := M) (by omega) guestCtx_code)
    SortCompare32.callee_cost
    (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl))
    (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl))
    (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl))
  have h := Inv.cost_of_costP_true (Inv.costP_callD (P := fun _ => True) hs (args := [a, b, cw E, k, t]) ?_)
  · simpa using h
  intro s _ _ vs hvs _
  obtain ⟨va, vs1, rfl, -, hvs1⟩ := evs_cons_inv hvs
  obtain ⟨vb, vs2, rfl, -, hvs2⟩ := evs_cons_inv hvs1
  obtain ⟨vc, vs3, rfl, hc, -⟩ := evs_cons_inv hvs2
  rw [ev_cw] at hc; cases hc
  refine ⟨BitVec.ofNat 64 E, rfl, ?_, ?_⟩ <;> rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)] <;> omega

#eval ("sortPriceE 40 40", sortPriceE 40 40)
#eval ("sortPriceE 32 32", sortPriceE 32 32)
#eval ("sortPriceE 24 24", sortPriceE 24 24)
#eval ("sortPriceE 16 16", sortPriceE 16 16)
#print axioms sortCall_costE

end InitECandidate.Solver.SortAddr.FastE
