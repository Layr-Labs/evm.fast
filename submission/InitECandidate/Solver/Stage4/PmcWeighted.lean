import InitECandidate.Solver.Stage4.OpStorGas
import InitECandidate.Solver.AuthorizationWork.AuthorizationBothPmc
import InitECandidate.Solver.MemSafe.D0.Wire

/-!
# Stage 4: Gas-Weighted `process_message` / `process_create_message` / `process_message_call`

Replaces `run_frames_condCost_FB` (which paid `max(op_sstore) = 125.35 × 10^15` per gas unit)
with `Stage4.run_frames_condCost_weighted` + `Stage4.op_dispatch_weighted` (which pays
`R_step = DispG.boundR + 1 = 2.115 × 10^15` per gas unit), dropping `bPmc` by **~59×**
(`2.105 × 10^24 → ~3.56 × 10^22`) and `bPmcP` (`M = 30,000,002`) by **~59×** too!
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.Stage4
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Entry2
open AuthorizationBothEntry AuthorizationBothEntry2

variable {σ : Type}

/-! ## 1. Weighted bounds -/

def pmBW (M : Nat) : Nat :=
  AuthorizationBothEntry.pmPrefixB + bRFW M R_step Bab_step

def pcmBW (M : Nat) : Nat :=
  1 + (1 + Dst.bDS) + (1 + CompactEntryCosts.bMA) + (1 + Dst.bIN) + 1 +
    AuthorizationBothEntry2.bK6Fast + pmBW M

def pmcBW (M : Nat) : Nat :=
  (1 + bALLOC) + (1 + bMZ) + (1 + CompactEntryCosts.bDEP) + 2 + pcmBW M

/-! ## 2. `process_message` from weighted `run_frames` -/

private theorem k3_costW (M : Nat) (hM : M ≤ 30000002) :
    Inv.CostP σ guestCtx (AuthorizationBothEntry.P2 M) pmK3
      (0 + (1 + AuthorizationBothEntry.bFS + 0 + (1 + bRFW M R_step Bab_step + 0 + 0))) := by
  have hF := fhypsB_of_stage (σ := σ)
  have hrf : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "run_frames") (sg0 [])
      (PreInvX guestC tEV tCK GP GR M) (bRFW M R_step Bab_step) :=
    run_frames_condCost_weighted hF (by omega)
      (Improvements.DispG.dispatch_costG hM) (op_dispatch_weighted hM) bOpG_le_Bab
  have rfCost : Inv.CostP σ guestCtx (PI M) (callD (nm "run_frames") [])
      (1 + bRFW M R_step Bab_step + 0) :=
    Inv.costP_callD (Pre := fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧
      ptrsOf s = some p ∧ ArgsOK guestC Γ p (sg0 []).params vs ∧
      PreInvX guestC tEV tCK GP GR M vs s Γ) hrf
      (fun s hs hP vs hvs callee => by
        obtain rfl := evs_zero hvs
        obtain ⟨Γ, p, hG, hp, hpre⟩ := pi_entry hP callee
        exact ⟨Γ, p, hG, hp, argsOK_any (by simp [sg0]) rfl, hpre⟩)
  have tailC : Inv.CostP σ guestCtx (PI M)
      (.seq (callD (nm "run_frames") []) (.return (lv (nm "child"))))
      (1 + bRFW M R_step Bab_step + 0 + 0) :=
    Inv.costP_seq (R := fun _ => True) rfCost (fun s _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))
  have fsC : Inv.CostP σ guestCtx (PI M) (callD (nm "frame_start") [])
      (1 + AuthorizationBothEntry.bFS + 0) :=
    Inv.costP_callD (Pre := fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧
      ptrsOf s = some p ∧ ArgsOK guestC Γ p (sg0 [Hooks.gJn]).params vs ∧
      PreInvX guestC tEV tCK GP GR M vs s Γ) (InitECandidate.Solver.MemSafe.D0.fst_cost (M := M) hM)
      (fun s hs hP vs hvs callee => by
        obtain rfl := evs_zero hvs
        obtain ⟨Γ, p, hG, hp, hpre⟩ := pi_entry hP callee
        exact ⟨Γ, p, hG, hp, argsOK_any (by simp [sg0]) rfl, hpre⟩)
  have fsH : Hoare σ guestCtx (PI M) (callD (nm "frame_start") []) (PIQ M) :=
    hoare_PI_callD (fs_spec (FHypsB.preHyps hF) M) (fun u callee v st hP h => pi_fs hP h)
  have K3b := Inv.costP_seq (R := PI M) fsC fsH tailC
  have storeC : Inv.CostP σ guestCtx (AuthorizationBothEntry.P2 M)
      (.store (.op .add [gv (nm "cur_cont"), cw 24]) (lv (nm "snapshot"))) 0 :=
    Inv.costP_of_cost (cost_store _ _)
  have storeH : Hoare σ guestCtx (AuthorizationBothEntry.P2 M)
      (.store (.op .add [gv (nm "cur_cont"), cw 24]) (lv (nm "snapshot"))) (PIQ M) := by
    refine hoare_of_hoareG (hoareG_stG (g := "cur_cont") (k := 24) ?_)
    intro s hs ⟨hP, w, hw⟩ G v hG hv
    rw [ev_lv, hw] at hv
    cases hv
    exact ⟨w, rfl, fun _ _ => pi_ck3 hP hG rfl rfl rfl rfl⟩
  exact Inv.costP_seq (R := PI M) storeC storeH K3b

