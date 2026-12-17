import InitECandidate.Solver.MemSafe.Eb.Cost17
import InitECandidate.Solver.MemSafe.Eb.Head6
import InitECandidate.Solver.MemSafe.Eb.LstNew
import InitECandidate.Solver.MemSafe.Ptx.PtT9

/-!
# `execute_block`: the cost walk, part 18 (the head)
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.MemSafe.Eb
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry

variable {σ : Type}

/-- The cost of `ebS4` given the cost `Bn` of `ebS15`. -/
def bHead (Bn : Nat) : Nat :=
  1 + cAlloc + (0 + (1 + cAlloc + (0 + (1 + cLstNew + (0 + (1 + cAlloc + (0 + (1 + cLstNew + (0 + (0 + Bn))))))))))

section cw18
variable {E : EbE σ} {En : Env} {S0 S : FS} {Z : List MlS} {A : List (BitVec 64)} {w : BitVec 64} {ntx0 : BitVec 64}
  {QT : Option (PanSemResultExact 64) → State σ → Prop}

theorem cw_allocAdopt {Bk : Nat} {rn : MlS} {e : ExpHOL 64} {k : ProgHOL 64} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    (hQT : ResIns rn QT) {n : BitVec 64} {ty : Nat} (hty : ty = tBOS ∨ ty = tBO ∨ ty = tMCO)
    (hn8 : n.toNat % 8 = 0) (hmin : (guestC.ty ty).minSz ≤ n.toNat) (hpos : 0 < n.toNat)
    (he : ∀ s : State σ, PA E En S s → EvI s e (.val (.word n)))
    (hgS : ∀ g w t, S (Fct.gobj g w t) → g ≠ gHeap) (hgv : ∀ g w, S (Fct.gval g w) → g ≠ gHeap)
    (hk : ∀ w : BitVec 64, CW (PA E (En.set rn (.val (.word w))) (fun f => S f ∨ AdoptNF S w ty n.toNat f)) k Bk QT) :
    CW (PA E En S) (.decCall rn .one (nm "alloc") [e] k) (1 + cAlloc + Bk) QT := by
  refine cw_decCallK (PreC := fun _ _ => True) hQT (funSpec_allocRel (σ := σ))
    (Inv.calleeCostP_of_calleeCost cc_cAlloc) (fun _ _ _ _ _ _ => trivial) ?_
  intro s hs hpa vs hvs callee v st hAR hst hsh
  have hvs' := alloc_args (he s hpa) hvs
  subst hvs'
  obtain ⟨⟨Γ, p, hr, hL⟩, hlk⟩ := hpa
  obtain ⟨q, Γ', p', rfl, hstep, hrun, hH⟩ := alloc_adopt_core hty hn8 hmin hpos hAR hr hL hgS hgv
  refine cw_pre (hk q) ?_
  intro t _ ht
  subst ht
  refine ⟨⟨_, p', ebRun_set hrun rn _, ?_⟩, lke_set (lke_restore hlk) rn _⟩
  intro g hg
  have := (holdsAll_loc hH s.locals st.clock) g hg
  cases g <;> first | exact this | simpa [Fct.holds, gword, rd] using this

