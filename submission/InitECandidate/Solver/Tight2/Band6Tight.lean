import InitECandidate.Solver.Tight2.Band6ListFast
import InitECandidate.Solver.Tight2.Band6AmGm
import InitECandidate.Solver.Band6.UbCost
import InitECandidate.Solver.Improvements.MergeIncorporate
import InitECandidate.Solver.Stage4.WstAmort
import InitECandidate.Solver.M6.IdxAcctG
import InitECandidate.Solver.M6.GetAcctG2
import InitECandidate.Solver.Copy.MemeqTiny
import InitECandidate.Solver.M6.WarmDelegG
import InitECandidate.Solver.Band6.WgsAmort

/-!
# Cut #6 (Part 2) — Pure-Heap Amortized `update_builder_from_tx` & `incorporate_tx_into_block`
(`Tight2/Band6Tight.lean`)

Combines:
1. **Cut #6C (`Band6ListFast`)**: `asw_cost_tight` (`≈ 14.16M`) & `rsw_cost_tight` (`≈ 6.31M`),
   dropping `bIRTight` from `10.52B` to `14.16M` (**743× drop**!).
2. **Pure-heap `AmortHp` (`HpAmort`)**:
   - `isk_amhp`: `idx_start_storage` pays `bIskH` (`≈ 600` ticks) on hit and **`0` amortized ticks**
     on a normal miss. The 32-byte allocation pays for `gpts_amhp` and `WgsAmort.isSuf_cost_fast`.
   - `ir_amhp`: `ubInnerRest` pays `bIRTight` (`≈ 14.16M` ticks).
   - `ub_amhp`: `update_builder_from_tx` pays `bUBTight ≈ 4.86 × 10^19` amortized ticks per tx
     (ZERO `hPotMax` paid per tx!).
   - `incorp_amhp`: `incorporate_tx_into_block` pays `bIncTight = 1 + bUBTight + (1 + bMerge)`
     amortized ticks per tx, ready to lift all the way out of `process_transaction` and `ebS28`!
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe hiding Mem rd InR ModifiesOnly
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.HtabEntries
open InitECandidate.Solver.MemSafe.Bal
open InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.MemSafe.Stor
open InitECandidate.Solver.Wit.WstAmort (IsNorm)
open InitECandidate.Solver.Band3
open InitECandidate.Solver.Band6
open InitECandidate.Solver.Band6.WgsAmort (IskAmortPre bMc32Fast isSuf_ne_none ne_none_decCall)
open InitECandidate.Solver.HpAm (hpOf hpOf_of bIskH PreGet hpMono_sumSpecA hpMono_csumm tracked_of_isNorm bEnsT ens_cost_typed EnsPreT)

variable {σ : Type}

/-! ## 1. Pure-heap amortized `get_pre_tx_storage` (`gpts_amhp`) & `idx_start_storage` (`isk_amhp`) -/

def bGptsAmN : Nat :=
  1 + M6.WarmDelegG.bStorLookupG + (1 + M6.GetAcctG.bRpsrG + (1 + Stage4.wgsBnFast + 0))

private theorem argsOK_slBs {Γ : Gam} {p : Ptrs} {T : BitVec 64} {v1 v2 : ValueHOL 64}
    (hT : Fits Γ (.ptr tHTbt20) T) :
    ArgsOK guestC Γ p [PT.fits (.ptr tHTbt20), .any, .any] [.val (.word T), v1, v2] := by
  refine ⟨rfl, fun i pt w hpt hw => ?_⟩
  rcases i with _ | _ | _ | i
  · simp only [List.getElem?_cons_zero, Option.some.injEq] at hpt hw
    subst hpt hw; exact ⟨T, rfl, hT⟩
  · simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpt
    subst hpt; trivial
  · simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpt
    subst hpt; trivial
  · simp at hpt

private theorem wgsBnFast_eq : Stage4.wgsBnFast = 1349048731785 := by decide_cbv

private theorem wgsBnFast_le_wgsB : Stage4.wgsBnFast ≤ Band3.wgsB := by
  rw [wgsBnFast_eq]
  unfold Band3.wgsB Band3.wgsSufB Band3.wgsSufTailB
  omega

private theorem bGptsMiss_le_32_hpU :
    1 + bGptsAmN + InitECandidate.Solver.Band6.WgsAmort.bIsSufFast ≤ 32 * hpU_pure := by
  unfold hpU_pure bGptsAmN
  decide +kernel

