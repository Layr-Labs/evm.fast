import InitECandidate.Solver.Dst.Msc
import InitECandidate.Solver.Improvements.BuilderHeapCountFast

/-!
# Storage deletion in the account clear path

A successful lookup in the outer tHTt20 table returns a tHTh32 table.
Its four disjoint regions are all in the heap. Each entry requires
at least two positions of 32 + 8 + 32 bytes each, in addition to
the 88-byte header. The general live-span count also allows scratch
space and does not charge the complete table footprint.

This specialization of Dst.Ds and Dst.Msc uses the heap count for
the inner storage table only. The outer deletion table is tHTs20,
whose arrays can grow from scratch into the heap. Its count and the
generic live-span bounds used by merge and union remain unchanged.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Dst.HeapClear
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.Htab

variable {σ : Type}

private def storageCap : Nat := BuilderHeapCountFast.cap32

/-! ## `sk_make` preserves `G` without needing `JrNZ` (`memcpy` at `D ≤ nullMax` always errors) -/

private theorem align_toNat_le (a : BitVec 64) : (panByteAlignHOL a).toNat ≤ a.toNat := by
  unfold panByteAlignHOL
  dsimp only
  rw [BitVec.toNat_ofNat]
  have h1 : a.toNat / 8 * 8 ≤ a.toNat := Nat.div_mul_le_self _ _
  have h2 : a.toNat < 2 ^ 64 := a.isLt
  have h8 : 2 ^ (64 / 8).log2 = 8 := by decide
  rw [h8, Nat.mod_eq_of_lt (by omega)]
  exact h1

private theorem memcpy20_ne_ret {s : State σ} (hs : InCtx s guestCtx) {D S : BitVec 64}
    (hD : D.toNat ≤ nullMax)
    (hd : s.locals.lookup (nm "dst") = some (.val (.word D)))
    (hsrc : s.locals.lookup (nm "src") = some (.val (.word S)))
    (hn : s.locals.lookup (nm "n") = some (.val (.word (BitVec.ofNat 64 20)))) :
    ∀ v, (evaluateHOLFiniteState s Inv.mcBody).1 ≠ some (.returned v) := by
  intro v hret
  let : ∀ (u : State σ), DecidablePred u.memaddrs := fun u y => Classical.propDecidable (u.memaddrs y)
  have hma_not : ¬ s.memaddrs D := by
    intro h
    have h1 := nullSafe_guestCtx D (hs.2.1 ▸ h)
    unfold nullMax at hD; unfold heapBase at h1; omega
  have hma_not_al : ¬ s.memaddrs (panByteAlignHOL D) := by
    intro h
    have h1 := nullSafe_guestCtx (panByteAlignHOL D) (hs.2.1 ▸ h)
    have h2 := align_toNat_le D
    unfold nullMax at hD; unfold heapBase at h1; omega
  unfold Inv.mcBody at hret
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec (nm "i") .one (cw 0) _)] at hret
  simp only [evalHOLExact, cw, shapeEqHOL, shapeOfHOLExact, ↓reduceIte] at hret
  set s1 := setVarHOLFinite (nm "i") (.val (.word (BitVec.ofNat 64 0))) s with hs1
  have hs1_d : s1.locals.lookup (nm "dst") = some (.val (.word D)) := (lk_set_ne _ _ (by decide)).trans hd
  have hs1_s : s1.locals.lookup (nm "src") = some (.val (.word S)) := (lk_set_ne _ _ (by decide)).trans hsrc
  have hs1_n : s1.locals.lookup (nm "n") = some (.val (.word (BitVec.ofNat 64 20))) := (lk_set_ne _ _ (by decide)).trans hn
  have hs1_i : s1.locals.lookup (nm "i") = some (.val (.word (BitVec.ofNat 64 0))) := lk_set_self _ _ _
  have hge8 : ev s1 (Inv.geN 8) = some (.val (.word 1)) := by
    unfold Inv.geN
    have h1 := ev_cmp (o := .notLower) (by rw [ev_lv]; exact hs1_n)
      (ev_add2 (by rw [ev_lv]; exact hs1_i) (ev_cw s1 8))
    have hcmp : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notLower (BitVec.ofNat 64 20)
        (BitVec.ofNat 64 8) = true := by decide
    simpa [hcmp] using h1
  have hge32 : ev s1 (Inv.geN 32) = some (.val (.word 0)) := by
    unfold Inv.geN
    have h1 := ev_cmp (o := .notLower) (by rw [ev_lv]; exact hs1_n)
      (ev_add2 (by rw [ev_lv]; exact hs1_i) (ev_cw s1 32))
    have hcmp : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notLower (BitVec.ofNat 64 20)
        (BitVec.ofNat 64 32) = false := by decide
    simpa [hcmp] using h1
  have hal_ev : ev s1 Inv.mcAligned =
      some (.val (.word (if Flapjack.Compiler.Encoders.Asm.wordCmpHOL .equal
        ((D ||| S) &&& BitVec.ofNat 64 7) (BitVec.ofNat 64 0) then 1 else 0))) := by
    unfold Inv.mcAligned Inv.alE
    have hor : ev s1 (.op .or [lv (nm "dst"), lv (nm "src")]) = some (.val (.word (D ||| S))) :=
      ev_or2 (by rw [ev_lv]; exact hs1_d) (by rw [ev_lv]; exact hs1_s)
    have hand : ev s1 (.op .and [.op .or [lv (nm "dst"), lv (nm "src")], cw 7]) =
        some (.val (.word ((D ||| S) &&& BitVec.ofNat 64 7))) := by
      unfold ev at hor ⊢
      simp only [evalHOLExact, evalListHOLExact, cw] at hor ⊢
      rw [hor]
      rfl
    exact ev_cmp (o := .equal) hand (ev_cw s1 0)
  have hstW_err : ∀ t : State σ, t.locals = s1.locals → t.memaddrs = s1.memaddrs →
      (evaluateHOLFiniteState t (Inv.stW 0)).1 = some .error := by
    intro t htloc htma
    unfold Inv.stW
    rw [evaluateHOLFiniteState_eq_evaluate_def t (.store _ _)]
    dsimp only
    have ht_d : t.locals.lookup (nm "dst") = some (.val (.word D)) := by rw [htloc]; exact hs1_d
    have ht_i : t.locals.lookup (nm "i") = some (.val (.word (BitVec.ofNat 64 0))) := by rw [htloc]; exact hs1_i
    have hadd0 : D + BitVec.ofNat 64 0 = D := BitVec.add_zero D
    have ht_add0 : ev t (Inv.oE "dst" 0) = some (.val (.word D)) := by
      unfold Inv.oE
      have h := ev_add2 (s := t) (by rw [ev_lv]; exact ht_d) (by rw [ev_lv]; exact ht_i)
      rwa [hadd0] at h
    unfold ev at ht_add0
    rw [ht_add0]
    dsimp only
    cases hl : @evalHOLExact 64 σ _ t.toExact (fun y => Classical.propDecidable (t.memaddrs y))
        (.load .one (Inv.oE "src" 0)) with
    | none => simp
    | some vl =>
        dsimp only
        obtain ⟨_, _, _, rfl⟩ := ev_load_one (s := t) hl
        have hnd : ¬ t.memaddrs D := by rw [htma]; exact hma_not
        simp [flattenHOL, panMemStoresHOL, panMemStoreHOL, hnd]
  have hstB_err : ∀ t : State σ, t.locals = s1.locals → t.memaddrs = s1.memaddrs →
      (evaluateHOLFiniteState t (Inv.stB 0)).1 = some .error := by
    intro t htloc htma
    unfold Inv.stB
    rw [evaluateHOLFiniteState_eq_evaluate_def t (.storeByte _ _)]
    dsimp only
    have ht_d : t.locals.lookup (nm "dst") = some (.val (.word D)) := by rw [htloc]; exact hs1_d
    have ht_i : t.locals.lookup (nm "i") = some (.val (.word (BitVec.ofNat 64 0))) := by rw [htloc]; exact hs1_i
    have hadd0 : D + BitVec.ofNat 64 0 = D := BitVec.add_zero D
    have ht_add0 : ev t (Inv.oE "dst" 0) = some (.val (.word D)) := by
      unfold Inv.oE
      have h := ev_add2 (s := t) (by rw [ev_lv]; exact ht_d) (by rw [ev_lv]; exact ht_i)
      rwa [hadd0] at h
    unfold ev at ht_add0
    rw [ht_add0]
    dsimp only
    cases hl : @evalHOLExact 64 σ _ t.toExact (fun y => Classical.propDecidable (t.memaddrs y))
        (.loadByte (Inv.oE "src" 0)) with
    | none => simp
    | some vl =>
        cases vl with
        | val wl =>
            cases wl with
            | word wb =>
                dsimp only
                have hfl : @panMemStoreByteWord8HOL 64 _ t.memory t.memaddrs
                    (fun y => Classical.propDecidable (t.memaddrs y)) t.be D (BitVec.truncate 8 wb) = none := by
                  cases hres : @panMemStoreByteWord8HOL 64 _ t.memory t.memaddrs
                      (fun y => Classical.propDecidable (t.memaddrs y)) t.be D (BitVec.truncate 8 wb) with
                  | none => rfl
                  | some m' => exact absurd (Inv.storeByte_eq hres).1 (by rw [htma]; exact hma_not_al)
                simp [hfl]
        | rStruct _ => simp
        | nStruct _ => simp
  have hwhile_bad : ∀ (b : ProgHOL 64),
      (∀ t : State σ, t.locals = s1.locals → t.memaddrs = s1.memaddrs →
        (evaluateHOLFiniteState t b).1 = some .error) →
      (evaluateHOLFiniteState s1 (.while (Inv.geN 8) b)).1 = some .timeOut ∨
      (evaluateHOLFiniteState s1 (.while (Inv.geN 8) b)).1 = some .error := by
    intro b hb
    rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.while (Inv.geN 8) b)]
    dsimp only
    rw [show s1.evalHOLFinite (Inv.geN 8) = some (.val (.word 1)) from hge8]
    dsimp only
    rw [if_pos (by decide)]
    by_cases hclk : s1.clock = 0
    · left; simp [hclk]
    · right; simp only [hclk, ↓reduceIte]
      have hbe := hb s1.decClockHOLFinite rfl rfl
      rw [hbe]
  rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.seq (.ite Inv.mcAligned _ .skip) Inv.mcTail)] at hret
  dsimp only at hret
  rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.ite Inv.mcAligned _ .skip)] at hret
  dsimp only at hret
  unfold ev at hal_ev
  rw [hal_ev] at hret
  by_cases hal : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .equal
      ((D ||| S) &&& BitVec.ofNat 64 7) (BitVec.ofNat 64 0) = true
  · simp only [hal, ↓reduceIte, show ((1 : BitVec 64) = 0) = false by decide, Bool.false_eq_true] at hret
    rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.seq (.while (Inv.geN 32) Inv.cpW32) _)] at hret
    dsimp only at hret
    rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.while (Inv.geN 32) Inv.cpW32)] at hret
    dsimp only at hret
    rw [show s1.evalHOLFinite (Inv.geN 32) = some (.val (.word 0)) from hge32] at hret
    simp only [show ((0 : BitVec 64) ≠ 0) = false by decide, Bool.false_eq_true, ↓reduceIte] at hret
    have hbw := hwhile_bad Inv.cpW8 fun t htloc htma => by
      unfold Inv.cpW8
      rw [evaluateHOLFiniteState_eq_evaluate_def t (.seq (Inv.stW 0) _)]
      dsimp only
      have h1 := hstW_err t htloc htma
      rw [h1]; exact h1
    rcases hbw with h | h <;> (rw [h] at hret; dsimp only at hret; rw [h] at hret; cases hret)
  · simp only [hal, Bool.false_eq_true, ↓reduceIte, evaluateHOLFiniteState_skip] at hret
    unfold Inv.mcTail at hret
    rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.seq (.while (Inv.geN 8) Inv.cpB8) _)] at hret
    dsimp only at hret
    have hbb := hwhile_bad Inv.cpB8 fun t htloc htma => by
      unfold Inv.cpB8
      rw [evaluateHOLFiniteState_eq_evaluate_def t (.seq (Inv.stB 0) _)]
      dsimp only
      have h1 := hstB_err t htloc htma
      rw [h1]; exact h1
    rcases hbb with h | h <;> (rw [h] at hret; dsimp only at hret; rw [h] at hret; cases hret)

