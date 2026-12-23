import InitECandidate.Solver.Tight2.Band6ListFast
import InitECandidate.Solver.Band6.UbCost
import InitECandidate.Solver.Improvements.MergeIncorporate

/-!
# Cut #6 (Part 2) — Pure-Heap Amortized `update_builder_from_tx` & `incorporate_tx_into_block`
(`Tight2/Band6Tight.lean`)

Combines:
1. **Cut #6C (`Band6ListFast`)**: `asw_cost_tight` (`≈ 14.16M`) & `rsw_cost_tight` (`≈ 6.31M`),
   dropping `bIRTight` from `10.52B` to `14.16M` (**743× drop**!).
2. **Pure-heap `AmortHp` (`HpAmort`)**:
   - `isk_amhp`: `idx_start_storage` pays `bIskH` (`≈ 600` ticks) on hit and **`0` amortized ticks**
     on miss (paid by `hpPotPure` via `Band5.gpts_condCost` + `Band5.cost_suf` + `Bal.is_miss_x`).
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
open InitECandidate.Solver.HpAm (hpOf hpOf_of bIskH PreGet hpMono_sumSpecA hpMono_csumm tracked_of_isNorm)

variable {σ : Type}

/-! ## 1. Pure-heap amortized `idx_start_storage` (`isk_amhp`) -/

private theorem hpU_pure_miss_le :
    1 + InitECandidate.Solver.Band5.gptsB + InitECandidate.Solver.Band5.sufB ≤ 32 * hpU_pure := by
  have h1 : 1 + InitECandidate.Solver.Band5.gptsB + InitECandidate.Solver.Band5.sufB ≤
      InitECandidate.Solver.Band5.isB := by
    unfold InitECandidate.Solver.Band5.isB; omega
  have h2 : InitECandidate.Solver.Band5.isB ≤ 32 * hpU_pure := by
    unfold hpU_pure; omega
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
    -- Step 6: miss path `v := get_pre_tx_storage(addr, key); isSuf` paid 100% by `hpPotPure`!
    refine amhp_of_cost_alloc (B := 1 + InitECandidate.Solver.Band5.gptsB + InitECandidate.Solver.Band5.sufB)
      ?_ hpU_pure_miss_le ?_
    · refine Band.costP_decCall (Band6.gptsK_condCost (σ := σ) Band6.hGT_ws) ?_
        (funSpec_true _) (fun _ _ _ _ _ _ _ _ _ _ _ => InitECandidate.Solver.Spec.Inv.costP_of_cost InitECandidate.Solver.Band5.cost_suf)
      intro u _ hu_eq vs2 hvs2 cal2
      rcases hu_eq.symm with rfl
      obtain ⟨ha1, hk1, _, _, Γ1', p1', _, _, hG1', hp1', hBs1', hkey1', _⟩ := hInv1
      rw [evs_cons (lp_ev_lv ha1) (evs_cons (lp_ev_lv hk1) evs_nil)] at hvs2; cases hvs2
      have hGe2 : G guestC (guestHooksR (σ := σ)) Γ1' (callEntryStateHOLFinite u1 cal2) :=
        Struct.G_congr (s := u1) hH rfl rfl rfl rfl hG1'
      have hpe2 : ptrsOf (callEntryStateHOLFinite u1 cal2) = some p1' := (Frames.ptrsOf_congr rfl).trans hp1'
      exact ⟨Γ1', p1', hGe2, hpe2, argsOK_allAny (by simp [storWgsSig]) rfl, ADDR, KEY, rfl, hBs1', hkey1'⟩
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

/-! ## 2. Pure-heap amortized `ubInnerRest` (`bIRTight ≈ 14.16M` vs `10.52B`, 743× drop!) -/

def bIRTight : Nat := 1 + 0 + max (1 + bAswTight + 0) (1 + bRswTight + 0)