private theorem gpts_amhp :
    AmortCalleeHp σ guestCtx (nm "get_pre_tx_storage")
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p storWgsSig.params vs ∧ Bal.GsPre vs s Γ)
      bGptsAmN InitECandidate.Solver.Band5.gptsB := by
  have hH := guestHooksR_lawful (σ := σ)
  have hStorAm : AmortCalleeHp σ guestCtx (nm "stor_lookup")
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p Bal.slSg.params vs ∧
        ArgsOK guestC Γ p M6.WarmDelegG.slBsSig.params vs ∧ ReqOK [] s Γ)
      M6.WarmDelegG.bStorLookupG M6.WarmDelegG.bStorLookupG :=
    amhpCallee_of_cost
      (M6.WarmDelegG.stor_lookup_bs_cost_G (σ := σ))
      (fun _ _ h => by
        rcases h with ⟨Γ, p, hG, hp, hargs1, hargs2, hreq⟩
        exact ⟨Γ, p, hG, hp, hargs2, hreq⟩)
      (FunSpec.mono (hpMono_sumSpecA (Bal.sa_of_cs Bal.sl_cs)) fun _ _ _ _ h hpre v hv => by
        rcases hpre with ⟨Γ, p, hG, hp, hargs1, -, hreq⟩
        exact (h ⟨Γ, p, hG, hp, hargs1, hreq⟩ v hv).1)
  have hRpsrAm : AmortCalleeHp σ guestCtx (nm "record_pre_state_read")
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p Bal.rprSig.params vs ∧ Bal.RprPre vs s Γ)
      M6.GetAcctG.bRpsrG M6.GetAcctG.bRpsrG :=
    amhpCallee_of_cost
      (M6.GetAcctG2.rpsr_cost_any (σ := σ))
      (fun _ _ h => by
        rcases h with ⟨Γ, p, hG, hp, hargs, ADDR, hvs, hBs, hkey⟩
        exact ⟨Γ, p, hG, hp, hargs, hBs⟩)
      (FunSpec.mono (hpMono_sumSpecA (Bal.sumSpec_record_pre_state_read_k (σ := σ))) fun _ _ _ _ h hpre v hv => (h hpre v hv).1)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two InitECandidate.Solver.Band5.code_gpts (by decide) hl
  rintro s hs ⟨hloc, ⟨Γ, p, hG, hp, hargs, ADDR, KEY, hvs, hBs, hkey⟩, _⟩ hg
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have main : AmortHp σ guestCtx (Band3.PGt Types.guestC (guestHooksR (σ := σ)) (Band6.AK ADDR))
      InitECandidate.Solver.Band5.gptsBody bGptsAmN InitECandidate.Solver.Band5.gptsB := by
    unfold InitECandidate.Solver.Band5.gptsBody
    refine AmortHp.mono
      (Bn := 1 + M6.WarmDelegG.bStorLookupG + (1 + M6.GetAcctG.bRpsrG + (1 + Stage4.wgsBnFast + 0)))
      (Ba := max (1 + M6.WarmDelegG.bStorLookupG) (1 + M6.WarmDelegG.bStorLookupG + max (1 + M6.GetAcctG.bRpsrG)
        (1 + M6.GetAcctG.bRpsrG + max (1 + Band3.wgsB) (1 + Stage4.wgsBnFast + 0))))
      ?_ (by unfold bGptsAmN; omega)
      (by
        unfold InitECandidate.Solver.Band5.gptsB
        have hs1 : M6.WarmDelegG.bStorLookupG ≤ Band3.bStor := by decide +kernel
        have hr1 : M6.GetAcctG.bRpsrG ≤ Band3.bRpsr := by decide +kernel
        have h1 : Stage4.wgsBnFast ≤ Band3.wgsB := wgsBnFast_le_wgsB
        omega)
    refine amhp_decCall hStorAm
      (fun s0 hs0 ⟨Γ0, p0, hG0, hp0, _⟩ vs0 hvs0 cal0 => by
        obtain ⟨a1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs0
        obtain ⟨a2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
        obtain ⟨a3, r3, rfl, -, hr3⟩ := evs_cons_inv hr2
        rw [evs_nil] at hr3; cases hr3
        obtain ⟨T, rfl, hT⟩ := Band3.ldG_fits hs0 hG0 (g := nm "bs") (t := tBS) (by decide) (k := 4)
          (th := tHTbt20) (off := 32) rfl (by omega) (by decide) rfl h1
        exact ⟨Γ0, p0, (Frames.G_locFree hH s0 _ _).mpr hG0, (Frames.ptrsOf_congr rfl).trans hp0,
          Band3.hargs_any (by simp [Bal.slSg]) rfl hvs0, argsOK_slBs hT, fun _ h => by cases h⟩)
      (FunSpec.and (Bal.sa_of_cs Bal.sl_cs)
        (Bal.funSpec_bal_gw4 (Rec.foldOK_guestR (σ := σ)).hX (f := nm "stor_lookup") (by decide_cbv))) ?_
    intro s0 _ ⟨Γ0, p0, hG0, hp0, hA0⟩ vs0 hvs0 cal0 v0 st0 ⟨hSum0, hgw0⟩ _
    have hGe0 : G guestC (guestHooksR (σ := σ)) Γ0 (callEntryStateHOLFinite s0 cal0) :=
      (Frames.G_locFree hH s0 _ _).mpr hG0
    have hpe0 : ptrsOf (callEntryStateHOLFinite s0 cal0) = some p0 := (Frames.ptrsOf_congr rfl).trans hp0
    obtain ⟨Γ1, q1, p1, hc1, -⟩ := hSum0 (by simp [Good]) (by simp [Abortive]) Γ0 hGe0
      ⟨p0, hpe0, Band3.hargs_any (by simp [Bal.slSg]) rfl hvs0⟩ (fun _ h => by cases h)
    obtain rfl : q1 = p0 := Option.some.inj (hc1.1.symm.trans hpe0)
    have hP1 : Band3.PGt Types.guestC (guestHooksR (σ := σ)) (Band6.AK ADDR)
        (setVarHOLFinite (nm "v") v0 { st0 with locals := s0.locals }) :=
      ⟨Γ1, p1, (Frames.G_locFree hH st0 _ _).mpr hc1.2.2.2.2.2.1, (Frames.ptrsOf_congr rfl).trans hc1.2.1,
        Band6.ak_step hA0 (Band3.stp_of_core_s hH hG0 hc1) hgw0 (lk_set_ne _ _ (by decide))⟩
    refine amhp_guard_return ?_
    refine amhp_seq (R := Band3.PGt Types.guestC (guestHooksR (σ := σ)) (Band6.AK ADDR))
      (amhp_callD hRpsrAm (fun u _ hu vs1 hvs1 cal1 => by
        subst hu
        obtain ⟨Γ1', p1', hG1', hp1', hA1'⟩ := hP1
        rw [evs_cons (lp_ev_lv hA1'.2.2) evs_nil] at hvs1; cases hvs1
        exact ⟨Γ1', p1', (Frames.G_locFree hH _ _ _).mpr hG1', (Frames.ptrsOf_congr rfl).trans hp1',
          argsOK_allAny (by simp [Bal.rprSig]) rfl, ADDR, rfl, hA1'.1, hA1'.2.1⟩))
      (hoare_callD (FunSpec.and (Bal.sumSpec_record_pre_state_read_k (σ := σ))
        (Bal.funSpec_bal_gw4 (Rec.foldOK_guestR (σ := σ)).hX (f := nm "record_pre_state_read") (by decide_cbv)))
        fun u _ hu vs1 hvs1 cal1 v1 st1 ⟨hSum1, hgw1⟩ _ _ => by
          subst hu
          obtain ⟨Γ1', p1', hG1', hp1', hA1'⟩ := hP1
          rw [evs_cons (lp_ev_lv hA1'.2.2) evs_nil] at hvs1; cases hvs1
          obtain ⟨Γ2, q2, p2, hc2, -⟩ := hSum1 (by simp [Good]) (by simp [Abortive]) Γ1'
            ((Frames.G_locFree hH _ _ _).mpr hG1')
            ⟨p1', (Frames.ptrsOf_congr rfl).trans hp1', argsOK_allAny (by simp [Bal.rprSig]) rfl⟩
            ⟨ADDR, rfl, hA1'.1, hA1'.2.1⟩
          obtain rfl : q2 = p1' := Option.some.inj (hc2.1.symm.trans ((Frames.ptrsOf_congr rfl).trans hp1'))
          exact ⟨Γ2, p2, (Frames.G_locFree hH st1 _ _).mpr hc2.2.2.2.2.2.1, (Frames.ptrsOf_congr rfl).trans hc2.2.1,
            Band6.ak_step hA1' (Band3.stp_of_core_s hH hG1' hc2) hgw1 rfl⟩) ?_
    refine amhp_decCall (Stage4.wgs_amhp (σ := σ) (by decide)) ?_ (funSpec_true _) (fun _ _ _ _ _ _ _ _ _ _ => amhp_return)
    rintro u _ ⟨Γ2, p2, hG2, hp2, -⟩ vs2 hvs2 cal2
    exact ⟨Γ2, p2, (Frames.G_locFree hH u _ _).mpr hG2, (Frames.ptrsOf_congr rfl).trans hp2⟩
  exact main s hs ⟨Γ, p, hG, hp, hBs, hkey, by rw [hloc]; exact hA⟩ hg

private theorem stLe_hpMonoClosed :
    Stage4.HpMonoClosed [nm "st_le32", nm "st_le64"] guestCtx.code.lookup := by
  intro f hf _ _ ps b rs hc
  simp only [List.contains_cons, List.contains_nil, Bool.or_false, Bool.or_eq_true, beq_iff_eq] at hf
  rcases hf with rfl | rfl
  · rw [guestCtx_code, MemSafe.Helpers.code_st_le32] at hc; cases hc
    unfold MemSafe.Helpers.stLe32Body MemSafe.Helpers.stSeq MemSafe.Helpers.ret0; decide_cbv
  · rw [guestCtx_code, MemSafe.Helpers.code_st_le64] at hc; cases hc
    unfold MemSafe.Helpers.stLe64Body MemSafe.Helpers.ret0; decide_cbv

private theorem isStLe_hpMono (s : State σ) (hs : InCtx s guestCtx) (hHp : Stage4.HpState s)
    (hg : Good (evaluateHOLFiniteState s Band5.isStLe).1) :
    Stage4.HpState (evaluateHOLFiniteState s Band5.isStLe).2 ∧ hpOf s ≤ hpOf (evaluateHOLFiniteState s Band5.isStLe).2 :=
  Stage4.hpMono_sound stLe_hpMonoClosed s.clock Band5.isStLe s le_rfl hs hHp
    (by unfold Band5.isStLe Band5.gBalIndex; decide_cbv) hg

private theorem isSufTail2_hpMonoB :
    Stage4.hpMonoB Stage4.hpMonoNames
      (.seq Band5.isCpAddr (.seq Band5.isCpKey
        (.seq (callD (nm "htab_set") [Band5.gBalStor, lv (nm "kb"), lv (nm "rec")])
          (.return (lv (nm "v")))))) = true := by
  unfold Band5.isCpAddr Band5.isCpKey Band5.kbAdd Band5.gBalStor; decide_cbv

private theorem isSuf_alloc32 :
    ∀ s : State σ, InCtx s guestCtx → (∃ p : Ptrs, ptrsOf s = some p ∧ p.Ordered) →
      Good (evaluateHOLFiniteState s Band5.isSuf).1 →
      IsNorm (evaluateHOLFiniteState s Band5.isSuf).1 →
      hpOf s + 32 ≤ hpOf (evaluateHOLFiniteState s Band5.isSuf).2 ∧
      hpOf (evaluateHOLFiniteState s Band5.isSuf).2 ≤ MemSafe.heapEnd := by
  intro s hs ⟨p, hp, hord⟩ hg hN
  have hH : Hoare σ guestCtx (fun t => t = s) Band5.isSuf
      (fun r t => IsNorm r → hpOf s + 32 ≤ hpOf t ∧ hpOf t ≤ MemSafe.heapEnd) := by
    unfold Band5.isSuf
    refine hoare_decCallS (allocSpec_alloc guestCtx_code) fun u hu hueq vsa hvsa cala va sta hAs _ _ => ?_
    rcases hueq.symm with rfl
    rw [evs_cons (ev_cw _ 32) evs_nil] at hvsa; cases hvsa
    have hpe : ptrsOf (callEntryStateHOLFinite s cala) = some p := (Frames.ptrsOf_congr rfl).trans hp
    obtain ⟨-, -, p', hp', hord', -, hretA⟩ := hAs (by simp [Good]) _ p rfl hpe hord
    obtain ⟨rec, rfl, -, ⟨hl1, hl2⟩, hna⟩ := hretA va rfl
    have h32 : (BitVec.ofNat 64 32).toNat = 32 := rfl
    rw [h32] at hl2 hna
    have hrec_ge : p.hp ≤ rec.toNat := by
      by_contra hlt
      exact hna rec.toNat le_rfl (by omega) (Or.inl ⟨hl1, by omega⟩)
    have hp32 : p.hp + 32 ≤ p'.hp := by omega
    intro u1 hu1 hu1eq htr hN1
    subst hu1eq
    have hp_u1 : ptrsOf (setVarHOLFinite (nm "rec") (.val (.word rec)) { sta with locals := s.locals }) = some p' :=
      (Frames.ptrsOf_congr rfl).trans hp'
    set u0 := setVarHOLFinite (nm "rec") (.val (.word rec)) { sta with locals := s.locals }
    have hgood1 : Good (evaluateHOLFiniteState u0 (.seq (.store (lv (nm "rec")) (lv (nm "v")))
        (.seq Band5.isStLe (.seq Band5.isCpAddr (.seq Band5.isCpKey
          (.seq (callD (nm "htab_set") [Band5.gBalStor, lv (nm "kb"), lv (nm "rec")]) (.return (lv (nm "v"))))))))).1 := by
      rcases hN1 with h0 | ⟨_, h0⟩ <;> rw [h0] <;> simp [Good]
    -- Step 1: store (does not touch globals)
    rw [evaluateHOLFiniteState_eq_evaluate_def u0 (.seq (.store _ _) _)] at hgood1 hN1 ⊢
    dsimp only at hgood1 hN1 ⊢
    have hst_gl : (evaluateHOLFiniteState u0 (.store (lv (nm "rec")) (lv (nm "v")))).2.globals = u0.globals := by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split; swap; · rfl
      split; swap; · rfl
      split <;> rfl
    cases h1 : evaluateHOLFiniteState u0 (.store (lv (nm "rec")) (lv (nm "v"))) with
    | mk r1 t1 =>
      rw [h1] at hgood1 hN1 hst_gl; dsimp only at hgood1 hN1 hst_gl ⊢
      have hp_t1 : ptrsOf t1 = some p' := (Frames.ptrsOf_congr hst_gl).trans hp_u1
      cases r1 with
      | some rv =>
        have hEq : hpOf { t1 with locals := t1.locals.resVarEq (nm "rec", s.locals.lookup (nm "rec")) } = p'.hp :=
          (Stage4.hpOf_congr_glob (t := t1) rfl).trans (hpOf_of hp_t1)
        rw [hpOf_of hp, hEq]; exact ⟨hp32, hord'.2.1⟩
      | none =>
        -- Step 2: isStLe (preserves ptrsOf)
        have ht1_ctx : InCtx t1 guestCtx := by have := inCtx_eval hu1 (.store (lv (nm "rec")) (lv (nm "v"))); rw [h1] at this; exact this
        rw [evaluateHOLFiniteState_eq_evaluate_def t1 (.seq Band5.isStLe _)] at hgood1 hN1 ⊢
        dsimp only at hgood1 hN1 ⊢
        cases h2 : evaluateHOLFiniteState t1 Band5.isStLe with
        | mk r2 t2 =>
          rw [h2] at hgood1 hN1; dsimp only at hgood1 hN1 ⊢
          cases r2 with
          | some rv =>
            -- `callD` never returns `some (.returned _)` and `st_le64` never throws/returns normally
            have hH_stle : Hoare σ guestCtx (fun t => t = t1) Band5.isStLe (fun r _ => r = none) :=
              hoare_callD (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ => rfl
            have hnone2 := hH_stle t1 ht1_ctx rfl (by rw [h2]; rcases hN1 with h0 | ⟨_, h0⟩ <;> rw [h0] <;> trivial)
            rw [h2] at hnone2; cases hnone2
          | none =>
            have hstle := isStLe_hpMono t1 ht1_ctx (Stage4.hpState_of_ptrs hp_t1 hord'.2.1) (by rw [h2]; simp [Good])
            rw [h2] at hstle; dsimp only at hstle
            -- Step 3: tail2 (hpMono_prog)
            have ht2_ctx : InCtx t2 guestCtx := by have := inCtx_eval ht1_ctx Band5.isStLe; rw [h2] at this; exact this
            set pTail2 : ProgHOL 64 := .seq Band5.isCpAddr (.seq Band5.isCpKey
              (.seq (callD (nm "htab_set") [Band5.gBalStor, lv (nm "kb"), lv (nm "rec")]) (.return (lv (nm "v")))))
            have hmono := Stage4.hpMono_prog isSufTail2_hpMonoB t2 ht2_ctx hstle.1 hgood1
            obtain ⟨pfin, hpfin, hpfin_le⟩ := Stage4.hpState_ptrs hmono.1
            have hEq : hpOf { (evaluateHOLFiniteState t2 pTail2).2 with
                locals := (evaluateHOLFiniteState t2 pTail2).2.locals.resVarEq (nm "rec", s.locals.lookup (nm "rec")) } = pfin.hp :=
              (Stage4.hpOf_congr_glob (t := (evaluateHOLFiniteState t2 pTail2).2) rfl).trans (hpOf_of hpfin)
            have hle2 : p'.hp ≤ pfin.hp := by
              rw [← hpOf_of hp_t1, ← hpOf_of hpfin]; exact le_trans hstle.2 hmono.2
            rw [hpOf_of hp, hEq]; exact ⟨by omega, hpfin_le⟩
  exact hH s hs rfl (tracked_of_isNorm hN) hN

private theorem isSuf_amhp_credit :
    ∀ s : State σ, InCtx s guestCtx → (∃ p : Ptrs, ptrsOf s = some p ∧ p.Ordered) →
      Good (evaluateHOLFiniteState s Band5.isSuf).1 →
      (IsNorm (evaluateHOLFiniteState s Band5.isSuf).1 →
        s.clock + hpPotPure (evaluateHOLFiniteState s Band5.isSuf).2 + (1 + bGptsAmN) ≤
          (evaluateHOLFiniteState s Band5.isSuf).2.clock + hpPotPure s) ∧
      (¬ IsNorm (evaluateHOLFiniteState s Band5.isSuf).1 →
        s.clock ≤ (evaluateHOLFiniteState s Band5.isSuf).2.clock + hpPotPure s + Band5.sufB) := by
  intro s hs hord hg
  have hcOld := Inv.costP_of_cost (X := guestCtx) (P := fun _ => True) InitECandidate.Solver.Band5.cost_suf s hs trivial hg
  have hcNew := Inv.costP_of_cost (X := guestCtx) (P := fun _ => True)
    (InitECandidate.Solver.Band6.WgsAmort.isSuf_cost_fast (σ := σ)) s hs trivial hg
  refine ⟨fun hN => ?_, fun _ => by omega⟩
  obtain ⟨h32, hle⟩ := isSuf_alloc32 s hs hord hg hN
  have hdrop : hpPotPure (evaluateHOLFiniteState s Band5.isSuf).2 + hpU_pure * 32 ≤ hpPotPure s := by
    unfold hpPotPure
    rw [← Nat.mul_add]
    exact Nat.mul_le_mul_left _ (by omega)
  have hcomm : hpU_pure * 32 = 32 * hpU_pure := Nat.mul_comm _ _
  have hle_b := bGptsMiss_le_32_hpU
  omega

private theorem amhp_of_cost_hoare {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (hc : Inv.CostP σ guestCtx P p B)
    (hm : ∀ s0, Hoare σ guestCtx (fun s => s = s0 ∧ P s) p (fun r t => IsNorm r → hpOf s0 ≤ hpOf t)) :
    AmortHp σ guestCtx P p B B :=
  amhp_of_cost hc fun s hs hP _ hN => hm s s hs ⟨rfl, hP⟩ (tracked_of_isNorm hN) hN

private theorem stle_cost_call {P : State σ → Prop} {KB : BitVec 64}
    (_hP : ∀ s, P s → s.locals.lookup (nm "kb") = some (.val (.word KB)) ∧
      ∃ Γ p oK, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        oK ∈ Γ ∧ oK.base = KB ∧ oK.ty = tB64) :
    Inv.CostP σ guestCtx P (callD (nm "st_le64") [lv (nm "kb"), gv (nm "bal_index")]) (1 + 2) := by
  have hStle : CalleeCost σ guestCtx (nm "st_le64") 2 :=
    CompactCostReplay.accepted (f := nm "st_le64") (B := 2) (by decide_cbv)
  exact (Inv.costP_of_cost (cost_call (Bh := 0) hStle (fun _ _ _ _ h => by cases h))).mono (by omega)

private theorem mc_kb_cost_call {P : State σ → Prop} {off n : Nat}
    (hn : n ≤ 32) {src : ExpHOL 64} :
    Inv.CostP σ guestCtx P (callD (nm "memcpy") [.op .add [lv (nm "kb"), cw off], src, cw n])
      (1 + bMc32Fast) := by
  refine (Inv.costP_callD (Copy.Tiny.memcpy_tiny (M := 32) (by decide) guestCtx_code) ?_).mono (by unfold bMc32Fast; omega)
  intro s _ _ vs hvs _
  obtain ⟨a1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  rw [ev_cw] at ha3; cases ha3
  refine ⟨BitVec.ofNat 64 n, rfl, ?_⟩
  rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; exact hn

theorem isk_amhp :
    AmortCalleeHp σ guestCtx (nm "idx_start_storage") IskAmortPre bIskH InitECandidate.Solver.Band5.isB := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  have hgs : CSumm σ guestCtx guestC (guestHooksR (σ := σ)) (nm "ws_get_storage")
      MemSafe.Stor.storWgsSig MemSafe.Stor.storWstCaps :=
    MemSafe.Dn.csumm_wgs_Fin (MemSafe.Dn.staged_of_tv MemSafe.Dn.vty_tVAL MemSafe.Dn.nval_tVAL)
      MemSafe.Dn.cfg_hWSz MemSafe.Dn.cfg_hWS4
  have hGetAm : AmortCalleeHp σ guestCtx (nm "htab_get") (fun vs s => PreGet vs s ∧ Htab.FindPre vs s)
      Htab.bGetFast Htab.bGetFast :=
    amhpCallee_of_cost (Htab.htab_get_cost_fast (σ := σ)) (fun _ _ h => h.2)
      (FunSpec.mono (MemSafe.summ_funSpec InitECandidate.Solver.Band5.cs_get) fun vs s r t hS ⟨⟨Γ, p, hG, hp, hargs⟩, _⟩ v hv => by
        subst hv
        obtain ⟨Γ', q, p', hc, -⟩ := hS (by simp [Good]) (by simp [Abortive]) Γ hG ⟨p, hp, hargs⟩ (fun c hc => by cases hc)
        rw [hpOf_of hc.1, hpOf_of hc.2.1]; exact hc.2.2.1.1)
  intro vs body callee rs hlk
  rw [guestCtx_code] at hlk
  obtain ⟨rfl, -, A, K, rfl, -, -, hA, hK⟩ := lookupCode_two InitECandidate.Solver.Band5.code_is (by decide) hlk
  intro s0 hs0 ⟨hloc, ⟨Γ0, p0, hG0, hp0, ADDR, KEY, hvs, hBs0, hkey0, ⟨KB, hKBg0, oK0, hoK0, hKb0, hKt0⟩,
    ⟨IS, hISg0, oI0, hoI0, hIb0, hIt0⟩⟩, _⟩ hg0
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have ha0 : s0.locals.lookup (nm "addr") = some (.val (.word ADDR)) := by rw [hloc]; exact hA
  have hk0 : s0.locals.lookup (nm "key") = some (.val (.word KEY)) := by rw [hloc]; exact hK
  let Inv : State σ → Prop := fun s =>
    s.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
    s.locals.lookup (nm "key") = some (.val (.word KEY)) ∧
    s.locals.lookup (nm "kb") = some (.val (.word KB)) ∧
    gword s (nm "bal_key_buf") = some KB ∧
    ∃ Γ p oK oI, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
      Bal.BsNN s Γ ∧ Bal.SrcKey Γ ADDR 20 tHTb20 ∧
      oK ∈ Γ ∧ oK.base = KB ∧ oK.ty = tB64 ∧
      oI ∈ Γ ∧ gword s (nm "bal_idx_stor") = some oI.base ∧ oI.ty = tHTh60
  have hStepInv : ∀ {f : MlS} {sg : Sig} {args : List (ExpHOL 64)}
      (hcs : CSumm σ guestCtx guestC (guestHooksR (σ := σ)) f sg [])
      (hf_bal : (Bal.balFns.map Prod.fst).contains f = true)
      (harg : ∀ s Γ p oK, s.locals.lookup (nm "kb") = some (.val (.word KB)) →
        G guestC (guestHooksR (σ := σ)) Γ s → ptrsOf s = some p →
        oK ∈ Γ → oK.base = KB → oK.ty = tB64 →
        ∀ vs, evs s args = some vs → ArgsOK guestC Γ p sg.params vs),
      Hoare σ guestCtx Inv (callD f args) (fun r t => r = none → Inv t) := by
    intro f sg args hcs hf_bal harg
    refine hoare_callD ((MemSafe.summ_funSpec hcs).and (Bal.funSpec_bal_gw4 hF.hX hf_bal))
      fun s _ ⟨ha, hk, hkb, hKg, Γ, p, oK, oI, hG, hp, hBs, hkey, hoK, hKb, hKt, hoI, hIg, hIt⟩
        vs' hvs' cal' v' st' ⟨hSum, hgw⟩ _ _ => ?_
    have hGe : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s cal') :=
      Struct.G_congr (s := s) hH rfl rfl rfl rfl hG
    have hpe : ptrsOf (callEntryStateHOLFinite s cal') = some p := (Frames.ptrsOf_congr rfl).trans hp
    obtain ⟨Γ', q', p', hc, -⟩ := hSum (by simp [Good]) (by simp [Abortive]) Γ hGe
      ⟨p, hpe, harg s Γ p oK hkb hG hp hoK hKb hKt vs' hvs'⟩ (fun c hc => by cases hc)
    obtain ⟨oK', hoK', hKb', hKt', -⟩ := hc.2.2.2.1 oK hoK
    obtain ⟨oI', hoI', hIb', hIt', -⟩ := hc.2.2.2.1 oI hoI
    refine ⟨ha, hk, hkb, ?_, Γ', p', oK', oI', Struct.G_congr (s := st') hH rfl rfl rfl rfl hc.2.2.2.2.2.1,
      (Frames.ptrsOf_congr rfl).trans hc.2.1, Band6.bsNN_step hBs hc.2.2.2.1 hgw,
      Bal.srcKey_ext hc.2.2.2.1 hkey, hoK', hKb'.trans hKb, hKt'.trans hKt, hoI', ?_, hIt'.trans hIt⟩
    · unfold gword at hKg ⊢; rw [hgw (nm "bal_key_buf") (by decide)]; exact hKg
    · unfold gword at hIg ⊢; rw [hgw (nm "bal_idx_stor") (by decide), hIb']; exact hIg
  have hP_kb : ∀ s, Inv s → s.locals.lookup (nm "kb") = some (.val (.word KB)) ∧
      ∃ Γ p oK, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        oK ∈ Γ ∧ oK.base = KB ∧ oK.ty = tB64 :=
    fun s ⟨_, _, hkb, _, Γ, p, oK, _, hG, hp, _, _, hoK, hKb, hKt, _⟩ => ⟨hkb, Γ, p, oK, hG, hp, hoK, hKb, hKt⟩
  have hHpStep : ∀ {f : MlS} {sg : Sig} {args : List (ExpHOL 64)}
      (hcs : CSumm σ guestCtx guestC (guestHooksR (σ := σ)) f sg [])
      (harg : ∀ s Γ p oK, s.locals.lookup (nm "kb") = some (.val (.word KB)) →
        G guestC (guestHooksR (σ := σ)) Γ s → ptrsOf s = some p →
        oK ∈ Γ → oK.base = KB → oK.ty = tB64 →
        ∀ vs, evs s args = some vs → ArgsOK guestC Γ p sg.params vs) (s0 : State σ),
      Hoare σ guestCtx (fun s => s = s0 ∧ Inv s) (callD f args) (fun r t => IsNorm r → hpOf s0 ≤ hpOf t) := by
    intro f sg args hcs harg s0
    refine hoare_callD (MemSafe.summ_funSpec hcs)
      fun s _ ⟨hs0, ha, hk, hkb, hKg, Γ, p, oK, oI, hG, hp, hBs, hkey, hoK, hKb, hKt, hoI, hIg, hIt⟩
        vs' hvs' cal' v' st' hSum _ _ => ?_
    subst hs0
    have hGe : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s cal') :=
      Struct.G_congr (s := s) hH rfl rfl rfl rfl hG
    have hpe : ptrsOf (callEntryStateHOLFinite s cal') = some p := (Frames.ptrsOf_congr rfl).trans hp
    obtain ⟨Γ', q', p', hc, -⟩ := hSum (by simp [Good]) (by simp [Abortive]) Γ hGe
      ⟨p, hpe, harg s Γ p oK hkb hG hp hoK hKb hKt vs' hvs'⟩ (fun c hc => by cases hc)
    have hqp : q' = p := Option.some.inj (hc.1.symm.trans hpe)
    subst hqp
    rw [hpOf_of hp, show hpOf { st' with locals := s.locals } = hpOf st' from rfl, hpOf_of hc.2.1]
    exact hc.2.2.1.1
  have main : AmortHp σ guestCtx (fun s => s = s0) InitECandidate.Solver.Band5.isBody bIskH
      InitECandidate.Solver.Band5.isB := by
    unfold InitECandidate.Solver.Band5.isBody
    refine AmortHp.mono
      (Bn := (1 + 2) + ((1 + bMc32Fast) + ((1 + bMc32Fast) + (1 + Htab.bGetFast + 0))))
      (Ba := max (1 + 2) ((1 + 2) + max (1 + bMc32Fast) ((1 + bMc32Fast) + max (1 + bMc32Fast)
        ((1 + bMc32Fast) + max (1 + Htab.bGetFast)
          (1 + Htab.bGetFast + (1 + InitECandidate.Solver.Band5.gptsB + InitECandidate.Solver.Band5.sufB)))))) ?_
      (by unfold bIskH; omega)
      (by
        unfold InitECandidate.Solver.Band5.isB bMc32Fast InitECandidate.Solver.Band5.bMc InitECandidate.Solver.Band5.bGet
        have h1 : Htab.bGetFast ≤ 1000 := by decide
        have h2 : Copy.Tiny.tinyCopy 32 ≤ 1000 := by decide
        omega)
    refine amhp_dec fun s _ hs v hv _ => ?_
    rcases hs.symm with rfl
    have hkb_ev : ev s0 (.var .global (nm "bal_key_buf")) = some (.val (.word KB)) :=
      ev_gv (AllocImpl.lookup_of_gword hKBg0)
    rw [hkb_ev] at hv; cases hv
    refine AmortHp.pre (P := Inv) ?_ (fun u _ hu => by
      rcases hu.symm with rfl
      exact ⟨(lk_set_ne _ _ (by decide)).trans ha0, (lk_set_ne _ _ (by decide)).trans hk0,
        lk_set_self _ _ _, hKBg0, Γ0, p0, oK0, oI0, Struct.G_congr (s := s0) hH rfl rfl rfl rfl hG0,
        (Frames.ptrsOf_congr rfl).trans hp0, hBs0, hkey0, hoK0, hKb0, hKt0,
        hoI0, by rw [hIb0]; exact hISg0, hIt0⟩)
    -- Step 1: `st_le64(kb, bal_index)`
    refine amhp_seq (R := Inv) (amhp_of_cost_hoare (stle_cost_call hP_kb)
      (hHpStep InitECandidate.Solver.Band5.cs_stle fun s Γ p oK hkb hG hp hoK hKb hKt vs' hvs' =>
        InitECandidate.Solver.Band5.argsOK_st (InitECandidate.Solver.Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩) hkb hvs'))
      (hStepInv InitECandidate.Solver.Band5.cs_stle (by decide_cbv) fun s Γ p oK hkb hG hp hoK hKb hKt vs' hvs' =>
        InitECandidate.Solver.Band5.argsOK_st (InitECandidate.Solver.Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩) hkb hvs') ?_
    -- Step 2: `memcpy(kb + 8, addr, 20)`
    refine amhp_seq (R := Inv) (amhp_of_cost_hoare (mc_kb_cost_call (off := 8) (n := 20) (by omega))
      (hHpStep InitECandidate.Solver.Band5.cs_mc fun s Γ p oK hkb hG hp hoK hKb hKt vs' hvs' =>
        InitECandidate.Solver.Band5.argsOK_mc (InitECandidate.Solver.Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)
          (InitECandidate.Solver.Band5.buf64_noOvf hG hp (InitECandidate.Solver.Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)) (by omega) hkb hvs'))
      (hStepInv InitECandidate.Solver.Band5.cs_mc (by decide_cbv) fun s Γ p oK hkb hG hp hoK hKb hKt vs' hvs' =>
        InitECandidate.Solver.Band5.argsOK_mc (InitECandidate.Solver.Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)
          (InitECandidate.Solver.Band5.buf64_noOvf hG hp (InitECandidate.Solver.Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)) (by omega) hkb hvs') ?_
    -- Step 3: `memcpy(kb + 28, key, 32)`
    refine amhp_seq (R := Inv) (amhp_of_cost_hoare (mc_kb_cost_call (off := 28) (n := 32) (by omega))
      (hHpStep InitECandidate.Solver.Band5.cs_mc fun s Γ p oK hkb hG hp hoK hKb hKt vs' hvs' =>
        InitECandidate.Solver.Band5.argsOK_mc (InitECandidate.Solver.Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)
          (InitECandidate.Solver.Band5.buf64_noOvf hG hp (InitECandidate.Solver.Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)) (by omega) hkb hvs'))
      (hStepInv InitECandidate.Solver.Band5.cs_mc (by decide_cbv) fun s Γ p oK hkb hG hp hoK hKb hKt vs' hvs' =>
        InitECandidate.Solver.Band5.argsOK_mc (InitECandidate.Solver.Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)
          (InitECandidate.Solver.Band5.buf64_noOvf hG hp (InitECandidate.Solver.Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)) (by omega) hkb hvs') ?_
    -- Step 4: `m := htab_get(bal_idx_stor, kb)`
    refine amhp_decCall hGetAm (fun s _ ⟨_, _, hkb, _, Γ, p, _, oI, hG, hp, _, _, _, _, _, hoI, hIg, hIt⟩ vs hvs cal => by
        have hGe : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s cal) :=
          Struct.G_congr (s := s) hH rfl rfl rfl rfl hG
        refine ⟨⟨Γ, p, hGe, (Frames.ptrsOf_congr rfl).trans hp, Band3.hargs_any (by simp) rfl hvs⟩, ?_⟩
        unfold InitECandidate.Solver.Band5.gBalStor at hvs
        have hge' : ev s (.var .global (nm "bal_idx_stor")) = some (.val (.word oI.base)) := by
          rw [Spec.ev_gv]; exact AllocImpl.lookup_of_gword hIg
        rw [evs_cons hge' (evs_cons (lp_ev_lv hkb) evs_nil)] at hvs; cases hvs
        exact Htab.findPre_of_G (htabHooks_guestR (σ := σ)) hGe hoI rfl (by rw [hIt]; decide))
      ((MemSafe.summ_funSpec InitECandidate.Solver.Band5.cs_get).and (Bal.funSpec_bal_gw4 hF.hX (f := nm "htab_get") (by decide_cbv))) ?_
    intro s _ ⟨ha, hk, hkb, hKg, Γ, p, oK, oI, hG, hp, hBs, hkey, hoK, hKb, hKt, hoI, hIg, hIt⟩
      vs1 hvs1 cal1 v1 st1 ⟨hSum1, hgw1⟩ _
    have hGe1 : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s cal1) :=
      Struct.G_congr (s := s) hH rfl rfl rfl rfl hG
    have hpe1 : ptrsOf (callEntryStateHOLFinite s cal1) = some p := (Frames.ptrsOf_congr rfl).trans hp
    obtain ⟨Γ1, q1, p1, hc1, -⟩ := hSum1 (by simp [Good]) (by simp [Abortive]) Γ hGe1
      ⟨p, hpe1, Band3.hargs_any (by simp) rfl hvs1⟩ (fun c hc => by cases hc)
    obtain ⟨oK1, hoK1, hKb1, hKt1, -⟩ := hc1.2.2.2.1 oK hoK
    obtain ⟨oI1, hoI1, hIb1, hIt1, -⟩ := hc1.2.2.2.1 oI hoI
    set u1 := setVarHOLFinite (nm "m") v1 { st1 with locals := s.locals } with hu1
    have hInv1 : Inv u1 := by
      refine ⟨(lk_set_ne _ _ (by decide)).trans ha, (lk_set_ne _ _ (by decide)).trans hk,
        (lk_set_ne _ _ (by decide)).trans hkb, ?_, Γ1, p1, oK1, oI1,
        Struct.G_congr (s := st1) hH rfl rfl rfl rfl hc1.2.2.2.2.2.1,
        (Frames.ptrsOf_congr rfl).trans hc1.2.1, Band6.bsNN_step hBs hc1.2.2.2.1 hgw1,
        Bal.srcKey_ext hc1.2.2.2.1 hkey, hoK1, hKb1.trans hKb, hKt1.trans hKt, hoI1, ?_, hIt1.trans hIt⟩
      · unfold gword at hKg ⊢
        change (match st1.globals.lookup (nm "bal_key_buf") with | some (.val (.word w)) => some w | _ => none) = _
        rw [hgw1 _ (by decide)]; exact hKg
      · unfold gword at hIg ⊢
        change (match st1.globals.lookup (nm "bal_idx_stor") with | some (.val (.word w)) => some w | _ => none) = _
        rw [hgw1 _ (by decide), hIb1]; exact hIg
    -- Step 5: guard `if m.0 != 0 { return lds(m.1) }`
    refine amhp_guard_return ?_
    -- Step 6: miss path `v := get_pre_tx_storage(addr, key); isSuf`
    -- On normal return the 32-byte allocation pays for both the lookup and the suffix.
    intro u hu hu_eq hg
    rcases hu_eq.symm with rfl
    obtain ⟨ha1, hk1, _, _, Γ1', p1', _, _, hG1', hp1', hBs1', hkey1', _⟩ := hInv1
    have hGptsSum := Bal.sumSpec_get_pre_tx_storage_k hgs
    revert hg
    rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.decCall (nm "v") Band3.sh4 (nm "get_pre_tx_storage") [lv (nm "addr"), lv (nm "key")] Band5.isSuf)]
    dsimp only
    have hevs2 : evs u1 [lv (nm "addr"), lv (nm "key")] = some [.val (.word ADDR), .val (.word KEY)] :=
      evs_cons (lp_ev_lv ha1) (evs_cons (lp_ev_lv hk1) evs_nil)
    change (match @evalListHOLFinite 64 σ _ u1 (fun a => Classical.propDecidable (u1.memaddrs a))
        [lv (nm "addr"), lv (nm "key")] with | _ => _) → _
    rw [show @evalListHOLFinite 64 σ _ u1 (fun a => Classical.propDecidable (u1.memaddrs a))
        [lv (nm "addr"), lv (nm "key")] = some [.val (.word ADDR), .val (.word KEY)] from hevs2]
    dsimp only
    split
    · intro hg; exact absurd rfl hg.2
    · rename_i body2 callee2 rs2 hlk2
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk2
        have hlk2X : lookupCodeHOLFinite guestCtx.code.lookup (nm "get_pre_tx_storage")
            [.val (.word ADDR), .val (.word KEY)] = some (body2, callee2, rs2) := by
          rw [← hu.1]; exact hlk2
        have hent_ctx : InCtx (callEntryStateHOLFinite u1 callee2) guestCtx := hu
        have hpe2 : ptrsOf (callEntryStateHOLFinite u1 callee2) = some p1' := (Frames.ptrsOf_congr rfl).trans hp1'
        have hpre2 : (∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite u1 callee2) ∧
            ptrsOf (callEntryStateHOLFinite u1 callee2) = some p ∧
            ArgsOK guestC Γ p storWgsSig.params [.val (.word ADDR), .val (.word KEY)] ∧
            Bal.GsPre [.val (.word ADDR), .val (.word KEY)] (callEntryStateHOLFinite u1 callee2) Γ) :=
          ⟨Γ1', p1', Struct.G_congr (s := u1) hH rfl rfl rfl rfl hG1', hpe2,
            argsOK_allAny (by simp [storWgsSig]) rfl, ADDR, KEY, rfl, hBs1', hkey1'⟩
        have hgpts_c := gpts_amhp [.val (.word ADDR), .val (.word KEY)] body2 callee2 rs2 hlk2X
          (callEntryStateHOLFinite u1 callee2) hent_ctx
        have hclk_eq : (callEntryStateHOLFinite u1 callee2).clock + 1 = u1.clock := by
          simp [callEntryStateHOLFinite, decClockHOLFinite]; omega
        have hpot_eq : hpPotPure (callEntryStateHOLFinite u1 callee2) = hpPotPure u1 := rfl
        cases hev2 : evaluateHOLFiniteState (callEntryStateHOLFinite u1 callee2) body2 with
        | mk r2 st2 =>
          dsimp only
          cases r2 with
          | none => intro hg; exact absurd rfl hg.2
          | some rv2 =>
            cases rv2 with
            | returned v2 =>
              dsimp only
              split
              · rename_i hsh2
                intro hg_suf
                have hg2_ok : Good (evaluateHOLFiniteState (callEntryStateHOLFinite u1 callee2) body2).1 := by
                  rw [hev2]; simp [Good]
                have hne2 : (evaluateHOLFiniteState (callEntryStateHOLFinite u1 callee2) body2).1 ≠ none := by
                  rw [hev2]; simp
                have hgpts1 := (hgpts_c ⟨rfl, hpre2, hne2⟩ hg2_ok).1 (by rw [hev2]; exact Or.inr ⟨v2, rfl⟩)
                rw [hev2] at hgpts1; dsimp only at hgpts1
                have hS2 := hGptsSum _ body2 callee2 rs2 hlk2X (callEntryStateHOLFinite u1 callee2) hent_ctx rfl
                  (.returned v2) (by rw [hev2]) (by simp [Good]) (by simp [Abortive])
                  Γ1' (Struct.G_congr (s := u1) hH rfl rfl rfl rfl hG1')
                  ⟨p1', hpe2, argsOK_allAny (by simp [storWgsSig]) rfl⟩ ⟨ADDR, KEY, rfl, hBs1', hkey1'⟩
                rw [hev2] at hS2; dsimp only at hS2
                obtain ⟨Γ2, q2, p2, hc2, -⟩ := hS2
                have hord2 : p2.Ordered := by
                  obtain ⟨q2', hq2', hord2', -⟩ := id hc2.2.2.2.2.2.1
                  rw [hc2.2.1] at hq2'; cases hq2'; exact hord2'
                set u2 := setVarHOLFinite (nm "v") v2 { st2 with locals := u1.locals }
                have hu2_ctx : InCtx u2 guestCtx := by
                  have := inCtx_eval hent_ctx body2; rw [hev2] at this; exact this
                have hp_u2 : ptrsOf u2 = some p2 := (Frames.ptrsOf_congr rfl).trans hc2.2.1
                have hpot_u2 : hpPotPure u2 = hpPotPure st2 := rfl
                have hclk_u2 : u2.clock = st2.clock := rfl
                have hsuf_c := isSuf_amhp_credit u2 hu2_ctx ⟨p2, hp_u2, hord2⟩ hg_suf
                refine ⟨fun hN => ?_, fun hA => ?_⟩
                · have h1 := hsuf_c.1 hN
                  have hpot_fin : hpPotPure { (evaluateHOLFiniteState u2 Band5.isSuf).2 with
                      locals := (evaluateHOLFiniteState u2 Band5.isSuf).2.locals.resVarEq (nm "v", u1.locals.lookup (nm "v")) } =
                      hpPotPure (evaluateHOLFiniteState u2 Band5.isSuf).2 := by
                    unfold hpPotPure
                    exact congrArg (fun x => hpU_pure * (MemSafe.heapEnd - x))
                      (Stage4.hpOf_congr_glob (t := (evaluateHOLFiniteState u2 Band5.isSuf).2) rfl)
                  rw [hpot_fin]; dsimp only
                  rw [hpot_eq] at hgpts1; rw [hclk_u2, hpot_u2] at h1
                  exact (show ∀ {c0 c0' c2 c3 p0 p2 p3 B1 : Nat}, c0' + 1 = c0 → c0' + p2 ≤ c2 + p0 + B1 →
                    c2 + p3 + (1 + B1) ≤ c3 + p2 + 0 → c0 + p3 ≤ c3 + p0 + 0 from fun _ _ _ => by omega) hclk_eq hgpts1 h1
                · have h1 := hsuf_c.2 hA
                  have hle_gpts : bGptsAmN ≤ Band5.gptsB := by
                    unfold bGptsAmN Band5.gptsB
                    have hs1 : M6.WarmDelegG.bStorLookupG ≤ Band3.bStor := by decide +kernel
                    have hr1 : M6.GetAcctG.bRpsrG ≤ Band3.bRpsr := by decide +kernel
                    have := wgsBnFast_le_wgsB
                    omega
                  dsimp only
                  rw [hpot_eq] at hgpts1; rw [hclk_u2, hpot_u2] at h1
                  exact (show ∀ {c0 c0' c2 c3 p0 p2 B1 B2 B3 : Nat}, c0' + 1 = c0 → c0' + p2 ≤ c2 + p0 + B1 →
                    c2 ≤ c3 + p2 + B2 → B1 ≤ B3 → c0 ≤ c3 + p0 + (1 + B3 + B2) from fun _ _ _ _ => by omega)
                    hclk_eq hgpts1 h1 hle_gpts
              · intro hg; exact absurd rfl hg.2
            | exception _ _ | finalFfi _ =>
              intro hg_ex
              have hne2 : (evaluateHOLFiniteState (callEntryStateHOLFinite u1 callee2) body2).1 ≠ none := by
                rw [hev2]; simp
              have hgpts2 := (hgpts_c ⟨rfl, hpre2, hne2⟩ (by rw [hev2]; exact hg_ex)).2 (by
                rw [hev2]; intro hN; rcases hN with h | ⟨_, h⟩ <;> cases h)
              rw [hev2] at hgpts2; dsimp only at hgpts2
              rw [hpot_eq] at hgpts2
              refine ⟨fun hN => (by rcases hN with h | ⟨_, h⟩ <;> cases h), fun _ => ?_⟩
              dsimp only
              exact (show ∀ {c0 c0' c2 p0 B2 B3 : Nat}, c0' + 1 = c0 → c0' ≤ c2 + p0 + B3 →
                c0 ≤ c2 + p0 + (1 + B3 + B2) from fun _ _ => by omega) hclk_eq hgpts2
            | timeOut =>
              intro hg_err; exact absurd rfl hg_err.1
            | «break» | «continue» | error =>
              intro hg_err; simp [Good] at hg_err
  exact main s0 hs0 rfl hg0

/-! ## 2. Pure-heap amortized `ubInnerRest` under `HasFP OW CIN X Y` -/

def bIRTightN_XY (X Y : Nat) : Nat :=
  1 + 0 + max (1 + bAswAmN_XY X Y + 0) (1 + bRswTight_XY X Y + 0)

def bIRTightA : Nat := 1 + 0 + max (1 + bAswAmA + 0) (1 + bRswTight + 0)

def bIRBase : Nat :=
  2 + max (5 + bEnsAmN + Htab.bGetFast) (5 + 2 * Htab.bGetFast + BalR.blrB + Htab.bDelFast)

def bL2AmGmBase : Nat := 1 + (1 + bIskH + bIRBase) + 1

theorem ir_amhp_XY {OW CIN a2 b2 c2 a3 b3 c3 IDX : BitVec 64} {X Y : Nat} :
    AmortHp σ guestCtx
      (fun s => s.locals.lookup (nm "s2") = some (wv [a2, b2, c2]) ∧
        s.locals.lookup (nm "e") = some (wv [a3, b3, c3]) ∧
        s.locals.lookup (nm "idx") = some (.val (.word IDX)) ∧
        ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
          Bal.BalNN s Γ ∧ Bal.SrcKey Γ b2 20 tHTd20 ∧ Bal.SrcKey Γ b3 32 tHTl32 ∧
          HasFP OW CIN X Y Γ)
      ubInnerRest (bIRTightN_XY X Y) bIRTightA := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  have hEqAm : AmortCalleeHp σ guestCtx (nm "u256_eq")
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p Bal.u256Sg.params vs ∧ ReqOK [] s Γ) 0 0 :=
    amhpCallee_of_cost
      (Inv.calleeCostP_of_calleeCost (CompactCostReplay.accepted (f := nm "u256_eq") (B := 0) (by decide_cbv)))
      (fun _ _ _ => trivial)
      (FunSpec.mono (hpMono_sumSpecA Bal.u256_cs) fun _ _ _ _ h hpre v hv => (h hpre v hv).1)
  have hAswAm : AmortCalleeHp σ guestCtx (nm "add_storage_write") (AswPreFP OW CIN X Y)
      (bAswAmN_XY X Y) bAswAmA :=
    asw_amhp_XY (σ := σ)
  have hRswAm : AmortCalleeHp σ guestCtx (nm "remove_storage_write") (RswPreFP OW CIN X Y)
      (bRswTight_XY X Y) (bRswTight_XY X Y) :=
    amhpCallee_of_cost (rsw_cost_XY (σ := σ)) (fun _ _ h => h)
      (FunSpec.mono (hpMono_sumSpecA Bal.sumSpec_remove_storage_write) fun _ _ _ _ h ⟨Γ, p, hG, hp, hpre, _⟩ v hv =>
        (h ⟨Γ, p, hG, hp, by
          obtain ⟨_, _, _, rfl, _⟩ := hpre
          exact argsOK_allAny (by simp [Bal.rsSig]) rfl, hpre⟩ v hv).1)
  have hRswLe : bRswTight_XY X Y ≤ bRswTight := by
    have hcap := lst40CapXY_le X Y
    unfold bRswTight_XY bRswTight bBlr40GN bBlr40G
    generalize Htab.bGetFast = a; generalize Htab.bDelFast = b; generalize BalR.blrB = c
    generalize lst40CapXY X Y = m at hcap ⊢; generalize lst40MaxN = n at hcap ⊢
    omega
  unfold ubInnerRest bIRTightN_XY bIRTightA
  refine AmortHp.mono
    (Bn := 1 + 0 + max (1 + bAswAmN_XY X Y) (1 + bRswTight_XY X Y))
    (Ba := max (1 + 0) (1 + 0 + max (1 + bAswAmA) (1 + bRswTight_XY X Y))) ?_
    (by omega) (by omega)
  refine amhp_dec fun s _ ⟨hs2, he, hidx, Γ, p, hG, hp, hBal, hk2, hk3, hFP⟩ vpost hvpost hsh => ?_
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 4) (by
    have := (shapeEqHOL_eq_true _ _).mp hsh; exact (shapeEqHOL_eq_true _ _).mpr this.symm)
  match ws, hws with
  | [A, B, C, D], _ =>
  set u1 := setVarHOLFinite (nm "post_v") (wv [A, B, C, D]) s with hu1
  refine amhp_decCall hEqAm (fun u _ hu vs hvs cal => by
      rcases hu.symm with rfl
      exact ⟨Γ, p, Struct.G_congr (s := s) hH rfl rfl rfl rfl hG, (Frames.ptrsOf_congr rfl).trans hp,
        Band3.hargs_any (by simp [Bal.u256Sg]) rfl hvs, fun c hc => by cases hc⟩)
    ((MemSafe.summ_funSpec Bal.u256_cs).and (Bal.funSpec_bal_gw4 hF.hX (f := nm "u256_eq") (by decide_cbv))) ?_
  intro u _ hu vs1 hvs1 cal1 v1 st1 ⟨hSum1, hgw1⟩ _
  rcases hu.symm with rfl
  have hGe1 : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite u1 cal1) :=
    Struct.G_congr (s := s) hH rfl rfl rfl rfl hG
  have hpe1 : ptrsOf (callEntryStateHOLFinite u1 cal1) = some p := (Frames.ptrsOf_congr rfl).trans hp
  obtain ⟨Γ1, q1, p1, hc1, -⟩ := hSum1 (by simp [Good]) (by simp [Abortive]) Γ hGe1
    ⟨p, hpe1, Band3.hargs_any (by simp [Bal.u256Sg]) rfl hvs1⟩ (fun c hc => by cases hc)
  have hG1 := hc1.2.2.2.2.2.1
  have hp1 := hc1.2.1
  have hBal1 : Bal.BalNN st1 Γ1 := by
    obtain ⟨T0, hT0, hT0t, hbal⟩ := hBal
    obtain ⟨T1, hT1, hT1b, hT1t, -⟩ := hc1.2.2.2.1 T0 hT0
    refine ⟨T1, hT1, hT1t.trans hT0t, ?_⟩
    unfold gword at hbal ⊢
    change (match st1.globals.lookup (nm "bal_accounts") with | some (.val (.word w)) => some w | _ => none) = _
    rw [hgw1 _ (by decide), hT1b]; exact hbal
  have hk2_1 := Bal.srcKey_ext hc1.2.2.2.1 hk2
  have hk3_1 := Bal.srcKey_ext hc1.2.2.2.1 hk3
  have hFP1 := hasFP_ext hc1.2.2.2.1 hFP
  have hs2_2 : (setVarHOLFinite (nm "eq2") v1 { st1 with locals := u1.locals }).locals.lookup (nm "s2") = some (wv [a2, b2, c2]) := by
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hs2
  have he_2 : (setVarHOLFinite (nm "eq2") v1 { st1 with locals := u1.locals }).locals.lookup (nm "e") = some (wv [a3, b3, c3]) := by
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact he
  have hidx_2 : (setVarHOLFinite (nm "eq2") v1 { st1 with locals := u1.locals }).locals.lookup (nm "idx") = some (.val (.word IDX)) := by
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hidx
  have hpost_2 : (setVarHOLFinite (nm "eq2") v1 { st1 with locals := u1.locals }).locals.lookup (nm "post_v") = some (wv [A, B, C, D]) := by
    rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  refine amhp_ite ?_ ?_
  · refine amhp_callD hAswAm fun t _ ⟨ht, _⟩ vs2 hvs2 cal2 => ?_
    rcases ht.symm with rfl
    obtain ⟨x1, r1, rfl, hx1, hr1⟩ := evs_cons_inv hvs2
    obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨x3, r3, rfl, hx3, hr3⟩ := evs_cons_inv hr2
    obtain ⟨x4, r4, rfl, hx4, hr4⟩ := evs_cons_inv hr3
    rw [evs_nil] at hr4; cases hr4
    rw [ev_rfield_wv (ws := [a2, b2, c2]) (by unfold lvv; rw [ev_lv]; exact hs2_2) (i := 1) (by simp)] at hx1; cases hx1
    rw [ev_rfield_wv (ws := [a3, b3, c3]) (by unfold lvv; rw [ev_lv]; exact he_2) (i := 1) (by simp)] at hx2; cases hx2
    unfold lvv at hx3 hx4
    rw [lp_ev_lv hidx_2] at hx3; cases hx3
    rw [ev_lv, hpost_2] at hx4; cases hx4
    exact ⟨Γ1, p1, Struct.G_congr (s := st1) hH rfl rfl rfl rfl hG1, (Frames.ptrsOf_congr rfl).trans hp1,
      ⟨b2, b3, IDX, A, B, C, D, rfl, hBal1, hk2_1, hk3_1⟩, hFP1⟩
  · refine amhp_callD hRswAm fun t _ ⟨ht, _⟩ vs2 hvs2 cal2 => ?_
    rcases ht.symm with rfl
    obtain ⟨x1, r1, rfl, hx1, hr1⟩ := evs_cons_inv hvs2
    obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨x3, r3, rfl, hx3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    rw [ev_rfield_wv (ws := [a2, b2, c2]) (by unfold lvv; rw [ev_lv]; exact hs2_2) (i := 1) (by simp)] at hx1; cases hx1
    rw [ev_rfield_wv (ws := [a3, b3, c3]) (by unfold lvv; rw [ev_lv]; exact he_2) (i := 1) (by simp)] at hx2; cases hx2
    unfold lvv at hx3
    rw [lp_ev_lv hidx_2] at hx3; cases hx3
    exact ⟨Γ1, p1, Struct.G_congr (s := st1) hH rfl rfl rfl rfl hG1, (Frames.ptrsOf_congr rfl).trans hp1,
      ⟨b2, b3, IDX, rfl, hBal1⟩, hFP1⟩

/-! ## 3. Pure-heap amortized `ubLoop2` (AM-GM) → `update_builder_from_tx` → `incorporate_tx_into_block` -/

def bInnerNTight_XY (X Y : Nat) : Nat := 1 + bIskH + bIRTightN_XY X Y
def bInnerATight : Nat := max (1 + InitECandidate.Solver.Band5.isB) (1 + bIskH + bIRTightA)
def bL2INTight_XY (X Y : Nat) : Nat := 1 + 0 + bInnerNTight_XY X Y
def bL2IATight : Nat := max (1 + 0) (1 + 0 + bInnerATight)
def bL2NTight : Nat := bL2NAmGm bL2AmGmBase
def bL2ATight : Nat := bL2NTight + (bIterX bL2AmGmBase 0 + bL2IATight)

def bAbcG : Nat := 1 + bEnsT + (1 + Band6.bUpsert40 + 0)
def bAncG : Nat := 1 + bEnsT + (((2 ^ 35 + 8) / 16 + 2) * (0 + 1) + (1 + Band6.bLstPush + 0))
def bAccG : Nat := 1 + bEnsT + (1 + Band6.bUpsertK 24 + 0)
def bBrcG : Nat := 1 + Htab.bGetFast + (0 + ((1 + BalR.blrPKFast 16 + 0) + 0))

def bEqTight : Nat :=
  (1 + bAbcG + 0) +
    ((1 + bAncG + 0) +
      ((1 + Copy.Tiny.tinyCopy 32 + 0) +
        (1 + M6.GetAcctG.bGcG + (1 + bAccG + 0))))

def bL1Tight : Nat :=
  1 + 0 + ((1 + M6.GetAcctG2.bIsaG + (0 + (1 + 0 + bEqTight))) + 0)

def bAWTightN : Nat := (BuilderHeapCountFast.cap20) * (bL1Tight + 1) + bL2NTight
def bAWTightA : Nat := max ((BuilderHeapCountFast.cap20) * (bL1Tight + 1)) ((BuilderHeapCountFast.cap20) * (bL1Tight + 1) + bL2ATight)

def bIncTightN : Nat := (1 + bAWTightN) + (1 + InitECandidate.Solver.Dst.MergeCost.bMerge)
def bIncTightA : Nat := max (1 + bAWTightA) ((1 + bAWTightN) + (1 + InitECandidate.Solver.Dst.MergeCost.bMerge))

private theorem bEnsAmN_le_bEnsT_b6 : bEnsAmN ≤ bEnsT := by decide +kernel

private theorem bInnerNTight_XY_le_A (X Y : Nat) : bInnerNTight_XY X Y ≤ bInnerATight := by
  have hcap := lst40CapXY_le X Y
  have hba := bEnsAmN_le_bEnsT_b6
  have hAsw : bAswAmN_XY X Y ≤ bAswAmA := by
    have h1 : bUpsert40AmNN (lst40CapXY X Y) ≤ bUpsert40G := by
      unfold bUpsert40AmNN bUpsert40G
      generalize bLpFast = k; generalize lst40CapXY X Y = m at hcap ⊢; generalize lst40MaxN = n at hcap ⊢
      omega
    unfold bAswAmN_XY
    change 1 + bEnsAmN + (1 + Htab.bGetFast + (0 + (1 + bUpsert40AmNN (lst40CapXY X Y) + 0))) ≤
      1 + bEnsT + (1 + Htab.bGetFast + (max ((1 + 6 + 0) + (1 + Htab.bSetFast + 0)) 0 + (1 + bUpsert40G + 0)))
    generalize bEnsAmN = a at hba ⊢; generalize bEnsT = b at hba ⊢
    generalize Htab.bGetFast = c; generalize Htab.bSetFast = d
    generalize bUpsert40AmNN (lst40CapXY X Y) = e at h1 ⊢; generalize bUpsert40G = f at h1 ⊢
    omega
  have hRsw : bRswTight_XY X Y ≤ bRswTight := by
    unfold bRswTight_XY bRswTight bBlr40GN bBlr40G
    generalize Htab.bGetFast = a; generalize Htab.bDelFast = b; generalize BalR.blrB = c
    generalize lst40CapXY X Y = m at hcap ⊢; generalize lst40MaxN = n at hcap ⊢
    omega
  unfold bInnerNTight_XY bInnerATight bIRTightN_XY bIRTightA
  generalize bAswAmN_XY X Y = a at hAsw ⊢; generalize bAswAmA = b at hAsw ⊢
  generalize bRswTight_XY X Y = c at hRsw ⊢; generalize bRswTight = d at hRsw ⊢
  generalize bIskH = e; generalize InitECandidate.Solver.Band5.isB = f
  omega

private theorem bL2INTight_XY_le (X Y : Nat) :
    bL2INTight_XY X Y + 1 ≤ bL2AmGmBase + lst40CapXY X Y := by
  unfold bL2INTight_XY bInnerNTight_XY bIRTightN_XY bAswAmN_XY bRswTight_XY
    bUpsert40AmNN bBlr40GN bL2AmGmBase bIRBase
  generalize bIskH = a; generalize bEnsAmN = b; generalize Htab.bGetFast = c
  generalize Htab.bDelFast = d; generalize BalR.blrB = e; generalize lst40CapXY X Y = f
  omega

private theorem bIterX_mono (C X : Nat) : bIterX C X ≤ bIterX C 0 := by
  unfold bIterX
  have hR : H_amgm - 128 * X ≤ H_amgm - 128 * 0 := by omega
  have h1 : (H_amgm - 128 * X) / 144 ≤ (H_amgm - 128 * 0) / 144 := Nat.div_le_div_right hR
  have h2 : (H_amgm - 128 * X) * (H_amgm - 128 * X) ≤ (H_amgm - 128 * 0) * (H_amgm - 128 * 0) :=
    Nat.mul_le_mul hR hR
  have h3 : (H_amgm - 128 * X) * (H_amgm - 128 * X) / (4 * 144 * 40) ≤
      (H_amgm - 128 * 0) * (H_amgm - 128 * 0) / (4 * 144 * 40) := Nat.div_le_div_right h2
  have h4 := Nat.mul_le_mul_left C h1
  omega

private theorem amgm_outer_le_any (C X : Nat) (hXcap : X ≤ BuilderHeapCountFast.cap20) :
    X * (bIterX C X + 1) ≤ bL2NAmGm C := by
  by_cases hX : 128 * X ≤ H_amgm
  · exact amgm_outer_le C X hXcap hX
  · have hzero : H_amgm - 128 * X = 0 := by omega
    have hb : bIterX C X = 2 := by unfold bIterX; rw [hzero]; simp
    rw [hb]
    have h3 : X * (2 + 1) = 3 * X := by omega
    rw [h3]
    unfold bL2NAmGm
    omega

section ub_walk
variable {cs : List Cap} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}

private theorem cdecE_amhp (hH : HooksLawful guestC (guestHooksR (σ := σ)))
    {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64}
    {E : Env} {F : Gam → Prop} (G : ValueHOL 64 → Prop) {Bn Ba : Nat}
    (hfact : ∀ Γ s v, PI cs Γ0 s0 p0 (LE E F) Γ s → ev s e = some v → G v)
    (hbody : ∀ v, G v → AmortHp σ guestCtx (PE cs Γ0 s0 p0 (E.set n v) F) body Bn Ba) :
    AmortHp σ guestCtx (PE cs Γ0 s0 p0 E F) (.dec n sh e body) Bn Ba := by
  refine amhp_dec fun s _ hp v hv _ => ?_
  obtain ⟨Γ, hIV, hLL, hFF⟩ := hp
  refine (hbody v (hfact Γ s v ⟨hIV, hLL, hFF⟩ hv)).pre fun t _ ht => ?_
  rcases ht.symm with rfl
  exact ⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩, le_set ⟨hLL, hFF⟩ n v, hFF⟩

private theorem cdecEF_amhp (hH : HooksLawful guestC (guestHooksR (σ := σ)))
    {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64}
    {E : Env} {F : Gam → Prop} (G : ValueHOL 64 → Gam → Prop) {Bn Ba : Nat}
    (hfact : ∀ Γ s v, PI cs Γ0 s0 p0 (LE E F) Γ s → ev s e = some v → G v Γ)
    (hbody : ∀ v, AmortHp σ guestCtx (PE cs Γ0 s0 p0 (E.set n v) (fun Γ => F Γ ∧ G v Γ)) body Bn Ba) :
    AmortHp σ guestCtx (PE cs Γ0 s0 p0 E F) (.dec n sh e body) Bn Ba := by
  refine amhp_dec fun s _ hp v hv _ => ?_
  obtain ⟨Γ, hIV, hLL, hFF⟩ := hp
  refine (hbody v).pre fun t _ ht => ?_
  rcases ht.symm with rfl
  exact ⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩, le_set ⟨hLL, hFF⟩ n v, hFF, hfact Γ s v ⟨hIV, hLL, hFF⟩ hv⟩

private theorem cdec_cap_amhp (hH : HooksLawful guestC (guestHooksR (σ := σ)))
    {n : MlS} {e : ExpHOL 64} {body : ProgHOL 64} {E : Env} {F : Gam → Prop}
    {Bn Ba C : Nat} (hn : E n = none)
    (hload : ∀ Γ s v, PI cs Γ0 s0 p0 (LE E F) Γ s → ev s e = some v →
      ∃ cw : BitVec 64, v = .val (.word cw) ∧ cw.toNat ≤ C)
    (hbody : AmortHp σ guestCtx
      (fun s => PE cs Γ0 s0 p0 E F s ∧ BoundedInitializedLoop.LocalCap n C s) body Bn Ba) :
    AmortHp σ guestCtx (PE cs Γ0 s0 p0 E F) (.dec n .one e body) Bn Ba := by
  refine amhp_dec fun s _ hp v hv _ => ?_
  obtain ⟨Γ, hIV, hLL, hFF⟩ := hp
  obtain ⟨cw, rfl, hcw⟩ := hload Γ s v ⟨hIV, hLL, hFF⟩ hv
  refine hbody.pre fun t _ ht => ?_
  rcases ht.symm with rfl
  refine ⟨⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩, ?_, hFF⟩, cw, lk_set_self _ _ _, hcw⟩
  intro y w hy
  have hne : n ≠ y := fun he => by rw [← he, hn] at hy; cases hy
  exact (lk_set_ne _ _ hne).trans (hLL y w hy)

private theorem cdecE_keep_cap_amhp (hH : HooksLawful guestC (guestHooksR (σ := σ)))
    {n cap : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64}
    {E : Env} {F : Gam → Prop} {Bn Ba C : Nat} (G : ValueHOL 64 → Prop) (hne : n ≠ cap)
    (hfact : ∀ Γ s v, PI cs Γ0 s0 p0 (LE E F) Γ s → ev s e = some v → G v)
    (hbody : ∀ v, G v → AmortHp σ guestCtx
      (fun s => PE cs Γ0 s0 p0 (E.set n v) F s ∧ BoundedInitializedLoop.LocalCap cap C s) body Bn Ba) :
    AmortHp σ guestCtx
      (fun s => PE cs Γ0 s0 p0 E F s ∧ BoundedInitializedLoop.LocalCap cap C s) (.dec n sh e body) Bn Ba := by
  refine amhp_dec fun s _ hp v hv _ => ?_
  obtain ⟨⟨Γ, hIV, hLL, hFF⟩, cw, hc, hcw⟩ := hp
  refine (hbody v (hfact Γ s v ⟨hIV, hLL, hFF⟩ hv)).pre fun t _ ht => ?_
  rcases ht.symm with rfl
  exact ⟨⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩,
    le_set ⟨hLL, hFF⟩ n v, hFF⟩, cw, (lk_set_ne _ _ hne).trans hc, hcw⟩

private theorem citemE_amhp (hH : HooksLawful guestC (guestHooksR (σ := σ))) {rn : MlS} {k : ProgHOL 64}
    {tabv iv : MlS} {E : Env} {F : Gam → Prop} {th0 : Nat} {TW IW : BitVec 64} {Bkn Bka : Nat}
    (hth : hkOf th0 = .tab) (hhp : (guestC.ty th0).region = .heap)
    (hord0 : p0.Ordered) (hL0 : Layout guestC p0 Γ0)
    (hF : MonoF F) (ht : E tabv = some (.val (.word TW))) (hi : E iv = some (.val (.word IW)))
    (hTab : ∀ Γ, F Γ → ∃ S ∈ Γ, S.base = TW ∧ S.ty = th0)
    (hk : ∀ v, AmortHp σ guestCtx (PE cs Γ0 s0 p0 (E.set rn v) (fun Γ => F Γ ∧ ItemG th0 v Γ)) k Bkn Bka) :
    AmortHp σ guestCtx (PE cs Γ0 s0 p0 E F)
      (.decCall rn (.comb [.one, .one, .one]) (nm "htab_item") [lv tabv, lv iv] k)
      (1 + 0 + Bkn) (max (1 + 0) (1 + 0 + Bka)) := by
  have hF' := Rec.foldOK_guestR (σ := σ)
  have hItemAm : AmortCalleeHp σ guestCtx (nm "htab_item")
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p itemSg.params vs ∧ ItemPre vs s Γ) 0 0 :=
    amhpCallee_of_cost
      (Inv.calleeCostP_of_calleeCost (CompactCostReplay.accepted (f := nm "htab_item") (B := 0) (by decide_cbv)))
      (fun _ _ _ => trivial)
      (FunSpec.mono (hpMono_sumSpecA (sumSpec_htab_item_src (σ := σ))) fun _ _ _ _ h hpre v hv => (h hpre v hv).1)
  refine amhp_decCall hItemAm (fun s _ ⟨Γ, hIV, hLL, hFF⟩ vs hvs callee => by
      have hP : PI cs Γ0 s0 p0 (LE E F) Γ s := ⟨hIV, hLL, hFF⟩
      obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
      obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
      rw [evs_nil] at hr2; cases hr2
      rw [le_ev hP.2 ht] at ha1; rw [le_ev hP.2 hi] at ha2; cases ha1; cases ha2
      obtain ⟨pT, hpT, -⟩ := id hP.1.1
      obtain ⟨S, hS0, hSb, hSt⟩ := hTab Γ hP.2.2
      exact ⟨Γ, pT, Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1),
        (Frames.ptrsOf_congr rfl).trans hpT, argsOK_allAny (by simp [itemSg]) rfl,
        ⟨S, hS0, by rw [hSt]; exact hth, by rw [hSt]; exact hhp, IW, by rw [hSb]⟩⟩)
    (FunSpec.and (sumRel_fun (sumSpec_htab_item_src (σ := σ))) (FunSpec.and (Frames.funSpec_dom _)
      (funSpec_bal_gw4 hF'.hX (f := nm "htab_item") (by decide_cbv)))) ?_
  intro s hs ⟨Γ, hIV, hLL, hFF⟩ vs hvs callee v st ⟨hS, ⟨hd, hbe⟩, hgw⟩ hsh
  have hP : PI cs Γ0 s0 p0 (LE E F) Γ s := ⟨hIV, hLL, hFF⟩
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  rw [le_ev hP.2 ht] at ha1; rw [le_ev hP.2 hi] at ha2; cases ha1; cases ha2
  obtain ⟨pT, hpT, -⟩ := id hP.1.1
  obtain ⟨S, hS0, hSb, hSt⟩ := hTab Γ hP.2.2
  obtain ⟨Γ1, pp, pp', hc, hq, hT2⟩ := call_cs hH hP.1.1 hord0 hL0 (sg := itemSg) (Pre := ItemPre)
    (PW' := fun _ _ _ _ => False) (Q := ItemPost) (vs := [.val (.word TW), .val (.word IW)])
    (r := .returned v) (callee := callee) (st := st) hS (by simp [Good]) (by simp [Abortive])
    ⟨pT, hpT, argsOK_allAny (by simp [itemSg]) rfl⟩
    ⟨S, hS0, by rw [hSt]; exact hth, by rw [hSt]; exact hhp, IW, by rw [hSb]⟩
    (fun g _ => by simp [itemSg]) (fun a h => absurd h (argCells_noBuf (by simp [itemSg])))
    (fun y _ h => absurd h id) hd hbe
  refine (hk v).pre fun t _ ht' => ?_
  rcases ht'.symm with rfl
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 3) (by
    have := (shapeEqHOL_eq_true _ _).mp hsh; exact (shapeEqHOL_eq_true _ _).mpr this)
  match ws, hws with
  | [a, b, c], _ =>
  have hx : Ext Γ Γ1 := hc.2.2.2.1
  obtain ⟨S', hS', hS'b, hS't, -⟩ := hx S hS0
  refine ⟨Γ1, ⟨Struct.trk_congr hH hT2 rfl rfl rfl rfl, fun g hg => (hgw g hg).trans (hIV.2 g hg)⟩,
    ?_, hF Γ Γ1 hx hFF, a, b, c, rfl, fun ha => ?_⟩
  · intro y w hy
    by_cases hyx : y = rn
    · subst hyx; rw [env_set_self] at hy; cases hy; exact lk_set_self _ _ _
    · rw [env_set_ne E _ hyx] at hy; exact (lk_set_ne _ _ (Ne.symm hyx)).trans (hLL y w hy)
  · have hq' := hq (wv [a, b, c]) rfl a b c rfl ha S' hS' (by simp [hS'b, hSb])
      (by rw [hS't, hSt]; exact hth) (by rw [hS't, hSt]; exact hhp)
    rw [hS't, hSt] at hq'; exact hq'

theorem c_inner_amhp_XY (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} {F : Gam → Prop}
    {OW CIN a2 b2 c2 a3 b3 c3 IDX : BitVec 64} {X Y : Nat}
    (hs2 : E (nm "s2") = some (wv [a2, b2, c2]))
    (he : E (nm "e") = some (wv [a3, b3, c3]))
    (hidx : E (nm "idx") = some (.val (.word IDX)))
    (hk : ∀ Γ, F Γ → SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20 ∧ SrcKey Γ b3 32 tHTl32 ∧ HasFP OW CIN X Y Γ) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 E F) ubInner (bInnerNTight_XY X Y) bInnerATight := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  rw [ubInner_eq]
  refine AmortHp.mono (Bn := 1 + bIskH + bIRTightN_XY X Y)
    (Ba := max (1 + InitECandidate.Solver.Band5.isB) (1 + bIskH + bIRTightA)) ?_
    le_rfl le_rfl
  refine amhp_decCall (isk_amhp (σ := σ)) ?_ (Bal.sumSpec_idx_start_storage hgs) ?_
  · intro s _ ⟨Γ, hIV, hLL, hFF⟩ vs hvs callee
    obtain rfl := evs_det hvs (evs_cons_mk (le_rf (i := 1) (ws := [a2, b2, c2]) ⟨hLL, hFF⟩ hs2 (by simp))
      (evs_cons_mk (le_rf (i := 1) (ws := [a3, b3, c3]) ⟨hLL, hFF⟩ he (by simp)) evs_nil))
    obtain ⟨p, hp, -⟩ := id hIV.1
    have hF' := ub_facts Ent hIV
    obtain ⟨KB, hKBg, oK, hoK, hKb, hKt⟩ := hF'.kb
    obtain ⟨IS, hISg, oI, hoI, hIb, hIt⟩ := hF'.is
    exact ⟨Γ, p, Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1),
      (Frames.ptrsOf_congr rfl).trans hp, b2, b3, rfl,
      hF'.bsNN, (hk Γ hFF).1, ⟨KB, hKBg, oK, hoK, hKb, hKt⟩, ⟨IS, hISg, oI, hoI, hIb, hIt⟩⟩
  · intro s _ ⟨Γ, hIV, hLL, hFF⟩ vs hvs callee v st hSpec _
    obtain rfl := evs_det hvs (evs_cons_mk (le_rf (i := 1) (ws := [a2, b2, c2]) ⟨hLL, hFF⟩ hs2 (by simp))
      (evs_cons_mk (le_rf (i := 1) (ws := [a3, b3, c3]) ⟨hLL, hFF⟩ he (by simp)) evs_nil))
    obtain ⟨p, hp, -⟩ := id hIV.1
    have hF' := ub_facts Ent hIV
    have hG := Struct.trk_G hIV.1
    obtain ⟨Γ1, q1, p1, hc, hpost⟩ := hSpec (by simp [Good]) (by simp [Abortive]) Γ
      (Struct.G_congr (s := s) hH rfl rfl rfl rfl hG)
      ⟨p, (Frames.ptrsOf_congr rfl).trans hp, argsOK_allAny (by simp [storWgsSig]) rfl⟩
      (isPre_of hF' (hk Γ hFF).1)
    have hgw := hpost v rfl
    have hG1 : G guestC (guestHooksR (σ := σ)) Γ1 st := hc.2.2.2.2.2.1
    have hp1 : ptrsOf st = some p1 := hc.2.1
    have hBal1 : BalNN st Γ1 := by
      obtain ⟨T0, hT0, hT0t, hbal⟩ := hF'.balNN
      obtain ⟨T1, hT1, hT1b, hT1t, -⟩ := hc.2.2.2.1 T0 hT0
      refine ⟨T1, hT1, hT1t.trans hT0t, ?_⟩
      unfold gword at hbal ⊢
      change (match st.globals.lookup (nm "bal_accounts") with | some (.val (.word w)) => some w | _ => none) = _
      rw [hgw _ (by decide), hT1b]; exact hbal
    refine (ir_amhp_XY (OW := OW) (CIN := CIN) (X := X) (Y := Y)
      (a2 := a2) (b2 := b2) (c2 := c2) (a3 := a3) (b3 := b3) (c3 := c3) (IDX := IDX)).pre fun u _ hu => ?_
    rcases hu.symm with rfl
    exact ⟨(lk_set_ne _ _ (by decide)).trans (hLL _ _ hs2),
      (lk_set_ne _ _ (by decide)).trans (hLL _ _ he),
      (lk_set_ne _ _ (by decide)).trans (hLL _ _ hidx),
      Γ1, p1, Struct.G_congr (s := st) hH rfl rfl rfl rfl hG1,
      (Frames.ptrsOf_congr rfl).trans hp1, hBal1,
      srcKey_ext hc.2.2.2.1 (hk Γ hFF).2.1, srcKey_ext hc.2.2.2.1 (hk Γ hFF).2.2.1,
      hasFP_ext hc.2.2.2.1 (hk Γ hFF).2.2.2⟩

theorem c_l2_inner_body_amhp_XY (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} {F : Gam → Prop} (hF : MonoF F)
    (_hfe : E (nm "e") = none) {OW a2 b2 c2 IDX CIN : BitVec 64} {X Y : Nat}
    (hs2 : E (nm "s2") = some (wv [a2, b2, c2])) (hidx : E (nm "idx") = some (.val (.word IDX)))
    (hk : ∀ Γ, F Γ → (SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20) ∧ (∃ S ∈ Γ, S.base = CIN ∧ S.ty = tHTh32) ∧ HasFP OW CIN X Y Γ)
    (JW : BitVec 64) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 (EJ E CIN JW) F) ubL2Inner (bL2INTight_XY X Y) bL2IATight := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hNA := bInnerNTight_XY_le_A X Y
  unfold ubL2Inner
  refine AmortHp.mono (Bn := 1 + 0 + (bInnerNTight_XY X Y + 0))
    (Ba := max (1 + 0) (1 + 0 + max bInnerATight (bInnerNTight_XY X Y + 0))) ?_
    (by unfold bL2INTight_XY; omega) (by unfold bL2IATight; omega)
  refine citemE_amhp hH (rn := nm "e") (tabv := nm "inner") (iv := nm "j") (th0 := tHTh32) (TW := CIN) (IW := JW)
    (by decide) (by decide) Ent.hord Ent.hL hF ?_ ?_ (fun Γ h => (hk Γ h).2.1) ?_
  · simp (config := {decide := true}) [EJ, Env.set]
  · simp (config := {decide := true}) [EJ, Env.set]
  intro v
  refine AmortHp.mono (Bn := max (bInnerNTight_XY X Y) 0 + 0)
    (Ba := max (max bInnerATight 0) (max (bInnerNTight_XY X Y) 0 + 0)) ?_
    (by omega) (by omega)
  refine amhp_seq (R := fun _ => True) (amhp_ite ?_ ?_) (fun _ _ _ _ _ => trivial) amhp_assign_local
  · intro s' hs' ⟨⟨Γ, hIV, hLL, hFF⟩, hc⟩ hg
    obtain ⟨a3, b3, c3, hv, hItem⟩ := hFF.2
    subst hv
    have heE : ((EJ E CIN JW).set (nm "e") (wv [a3, b3, c3])) (nm "e") = some (wv [a3, b3, c3]) := env_set_self _ _ _
    have ha : a3 ≠ 0 := rf0_ne (hLL _ _ heE) hc
    have hI := hItem ha
    have k3 := hI.2 32 tHTl32 (by decide) (by decide)
    have T := c_inner_amhp_XY Ent hgs (E := (EJ E CIN JW).set (nm "e") (wv [a3, b3, c3]))
      (F := fun Γ => (F Γ ∧ ItemG tHTh32 (wv [a3, b3, c3]) Γ) ∧ SrcKey Γ b3 32 tHTl32)
      (OW := OW) (CIN := CIN) (X := X) (Y := Y)
      (a2 := a2) (b2 := b2) (c2 := c2) (a3 := a3) (b3 := b3) (c3 := c3) (IDX := IDX)
      (by simp (config := {decide := true}) [EJ, Env.set, hs2]) heE
      (by simp (config := {decide := true}) [EJ, Env.set, hidx])
      (fun Γ' h => ⟨(hk Γ' h.1.1).1.1, (hk Γ' h.1.1).1.2, h.2, (hk Γ' h.1.1).2.2⟩)
    exact T s' hs' ⟨Γ, hIV, hLL, ⟨hFF, k3⟩⟩ hg
  · exact amhp_skip

private theorem noBrk_dec_b6 {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : ProgHOL 64}
    (hk : InitECandidate.Solver.Copy.NoBrk (σ := σ) k) :
    InitECandidate.Solver.Copy.NoBrk (σ := σ) (.dec x sh e k) := by
  intro s
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec x sh e k)]; dsimp only
  split
  · simp
  · split
    · exact hk _
    · simp

private theorem noBrk_decCall_b6 {x : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)}
    {k : ProgHOL 64} (hk : InitECandidate.Solver.Copy.NoBrk (σ := σ) k) :
    InitECandidate.Solver.Copy.NoBrk (σ := σ) (.decCall x sh f args k) := by
  intro s
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall x sh f args k)]; dsimp only
  split
  · simp
  · split
    · simp
    · split
      · simp
      · cases h : evaluateHOLFiniteState (_ : State σ) _ with
        | mk r1 t1 =>
          cases r1 with
          | none => simp
          | some rv =>
            cases rv with
            | returned _ => dsimp only; split; exact hk _; simp
            | _ => simp

private theorem noBrk_callD_b6 {f : MlS} {args : List (ExpHOL 64)} :
    InitECandidate.Solver.Copy.NoBrk (σ := σ) (callD f args) := by
  intro s
  unfold callD
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call (some (none, none)) f args)]; dsimp only
  split
  · simp
  · split
    · simp
    · split
      · simp
      · cases h : evaluateHOLFiniteState (_ : State σ) _ with
        | mk r1 t1 =>
          cases r1 with
          | none => simp
          | some rv =>
            cases rv with
            | returned _ => dsimp only; split <;> simp
            | _ => simp

private theorem noBrk_while_b6 {c : ExpHOL 64} {body : ProgHOL 64} :
    InitECandidate.Solver.Copy.NoBrk (σ := σ) (.while c body) := by
  intro s
  induction hclk : s.clock using Nat.strong_induction_on generalizing s with
  | h k ih =>
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]; dsimp only
    split
    · split
      · split
        · simp
        · rename_i h0
          cases hb : evaluateHOLFiniteState (decClockHOLFinite s) body with
          | mk r1 t1 =>
            have hle : t1.clock ≤ (decClockHOLFinite s).clock := by
              have := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) body; rw [hb] at this; exact this
            have hlt : t1.clock < k := by simp [decClockHOLFinite] at hle; omega
            cases r1 with
            | none => exact ih t1.clock hlt t1 rfl
            | some rv =>
              cases rv with
              | «continue» => exact ih t1.clock hlt t1 rfl
              | «break» => simp
              | _ => simp
      · simp
    · simp

private theorem noBrk_ubL2Inner_b6 : InitECandidate.Solver.Copy.NoBrk (σ := σ) ubL2Inner := by
  unfold ubL2Inner ubInner
  exact noBrk_decCall_b6 (CopyS.noBrk_seq
    (CopyS.noBrk_ite
      (noBrk_decCall_b6 (noBrk_dec_b6 (noBrk_decCall_b6
        (CopyS.noBrk_ite noBrk_callD_b6 noBrk_callD_b6))))
      CopyS.noBrk_skip)
    (CopyS.noBrk_assign _ _))

private theorem noBrk_ubL2Body_b6 : InitECandidate.Solver.Copy.NoBrk (σ := σ) ubL2Body := by
  unfold ubL2Body ubThen2
  exact noBrk_decCall_b6 (CopyS.noBrk_seq
    (CopyS.noBrk_ite (noBrk_dec_b6 (noBrk_dec_b6 (noBrk_dec_b6 noBrk_while_b6))) CopyS.noBrk_skip)
    (CopyS.noBrk_assign _ _))

theorem c_inner_loop_amhp_XY (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} {F : Gam → Prop} (hF : MonoF F)
    (hfr : ∀ x ∈ ubNames3, E x = none) {OW a2 b2 c2 IDX CIN : BitVec 64} {X Y : Nat} (hYlt : Y < 2 ^ 63)
    (hs2 : E (nm "s2") = some (wv [a2, b2, c2])) (hidx : E (nm "idx") = some (.val (.word IDX)))
    (hk : ∀ Γ, F Γ → (SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20) ∧ (∃ S ∈ Γ, S.base = CIN ∧ S.ty = tHTh32) ∧ HasFP OW CIN X Y Γ) :
    AmortHp σ guestCtx (fun s => PE ubc Γ0 s0 p0 (EJ E CIN (BitVec.ofNat 64 0)) F s ∧
      BoundedInitializedLoop.LocalCap (nm "icap") Y s)
      (.while (.cmp .less (lvv "j") (lvv "icap")) ubL2Inner)
      (Y * (bL2INTight_XY X Y + 1)) (Y * (bL2INTight_XY X Y + 1) + bL2IATight) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hfe : E (nm "e") = none := hfr _ (by simp [ubNames3])
  refine (amhp_while_local_cap (I := fun s => ∃ JW, PE ubc Γ0 s0 p0 (EJ E CIN JW) F s)
    (i := nm "j") (cap := nm "icap") (C := Y) (body := ubL2Inner)
    hYlt
    (fun s ⟨JW, h⟩ => ⟨JW, pe_clk hH h⟩)
    (fun s hs ⟨⟨JW, hpe⟩, hc⟩ hg => c_l2_inner_body_amhp_XY Ent hgs hF hfe hs2 hidx hk JW s hs hpe hg) ?_
    (noContB_sound _ (by decide_cbv)) noBrk_ubL2Inner_b6
    (stepsB_sound (nm "j") true _ (by decide_cbv))
    (keepsB_sound (nm "icap") _ (by decide_cbv))).pre ?_
  · intro s hs ⟨⟨JW, hpe⟩, hc⟩ ht hr
    rcases hr with hr | hr
    · exact ⟨_, Band6.inv_of_hoareG (ub_l2_inner_body Ent hgs hF hfr hs2 hidx (fun Γ h => ⟨(hk Γ h).1, (hk Γ h).2.1⟩) JW) s hs hpe ht hr⟩
    · exact absurd hr (noContB_sound _ (by decide_cbv) s)
  · intro s _ h
    refine ⟨⟨_, h.1⟩, ⟨0, ?_, by decide⟩, h.2⟩
    obtain ⟨Γ, hIV, hLL, hFF⟩ := h.1
    exact hLL (nm "j") _ (by simp [EJ, Env.set])

theorem c_then2_amhp_X (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} {F : Gam → Prop} (hF : MonoF F)
    (hfr : ∀ x ∈ ubNames3, E x = none) {OW a2 b2 c2 IDX : BitVec 64} {X : Nat}
    (hs2 : E (nm "s2") = some (wv [a2, b2, c2])) (hidx : E (nm "idx") = some (.val (.word IDX)))
    (hk : ∀ Γ, F Γ → (SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20) ∧ Fits Γ (.ptr tHTh32) c2)
    (hFP_O : ∀ Γ, F Γ → (∃ O ∈ Γ, O.base = OW ∧ O.ty = tHTt20) ∧ OwnedFootprint tHTt20 OW (88 + 128 * X) Γ) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 E F) ubThen2
      (bIterX bL2AmGmBase X - 2) (bIterX bL2AmGmBase X - 2 + bL2IATight) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold ubThen2
  refine cdecE_amhp hH (G := fun v => v = .val (.word c2)) ?_ ?_
  · intro Γ s' v hP hv
    have h1 : ev s' (.rfield 2 (lvv "s2")) = some (.val (.word c2)) :=
      ev_rfield_wv (ws := [a2, b2, c2]) (le_ev' hP.2 hs2) (i := 2) (by simp)
    rw [h1] at hv; exact (Option.some.inj hv).symm
  intro v hv; subst hv
  refine amhp_dec fun s_in _ ⟨Γ_in, hIV_in, hLL_in, hFF_in⟩ v_cap hv_cap _ => ?_
  have hinner_ev : ev s_in (lvv "inner") = some (.val (.word c2)) :=
    le_ev ⟨hLL_in, hFF_in⟩ (env_set_self _ _ _)
  have hv_eq : v_cap = .val (.word (MemSafe.rd s_in.memory (c2 + BitVec.ofNat 64 24))) :=
    lp_ev_ld (ev_add2 hinner_ev (ev_cw _ 24)) hv_cap
  subst hv_eq
  obtain ⟨I, hI, hIb, hIt⟩ := (hk Γ_in hFF_in).2
  set cw := MemSafe.rd s_in.memory (c2 + BitVec.ofNat 64 24) with hcw_def
  set Y := cw.toNat with hY_def
  have hY_cnt : Inv.CNT s_in.memory I.base = Y := by
    rw [hIb]; rfl
  have hIFP : OwnedFootprint tHTh32 c2 (88 + 144 * Y) Γ_in := by
    have h := ownedFootprint_32 (Struct.trk_G hIV_in.1) hI hIt
    rw [hY_cnt, hIb] at h; exact h
  have hFP : HasFP OW c2 X Y Γ_in :=
    ⟨(hFP_O Γ_in hFF_in).1, ⟨I, hI, hIb, hIt⟩, (hFP_O Γ_in hFF_in).2, hIFP⟩
  have hXY : 128 * X + 144 * Y ≤ H_amgm := footprint_disj_20_32 (Struct.trk_G hIV_in.1) hFP
  have hYlt : Y < 2 ^ 63 := by
    unfold H_amgm heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hXY; omega
  have hBn_le : Y * (bL2INTight_XY X Y + 1) ≤ bIterX bL2AmGmBase X - 2 := by
    have h1 := bL2INTight_XY_le X Y
    have h2 := amgm_inner_le bL2AmGmBase X Y hXY
    have h3 := Nat.mul_le_mul_left Y h1
    omega
  have hF_FP : MonoF (fun Γ => F Γ ∧ HasFP OW c2 X Y Γ) :=
    fun _ _ hx ⟨hf1, hf2⟩ => ⟨hF _ _ hx hf1, hasFP_ext hx hf2⟩
  refine ((cdecE_keep_cap_amhp hH (cap := nm "icap") (C := Y)
    (G := fun v => v = .val (.word (BitVec.ofNat 64 0))) (by decide)
    (fun _ _ _ _ hv => by rw [ev_cw] at hv; exact (Option.some.inj hv).symm)
    (fun _ hv => by
      subst hv
      exact c_inner_loop_amhp_XY Ent hgs hF_FP (E := E) hfr hYlt hs2 hidx (OW := OW) (CIN := c2)
        (fun Γ h => ⟨(hk Γ h.1).1, (hk Γ h.1).2, h.2⟩))).mono hBn_le (by omega)).pre ?_
  intro t _ ht; rcases ht.symm with rfl
  refine ⟨⟨Γ_in, ⟨Struct.trk_congr hH hIV_in.1 rfl rfl rfl rfl, hIV_in.2⟩, ?_, hFF_in, hFP⟩,
    cw, lk_set_self _ _ _, le_rfl⟩
  intro y w hy
  have hne : nm "icap" ≠ y := fun he => by
    rw [← he] at hy
    have hnic : (E.set (nm "inner") (.val (.word c2))) (nm "icap") = none := by
      simp (config := {decide := true}) [Env.set]; exact hfr _ (by simp [ubNames3])
    rw [hnic] at hy; cases hy
  exact (lk_set_ne _ _ hne).trans (hLL_in y w hy)

theorem c_l2_body_amhp_X (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} (hfr : ∀ x ∈ ubNames4, E x = none)
    {IDX : BitVec 64} (hidx : E (nm "idx") = some (.val (.word IDX))) (OW IW : BitVec 64) {X : Nat}
    (hOFP : OwnedFootprint tHTt20 OW (88 + 128 * X) Γ0) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 (EL2 E OW IW) (FL2 OW)) ubL2Body
      (bIterX bL2AmGmBase X) (bIterX bL2AmGmBase X + bL2IATight) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hIter2 : 2 ≤ bIterX bL2AmGmBase X := by unfold bIterX; omega
  unfold ubL2Body
  refine AmortHp.mono (Bn := 1 + 0 + ((bIterX bL2AmGmBase X - 2) + 0))
    (Ba := max (1 + 0) (1 + 0 + max (bIterX bL2AmGmBase X - 2 + bL2IATight) ((bIterX bL2AmGmBase X - 2) + 0))) ?_
    (by omega) (by omega)
  refine citemE_amhp hH (rn := nm "s2") (tabv := nm "outer") (iv := nm "i") (th0 := tHTt20) (TW := OW) (IW := IW)
    (by decide) (by decide) Ent.hord Ent.hL (fl2_mono OW) ?_ ?_ (fun Γ h => h) ?_
  · simp (config := {decide := true}) [EL2, Env.set]
  · simp (config := {decide := true}) [EL2, Env.set]
  intro v
  refine AmortHp.mono (Bn := max (bIterX bL2AmGmBase X - 2) 0 + 0)
    (Ba := max (max (bIterX bL2AmGmBase X - 2 + bL2IATight) 0) (max (bIterX bL2AmGmBase X - 2) 0 + 0)) ?_
    (by omega) (by omega)
  refine amhp_seq (R := fun _ => True) (amhp_ite ?_ ?_) (fun _ _ _ _ _ => trivial) amhp_assign_local
  · intro s' hs' ⟨⟨Γ, hIV, hLL, hFF⟩, hc⟩ hg
    obtain ⟨a2, b2, c2, hv, hItem⟩ := hFF.2
    subst hv
    have hsE : ((EL2 E OW IW).set (nm "s2") (wv [a2, b2, c2])) (nm "s2") = some (wv [a2, b2, c2]) := env_set_self _ _ _
    have ha : a2 ≠ 0 := rf0_ne (hLL _ _ hsE) hc
    have hI := hItem ha
    have k1 := hI.2 20 tHTb20 (by decide) (by decide)
    have k2 := hI.2 20 tHTd20 (by decide) (by decide)
    have hfit : Fits Γ (.ptr tHTh32) c2 := by
      have hv : valK tHTt20 = .ptr tHTh32 := by decide
      have := hI.1; rw [hv] at this; exact this
    have hOFP_Γ : OwnedFootprint tHTt20 OW (88 + 128 * X) Γ :=
      ownedFootprint_ext (Struct.trk_ext hIV.1) hOFP
    have hF' : MonoF (fun Γ => (FL2 OW Γ ∧ ItemG tHTt20 (wv [a2, b2, c2]) Γ) ∧
        (SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20) ∧ Fits Γ (.ptr tHTh32) c2 ∧
        OwnedFootprint tHTt20 OW (88 + 128 * X) Γ) :=
      fun Γ Γ1 hx ⟨h1, h2, h3, h4⟩ => ⟨⟨fl2_mono OW Γ Γ1 hx h1.1, itemG_mono _ _ Γ Γ1 hx h1.2⟩,
        ⟨srcKey_ext hx h2.1, srcKey_ext hx h2.2⟩, fits_ext hx h3, ownedFootprint_ext hx h4⟩
    have T := c_then2_amhp_X Ent hgs hF' (E := (EL2 E OW IW).set (nm "s2") (wv [a2, b2, c2])) ?_
      (OW := OW) (a2 := a2) (b2 := b2) (c2 := c2) (IDX := IDX) (X := X) hsE ?_
      (fun Γ h => ⟨h.2.1, h.2.2.1⟩) (fun Γ h => ⟨h.1.1, h.2.2.2⟩)
    · exact T s' hs' ⟨Γ, hIV, hLL, ⟨hFF, ⟨k1, k2⟩, hfit, hOFP_Γ⟩⟩ hg
    · intro x hx
      simp only [ubNames3, List.mem_cons, List.not_mem_nil, or_false] at hx
      rcases hx with rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
        simp (config := {decide := true}) [EL2, Env.set] <;> exact hfr _ (by simp [ubNames4, ubNames3])
    · simp (config := {decide := true}) [EL2, Env.set, hidx]
  · exact amhp_skip

