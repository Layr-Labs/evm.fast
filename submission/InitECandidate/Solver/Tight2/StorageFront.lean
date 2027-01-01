import InitECandidate.Solver.Tight2.StorageExit
import InitECandidate.Solver.Tight2.ChangeLists
import InitECandidate.Solver.Tight2.Band6ListFast
import InitECandidate.Solver.Tight2.Band6AmGm
import InitECandidate.Solver.Band6.UbCost
import InitECandidate.Solver.Stage4.WstAmort
import InitECandidate.Solver.M6.IdxAcctG
import InitECandidate.Solver.M6.GetAcctG2
import InitECandidate.Solver.Copy.MemeqTiny
import InitECandidate.Solver.M6.WarmDelegG
import InitECandidate.Solver.Band6.WgsAmort

/-!
# Storage costs in the builder

Retain the weighted witness decoder's exceptional bound through storage
lookup. The heap potential pays for successful misses. Both storage write
paths retain the footprints of the three disjoint tables.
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
open InitECandidate.Solver.Band6.WgsAmort (IskAmortPre isSuf_ne_none ne_none_decCall)
open InitECandidate.Solver.HpAm (hpOf hpOf_of PreGet hpMono_sumSpecA hpMono_csumm tracked_of_isNorm bEnsT ens_cost_typed EnsPreT)

variable {σ : Type}

/-! ## 1. Pure-heap amortized `get_pre_tx_storage` (`gpts_amhp`) & `idx_start_storage` (`isk_amhp`) -/

def bGptsAmN : Nat :=
  1 + M6.WarmDelegG.bStorLookupG + (1 + M6.GetAcctG.bRpsrG + (1 + Stage4.StorageExit.wgsReturn + 0))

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

def bGptsExit : Nat :=
  1 + M6.WarmDelegG.bStorLookupG + (1 + M6.GetAcctG.bRpsrG +
    max (1 + Stage4.StorageExit.wgsExitBound) (1 + Stage4.StorageExit.wgsReturn + 0))

/-- The two copies use fixed lengths. Bound the aligned and unaligned branches
separately at each length. -/
def bIskSplit : Nat :=
  1 + 2 + (1 + Copy.Tiny.splitCopy 20 + (1 + Copy.Tiny.splitCopy 32 + (1 + Htab.bGetFast + 0)))

def bIskExit : Nat :=
  bIskSplit + (1 + bGptsExit + Band6.WgsAmort.bIsSufFast)

private theorem bGptsMiss_le_32_hpU :
    1 + bGptsAmN + InitECandidate.Solver.Band6.WgsAmort.bIsSufFast ≤ 32 * hpU_pure := by
  unfold hpU_pure bGptsAmN
  decide +kernel

private theorem gpts_amhp :
    AmortCalleeHp σ guestCtx (nm "get_pre_tx_storage")
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p storWgsSig.params vs ∧ Bal.GsPre vs s Γ)
      bGptsAmN bGptsExit := by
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
      InitECandidate.Solver.Band5.gptsBody bGptsAmN bGptsExit := by
    unfold InitECandidate.Solver.Band5.gptsBody
    refine AmortHp.mono
      (Bn := 1 + M6.WarmDelegG.bStorLookupG + (1 + M6.GetAcctG.bRpsrG + (1 + Stage4.StorageExit.wgsReturn + 0)))
      (Ba := max (1 + M6.WarmDelegG.bStorLookupG) (1 + M6.WarmDelegG.bStorLookupG + max (1 + M6.GetAcctG.bRpsrG)
        (1 + M6.GetAcctG.bRpsrG + max (1 + Stage4.StorageExit.wgsExitBound) (1 + Stage4.StorageExit.wgsReturn + 0))))
      ?_ (by unfold bGptsAmN; omega)
      (by decide +kernel)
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
    refine amhp_decCall (Stage4.StorageExit.wgs_exit (σ := σ) (by decide)) ?_ (funSpec_true _) (fun _ _ _ _ _ _ _ _ _ _ => amhp_return)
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
        s.clock ≤ (evaluateHOLFiniteState s Band5.isSuf).2.clock + hpPotPure s + Band6.WgsAmort.bIsSufFast) := by
  intro s hs hord hg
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
      (1 + Copy.Tiny.splitCopy n) := by
  refine Inv.costP_callD (Copy.Tiny.memcpy_split (M := n) (by omega) guestCtx_code) ?_
  intro s _ _ vs hvs _
  obtain ⟨a1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  rw [ev_cw] at ha3; cases ha3
  refine ⟨BitVec.ofNat 64 n, rfl, ?_⟩
  rw [BitVec.toNat_ofNat]
  exact Nat.mod_le n _