private theorem G_congr_lk {C : Cfg} {H : Hooks σ} (hH : HooksLawful C H) {Γ : Gam} {s t : State σ}
    (hm : t.memory = s.memory) (hg : ∀ g, t.globals.lookup g = s.globals.lookup g)
    (hd : t.memaddrs = s.memaddrs) (hb : t.be = s.be) (h : G C H Γ s) : G C H Γ t := by
  obtain ⟨p, hp, hord, hL, hF, hT, hGl, hW⟩ := h
  have hgw : ∀ g, gword t g = gword s g := fun g => by unfold gword; rw [hg g]
  have hpt : ptrsOf t = ptrsOf s := by unfold ptrsOf; rw [hgw, hgw, hgw]
  refine ⟨p, hpt ▸ hp, hord, hL, hm ▸ hF, hm ▸ hT, fun g k hk => ?_, fun o ho => ?_⟩
  · obtain ⟨v, hv, hf⟩ := hGl g k hk
    exact ⟨v, by rw [hgw]; exact hv, hf⟩
  · exact (hH.2 Γ s t o (hW o ho) hd hb (fun x _ => by rw [hm]) (fun g _ => by rw [hg g])).1

private theorem sk_make_csumm :
    CSumm σ guestCtx guestC (HRd σ) (nm "sk_make")
      ⟨[.any, .any], [(.fits (.ptr 24))], [], false⟩ [⟨nm "sk_buf", 24, [], false⟩] :=
  ctab% Rec.tab26_guestR

