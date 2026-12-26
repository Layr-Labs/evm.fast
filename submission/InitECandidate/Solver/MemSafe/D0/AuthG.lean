import InitECandidate.Solver.MemSafe.D0.Sd8
import InitECandidate.Solver.MemSafe.D0.Alloc24n
import InitECandidate.Solver.MemSafe.D0.AuthorizationBindCost
import InitECandidate.Solver.AuthorizationWork.AuthMulmod
import InitECandidate.Solver.Dst.SetCode
import InitECandidate.Solver.MemSafe.Frames.GcrJL
import InitECandidate.Solver.M6.AuthFastG
import InitECandidate.Solver.Copy.Tiny
import InitECandidate.Solver.Copy.MemeqTiny
import InitECandidate.Solver.Tight2.VbalTight

/-!
# `set_delegation`'s loop iteration under the frame invariant

The iteration's `set_code` / `increment_nonce` calls (whose unconditional prices are dominated by
`modify_state_commit`'s `destroy_storage` loop at `2^64` iterations) are priced under `G`
(`Dst.sc_cost`, `Dst.in_cost`), which the iteration's `KP` invariant provides at each call.
The walk mirrors the memory-safety proof (`sd_iter`, `sd_after`, `sd_auth`, `sd_set`, `sd_set_code`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedTactic false
set_option linter.unreachableTactic false
set_option linter.unusedVariables false

namespace InitECandidate.Solver.MemSafe.D0
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types InitECandidate.Solver.MemSafe.Frames

variable {σ : Type}

/-- Unconditional prices over the authorization table. -/
theorem stc {p : ProgHOL 64} {B : Nat}
    (h : costA (fun g => AuthMulmod.st.1.lookup g) (fun g => AuthMulmod.st.2.1.contains g)
      (fun g => (AuthMulmod.st.2.1.contains g || AuthMulmod.st.2.2.contains g)) p = some B) :
    Cost σ guestCtx p B := AuthMulmod.cost_costA_st AuthMulmod.st_sound h

theorem stf {f : MlS} {B : Nat} (h : AuthMulmod.st.1.lookup f = some B) : CalleeCost σ guestCtx f B :=
  calleeCost_of_tbl (AuthMulmod.st_sound (σ := σ)).1 h

private def fastU : List (MlS × Nat) :=
  [(nm "alloc", 2),
   (nm "charge_state_gas", 1),
   (nm "charge_gas", 0),
   (nm "is_valid_delegation", 0),
   (nm "u256_is_zero", 0),
   (nm "u256_fits_word", 0)]

private theorem fastU_all :
    fastU.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true := by
  decide_cbv

private theorem fastU_cost {f : MlS} {B : Nat} (h : (f, B) ∈ fastU) : CalleeCost σ guestCtx f B :=
  InitECandidate.Solver.Walk.hFind23_cost (beq_iff_eq.mp (List.all_eq_true.mp fastU_all _ h))

private theorem cAlloc : CalleeCost σ guestCtx (nm "alloc") 2 := fastU_cost (by decide)
private theorem cChargeStateGas : CalleeCost σ guestCtx (nm "charge_state_gas") 1 := fastU_cost (by decide)
private theorem cChargeGas : CalleeCost σ guestCtx (nm "charge_gas") 0 := fastU_cost (by decide)
private theorem cIvd : CalleeCost σ guestCtx (nm "is_valid_delegation") 0 := fastU_cost (by decide)
private theorem cUz : CalleeCost σ guestCtx (nm "u256_is_zero") 0 := fastU_cost (by decide)
private theorem cFw : CalleeCost σ guestCtx (nm "u256_fits_word") 0 := fastU_cost (by decide)

section
local notation "HJ" => (Hooks.guestHooksR (σ := σ))
local notation "gwJ" => [Hooks.gJn]
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame}
  {e c : BitVec 64} {rest : List Frame} {mg : BitVec 64}

/-- A call priced under `G` from a `KP` state. -/
theorem costP_kpCallC {gw : List MlS} {u0 : State σ} (hu : KP HJ gw Γ0 s0 p0 fs e mg u0) {f : MlS}
    {args : List (ExpHOL 64)} {sg : Sig} {Pre : List (ValueHOL 64) → State σ → Gam → Prop} {B : Nat}
    (hc : CondCost σ guestCtx guestC HJ f sg Pre B)
    (hA : ∀ vs, evs u0 args = some vs → ∀ Γ1 p1, RunT guestC HJ gw Γ0 s0 Γ1 u0 p0 p1 →
      ptrsOf u0 = some p1 → G guestC HJ Γ1 u0 → ChainL guestC tEV tCK Γ1 u0 fs →
      ChainE GP GR Γ1 u0 fs →
      ArgsOK guestC Γ1 p1 sg.params vs ∧ ∀ callee, Pre vs (callEntryStateHOLFinite u0 callee) Γ1) :
    Inv.CostP σ guestCtx (fun t => t = u0) (.call (some (none, none)) f args) (1 + B + 0) := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  refine Inv.costP_callD hc ?_
  rintro s - rfl vs hvs callee
  obtain ⟨hJ, Γ1, p1, hrun, hch, hE, -⟩ := hu
  have hp := hrun.2.1
  have hG := hrun.2.2.2.2.2.1
  obtain ⟨hargs, hpre⟩ := hA vs hvs Γ1 p1 hrun hp hG hch hE
  exact ⟨Γ1, p1, (G_locFree hH s _ _).mpr hG, by rw [ptrsOf_congr rfl]; exact hp, hargs, hpre callee⟩

/-- A call priced via `CalleeCostP` from a single state `u0`. -/
theorem costP_kpCallP {u0 : State σ} {f : MlS} {args : List (ExpHOL 64)}
    {PreC : List (ValueHOL 64) → State σ → Prop} {B : Nat}
    (hf : Inv.CalleeCostP σ guestCtx f PreC B)
    (hPre : ∀ vs, evs u0 args = some vs → ∀ callee, PreC vs (callEntryStateHOLFinite u0 callee)) :
    Inv.CostP σ guestCtx (fun t => t = u0) (.call (some (none, none)) f args) (1 + B + 0) := by
  refine Inv.costP_callD hf ?_
  rintro s - rfl vs hvs callee
  exact hPre vs hvs callee

/-- A `decCall` priced via `CalleeCostP` (including `CondCost`) from a `KP` state. -/
theorem costP_kpDecCallP {gw : List MlS} (hfs : fs = (e, c) :: rest) {f : MlS} {args : List (ExpHOL 64)} {sg : Sig}
    {ks : List Nat} {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hspec : SumSpecA σ guestCtx guestC HJ f sg Pre PW Q) (hkf : KeepsFp σ guestCtx f)
    (hsub : ∀ g, g ∈ sg.gw → g ∈ gw) (hgwE : nmEv ∉ sg.gw ∧ nmCC ∉ sg.gw) (hgJ : JrOut sg.gw)
    (hks : ∀ k ∈ ks, k ∈ gasKs) {u0 : State σ} (hu : KP HJ gw Γ0 s0 p0 fs e mg u0)
    (hA : ∀ vs, evs u0 args = some vs → ∀ Γ1 p1, RunT guestC HJ gw Γ0 s0 Γ1 u0 p0 p1 →
      ptrsOf u0 = some p1 → G guestC HJ Γ1 u0 →
      ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs →
      ArgsOK guestC Γ1 p1 sg.params vs ∧ ∀ callee, Pre vs (callEntryStateHOLFinite u0 callee) Γ1)
    (hpw : ∀ vs callee Γ1 a, G guestC HJ Γ1 u0 → ProtCell guestC Γ1 a →
      PW vs (callEntryStateHOLFinite u0 callee) Γ1 a →
      PWtopM tEV tCK ks vs (callEntryStateHOLFinite u0 callee) Γ1 a)
    (hgas : ks = [] ∨ ∀ vs callee Γ1 r st Γ2, Q vs (callEntryStateHOLFinite u0 callee) Γ1 r st Γ2 →
      (fld st.memory e 64).toNat + (fld st.memory e 192).toNat ≤
        (fld u0.memory e 64).toNat + (fld u0.memory e 192).toNat)
    {rn : MlS} {sh : ShapeHOL} {k : ProgHOL 64}
    {PreC : List (ValueHOL 64) → State σ → Prop} {Bf Bk : Nat}
    (hf : Inv.CalleeCostP σ guestCtx f PreC Bf)
    (hPreC : ∀ vs, evs u0 args = some vs → ∀ callee, PreC vs (callEntryStateHOLFinite u0 callee))
    (hk : ∀ vs callee, evs u0 args = some vs → ∀ v (st : State σ),
      KPd HJ gw Γ0 s0 p0 fs e mg st (fun Γ2 p2 => ∃ Γ1,
        Q vs (callEntryStateHOLFinite u0 callee) Γ1 (.returned v) st Γ2 ∧ ptrsOf st = some p2) →
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      Inv.CostP σ guestCtx (fun t => t = setVarHOLFinite rn v { st with locals := u0.locals }) k Bk) :
    Inv.CostP σ guestCtx (fun t => t = u0) (.decCall rn sh f args k) (1 + Bf + Bk) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have key : ∀ vs, evs u0 args = some vs → ∀ callee r st,
      SumRelX guestC HJ sg Pre (fun vs s Γ a => ProtCell guestC Γ a ∧ PW vs s Γ a) Q vs
        (callEntryStateHOLFinite u0 callee) r st →
      (Good (some r) → ¬ Abortive r →
        st.globals.lookup gFrame = (callEntryStateHOLFinite u0 callee).globals.lookup gFrame) →
      Good (some r) → ¬ Abortive r →
      KPd HJ gw Γ0 s0 p0 fs e mg st (fun Γ2 p2 => ∃ Γ1,
        Q vs (callEntryStateHOLFinite u0 callee) Γ1 r st Γ2 ∧ ptrsOf st = some p2) := by
    intro vs hvs callee r st hR hfk hg hna
    exact kp_stepQT hF hfs hsub hgwE hgJ hks hu hR (hfk hg hna) hg hna
      (fun Γ1 p1 hr hp hG hL hE =>
        ⟨(hA vs hvs Γ1 p1 hr hp hG hL hE).1, (hA vs hvs Γ1 p1 hr hp hG hL hE).2 callee⟩)
      (fun Γ1 a hG hp hw => hpw vs callee Γ1 a hG hp hw)
      (hgas.imp id fun h Γ1 Γ2 hq => h vs callee Γ1 r st Γ2 hq)
  refine Band.costP_decCall hf (fun s _ hs vs hvs callee => by subst hs; exact hPreC vs hvs callee)
    (FunSpec.and (sumSpecA_relX hspec) hkf) ?_
  intro s _ hs vs hvs callee v st ⟨hR, hfk⟩ _ hsh
  subst hs
  exact hk vs callee hvs v st (key vs hvs callee _ st hR hfk (by simp [Good]) (not_abortive_ret v)) hsh

