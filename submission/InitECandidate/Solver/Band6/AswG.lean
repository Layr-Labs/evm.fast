import InitECandidate.Solver.Band6.EnsureG
import InitECandidate.Solver.Htab.FastG
import InitECandidate.Solver.MemSafe.Bal.StorageWrite

/-!
# `add_storage_write` under `G` with the typed hash-table prices (`Band6/AswG.lean`)

Follows the memory-safety walk of `MemSafe.Bal.sumSpec_add_storage_write`. The record's
`AD_STOR_CHANGES` table is a `tHTl32` object of `Γ` (field typing of `tAD`), so its `htab_get` costs
`Htab.bGetFast` (`509`) and its `htab_set` `Htab.bSetFast` (instead of `44.0B` and `180.4B`).
`bal_ensure_account` is priced by `ea_calleeG` (typed lookup and insertion).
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

section swG
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}

theorem sw_lstnew_hoare (hord0 : p0.Ordered) (hL0' : Layout guestC p0 Γ0)
    {SLOT IDX A B C D TB a2 b2 : BitVec 64} :
    Hoare σ guestCtx (fun u => ∃ Γ, SwM s0 Γ0 p0 SLOT IDX A B C D TB a2 b2 Γ u)
      (.call (some (some (.local, nm "l"), none)) (nm "lst_new") [cw 40, cw 2])
      (fun r t => r = none → ∃ Γ LB, SwN s0 Γ0 p0 SLOT IDX A B C D TB LB Γ t) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  have gwOf : ∀ f, (balFns.map Prod.fst).contains f = true → FunSpec σ guestCtx f
      (fun _ s _ t => t.globals.lookup (nm "bal_accounts") = s.globals.lookup (nm "bal_accounts")) :=
    fun f hf => funSpec_bal_gw hF.hX (by simp) hf
  refine hoare_callA (FunSpec.and (sa_of_csumm (lstNew_c2' (σ := σ))) (FunSpec.and (Frames.funSpec_dom _)
    (gwOf (nm "lst_new") (by decide_cbv)))) ?_
  intro s _ ⟨Γ, hs⟩ vs hvs callee v st ⟨hS, ⟨hd, hbe⟩, hgw⟩ _ hvalid
  obtain ⟨hsl, hix, hnv, ht, hm, hl0, hT, hb, hkey, ⟨T1, hT1, hT1b, hT1t⟩, hfound⟩ := hs
  obtain ⟨w, rfl⟩ := valid_word hl0 hvalid
  rw [evs_cons (ev_cw _ 40) (evs_cons (ev_cw _ 2) evs_nil)] at hvs
  cases hvs
  obtain ⟨pT, hpT, hmT, hxT, hnfT, hGT, -⟩ := id hT
  obtain ⟨Γ1, p, p', hc, -, hT2⟩ := call_cs hH hT hord0 hL0'
    (sg := ⟨[.eq 40, .eq 2], [.fits (.ptr tLSTc)], [], true⟩)
    (Pre := fun _ s Γ => ReqOK ([] : List Cap) s Γ) (PW' := fun _ s Γ y => CapPW ([] : List Cap) s Γ y)
    (Q := fun _ _ _ _ _ _ => True)
    (vs := [.val (.word (BitVec.ofNat 64 40)), .val (.word (BitVec.ofNat 64 2))])
    (r := .returned (.val (.word w))) (callee := callee) (st := st) hS (by simp [Good]) (by simp [Abortive])
    ⟨pT, hpT, argsOK_eq2⟩ (fun c hc => by cases hc) (fun g _ => by simp)
    (fun y hy => absurd hy argCells_eq2) (fun y _ h => by obtain ⟨c, hc, -⟩ := h; cases hc) hd hbe
  have hext := hc.2.2.2.1
  have hret := hc.2.2.2.2.2.2.2.2.2
  have hfit : Fits Γ1 (.ptr tLSTc) w := hret (.val (.word w)) rfl 0 (.fits (.ptr tLSTc)) w (by simp)
    (by simp [flattenHOL])
  obtain ⟨L1, hL1, hL1b, hL1t⟩ := hfit
  have hK : ∀ y, nm "l" ≠ y → (setKvarHOLFinite VarKind.local (nm "l") (ValueHOL.val (HolWordLab.word w))
      { st with locals := s.locals }).locals.lookup y = s.locals.lookup y := fun y hy => lk_set_ne _ _ hy
  refine fun _ => ⟨Γ1, w, ?_, ?_, ?_, ?_, lk_set_self _ _ _, Struct.trk_congr hH hT2 rfl rfl rfl rfl, ?_,
    srcKey_ext hext hkey, ?_, L1, hL1, hL1b, hL1t⟩
  · rw [hK _ (by decide)]; exact hsl
  · rw [hK _ (by decide)]; exact hix
  · rw [hK _ (by decide)]; exact hnv
  · rw [hK _ (by decide)]; exact ht
  · show st.globals.lookup (nm "bal_accounts") = _
    rw [hgw]; exact hb
  · obtain ⟨o', ho', hb', ht', -⟩ := hext T1 hT1
    exact ⟨o', ho', hb'.trans hT1b, ht'.trans hT1t⟩

abbrev bSwNewG : Nat := (1 + 6 + 0) + (1 + Htab.bSetFast + 0)

theorem swNew_costG (hord0 : p0.Ordered) (hL0' : Layout guestC p0 Γ0)
    {SLOT IDX A B C D TB a2 b2 : BitVec 64} :
    Spec.Inv.CostP σ guestCtx (fun u => ∃ Γ, SwM s0 Γ0 p0 SLOT IDX A B C D TB a2 b2 Γ u) swNew bSwNewG := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have cNew : CalleeCost σ guestCtx (nm "lst_new") 6 := CompactCostReplay.accepted (by decide_cbv)
  unfold swNew bSwNewG
  refine Spec.Inv.costP_seq (R := fun t => ∃ Γ LB, SwN s0 Γ0 p0 SLOT IDX A B C D TB LB Γ t)
    (Spec.Inv.costP_of_cost (cost_call (Bh := 0) cNew (by intro _ _ _ _ h; cases h)))
    (sw_lstnew_hoare hord0 hL0') ?_
  refine Spec.Inv.costP_callD (Htab.htab_set_cost_fast (σ := σ)) ?_
  rintro s _ ⟨Γ, LB, hsl, hix, hnv, ht, hl, hT, hb, hkey, ⟨T1, hT1, hT1b, hT1t⟩, -⟩ vs hvs callee
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2', r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3
  cases hr3
  rw [Mpt.Leaves.ev_lv' ht] at ha1
  rw [Mpt.Leaves.ev_lv' hsl] at ha2
  rw [Mpt.Leaves.ev_lv' hl] at ha3
  cases ha1; cases ha2; cases ha3
  exact Htab.newLeafPre_of_G htabHooks_guestR (Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hT))
    hT1 hT1b (by rw [hT1t]; exact hkOf_of_tab (by decide))

abbrev bSwUpG : Nat := 1 + Band6.bUpsert40 + (0 + 0)

theorem swUp_cost {P : State σ → Prop} : Spec.Inv.CostP σ guestCtx P swUp bSwUpG := by
  unfold swUp bSwUpG
  refine Band.costP_decCall Band6.upsert40_callee ?_ (funSpec_true _) ?_
  · intro s _ _ vs' hvs' _
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, h2, -⟩ := evs_cons_inv h1
    rw [ev_cw] at h2; cases h2
    rfl
  · intro _ _ _ _ _ _ _ _ _ _ _
    exact Spec.Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_return _))

abbrev bSwRestG : Nat := 1 + Htab.bGetFast + (max bSwNewG 0 + bSwUpG)

theorem swRest_costG (hG0 : G guestC (guestHooksR (σ := σ)) Γ0 s0) (hp0 : ptrsOf s0 = some p0)
    {ADDR AD SLOT IDX A B C D : BitVec 64} :
    Spec.Inv.CostP σ guestCtx (AdS s0 Γ0 p0 ADDR AD [(nm "slot", .val (.word SLOT)), (nm "idx", .val (.word IDX)),
      (nm "new_value", wv [A, B, C, D])] (fun Γ => SrcKey Γ SLOT 32 tHTl32)) swRest bSwRestG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  obtain ⟨q0, hq0, hord0, hL0', -⟩ := id hG0
  rw [hp0] at hq0
  cases hq0
  unfold swRest bSwRestG
  refine Spec.Inv.costP_dec fun u _ hu v hv _ => ?_
  obtain ⟨hla, hXl, hlad, Γ1, hT1, hb, hkey0, hkey, o, ho, hob, hot⟩ := hu
  have hsl : u.locals.lookup (nm "slot") = some (.val (.word SLOT)) := hXl _ (List.mem_cons_self ..)
  have hix : u.locals.lookup (nm "idx") = some (.val (.word IDX)) :=
    hXl _ (List.mem_cons_of_mem _ (List.mem_cons_self ..))
  have hnv : u.locals.lookup (nm "new_value") = some (wv [A, B, C, D]) :=
    hXl _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_self ..)))
  have hv' := lp_ev_ld (ev_add2 (lp_ev_lv hlad) (ev_cw _ 0)) hv
  have hT1' := hT1
  obtain ⟨pT, hpT, hmT, hxT, hnfT, hGT, -⟩ := hT1'
  have hGT' := hGT
  obtain ⟨qT, hqT, hordT, hLayT, hFlT, -⟩ := hGT
  rw [hpT] at hqT
  cases hqT
  have hsz : 8 * 0 + 8 ≤ o.size := by
    have := (hLayT.1 o ho).2.2.2.1
    rw [hot] at this
    have h40 : (guestC.ty tAD).minSz = 40 := by decide
    omega
  have hfit := hFlT o ho 0 hsz
  rw [hot, show (guestC.ty tAD) = adTy from rfl] at hfit
  have hs0 : adTy.slot 0 = .ptr tHTl32 := by decide
  rw [hs0] at hfit
  obtain ⟨T1, hT1m, hT1b, hT1t⟩ := hfit
  have hcell : o.cell 0 = AD + BitVec.ofNat 64 0 := by unfold Obj.cell; rw [hob]
  rw [hcell] at hT1b
  rw [← hT1b] at hv'
  subst hv'
  refine Spec.Inv.CostP.pre (P := fun t => t = setVarHOLFinite (nm "t") (.val (.word T1.base)) u) ?_
    (fun t _ ht => ht)
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_ (FunSpec.and (funSpec_get_j (σ := σ) hF.hX)
    (funSpec_get_fits (σ := σ) (th := tHTl32) (by decide))) ?_
  · rintro s _ rfl vs hvs callee
    have hl1 : (setVarHOLFinite (nm "t") (.val (.word T1.base)) u).locals.lookup (nm "t")
        = some (.val (.word T1.base)) := lk_set_self _ _ _
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2
    cases hr2
    rw [Mpt.Leaves.ev_lv' hl1] at ha1
    rw [Mpt.Leaves.ev_lv' ((lk_set_ne _ _ (by decide)).trans hsl)] at ha2
    cases ha1; cases ha2
    exact Htab.findPre_of_G htabHooks_guestR
      (Struct.G_congr (s := u) hH rfl rfl rfl rfl (Struct.trk_G hT1)) hT1m rfl
      (by rw [hT1t]; exact hkOf_of_tab (by decide))
  · rintro s _ rfl vs hvs callee v st ⟨⟨hm, hgl, hd, hbe, hRet⟩, hFit⟩ _ hsh
    have hl1 : (setVarHOLFinite (nm "t") (.val (.word T1.base)) u).locals.lookup (nm "t")
        = some (.val (.word T1.base)) := lk_set_self _ _ _
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2
    cases hr2
    rw [Mpt.Leaves.ev_lv' hl1] at ha1
    rw [Mpt.Leaves.ev_lv' ((lk_set_ne _ _ (by decide)).trans hsl)] at ha2
    cases ha1; cases ha2
    obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 2) (by
      have := (shapeEqHOL_eq_true _ _).mp hsh
      exact (shapeEqHOL_eq_true _ _).mpr this)
    match ws, hws with
    | [a2, b2], _ =>
    have hgs : st.globals = u.globals := AllocImpl.hfm_ext (funext hgl)
    have hGe : G guestC (guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite
        (setVarHOLFinite (nm "t") (.val (.word T1.base)) u) callee) :=
      Struct.G_congr (s := u) hH rfl rfl rfl rfl (Struct.trk_G hT1)
    set u2 := setVarHOLFinite (nm "m") (wv [a2, b2])
      { st with locals := (setVarHOLFinite (nm "t") (.val (.word T1.base)) u).locals } with hu2
    have hT2 : Struct.Trk guestC (guestHooksR (σ := σ)) Γ0 s0 p0 (balPW Γ0 s0 p0) Γ1 u2 :=
      Struct.trk_congr hH hT1 hm hgs hd hbe
    refine Spec.Inv.costP_dec fun u3 _ hu3 v3 hv3 _ => ?_
    rw [ev_cw] at hv3
    cases hv3
    subst hu3
    have hM : ∃ Γ, SwM s0 Γ0 p0 SLOT IDX A B C D T1.base a2 b2 Γ
        (setVarHOLFinite (nm "l") (.val (.word (BitVec.ofNat 64 0))) u2) := by
      refine ⟨Γ1, ?_, ?_, ?_, ?_, ?_, lk_set_self _ _ _, Struct.trk_congr hH hT2 rfl rfl rfl rfl, ?_, ?_, ?_, ?_⟩
      · rw [lk_set_ne _ _ (by decide), hu2, lk_set_ne _ _ (by decide)]
        show (setVarHOLFinite (nm "t") _ u).locals.lookup _ = _
        rw [lk_set_ne _ _ (by decide)]; exact hsl
      · rw [lk_set_ne _ _ (by decide), hu2, lk_set_ne _ _ (by decide)]
        show (setVarHOLFinite (nm "t") _ u).locals.lookup _ = _
        rw [lk_set_ne _ _ (by decide)]; exact hix
      · rw [lk_set_ne _ _ (by decide), hu2, lk_set_ne _ _ (by decide)]
        show (setVarHOLFinite (nm "t") _ u).locals.lookup _ = _
        rw [lk_set_ne _ _ (by decide)]; exact hnv
      · rw [lk_set_ne _ _ (by decide), hu2, lk_set_ne _ _ (by decide)]
        show (setVarHOLFinite (nm "t") _ u).locals.lookup _ = _
        exact lk_set_self _ _ _
      · rw [lk_set_ne _ _ (by decide), hu2]
        exact lk_set_self _ _ _
      · show st.globals.lookup (nm "bal_accounts") = _
        rw [hgs]; exact hb
      · exact hkey
      · exact ⟨T1, hT1m, rfl, hT1t⟩
      · intro ha0
        have hfit := hFit Γ1 hGe T1.base SLOT rfl ⟨T1, hT1m, rfl, hT1t⟩ _ rfl a2 b2 rfl ha0
        have hvk : valK tHTl32 = .ptr tLSTc := by decide
        rw [hvk] at hfit
        exact hfit
    refine Spec.Inv.costP_seq (R := SwC s0 Γ0 p0 IDX A B C D) ?_ ?_ swUp_cost
    · refine Spec.Inv.CostP.pre (P := fun t => ∃ Γ, SwM s0 Γ0 p0 SLOT IDX A B C D T1.base a2 b2 Γ t) ?_
        (fun t _ ht => ht ▸ hM)
      unfold swIte
      exact Spec.Inv.costP_ite ((swNew_costG hord0 hL0').pre fun _ _ h => h.1)
        (Spec.Inv.costP_of_cost (cost_assign _ _ _))
    · exact hoare_conseq (sw_ite hord0 hL0' (SLOT := SLOT) (IDX := IDX) (A := A) (B := B) (C := C) (D := D)
        (TB := T1.base) (a2 := a2) (b2 := b2)) (fun t _ ht => ht ▸ hM) (fun _ _ _ _ h _ => h.2)

abbrev bAswG : Nat := 1 + bEnsureG + bSwRestG

theorem swBody_costG (hG0 : G guestC (guestHooksR (σ := σ)) Γ0 s0) (hp0 : ptrsOf s0 = some p0)
    {T0 : Obj} (hT0 : T0 ∈ Γ0) (hT0t : T0.ty = tHTd20)
    (hbal : gword s0 (nm "bal_accounts") = some T0.base) {ADDR SLOT IDX A B C D : BitVec 64}
    (hBS : BS s0 Γ0 p0 ADDR [(nm "slot", .val (.word SLOT)), (nm "idx", .val (.word IDX)),
      (nm "new_value", wv [A, B, C, D])] (fun Γ => SrcKey Γ SLOT 32 tHTl32) s0) :
    Spec.Inv.CostP σ guestCtx (fun u => u = s0) swBody bAswG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  have hXs : ∀ p ∈ [(nm "slot", ValueHOL.val (.word SLOT)), (nm "idx", .val (.word IDX)),
      (nm "new_value", wv [A, B, C, D])], p.1 ≠ nm "ad" ∧ p.1 ≠ nm "e" := by
    intro p hp
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hp
    rcases hp with rfl | rfl | rfl
    · exact ⟨(by decide : nm "slot" ≠ nm "ad"), (by decide : nm "slot" ≠ nm "e")⟩
    · exact ⟨(by decide : nm "idx" ≠ nm "ad"), (by decide : nm "idx" ≠ nm "e")⟩
    · exact ⟨(by decide : nm "new_value" ≠ nm "ad"), (by decide : nm "new_value" ≠ nm "e")⟩
  unfold swBody bAswG
  refine Band.costP_decCall (ea_calleeG (σ := σ)) ?_
    (FunSpec.and (sumRel_fun (sumSpec_bal_ensure_account (σ := σ)))
      (FunSpec.and (Frames.funSpec_dom _) (funSpec_bal_gw hF.hX (g := nm "bal_accounts") (by simp)
        (f := nm "bal_ensure_account") (by decide_cbv)))) ?_
  · rintro s _ hsEq vs hvs callee
    subst s
    rw [evs_cons (Mpt.Leaves.ev_lv' hBS.1) evs_nil] at hvs
    cases hvs
    exact ⟨Γ0, p0, Struct.G_congr (s := s0) hH rfl rfl rfl rfl hG0, (Frames.ptrsOf_congr rfl).trans hp0,
      ADDR, rfl, T0, hT0, hT0t, hbal⟩
  rintro s _ hsEq vs hvs callee v st ⟨hRel, ⟨hd, hbe⟩, hgw⟩ _ hsh
  subst s
  obtain ⟨w, rfl⟩ := val_of_shape1 hsh
  have hs0 := hBS
  obtain ⟨hla, hXl, -⟩ := hBS
  rw [evs_cons (Mpt.Leaves.ev_lv' hla) evs_nil] at hvs
  cases hvs
  have hz := bs_ea hG0 hp0 hT0 hT0t hbal hXs (KP := fun Γ => SrcKey Γ SLOT 32 tHTl32)
    (fun _ _ h hk => srcKey_ext h hk) hs0 hRel hgw hd hbe
  exact (swRest_costG hG0 hp0).pre (fun t _ ht => ht ▸ hz)

end swG

/-- **`add_storage_write` under `G`**: `bAswG` ticks. -/
theorem asw_calleeG :
    Spec.Inv.CalleeCostP σ guestCtx (nm "add_storage_write")
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ SwPre vs s Γ) bAswG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  intro vs body callee rs hl
  have hl' := hl
  rw [hF.hX] at hl'
  obtain ⟨rfl, -, A', B', C', D', rfl, sa, sb, sc, sd, hA, hB, hC, hD⟩ :=
    Bn.lookupCode_four code_add_storage_write (by decide) hl'
  intro s0 hs ⟨hloc, Γ0, p0, hG0, hp0, ADDR, SLOT, IDX, A, B, C, D, hvs, ⟨T0, hT0, hT0t, hbal⟩, hkey, hkey2⟩
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl, rfl⟩ := hvs
  have hBS : BS s0 Γ0 p0 ADDR [(nm "slot", .val (.word SLOT)), (nm "idx", .val (.word IDX)),
      (nm "new_value", wv [A, B, C, D])] (fun Γ => SrcKey Γ SLOT 32 tHTl32) s0 := by
    refine ⟨by rw [hloc]; exact hA, ?_, Γ0, Struct.trk_refl hG0 hp0, rfl, hkey, hkey2⟩
    intro p hp
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hp
    rcases hp with rfl | rfl | rfl
    · rw [hloc]; exact hB
    · rw [hloc]; exact hC
    · rw [hloc]; exact hD
  exact swBody_costG hG0 hp0 hT0 hT0t hbal hBS s0 hs rfl

#eval ("bAswG", bAswG)

end InitECandidate.Solver.MemSafe.Bal

#print axioms InitECandidate.Solver.MemSafe.Bal.asw_calleeG