private theorem dsLoopBody_amort_G :
    Tight2.Amort1 (fun (t : State σ) => ∃ Γ, G guestC (HRd σ) Γ t) dsLoopBody bBodyFast := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold dsLoopBody bBodyFast
  refine Tight2.amort1_decCall (Pre := fun _ _ => True) (Tight2.htab_item_amort1 (σ := σ))
    (fun _ _ _ _ _ _ => trivial) (HtabEntries.funSpec_item_j guestCtx_code) ?_
  intro s _ ⟨Γ, hG⟩ _ _ cal v st ⟨hm, hg, hma, hbe, _⟩ _ _
  have hGu : G guestC (HRd σ) Γ (setVarHOLFinite (nm "s") v { st with locals := s.locals }) :=
    G_congr_lk hH hm hg hma hbe hG
  refine Tight2.Amort1.pre (P := fun t => ∃ Γ, G guestC (HRd σ) Γ t) ?_
    (by rintro _ _ rfl; exact ⟨Γ, hGu⟩)
  refine Tight2.amort1_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Tight2.amort1_of_cost_gwFree (cost_assign _ _ _) (by decide_cbv))
  refine Tight2.amort1_ite ?_ (Tight2.amort1_of_cost_gwFree cost_skip (by decide_cbv))
  refine Tight2.amort1_decCall (Pre := fun _ _ => True)
    (Tight2.sk_make_amort1 (σ := σ))
    (fun _ _ _ _ _ _ => trivial) sk_make_funSpec_G ?_
  intro s1 _ ⟨⟨Γ1, hG1⟩, _⟩ _ _ cal1 v1 st1 hsk _ hsh1
  obtain ⟨kw, rfl⟩ := val_of_shapeEq_one' hsh1
  have hG1e : G guestC (HRd σ) Γ1 (callEntryStateHOLFinite s1 cal1) := G_congr hH rfl rfl rfl rfl hG1
  obtain ⟨Γ2, hG2, -, -, -⟩ := hsk kw rfl Γ1 hG1e
  refine Tight2.amort1_callD (Tight2.htab_set_amort (σ := σ)) ?_
  rintro _ hu rfl vs' hvs' cal'
  set u := setVarHOLFinite (nm "k") (.val (.word kw)) { st1 with locals := s1.locals }
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  have hG2u : G guestC (HRd σ) Γ2 u := G_congr hH rfl rfl rfl rfl hG2
  obtain ⟨T, rfl, o, ho, hob, hot⟩ := reads_fits hu hG2u ha1
  rw [ev_lv, lk_set_self] at ha2; cases ha2
  rw [ev_cw] at ha3; cases ha3
  exact newLeafPre_of_G Hooks.htabHooks_guestR
    (G_congr hH rfl rfl rfl rfl hG2u) ho hob (by rw [hot]; exact Hooks.hkOf_of_tab (by decide))

private theorem dsLoopBody_pres_G :
    Hoare σ guestCtx (fun t => ∃ Γ, G guestC (HRd σ) Γ t) dsLoopBody
      (fun _ t => ∃ Γ, G guestC (HRd σ) Γ t) := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold dsLoopBody
  refine Mpt.Leaves.hoare_decCallL (HtabEntries.funSpec_item_j guestCtx_code)
    (fun _ _ _ h => by obtain ⟨Γ, hG⟩ := h; exact ⟨Γ, G_congr hH rfl rfl rfl rfl hG⟩) ?_
  intro s _ ⟨Γ, hG⟩ _ _ cal v st ⟨hm, hg, hma, hbe, _⟩ _ _
  have hGu : G guestC (HRd σ) Γ (setVarHOLFinite (nm "s") v { st with locals := s.locals }) :=
    G_congr_lk hH hm hg hma hbe hG
  refine hoare_pre (P := fun t => ∃ Γ, G guestC (HRd σ) Γ t) ?_
    (by rintro _ _ rfl; exact ⟨Γ, hGu⟩)
  refine hoare_seq (R := fun _ t => ∃ Γ, G guestC (HRd σ) Γ t) ?_ (fun _ _ _ _ _ h => h) ?_
  · refine Spec.hoare_ite ?_ (Spec.hoare_skip fun _ _ h => h.1)
    refine Mpt.Leaves.hoare_decCallL sk_make_funSpec_G
      (fun _ _ _ h => by obtain ⟨Γ', hG'⟩ := h; exact ⟨Γ', G_congr hH rfl rfl rfl rfl hG'⟩) ?_
    intro s1 _ ⟨⟨Γ1, hG1⟩, _⟩ _ _ cal1 v1 st1 hsk _ hsh1
    obtain ⟨kw, rfl⟩ := val_of_shapeEq_one' hsh1
    have hG1e : G guestC (HRd σ) Γ1 (callEntryStateHOLFinite s1 cal1) := G_congr hH rfl rfl rfl rfl hG1
    obtain ⟨Γ2, hG2, hfitK, -, -⟩ := hsk kw rfl Γ1 hG1e
    have hcs := HtabEntries.csumm_htab_set (σ := σ) (X := guestCtx) (H := Hooks.guestHooksR)
      Rec.foldOK_guestR Hooks.guestHooksR_mono Hooks.htabHooks_guestR (th := tHTh52) (by decide)
    refine hoare_callD (summ_funSpec hcs) ?_
    rintro _ hu rfl vs' hvs' cal' v' st' hR _
    set u := setVarHOLFinite (nm "k") (.val (.word kw)) { st1 with locals := s1.locals }
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    have hG2u : G guestC (HRd σ) Γ2 u := G_congr hH rfl rfl rfl rfl hG2
    obtain ⟨T, rfl, o, ho, hob, hot⟩ := reads_fits hu hG2u ha1
    rw [ev_lv, lk_set_self] at ha2; cases ha2
    rw [ev_cw] at ha3; cases ha3
    obtain ⟨p2, hp2, hord2, hL2, -⟩ := id hG2u
    obtain ⟨ok, hok, hokb, hokt⟩ := hfitK
    have hsc : ∀ k, (guestC.ty ok.ty).slot k = .scalar := fun k => by
      rw [hokt]; rfl
    have hsz : ok.lo + htKL tHTh52 ≤ ok.hi := by
      have h1 := (hL2.1 ok hok).2.2.2.1
      rw [hokt] at h1
      have : (guestC.ty tB64).minSz = 64 := rfl
      have : htKL tHTh52 = 52 := by decide
      unfold Obj.lo Obj.hi; omega
    have hargsOK : ArgsOK guestC Γ2 p2 (HtabEntries.setSig tHTh52).params
        [.val (.word T), .val (.word kw), .val (.word (BitVec.ofNat 64 1))] := by
      refine ⟨rfl, fun i pt w hpt hw => ?_⟩
      match i, hpt, hw with
      | 0, hpt, hw => cases hpt; cases hw; exact ⟨T, rfl, o, ho, hob, hot⟩
      | 1, hpt, hw =>
          cases hpt; cases hw
          exact ⟨kw, rfl, Struct.bufOK_obj hord2 hL2 hok hsc (by unfold Obj.lo; rw [hokb])
            (by unfold Obj.lo at hsz; rw [hokb] at hsz; exact hsz)⟩
      | 2, hpt, _ => cases hpt; trivial
      | _ + 3, hpt, _ => simp [HtabEntries.setSig] at hpt
    obtain ⟨Γ3, _, _, hc', -⟩ := hR (by simp [Good]) (by simp [Abortive]) Γ2
      (G_congr hH rfl rfl rfl rfl hG2u) ⟨p2, hp2, hargsOK⟩ HtabEntries.reqOK_tab
    exact ⟨Γ3, G_congr hH rfl rfl rfl rfl hc'.2.2.2.2.2.1⟩
  · refine hoare_assignK fun t _ ⟨Γ', hG'⟩ _ _ _ => ⟨Γ', G_congr hH rfl rfl rfl rfl hG'⟩

