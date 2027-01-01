import InitECandidate.Solver.MemSafe.PtC.Eq9
import InitECandidate.Solver.Stage4.HpPmcWeighted
import InitECandidate.Solver.MemSafe.PtC.S13

/-!
# PtC: stages 1 to 3
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.PtC
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Ptx InitECandidate.Solver.MemSafe.Hooks

variable {σ : Type}
variable [H0 : BaseHp]

private theorem cbd_call :
    cbd ptS113 = 1 + tbl (nm "process_message_call") + cbd ptS114 := by
  conv_lhs =>
    unfold ptS113
    rw [cbd]

private theorem pmc_amhp_cost :
    InitECandidate.Solver.Tight2.AmortCalleeHp σ guestCtx (nm "process_message_call")
      (fun vs s => ∃ Γ p, G guestC (HR σ) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p (sg1 []).params vs ∧ AuthorizationBothEntry2.PmPreC (2 ^ 24 + 2) vs s Γ ∧
        ∀ msg, vs = [.val (.word msg)] → M6.FrameOpenHeapKeep.AuthPre2144 msg s)
      (tbl (nm "process_message_call")) 617783693573594261 := by
  rw [tbl_pmc, bPmc]
  have h1 := InitECandidate.Solver.Stage4.pmc_amhp_weighted_2144 (σ := σ) (M := 2 ^ 24 + 2) (by decide)
  have hbn : InitECandidate.Solver.Stage4.pmcBnFast2144 (2 ^ 24 + 2) ≤ 576803658996298257 := by decide +kernel
  have hba : InitECandidate.Solver.Stage4.pmcBaFast2144 (2 ^ 24 + 2) ≤ 617783693573594261 := by decide +kernel
  intro vs body callee rs hl s hs hp hg
  obtain ⟨hn, ha⟩ := h1 vs body callee rs hl s hs hp hg
  exact ⟨fun hN => by have := hn hN; omega, fun hA => by have := ha hA; omega⟩