theorem pm_condCost_weighted {M : Nat} (hM : M ≤ 30000002) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "process_message") (sg1 [])
      (AuthorizationBothEntry.PmPre M) (pmBW M) := by
  have hk2 : Inv.CostP σ guestCtx (PI M) pmK2
      (0 + (1 + 0 + (0 + (1 + AuthorizationBothEntry.bFS + 0 + (1 + bRFW M R_step Bab_step + 0 + 0))))) := by
    refine costP_skip_seq (costP_decCall0 (P' := AuthorizationBothEntry.P2 M) AuthorizationBothEntry.snapCallee
      (fun _ _ _ _ => trivial) snap_spec ?_ (k3_costW M hM))
    intro s callee v st hs hR hsh
    obtain ⟨w, rfl⟩ := val_of_shapeEq_one' hsh
    exact ⟨pi_set (pi_loc (pi_snap hs hR) s.locals st.clock) _ _, w, lk_set_self _ _ _⟩
  obtain ⟨dC, dH⟩ := AuthorizationBothEntry.d0_block (σ := σ) M D0.d0Spec_final
  have iteC := Inv.costP_ite (P := PI M) (c := .cmp .equal (ldW (nm "msg") 128) (cw 0))
    (dC.pre fun _ _ h => h.1) (Inv.costP_of_cost (cost_skip (σ := σ) (X := guestCtx)))
  have iteH : Hoare σ guestCtx (PI M)
      (.ite (.cmp .equal (ldW (nm "msg") 128) (cw 0)) d0Block .skip) (PIQ M) :=
    hoare_ite (hoare_pre dH fun s _ h => h.1) (hoare_skip fun s _ h _ => h.1)
  have hk1 := costP_skip_seq (Inv.costP_seq (R := PI M) iteC iteH hk2)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, -, hlk⟩ := lookupCode_one code_pm hl
  rintro s hs ⟨hloc, Γ, p, hG, hp, hargs, msg, hvs, hfo⟩ hg
  obtain rfl : A = .val (.word msg) := List.head_eq_of_cons_eq hvs
  have hwalk := AuthorizationBothEntry.body_walk M msg EntryFreshCallees.frame_open_cost hk1
  have hbud := AuthorizationBothEntry.body_walk_budget AuthorizationBothEntry.bFO
    AuthorizationBothEntry.bD0 AuthorizationBothEntry.bH AuthorizationBothEntry.bFS
    (bRFW M R_step Bab_step)
  exact (hwalk.mono hbud) s hs ⟨Γ, p, hG, hp, hfo, by rw [hloc]; exact hlk⟩ hg

/-! ## 3. `process_create_message` from weighted `process_message` -/

theorem pcm_condCost_weighted {M : Nat} (hM : M ≤ 30000002) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "process_create_message") (sg1 [])
      (PmPreT M) (pcmBW M) := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, -, hlk⟩ := lookupCode_one code_pcm hl
  rintro s hs ⟨hloc, Γ, p, hG, hp, hargs, msg, hvs, hfo, htg⟩ hg
  obtain rfl : A = .val (.word msg) := List.head_eq_of_cons_eq hvs
  have hpcmK5 : ∀ tgt, Inv.CostP σ guestCtx (J3T M msg tgt) pcmK5
      (1 + pmBW M + AuthorizationBothEntry2.bK6Fast) := by
    intro tgt
    refine Band.costP_decCall (P := J3T M msg tgt) (rn := nm "child") (f := nm "process_message")
      (sh := .one) (args := [lv (nm "msg")]) (k := pcmK6)
      (Pre := fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p (sg1 []).params vs ∧ AuthorizationBothEntry.PmPre M vs s Γ)
      (pm_condCost_weighted hM) ?_ (Entry2.pm_post_closed (M := M) (by omega)) ?_
    · intro s1 _ hP vs1 hvs1 cal1
      obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, -, -⟩, hl1, -⟩ := hP
      rw [evs_cons (ev_lv_eq hl1) evs_nil] at hvs1; cases hvs1
      exact ⟨Γ1, p1, (G_locFree hH s1 _ _).mpr hG1, (ptrsOf_congr rfl).trans hp1,
        argsOK_any (by simp [sg1]) rfl, msg, rfl, hfo1⟩
    · intro s1 _ hP vs1 hvs1 cal1 v1 st1 hR _ _
      obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, htg1, -⟩, hl1, -⟩ := hP
      rw [evs_cons (ev_lv_eq hl1) evs_nil] at hvs1; cases hvs1
      have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite s1 cal1) :=
        (G_locFree hH s1 _ _).mpr hG1
      have hpe : ptrsOf (callEntryStateHOLFinite s1 cal1) = some p1 := (ptrsOf_congr rfl).trans hp1
      obtain ⟨child, rfl, -, ⟨Γ', hG', hob, hk, hb', -, -⟩, -, -, hJ⟩ :=
        hR Γ1 hGe ⟨msg, rfl, hfo1⟩ v1 rfl
      obtain ⟨p', hp', -⟩ := id hG'
      have htg' := tgtB_step hGe hpe htg1 hk hb' hp'
      refine (cost_pcmK6 msg (child := child)).pre fun t _ ht => ?_
      subst ht
      exact ⟨⟨Γ', p', (G_locFree hH st1 _ _).mpr hG', (ptrsOf_congr rfl).trans hp',
        hob, jrNZ_congr rfl hJ, htg'⟩, (lk_set_ne _ _ (by decide)).trans hl1, lk_set_self _ _ _⟩
  have hpcmK2 : ∀ tgt, Inv.CostP σ guestCtx (J3T M msg tgt) pcmK2
      ((1 + Dst.bDS + 0) + ((1 + CompactEntryCosts.bMA + 0) + ((1 + Dst.bIN + 0) +
        (1 + pmBW M + AuthorizationBothEntry2.bK6Fast)))) := by
    intro tgt
    have hk4 := Inv.costP_seq (R := J3T M msg tgt)
      (Inv.costP_callD (Dst.in_cost (σ := σ)) fun s1 _ hP vs1 hvs1 cal1 => by
        obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, -, hb1⟩, -, hl2⟩ := hP
        rw [evs_cons (ev_lv_eq hl2) evs_nil] at hvs1; cases hvs1
        have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite s1 cal1) :=
        (G_locFree hH s1 _ _).mpr hG1
        exact ⟨Γ1, p1, hGe, (ptrsOf_congr rfl).trans hp1, argsOK_sgB hb1,
          reqOK_jrs incCaps_g hGe (jrNZ_congr rfl hfo1.2.2.2.2.1)⟩)
      (j3T_call M msg tgt stSum_inc) (hpcmK5 tgt)
    have hk3 := Inv.costP_seq (R := J3T M msg tgt)
      (Inv.costP_callD (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost CompactEntryCosts.cc_ma)
        (fun _ _ _ _ _ _ => trivial))
      (j3T_call M msg tgt (stSum_mac guestCtx_code tabJL_guestR)) hk4
    exact Inv.costP_seq (R := J3T M msg tgt)
      (Inv.costP_callD (Dst.ds_cost (sg := sgB [Hooks.gJn]) (Pre := fun _ _ _ => True)) fun s1 _ hP vs1 hvs1 cal1 => by
        obtain ⟨⟨Γ1, p1, hG1, hp1, -, -, hb1⟩, -, hl2⟩ := hP
        rw [evs_cons (ev_lv_eq hl2) evs_nil] at hvs1; cases hvs1
        exact ⟨Γ1, p1, (G_locFree hH s1 _ _).mpr hG1, (ptrsOf_congr rfl).trans hp1,
          argsOK_sgB hb1, trivial⟩)
      (j3T_call M msg tgt stSum_ds) hk3
  have hpcmK1 : Inv.CostP σ guestCtx (FLT M msg) pcmK1
      ((1 + Dst.bDS + 0) + ((1 + CompactEntryCosts.bMA + 0) + ((1 + Dst.bIN + 0) +
        (1 + pmBW M + AuthorizationBothEntry2.bK6Fast)))) := by
    refine Inv.costP_dec (P := FLT M msg) (n := nm "target") (sh := .one)
      (e := ldW (nm "msg") 32) (body := pcmK2) fun s1 _ hP v hv _ => ?_
    obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, htg1⟩, hl1⟩ := hP
    have hv' := ev_lLoad_eq (x := "msg") (k := 32) hl1 hv
    subst hv'
    refine (hpcmK2 (fld s1.memory msg 32)).pre fun t _ ht => ?_
    subst ht
    exact ⟨⟨Γ1, p1, (G_locFree hH s1 _ s1.clock).mpr hG1, (ptrsOf_congr rfl).trans hp1,
      hfo1, htg1, hfo1.1.2 p1 hp1 32 (by simp [msgXOffs])⟩,
      by rw [lk_set_ne _ _ (by decide)]; exact hl1, lk_set_self _ _ _⟩
  have hpcmBody : Inv.CostP σ guestCtx (FLT M msg) pcmBody
      (1 + 0 + ((1 + Dst.bDS + 0) + ((1 + CompactEntryCosts.bMA + 0) + ((1 + Dst.bIN + 0) +
        (1 + pmBW M + AuthorizationBothEntry2.bK6Fast))))) :=
    costP_decCall0 (P := FLT M msg) (P' := FLT M msg)
      AuthorizationBothEntry.snapCallee (fun _ _ _ _ => trivial) snap_spec (by
        intro s1 cal1 v1 st1 hs1 hR _
        obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, htg1⟩, hl1⟩ := hs1
        have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite s1 cal1) :=
          (G_locFree hH s1 _ _).mpr hG1
        have hpe : ptrsOf (callEntryStateHOLFinite s1 cal1) = some p1 := (ptrsOf_congr rfl).trans hp1
        obtain ⟨Γ', p', -, hG', hp', hfo', hrun⟩ := fi_rel (M := M) (msg := msg) hR.1 hGe hpe hfo1
          (argsOK_any (by simp [sgSn]) rfl) (by simp [sgSn]) (by simp [sgSn])
          (fun c hc => absurd hc (by simp))
          (fun a h => absurd h.2 (by rintro ⟨c, hc, -⟩; exact absurd hc (by simp)))
        have htg' : Ptx.TgtB Γ' st1.memory msg :=
          tgtB_step hGe hpe htg1 (keepH_of_runT hrun) (bkeep_of_runT hrun) hp'
        exact ⟨⟨Γ', p', (G_locFree hH st1 s1.locals st1.clock).mpr hG', (ptrsOf_congr rfl).trans hp',
          hfo', htg'⟩, by rw [lk_set_ne _ _ (by decide)]; exact hl1⟩) hpcmK1
  refine (Inv.CostP.mono hpcmBody (B' := pcmBW M) (by unfold pcmBW; omega)) s hs
    ⟨⟨Γ, p, hG, hp, hfo, htg⟩, by rw [hloc]; exact hlk⟩ hg

/-! ## 4. `process_message_call` from weighted `process_message` & `process_create_message` -/

theorem pmc_condCost_weighted {M : Nat} (hM : M ≤ 30000002) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "process_message_call") (sg1 [])
      (PmPreC M) (pmcBW M) := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, -, hlk⟩ := lookupCode_one code_pmc hl
  rintro s hs ⟨hloc, Γ, p, hG, hp, hargs, msg, hvs, hfo, htc⟩ hg
  obtain rfl : A = .val (.word msg) := List.head_eq_of_cons_eq hvs
  have hCreate : Inv.CostP σ guestCtx (FLT M msg) pmcCreate
      (1 + CompactEntryCosts.bDEP + (max 0 0 + (1 + pcmBW M + 0))) := by
    refine costP_decCallA (P := FLT M msg) (P' := FLT M msg) (PreC := fun _ _ => True)
      (Inv.calleeCostP_of_calleeCost CompactEntryCosts.cc_dep) (fun _ _ _ _ _ _ => trivial)
      (sumSpecA_relX AuthorizationBothEntry2.stSum_dep) (fun s1 cal1 vs1 v1 st1 hs1 hvs1 hR _ => fl_dep M msg hs1 hvs1 hR) ?_
    refine Inv.costP_seq (R := FLT M msg)
      (Inv.costP_of_cost (cost_ite cost_stores_dep cost_skip))
      (hoare_ite (fun s1 _ _ _ hr => absurd hr (AuthorizationBothEntry2.storesDep_nn s1)) (hoare_skip fun s1 _ h _ => h.1))
      (Inv.costP_call (info := some (some (VarKind.local, nm "frame"), none))
        (f := nm "process_create_message") (args := [lv (nm "msg")]) (Pre := PrePT M)
        (pcm_condCost_weighted hM) (fun s1 _ hP vs1 hvs1 cal1 => prePT_of_flt hP cal1 hvs1)
        (fun _ _ _ _ h => by simp at h))
  have hPm : Inv.CostP σ guestCtx (FLC M msg)
      (.call (some (some (VarKind.local, nm "frame"), none)) (nm "process_message") [lv (nm "msg")])
      (1 + pmBW M + 0) :=
    Inv.costP_call (Pre := AuthorizationBothEntry2.PreP M) (pm_condCost_weighted hM)
      (fun s1 _ hP vs1 hvs1 cal1 => preP_of_flc hP cal1 hvs1)
      (fun _ _ _ _ h => by simp at h)
  have hCall : Inv.CostP σ guestCtx (FLC M msg) pmcCall
      (max (1 + CompactEntryCosts.bDEP + (max 0 0 + (1 + pcmBW M + 0))) (1 + pmBW M + 0)) := by
    unfold pmcCall
    refine Inv.costP_ite (hCreate.pre fun s1 _ h => ?_) (hPm.pre fun s1 _ h => h.1)
    obtain ⟨⟨⟨Γ1, p1, hG1, hp1, hfo1, htc1⟩, hl1⟩, hcond⟩ := h
    exact ⟨⟨Γ1, p1, hG1, hp1, hfo1, htc1 (Ptx.cond24 hl1 hcond)⟩, hl1⟩
  have hFrame : Inv.CostP σ guestCtx (FLC M msg)
      (.dec (nm "frame") .one (cw 0) (.seq pmcCall pmcTail))
      (max (1 + CompactEntryCosts.bDEP + (max 0 0 + (1 + pcmBW M + 0))) (1 + pmBW M + 0) + 1) := by
    refine Inv.costP_dec fun s1 _ hP _ _ _ => ?_
    refine (Inv.costP_seq (R := fun _ => True) hCall (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost cost_tail)).pre fun t _ ht => ?_
    subst ht
    obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, htc1⟩, hl1⟩ := hP
    exact ⟨⟨Γ1, p1, (G_locFree hH s1 _ s1.clock).mpr hG1, (ptrsOf_congr rfl).trans hp1,
      hfo1, htc1⟩, by rw [lk_set_ne _ _ (by decide)]; exact hl1⟩
  have hMz := Inv.costP_seq (R := FLC M msg)
    (Inv.costP_callD (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cc_mz)
      (fun _ _ _ _ _ _ => trivial))
    (hoare_mz M msg) hFrame
  have hBody : Inv.CostP σ guestCtx (FLC M msg) pmcBody
      (0 + (1 + bALLOC + ((1 + bMZ + 0) +
        (max (1 + CompactEntryCosts.bDEP + (max 0 0 + (1 + pcmBW M + 0))) (1 + pmBW M + 0) + 1)))) := by
    unfold pmcBody
    exact costP_skip_seq (costP_decCallA (P := FLC M msg) (P' := fun t => ∃ o, JOC M msg o t)
      (PreC := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cc_alloc)
      (fun _ _ _ _ _ _ => trivial) (sumSpecA_relX AuthorizationBothEntry2.alloc_R)
      (fun s1 cal1 vs1 v1 st1 hs1 hvs1 hR hsh => jo_alloc M msg hs1 hvs1 hR hsh) hMz)
  refine (Inv.CostP.mono hBody ?_) s hs ⟨⟨Γ, p, hG, hp, hfo, htc⟩, by rw [hloc]; exact hlk⟩ hg
  unfold pmcBW pcmBW CompactEntryCosts.bDEP bMZ bALLOC
  omega

theorem pmcBW_regular_le : pmcBW (2 ^ 24 + 2) ≤ 10116038081450744231869 := by decide +kernel
theorem pmcBW_system_le : pmcBW 30000002 ≤ 65100363590911878600352 := by decide +kernel

#eval ("pmcBW (2^24 + 2)", pmcBW (2 ^ 24 + 2))
#eval ("pmcBW 30000002", pmcBW 30000002)

end InitECandidate.Solver.Stage4

#print axioms InitECandidate.Solver.Stage4.pm_condCost_weighted
#print axioms InitECandidate.Solver.Stage4.pcm_condCost_weighted
#print axioms InitECandidate.Solver.Stage4.pmc_condCost_weighted
