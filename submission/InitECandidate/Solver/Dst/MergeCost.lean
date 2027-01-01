import InitECandidate.Solver.Dst.Union
import InitECandidate.Solver.Improvements.MergeTableBound
import InitECandidate.Solver.Tight2.Band6AmGm
import InitECandidate.Solver.Walk.H23A

/-!
# `merge_tx_into_block` with AM-GM disjoint-heap pricing under `G`

1. `mgThen`'s `htab_get` uses `Htab.htab_get_cost_fast` (`540` vs `44B`).
2. `mgBin`'s `htab_new` (`12`) + `htab_set` (`Htab.htab_set_cost_fast ≈ 39.3M`) drops `bBin`
   from `180.4B` to `39.3M` (`4,585×` drop).
3. `mgLoop` tracks `X = Inv.CNT s.memory OW ≤ cap20` and `OwnedFootprint tHTt20 OW (88 + 128 * X) Γ0`
   across the loop; inside each inner `htab_union_into(binner, c)` (`c : tHTh32`),
   `footprint_disj_20_32` gives `128 * X + 144 * Y ≤ H_amgm`, bounding `c_union3` by
   `bUnFastC ((H_amgm - 128 * X) / 144)` and total loop cost via AM-GM by
   applied to the shifted product, including the fixed charge in the same budget.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Dst.MergeCost
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Bal InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.HtabEntries
open InitECandidate.Solver.Dst
open InitECandidate.Solver.Tight2
open ThirdMergeCore ThirdMergeCallees

variable {σ : Type}

theorem cnt_of_G {Γ : Gam} {s : State σ} (hG : G guestC (guestHooksR (σ := σ)) Γ s) {X : Obj} (hX : X ∈ Γ)
    {th : Nat} (ht : X.ty = th) (hth : th ∈ hdrTys) : Inv.CNT s.memory X.base ≤ CC := by
  have := CsrCost.Span.g_table_count_live_span htabHooks_guestR hG hX (by rw [ht]; exact hkOf_of_tab hth)
  unfold CC; exact this

def bBinFast : Nat := max ((1 + 12 + 0) + (1 + Htab.bSetFast + 0)) 0

def bThenX (X : Nat) : Nat :=
  1 + Htab.bGetFast + (bBinFast + (1 + bUnFastC ((H_amgm - 128 * X) / 144) + 0))

def bBodyX (X : Nat) : Nat := 1 + 0 + (max (bThenX X) 0 + 0)

def bIterConst : Nat :=
  1 + 0 + (1 + Htab.bGetFast + (bBinFast + (1 + (MemSafe.heapEnd - MemSafe.heapBase) + 0))) + 1

/-- Joint budget after converting the per-entry fixed charge to the same
units as an inner iteration. This prices the two terms at a common maximum. -/
def mergeBudget : Nat := (bUBodyFast + 1) * H_amgm + 144 * bIterConst

def bLoopAmGm : Nat :=
  mergeBudget * mergeBudget / (4 * 128 * 144 * (bUBodyFast + 1))

private theorem merge_product (X Y H c b : Nat) (hc : 0 < c)
    (hXY : 128 * X + 144 * Y ≤ H) :
    X * (b + Y * c) ≤ (c * H + 144 * b) * (c * H + 144 * b) / (4 * 128 * 144 * c) := by
  have hsum : 128 * X * c + 144 * (b + Y * c) ≤ c * H + 144 * b := by
    calc
      _ = c * (128 * X + 144 * Y) + 144 * b := by ring
      _ ≤ _ := Nat.add_le_add_right (Nat.mul_le_mul_left c hXY) _
  refine (Nat.le_div_iff_mul_le (by omega)).mpr ?_
  have hprod : X * (b + Y * c) * (4 * 128 * 144 * c) =
      4 * (128 * X * c) * (144 * (b + Y * c)) := by ring
  rw [hprod]
  exact le_trans (amgm_quad_le _ _) (Nat.mul_le_mul hsum hsum)

private theorem bLoopAmGm_ge (X : Nat) (hXcap : X ≤ BuilderHeapCountFast.cap20) :
    X * (bBodyX X + 1) ≤ bLoopAmGm := by
  have hbody : bBodyX X + 1 = bIterConst + ((H_amgm - 128 * X) / 144) * (bUBodyFast + 1) := by
    unfold bBodyX bThenX bUnFastC bIterConst
    generalize Htab.bGetFast = a; generalize bBinFast = b
    generalize MemSafe.heapEnd - MemSafe.heapBase = c
    generalize ((H_amgm - 128 * X) / 144) * (bUBodyFast + 1) = d
    omega
  rw [hbody]
  by_cases hX : 128 * X ≤ H_amgm
  · exact merge_product X ((H_amgm - 128 * X) / 144) H_amgm (bUBodyFast + 1) bIterConst (Nat.succ_pos _) (by omega)
  · have hz : H_amgm - 128 * X = 0 := by omega
    rw [hz, Nat.zero_div, Nat.zero_mul, Nat.add_zero]
    exact le_trans (Nat.mul_le_mul_right _ hXcap)
      (show BuilderHeapCountFast.cap20 * bIterConst ≤ bLoopAmGm by decide +kernel)

