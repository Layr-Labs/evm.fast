import InitECandidate.Solver.Stage4.HpPmcWeighted
import InitECandidate.Solver.MemSafe.Puc.CTail

/-!
# Puc cost: the whole tail, the call, and `HypPucCost`
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.Puc
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Ptx

variable {σ : Type}

/-- **The post-incorporate tail (`pucS29` to the `return`) with cost.** -/
theorem cw_pu_s29 {A : TlA σ} {out : BitVec 64} (P : TPre A out) :
    CW' (PAg (TL A (refA A) (Zt A out) ([] : List Obj)) (EnO out)) pucS29 (cbdP pucS29)
      (fun r t => r = some (.returned (.val (.word out))) ∧ TEnd A out t) := by
  have hB := bloc_tl A (refA A) (Zt A out) (O := ([] : List Obj))
  have hQT : LocIns (fun (r : Option (PanSemResultExact 64)) (t : State σ) =>
      r = some (.returned (.val (.word out))) ∧ TEnd A out t) := fun r t l c h => ⟨h.1, tEnd_loc h.2 l c⟩
  have hEo : (EnO out) (nm "out") = some (.val (.word out)) := by unfold EnO; simp
  have hz80 := zt_out P (off := 80) (by norm_num) (by norm_num) (by norm_num)
  unfold pucS29
  refine cw_decT_g hB (locIns_resIns hQT _) (w := rd A.s0.memory (out + BitVec.ofNat 64 80)) ?_ ?_
  · intro s hpa v hv
    obtain ⟨⟨Γ, p, hr⟩, hlk⟩ := hpa
    have h1 := evI_ld (evI_add (evI_lv (hlk _ _ hEo)) (evI_cw s 80))
    rw [h1 v hv]
    show ValueHOL.val (HolWordLab.word (rd s.memory (out + BitVec.ofNat 64 80))) = _
    rw [hr.keep _ hz80]; rfl
  have hEo1 : ((EnO out).set (nm "system_mark")
      (.val (.word (rd A.s0.memory (out + BitVec.ofNat 64 80))))) (nm "out") = some (.val (.word out)) := by
    rw [env_set_ne _ _ (by decide)]; exact hEo
  have hEm1 : ((EnO out).set (nm "system_mark")
      (.val (.word (rd A.s0.memory (out + BitVec.ofNat 64 80))))) (nm "system_mark") =
      some (.val (.word (rd A.s0.memory (out + BitVec.ofNat 64 80)))) := env_set_self _ _ _
  unfold pucS30
  refine cw_seqC (P1 := fun t => TEnd A out t ∧ LKE (EnO out) t) ?_ ?_
  · refine cw_iteP ?_ ?_
    · refine cw_pre_ex fun s hs ⟨hpa, hc⟩ => ?_
      have hmk : rd A.s0.memory (out + BitVec.ofNat 64 80) ≠ 0 := by
        have h0 : s.locals.lookup (nm "system_mark") = some (.val (.word (rd A.s0.memory (out + BitVec.ofNat 64 80)))) :=
          hpa.2 _ _ hEm1
        exact cond_ne_gen (evI_lv h0) (evI_cw s 0) hc
      have hn1 : ((EnO out).set (nm "system_mark") (.val (.word (rd A.s0.memory (out + BitVec.ofNat 64 80))))) (nm "system_ret_n") = none := by
        rw [env_set_ne _ _ (by decide)]; exact enO_none (by decide)
      have hn2 : ((EnO out).set (nm "system_mark") (.val (.word (rd A.s0.memory (out + BitVec.ofNat 64 80))))) (nm "system_ret") = none := by
        rw [env_set_ne _ _ (by decide)]; exact enO_none (by decide)
      exact ⟨_, hpa, Eb.cw_post (cw_then P hEo1 hEm1 hmk hn1 hn2) (fun r t _ h => ⟨h.1, h.2.1, h.2.2⟩)⟩
    · exact cw_leafN (hoare_skip fun s hs ⟨hpa, hc⟩ => ⟨rfl, by
        obtain ⟨⟨Γ, p, hr⟩, hlk⟩ := hpa
        exact tEnd_of_mid (pu_mid P hr), lkeO_of hEo1 hpa.2⟩)
  · exact cw_leafN (hoare_return fun s hs hp v hv => by
      have hv0 : v = .val (.word out) := evI_lv (hp.2 _ _ hEo) v hv
      subst hv0
      exact ⟨rfl, tEnd_loc hp.1 s.locals s.clock⟩)

