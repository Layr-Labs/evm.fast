import InitECandidate.Solver.MemSafe.Frames.GcrMain
import InitECandidate.Solver.MemSafe.Frames.HC

/-! # `generic_create` paired steps: the `KG` call rules with a conditional callee cost -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 3200000
set_option linter.unusedTactic false
set_option linter.unreachableTactic false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.MemSafe.Frames
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Types

variable {σ : Type} {X : Ctx 64}

section
variable {H : Hooks σ}

/-- The callee-entry facts at a `KG` call. -/
theorem kg_entry (hH : HooksLawful guestC H) {gw : List MlS} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    {Γ1 : Gam} {p1 : Ptrs} {u0 : State σ} (hrun : RunT guestC H gw Γ0 s0 Γ1 u0 p0 p1) {sg : Sig}
    {args : List (ExpHOL 64)}
    {Pc : List (ValueHOL 64) → State σ → Gam → Prop}
    (hA : ∀ vs, evs u0 args = some vs → ArgsOK guestC Γ1 p1 sg.params vs ∧
      ∀ callee, Pc vs (callEntryStateHOLFinite u0 callee) Γ1) :
    ∀ s, InCtx s X → s = u0 → ∀ vs, evs s args = some vs → ∀ callee,
      (fun vs s => ∃ Γ p, G guestC H Γ s ∧ ptrsOf s = some p ∧ ArgsOK guestC Γ p sg.params vs ∧
        Pc vs s Γ) vs (callEntryStateHOLFinite s callee) := by
  intro s _ hs vs hvs callee
  subst hs
  exact ⟨Γ1, p1, (G_locFree hH s _ _).mpr hrun.2.2.2.2.2.1, (ptrsOf_congr rfl).trans hrun.2.1,
    (hA vs hvs).1, (hA vs hvs).2 callee⟩

/-- **`f(args);` on the fixed chain, paired**, the callee priced by a `CondCost`. -/
theorem hc_kgCallD (hF : FrameCfg guestC H tEV tCK) {gw : List MlS} {Γ0 : Gam}
    {s0 : State σ} {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64} {rest : List Frame}
    (hfs : fs = (e, c) :: rest) {f : MlS} {args : List (ExpHOL 64)} {sg : Sig} {ks : List Nat}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hspec : SumSpecA σ X guestC H f sg Pre PW Q) (hkf : KeepsFp σ X f)
    {Pc : List (ValueHOL 64) → State σ → Gam → Prop} {Bf : Nat}
    (hcc : CondCost σ X guestC H f sg Pc Bf)
    (hsub : ∀ g, g ∈ sg.gw → g ∈ gw) (hgwE : nmEv ∉ sg.gw ∧ nmCC ∉ sg.gw) (hgJ : JrOut sg.gw)
    (hks8 : ∀ k ∈ ks, 8 * k + 8 ≤ 280) (hnot : ∀ j ∈ [3, 5, 13], j ∉ ks)
    (hksX : ∀ k ∈ ks, k ∉ evXSlots) {Γ1 : Gam} {p1 : Ptrs} {u0 : State σ}
    (hrun : RunT guestC H gw Γ0 s0 Γ1 u0 p0 p1) (hch : ChainL guestC tEV tCK Γ1 u0 fs)
    (hE : ChainE GP GR Γ1 u0 fs) (hJ : JrNZ u0)
    (hA : ∀ vs, evs u0 args = some vs →
      ArgsOK guestC Γ1 p1 sg.params vs ∧ ∀ callee, Pre vs (callEntryStateHOLFinite u0 callee) Γ1)
    (hAc : ∀ vs, evs u0 args = some vs → ∀ callee, Pc vs (callEntryStateHOLFinite u0 callee) Γ1)
    (hpw : ∀ vs callee a, ProtCell guestC Γ1 a → PW vs (callEntryStateHOLFinite u0 callee) Γ1 a →
      PWtopM tEV tCK ks vs (callEntryStateHOLFinite u0 callee) Γ1 a)
    (hgas : (8 ∉ ks ∧ 24 ∉ ks) ∨ ∀ vs callee r st Γ2,
      Q vs (callEntryStateHOLFinite u0 callee) Γ1 r st Γ2 →
      (fld st.memory e 64).toNat + (fld st.memory e 192).toNat ≤
        (fld u0.memory e 64).toNat + (fld u0.memory e 192).toNat)
    (hrd : (18 ∉ ks ∧ 27 ∉ ks) ∨ ∀ vs callee r st Γ2,
      Q vs (callEntryStateHOLFinite u0 callee) Γ1 r st Γ2 → RetOK guestC Γ2 st.memory e)
    {K : State σ → Prop} (hKl : ∀ (t : State σ) (l : Locs), K t → K { t with locals := l })
    (hmk : ∀ Γ2 p2 (st : State σ), RunT guestC H gw Γ0 s0 Γ2 st p0 p2 →
      ChainL guestC tEV tCK Γ2 st fs → ChainE GP GR Γ2 st fs → Phi st ≤ Phi u0 → JrNZ st →
      (∀ b n, BufOK guestC Γ1 p1 b n → BufOK guestC Γ2 p2 b n) →
      (∀ j ∈ evProtSlots, j ∉ ks → fld st.memory e (8 * j) = fld u0.memory e (8 * j)) → K st) :
    HC σ X (fun t => t = u0) (callD f args) (PS K u0.locals) (1 + Bf + 0) :=
  ⟨hoareG_kgCallD hF hfs hspec hkf hsub hgwE hgJ hks8 hnot hksX hrun hch hE hJ hA hpw hgas hrd hKl hmk,
    Inv.costP_callD hcc (kg_entry hF.hooks hrun (fun vs hvs => ⟨(hA vs hvs).1, hAc vs hvs⟩))⟩