theorem ir_amhp {a2 b2 c2 a3 b3 c3 IDX : BitVec 64} :
    AmortHp σ guestCtx
      (fun s => s.locals.lookup (nm "s2") = some (wv [a2, b2, c2]) ∧
        s.locals.lookup (nm "e") = some (wv [a3, b3, c3]) ∧
        s.locals.lookup (nm "idx") = some (.val (.word IDX)) ∧
        ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
          Bal.BalNN s Γ ∧ Bal.SrcKey Γ b2 20 tHTd20 ∧ Bal.SrcKey Γ b3 32 tHTl32)
      ubInnerRest bIRTight bIRTight := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  have hEqAm : AmortCalleeHp σ guestCtx (nm "u256_eq")
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p Bal.u256Sg.params vs ∧ ReqOK [] s Γ) 0 0 :=
    amhpCallee_of_cost
      (Inv.calleeCostP_of_calleeCost
        (calleeCost_of_tbl (InitECandidate.Solver.Walk.tblH_sound (σ := σ)) (by decide_cbv)))
      (fun _ _ _ => trivial)
      (FunSpec.mono (hpMono_sumSpecA Bal.u256_cs) fun _ _ _ _ h hpre v hv => (h hpre v hv).1)
  have hAswAm : AmortCalleeHp σ guestCtx (nm "add_storage_write") HpAm.AswPreT bAswTight bAswTight :=
    amhpCallee_of_cost (asw_cost_tight (σ := σ)) (fun _ _ h => h)
      (FunSpec.mono (hpMono_sumSpecA Bal.sumSpec_add_storage_write) fun _ _ _ _ h ⟨Γ, p, hG, hp, hpre⟩ v hv =>
        (h ⟨Γ, p, hG, hp, by
          obtain ⟨_, _, _, _, _, _, _, rfl, _⟩ := hpre
          exact argsOK_allAny (by simp [Bal.swSig]) rfl, hpre⟩ v hv).1)
  have hRswAm : AmortCalleeHp σ guestCtx (nm "remove_storage_write") HpAm.RswPreT bRswTight bRswTight :=
    amhpCallee_of_cost (rsw_cost_tight (σ := σ)) (fun _ _ h => h)
      (FunSpec.mono (hpMono_sumSpecA Bal.sumSpec_remove_storage_write) fun _ _ _ _ h ⟨Γ, p, hG, hp, hpre⟩ v hv =>
        (h ⟨Γ, p, hG, hp, by
          obtain ⟨_, _, _, rfl, _⟩ := hpre
          exact argsOK_allAny (by simp [Bal.rsSig]) rfl, hpre⟩ v hv).1)
  unfold ubInnerRest bIRTight
  refine AmortHp.mono
    (Bn := 1 + 0 + max (1 + bAswTight) (1 + bRswTight))
    (Ba := max (1 + 0) (1 + 0 + max (1 + bAswTight) (1 + bRswTight))) ?_
    (by omega) (by omega)
  refine amhp_dec fun s _ ⟨hs2, he, hidx, Γ, p, hG, hp, hBal, hk2, hk3⟩ vpost hvpost hsh => ?_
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
      b2, b3, IDX, A, B, C, D, rfl, hBal1, hk2_1, hk3_1⟩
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
      b2, b3, IDX, rfl, hBal1⟩

/-! ## 3. Pure-heap amortized `ubLoop2` → `update_builder_from_tx` → `incorporate_tx_into_block` -/

def bInnerNTight : Nat := 1 + bIskH + bIRTight
def bInnerATight : Nat := max (1 + InitECandidate.Solver.Band5.isB) bInnerNTight
def bL2INTight : Nat := 1 + 0 + bInnerNTight
def bL2IATight : Nat := max (1 + 0) (1 + 0 + bInnerATight)
def bILNTight : Nat := (BuilderHeapCountFast.cap32) * (bL2INTight + 1)
def bILATight : Nat := bILNTight + bL2IATight
def bL2BNTight : Nat := 1 + 0 + bILNTight
def bL2BATight : Nat := max (1 + 0) (1 + 0 + bILATight)
def bL2NTight : Nat := (BuilderHeapCountFast.cap20) * (bL2BNTight + 1)
def bL2ATight : Nat := bL2NTight + bL2BATight

def bAWTightN : Nat := (BuilderHeapCount.cap) * (bL1 + 1) + bL2NTight
def bAWTightA : Nat := max ((BuilderHeapCount.cap) * (bL1 + 1)) ((BuilderHeapCount.cap) * (bL1 + 1) + bL2ATight)

def bIncTightN : Nat := (1 + bAWTightN) + (1 + InitECandidate.Solver.Dst.MergeCost.bMerge)
def bIncTightA : Nat := max (1 + bAWTightA) ((1 + bAWTightN) + (1 + InitECandidate.Solver.Dst.MergeCost.bMerge))