/-- Telescope an `AmortHp` step followed by a plain `CostP` step into a single clock bound
    that spends only the initial potential `hpPotPure s` (dropping final potential `≥ 0`). -/
private theorem amhp_seq_costP {P R : State σ → Prop} {a b : ProgHOL 64} {B1n B1a B2 : Nat}
    (ha : InitECandidate.Solver.Tight2.AmortHp σ guestCtx P a B1n B1a)
    (hR : Hoare σ guestCtx P a (fun r t => r = none → R t))
    (hb : Inv.CostP σ guestCtx R b B2) :
    ∀ s, InCtx s guestCtx → P s → Good (evaluateHOLFiniteState s (.seq a b)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.seq a b)).2.clock +
        InitECandidate.Solver.Tight2.hpPotPure s + max B1a (B1n + B2) := by
  intro s hs hP hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq a b)]
  dsimp only
  cases h1 : evaluateHOLFiniteState s a with
  | mk r1 t1 =>
    dsimp only
    cases r1 with
    | none =>
      intro hg2
      have hg1 : Good (evaluateHOLFiniteState s a).1 := by rw [h1]; simp [Good]
      have ha1 := (ha s hs hP hg1).1 (by rw [h1]; exact Or.inl rfl)
      rw [h1] at ha1; dsimp only at ha1
      have hRt1 : R t1 := by
        have := hR s hs hP (by rw [h1]; trivial)
        rw [h1] at this; exact this rfl
      have ht1 : InCtx t1 guestCtx := by have := inCtx_eval hs a; rw [h1] at this; exact this
      have hb1 := hb t1 ht1 hRt1 hg2
      change s.clock ≤ (evaluateHOLFiniteState t1 b).2.clock +
        InitECandidate.Solver.Tight2.hpPotPure s + max B1a (B1n + B2)
      omega
    | some rv =>
      intro hg1
      have ha' := ha s hs hP (by rw [h1]; exact hg1)
      rw [h1] at ha'; dsimp only at ha'
      by_cases hN : InitECandidate.Solver.Wit.WstAmort.IsNorm (some rv)
      · have h2 := ha'.1 hN; change s.clock ≤ t1.clock + InitECandidate.Solver.Tight2.hpPotPure s + max B1a (B1n + B2); omega
      · have h2 := ha'.2 hN; change s.clock ≤ t1.clock + InitECandidate.Solver.Tight2.hpPotPure s + max B1a (B1n + B2); omega

