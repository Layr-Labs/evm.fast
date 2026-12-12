import InitECandidate.Solver.Dst.Union
import InitECandidate.Solver.Improvements.MergeTableBound
import InitECandidate.Solver.Walk.H23A

/-!
# `merge_tx_into_block` with the union calls priced under `G`

Each `htab_union_into(dst, src)` of `merge_tx_into_block` reads a live typed transaction table `src`, so its
count is at most `CC` (`CsrCost.Span.g_table_count_live_span`) and the call costs `bUn` (`Dst.un_cost`).
The cost walk mirrors the memory-safety proof `MemSafe/Bal/Merge.lean` (its `HoareG` lemmas give the
intermediate invariants).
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
open ThirdMergeCore ThirdMergeCallees

variable {σ : Type}

theorem cnt_of_G {Γ : Gam} {s : State σ} (hG : G guestC (guestHooksR (σ := σ)) Γ s) {X : Obj} (hX : X ∈ Γ)
    {th : Nat} (ht : X.ty = th) (hth : th ∈ hdrTys) : Inv.CNT s.memory X.base ≤ CC := by
  have := CsrCost.Span.g_table_count_live_span htabHooks_guestR hG hX (by rw [ht]; exact hkOf_of_tab hth)
  unfold CC; exact this

/-- The cost of `mgBin` (`htab_new`, `htab_set` or an assignment), by the analyzer. -/
def bBin : Nat := 180388626668

theorem bin_cost : Cost σ guestCtx mgBin bBin := Walk.cost_guest_costAH23 (by decide_cbv)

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

/-- The inner union `htab_union_into(binner, s.2)`. -/
theorem c_union3 (E : MgEnt Γ0 s0 p0 BB TB) {OW BW CW IW a b c ma mb : BitVec 64} :
    Inv.CostP σ guestCtx (fun s => ∃ Γ, PI mgc Γ0 s0 p0 (LD OW BW CW IW a b c ma mb) Γ s)
      (callD (nm "htab_union_into") [lv (nm "binner"), .rfield 2 (lv (nm "s"))]) (1 + bUnFast + 0) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  refine Inv.costP_callD (un_cost_G Rec.foldOK_guestR guestHooksR_mono htabHooks_guestR) ?_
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
  exact ⟨X1.base, X2.base, Γ, p, tHTb32, tHTh32, X1, X2, by rw [hX1b, hX2b],
    Struct.G_congr (s := s) hH rfl rfl rfl rfl hG, (Frames.ptrsOf_congr rfl).trans hp,
    by decide, by decide, by decide, by decide, hX1, hX2, hX1t, hX2t, rfl, rfl, hDS⟩

theorem c_dec (E : MgEnt Γ0 s0 p0 BB TB) {OW BW CW IW a b c ma mb : BitVec 64} :
    Inv.CostP σ guestCtx (fun s => ∃ Γ, PI mgc Γ0 s0 p0 (LB OW BW CW IW a b c ma mb) Γ s)
      (.dec (nm "binner") .one (cw 0) (.seq mgBin (callD (nm "htab_union_into") [lv (nm "binner"), .rfield 2 (lv (nm "s"))])))
      (bBin + (1 + bUnFast + 0)) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  refine Inv.costP_dec fun s hs ⟨Γ, hIV, hLL, hFb⟩ v hv hsh => ?_
  rw [ev_cw] at hv
  cases hv
  refine Inv.CostP.pre (Inv.costP_seq (Inv.costP_of_cost bin_cost) (Band6.inv_of_hoareG (mg_bin E (OW := OW) (BW := BW) (CW := CW) (IW := IW) (a := a) (b := b) (c := c) (ma := ma) (mb := mb))) (c_union3 E))
    (fun t _ ht => ?_)
  subst ht
  refine ⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩, ?_, hFb⟩
  intro p hp
  simp only [psC, List.mem_append, List.mem_singleton] at hp
  rcases hp with hp | rfl
  · exact (lk_set_ne _ _ (psC_mem_ne (BN := 0) p hp).symm).trans (hLL p hp)
  · exact lk_set_self _ _ _

def bGet : Nat := 44023414832

def bThen : Nat := 1 + bGet + (bBin + (1 + bUnFast + 0))

