import InitECandidate.Solver.Band6.UpsertFast
import InitECandidate.Solver.Htab.FastG
import InitECandidate.Solver.MemSafe.Bal.EnsureMain

/-!
# `bal_ensure_account` under `G` with the typed hash-table prices (`Band6/EnsureG.lean`)

Follows the memory-safety walk of `MemSafe.Bal.ea_hoare` / `ea_tail`: `bal_accounts` is a `tHTd20`
object of `Γ` at the lookup and (after the record is adopted) at the insertion, so the `htab_get` costs
`Htab.bGetFast` and the `htab_set` `Htab.bSetFast` (instead of the all-states table price
`224,412,041,538` of the whole function).
-/

set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option linter.unusedSectionVars false
set_option linter.unusedVariables false

namespace InitECandidate.Solver.MemSafe.Bal
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.HtabEntries InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

theorem htabNew_cost12 : CalleeCost σ guestCtx (nm "htab_new") 12 :=
  calleeCost_of_tbl (InitECandidate.Solver.SourceCost.Shards.finalState_sound_guest (σ := σ)).1 (by decide_cbv)

theorem lstNew_cost6 : CalleeCost σ guestCtx (nm "lst_new") 6 := CompactCostReplay.accepted (by decide_cbv)

theorem alloc_cost2 : CalleeCost σ guestCtx (nm "alloc") 2 :=
  CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)

abbrev bEaTailG : Nat :=
  1 + 12 + (0 + ((1 + 12 + 0) + (0 + (1 + 6 + (0 + ((1 + 6 + 0) + (0 + ((1 + 6 + 0) +
    (0 + ((1 + Htab.bSetFast + 0) + 0))))))))))

abbrev bEnsureG : Nat := 1 + Htab.bGetFast + (max 0 0 + (1 + 2 + bEaTailG))

section body
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}