theorem c_loop2_amhp_X (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} (hfr : ∀ x ∈ ubNames4, E x = none)
    {IDX : BitVec 64} (hidx : E (nm "idx") = some (.val (.word IDX))) (OW : BitVec 64) {X : Nat}
    (hXlt : X < 2 ^ 63) (hOFP : OwnedFootprint tHTt20 OW (88 + 128 * X) Γ0) :
    AmortHp σ guestCtx (fun s => PE ubc Γ0 s0 p0 (EL2 E OW (BitVec.ofNat 64 0)) (FL2 OW) s ∧
      BoundedInitializedLoop.LocalCap (nm "cap") X s)
      ubLoop2 (X * (bIterX bL2AmGmBase X + 1))
      (X * (bIterX bL2AmGmBase X + 1) + (bIterX bL2AmGmBase X + bL2IATight)) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold ubLoop2
  refine (amhp_while_local_cap (I := fun s => ∃ IW, PE ubc Γ0 s0 p0 (EL2 E OW IW) (FL2 OW) s)
    (i := nm "i") (cap := nm "cap") (C := X) (body := ubL2Body)
    hXlt
    (fun s ⟨IW, h⟩ => ⟨IW, pe_clk hH h⟩)
    (fun s hs ⟨⟨IW, hpe⟩, hc⟩ hg => c_l2_body_amhp_X Ent hgs hfr hidx OW IW hOFP s hs hpe hg) ?_
    (noContB_sound _ (by decide_cbv)) noBrk_ubL2Body_b6
    (stepsB_sound (nm "i") true _ (by decide_cbv))
    (keepsB_sound (nm "cap") _ (by decide_cbv))).pre ?_
  · intro s hs ⟨⟨IW, hpe⟩, hc⟩ ht hr
    rcases hr with hr | hr
    · exact ⟨_, Band6.inv_of_hoareG (ub_l2_body Ent hgs hfr hidx OW IW) s hs hpe ht hr⟩
    · exact absurd hr (noContB_sound _ (by decide_cbv) s)
  · intro s _ h
    refine ⟨⟨_, h.1⟩, ⟨0, ?_, by decide⟩, h.2⟩
    obtain ⟨Γ, hIV, hLL, hFF⟩ := h.1
    exact hLL (nm "i") _ (by simp [EL2, Env.set])