section
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {BB TB : BitVec 64}

/-- One of the five leading unions `htab_union_into(bs[8 j], ts[8 j])`. -/
theorem c_union (E : MgEnt Γ0 s0 p0 BB TB) {j tb tt : Nat}
    (htb : tb ∈ hdrTys) (htt : tt ∈ hdrTys) (hne : tb ≠ tt)
    (hKL : htKL tt = htKL tb) (hV : valK tt = valK tb) (hjt : j < 9)
    (hbs : (guestC.ty tBS).slot j = .ptr tb) (hts : (guestC.ty tTS).slot j = .ptr tt) :
    Inv.CostP σ guestCtx (fun s => ∃ Γ, PI mgc Γ0 s0 p0 (fun _ _ => True) Γ s) (mgU (8 * j))
      (1 + bUnFast + 0) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold mgU
  refine Inv.costP_callD (un_cost_G Rec.foldOK_guestR guestHooksR_mono htabHooks_guestR) ?_
  rintro s - ⟨Γ, hIV, -⟩ vs hvs callee
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2
  cases hr2
  have F := mg_facts E hIV
  obtain ⟨B, hB, hBb, hBt, hBs⟩ := F.B
  obtain ⟨T, hT, hTb, hTt, hTs⟩ := F.T
  have e1 := lp_ev_ld (ev_add2 (ev_gv F.gb) (ev_cw _ (8 * j))) ha1
  have e2 := lp_ev_ld (ev_add2 (ev_gv F.gt) (ev_cw _ (8 * j))) ha2
  subst e1 e2
  obtain ⟨p, hp, -, -, -, hG, -⟩ := id hIV.1
  obtain ⟨q, hq, hord, hLay, -⟩ := id hG
  rw [hp] at hq; cases hq
  obtain ⟨X1, hX1, hX1b, hX1t⟩ := slot_ptr hG hB (by omega)
    (show (guestC.ty B.ty).slot j = .ptr tb by rw [hBt]; exact hbs)
  rw [cell_eq_off B (k := 8 * j) rfl, hBb] at hX1b
  obtain ⟨X2, hX2, hX2b, hX2t⟩ := slot_ptr hG hT (by omega)
    (show (guestC.ty T.ty).slot j = .ptr tt by rw [hTt]; exact hts)
  rw [cell_eq_off T (k := 8 * j) rfl, hTb] at hX2b
  have hDS : X1.base ≠ X2.base := fun e => by
    have hb := Frames.base_unique hLay hX1 hX2 e
    subst hb; exact hne (hX1t.symm.trans hX2t)
  exact ⟨X1.base, X2.base, Γ, p, tb, tt, X1, X2, by rw [hX1b, hX2b],
    Struct.G_congr (s := s) hH rfl rfl rfl rfl hG, (Frames.ptrsOf_congr rfl).trans hp,
    htb, htt, hKL, hV, hX1, hX2, hX1t, hX2t, rfl, rfl, hDS⟩