private theorem gaCaps_g' : ∀ c ∈ M6.GetAcctG.gaCaps, c.g ≠ anyG →
    (c.g = nmJr ∧ c.t = tJOURNAL) ∨ (c.g = nmSk ∧ c.t = tB64) := by decide

private theorem gcCaps_g' : ∀ c ∈ M6.GetAcctG.gcCaps, c.g ≠ anyG →
    (c.g = nmJr ∧ c.t = tJOURNAL) ∨ (c.g = nmSk ∧ c.t = tB64) := by decide

private theorem ecoCaps_g' : ∀ c ∈ M6.GetAcctG.ecoCaps, c.g ≠ anyG →
    (c.g = nmJr ∧ c.t = tJOURNAL) ∨ (c.g = nmSk ∧ c.t = tB64) := by decide

theorem htab_findPre_of_kp {gw : List MlS} {u0 : State σ} (hu : KP HJ gw Γ0 s0 p0 fs e mg u0)
    {T K : BitVec 64} (hT : Fits Γ0 (.ptr tHTh20) T) (callee : Locs) :
    Htab.FindPre [.val (.word T), .val (.word K)] (callEntryStateHOLFinite u0 callee) := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  obtain ⟨-, Γ1, p1, hrun, -⟩ := hu
  have hG1 : G guestC HJ Γ1 (callEntryStateHOLFinite u0 callee) := (G_locFree hH u0 _ _).mpr hrun.2.2.2.2.2.1
  obtain ⟨o, ho, hob, hot⟩ := fits_ext hrun.2.2.2.1 hT
  exact Htab.findPre_of_G Hooks.htabHooks_guestR hG1 ho hob (by rw [hot]; decide)

theorem htab_newLeafPre_of_kp {gw : List MlS} {u0 : State σ} (hu : KP HJ gw Γ0 s0 p0 fs e mg u0)
    {T K V : BitVec 64} (hT : Fits Γ0 (.ptr tHTh20) T) (callee : Locs) :
    Htab.NewLeafPre [.val (.word T), .val (.word K), .val (.word V)] (callEntryStateHOLFinite u0 callee) := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  obtain ⟨-, Γ1, p1, hrun, -⟩ := hu
  have hG1 : G guestC HJ Γ1 (callEntryStateHOLFinite u0 callee) := (G_locFree hH u0 _ _).mpr hrun.2.2.2.2.2.1
  obtain ⟨o, ho, hob, hot⟩ := fits_ext hrun.2.2.2.1 hT
  exact Htab.newLeafPre_of_G Hooks.htabHooks_guestR hG1 ho hob (by rw [hot]; decide)

theorem evs_any2_cw {u : State σ} {e1 e2 : ExpHOL 64} {n : Nat} {vs : List (ValueHOL 64)}
    (h : evs u [e1, e2, cw n] = some vs) :
    ∃ v1 v2, vs = [v1, v2, .val (.word (BitVec.ofNat 64 n))] := by
  obtain ⟨v1, vs1, rfl, -, h1⟩ := evs_cons_inv h
  obtain ⟨v2, vs2, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨v3, vs3, rfl, hv3, h3⟩ := evs_cons_inv h2
  rw [evs_zero h3]
  rw [ev_cw] at hv3
  rw [← Option.some.inj hv3]
  exact ⟨v1, v2, rfl⟩

/-- `p1; p2` with `p1`'s memory-safety post `PLQ`. -/
theorem costP_plq_seq {gw : List MlS} {Pl : Locs → Prop} {p1 p2 : ProgHOL 64} {u0 : State σ} {B1 B2 : Nat}
    (c1 : Inv.CostP σ guestCtx (fun t => t = u0) p1 B1)
    (h1 : HoareG σ guestCtx (fun t => t = u0) p1 (PLQ (KP HJ gw Γ0 s0 p0 fs e mg) Pl))
    (h2 : ∀ u : State σ, KP HJ gw Γ0 s0 p0 fs e mg u → Pl u.locals →
      Inv.CostP σ guestCtx (fun t => t = u) p2 B2) :
    Inv.CostP σ guestCtx (fun t => t = u0) (.seq p1 p2) (B1 + B2) := by
  refine Inv.costP_seq (R := fun t => KP HJ gw Γ0 s0 p0 fs e mg t ∧ Pl t.locals) c1 ?_ ?_
  · intro s hs hp ht hr
    have H := Frames.hoare_of_hoareG h1 s hs hp ht
    rw [hr] at H
    rcases H with ⟨-, hk, hl⟩ | ⟨r, h0, -⟩
    · exact ⟨hk, hl⟩
    · cases h0
  · intro t ht ⟨hk, hl⟩ hg
    exact h2 t hk hl t ht rfl hg

/-- `p1; p2` with `p1`'s memory-safety post `PSn` (locals unchanged). -/
theorem costP_psn_seq {gw : List MlS} {p1 p2 : ProgHOL 64} {u0 : State σ} {B1 B2 : Nat}
    (c1 : Inv.CostP σ guestCtx (fun t => t = u0) p1 B1)
    (h1 : HoareG σ guestCtx (fun t => t = u0) p1 (PSn (KP HJ gw Γ0 s0 p0 fs e mg) u0.locals))
    (h2 : ∀ u : State σ, KP HJ gw Γ0 s0 p0 fs e mg u → u.locals = u0.locals →
      Inv.CostP σ guestCtx (fun t => t = u) p2 B2) :
    Inv.CostP σ guestCtx (fun t => t = u0) (.seq p1 p2) (B1 + B2) := by
  refine Inv.costP_seq (R := fun t => KP HJ gw Γ0 s0 p0 fs e mg t ∧ t.locals = u0.locals) c1 ?_ ?_
  · intro s hs hp ht hr
    have H := Frames.hoare_of_hoareG h1 s hs hp ht
    rw [hr] at H
    rcases H with ⟨-, hk, hl⟩ | ⟨r, h0, -⟩
    · exact ⟨hk, hl⟩
    · cases h0
  · intro t ht ⟨hk, hl⟩ hg
    exact h2 t hk hl t ht rfl hg