theorem c_then (E : MgEnt Γ0 s0 p0 BB TB) {OW BW CW IW a b c : BitVec 64} :
    Inv.CostP σ guestCtx (fun s => ∃ Γ, PI mgc Γ0 s0 p0 (fun Γ t => L1 OW BW CW IW Γ t ∧
        t.locals.lookup (nm "s") = some (wv [a, b, c]) ∧ SrcKey Γ b 20 tHTbt20 ∧ Fits Γ (.ptr tHTh32) c) Γ s)
      mgThen bThen := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  have hneG : NoExc σ guestCtx (nm "htab_get") := noExc_htabX hF.hX _ (by decide)
  unfold mgThen bThen
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (Walk.hFind23_cost (f := nm "htab_get") (B := bGet) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial)
    (FunSpec.and (FunSpec.and (funSpec_get_j (σ := σ) hF.hX) hneG)
      (funSpec_get_fits (σ := σ) (th := tHTbt20) (by decide))) ?_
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
  exact (c_dec E).pre (fun t _ ht => by subst ht; exact ⟨Γ, hIV1, hLL1, hFb⟩)

def bK : Nat := max bThen 0 + 0

theorem c_k (E : MgEnt Γ0 s0 p0 BB TB) {OW BW CW IW : BitVec 64} :
    Inv.CostP σ guestCtx (fun s => ∃ Γ, PI mgc Γ0 s0 p0 (LIt OW BW CW IW) Γ s)
      (.seq (.ite (.cmp .notEqual (.rfield 0 (lv (nm "s"))) (cw 0)) mgThen .skip)
        (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))) bK := by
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
  exact c_then E s hs ⟨Γ, hIV, hL1, hsv, hk, hf⟩ hg

def bBody : Nat := 1 + 0 + bK

