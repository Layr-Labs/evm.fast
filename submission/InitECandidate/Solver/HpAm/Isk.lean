import InitECandidate.Solver.HpAm.IsMiss
import InitECandidate.Solver.Htab.FastG
import InitECandidate.Solver.HpAm.AswT
import InitECandidate.Solver.HpAm.RswT

/-!
# `idx_start_storage` paid out of the heap potential (`HpAm/Isk.lean`)

On a hit of `bal_idx_stor`, `idx_start_storage` costs the key-buffer set-up and one `htab_get`.
On a miss it runs `get_pre_tx_storage` (`bGptsAmort`) and then allocates the 32-byte record
`rec = alloc(32)`, so the heap pointer rises by at least `32` across the miss suffix: its
`AmortCostP` price `1 + bGptsAmort + bIsSufFast ≤ 32 * hpU` is paid by `hPot`
(`amh_of_amort_alloc`). `isk_amh` is `WgsAmort.isk_amort` with the miss suffix free.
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
open InitECandidate.Solver.Band6 InitECandidate.Solver.Band6.WgsAmort

variable {σ : Type}

theorem tracked_of_isNorm {r : Option (PanSemResultExact 64)} (h : IsNorm r) : Tracked r := by
  rcases h with rfl | ⟨v, rfl⟩ <;> trivial

theorem amh_of_amort_hoare {P : State σ → Prop} {p : ProgHOL 64} {Bn Ba : Nat}
    (h : AmortCostP σ guestCtx P p Bn Ba)
    (hm : ∀ s0, Hoare σ guestCtx (fun s => s = s0 ∧ P s) p (fun r t => IsNorm r → hpOf s0 ≤ hpOf t)) :
    AmortH σ guestCtx P p Bn Ba :=
  amh_of_amort h fun s hs hP _ hN => hm s s hs ⟨rfl, hP⟩ (tracked_of_isNorm hN) hN

theorem amh_of_amort_alloc_hoare {P : State σ → Prop} {p : ProgHOL 64} {Bn Ba : Nat}
    (h : AmortCostP σ guestCtx P p Bn Ba) (hB : Bn ≤ 32 * hpU)
    (hm : ∀ s0, Hoare σ guestCtx (fun s => s = s0 ∧ P s) p
      (fun r t => IsNorm r → hpOf s0 + 32 ≤ hpOf t ∧ hpOf t ≤ MemSafe.heapEnd)) :
    AmortH σ guestCtx P p 0 Ba :=
  amh_of_amort_alloc h hB fun s hs hP _ hN => hm s s hs ⟨rfl, hP⟩ (tracked_of_isNorm hN) hN

theorem hpOf_globals {s t : State σ} (h : t.globals = s.globals) : hpOf t = hpOf s := by
  unfold hpOf ptrsOf gword; rw [h]