/-- `var rn = alloc(24); k` from a `KP` state, with the fresh block's facts. -/
theorem costP_kp_alloc24 {gw : List MlS} (hfs : fs = (e, c) :: rest)
    {u0 : State σ} (hu : KP HJ gw Γ0 s0 p0 fs e mg u0) {rn : MlS} {k : ProgHOL 64} {Bk : Nat}
    (hk : ∀ (q : BitVec 64) (st : State σ),
      KPd HJ gw Γ0 s0 p0 fs e mg st (fun Γ2 p2 => ∃ (Γ1 : Gam) (p1 : Ptrs), FreshB Γ2 q ∧ q.toNat % 8 = 0) →
      Inv.CostP σ guestCtx (fun t => t = setVarHOLFinite rn (.val (.word q)) { st with locals := u0.locals }) k Bk) :
    Inv.CostP σ guestCtx (fun t => t = u0) (.decCall rn .one (nm "alloc") [cw 24] k) (1 + 2 + Bk) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hH := hF.hooks
  have hFo := Rec.foldOK_guestR (σ := σ)
  have hM : HooksMono guestC HJ := Hooks.drvCfg_guestHooksR.mono
  have hAG : Struct.AllocG guestC := ⟨fun g hg => (hFo.hAC g hg).1, fun g hg => (hFo.hAC g hg).2⟩
  have hRd : RdHooks HJ := Hooks.rdHooks_guestR
  have hsg : ∀ g, g ∈ (⟨[.any], [], [], true⟩ : Sig).gw → g ∈ gw := fun g h => by simp at h
  have hgw : nmEv ∉ (⟨[.any], [], [], true⟩ : Sig).gw ∧ nmCC ∉ (⟨[.any], [], [], true⟩ : Sig).gw :=
    by simp
  have hgJ : JrOut (⟨[.any], [], [], true⟩ : Sig).gw := by simp [jrOut_iff]
  have hglob : ∀ (callee : Locs) (st : State σ), (∀ g, g ≠ Region.heap.global →
      st.globals.lookup g = (callEntryStateHOLFinite u0 callee).globals.lookup g) →
      st.globals.lookup gFrame = (callEntryStateHOLFinite u0 callee).globals.lookup gFrame :=
    fun callee st h => h gFrame (by decide)
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (cAlloc (σ := σ)))
    (fun _ _ _ _ _ _ => trivial) (FunSpec.and (allocSpec_alloc guestCtx_code) (funSpec_dom _)) ?_
  intro s _ hs vs hvs callee v st ⟨hAl, hd, hbe⟩ _ _
  subst s
  rw [evs_cons (ev_cw _ 24) evs_nil] at hvs
  cases hvs
  obtain ⟨-, Γa, pa, hruna, -⟩ := id hu
  have hpa := hruna.2.1
  have hpe : ptrsOf (callEntryStateHOLFinite u0 callee) = some pa := by
    rw [show ptrsOf (callEntryStateHOLFinite u0 callee) = ptrsOf u0 from Frames.ptrsOf_congr rfl]
    exact hpa
  obtain ⟨qa, hqa, hordp, -⟩ := hruna.2.2.2.2.2.1
  obtain rfl : pa = qa := (Option.some.inj (hqa.symm.trans hpa)).symm
  obtain ⟨hm, hgl, p', hp', hord', hmo, hret⟩ := hAl (by simp [Good]) _ pa rfl hpe hordp
  obtain ⟨q, rfl, hq8, hlive, hna⟩ := hret _ rfl
  have h24 : (BitVec.ofNat 64 24).toNat = 24 := by decide
  rw [h24] at hlive hna
  have hKP := kp_step_coreF hF hfs hgw hgJ (ks := []) (by simp) hu (vs := [.val (.word (BitVec.ofNat 64 24))])
    (callee := callee) (r := .returned (.val (.word q))) (st := st) (hglob callee st hgl)
    (Fx := fun _ _ Γ2 p2 => FreshB Γ2 q ∧ q.toNat % 8 = 0) ?_
  · exact hk q st hKP
  · intro Γ1 p1 hrun1 hch1 hE1
    have hG1 := hrun1.2.2.2.2.2.1
    have hp1 := hrun1.2.1
    obtain rfl : pa = p1 := (Option.some.inj (hp1.symm.trans hpa)).symm
    have hGe : G guestC HJ Γ1 (callEntryStateHOLFinite u0 callee) := (G_locFree hH u0 _ _).mpr hG1
    have hT0 := Struct.trk_refl (C := guestC) (H := HJ) (Γ0 := Γ1)
      (s0 := callEntryStateHOLFinite u0 callee) (p0 := pa) (PW := fun _ => False) hGe hpe
    have hT' := Struct.trk_alloc_obj (ty := tB8) (n := 24) (rg := .heap) hH hM hAG hT0 rfl rfl hpe
      hm hgl hp' hord' hmo hd hbe hq8 (by omega) (by omega) (by decide) rfl hlive
      (fun a h1 h2 => hna a h1 (by omega)) b8_scalar (by decide)
      (fun Γ s o h => hRd.b8 Γ s o h)
    obtain ⟨p2, hp2, hord2, hL2⟩ := Struct.trk_ptrs hT'
    obtain rfl : p2 = p' := Option.some.inj (hp2.symm.trans hp')
    obtain ⟨pp, hc⟩ := Struct.trk_sumCore (sg := ⟨[.any], [], [], true⟩)
      (PWs := fun a => ProtCell guestC Γ1 a ∧ False) (vs := [.val (.word (BitVec.ofNat 64 24))])
      (r := .returned (.val (.word q))) hT' hpe (fun a h => absurd h id) (fun h => by cases h)
      (fun p hp v hv => by intro i r w hr; simp at hr)
    obtain rfl : pp = p2 := Option.some.inj (hc.2.1.symm.trans hp2)
    refine ⟨_, pp, ?_, runT_trans hrun1 (runT_of_sumCore (gw := gw) hsg hc
      (bkeep_of_sumCore_any hGe (by intro pt h; simp at h; exact h) hc (fun a h => absurd h.2 id))),
      argsOK_any (by simp) rfl, fun _ _ _ _ => False, hc, fun a _ h => h.elim, Or.inl rfl⟩
    exact ⟨⟨⟨q, tB8, 24⟩, List.mem_append_right _ (List.mem_singleton_self _), rfl, rfl, le_refl _⟩, hq8⟩

def bSdSC : Nat := 1 + 2 + (0 + (0 + (0 + ((1 + Copy.Tiny.tinyCopy 20 + 0) + (1 + Dst.bSC + 0)))))