private theorem while_costP_G :
    Inv.CostP σ guestCtx (fun t => LI storageCap t ∧ ∃ Γ, G guestC (HRd σ) Γ t) dsWhile
      (storageCap * (bBodyFast + 1) + (MemSafe.heapEnd - MemSafe.heapBase)) := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have hC : storageCap < 2 ^ 63 := by decide
  unfold dsWhile
  refine Tight2.amort1_to_costP
    (Tight2.amort1_while_exact
      (I := fun t => LI storageCap t ∧ ∃ Γ, G guestC (HRd σ) Γ t) mu storageCap
      (fun s ⟨h1, Γ, hG⟩ => ⟨h1, Γ, G_congr hH rfl rfl rfl rfl hG⟩) (fun _ => rfl)
      (dsLoopBody_amort_G.pre fun _ _ ⟨⟨_, hG⟩, _⟩ => hG) ?_ ?_ ?_ ?_)
    (fun _ h => Tight2.hpPot1_of_G h.2.choose_spec)
  · intro s hs ⟨⟨hI, hG⟩, hc⟩ _ hr
    exact ⟨(body_step hC s hI hc hr).1,
      dsLoopBody_pres_G s hs hG (by rcases hr with h | h <;> simp [Tracked, h])⟩
  · intro s _ ⟨⟨w, x, hw, hx, hwC, hxw⟩, _⟩ _
    rw [mu_eq hw hx]; omega
  · intro s _ ⟨⟨w, x, hw, hx, hwC, hxw⟩, _⟩ hc
    have := guard_lt hx hw (by omega) hxw hc
    rw [mu_eq hw hx]; omega
  · intro k s _ ⟨⟨hI, _⟩, hc, hk⟩ _ hr
    have := (body_step hC s hI hc hr).2
    omega

private theorem sk_make_funSpec_G_ext :
    FunSpec σ guestCtx (nm "sk_make") (fun _vs s r u =>
      ∀ w : BitVec 64, r = .returned (.val (.word w)) → ∀ Γ, G guestC (HRd σ) Γ s →
      ∃ Γ', G guestC (HRd σ) Γ' u ∧ Ext Γ Γ' ∧ u.globals.lookup (nm "journal") = s.globals.lookup (nm "journal") ∧
        Fits Γ' (.ptr tB64) w ∧ u.memaddrs = s.memaddrs ∧ u.be = s.be) := by
  intro vs body callee rs hl s hs hloc r hr w hv Γ hG
  have hl' := hl; rw [guestCtx_code] at hl'
  obtain ⟨rfl, -, A, B, rfl, hsA, hsB, hA, hB⟩ := lookupCode_two code_sk_make (by decide) hl'
  obtain ⟨p, hp, hord, hL, hF, hT, hGl, hW⟩ := id hG
  obtain ⟨sb, hsb, hfit⟩ := hGl (nm "sk_buf") _ gt_sk_buf
  rcases hfit with hnull | ⟨o, ho, hob, hot⟩
  · exfalso
    let : DecidablePred s.memaddrs := fun y => Classical.propDecidable (s.memaddrs y)
    have hsb_lk : s.globals.lookup (nm "sk_buf") = some (.val (.word sb)) := AllocImpl.lookup_of_gword hsb
    unfold skBody at hr
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (callD (nm "memcpy") _) _)] at hr; dsimp only at hr
    unfold callD at hr
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.call (some (none, none)) (nm "memcpy") _)] at hr; dsimp only at hr
    obtain ⟨wA, rfl⟩ := val_of_shapeEq_one hsA
    have hevs : evs s [.var .global (nm "sk_buf"), lv (nm "addr"), cw 20] =
        some [.val (.word sb), .val (.word wA), .val (.word (BitVec.ofNat 64 20))] :=
      evs_cons (by simp only [ev, evalHOLExact]; exact hsb_lk)
        (evs_cons (by rw [ev_lv, hloc]; exact hA) (evs_cons (ev_cw s 20) evs_nil))
    rw [show s.evalListHOLFinite [.var .global (nm "sk_buf"), lv (nm "addr"), cw 20] =
        some [.val (.word sb), .val (.word wA), .val (.word (BitVec.ofNat 64 20))] from hevs] at hr
    dsimp only at hr
    cases hlk : PanSemStateFiniteExact.lookupCodeHOLFinite s.code.lookup (nm "memcpy")
        [.val (.word sb), .val (.word wA), .val (.word (BitVec.ofNat 64 20))] with
    | none => rw [hlk] at hr; simp [hv] at hr
    | some res =>
      rcases res with ⟨mcB, mcC, mcRs⟩
      rw [hlk] at hr; dsimp only at hr
      have hlk' := hlk; rw [hs.1, guestCtx_code] at hlk'
      obtain ⟨rfl, -, A', B', C', hvs', -, -, -, hdst, hsrc, hn⟩ :=
        Inv.lookupCode_three_full Inv.code_memcpy (by decide) (by decide) (by decide) hlk'
      simp only [List.cons.injEq, and_true] at hvs'; obtain ⟨rfl, rfl, rfl⟩ := hvs'
      by_cases hclk : s.clock = 0
      · simp [hclk, hv] at hr
      · simp only [hclk, ↓reduceIte] at hr
        set s_mc := callEntryStateHOLFinite s mcC
        have hne := memcpy20_ne_ret (s := s_mc) hs (Nat.le_of_lt hnull) hdst hsrc hn
        cases hmc : evaluateHOLFiniteState s_mc Inv.mcBody with
        | mk rmc stmc =>
          rw [hmc] at hr
          cases rmc with
          | none => simp [hv] at hr
          | some rm => cases rm with
            | returned v' => exact hne v' (by rw [hmc])
            | _ => simp [hv] at hr
  · have hreq : ReqOK [⟨nm "sk_buf", 24, [], false⟩] s Γ := by
      intro c hc _; simp only [List.mem_cons, List.not_mem_nil, or_false] at hc; subst hc
      exact ⟨o, ho, hot, hob ▸ hsb⟩
    have hargs : ArgsOK guestC Γ p [.any, .any] [A, B] := by
      refine ⟨rfl, fun i pt _ hpt _ => ?_⟩
      match i, hpt with
      | 0, hpt => cases hpt; trivial
      | 1, hpt => cases hpt; trivial
      | _ + 2, hpt => simp at hpt
    obtain ⟨Γ', p1, p2, hc, -⟩ := sk_make_csumm [A, B] skBody callee rs hl s hs hloc r hr
      (by rw [hv]; simp [Good]) (by rw [hv]; simp [Abortive]) Γ hG ⟨p, hp, hargs⟩ hreq
    obtain ⟨-, -, -, hext, -, hG', -, hgl, -, hret⟩ := hc
    have hfw := hret (.val (.word w)) hv 0 _ w rfl (by simp [flattenHOL])
    exact ⟨Γ', hG', hext, hgl (nm "journal") (by decide) (by decide),
      hfw, memaddrs_preserved s skBody, Inv.be_preserved s skBody⟩