/-- **`var rn = f(args); k` on the fixed chain, paired.** -/
theorem hc_kgDecCall (hF : FrameCfg guestC H tEV tCK) {gw : List MlS} {Γ0 : Gam}
    {s0 : State σ} {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64} {rest : List Frame}
    (hfs : fs = (e, c) :: rest) {f : MlS} {args : List (ExpHOL 64)} {sg : Sig} {ks : List Nat}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hspec : SumSpecA σ X guestC H f sg Pre PW Q) (hkf : KeepsFp σ X f)
    {Pc : List (ValueHOL 64) → State σ → Gam → Prop} {Bf : Nat}
    (hcc : CondCost σ X guestC H f sg Pc Bf)
    (hsub : ∀ g, g ∈ sg.gw → g ∈ gw) (hgwE : nmEv ∉ sg.gw ∧ nmCC ∉ sg.gw) (hgJ : JrOut sg.gw)
    (hks8 : ∀ k ∈ ks, 8 * k + 8 ≤ 280) (hnot : ∀ j ∈ [3, 5, 13], j ∉ ks)
    (hksX : ∀ k ∈ ks, k ∉ evXSlots) {Γ1 : Gam} {p1 : Ptrs} {u0 : State σ}
    (hrun : RunT guestC H gw Γ0 s0 Γ1 u0 p0 p1) (hch : ChainL guestC tEV tCK Γ1 u0 fs)
    (hE : ChainE GP GR Γ1 u0 fs) (hJ : JrNZ u0)
    (hA : ∀ vs, evs u0 args = some vs →
      ArgsOK guestC Γ1 p1 sg.params vs ∧ ∀ callee, Pre vs (callEntryStateHOLFinite u0 callee) Γ1)
    (hAc : ∀ vs, evs u0 args = some vs → ∀ callee, Pc vs (callEntryStateHOLFinite u0 callee) Γ1)
    (hpw : ∀ vs callee a, ProtCell guestC Γ1 a → PW vs (callEntryStateHOLFinite u0 callee) Γ1 a →
      PWtopM tEV tCK ks vs (callEntryStateHOLFinite u0 callee) Γ1 a)
    (hgas : (8 ∉ ks ∧ 24 ∉ ks) ∨ ∀ vs callee r st Γ2,
      Q vs (callEntryStateHOLFinite u0 callee) Γ1 r st Γ2 →
      (fld st.memory e 64).toNat + (fld st.memory e 192).toNat ≤
        (fld u0.memory e 64).toNat + (fld u0.memory e 192).toNat)
    (hrd : (18 ∉ ks ∧ 27 ∉ ks) ∨ ∀ vs callee r st Γ2,
      Q vs (callEntryStateHOLFinite u0 callee) Γ1 r st Γ2 → RetOK guestC Γ2 st.memory e)
    {K : State σ → Prop} (hKl : ∀ (t : State σ) (l : Locs), K t → K { t with locals := l })
    (hmk : ∀ Γ2 p2 (st : State σ), RunT guestC H gw Γ0 s0 Γ2 st p0 p2 →
      ChainL guestC tEV tCK Γ2 st fs → ChainE GP GR Γ2 st fs → Phi st ≤ Phi u0 → JrNZ st →
      (∀ b n, BufOK guestC Γ1 p1 b n → BufOK guestC Γ2 p2 b n) →
      (∀ j ∈ evProtSlots, j ∉ ks → fld st.memory e (8 * j) = fld u0.memory e (8 * j)) → K st)
    {rn : MlS} {sh : ShapeHOL} {k : ProgHOL 64}
    {Qk : Option (PanSemResultExact 64) → State σ → Prop} {Bk : Nat}
    (hk : ∀ v (st : State σ), K st →
      HC σ X (fun t => t = setVarHOLFinite rn v { st with locals := u0.locals }) k
        (fun r t => Qk r { t with locals := t.locals.resVarEq (rn, u0.locals.lookup rn) }) Bk)
    (hab : ∀ ro (t : State σ), ro ≠ none → (∀ r, ro = some r → ¬ Abortive r → K t) → Qk ro t) :
    HC σ X (fun t => t = u0) (.decCall rn sh f args k) Qk (1 + Bf + Bk) := by
  refine ⟨hoareG_kgDecCall hF hfs hspec hkf hsub hgwE hgJ hks8 hnot hksX hrun hch hE hJ hA hpw hgas
    hrd hKl hmk (fun v st h => (hk v st h).1) hab, ?_⟩
  refine Band.costP_decCall hcc (kg_entry hF.hooks hrun (fun vs hvs => ⟨(hA vs hvs).1, hAc vs hvs⟩))
    (FunSpec.and (sumSpecA_relX hspec) hkf) ?_
  intro s _ hs vs hvs callee v st ⟨hR, hfk⟩ _ _
  subst hs
  obtain ⟨Γ2, p2, h1, h2, h3, h4, h5, h6, h7, -⟩ := kg_core hF hfs hsub hgwE hgJ hks8 hnot hksX
    hrun hch hE hJ hR (hfk (by simp [Good]) (not_abortive_ret v)) (by simp [Good])
    (not_abortive_ret v) (hA vs hvs).1 ((hA vs hvs).2 callee)
    (fun a hp hw => hpw vs callee a hp hw) (hgas.imp id fun h Γ2 hq => h vs callee _ st Γ2 hq)
    (hrd.imp id fun h Γ2 hq => h vs callee _ st Γ2 hq)
  exact (hk v st (hmk Γ2 p2 st h1 h2 h3 h4 h5 h6 h7)).2

end

end InitECandidate.Solver.MemSafe.Frames

#print axioms InitECandidate.Solver.MemSafe.Frames.hc_kgCallD
#print axioms InitECandidate.Solver.MemSafe.Frames.hc_kgDecCall