private theorem bInnerNTight_le_A : bInnerNTight ≤ bInnerATight := Nat.le_max_right _ _
private theorem bL2INTight_le_A : bL2INTight ≤ bL2IATight := by unfold bL2INTight bL2IATight; have := bInnerNTight_le_A; omega
private theorem bILNTight_le_A : bILNTight ≤ bILATight := by unfold bILATight; omega
private theorem bL2BNTight_le_A : bL2BNTight ≤ bL2BATight := by unfold bL2BNTight bL2BATight; have := bILNTight_le_A; omega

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
      (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "htab_item") (B := 0) rfl))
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

theorem c_inner_amhp (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} {F : Gam → Prop}
    {a2 b2 c2 a3 b3 c3 IDX : BitVec 64}
    (hs2 : E (nm "s2") = some (wv [a2, b2, c2]))
    (he : E (nm "e") = some (wv [a3, b3, c3]))
    (hidx : E (nm "idx") = some (.val (.word IDX)))
    (hk : ∀ Γ, F Γ → SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20 ∧ SrcKey Γ b3 32 tHTl32) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 E F) ubInner bInnerNTight bInnerATight := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  rw [ubInner_eq]
  refine AmortHp.mono (Bn := 1 + bIskH + bIRTight)
    (Ba := max (1 + InitECandidate.Solver.Band5.isB) (1 + bIskH + bIRTight)) ?_
    (by unfold bInnerNTight; omega) (by unfold bInnerATight bInnerNTight; omega)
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
    refine (ir_amhp (a2 := a2) (b2 := b2) (c2 := c2) (a3 := a3) (b3 := b3) (c3 := c3) (IDX := IDX)).pre fun u _ hu => ?_
    rcases hu.symm with rfl
    exact ⟨(lk_set_ne _ _ (by decide)).trans (hLL _ _ hs2),
      (lk_set_ne _ _ (by decide)).trans (hLL _ _ he),
      (lk_set_ne _ _ (by decide)).trans (hLL _ _ hidx),
      Γ1, p1, Struct.G_congr (s := st) hH rfl rfl rfl rfl hG1,
      (Frames.ptrsOf_congr rfl).trans hp1, hBal1,
      srcKey_ext hc.2.2.2.1 (hk Γ hFF).2.1, srcKey_ext hc.2.2.2.1 (hk Γ hFF).2.2⟩

