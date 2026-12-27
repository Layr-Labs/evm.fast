import InitECandidate.Solver.MemSafe.Ops7.HK
import InitECandidate.Solver.MemSafe.Ops7.Create
import InitECandidate.Solver.Band3.GetAcctFast
import InitECandidate.Solver.M6.GetAcctG

/-! # `op_create`, paired: the handler walk with `generic_create` priced under `PreGCR` -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedTactic false
set_option linter.unreachableTactic false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.MemSafe.Ops7
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Types InitECandidate.Solver.MemSafe.Frames

variable {σ : Type}

/-- `op_create`'s callee prices: the table entries, and `generic_create` under `PreGCR`. -/
structure CrCosts (σ : Type) (Bgc : Nat) : Prop where
  gc : ∀ M, M ≤ 30000002 → CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "generic_create")
    (sgA 4 (nmEv :: nmCC :: ([Hooks.gJn] ++ [] ++ [Hooks.gJn]))) (PreGCR M) Bgc
  pc : CalleeCost σ guestCtx (nm "pc_add") 0
  ret0 : Cost σ guestCtx (.return (cw 0)) 0
  sw : CalleeCost σ guestCtx (nm "sat_word") 0
  cca : CalleeCost σ guestCtx (nm "compute_contract_address") 173251451367
  al : CalleeCost σ guestCtx (nm "alloc") 2
  ga : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "get_account")
    M6.GetAcctG.gaSig (fun _ s Γ => ReqOK M6.GetAcctG.gaCaps s Γ) M6.GetAcctG.bGaG
  em : CalleeCost σ guestCtx (nm "extend_memory") 274877907021
  emc : CalleeCost σ guestCtx (nm "extend_memory_cost1") 20
  wo : CalleeCost σ guestCtx (nm "words_of") 2
  as : CalleeCost σ guestCtx (nm "add_sat") 0
  cg : CalleeCost σ guestCtx (nm "charge_gas") 0
  sp : CalleeCost σ guestCtx (nm "stack_pop") 0
  rns : CalleeCost σ guestCtx (nm "require_not_static") 0

def bTailC : Nat := max (1 + 0 + 0) 0 + 0
def bGcrC (Bgc : Nat) : Nat := 1 + Bgc + bTailC
def bSC (Bgc : Nat) : Nat := 1 + 0 + bGcrC Bgc
def bCaC (Bgc : Nat) : Nat := (1 + 173251451367 + 0) + bSC Bgc
def bAlC (Bgc : Nat) : Nat := 1 + 2 + bCaC Bgc
def bGaC (Bgc : Nat) : Nat := 1 + M6.GetAcctG.bGaG + bAlC Bgc
def bEmC (Bgc : Nat) : Nat := (1 + 274877907021 + 0) + bGaC Bgc
def bCostC (BK : Nat) : Nat := 1 + 0 + (1 + 20 + (1 + 2 + (1 + 0 + ((1 + 0 + 0) + BK))))
def bCrC (Bgc : Nat) : Nat :=
  (1 + 0 + 0) + (1 + 0 + (1 + 0 + (1 + 0 + bCostC (bEmC Bgc))))

section create
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64}
  {rest : List Frame}
variable [Fact (ChainOf s0 fs)] [Fact (Phi s0 ≤ 30000002)]

local notation "KC" => KCall Γ0 s0 p0 fs
local notation "QC" => QCall Γ0 s0

