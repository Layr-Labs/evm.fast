import InitECandidate.Solver.HpAm.Core
import InitECandidate.Solver.Htab.FastG
import InitECandidate.Solver.Improvements.CompactCostReplay

/-!
# `bal_ensure_account` under `G` (`HpAm/EnsT.lean`)

Both `htab_get(bal_accounts, addr)` and the final `htab_set(bal_accounts, addr, ad)` run on a typed
`tHTd20` table, so they cost `Htab.bGetFast` (509 ticks, `FindPre`) and `Htab.bSetFast`
(`NewLeafPre`) instead of the generic `4.4·10^10` / `1.8·10^11` walk-table prices.
The creation branch is walked with `KeepStCnt.HeapFresh s0 p0` (as in `ea_keep_stCnt`): every
`htab_new`, `lst_new` and store of the new record only touches cells unallocated at entry, so
`G Γ0` still holds right before the `htab_set` and gives `NewLeafPre`.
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

/-- `bal_ensure_account(addr)` under `G` with `EaPre`. -/
def EnsPreT (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ EaPre vs s Γ

theorem cc_alloc : CalleeCost σ guestCtx (nm "alloc") 2 := CompactCostReplay.accepted (by decide_cbv)
theorem cc_htab_new : CalleeCost σ guestCtx (nm "htab_new") 12 := CompactCostReplay.accepted (by decide_cbv)
theorem cc_lst_new : CalleeCost σ guestCtx (nm "lst_new") 6 := CompactCostReplay.accepted (by decide_cbv)

/-- The creation tail (`eaTail`): 2 `htab_new`, 3 `lst_new`, 5 stores, fast `htab_set`. -/
abbrev bEaTailT : Nat :=
  1 + 12 + (0 + ((1 + 12 + 0) + (0 + (1 + 6 + (0 + ((1 + 6 + 0) + (0 + ((1 + 6 + 0) +
    (0 + ((1 + Htab.bSetFast + 0) + 0))))))))))

abbrev bEnsT : Nat := 1 + Htab.bGetFast + (max 0 0 + (1 + 2 + bEaTailT))

theorem eaTail_costT {s0 : State σ} {Γ0 : Gam} {p0 : Ptrs}
    (hG0 : G guestC (guestHooksR (σ := σ)) Γ0 s0) (hp0 : ptrsOf s0 = some p0)
    {T0 : Obj} (hT0 : T0 ∈ Γ0) (hT0t : T0.ty = tHTd20)
    (hbal : gword s0 (nm "bal_accounts") = some T0.base) {ADDR AD : BitVec 64}
    (hnaAD : ∀ c, AD.toNat ≤ c → c < AD.toNat + 40 → ¬ p0.Allocated c)
    (hADhi : AD.toNat + 40 ≤ MemSafe.heapEnd) {u2 : State σ}
    (hhf2 : HeapFresh s0 p0 u2)
    (hla2 : u2.locals.lookup (nm "addr") = some (.val (.word ADDR)))
    (hlad2 : u2.locals.lookup (nm "ad") = some (.val (.word AD))) :
    Inv.CostP σ guestCtx (fun t => t = u2) eaTail bEaTailT := by
  unfold eaTail bEaTailT
  -- 1. decCall t = htab_new(32, 8)
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cc_htab_new) (fun _ _ _ _ _ _ => trivial)
    heapFresh_htab_new fun s _ hs vs' hvs' cal v' st hSpec _ hsh => ?_
  rcases hs with rfl
  obtain ⟨wt1, rfl⟩ := val_of_shape1 hsh
  rw [evs_cons (ev_cw _ 32) (evs_cons (ev_cw _ 8) evs_nil)] at hvs'
  cases hvs'
  obtain ⟨pu, hpu, hordu, _⟩ := id hhf2
  have hhf3 : HeapFresh s0 p0 (setVarHOLFinite (nm "t") (.val (.word wt1)) { st with locals := s.locals }) :=
    heapFresh_congr rfl rfl rfl rfl
      (heapFresh_trans hhf2 hpu (hSpec _ _ rfl (by decide) (by decide) pu
        ((Frames.ptrsOf_congr rfl).trans hpu) hordu _ rfl))
  -- 2. store ad + 0, t
  refine Inv.costP_seq (R := fun t => HeapFresh s0 p0 t ∧
      t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
      t.locals.lookup (nm "ad") = some (.val (.word AD)) ∧
      ∃ w, t.locals.lookup (nm "t") = some (.val (.word w)))
    (Inv.costP_of_cost (cost_store _ _)) ?_ ?_
  · refine hoare_post (hoare_pre (ea_fresh_store hnaAD hADhi 0 (by omega) (nm "t")) fun t _ ht => ?_)
      (fun _ _ _ _ h _ => h.2)
    rcases ht with rfl
    exact ⟨hhf3, (lk_set_ne _ _ (by decide)).trans hla2, (lk_set_ne _ _ (by decide)).trans hlad2,
      wt1, lk_set_self _ _ _⟩
  -- 3. callA t = htab_new(32, 8)
  refine Inv.costP_seq (R := fun t => HeapFresh s0 p0 t ∧
      t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
      t.locals.lookup (nm "ad") = some (.val (.word AD)) ∧
      ∃ w, t.locals.lookup (nm "t") = some (.val (.word w)))
    (Inv.costP_call (Bh := 0) (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cc_htab_new) (fun _ _ _ _ _ _ => trivial)
      (by intro _ _ _ _ h; cases h)) ?_ ?_
  · refine hoare_post (Q := fun r t => r = none ∧ HeapFresh s0 p0 t ∧ t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧ t.locals.lookup (nm "ad") = some (.val (.word AD)) ∧ ∃ w, t.locals.lookup (nm "t") = some (.val (.word w))) (hoare_callA heapFresh_htab_new fun s _ ⟨hhf, hla, hlad, w0, hwt⟩ vs' hvs' cal v' st hSpec _ hval => ?_)
      (fun _ _ _ _ h _ => h.2)
    obtain ⟨wt2, rfl⟩ := valid_word hwt hval
    rw [evs_cons (ev_cw _ 32) (evs_cons (ev_cw _ 8) evs_nil)] at hvs'
    cases hvs'
    obtain ⟨pu, hpu, hordu, _⟩ := id hhf
    have hhf' := heapFresh_congr (u' := setKvarHOLFinite .local (nm "t") (.val (.word wt2)) { st with locals := s.locals })
      rfl rfl rfl rfl (heapFresh_trans hhf hpu (hSpec _ _ rfl (by decide) (by decide) pu
        ((Frames.ptrsOf_congr rfl).trans hpu) hordu _ rfl))
    exact ⟨rfl, hhf', (lk_set_ne _ _ (by decide)).trans hla, (lk_set_ne _ _ (by decide)).trans hlad,
      wt2, lk_set_self _ _ _⟩
  -- 4. store ad + 8, t
  refine Inv.costP_seq (R := fun t => HeapFresh s0 p0 t ∧
      t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
      t.locals.lookup (nm "ad") = some (.val (.word AD)))
    (Inv.costP_of_cost (cost_store _ _)) ?_ ?_
  · exact hoare_post (ea_fresh_store hnaAD hADhi 1 (by omega) (nm "t"))
      (fun _ _ _ _ h _ => ⟨h.2.1, h.2.2.1, h.2.2.2.1⟩)
  -- 5. decCall l = lst_new(40, 4)
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cc_lst_new) (fun _ _ _ _ _ _ => trivial)
    heapFresh_lst_new fun s _ ⟨hhf, hla, hlad⟩ vs' hvs' cal v' st hSpec _ hsh => ?_
  obtain ⟨wl1, rfl⟩ := val_of_shape1 hsh
  rw [evs_cons (ev_cw _ 40) (evs_cons (ev_cw _ 4) evs_nil)] at hvs'
  cases hvs'
  obtain ⟨pu, hpu, hordu, _⟩ := id hhf
  have hhf4 : HeapFresh s0 p0 (setVarHOLFinite (nm "l") (.val (.word wl1)) { st with locals := s.locals }) :=
    heapFresh_congr rfl rfl rfl rfl
      (heapFresh_trans hhf hpu (hSpec _ _ rfl pu ((Frames.ptrsOf_congr rfl).trans hpu) hordu _ rfl))
  -- 6. store ad + 16, l
  refine Inv.costP_seq (R := fun t => HeapFresh s0 p0 t ∧
      t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
      t.locals.lookup (nm "ad") = some (.val (.word AD)) ∧
      ∃ w, t.locals.lookup (nm "l") = some (.val (.word w)))
    (Inv.costP_of_cost (cost_store _ _)) ?_ ?_
  · refine hoare_post (hoare_pre (ea_fresh_store hnaAD hADhi 2 (by omega) (nm "l")) fun t _ ht => ?_)
      (fun _ _ _ _ h _ => h.2)
    rcases ht with rfl
    exact ⟨hhf4, (lk_set_ne _ _ (by decide)).trans hla, (lk_set_ne _ _ (by decide)).trans hlad,
      wl1, lk_set_self _ _ _⟩
  -- 7. callA l = lst_new(16, 4)
  refine Inv.costP_seq (R := fun t => HeapFresh s0 p0 t ∧
      t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
      t.locals.lookup (nm "ad") = some (.val (.word AD)) ∧
      ∃ w, t.locals.lookup (nm "l") = some (.val (.word w)))
    (Inv.costP_call (Bh := 0) (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cc_lst_new) (fun _ _ _ _ _ _ => trivial)
      (by intro _ _ _ _ h; cases h)) ?_ ?_
  · refine hoare_post (Q := fun r t => r = none ∧ HeapFresh s0 p0 t ∧ t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧ t.locals.lookup (nm "ad") = some (.val (.word AD)) ∧ ∃ w, t.locals.lookup (nm "l") = some (.val (.word w))) (hoare_callA heapFresh_lst_new fun s _ ⟨hhf, hla, hlad, w0, hwl⟩ vs' hvs' cal v' st hSpec _ hval => ?_)
      (fun _ _ _ _ h _ => h.2)
    obtain ⟨wl2, rfl⟩ := valid_word hwl hval
    rw [evs_cons (ev_cw _ 16) (evs_cons (ev_cw _ 4) evs_nil)] at hvs'
    cases hvs'
    obtain ⟨pu, hpu, hordu, _⟩ := id hhf
    have hhf' := heapFresh_congr (u' := setKvarHOLFinite .local (nm "l") (.val (.word wl2)) { st with locals := s.locals })
      rfl rfl rfl rfl (heapFresh_trans hhf hpu (hSpec _ _ rfl pu ((Frames.ptrsOf_congr rfl).trans hpu) hordu _ rfl))
    exact ⟨rfl, hhf', (lk_set_ne _ _ (by decide)).trans hla, (lk_set_ne _ _ (by decide)).trans hlad,
      wl2, lk_set_self _ _ _⟩
  -- 8. store ad + 24, l
  refine Inv.costP_seq (R := fun t => HeapFresh s0 p0 t ∧
      t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
      t.locals.lookup (nm "ad") = some (.val (.word AD)) ∧
      ∃ w, t.locals.lookup (nm "l") = some (.val (.word w)))
    (Inv.costP_of_cost (cost_store _ _)) ?_ ?_
  · exact hoare_post (ea_fresh_store hnaAD hADhi 3 (by omega) (nm "l")) (fun _ _ _ _ h _ => h.2)
  -- 9. callA l = lst_new(24, 2)
  refine Inv.costP_seq (R := fun t => HeapFresh s0 p0 t ∧
      t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
      t.locals.lookup (nm "ad") = some (.val (.word AD)) ∧
      ∃ w, t.locals.lookup (nm "l") = some (.val (.word w)))
    (Inv.costP_call (Bh := 0) (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cc_lst_new) (fun _ _ _ _ _ _ => trivial)
      (by intro _ _ _ _ h; cases h)) ?_ ?_
  · refine hoare_post (Q := fun r t => r = none ∧ HeapFresh s0 p0 t ∧ t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧ t.locals.lookup (nm "ad") = some (.val (.word AD)) ∧ ∃ w, t.locals.lookup (nm "l") = some (.val (.word w))) (hoare_callA heapFresh_lst_new fun s _ ⟨hhf, hla, hlad, w0, hwl⟩ vs' hvs' cal v' st hSpec _ hval => ?_)
      (fun _ _ _ _ h _ => h.2)
    obtain ⟨wl3, rfl⟩ := valid_word hwl hval
    rw [evs_cons (ev_cw _ 24) (evs_cons (ev_cw _ 2) evs_nil)] at hvs'
    cases hvs'
    obtain ⟨pu, hpu, hordu, _⟩ := id hhf
    have hhf' := heapFresh_congr (u' := setKvarHOLFinite .local (nm "l") (.val (.word wl3)) { st with locals := s.locals })
      rfl rfl rfl rfl (heapFresh_trans hhf hpu (hSpec _ _ rfl pu ((Frames.ptrsOf_congr rfl).trans hpu) hordu _ rfl))
    exact ⟨rfl, hhf', (lk_set_ne _ _ (by decide)).trans hla, (lk_set_ne _ _ (by decide)).trans hlad,
      wl3, lk_set_self _ _ _⟩
  -- 10. store ad + 32, l
  refine Inv.costP_seq (R := fun t => HeapFresh s0 p0 t ∧
      t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
      t.locals.lookup (nm "ad") = some (.val (.word AD)))
    (Inv.costP_of_cost (cost_store _ _)) ?_ ?_
  · exact hoare_post (ea_fresh_store hnaAD hADhi 4 (by omega) (nm "l"))
      (fun _ _ _ _ h _ => ⟨h.2.1, h.2.2.1, h.2.2.2.1⟩)
  -- 11. htab_set(bal_accounts, addr, ad) (fast, typed); return ad
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  refine Inv.costP_callD (Htab.htab_set_cost_fast (σ := σ)) ?_
  intro s _ ⟨hhf, hla, hlad⟩ vs' hvs' cal
  obtain ⟨pu, hpu, hordu, _, hgl, -, -, -⟩ := id hhf
  have hbal_s : s.globals.lookup (nm "bal_accounts") = some (.val (.word T0.base)) := by
    rw [hgl _ (by decide)]; exact AllocImpl.lookup_of_gword hbal
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  rw [show ev s gBal = some (.val (.word T0.base)) from ev_gv hbal_s] at ha1
  rw [lp_ev_lv hla] at ha2
  rw [lp_ev_lv hlad] at ha3
  cases ha1; cases ha2; cases ha3
  have hGs : G guestC (guestHooksR (σ := σ)) Γ0 s := heapFresh_G hG0 hp0 hhf
  have hGe : G guestC (guestHooksR (σ := σ)) Γ0 (callEntryStateHOLFinite s cal) :=
    Struct.G_congr (s := s) (Rec.foldOK_guestR (σ := σ)).hH rfl rfl rfl rfl hGs
  have hko : hkOf T0.ty = .tab := by rw [hT0t]; exact hkOf_of_tab (by decide)
  exact Htab.newLeafPre_of_G (htabHooks_guestR (σ := σ)) hGe hT0 rfl hko