theorem c_rest_body_amhp (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {IDX : BitVec 64} (O : BitVec 64) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 ((Eb IDX).set (nm "outer") (.val (.word O))) (FL2 O))
      (.seq (.assign .local (nm "cap") (ld1 (add2 (lvv "outer") 24)))
        (.seq (.assign .local (nm "i") (cw 0)) (.seq ubLoop2 (.return (cw 0))))) bL2NTight bL2ATight := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  intro s_s hs_s ⟨Γ_s, hIV_s, hLL_s, hO_s⟩ hg_s
  obtain ⟨p_s, hp_s, -⟩ := id hIV_s.1
  have hG_s := Struct.trk_G hIV_s.1
  have hF_s := ub_facts Ent hIV_s
  obtain ⟨q_s, hq_s, hord_s, hL_s, -⟩ := id hG_s
  rw [hp_s] at hq_s; cases hq_s
  have Ent_s : UbEnt Γ_s s_s p_s :=
    ⟨hord_s, hL_s, hF_s.bs, hF_s.ts, hF_s.ba, hF_s.kb, hF_s.ia, hF_s.is, hF_s.sk⟩
  obtain ⟨S_s, hS_s, hSb_s, hSt_s⟩ := hO_s
  set X := Inv.CNT s_s.memory O with hX_def
  have hXcap : X ≤ BuilderHeapCountFast.cap20 := by
    have h := BuilderHeapCountFast.g_table_count_heap20 (htabHooks_guestR (σ := σ)) hG_s hS_s
      (by rw [hSt_s]; decide) (by rw [hSt_s]; decide) (by rw [hSt_s]; decide)
    rw [hSb_s] at h; exact h
  have hXlt : X < 2 ^ 63 := by unfold BuilderHeapCountFast.cap20 at hXcap; omega
  have hOFP_s : OwnedFootprint tHTt20 O (88 + 128 * X) Γ_s := by
    have h := ownedFootprint_20 hG_s hS_s hSt_s
    rw [hSb_s] at h; exact h
  have hBn_le : X * (bIterX bL2AmGmBase X + 1) ≤ bL2NTight :=
    amgm_outer_le_any bL2AmGmBase X hXcap
  have hBa_le : X * (bIterX bL2AmGmBase X + 1) + (bIterX bL2AmGmBase X + bL2IATight) ≤ bL2ATight := by
    have h1 := bIterX_mono bL2AmGmBase X
    unfold bL2ATight
    generalize X * (bIterX bL2AmGmBase X + 1) = a at hBn_le ⊢
    generalize bL2NTight = b at hBn_le ⊢
    generalize bIterX bL2AmGmBase X = c at h1 ⊢
    generalize bIterX bL2AmGmBase 0 = d at h1 ⊢
    generalize bL2IATight = e
    omega
  have hcapPost : Hoare σ guestCtx
      (fun s => s = s_s ∧ PE ubc Γ_s s_s p_s ((Eb IDX).set (nm "outer") (.val (.word O))) (FL2 O) s)
      (.assign .local (nm "cap") (ld1 (add2 (lvv "outer") 24)))
      (fun r t => r = none → BoundedInitializedLoop.LocalCap (nm "cap") X t) := by
    refine BuilderTableLocalFacts.assign_local_cap ?_
    intro s' _ ⟨hs', hP⟩ v hv
    rcases hs'.symm with rfl
    have houter_ev : ev s_s (lvv "outer") = some (.val (.word O)) := by
      unfold lvv; rw [ev_lv]; exact hLL_s _ _ (env_set_self _ _ _)
    have hv_eq : v = .val (.word (MemSafe.rd s_s.memory (O + BitVec.ofNat 64 24))) :=
      lp_ev_ld (ev_add2 houter_ev (ev_cw _ 24)) hv
    exact ⟨MemSafe.rd s_s.memory (O + BitVec.ofNat 64 24), hv_eq, le_rfl⟩
  have hmain : AmortHp σ guestCtx
      (fun s => s = s_s ∧ PE ubc Γ_s s_s p_s ((Eb IDX).set (nm "outer") (.val (.word O))) (FL2 O) s)
      (.seq (.assign .local (nm "cap") (ld1 (add2 (lvv "outer") 24)))
        (.seq (.assign .local (nm "i") (cw 0)) (.seq ubLoop2 (.return (cw 0))))) bL2NTight bL2ATight := by
    have hBn_m : 0 + (0 + (X * (bIterX bL2AmGmBase X + 1) + 0)) ≤ bL2NTight := by
      simpa only [Nat.zero_add, Nat.add_zero] using hBn_le
    have hBa_m : max 0 (0 + max 0 (0 + max (X * (bIterX bL2AmGmBase X + 1) + (bIterX bL2AmGmBase X + bL2IATight))
        (X * (bIterX bL2AmGmBase X + 1) + 0))) ≤ bL2ATight := by
      generalize X * (bIterX bL2AmGmBase X + 1) = a at hBa_le ⊢
      generalize bIterX bL2AmGmBase X + bL2IATight = b at hBa_le ⊢
      generalize bL2ATight = c at hBa_le ⊢
      omega
    refine AmortHp.mono (Bn := 0 + (0 + (X * (bIterX bL2AmGmBase X + 1) + 0)))
      (Ba := max 0 (0 + max 0 (0 + max (X * (bIterX bL2AmGmBase X + 1) + (bIterX bL2AmGmBase X + bL2IATight))
        (X * (bIterX bL2AmGmBase X + 1) + 0)))) ?_ hBn_m hBa_m
    refine amhp_seq (R := fun s =>
      PE ubc Γ_s s_s p_s ((Eb IDX).set (nm "outer") (.val (.word O))) (FL2 O) s ∧
        BoundedInitializedLoop.LocalCap (nm "cap") X s)
      amhp_assign_local ?_ ?_
    · have hset : Hoare σ guestCtx
          (PE ubc Γ_s s_s p_s ((Eb IDX).set (nm "outer") (.val (.word O))) (FL2 O))
          (.assign .local (nm "cap") (ld1 (add2 (lvv "outer") 24)))
          (fun r t => r = none →
            PE ubc Γ_s s_s p_s ((Eb IDX).set (nm "outer") (.val (.word O))) (FL2 O) t) :=
        Band6.inv_of_hoareG (hassignU hH (by simp (config := {decide := true}) [Eb, E0, Env.set]))
      intro s' hs' hP ht hr; exact ⟨hset s' hs' hP.2 ht hr, hcapPost s' hs' hP ht hr⟩
    have hA2 : HoareG σ guestCtx (PE ubc Γ_s s_s p_s ((Eb IDX).set (nm "outer") (.val (.word O))) (FL2 O))
        (.assign .local (nm "i") (cw 0))
        (RR ubc Γ_s s_s p_s (LE (EL2 (Eb IDX) O (BitVec.ofNat 64 0)) (FL2 O))) := by
      refine hoareG_conseq (hassignT hH (fun v => v = .val (.word (BitVec.ofNat 64 0))) ?_)
        (fun _ _ h => h) (fun r t _ _ hq => rr_mono (fun Γ t ⟨v', hv', hl⟩ => by subst hv'; exact hl) hq)
      intro Γ s' v hP hv; rw [ev_cw] at hv; exact (Option.some.inj hv).symm
    refine amhp_seq (R := fun s =>
      PE ubc Γ_s s_s p_s (EL2 (Eb IDX) O (BitVec.ofNat 64 0)) (FL2 O) s ∧
        BoundedInitializedLoop.LocalCap (nm "cap") X s)
      amhp_assign_local ?_ ?_
    · intro s' hs' hP ht hr
      exact ⟨Band6.inv_of_hoareG hA2 s' hs' hP.1 ht hr,
        BuilderTableLocalFacts.local_cap_kept (keeps_assign .local _ (Or.inr (by decide))) hP.2 (Or.inl hr)⟩
    refine amhp_seq (R := fun _ => True)
      (c_loop2_amhp_X Ent_s hgs (IDX := IDX) (E := Eb IDX) ?_ ?_ O hXlt hOFP_s)
      (fun s _ _ _ _ => trivial) amhp_return
    · intro x hx
      simp only [ubNames4, ubNames3, List.mem_cons, List.not_mem_nil, or_false] at hx
      rcases hx with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
        simp (config := {decide := true}) [Eb, E0, Env.set]
    · simp (config := {decide := true}) [Eb, Env.set]
  exact hmain s_s hs_s ⟨rfl, Γ_s, ⟨Struct.trk_refl hG_s hp_s, fun _ _ => rfl⟩, hLL_s, ⟨S_s, hS_s, hSb_s, hSt_s⟩⟩ hg_s

theorem c_rest_amhp (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) (IDX : BitVec 64) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 (Eb IDX) (fun _ => True)) ubRest bL2NTight bL2ATight := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold ubRest
  refine cdecEF_amhp hH (G := fun v Γ => ∃ O : BitVec 64, v = .val (.word O) ∧ FL2 O Γ) ?_ ?_
  · intro Γ s' v hP hv
    exact ts_slot Ent hP.1 (k := 4) (j := 32) (th := tHTt20) rfl (by decide) (by decide) hv
  · intro v s hs ⟨Γ, hIV, hLL, hFF⟩ hg
    obtain ⟨O, rfl, hO⟩ := hFF.2
    exact c_rest_body_amhp Ent hgs O s hs ⟨Γ, hIV, hLL, hO⟩ hg

private def EnsArg0 (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ ADDR : BitVec 64, vs[0]? = some (.val (.word ADDR)) ∧ EnsPreT [.val (.word ADDR)] s

private def BrcPreG (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ (Γ : Gam) (K E : BitVec 64),
    G guestC (guestHooksR (σ := σ)) Γ s ∧ BalNN s Γ ∧
    vs[0]? = some (.val (.word K)) ∧
    vs[2]? = some (.val (.word E)) ∧ 16 ≤ E.toNat ∧ E.toNat ≤ 4096

private theorem abc_cost_G : Inv.CalleeCostP σ guestCtx (nm "add_balance_change") EnsArg0 bAbcG := by
  have hH := guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, hA, -, -⟩ :=
    Spec.lookupCode_three code_add_balance_change (by decide) (by decide) (by decide) hl
  unfold bcBody bAbcG
  refine Band.costP_decCall (ens_cost_typed (σ := σ)) ?_ (funSpec_true _) ?_
  · rintro s _ ⟨hloc, ADDR, h0, Γ, p, hG, hp, hEa⟩ vs' hvs' cal'
    simp only [List.getElem?_cons_zero, Option.some.injEq] at h0; subst h0
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
    rw [evs_nil] at hr1; cases hr1
    have hA' : ev s (lv (nm "addr")) = some (.val (.word ADDR)) := by rw [ev_lv, hloc]; exact hA
    rw [hA'] at ha1; cases ha1
    obtain ⟨A0, hA0, hbal, hsk⟩ := hEa
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hA0; subst hA0
    exact ⟨Γ, p, Struct.G_congr (s := s) hH rfl rfl rfl rfl hG, (Frames.ptrsOf_congr rfl).trans hp,
      ADDR, rfl, hbal, hsk⟩
  · intro _ _ _ _ _ _ _ _ _ _ _
    refine Band.costP_decCall Band6.upsert40_callee ?_ (funSpec_true _) ?_
    · intro s _ _ vs' hvs' _
      obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
      obtain ⟨_, r2, rfl, h2, -⟩ := evs_cons_inv h1
      rw [ev_cw] at h2; cases h2
      rfl
    · intro _ _ _ _ _ _ _ _ _ _ _
      exact Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_return _))

private theorem acc_cost_G : Inv.CalleeCostP σ guestCtx (nm "add_code_change") EnsArg0 bAccG := by
  have hH := guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, D, rfl, -, -, -, -, hA, -, -, -⟩ :=
    InitECandidate.Solver.MemSafe.Bn.lookupCode_four code_add_code_change (by decide) hl
  unfold ccBody bAccG
  refine Band.costP_decCall (ens_cost_typed (σ := σ)) ?_ (funSpec_true _) ?_
  · rintro s _ ⟨hloc, ADDR, h0, Γ, p, hG, hp, hEa⟩ vs' hvs' cal'
    simp only [List.getElem?_cons_zero, Option.some.injEq] at h0; subst h0
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
    rw [evs_nil] at hr1; cases hr1
    have hA' : ev s (lv (nm "addr")) = some (.val (.word ADDR)) := by rw [ev_lv, hloc]; exact hA
    rw [hA'] at ha1; cases ha1
    obtain ⟨A0, hA0, hbal, hsk⟩ := hEa
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hA0; subst hA0
    exact ⟨Γ, p, Struct.G_congr (s := s) hH rfl rfl rfl rfl hG, (Frames.ptrsOf_congr rfl).trans hp,
      ADDR, rfl, hbal, hsk⟩
  · intro _ _ _ _ _ _ _ _ _ _ _
    refine Band.costP_decCall (Band6.upsertK_callee (k := 24) (by decide) (by decide)) ?_ (funSpec_true _) ?_
    · intro s _ _ vs' hvs' _
      obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
      obtain ⟨_, r2, rfl, h2, -⟩ := evs_cons_inv h1
      rw [ev_cw] at h2; cases h2
      rfl
    · intro _ _ _ _ _ _ _ _ _ _ _
      exact Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _)))