/-- **The `set_code` tail of `sdSet`** under the frame invariant (mirrors `sd_set_code`). -/
theorem sdSC_cost (hfs : fs = (e, c) :: rest) {u0 : State σ}
    (hu : KP HJ gwJ Γ0 s0 p0 fs e mg u0) (hG0 : G guestC HJ Γ0 s0) {a : BitVec 64}
    {xs : List (MlS × ValueHOL 64)} (hxs : xs.lookup (nm "authority") = some (.val (.word a)))
    (hxc : xs.lookup (nm "code") = none)
    (hl : LA u0.locals xs) (hbuf : BufOK guestC Γ0 p0 a.toNat 20) :
    Inv.CostP σ guestCtx (fun t => t = u0)
      (.decCall (nm "code") .one (nm "alloc") [cw 24]
        (.seq (.storeByte (lv (nm "code")) (cw 239))
          (.seq (.storeByte (.op .add [lv (nm "code"), cw 1]) (cw 1))
            (.seq (.storeByte (.op .add [lv (nm "code"), cw 2]) (cw 0))
              (.seq (callD (nm "memcpy") [.op .add [lv (nm "code"), cw 3], lLoad "auth" 32, cw 20])
                (callD (nm "set_code") [lv (nm "authority"), lv (nm "code"), cw 23]))))))
      bSdSC := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  unfold bSdSC
  refine costP_kp_alloc24 hfs hu fun q st hkd => ?_
  obtain ⟨hJ, Γ2, p2, hrun, hch, hE, hΦ, h112, Γa, pa, hfr, hq8⟩ := hkd
  have hG2 := hrun.2.2.2.2.2.1
  have hp2 := hrun.2.1
  have hu2 : KP HJ gwJ Γ2 st p2 fs e mg st :=
    ⟨hJ, Γ2, p2, runT_refl hG2 hp2, hch, hE, le_refl _, h112⟩
  have hbuf2 : BufOK guestC Γ2 p2 a.toNat 20 := bufOK_runT hG0 hrun hbuf
  set s2 := setVarHOLFinite (nm "code") (.val (.word q)) { st with locals := u0.locals } with hs2
  have hu2s : KP HJ gwJ Γ2 st p2 fs e mg s2 := kp_locals hH hu2 s2.locals
  have hl2 : LA s2.locals ((nm "code", .val (.word q)) :: xs) := la_set hl _ _ st
  have hq : s2.locals.lookup (nm "code") = some (.val (.word q)) := lk_set_self _ _ _
  have hbyte : ∀ (off : Nat) (x : ExpHOL 64) (v : ExpHOL 64) (u : State σ),
      KP HJ gwJ Γ2 st p2 fs e mg u →
      off < 8 → (∀ w, ev u x = some (.val (.word w)) → w = q + BitVec.ofNat 64 off) →
      HoareG σ guestCtx (fun t => t = u) (.storeByte x v)
        (PSn (KP HJ gwJ Γ2 st p2 fs e mg) u.locals) := by
    intro off x v u hk hoff hx
    exact hoareG_kpStByteN hfs hk hoff hq8 hx fun Γ1 p1 hr => freshB_ext hr.2.2.2.1 hfr
  have hqq : ∀ u : State σ, u.locals = s2.locals → u.locals.lookup (nm "code") = some (.val (.word q)) :=
    fun u hu' => by rw [hu']; exact hq
  refine costP_psn_seq (Inv.costP_of_cost (cost_storeByte _ _))
    (hbyte 0 _ _ s2 hu2s (by omega) ?_) fun u3 hk3 hl3 => ?_
  · intro w hw
    rw [ev_lv, hq] at hw
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
    rw [← hw]; simp
  refine costP_psn_seq (Inv.costP_of_cost (cost_storeByte _ _))
    (hbyte 1 _ _ u3 hk3 (by omega) ?_) fun u4 hk4 hl4 => ?_
  · intro w hw
    rw [ev_add2 (ev_lv_eq (hqq u3 hl3)) (ev_cw u3 1)] at hw
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
    exact hw.symm
  refine costP_psn_seq (Inv.costP_of_cost (cost_storeByte _ _))
    (hbyte 2 _ _ u4 hk4 (by omega) ?_) fun u5 hk5 hl5 => ?_
  · intro w hw
    rw [ev_add2 (ev_lv_eq (hqq u4 (hl4.trans hl3))) (ev_cw u4 2)] at hw
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
    exact hw.symm
  have hl5' : u5.locals = s2.locals := hl5.trans (hl4.trans hl3)
  have hlq5 : LA u5.locals ((nm "code", .val (.word q)) :: xs) := by rw [hl5']; exact hl2
  refine costP_plq_seq (Pl := fun L => LA L ((nm "code", .val (.word q)) :: xs))
    (costP_kpCallP (Copy.Tiny.memcpy_tiny (M := 20) (by decide) guestCtx_code) fun vs hvs _ => by
      obtain ⟨v2, rfl⟩ := evs_addk (hqq u5 hl5') hvs
      exact ⟨BitVec.ofNat 64 20, rfl, by decide⟩)
    (plq_call hfs memcpy_sa memcpy_fp (sgOK0 (gw := [Hooks.gJn]) rfl).1 (sgOK0 (gw := [Hooks.gJn]) rfl).2.1
      (sgOK0 (gw := [Hooks.gJn]) rfl).2.2 hk5 hlq5 ?_ (fun _ _ _ _ _ _ h => h.elim)) fun u6 hk6 hl6 => ?_
  · intro vs hvs Γ1 p1 hr hp hG hL hE'
    obtain ⟨v2, rfl⟩ := evs_addk (hqq u5 hl5') hvs
    refine ⟨?_, fun _ => trivial⟩
    have hB := freshB_bufOK hG hp (freshB_ext hr.2.2.2.1 hfr) (off := 3) (n := 20) (by omega)
    have h20 : (1 * (BitVec.ofNat 64 20).toNat + 0) = 20 := by decide
    refine ⟨rfl, fun i pt w hpt hw => ?_⟩
    rcases i with _ | _ | _ | i <;> simp [Helpers.sigMemcpy] at hpt hw <;> subst hpt <;> subst hw
    · refine ⟨q + BitVec.ofNat 64 3, _, rfl, rfl, ?_⟩
      rw [h20, bv_add_toNat hq8 3 (by omega)]; exact hB
    · trivial
    · trivial
  have hauth6 : u6.locals.lookup (nm "authority") = some (.val (.word a)) :=
    la_lookup hl6 (by rw [lk_cons_ne (by decide)]; exact hxs)
  have hcode6 : u6.locals.lookup (nm "code") = some (.val (.word q)) := la_lookup hl6 (by simp [List.lookup])
  refine costP_kpCallC hk6 (Dst.sc_cost (σ := σ)) ?_
  intro vs hvs Γ1 p1 hr hp hG _ _
  rw [evs_lv2cw hauth6 hcode6 hvs]
  refine ⟨?_, fun callee => ⟨reqOK_jrs scCaps_g ((G_locFree hH u6 _ _).mpr hG) (jrNZ_congr rfl hk6.1),
    BitVec.ofNat 64 23, rfl, by decide⟩⟩
  refine ⟨rfl, fun i pt w hpt hw => ?_⟩
  rcases i with _ | _ | _ | i <;> simp [Sc.scSig] at hpt hw <;> subst hpt <;> subst hw
  · exact ⟨a, rfl, bufOK_runT hG2 hr hbuf2⟩
  · trivial
  · trivial

end

section
local notation "HJ" => (Hooks.guestHooksR (σ := σ))
local notation "gwJ" => [Hooks.gJn]
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame}
  {e c : BitVec 64} {rest : List Frame} {mg : BitVec 64}

/-- `increment_nonce(x)` under `G` from a `KP` state, `x` a `20`-byte buffer. -/
theorem costP_kpInc {u0 : State σ} (hu : KP HJ gwJ Γ0 s0 p0 fs e mg u0) {args : List (ExpHOL 64)} {w : BitVec 64}
    (harg : ∀ vs, evs u0 args = some vs → vs = [.val (.word w)])
    (hb : ∀ Γ1 p1, RunT guestC HJ gwJ Γ0 s0 Γ1 u0 p0 p1 → BufOK guestC Γ1 p1 w.toNat 20) :
    Inv.CostP σ guestCtx (fun t => t = u0) (.call (some (none, none)) (nm "increment_nonce") args)
      (1 + Dst.bIN + 0) := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  refine costP_kpCallC hu (Dst.in_cost (σ := σ)) ?_
  intro vs hvs Γ1 p1 hr hp hG hL hE
  obtain ⟨ha, hj⟩ := hargs_buf1 (sg := Dst.inSig) rfl harg hu hb vs hvs Γ1 p1 hr hp hG hL hE
  exact ⟨ha, fun callee => reqOK_jrs incCaps_g ((G_locFree hH u0 _ _).mpr hG) (hj callee)⟩

def bSdSet : Nat := 1 + Htab.bGetFast + (2 + ((1 + Htab.bSetFast + 0) + bSdSC))

/-- **`sdSet`** under the frame invariant (mirrors `sd_set`). -/
theorem sdSet_cost (hSC : SetCodeH σ) (hfs : fs = (e, c) :: rest) {u0 : State σ}
    (hu : KP HJ gwJ Γ0 s0 p0 fs e mg u0) (hG0 : G guestC HJ Γ0 s0) {S a : BitVec 64}
    {xs : List (MlS × ValueHOL 64)} (hxS : xs.lookup (nm "set_for") = some (.val (.word S)))
    (hxa : xs.lookup (nm "authority") = some (.val (.word a)))
    (hxsf : xs.lookup (nm "sf") = none) (hxc : xs.lookup (nm "code") = none)
    (hl : LA u0.locals xs) (hS : Fits Γ0 (.ptr tHTh20) S) (hbuf : BufOK guestC Γ0 p0 a.toNat 20) :
    Inv.CostP σ guestCtx (fun t => t = u0) sdSet bSdSet := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  have g := sgOK0 (sg := (⟨[.any, .any], [], [], false⟩ : Sig)) (gw := gwJ) rfl
  unfold sdSet bSdSet
  refine costP_kpDecCallP hfs htf_kp htf_fp g.1 g.2.1 g.2.2
    (ks := []) (by simp) hu (hargs_any (by simp) rfl hu) (fun _ _ _ _ _ _ h => h) (Or.inl rfl)
    (Tight2.htab_has_cost_fast (σ := σ))
    (fun vs hvs callee => by
      rw [evs_lv2 (la_lookup hl hxS) (la_lookup hl hxa) hvs]
      exact htab_findPre_of_kp hu hS callee) ?_
  intro vs callee hvs v st hst hsh
  have hu1 : KP HJ gwJ Γ0 s0 p0 fs e mg (setVarHOLFinite (nm "sf") v { st with locals := u0.locals }) :=
    kp_locals hH (kp_of_kpd hst) _
  set u1 := setVarHOLFinite (nm "sf") v { st with locals := u0.locals } with hu1d
  have hl1 : LA u1.locals ((nm "sf", v) :: xs) := la_set hl _ _ st
  have hxS1 : ((nm "sf", v) :: xs).lookup (nm "set_for") = some (.val (.word S)) := by
    rw [lk_cons_ne (by decide)]; exact hxS
  have hxa1 : ((nm "sf", v) :: xs).lookup (nm "authority") = some (.val (.word a)) := by
    rw [lk_cons_ne (by decide)]; exact hxa
  have hxc1 : ((nm "sf", v) :: xs).lookup (nm "code") = none := by
    rw [lk_cons_ne (by decide)]; exact hxc
  refine costP_plq_seq (Pl := fun L => LA L ((nm "sf", v) :: xs))
    (Inv.costP_of_cost (cost_ite (cost_call (Bh := 0) (cChargeStateGas (σ := σ)) (fun _ _ _ _ h => by cases h)) cost_skip))
    (plq_ite (plq_ps hl1 (hoareG_kp_csgN hfs hu1)) (plq_skip hu1 hl1)) fun u2 hk2 hl2 => ?_
  refine costP_plq_seq (Pl := fun L => LA L ((nm "sf", v) :: xs))
    (costP_kpCallP (Htab.htab_set_cost_fast (σ := σ)) fun vs' hvs' callee => by
      rw [evs_lv2cw (la_lookup hl2 hxS1) (la_lookup hl2 hxa1) hvs']
      exact htab_newLeafPre_of_kp hk2 hS callee)
    (plq_call hfs hs_kp hs_fp (sgOK0 (gw := [Hooks.gJn]) rfl).1 (sgOK0 (gw := [Hooks.gJn]) rfl).2.1
      (sgOK0 (gw := [Hooks.gJn]) rfl).2.2 hk2 hl2 ?_ (fun _ _ _ _ _ _ h => h))
    fun u3 hk3 hl3 => ?_
  · intro vs' hvs' Γ1 p1 hr hp hG hL hE'
    rw [evs_lv2cw (la_lookup hl2 hxS1) (la_lookup hl2 hxa1) hvs']
    exact ⟨argsOK_set (fits_ext hr.2.2.2.1 hS) (bufOK_runT hG0 hr hbuf), fun _ => trivial⟩
  exact sdSC_cost hfs hk3 hG0 hxa1 hxc1 hl3 hbuf

def bSdAuth : Nat :=
  1 + M6.AuthFastG.bAeG + (2 + (1 + Htab.bGetFast + (max (1 + (1 + Htab.bSetFast + 0)) 0 +
    (1 + M6.AuthFastG.bGpsaG + (1 + M6.GetAcctG.bGcG + (1 + 0 + (1 + Copy.Tiny.tinyCopy 20 +
      (max (1 + Dst.bSC + 0) bSdSet + (1 + Dst.bIN + 0)))))))))

/-- **`sdAuth`** under the frame invariant (mirrors `sd_auth`). -/
theorem sdAuth_cost (hSC : SetCodeH σ) (hfs : fs = (e, c) :: rest) {u0 : State σ}
    (hu : KP HJ gwJ Γ0 s0 p0 fs e mg u0) (hG0 : G guestC HJ Γ0 s0) {W S a : BitVec 64}
    {xs : List (MlS × ValueHOL 64)} (hxW : xs.lookup (nm "written") = some (.val (.word W)))
    (hxS : xs.lookup (nm "set_for") = some (.val (.word S)))
    (hxa : xs.lookup (nm "authority") = some (.val (.word a))) (hfr : AuthFresh xs)
    (hl : LA u0.locals xs) (hW : Fits Γ0 (.ptr tHTh20) W) (hS : Fits Γ0 (.ptr tHTh20) S)
    (hbuf : BufOK guestC Γ0 p0 a.toNat 20) :
    Inv.CostP σ guestCtx (fun t => t = u0) sdAuth bSdAuth := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  have hFC := Hooks.frameCfg_guestHooksR (σ := σ)
  obtain ⟨fEx, fWr, fPre, fPc, fDb, fIn, fSf, fCo⟩ := hfr
  have g0 := sgOK0 (sg := (⟨[.buf 20], [], [], true⟩ : Sig)) (gw := gwJ) rfl
  have g1 := sgOK0 (sg := (⟨[.any, .any], [], [], false⟩ : Sig)) (gw := gwJ) rfl
  have g2 := sgOK0 (sg := (⟨[.any, .any], [], [], true⟩ : Sig)) (gw := gwJ) rfl
  have g3 := sgOK0 (sg := (⟨[.any, .any, .any], [], [], false⟩ : Sig)) (gw := gwJ) rfl
  have g4 := sgOK0 (sg := HtabEntries.setSig tHTh20) (gw := gwJ) rfl
  have gJ2 := sgOKJ (sg := (⟨[.buf 20, .any, .any], [], [Hooks.gJn], true⟩ : Sig)) rfl
  have hbufA : ∀ (u : State σ) Γ1 p1, RunT guestC HJ gwJ Γ0 s0 Γ1 u p0 p1 →
      BufOK guestC Γ1 p1 a.toNat 20 := fun _ Γ1 p1 hr => bufOK_runT hG0 hr hbuf
  unfold sdAuth bSdAuth
  have step : ∀ (n : MlS) (hn : xs.lookup n = none) (v : ValueHOL 64) (st u : State σ),
      KP HJ gwJ Γ0 s0 p0 fs e mg st → LA u.locals xs →
      KP HJ gwJ Γ0 s0 p0 fs e mg (setVarHOLFinite n v { st with locals := u.locals }) ∧
      LA (setVarHOLFinite n v { st with locals := u.locals }).locals xs :=
    fun n hn v st u hst hlu => ⟨kp_locals hH hst _, la_setv hlu hn v st⟩
  -- ex
  refine costP_kpDecCallP hfs ae_kp ae_fp g0.1 g0.2.1 g0.2.2 (ks := []) (by simp) hu
    (hargs_buf1 rfl (fun vs hvs => evs_lv1 (la_lookup hl hxa) hvs) hu (fun Γ1 p1 hr => hbufA _ Γ1 p1 hr))
    (fun _ _ _ _ _ _ h => h) (Or.inl rfl) (M6.AuthFastG.account_exists_cost_G (σ := σ))
    (fun vs hvs callee => by
      obtain ⟨hJ, Γ1, p1, hrun, hch, hE, -⟩ := id hu
      have hp := hrun.2.1
      have hG := hrun.2.2.2.2.2.1
      have ha := (hargs_buf1 (sg := M6.GetAcctG.gaSig) rfl (fun vs hvs => evs_lv1 (la_lookup hl hxa) hvs) hu
        (fun Γ1 p1 hr => hbufA _ Γ1 p1 hr) vs hvs Γ1 p1 hrun hp hG hch hE).1
      exact ⟨Γ1, p1, (G_locFree hH u0 _ _).mpr hG, by rw [ptrsOf_congr rfl]; exact hp, ha,
        reqOK_jrs gaCaps_g' ((G_locFree hH u0 _ _).mpr hG) (jrNZ_congr rfl hJ)⟩) ?_
  intro vs callee hvs v st hst hsh
  obtain ⟨hu1, hl1⟩ := step _ fEx v st u0 (kp_of_kpd hst) hl
  refine costP_plq_seq (Pl := fun L => LA L xs)
    (Inv.costP_of_cost (cost_ite (cost_call (Bh := 0) (cChargeStateGas (σ := σ)) (fun _ _ _ _ h => by cases h)) cost_skip))
    (plq_ite (plq_ps hl1 (hoareG_kp_csgN hfs hu1)) (plq_skip hu1 hl1)) fun u2 hk2 hl2 => ?_
  -- wr
  refine costP_kpDecCallP hfs htf_kp htf_fp g1.1 g1.2.1 g1.2.2 (ks := []) (by simp) hk2
    (hargs_any (by simp) rfl hk2) (fun _ _ _ _ _ _ h => h) (Or.inl rfl)
    (Tight2.htab_has_cost_fast (σ := σ))
    (fun vs2 hvs2 callee2 => by
      rw [evs_lv2 (la_lookup hl2 hxW) (la_lookup hl2 hxa) hvs2]
      exact htab_findPre_of_kp hk2 hW callee2) ?_
  intro vs2 callee2 hvs2 v2 st2 hst2 hsh2
  obtain ⟨hu3, hl3⟩ := step _ fWr v2 st2 u2 (kp_of_kpd hst2) hl2
  refine costP_plq_seq (Pl := fun L => LA L xs)
    (Inv.costP_ite ?_ ((Inv.costP_of_cost cost_skip).pre fun _ _ _ => trivial))
    (plq_ite ?_ (plq_skip hu3 hl3)) fun u4 hk4 hl4 => ?_
  · refine Inv.CostP.pre (P := fun t => t = _) ?_ (fun _ _ h => h.1)
    refine costP_psn_seq (Inv.costP_of_cost (cost_call (Bh := 0) (cChargeGas (σ := σ)) (fun _ _ _ _ h => by cases h)))
      (hoareG_kp_chargeN hfs hu3) fun u5 hk5 hl5 => ?_
    have hl5' : LA u5.locals xs := by rw [hl5]; exact hl3
    exact costP_kpCallP (Htab.htab_set_cost_fast (σ := σ)) fun vs' hvs' callee => by
      rw [evs_lv2cw (la_lookup hl5' hxW) (la_lookup hl5' hxa) hvs']
      exact htab_newLeafPre_of_kp hk5 hW callee
  · refine plq_seq_ps (Pl := fun L => LA L xs) (Pl' := fun L => LA L xs) (hoareG_kp_chargeN hfs hu3) fun u5 hk5 hl5 => ?_
    have hl5' : LA u5.locals xs := by rw [hl5]; exact hl3
    refine plq_call hfs hs_kp hs_fp g4.1 g4.2.1 g4.2.2 hk5 hl5' ?_ (fun _ _ _ _ _ _ h => h)
    intro vs' hvs' Γ1 p1 hr hp hG hL hE'
    rw [evs_lv2cw (la_lookup hl5' hxW) (la_lookup hl5' hxa) hvs']
    exact ⟨argsOK_set (fits_ext hr.2.2.2.1 hW) (hbufA _ Γ1 p1 hr), fun _ => trivial⟩
  -- pre
  refine costP_kpDecCallP hfs gpsa_sum gpsa_fp g0.1 g0.2.1 g0.2.2 (ks := []) (by simp) hk4
    (hargs_buf1 rfl (fun vs hvs => evs_lv1 (la_lookup hl4 hxa) hvs) hk4 (fun Γ1 p1 hr => hbufA _ Γ1 p1 hr))
    (fun _ _ _ _ _ _ h => h) (Or.inl rfl) (M6.AuthFastG.get_pre_state_account_cost_G (σ := σ))
    (fun vs3 hvs3 callee3 => by
      obtain ⟨hJ, Γ1, p1, hrun, hch, hE, -⟩ := id hk4
      have hp := hrun.2.1
      have hG := hrun.2.2.2.2.2.1
      have ha := (hargs_buf1 (sg := M6.GetAcctG.gaSig) rfl (fun vs hvs => evs_lv1 (la_lookup hl4 hxa) hvs) hk4
        (fun Γ1 p1 hr => hbufA _ Γ1 p1 hr) vs3 hvs3 Γ1 p1 hrun hp hG hch hE).1
      exact ⟨Γ1, p1, (G_locFree hH u4 _ _).mpr hG, by rw [ptrsOf_congr rfl]; exact hp, ha,
        reqOK_jrs gaCaps_g' ((G_locFree hH u4 _ _).mpr hG) (jrNZ_congr rfl hJ)⟩) ?_
  intro vs3 callee3 hvs3 v3 st3 hst3 hsh3
  obtain ⟨hu5, hl5⟩ := step _ fPre v3 st3 u4 (kp_of_kpd hst3) hl4
  -- pre_code
  refine costP_kpDecCallP hfs gc_kp gc_fp g2.1 g2.2.1 g2.2.2 (ks := []) (by simp) hu5
    (hargs_any (by simp) rfl hu5) (fun _ _ _ _ _ _ h => h) (Or.inl rfl)
    (M6.GetAcctG.get_code_cost_G (σ := σ))
    (fun vs4 hvs4 callee4 => by
      obtain ⟨hJ, Γ1, p1, hrun, hch, hE, -⟩ := id hu5
      have hp := hrun.2.1
      have hG := hrun.2.2.2.2.2.1
      have ha := (hargs_any (sg := M6.GetAcctG.gcSig) (by simp [M6.GetAcctG.gcSig]) rfl hu5
        vs4 hvs4 Γ1 p1 hrun hp hG hch hE).1
      exact ⟨Γ1, p1, (G_locFree hH _ _ _).mpr hG, by rw [ptrsOf_congr rfl]; exact hp, ha,
        reqOK_jrs gcCaps_g' ((G_locFree hH _ _ _).mpr hG) (jrNZ_congr rfl hJ)⟩) ?_
  intro vs4 callee4 hvs4 v4 st4 hst4 hsh4
  obtain ⟨hu6, hl6⟩ := step _ fPc v4 st4 _ (kp_of_kpd hst4) hl5
  -- delegated_before
  refine costP_kpDecCallT hFC hfs ivd_kp ivd_fp g1.1 g1.2.1 g1.2.2 (ks := []) (by simp) hu6
    (hargs_any (by simp) rfl hu6) (fun _ _ _ _ _ _ h => h) (Or.inl rfl) (cIvd (σ := σ)) ?_
  intro vs5 callee5 hvs5 v5 st5 hst5 hsh5
  obtain ⟨hu7, hl7⟩ := step _ fDb v5 st5 _ (kp_of_kpd hst5) hl6
  -- is_null
  refine costP_kpDecCallP hfs mq_kp mq_fp g3.1 g3.2.1 g3.2.2 (ks := []) (by simp) hu7
    (hargs_any (by simp) rfl hu7) (fun _ _ _ _ _ _ h => h) (Or.inl rfl)
    (Copy.Tiny.memeq_tiny (M := 20) (by decide))
    (fun vs6 hvs6 _ => by
      obtain ⟨v1, v2, rfl⟩ := evs_any2_cw hvs6
      exact ⟨BitVec.ofNat 64 20, rfl, by decide⟩) ?_
  intro vs6 callee6 hvs6 v6 st6 hst6 hsh6
  obtain ⟨hu8, hl8⟩ := step _ fIn v6 st6 _ (kp_of_kpd hst6) hl7
  set u8 := setVarHOLFinite (nm "is_null") v6 { st6 with locals := (setVarHOLFinite (nm "delegated_before") v5
    { st5 with locals := (setVarHOLFinite (nm "pre_code") v4 { st4 with locals := (setVarHOLFinite (nm "pre") v3
      { st3 with locals := u4.locals }).locals }).locals }).locals } with hu8d
  have hscA : ∀ vs', evs u8 [lv (nm "authority"), .var .global (nm "null_address"), cw 0] = some vs' →
      ∀ Γ1 p1, RunT guestC HJ gwJ Γ0 s0 Γ1 u8 p0 p1 → ptrsOf u8 = some p1 → G guestC HJ Γ1 u8 →
      ChainL guestC tEV tCK Γ1 u8 fs → ChainE GP GR Γ1 u8 fs →
      ArgsOK guestC Γ1 p1 (⟨[.buf 20, .any, .any], [], [Hooks.gJn], true⟩ : Sig).params vs' ∧
        ∀ callee, JrNZ (callEntryStateHOLFinite u8 callee) ∧
          ∃ n : BitVec 64, vs'[2]? = some (.val (.word n)) ∧ n.toNat ≤ 2 ^ 32 := by
    intro vs' hvs' Γ1 p1 hr hp hG hL hE'
    obtain ⟨vv, rfl⟩ := evs_lv_any_cw (la_lookup hl8 hxa) hvs'
    refine ⟨?_, fun _ => ⟨jrNZ_congr rfl hu8.1, BitVec.ofNat 64 0, rfl, by decide⟩⟩
    refine ⟨rfl, fun i pt w hpt hw => ?_⟩
    rcases i with _ | _ | _ | i <;> simp at hpt hw <;> subst hpt <;> subst hw
    · exact ⟨a, rfl, hbufA _ Γ1 p1 hr⟩
    · trivial
    · trivial
  refine costP_plq_seq (Pl := fun L => LA L xs)
    (Inv.costP_ite ?_ ?_)
    (plq_ite (plq_call hfs (sc_kp hSC) sc_fp gJ2.1 gJ2.2.1 gJ2.2.2 hu8 hl8 hscA (fun _ _ _ _ _ _ h => h))
      (sd_set hSC hfs hu8 hG0 hxS hxa fSf fCo hl8 hS hbuf)) fun u9 hk9 hl9 => ?_
  · refine (costP_kpCallC hu8 (Dst.sc_cost (σ := σ)) ?_).pre (fun s _ h => h.1)
    intro vs' hvs' Γ1 p1 hr hp hG hL hE'
    obtain ⟨ha, hj⟩ := hscA vs' hvs' Γ1 p1 hr hp hG hL hE'
    exact ⟨ha, fun callee => ⟨reqOK_jrs scCaps_g ((G_locFree hH u8 _ _).mpr hG) (hj callee).1, (hj callee).2⟩⟩
  · exact (sdSet_cost hSC hfs hu8 hG0 hxS hxa fSf fCo hl8 hS hbuf).pre (fun s _ h => h.1)
  exact costP_kpInc hk9 (fun vs hvs => evs_lv1 (la_lookup hl9 hxa) hvs) (fun Γ1 p1 hr => hbufA _ Γ1 p1 hr)

theorem costP_dec_pt {u0 : State σ} {n : MlS} {sh : ShapeHOL} {x : ExpHOL 64} {k : ProgHOL 64} {B : Nat}
    (h : ∀ v, ev u0 x = some v → shapeEqHOL sh (shapeOfHOLExact v) = true →
      Inv.CostP σ guestCtx (fun t => t = setVarHOLFinite n v u0) k B) :
    Inv.CostP σ guestCtx (fun t => t = u0) (.dec n sh x k) B :=
  Inv.costP_dec fun s _ hs v hv hsh => by subst hs; exact h v hv hsh

def bSdAfter : Nat := max bSdAuth 0 + 0

/-- **`if authority != 0 { sdAuth }; i = i + 1`** under the frame invariant (mirrors `sd_after`). -/
theorem sdAfter_cost (hSC : SetCodeH σ) (hfs : fs = (e, c) :: rest) {t : State σ} {a : BitVec 64}
    {W S I : BitVec 64} {xs0 : List (MlS × ValueHOL 64)} {av : BitVec 64}
    (hxW : xs0.lookup (nm "written") = some (.val (.word W)))
    (hxS : xs0.lookup (nm "set_for") = some (.val (.word S)))
    (hfr : IterFresh xs0)
    (hkd : KPd HJ gwJ Γ0 s0 p0 fs e mg t (fun Γ p => a = 0 ∨ BufOK guestC Γ p a.toNat 20))
    (hlt : LA t.locals ((nm "authority", .val (.word a)) :: (nm "auth", .val (.word av)) ::
      (nm "i", .val (.word I)) :: xs0))
    (hW : Fits Γ0 (.ptr tHTh20) W) (hS : Fits Γ0 (.ptr tHTh20) S) :
    Inv.CostP σ guestCtx (fun u => u = t)
      (.seq (.ite (.cmp .notEqual (lv (nm "authority")) (cw 0)) sdAuth .skip)
        (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))) bSdAfter := by
  obtain ⟨hJ, Γ2, p2, hrun, hch, hE, hΦ, h112, hbr⟩ := hkd
  have hG2 := hrun.2.2.2.2.2.1
  have hu2 : KP HJ gwJ Γ2 t p2 fs e mg t := ⟨hJ, Γ2, p2, runT_refl hG2 hrun.2.1, hch, hE, le_refl _, h112⟩
  have fr : ∀ n, n ∈ iterNames → xs0.lookup n = none := hfr
  let xsA : List (MlS × ValueHOL 64) := (nm "authority", .val (.word a)) :: (nm "auth", .val (.word av)) ::
    (nm "i", .val (.word I)) :: xs0
  have hxaA : xsA.lookup (nm "authority") = some (.val (.word a)) := by simp [xsA, List.lookup]
  have hxWA : xsA.lookup (nm "written") = some (.val (.word W)) := by
    show ((nm "authority", ValueHOL.val (.word a)) :: (nm "auth", ValueHOL.val (.word av)) ::
      (nm "i", ValueHOL.val (.word I)) :: xs0).lookup (nm "written") = _
    rw [lk_cons_ne (by decide), lk_cons_ne (by decide), lk_cons_ne (by decide)]; exact hxW
  have hxSA : xsA.lookup (nm "set_for") = some (.val (.word S)) := by
    show ((nm "authority", ValueHOL.val (.word a)) :: (nm "auth", ValueHOL.val (.word av)) ::
      (nm "i", ValueHOL.val (.word I)) :: xs0).lookup (nm "set_for") = _
    rw [lk_cons_ne (by decide), lk_cons_ne (by decide), lk_cons_ne (by decide)]; exact hxS
  have hfrA : AuthFresh xsA := by
    have h : ∀ n, n ∈ iterNames → n ≠ nm "authority" → n ≠ nm "auth" → n ≠ nm "i" →
        xsA.lookup n = none := fun n hn h1 h2 h3 => by
      show ((nm "authority", ValueHOL.val (.word a)) :: (nm "auth", ValueHOL.val (.word av)) ::
        (nm "i", ValueHOL.val (.word I)) :: xs0).lookup n = none
      rw [lk_cons_ne h1, lk_cons_ne h2, lk_cons_ne h3]; exact fr n hn
    exact ⟨h _ (by decide) (by decide) (by decide) (by decide), h _ (by decide) (by decide) (by decide) (by decide),
      h _ (by decide) (by decide) (by decide) (by decide), h _ (by decide) (by decide) (by decide) (by decide),
      h _ (by decide) (by decide) (by decide) (by decide), h _ (by decide) (by decide) (by decide) (by decide),
      h _ (by decide) (by decide) (by decide) (by decide), h _ (by decide) (by decide) (by decide) (by decide)⟩
  unfold bSdAfter
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_ite ?_ ?_) (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_assign _ _ _))
  · rintro u hu ⟨rfl, w, hw, hne⟩ hg
    have ha : a ≠ 0 := (evc_nz_iff (la_lookup hlt hxaA) hw).1 hne
    have hbuf2 : BufOK guestC Γ2 p2 a.toNat 20 := hbr.resolve_left ha
    exact sdAuth_cost hSC hfs hu2 hG2 hxWA hxSA hxaA hfrA hlt (fits_ext hrun.2.2.2.1 hW)
      (fits_ext hrun.2.2.2.1 hS) hbuf2 u hu rfl hg
  · exact (Inv.costP_of_cost cost_skip).pre (fun _ _ _ => trivial)

def bRaAuth : Nat := 371203819085

def bSdValid : Nat :=
  max (1 + bRaAuth + max ((1 + M6.GetAcctG.bWaG + 0) + (1 + M6.AuthFastG.bVacG + max 0 0)) 0) 0

/-- **`sdValid`** under the frame invariant (mirrors `Sd5.sd_valid`), using G-aware `warm_address`
and `validate_authorization_checks`. -/
theorem sdValid_cost (hRA : RaH σ) (hfs : fs = (e, c) :: rest) {u0 : State σ}
    (hu : KP HJ gwJ Γ0 s0 p0 fs e mg u0) (hG0 : G guestC HJ Γ0 s0) {av : BitVec 64}
    {xs : List (MlS × ValueHOL 64)} (hxA : xs.lookup (nm "auth") = some (.val (.word av)))
    (hfr : ValidFresh xs)
    (hl : LA u0.locals ((nm "authority", .val (.word 0)) :: xs))
    (hAuth : ∀ Γ1 p1, RunT guestC HJ gwJ Γ0 s0 Γ1 u0 p0 p1 →
      ∃ x ∈ Γ1, x.ty = tAUTH ∧ x.lo ≤ av.toNat ∧ av.toNat + 120 ≤ x.hi) :
    Inv.CostP σ guestCtx (fun t => t = u0) sdValid bSdValid := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  have hFC := Hooks.frameCfg_guestHooksR (σ := σ)
  obtain ⟨fRec, fOk, fAu⟩ := hfr
  have hxA' : ((nm "authority", ValueHOL.val (.word (0 : BitVec 64))) :: xs).lookup (nm "auth") =
      some (.val (.word av)) := by rw [lk_cons_ne (by decide)]; exact hxA
  unfold sdValid bSdValid
  refine Inv.costP_ite ?_ ((Inv.costP_of_cost cost_skip).pre fun _ _ _ => trivial)
  refine Inv.CostP.pre (P := fun t => t = u0) ?_ (fun _ _ h => h.1)
  have g0 := sgOK0 (sg := (⟨[.any], [], [], true⟩ : Sig)) (gw := gwJ) rfl
  refine costP_kpDecCallT hFC hfs (ra_kp hRA) ra_fp g0.1 g0.2.1 g0.2.2
    (ks := []) (by simp) hu ?_ (fun _ _ _ _ _ _ h => h) (Or.inl rfl)
    (stf (f := nm "recover_authority") (B := bRaAuth) (by decide_cbv)) ?_
  · intro vs hvs Γ1 p1 hr hp hG hL hE'
    rw [evs_lv1 (la_lookup hl hxA') hvs]
    exact ⟨argsOK_any (by simp) rfl, fun callee => ⟨av, rfl, hAuth Γ1 p1 hr⟩⟩
  · intro vs callee hvs v st hst hsh
    obtain ⟨r, rfl⟩ := val_of_shapeEq_one' hsh
    have hst' := hst
    obtain ⟨hJ, Γ2, p2, hrun, hch, hE, hΦ, h112, Γ1', hQ, hp2⟩ := hst
    have hG2 := hrun.2.2.2.2.2.1
    have hbr : r = 0 ∨ BufOK guestC Γ2 p2 r.toNat 20 := by
      obtain ⟨w, hw, h0⟩ := hQ (.val (.word r)) rfl
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
      subst hw
      rcases h0 with h | h
      · exact Or.inl h
      · exact Or.inr (h p2 hp2)
    have hu2 : KP HJ gwJ Γ2 st p2 fs e mg st :=
      ⟨hJ, Γ2, p2, runT_refl hG2 hrun.2.1, hch, hE, le_refl _, h112⟩
    set s2 := setVarHOLFinite (nm "rec") (.val (.word r)) { st with locals := u0.locals } with hs2
    have hu2s : KP HJ gwJ Γ2 st p2 fs e mg s2 := kp_locals hH hu2 s2.locals
    have hl2 : LA s2.locals ((nm "rec", .val (.word r)) :: (nm "authority", .val (.word 0)) :: xs) :=
      la_set hl _ _ st
    have hxr : s2.locals.lookup (nm "rec") = some (.val (.word r)) := lk_set_self _ _ _
    have hAu0 : s2.locals.lookup (nm "authority") = some (.val (.word 0)) :=
      la_lookup hl2 (by rw [lk_cons_ne (by decide)]; simp [List.lookup])
    refine Inv.costP_ite ?_ ((Inv.costP_of_cost cost_skip).pre fun _ _ _ => trivial)
    rintro u hu_ctx ⟨rfl, w, hw, hne⟩ hg
    have hr0 : r ≠ 0 := (evc_nz_iff hxr hw).1 hne
    have hbr' : BufOK guestC Γ2 p2 r.toNat 20 := hbr.resolve_left hr0
    let xs3 : List (MlS × ValueHOL 64) := (nm "rec", .val (.word r)) :: xs
    let PlV : Locs → Prop := fun L => LA L xs3 ∧
      (L.lookup (nm "authority") = some (.val (.word 0)) ∨
        L.lookup (nm "authority") = some (.val (.word r)))
    have hxs3a : xs3.lookup (nm "authority") = none := by
      show ((nm "rec", ValueHOL.val (.word r)) :: xs).lookup (nm "authority") = none
      rw [lk_cons_ne (by decide)]; exact fAu
    have hxs3A : xs3.lookup (nm "auth") = some (.val (.word av)) := by
      show ((nm "rec", ValueHOL.val (.word r)) :: xs).lookup (nm "auth") = _
      rw [lk_cons_ne (by decide)]; exact hxA
    have hlV : LA s2.locals xs3 := by
      intro x w' hx
      by_cases hxr' : x = nm "rec"
      · subst hxr'
        have hw' : w' = .val (.word r) := by simpa [xs3, List.lookup] using hx.symm
        rw [hw']; exact hxr
      · have hxa : x ≠ nm "authority" := by
          rintro rfl; rw [hxs3a] at hx; cases hx
        rw [lk_cons_ne hxr'] at hx
        exact hl2 x w' (by rw [lk_cons_ne hxr', lk_cons_ne hxa]; exact hx)
    have hPlV : PlV s2.locals := ⟨hlV, Or.inl hAu0⟩
    have g1 := sgOK0 (sg := (⟨[.buf 20], [], [], true⟩ : Sig)) (gw := gwJ) rfl
    have hbody : Inv.CostP σ guestCtx (fun t => t = s2)
        (.seq (callD (nm "warm_address") [lv (nm "rec")])
          (.decCall (nm "ok") .one (nm "validate_authorization_checks") [lv (nm "auth"), lv (nm "rec")]
            (.ite (.cmp .notEqual (lv (nm "ok")) (cw 0))
              (.assign .local (nm "authority") (lv (nm "rec"))) .skip)))
        ((1 + M6.GetAcctG.bWaG + 0) + (1 + M6.AuthFastG.bVacG + max 0 0)) := by
      refine costP_plq_seq (Pl := PlV) ?_
        (plq_call hfs wa_kp wa_fp g1.1 g1.2.1 g1.2.2 hu2s hPlV
          (hargs_buf1 rfl (fun vs hvs => evs_lv1 hxr hvs) hu2s (fun Γ1 p1 hr => bufOK_runT hG2 hr hbr'))
          (fun _ _ _ _ _ _ h => h)) fun u7 hk7 hl7 => ?_
      · refine costP_kpCallC hu2s (M6.GetAcctG.warm_address_cost_G (σ := σ)) ?_
        intro vs' hvs' Γ1 p1 hr hp hG hL hE'
        have ha := (hargs_buf1 (sg := M6.GetAcctG.gaSig) rfl (fun vs hvs => evs_lv1 hxr hvs) hu2s
          (fun Γ1 p1 hr => bufOK_runT hG2 hr hbr') vs' hvs' Γ1 p1 hr hp hG hL hE').1
        exact ⟨ha, fun callee => reqOK_jrs gaCaps_g' ((G_locFree hH s2 _ _).mpr hG) (jrNZ_congr rfl hu2s.1)⟩
      · have hauth7 : u7.locals.lookup (nm "auth") = some (.val (.word av)) := la_lookup hl7.1 hxs3A
        have hrec7 : u7.locals.lookup (nm "rec") = some (.val (.word r)) :=
          la_lookup hl7.1 (by simp [xs3, List.lookup])
        have g2 := sgOK0 (sg := (⟨[.any, .buf 20], [], [], true⟩ : Sig)) (gw := gwJ) rfl
        refine costP_kpDecCallP hfs vac_kp vac_fp g2.1 g2.2.1 g2.2.2 (ks := []) (by simp) hk7
          (hargs_any_buf rfl (fun vs hvs => evs_lv2 hauth7 hrec7 hvs) hk7
            (fun Γ1 p1 hr => bufOK_runT hG2 hr hbr'))
          (fun _ _ _ _ _ _ h => h) (Or.inl rfl)
          (M6.AuthFastG.validate_authorization_checks_cost_G (σ := σ))
          (fun vs' hvs' callee' => by
            obtain ⟨hJ7, Γ1, p1, hrun7, hch7, hE7, -⟩ := id hk7
            have hp7 := hrun7.2.1
            have hG7 := hrun7.2.2.2.2.2.1
            have ha := (hargs_any_buf (sg := M6.AuthFastG.vacSig) rfl (fun vs hvs => evs_lv2 hauth7 hrec7 hvs) hk7
              (fun Γ1 p1 hr => bufOK_runT hG2 hr hbr') vs' hvs' Γ1 p1 hrun7 hp7 hG7 hch7 hE7).1
            exact ⟨Γ1, p1, (G_locFree hH u7 _ _).mpr hG7, by rw [ptrsOf_congr rfl]; exact hp7, ha,
              reqOK_jrs ecoCaps_g' ((G_locFree hH u7 _ _).mpr hG7) (jrNZ_congr rfl hJ7)⟩) ?_
        intro _ _ _ _ _ _ _
        exact Inv.costP_of_cost (cost_ite (cost_assign _ _ _) cost_skip)
    exact hbody s2 hu_ctx rfl hg

def bSdIter : Nat := 1 + 0 + (1 + 0 + (0 + (0 + (max bSdValid 0 + bSdAfter))))

/-- **One loop iteration** under the frame invariant (mirrors `sd_iter`). -/
theorem sdIter_cost (hRA : RaH σ) (hSC : SetCodeH σ) (hfs : fs = (e, c) :: rest) {u0 : State σ}
    (hu : KP HJ gwJ Γ0 s0 p0 fs e mg u0) (hG0 : G guestC HJ Γ0 s0) {W S A I N : BitVec 64}
    {xs0 : List (MlS × ValueHOL 64)} (hxW : xs0.lookup (nm "written") = some (.val (.word W)))
    (hxS : xs0.lookup (nm "set_for") = some (.val (.word S)))
    (hxA : xs0.lookup (nm "auths") = some (.val (.word A))) (hfr : IterFresh xs0)
    (hl : LA u0.locals ((nm "i", .val (.word I)) :: xs0))
    (hW : Fits Γ0 (.ptr tHTh20) W) (hS : Fits Γ0 (.ptr tHTh20) S)
    (hSA : Hooks.SubArr Γ0 A N.toNat tAUTH 120) (hIN : I.toNat < N.toNat) :
    Inv.CostP σ guestCtx (fun t => t = u0) sdIter bSdIter := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  have hFC := Hooks.frameCfg_guestHooksR (σ := σ)
  have fr : ∀ n, n ∈ iterNames → xs0.lookup n = none := hfr
  have hi0 : u0.locals.lookup (nm "i") = some (.val (.word I)) := la_lookup hl (by simp [List.lookup])
  have hA0 : u0.locals.lookup (nm "auths") = some (.val (.word A)) :=
    la_lookup hl (by rw [lk_cons_ne (by decide)]; exact hxA)
  unfold sdIter bSdIter
  refine costP_dec_pt fun v hv _ => ?_
  obtain rfl := ev_auth_addr u0 hi0 hA0 hv
  set av := A + I * BitVec.ofNat 64 120 with hav
  have hu1 := kp_locals hH hu (setVarHOLFinite (nm "auth") (.val (.word av)) u0).locals
  have hl1 : LA (setVarHOLFinite (nm "auth") (.val (.word av)) u0).locals
      ((nm "auth", .val (.word av)) :: (nm "i", .val (.word I)) :: xs0) := la_set (s := u0) hl _ _
  set u1 := setVarHOLFinite (nm "auth") (.val (.word av)) u0 with hu1d
  refine costP_dec_pt fun v hv _ => ?_
  rw [ev_cw] at hv; obtain rfl := (Option.some.inj hv).symm
  have hu2 := kp_locals hH hu1 (setVarHOLFinite (nm "authority") (.val (.word (BitVec.ofNat 64 0))) u1).locals
  have hl2 : LA (setVarHOLFinite (nm "authority") (.val (.word (BitVec.ofNat 64 0))) u1).locals
      ((nm "authority", .val (.word (BitVec.ofNat 64 0))) :: (nm "auth", .val (.word av)) ::
        (nm "i", .val (.word I)) :: xs0) := la_set (s := u1) hl1 _ _
  set u2 := setVarHOLFinite (nm "authority") (.val (.word (BitVec.ofNat 64 0))) u1 with hu2d
  refine costP_dec_pt fun v hv _ => ?_
  have hu3 := kp_locals hH hu2 (setVarHOLFinite (nm "cid") v u2).locals
  have hl3 := la_set (s := u2) hl2 (nm "cid") v
  set u3 := setVarHOLFinite (nm "cid") v u2 with hu3d
  have g1 := sgOK0 (sg := (⟨[.any], [], [], false⟩ : Sig)) (gw := gwJ) rfl
  refine costP_kpDecCallT hFC hfs uz_kp uz_fp g1.1 g1.2.1 g1.2.2 (ks := []) (by simp) hu3
    (hargs_any (by simp) rfl hu3) (fun _ _ _ _ _ _ h => h) (Or.inl rfl) (cUz (σ := σ)) ?_
  intro vs4 callee4 hvs4 vz st4 hst4 hsh4
  have hu4 := kp_locals hH (kp_of_kpd hst4) (setVarHOLFinite (nm "cz") vz { st4 with locals := u3.locals }).locals
  have hl4 := la_set (s := st4) hl3 (nm "cz") vz
  set u4 := setVarHOLFinite (nm "cz") vz { st4 with locals := u3.locals } with hu4d
  refine costP_kpDecCallT hFC hfs fw_kp fw_fp g1.1 g1.2.1 g1.2.2 (ks := []) (by simp) hu4
    (hargs_any (by simp) rfl hu4) (fun _ _ _ _ _ _ h => h) (Or.inl rfl) (cFw (σ := σ)) ?_
  intro vs5 callee5 hvs5 vf st5 hst5 hsh5
  have hu5 := kp_locals hH (kp_of_kpd hst5) (setVarHOLFinite (nm "cfit") vf { st5 with locals := u4.locals }).locals
  have hl5 := la_set (s := st5) hl4 (nm "cfit") vf
  set u5 := setVarHOLFinite (nm "cfit") vf { st5 with locals := u4.locals } with hu5d
  refine costP_dec_pt fun v hv _ => ?_
  rw [ev_cw] at hv; obtain rfl := (Option.some.inj hv).symm
  have hu6 := kp_locals hH hu5 (setVarHOLFinite (nm "cid_ok") (.val (.word (BitVec.ofNat 64 0))) u5).locals
  have hl6 := la_set (s := u5) hl5 (nm "cid_ok") (.val (.word (BitVec.ofNat 64 0)))
  set u6 := setVarHOLFinite (nm "cid_ok") (.val (.word (BitVec.ofNat 64 0))) u5 with hu6d
  let xs' : List (MlS × ValueHOL 64) := (nm "auth", .val (.word av)) :: (nm "i", .val (.word I)) :: xs0
  let ys0 : List (MlS × ValueHOL 64) := (nm "authority", .val (.word (BitVec.ofNat 64 0))) :: xs'
  have hys0 : ∀ n, n ∈ iterNames → n ≠ nm "authority" → n ≠ nm "auth" → n ≠ nm "i" →
      ys0.lookup n = none := fun n hn h1 h2 h3 => by
    show ((nm "authority", ValueHOL.val (.word (BitVec.ofNat 64 0))) :: (nm "auth", ValueHOL.val (.word av)) ::
      (nm "i", ValueHOL.val (.word I)) :: xs0).lookup n = none
    rw [lk_cons_ne h1, lk_cons_ne h2, lk_cons_ne h3]; exact fr n hn
  have hok := hys0 (nm "cid_ok") (by decide) (by decide) (by decide) (by decide)
  have hfi := hys0 (nm "cfit") (by decide) (by decide) (by decide) (by decide)
  have hcz := hys0 (nm "cz") (by decide) (by decide) (by decide) (by decide)
  have hci := hys0 (nm "cid") (by decide) (by decide) (by decide) (by decide)
  have hl7 : LA u6.locals ys0 :=
    la_drop (la_drop (la_drop (la_drop hl6
      (lk_none_cons (lk_none_cons (lk_none_cons hok (by decide)) (by decide)) (by decide)))
      (lk_none_cons (lk_none_cons hfi (by decide)) (by decide)))
      (lk_none_cons hcz (by decide))) hci
  refine costP_plq_seq (Pl := fun L => LA L ys0) (Inv.costP_of_cost (cost_ite (cost_assign _ _ _) cost_skip))
    (plq_iteG (plq_assign hu6 fun v hv => la_setv hl7 hok v u6) (plq_skipG hu6 hl7))
    fun u8 hk8 hl8 => ?_
  refine costP_plq_seq (Pl := fun L => LA L ys0) (Inv.costP_of_cost (cost_ite (cost_assign _ _ _) cost_skip))
    (plq_iteG (plq_assign hk8 fun v hv => la_setv hl8 hok v u8) (plq_skipG hk8 hl8))
    fun u9 hk9 hl9 => ?_
  have hxA' : xs'.lookup (nm "auth") = some (.val (.word av)) := by simp [xs', List.lookup]
  have hvf : ValidFresh xs' := by
    have h : ∀ n, n ∈ iterNames → n ≠ nm "auth" → n ≠ nm "i" → xs'.lookup n = none :=
      fun n hn h2 h3 => by
        show ((nm "auth", ValueHOL.val (.word av)) :: (nm "i", ValueHOL.val (.word I)) :: xs0).lookup n = none
        rw [lk_cons_ne h2, lk_cons_ne h3]; exact fr n hn
    exact ⟨h _ (by decide) (by decide) (by decide), h _ (by decide) (by decide) (by decide),
      h _ (by decide) (by decide) (by decide)⟩
  have hAuthOK : ∀ Γ1 p1, RunT guestC HJ gwJ Γ0 s0 Γ1 u9 p0 p1 →
      ∃ x ∈ Γ1, x.ty = tAUTH ∧ x.lo ≤ av.toNat ∧ av.toNat + 120 ≤ x.hi :=
    fun Γ1 p1 hr => authArg_of (Hooks.subArr_ext hr.2.2.2.1 hSA) hIN
  have HV : HoareG σ guestCtx (fun t => t = u9)
      (.ite (.cmp .notEqual (lv (nm "cid_ok")) (cw 0)) sdValid .skip) (PLE Γ0 s0 p0 fs e mg xs') :=
    hoareG_ite (hoareG_pre (sd_valid hRA hfs hk9 hG0 hxA' hvf hl9 hAuthOK) fun _ _ h => h.1)
      (hoareG_pre (hoareG_skip fun _ _ h => by
        rw [h]; exact Or.inl ⟨rfl, 0, kpd_of_kp hk9 (fun _ _ => Or.inl rfl), hl9⟩) fun _ _ h => h.1)
  refine Inv.costP_seq (R := fun t => ∃ a : BitVec 64,
      KPd HJ gwJ Γ0 s0 p0 fs e mg t (fun Γ p => a = 0 ∨ BufOK guestC Γ p a.toNat 20) ∧
      LA t.locals ((nm "authority", .val (.word a)) :: xs'))
    (Inv.costP_ite ((sdValid_cost hRA hfs hk9 hG0 hxA' hvf hl9 hAuthOK).pre fun _ _ h => h.1)
      ((Inv.costP_of_cost cost_skip).pre fun _ _ _ => trivial)) ?_ ?_
  · intro s hs hp ht hr
    have H := Frames.hoare_of_hoareG HV s hs hp ht
    rw [hr] at H
    rcases H with ⟨-, h⟩ | ⟨r, h0, -⟩
    · exact h
    · cases h0
  · intro t ht ⟨a, hkd, hlt⟩ hg
    exact sdAfter_cost hSC hfs hxW hxS hfr hkd hlt hW hS t ht rfl hg

end

end InitECandidate.Solver.MemSafe.D0