theorem isk_amhp :
    AmortCalleeHp σ guestCtx (nm "idx_start_storage") IskAmortPre bIskSplit bIskExit := by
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
  have main : AmortHp σ guestCtx (fun s => s = s0) InitECandidate.Solver.Band5.isBody bIskSplit
      bIskExit := by
    unfold InitECandidate.Solver.Band5.isBody
    refine AmortHp.mono
      (Bn := (1 + 2) + ((1 + Copy.Tiny.splitCopy 20) + ((1 + Copy.Tiny.splitCopy 32) + (1 + Htab.bGetFast + 0))))
      (Ba := max (1 + 2) ((1 + 2) + max (1 + Copy.Tiny.splitCopy 20) ((1 + Copy.Tiny.splitCopy 20) + max (1 + Copy.Tiny.splitCopy 32)
        ((1 + Copy.Tiny.splitCopy 32) + max (1 + Htab.bGetFast)
          (1 + Htab.bGetFast + (1 + bGptsExit + Band6.WgsAmort.bIsSufFast)))))) ?_
      (by unfold bIskSplit; omega)
      (by decide +kernel)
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
                  have hle_gpts : bGptsAmN ≤ bGptsExit := by decide +kernel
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

/-! ## 2. Pure-heap amortized `ubInnerRest` under `HasTripleFP OW CIN X Y` -/

def bIRTightN_XY (X Y : Nat) : Nat :=
  1 + 0 + max (1 + bAswAmN_XY X Y + 0) (1 + bRswTight_XY X Y + 0)

def bIRTightA : Nat := 1 + 0 + max (1 + bAswAmA + 0) (1 + bRswTight + 0)

def bIRBase : Nat :=
  2 + max (5 + bEnsAmN + Htab.bGetFast) (5 + 2 * Htab.bGetFast + bBlrExit40 + Htab.bDelFast)

def bL2AmGmBase : Nat := 1 + (1 + bIskSplit + bIRBase) + 1

theorem bRswTight_XY_le (X Y : Nat) : bRswTight_XY X Y ≤ bRswTight := by
  have hcap := lst40CapXY_le X Y
  have hcost : bBlrExit40 ≤ BalR.blrB := by decide
  unfold bRswTight_XY bRswTight bBlr40GN bBlr40G
  generalize Htab.bGetFast = a; generalize Htab.bDelFast = b
  generalize BalR.blrB = c at hcost ⊢
  generalize bBlrExit40 = e at hcost ⊢
  generalize lst40CapXY X Y = m at hcap ⊢; generalize lst40MaxN = n at hcap ⊢
  omega

theorem ir_amhp_XY {OW CIN a2 b2 c2 a3 b3 c3 IDX : BitVec 64} {X Y : Nat} :
    AmortHp σ guestCtx
      (fun s => s.locals.lookup (nm "s2") = some (wv [a2, b2, c2]) ∧
        s.locals.lookup (nm "e") = some (wv [a3, b3, c3]) ∧
        s.locals.lookup (nm "idx") = some (.val (.word IDX)) ∧
        ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
          Bal.BalNN s Γ ∧ Bal.SrcKey Γ b2 20 tHTd20 ∧ Bal.SrcKey Γ b3 32 tHTl32 ∧
          HasTripleFP OW CIN X Y Γ)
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
  have hRswLe := bRswTight_XY_le X Y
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
  have hFP1 := hasTripleFP_ext hc1.2.2.2.1 hFP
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

end InitECandidate.Solver.Tight2