theorem c_l2_inner_body_amhp (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} {F : Gam → Prop} (hF : MonoF F)
    (_hfe : E (nm "e") = none) {a2 b2 c2 IDX CIN : BitVec 64}
    (hs2 : E (nm "s2") = some (wv [a2, b2, c2])) (hidx : E (nm "idx") = some (.val (.word IDX)))
    (hk : ∀ Γ, F Γ → (SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20) ∧ ∃ S ∈ Γ, S.base = CIN ∧ S.ty = tHTh32)
    (JW : BitVec 64) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 (EJ E CIN JW) F) ubL2Inner bL2INTight bL2IATight := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold ubL2Inner
  refine AmortHp.mono (Bn := 1 + 0 + (bInnerNTight + 0)) (Ba := max (1 + 0) (1 + 0 + max bInnerATight (bInnerNTight + 0))) ?_
    (by unfold bL2INTight; omega) (by unfold bL2IATight; have := bInnerNTight_le_A; omega)
  refine citemE_amhp hH (rn := nm "e") (tabv := nm "inner") (iv := nm "j") (th0 := tHTh32) (TW := CIN) (IW := JW)
    (by decide) (by decide) Ent.hord Ent.hL hF ?_ ?_ (fun Γ h => (hk Γ h).2) ?_
  · simp (config := {decide := true}) [EJ, Env.set]
  · simp (config := {decide := true}) [EJ, Env.set]
  intro v
  refine AmortHp.mono (Bn := max bInnerNTight 0 + 0) (Ba := max (max bInnerATight 0) (max bInnerNTight 0 + 0)) ?_
    (by omega) (by have := bInnerNTight_le_A; omega)
  refine amhp_seq (R := fun _ => True) (amhp_ite ?_ ?_) (fun _ _ _ _ _ => trivial) amhp_assign_local
  · intro s' hs' ⟨⟨Γ, hIV, hLL, hFF⟩, hc⟩ hg
    obtain ⟨a3, b3, c3, hv, hItem⟩ := hFF.2
    subst hv
    have heE : ((EJ E CIN JW).set (nm "e") (wv [a3, b3, c3])) (nm "e") = some (wv [a3, b3, c3]) := env_set_self _ _ _
    have ha : a3 ≠ 0 := rf0_ne (hLL _ _ heE) hc
    have hI := hItem ha
    have k3 := hI.2 32 tHTl32 (by decide) (by decide)
    have T := c_inner_amhp Ent hgs (E := (EJ E CIN JW).set (nm "e") (wv [a3, b3, c3]))
      (F := fun Γ => (F Γ ∧ ItemG tHTh32 (wv [a3, b3, c3]) Γ) ∧ SrcKey Γ b3 32 tHTl32)
      (a2 := a2) (b2 := b2) (c2 := c2) (a3 := a3) (b3 := b3) (c3 := c3) (IDX := IDX)
      (by simp (config := {decide := true}) [EJ, Env.set, hs2]) heE
      (by simp (config := {decide := true}) [EJ, Env.set, hidx])
      (fun Γ' h => ⟨(hk Γ' h.1.1).1.1, (hk Γ' h.1.1).1.2, h.2⟩)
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

theorem c_inner_loop_amhp (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} {F : Gam → Prop} (hF : MonoF F)
    (hfr : ∀ x ∈ ubNames3, E x = none) {a2 b2 c2 IDX CIN : BitVec 64}
    (hs2 : E (nm "s2") = some (wv [a2, b2, c2])) (hidx : E (nm "idx") = some (.val (.word IDX)))
    (hk : ∀ Γ, F Γ → (SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20) ∧ ∃ S ∈ Γ, S.base = CIN ∧ S.ty = tHTh32) :
    AmortHp σ guestCtx (fun s => PE ubc Γ0 s0 p0 (EJ E CIN (BitVec.ofNat 64 0)) F s ∧
      BoundedInitializedLoop.LocalCap (nm "icap") (BuilderHeapCountFast.cap32) s)
      (.while (.cmp .less (lvv "j") (lvv "icap")) ubL2Inner) bILNTight bILATight := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hfe : E (nm "e") = none := hfr _ (by simp [ubNames3])
  refine (amhp_while_local_cap (I := fun s => ∃ JW, PE ubc Γ0 s0 p0 (EJ E CIN JW) F s)
    (i := nm "j") (cap := nm "icap") (C := BuilderHeapCountFast.cap32) (body := ubL2Inner)
    (by decide)
    (fun s ⟨JW, h⟩ => ⟨JW, pe_clk hH h⟩)
    (fun s hs ⟨⟨JW, hpe⟩, hc⟩ hg => c_l2_inner_body_amhp Ent hgs hF hfe hs2 hidx hk JW s hs hpe hg) ?_
    (noContB_sound _ (by decide_cbv)) noBrk_ubL2Inner_b6
    (stepsB_sound (nm "j") true _ (by decide_cbv))
    (keepsB_sound (nm "icap") _ (by decide_cbv))).pre ?_
  · intro s hs ⟨⟨JW, hpe⟩, hc⟩ ht hr
    rcases hr with hr | hr
    · exact ⟨_, Band6.inv_of_hoareG (ub_l2_inner_body Ent hgs hF hfr hs2 hidx hk JW) s hs hpe ht hr⟩
    · exact absurd hr (noContB_sound _ (by decide_cbv) s)
  · intro s _ h
    refine ⟨⟨_, h.1⟩, ⟨0, ?_, by decide⟩, h.2⟩
    obtain ⟨Γ, hIV, hLL, hFF⟩ := h.1
    exact hLL (nm "j") _ (by simp [EJ, Env.set])

theorem c_then2_amhp (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} {F : Gam → Prop} (hF : MonoF F)
    (hfr : ∀ x ∈ ubNames3, E x = none) {a2 b2 c2 IDX : BitVec 64}
    (hs2 : E (nm "s2") = some (wv [a2, b2, c2])) (hidx : E (nm "idx") = some (.val (.word IDX)))
    (hk : ∀ Γ, F Γ → (SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20) ∧ Fits Γ (.ptr tHTh32) c2) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 E F) ubThen2 bILNTight bILATight := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold ubThen2
  refine cdecE_amhp hH (G := fun v => v = .val (.word c2)) ?_ ?_
  · intro Γ s' v hP hv
    have h1 : ev s' (.rfield 2 (lvv "s2")) = some (.val (.word c2)) :=
      ev_rfield_wv (ws := [a2, b2, c2]) (le_ev' hP.2 hs2) (i := 2) (by simp)
    rw [h1] at hv; exact (Option.some.inj hv).symm
  intro v hv; subst hv
  refine cdec_cap_amhp hH (C := BuilderHeapCountFast.cap32)
    (by simp (config := {decide := true}) [Env.set]; exact hfr _ (by simp [ubNames3])) ?_ ?_
  · intro Γ s' v hP hv
    obtain ⟨S, hS, hSb, hSt⟩ := (hk Γ hP.2.2).2
    apply BuilderHeapCountFast.count_load_32 (Struct.trk_G hP.1.1) hS
      (by rw [hSt]; decide) (by rw [hSt]; decide) (by rw [hSt]; decide) ?_ hv
    rw [hSb]; exact le_ev hP.2 (env_set_self _ _ _)
  · refine cdecE_keep_cap_amhp hH (G := fun v => v = .val (.word (BitVec.ofNat 64 0))) (by decide) ?_ ?_
    · intro Γ s' v hP hv; rw [ev_cw] at hv; exact (Option.some.inj hv).symm
    · intro v hv; subst hv
      exact c_inner_loop_amhp Ent hgs hF (E := E) hfr hs2 hidx (CIN := c2) (fun Γ h => ⟨(hk Γ h).1, (hk Γ h).2⟩)

theorem c_l2_body_amhp (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} (hfr : ∀ x ∈ ubNames4, E x = none)
    {IDX : BitVec 64} (hidx : E (nm "idx") = some (.val (.word IDX))) (OW IW : BitVec 64) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 (EL2 E OW IW) (FL2 OW)) ubL2Body bL2BNTight bL2BATight := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold ubL2Body
  refine AmortHp.mono (Bn := 1 + 0 + (bILNTight + 0)) (Ba := max (1 + 0) (1 + 0 + max bILATight (bILNTight + 0))) ?_
    (by unfold bL2BNTight; omega) (by unfold bL2BATight; have := bILNTight_le_A; omega)
  refine citemE_amhp hH (rn := nm "s2") (tabv := nm "outer") (iv := nm "i") (th0 := tHTt20) (TW := OW) (IW := IW)
    (by decide) (by decide) Ent.hord Ent.hL (fl2_mono OW) ?_ ?_ (fun Γ h => h) ?_
  · simp (config := {decide := true}) [EL2, Env.set]
  · simp (config := {decide := true}) [EL2, Env.set]
  intro v
  refine AmortHp.mono (Bn := max bILNTight 0 + 0) (Ba := max (max bILATight 0) (max bILNTight 0 + 0)) ?_
    (by omega) (by have := bILNTight_le_A; omega)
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
    have hF' : MonoF (fun Γ => (FL2 OW Γ ∧ ItemG tHTt20 (wv [a2, b2, c2]) Γ) ∧
        (SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20) ∧ Fits Γ (.ptr tHTh32) c2) :=
      fun Γ Γ1 hx ⟨h1, h2, h3⟩ => ⟨⟨fl2_mono OW Γ Γ1 hx h1.1, itemG_mono _ _ Γ Γ1 hx h1.2⟩,
        ⟨srcKey_ext hx h2.1, srcKey_ext hx h2.2⟩, fits_ext hx h3⟩
    have T := c_then2_amhp Ent hgs hF' (E := (EL2 E OW IW).set (nm "s2") (wv [a2, b2, c2])) ?_ (a2 := a2)
      (b2 := b2) (c2 := c2) (IDX := IDX) hsE ?_ (fun Γ h => h.2)
    · exact T s' hs' ⟨Γ, hIV, hLL, ⟨hFF, ⟨k1, k2⟩, hfit⟩⟩ hg
    · intro x hx
      simp only [ubNames3, List.mem_cons, List.not_mem_nil, or_false] at hx
      rcases hx with rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
        simp (config := {decide := true}) [EL2, Env.set] <;> exact hfr _ (by simp [ubNames4, ubNames3])
    · simp (config := {decide := true}) [EL2, Env.set, hidx]
  · exact amhp_skip