theorem hcq_gcr {Bgc : Nat} (hCr : CrCosts σ Bgc) (hP : PreHyps σ) (hfs : fs = (e, c) :: rest) {args : List (ExpHOL 64)}
    {ca ms mz : BitVec 64} {en : ValueHOL 64} {d : Nat} {u0 : State σ} (hu : KC [ca] d u0)
    (hargs : evs u0 args = some (gcrArgs en ca ms mz))
    (hsp : (fld u0.memory e evSp).toNat < (fld u0.memory e evStackCap).toNat) (hd : 3 ≤ d) :
    HC σ guestCtx (fun t => t = u0)
      (.decCall (nm "started") .one (nm "generic_create") args callTail) (QCall Γ0 s0) (bGcrC Bgc) := by
  unfold bGcrC
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  obtain ⟨hJ, ⟨Γ1, p1, hrun, hch, hE, hB⟩, hΦ0, -⟩ := hu
  have hG1 := hrun.2.2.2.2.2.1
  have hp1 := hrun.2.1
  have hspec := gcr_sumSpecT_guestR (σ := σ) hP (M := Phi u0 + 2)
  have key : ∀ vs, evs u0 args = some vs → ∀ callee r (stt : State σ),
      SumRelX guestC (Hooks.guestHooksR (σ := σ))
        (sgA 4 (nmEv :: nmCC :: ([Hooks.gJn] ++ [] ++ [Hooks.gJn]))) (PreGCR (Phi u0 + 2))
        (fun _ _ Γ a => ¬ KCell guestC Γ a) QGCR vs (callEntryStateHOLFinite u0 callee) r stt →
      Good (some r) → ¬ Abortive r →
      ∃ Γ', G guestC (Hooks.guestHooksR (σ := σ)) Γ' stt ∧ (∃ p', ptrsOf stt = some p') ∧
        JrNZ stt ∧ (∀ v, r = .returned v → ChainX guestC tEV tCK GP GR Γ' stt ∧
          Phi stt + 1 ≤ Phi s0) ∧
        (∀ v, r = .exception nmEvmErr v → ChainX guestC tEV tCK GP GR Γ' stt ∧
          Phi stt + 1 ≤ Phi s0) ∧ KeepH guestC Γ0 Γ' s0 stt ∧
        (∀ v, r = .returned v → RootK s0 stt) ∧ (∀ v, r = .exception nmEvmErr v → RootK s0 stt) ∧
        BKeep guestC Γ0 s0 stt ∧ Ext Γ0 Γ' := by
    intro vs hvs callee r stt hR hg hna
    rw [hargs] at hvs
    cases hvs
    have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u0 callee) :=
      (G_locFree hF.hooks u0 _ _).mpr hG1
    have hpe : ptrsOf (callEntryStateHOLFinite u0 callee) = some p1 := (ptrsOf_congr rfl).trans hp1
    have hpre : PreGCR (Phi u0 + 2) (gcrArgs en ca ms mz) (callEntryStateHOLFinite u0 callee) Γ1 :=
      ⟨en, ca, ms, mz, rfl, fs, e, c, rest,
        chainL_congr (s := u0) (s' := callEntryStateHOLFinite u0 callee) rfl rfl hch, hfs,
        chainE_congr (s := u0) (s' := callEntryStateHOLFinite u0 callee) rfl rfl hE, hsp,
        by have := phi_locFree.entry (σ := σ) u0 callee; omega, jrNZ_congr rfl hJ,
        fun p hp => by
          rw [hpe, Option.some.injEq] at hp
          subst hp
          exact hB ca (List.mem_singleton_self ca)⟩
    obtain ⟨Γ', q, q', hc, hQ⟩ := hR hg hna Γ1 hGe ⟨p1, hpe,
      argsOK_any (sgA_any 4 _) rfl⟩ hpre
    obtain rfl : q = p1 := Option.some.inj (hc.1.symm.trans hpe)
    have hΦe : Phi (callEntryStateHOLFinite u0 callee) = Phi u0 := phi_locFree.entry u0 callee
    obtain ⟨hq1, hq2⟩ := hQ
    have hR0 : RootK s0 (callEntryStateHOLFinite u0 callee) :=
      rootK_congr (s := s0) (t := u0) rfl rfl rfl rfl (rootK_of_same (Fact.out : ChainOf s0 fs) hch.chain)
    have hcc : ChainOf (callEntryStateHOLFinite u0 callee) fs :=
      (chainL_congr (s := u0) (s' := callEntryStateHOLFinite u0 callee) rfl rfl hch).chain
    refine ⟨Γ', hc.2.2.2.2.2.1, ⟨q', hc.2.1⟩,
      jrNZ_sumCore (by decide) (by decide) hc (jrNZ_congr rfl hJ), fun v hv => ?_, fun v hv => ?_,
      keepH_of_runT_sumCore hrun rfl hc,
      fun v hv => rootK_trans hR0 (hq1 v hv).2.2 ⟨fs, hcc⟩,
      fun v hv => rootK_trans hR0 (hq2 v hv).2.2 ⟨fs, hcc⟩,
      ⟨bkeep_of_runT_sumCore hrun rfl hGe (argsOK_any (sgA_any 4 _) rfl) hc (fun _ h => h),
        ext_trans hrun.2.2.2.1 hc.2.2.2.1⟩⟩
    · obtain ⟨h1, h2, -⟩ := hq1 v hv
      exact ⟨h1, by omega⟩
    · obtain ⟨h1, h2, -⟩ := hq2 v hv
      exact ⟨h1, by omega⟩
  have hpreC : ∀ vs, evs u0 args = some vs → ∀ callee,
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p (sgA 4 (nmEv :: nmCC :: ([Hooks.gJn] ++ [] ++ [Hooks.gJn]))).params vs ∧
        PreGCR (Phi u0 + 2) vs s Γ) vs (callEntryStateHOLFinite u0 callee) := by
    intro vs hvs callee
    rw [hargs] at hvs
    cases hvs
    have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u0 callee) :=
      (G_locFree hF.hooks u0 _ _).mpr hG1
    have hpe : ptrsOf (callEntryStateHOLFinite u0 callee) = some p1 := (ptrsOf_congr rfl).trans hp1
    exact ⟨Γ1, p1, hGe, hpe, argsOK_any (sgA_any 4 _) rfl,
      ⟨en, ca, ms, mz, rfl, fs, e, c, rest,
        chainL_congr (s := u0) (s' := callEntryStateHOLFinite u0 callee) rfl rfl hch, hfs,
        chainE_congr (s := u0) (s' := callEntryStateHOLFinite u0 callee) rfl rfl hE, hsp,
        by have := phi_locFree.entry (σ := σ) u0 callee; omega, jrNZ_congr rfl hJ,
        fun p hp => by
          rw [hpe, Option.some.injEq] at hp
          subst hp
          exact hB ca (List.mem_singleton_self ca)⟩⟩
  refine hcq_decCall (Q := QC) hspec (hCr.gc (Phi u0 + 2) (by have := (Fact.out : Phi s0 ≤ 30000002); omega)) (fun ro t l h => qcall_loc h l) hpreC ?_ ?_
  · intro vs hvs callee r stt hR habn r' hr' hna
    cases hr'
    obtain ⟨Γ', hG', -, hJ', hret, hexc, hKe, hrk, hrke, hbk, -⟩ := key vs hvs callee r stt hR (good_of_abn habn) hna
    refine ⟨Γ', (G_locFree hF.hooks stt _ _).mpr hG', ⟨fun v hv => ?_, fun v hv => ?_⟩,
      fun _ _ => jrNZ_congr rfl hJ', fun _ _ => jrNZ_congr rfl hJ',
      fun _ _ => keepH_congr rfl rfl hKe, fun _ _ => keepH_congr rfl rfl hKe,
      fun v hv => rootK_congr (s := s0) (t := stt) rfl rfl rfl rfl (hrk v hv),
      fun v hv => rootK_congr (s := s0) (t := stt) rfl rfl rfl rfl (hrke v hv),
      fun _ _ => bkeep_congr rfl rfl hbk, fun _ _ => bkeep_congr rfl rfl hbk⟩
    · obtain ⟨h1, h2⟩ := hret v hv
      have hpe : Phi (emptyLocalsHOLFinite stt) = Phi stt := phi_locFree stt _ _
      exact ⟨chainX_locFree.loc stt _ |>.mpr h1, by omega⟩
    · obtain ⟨h1, h2⟩ := hexc v hv
      have hpe : Phi (emptyLocalsHOLFinite stt) = Phi stt := phi_locFree stt _ _
      exact ⟨chainX_locFree.loc stt _ |>.mpr h1, by omega⟩
  · intro vs hvs callee v stt hR hsh
    obtain ⟨Γ', hG', ⟨q', hq'⟩, hJ', hret, -, hKe, hrk, -, hbk, hex⟩ := key vs hvs callee _ stt hR (by simp [Good])
      (not_abortive_ret v)
    obtain ⟨⟨fs', hch', hE'⟩, hΦ'⟩ := hret v rfl
    exact hcq_tail (Γ0 := Γ0) hCr.pc hCr.ret0 (kf1_congr (u := stt) ⟨hJ', ⟨Γ', q', fs', hG', hq', hch', hE', hKe, hrk v rfl, hbk, hex⟩, hΦ'⟩
      rfl rfl rfl rfl)


theorem hcr_s {Bgc : Nat} (hCr : CrCosts σ Bgc) (hP : PreHyps σ) (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1) {q : BitVec 64}
    {d : Nat} {u0 : State σ} (hu : KC [q] d u0) {xs : List (MlS × ValueHOL 64)}
    (hxs : LocsAre u0.locals xs) {a0 a1 a2 a3 nn : BitVec 64} {en : ValueHOL 64}
    (lst : xs.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]))
    (len : xs.lookup (nm "endowment") = some en)
    (lca : xs.lookup (nm "ca") = some (.val (.word q)))
    (ln : xs.lookup (nm "n") = some (.val (.word nn)))
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat) (hd : 3 ≤ d) :
    HC σ guestCtx (fun t => t = u0) crS QC (bSC Bgc) := by
  unfold bSC
  have hQ : PostOK Γ0 s0 p0 fs QC := postOK_qc ha0
  unfold crS
  refine hcq_pure hQ (Struct.pure_sat_word guestCtx_code) hCr.sw ?_
  intro vs hvs callee sv st hm hg hd' hbe hRv hsh
  have hs0 : ev u0 (lv (nm "mstart")) = some (wv [a0, a1, a2, a3]) := la_ev hxs lst
  rw [evs_cons hs0 evs_nil] at hvs
  simp only [Option.some.injEq] at hvs; subst hvs
  have hsv := hRv a0 a1 a2 a3 rfl
  subst hsv
  have hK1 : KC [q] d (setVarHOLFinite (nm "s") (.val (.word (Struct.satWordF a0 a1 a2 a3)))
      { st with locals := u0.locals }) := kcall_congr hu hm hg hd' hbe
  have hxs1 := la_set (s := { st with locals := u0.locals }) hxs (nm "s")
    (.val (.word (Struct.satWordF a0 a1 a2 a3)))
  have hsp1 : (fld st.memory e 16).toNat < (fld st.memory e 232).toNat := by rw [hm]; exact hsp
  set t1 := setVarHOLFinite (nm "s") (.val (.word (Struct.satWordF a0 a1 a2 a3)))
      { st with locals := u0.locals } with ht1
  have hen : ev t1 (lv (nm "endowment")) = some en := la_ev hxs1 (by lkq)
  have hca : ev t1 (lv (nm "ca")) = some (.val (.word q)) := la_ev hxs1 (by lkq)
  have hs : ev t1 (lv (nm "s")) = some (.val (.word (Struct.satWordF a0 a1 a2 a3))) :=
    la_ev hxs1 (by lkq)
  have hn : ev t1 (lv (nm "n")) = some (.val (.word nn)) := la_ev hxs1 (by lkq)
  unfold crGc
  refine hcq_gcr hCr hP hfs (u0 := t1) hK1 (en := en) (ms := Struct.satWordF a0 a1 a2 a3) (mz := nn)
    ?_ (by rw [show t1.memory = st.memory from rfl]; exact hsp1) hd
  rw [evs_cons hen (evs_cons hca (evs_cons hs (evs_cons hn evs_nil)))]
  rfl


theorem hcr_ca {Bgc : Nat} (hCr : CrCosts σ Bgc) (hP : PreHyps σ) (hcca : CcaHyp σ) (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1)
    {q : BitVec 64} {d : Nat} {u0 : State σ} (hu : KC [q] d u0) {xs : List (MlS × ValueHOL 64)}
    (hxs : LocsAre u0.locals xs) {a0 a1 a2 a3 nn : BitVec 64} {en : ValueHOL 64}
    (lst : xs.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]))
    (len : xs.lookup (nm "endowment") = some en)
    (lca : xs.lookup (nm "ca") = some (.val (.word q)))
    (ln : xs.lookup (nm "n") = some (.val (.word nn)))
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat) (hd : 3 ≤ d) :
    HC σ guestCtx (fun t => t = u0) crCca QC (bCaC Bgc) := by
  unfold bCaC
  have hQ : PostOK Γ0 s0 p0 fs QC := postOK_qc ha0
  unfold crCca
  refine hcq_tabH hfs hQ.toC (E := ccaE) (by simp [ccaE]) hcca.summ hcca.fp cca_ok hCr.cca hu ?_ ?_
  · intro vs hvs Γ1 p1 hrun hch hE hB
    obtain ⟨x1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨x2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨x3, r3, rfl, h3, hr3⟩ := evs_cons_inv hr2
    have := evs_zero hr3
    subst this
    have hq3 : x3 = .val (.word q) := by
      have := la_ev hxs lca
      rw [show ev u0 (lv (nm "ca")) = _ from this] at h3
      exact (Option.some.inj h3).symm
    subst hq3
    refine ⟨rfl, fun i pt v hpt hv => ?_⟩
    rcases i with _ | _ | _ | i
    · simp only [ccaSg, List.getElem?_cons_zero, Option.some.injEq] at hpt; subst hpt; trivial
    · simp only [ccaSg, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpt
      subst hpt; trivial
    · simp only [ccaSg, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpt hv
      subst hpt; subst hv
      exact ⟨q, rfl, hB q (List.mem_singleton_self q)⟩
    · simp [ccaSg] at hpt
  · intro st hk1 hkE hk112
    have hsp1 : (fld st.memory e 16).toNat < (fld st.memory e 232).toNat := by
      have h16 : fld st.memory e 16 = fld u0.memory e 16 :=
        hkE 2 (by decide) (by simp [evKs])
      have h232 : fld st.memory e 232 = fld u0.memory e 232 :=
        hkE 29 (by decide) (by simp [evKs])
      rw [h16, h232]; exact hsp
    exact hcr_s hCr hP hfs ha0 (kcall_congr hk1 rfl rfl rfl rfl) (xs := xs) hxs lst len lca ln hsp1 hd


theorem hcr_al {Bgc : Nat} (hCr : CrCosts σ Bgc) (hP : PreHyps σ) (hcca : CcaHyp σ) (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1)
    {d : Nat} {u0 : State σ} (hu : KC [] d u0) {xs : List (MlS × ValueHOL 64)}
    (hxs : LocsAre u0.locals xs) {a0 a1 a2 a3 nn : BitVec 64} {en : ValueHOL 64}
    (lst : xs.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]))
    (len : xs.lookup (nm "endowment") = some en)
    (ln : xs.lookup (nm "n") = some (.val (.word nn)))
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat) (hd : 3 ≤ d) :
    HC σ guestCtx (fun t => t = u0) crAl QC (bAlC Bgc) := by
  unfold bAlC
  have hQ : PostOK Γ0 s0 p0 fs QC := postOK_qc ha0
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  unfold crAl
  obtain ⟨m, Γw, pm, hW⟩ := win_start (kcall_gk hu)
  refine hcq_winAlloc hfs hQ hW (N := BitVec.ofNat 64 24) (ev_cw _ 24) hCr.al ?_
  intro st q pc' hm hmono hW' hq8 hbnd hT
  have hN : (BitVec.ofNat 64 24).toNat = 24 := by decide
  have hB : BufOK guestC _ pc' q.toNat 20 :=
    lg_bufOK_sub (tmpBuf_bufOK hT) (le_refl _) (by rw [hN]; omega)
  have hK1 := kcall_of_gkb (gkb_of_win hF hfs hW' hB)
  have hxs1 := la_set (s := { st with locals := u0.locals }) hxs (nm "ca") (.val (.word q))
  exact hcr_ca hCr hP hcca hfs ha0 hK1 hxs1 (by lkq) (by lkq) (by lkq) (by lkq)
    (by show (fld st.memory e 16).toNat < (fld st.memory e 232).toNat; rw [hm]; exact hsp) hd


theorem hcr_ga {Bgc : Nat} (hCr : CrCosts σ Bgc) (hP : PreHyps σ) (hcca : CcaHyp σ) (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1)
    {d : Nat} {u0 : State σ} (hu : KC [] d u0) {xs : List (MlS × ValueHOL 64)}
    (hxs : LocsAre u0.locals xs) {a0 a1 a2 a3 nn MSG : BitVec 64} {en : ValueHOL 64}
    (lst : xs.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]))
    (len : xs.lookup (nm "endowment") = some en)
    (ln : xs.lookup (nm "n") = some (.val (.word nn)))
    (lmsg : xs.lookup (nm "msg") = some (.val (.word MSG))) (h112 : fld u0.memory e 112 = MSG)
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat) (hd : 3 ≤ d) :
    HC σ guestCtx (fun t => t = u0) crGa QC (bGaC Bgc) := by
  unfold bGaC
  unfold crGa
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hA : ∀ vs, evs u0 [.load .one (.op .add [lv (nm "msg"), cw 32])] = some vs →
      ∀ (Γ1 : Gam) (p1 : Ptrs),
        RunT guestC (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 Γ1 u0 p0 p1 →
        ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs →
        (∀ b ∈ ([] : List (BitVec 64)), BufOK guestC Γ1 p1 b.toNat 20) →
        ArgsOK guestC Γ1 p1 gaSg.params vs := by
    intro vs hvs Γ1 p1 hrun hch hE _
    obtain ⟨x1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
    have := evs_zero hr1
    subst this
    obtain ⟨w, hw, -, rfl⟩ := ev_load_one h1
    rw [ev_add2 (la_ev hxs lmsg) (ev_cw _ 32)] at hw
    cases hw
    refine ⟨rfl, fun i pt v hpt hv => ?_⟩
    rcases i with _ | i
    · simp only [gaSg, List.getElem?_cons_zero, Option.some.injEq] at hpt hv
      subst hpt; subst hv
      refine ⟨rd u0.memory (MSG + BitVec.ofNat 64 32),
        by rw [mem_rd u0.memory (MSG + BitVec.ofNat 64 32)]; rfl, ?_⟩
      have hgp := (hE.1 p1 hrun.2.1 (e, c) (by rw [hfs]; exact List.mem_cons_self ..)).2.1 32
        (by simp [msgXOffs])
      have hmsg : msgOf u0.memory (e, c) = MSG := h112
      rw [hmsg] at hgp
      exact hgp
    · simp [gaSg] at hpt
  have hgaReq : ∀ (s : State σ) (Γ : Gam), ReqOK M6.GetAcctG.gaCaps s Γ := fun s Γ c hc hne => by
    simp only [M6.GetAcctG.gaCaps, List.mem_cons, List.not_mem_nil, or_false] at hc
    rcases hc with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
      exact (hne rfl).elim
  refine hcq_decCall (Q := QC)
    (FunSpec.and (sumSpecA_relX (tabJL_guestR (nm "get_account") gaSg gaCs ga_mem)) ga_fp)
    hCr.ga (fun ro t l h => qcall_loc h l) ?_ ?_ ?_
  · intro vs hvs callee
    obtain ⟨hJ, ⟨Γ1, p1, hrun, hch, hE, hB⟩, -, -⟩ := hu
    exact ⟨Γ1, p1, (G_locFree hF.hooks u0 _ _).mpr hrun.2.2.2.2.2.1,
      (ptrsOf_congr rfl).trans hrun.2.1, hA vs hvs Γ1 p1 hrun hch hE hB, hgaReq _ _⟩
  · intro vs hvs callee r st ⟨hR, hfk⟩ habn
    exact fun r' hr' hna => by
      cases hr'
      obtain ⟨hk1, -⟩ := kcall_tab hfs (fun g h => h) (ga_ok 1 rfl) hu (hA vs hvs) hR
        (hfk (good_of_abn habn) hna) (good_of_abn habn) hna
      exact qcall_of_gk ha0 (kcall_gk hk1) (by rw [rbd_abn habn]; exact Nat.zero_le _) r rfl hna
  · intro vs hvs callee v st ⟨hR, hfk⟩ _
    obtain ⟨hk1, hkE, hk112⟩ := kcall_tab hfs (fun g h => h) (ga_ok 1 rfl) hu (hA vs hvs) hR
      (hfk (by simp [Good]) (not_abortive_ret v)) (by simp [Good]) (not_abortive_ret v)
    have hsp1 : (fld st.memory e 16).toNat < (fld st.memory e 232).toNat := by
      have h16 : fld st.memory e 16 = fld u0.memory e 16 :=
        hkE 2 (by decide) (by simp [evKs, gaCs])
      have h232 : fld st.memory e 232 = fld u0.memory e 232 :=
        hkE 29 (by decide) (by simp [evKs, gaCs])
      rw [h16, h232]; exact hsp
    have hxs1 := la_set (s := { st with locals := u0.locals }) hxs (nm "a") v
    exact hcr_al hCr hP hcca hfs ha0 (kcall_congr hk1 rfl rfl rfl rfl) hxs1 (by lkq) (by lkq)
      (by lkq) hsp1 hd


theorem hcr_msg {Bgc : Nat} (hCr : CrCosts σ Bgc) (hP : PreHyps σ) (hcca : CcaHyp σ) (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1)
    {d : Nat} {u0 : State σ} (hu : KC [] d u0) {xs : List (MlS × ValueHOL 64)}
    (hxs : LocsAre u0.locals xs) {a0 a1 a2 a3 nn : BitVec 64} {en : ValueHOL 64}
    (lst : xs.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]))
    (len : xs.lookup (nm "endowment") = some en)
    (ln : xs.lookup (nm "n") = some (.val (.word nn)))
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat) (hd : 3 ≤ d) :
    HC σ guestCtx (fun t => t = u0) crMsg QC (bGaC Bgc) := by
  unfold bGaC
  unfold crMsg
  refine hcq_dec (Q := QC) (fun ro t l h => qcall_loc h l) ?_
  intro v hv hsh
  have hE : u0.globals.lookup Struct.gEv = some (.val (.word e)) :=
    AllocImpl.lookup_of_gword (gk_gword hfs (kcall_gk hu))
  have hvv := (Struct.ev_evL hE hv).1
  subst hvv
  have hxs1 := la_set (s := u0) hxs (nm "msg")
    (.val (.word (rd u0.memory (e + BitVec.ofNat 64 112))))
  exact hcr_ga hCr hP hcca hfs ha0 (kcall_congr hu rfl rfl rfl rfl) hxs1 (by lkq) (by lkq) (by lkq)
    (by lkq) rfl hsp hd