/-- Telescope a pure-heap amortized callee (`AmortCalleeHp`) with a continuation (`AmortFrom (hpOf st)`). -/
private theorem amortFrom_decCall_amhp {H0 : Nat} {P : State σ → Prop} {rn f : MlS} {sh : ShapeHOL}
    {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {Pre : List (ValueHOL 64) → State σ → Prop} {Bf Ba Bk : Nat}
    (hf : InitECandidate.Solver.Tight2.AmortCalleeHp σ guestCtx f Pre Bf Ba)
    (hbudget : Ba ≤ Bf + Bk)
    (hpot : ∀ s, InCtx s guestCtx → P s → InitECandidate.Solver.Tight2.hpPotPure s ≤ hpPotVal H0)
    (hpre : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee, Pre vs (callEntryStateHOLFinite s callee))
    (hk : ∀ s : State σ, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ (body : ProgHOL 64) (callee : Locs) (rs : ShapeHOL) (v : ValueHOL 64) (st : State σ),
        lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) → s.clock ≠ 0 →
        evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body = (some (.returned v), st) →
        shapeEqHOL (shapeOfHOLExact v) sh = true → shapeEqHOL (shapeOfHOLExact v) rs = true →
        InCtx st guestCtx →
        AmortFrom (InitECandidate.Solver.HpAm.hpOf st)
          (fun t => t = setVarHOLFinite rn v { st with locals := s.locals }) k Bk) :
    AmortFrom H0 P (.decCall rn sh f args k) (1 + Bf + Bk) := by
  intro s hs hp hto
  revert hto
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall rn sh f args k)]
  dsimp only
  split
  · intro hg; simp [Good] at hg
  · rename_i values hvals
    rw [hs.1]
    split
    · intro hg; simp [Good] at hg
    · rename_i body callee rs hlook
      split
      · intro h; exact absurd rfl h.1
      · rename_i hclock
        have hctx := inCtx_eval (entry_inCtx hs callee) body
        cases ho : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r st =>
          rw [ho] at hctx
          dsimp only
          cases r with
          | none => intro hg; simp [Good] at hg
          | some r =>
            have hce_clk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
              simp [callEntryStateHOLFinite]; omega
            have hce_pot : InitECandidate.Solver.Tight2.hpPotPure (callEntryStateHOLFinite s callee) =
                InitECandidate.Solver.Tight2.hpPotPure s := rfl
            have hp0 := hpot s hs hp
            cases r with
            | returned v =>
              dsimp only
              split
              · rename_i hsh
                simp only [Bool.and_eq_true] at hsh
                intro hto
                have hf1 := (hf values body callee rs hlook (callEntryStateHOLFinite s callee) hs
                  ⟨rfl, hpre s hs hp values hvals callee, by rw [ho]; simp⟩ (by rw [ho]; simp [Good])).1
                  (by rw [ho]; exact Or.inr ⟨v, rfl⟩)
                rw [ho, hce_pot] at hf1; dsimp only at hf1
                obtain ⟨hn, ha⟩ := hk s hs hp values hvals body callee rs v st hlook hclock ho hsh.1 hsh.2 hctx _
                  (by exact hctx) rfl hto
                have hpot_st : hpPotVal (InitECandidate.Solver.HpAm.hpOf st) =
                    InitECandidate.Solver.Tight2.hpPotPure st := rfl
                have hpot_res : InitECandidate.Solver.Tight2.hpPotPure
                    { (evaluateHOLFiniteState (setVarHOLFinite rn v { st with locals := s.locals }) k).2 with
                      locals := HolFiniteMapExact.resVarEq
                        (evaluateHOLFiniteState (setVarHOLFinite rn v { st with locals := s.locals }) k).2.locals
                        (rn, s.locals.lookup rn) } =
                    InitECandidate.Solver.Tight2.hpPotPure
                      (evaluateHOLFiniteState (setVarHOLFinite rn v { st with locals := s.locals }) k).2 := rfl
                rw [hpot_st] at hn ha
                exact ⟨fun hN => by have := hn hN; rw [hpot_res]; simp only [setVarHOLFinite] at this ⊢; omega,
                       fun hA => by have := ha hA; simp only [setVarHOLFinite] at this ⊢; omega⟩
              · intro hg; simp [Good] at hg
            | exception _ _ | finalFfi _ =>
              dsimp only
              intro hto
              have hf2 := (hf values body callee rs hlook (callEntryStateHOLFinite s callee) hs
                ⟨rfl, hpre s hs hp values hvals callee, by rw [ho]; simp⟩ (by rw [ho]; exact hto)).2
                (by rw [ho]; rintro (h | ⟨_, h⟩) <;> cases h)
              rw [ho, hce_pot] at hf2; dsimp only at hf2
              refine ⟨fun hN => ?_, fun _ => by simp only [emptyLocalsHOLFinite]; omega⟩
              rcases hN with hN | ⟨_, hN⟩ <;> cases hN
            | timeOut => intro h; exact absurd rfl h.1
            | error | «break» | «continue» => intro hg; simp [Good] at hg