/-- The creation branch (`ea_tail`) with the typed insertion. -/
theorem eaTail_costG (hG0 : G guestC (guestHooksR (σ := σ)) Γ0 s0) (hp0 : ptrsOf s0 = some p0)
    {T0 : Obj} (hT0 : T0 ∈ Γ0) (hT0t : T0.ty = tHTd20)
    (hbal : s0.globals.lookup (nm "bal_accounts") = some (.val (.word T0.base))) {ADDR AD : BitVec 64} :
    Spec.Inv.CostP σ guestCtx (EaMid s0 Γ0 p0 ADDR AD 0 (fun _ _ => True)) eaTail bEaTailG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG0
  rw [hp0] at hq0
  cases hq0
  have gwOf : ∀ f, (balFns.map Prod.fst).contains f = true → FunSpec σ guestCtx f
      (fun _ s _ t => t.globals.lookup (nm "bal_accounts") = s.globals.lookup (nm "bal_accounts")) :=
    fun f hf => funSpec_bal_gw hF.hX (by simp) hf
  have hnew := htabNew_cost12 (σ := σ)
  have hlst := lstNew_cost6 (σ := σ)
  unfold eaTail bEaTailG
  -- the first `htab_new`
  refine Band.costP_decCall (Spec.Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hnew) (fun _ _ _ _ _ _ => trivial)
    (FunSpec.and (sa_of_csumm (htabNew_l32 (σ := σ))) (FunSpec.and (Frames.funSpec_dom _)
      (gwOf (nm "htab_new") (by decide_cbv))))
    fun s _ hs vs hvs callee v st ⟨hS, ⟨hd, hbe⟩, hgw⟩ _ hsh => ?_
  obtain ⟨w, rfl⟩ := val_of_shape1 hsh
  rw [evs_cons (ev_cw _ 32) (evs_cons (ev_cw _ 8) evs_nil)] at hvs
  cases hvs
  have hmid := ea_callstep hH hord0 hL0 (by decide : 0 ≤ 5) hs (x := nm "t") (by decide) (by decide)
    (a := 32) (b := 8) (ty := tHTl32) (callee := callee) (st := st) (w := w) hS hgw hd hbe
  refine Spec.Inv.CostP.pre (P := EaMid s0 Γ0 p0 ADDR AD 0 _) ?_ (fun t _ ht => ht ▸ hmid)
  -- store 1
  refine Spec.Inv.costP_seq (R := EaMid s0 Γ0 p0 ADDR AD 1
      (fun _ z => ∃ w', z.locals.lookup (nm "t") = some (.val (.word w'))))
    (Spec.Inv.costP_of_cost (cost_store _ _))
    (hoare_post (hoare_pre (ea_store hH (k := 0) (by decide) (x := nm "t") (ty := tHTl32) (by decide))
      (fun t _ h => eaMid_exists h)) (fun _ _ _ _ h _ => h.2)) ?_
  -- call 2
  refine Spec.Inv.costP_seq (R := EaMid s0 Γ0 p0 ADDR AD 1
      (fun Γ z => ∃ w', z.locals.lookup (nm "t") = some (.val (.word w')) ∧ Fits Γ (.ptr tHTh32) w'))
    (Spec.Inv.costP_of_cost (cost_call (Bh := 0) hnew (by intro _ _ _ _ h; cases h))) ?_ ?_
  · refine hoare_post (Q := fun r t => r = none ∧ EaMid s0 Γ0 p0 ADDR AD 1
      (fun Γ z => ∃ w', z.locals.lookup (nm "t") = some (.val (.word w')) ∧ Fits Γ (.ptr tHTh32) w') t)
      ?_ (fun _ _ _ _ h _ => h.2)
    refine hoare_callA (FunSpec.and (sa_of_csumm (htabNew_h32 (σ := σ))) (FunSpec.and (Frames.funSpec_dom _)
      (gwOf (nm "htab_new") (by decide_cbv)))) ?_
    intro s _ hs vs hvs callee v st ⟨hS, ⟨hd, hbe⟩, hgw⟩ _ hvalid
    have hs0 := hs
    obtain ⟨hl1, hl2, Γ, hT, hb, hblk, hfits, w0, hw0⟩ := hs
    obtain ⟨w, rfl⟩ := valid_word hw0 hvalid
    rw [evs_cons (ev_cw _ 32) (evs_cons (ev_cw _ 8) evs_nil)] at hvs
    cases hvs
    exact ⟨rfl, ea_callstep hH hord0 hL0 (by decide : 1 ≤ 5) hs0
      (x := nm "t") (by decide) (by decide) (a := 32) (b := 8) (ty := tHTh32) (callee := callee)
      (st := st) (w := w) hS hgw hd hbe⟩
  -- store 2
  refine Spec.Inv.costP_seq (R := EaMid s0 Γ0 p0 ADDR AD 2
      (fun _ z => ∃ w', z.locals.lookup (nm "t") = some (.val (.word w'))))
    (Spec.Inv.costP_of_cost (cost_store _ _))
    (hoare_post (hoare_pre (ea_store hH (k := 1) (by decide) (x := nm "t") (ty := tHTh32) (by decide))
      (fun t _ h => eaMid_exists h)) (fun _ _ _ _ h _ => h.2)) ?_
  -- the first `lst_new`
  refine Band.costP_decCall (Spec.Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hlst) (fun _ _ _ _ _ _ => trivial)
    (FunSpec.and (sa_of_csumm (lstNew_c4' (σ := σ)))
      (FunSpec.and (Frames.funSpec_dom _) (gwOf (nm "lst_new") (by decide_cbv))))
    fun s _ hs vs hvs callee v st ⟨hS, ⟨hd, hbe⟩, hgw⟩ _ hsh => ?_
  obtain ⟨w, rfl⟩ := val_of_shape1 hsh
  rw [evs_cons (ev_cw _ 40) (evs_cons (ev_cw _ 4) evs_nil)] at hvs
  cases hvs
  have hmid := ea_callstep hH hord0 hL0 (by decide : 2 ≤ 5) hs (x := nm "l") (by decide) (by decide)
    (a := 40) (b := 4) (ty := tLSTc) (callee := callee) (st := st) (w := w) hS hgw hd hbe
  refine Spec.Inv.CostP.pre (P := EaMid s0 Γ0 p0 ADDR AD 2 _) ?_ (fun t _ ht => ht ▸ hmid)
  refine Spec.Inv.costP_seq (R := EaMid s0 Γ0 p0 ADDR AD 3
      (fun _ z => ∃ w', z.locals.lookup (nm "l") = some (.val (.word w'))))
    (Spec.Inv.costP_of_cost (cost_store _ _))
    (hoare_post (hoare_pre (ea_store hH (k := 2) (by decide) (x := nm "l") (ty := tLSTc) (by decide))
      (fun t _ h => eaMid_exists h)) (fun _ _ _ _ h _ => h.2)) ?_
  -- the second `lst_new`
  refine Spec.Inv.costP_seq (R := EaMid s0 Γ0 p0 ADDR AD 3
      (fun Γ z => ∃ w', z.locals.lookup (nm "l") = some (.val (.word w')) ∧ Fits Γ (.ptr tLSTn) w'))
    (Spec.Inv.costP_of_cost (cost_call (Bh := 0) hlst (by intro _ _ _ _ h; cases h))) ?_ ?_
  · refine hoare_post (Q := fun r t => r = none ∧ EaMid s0 Γ0 p0 ADDR AD 3
      (fun Γ z => ∃ w', z.locals.lookup (nm "l") = some (.val (.word w')) ∧ Fits Γ (.ptr tLSTn) w') t)
      ?_ (fun _ _ _ _ h _ => h.2)
    refine hoare_callA (FunSpec.and (sa_of_csumm (lstNew_n4' (σ := σ))) (FunSpec.and (Frames.funSpec_dom _)
      (gwOf (nm "lst_new") (by decide_cbv)))) ?_
    intro s _ hs vs hvs callee v st ⟨hS, ⟨hd, hbe⟩, hgw⟩ _ hvalid
    have hs0 := hs
    obtain ⟨hl1, hl2, Γ, hT, hb, hblk, hfits, w0, hw0⟩ := hs
    obtain ⟨w, rfl⟩ := valid_word hw0 hvalid
    rw [evs_cons (ev_cw _ 16) (evs_cons (ev_cw _ 4) evs_nil)] at hvs
    cases hvs
    exact ⟨rfl, ea_callstep hH hord0 hL0 (by decide : 3 ≤ 5) hs0
      (x := nm "l") (by decide) (by decide) (a := 16) (b := 4) (ty := tLSTn) (callee := callee)
      (st := st) (w := w) hS hgw hd hbe⟩
  refine Spec.Inv.costP_seq (R := EaMid s0 Γ0 p0 ADDR AD 4
      (fun _ z => ∃ w', z.locals.lookup (nm "l") = some (.val (.word w'))))
    (Spec.Inv.costP_of_cost (cost_store _ _))
    (hoare_post (hoare_pre (ea_store hH (k := 3) (by decide) (x := nm "l") (ty := tLSTn) (by decide))
      (fun t _ h => eaMid_exists h)) (fun _ _ _ _ h _ => h.2)) ?_
  -- the third `lst_new`
  refine Spec.Inv.costP_seq (R := EaMid s0 Γ0 p0 ADDR AD 4
      (fun Γ z => ∃ w', z.locals.lookup (nm "l") = some (.val (.word w')) ∧ Fits Γ (.ptr tLSTk) w'))
    (Spec.Inv.costP_of_cost (cost_call (Bh := 0) hlst (by intro _ _ _ _ h; cases h))) ?_ ?_
  · refine hoare_post (Q := fun r t => r = none ∧ EaMid s0 Γ0 p0 ADDR AD 4
      (fun Γ z => ∃ w', z.locals.lookup (nm "l") = some (.val (.word w')) ∧ Fits Γ (.ptr tLSTk) w') t)
      ?_ (fun _ _ _ _ h _ => h.2)
    refine hoare_callA (FunSpec.and (sa_of_csumm (lstNew_k2' (σ := σ))) (FunSpec.and (Frames.funSpec_dom _)
      (gwOf (nm "lst_new") (by decide_cbv)))) ?_
    intro s _ hs vs hvs callee v st ⟨hS, ⟨hd, hbe⟩, hgw⟩ _ hvalid
    have hs0 := hs
    obtain ⟨hl1, hl2, Γ, hT, hb, hblk, hfits, w0, hw0⟩ := hs
    obtain ⟨w, rfl⟩ := valid_word hw0 hvalid
    rw [evs_cons (ev_cw _ 24) (evs_cons (ev_cw _ 2) evs_nil)] at hvs
    cases hvs
    exact ⟨rfl, ea_callstep hH hord0 hL0 (by decide : 4 ≤ 5) hs0
      (x := nm "l") (by decide) (by decide) (a := 24) (b := 2) (ty := tLSTk) (callee := callee)
      (st := st) (w := w) hS hgw hd hbe⟩
  refine Spec.Inv.costP_seq (R := EaMid s0 Γ0 p0 ADDR AD 5
      (fun _ z => ∃ w', z.locals.lookup (nm "l") = some (.val (.word w'))))
    (Spec.Inv.costP_of_cost (cost_store _ _))
    (hoare_post (hoare_pre (ea_store hH (k := 4) (by decide) (x := nm "l") (ty := tLSTk) (by decide))
      (fun t _ h => eaMid_exists h)) (fun _ _ _ _ h _ => h.2)) ?_
  -- adopt, insert (typed), return
  refine Spec.Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Spec.Inv.costP_of_cost (cost_return _))
  refine Spec.Inv.costP_callD (Htab.htab_set_cost_fast (σ := σ)) ?_
  intro s _ hs vs hvs callee
  obtain ⟨Γ, hT, hb, hext, hl1, hl2⟩ := ea_adopt hs hord0
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3
  cases hr3
  have hb' : s.globals.lookup (nm "bal_accounts") = some (.val (.word T0.base)) := by rw [hb]; exact hbal
  rw [show ev s gBal = some (.val (.word T0.base)) from ev_gv hb'] at ha1
  rw [Mpt.Leaves.ev_lv' hl1] at ha2
  rw [Mpt.Leaves.ev_lv' hl2] at ha3
  cases ha1; cases ha2; cases ha3
  obtain ⟨T1, hT1, hT1b, hT1t, -⟩ := (Struct.trk_ext hT) T0 hT0
  exact Htab.newLeafPre_of_G htabHooks_guestR (Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hT))
    hT1 hT1b (by rw [hT1t, hT0t]; exact hkOf_of_tab (by decide))

/-- The body of `bal_ensure_account` with the typed lookup and insertion. -/
theorem eaBody_costG (hG0 : G guestC (guestHooksR (σ := σ)) Γ0 s0) (hp0 : ptrsOf s0 = some p0)
    {T0 : Obj} (hT0 : T0 ∈ Γ0) (hT0t : T0.ty = tHTd20)
    (hbal : gword s0 (nm "bal_accounts") = some T0.base) {ADDR : BitVec 64}
    (hl : s0.locals.lookup (nm "addr") = some (.val (.word ADDR))) :
    Spec.Inv.CostP σ guestCtx (fun u => u = s0) eaBody bEnsureG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  have hA : Struct.AllocG guestC := ⟨fun g hg => (hF.hAC g hg).1, fun g hg => (hF.hAC g hg).2⟩
  have gwOf : ∀ f, (balFns.map Prod.fst).contains f = true → FunSpec σ guestCtx f
      (fun _ s _ t => t.globals.lookup (nm "bal_accounts") = s.globals.lookup (nm "bal_accounts")) :=
    fun f hf => funSpec_bal_gw hF.hX (by simp) hf
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG0
  rw [hp0] at hq0
  cases hq0
  have hbal' : s0.globals.lookup (nm "bal_accounts") = some (.val (.word T0.base)) :=
    AllocImpl.lookup_of_gword hbal
  unfold eaBody bEnsureG
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_ (FunSpec.and (funSpec_get_j (σ := σ) hF.hX)
    (funSpec_get_fits (σ := σ) (th := tHTd20) (by decide))) ?_
  · rintro s _ hsEq vs hvs callee
    subst s
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2
    cases hr2
    rw [show ev s0 gBal = some (.val (.word T0.base)) from ev_gv hbal'] at ha1
    rw [Mpt.Leaves.ev_lv' hl] at ha2
    cases ha1; cases ha2
    exact Htab.findPre_of_G htabHooks_guestR (Struct.G_congr (s := s0) hH rfl rfl rfl rfl hG0)
      hT0 rfl (by rw [hT0t]; exact hkOf_of_tab (by decide))
  rintro s _ hsEq vs hvs callee v st ⟨⟨hm, hgl, hd, hbe, hRet⟩, hFit⟩ _ hsh
  subst s
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2
  cases hr2
  rw [show ev s0 gBal = some (.val (.word T0.base)) from ev_gv hbal'] at ha1
  rw [Mpt.Leaves.ev_lv' hl] at ha2
  cases ha1; cases ha2
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 2) (by
    have := (shapeEqHOL_eq_true _ _).mp hsh
    exact (shapeEqHOL_eq_true _ _).mpr this)
  match ws, hws with
  | [a, b], _ =>
  have hgs : st.globals = s0.globals := AllocImpl.hfm_ext (funext hgl)
  set u1 := setVarHOLFinite (nm "m") (wv [a, b]) { st with locals := s0.locals } with hu1
  have hT1 : Struct.Trk guestC (guestHooksR (σ := σ)) Γ0 s0 p0 (eaPW Γ0 s0 p0) Γ0 u1 :=
    Struct.trk_congr hH (Struct.trk_refl hG0 hp0) hm hgs hd hbe
  have hl1 : u1.locals.lookup (nm "addr") = some (.val (.word ADDR)) :=
    (lk_set_ne _ _ (by decide)).trans hl
  refine Spec.Inv.costP_seq (R := fun t => t = u1)
    (Spec.Inv.costP_ite (Spec.Inv.costP_of_cost (cost_return _)) (Spec.Inv.costP_of_cost cost_skip)) ?_ ?_
  · refine hoare_ite ?_ ?_
    · exact hoare_return fun t _ _ v' hv' h => by cases h
    · exact hoare_skip fun t _ ⟨ht, _⟩ _ => ht
  refine Band.costP_decCall (Spec.Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) (alloc_cost2 (σ := σ)))
    (fun _ _ _ _ _ _ => trivial)
    (FunSpec.and (allocSpec_alloc hF.hX) (FunSpec.and (Frames.funSpec_dom _)
      (gwOf (nm "alloc") (by decide_cbv)))) ?_
  rintro s _ rfl vs hvs callee v' st2 ⟨hAl, ⟨hd2, hbe2⟩, hgw2⟩ _ _
  rw [evs_cons (ev_cw _ 40) evs_nil] at hvs
  cases hvs
  have hpu1 : ptrsOf u1 = some p0 := (Frames.ptrsOf_congr hgs).trans hp0
  have hpe : ptrsOf (callEntryStateHOLFinite u1 callee) = some p0 := (Frames.ptrsOf_congr rfl).trans hpu1
  obtain ⟨hm', hgl', p1, hp1, hord1, hmo1, hret⟩ := hAl (by simp [Good]) _ p0 rfl hpe hord0
  obtain ⟨q, rfl, hq8, hlive, hna⟩ := hret _ rfl
  have h40 : (BitVec.ofNat 64 40).toNat = 40 := rfl
  rw [h40] at hlive hna
  have hT2 := Struct.trk_alloc hH hA hT1 rfl rfl hpe hm' hgl' hp1 hord1 hmo1 hd2 hbe2
  have hEa0 : EaMid s0 Γ0 p0 ADDR q 0 (fun _ _ => True)
      (setVarHOLFinite (nm "ad") (.val (.word q)) { st2 with locals := u1.locals }) := by
    refine ⟨(lk_set_ne _ _ (by decide)).trans hl1, lk_set_self _ _ _, Γ0,
      Struct.trk_congr hH hT2 rfl rfl rfl rfl, ?_, ⟨p1, (Frames.ptrsOf_congr rfl).trans hp1, hq8,
      hlive.1, hlive.2, ?_⟩, fun j hj => absurd hj (Nat.not_lt_zero _), trivial⟩
    · show st2.globals.lookup (nm "bal_accounts") = s0.globals.lookup (nm "bal_accounts")
      rw [hgl' _ (by decide)]
      show st.globals.lookup (nm "bal_accounts") = _
      rw [hgs]
    · intro c h1 h2
      refine ⟨fun hio => hna c h1 h2 (Helpers.allocated_of_inObj hL0 hio), hna c h1 h2, ?_⟩
      have := hlive.1
      have := hlive.2
      unfold Ptrs.Allocated
      left
      omega
  exact (eaTail_costG hG0 hp0 hT0 hT0t hbal').pre (fun t _ ht => ht ▸ hEa0)

end body

/-- **`bal_ensure_account` under `G`**: `bEnsureG` ticks. -/
theorem ea_calleeG :
    Spec.Inv.CalleeCostP σ guestCtx (nm "bal_ensure_account")
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ∃ ADDR : BitVec 64, vs = [.val (.word ADDR)] ∧ BalNN s Γ) bEnsureG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  intro vs body callee rs hl
  have hl' := hl
  rw [hF.hX] at hl'
  obtain ⟨rfl, -, A, rfl, sa, hA⟩ := lookupCode_one code_bal_ensure_account hl'
  intro s0 hs ⟨hloc, Γ0, p0, hG0, hp0, ADDR, hvs, ⟨T0, hT0, hT0t, hbal⟩⟩
  simp only [List.cons.injEq, and_true] at hvs
  subst hvs
  exact eaBody_costG hG0 hp0 hT0 hT0t hbal (by rw [hloc]; exact hA) s0 hs rfl

#eval ("bEnsureG", bEnsureG)

end InitECandidate.Solver.MemSafe.Bal

#print axioms InitECandidate.Solver.MemSafe.Bal.ea_calleeG