theorem hcr_em {Bgc : Nat} (hCr : CrCosts σ Bgc) (hP : PreHyps σ) (hcca : CcaHyp σ) (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1)
    {d : Nat} {u0 : State σ} (hu : KC [] d u0) {xs : List (MlS × ValueHOL 64)}
    (hxs : LocsAre u0.locals xs) {a0 a1 a2 a3 nn X1 X2 : BitVec 64} {en : ValueHOL 64}
    (lst : xs.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]))
    (len : xs.lookup (nm "endowment") = some en)
    (ln : xs.lookup (nm "n") = some (.val (.word nn)))
    (lx : xs.lookup (nm "x") = some (wv [X1, X2]))
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat) (hd : 3 ≤ d)
    (h32 : X2.toNat % 32 = 0) (hb : (fld u0.memory e 32).toNat + X2.toNat ≤ 2 ^ 40) :
    HC σ guestCtx (fun t => t = u0) crEm QC (bEmC Bgc) := by
  unfold bEmC
  unfold crEm
  have hx : ev u0 (Struct.rf 1 "x") = some (.val (.word X2)) :=
    Struct.ev_wv_word (hxs _ _ lx) (i := 1) (by simp)
  refine hcq_em hfs hCr.em hu hx h32 hb ?_
  intro st hKst hlen hkeep
  have hsp1 : (fld st.memory e 16).toNat < (fld st.memory e 232).toNat := by
    have h16 : fld st.memory e 16 = fld u0.memory e 16 := hkeep 2 (by decide) (by decide)
    have h232 : fld st.memory e 232 = fld u0.memory e 232 := hkeep 29 (by decide) (by decide)
    rw [h16, h232]; exact hsp
  exact hcr_msg hCr hP hcca hfs ha0 (kcall_congr hKst rfl rfl rfl rfl) hxs lst len ln hsp1 hd