theorem c_loop2_amhp (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} (hfr : ∀ x ∈ ubNames4, E x = none)
    {IDX : BitVec 64} (hidx : E (nm "idx") = some (.val (.word IDX))) (OW : BitVec 64) :
    AmortHp σ guestCtx (fun s => PE ubc Γ0 s0 p0 (EL2 E OW (BitVec.ofNat 64 0)) (FL2 OW) s ∧
      BoundedInitializedLoop.LocalCap (nm "cap") (BuilderHeapCountFast.cap20) s)
      ubLoop2 bL2NTight bL2ATight := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold ubLoop2 bL2NTight bL2ATight
  refine (amhp_while_local_cap (I := fun s => ∃ IW, PE ubc Γ0 s0 p0 (EL2 E OW IW) (FL2 OW) s)
    (i := nm "i") (cap := nm "cap") (C := BuilderHeapCountFast.cap20) (body := ubL2Body)
    (by decide)
    (fun s ⟨IW, h⟩ => ⟨IW, pe_clk hH h⟩)
    (fun s hs ⟨⟨IW, hpe⟩, hc⟩ hg => c_l2_body_amhp Ent hgs hfr hidx OW IW s hs hpe hg) ?_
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
  have hcapPost : Hoare σ guestCtx
      (PE ubc Γ0 s0 p0 ((Eb IDX).set (nm "outer") (.val (.word O))) (FL2 O))
      (.assign .local (nm "cap") (ld1 (add2 (lvv "outer") 24)))
      (fun r t => r = none → BoundedInitializedLoop.LocalCap (nm "cap") (BuilderHeapCountFast.cap20) t) := by
    refine BuilderTableLocalFacts.assign_local_cap ?_
    intro s' hs' hP v hv
    obtain ⟨Γ, hIV, hLE⟩ := hP
    obtain ⟨S, hS, hSb, hSt⟩ := hLE.2
    apply BuilderHeapCountFast.count_load_20 (Struct.trk_G hIV.1) hS
      (by rw [hSt]; decide) (by rw [hSt]; decide) (by rw [hSt]; decide) ?_ hv
    rw [hSb]; exact le_ev hLE (env_set_self _ _ _)
  refine AmortHp.mono (Bn := 0 + (0 + (bL2NTight + 0)))
    (Ba := max 0 (0 + max 0 (0 + max bL2ATight (bL2NTight + 0)))) ?_
    (by omega) (by unfold bL2ATight; omega)
  refine amhp_seq (R := fun s =>
    PE ubc Γ0 s0 p0 ((Eb IDX).set (nm "outer") (.val (.word O))) (FL2 O) s ∧
      BoundedInitializedLoop.LocalCap (nm "cap") (BuilderHeapCountFast.cap20) s)
    amhp_assign_local ?_ ?_
  · have hset : Hoare σ guestCtx
        (PE ubc Γ0 s0 p0 ((Eb IDX).set (nm "outer") (.val (.word O))) (FL2 O))
        (.assign .local (nm "cap") (ld1 (add2 (lvv "outer") 24)))
        (fun r t => r = none →
          PE ubc Γ0 s0 p0 ((Eb IDX).set (nm "outer") (.val (.word O))) (FL2 O) t) :=
      Band6.inv_of_hoareG (hassignU hH (by simp (config := {decide := true}) [Eb, E0, Env.set]))
    intro s' hs' hP ht hr; exact ⟨hset s' hs' hP ht hr, hcapPost s' hs' hP ht hr⟩
  have hA2 : HoareG σ guestCtx (PE ubc Γ0 s0 p0 ((Eb IDX).set (nm "outer") (.val (.word O))) (FL2 O))
      (.assign .local (nm "i") (cw 0))
      (RR ubc Γ0 s0 p0 (LE (EL2 (Eb IDX) O (BitVec.ofNat 64 0)) (FL2 O))) := by
    refine hoareG_conseq (hassignT hH (fun v => v = .val (.word (BitVec.ofNat 64 0))) ?_)
      (fun _ _ h => h) (fun r t _ _ hq => rr_mono (fun Γ t ⟨v', hv', hl⟩ => by subst hv'; exact hl) hq)
    intro Γ s' v hP hv; rw [ev_cw] at hv; exact (Option.some.inj hv).symm
  refine amhp_seq (R := fun s =>
    PE ubc Γ0 s0 p0 (EL2 (Eb IDX) O (BitVec.ofNat 64 0)) (FL2 O) s ∧
      BoundedInitializedLoop.LocalCap (nm "cap") (BuilderHeapCountFast.cap20) s)
    amhp_assign_local ?_ ?_
  · intro s' hs' hP ht hr
    exact ⟨Band6.inv_of_hoareG hA2 s' hs' hP.1 ht hr,
      BuilderTableLocalFacts.local_cap_kept (keeps_assign .local _ (Or.inr (by decide))) hP.2 (Or.inl hr)⟩
  refine amhp_seq (R := fun _ => True) (c_loop2_amhp Ent hgs (IDX := IDX) (E := Eb IDX) ?_ ?_ O)
    (fun s _ _ _ _ => trivial) amhp_return
  · intro x hx
    simp only [ubNames4, ubNames3, List.mem_cons, List.not_mem_nil, or_false] at hx
    rcases hx with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
      simp (config := {decide := true}) [Eb, E0, Env.set]
  · simp (config := {decide := true}) [Eb, Env.set]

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

theorem c_aw_amhp (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) (IDX A : BitVec 64) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 ((Eb IDX).set (nm "aw") (.val (.word A))) (FL A))
      (.dec (nm "cap") .one (ld1 (add2 (lvv "aw") 24))
        (.dec (nm "i") .one (cw 0) (.seq ubLoop1 ubRest))) bAWTightN bAWTightA := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  refine cdecE_amhp hH (G := fun v => ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ BuilderHeapCount.cap) ?_ ?_
  · intro Γ s' v hP hv
    obtain ⟨S, hS, hSb, hSt⟩ := hP.2.2
    apply BuilderHeapCount.count_load (Struct.trk_G hP.1.1) hS (by rw [hSt]; decide) ?_ hv
    rw [hSb]; exact le_ev hP.2 (env_set_self _ _ _)
  rintro v ⟨CW, rfl, hCW⟩
  refine cdecE_amhp hH (G := fun v => v = .val (.word (BitVec.ofNat 64 0))) ?_ ?_
  · intro Γ s' v hP hv; rw [ev_cw] at hv; exact (Option.some.inj hv).symm
  intro v hv; subst hv
  have hLoop1Am : AmortHp σ guestCtx (PE ubc Γ0 s0 p0 (EL IDX A CW (BitVec.ofNat 64 0)) (FL A))
      ubLoop1 ((BuilderHeapCount.cap) * (bL1 + 1)) ((BuilderHeapCount.cap) * (bL1 + 1)) := by
    refine amhp_of_cost (c_loop1 Ent IDX A CW hCW) fun s hs hpe hg hN => ?_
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
  refine (AmortHp.mono
    (Bn := (1 + bAWTightN) + ((1 + InitECandidate.Solver.Dst.MergeCost.bMerge) + 0))
    (Ba := max (1 + bAWTightA) ((1 + bAWTightN) +
      max (1 + InitECandidate.Solver.Dst.MergeCost.bMerge) ((1 + InitECandidate.Solver.Dst.MergeCost.bMerge) + 0)))
    (amhp_seq cu (Band6.inv_of_hoareG hU) (amhp_seq (R := fun _ => True) cm (fun _ _ _ _ _ => trivial) amhp_return))
    (by omega) (by omega)) s0 hs0
    ⟨Γ0, ⟨Struct.trk_refl hG0 hp0, fun _ _ => rfl⟩, fun x v h => by simp [E0] at h, trivial⟩ hg

def bIncTight : Nat := bIncTightA

theorem incorp_amhp_symm :
    AmortCalleeHp σ guestCtx (nm "incorporate_tx_into_block") UbPreHp bIncTight bIncTight := by
  intro vs body callee rs hl
  exact (incorp_amhp vs body callee rs hl).mono (Nat.le_max_right _ _) le_rfl

end InitECandidate.Solver.Tight2