private theorem dsLoopBody_pres_G_ext {Γ0 : Gam} {wJr : Option (ValueHOL 64)} :
    Hoare σ guestCtx (fun t => ∃ Γ, G guestC (HRd σ) Γ t ∧ Ext Γ0 Γ ∧ t.globals.lookup (nm "journal") = wJr)
      dsLoopBody
      (fun _ t => ∃ Γ, G guestC (HRd σ) Γ t ∧ Ext Γ0 Γ ∧ t.globals.lookup (nm "journal") = wJr) := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold dsLoopBody
  refine Mpt.Leaves.hoare_decCallL (HtabEntries.funSpec_item_j guestCtx_code)
    (fun _ _ _ h => by obtain ⟨Γ', hG', he', hj'⟩ := h; exact ⟨Γ', G_congr hH rfl rfl rfl rfl hG', he', hj'⟩) ?_
  intro s _ ⟨Γ, hG, he0, hj0⟩ _ _ cal v st ⟨hm, hg, hma, hbe, _⟩ _ _
  have hGu : G guestC (HRd σ) Γ (setVarHOLFinite (nm "s") v { st with locals := s.locals }) :=
    G_congr_lk hH hm hg hma hbe hG
  have hju : (setVarHOLFinite (nm "s") v { st with locals := s.locals }).globals.lookup (nm "journal") = wJr :=
    (hg (nm "journal")).trans hj0
  refine hoare_pre (P := fun t => ∃ Γ, G guestC (HRd σ) Γ t ∧ Ext Γ0 Γ ∧ t.globals.lookup (nm "journal") = wJr) ?_
    (by rintro _ _ rfl; exact ⟨Γ, hGu, he0, hju⟩)
  refine hoare_seq (R := fun _ t => ∃ Γ, G guestC (HRd σ) Γ t ∧ Ext Γ0 Γ ∧ t.globals.lookup (nm "journal") = wJr)
    ?_ (fun _ _ _ _ _ h => h) ?_
  · refine Spec.hoare_ite ?_ (Spec.hoare_skip fun _ _ h => h.1)
    refine Mpt.Leaves.hoare_decCallL sk_make_funSpec_G_ext
      (fun _ _ _ h => by obtain ⟨Γ', hG', he', hj'⟩ := h; exact ⟨Γ', G_congr hH rfl rfl rfl rfl hG', he', hj'⟩) ?_
    intro s1 _ ⟨⟨Γ1, hG1, he1, hj1⟩, _⟩ _ _ cal1 v1 st1 hsk _ hsh1
    obtain ⟨kw, rfl⟩ := val_of_shapeEq_one' hsh1
    have hG1e : G guestC (HRd σ) Γ1 (callEntryStateHOLFinite s1 cal1) := G_congr hH rfl rfl rfl rfl hG1
    obtain ⟨Γ2, hG2, he2, hj2, hfitK, -, -⟩ := hsk kw rfl Γ1 hG1e
    have hcs := HtabEntries.csumm_htab_set (σ := σ) (X := guestCtx) (H := Hooks.guestHooksR)
      Rec.foldOK_guestR Hooks.guestHooksR_mono Hooks.htabHooks_guestR (th := tHTh52) (by decide)
    refine hoare_callD (summ_funSpec hcs) ?_
    rintro _ hu rfl vs' hvs' cal' v' st' hR _
    set u := setVarHOLFinite (nm "k") (.val (.word kw)) { st1 with locals := s1.locals }
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    have hG2u : G guestC (HRd σ) Γ2 u := G_congr hH rfl rfl rfl rfl hG2
    obtain ⟨T, rfl, o, ho, hob, hot⟩ := reads_fits hu hG2u ha1
    rw [ev_lv, lk_set_self] at ha2; cases ha2
    rw [ev_cw] at ha3; cases ha3
    obtain ⟨p2, hp2, hord2, hL2, -⟩ := id hG2u
    obtain ⟨ok, hok, hokb, hokt⟩ := hfitK
    have hsc : ∀ k, (guestC.ty ok.ty).slot k = .scalar := fun k => by rw [hokt]; rfl
    have hsz : ok.lo + htKL tHTh52 ≤ ok.hi := by
      have h1 := (hL2.1 ok hok).2.2.2.1; rw [hokt] at h1
      have : (guestC.ty tB64).minSz = 64 := rfl
      have : htKL tHTh52 = 52 := by decide
      unfold Obj.lo Obj.hi; omega
    have hargsOK : ArgsOK guestC Γ2 p2 (HtabEntries.setSig tHTh52).params
        [.val (.word T), .val (.word kw), .val (.word (BitVec.ofNat 64 1))] := by
      refine ⟨rfl, fun i pt w hpt hw => ?_⟩
      match i, hpt, hw with
      | 0, hpt, hw => cases hpt; cases hw; exact ⟨T, rfl, o, ho, hob, hot⟩
      | 1, hpt, hw =>
        cases hpt; cases hw
        exact ⟨kw, rfl, Struct.bufOK_obj hord2 hL2 hok hsc (by unfold Obj.lo; rw [hokb])
          (by unfold Obj.lo at hsz; rw [hokb] at hsz; exact hsz)⟩
      | 2, hpt, _ => cases hpt; trivial
      | _ + 3, hpt, _ => simp [HtabEntries.setSig] at hpt
    obtain ⟨Γ3, _, _, hc', -⟩ := hR (by simp [Good]) (by simp [Abortive]) Γ2
      (G_congr hH rfl rfl rfl rfl hG2u) ⟨p2, hp2, hargsOK⟩ HtabEntries.reqOK_tab
    have hj3 : st'.globals.lookup (nm "journal") = wJr :=
      (hc'.2.2.2.2.2.2.2.1 (nm "journal") (by decide) (by simp [HtabEntries.setSig])).trans
        (hj2.trans hj1)
    exact ⟨Γ3, G_congr hH rfl rfl rfl rfl hc'.2.2.2.2.2.1,
      Struct.ext_trans (Struct.ext_trans he1 he2) hc'.2.2.2.1, hj3⟩
  · refine hoare_assignK fun t _ ⟨Γ', hG', he', hj'⟩ _ _ _ => ⟨Γ', G_congr hH rfl rfl rfl rfl hG', he', hj'⟩

def bInnerJ : Nat := storageCap * (bBodyFast + 1) + (MemSafe.heapEnd - MemSafe.heapBase) + bTailJ
def bDSJ : Nat := 1 + bGetFast + (0 + bInnerJ)

private theorem ds_tail_costP_J {Γ0 : Gam} {T K : BitVec 64} {e0 : Obj}
    (hoT : ∃ o ∈ Γ0, o.base = T ∧ o.ty = tHTt20)
    (he0 : e0 ∈ Γ0 ∧ e0.ty = tJOURNAL) :
    Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "outer") = some (.val (.word T)) ∧
      t.locals.lookup (nm "addr") = some (.val (.word K)) ∧
      ∃ Γ, G guestC (HRd σ) Γ t ∧ Ext Γ0 Γ ∧ t.globals.lookup (nm "journal") = some (.val (.word e0.base)))
      dsTail bTailJ := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold dsTail bTailJ
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))
  refine Inv.costP_callD (M6.GetAcctG2.jdel_cost_G (th := tHTt20) (by decide) (by decide)) ?_
  intro u _ ⟨hlT, hlK, Γ, hG, hext, hgj⟩ vs hvs cal
  rw [evs_cons (by rw [ev_lv]; exact hlT) (evs_cons (by rw [ev_lv]; exact hlK) evs_nil)] at hvs
  cases hvs
  obtain ⟨p, hp, -⟩ := id hG
  obtain ⟨o, ho, hob, hot⟩ := hoT
  obtain ⟨o', ho', hob', hot', -⟩ := hext o ho
  obtain ⟨e', he', heb', het', -⟩ := hext e0 he0.1
  have hGe := G_congr (s := u) (t := callEntryStateHOLFinite u cal) hH rfl rfl rfl rfl hG
  have hargs : ArgsOK guestC Γ p (HtabEntries.jdelSig tHTt20).params [.val (.word T), .val (.word K)] := by
    refine ⟨rfl, fun i pt w hpt hw => ?_⟩
    match i, hpt, hw with
    | 0, hpt, hw =>
      simp only [HtabEntries.jdelSig, HtabEntries.delSig, List.getElem?_cons_zero, Option.some.injEq] at hpt hw
      subst hpt hw; exact ⟨T, rfl, o', ho', hob'.trans hob, hot'.trans hot⟩
    | 1, hpt, _ =>
      simp only [HtabEntries.jdelSig, HtabEntries.delSig, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpt
      subst hpt; trivial
    | _ + 2, hpt, _ => simp [HtabEntries.jdelSig, HtabEntries.delSig] at hpt
  have hreq : ReqOK (HtabEntries.jCaps tHTt20) (callEntryStateHOLFinite u cal) Γ := by
    intro c hc hne
    simp only [HtabEntries.jCaps, HtabEntries.capsHT, List.mem_cons, List.not_mem_nil, or_false] at hc
    rcases hc with rfl | rfl | rfl
    · refine ⟨e', he', het'.trans he0.2, ?_⟩
      unfold gword
      rw [show (u.callEntryStateHOLFinite cal).globals.lookup HtabEntries.capJw.g = u.globals.lookup (nm "journal") from rfl, hgj, heb']
    · exact absurd rfl hne
    · exact absurd rfl hne
  exact ⟨Γ, p, hGe, (Frames.ptrsOf_congr rfl).trans hp, hargs, hreq⟩

theorem ds_cost_J (sg : Sig) (Pre : List (ValueHOL 64) → State σ → Gam → Prop)
    (hJr : ∀ vs s Γ, Pre vs s Γ → ReqOK (HtabEntries.jCaps tHTt20) s Γ) :
    CondCost σ guestCtx guestC (HRd σ) (nm "destroy_storage") sg Pre bDSJ := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, hshA, hcA⟩ := lookupCode_one code_ds hl
  obtain ⟨K, rfl⟩ : ∃ K, A = .val (.word K) := by
    cases A with
    | val w => cases w with | word K => exact ⟨K, rfl⟩
    | _ => simp [shapeOfHOLExact, shapeEqHOL] at hshA
  unfold dsBody
  refine Inv.costP_dec ?_
  rintro s hctx ⟨hloc, Γ, p, hG, -, -, hpre⟩ v hv -
  obtain ⟨T, rfl, hT⟩ := outer_fits hctx hG hv
  obtain ⟨e0, he0, het0, hgj0⟩ := hJr _ s Γ hpre HtabEntries.capJw List.mem_cons_self (by decide)
  have hgj0' : s.globals.lookup (nm "journal") = some (.val (.word e0.base)) := AllocImpl.lookup_of_gword hgj0
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold dsM bDSJ
  refine Band.costP_decCall (htab_get_cost_fast (σ := σ)) ?_
    (FunSpec.and (HtabEntries.funSpec_get_j guestCtx_code) Stor4.funSpec_get_fits) ?_
  · rintro t _ rfl vs1 hvs1 callee1
    obtain ⟨u1, vs', rfl, h1, h2⟩ := evs_cons_inv hvs1
    obtain ⟨u2, vs'', rfl, h2', h3⟩ := evs_cons_inv h2
    rw [evs_nil] at h3; cases h3
    have e1 : ev (setVarHOLFinite (nm "outer") (.val (.word T)) s) (lv (nm "outer")) =
        some (.val (.word T)) := by rw [ev_lv]; exact lk_set_self _ _ _
    have e2 : ev (setVarHOLFinite (nm "outer") (.val (.word T)) s) (lv (nm "addr")) =
        some (.val (.word K)) := by
      show (setVarHOLFinite (nm "outer") (.val (.word T)) s).locals.lookup (nm "addr") = _
      rw [lk_set_ne _ _ (by decide), hloc]; exact hcA
    rw [e1] at h1; rw [e2] at h2'; cases h1; cases h2'
    obtain ⟨o, ho, hob, hot⟩ := hT
    exact findPre_of_G Hooks.htabHooks_guestR (G_congr hH rfl rfl rfl rfl hG) ho hob
      (by rw [hot]; exact Hooks.hkOf_of_tab (by decide))
  · rintro s1 hctx1 rfl vs1 hvs1 callee1 v1 st ⟨⟨hmem, hg, hma, hbe, -⟩, hfits⟩ hst hsh
    obtain ⟨u1, vs', rfl, h1, h2⟩ := evs_cons_inv hvs1
    obtain ⟨u2, vs'', rfl, h2', h3⟩ := evs_cons_inv h2
    rw [evs_nil] at h3; cases h3
    have e1 : ev (setVarHOLFinite (nm "outer") (.val (.word T)) s) (lv (nm "outer")) =
        some (.val (.word T)) := by rw [ev_lv]; exact lk_set_self _ _ _
    have e2 : ev (setVarHOLFinite (nm "outer") (.val (.word T)) s) (lv (nm "addr")) =
        some (.val (.word K)) := by
      show (setVarHOLFinite (nm "outer") (.val (.word T)) s).locals.lookup (nm "addr") = _
      rw [lk_set_ne _ _ (by decide), hloc]; exact hcA
    rw [e1] at h1; rw [e2] at h2'; cases h1; cases h2'
    obtain ⟨ws, hlen, rfl⟩ := eq_wv_of_shapeEq' (k := 2) hsh
    obtain ⟨a, b, rfl⟩ : ∃ a b, ws = [a, b] := by
      match ws, hlen with | [a, b], _ => exact ⟨a, b, rfl⟩
    have hGe : G guestC (HRd σ) Γ (callEntryStateHOLFinite (setVarHOLFinite (nm "outer") (.val (.word T)) s) callee1) :=
      InitECandidate.Solver.MemSafe.G_congr hH rfl rfl rfl rfl hG
    have hfb := hfits Γ hGe T K rfl hT _ rfl a b rfl
    set sm := setVarHOLFinite (nm "m") (wv [a, b]) { st with locals := (setVarHOLFinite (nm "outer") (.val (.word T)) s).locals }
    have hGst : G guestC (HRd σ) Γ sm := G_congr_lk hH hmem hg hma hbe hG
    have hgj_sm : sm.globals.lookup (nm "journal") = some (.val (.word e0.base)) := (hg (nm "journal")).trans hgj0'
    have houter_sm : sm.locals.lookup (nm "outer") = some (.val (.word T)) :=
      (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
    have haddr_sm : sm.locals.lookup (nm "addr") = some (.val (.word K)) :=
      (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans (by rw [hloc]; exact hcA))
    refine Inv.costP_seq (R := fun t => t = sm ∧ Inv.CNT t.memory b ≤ storageCap)
      (Inv.costP_of_cost chk_cost) ?_ ?_
    · unfold dsChk
      refine hoare_ite (hoare_return fun _ _ _ _ _ h => by simp at h) (hoare_skip ?_)
      rintro t - ⟨rfl, hc⟩ -
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
      have hm : ev sm (lv (nm "m")) = some (wv [a, b]) := by rw [ev_lv]; exact lk_set_self _ _ _
      have e0' : ev sm (.rfield 0 (lv (nm "m"))) = some (.val (.word a)) :=
        ev_rfield_wv (ws := [a, b]) hm (i := 0) (by simp)
      rw [e0'] at hx; rw [ev_cw] at hy
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hx hy
      subst hx hy
      have ha : a ≠ 0 := equal_false hxy
      obtain ⟨o, ho, hob, hot⟩ := hfb ha
      have hcnt := BuilderHeapCountFast.g_table_count_heap32 Hooks.htabHooks_guestR hG ho
        (by rw [hot]; exact Hooks.hkOf_of_tab (by decide))
        (by rw [hot]; decide) (by rw [hot]; decide)
      rw [hob] at hcnt
      refine ⟨rfl, ?_⟩
      show Inv.CNT st.memory b ≤ storageCap; rw [hmem]; exact hcnt
    -- Now `dsInner` with `ds_tail_costP_J`
    unfold dsInner bInnerJ
    refine Inv.costP_dec fun s2 _ ⟨hs2, hcnt⟩ v_in hv_in _ => ?_
    subst hs2
    have e_b : ev sm (.rfield 1 (lv (nm "m"))) = some (.val (.word b)) :=
      ev_rfield_wv (ws := [a, b]) (by rw [ev_lv]; exact lk_set_self _ _ _) (i := 1) (by simp)
    rw [e_b] at hv_in; cases hv_in
    unfold dsCap
    refine Inv.costP_dec fun s3 _ hs3 v_cap hv_cap _ => ?_
    subst hs3
    obtain ⟨w, hw, _, rfl⟩ := ev_load_one hv_cap
    obtain ⟨x, y, hx1, hy, hxy⟩ := Inv.ev_add2_inv hw
    rw [ev_cw] at hy
    have hx1' : ev (setVarHOLFinite (nm "inner") (.val (.word b)) sm) (lv (nm "inner")) = some (.val (.word b)) := by
      rw [ev_lv]; exact lk_set_self _ _ _
    rw [hx1'] at hx1
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hy hxy hx1
    subst hy hxy hx1
    unfold dsAfterCap
    refine Inv.costP_dec fun s4 _ hs4 v_i hv_i _ => ?_
    subst hs4; rw [ev_cw] at hv_i; cases hv_i
    have hKOut : Keeps σ (nm "outer") dsWhile := keepsB_sound (σ := σ) (nm "outer") dsWhile (by decide_cbv)
    have hKAddr : Keeps σ (nm "addr") dsWhile := keepsB_sound (σ := σ) (nm "addr") dsWhile (by decide_cbv)
    have hWhileH : Hoare σ guestCtx
        (fun t => t.locals.lookup (nm "outer") = some (.val (.word T)) ∧
          t.locals.lookup (nm "addr") = some (.val (.word K)) ∧
          ∃ Γ', G guestC (HRd σ) Γ' t ∧ Ext Γ Γ' ∧ t.globals.lookup (nm "journal") = some (.val (.word e0.base)))
        dsWhile
        (fun ro t => ro = none → t.locals.lookup (nm "outer") = some (.val (.word T)) ∧
          t.locals.lookup (nm "addr") = some (.val (.word K)) ∧
          ∃ Γ', G guestC (HRd σ) Γ' t ∧ Ext Γ Γ' ∧ t.globals.lookup (nm "journal") = some (.val (.word e0.base))) := by
      intro w hw ⟨hlo, hla, hG0⟩ ht hr
      have hGend := hoare_while (I := fun t => ∃ Γ', G guestC (HRd σ) Γ' t ∧ Ext Γ Γ' ∧ t.globals.lookup (nm "journal") = some (.val (.word e0.base)))
        (Q := fun ro t => ro = none → ∃ Γ', G guestC (HRd σ) Γ' t ∧ Ext Γ Γ' ∧ t.globals.lookup (nm "journal") = some (.val (.word e0.base)))
        (fun t ⟨Γ', hG', he', hj'⟩ => ⟨Γ', G_congr hH rfl rfl rfl rfl hG', he', hj'⟩)
        (hoare_pre (hoare_post (dsLoopBody_pres_G_ext (Γ0 := Γ) (wJr := some (.val (.word e0.base))))
          fun r t _ _ h => ⟨fun _ => h, fun _ => h, fun _ _ => h, fun _ hv h0 => by rw [hv] at h0; cases h0⟩)
          fun _ _ h => h.1)
        (fun _ _ h _ _ => h) w hw hG0 ht hr
      exact ⟨(hKOut w (Or.inl hr)).trans hlo, (hKAddr w (Or.inl hr)).trans hla, hGend⟩
    refine Inv.costP_seq (while_costP_G.pre ?_) (hoare_pre hWhileH ?_) (ds_tail_costP_J hT ⟨he0, het0⟩)
    · rintro t - rfl
      refine ⟨⟨rd sm.memory (b + BitVec.ofNat 64 24), BitVec.ofNat 64 0, ?_, lk_set_self _ _ _, ?_, by simp⟩,
        Γ, G_congr hH rfl rfl rfl rfl hGst⟩
      · rw [lk_set_ne _ _ (by decide), lk_set_self]
        show some (ValueHOL.val (sm.memory (b + BitVec.ofNat 64 24))) = _
        unfold rd; cases sm.memory (b + BitVec.ofNat 64 24); rfl
      · exact hcnt
    · rintro t - rfl
      refine ⟨(lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans houter_sm)),
        (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans haddr_sm)),
        Γ, G_congr hH rfl rfl rfl rfl hGst, Struct.ext_refl Γ, hgj_sm⟩

def bDA : Nat := (1 + bDSJ + 0) + ((1 + M6.GetAcctG2.bSetAcctG + 0) + 0)

theorem da_body (a : Act σ) (ha : ActOK a guestCtx) (hCb : a.Cb = guestC) (hHa : a.H = HRd σ)
    (hC : a.C = upg guestC daCaps) (hsg : a.sg = daSig) (hcp : a.caps = daCaps)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ guestCtx (IG a daA0 Γ Θ) daBody bDA := by
  have hE : daEnv.C = a.C := hC.symm
  have hT : CTabSound σ guestCtx a.Cb a.H daEnv.tab := by rw [hCb, hHa]; exact Frames.tab26_guestR
  have hsg' : daEnv.sg = a.sg := hsg.symm
  have hcE : daEnv.caps = a.caps := hcp.symm
  have hWS : WinSpecs σ guestCtx := winSpecs_guest guestCtx_code
  unfold daBody bDA
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := daS1) daA1_eq
    (fun Γ Θ => costP_call_chk ha hE hcE da_fe_ds (by
      rw [hCb, hHa]
      exact ds_cost_J dsSigTab _ (fun _ _ _ h => reqOK_jCaps_of_jr (by decide) h)) Γ Θ) ?_ Γ Θ
  intro Γ Θ
  unfold daTail
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (price_cost (by decide_cbv)))
  refine costP_call_chk ha hE hcE da_fe_sa ?_ Γ Θ
  rw [hCb, hHa]
  exact fun vs body callee rs hl => (M6.GetAcctG2.set_account_cost_G (σ := σ) vs body callee rs hl).pre
    fun s _ ⟨hloc, Γ, p, hG, hp, ha, hpre⟩ => ⟨hloc, Γ, p, hG, hp, ha, reqOK_jCaps_of_jr (by decide) hpre⟩

/-- **`destroy_account` under `G`** and its summary's capabilities. -/
theorem da_cost : CondCost σ guestCtx guestC (HRd σ) (nm "destroy_account") daSig
    (fun _ s Γ => ReqOK daCaps s Γ) bDA := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hcs : capsOK Types.guestC daSig daCaps = true := by decide
  have hcode : guestCtx.code.lookup (nm "destroy_account") = some (p1, daBody, .one) := by
    rw [guestCtx_code]; exact code_da
  intro vs body callee rs hl
  obtain ⟨rfl, -, hvl, hbind⟩ := lookupCode_gen hcode hl
  rintro s hs ⟨hloc, Γ, p1', hG, hps, hargs, hreq⟩ hgood
  obtain ⟨ha, hh⟩ := act_entry hF.hH hF.hC hF.hal hF.hAC hF.hNS hcs hG hps hargs hreq
  obtain ⟨Θ, hig⟩ := init_ig (a := actOf Types.guestC (HRd σ) daSig daCaps vs s Γ p1') hF.hH hh p1
    (by show daSig.params.length = p1.length; decide) hvl hargs
    (fun i hi hv => by rw [hloc]; exact hbind i hi hv) 0 ⟨[], []⟩ []
    (Nat.zero_le _) ⟨rfl, fun k td hk => by simp at hk⟩ (fun x av hx => by simp at hx)
  simp only [List.drop_zero] at hig
  exact da_body _ ha rfl rfl rfl rfl rfl Γ Θ s hs hig hgood

def bMSC : Nat := (1 + M6.GetAcctG2.bSetAcctG + 0) + (1 + Tight2.QuickCuts.bAcctIsEmptyFast + (max (1 + bDA + 0) 0 + 0))

theorem msc_body (a : Act σ) (ha : ActOK a guestCtx) (hCb : a.Cb = guestC) (hHa : a.H = HRd σ)
    (hC : a.C = upg guestC mscCaps) (hsg : a.sg = mscSig) (hcp : a.caps = mscCaps)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ guestCtx (IG a mA0 Γ Θ) mscBody bMSC := by
  have hE : mscEnv.C = a.C := hC.symm
  have hT : CTabSound σ guestCtx a.Cb a.H mscEnv.tab := by rw [hCb, hHa]; exact Frames.tab26_guestR
  have hsg' : mscEnv.sg = a.sg := hsg.symm
  have hcE : mscEnv.caps = a.caps := hcp.symm
  have hWS : WinSpecs σ guestCtx := winSpecs_guest guestCtx_code
  unfold mscBody bMSC
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := mS1) mA1_eq
    (fun Γ Θ => costP_call_chk ha hE hcE fe_sa (by
      rw [hCb, hHa]
      exact fun vs body callee rs hl => (M6.GetAcctG2.set_account_cost_G (σ := σ) vs body callee rs hl).pre
        fun s _ ⟨hloc, Γ, p, hG, hp, ha, hpre⟩ => ⟨hloc, Γ, p, hG, hp, ha, reqOK_jCaps_of_jr (by decide) hpre⟩) Γ Θ) ?_ Γ Θ
  intro Γ Θ
  unfold mscE
  refine costP_dc_chk ha hE hT hsg' hcE fs_aie Tight2.QuickCuts.acct_is_empty_cost_fast ?_ Γ Θ
  intro Γ Θ
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (price_cost (by decide_cbv)))
  unfold mscIte
  refine Inv.costP_ite ((costP_call_chk ha hE hcE fe_da (by rw [hCb, hHa]; exact da_cost) Γ Θ).pre (fun s _ h => h.1))
    ((Inv.costP_of_cost (price_cost (by decide_cbv))).pre (fun s _ h => h.1))

/-- **`modify_state_commit` under `G`** and its summary's capabilities. -/
theorem msc_cost : CondCost σ guestCtx guestC (HRd σ) (nm "modify_state_commit") mscSig
    (fun _ s Γ => ReqOK mscCaps s Γ) bMSC := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hcs : capsOK Types.guestC mscSig mscCaps = true := by decide
  have hcode : guestCtx.code.lookup (nm "modify_state_commit") = some (p2, mscBody, .one) := by
    rw [guestCtx_code]; exact code_msc
  intro vs body callee rs hl
  obtain ⟨rfl, -, hvl, hbind⟩ := lookupCode_gen hcode hl
  rintro s hs ⟨hloc, Γ, p1, hG, hps, hargs, hreq⟩ hgood
  obtain ⟨ha, hh⟩ := act_entry hF.hH hF.hC hF.hal hF.hAC hF.hNS hcs hG hps hargs hreq
  obtain ⟨Θ, hig⟩ := init_ig (a := actOf Types.guestC (HRd σ) mscSig mscCaps vs s Γ p1) hF.hH hh p2
    (by show mscSig.params.length = p2.length; decide) hvl hargs
    (fun i hi hv => by rw [hloc]; exact hbind i hi hv) 0 ⟨[], []⟩ []
    (Nat.zero_le _) ⟨rfl, fun k td hk => by simp at hk⟩ (fun x av hx => by simp at hx)
  simp only [List.drop_zero] at hig
  exact msc_body _ ha rfl rfl rfl rfl rfl Γ Θ s hs hig hgood

end InitECandidate.Solver.Dst.HeapClear