theorem hcr_cost {Bgc : Nat} (hCr : CrCosts σ Bgc) (hfs : fs = (e, c) :: rest) (hP : Phi s0 < 2 ^ 64) (ha0 : act s0 = 1)
    {ce : ExpHOL 64} {c0f : BitVec 64 → BitVec 64}
    (hce : ∀ (t : State σ) (W : BitVec 64), t.locals.lookup (nm "w") = some (.val (.word W)) →
      ev t ce = some (.val (.word (c0f W))))
    (hc0 : ∀ W : BitVec 64, W.toNat < 2 ^ 59 → 12000 ≤ (c0f W).toNat)
    {K : ProgHOL 64} {BK : Nat} {u0 : State σ} (hu : KC [] 0 u0) {xs : List (MlS × ValueHOL 64)}
    (hxs : LocsAre u0.locals xs) {a0 a1 a2 a3 b0 b1 b2 b3 : BitVec 64}
    (hst : xs.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]))
    (hsz : xs.lookup (nm "msize") = some (wv [b0, b1, b2, b3]))
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat)
    (hk : ∀ (st : State σ) (X1 X2 W cv : BitVec 64), KC [] cv.toNat st →
      LocsAre st.locals ((nm "cost", .val (.word cv)) :: (nm "w", .val (.word W)) ::
        (nm "x", wv [X1, X2]) :: (nm "n", .val (.word (Struct.satWordF b0 b1 b2 b3))) :: xs) →
      12000 ≤ cv.toNat → (fld st.memory e 16).toNat < (fld st.memory e 232).toNat →
      X2.toNat % 32 = 0 → (fld st.memory e 32).toNat + X2.toNat ≤ 2 ^ 40 →
      HC σ guestCtx (fun t => t = st) K QC BK) :
    HC σ guestCtx (fun t => t = u0) (crCostSeg ce K) QC (bCostC BK) := by
  unfold bCostC
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hQ : PostOK Γ0 s0 p0 fs QC := postOK_qc ha0
  unfold crCostSeg
  -- n = sat_word(msize)
  refine hcq_pure hQ (Struct.pure_sat_word guestCtx_code) hCr.sw ?_
  intro vs hvs callee nv st1 hm1 hg1 hd1 hbe1 hRv1 hsh1
  have hz0 : ev u0 (lv (nm "msize")) = some (wv [b0, b1, b2, b3]) := la_ev hxs hsz
  rw [evs_cons hz0 evs_nil] at hvs
  simp only [Option.some.injEq] at hvs; subst hvs
  have hnv := hRv1 b0 b1 b2 b3 rfl
  subst hnv
  have hK1 : KC [] 0 (setVarHOLFinite (nm "n") (.val (.word (Struct.satWordF b0 b1 b2 b3)))
      { st1 with locals := u0.locals }) := kcall_congr hu hm1 hg1 hd1 hbe1
  have hxs1 := la_set (s := { st1 with locals := u0.locals }) hxs (nm "n")
    (.val (.word (Struct.satWordF b0 b1 b2 b3)))
  have hsp1 : (fld st1.memory e 16).toNat < (fld st1.memory e 232).toNat := by rw [hm1]; exact hsp
  set t1 := setVarHOLFinite (nm "n") (.val (.word (Struct.satWordF b0 b1 b2 b3)))
      { st1 with locals := u0.locals } with ht1
  have hm_t1 : t1.memory = u0.memory := hm1
  -- x = extend_memory_cost1(mstart, msize)
  refine hcq_pure hQ (Struct.pure_extend_memory_cost1 guestCtx_code) hCr.emc ?_
  intro vs hvs calleeB xv st2 hm2 hg2 hd2 hbe2 hRv2 hsh2
  have hs1 : ev t1 (lv (nm "mstart")) = some (wv [a0, a1, a2, a3]) := la_ev hxs1 (by lkq)
  have hz1 : ev t1 (lv (nm "msize")) = some (wv [b0, b1, b2, b3]) := la_ev hxs1 (by lkq)
  rw [evs_cons hs1 (evs_cons hz1 evs_nil)] at hvs
  simp only [Option.some.injEq] at hvs; subst hvs
  have hE : (callEntryStateHOLFinite t1 calleeB).globals.lookup Struct.gEv =
      some (.val (.word e)) :=
    AllocImpl.lookup_of_gword (gk_gword hfs (kcall_gk (kcall_congr hK1
      (t := callEntryStateHOLFinite t1 calleeB) rfl rfl rfl rfl)))
  have hvv := hRv2 a0 a1 a2 a3 b0 b1 b2 b3 e rfl hE
  obtain ⟨X1, X2, hCX⟩ : ∃ X1 X2, Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3
      (rd (callEntryStateHOLFinite t1 calleeB).memory (e + BitVec.ofNat 64 32)) = (X1, X2) :=
    ⟨_, _, rfl⟩
  rw [hCX] at hvv
  simp only at hvv
  subst hvv
  have hK2 : KC [] 0 (setVarHOLFinite (nm "x") (wv [X1, X2]) { st2 with locals := t1.locals }) :=
    kcall_congr hK1 hm2 hg2 hd2 hbe2
  have hxs2 := la_set (s := { st2 with locals := t1.locals }) hxs1 (nm "x") (wv [X1, X2])
  have hsp2 : (fld st2.memory e 16).toNat < (fld st2.memory e 232).toNat := by
    rw [hm2]; exact hsp1
  -- the memory length facts (for `emc1_ok`, later)
  obtain ⟨hc32, hcb⟩ := gk_memlen hfs (kcall_gk hK1)
  set t2 := setVarHOLFinite (nm "x") (wv [X1, X2]) { st2 with locals := t1.locals } with ht2
  have hm_t2 : t2.memory = u0.memory := by rw [← hm_t1]; exact hm2
  -- w = words_of(n)
  refine hcq_pure hQ (Struct.pure_words_of guestCtx_code) hCr.wo ?_
  intro vs hvs callee wv' st3 hm3 hg3 hd3 hbe3 hRv3 hsh3
  have hn2 : ev t2 (lv (nm "n")) = some (.val (.word (Struct.satWordF b0 b1 b2 b3))) :=
    la_ev hxs2 (by lkq)
  rw [evs_cons hn2 evs_nil] at hvs
  simp only [Option.some.injEq] at hvs; subst hvs
  have hwv := hRv3 _ rfl
  subst hwv
  have hK3 : KC [] 0 (setVarHOLFinite (nm "w")
      (.val (.word (Struct.wordsOfF (Struct.satWordF b0 b1 b2 b3)))) { st3 with locals := t2.locals }) :=
    kcall_congr hK2 hm3 hg3 hd3 hbe3
  have hxs3 := la_set (s := { st3 with locals := t2.locals }) hxs2 (nm "w")
    (.val (.word (Struct.wordsOfF (Struct.satWordF b0 b1 b2 b3))))
  have hsp3 : (fld st3.memory e 16).toNat < (fld st3.memory e 232).toNat := by
    rw [hm3]; exact hsp2
  set W := Struct.wordsOfF (Struct.satWordF b0 b1 b2 b3) with hW
  set t3 := setVarHOLFinite (nm "w") (.val (.word W)) { st3 with locals := t2.locals } with ht3
  have hm_t3 : t3.memory = u0.memory := by rw [← hm_t2]; exact hm3
  -- cost = add_sat(ce, x.0)
  refine hcq_pure hQ (Struct.pure_add_sat guestCtx_code) hCr.as ?_
  intro vs hvs callee cvv st4 hm4 hg4 hd4 hbe4 hRv4 hsh4
  have hwl : t3.locals.lookup (nm "w") = some (.val (.word W)) := hxs3 _ _ (by lkq)
  have hxl : t3.locals.lookup (nm "x") = some (wv [X1, X2]) := hxs3 _ _ (by lkq)
  have hc0e : ev t3 ce = some (.val (.word (c0f W))) := hce t3 W hwl
  have hx0 : ev t3 (Struct.rf 0 "x") = some (.val (.word X1)) :=
    Struct.ev_wv_word hxl (i := 0) (by simp)
  rw [evs_cons hc0e (evs_cons hx0 evs_nil)] at hvs
  simp only [Option.some.injEq] at hvs; subst hvs
  have hcv := hRv4 _ _ rfl
  subst hcv
  set cv := Struct.addSatF (c0f W) X1 with hcv
  have hK4 : KC [] 0 (setVarHOLFinite (nm "cost") (.val (.word cv)) { st4 with locals := t3.locals }) :=
    kcall_congr hK3 hm4 hg4 hd4 hbe4
  have hxs4 := la_set (s := { st4 with locals := t3.locals }) hxs3 (nm "cost") (.val (.word cv))
  have hsp4 : (fld st4.memory e 16).toNat < (fld st4.memory e 232).toNat := by
    rw [hm4]; exact hsp3
  set t4 := setVarHOLFinite (nm "cost") (.val (.word cv)) { st4 with locals := t3.locals } with ht4
  have hm_t4 : t4.memory = u0.memory := by rw [← hm_t3]; exact hm4
  -- charge_gas(cost)
  have hcost : ev t4 (lv (nm "cost")) = some (.val (.word cv)) := la_ev hxs4 (by rfl)
  refine hcq_charge hfs hP hQ.toC hCr.cg hK4 hcost ?_
  intro st5 hK5 ha1 hale hmem5 hglob5
  have hcvlt : cv.toNat + 1 < 2 ^ 64 := ha1
  have hWlt : W.toNat < 2 ^ 59 := cr_wordsOf_lt _
  have hc0W := hc0 W hWlt
  have hcvge : 12000 ≤ cv.toNat := by
    have : (c0f W).toNat ≤ cv.toNat := by rw [hcv]; exact Struct.addSatF_ge _ _
    omega
  have hX1 : X1 ≠ Struct.wMax := by
    intro h
    have h1 : cv = Struct.wMax := by rw [hcv, h]; exact Struct.addSatF_max _
    rw [h1, Struct.wMax_toNat] at hcvlt
    omega
  have hem : (Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3
      (rd (callEntryStateHOLFinite t1 calleeB).memory (e + BitVec.ofNat 64 32))).1 ≠ Struct.wMax := by
    rw [hCX]; exact hX1
  obtain ⟨h32, hlt, -⟩ := Struct.emc1_ok
    (cur := rd (callEntryStateHOLFinite t1 calleeB).memory (e + BitVec.ofNat 64 32)) hc32 hcb hem
  rw [hCX] at h32 hlt
  simp only at h32 hlt
  have hlt' : (fld t1.memory e 32).toNat + X2.toNat < 2 ^ 37 := hlt
  rw [hm_t1] at hlt'
  have hmem32 : fld st5.memory e 32 = fld u0.memory e 32 := by rw [hmem5, fld_charge32, hm_t4]
  have hK5' : KC [] cv.toNat st5 := by simpa using hK5
  refine hk { st5 with locals := t4.locals } X1 X2 W cv (kcall_congr hK5' rfl rfl rfl rfl) hxs4
    hcvge ?_ h32 ?_
  · show (fld st5.memory e 16).toNat < (fld st5.memory e 232).toNat
    rw [hmem5, cr_fld_charge16, cr_fld_charge232, hm_t4]; exact hsp
  · show (fld st5.memory e 32).toNat + X2.toNat ≤ 2 ^ 40
    rw [hmem32]
    have h37 : (2 : Nat) ^ 37 ≤ 2 ^ 40 := Nat.pow_le_pow_right (by norm_num) (by norm_num)
    omega


theorem hcr_main {Bgc : Nat} (hCr : CrCosts σ Bgc) (hP : PreHyps σ) (hcca : CcaHyp σ) (hfs : fs = (e, c) :: rest)
    (ha0 : act s0 = 1) (hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0)
    (hPhi : Phi s0 < 2 ^ 64) :
    HC σ guestCtx (fun t => t = s0) crBody QC (bCrC Bgc) := by
  unfold bCrC
  unfold crBody
  have hQ : PostOK Γ0 s0 p0 fs QC := postOK_qc ha0
  refine hcq_tabC hfs hQ.toC (E := lgE2) (by simp [lgE2]) lg_rns_mem lg_rns_fp lg_rns_ok
    hCr.rns (kcall_of_gk hk0) (args := []) ?_ ?_
  · intro vs hvs Γ1 p1 _ _ _ _
    exact argsOK_any (by simp [lgRnsSg]) (by rw [evs_len hvs]; rfl)
  intro st1 hk1 hkE hk112
  refine hcq_pop hfs ha0 hCr.sp (kcall_congr hk1 (t := { st1 with locals := s0.locals }) rfl rfl rfl rfl) ?_
  intro v1 st2 hK2 ⟨ws1, hl1, hv1⟩ hsp2 h232 h32
  subst hv1
  have hxs1 := la_set (s := { st2 with locals := s0.locals }) (la_nil s0.locals) (nm "endowment") (wv ws1)
  refine hcq_pop hfs ha0 hCr.sp (kcall_congr hK2 rfl rfl rfl rfl) ?_
  intro v2 st3 hK3 ⟨ws2, hl2, hv2⟩ hsp3 h232' h32'
  subst hv2
  obtain ⟨a0, a1, a2, a3, rfl⟩ := Struct.wv4 hl2
  have hxs2 := la_set (s := { st3 with locals := (setVarHOLFinite (nm "endowment") (wv ws1)
    { st2 with locals := s0.locals }).locals }) hxs1 (nm "mstart") (wv [a0, a1, a2, a3])
  refine hcq_pop hfs ha0 hCr.sp (kcall_congr hK3 rfl rfl rfl rfl) ?_
  intro v3 st4 hK4 ⟨ws3, hl3, hv3⟩ hsp4 h232'' h32''
  subst hv3
  obtain ⟨b0, b1, b2, b3, rfl⟩ := Struct.wv4 hl3
  have hxs3 := la_set (s := { st4 with locals := (setVarHOLFinite (nm "mstart") (wv [a0, a1, a2, a3])
    { st3 with locals := (setVarHOLFinite (nm "endowment") (wv ws1)
      { st2 with locals := s0.locals }).locals }).locals }) hxs2 (nm "msize") (wv [b0, b1, b2, b3])
  refine hcr_cost hCr hfs hPhi ha0 (ce := crCost0) (c0f := fun W => BitVec.ofNat 64 12000 +
      BitVec.ofNat 64 2 * W) ?_ (fun W hW => cr_c0 W hW) (kcall_congr hK4 rfl rfl rfl rfl) hxs3
    (a0 := a0) (a1 := a1) (a2 := a2) (a3 := a3) (b0 := b0) (b1 := b1) (b2 := b2) (b3 := b3)
    (by lkq) (by lkq) hsp4 ?_
  · intro t W hW
    exact ev_add2 (ev_cw _ 12000) (ev_mul2 (ev_cw _ 2) (by rw [ev_lv]; exact hW))
  · intro st X1 X2 W cv hKst hxs hcv hsp h32 hb
    exact hcr_em hCr hP hcca hfs ha0 hKst hxs (nn := Struct.satWordF b0 b1 b2 b3) (en := wv ws1)
      (by lkq) (by lkq) (by lkq) (by lkq) hsp (by omega) h32 hb


end create

end InitECandidate.Solver.MemSafe.Ops7
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcq_gcr
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcr_s
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcr_ca
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcr_al
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcr_ga
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcr_msg
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcr_em
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcr_cost
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcr_main