private theorem funSpec_and_callR {f : MlS}
    {Pre : List (ValueHOL 64) → State σ → Gam → Ptrs → Prop}
    {D : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → Ptrs → ValueHOL 64 → State σ → Gam → Ptrs → Prop}
    {R2 : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    (h1 : CallR (σ := σ) f Pre D Q) (h2 : FunSpec σ guestCtx f R2) :
    FunSpec σ guestCtx f (fun vs s r t => CRel Pre D Q vs s r t ∧ R2 vs s r t) :=
  FunSpec.and h1 h2

theorem cw_lstNew_lg {Bk : Nat} {rn : MlS} {k : ProgHOL 64} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    (hQT : ResIns rn QT) (hT : Tidy Z S) (hz : ∀ g ∈ Z, ¬ (tabW.contains g = true))
    (hk : ∀ lg : BitVec 64, CW (fun s => PA E (En.set rn (.val (.word lg))) (fun f => S f ∨ f = Fct.obj lg tLSTh 0) s ∧
        rd s.memory (lg + BitVec.ofNat 64 8) = 0) k Bk QT) :
    CW (PA E En S) (.decCall rn .one (nm "lst_new") [cw 8, cw 16] k) (1 + cLstNew + Bk) QT := by
  have hf := Ptx.sumSpec_lstNewV (σ := σ) (t := tLSTh) (c := 16) (by decide) (by decide) (by decide) (by decide)
  have hcr := callR_of_sumSpecA hf (by decide) (by intro g _ h; cases h) (fun _ _ _ _ _ h => h.elim)
  refine cw_decCallK (PreC := fun _ _ => True) hQT (funSpec_and_callR hcr (gwk_tab (by decide)))
    (Inv.calleeCostP_of_calleeCost cc_cLstNew) (fun _ _ _ _ _ _ => trivial) ?_
  intro s hs hpa vs hvs callee v st ⟨hR, hgl⟩ hst hsh
  obtain ⟨⟨Γ, p, hr, hL⟩, hlk⟩ := hpa
  rw [evs_cw2] at hvs; cases hvs
  have hargs : ArgsOK guestC Γ p (HtabEntries.lnSigL tLSTh 16).params
      [.val (.word (BitVec.ofNat 64 8)), .val (.word (BitVec.ofNat 64 16))] := by
    refine ⟨rfl, fun i pt val hpt hv => ?_⟩
    rcases i with _ | _ | i
    · simp [HtabEntries.lnSigL] at hpt hv; subst hpt hv; rfl
    · simp [HtabEntries.lnSigL] at hpt hv; subst hpt hv; rfl
    · simp [HtabEntries.lnSigL] at hpt
  obtain ⟨Γ', p', hstp, hrun, hL', hq⟩ := call_step (S := S) (W := fun g => tabW.contains g = true) hR
    (fun g hgW => hgl v rfl g hgW) hr hL ⟨hargs, trivial⟩ (fun _ _ _ _ h => h.elim)
    (tidy_gmiss hT hz).1 (tidy_gmiss hT hz).2
  obtain ⟨lg, q, rfl, hΓ', -, hm8, -⟩ := hq.2.2 v rfl
  refine cw_pre (hk lg) ?_
  intro t _ ht; subst ht
  refine ⟨⟨⟨Γ', p', ebRun_set hrun rn _, ?_⟩, lke_set (lke_restore hlk) rn _⟩, ?_⟩
  · intro g hg
    rcases hg with hg | rfl
    · have := (holdsAll_loc hL' s.locals st.clock) g hg
      cases g <;> first | exact this | simpa [Fct.holds, gword, rd] using this
    · exact ⟨⟨lg, tLSTh, 24⟩, by rw [hΓ']; simp, rfl, rfl, Nat.zero_le _⟩
  · exact hm8

theorem cw_st_bo_seq_mem {Bn : Nat} (h : BoLed S0 S Z A w) {off : Nat} {x : MlS} {xv : BitVec 64} {rest : ProgHOL 64}
    {P : Mem → Prop}
    (hoff : off % 8 = 0) (hoff' : off + 8 ≤ 88) (hx : En x = some (.val (.word xv)))
    (hA : ∀ a ∈ A, a ≠ w + BitVec.ofNat 64 off)
    (hP : ∀ (Γ : Gam) (p : Ptrs) (s : State σ), EbRun E.Γ0 E.s0 E.p0 Γ s p → HoldsAll E.p0 Γ p s S →
      P s.memory → P (Frames.upd s.memory (w + BitVec.ofNat 64 off) xv))
    (hnext : CW (fun s => PA E En (fun f => S f ∨ f = Fct.cellv (w + BitVec.ofNat 64 off) xv) s ∧ P s.memory) rest Bn QT) :
    CW (fun s => PA E En S s ∧ P s.memory) (.seq (.store (.op .add [gv nmBo, cw off]) (lv x)) rest) (0 + Bn) QT := by
  have hst := hn_stBo (E := E) (En := En) (S := S) (n := 88) h.gobj h.obj (Or.inr (Or.inl rfl)) hoff hoff' hx
    (frees_of h.obj le_rfl h.rd hA h.prop (by omega))
  refine cw_seq ⟨Inv.costP_of_cost (cost_store _ _), ?_⟩ hnext
  have hPm : Hoare σ guestCtx (fun s => PA E En S s ∧ P s.memory) (.store (.op .add [gv nmBo, cw off]) (lv x))
      (fun r t => r = none ∧ P t.memory) := by
    refine hoare_store fun s hs ⟨hpa, hPs⟩ w' v' mem hw' hv' hmem => ?_
    have h1 := evI_add (evI_gobj hpa h.gobj) (evI_cw s off) _ hw'
    have h2 := evI_lv_pa hpa hx _ hv'
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at h1
    subst h1; subst h2
    simp only [flattenHOL] at hmem
    obtain ⟨hd, rfl⟩ := stores_one hmem
    obtain ⟨⟨Γ, p, hr, hL⟩, hlk⟩ := hpa
    exact ⟨rfl, hP Γ p s hr hL hPs⟩
  exact fun s hs hp ht =>
    let h1 := hst s hs hp.1 ht
    let h2 := hPm s hs hp ht
    ⟨h1.1, h1.2, h2.2⟩

theorem cw_alloc_128_mem {Bk : Nat} (hQ : LocIns QT) (h : BoLed S0 S Z A w) {rn : MlS} {k : ProgHOL 64}
    {P : Mem → Prop}
    (hk : ∀ t : BitVec 64, CW (fun s => PA E (En.set rn (.val (.word t)))
      (fun f => S f ∨ AdoptNF S t tBOS 128 f) s ∧ P s.memory) k Bk QT) :
    CW (fun s => PA E En S s ∧ P s.memory) (.decCall rn .one (nm "alloc") [.panop .mul [cw 8, cw 16]] k) (1 + cAlloc + Bk) QT := by
  have hn : (BitVec.ofNat 64 8 * BitVec.ofNat 64 16).toNat = 128 := by decide
  refine cw_decCallK (PreC := fun _ _ => True) (locIns_resIns hQ _) (funSpec_allocRel (σ := σ))
    (Inv.calleeCostP_of_calleeCost cc_cAlloc) (fun _ _ _ _ _ _ => trivial) ?_
  intro s hs ⟨hpa, hPs⟩ vs hvs callee v st hAR hst hsh
  have hvs' := alloc_args (evI_mul (evI_cw s 8) (evI_cw s 16)) hvs
  subst hvs'
  obtain ⟨⟨Γ, p, hr, hL⟩, hlk⟩ := hpa
  have hre : EbRun E.Γ0 E.s0 E.p0 Γ (callEntryStateHOLFinite s callee) p := ebRun_loc hr callee (s.clock - 1)
  obtain ⟨hmem, -⟩ := hAR.2 (by simp [Good]) (BitVec.ofNat 64 8 * BitVec.ofNat 64 16) p rfl (ebRun_ptrs hre) (ebRun_ord hre)
  obtain ⟨q, Γ', p', rfl, hstep, hrun, hH⟩ := alloc_adopt_core (Or.inl rfl) (by rw [hn])
    (by rw [hn]; have : (guestC.ty tBOS).minSz = 16 := rfl; omega) (by rw [hn]; omega)
    hAR hr hL (tidy_ne h.tidy h.hz).1 (tidy_ne h.tidy h.hz).2
  refine cw_pre (hk q) ?_
  intro t _ ht; subst ht
  refine ⟨⟨⟨_, p', ebRun_set hrun rn _, ?_⟩, lke_set (lke_restore hlk) rn _⟩, ?_⟩
  · intro g hg
    have := (holdsAll_loc hH s.locals st.clock) g hg
    rw [hn] at this
    cases g <;> first | exact this | simpa [Fct.holds, gword, rd] using this
  · show P st.memory; rw [hmem]; exact hPs

theorem cw_lstNew_rl {Bk : Nat} {rn : MlS} {k : ProgHOL 64} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {lg : BitVec 64} (hQT : ResIns rn QT) (hT : Tidy Z S) (hz : ∀ g ∈ Z, ¬ (tabW.contains g = true))
    (hlg : S (Fct.obj lg tLSTh 0))
    (hk : ∀ rl : BitVec 64, CW (fun s => PA E (En.set rn (.val (.word rl))) (fun f => S f ∨ f = Fct.obj rl tLSTh 0) s ∧
        rd s.memory (lg + BitVec.ofNat 64 8) = 0 ∧ lg ≠ rl ∧ rd s.memory lg ≠ rd s.memory rl) k Bk QT) :
    CW (fun s => PA E En S s ∧ rd s.memory (lg + BitVec.ofNat 64 8) = 0)
      (.decCall rn .one (nm "lst_new") [cw 8, cw 16] k) (1 + cLstNew + Bk) QT := by
  have hf := Ptx.sumSpec_lstNewV (σ := σ) (t := tLSTh) (c := 16) (by decide) (by decide) (by decide) (by decide)
  have hcr := callR_of_sumSpecA hf (by decide) (by intro g _ h; cases h) (fun _ _ _ _ _ h => h.elim)
  refine cw_decCallK (PreC := fun _ _ => True) hQT
    (funSpec_and_callR hcr (FunSpec.and (gwk_tab (by decide)) (sumSpecA_relX hf)))
    (Inv.calleeCostP_of_calleeCost cc_cLstNew) (fun _ _ _ _ _ _ => trivial) ?_
  intro s hs ⟨hpa, hlg0⟩ vs hvs callee v st ⟨hR, hgl, hSx⟩ hst hsh
  obtain ⟨⟨Γ, p, hr, hL⟩, hlk⟩ := hpa
  rw [evs_cw2] at hvs; cases hvs
  have hargs : ArgsOK guestC Γ p (HtabEntries.lnSigL tLSTh 16).params
      [.val (.word (BitVec.ofNat 64 8)), .val (.word (BitVec.ofNat 64 16))] := by
    refine ⟨rfl, fun i pt val hpt hv => ?_⟩
    rcases i with _ | _ | i
    · simp [HtabEntries.lnSigL] at hpt hv; subst hpt hv; rfl
    · simp [HtabEntries.lnSigL] at hpt hv; subst hpt hv; rfl
    · simp [HtabEntries.lnSigL] at hpt
  obtain ⟨Γ', p', hstp, hrun, hL', hq⟩ := call_step (S := S) (W := fun g => tabW.contains g = true) hR
    (fun g hgW => hgl v rfl g hgW) hr hL ⟨hargs, trivial⟩ (fun _ _ _ _ h => h.elim)
    (tidy_gmiss hT hz).1 (tidy_gmiss hT hz).2
  obtain ⟨rl, qrl, rfl, hΓ', hrl0, -, -⟩ := hq.2.2 v rfl
  obtain ⟨olg, holg, holgb, holgt, -⟩ := hL _ hlg
  have hre := ebRun_loc hr callee (s.clock - 1)
  have hGe := ebRun_G hre
  obtain ⟨pe, -, -, hLay, -, -, hwf⟩ := id hGe
  have hLay' := stepD_layout hstp.1
  have holgSz : 24 ≤ olg.size := Hooks.lst_size (Hooks.gamOK_of_layout hLay) holg (by rw [holgt]; decide)
  obtain ⟨-, -, -, -, -, xlg, hxlg, hxlgb, -, -⟩ := Hooks.lstHooks_guestR.get _ _ olg (by rw [holgt]; decide) (hwf.2 olg holg)
  -- `rl` and `qrl` are freshly appended to `Γ`, so disjoint from every `o ∈ Γ`
  have hne_prev : ∀ o ∈ Γ, rl ≠ o.base ∧ qrl ≠ o.base := by
    intro o ho
    let Γ1 : Gam := Γ ++ [⟨qrl, Hooks.arrTy tLSTh, Hooks.lstE tLSTh * (16#64).toNat⟩] ++ [⟨rl, tLSTh, 24⟩]
    have hLay'' : Layout guestC p' Γ1 := by dsimp only [Γ1]; rwa [← hΓ']
    obtain ⟨i, hi, rfl⟩ := List.getElem_of_mem ho
    have hi1 : i < Γ1.length := by simp [Γ1]; omega
    have hjq : Γ.length < Γ1.length := by simp [Γ1]
    have hjl : Γ.length + 1 < Γ1.length := by simp [Γ1]
    have hget_i : Γ1[i]'hi1 = Γ[i]'hi := by simp [Γ1, List.getElem_append_left hi]
    have hget_q : Γ1[Γ.length]'hjq = ⟨qrl, Hooks.arrTy tLSTh, Hooks.lstE tLSTh * (16#64).toNat⟩ := by simp [Γ1]
    have hget_l : Γ1[Γ.length + 1]'hjl = ⟨rl, tLSTh, 24⟩ := by simp [Γ1]
    have hpos_i : 0 < (Γ[i]'hi).size := (hLay''.1 _ (hget_i ▸ List.getElem_mem hi1)).2.2.1
    have hpos_q : 0 < Hooks.lstE tLSTh * (16#64).toNat := (hLay''.1 _ (hget_q ▸ List.getElem_mem hjq)).2.2.1
    have hpos_l : 0 < (24 : Nat) := by omega
    constructor
    · intro heq
      have hdis := hLay''.2 i (Γ.length + 1) hi1 hjl (by omega)
      rw [hget_i, hget_l] at hdis; simp only [Obj.hi, Obj.lo] at hdis; rw [heq] at hdis; rcases hdis with hdis | hdis <;> omega
    · intro heq
      have hdis := hLay''.2 i Γ.length hi1 hjq (by omega)
      rw [hget_i, hget_q] at hdis; simp only [Obj.hi, Obj.lo] at hdis; rw [heq] at hdis; rcases hdis with hdis | hdis <;> omega
  -- `lst_new` has `PW = False`, so `st.memory` agrees with `s.memory` on `olg.cell 0` and `olg.cell 1`
  have hkeep_lg : rd st.memory (lg + BitVec.ofNat 64 8) = 0 ∧ rd st.memory lg = xlg.base := by
    obtain ⟨Γ2, p2, p2', hc2, -⟩ := hSx (by simp [Good]) (not_abortive_ret _) Γ hGe ⟨p, ebRun_ptrs hre, hargs⟩ trivial
    have hp2 : p2 = p := Option.some.inj (hc2.1.symm.trans (ebRun_ptrs hre))
    subst p2
    have hhlk : HLogKeep guestC Γ (callEntryStateHOLFinite s callee) st :=
      hLogKeep_of_sumCore hGe hargs hc2 (fun _ h => h.2.elim)
    have h0 := hhlk olg holg (Or.inl holgt) 0 (by unfold Obj.HasSlot; omega) (by rw [holgt]; exact Hooks.lst_prot tLSTh (by decide) 0)
    have h1 := hhlk olg holg (Or.inl holgt) 1 (by unfold Obj.HasSlot; omega) (by rw [holgt]; exact Hooks.lst_prot tLSTh (by decide) 1)
    have h0' : rd st.memory lg = rd s.memory lg := by unfold Obj.cell at h0; simpa [holgb, callEntryStateHOLFinite] using h0
    have h1' : rd st.memory (lg + BitVec.ofNat 64 8) = rd s.memory (lg + BitVec.ofNat 64 8) := by
      unfold Obj.cell at h1; simpa [holgb, callEntryStateHOLFinite] using h1
    have hxlg0 : xlg.base = rd s.memory lg := by
      have : Hooks.lP s.memory olg = rd s.memory lg := by unfold Hooks.lP Obj.cell; rw [holgb]; simp
      rw [← this]; exact hxlgb
    exact ⟨h1'.trans hlg0, h0'.trans hxlg0.symm⟩
  refine cw_pre (hk rl) ?_
  intro t _ ht; subst ht
  refine ⟨⟨⟨Γ', p', ebRun_set hrun rn _, ?_⟩, lke_set (lke_restore hlk) rn _⟩, hkeep_lg.1, ?_, ?_⟩
  · intro g hg
    rcases hg with hg | rfl
    · have := (holdsAll_loc hL' s.locals st.clock) g hg
      cases g <;> first | exact this | simpa [Fct.holds, gword, rd] using this
    · exact ⟨⟨rl, tLSTh, 24⟩, by rw [hΓ']; simp, rfl, rfl, Nat.zero_le _⟩
  · exact (holgb ▸ (hne_prev olg holg).1).symm
  · show rd st.memory lg ≠ rd st.memory rl
    rw [hkeep_lg.2]
    have hrl0' : rd st.memory rl = qrl := by simpa using hrl0
    rw [hrl0']
    exact (hne_prev xlg hxlg).2.symm

theorem cw_st_bo_seq {Bn : Nat} (h : BoLed S0 S Z A w) {off : Nat} {x : MlS} {xv : BitVec 64} {rest : ProgHOL 64}
    (hoff : off % 8 = 0) (hoff' : off + 8 ≤ 88) (hx : En x = some (.val (.word xv)))
    (hA : ∀ a ∈ A, a ≠ w + BitVec.ofNat 64 off)
    (hnext : CW (PA E En (fun f => S f ∨ f = Fct.cellv (w + BitVec.ofNat 64 off) xv)) rest Bn QT) :
    CW (PA E En S) (.seq (.store (.op .add [gv nmBo, cw off]) (lv x)) rest) (0 + Bn) QT :=
  cw_seq (cw_hn (hn_stBo (n := 88) h.gobj h.obj (Or.inr (Or.inl rfl)) hoff hoff' hx
    (frees_of h.obj le_rfl h.rd hA h.prop (by omega))) (costP_zero (cost_store _ _))) hnext

theorem cw_alloc_nn {Bk : Nat} (hQ : LocIns QT) (h : BoLed S0 S Z A w) {ntx0 : BitVec 64} (hEn : En (nm "ntx") = some (.val (.word ntx0)))
    (hnt : ntx0.toNat < 2 ^ 50) {rn : MlS} {k : ProgHOL 64}
    (hk : ∀ t : BitVec 64, CW (PA E (En.set rn (.val (.word t)))
      (fun f => S f ∨ AdoptNF S t tBOS (16 * ntx0.toNat + 16) f)) k Bk QT) :
    CW (PA E En S) (.decCall rn .one (nm "alloc")
      [.op .add [.panop .mul [lv (nm "ntx"), cw 16], cw 16]] k) (1 + cAlloc + Bk) QT := by
  have hnn := nn_toNat hnt
  refine cw_allocAdopt (n := ntx0 * BitVec.ofNat 64 16 + BitVec.ofNat 64 16) (ty := tBOS)
    (locIns_resIns hQ _) (Or.inl rfl) (by rw [hnn]; omega) (by rw [hnn]; have : (guestC.ty tBOS).minSz = 16 := rfl; omega)
    (by rw [hnn]; omega) (fun s hs => evI_add (evI_mul (evI_lv_pa hs hEn) (evI_cw s 16)) (evI_cw s 16))
    (tidy_ne h.tidy h.hz).1 (tidy_ne h.tidy h.hz).2 ?_
  intro t
  rw [hnn]
  exact hk t

theorem cw_alloc_128 {Bk : Nat} (hQ : LocIns QT) (h : BoLed S0 S Z A w) {rn : MlS} {k : ProgHOL 64}
    (hk : ∀ t : BitVec 64, CW (PA E (En.set rn (.val (.word t)))
      (fun f => S f ∨ AdoptNF S t tBOS 128 f)) k Bk QT) :
    CW (PA E En S) (.decCall rn .one (nm "alloc") [.panop .mul [cw 8, cw 16]] k) (1 + cAlloc + Bk) QT := by
  have hn : (BitVec.ofNat 64 8 * BitVec.ofNat 64 16).toNat = 128 := by decide
  refine cw_allocAdopt (n := BitVec.ofNat 64 8 * BitVec.ofNat 64 16) (ty := tBOS)
    (locIns_resIns hQ _) (Or.inl rfl) (by rw [hn]) (by rw [hn]; have : (guestC.ty tBOS).minSz = 16 := rfl; omega)
    (by rw [hn]; omega) (fun s hs => evI_mul (evI_cw s 8) (evI_cw s 16))
    (tidy_ne h.tidy h.hz).1 (tidy_ne h.tidy h.hz).2 ?_
  intro t
  rw [hn]
  exact hk t

private theorem bo_cell_ne_lst {s : State σ} {Γ : Gam} {p : Ptrs} {w l : BitVec 64} {off k : Nat}
    (hG : G guestC (HR σ) Γ s) (hp : ptrsOf s = some p)
    (hbo : ∃ o ∈ Γ, o.base = w ∧ o.ty = tBO ∧ 88 ≤ o.size)
    (hl : ∃ o ∈ Γ, o.base = l ∧ o.ty = tLSTh)
    (hoff8 : off % 8 = 0) (hoff : off + 8 ≤ 88) (hk : k < 3) :
    l + BitVec.ofNat 64 (8 * k) ≠ w + BitVec.ofNat 64 off := by
  obtain ⟨q, hq, hord, hLay, -⟩ := id hG
  obtain rfl : q = p := Option.some.inj (hq.symm.trans hp)
  obtain ⟨ob, hob, hobb, hobt, hobSz⟩ := hbo
  obtain ⟨ol, hol, holb, holt⟩ := hl
  have holSz : 24 ≤ ol.size := Hooks.lst_size (Hooks.gamOK_of_layout hLay) hol (by rw [holt]; decide)
  have hcl : l + BitVec.ofNat 64 (8 * k) = ol.cell k := by unfold Obj.cell; rw [holb]
  have hco : w + BitVec.ofNat 64 off = ob.cell (off / 8) := by unfold Obj.cell; rw [hobb]; congr 2; omega
  rw [hcl, hco]
  intro heq
  obtain ⟨rfl, -⟩ := cell_inj hord hLay hol hob (by unfold Obj.HasSlot; omega) (by unfold Obj.HasSlot; omega) heq
  rw [holt] at hobt; exact absurd hobt (by decide)

theorem cw_head_chain {Bn : Nat} (hQ : LocIns QT)
    (h : BoLed S0 S Z [w + BitVec.ofNat 64 64] w) (hc64 : S (Fct.cellv (w + BitVec.ofNat 64 64) 0))
    (hdw : ∀ b ty n, S0 (Fct.obj b ty n) → S (Fct.prop (b ≠ w)))
    (hEn : En (nm "ntx") = some (.val (.word ntx0))) (hnt : ntx0.toNat < 2 ^ 50)
    (hz : ∀ g ∈ Z, ¬ (tabW.contains g = true)) (hsub : ∀ f, S0 f → S f)
    (hnext : ∀ t r lg rq rl : BitVec 64, ∀ S' : FS, HeadOut S0 S' Z w t r lg rq rl ntx0 →
      S' (Fct.boLogs w) → (∀ f, S f → S' f) →
      CW (PA E (EnH En t r lg rq rl) S') ebS15 Bn QT) :
    CW (PA E En S) ebS4 (bHead Bn) QT := by
  unfold ebS4
  refine cw_alloc_nn hQ h hEn hnt (fun t => ?_)
  have h1 := boLed_adopt h t tBOS (16 * ntx0.toNat + 16) (Or.inr (Or.inl rfl))
  unfold ebS5
  refine cw_st_bo_seq h1 (off := 24) (x := nm "txs") (xv := t) (by decide) (by decide) (env_set_self _ _ _) ?_ ?_
  · intro a ha; simp only [List.mem_singleton] at ha; subst ha
    exact off_ne w (by decide) (by decide) (by decide)
  have h2 := boLed_add h1 (w + BitVec.ofNat 64 24) t (Or.inl (off_ne w (by decide) (by decide) (by decide)))
  refine cw_alloc_nn hQ h2 (by simp (config := { decide := true }) [Env.set, hEn]) hnt (fun r => ?_)
  have h3 := boLed_adopt h2 r tBOS (16 * ntx0.toNat + 16) (Or.inr (Or.inl rfl))
  unfold ebS7
  refine cw_st_bo_seq h3 (off := 32) (x := nm "rcs") (xv := r) (by decide) (by decide) (by simp (config := { decide := true }) [Env.set]) ?_ ?_
  · intro a ha; simp only [List.mem_cons, List.not_mem_nil, or_false] at ha
    rcases ha with rfl | rfl <;> exact off_ne w (by decide) (by decide) (by decide)
  have h4 := boLed_add h3 (w + BitVec.ofNat 64 32) r (Or.inl (off_ne w (by decide) (by decide) (by decide)))
  refine cw_lstNew_lg (locIns_resIns hQ _) h4.tidy hz (fun lg => ?_)
  have h5 := boLed_obj h4 lg tLSTh 0 (Or.inr (Or.inr rfl))
  unfold ebS9
  refine cw_st_bo_seq_mem h5 (off := 40) (x := nm "logs") (xv := lg)
    (P := fun m => rd m (lg + BitVec.ofNat 64 8) = 0) (by decide) (by decide)
    (by simp (config := { decide := true }) [Env.set]) ?_ ?_ ?_
  · intro a ha; simp only [List.mem_cons, List.not_mem_nil, or_false] at ha
    rcases ha with rfl | rfl | rfl <;> exact off_ne w (by decide) (by decide) (by decide)
  · intro Γ p s hr hL hm
    obtain ⟨ol, hol, holb, holt, -⟩ := hL _ (Or.inr rfl)
    have hne := bo_cell_ne_lst (ebRun_G hr) (ebRun_ptrs hr) (hL _ h5.obj) ⟨ol, hol, holb, holt⟩ (off := 40) (k := 1)
      (by decide) (by decide) (by omega)
    show rd (Frames.upd s.memory (w + BitVec.ofNat 64 40) lg) (lg + BitVec.ofNat 64 8) = 0
    rw [rd_upd_ne _ _ hne]; exact hm
  have h6 := boLed_add h5 (w + BitVec.ofNat 64 40) lg (Or.inl (off_ne w (by decide) (by decide) (by decide)))
  refine cw_alloc_128_mem hQ h6 (P := fun m => rd m (lg + BitVec.ofNat 64 8) = 0) (fun rq => ?_)
  have h7 := boLed_adopt h6 rq tBOS 128 (Or.inr (Or.inl rfl))
  unfold ebS11
  refine cw_st_bo_seq_mem h7 (off := 56) (x := nm "reqs") (xv := rq)
    (P := fun m => rd m (lg + BitVec.ofNat 64 8) = 0) (by decide) (by decide)
    (by simp (config := { decide := true }) [Env.set]) ?_ ?_ ?_
  · intro a ha; simp only [List.mem_cons, List.not_mem_nil, or_false] at ha
    rcases ha with rfl | rfl | rfl | rfl <;> exact off_ne w (by decide) (by decide) (by decide)
  · intro Γ p s hr hL hm
    obtain ⟨ol, hol, holb, holt, -⟩ := hL (Fct.obj lg tLSTh 0) (by climb exact Or.inr rfl)
    have hne := bo_cell_ne_lst (ebRun_G hr) (ebRun_ptrs hr) (hL _ h7.obj) ⟨ol, hol, holb, holt⟩ (off := 56) (k := 1)
      (by decide) (by decide) (by omega)
    show rd (Frames.upd s.memory (w + BitVec.ofNat 64 56) rq) (lg + BitVec.ofNat 64 8) = 0
    rw [rd_upd_ne _ _ hne]; exact hm
  have h8 := boLed_add h7 (w + BitVec.ofNat 64 56) rq (Or.inl (off_ne w (by decide) (by decide) (by decide)))
  refine cw_lstNew_rl (locIns_resIns hQ _) h8.tidy hz (by climb exact Or.inr rfl) (fun rl => ?_)
  have h9 := boLed_obj h8 rl tLSTh 0 (Or.inr (Or.inr rfl))
  unfold ebS13
  refine cw_st_bo_seq_mem h9 (off := 72) (x := nm "rls") (xv := rl)
    (P := fun m => rd m (lg + BitVec.ofNat 64 8) = 0 ∧ lg ≠ rl ∧ rd m lg ≠ rd m rl) (by decide) (by decide)
    (by simp (config := { decide := true }) [Env.set]) ?_ ?_ ?_
  · intro a ha; simp only [List.mem_cons, List.not_mem_nil, or_false] at ha
    rcases ha with rfl | rfl | rfl | rfl | rfl <;> exact off_ne w (by decide) (by decide) (by decide)
  · intro Γ p s hr hL ⟨hm8, hneLR, hneArr⟩
    obtain ⟨olg, holg, holgb, holgt, -⟩ := hL (Fct.obj lg tLSTh 0) (by climb exact Or.inr rfl)
    obtain ⟨orl, horl, horlb, horlt, -⟩ := hL (Fct.obj rl tLSTh 0) (Or.inr rfl)
    have hne1 := bo_cell_ne_lst (ebRun_G hr) (ebRun_ptrs hr) (hL _ h9.obj) ⟨olg, holg, holgb, holgt⟩ (off := 72) (k := 1)
      (by decide) (by decide) (by omega)
    have hne0 := bo_cell_ne_lst (ebRun_G hr) (ebRun_ptrs hr) (hL _ h9.obj) ⟨olg, holg, holgb, holgt⟩ (off := 72) (k := 0)
      (by decide) (by decide) (by omega)
    have hneR0 := bo_cell_ne_lst (ebRun_G hr) (ebRun_ptrs hr) (hL _ h9.obj) ⟨orl, horl, horlb, horlt⟩ (off := 72) (k := 0)
      (by decide) (by decide) (by omega)
    simp only [Nat.mul_zero, BitVec.add_zero] at hne0 hneR0
    refine ⟨?_, hneLR, ?_⟩
    · show rd (Frames.upd s.memory (w + BitVec.ofNat 64 72) rl) (lg + BitVec.ofNat 64 8) = 0
      rw [rd_upd_ne _ _ hne1]; exact hm8
    · show rd (Frames.upd s.memory (w + BitVec.ofNat 64 72) rl) lg ≠ rd (Frames.upd s.memory (w + BitVec.ofNat 64 72) rl) rl
      rw [rd_upd_ne _ _ hne0, rd_upd_ne _ _ hneR0]; exact hneArr
  have h10 := boLed_add h9 (w + BitVec.ofNat 64 72) rl (Or.inl (off_ne w (by decide) (by decide) (by decide)))
  unfold ebS14
  refine cw_st_bo_seq_mem h10 (off := 80) (x := nm "ntx") (xv := ntx0)
    (P := fun m => rd m (lg + BitVec.ofNat 64 8) = 0 ∧ lg ≠ rl ∧ rd m lg ≠ rd m rl) (by decide) (by decide)
    (by simp (config := { decide := true }) [Env.set, hEn]) ?_ ?_ ?_
  · intro a ha; simp only [List.mem_cons, List.not_mem_nil, or_false] at ha
    rcases ha with rfl | rfl | rfl | rfl | rfl | rfl <;> exact off_ne w (by decide) (by decide) (by decide)
  · intro Γ p s hr hL ⟨hm8, hneLR, hneArr⟩
    obtain ⟨olg, holg, holgb, holgt, -⟩ := hL (Fct.obj lg tLSTh 0) (by climb exact Or.inr rfl)
    obtain ⟨orl, horl, horlb, horlt, -⟩ := hL (Fct.obj rl tLSTh 0) (by climb exact Or.inr rfl)
    have hne1 := bo_cell_ne_lst (ebRun_G hr) (ebRun_ptrs hr) (hL _ h10.obj) ⟨olg, holg, holgb, holgt⟩ (off := 80) (k := 1)
      (by decide) (by decide) (by omega)
    have hne0 := bo_cell_ne_lst (ebRun_G hr) (ebRun_ptrs hr) (hL _ h10.obj) ⟨olg, holg, holgb, holgt⟩ (off := 80) (k := 0)
      (by decide) (by decide) (by omega)
    have hneR0 := bo_cell_ne_lst (ebRun_G hr) (ebRun_ptrs hr) (hL _ h10.obj) ⟨orl, horl, horlb, horlt⟩ (off := 80) (k := 0)
      (by decide) (by decide) (by omega)
    simp only [Nat.mul_zero, BitVec.add_zero] at hne0 hneR0
    refine ⟨?_, hneLR, ?_⟩
    · show rd (Frames.upd s.memory (w + BitVec.ofNat 64 80) ntx0) (lg + BitVec.ofNat 64 8) = 0
      rw [rd_upd_ne _ _ hne1]; exact hm8
    · show rd (Frames.upd s.memory (w + BitVec.ofNat 64 80) ntx0) lg ≠ rd (Frames.upd s.memory (w + BitVec.ofNat 64 80) ntx0) rl
      rw [rd_upd_ne _ _ hne0, rd_upd_ne _ _ hneR0]; exact hneArr
  have h11 := boLed_add h10 (w + BitVec.ofNat 64 80) ntx0 (Or.inl (off_ne w (by decide) (by decide) (by decide)))
  have h12 := boLed_boLogs h11 (by simp) (by simp)
  refine cw_pre (hnext t r lg rq rl _ ⟨h12, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
    (Or.inr rfl) ?_) ?_
  · climb exact Or.inr (Or.inl rfl)
  · climb exact Or.inr (Or.inl rfl)
  · climb exact Or.inr rfl
  · climb exact Or.inr (Or.inl rfl)
  · climb exact Or.inr rfl
  · climb exact Or.inr rfl
  · climb exact Or.inr rfl
  · climb exact Or.inr rfl
  · climb exact Or.inr rfl
  · climb exact hc64
  · climb exact Or.inr rfl
  · climb exact Or.inr rfl
  · climb exact Or.inr (Or.inr (Or.inl ⟨t, tBOS, 16 * ntx0.toNat + 16, Or.inl (Or.inr (Or.inl rfl)), rfl⟩))
  · intro b ty n hb
    refine ⟨?_, ?_, ?_⟩
    · climb exact Or.inr (Or.inr (Or.inl ⟨b, ty, n, hsub _ hb, rfl⟩))
    · climb exact Or.inr (Or.inr (Or.inl ⟨b, ty, n, Or.inl (Or.inl (hsub _ hb)), rfl⟩))
    · climb (refine Or.inr (Or.inr (Or.inl ⟨b, ty, n, ?_, rfl⟩)); climb exact hsub _ hb)
  · intro b ty n hb
    climb exact hdw b ty n hb
  · climb exact Or.inr (Or.inr (Or.inl ⟨w, tBO, 88, h.obj, rfl⟩))
  · climb exact Or.inr (Or.inr (Or.inl ⟨w, tBO, 88, h2.obj, rfl⟩))
  · climb exact Or.inr (Or.inr (Or.inl ⟨w, tBO, 88, h6.obj, rfl⟩))
  · climb exact Or.inr (Or.inr (Or.inl ⟨t, tBOS, 16 * ntx0.toNat + 16, (by climb exact Or.inr (Or.inl rfl)), rfl⟩))
  · climb exact Or.inr (Or.inr (Or.inl ⟨r, tBOS, 16 * ntx0.toNat + 16, (by climb exact Or.inr (Or.inl rfl)), rfl⟩))
  · intro f hf
    climb exact hf
  · intro s _ ⟨⟨⟨Γ, p, hr, hL⟩, hlk⟩, hm8, hneLR, hneArr⟩
    refine ⟨⟨Γ, p, hr, ?_⟩, hlk⟩
    intro f hf
    rcases hf with hf | rfl
    · exact hL f hf
    · obtain ⟨hgw, ob, hob, hobb, hobt⟩ := hL _ h11.gobj
      obtain ⟨olg, holg, holgb, holgt, -⟩ := hL (Fct.obj lg tLSTh 0) (by climb exact Or.inr rfl)
      obtain ⟨orl, horl, horlb, horlt, -⟩ := hL (Fct.obj rl tLSTh 0) (by climb exact Or.inr rfl)
      have hc40 : rd s.memory (w + BitVec.ofNat 64 40) = lg :=
        (hL (Fct.cellv (w + BitVec.ofNat 64 40) lg) (by climb exact Or.inr rfl)).1
      have hc72 : rd s.memory (w + BitVec.ofNat 64 72) = rl :=
        (hL (Fct.cellv (w + BitVec.ofNat 64 72) rl) (by climb exact Or.inr rfl)).1
      refine ⟨hgw, ⟨ob, hob, hobb, hobt⟩, ⟨olg, holg, holgb.trans hc40.symm, holgt⟩,
        ⟨orl, horl, horlb.trans hc72.symm, horlt⟩, ?_, by rw [hc40, hc72]; exact hneLR, by rw [hc40, hc72]; exact hneArr⟩
      intro i hi
      rw [hc40] at hi
      change i < (rd s.memory (lg + BitVec.ofNat 64 8)).toNat at hi
      rw [hm8] at hi
      simp at hi

theorem cw_head_pl_ntx {Bn : Nat} (hQ : LocIns QT) {si0 pl0 ntx0 : BitVec 64}
    (hsi : En (nm "si") = some (.val (.word si0))) (hpl : S (Fct.pcv (si0 + BitVec.ofNat 64 0) pl0))
    (hnt : S (Fct.pcv (pl0 + BitVec.ofNat 64 40) ntx0))
    (hnext : CW (PA E ((En.set (nm "pl") (.val (.word pl0))).set (nm "ntx") (.val (.word ntx0))) S) ebS2 Bn QT) :
    CW (PA E En S) ebBody Bn QT := by
  unfold ebBody ebS1
  refine cw_decT (locIns_resIns hQ _) (w := pl0) (fun s hs v hv => evI_ld_pcv hs (evI_lvoff hs hsi 0) hpl v hv) ?_
  refine cw_decT (locIns_resIns hQ _) (w := ntx0) (fun s hs v hv =>
    evI_ld_pcv hs (evI_lvoff hs (env_set_self _ _ _) 40) hnt v hv) ?_
  exact hnext

theorem cw_s2_allocBo {Bn : Nat} (hT : Tidy Z S) (hZ : gHeap ∉ Z ∧ nmBo ∉ Z) (hnbo : ∀ bo, ¬ S (Fct.boLogs bo))
    (hnext : ∀ w : BitVec 64, CW (PA E En (HS1 S w)) ebS3 Bn QT) :
    CW (PA E En S) ebS2 ((1 + cAlloc + 0) + Bn) QT := by
  unfold ebS2
  have h88 : (BitVec.ofNat 64 88).toNat = 88 := by decide
  refine cw_seq (cw_hn (hn_allocAdoptG (g := nmBo) (e := cw 88) (n := BitVec.ofNat 64 88) (ty := tBO) (Or.inr (Or.inl rfl))
    (by rw [h88]) (by rw [h88]; decide) (by rw [h88]; decide) gt_bo freeG_bo (fun s _ => evI_cw s 88)
    (fun g' w t h => ⟨(tidy_ne hT hZ.1).1 g' w t h, (tidy_ne hT hZ.2).1 g' w t h⟩)
    (fun g' w h => ⟨(tidy_ne hT hZ.1).2 g' w h, (tidy_ne hT hZ.2).2 g' w h⟩)
    (fun bo h => absurd h (hnbo bo)))
    (Inv.costP_call (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cc_cAlloc) (fun _ _ _ _ _ _ => trivial)
      (by intro _ _ _ _ h; cases h))) ?_
  refine cw_exists fun w => ?_
  rw [h88]
  exact hnext w

theorem cw_s3_mz {Bn : Nat} (w : BitVec 64)
    (hnext : CW (PA E En (fun f => HS1 S0 w f ∨ f = Fct.cellv (w + BitVec.ofNat 64 64) 0)) ebS4 Bn QT) :
    CW (PA E En (HS1 S0 w)) ebS3 ((1 + cMemzero + 0) + Bn) QT := by
  unfold ebS3
  refine cw_seq (cw_hn (hn_memzeroBo (hs1_gobj S0 w) (hs1_obj S0 w) ?_) (costU cc_cMemzero)) hnext
  exact memz_of (hs1_obj S0 w) (rdIn_hs1 (rdIn_refl S0) w tBO 88 nmBo) (hs1_prop S0 w)

/-- The cost of the whole head, given the cost `Bn` of `ebS15`. -/
def bHeadAll (Bn : Nat) : Nat := (1 + cAlloc + 0) + ((1 + cMemzero + 0) + bHead Bn)

theorem cw_head_all {Bn : Nat} (hQ : LocIns QT) {si0 pl0 ntx0 : BitVec 64}
    (hsi : En (nm "si") = some (.val (.word si0))) (hpl : S0 (Fct.pcv (si0 + BitVec.ofNat 64 0) pl0))
    (hnt : S0 (Fct.pcv (pl0 + BitVec.ofNat 64 40) ntx0)) (hbd : ntx0.toNat < 2 ^ 50)
    (hT : Tidy Z S0) (hheap : gHeap ∉ Z) (hbo : nmBo ∉ Z) (hnbo : ∀ bo, ¬ S0 (Fct.boLogs bo))
    (hz : ∀ g ∈ nmBo :: Z, ¬ (tabW.contains g = true))
    (hnext : ∀ (w t r lg rq rl : BitVec 64) (S' : FS), HeadOut S0 S' (nmBo :: Z) w t r lg rq rl ntx0 →
      S' (Fct.boLogs w) → (∀ f, S0 f → S' f) →
      CW (PA E (EnH ((En.set (nm "pl") (.val (.word pl0))).set (nm "ntx") (.val (.word ntx0))) t r lg rq rl) S')
        ebS15 Bn QT) :
    CW (PA E En S0) ebBody (bHeadAll Bn) QT := by
  refine cw_head_pl_ntx hQ hsi hpl hnt ?_
  refine cw_s2_allocBo hT ⟨hheap, hbo⟩ hnbo (fun w => ?_)
  refine cw_s3_mz w ?_
  have h1 := boLed_hs1 hT hheap w
  have h2 := boLed_add h1 (w + BitVec.ofNat 64 64) 0 (Or.inr ⟨rfl, rfl⟩)
  refine cw_head_chain hQ h2 (Or.inr rfl) (fun b ty n hb => Or.inl (Or.inr (Or.inl (Or.inr (Or.inl ⟨b, ty, n, hb, rfl⟩)))))
    (by simp (config := { decide := true }) [Env.set]) hbd hz
    (fun f hf => Or.inl (Or.inl hf)) ?_
  intro t r lg rq rl S' hout hboLogs hsub
  exact hnext w t r lg rq rl S' hout hboLogs (fun f hf => hsub f (Or.inl (Or.inl hf)))

end cw18

end InitECandidate.Solver.MemSafe.Eb