/-- A `SumSpecA` call does not lower the heap pointer, and leaves it inside the heap. -/
theorem hpMono_sumSpecA {f : MlS} {sg : Sig}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hs : SumSpecA σ guestCtx guestC (guestHooksR (σ := σ)) f sg Pre PW Q) :
    FunSpec σ guestCtx f (fun vs s r t =>
      (∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p sg.params vs ∧ Pre vs s Γ) →
      ∀ v, r = .returned v → hpOf s ≤ hpOf t ∧ hpOf t ≤ MemSafe.heapEnd) := by
  intro vs body callee rs hl s hs' hloc r hr ⟨Γ, p, hG, hp, hargs, hpre⟩ v hv
  subst hv
  obtain ⟨Γ', q, p', hc, -⟩ := hs vs body callee rs hl s hs' hloc _ hr
    (by simp [Good]) (by simp [Abortive]) Γ hG ⟨p, hp, hargs⟩ hpre
  obtain ⟨hq, hp', hmono, -, -, hG', -⟩ := hc
  obtain ⟨p'', hp'', hord, -⟩ := hG'
  rw [hp'] at hp''; cases hp''
  rw [hpOf_of hq, hpOf_of hp']
  exact ⟨hmono.1, hord.2.1⟩

/-- A summarized call does not lower the heap pointer, and leaves it inside the heap. -/
theorem hpMono_csumm {f : MlS} {sg : Sig} {cs : List Cap}
    (hcs : CSumm σ guestCtx guestC (guestHooksR (σ := σ)) f sg cs) :
    FunSpec σ guestCtx f (fun vs s r t =>
      (∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p sg.params vs ∧ ReqOK cs s Γ) →
      ∀ v, r = .returned v → hpOf s ≤ hpOf t ∧ hpOf t ≤ MemSafe.heapEnd) := by
  intro vs body callee rs hl s hs hloc r hr ⟨Γ, p, hG, hp, hargs, hreq⟩ v hv
  subst hv
  obtain ⟨Γ', q, p', hc, -⟩ := MemSafe.summ_funSpec hcs vs body callee rs hl s hs hloc _ hr
    (by simp [Good]) (by simp [Abortive]) Γ hG ⟨p, hp, hargs⟩ hreq
  obtain ⟨hq, hp', hmono, -, -, hG', -⟩ := hc
  obtain ⟨p'', hp'', hord, -⟩ := hG'
  rw [hp'] at hp''; cases hp''
  rw [hpOf_of hq, hpOf_of hp']
  exact ⟨hmono.1, hord.2.1⟩

theorem amh_guard_return {P : State σ → Prop} {c e : ExpHOL 64} {k : ProgHOL 64} {Bn Ba : Nat}
    (hk : AmortH σ guestCtx P k Bn Ba) :
    AmortH σ guestCtx P (.seq (.ite c (.return e) .skip) k) Bn Ba := by
  have h0 : AmortH σ guestCtx P (.ite c (.return e) .skip) 0 0 :=
    (amh_ite amh_return amh_skip).mono (by decide) (by decide)
  have hR : Hoare σ guestCtx P (.ite c (.return e) .skip) (fun r t => r = none → P t) := by
    refine hoare_ite ?_ ?_
    · refine hoare_return fun _ _ _ _ _ h => by cases h
    · refine hoare_skip fun _ _ h _ => h.1
  exact (amh_seq h0 hR hk).mono (by omega) (by omega)

/-- The `htab_get` precondition the heap-pointer lift needs: `G` and fitting arguments. -/
def PreGet (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
    ArgsOK guestC Γ p (⟨[.any, .any], [], [], false⟩ : Sig).params vs

/-- `isk_amort` with the miss suffix paid by the heap potential. -/
def bIskH : Nat := 1 + 2 + (1 + bMc32Fast + (1 + bMc32Fast + (1 + Htab.bGetFast + 0)))

theorem isk_amh :
    AmortCalleeH σ guestCtx (nm "idx_start_storage") IskAmortPre bIskH Band5.isB := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  have hgs : CSumm σ guestCtx guestC (guestHooksR (σ := σ)) (nm "ws_get_storage")
      MemSafe.Stor.storWgsSig MemSafe.Stor.storWstCaps :=
    MemSafe.Dn.csumm_wgs_Fin (MemSafe.Dn.staged_of_tv MemSafe.Dn.vty_tVAL MemSafe.Dn.nval_tVAL)
      MemSafe.Dn.cfg_hWSz MemSafe.Dn.cfg_hWS4
  have hGetAm : AmortCalleeH σ guestCtx (nm "htab_get") (fun vs s => PreGet vs s ∧ Htab.FindPre vs s)
      Htab.bGetFast Htab.bGetFast :=
    amhCallee_of_amort
      (amortCallee_of_cost_keepStCnt
        (Htab.htab_get_cost_fast (σ := σ))
        (fun _ _ h => h.2)
        (FunSpec.mono (pure_keep_stCnt (by decide_cbv)) fun _ _ _ _ h _ _ _ => h))
      (FunSpec.mono (MemSafe.summ_funSpec Band5.cs_get) fun vs s r t hS ⟨⟨Γ, p, hG, hp, hargs⟩, _⟩ v hv => by
        subst hv
        obtain ⟨Γ', q, p', hc, -⟩ := hS (by simp [Good]) (by simp [Abortive]) Γ hG ⟨p, hp, hargs⟩
          (fun c hc => by cases hc)
        rw [hpOf_of hc.1, hpOf_of hc.2.1]
        exact hc.2.2.1.1)
  intro vs body callee rs hlk
  rw [guestCtx_code] at hlk
  obtain ⟨rfl, -, A, K, rfl, -, -, hA, hK⟩ := lookupCode_two Band5.code_is (by decide) hlk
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
  have main : AmortH σ guestCtx (fun s => s = s0) Band5.isBody bIskH Band5.isB := by
    unfold Band5.isBody
    refine AmortH.mono
      (Bn := (1 + 2) + ((1 + bMc32Fast) + ((1 + bMc32Fast) + (1 + Htab.bGetFast + 0))))
      (Ba := max (1 + 2) ((1 + 2) + max (1 + bMc32Fast) ((1 + bMc32Fast) + max (1 + bMc32Fast)
        ((1 + bMc32Fast) + max (1 + Htab.bGetFast) (1 + Htab.bGetFast + max (1 + Band5.gptsB) (1 + bGptsAmort + bIsSufFast)))))) ?_
      (by decide +kernel) (by decide +kernel)
    refine amh_dec fun s _ hs v hv _ => ?_
    rcases hs.symm with rfl
    have hkb_ev : ev s0 (.var .global (nm "bal_key_buf")) = some (.val (.word KB)) :=
      ev_gv (AllocImpl.lookup_of_gword hKBg0)
    rw [hkb_ev] at hv; cases hv
    refine AmortH.pre (P := Inv) ?_ (fun u _ hu => by
      rcases hu.symm with rfl
      exact ⟨(lk_set_ne _ _ (by decide)).trans ha0, (lk_set_ne _ _ (by decide)).trans hk0,
        lk_set_self _ _ _, hKBg0, Γ0, p0, oK0, oI0, Struct.G_congr (s := s0) hH rfl rfl rfl rfl hG0,
        (Frames.ptrsOf_congr rfl).trans hp0, hBs0, hkey0, hoK0, hKb0, hKt0,
        hoI0, by rw [hIb0]; exact hISg0, hIt0⟩)
    -- Step 1: `st_le64(kb, bal_index)`
    refine amh_seq (R := Inv) (amh_of_amort_hoare (stle_amort_call hP_kb)
      (hHpStep Band5.cs_stle fun s Γ p oK hkb hG hp hoK hKb hKt vs' hvs' =>
        Band5.argsOK_st (Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩) hkb hvs'))
      (hStepInv Band5.cs_stle (by decide_cbv) fun s Γ p oK hkb hG hp hoK hKb hKt vs' hvs' =>
        Band5.argsOK_st (Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩) hkb hvs') ?_
    -- Step 2: `memcpy(kb + 8, addr, 20)`
    refine amh_seq (R := Inv) (amh_of_amort_hoare (mc_kb_amort_call (off := 8) (n := 20) (by omega) (by omega) hP_kb)
      (hHpStep Band5.cs_mc fun s Γ p oK hkb hG hp hoK hKb hKt vs' hvs' =>
        Band5.argsOK_mc (Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)
          (Band5.buf64_noOvf hG hp (Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)) (by omega) hkb hvs'))
      (hStepInv Band5.cs_mc (by decide_cbv) fun s Γ p oK hkb hG hp hoK hKb hKt vs' hvs' =>
        Band5.argsOK_mc (Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)
          (Band5.buf64_noOvf hG hp (Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)) (by omega) hkb hvs') ?_
    -- Step 3: `memcpy(kb + 28, key, 32)`
    refine amh_seq (R := Inv) (amh_of_amort_hoare (mc_kb_amort_call (off := 28) (n := 32) (by omega) (by omega) hP_kb)
      (hHpStep Band5.cs_mc fun s Γ p oK hkb hG hp hoK hKb hKt vs' hvs' =>
        Band5.argsOK_mc (Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)
          (Band5.buf64_noOvf hG hp (Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)) (by omega) hkb hvs'))
      (hStepInv Band5.cs_mc (by decide_cbv) fun s Γ p oK hkb hG hp hoK hKb hKt vs' hvs' =>
        Band5.argsOK_mc (Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)
          (Band5.buf64_noOvf hG hp (Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)) (by omega) hkb hvs') ?_
    -- Step 4: `m := htab_get(bal_idx_stor, kb)`
    refine amh_decCall hGetAm (fun s _ ⟨_, _, hkb, _, Γ, p, _, oI, hG, hp, _, _, _, _, _, hoI, hIg, hIt⟩ vs hvs cal => by
        have hGe : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s cal) :=
          Struct.G_congr (s := s) hH rfl rfl rfl rfl hG
        refine ⟨⟨Γ, p, hGe, (Frames.ptrsOf_congr rfl).trans hp, Band3.hargs_any (by simp) rfl hvs⟩, ?_⟩
        unfold Band5.gBalStor at hvs
        have hge' : ev s (.var .global (nm "bal_idx_stor")) = some (.val (.word oI.base)) := by
          rw [Spec.ev_gv]; exact AllocImpl.lookup_of_gword hIg
        rw [evs_cons hge' (evs_cons (lp_ev_lv hkb) evs_nil)] at hvs
        cases hvs
        exact Htab.findPre_of_G (htabHooks_guestR (σ := σ)) hGe hoI rfl (by rw [hIt]; decide))
      ((MemSafe.summ_funSpec Band5.cs_get).and (Bal.funSpec_bal_gw4 hF.hX (f := nm "htab_get") (by decide_cbv))) ?_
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
    refine amh_guard_return ?_
    -- Step 6: `v := get_pre_tx_storage(addr, key); isSuf`
    refine amh_of_amort_alloc (Bn := 1 + bGptsAmort + bIsSufFast) ?_ (by decide +kernel) ?_
    · refine amort_decCall (gpts_amort (σ := σ)) ?_ (Bal.sumSpec_get_pre_tx_storage_k hgs) ?_
      · intro u _ hu_eq vs2 hvs2 cal2
        rcases hu_eq.symm with rfl
        obtain ⟨ha1, hk1, _, _, Γ1', p1', _, _, hG1', hp1', hBs1', hkey1', _⟩ := hInv1
        rw [evs_cons (lp_ev_lv ha1) (evs_cons (lp_ev_lv hk1) evs_nil)] at hvs2; cases hvs2
        exact ⟨Γ1', p1', Struct.G_congr (s := u1) hH rfl rfl rfl rfl hG1',
          (Frames.ptrsOf_congr rfl).trans hp1', ADDR, KEY, rfl, hBs1', hkey1'⟩
      · intro u _ hu_eq vs2 hvs2 cal2 v2 st2 hSum2 hsh2
        rcases hu_eq.symm with rfl
        obtain ⟨ha1, hk1, hkb1, _, Γ1', p1', oK1', oI1', hG1', hp1', hBs1', hkey1',
          hoK1', hKb1', hKt1', hoI1', hIg1', hIt1'⟩ := hInv1
        rw [evs_cons (lp_ev_lv ha1) (evs_cons (lp_ev_lv hk1) evs_nil)] at hvs2; cases hvs2
        have hGe2 : G guestC (guestHooksR (σ := σ)) Γ1' (callEntryStateHOLFinite u1 cal2) :=
          Struct.G_congr (s := u1) hH rfl rfl rfl rfl hG1'
        have hpe2 : ptrsOf (callEntryStateHOLFinite u1 cal2) = some p1' := (Frames.ptrsOf_congr rfl).trans hp1'
        obtain ⟨Γ2, q2, p2, hc2, hpost2⟩ := hSum2 (by simp [Good]) (by simp [Abortive]) Γ1' hGe2
          ⟨p1', hpe2, argsOK_allAny (by simp [MemSafe.Stor.storWgsSig]) rfl⟩ ⟨ADDR, KEY, rfl, hBs1', hkey1'⟩
        have hgw2 := hpost2 v2 rfl
        obtain ⟨oK2, hoK2, hKb2, hKt2, -⟩ := hc2.2.2.2.1 oK1' hoK1'
        obtain ⟨oI2, hoI2, hIb2, hIt2, -⟩ := hc2.2.2.2.1 oI1' hoI1'
        obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 4) (by
          have := (shapeEqHOL_eq_true _ _).mp hsh2; exact (shapeEqHOL_eq_true _ _).mpr this)
        match ws, hws with
        | [va, vb, vc, vd], _ =>
        set u2 := setVarHOLFinite (nm "v") (wv [va, vb, vc, vd]) { st2 with locals := u1.locals } with hu2
        have hG2 : G guestC (guestHooksR (σ := σ)) Γ2 u2 :=
          Struct.G_congr (s := st2) hH rfl rfl rfl rfl hc2.2.2.2.2.2.1
        have hp2 : ptrsOf u2 = some p2 := (Frames.ptrsOf_congr rfl).trans hc2.2.1
        have hkb2 : u2.locals.lookup (nm "kb") = some (.val (.word KB)) :=
          (lk_set_ne _ _ (by decide)).trans hkb1
        have hv2 : u2.locals.lookup (nm "v") = some (wv [va, vb, vc, vd]) := lk_set_self _ _ _
        have hIg2 : gword u2 (nm "bal_idx_stor") = some oI2.base := by
          unfold gword at hIg1' ⊢
          change (match st2.globals.lookup (nm "bal_idx_stor") with | some (.val (.word w)) => some w | _ => none) = _
          rw [hgw2 _ (by decide), hIb2]; exact hIg1'
        -- Step 7: `isSuf` (`rec := alloc(32); isRecBody`)
        refine amort_of_cost_keepStCnt (Spec.Inv.costP_of_cost isSuf_cost_fast) fun t ht ht_eq hgt hNt => ?_
        rcases ht_eq.symm with rfl
        rcases hNt with hnone | ⟨vret, hvret⟩
        · exact absurd hnone (isSuf_ne_none u2 ht trivial (by rw [hnone]; trivial))
        · -- `Hoare` for `isSuf` keeping `stCnt` via `allocSpec_alloc` + `isRec_keep_stCnt`!
          have hQ_loc : ∀ (r : Option (PanSemResultExact 64)) t' L,
              (∀ v, r = some (.returned v) → KeepStCnt u2 t') →
              (∀ v, r = some (.returned v) → KeepStCnt u2 { t' with locals := L }) :=
            fun r t' L h v' hv' => keepStCnt_congr rfl rfl rfl rfl (h v' hv')
          have hH_suf : Hoare σ guestCtx (fun u => u = u2) Band5.isSuf
              (fun r t' => ∀ v, r = some (.returned v) → KeepStCnt u2 t') := by
            unfold Band5.isSuf
            refine Mpt.Leaves.hoare_decCallL
              ((allocSpec_alloc guestCtx_code).and (Frames.funSpec_dom _)) hQ_loc
              fun s _ hs vs' hvs' cal3 v3 st3 ⟨hAl, hd3, hbe3⟩ _ _ => ?_
            rcases hs.symm with rfl
            rw [evs_cons (ev_cw _ 32) evs_nil] at hvs'; cases hvs'
            obtain ⟨q2', hq2', hord2, hL2, -⟩ := id hG2
            rw [hp2] at hq2'; cases hq2'
            have hpe3 : ptrsOf (callEntryStateHOLFinite u2 cal3) = some p2 :=
              (Frames.ptrsOf_congr rfl).trans hp2
            obtain ⟨hm3, hgl3, p3, hp3, hord3, hmo3, hret3⟩ :=
              hAl (by simp [Good]) (BitVec.ofNat 64 32) p2 rfl hpe3 hord2
            obtain ⟨REC, rfl, hREC8, hlive3, hna3⟩ := hret3 _ rfl
            have h32 : (BitVec.ofNat 64 32).toNat = 32 := by decide
            rw [h32] at hlive3 hna3
            set u3 := setVarHOLFinite (nm "rec") (.val (.word REC)) { st3 with locals := u2.locals } with hu3
            have hhf3 : HeapFresh u2 p2 u3 :=
              ⟨p3, (Frames.ptrsOf_congr rfl).trans hp3, hord3, hmo3, hgl3, hd3, hbe3, fun _ _ => hm3 ▸ rfl⟩
            have hG3 : G guestC (guestHooksR (σ := σ)) Γ2 u3 := heapFresh_G hG2 hp2 hhf3
            have hp3' : ptrsOf u3 = some p3 := (Frames.ptrsOf_congr rfl).trans hp3
            have hhk3 : KeepStCnt u2 u3 := heapFresh_keepStCnt hG2 hp2 hhf3
            have hBlk : Bal.Blk p2 REC 32 Γ2 u3 := by
              refine ⟨p3, hp3', hREC8, ?_, fun c hc1 hc2 => ?_⟩
              · have hhe : MemSafe.heapEnd < 2 ^ 32 := by decide
                have := le_trans hlive3.2 hord3.2.1; omega
              · exact ⟨fun hin => hna3 c hc1 hc2 (Helpers.allocated_of_inObj hL2 hin),
                  hna3 c hc1 hc2, Or.inl ⟨le_trans hlive3.1 hc1, lt_of_lt_of_le hc2 hlive3.2⟩⟩
            have hWS_bel : ∀ w : BitVec 64, gword u3 (nm "ws") = some w → nullMax ≤ w.toNat →
                (w + BitVec.ofNat 64 32).toNat < p2.hp ∧
                (MemSafe.rd u3.memory (w + BitVec.ofNat 64 32) + BitVec.ofNat 64 24).toNat < p2.hp := by
              intro w hw hnn
              have hwu2 : gword u2 (nm "ws") = some w := by
                unfold gword at hw ⊢
                change (match st3.globals.lookup (nm "ws") with | some (.val (.word w)) => some w | _ => none) = _ at hw
                rw [hgl3 (nm "ws") (by decide)] at hw
                exact hw
              obtain ⟨⟨_, h1, _⟩, ⟨_, h2, _⟩⟩ := ws_st_cells hG2 hp2 hwu2 hnn
              refine ⟨h1, ?_⟩
              have hrd : MemSafe.rd u3.memory (w + BitVec.ofNat 64 32) = MemSafe.rd u2.memory (w + BitVec.ofNat 64 32) := by
                unfold MemSafe.rd; change (match st3.memory _ with | .word v => v) = _; rw [hm3]; rfl
              rw [hrd]; exact h2
            have hrec_keep := isRec_keep_stCnt (p0 := p2) (p1 := p3) (REC := REC) (KB := KB)
              hG3 hp3' (lk_set_self _ _ _) ((lk_set_ne _ _ (by decide)).trans hkb2)
              ⟨va, vb, vc, vd, (lk_set_ne _ _ (by decide)).trans hv2⟩
              hBlk ⟨oK2, hoK2, hKb2.trans hKb1', hKt2.trans hKt1'⟩
              ⟨oI2, hoI2, by
                unfold gword at hIg2 ⊢
                change (match st3.globals.lookup (nm "bal_idx_stor") with | some (.val (.word w)) => some w | _ => none) = _
                rw [hgl3 _ (by decide)]; exact hIg2,
                hIt2.trans hIt1'⟩ hWS_bel
            exact hoare_post hrec_keep fun r t' _ _ h v' hv' =>
              keepStCnt_trans hhk3 (h v' hv')
          exact hH_suf u2 ht rfl (by rw [hvret]; trivial) vret hvret
    · intro u hin hu_eq hg hN
      rcases hu_eq.symm with rfl
      obtain ⟨ha1, hk1, hkb1, hKg1, Γ1', p1', oK1', oI1', hG1', hp1', hBs1', hkey1',
        hoK1', hKb1', hKt1', hoI1', hIg1', hIt1'⟩ := hInv1
      obtain ⟨q1', hq1', hord1', hL1', -⟩ := id hG1'
      have hpq : p1' = q1' := Option.some.inj (hp1'.symm.trans hq1')
      subst hpq
      have E : Bal.IsEnt Γ1' u1 p1' ADDR KB oI1'.base :=
        { hord := hord1', hL := hL1', K0 := ⟨oK1', hoK1', hKb1', hKt1'⟩,
          gk := AllocImpl.lookup_of_gword hKg1, T0 := ⟨oI1', hoI1', rfl, hIt1'⟩,
          gt := AllocImpl.lookup_of_gword hIg1', B0 := hBs1', key := hkey1' }
      have hx := Bal.is_miss_x (KEY := KEY) E hgs u1 hin
        ⟨Γ1', ⟨Struct.trk_refl hG1' hp1', fun g _ => rfl⟩, ha1, hk1, hkb1⟩ hg
      rcases hN with hnone | ⟨v, hv⟩
      · exact absurd hnone (ne_none_decCall isSuf_ne_none u1 hin trivial (by rw [hnone]; trivial))
      · obtain ⟨h1, h2⟩ := hx.2 v hv
        rw [hpOf_of hp1']
        exact ⟨h1, h2⟩
  exact main s0 hs0 rfl hg0


/-- `ubInnerRest` with the typed `add_storage_write` / `remove_storage_write` costs. -/
def bIRT : Nat := 1 + 0 + max (1 + bAswT + 0) (1 + bRswT + 0)

theorem ir_amh {a2 b2 c2 a3 b3 c3 IDX : BitVec 64} :
    AmortH σ guestCtx
      (fun s => s.locals.lookup (nm "s2") = some (wv [a2, b2, c2]) ∧
        s.locals.lookup (nm "e") = some (wv [a3, b3, c3]) ∧
        s.locals.lookup (nm "idx") = some (.val (.word IDX)) ∧
        ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
          Bal.BalNN s Γ ∧ Bal.SrcKey Γ b2 20 tHTd20 ∧ Bal.SrcKey Γ b3 32 tHTl32)
      ubInnerRest bIRT bIRT := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  have hEqAm : AmortCalleeH σ guestCtx (nm "u256_eq")
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p Bal.u256Sg.params vs ∧ ReqOK [] s Γ) 0 0 := amhCallee_of_amort (
    amortCallee_of_cost_keepStCnt
      (Inv.calleeCostP_of_calleeCost
        (calleeCost_of_tbl (InitECandidate.Solver.Walk.tblH_sound (σ := σ)) (by decide_cbv)))
      (fun _ _ _ => trivial)
      (FunSpec.mono (pure_keep_stCnt (by decide_cbv)) fun _ _ _ _ h _ _ _ => h))
      (FunSpec.mono (hpMono_sumSpecA Bal.u256_cs) fun _ _ _ _ h hpre v hv => (h hpre v hv).1)
  have hAswAm : AmortCalleeH σ guestCtx (nm "add_storage_write")
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ Bal.SwPre vs s Γ)
      bAswT bAswT := amhCallee_of_amort (
    amortCallee_of_cost_keepStCnt
      (asw_cost_typed (σ := σ))
      (fun _ _ h => h)
      (FunSpec.mono asw_keep_stCnt fun _ _ _ _ h ⟨Γ, p, hG, hp, hpre⟩ v hv => h Γ p hG hp hpre v hv))
      (FunSpec.mono (hpMono_sumSpecA Bal.sumSpec_add_storage_write) fun _ _ _ _ h ⟨Γ, p, hG, hp, hpre⟩ v hv =>
        (h ⟨Γ, p, hG, hp, by
          obtain ⟨_, _, _, _, _, _, _, rfl, _⟩ := hpre
          exact argsOK_allAny (by simp [Bal.swSig]) rfl, hpre⟩ v hv).1)
  have hRswAm : AmortCalleeH σ guestCtx (nm "remove_storage_write")
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ Bal.RsPre vs s Γ)
      bRswT bRswT := amhCallee_of_amort (
    amortCallee_of_cost_keepStCnt
      (rsw_cost_typed (σ := σ))
      (fun _ _ h => h)
      (FunSpec.mono rsw_keep_stCnt fun _ _ _ _ h ⟨Γ, p, hG, hp, hpre⟩ v hv => h Γ p hG hp hpre v hv))
      (FunSpec.mono (hpMono_sumSpecA Bal.sumSpec_remove_storage_write) fun _ _ _ _ h ⟨Γ, p, hG, hp, hpre⟩ v hv =>
        (h ⟨Γ, p, hG, hp, by
          obtain ⟨_, _, _, rfl, _⟩ := hpre
          exact argsOK_allAny (by simp [Bal.rsSig]) rfl, hpre⟩ v hv).1)
  unfold ubInnerRest bIRT
  refine AmortH.mono
    (Bn := 1 + 0 + max (1 + bAswT) (1 + bRswT))
    (Ba := max (1 + 0) (1 + 0 + max (1 + bAswT) (1 + bRswT))) ?_
    (by decide +kernel) (by decide +kernel)
  refine amh_dec fun s _ ⟨hs2, he, hidx, Γ, p, hG, hp, hBal, hk2, hk3⟩ vpost hvpost hsh => ?_
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 4) (by
    have := (shapeEqHOL_eq_true _ _).mp hsh; exact (shapeEqHOL_eq_true _ _).mpr this.symm)
  match ws, hws with
  | [A, B, C, D], _ =>
  set u1 := setVarHOLFinite (nm "post_v") (wv [A, B, C, D]) s with hu1
  refine amh_decCall hEqAm (fun u _ hu vs hvs cal => by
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
    exact ⟨T1, hT1, hT1t.trans hT0t, by unfold gword at hbal ⊢; rw [hgw1 _ (by decide), hT1b]; exact hbal⟩
  have hk2' : Bal.SrcKey Γ1 b2 20 tHTd20 := Bal.srcKey_ext hc1.2.2.2.1 hk2
  have hk3' : Bal.SrcKey Γ1 b3 32 tHTl32 := Bal.srcKey_ext hc1.2.2.2.1 hk3
  set u2 := setVarHOLFinite (nm "eq2") v1 { st1 with locals := u1.locals } with hu2
  have hs2_2 : u2.locals.lookup (nm "s2") = some (wv [a2, b2, c2]) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hs2)
  have he_2 : u2.locals.lookup (nm "e") = some (wv [a3, b3, c3]) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans he)
  have hidx_2 : u2.locals.lookup (nm "idx") = some (.val (.word IDX)) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hidx)
  have hpost_2 : u2.locals.lookup (nm "post_v") = some (wv [A, B, C, D]) :=
    (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
  refine amh_ite ?_ ?_
  · refine amh_callD hAswAm fun t _ ⟨ht, _⟩ vs2 hvs2 cal2 => ?_
    rcases ht.symm with rfl
    obtain ⟨x1, r1, rfl, hx1, hr1⟩ := evs_cons_inv hvs2
    obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨x3, r3, rfl, hx3, hr3⟩ := evs_cons_inv hr2
    obtain ⟨x4, r4, rfl, hx4, hr4⟩ := evs_cons_inv hr3
    rw [evs_nil] at hr4; cases hr4
    unfold Bal.lvv at hx1 hx2 hx3 hx4
    rw [ev_rfield_wv (ws := [a2, b2, c2]) (by rw [ev_lv]; exact hs2_2) (i := 1) (by simp)] at hx1
    dsimp only [List.getElem_cons_succ, List.getElem_cons_zero] at hx1; cases hx1
    rw [ev_rfield_wv (ws := [a3, b3, c3]) (by rw [ev_lv]; exact he_2) (i := 1) (by simp)] at hx2
    dsimp only [List.getElem_cons_succ, List.getElem_cons_zero] at hx2; cases hx2
    rw [lp_ev_lv hidx_2] at hx3; cases hx3
    rw [ev_lv, hpost_2] at hx4; cases hx4
    exact ⟨Γ1, p1, Struct.G_congr (s := st1) hH rfl rfl rfl rfl hG1,
      (Frames.ptrsOf_congr rfl).trans hp1, b2, b3, IDX, A, B, C, D, rfl, hBal1, hk2', hk3'⟩
  · refine amh_callD hRswAm fun t _ ⟨ht, _⟩ vs2 hvs2 cal2 => ?_
    rcases ht.symm with rfl
    obtain ⟨x1, r1, rfl, hx1, hr1⟩ := evs_cons_inv hvs2
    obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨x3, r3, rfl, hx3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    unfold Bal.lvv at hx1 hx2 hx3
    rw [ev_rfield_wv (ws := [a2, b2, c2]) (by rw [ev_lv]; exact hs2_2) (i := 1) (by simp)] at hx1
    dsimp only [List.getElem_cons_succ, List.getElem_cons_zero] at hx1; cases hx1
    rw [ev_rfield_wv (ws := [a3, b3, c3]) (by rw [ev_lv]; exact he_2) (i := 1) (by simp)] at hx2
    dsimp only [List.getElem_cons_succ, List.getElem_cons_zero] at hx2; cases hx2
    rw [lp_ev_lv hidx_2] at hx3; cases hx3
    exact ⟨Γ1, p1, Struct.G_congr (s := st1) hH rfl rfl rfl rfl hG1,
      (Frames.ptrsOf_congr rfl).trans hp1, b2, b3, IDX, rfl, hBal1⟩


end InitECandidate.Solver.HpAm
