import InitECandidate.Solver.SortAddr.Pass
import InitECandidate.Solver.SortAddr.Amort

/-!
# One pass of `sort_elems`, amortized

The three merge loops of a segment `[left, right)` run at most `right - left + 1` times each:
`k` starts at `left`, grows by one per iteration and stays `≤ right` (`chn_kloopR`). So the
segment costs `(right - left + 1) · Z`, where `Z` is the sum of the three loop-body allowances.

The pass loop charges each segment to the destination offsets it covers. The potential is
`Cc · (Lh + 4096 - off (dst + left · esz))` with `Cc = 2 Z + 1`. A segment lowers it by at
least `Cc · (right - left)`, which is more than its own cost plus one tick
(`chn_while_amort`). One pass then costs `Cc · (Lh + 4096) + 1` plus one segment's worst case
for an aborted segment (`BInner`). Before, it was `(Lh + 4097) · (BInner + 1)`, and `BInner`
itself is about three times the domain size times `Z`.
-/

set_option autoImplicit false
set_option maxHeartbeats 8000000
set_option maxRecDepth 100000

namespace InitECandidate.Solver.SortAddr
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

/-! ## Merge loops counted by `right - k` -/

def muR (c : MC X) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup qK with
  | some (.val (.word K)) => c.R.toNat - K.toNat
  | _ => 0

theorem muR_eq (c : MC X) {s : PanSemStateFiniteExact 64 σ} {K : BitVec 64}
    (h : Lk qK K s.locals) : muR c s = c.R.toNat - K.toNat := by
  unfold muR; rw [h]