/-- **The call and the tail with cost (telescoping `pmc` + `incorporate_tx_into_block` pure-heap potential).** -/
theorem cw_pu_call {E : PtE σ} {En : Env} {S : FS} {wm wt vmw T N n aaw akw : BitVec 64}
    (hpm : HypPmM σ (30000002)) (hpcm : HypPcm σ (30000002)) (hgs : Bal.HGS σ)
    (hOH : OwnerHeap E.Γ0) (hHO : ∀ o ∈ E.Γ0, (guestC.ty o.ty).region = .heap)
    (hnw : ∀ o ∈ E.Γ0, ∀ k, o.HasSlot k → ¬ E.WSet (o.cell k))
    (K : CallReady En S wm wt vmw T N n aaw akw) :
    CW' (PA E En S) pucS26 (cbdP pucS26)
      (fun r t => ∃ out, r = some (.returned (.val (.word out))) ∧ PucEnd E t out) := by
  refine ⟨?_, pu_call hpm hpcm (by norm_num) hgs hOH hHO hnw K⟩
  have hcbd : cbdP pucS26 = 1 + bPmcP + (0 + ((1 + InitECandidate.Solver.Tight2.bIncTight + 0) + cbdP pucS29)) := by
    unfold pucS26 pucS27 pucS28
    simp only [cbdP, callD, tblP_pmc, tblP_inc]
    have hsk : (Wg.costFin .skip).getD 0 = 0 := by simp only [Wg.costFin, costA, Option.getD]
    rw [hsk]
  rw [hcbd]
  -- On an exceptional return, the entire incorporation allowance remains unused.
  have hle : InitECandidate.Solver.Tight2.hpPotMaxPure +
      InitECandidate.Solver.Stage4.pmcBnFast 30000002 ≤ bPmcP := by decide +kernel
  have hexit : InitECandidate.Solver.Tight2.hpPotMaxPure +
      InitECandidate.Solver.Stage4.pmcBaFast 30000002 ≤ bPmcP +
      InitECandidate.Solver.Tight2.bIncTight := by decide +kernel
  have hspec := (pmc_funSpec (hypPm_of_M hpm) hpcm).and (funSpec_pt_gw_all guestCtx_code pmc_fin)
  intro s hs hpa hg
  obtain ⟨D, Γ, p, hrun, hD, hHold, hlk, hfo, htc⟩ := pu_adopt_m K.fb K.pp K.m8 K.m16 K.m24 K.m32 K.m40 K.m96
    K.m120 K.m152 K.m160 K.ote K.oaa K.oak K.base.ovm K.base.bT K.base.hN K.hn K.base.hT0 (M := 30000002) (by norm_num) hpa
  have hpot0 : InitECandidate.Solver.Tight2.hpPotPure s ≤ InitECandidate.Solver.Tight2.hpPotMaxPure :=
    InitECandidate.Solver.Tight2.hpPotPure_le_tight (by
      rw [InitECandidate.Solver.HpAm.hpOf_of (ptRun_ptrs hrun)]
      exact (ptRun_ord hrun).1)
  revert hg
  unfold pucS26
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall (nm "out") .one (nm "process_message_call") [(lv (nm "m"))] pucS27)]
  dsimp only
  split
  · intro hg; exact absurd rfl hg.2
  · rename_i vs hvs
    split
    · intro hg; exact absurd rfl hg.2
    · rename_i body callee rs hlook
      have hlkX : lookupCodeHOLFinite guestCtx.code.lookup (nm "process_message_call") vs = some (body, callee, rs) := by
        rw [← hs.1]; exact hlook
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk0
        obtain ⟨x, rfl, hx⟩ := evs_single hvs
        have hxw : x = .val (.word wm) := by
          have h2 : ev s (lv (nm "m")) = some (.val (.word wm)) := hlk _ _ K.hm
          rw [h2] at hx
          exact (Option.some.inj hx).symm
        subst hxw
        have hrun' : PtRun D E.Γ0 E.s0 E.p0 (Γ ++ [⟨wm, tMSGh, 176⟩]) (callEntryStateHOLFinite s callee) p :=
          ptRun_loc hrun callee (s.clock - 1)
        have hfo' : FoPre (30000002) wm (Γ ++ [⟨wm, tMSGh, 176⟩]) (callEntryStateHOLFinite s callee) :=
          fopre_loc callee (s.clock - 1) hfo
        have hHold' : HoldsAll E.p0 (Γ ++ [⟨wm, tMSGh, 176⟩]) p (callEntryStateHOLFinite s callee) (SAm S wm) :=
          holdsAll_loc hHold callee (s.clock - 1)
        have hce_pre : ∃ Γ0 p0, G guestC (HR σ) Γ0 (callEntryStateHOLFinite s callee) ∧
            ptrsOf (callEntryStateHOLFinite s callee) = some p0 ∧
            ArgsOK guestC Γ0 p0 (sg1 []).params [.val (.word wm)] ∧
            AuthorizationBothEntry2.PmPreC (30000002) [.val (.word wm)] (callEntryStateHOLFinite s callee) Γ0 :=
          ⟨_, p, ptRun_G hrun', ptRun_ptrs hrun', argsOK_anys (by simp [sg1]) rfl, wm, rfl, hfo', htc⟩
        have hAm := InitECandidate.Solver.Stage4.pmc_amhp_weighted (σ := σ) (M := 30000002) (by norm_num)
          [.val (.word wm)] body callee rs hlkX
        have hce_clk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
          simp only [callEntryStateHOLFinite]; omega
        have hce_pot : InitECandidate.Solver.Tight2.hpPotPure (callEntryStateHOLFinite s callee) =
            InitECandidate.Solver.Tight2.hpPotPure s := rfl
        cases hcall : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r1 st =>
          dsimp only
          cases r1 with
          | none => intro hg; exact absurd rfl hg.2
          | some r =>
            cases r with
            | returned v =>
              dsimp only
              split
              · rename_i hsh
                intro hgk
                have hpmc1 := (hAm (callEntryStateHOLFinite s callee) hs
                  ⟨rfl, hce_pre, by rw [hcall]; simp⟩ (by rw [hcall]; simp [Good])).1
                  (by rw [hcall]; exact Or.inr ⟨v, rfl⟩)
                rw [hcall] at hpmc1; dsimp only at hpmc1
                have ⟨hRs, hgl⟩ := hspec [.val (.word wm)] body callee rs hlkX (callEntryStateHOLFinite s callee) hs rfl (.returned v) (by rw [hcall])
                rw [hcall] at hRs hgl; dsimp only at hRs hgl
                obtain ⟨outw, hv, Γ', hG', hkeep, hbk, hout', hev, hcc, hcase, h48, hfresh⟩ :=
                  hRs _ (ptRun_G hrun') ⟨wm, rfl, hfo', htc⟩ v rfl
                subst hv
                obtain ⟨q, hq, hord, hL, -⟩ := id hG'
                have hpe := ptRun_ptrs hrun'
                have hordp := ptRun_ord hrun'
                have hGk := G_keepOwnerHeap hG' hev hcc
                let A : TlA σ := ⟨keepG Γ', st, q, hq, hord, fun _ => False, fun a ha => ha.elim, fun a ha => ha.elim⟩
                have hgo : ∀ {g : MlS} {ty : Nat}, (SAm S wm) (Fct.gobj g ty) → cW.contains g = false →
                    (guestC.ty ty).region = .heap → ¬ ScratchOwn ty → GObj (keepG Γ') st g ty := by
                  intro g ty hf hc hh hso
                  exact gobj_post (hgl g hc) hpe hq hordp hkeep hh hso (hHold' _ hf)
                have hP : TPre A outw :=
                  { heap0 := fun o ho => (mem_keepG.mp ho).2.1
                    own0 := ownerHeap_keepG Γ'
                    outO := by
                      obtain ⟨o, ho, hb, ht, hs⟩ := hout'
                      exact ⟨o, mem_keepG.mpr ⟨ho, by rw [ht]; decide, by rw [ht]; decide⟩, hb, ht, hs⟩
                    gbs := hgo (K.base.sam wm |>.g1) (by decide) (by decide) (by decide)
                    gba := hgo (K.base.sam wm |>.g2) (by decide) (by decide) (by decide)
                    gbk := hgo (K.base.sam wm |>.g3) (by decide) (by decide) (by decide)
                    gbi := hgo (K.base.sam wm |>.g4) (by decide) (by decide) (by decide)
                    gbs2 := hgo (K.base.sam wm |>.g5) (by decide) (by decide) (by decide)
                    gsk := hgo (K.base.sam wm |>.g6) (by decide) (by decide) (by decide)
                    ts := hgo (K.base.sam wm |>.g7) (by decide) (by decide) (by decide)
                    mv := by
                      intro hne
                      rcases hcase with hcol | ⟨hm, -, -⟩
                      · exact absurd hcol.1 hne
                      · exact hm
                    b48 := h48
                    noY := fun a h => h }
                have hJ : JrNZ st := jrNZ_of_lookup (fun g hg => hgl g (by
                  simp only [jrGs, List.mem_cons, List.not_mem_nil, or_false] at hg
                  rcases hg with rfl | rfl <;> decide)) (ptRun_jr hrun')
                have hT0 : TlS A (refA A) (Zt A outw) ([] : List Obj) st (keepG Γ') q :=
                  ⟨hq, ⟨le_refl _, le_refl _, le_refl _⟩, fun o ho => ⟨o, ho, rfl, rfl, le_refl _⟩,
                    fun o ho a h1 h2 => Or.inl ⟨o, ho, rfl, rfl, h1, h2⟩, hGk.1, fun _ _ => rfl, hJ, hev, hcc,
                    fun a ha => by
                      obtain ⟨o, ho, hot, k, hk, hpr, rfl⟩ := ha.1
                      rcases hot with hot | hot | hot
                      · exact ⟨o, ho, bk_heap hot, guestSt_bk hot, k, hk, hpr, rfl⟩
                      · exact ⟨o, ho, by rw [hot]; decide, by rw [hot]; decide, k, hk, hpr, rfl⟩
                      · exact ⟨o, ho, by rw [hot]; decide, by rw [hot]; decide, k, hk, hpr, rfl⟩,
                    fun _ _ => rfl, fun o ho => absurd ho (by simp), fun o ho => absurd ho (by simp), fun _ _ => rfl⟩
                let u := setVarHOLFinite (nm "out") (.val (.word outw)) { st with locals := s.locals }
                have hu_ctx : InCtx u guestCtx := by
                  have hst_ctx : InCtx st guestCtx := by
                    have := inCtx_eval (s := callEntryStateHOLFinite s callee) hs body
                    rw [hcall] at this
                    exact this
                  exact hst_ctx
                have hu_pa : PAg (TL A (refA A) (Zt A outw) ([] : List Obj)) (EnO outw) u := by
                  refine ⟨⟨keepG Γ', q, tl_set (tl_loc hT0 s.locals st.clock) (nm "out") _⟩, ?_⟩
                  intro y w hy
                  unfold EnO at hy
                  split_ifs at hy with e
                  · cases hy; subst e; exact lk_set_self _ _ _
                have h27_eq : evaluateHOLFiniteState u pucS27 =
                    evaluateHOLFiniteState u (.seq (callD (nm "incorporate_tx_into_block") []) pucS29) := by
                  unfold pucS27 pucS28
                  rw [evaluateHOLFiniteState_eq_evaluate_def u (.seq .skip _)]
                  dsimp only
                  rw [evaluateHOLFiniteState_skip]
                have h28 := amhp_seq_costP (amhp_incorp' hP)
                  (hoare_post (hn_incorp' hP hgs) (fun _ _ _ _ h _ => h.2))
                  (cw_pu_s29 hP).1 u hu_ctx hu_pa (by rw [← h27_eq]; exact hgk)
                have hu_clk : u.clock = st.clock := rfl
                have hu_pot : InitECandidate.Solver.Tight2.hpPotPure u = InitECandidate.Solver.Tight2.hpPotPure st := rfl
                change s.clock ≤ (evaluateHOLFiniteState u pucS27).2.clock +
                  (1 + bPmcP + (0 + (1 + InitECandidate.Solver.Tight2.bIncTight + 0 + cbdP pucS29)))
                rw [h27_eq]
                rw [hu_clk, hu_pot] at h28
                omega
              · intro hg; exact absurd rfl hg.2
            | exception eid ev =>
              intro hg
              have hpmc2 := (hAm (callEntryStateHOLFinite s callee) hs
                ⟨rfl, hce_pre, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)).2
                (by rw [hcall]; rintro (h | ⟨_, h⟩) <;> cases h)
              rw [hcall] at hpmc2; dsimp only at hpmc2
              change s.clock ≤ st.clock + (1 + bPmcP + (0 + (1 + InitECandidate.Solver.Tight2.bIncTight + 0 + cbdP pucS29)))
              omega
            | finalFfi ev =>
              intro hg
              have hpmc2 := (hAm (callEntryStateHOLFinite s callee) hs
                ⟨rfl, hce_pre, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)).2
                (by rw [hcall]; rintro (h | ⟨_, h⟩) <;> cases h)
              rw [hcall] at hpmc2; dsimp only at hpmc2
              change s.clock ≤ st.clock + (1 + bPmcP + (0 + (1 + InitECandidate.Solver.Tight2.bIncTight + 0 + cbdP pucS29)))
              omega
            | timeOut => intro hg; exact absurd rfl hg.1
            | error => intro hg; exact absurd rfl hg.2
            | «break» => intro hg; exact absurd rfl hg.2
            | «continue» => intro hg; exact absurd rfl hg.2

end InitECandidate.Solver.MemSafe.Puc