private theorem cw_decCallA {P : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    {rn f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {R : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    {PreC : List (ValueHOL 64) → State σ → Prop} {Bf Ba Bk : Nat}
    (hQ : ResIns rn Q) (hf : FunSpec σ guestCtx f R)
    (hc : InitECandidate.Solver.Tight2.AmortCalleeHp σ guestCtx f PreC Bf Ba)
    (hbudget : Ba ≤ Bf + Bk)
    (hpot : ∀ s : State σ, InCtx s guestCtx → P s → InitECandidate.Solver.Tight2.hpPotPure s ≤ hpPotVal H0.val)
    (hpre : ∀ s : State σ, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee, PreC vs (callEntryStateHOLFinite s callee))
    (h : ∀ s : State σ, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee v (st : State σ), R vs (callEntryStateHOLFinite s callee) (.returned v) st →
        InCtx st guestCtx → shapeEqHOL (shapeOfHOLExact v) sh = true →
        @CW' σ ⟨InitECandidate.Solver.HpAm.hpOf st⟩
          (fun t => t = setVarHOLFinite rn v { st with locals := s.locals }) k Bk Q) :
    CW' P (.decCall rn sh f args k) (1 + Bf + Bk) Q := by
  refine ⟨amortFrom_decCall_amhp hc hbudget hpot hpre ?_,
    hdecCallK hQ hf (fun s hs hp vs hvs callee v st hR hst hsh => (h s hs hp vs hvs callee v st hR hst hsh).2)⟩
  intro s hs hp vs hvs body callee rs v st hlook hclk hbody hsh hrs hctx
  have hR : R vs (callEntryStateHOLFinite s callee) (.returned v) st := by
    have h1 := hf vs body callee rs hlook (callEntryStateHOLFinite s callee) (entry_inCtx hs callee) rfl (.returned v) (by rw [hbody])
    rw [hbody] at h1; exact h1
  exact (h s hs hp vs hvs callee v st hR hctx hsh).1

/-- An exceptional message call skips the whole continuation. The price of the
incorporation in that continuation covers the difference between the two call bounds. -/
private theorem pmc_exit_budget :
    617783693573594261 ≤ tbl (nm "process_message_call") + cbd ptS114 := by
  rw [tblVal_process_message_call, cbk_114]
  decide +kernel

theorem cpt_call {E : PtE σ} {En : Env} {S : FS} {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)}
    {w wt wa ak nv nkv wm aaw akw v32 v96 v120 mg v2 : BitVec 64} {nbl : Nat}
    (hH0 : H0.val ≤ E.p0.hp)
    (hP : PtPreX E) (hJrn : Eb.HasJournal E.Γ0) (hOH : OwnerHeap E.Γ0)
    (hcoinR : heapBase ≤ (rd E.s0.memory (E.be + BitVec.ofNat 64 32)).toNat ∧
      (rd E.s0.memory (E.be + BitVec.ofNat 64 32)).toNat + 20 ≤ heapEnd)
    (hpm : HypPmM σ (2 ^ 24 + 2)) (hpcm : HypPcm σ (2 ^ 24 + 2)) (hR : HypRcpt σ) (hgs : Bal.HGS σ)
    (K : MsK E En S rp rl buf n CV w wt wa ak nv nkv wm nbl (MsL [(40, mg), (24, rd E.s0.memory (E.tx + BitVec.ofNat 64 152)), (16, w), (8, wt)] v32 v96 v120 aaw akw))
    (hoa : S (Fct.obj aaw tHTh20 0)) (hoak : S (Fct.obj akw tHTh52 0)) (hb32 : S (Fct.bufok0 v32 20))
    (htg : S (tgtF (rd E.s0.memory (E.tx + BitVec.ofNat 64 152)) v32))
    (hp120 : S (Fct.prop (v120.toNat + 63 < 2 ^ 64))) (hd96 : S (Fct.prop (v96.toNat < 2 ^ 32)))
    (hcv152 : S (Fct.cellv (wt + BitVec.ofNat 64 152) v2)) (hv2 : v2.toNat ≤ 2144) :
    CW' (PA E En S) ptS113 (cbd ptS113)
      (fun r t => r = some (.returned (.val (.word 0))) ∧ PtEnd E t) := by
  have hQT := locIns_ptEnd E
  rw [cbd_call, ptS113]
  refine cw_decCallA (k := ptS114) (Bk := cbd ptS114) (locIns_resIns hQT _)
    ((pmc_funSpec (hypPm_of_M hpm) hpcm).and (funSpec_pt_gw_all guestCtx_code pmc_fin))
    (pmc_amhp_cost (σ := σ)) pmc_exit_budget ?_ ?_ ?_
  · intro s _ hpa
    obtain ⟨D, Γ, p, hrun, -⟩ := pa_adopt_m K hoa hoak hb32 htg hp120 hd96 (K.h40 mg (by simp [MsL])) le_rfl hpa
    have hhp : H0.val ≤ InitECandidate.Solver.HpAm.hpOf s := by
      rw [InitECandidate.Solver.HpAm.hpOf_of (ptRun_ptrs hrun)]
      have := hrun.2.2.1.1
      omega
    unfold InitECandidate.Solver.Tight2.hpPotPure hpPotVal
    exact Nat.mul_le_mul_left _ (Nat.sub_le_sub_left hhp _)
  · intro s hs hpa vs hvs callee
    obtain ⟨D, Γ, p, hrun, hD, hHold, hlk, hfo, htc⟩ := pa_adopt_m K hoa hoak hb32 htg hp120 hd96 (K.h40 mg (by simp [MsL])) le_rfl hpa
    obtain ⟨x, rfl, hx⟩ := evs_single hvs
    have hxw : x = .val (.word wm) := by
      have := hlk _ _ K.hm
      have h2 : ev s (lv (nm "m")) = some (.val (.word wm)) := this
      rw [h2] at hx
      exact (Option.some.inj hx).symm
    subst hxw
    have hrun' : PtRun D E.Γ0 E.s0 E.p0 (Γ ++ [⟨wm, tMSGh, 176⟩]) (callEntryStateHOLFinite s callee) p :=
      ptRun_loc hrun callee (s.clock - 1)
    have hfo' : FoPre (2 ^ 24 + 2) wm (Γ ++ [⟨wm, tMSGh, 176⟩]) (callEntryStateHOLFinite s callee) :=
      fopre_loc callee (s.clock - 1) hfo
    have hAuth : M6.FrameOpenHeapKeep.AuthPre2144 wm s := by
      obtain ⟨⟨D0, Γ0, p0, hr0, hD0, hL0⟩, _⟩ := hpa
      have hord0 := ptRun_ord0 hr0
      have hord := ptRun_ord hr0
      have hmono := ptRun_mono hr0
      have hfb := hL0 _ K.hfbm
      obtain ⟨hw8, hwb, hwe⟩ := hL0 _ K.hppm
      have hlive := fbuf_end_le hL0 hord0 hord K.hfbm K.hppm (by norm_num) (by norm_num)
      have hG0 := ptRun_G hr0
      have hp0 := ptRun_ptrs hr0
      obtain ⟨q0, hq0, -, hLay0, -⟩ := id hG0
      obtain rfl : q0 = p0 := Option.some.inj (hq0.symm.trans hp0)
      have hbytes := fresh_bytes hLay0 hfb (by norm_num) hwb hwe hlive hord hord0
      let xAcc : Obj := ⟨wm, tACC, 176⟩
      have hGAcc : G guestC (HR σ) (Γ0 ++ [xAcc]) s :=
        G_addObjL (Hooks.guestHooksR_mono (σ := σ)) hG0 hw8
          (by show 176 % 8 = 0; norm_num) (by show 0 < 176; norm_num)
          (by show (guestC.ty tACC).minSz ≤ 176; decide)
          (fun p' hp' => by
            obtain rfl := Option.some.inj (hp'.symm.trans hp0)
            rw [Hooks.acc_heap]; exact ⟨hwb, hlive⟩)
          (fun a ⟨h1, h2⟩ => (hbytes a.toNat h1 h2).2.2)
          (fun k _ => by rw [Hooks.acc_prot k]; trivial)
          (by show guestC.tags.lookup tACC = none; decide)
          (fun _ _ => Hooks.wf_sub (Or.inl rfl))
      have h8 : rd s.memory (wm + BitVec.ofNat 64 8) = wt := (hL0 _ (K.hL (8, wt) (by simp [MsL])).2.2).1
      have h32 : rd s.memory (wm + BitVec.ofNat 64 32) = v32 := (hL0 _ (K.hL (32, v32) (by simp [MsL])).2.2).1
      have h152 : rd s.memory (wt + BitVec.ofNat 64 152) = v2 := (hL0 _ hcv152).1
      have hfr : ∀ a : BitVec 64, xAcc.lo ≤ a.toNat → a.toNat < xAcc.hi → Fresh E.p0 q0 a := fun a h1 h2 =>
        Or.inl ⟨(hbytes a.toNat h1 h2).1, (hbytes a.toNat h1 h2).2.1⟩
      have hbk32 : BufOK guestC (Γ0 ++ [xAcc]) q0 v32.toNat 20 :=
        (holds_adopt (x := xAcc) hord0 hord hmono hfr (f := Fct.bufok0 v32 20) trivial (hL0 _ hb32)).1
      obtain ⟨ot, hot, hotb, hott, -⟩ := hL0 _ K.A.hobjte
      refine ⟨by unfold fld; rw [h8, h152]; exact hv2, Γ0 ++ [xAcc], q0, hGAcc, hp0,
        ⟨xAcc, List.mem_append_right _ (List.mem_singleton.mpr rfl), rfl, rfl, le_rfl⟩,
        ⟨ot, List.mem_append_left _ hot, by unfold fld; rw [h8]; exact hotb, hott⟩,
        by unfold fld; rw [h32]; exact hbk32⟩
    exact ⟨_, p, ptRun_G hrun', ptRun_ptrs hrun', argsOK_anys (by simp [sg1]) rfl, ⟨wm, rfl, hfo', htc⟩,
      fun msg hmsg => by
        simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hmsg
        subst hmsg; exact M6.FrameOpenHeapKeep.authPre2144_loc hAuth callee (s.clock - 1)⟩
  intro s hs hpa vs hvs callee v st ⟨hRs, hgl⟩ hst hsh
  obtain ⟨D, Γ, p, hrun, hD, hHold, hlk, hfo, htc⟩ := pa_adopt_m K hoa hoak hb32 htg hp120 hd96 (K.h40 mg (by simp [MsL])) le_rfl hpa
  obtain ⟨x, rfl, hx⟩ := evs_single hvs
  have hxw : x = .val (.word wm) := by
    have := hlk _ _ K.hm
    have h2 : ev s (lv (nm "m")) = some (.val (.word wm)) := this
    rw [h2] at hx
    exact (Option.some.inj hx).symm
  subst hxw
  have hrun' : PtRun D E.Γ0 E.s0 E.p0 (Γ ++ [⟨wm, tMSGh, 176⟩]) (callEntryStateHOLFinite s callee) p :=
    ptRun_loc hrun callee (s.clock - 1)
  have hfo' : FoPre (2 ^ 24 + 2) wm (Γ ++ [⟨wm, tMSGh, 176⟩]) (callEntryStateHOLFinite s callee) :=
    fopre_loc callee (s.clock - 1) hfo
  obtain ⟨outw, hv, Γ', hG', hkeep, hbk, hout', hev, hcc, hcase, -, -⟩ :=
    hRs _ (ptRun_G hrun') ⟨wm, rfl, hfo', htc⟩ v rfl
  subst hv
  obtain ⟨q, hq, hord, hL, -⟩ := id hG'
  have hpe := ptRun_ptrs hrun'
  have hHold' : HoldsAll E.p0 (Γ ++ [⟨wm, tMSGh, 176⟩]) p (callEntryStateHOLFinite s callee) (SAm S wm) :=
    holdsAll_loc hHold callee (s.clock - 1)
  have hSa : ∀ f, S f → SafeK f → SAm S wm f := fun f hf hs => Or.inl ⟨hf, hs⟩
  have W : WalkEnd E D (Γ ++ [⟨wm, tMSGh, 176⟩]) (callEntryStateHOLFinite s callee) p w rp rl :=
    walkEnd_of hP hrun' hD hHold' rfl (hSa _ K.A.C0.osd trivial) (hSa _ K.A.C0.gl.ts trivial)
      (hSa _ K.A.C0.cv1 trivial) (hSa _ K.A.C0.cv2 trivial) (hSa _ K.A.C0.objE trivial) K.A.C0.bnd hcoinR
  have hglt : ∀ g, cW.contains g = false → st.globals.lookup g =
      (callEntryStateHOLFinite s callee).globals.lookup g := hgl
  have hPre := mk_pre hP.toB hOH W hG' hq hord hL hev hcc hkeep hbk hglt hout' hcase
  have hLink := mk_link hP.toB hOH hrun' hD hq hkeep hbk hG' hord hL outw w (rd st.memory (outw + BitVec.ofNat 64 24))
  set Kc := mkCtx E Γ' st q hq hord hL outw w (rd st.memory (outw + BitVec.ofNat 64 24)) with hKc
  have hB := hPre.B
  have hstart := tl_start Kc hB.hG hB.hJ hB.hev hB.hcc
  have hH0_Kc : InitECandidate.Solver.HpAm.hpOf st ≤ Kc.q0.hp := by
    rw [InitECandidate.Solver.HpAm.hpOf_of hq]; exact le_rfl
  have hSaved : Eb.HasJournal Γ' := by
    obtain ⟨j,hj,hjt,hjs⟩ := hJrn.ext (ptRun_ext hrun')
    obtain ⟨j',hj',_,hjt',hjs'⟩ :=
      (hkeep p q hpe hq (ptRun_ord hrun')).2.1 j hj (by rw [hjt]; decide)
    exact ⟨j',hj',hjt'.trans hjt,hjs.trans hjs'⟩
  have hDelCnt : Kc.ref0 (Kc.out + BitVec.ofNat 64 24) ≠ 0 →
      Inv.CNT Kc.E.s0.memory (Kc.ref0 (Kc.out + BitVec.ofNat 64 24)) ≤ delCap := by
    intro hne
    rcases hcase with hcol | ⟨-, herr, hok⟩
    · exact absurd hcol.2.2.2.2.2 hne
    · by_cases hz : rd st.memory (outw + BitVec.ofNat 64 32) = 0
      · obtain ⟨-, ⟨D', hD', hdb, hdt⟩, -⟩ := hok hz
        show Inv.CNT st.memory (rd st.memory (outw + BitVec.ofNat 64 24)) ≤ delCap
        rw [← hdb]
        exact del_cnt_small hG' hSaved hD' hdt
      · exact absurd (herr hz).2.2 hne
  refine @cw_post σ ⟨InitECandidate.Solver.HpAm.hpOf st⟩ _ _ _ _ _
    (@cw_pre σ ⟨InitECandidate.Solver.HpAm.hpOf st⟩ _ _ _ _ _
      (@ctl_tail σ ⟨InitECandidate.Solver.HpAm.hpOf st⟩ Kc hH0_Kc hSaved.keep hPre hDelCnt hR hgs) ?_)
    (fun r t _ h => ⟨h.1, Kc, hLink, h.2⟩)
  intro t0 _ ht0
  subst ht0
  refine ⟨⟨Kc.E.Γ0, Kc.q0, tl_set (tl_loc hstart s.locals st.clock) (nm "out") _⟩, ?_⟩
  have h1 := lke_set (lke_restore (st := st) hlk) (nm "out") (.val (.word outw))
  refine lke_mono h1 (fun y v hy => ?_)
  have hne1 : nm "index" ≠ nm "out" := by decide
  have hne2 : nm "sender" ≠ nm "out" := by decide
  simp only [EnT0] at hy
  split_ifs at hy with e1 e2 e3
  · cases hy
    rw [e1, env_set_ne _ _ hne1]
    exact K.A.C0.idx
  · cases hy
    rw [e2, env_set_ne _ _ hne2]
    exact K.A.C0.sd
  · cases hy
    rw [e3]
    exact env_set_self _ _ _

end InitECandidate.Solver.MemSafe.PtC

#print axioms InitECandidate.Solver.MemSafe.PtC.cpt_call