theorem chn_kloopR (c : MC X) (Lf : Nat) {cond : ExpHOL 64} {body : ProgHOL 64} {Bb : Nat}
    (Iv : BitVec 64 → Lcl → Prop) {Ex : Lcl → Prop}
    (hIk : ∀ K m, Iv K m → Lk qK K m ∧ K.toNat ≤ c.R.toNat)
    (hb : Inv.CostP σ X (fun s => (∃ K, Iv K s.locals) ∧ CondTrue s cond) body Bb)
    (hspec : ∀ K, Hoare σ X (fun s => Iv K s.locals ∧ CondTrue s cond) body
      (fun r t => r = none ∧ Iv (K + 1) t.locals ∧ c.d.off (c.D + K * c.E) < c.d.Lh))
    (hex : ∀ s : PanSemStateFiniteExact 64 σ, ∀ K, Iv K s.locals → Lf ≤ K.toNat →
      ev s cond = some (.val (.word 0)) → Ex s.locals) :
    CHn σ X (fun s => ∃ K, Iv K s.locals ∧ Lf ≤ K.toNat) (.while cond body)
      ((c.R.toNat - Lf + 1) * (Bb + 1)) (fun t => Ex t.locals) := by
  have hR63 := c.hR63
  refine chn_while (muR c) (c.R.toNat - Lf) (fun s h => h) (fun s => rfl) ?_ ?_ ?_
  · intro s _ ⟨K, hk, hL⟩ _
    rw [muR_eq c (hIk K _ hk).1]
    omega
  · intro k
    refine ⟨fun s hs ⟨⟨K, hk, _⟩, hc, _⟩ hg => hb s hs ⟨⟨K, hk⟩, hc⟩ hg, ?_⟩
    intro s hs ⟨⟨K, hk, hL⟩, hc, hm⟩ ht
    obtain ⟨hr, hk', -⟩ := hspec K s hs ⟨hk, hc⟩ ht
    refine ⟨hr, ⟨K + 1, hk', ?_⟩, ?_⟩
    · have h1 := (hIk K _ hk).2
      have h2 := (hIk _ _ hk').2
      have : (K + 1).toNat = K.toNat + 1 := by
        rw [BitVec.toNat_add]
        have : (1 : BitVec 64).toNat = 1 := rfl
        rw [this, Nat.mod_eq_of_lt (by omega)]
      omega
    · have h1 := (hIk K _ hk).2
      have h2 := hIk _ _ hk'
      have : (K + 1).toNat = K.toNat + 1 := by
        rw [BitVec.toNat_add]
        have : (1 : BitVec 64).toNat = 1 := rfl
        rw [this, Nat.mod_eq_of_lt (by omega)]
      rw [muR_eq c h2.1, ← hm, muR_eq c (hIk K _ hk).1]
      have := h2.2
      omega
  · intro s _ ⟨K, hk, hL⟩ h0
    exact hex s K hk hL h0

theorem minv_kR {c : MC X} {I J K : BitVec 64} {m : Lcl} (h : MInv c I J K m) :
    K.toNat ≤ c.R.toNat := by
  obtain ⟨-, -, -, -, h1, h2, h3, h4, -⟩ := h
  omega

def BMergeA (Cm Cg d : Nat) : Nat :=
  (d + 1) * (BM Cm Cg + 1) + ((d + 1) * (BT Cm + 1) + ((d + 1) * (BT Cm + 1) + 0))

theorem chn_mMergeA (hC : X.code.lookup = guestCode) (c : MC X) (Lf : Nat) {M Cm Cg : Nat} (hEM : c.E.toNat ≤ M)
    (hcm : Inv.CalleeCostP σ X (nm "memcpy") (Copy.Tiny.CopyPreM M) Cm) (hcg : CalleeCost σ X (nm "bal_sort_gt") Cg) :
    CHn σ X (fun s => ∃ K, Iv1 c K s.locals ∧ Lf ≤ K.toNat) mMerge
      (BMergeA Cm Cg (c.R.toNat - Lf)) (fun t => MOut c t.locals) := by
  unfold mMerge mLoop tLoop BMergeA
  refine chn_seq (chn_kloopR c Lf (Iv1 c) (Ex := fun m => ∃ K, Iv1 c K m ∧ Lf ≤ K.toNat)
    (fun K m ⟨_, _, hm⟩ => ⟨hm.2.2.2.1, minv_kR hm⟩)
    (Inv.CostP.pre (mStep_costS hcm hcg hEM) (fun s _ ⟨⟨K, I, J, hm⟩, _⟩ => agree_lk (by decide) hm.1 c.hE))
    (spec_mLoop hC c) (fun _ K h hL _ => ⟨K, h, hL⟩)) ?_
  refine chn_seq (chn_kloopR c Lf (Iv1 c) (Ex := fun m => ∃ K, Iv2 c K m ∧ Lf ≤ K.toNat)
    (fun K m ⟨_, _, hm⟩ => ⟨hm.2.2.2.1, minv_kR hm⟩)
    (Inv.CostP.pre (tStep_costS hcm hEM qI) (fun s _ ⟨⟨K, I, J, hm⟩, _⟩ => agree_lk (by decide) hm.1 c.hE))
    (spec_tLoopI hC c) ?_) ?_
  · intro s K ⟨I, J, hm⟩ hL h0
    obtain ⟨hI, -, hM⟩ := minv_small hm
    have := cond_less_false hm.2.1 (agree_lk (by decide) hm.1 c.hM) hI hM h0
    have hIM : I = c.M := BitVec.eq_of_toNat_eq (by have := hm.2.2.2.2.1; omega)
    subst hIM
    exact ⟨K, ⟨J, hm⟩, hL⟩
  refine chn_seq (chn_kloopR c Lf (Iv2 c) (Ex := fun m => ∃ K, MInv c c.M c.R K m)
    (fun K m ⟨_, hm⟩ => ⟨hm.2.2.2.1, minv_kR hm⟩)
    (Inv.CostP.pre (tStep_costS hcm hEM qJ) (fun s _ ⟨⟨K, J, hm⟩, _⟩ => agree_lk (by decide) hm.1 c.hE))
    (spec_tLoopJ hC c) ?_) ?_
  · intro s K ⟨J, hm⟩ _ h0
    obtain ⟨-, hJ, -⟩ := minv_small hm
    have := cond_less_false hm.2.2.1 (agree_lk (by decide) hm.1 c.hR) hJ c.hR63 h0
    have hJR : J = c.R := BitVec.eq_of_toNat_eq (by have := hm.2.2.2.2.2.2.1; omega)
    subst hJR
    exact ⟨K, hm⟩
  refine chn_assign fun s _ ⟨K, hm⟩ v hv _ => ?_
  rw [ev_lk (agree_lk (by decide) hm.1 c.hR)] at hv
  cases hv
  obtain ⟨hA, -, -, -, -, -, -, h4, h5, h6⟩ := hm
  have hKR : K = c.R := BitVec.eq_of_toNat_eq (by omega)
  subst hKR
  exact ⟨agree_upd (by decide) (agree_mono (by decide) hA), lk_new _ _ _, h5, h6⟩

/-! ## One segment -/

/-- The segment length from `left`. -/
def segLen (pc : PC X) (Lf : Nat) : Nat :=
  min (min (Lf + pc.W.toNat) pc.N.toNat + pc.W.toNat) pc.N.toNat - Lf

def PPostA (pc : PC X) (Lf : BitVec 64) (m : Lcl) : Prop :=
  ∃ Lf', PInv pc Lf' m ∧ Lf'.toNat = Lf.toNat + segLen pc Lf.toNat ∧ Lf.toNat < Lf'.toNat

theorem ppostA_res {pc : PC X} {Lf : BitVec 64} {m : Lcl} {x : MlS} {o : Option (ValueHOL 64)}
    (h1 : x ∉ pNames) (h2 : x ≠ qL) (h : PPostA pc Lf m) : PPostA pc Lf (m.resVarEq (x, o)) :=
  let ⟨Lf', hp, he, hlt⟩ := h; ⟨Lf', pinv_res h1 h2 hp, he, hlt⟩

def BInnerA (pc : PC X) (Cm Cg : Nat) (Lf : Nat) : Nat :=
  max 0 0 + (max 0 0 + BMergeA Cm Cg (segLen pc Lf))

theorem chn_mInnerA (hC : X.code.lookup = guestCode) (pc : PC X) {M Cm Cg : Nat} (hEM : pc.E.toNat ≤ M)
    (hcm : Inv.CalleeCostP σ X (nm "memcpy") (Copy.Tiny.CopyPreM M) Cm) (hcg : CalleeCost σ X (nm "bal_sort_gt") Cg)
    {Lf : BitVec 64} (hLf : Lf.toNat < pc.N.toNat) :
    CHn σ X (fun s => PInv pc Lf s.locals) mInner (BInnerA pc Cm Cg Lf.toNat)
      (fun t => PPostA pc Lf t.locals) := by
  have hN63 := pc.hN63
  have hW1 := pc.hW1
  have hWN := pc.hWN
  unfold mInner BInnerA
  refine chn_dec fun s _ hs v hv _ => ?_
  obtain ⟨hs1, hs2, hLN, hoff, hor⟩ := hs
  rw [ev_add2 (ev_lk hs2) (ev_lk (agree_lk (by decide) hs1 pc.hW))] at hv
  cases hv
  have hM0 : (Lf + pc.W).toNat = Lf.toNat + pc.W.toNat := toNat_add_small (by omega)
  refine CHn.post (Q := fun t => PPostA pc Lf t.locals) ?_
    (fun t _ h => ppostA_res (by decide) (by decide) h)
  refine CHn.pre (P := fun t => A1 pc Lf (Lf + pc.W) t.locals) ?_ (fun t _ ht => by
    subst ht
    exact ⟨agree_upd (by decide) hs1, lk_upd (by decide) hs2, lk_new _ _ _⟩)
  refine chn_seq (R := fun t => ∃ Mv : BitVec 64, A1 pc Lf Mv t.locals ∧
      Lf.toNat < Mv.toNat ∧ Mv.toNat ≤ pc.N.toNat ∧
      Mv.toNat = min (Lf.toNat + pc.W.toNat) pc.N.toNat) (chn_ite ?_ ?_) ?_
  · refine chn_assign fun s _ ⟨ha, hc⟩ v hv _ => ?_
    have hlt := cond_lower (agree_lk (by decide) ha.1 pc.hN) ha.2.2 hc
    rw [ev_lk (agree_lk (by decide) ha.1 pc.hN)] at hv
    cases hv
    exact ⟨pc.N, ⟨agree_upd (by decide) ha.1, lk_upd (by decide) ha.2.1, lk_new _ _ _⟩, hLf,
      Nat.le_refl _, by omega⟩
  · refine chn_skip fun s _ ⟨ha, hc⟩ => ⟨Lf + pc.W, ha, by omega, ?_, ?_⟩
    · have := cond_lower_false (agree_lk (by decide) ha.1 pc.hN) ha.2.2 hc
      omega
    · have := cond_lower_false (agree_lk (by decide) ha.1 pc.hN) ha.2.2 hc
      omega
  refine chn_exists fun Mv => ?_
  refine CHn.pre (P := fun s => A1 pc Lf Mv s.locals ∧ Lf.toNat < Mv.toNat ∧
    Mv.toNat ≤ pc.N.toNat ∧ Mv.toNat = min (Lf.toNat + pc.W.toNat) pc.N.toNat) ?_ (fun s _ h => h)
  refine chn_dec fun s _ ⟨ha, hLM, hMN, hMeq⟩ v hv _ => ?_
  rw [ev_add2 (ev_lk ha.2.2) (ev_lk (agree_lk (by decide) ha.1 pc.hW))] at hv
  cases hv
  have hR0 : (Mv + pc.W).toNat = Mv.toNat + pc.W.toNat := toNat_add_small (by omega)
  refine CHn.post (Q := fun t => PPostA pc Lf t.locals) ?_
    (fun t _ h => ppostA_res (by decide) (by decide) h)
  refine CHn.pre (P := fun t => A2 pc Lf Mv (Mv + pc.W) t.locals) ?_ (fun t _ ht => by
    subst ht
    exact ⟨⟨agree_upd (by decide) ha.1, lk_upd (by decide) ha.2.1, lk_upd (by decide) ha.2.2⟩,
      lk_new _ _ _⟩)
  refine chn_seq (R := fun t => ∃ Rv : BitVec 64, A2 pc Lf Mv Rv t.locals ∧
      Mv.toNat ≤ Rv.toNat ∧ Rv.toNat ≤ pc.N.toNat ∧
      Rv.toNat = min (Mv.toNat + pc.W.toNat) pc.N.toNat) (chn_ite ?_ ?_) ?_
  · refine chn_assign fun s _ ⟨ha, hc⟩ v hv _ => ?_
    have hlt := cond_lower (agree_lk (by decide) ha.1.1 pc.hN) ha.2 hc
    rw [ev_lk (agree_lk (by decide) ha.1.1 pc.hN)] at hv
    cases hv
    exact ⟨pc.N, ⟨⟨agree_upd (by decide) ha.1.1, lk_upd (by decide) ha.1.2.1,
      lk_upd (by decide) ha.1.2.2⟩, lk_new _ _ _⟩, hMN, Nat.le_refl _, by omega⟩
  · refine chn_skip fun s _ ⟨ha, hc⟩ => ⟨Mv + pc.W, ha, by omega, ?_, ?_⟩
    · have := cond_lower_false (agree_lk (by decide) ha.1.1 pc.hN) ha.2 hc
      omega
    · have := cond_lower_false (agree_lk (by decide) ha.1.1 pc.hN) ha.2 hc
      omega
  refine chn_exists fun Rv => ?_
  refine CHn.pre (P := fun s => A2 pc Lf Mv Rv s.locals ∧ Mv.toNat ≤ Rv.toNat ∧
    Rv.toNat ≤ pc.N.toNat ∧ Rv.toNat = min (Mv.toNat + pc.W.toNat) pc.N.toNat) ?_ (fun s _ h => h)
  refine chn_dec fun s1 _ ⟨ha1, hMR, hRN, hReq⟩ v1 hv1 _ => ?_
  have hseg : Rv.toNat - Lf.toNat = segLen pc Lf.toNat := by
    unfold segLen; rw [← hMeq, ← hReq]
  rw [← hseg]
  rw [ev_lk ha1.1.2.1] at hv1
  cases hv1
  refine CHn.post (Q := fun t => PPostA pc Lf t.locals) ?_
    (fun t _ h => ppostA_res (by decide) (by decide) h)
  refine chn_dec fun s2 _ hs2 v2 hv2 _ => ?_
  subst hs2
  rw [ev_lk (s := setVarHOLFinite qI (.val (.word Lf)) s1)
    (lk_upd (by decide) ha1.1.2.2)] at hv2
  cases hv2
  refine CHn.post (Q := fun t => PPostA pc Lf t.locals) ?_
    (fun t _ h => ppostA_res (by decide) (by decide) h)
  refine chn_dec fun s3 _ hs3 v3 hv3 _ => ?_
  subst hs3
  rw [ev_lk (s := setVarHOLFinite qJ (.val (.word Mv)) (setVarHOLFinite qI (.val (.word Lf)) s1))
    (lk_upd (by decide) (lk_upd (by decide) ha1.1.2.1))] at hv3
  cases hv3
  refine CHn.post (Q := fun t => PPostA pc Lf t.locals) ?_
    (fun t _ h => ppostA_res (by decide) (by decide) h)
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
  refine CHn.post (CHn.pre (chn_mMergeA hC c Lf.toNat hEM hcm hcg) ?_) ?_
  · intro t _ ht
    subst ht
    exact ⟨Lf, ⟨Lf, Mv, agree_refl _ _, lk_upd (by decide) (lk_upd (by decide) (lk_new _ _ _)),
      lk_upd (by decide) (lk_new _ _ _), lk_new _ _ _, (show Lf.toNat ≤ Mv.toNat by omega),
      Nat.le_refl _, hMR, rfl, hoff, hor⟩, Nat.le_refl _⟩
  · intro t _ ⟨hA, hL, hoffR, horR⟩
    exact ⟨Rv, ⟨fun x hx => (hA x (hsub x hx)).trans (hag x hx), hL, hRN, hoffR, horR⟩,
      by omega, by omega⟩

/-! ## The pass -/

def ZM (Cm Cg : Nat) : Nat := (BM Cm Cg + 1) + (BT Cm + 1) + (BT Cm + 1)
def Cc (Cm Cg : Nat) : Nat := 2 * ZM Cm Cg + 1

theorem bMergeA_eq (Cm Cg d : Nat) : BMergeA Cm Cg d = (d + 1) * ZM Cm Cg := by
  unfold BMergeA ZM
  generalize BM Cm Cg + 1 = x
  generalize BT Cm + 1 = y
  rw [Nat.mul_add (d + 1) (x + y) y, Nat.mul_add (d + 1) x y]
  omega

/-- The amortized per-segment allowance read from the state (`left`), capped by `BInner`. -/
def fSeg (pc : PC X) (Cm Cg : Nat) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup qL with
  | some (.val (.word Lf)) => min (BInnerA pc Cm Cg Lf.toNat) (BInner Cm Cg)
  | _ => 0

theorem fSeg_eq (pc : PC X) (Cm Cg : Nat) {s : PanSemStateFiniteExact 64 σ} {Lf : BitVec 64}
    (h : Lk qL Lf s.locals) : fSeg pc Cm Cg s = min (BInnerA pc Cm Cg Lf.toNat) (BInner Cm Cg) := by
  unfold fSeg; rw [h]

theorem amort_arith (Z d E T a b : Nat) (hd : 1 ≤ d) (hE : 1 ≤ E) (hb : b = a + d * E)
    (hT : b ≤ T) :
    (2 * Z + 1) * (T - b) + (d + 1) * Z + 1 ≤ (2 * Z + 1) * (T - a) := by
  have h1 : T - a = (T - b) + d * E := by omega
  rw [h1, Nat.mul_add]
  have h2 : d ≤ d * E := Nat.le_mul_of_pos_right _ (by omega)
  have h3 : (2 * Z + 1) * d ≤ (2 * Z + 1) * (d * E) := Nat.mul_le_mul_left _ h2
  have h4 : (d + 1) * Z + 1 ≤ (2 * Z + 1) * d := by
    obtain ⟨e, rfl⟩ : ∃ e, d = e + 1 := ⟨d - 1, by omega⟩
    have e1 : (e + 1 + 1) * Z = e * Z + 2 * Z := by rw [Nat.add_mul, Nat.add_mul]; omega
    have e2 : (2 * Z + 1) * (e + 1) = 2 * (e * Z) + 2 * Z + e + 1 := by
      rw [Nat.mul_add, Nat.add_mul, Nat.mul_assoc, Nat.mul_comm Z e]; omega
    rw [e1, e2]
    omega
  omega

def BPassA (Cm Cg : Nat) : Nat := Cc Cm Cg * QS + BInner Cm Cg

theorem chn_pLoopA (hC : X.code.lookup = guestCode) (pc : PC X) {M Cm Cg : Nat} (hEM : pc.E.toNat ≤ M)
    (hcm : Inv.CalleeCostP σ X (nm "memcpy") (Copy.Tiny.CopyPreM M) Cm) (hcg : CalleeCost σ X (nm "bal_sort_gt") Cg) :
    CHn σ X (fun s => ∃ Lf, PInv pc Lf s.locals) pLoop (BPassA Cm Cg)
      (fun t => PInv pc pc.N t.locals) := by
  have hN63 := pc.hN63
  have hE1 := pc.hE1
  have hE2 := pc.hE2
  have hW1 := pc.hW1
  let F := BInner Cm Cg
  refine CHn.mono (B := Cc Cm Cg * (pc.d.Lh + 4096) + 1 + F) ?_ ?_
  swap
  · unfold BPassA
    have := lh_le pc.d
    have : Cc Cm Cg * (pc.d.Lh + 4096) + Cc Cm Cg ≤ Cc Cm Cg * QS := by
      rw [← Nat.mul_succ]; exact Nat.mul_le_mul_left _ this
    have : 1 ≤ Cc Cm Cg := by unfold Cc; omega
    omega
  unfold pLoop
  have hZ : BInnerA pc Cm Cg = fun L => (segLen pc L + 1) * ZM Cm Cg := by
    funext L; unfold BInnerA; rw [bMergeA_eq]; simp
  refine CHn.pre (P := fun s => (∃ Lf, PInv pc Lf s.locals) ∧
      Cc Cm Cg * mup pc s ≤ Cc Cm Cg * (pc.d.Lh + 4096)) ?_ ?_
  · refine chn_while_amort (I := fun s => ∃ Lf, PInv pc Lf s.locals)
      (fun s => Cc Cm Cg * mup pc s) (fSeg pc Cm Cg) _ F (fun s h => h) (fun s => rfl)
      (fun s => rfl) ?_ ?_ ?_
    · intro s0
      refine ⟨fun s hs ⟨hs0, ⟨Lf, hp⟩, hc⟩ hg => ?_, fun s hs ⟨hs0, ⟨Lf, hp⟩, hc⟩ ht => ?_⟩
      · subst hs0
        have hLf := (cond_less hp.2.1 (agree_lk (by decide) hp.1 pc.hN)
          (by have := hp.2.2.1; omega) hc).2
        rw [fSeg_eq pc Cm Cg hp.2.1]
        have h1 := (chn_mInnerA hC pc hEM hcm hcg hLf).1 s hs hp hg
        have h2 := (chn_mInner hC pc hEM hcm hcg hLf).1 s hs hp hg
        omega
      · subst hs0
        have hLf := (cond_less hp.2.1 (agree_lk (by decide) hp.1 pc.hN)
          (by have := hp.2.2.1; omega) hc).2
        obtain ⟨hr, Lf', hp', hseg, hlt⟩ := (chn_mInnerA hC pc hEM hcm hcg hLf).2 s hs hp ht
        refine ⟨hr, ⟨Lf', hp'⟩, ?_⟩
        rw [fSeg_eq pc Cm Cg hp.2.1, mup_eq pc hp.2.1, mup_eq pc hp'.2.1, hp.2.2.2.1,
          hp'.2.2.2.1]
        have hmin : min (BInnerA pc Cm Cg Lf.toNat) (BInner Cm Cg) ≤
            (segLen pc Lf.toNat + 1) * ZM Cm Cg := by
          rw [hZ]; exact Nat.min_le_left _ _
        have hb : pc.O0 + Lf'.toNat * pc.E.toNat ≤ pc.d.Lh + 4096 := by
          rcases hp'.2.2.2.2 with h0 | h0
          · omega
          · omega
        have hA := amort_arith (ZM Cm Cg) (segLen pc Lf.toNat) pc.E.toNat (pc.d.Lh + 4096)
          (pc.O0 + Lf.toNat * pc.E.toNat) (pc.O0 + Lf'.toNat * pc.E.toNat) (by omega) hE1
          (by rw [hseg, Nat.add_mul]; omega) hb
        unfold Cc
        omega
    · intro s _ _ _
      unfold fSeg
      split
      · exact Nat.min_le_right _ _
      · exact Nat.zero_le _
    · intro s _ ⟨Lf, hp⟩ h0
      have := cond_less_false hp.2.1 (agree_lk (by decide) hp.1 pc.hN)
        (by have := hp.2.2.1; omega) hN63 h0
      have hLN : Lf = pc.N := BitVec.eq_of_toNat_eq (by have := hp.2.2.1; omega)
      subst hLN
      exact hp
  · intro s _ h
    refine ⟨h, Nat.mul_le_mul_left _ ?_⟩
    unfold mup
    split <;> omega

end InitECandidate.Solver.SortAddr