/-- Fast `mgBin` under `G`: `htab_new` (`12`) + `Htab.htab_set_cost_fast` (`39.3M`) vs `180.4B`! -/
theorem c_bin (E : MgEnt Γ0 s0 p0 BB TB) {OW BW CW IW a b c ma mb : BitVec 64} :
    Inv.CostP σ guestCtx
      (fun s => ∃ Γ, PI mgc Γ0 s0 p0 (fun Γ t => LL (psC OW BW CW IW a b c ma mb 0) Γ t ∧
        FctB OW BW b c ma mb Γ) Γ s)
      mgBin bBinFast := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hNew : CalleeCost σ guestCtx (nm "htab_new") 12 :=
    CompactCostReplay.accepted (f := nm "htab_new") (B := 12) (by decide_cbv)
  unfold mgBin bBinFast
  refine Inv.costP_ite ?_ (Inv.costP_of_cost (cost_assign _ _ _))
  refine Inv.costP_seq (R := fun s => ∃ Γ, PI mgc Γ0 s0 p0 (LD OW BW CW IW a b c ma mb) Γ s)
    (Inv.costP_of_cost (cost_call (Bh := 0) hNew (fun _ _ _ _ h => by cases h)))
    (fun s hs ⟨hP, _⟩ ht hr => Band6.inv_of_hoareG (mg_new E) s hs hP ht hr) ?_
  refine Inv.costP_callD (Htab.htab_set_cost_fast (σ := σ)) ?_
  rintro s _ ⟨Γ, hIV, BN, hLL, hFc⟩ vs hvs callee
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  rw [Mpt.Leaves.ev_lv' (hLL (nm "bouter", .val (.word BW)) (by simp [psC, psB, psA, psL]))] at ha1; cases ha1
  have hx : ev s (.rfield 1 (lv (nm "s"))) = some (.val (.word b)) :=
    ev_rfield_wv (ws := [a, b, c]) (by rw [ev_lv]; exact hLL (nm "s", wv [a, b, c]) (by simp [psC, psB, psA])) (i := 1) (by simp)
  rw [hx] at ha2; cases ha2
  rw [Mpt.Leaves.ev_lv' (hLL (nm "binner", .val (.word BN)) (by simp [psC]))] at ha3; cases ha3
  obtain ⟨Bo, hBo, hBob, hBot⟩ := hFc.1.1.1.2
  exact Htab.newLeafPre_of_G (htabHooks_guestR (σ := σ))
    (Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1))
    hBo hBob (by rw [hBot]; exact hkOf_of_tab (by decide))

/-- The inner union `htab_union_into(binner, s.2)` with AM-GM disjoint-heap cap `(H_amgm - 128 * X) / 144`. -/
theorem c_union3_X (_E : MgEnt Γ0 s0 p0 BB TB) {OW BW CW IW a b c ma mb : BitVec 64} {X : Nat}
    (hOFP : OwnedFootprint tHTt20 OW (88 + 128 * X) Γ0) :
    Inv.CostP σ guestCtx (fun s => ∃ Γ, PI mgc Γ0 s0 p0 (LD OW BW CW IW a b c ma mb) Γ s)
      (callD (nm "htab_union_into") [lv (nm "binner"), .rfield 2 (lv (nm "s"))])
      (1 + bUnFastC ((H_amgm - 128 * X) / 144) + 0) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hC63 : (H_amgm - 128 * X) / 144 < 2 ^ 63 := by
    unfold H_amgm heapSpanBytes MemSafe.heapEnd MemSafe.heapBase; omega
  refine Inv.costP_callD (un_cost_G_cap Rec.foldOK_guestR guestHooksR_mono htabHooks_guestR hC63) ?_
  rintro s - ⟨Γ, hIV, BN, hLL, hFc⟩ vs hvs callee
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2
  cases hr2
  rw [Mpt.Leaves.ev_lv' (hLL (nm "binner", .val (.word BN)) (by simp [psC]))] at ha1
  cases ha1
  have hx : ev s (.rfield 2 (lv (nm "s"))) = some (.val (.word c)) :=
    ev_rfield_wv (ws := [a, b, c]) (by rw [ev_lv]; exact hLL (nm "s", wv [a, b, c]) (by simp [psC, psB, psA])) (i := 2) (by simp)
  rw [hx] at ha2
  cases ha2
  obtain ⟨p, hp, -, -, -, hG, -⟩ := id hIV.1
  obtain ⟨q, hq, hord, hLay, -⟩ := id hG
  rw [hp] at hq; cases hq
  obtain ⟨X1, hX1, hX1b, hX1t⟩ := hFc.2
  obtain ⟨X2, hX2, hX2b, hX2t⟩ := hFc.1.1.2.2
  have hDS : X1.base ≠ X2.base := fun e => by
    have hb := Frames.base_unique hLay hX1 hX2 e
    subst hb
    have : tHTb32 ≠ tHTh32 := by decide
    exact this (hX1t.symm.trans hX2t)
  -- Disjointness between `outer` (`tHTt20`, footprint `88 + 128 * X`) and `X2` (`tHTh32`, footprint `88 + 144 * Y`):
  have hGe : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
    Struct.G_congr (s := s) hH rfl rfl rfl rfl hG
  set Y := Inv.CNT s.memory X2.base
  have hOFP_Γ : OwnedFootprint tHTt20 OW (88 + 128 * X) Γ :=
    ownedFootprint_ext (Struct.trk_ext hIV.1) hOFP
  have hIFP_Γ : OwnedFootprint tHTh32 X2.base (88 + 144 * Y) Γ :=
    ownedFootprint_32 hG hX2 hX2t
  have hFP : HasFP OW X2.base X Y Γ :=
    ⟨hFc.1.1.1.1, ⟨X2, hX2, rfl, hX2t⟩, hOFP_Γ, hIFP_Γ⟩
  have hXY : 128 * X + 144 * Y ≤ H_amgm := footprint_disj_20_32 hG hFP
  have hYle : Inv.CNT (callEntryStateHOLFinite s callee).memory X2.base ≤ (H_amgm - 128 * X) / 144 := by
    change Y ≤ (H_amgm - 128 * X) / 144
    exact (Nat.le_div_iff_mul_le (by omega)).mpr (by omega)
  exact ⟨X1.base, X2.base, Γ, p, tHTb32, tHTh32, X1, X2, by rw [hX1b, hX2b],
    hGe, (Frames.ptrsOf_congr rfl).trans hp,
    by decide, by decide, by decide, by decide, hX1, hX2, hX1t, hX2t, rfl, rfl, hDS, hYle⟩

theorem c_dec_X (E : MgEnt Γ0 s0 p0 BB TB) {OW BW CW IW a b c ma mb : BitVec 64} {X : Nat}
    (hOFP : OwnedFootprint tHTt20 OW (88 + 128 * X) Γ0) :
    Inv.CostP σ guestCtx (fun s => ∃ Γ, PI mgc Γ0 s0 p0 (LB OW BW CW IW a b c ma mb) Γ s)
      (.dec (nm "binner") .one (cw 0) (.seq mgBin (callD (nm "htab_union_into") [lv (nm "binner"), .rfield 2 (lv (nm "s"))])))
      (bBinFast + (1 + bUnFastC ((H_amgm - 128 * X) / 144) + 0)) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  refine Inv.costP_dec fun s hs ⟨Γ, hIV, hLL, hFb⟩ v hv hsh => ?_
  rw [ev_cw] at hv
  cases hv
  refine Inv.CostP.pre (Inv.costP_seq (c_bin E)
    (Band6.inv_of_hoareG (mg_bin E (OW := OW) (BW := BW) (CW := CW) (IW := IW) (a := a) (b := b) (c := c) (ma := ma) (mb := mb)))
    (c_union3_X E hOFP)) (fun t _ ht => ?_)
  subst ht
  refine ⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩, ?_, hFb⟩
  intro p hp
  simp only [psC, List.mem_append, List.mem_singleton] at hp
  rcases hp with hp | rfl
  · exact (lk_set_ne _ _ (psC_mem_ne (BN := 0) p hp).symm).trans (hLL p hp)
  · exact lk_set_self _ _ _

theorem c_then_X (E : MgEnt Γ0 s0 p0 BB TB) {OW BW CW IW a b c : BitVec 64} {X : Nat}
    (hOFP : OwnedFootprint tHTt20 OW (88 + 128 * X) Γ0) :
    Inv.CostP σ guestCtx (fun s => ∃ Γ, PI mgc Γ0 s0 p0 (fun Γ t => L1 OW BW CW IW Γ t ∧
        t.locals.lookup (nm "s") = some (wv [a, b, c]) ∧ SrcKey Γ b 20 tHTbt20 ∧ Fits Γ (.ptr tHTh32) c) Γ s)
      mgThen (bThenX X) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  have hneG : NoExc σ guestCtx (nm "htab_get") := noExc_htabX hF.hX _ (by decide)
  unfold mgThen bThenX
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_
    (FunSpec.and (FunSpec.and (funSpec_get_j (σ := σ) hF.hX) hneG)
      (funSpec_get_fits (σ := σ) (th := tHTbt20) (by decide))) ?_
  · intro s _ ⟨Γ, hIV, ⟨hOF, hLL⟩, hsv, _, _⟩ vs hvs callee
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [Mpt.Leaves.ev_lv' (hLL (nm "bouter", .val (.word BW)) (by simp [psL]))] at ha1; cases ha1
    have hx : ev s (.rfield 1 (lv (nm "s"))) = some (.val (.word b)) :=
      ev_rfield_wv (ws := [a, b, c]) (by rw [ev_lv]; exact hsv) (i := 1) (by simp)
    rw [hx] at ha2; cases ha2
    obtain ⟨Bo, hBo, hBob, hBot⟩ := hOF.2
    exact Htab.findPre_of_G (htabHooks_guestR (σ := σ))
      (Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1))
      hBo hBob (by rw [hBot]; exact hkOf_of_tab (by decide))
  intro s hs ⟨Γ, hIV, ⟨hOF, hLL⟩, hsv, hk, hf⟩ vs hvs callee v st ⟨⟨⟨hm, hgl, hd, hbe, hRet⟩, hne⟩, hFit⟩ hst hsh
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2
  cases hr2
  rw [Mpt.Leaves.ev_lv' (hLL (nm "bouter", .val (.word BW)) (by simp [psL]))] at ha1
  cases ha1
  have hx : ev s (.rfield 1 (lv (nm "s"))) = some (.val (.word b)) :=
    ev_rfield_wv (ws := [a, b, c]) (by rw [ev_lv]; exact hsv) (i := 1) (by simp)
  rw [hx] at ha2
  cases ha2
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 2) (by
    have := (shapeEqHOL_eq_true _ _).mp hsh
    exact (shapeEqHOL_eq_true _ _).mpr this)
  match ws, hws with
  | [ma, mb], _ =>
  have hgs : st.globals = s.globals := AllocImpl.hfm_ext (funext hgl)
  have hGe : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
    Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1)
  set u1 := setVarHOLFinite (nm "m") (wv [ma, mb]) { st with locals := s.locals } with hu1
  have hIV1 : IV mgc Γ0 s0 p0 Γ u1 :=
    ⟨Struct.trk_congr hH hIV.1 hm hgs hd hbe, fun g hg => by
      show st.globals.lookup g = _
      rw [hgs]; exact hIV.2 g hg⟩
  obtain ⟨Bo, hBo, hBob, hBot⟩ := hOF.2
  have hLL1 : LL (psB OW BW CW IW a b c ma mb) Γ u1 := by
    intro p hp
    simp only [psB, psA, List.mem_append, List.mem_singleton] at hp
    rcases hp with (hp | rfl) | rfl
    · exact (lk_set_ne _ _ (psL_ne OW BW CW IW (x := nm "m") ⟨by decide, by decide, by decide, by decide⟩ p hp).symm).trans (hLL p hp)
    · exact (lk_set_ne _ _ (show nm "m" ≠ nm "s" by decide)).trans hsv
    · exact lk_set_self _ _ _
  have hFb : FctB OW BW b c ma mb Γ := by
    refine ⟨⟨hOF, hk, hf⟩, fun ha0 => ?_⟩
    have hfit := hFit Γ hGe BW b rfl ⟨Bo, hBo, hBob, hBot⟩ _ rfl ma mb rfl ha0
    have hvk : valK tHTbt20 = .ptr tHTb32 := by decide
    rw [hvk] at hfit
    exact hfit
  exact (c_dec_X E hOFP).pre (fun t _ ht => by subst ht; exact ⟨Γ, hIV1, hLL1, hFb⟩)

theorem c_k_X (E : MgEnt Γ0 s0 p0 BB TB) {OW BW CW IW : BitVec 64} {X : Nat}
    (hOFP : OwnedFootprint tHTt20 OW (88 + 128 * X) Γ0) :
    Inv.CostP σ guestCtx (fun s => ∃ Γ, PI mgc Γ0 s0 p0 (LIt OW BW CW IW) Γ s)
      (.seq (.ite (.cmp .notEqual (.rfield 0 (lv (nm "s"))) (cw 0)) mgThen .skip)
        (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))) (max (bThenX X) 0 + 0) := by
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip))
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_assign _ _ _))
  intro s hs ⟨⟨Γ, hIV, hL1, a, b, c, hsv, himp⟩, w, hw, hw0⟩ hg
  have hx : ev s (.rfield 0 (lv (nm "s"))) = some (.val (.word a)) :=
    ev_rfield_wv (ws := [a, b, c]) (by rw [ev_lv]; exact hsv) (i := 0) (by simp)
  obtain ⟨x, y, hx', hy', hxy⟩ := cmp_true hw hw0
  have e1 : x = a := by have := hx'.symm.trans hx; simpa using this
  rw [ev_cw] at hy'
  have e2 : y = 0 := by have := hy'.symm; simpa using this
  have ha : a ≠ 0 := by
    intro h0
    have hx0 : x = 0 := by rw [e1]; exact h0
    rw [hx0, e2] at hxy
    simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hxy
  obtain ⟨hk, hf⟩ := himp ha
  exact c_then_X E hOFP s hs ⟨Γ, hIV, hL1, hsv, hk, hf⟩ hg