theorem c_item (E : MgEnt Γ0 s0 p0 BB TB) {OW BW CW IW : BitVec 64} :
    Inv.CostP σ guestCtx (fun s => ∃ Γ, PI mgc Γ0 s0 p0 (L1 OW BW CW IW) Γ s) mgLBody bBody := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hF' := Rec.foldOK_guestR (σ := σ)
  unfold mgLBody bBody
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "htab_item") (B := 0) rfl))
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
  refine Inv.CostP.pre (c_k E (OW := OW) (BW := BW) (CW := CW) (IW := IW)) (fun t _ ht' => ?_)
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

def bLoop : Nat := BuilderHeapCount.cap * (bBody + 1)

theorem c_loop (E : MgEnt Γ0 s0 p0 BB TB) {OW BW : BitVec 64} :
    Inv.CostP σ guestCtx (fun s => (∃ Γ, PI mgc Γ0 s0 p0 (Lloop OW BW) Γ s) ∧
      AcceptedInitializedLoopCost.Nonneg (nm "i") s ∧
      BoundedInitializedLoop.LocalCap (nm "cap") BuilderHeapCount.cap s) mgLoop bLoop := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold mgLoop bLoop
  exact BoundedInitializedLoop.costP_while_local_cap (I := fun s => ∃ Γ, PI mgc Γ0 s0 p0 (Lloop OW BW) Γ s)
    (fun s ⟨Γ, hIV, hL⟩ => ⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩, hL⟩)
    (fun s hs ⟨⟨Γ, hIV, hOF, CW, IW, hLL⟩, _⟩ hg => c_item E (CW := CW) (IW := IW) s hs ⟨Γ, hIV, hOF, hLL⟩ hg)
    (Band6.inv_of_hoareG (mg_loop_body E))
    (noContB_sound _ (by rfl)) (stepsB_sound (nm "i") true _ (by rfl)) (keepsB_sound (nm "cap") _ (by rfl))

theorem c_rest (E : MgEnt Γ0 s0 p0 BB TB) :
    Inv.CostP σ guestCtx (fun s => ∃ Γ, PI mgc Γ0 s0 p0 (fun _ _ => True) Γ s) mgRest bLoop := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold mgRest
  refine Inv.costP_dec (fun s hs ⟨Γ, hIV, _⟩ value hv hshape => ?_)
  have F := mg_facts E hIV
  obtain ⟨B, hB, hBb, hBt, hBs⟩ := F.B
  obtain ⟨T, hT, hTb, hTt, hTs⟩ := F.T
  have hout := lp_ev_ld (ev_add2 (ev_gv F.gt) (ev_cw _ 32)) hv
  obtain ⟨To, hTo, hTob, hTot⟩ := slot_ptr (Struct.trk_G hIV.1) hT (k := 4) (by omega)
    (show (guestC.ty T.ty).slot 4 = .ptr tHTt20 by rw [hTt]; decide)
  rw [cell_eq_off T (k := 32) rfl, hTb] at hTob
  subst value
  refine Inv.costP_dec (fun s1 hs1 h1 bouter hbouter hshape1 => ?_)
  subst h1
  have e2 := lp_ev_ld (ev_add2 (ev_gv (g := nm "bs") (by exact F.gb)) (ev_cw _ 32)) hbouter
  subst e2
  obtain ⟨Bo, hBo, hBob, hBot⟩ := slot_ptr (Struct.trk_G hIV.1) hB (k := 4) (by omega)
    (show (guestC.ty B.ty).slot 4 = .ptr tHTbt20 by rw [hBt]; decide)
  rw [cell_eq_off B (k := 32) rfl, hBb] at hBob
  refine Inv.costP_dec (fun s2 hs2 h2 cap hcap hshape2 => ?_)
  subst h2
  let localState := setVarHOLFinite (nm "bouter") (.val (.word (rd s.memory (BB + BitVec.ofNat 64 32))))
    (setVarHOLFinite (nm "outer") (.val (.word (rd s.memory (TB + BitVec.ofNat 64 32)))) s)
  have hlo : localState.locals.lookup (nm "outer") = some (.val (.word To.base)) := by
    rw [hTob]
    exact (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
  have hg : G guestC (guestHooksR (σ := σ)) Γ localState :=
    MemSafe.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1)
  obtain ⟨count, hc, hcount⟩ := BuilderHeapCount.count_load hg hTo
    (by rw [hTot]; decide) (Mpt.Leaves.ev_lv' hlo) hcap
  subst cap
  refine Inv.costP_dec (fun s3 hs3 h3 i hi hshape3 => ?_)
  subst h3
  have hi0 := Option.some.inj ((ev_cw _ 0).symm.trans hi)
  subst i
  have hp := Inv.costP_seq (R := fun _ => True)
    (c_loop E (OW := rd s.memory (TB + BitVec.ofNat 64 32)) (BW := rd s.memory (BB + BitVec.ofNat 64 32)))
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (P := fun _ => True) (cost_return (cw 0)))
  refine Inv.CostP.pre hp (fun t _ ht => ?_)
  subst ht
  refine ⟨⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩,
    ⟨⟨To, hTo, hTob, hTot⟩, ⟨Bo, hBo, hBob, hBot⟩⟩, count, 0, ?_⟩,
    ⟨0, lk_set_self _ _ _, by decide⟩,
    count, (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _), hcount⟩
  intro p hp
  simp only [psL, List.mem_cons, List.not_mem_nil, or_false] at hp
  rcases hp with rfl | rfl | rfl | rfl
  · exact (lk_set_ne _ _ (show nm "i" ≠ nm "outer" by decide)).trans ((lk_set_ne _ _ (show nm "cap" ≠ nm "outer" by decide)).trans
      ((lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)))
  · exact (lk_set_ne _ _ (show nm "i" ≠ nm "bouter" by decide)).trans ((lk_set_ne _ _ (show nm "cap" ≠ nm "bouter" by decide)).trans
      (lk_set_self _ _ _))
  · exact (lk_set_ne _ _ (show nm "i" ≠ nm "cap" by decide)).trans (lk_set_self _ _ _)
  · exact lk_set_self _ _ _

def bMerge : Nat := 5 * (1 + bUnFast + 0) + bLoop

theorem bMerge_eq : bMerge = 536900935920731784581 := by decide

theorem c_body (E : MgEnt Γ0 s0 p0 BB TB)
    (hG : G guestC (guestHooksR (σ := σ)) Γ0 s0) (hp : ptrsOf s0 = some p0) :
    Inv.CostP σ guestCtx (fun s => s = s0) mgBody bMerge := by
  have walk : Inv.CostP σ guestCtx (fun s => ∃ Γ, PI mgc Γ0 s0 p0 (fun _ _ => True) Γ s) mgBody
      ((1 + bUnFast + 0) + ((1 + bUnFast + 0) + ((1 + bUnFast + 0) + ((1 + bUnFast + 0) + ((1 + bUnFast + 0) + bLoop))))) := by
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
  have eq : (1 + bUnFast + 0) + ((1 + bUnFast + 0) + ((1 + bUnFast + 0) + ((1 + bUnFast + 0) + ((1 + bUnFast + 0) + bLoop))))
      = bMerge := by unfold bMerge; omega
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

#print axioms InitECandidate.Solver.Dst.MergeCost.callee_cost