private def ncLoopBodyT : ProgHOL 64 :=
  .seq (.ite (.cmp .equal (.load .one ncEl) (lv (nm "idx")))
    (.seq (.ite (.cmp .lower (.load .one ncEl8) (lv (nm "new_nonce")))
      (.store ncEl8 (lv (nm "new_nonce"))) .skip) (.return (cw 0))) .skip)
    (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))

private theorem nc_loop_hitT {t : PanSemStateFiniteExact 64 σ} (ht : InCtx t guestCtx)
    (hc : Completes t ncLoopBodyT) :
    ∃ R I : BitVec 64, t.locals.lookup (nm "p") = some (.val (.word R)) ∧
      t.locals.lookup (nm "i") = some (.val (.word I)) ∧
      Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 16) := by
  unfold ncLoopBodyT at hc
  have hnc : NoCont σ (.ite (.cmp .equal (.load .one ncEl) (lv (nm "idx")))
      (.seq (.ite (.cmp .lower (.load .one ncEl8) (lv (nm "new_nonce")))
        (.store ncEl8 (lv (nm "new_nonce"))) .skip) (.return (cw 0))) .skip) :=
    noCont_ite (noCont_seq (noCont_ite (noCont_store _ _) noCont_skip) (noCont_return _)) noCont_skip
  have h1 := seq_completes hnc hc
  rw [evaluateHOLFiniteState_eq_evaluate_def] at h1
  dsimp only at h1
  split at h1
  · rename_i w hce
    obtain ⟨w1, -, hw1, -, -⟩ := ev_cmp_inv hce
    obtain ⟨w0, hw, hm, -⟩ := ev_load_one hw1
    unfold ncEl at hw
    obtain ⟨R, y, hR, hy, hRy⟩ := Spec.Inv.ev_add2_inv hw
    cases hRy
    obtain ⟨I, E, hI, hE, hIE⟩ := Spec.Inv.ev_mul2_inv hy
    cases hIE
    rw [ev_cw] at hE; cases hE
    exact ⟨R, I, hR, hI, Or.inl (ht.2.1 ▸ hm)⟩
  · simp at h1