/-- **`bal_ensure_account` under `G`**: `bEnsT ≈ 2.36·10^7` (was `bBalEnsure = 2.24·10^11`). -/
theorem ens_cost_typed : Inv.CalleeCostP σ guestCtx (nm "bal_ensure_account") EnsPreT bEnsT := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, -, hA⟩ := lookupCode_one code_bal_ensure_account hl
  intro s0 hs0 ⟨hloc, Γ0, p0, hG0, hp0, ADDR, hvs, ⟨T0, hT0, hT0t, hbal⟩, hkey⟩ hg0
  simp only [List.cons.injEq, and_true] at hvs
  subst hvs
  have hla0 : s0.locals.lookup (nm "addr") = some (.val (.word ADDR)) := by rw [hloc]; exact hA
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG0
  rw [hp0] at hq0; cases hq0
  have hbal' : s0.globals.lookup (nm "bal_accounts") = some (.val (.word T0.base)) :=
    AllocImpl.lookup_of_gword hbal
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) eaBody bEnsT from H s0 hs0 rfl hg0
  unfold eaBody bEnsT
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_ (funSpec_get_j (σ := σ) guestCtx_code) ?_
  · intro s _ hs vs1 hvs1 cal1
    rcases hs.symm with rfl
    rw [evs_cons (show ev s0 gBal = some (.val (.word T0.base)) from ev_gv hbal')
      (evs_cons (lp_ev_lv hla0) evs_nil)] at hvs1
    cases hvs1
    have hGe : G guestC (guestHooksR (σ := σ)) Γ0 (callEntryStateHOLFinite s0 cal1) :=
      Struct.G_congr (s := s0) (Rec.foldOK_guestR (σ := σ)).hH rfl rfl rfl rfl hG0
    exact Htab.findPre_of_G (htabHooks_guestR (σ := σ)) hGe hT0 rfl
      (by rw [hT0t]; exact hkOf_of_tab (by decide))
  intro s _ hs vs1 hvs1 cal1 v1 st1 ⟨hm1, hgl1, hd1, hbe1, _⟩ _ _
  rcases hs.symm with rfl
  have hgs1 : st1.globals = s0.globals := AllocImpl.hfm_ext (funext hgl1)
  set u1 := setVarHOLFinite (nm "m") v1 { st1 with locals := s0.locals } with hu1
  refine Inv.costP_seq (R := fun t => t = u1)
    (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)) ?_ ?_
  · exact Spec.hoare_ite (Spec.hoare_return fun t _ _ v' _ h => by cases h) (Spec.hoare_skip fun t _ ⟨ht, _⟩ _ => ht)
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cc_alloc) (fun _ _ _ _ _ _ => trivial)
    ((allocSpec_alloc guestCtx_code).and (Frames.funSpec_dom _)) ?_
  intro u _ hu vs' hvs' cal2 v2 st2 ⟨hAl, hd2, hbe2⟩ _ _
  rcases hu.symm with rfl
  rw [evs_cons (ev_cw _ 40) evs_nil] at hvs'
  cases hvs'
  have hpu1 : ptrsOf u1 = some p0 := (Frames.ptrsOf_congr hgs1).trans hp0
  have hpe1 : ptrsOf (callEntryStateHOLFinite u1 cal2) = some p0 :=
    (Frames.ptrsOf_congr rfl).trans hpu1
  obtain ⟨hm2, hgl2, p1, hp1, hord1, hmo1, hret2⟩ :=
    hAl (by simp [Good]) (BitVec.ofNat 64 40) p0 rfl hpe1 hord0
  obtain ⟨AD, rfl, _, hliveAD, hnaAD⟩ := hret2 _ rfl
  have h40 : (BitVec.ofNat 64 40).toNat = 40 := by decide
  rw [h40] at hliveAD hnaAD
  have hADhi : AD.toNat + 40 ≤ MemSafe.heapEnd := le_trans hliveAD.2 hord1.2.1
  set u2 := setVarHOLFinite (nm "ad") (.val (.word AD)) { st2 with locals := u1.locals } with hu2
  have hhf2 : HeapFresh s0 p0 u2 :=
    ⟨p1, (Frames.ptrsOf_congr rfl).trans hp1, hord1, hmo1,
     fun g hg => (hgl2 g hg).trans (by change st1.globals.lookup g = _; rw [hgs1]),
     hd2.trans hd1, hbe2.trans hbe1,
     fun _ _ => (hm2.trans hm1) ▸ rfl⟩
  have hla2 : u2.locals.lookup (nm "addr") = some (.val (.word ADDR)) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hla0)
  have hlad2 : u2.locals.lookup (nm "ad") = some (.val (.word AD)) := lk_set_self _ _ _
  exact eaTail_costT hG0 hp0 hT0 hT0t hbal hnaAD hADhi hhf2 hla2 hlad2

#eval ("bEnsT", bEnsT)

end InitECandidate.Solver.HpAm

#print axioms InitECandidate.Solver.HpAm.ens_cost_typed