theorem c_item_X (E : MgEnt Γ0 s0 p0 BB TB) {OW BW CW IW : BitVec 64} {X : Nat}
    (hOFP : OwnedFootprint tHTt20 OW (88 + 128 * X) Γ0) :
    Inv.CostP σ guestCtx (fun s => ∃ Γ, PI mgc Γ0 s0 p0 (L1 OW BW CW IW) Γ s) mgLBody (bBodyX X) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hF' := Rec.foldOK_guestR (σ := σ)
  unfold mgLBody bBodyX
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (CompactCostReplay.accepted (f := nm "htab_item") (B := 0) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial)
    (FunSpec.and (sumRel_fun (sumSpec_htab_item_src (σ := σ))) (FunSpec.and (Frames.funSpec_dom _)
      (funSpec_bal_gw4 hF'.hX (f := nm "htab_item") (by decide_cbv)))) ?_
  intro s hs ⟨Γ, hIV, hOF, hLL⟩ vs hvs callee v st ⟨hS, ⟨hd, hbe⟩, hgw⟩ hst hsh
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2
  cases hr2
  rw [Mpt.Leaves.ev_lv' (hLL (nm "outer", .val (.word OW)) (by simp [psL]))] at ha1
  rw [Mpt.Leaves.ev_lv' (hLL (nm "i", .val (.word IW)) (by simp [psL]))] at ha2
  cases ha1; cases ha2
  obtain ⟨pT, hpT, -⟩ := id hIV.1
  obtain ⟨To, hTo, hTob, hTot⟩ := hOF.1
  obtain ⟨Γ1, pp, pp', hc, hq, hT2⟩ := call_cs hH hIV.1 E.hord E.hL (sg := itemSg) (Pre := ItemPre)
    (PW' := fun _ _ _ _ => False) (Q := ItemPost) (vs := [.val (.word OW), .val (.word IW)])
    (r := .returned v) (callee := callee) (st := st) hS (by simp [Good]) (by simp [Abortive])
    ⟨pT, hpT, argsOK_allAny (by simp [itemSg]) rfl⟩
    ⟨To, hTo, by rw [hTot]; exact hkOf_of_tab (by decide), by rw [hTot]; decide, IW, by rw [hTob]⟩
    (fun g _ => by simp [itemSg]) (fun a h => absurd h (argCells_noBuf (by simp [itemSg])))
    (fun y _ h => absurd h id) hd hbe
  refine Inv.CostP.pre (c_k_X E (OW := OW) (BW := BW) (CW := CW) (IW := IW) hOFP) (fun t _ ht' => ?_)
  subst ht'
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 3) (by
    have := (shapeEqHOL_eq_true _ _).mp hsh
    exact (shapeEqHOL_eq_true _ _).mpr this)
  match ws, hws with
  | [a, b, c], _ =>
  have hx : Ext Γ Γ1 := hc.2.2.2.1
  have hOF1 := of_ext hx hOF
  obtain ⟨To', hTo', hTo'b, hTo't⟩ := hOF1.1
  refine ⟨Γ1, ⟨Struct.trk_congr hH hT2 rfl rfl rfl rfl, fun g hg => (hgw g hg).trans (hIV.2 g hg)⟩,
    ⟨hOF1, fun pp hpp => ?_⟩, a, b, c, lk_set_self _ _ _, fun ha => ?_⟩
  · exact (lk_set_ne _ _ (psL_ne OW BW CW IW (x := nm "s") ⟨by decide, by decide, by decide, by decide⟩ pp hpp).symm).trans (hLL pp hpp)
  · have hq' := hq (wv [a, b, c]) rfl a b c rfl ha To' hTo' (by simp [hTo'b]) (by rw [hTo't]; exact hkOf_of_tab (by decide))
      (by rw [hTo't]; decide)
    refine ⟨hq'.2 20 tHTbt20 (by rw [hTo't]; decide) (by rw [hTo't]; decide), ?_⟩
    have := hq'.1
    rw [hTo't] at this
    exact this

theorem c_loop_X (E : MgEnt Γ0 s0 p0 BB TB) {OW BW : BitVec 64} {X : Nat}
    (hOFP : OwnedFootprint tHTt20 OW (88 + 128 * X) Γ0) :
    Inv.CostP σ guestCtx (fun s => (∃ Γ, PI mgc Γ0 s0 p0 (Lloop OW BW) Γ s) ∧
      AcceptedInitializedLoopCost.Nonneg (nm "i") s ∧
      BoundedInitializedLoop.LocalCap (nm "cap") X s) mgLoop (X * (bBodyX X + 1)) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold mgLoop
  exact BoundedInitializedLoop.costP_while_local_cap (I := fun s => ∃ Γ, PI mgc Γ0 s0 p0 (Lloop OW BW) Γ s)
    (fun s ⟨Γ, hIV, hL⟩ => ⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩, hL⟩)
    (fun s hs ⟨⟨Γ, hIV, hOF, CW, IW, hLL⟩, _⟩ hg => c_item_X E (CW := CW) (IW := IW) hOFP s hs ⟨Γ, hIV, hOF, hLL⟩ hg)
    (Band6.inv_of_hoareG (mg_loop_body E))
    (noContB_sound _ (by rfl)) (stepsB_sound (nm "i") true _ (by rfl)) (keepsB_sound (nm "cap") _ (by rfl))

private theorem c_rest_tail (E_s : MgEnt Γ0 s0 p0 BB TB)
    {OW BW count : BitVec 64} {To Bo : Obj}
    (hG_s : G guestC (guestHooksR (σ := σ)) Γ0 s0) (hp_s : ptrsOf s0 = some p0)
    (hTo : To ∈ Γ0) (hTob : To.base = OW) (hTot : To.ty = tHTt20)
    (hBo : Bo ∈ Γ0) (hBob : Bo.base = BW) (hBot : Bo.ty = tHTbt20)
    (hXcap : count.toNat ≤ BuilderHeapCountFast.cap20)
    (hOFP_s : OwnedFootprint tHTt20 OW (88 + 128 * count.toNat) Γ0) :
    Inv.CostP σ guestCtx
      (fun t =>
        t.memory = s0.memory ∧ t.globals = s0.globals ∧ t.memaddrs = s0.memaddrs ∧ t.be = s0.be ∧
        t.locals.lookup (nm "outer") = some (.val (.word OW)) ∧
        t.locals.lookup (nm "bouter") = some (.val (.word BW)) ∧
        t.locals.lookup (nm "cap") = some (.val (.word count)) ∧
        t.locals.lookup (nm "i") = some (.val (.word 0)))
      (.seq mgLoop (.return (cw 0))) bLoopAmGm := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hle : count.toNat * (bBodyX count.toNat + 1) + 0 ≤ bLoopAmGm := by
    rw [Nat.add_zero]; exact bLoopAmGm_ge count.toNat hXcap
  have hp := (Inv.costP_seq (R := fun _ => True)
    (c_loop_X E_s (OW := OW) (BW := BW) hOFP_s)
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (P := fun _ => True) (cost_return (cw 0)))).mono hle
  refine Inv.CostP.pre hp (fun t _ ⟨hm, hg, hd, hb, ho, hbo, hc, hi⟩ => ?_)
  refine ⟨⟨Γ0, ⟨Struct.trk_congr hH (Struct.trk_refl hG_s hp_s) hm hg hd hb,
      fun g _ => by show t.globals.lookup g = s0.globals.lookup g; rw [hg]⟩,
    ⟨⟨To, hTo, hTob, hTot⟩, ⟨Bo, hBo, hBob, hBot⟩⟩, count, 0, ?_⟩,
    ⟨0, hi, by decide⟩, count, hc, le_rfl⟩
  intro p hp
  simp only [psL, List.mem_cons, List.not_mem_nil, or_false] at hp
  rcases hp with rfl | rfl | rfl | rfl
  · exact ho
  · exact hbo
  · exact hc
  · exact hi

theorem c_rest (E : MgEnt Γ0 s0 p0 BB TB) :
    Inv.CostP σ guestCtx (fun s => ∃ Γ, PI mgc Γ0 s0 p0 (fun _ _ => True) Γ s) mgRest bLoopAmGm := by
  unfold mgRest
  refine Inv.costP_dec (fun s hs ⟨Γ, hIV, _⟩ value hv hshape => ?_)
  have F := mg_facts E hIV
  obtain ⟨B, hB, hBb, hBt, hBs⟩ := F.B
  obtain ⟨T, hT, hTb, hTt, hTs⟩ := F.T
  obtain ⟨p_s, hp_s, -⟩ := id hIV.1
  have hG_s := Struct.trk_G hIV.1
  obtain ⟨q_s, hq_s, hord_s, hL_s, -⟩ := id hG_s
  rw [hp_s] at hq_s; cases hq_s
  have E_s : MgEnt Γ s p_s BB TB :=
    ⟨hord_s, hL_s, ⟨B, hB, hBb, hBt⟩, F.gb, ⟨T, hT, hTb, hTt⟩, F.gt⟩
  have hout := lp_ev_ld (ev_add2 (ev_gv F.gt) (ev_cw _ 32)) hv
  obtain ⟨To, hTo, hTob, hTot⟩ := slot_ptr hG_s hT (k := 4) (by omega)
    (show (guestC.ty T.ty).slot 4 = .ptr tHTt20 by rw [hTt]; decide)
  rw [cell_eq_off T (k := 32) rfl, hTb] at hTob
  subst value
  refine Inv.costP_dec (fun s1 hs1 h1 bouter hbouter hshape1 => ?_)
  subst h1
  have e2 := lp_ev_ld (ev_add2 (ev_gv (g := nm "bs") (by exact F.gb)) (ev_cw _ 32)) hbouter
  subst e2
  obtain ⟨Bo, hBo, hBob, hBot⟩ := slot_ptr hG_s hB (k := 4) (by omega)
    (show (guestC.ty B.ty).slot 4 = .ptr tHTbt20 by rw [hBt]; decide)
  rw [cell_eq_off B (k := 32) rfl, hBb] at hBob
  refine Inv.costP_dec (fun s2 hs2 h2 cap hcap hshape2 => ?_)
  subst h2
  let localState := setVarHOLFinite (nm "bouter") (.val (.word (rd s.memory (BB + BitVec.ofNat 64 32))))
    (setVarHOLFinite (nm "outer") (.val (.word (rd s.memory (TB + BitVec.ofNat 64 32)))) s)
  have hlo : localState.locals.lookup (nm "outer") = some (.val (.word To.base)) := by
    rw [hTob]
    exact (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
  have hcap_eq : cap = .val (.word (rd s.memory (To.base + BitVec.ofNat 64 24))) :=
    lp_ev_ld (u := localState) (ev_add2 (s := localState) (Mpt.Leaves.ev_lv' hlo) (ev_cw localState 24)) hcap
  subst hcap_eq
  have hXcap : (rd s.memory (To.base + BitVec.ofNat 64 24)).toNat ≤ BuilderHeapCountFast.cap20 :=
    BuilderHeapCountFast.g_table_count_heap20 (htabHooks_guestR (σ := σ)) hG_s hTo
      (by rw [hTot]; decide) (by rw [hTot]; decide) (by rw [hTot]; decide)
  have hOFP_s : OwnedFootprint tHTt20 (rd s.memory (TB + BitVec.ofNat 64 32))
      (88 + 128 * (rd s.memory (To.base + BitVec.ofNat 64 24)).toNat) Γ := by
    rw [← hTob]; exact ownedFootprint_20 hG_s hTo hTot
  refine Inv.costP_dec (fun s3 hs3 h3 i hi hshape3 => ?_)
  subst h3
  have hi0 := Option.some.inj ((ev_cw _ 0).symm.trans hi)
  subst i
  refine Inv.CostP.pre (c_rest_tail E_s hG_s hp_s hTo hTob hTot hBo hBob hBot hXcap hOFP_s) (fun t _ ht => ?_)
  subst ht
  refine ⟨rfl, rfl, rfl, rfl, ?_, ?_, ?_, lk_set_self _ _ _⟩
  · exact (lk_set_ne _ _ (show nm "i" ≠ nm "outer" by decide)).trans ((lk_set_ne _ _ (show nm "cap" ≠ nm "outer" by decide)).trans
      ((lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)))
  · exact (lk_set_ne _ _ (show nm "i" ≠ nm "bouter" by decide)).trans ((lk_set_ne _ _ (show nm "cap" ≠ nm "bouter" by decide)).trans
      (lk_set_self _ _ _))
  · exact (lk_set_ne _ _ (show nm "i" ≠ nm "cap" by decide)).trans (lk_set_self _ _ _)

def bMerge : Nat := 5 * (1 + bUnFast + 0) + bLoopAmGm

theorem c_body (E : MgEnt Γ0 s0 p0 BB TB)
    (hG : G guestC (guestHooksR (σ := σ)) Γ0 s0) (hp : ptrsOf s0 = some p0) :
    Inv.CostP σ guestCtx (fun s => s = s0) mgBody bMerge := by
  have walk : Inv.CostP σ guestCtx (fun s => ∃ Γ, PI mgc Γ0 s0 p0 (fun _ _ => True) Γ s) mgBody
      ((1 + bUnFast + 0) + ((1 + bUnFast + 0) + ((1 + bUnFast + 0) + ((1 + bUnFast + 0) + ((1 + bUnFast + 0) + bLoopAmGm))))) := by
    unfold mgBody
    refine Inv.costP_seq (c_union E (j := 3) (tb := tHTb52) (tt := tHTh52) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
      (Band6.inv_of_hoareG (mg_union E (j := 3) (th := tHTb52) (tt := tHTh52)
      (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))) ?_
    refine Inv.costP_seq (c_union E (j := 1) (tb := tHTb20) (tt := tHTh20) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
      (Band6.inv_of_hoareG (mg_union E (j := 1) (th := tHTb20) (tt := tHTh20)
      (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))) ?_
    refine Inv.costP_seq (c_union E (j := 5) (tb := tHTb52) (tt := tHTh52) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
      (Band6.inv_of_hoareG (mg_union E (j := 5) (th := tHTb52) (tt := tHTh52)
      (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))) ?_
    refine Inv.costP_seq (c_union E (j := 2) (tb := tHTb20) (tt := tHTh20) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
      (Band6.inv_of_hoareG (mg_union E (j := 2) (th := tHTb20) (tt := tHTh20)
      (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))) ?_
    refine Inv.costP_seq (c_union E (j := 6) (tb := tHTbc32) (tt := tHTc32) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
      (Band6.inv_of_hoareG (mg_union E (j := 6) (th := tHTbc32) (tt := tHTc32)
      (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))) ?_
    exact c_rest E
  have eq : (1 + bUnFast + 0) + ((1 + bUnFast + 0) + ((1 + bUnFast + 0) + ((1 + bUnFast + 0) + ((1 + bUnFast + 0) + bLoopAmGm))))
      = bMerge := by
    unfold bMerge
    generalize bUnFast = a; generalize bLoopAmGm = b; omega
  rw [eq] at walk
  refine Inv.CostP.pre walk (fun s _ hs => ?_)
  subst hs
  exact ⟨Γ0, ⟨Struct.trk_refl hG hp, fun _ _ => rfl⟩, trivial⟩

end

theorem callee_cost :
    CondCost σ guestCtx guestC (guestHooksR (σ := σ)) (nm "merge_tx_into_block") biSig MgPre bMerge := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := Struct.lookupCode_zero code_merge_tx_into_block hl
  rintro s hs ⟨hloc, Γ, p, hG, hp, hargs, hpre⟩ hg
  obtain ⟨-, ⟨B, hB, hBt, hBg⟩, ⟨T, hT, hTt, hTg⟩⟩ := hpre
  obtain ⟨q, hq, hord, hL, -⟩ := id hG
  rw [hp] at hq
  cases hq
  have E : MgEnt Γ s p B.base T.base :=
    ⟨hord, hL, ⟨B, hB, rfl, hBt⟩, AllocImpl.lookup_of_gword hBg,
      ⟨T, hT, rfl, hTt⟩, AllocImpl.lookup_of_gword hTg⟩
  exact c_body E hG hp s hs rfl hg

end InitECandidate.Solver.Dst.MergeCost