private theorem nc_while_costT :
    Cost σ guestCtx ncLoop (((2 ^ 35 + 8) / 16 + 2) * (0 + 1)) := by
  have hBody : Cost σ guestCtx ncLoopBodyT 0 := by
    unfold ncLoopBodyT
    exact (cost_seq (cost_ite (cost_seq (cost_ite (cost_store _ _) cost_skip) (cost_return _)) cost_skip)
      (cost_assign _ _ _)).mono (by omega)
  have hKeepP : keepsB (nm "p") ncLoopBodyT = true := by decide_cbv
  have hStepI : stepsB (nm "i") true ncLoopBodyT = true := by decide_cbv
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  let Lw := L + alignSlack 64
  let addr := AddrDec.strideAddr (σ := σ) (nm "p") (nm "i") 16
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match addr s with
    | some w => if (w - lo).toNat < Lw then (Lw - 1 - (w - lo).toNat) / 16 + 1 else 0
    | none => 0
  have hLw : Lw ≤ 2 ^ 35 + 8 := by simp only [Lw]; rw [hsl]; omega
  apply Inv.cost_of_costP_true
  change Inv.CostP σ guestCtx (fun _ => True) (.while (.cmp .less (lv (nm "i")) (lv (nm "n"))) ncLoopBodyT) _
  refine Inv.CostP.mono (Inv.costP_while μ ((2 ^ 35 + 8) / 16 + 1) (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost hBody) (fun _ _ _ _ _ => trivial) ?_ ?_) (by omega)
  · intro s _ _ _
    simp only [μ]; split
    · rename_i w _; split
      · rename_i hlt
        have : (Lw - 1 - (w - lo).toNat) / 16 ≤ (2 ^ 35 + 8) / 16 := Nat.div_le_div_right (by omega)
        omega
      · exact Nat.zero_le _
    · exact Nat.zero_le _
  · intro m s hs ⟨_, _, hm⟩ _ hcomp
    obtain ⟨R, I, hR, hI, hhit⟩ := nc_loop_hitT hs hcomp
    have hw0 : addr s = some (R + I * BitVec.ofNat 64 16) := by
      unfold addr AddrDec.strideAddr wordLocal; rw [hR, hI]
    have hoff := hit_offset hdom hLs hhit
    have hI' := stepsB_sound (σ := σ) (nm "i") true ncLoopBodyT hStepI s I hI hcomp
    have hR' := keepsB_sound (σ := σ) (nm "p") ncLoopBodyT hKeepP s
      (by rcases hcomp with h | h <;> simp [LoopExit, h])
    have hw1 : addr (evaluateHOLFiniteState s ncLoopBodyT).2 =
        some ((R + I * BitVec.ofNat 64 16) + BitVec.ofNat 64 16) := by
      unfold addr AddrDec.strideAddr wordLocal
      rw [hR', hR, hI']; simp only [stepFun, if_true]
      congr 1; rw [BitVec.add_mul, BitVec.add_assoc]; congr 2
    rw [← hm]; simp only [μ, hw0, hw1]; rw [if_pos hoff]
    set w := R + I * BitVec.ofNat 64 16
    have e : w + BitVec.ofNat 64 16 - lo = (w - lo) + BitVec.ofNat 64 16 := by bv_omega
    have hadd_lt : (w - lo).toNat + 16 < 2 ^ 64 := by unfold addrStepMax at hL; omega
    have htoNat : (w + BitVec.ofNat 64 16 - lo).toNat = (w - lo).toNat + 16 := by
      rw [e, BitVec.toNat_add]; simp only [BitVec.toNat_ofNat]; omega
    split
    · rename_i hlt
      rw [htoNat] at hlt ⊢
      have hge : 16 ≤ Lw - 1 - (w - lo).toNat := by omega
      have hsub : Lw - 1 - ((w - lo).toNat + 16) = (Lw - 1 - (w - lo).toNat) - 16 := by omega
      rw [hsub]
      have h1 : ((Lw - 1 - (w - lo).toNat) - 16 + 16) / 16 =
          ((Lw - 1 - (w - lo).toNat) - 16) / 16 + 1 := Nat.add_div_right _ (by omega)
      rw [Nat.sub_add_cancel hge] at h1
      omega
    · exact Nat.succ_pos _

private theorem anc_cost_G : Inv.CalleeCostP σ guestCtx (nm "add_nonce_change") EnsArg0 bAncG := by
  have hH := guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, hA, -, -⟩ :=
    Spec.lookupCode_three code_add_nonce_change (by decide) (by decide) (by decide) hl
  have cPush : CalleeCost σ guestCtx (nm "lst_push") Band6.bLstPush :=
    calleeCost_of_tbl (Walk.HChunk.hd23B_sound (σ := σ)).1 rfl
  unfold ncBody ncRest ncTail bAncG
  refine Band.costP_decCall (ens_cost_typed (σ := σ)) ?_ (funSpec_true _) ?_
  · rintro s _ ⟨hloc, ADDR, h0, Γ, p, hG, hp, hEa⟩ vs' hvs' cal'
    simp only [List.getElem?_cons_zero, Option.some.injEq] at h0; subst h0
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
    rw [evs_nil] at hr1; cases hr1
    have hA' : ev s (lv (nm "addr")) = some (.val (.word ADDR)) := by rw [ev_lv, hloc]; exact hA
    rw [hA'] at ha1; cases ha1
    obtain ⟨A0, hA0, hbal, hsk⟩ := hEa
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hA0; subst hA0
    exact ⟨Γ, p, Struct.G_congr (s := s) hH rfl rfl rfl rfl hG, (Frames.ptrsOf_congr rfl).trans hp,
      ADDR, rfl, hbal, hsk⟩
  · intro _ _ _ _ _ _ _ _ _ _ _
    exact Inv.costP_of_cost (cost_dec (cost_dec (cost_dec (cost_dec (cost_seq nc_while_costT
      (cost_decCall cPush (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _)))))))))

