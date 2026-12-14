import InitECandidate.Solver.HpAm.EnsT

/-!
# `add_storage_write` under `G` (`HpAm/AswT.lean`)

`add_storage_write(addr, slot, idx, v)` with `G` and `SwPre`:
* `bal_ensure_account(addr)`: `ens_cost_typed` (`bEnsT`);
* `t = ad[0]` is a `tHTl32` table of the typing after the call (`AdS`, the layout of the `tAD` record);
* `htab_get(t, slot)`: `Htab.bGetFast` under `FindPre`;
* on a miss, `lst_new(40, 2)` is `HeapFresh`, so `G` still holds for `htab_set(t, slot, l)`:
  `Htab.bSetFast` under `NewLeafPre`;
* `lst_upsert_idx(l, 40, idx)`: `bUpsert40`.
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.HpAm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe hiding Mem rd InR ModifiesOnly
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.HtabEntries
open InitECandidate.Solver.MemSafe.Bal
open InitECandidate.Solver.Wit.WstAmort
open InitECandidate.Solver.Band6.KeepStCnt
open InitECandidate.Solver.Band6

variable {σ : Type}

def AswPreT (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ SwPre vs s Γ

abbrev bAswT : Nat :=
  1 + bEnsT + (1 + Htab.bGetFast + (max ((1 + 6 + 0) + (1 + Htab.bSetFast + 0)) 0 + (1 + bUpsert40 + 0)))

theorem asw_cost_typed : Inv.CalleeCostP σ guestCtx (nm "add_storage_write") AswPreT bAswT := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := MemSafe.lookupCode_gen code_asw hl
  intro s0 hs0 ⟨hloc, Γ0, p0, hG0, hp0, hpre⟩ hg0
  have hl' := hl
  obtain ⟨-, -, A', B', C', D', rfl, sa, sb, sc, sd, hA, hB, hC, hD⟩ :=
    Bn.lookupCode_four code_add_storage_write (by decide) (by rw [← guestCtx_code]; exact hl')
  obtain ⟨ADDR, SLOT, IDX, A, B, C, D, hvs, ⟨T0, hT0, hT0t, hbal⟩, hkey, hkey2⟩ := hpre
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl, rfl⟩ := hvs
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG0
  rw [hp0] at hq0; cases hq0
  have hla0 : s0.locals.lookup (nm "addr") = some (.val (.word ADDR)) := by rw [hloc]; exact hA
  have hBS : BS s0 Γ0 p0 ADDR [(nm "slot", .val (.word SLOT)), (nm "idx", .val (.word IDX)),
      (nm "new_value", wv [A, B, C, D])] (fun Γ => SrcKey Γ SLOT 32 tHTl32) s0 := by
    refine ⟨hla0, ?_, Γ0, Struct.trk_refl hG0 hp0, rfl, hkey, hkey2⟩
    intro p hp
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hp
    rcases hp with rfl | rfl | rfl
    · rw [hloc]; exact hB
    · rw [hloc]; exact hC
    · rw [hloc]; exact hD
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) aswBody bAswT from H s0 hs0 rfl hg0
  unfold aswBody bAswT
  -- 1. ad = bal_ensure_account(addr)
  refine Band.costP_decCall (ens_cost_typed (σ := σ)) ?_
    (FunSpec.and (sumRel_fun (sumSpec_bal_ensure_account (σ := σ)))
      (FunSpec.and (Frames.funSpec_dom _) (funSpec_bal_gw hF.hX (g := nm "bal_accounts") (by simp)
        (f := nm "bal_ensure_account") (by decide_cbv)))) ?_
  · intro s _ hs vs1 hvs1 cal1
    rcases hs.symm with rfl
    rw [evs_cons (lp_ev_lv hla0) evs_nil] at hvs1
    cases hvs1
    exact ⟨Γ0, p0, Struct.G_congr (s := s0) hH rfl rfl rfl rfl hG0, (Frames.ptrsOf_congr rfl).trans hp0,
      ADDR, rfl, ⟨T0, hT0, hT0t, hbal⟩, hkey⟩
  intro s _ hs vs1 hvs1 cal1 v1 st1 ⟨hRel, ⟨hd, hbe⟩, hgw⟩ _ hsh
  rcases hs.symm with rfl
  obtain ⟨AD, rfl⟩ := val_of_shape1 hsh
  rw [evs_cons (lp_ev_lv hla0) evs_nil] at hvs1
  cases hvs1
  have hz := bs_ea hG0 hp0 hT0 hT0t hbal
    (Xs := [(nm "slot", .val (.word SLOT)), (nm "idx", .val (.word IDX)), (nm "new_value", wv [A, B, C, D])])
    (by
      intro p hp
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hp
      rcases hp with rfl | rfl | rfl
      · exact ⟨(by decide : nm "slot" ≠ nm "ad"), (by decide : nm "slot" ≠ nm "e")⟩
      · exact ⟨(by decide : nm "idx" ≠ nm "ad"), (by decide : nm "idx" ≠ nm "e")⟩
      · exact ⟨(by decide : nm "new_value" ≠ nm "ad"), (by decide : nm "new_value" ≠ nm "e")⟩)
    (KP := fun Γ => SrcKey Γ SLOT 32 tHTl32) (fun _ _ h hk => srcKey_ext h hk) hBS hRel hgw hd hbe
  set u := setVarHOLFinite (nm "ad") (.val (.word AD)) { st1 with locals := s0.locals } with hu
  obtain ⟨hla, hXl, hlad, Γ1, hT1, hb, hkey0, hkeyS, o, ho, hob, hot⟩ := hz
  have hsl : u.locals.lookup (nm "slot") = some (.val (.word SLOT)) := hXl _ (List.mem_cons_self ..)
  -- 2. t = ad[0]: a `tHTl32` table of `Γ1`
  refine Inv.costP_dec fun u' _ hu' v hv _ => ?_
  rcases hu' with rfl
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
  set u2 := setVarHOLFinite (nm "t") (.val (.word T1.base)) u with hu2
  have hG2 : G guestC (guestHooksR (σ := σ)) Γ1 u2 := Struct.G_congr (s := u) hH rfl rfl rfl rfl hGT'
  have hp2 : ptrsOf u2 = some pT := (Frames.ptrsOf_congr rfl).trans hpT
  have htl2 : u2.locals.lookup (nm "t") = some (.val (.word T1.base)) := lk_set_self _ _ _
  have hsl2 : u2.locals.lookup (nm "slot") = some (.val (.word SLOT)) := (lk_set_ne _ _ (by decide)).trans hsl
  have hko : hkOf T1.ty = .tab := by rw [hT1t]; exact hkOf_of_tab (by decide)
  -- 3. m = htab_get(t, slot) (fast)
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_ (funSpec_get_j (σ := σ) guestCtx_code) ?_
  · intro s _ hs vs3 hvs3 cal3
    rcases hs.symm with rfl
    rw [evs_cons (lp_ev_lv htl2) (evs_cons (lp_ev_lv hsl2) evs_nil)] at hvs3
    cases hvs3
    exact Htab.findPre_of_G (htabHooks_guestR (σ := σ))
      (Struct.G_congr (s := u2) hH rfl rfl rfl rfl hG2) hT1m rfl hko
  intro s _ hs vs3 hvs3 cal3 v3 st3 ⟨hm3, hgl3, hd3, hbe3, _⟩ _ _
  rcases hs.symm with rfl
  have hgs3 : st3.globals = u2.globals := AllocImpl.hfm_ext (funext hgl3)
  set u3 := setVarHOLFinite (nm "m") v3 { st3 with locals := u2.locals } with hu3
  have hG3 : G guestC (guestHooksR (σ := σ)) Γ1 u3 := Struct.G_congr (s := u2) hH hm3 hgs3 hd3 hbe3 hG2
  have hp3 : ptrsOf u3 = some pT := (Frames.ptrsOf_congr hgs3).trans hp2
  have htl3 : u3.locals.lookup (nm "t") = some (.val (.word T1.base)) := (lk_set_ne _ _ (by decide)).trans htl2
  have hsl3 : u3.locals.lookup (nm "slot") = some (.val (.word SLOT)) := (lk_set_ne _ _ (by decide)).trans hsl2
  -- 4. l = 0
  refine Inv.costP_dec fun u4 _ hu4 v4 hv4 _ => ?_
  rcases hu4 with rfl
  rw [ev_cw] at hv4; cases hv4
  set u4 := setVarHOLFinite (nm "l") (.val (.word (BitVec.ofNat 64 0))) u3 with hu4
  have hG4 : G guestC (guestHooksR (σ := σ)) Γ1 u4 := Struct.G_congr (s := u3) hH rfl rfl rfl rfl hG3
  have hp4 : ptrsOf u4 = some pT := (Frames.ptrsOf_congr rfl).trans hp3
  have htl4 : u4.locals.lookup (nm "t") = some (.val (.word T1.base)) := (lk_set_ne _ _ (by decide)).trans htl3
  have hsl4 : u4.locals.lookup (nm "slot") = some (.val (.word SLOT)) := (lk_set_ne _ _ (by decide)).trans hsl3
  have hl4 : u4.locals.lookup (nm "l") = some (.val (.word (BitVec.ofNat 64 0))) := lk_set_self _ _ _
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) ?_
  · refine Inv.costP_ite ?_ (Inv.costP_of_cost (cost_assign _ _ _))
    -- miss: l = lst_new(40, 2); htab_set(t, slot, l)
    refine Inv.costP_seq (R := fun t => HeapFresh u4 pT t ∧
        t.locals.lookup (nm "t") = some (.val (.word T1.base)) ∧
        t.locals.lookup (nm "slot") = some (.val (.word SLOT)) ∧
        ∃ w, t.locals.lookup (nm "l") = some (.val (.word w)))
      (Inv.costP_call (Bh := 0) (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cc_lst_new)
        (fun _ _ _ _ _ _ => trivial) (by intro _ _ _ _ h; cases h)) ?_ ?_
    · refine hoare_post (Q := fun r t => r = none ∧ HeapFresh u4 pT t ∧
          t.locals.lookup (nm "t") = some (.val (.word T1.base)) ∧
          t.locals.lookup (nm "slot") = some (.val (.word SLOT)) ∧
          ∃ w, t.locals.lookup (nm "l") = some (.val (.word w)))
        (hoare_callA heapFresh_lst_new fun s _ ⟨hs, _⟩ vs' hvs' cal v' st hSpec _ hval => ?_)
        (fun _ _ _ _ h _ => h.2)
      rcases hs.symm with rfl
      obtain ⟨wl, rfl⟩ := valid_word hl4 hval
      rw [evs_cons (ev_cw _ 40) (evs_cons (ev_cw _ 2) evs_nil)] at hvs'
      cases hvs'
      have hhf := hSpec _ _ rfl pT ((Frames.ptrsOf_congr rfl).trans hp4) hordT _ rfl
      exact ⟨rfl, heapFresh_congr (u' := setKvarHOLFinite .local (nm "l") (.val (.word wl)) { st with locals := u4.locals })
          rfl rfl rfl rfl (heapFresh_trans (heapFresh_refl hp4 hordT) hp4 hhf),
        (lk_set_ne _ _ (by decide)).trans htl4, (lk_set_ne _ _ (by decide)).trans hsl4,
        wl, lk_set_self _ _ _⟩
    refine Inv.costP_callD (Htab.htab_set_cost_fast (σ := σ)) ?_
    intro s _ ⟨hhf, htl, hsl', wl, hll⟩ vs' hvs' cal
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    rw [lp_ev_lv htl] at ha1
    rw [lp_ev_lv hsl'] at ha2
    rw [lp_ev_lv hll] at ha3
    cases ha1; cases ha2; cases ha3
    have hGs : G guestC (guestHooksR (σ := σ)) Γ1 s := heapFresh_G hG4 hp4 hhf
    have hGe : G guestC (guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite s cal) :=
      Struct.G_congr (s := s) hH rfl rfl rfl rfl hGs
    exact Htab.newLeafPre_of_G (htabHooks_guestR (σ := σ)) hGe hT1m rfl hko
  -- 5. e = lst_upsert_idx(l, 40, idx); st e + 8, new_value; return 0
  refine Band.costP_decCall upsert40_callee ?_ (funSpec_true _) ?_
  · intro s _ _ vs' hvs' _
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, h2, -⟩ := evs_cons_inv h1
    rw [ev_cw] at h2; cases h2
    rfl
  · intro _ _ _ _ _ _ _ _ _ _ _
    exact Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_return _))

#eval ("bAswT", bAswT)

end InitECandidate.Solver.HpAm

#print axioms InitECandidate.Solver.HpAm.asw_cost_typed