private theorem brc_cost_G : Inv.CalleeCostP σ guestCtx (nm "bal_remove_change") BrcPreG bBrcG := by
  have hH := guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, D, rfl, -, -, -, -, hA, -, hC, -⟩ :=
    InitECandidate.Solver.MemSafe.Bn.lookupCode_four code_bal_remove_change (by decide) hl
  unfold rcBody bBrcG
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_ (funSpec_true _) ?_
  · rintro s _ ⟨hloc, Γ, K, E, hG, ⟨T0, hT0, hT0t, hbal⟩, h0, h2, h1, h2'⟩ vs' hvs' cal'
    simp only [List.getElem?_cons_zero, Option.some.injEq] at h0; subst h0
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    have hbal' : s.globals.lookup (nm "bal_accounts") = some (.val (.word T0.base)) :=
      AllocImpl.lookup_of_gword hbal
    change ev s (gv (nm "bal_accounts")) = some a1 at ha1
    rw [HtabEntries.ev_gv hbal'] at ha1; cases ha1
    have hA' : ev s (lv (nm "addr")) = some (.val (.word K)) := by rw [ev_lv, hloc]; exact hA
    rw [hA'] at ha2; cases ha2
    have hG' : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s cal') :=
      Struct.G_congr (s := s) hH rfl rfl rfl rfl hG
    exact Htab.findPre_of_G (htabHooks_guestR (σ := σ)) hG' (by simpa using hT0) rfl
      (by rw [hT0t]; exact Hooks.hkOf_of_tab (by decide))
  · rintro s _ ⟨hloc, -, -, E, -, -, -, h2, h1, h2'⟩ _ _ _ v st _ _ _
    simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at h2; subst h2
    refine Inv.CostP.pre (P := fun t => ∃ E' : BitVec 64,
      t.locals.lookup (nm "esz") = some (.val (.word E')) ∧ 16 ≤ E'.toNat ∧ E'.toNat ≤ 4096) ?_ ?_
    · refine Inv.costP_seq (R := fun t => ∃ E' : BitVec 64,
        t.locals.lookup (nm "esz") = some (.val (.word E')) ∧ 16 ≤ E'.toNat ∧ E'.toNat ≤ 4096)
        (Inv.CostP.mono (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)) (by omega)) ?_ ?_
      · intro t _ ⟨E', hE', ha, hb⟩ _ hn
        exact ⟨E', (keepsB_sound (σ := σ) (nm "esz") _ (by decide_cbv) t (Or.inl hn)).trans hE', ha, hb⟩
      · refine Inv.costP_seq (R := fun _ => True) (Inv.costP_callD (InitECandidate.Solver.BalR.blr_calleeK_fast 16 (by decide)) ?_)
          (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
        rintro t _ ⟨E', hE', ha, hb⟩ vs' he _
        obtain ⟨va, vb, vc, rfl, _, hb', _⟩ := Mpt.Leaves.evs_three_inv' he
        have : ev t (lv (nm "esz")) = some (.val (.word E')) := hE'
        rw [this] at hb'; cases hb'
        exact ⟨E', rfl, ha, hb⟩
    · rintro t _ rfl
      exact ⟨E, by rw [lk_set_ne _ _ (by decide), hloc]; exact hC, h1, h2'⟩

private theorem reqGcM6 {Γ : Gam} {t : State σ} (F : UbF Γ t) :
    ReqOK M6.GetAcctG.gcCaps t Γ := by
  have hga : ∀ c ∈ M6.GetAcctG.gaCaps, c.g = anyG := by decide
  intro c hc hne
  rcases List.mem_cons.mp hc with rfl | hrest
  · obtain ⟨o, ho, hty, hg⟩ := nn_of_gf F.sk
    exact ⟨o, ho, hty, hg⟩
  · exact absurd (hga c hrest) hne

private theorem c_ub_eq_tight (Ent : UbEnt Γ0 s0 p0) {E : Env} {F : Gam → Prop} (hF : MonoF F)
    {b IDX A B C D N w0 : BitVec 64}
    (hadr : E (nm "addr") = some (.val (.word b)))
    (hidx : E (nm "idx") = some (.val (.word IDX)))
    (hpb : E (nm "post_bal") = some (wv [A, B, C, D]))
    (hpn : E (nm "post_nonce") = some (.val (.word N)))
    (heq : E (nm "eq") = some (.val (.word w0)))
    (hk : ∀ Γ, F Γ → SrcKey Γ b 20 tHTd20) :
    Inv.CostP σ guestCtx (PE ubc Γ0 s0 p0 E F) ubEq bEqTight := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hF' := Rec.foldOK_guestR (σ := σ)
  unfold ubEq bEqTight
  -- 1. balance branch
  refine Inv.costP_seq (R := PE ubc Γ0 s0 p0 E F) ?_
    (inv_of_hoareG (ub_bal Ent hF (envLe_refl E) (fun _ h => h) hadr hidx hpb hk)) ?_
  · refine Inv.CostP.mono (Inv.costP_ite (Ba := 1 + bAbcG + 0) (Bb := 1 + bBrcG + 0) ?_ ?_) (by have : bBrcG ≤ bAbcG := (by decide_cbv); exact Nat.max_le.mpr ⟨le_rfl, by omega⟩)
    · refine Inv.costP_callD (abc_cost_G (σ := σ)) ?_
      rintro s _ ⟨⟨Γ, hIV, hLL, hFF⟩, -⟩ vs hvs cal
      have hvs' := evs_det hvs (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hadr) (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hidx)
        (evs_cons_mk (le_ev' ⟨hLL, hFF⟩ hpb) evs_nil)))
      subst hvs'
      obtain ⟨p1, hp1, -⟩ := id hIV.1
      have hG1 := Struct.trk_G hIV.1
      exact ⟨b, rfl, Γ, p1, Struct.G_congr (s := s) hH rfl rfl rfl rfl hG1,
        (Frames.ptrsOf_congr rfl).trans hp1, b, rfl, (ub_facts Ent hIV).balNN, hk Γ hFF⟩
    · refine Inv.costP_callD (brc_cost_G (σ := σ)) ?_
      rintro s _ ⟨⟨Γ, hIV, hLL, hFF⟩, -⟩ vs hvs cal
      have hvs' := evs_det hvs (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hadr) (evs_cons_mk (ev_cw _ 16)
        (evs_cons_mk (ev_cw _ 40) (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hidx) evs_nil))))
      subst hvs'
      exact ⟨Γ, b, BitVec.ofNat 64 40, Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1),
        (ub_facts Ent hIV).balNN, rfl, rfl, by decide, by decide⟩
  -- 2. nonce branch
  refine Inv.costP_seq (R := PE ubc Γ0 s0 p0 E F) ?_
    (inv_of_hoareG (ub_nonce Ent hF (envLe_refl E) (fun _ h => h) hadr hidx hpn hk)) ?_
  · refine Inv.CostP.mono (Inv.costP_ite (Ba := 1 + bAncG + 0) (Bb := 1 + bBrcG + 0) ?_ ?_) (by have : bBrcG ≤ bAncG := (by decide_cbv); exact Nat.max_le.mpr ⟨le_rfl, by omega⟩)
    · refine Inv.costP_callD (anc_cost_G (σ := σ)) ?_
      rintro s _ ⟨⟨Γ, hIV, hLL, hFF⟩, -⟩ vs hvs cal
      have hvs' := evs_det hvs (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hadr) (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hidx)
        (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hpn) evs_nil)))
      subst hvs'
      obtain ⟨p1, hp1, -⟩ := id hIV.1
      have hG1 := Struct.trk_G hIV.1
      exact ⟨b, rfl, Γ, p1, Struct.G_congr (s := s) hH rfl rfl rfl rfl hG1,
        (Frames.ptrsOf_congr rfl).trans hp1, b, rfl, (ub_facts Ent hIV).balNN, hk Γ hFF⟩
    · refine Inv.costP_callD (brc_cost_G (σ := σ)) ?_
      rintro s _ ⟨⟨Γ, hIV, hLL, hFF⟩, -⟩ vs hvs cal
      have hvs' := evs_det hvs (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hadr) (evs_cons_mk (ev_cw _ 24)
        (evs_cons_mk (ev_cw _ 16) (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hidx) evs_nil))))
      subst hvs'
      exact ⟨Γ, b, BitVec.ofNat 64 16, Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1),
        (ub_facts Ent hIV).balNN, rfl, rfl, by decide, by decide⟩
  -- 3. memeq(..., 32)
  refine Inv.costP_seq (R := PE ubc Γ0 s0 p0 (E.erase (nm "eq")) F) ?_
    (inv_of_hoareG (ub_memeq Ent hF heq)) ?_
  · refine Inv.costP_call (Copy.Tiny.memeq_tiny (M := 32) (by decide)) ?_ (fun _ _ _ _ h => by cases h)
    intro s _ _ vs hvs _
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs
    obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨_, r3, rfl, h3, h4⟩ := evs_cons_inv h2
    rw [evs_nil] at h4; cases h4
    rw [ev_cw] at h3; cases h3
    exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
  -- 4. code branch
  have hadr' : (E.erase (nm "eq")) (nm "addr") = some (.val (.word b)) := by
    rw [env_erase_ne _ (by decide)]; exact hadr
  have hidx' : (E.erase (nm "eq")) (nm "idx") = some (.val (.word IDX)) := by
    rw [env_erase_ne _ (by decide)]; exact hidx
  refine Inv.CostP.mono (Inv.costP_ite (Ba := 1 + M6.GetAcctG.bGcG + (1 + bAccG + 0)) (Bb := 1 + bBrcG + 0) ?_ ?_) (by have : bBrcG ≤ bAccG := (by decide_cbv); exact Nat.max_le.mpr ⟨le_rfl, by omega⟩)
  · unfold ubCode
    refine Band.costP_decCall (M6.GetAcctG.get_code_cost_G (σ := σ)) ?_
      (FunSpec.and (sumRel_fun (sa_of_cs (gc_cs (σ := σ)))) (FunSpec.and (Frames.funSpec_dom _)
        (funSpec_bal_gw4 hF'.hX (f := nm "get_code") (by decide_cbv)))) ?_
    · rintro s _ ⟨⟨Γ, hIV, hLL, hFF⟩, -⟩ vs hvs cal
      obtain ⟨a1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
      obtain ⟨a2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
      rw [evs_nil] at hr2; cases hr2
      obtain ⟨p1, hp1, -⟩ := id hIV.1
      have hG1 := Struct.trk_G hIV.1
      exact ⟨Γ, p1, Struct.G_congr (s := s) hH rfl rfl rfl rfl hG1,
        (Frames.ptrsOf_congr rfl).trans hp1, argsOK_allAny (by simp [M6.GetAcctG.gcSig]) rfl,
        reqGcM6 (ub_facts Ent hIV)⟩
    · rintro s _ ⟨⟨Γ, hIV, hLL, hFF⟩, -⟩ vs hvs cal v st ⟨hS, ⟨hd, hbe⟩, hgw⟩ _ hsh
      obtain ⟨a1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
      obtain ⟨a2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
      rw [evs_nil] at hr2; cases hr2
      obtain ⟨p1, hp1, -⟩ := id hIV.1
      obtain ⟨Γ1, pp, pp', hc, -, hT2⟩ := call_cs hH hIV.1 Ent.hord Ent.hL (sg := Bal.gcSig)
        (Pre := fun _ s Γ => ReqOK Bal.gcCaps s Γ) (PW' := fun _ s Γ a => CapPW Bal.gcCaps s Γ a)
        (Q := fun _ _ _ _ _ _ => True) (vs := [a1, a2]) (r := .returned v) (callee := cal) (st := st)
        hS (by simp [Good]) (by simp [Abortive]) ⟨p1, hp1, argsOK_allAny (by simp [Bal.gcSig]) rfl⟩
        (ub_facts Ent hIV).reqGc (fun g _ => by simp [Bal.gcSig])
        (fun a h => absurd h (argCells_noBuf (by simp [Bal.gcSig])))
        (cpw_sub ubc_sub_gc hIV.1 Ent.hord Ent.hL) hd hbe
      have hIV1 : IV ubc Γ0 s0 p0 Γ1 (setVarHOLFinite (nm "code") v { st with locals := s.locals }) :=
        ⟨Struct.trk_congr hH hT2 rfl rfl rfl rfl, fun g hg => (hgw g hg).trans (hIV.2 g hg)⟩
      have hFF1 : F Γ1 := hF Γ Γ1 hc.2.2.2.1 hFF
      have hA1 : (setVarHOLFinite (nm "code") v { st with locals := s.locals }).locals.lookup (nm "addr") =
          some (.val (.word b)) := (lk_set_ne _ _ (by decide)).trans (hLL _ _ hadr')
      refine Inv.costP_callD (acc_cost_G (σ := σ)) ?_
      rintro u _ rfl vs' hvs' cal'
      obtain ⟨x1, rx, rfl, hx1, -⟩ := evs_cons_inv hvs'
      rw [show ev _ (lvv "addr") = some (.val (.word b)) from by unfold lvv; rw [ev_lv]; exact hA1] at hx1
      cases hx1
      obtain ⟨p2, hp2, -⟩ := id hIV1.1
      exact ⟨b, rfl, Γ1, p2, Struct.G_congr hH rfl rfl rfl rfl (Struct.trk_G hIV1.1),
        (Frames.ptrsOf_congr rfl).trans hp2, b, rfl, (ub_facts Ent hIV1).balNN, hk Γ1 hFF1⟩
  · refine Inv.costP_callD (brc_cost_G (σ := σ)) ?_
    rintro s _ ⟨⟨Γ, hIV, hLL, hFF⟩, -⟩ vs hvs cal
    have hvs' := evs_det hvs (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hadr') (evs_cons_mk (ev_cw _ 32)
      (evs_cons_mk (ev_cw _ 24) (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hidx') evs_nil))))
    subst hvs'
    exact ⟨Γ, b, BitVec.ofNat 64 24, Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1),
      (ub_facts Ent hIV).balNN, rfl, rfl, by decide, by decide⟩

private theorem c_ub_post_tight (Ent : UbEnt Γ0 s0 p0) {E : Env} {F : Gam → Prop} (hF : MonoF F)
    {b IDX A B C D N : BitVec 64}
    (hadr : E (nm "addr") = some (.val (.word b)))
    (hidx : E (nm "idx") = some (.val (.word IDX)))
    (hpb : E (nm "post_bal") = some (wv [A, B, C, D]))
    (hpn : E (nm "post_nonce") = some (.val (.word N)))
    (hpch : E (nm "post_ch") = none)
    (heqN : E (nm "eq") = none)
    (hk : ∀ Γ, F Γ → SrcKey Γ b 20 tHTd20) :
    Inv.CostP σ guestCtx (PE ubc Γ0 s0 p0 E F) ubPost (0 + (1 + 0 + bEqTight)) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hF' := Rec.foldOK_guestR (σ := σ)
  unfold ubPost
  refine Inv.costP_seq (R := fun t => ∃ Γ, PI ubc Γ0 s0 p0 (fun Γ t => ∃ x, LE (Emid E x) F Γ t) Γ t)
    (Inv.CostP.mono (Inv.costP_of_cost (cost_ite (by unfold ubAssigns; exact cost_seq (cost_assign _ _ _) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))) cost_skip)) (by omega)) ?_ ?_
  · refine inv_of_hoareG (hoareG_ite (hoareG_pre (ub_assigns hF hpch) (fun s _ h => h.1)) (hoareG_pre ?_ (fun s _ h => h.1)))
    refine hoareG_skip fun t _ ⟨Γ, hIV, hl⟩ => Or.inl ⟨rfl, Γ, hIV, (A, B, C, D, N), ?_⟩
    have : Emid E (A, B, C, D, N) = E := env_reset (by decide) hpb hpn
    rw [this]; exact hl
  · intro s hs ⟨Γ, hIV, ⟨A', B', C', D', N'⟩, hLL, hFF⟩ hg
    let E1 := Emid E (A', B', C', D', N')
    suffices H : Inv.CostP σ guestCtx (PE ubc Γ0 s0 p0 E1 F)
        (.decCall (nm "eq") .one (nm "u256_eq") [lvv "pre_bal", lvv "post_bal"] ubEq) (1 + 0 + bEqTight) from
      H s hs ⟨Γ, hIV, hLL, hFF⟩ hg
    refine Band.costP_decCall (Pre := fun _ _ => True)
      (Inv.calleeCostP_of_calleeCost (CompactCostReplay.accepted (f := nm "u256_eq") (B := 0) (by decide_cbv)))
      (fun _ _ _ _ _ _ => trivial)
      (FunSpec.and (sumRel_fun (sa_of_cs (u256_cs (σ := σ)))) (FunSpec.and (Frames.funSpec_dom _)
        (funSpec_bal_gw4 hF'.hX (f := nm "u256_eq") (by decide_cbv)))) ?_
    intro s1 _ ⟨Γ1, hIV1, hLL1, hFF1⟩ vs1 hvs1 cal1 v1 st1 ⟨hS1, ⟨hd1, hbe1⟩, hgw1⟩ _ hsh1
    obtain ⟨a1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs1
    obtain ⟨a2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    obtain ⟨p1, hp1, -⟩ := id hIV1.1
    obtain ⟨Γ2, pp, pp', hc2, -, hT2⟩ := call_cs hH hIV1.1 Ent.hord Ent.hL (sg := u256Sg)
      (Pre := fun _ s Γ => ReqOK ([] : List Cap) s Γ) (PW' := fun _ s Γ a => CapPW ([] : List Cap) s Γ a)
      (Q := fun _ _ _ _ _ _ => True) (vs := [a1, a2]) (r := .returned v1) (callee := cal1) (st := st1)
      hS1 (by simp [Good]) (by simp [Abortive]) ⟨p1, hp1, argsOK_allAny (by simp [u256Sg]) rfl⟩
      reqNil (fun g _ => by simp [u256Sg]) (fun a h => absurd h (argCells_noBuf (by simp [u256Sg])))
      (cpw_sub (cs' := []) (by simp) hIV1.1 Ent.hord Ent.hL) hd1 hbe1
    obtain ⟨w0, rfl⟩ := val_of_shapeEq_one' hsh1
    have hIV2 : IV ubc Γ0 s0 p0 Γ2 (setVarHOLFinite (nm "eq") (.val (.word w0)) { st1 with locals := s1.locals }) :=
      ⟨Struct.trk_congr hH hT2 rfl rfl rfl rfl, fun g hg => (hgw1 g hg).trans (hIV1.2 g hg)⟩
    have hLL2 : ∀ x w, (E1.set (nm "eq") (.val (.word w0))) x = some w →
        (setVarHOLFinite (nm "eq") (.val (.word w0)) { st1 with locals := s1.locals }).locals.lookup x = some w := by
      intro x w hx
      by_cases hxe : x = nm "eq"
      · subst hxe; simp only [Env.set, beq_self_eq_true, ↓reduceIte, Option.some.injEq] at hx
        subst hx; exact lk_set_self _ _ _
      · rw [env_set_ne _ _ hxe] at hx
        exact (lk_set_ne _ _ (Ne.symm hxe)).trans (hLL1 x w hx)
    refine (c_ub_eq_tight Ent hF (E := E1.set (nm "eq") (.val (.word w0)))
      (b := b) (IDX := IDX) (A := A') (B := B') (C := C') (D := D') (N := N') (w0 := w0)
      ?_ ?_ ?_ ?_ ?_ hk).pre (fun t _ ht => by subst ht; exact ⟨Γ2, hIV2, hLL2, hF Γ1 Γ2 hc2.2.2.2.1 hFF1⟩)
    all_goals simp (config := {decide := true}) [E1, Emid, Env.set, hadr, hidx]

private theorem c_l1_body_tight (Ent : UbEnt Γ0 s0 p0) (IDX AW CW IW : BitVec 64) :
    Inv.CostP σ guestCtx (PE ubc Γ0 s0 p0 (EL IDX AW CW IW) (FL AW)) ubL1Body bL1Tight := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hF' := Rec.foldOK_guestR (σ := σ)
  unfold ubL1Body bL1Tight
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (CompactCostReplay.accepted (f := nm "htab_item") (B := 0) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial)
    (FunSpec.and (sumRel_fun (sumSpec_htab_item_src (σ := σ))) (FunSpec.and (Frames.funSpec_dom _)
      (funSpec_bal_gw4 hF'.hX (f := nm "htab_item") (by decide_cbv)))) ?_
  intro s _ ⟨Γ, hIV, hLL, hFF⟩ vs hvs callee v st ⟨hS, ⟨hd, hbe⟩, hgw⟩ _ hsh
  have hP : PI ubc Γ0 s0 p0 (LE (EL IDX AW CW IW) (FL AW)) Γ s := ⟨hIV, hLL, hFF⟩
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  have htw : (EL IDX AW CW IW) (nm "aw") = some (.val (.word AW)) := by simp (config := {decide := true}) [EL, Env.set]
  have hiw : (EL IDX AW CW IW) (nm "i") = some (.val (.word IW)) := by simp (config := {decide := true}) [EL, Env.set]
  unfold lvv at ha1 ha2
  rw [le_ev hP.2 htw] at ha1; rw [le_ev hP.2 hiw] at ha2; cases ha1; cases ha2
  obtain ⟨pT, hpT, -⟩ := id hP.1.1
  obtain ⟨S, hS0, hSb, hSt⟩ := hFF
  obtain ⟨Γ1, pp, pp', hc, hq, hT2⟩ := call_cs hH hP.1.1 Ent.hord Ent.hL (sg := itemSg) (Pre := ItemPre)
    (PW' := fun _ _ _ _ => False) (Q := ItemPost) (vs := [.val (.word AW), .val (.word IW)])
    (r := .returned v) (callee := callee) (st := st) hS (by simp [Good]) (by simp [Abortive])
    ⟨pT, hpT, argsOK_allAny (by simp [itemSg]) rfl⟩
    ⟨S, hS0, by rw [hSt]; decide, by rw [hSt]; decide, IW, by rw [hSb]⟩
    (fun g _ => by simp [itemSg]) (fun a h => absurd h (argCells_noBuf (by simp [itemSg])))
    (fun y _ h => absurd h id) hd hbe
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 3) (by
    have := (shapeEqHOL_eq_true _ _).mp hsh; exact (shapeEqHOL_eq_true _ _).mpr this)
  match ws, hws with
  | [a, b, c], _ =>
  have hx : Ext Γ Γ1 := hc.2.2.2.1
  obtain ⟨S', hS', hS'b, hS't, -⟩ := hx S hS0
  set u1 := setVarHOLFinite (nm "s") (wv [a, b, c]) { st with locals := s.locals }
  have hIV1 : IV ubc Γ0 s0 p0 Γ1 u1 :=
    ⟨Struct.trk_congr hH hT2 rfl rfl rfl rfl, fun g hg => (hgw g hg).trans (hIV.2 g hg)⟩
  have hLL1 : ∀ x w, ((EL IDX AW CW IW).set (nm "s") (wv [a, b, c])) x = some w → u1.locals.lookup x = some w := by
    intro x w hxw
    by_cases hxs : x = nm "s"
    · subst hxs; simp only [Env.set, beq_self_eq_true, ↓reduceIte, Option.some.injEq] at hxw
      subst hxw; exact lk_set_self _ _ _
    · rw [env_set_ne _ _ hxs] at hxw
      exact (lk_set_ne _ _ (Ne.symm hxs)).trans (hLL x w hxw)
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_assign _ _ _))
  refine Inv.CostP.mono (Inv.costP_ite (Ba := 1 + M6.GetAcctG2.bIsaG + (0 + (1 + 0 + bEqTight))) (Bb := 0) ?_ (Inv.costP_of_cost cost_skip)) (by omega)
  intro u hu ⟨hueq, hcnd⟩ hg
  subst hueq
  have hs_lk : u1.locals.lookup (nm "s") = some (wv [a, b, c]) := lk_set_self _ _ _
  have ha : a ≠ 0 := rf0_ne hs_lk hcnd
  have hq' := hq (wv [a, b, c]) rfl a b c rfl ha S' hS' (by simp [hS'b, hSb])
    (by rw [hS't, hSt]; decide) (by rw [hS't, hSt]; decide)
  rw [hS't, hSt] at hq'
  have hk1 : SrcKey Γ1 b 20 tHTd20 := hq'.2 20 tHTd20 (by decide) (by decide)
  have hk2 : SrcKey Γ1 b 20 tHTb20 := hq'.2 20 tHTb20 (by decide) (by decide)
  let E0 := (EL IDX AW CW IW).set (nm "s") (wv [a, b, c])
  let F1 : Gam → Prop := fun Γ' => SrcKey Γ' b 20 tHTd20 ∧ SrcKey Γ' b 20 tHTb20
  have hMF1 : MonoF F1 := fun _ _ hx' ⟨h1, h2⟩ => ⟨srcKey_ext hx' h1, srcKey_ext hx' h2⟩
  suffices H : Inv.CostP σ guestCtx (PE ubc Γ0 s0 p0 E0 F1) ubThen
      (1 + M6.GetAcctG2.bIsaG + (0 + (1 + 0 + bEqTight))) from
    H u1 hu ⟨Γ1, hIV1, hLL1, hk1, hk2⟩ hg
  unfold ubThen
  refine cdecE hH (G := fun v => v = .val (.word b)) ?_ ?_
  · intro Γ' s' v' hP' hv'
    have hs' : E0 (nm "s") = some (wv [a, b, c]) := env_set_self _ _ _
    have h1 : ev s' (.rfield 1 (lvv "s")) = some (.val (.word b)) :=
      ev_rfield_wv (ws := [a, b, c]) (le_ev' hP'.2 hs') (i := 1) (by simp)
    rw [h1] at hv'; exact (Option.some.inj hv').symm
  rintro _ rfl
  refine cdecU hH (by simp (config := {decide := true}) [E0, EL, Env.set]) ?_
  -- pre = idx_start_account(addr)
  refine Band.costP_decCall (M6.GetAcctG2.idx_start_account_cost_G (σ := σ)) ?_
    (FunSpec.and (sumRel_fun (sumSpec_idx_start_account (σ := σ))) (FunSpec.and (Frames.funSpec_dom _)
      (funSpec_bal_gw4 hF'.hX (f := nm "idx_start_account") (by decide_cbv)))) ?_
  · intro t3 _ ⟨Γ3, hIV3, hLL3, hFF3⟩ vs3 hvs3 cal3
    have haddr3 : t3.locals.lookup (nm "addr") = some (.val (.word b)) := hLL3 _ _ (env_set_self _ _ _)
    rw [evs_cons (by unfold lvv; rw [ev_lv]; exact haddr3) evs_nil] at hvs3; cases hvs3
    have hF3 := ub_facts Ent hIV3
    obtain ⟨p3, hp3, -⟩ := id hIV3.1
    exact ⟨Γ3, p3, Struct.G_congr (s := t3) hH rfl rfl rfl rfl (Struct.trk_G hIV3.1),
      (Frames.ptrsOf_congr rfl).trans hp3, argsOK_allAny (by simp [Bal.rprSig]) rfl,
      b, rfl, hF3.bsNN, hFF3.2, hF3.kb, hF3.ia⟩
  · intro t3 _ ⟨Γ3, hIV3, hLL3, hFF3⟩ vs3 hvs3 cal3 v3 st3 ⟨hS3, ⟨hd3, hbe3⟩, hgw3⟩ _ _
    have haddr3 : t3.locals.lookup (nm "addr") = some (.val (.word b)) := hLL3 _ _ (env_set_self _ _ _)
    rw [evs_cons (by unfold lvv; rw [ev_lv]; exact haddr3) evs_nil] at hvs3; cases hvs3
    obtain ⟨p3, hp3, -⟩ := id hIV3.1
    obtain ⟨Γ4, pp, pp', hc4, -, hT4⟩ := call_cs hH hIV3.1 Ent.hord Ent.hL (sg := Bal.rprSig)
      (Pre := Bal.IaPre) (PW' := fun _ s Γ a => CapPW Bal.idc s Γ a)
      (Q := Bal.B4Post) (vs := [.val (.word b)]) (r := .returned v3) (callee := cal3) (st := st3)
      hS3 (by simp [Good]) (by simp [Abortive]) ⟨p3, hp3, argsOK_allAny (by simp [Bal.rprSig]) rfl⟩
      (iaPre_of (ub_facts Ent hIV3) hFF3.2) (fun g _ => by simp [Bal.rprSig])
      (fun a h => absurd h (argCells_noBuf (by simp [Bal.rprSig])))
      (cpw_sub (fun c hc => ubc_sub_idc c hc) hIV3.1 Ent.hord Ent.hL) hd3 hbe3
    let E2 := E0.set (nm "addr") (.val (.word b))
    have hIV4 : IV ubc Γ0 s0 p0 Γ4 (setVarHOLFinite (nm "pre") v3 { st3 with locals := t3.locals }) :=
      ⟨Struct.trk_congr hH hT4 rfl rfl rfl rfl, fun g hg => (hgw3 g hg).trans (hIV3.2 g hg)⟩
    have hLL4 : ∀ x w, E2 x = some w → (setVarHOLFinite (nm "pre") v3 { st3 with locals := t3.locals }).locals.lookup x = some w := by
      intro x w hxw
      have hne : x ≠ nm "pre" := by rintro rfl; simp (config := {decide := true}) [E2, E0, EL, Bal.E0, Env.set] at hxw
      exact (lk_set_ne _ _ (Ne.symm hne)).trans (hLL3 x w hxw)
    refine Inv.CostP.pre (P := PE ubc Γ0 s0 p0 E2 F1) ?_
      (fun t _ ht => by subst ht; exact ⟨Γ4, hIV4, hLL4, hMF1 Γ3 Γ4 hc4.2.2.2.1 hFF3⟩)
    -- pre_bal, pre_nonce, pre_ch
    refine cdecU hH (by simp (config := {decide := true}) [E2, E0, EL, Env.set]) ?_
    refine cdecU hH (by simp (config := {decide := true}) [E2, E0, EL, Env.set]) ?_
    refine cdecU hH (by simp (config := {decide := true}) [E2, E0, EL, Env.set]) ?_
    -- post_bal = {0,0,0,0}
    refine cdecE hH (G := fun v => v = wv [BitVec.ofNat 64 0, BitVec.ofNat 64 0, BitVec.ofNat 64 0, BitVec.ofNat 64 0]) ?_ ?_
    · intro _ s' v' _ hv'
      obtain ⟨vs', rfl, hvs'⟩ := ev_rstruct_inv hv'
      obtain rfl := evs_det hvs' (evs_cons_mk (ev_cw _ 0) (evs_cons_mk (ev_cw _ 0)
        (evs_cons_mk (ev_cw _ 0) (evs_cons_mk (ev_cw _ 0) evs_nil))))
      rfl
    rintro _ rfl
    -- post_nonce = 0
    refine cdecE hH (G := fun v => v = .val (.word (BitVec.ofNat 64 0))) ?_ ?_
    · intro _ _ v' _ hv'
      rw [ev_cw] at hv'; exact (Option.some.inj hv').symm
    rintro _ rfl
    -- post_ch
    refine cdecU hH (by simp (config := {decide := true}) [E2, E0, EL, Env.set]) ?_
    refine c_ub_post_tight Ent hMF1 (b := b) (IDX := IDX)
      (A := BitVec.ofNat 64 0) (B := BitVec.ofNat 64 0) (C := BitVec.ofNat 64 0)
      (D := BitVec.ofNat 64 0) (N := BitVec.ofNat 64 0) ?_ ?_ ?_ ?_ ?_ ?_ (fun _ h => h.1)
    all_goals simp (config := {decide := true}) [E2, E0, EL, Env.set]

private theorem c_loop1_tight (Ent : UbEnt Γ0 s0 p0) (IDX AW CW : BitVec 64)
    (hCW : CW.toNat ≤ BuilderHeapCountFast.cap20) :
    Inv.CostP σ guestCtx (PE ubc Γ0 s0 p0 (EL IDX AW CW (BitVec.ofNat 64 0)) (FL AW)) ubLoop1
      ((BuilderHeapCountFast.cap20) * (bL1Tight + 1)) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold ubLoop1
  refine Inv.CostP.pre (BoundedInitializedLoop.costP_while_local_cap
    (I := fun s => ∃ IW, PE ubc Γ0 s0 p0 (EL IDX AW CW IW) (FL AW) s)
    (i := nm "i") (cap := nm "cap") (C := BuilderHeapCountFast.cap20) (body := ubL1Body)
    (fun s ⟨IW, h⟩ => ⟨IW, pe_clk hH h⟩)
    (fun s hs ⟨⟨IW, hpe⟩, _⟩ hg => c_l1_body_tight Ent IDX AW CW IW s hs hpe hg) ?_
    (noContB_sound _ (by decide_cbv)) (stepsB_sound (nm "i") true _ (by decide_cbv))
    (keepsB_sound (nm "cap") _ (by decide_cbv))) ?_
  · intro s hs ⟨⟨IW, hpe⟩, hc⟩ ht hr
    exact ⟨_, Band6.inv_of_hoareG (ub_l1_body Ent IDX AW CW IW) s hs hpe ht hr⟩
  · intro s _ h
    refine ⟨⟨_, h⟩, ⟨0, ?_, by decide⟩, ⟨CW, ?_, hCW⟩⟩
    · obtain ⟨Γ, hIV, hLL, hFF⟩ := h
      exact hLL (nm "i") _ (by simp (config := {decide := true}) [EL, Env.set])
    · obtain ⟨Γ, hIV, hLL, hFF⟩ := h
      exact hLL (nm "cap") _ (by simp (config := {decide := true}) [EL, Env.set])

theorem c_aw_amhp (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) (IDX A : BitVec 64) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 ((Eb IDX).set (nm "aw") (.val (.word A))) (FL A))
      (.dec (nm "cap") .one (ld1 (add2 (lvv "aw") 24))
        (.dec (nm "i") .one (cw 0) (.seq ubLoop1 ubRest))) bAWTightN bAWTightA := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  refine cdecE_amhp hH (G := fun v => ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ BuilderHeapCountFast.cap20) ?_ ?_
  · intro Γ s' v hP hv
    obtain ⟨S, hS, hSb, hSt⟩ := hP.2.2
    apply BuilderHeapCountFast.count_load_20 (Struct.trk_G hP.1.1) hS
      (by rw [hSt]; decide) (by rw [hSt]; decide) (by rw [hSt]; decide) ?_ hv
    rw [hSb]; exact le_ev hP.2 (env_set_self _ _ _)
  rintro v ⟨CW, rfl, hCW⟩
  refine cdecE_amhp hH (G := fun v => v = .val (.word (BitVec.ofNat 64 0))) ?_ ?_
  · intro Γ s' v hP hv; rw [ev_cw] at hv; exact (Option.some.inj hv).symm
  intro v hv; subst hv
  have hLoop1Am : AmortHp σ guestCtx (PE ubc Γ0 s0 p0 (EL IDX A CW (BitVec.ofNat 64 0)) (FL A))
      ubLoop1 ((BuilderHeapCountFast.cap20) * (bL1Tight + 1)) ((BuilderHeapCountFast.cap20) * (bL1Tight + 1)) := by
    refine amhp_of_cost (c_loop1_tight Ent IDX A CW hCW) fun s hs hpe hg hN => ?_
    obtain ⟨Γ, hIV, hLL, hFF⟩ := hpe
    obtain ⟨p1, hp1, -⟩ := id hIV.1
    have Ent_s : UbEnt Γ s p1 := by
      have F := ub_facts Ent hIV
      obtain ⟨q1, hq1, hord1, hL1, -⟩ := id (Struct.trk_G hIV.1)
      rw [hp1] at hq1; cases hq1
      exact ⟨hord1, hL1, F.bs, F.ts, F.ba, F.kb, F.ia, F.is, F.sk⟩
    have hres_s := ub_loop1 Ent_s IDX A CW s hs
      ⟨Γ, ⟨Struct.trk_refl (Struct.trk_G hIV.1) hp1, fun _ _ => rfl⟩, hLL, hFF⟩ hg
    rcases hN with hnone | ⟨vret, hvret⟩
    · rcases hres_s with ⟨-, Γs, hIVs, -⟩ | ⟨hne, -⟩
      · obtain ⟨ps, hps, hms, -⟩ := id hIVs.1
        rw [hpOf_of hp1, hpOf_of hps]; exact hms.1
      · exact absurd hnone hne
    · rcases hres_s with ⟨hnone, -⟩ | ⟨-, hq⟩
      · rw [hvret] at hnone; cases hnone
      · obtain ⟨-, Γs, hTrk⟩ := hq (.returned vret) hvret (by simp [Abortive])
        obtain ⟨ps, hps, hms, -⟩ := id hTrk
        rw [hpOf_of hp1, hpOf_of hps]; exact hms.1
  refine amhp_seq (R := fun t => ∃ IW, PE ubc Γ0 s0 p0 (EL IDX A CW IW) (FL A) t) hLoop1Am ?_ ?_
  · intro s hs hp ht hr
    obtain ⟨Γ, hIV, IW, hl⟩ := Band6.inv_of_hoareG (ub_loop1 Ent IDX A CW) s hs hp ht hr
    exact ⟨IW, Γ, hIV, hl⟩
  · refine AmortHp.pre (c_rest_amhp Ent hgs IDX) (fun s _ ⟨IW, Γ, hIV, hl⟩ => ⟨Γ, hIV, ?_⟩)
    refine le_mono ?_ (fun _ _ => trivial) hl
    intro x w h
    by_cases hx : x = nm "idx"
    · subst hx
      simp (config := {decide := true}) [Eb, Env.set] at h; subst h
      simp (config := {decide := true}) [EL, Env.set]
    · simp (config := {decide := true}) [Eb, E0, Env.set, hx] at h

theorem c_main_amhp (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 E0 (fun _ => True)) ubBody bAWTightN bAWTightA := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold ubBody
  refine cdecE_amhp hH (G := fun v => ∃ w : BitVec 64, v = .val (.word w)) ?_ ?_
  · intro Γ s' v hP hv; exact ev_gscalar (Struct.trk_G hP.1.1) (by decide) hv
  rintro v ⟨IDX, rfl⟩
  refine cdecEF_amhp hH (G := fun v Γ => ∃ A : BitVec 64, v = .val (.word A) ∧ FL A Γ) ?_ ?_
  · intro Γ s' v hP hv
    exact ts_slot Ent hP.1 (k := 2) (j := 16) (th := tHTh20) rfl (by decide) (by decide) hv
  · intro v s hs ⟨Γ, hIV, hLL, hFF⟩ hg
    obtain ⟨A, rfl, hA⟩ := hFF.2
    exact c_aw_amhp Ent hgs IDX A s hs ⟨Γ, hIV, hLL, hA⟩ hg

end ub_walk

/-- Precondition of `update_builder_from_tx` and `incorporate_tx_into_block` in `AmortCalleeHp` form. -/
def UbPreHp (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
    ArgsOK guestC Γ p biSig.params vs ∧ UbPre vs s Γ

/-- Pure-heap amortized `update_builder_from_tx` (`bAWTightN ≈ 4.86 × 10^19`, ZERO `hPotMax` per tx!). -/
theorem ub_amhp :
    AmortCalleeHp σ guestCtx (nm "update_builder_from_tx") UbPreHp bAWTightN bAWTightA := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, rfl⟩ := Band.lookupCode_nil code_update_builder_from_tx hl
  rintro s hs ⟨hloc, ⟨Γ, p, hG, hp, hargs, hpre⟩, _⟩ hg
  obtain ⟨-, hbs, hts, hba, hkb, hia, his, hsk⟩ := hpre
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG
  rw [hp] at hq0; cases hq0
  have Ent : UbEnt Γ s p := ⟨hord0, hL0, hbs, hts, hba, hkb, hia, his, hsk⟩
  exact c_main_amhp Ent Band6.hgs_R s hs
    ⟨Γ, ⟨Struct.trk_refl hG hp, fun g _ => rfl⟩, fun x w h => absurd h (by simp [E0]), trivial⟩ hg

/-- Pure-heap amortized `incorporate_tx_into_block` (`bIncTightN ≈ 4.86 × 10^19 + bMerge`). -/
theorem incorp_amhp :
    AmortCalleeHp σ guestCtx (nm "incorporate_tx_into_block") UbPreHp bIncTightN bIncTightA := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hMergeAm : AmortCalleeHp σ guestCtx (nm "merge_tx_into_block")
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p biSig.params vs ∧ MgPre vs s Γ)
      InitECandidate.Solver.Dst.MergeCost.bMerge InitECandidate.Solver.Dst.MergeCost.bMerge :=
    amhpCallee_of_cost (InitECandidate.Solver.Dst.MergeCost.callee_cost (σ := σ)) (fun _ _ h => h)
      (FunSpec.mono (hpMono_sumSpecA sumSpec_merge_tx_into_block) fun _ _ _ _ h hpre v hv => (h hpre v hv).1)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := Struct.lookupCode_zero code_incorporate_tx_into_block hl
  rintro s0 hs0 ⟨hloc, ⟨Γ0, p0, hG0, hp0, hargs, -, hbs, hts, hba, hkb, hia, his, hsk⟩, _⟩ hg
  obtain ⟨q, hq, hord, hL, -⟩ := id hG0
  rw [hp0] at hq; cases hq
  have Ent : UbEnt Γ0 s0 p0 := ⟨hord, hL, hbs, hts, hba, hkb, hia, his, hsk⟩
  let P : State σ → Prop := PE icc Γ0 s0 p0 E0 (fun _ => True)
  have hU : HoareG σ guestCtx P (callD (nm "update_builder_from_tx") [])
      (RR icc Γ0 s0 p0 (LE E0 (fun _ => True))) := by
    refine gstepE hH (sumSpec_update_builder_from_tx Band6.hgs_R) (by decide_cbv)
      (fun g _ => by simp [biSig]) Ent.hord Ent.hL (fun _ _ _ h => h) ?_
    intro Γ s hP vs hvs callee
    obtain rfl : vs = [] := by rw [evs_nil] at hvs; exact (Option.some.inj hvs).symm
    have F := ub_facts Ent hP.1
    exact hdata_any (sg := biSig) (Pre := UbPre) (PW' := fun _ s Γ a => UbPW s Γ a)
      (by simp [biSig]) rfl hP.1 ⟨rfl, F.bs, F.ts, F.ba, F.kb, F.ia, F.is, F.sk⟩
      (fun y hpc hy => cpw_ub_g icc_ks icc_ub hP.1.1 Ent.hord Ent.hL y hpc hy)
  have cu : AmortHp σ guestCtx P (callD (nm "update_builder_from_tx") []) (1 + bAWTightN) (1 + bAWTightA) := by
    refine amhp_callD (ub_amhp (σ := σ)) ?_
    intro s hs ⟨Γ, hIV, hLE⟩ vs hvs callee
    rw [evs_nil] at hvs; cases hvs
    obtain ⟨p, hp, _⟩ := id hIV.1
    have F := ub_facts Ent hIV
    refine ⟨Γ, p, MemSafe.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1),
      (Frames.ptrsOf_congr rfl).trans hp, ⟨rfl, fun i pt v hpt => by simp [biSig] at hpt⟩,
      ⟨rfl, F.bs, F.ts, F.ba, F.kb, F.ia, F.is, F.sk⟩⟩
  have cm : AmortHp σ guestCtx P (callD (nm "merge_tx_into_block") [])
      (1 + InitECandidate.Solver.Dst.MergeCost.bMerge) (1 + InitECandidate.Solver.Dst.MergeCost.bMerge) := by
    refine amhp_callD hMergeAm ?_
    intro s hs ⟨Γ, hIV, hLE⟩ vs hvs callee
    rw [evs_nil] at hvs; cases hvs
    obtain ⟨p, hp, _⟩ := id hIV.1
    have F := ub_facts Ent hIV
    exact ⟨Γ, p, MemSafe.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1),
      (Frames.ptrsOf_congr rfl).trans hp, ⟨rfl, fun i pt v hpt => by simp [biSig] at hpt⟩,
      ⟨rfl, F.bsNN, F.tsNN⟩⟩
  unfold icBody bIncTightN bIncTightA
  have hBnI : (1 + bAWTightN) + ((1 + InitECandidate.Solver.Dst.MergeCost.bMerge) + 0) ≤
      (1 + bAWTightN) + (1 + InitECandidate.Solver.Dst.MergeCost.bMerge) := by
    generalize bAWTightN = a; generalize InitECandidate.Solver.Dst.MergeCost.bMerge = b; omega
  have hBaI : max (1 + bAWTightA) ((1 + bAWTightN) +
      max (1 + InitECandidate.Solver.Dst.MergeCost.bMerge) ((1 + InitECandidate.Solver.Dst.MergeCost.bMerge) + 0)) ≤
      max (1 + bAWTightA) ((1 + bAWTightN) + (1 + InitECandidate.Solver.Dst.MergeCost.bMerge)) := by
    generalize bAWTightN = a; generalize bAWTightA = b; generalize InitECandidate.Solver.Dst.MergeCost.bMerge = c; omega
  refine (AmortHp.mono
    (Bn := (1 + bAWTightN) + ((1 + InitECandidate.Solver.Dst.MergeCost.bMerge) + 0))
    (Ba := max (1 + bAWTightA) ((1 + bAWTightN) +
      max (1 + InitECandidate.Solver.Dst.MergeCost.bMerge) ((1 + InitECandidate.Solver.Dst.MergeCost.bMerge) + 0)))
    (amhp_seq cu (Band6.inv_of_hoareG hU) (amhp_seq (R := fun _ => True) cm (fun _ _ _ _ _ => trivial) amhp_return))
    hBnI hBaI) s0 hs0
    ⟨Γ0, ⟨Struct.trk_refl hG0 hp0, fun _ _ => rfl⟩, fun x v h => by simp [E0] at h, trivial⟩ hg

def bIncTight : Nat := bIncTightA

theorem incorp_amhp_symm :
    AmortCalleeHp σ guestCtx (nm "incorporate_tx_into_block") UbPreHp bIncTight bIncTight := by
  intro vs body callee rs hl
  exact (incorp_amhp vs body callee rs hl).mono (Nat.le_max_right _ _) le_rfl

end InitECandidate.Solver.Tight2

