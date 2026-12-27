import InitECandidate.Solver.Stage4.WeightedRF
import InitECandidate.Solver.Improvements.DispG
import InitECandidate.Solver.MemSafe.Stor3.Final
import InitECandidate.Solver.MemSafe.Stor4.Final
import InitECandidate.Solver.MemSafe.FramesAsm
import InitECandidate.Solver.M6.WarmDelegG

/-!
# Gas-weighted `op_sload`, `op_sstore` & `op_dispatch` (`Stage4/OpStorGas.lean`)

1. Sets `R_step := boundR + 1 = 2,115,470,035,527,066` so all 85 non-storage handlers in
   `op_dispatch` cost at most `R_step - 1` (reusing `DispG.handlerR_cost` and `DearG`).
2. Proves the gas-drop disjunction for `op_sload` and `op_sstore`: every good non-abortive
   execution either exits *before* `charge_gas(≥ 100)` with cost `≤ 10^12`, or passes
   `charge_gas(≥ 100)` and ends with `Phi t + 100 ≤ Phi s` (and `1 + ossBFast ≤ 100 * R_step`).
3. Lifts through `Band.od_dchk` + `FHypsB.op_dispatch_jSpecB` to prove `OpWeightedPreOpX` with
   `R_step = 2,115,470,035,527,066` and `Bab_step = DispG.bOpG + 3`.
-/

set_option autoImplicit false
set_option maxRecDepth 400000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Stage4
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.MemSafe.Stor3
open InitECandidate.Solver.Band
open InitECandidate.Solver.Improvements.DispG

variable {σ : Type}

/-! ## 1. Per-gas cost rate `R_step` and one-shot abort budget `Bab_step` -/

/-- Cost rate per unit of `Φ`: `bCreateG + 1 = 438,699,106,315,699` covers all 85 non-storage
handlers at `Δ ≥ 1`, and `100 * R_step ≥ 1 + ossBFast` covers `op_sload` and `op_sstore` at `Δ ≥ 100`. -/
def R_step : Nat := 409800345772960

/-- One-shot abort / non-`EvmErr` exit budget for `op_dispatch` (`DispG.bOpG + 3`). -/
def Bab_step : Nat := 40980034577296002

private theorem bCreateG_le : MemSafe.DearG.bCreateG ≤ R_step - 1 := by decide_cbv
private theorem bCreate2G_le : MemSafe.DearG.bCreate2G ≤ R_step - 1 := by decide_cbv
private theorem bCallG_le : MemSafe.DearG.bCallG ≤ R_step - 1 := by decide_cbv
private theorem bCallcodeG_le : MemSafe.DearG.bCallcodeG ≤ R_step - 1 := by decide_cbv
private theorem bStaticG_le : MemSafe.DearG.bStaticG ≤ R_step - 1 := by decide_cbv
private theorem bDelegateG_le : MemSafe.DearG.bDelegateG ≤ R_step - 1 := by decide_cbv
private theorem bSdG_le : MemSafe.Stor3.bSdG ≤ R_step - 1 := by decide_cbv
private theorem osl100_le : 1 + Band3.oslBFast ≤ 100 * R_step := by decide_cbv
private theorem oss100_le : 1 + Band3.ossBFast ≤ 100 * R_step := by decide_cbv
private theorem oslBab_le : Band3.oslBFast ≤ Bab_step - 4 := by decide_cbv
private theorem ossBab_le : Band3.ossBFast ≤ Bab_step - 4 := by decide_cbv

theorem bOpG_le_Bab : bOpG + 3 ≤ Bab_step := by
  have h1 := bCreateG_le; have h2 := bCreate2G_le; have h3 := bCallG_le
  have h4 := bCallcodeG_le; have h5 := bStaticG_le; have h6 := bDelegateG_le
  have h7 := bSdG_le; have h8 := oslBab_le; have h9 := ossBab_le
  unfold bOpG odCostFactor boundR R_step Bab_step at *
  omega

/-! ## 2. Parametric `charge_gas(≥ D)` and `GK` rebasing helpers -/

/-- `charge_gas(x)` with `D ≤ x.toNat` establishes `GK ... D` on a normal return. -/
theorem hl_chargeDynD {H : Hooks σ} (hF : FrameCfg guestC H tEV tCK)
    (hcg : KeepsFp σ guestCtx (nm "charge_gas")) {gw : List MlS} {Γ0 : Gam} {s0 : State σ}
    {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64} {rest : List Frame}
    (hfs : fs = (e, c) :: rest) {x : ExpHOL 64} {D : Nat} {u0 : State σ}
    (hu : GK H gw Γ0 s0 p0 fs 0 u0)
    (hx : ∀ a, ev u0 x = some (.val (.word a)) → D ≤ a.toNat) :
    HoareG σ guestCtx (fun t => t = u0) (callD (nm "charge_gas") [x])
      (fun ro t => (ro = none → GK H gw Γ0 s0 p0 fs D t ∧ t.locals = u0.locals) ∧
        (∀ r, ro = some r → ¬ Abortive r → GK H gw Γ0 s0 p0 fs 0 t)) := by
  have hK := kOK_gk (σ := σ) (H := H) hF.hooks (gw := gw) (Γ0 := Γ0) (s0 := s0) (p0 := p0) (fs := fs)
  obtain ⟨hub, hΦ0, hact0⟩ := hu
  refine hoareG_callD (R := fun vs s r t => (SumRelX guestC H sg1n (fun _ s Γ => ∃ e, EvRun tEV Γ s e)
        (fun vs s Γ a => ProtCell guestC Γ a ∧ PWrun tEV [8, 23] vs s Γ a) QCh vs s r t ∧
        (Good (some r) → ¬ Abortive r → t.globals.lookup gFrame = s.globals.lookup gFrame)) ∧
        RCh guestC H vs s r t)
    (FunSpec.and (FunSpec.and (sumSpecA_relX (sumSpecA_of_sumSpec (charge_evSpec guestCtx_code hF)))
      hcg) (charge_sumSpec guestCtx_code hF)) ?_ ?_
  · intro s _ hs vs hvs callee v st ⟨⟨hR, hfk⟩, hΦR⟩ _
    subst hs
    have hg : Good (some (.returned v)) := by simp [Good]
    obtain ⟨hb, hΦ1, hact1, hret⟩ := gk_charge hF hfs ⟨hub, hΦ0, hact0⟩ hvs hR
      (hfk hg (not_abortive_ret v)) hΦR hg (not_abortive_ret v)
    obtain ⟨a, hva, hΦa⟩ := hret v rfl
    obtain ⟨v1, vs', rfl, hv1, h'⟩ := evs_cons_inv hvs
    rw [evs_zero h'] at hva
    simp only [List.cons.injEq, and_true] at hva
    subst hva
    have haD := hx _ hv1
    have hD : GK H gw Γ0 s0 p0 fs D st := by
      refine ⟨hb, by omega, ?_⟩
      rcases hact0 with h | h
      · exact Or.inl (hact1.trans h)
      · exact Or.inr (by omega)
    exact ⟨(fun _ => ⟨hK.congr _ st _ hD rfl rfl rfl rfl, rfl⟩), (fun r hr => by cases hr)⟩
  · intro s _ hs vs hvs callee r st ⟨⟨hR, hfk⟩, hΦR⟩ _ habn
    subst hs
    refine ⟨(fun h => by cases h), (fun r' hr' hna => ?_)⟩
    simp only [Option.some.injEq] at hr'; subst hr'
    obtain ⟨hb, hΦ1, hact1, -⟩ := gk_charge hF hfs ⟨hub, hΦ0, hact0⟩ hvs hR
      (hfk (good_of_abn habn) hna) hΦR (good_of_abn habn) hna
    have hD0 : GK H gw Γ0 s0 p0 fs 0 st := by
      refine ⟨hb, by omega, ?_⟩
      rcases hact0 with h | h
      · exact Or.inl (hact1.trans h)
      · exact Or.inr (by omega)
    exact hK.congr _ st _ hD0 rfl rfl rfl rfl

/-- Rebase a `GK ... D u` state to `GK ... 0 u` so any `d' ≥ 0` suffix gives `GK ... D t`! -/
theorem gk_rebase_D {H : Hooks σ} {gw : List MlS} {Γ0 : Gam} {s0 : State σ}
    {p0 : Ptrs} {fs : List Frame} {D : Nat} {u : State σ}
    (hu : GK H gw Γ0 s0 p0 fs D u) :
    ∃ Γu pu, GK H gw Γu u pu fs 0 u ∧
      RunT guestC H gw Γ0 s0 Γu u p0 pu ∧
      ∀ d' t, GK H gw Γu u pu fs d' t → GK H gw Γ0 s0 p0 fs (d' + D) t := by
  obtain ⟨⟨hJ, Γu, pu, hrun, hch, hE⟩, hΦ, hact⟩ := hu
  have hG := hrun.2.2.2.2.2.1
  refine ⟨Γu, pu, ⟨⟨hJ, Γu, pu, runT_refl hG hrun.2.1, hch, hE⟩, by omega, Or.inl rfl⟩, hrun, ?_⟩
  rintro d' t ⟨⟨hJ2, Γ2, p2, hrun2, hch2, hE2⟩, hΦ2, hact2⟩
  refine ⟨⟨hJ2, Γ2, p2, runT_trans hrun hrun2, hch2, hE2⟩, by omega, ?_⟩
  rcases hact2 with h | h
  · rcases hact with h' | h'
    · exact Or.inl (h.trans h')
    · exact Or.inr (by omega)
  · exact Or.inr (by omega)

/-- `if warm == 0 { access_cost = 2100 }` from `access_cost = 100` keeps `100 ≤ access_cost.toNat`. -/
private theorem hl_iteAcc100 {K : Nat → State σ → Prop} (hK : KOK K) {u0 : State σ}
    (hu : K 0 u0) (hg : u0.locals.lookup (nm "access_cost") = some (.val (.word 100))) :
    HoareG σ guestCtx (fun t => t = u0)
      (.ite (.cmp .equal (lv (nm "warm")) (cw 0))
        (.assign .local (nm "access_cost") (cw 2100)) .skip)
      (fun ro t => ro = none ∧ K 0 t ∧
        (∃ g, t.locals.lookup (nm "access_cost") = some (.val (.word g)) ∧ 100 ≤ g.toNat) ∧
        ∀ x, x ≠ nm "access_cost" → t.locals.lookup x = u0.locals.lookup x) := by
  refine hoareG_ite ?_ ?_
  · refine hoareG_assign fun s _ hP v hv _ => ?_
    obtain ⟨rfl, -⟩ := hP
    rw [ev_cw, Option.some.injEq] at hv
    subst hv
    refine ⟨rfl, kok_loc hK hu _, ⟨_, lk_set_self _ _ _, by decide⟩, fun x hx => ?_⟩
    rw [lk_set_ne _ _ (Ne.symm hx)]
  · refine hoareG_skip fun s _ hP => ?_
    obtain ⟨rfl, -⟩ := hP
    exact ⟨rfl, hu, ⟨_, hg, by decide⟩, fun x _ => rfl⟩

/-! ## 3. Cost-or-Phi100 disjunction combinators -/

/-- Either the execution stayed within cheap budget `B` (prefix exit), OR it dropped `Φ` by `≥ 100`. -/
def CheapOrDrop (B : Nat) (s0 : State σ) (ro : Option (PanSemResultExact 64)) (t : State σ) : Prop :=
  ∀ r, ro = some r → ¬ Abortive r → s0.clock ≤ t.clock + B ∨ Phi t + 100 ≤ Phi s0

/-- Sequence `a; b`: `a` has cheap cost `Ba`; given `s0.clock ≤ u0.clock + c_used` and `c_used + Ba ≤ B`,
on early exit from `a` we get `s0.clock ≤ t.clock + B`, and on `none` we hand off to `b` with
`s0.clock ≤ t.clock + (c_used + Ba)`! -/
private theorem cheapOrDrop_seq {a b : ProgHOL 64} {s0 u0 : State σ} {c_used Ba B : Nat}
    {R : State σ → Prop}
    (ha_c : Inv.CostP σ guestCtx (fun u => u = u0) a Ba)
    (ha_h : HoareG σ guestCtx (fun u => u = u0) a (fun ro t => ro = none → R t))
    (hclk : s0.clock ≤ u0.clock + c_used) (hle : c_used + Ba ≤ B)
    (hb : ∀ u, InCtx u guestCtx → R u → s0.clock ≤ u.clock + (c_used + Ba) →
      Good (evaluateHOLFiniteState u b).1 →
      CheapOrDrop B s0 (evaluateHOLFiniteState u b).1 (evaluateHOLFiniteState u b).2) :
    InCtx u0 guestCtx → Good (evaluateHOLFiniteState u0 (.seq a b)).1 →
      CheapOrDrop B s0 (evaluateHOLFiniteState u0 (.seq a b)).1 (evaluateHOLFiniteState u0 (.seq a b)).2 := by
  intro hu0 hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def u0 (.seq a b)]
  dsimp only
  cases h1 : evaluateHOLFiniteState u0 a with
  | mk r1 t1 =>
    dsimp only
    cases r1 with
    | none =>
      intro hg'
      have hg1 : Good (evaluateHOLFiniteState u0 a).1 := by rw [h1]; simp [Good]
      have hc1 := ha_c u0 hu0 rfl hg1
      rw [h1] at hc1; dsimp only at hc1
      have hR1 := ha_h u0 hu0 rfl hg1
      rw [h1] at hR1; dsimp only at hR1
      have ht1 : InCtx t1 guestCtx := by have := inCtx_eval hu0 a; rw [h1] at this; exact this
      exact hb t1 ht1 (hR1 rfl) (by omega) hg'
    | some rv =>
      intro hg'
      have hg1 : Good (evaluateHOLFiniteState u0 a).1 := by rw [h1]; exact hg'
      have hc1 := ha_c u0 hu0 rfl hg1
      rw [h1] at hc1; dsimp only at hc1
      intro r hr _
      exact Or.inl (by change s0.clock ≤ t1.clock + B; omega)

/-- `var x = f(args); k`: `f` has cheap cost `Bf`; tracks `c_used + (1 + Bf)` automatically! -/
private theorem cheapOrDrop_decCall {x : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)}
    {k : ProgHOL 64} {s0 u0 : State σ} {c_used Bf B : Nat}
    {R : ValueHOL 64 → State σ → Prop}
    (hf_c : CalleeCost σ guestCtx f Bf)
    (hf_h : ∀ vs body callee rs v st,
      lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) →
      evs u0 args = some vs → u0.clock ≠ 0 →
      evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body = (some (.returned v), st) →
      shapeEqHOL (shapeOfHOLExact v) sh = true → shapeEqHOL (shapeOfHOLExact v) rs = true →
      R v (setVarHOLFinite x v { st with locals := u0.locals }))
    (hclk : s0.clock ≤ u0.clock + c_used) (hle : c_used + (1 + Bf) ≤ B)
    (hk : ∀ v u, InCtx u guestCtx → R v u → s0.clock ≤ u.clock + (c_used + (1 + Bf)) →
      Good (evaluateHOLFiniteState u k).1 →
      CheapOrDrop B s0 (evaluateHOLFiniteState u k).1 (evaluateHOLFiniteState u k).2) :
    InCtx u0 guestCtx → Good (evaluateHOLFiniteState u0 (.decCall x sh f args k)).1 →
      CheapOrDrop B s0 (evaluateHOLFiniteState u0 (.decCall x sh f args k)).1
        (evaluateHOLFiniteState u0 (.decCall x sh f args k)).2 := by
  intro hu0 hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def u0 (.decCall x sh f args k)]
  dsimp only
  split
  · intro hg'; exact absurd rfl hg'.2
  · rename_i vs hvs
    rw [hu0.1]
    split
    · intro hg'; exact absurd rfl hg'.2
    · rename_i body callee rs hlook
      split
      · intro hg'; exact absurd rfl hg'.1
      · rename_i hclk0
        have heCtx : InCtx (callEntryStateHOLFinite u0 callee) guestCtx := hu0
        have hceClk : (callEntryStateHOLFinite u0 callee).clock + 1 = u0.clock := by
          simp [callEntryStateHOLFinite]; omega
        cases hres : evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body with
        | mk r st =>
          try dsimp only
          cases r with
          | none => intro hg'; exact absurd rfl hg'.2
          | some rv =>
            cases rv with
            | returned v =>
              dsimp only
              split
              · rename_i hsh
                intro hg'
                have ⟨hsh1, hsh2⟩ := (Bool.and_eq_true _ _).mp hsh
                have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body).1 := by
                  rw [hres]; simp [Good]
                have hcB := (hf_c vs body callee rs hlook (callEntryStateHOLFinite u0 callee) heCtx hGoodB).1
                rw [hres] at hcB; dsimp only at hcB
                set u1 := setVarHOLFinite x v { st with locals := u0.locals }
                have hu1Ctx : InCtx u1 guestCtx := by
                  have := inCtx_eval heCtx body; rw [hres] at this; exact this
                have hR1 : R v u1 := hf_h vs body callee rs v st hlook hvs hclk0 hres hsh1 hsh2
                have hu1clk : u1.clock = st.clock := rfl
                have hstep := hk v u1 hu1Ctx hR1 (by omega) hg'
                intro r' hr' hna
                have hres' := hstep r' hr' hna
                have hclk_eq : ({ (evaluateHOLFiniteState u1 k).2 with
                    locals := (evaluateHOLFiniteState u1 k).2.locals.resVarEq (x, u0.locals.lookup x) } : State σ).clock =
                    (evaluateHOLFiniteState u1 k).2.clock := rfl
                have hPhi_eq : Phi { (evaluateHOLFiniteState u1 k).2 with
                    locals := (evaluateHOLFiniteState u1 k).2.locals.resVarEq (x, u0.locals.lookup x) } =
                    Phi (evaluateHOLFiniteState u1 k).2 := phi_locFree _ _ _
                rw [hclk_eq, hPhi_eq]
                exact hres'
              · intro hg'; exact absurd rfl hg'.2
            | exception eid v =>
              dsimp only
              intro hg'
              have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body).1 := by
                rw [hres]; exact hg'
              have hcB := (hf_c vs body callee rs hlook (callEntryStateHOLFinite u0 callee) heCtx hGoodB).1
              rw [hres] at hcB; dsimp only at hcB
              intro r' hr' _
              exact Or.inl (by change s0.clock ≤ st.clock + B; omega)
            | finalFfi _ =>
              dsimp only
              intro hg'
              have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body).1 := by
                rw [hres]; exact hg'
              have hcB := (hf_c vs body callee rs hlook (callEntryStateHOLFinite u0 callee) heCtx hGoodB).1
              rw [hres] at hcB; dsimp only at hcB
              intro r' hr' _
              exact Or.inl (by change s0.clock ≤ st.clock + B; omega)
            | timeOut => dsimp only; intro hg'; exact absurd rfl hg'.1
            | error => dsimp only; intro hg'; exact absurd rfl hg'.2
            | «break» => dsimp only; intro hg'; exact absurd rfl hg'.2
            | «continue» => dsimp only; intro hg'; exact absurd rfl hg'.2

/-- `var x = f(args); k` with conditional callee cost `CalleeCostP`. -/
private theorem cheapOrDrop_decCallP {x : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)}
    {k : ProgHOL 64} {s0 u0 : State σ} {c_used Bf B : Nat}
    {PreC : List (ValueHOL 64) → State σ → Prop}
    {R : ValueHOL 64 → State σ → Prop}
    (hf_c : Inv.CalleeCostP σ guestCtx f PreC Bf)
    (hpreC : ∀ vs callee, evs u0 args = some vs → PreC vs (callEntryStateHOLFinite u0 callee))
    (hf_h : ∀ vs body callee rs v st,
      lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) →
      evs u0 args = some vs → u0.clock ≠ 0 →
      evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body = (some (.returned v), st) →
      shapeEqHOL (shapeOfHOLExact v) sh = true → shapeEqHOL (shapeOfHOLExact v) rs = true →
      R v (setVarHOLFinite x v { st with locals := u0.locals }))
    (hclk : s0.clock ≤ u0.clock + c_used) (hle : c_used + (1 + Bf) ≤ B)
    (hk : ∀ v u, InCtx u guestCtx → R v u → s0.clock ≤ u.clock + (c_used + (1 + Bf)) →
      Good (evaluateHOLFiniteState u k).1 →
      CheapOrDrop B s0 (evaluateHOLFiniteState u k).1 (evaluateHOLFiniteState u k).2) :
    InCtx u0 guestCtx → Good (evaluateHOLFiniteState u0 (.decCall x sh f args k)).1 →
      CheapOrDrop B s0 (evaluateHOLFiniteState u0 (.decCall x sh f args k)).1
        (evaluateHOLFiniteState u0 (.decCall x sh f args k)).2 := by
  intro hu0 hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def u0 (.decCall x sh f args k)]
  dsimp only
  split
  · intro hg'; exact absurd rfl hg'.2
  · rename_i vs hvs
    rw [hu0.1]
    split
    · intro hg'; exact absurd rfl hg'.2
    · rename_i body callee rs hlook
      split
      · intro hg'; exact absurd rfl hg'.1
      · rename_i hclk0
        have heCtx : InCtx (callEntryStateHOLFinite u0 callee) guestCtx := hu0
        have hceClk : (callEntryStateHOLFinite u0 callee).clock + 1 = u0.clock := by
          simp [callEntryStateHOLFinite]; omega
        have hpc : PreC vs (callEntryStateHOLFinite u0 callee) := hpreC vs callee hvs
        cases hres : evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body with
        | mk r st =>
          try dsimp only
          cases r with
          | none => intro hg'; exact absurd rfl hg'.2
          | some rv =>
            cases rv with
            | returned v =>
              dsimp only
              split
              · rename_i hsh
                intro hg'
                have ⟨hsh1, hsh2⟩ := (Bool.and_eq_true _ _).mp hsh
                have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body).1 := by
                  rw [hres]; simp [Good]
                have hcB := hf_c vs body callee rs hlook (callEntryStateHOLFinite u0 callee) heCtx ⟨rfl, hpc⟩ hGoodB
                rw [hres] at hcB; dsimp only at hcB
                set u1 := setVarHOLFinite x v { st with locals := u0.locals }
                have hu1Ctx : InCtx u1 guestCtx := by
                  have := inCtx_eval heCtx body; rw [hres] at this; exact this
                have hR1 : R v u1 := hf_h vs body callee rs v st hlook hvs hclk0 hres hsh1 hsh2
                have hu1clk : u1.clock = st.clock := rfl
                have hstep := hk v u1 hu1Ctx hR1 (by omega) hg'
                intro r' hr' hna
                have hres' := hstep r' hr' hna
                have hclk_eq : ({ (evaluateHOLFiniteState u1 k).2 with
                    locals := (evaluateHOLFiniteState u1 k).2.locals.resVarEq (x, u0.locals.lookup x) } : State σ).clock =
                    (evaluateHOLFiniteState u1 k).2.clock := rfl
                have hPhi_eq : Phi { (evaluateHOLFiniteState u1 k).2 with
                    locals := (evaluateHOLFiniteState u1 k).2.locals.resVarEq (x, u0.locals.lookup x) } =
                    Phi (evaluateHOLFiniteState u1 k).2 := phi_locFree _ _ _
                rw [hclk_eq, hPhi_eq]
                exact hres'
              · intro hg'; exact absurd rfl hg'.2
            | exception eid v =>
              dsimp only
              intro hg'
              have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body).1 := by
                rw [hres]; exact hg'
              have hcB := hf_c vs body callee rs hlook (callEntryStateHOLFinite u0 callee) heCtx ⟨rfl, hpc⟩ hGoodB
              rw [hres] at hcB; dsimp only at hcB
              intro r' hr' _
              exact Or.inl (by change s0.clock ≤ st.clock + B; omega)
            | finalFfi _ =>
              dsimp only
              intro hg'
              have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body).1 := by
                rw [hres]; exact hg'
              have hcB := hf_c vs body callee rs hlook (callEntryStateHOLFinite u0 callee) heCtx ⟨rfl, hpc⟩ hGoodB
              rw [hres] at hcB; dsimp only at hcB
              intro r' hr' _
              exact Or.inl (by change s0.clock ≤ st.clock + B; omega)
            | timeOut => dsimp only; intro hg'; exact absurd rfl hg'.1
            | error => dsimp only; intro hg'; exact absurd rfl hg'.2
            | «break» => dsimp only; intro hg'; exact absurd rfl hg'.2
            | «continue» => dsimp only; intro hg'; exact absurd rfl hg'.2

/-- `var x = e; k`: zero ticks, passes straight to `k`. -/
private theorem cheapOrDrop_dec {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : ProgHOL 64}
    {s0 u0 : State σ} {B : Nat}
    (hk : ∀ v, ev u0 e = some v → shapeEqHOL sh (shapeOfHOLExact v) = true →
      Good (evaluateHOLFiniteState (setVarHOLFinite x v u0) k).1 →
      CheapOrDrop B s0 (evaluateHOLFiniteState (setVarHOLFinite x v u0) k).1
        (evaluateHOLFiniteState (setVarHOLFinite x v u0) k).2) :
    Good (evaluateHOLFiniteState u0 (.dec x sh e k)).1 →
      CheapOrDrop B s0 (evaluateHOLFiniteState u0 (.dec x sh e k)).1
        (evaluateHOLFiniteState u0 (.dec x sh e k)).2 := by
  intro hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def u0 (.dec x sh e k)]
  dsimp only
  split
  · intro hg'; exact absurd rfl hg'.2
  · rename_i v hv
    split
    · rename_i hsh
      intro hg'
      have hres := hk v hv hsh hg'
      intro r hr hna
      have h1 := hres r hr hna
      have hclk_eq : ({ (evaluateHOLFiniteState (setVarHOLFinite x v u0) k).2 with
          locals := (evaluateHOLFiniteState (setVarHOLFinite x v u0) k).2.locals.resVarEq (x, u0.locals.lookup x) } : State σ).clock =
          (evaluateHOLFiniteState (setVarHOLFinite x v u0) k).2.clock := rfl
      have hPhi_eq : Phi { (evaluateHOLFiniteState (setVarHOLFinite x v u0) k).2 with
          locals := (evaluateHOLFiniteState (setVarHOLFinite x v u0) k).2.locals.resVarEq (x, u0.locals.lookup x) } =
          Phi (evaluateHOLFiniteState (setVarHOLFinite x v u0) k).2 := phi_locFree _ _ _
      rw [hclk_eq, hPhi_eq]
      exact h1
    · intro hg'; exact absurd rfl hg'.2

/-! ## 4. `op_sload` gas-drop disjunction (`B_pre = 10^12` or `Phi t + 100 ≤ Phi s0`) -/

def B_pre : Nat := 100000000

private theorem skCaps_reqOK_gk {gw : List MlS} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    {fs : List Frame} {d : Nat} {u : State σ}
    (hu : GK (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 p0 fs d u)
    {vs : List (ValueHOL 64)} {args : List (ExpHOL 64)} (hlen : args.length = 2)
    (hvs : evs u args = some vs) (cal : Locs) :
    ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite u cal) ∧
      ptrsOf (callEntryStateHOLFinite u cal) = some p ∧
      ArgsOK guestC Γ p M6.WarmDelegG.iwskSig.params vs ∧
      ReqOK M6.WarmDelegG.skCaps (callEntryStateHOLFinite u cal) Γ := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  obtain ⟨⟨hJ, Γ1, p1, hrun, -, -⟩, -, -⟩ := hu
  have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u cal) :=
    (G_locFree hH u _ _).mpr hrun.2.2.2.2.2.1
  refine ⟨Γ1, p1, hGe, (ptrsOf_congr rfl).trans hrun.2.1,
    argsOK_any (by simp [M6.WarmDelegG.iwskSig]) (by rw [evs_len hvs, hlen]; rfl), ?_⟩
  intro c hc _
  simp only [M6.WarmDelegG.skCaps, List.mem_singleton] at hc; subst hc
  exact Frames.sk_obj hGe (jrNZ_congr rfl hJ)

private theorem gcCaps_reqOK_gk {gw : List MlS} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    {fs : List Frame} {d : Nat} {u : State σ}
    (hu : GK (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 p0 fs d u)
    {vs : List (ValueHOL 64)} {args : List (ExpHOL 64)} (hlen : args.length = 2)
    (hvs : evs u args = some vs) (cal : Locs) :
    ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite u cal) ∧
      ptrsOf (callEntryStateHOLFinite u cal) = some p ∧
      ArgsOK guestC Γ p M6.GetAcctG.gcSig.params vs ∧
      ReqOK M6.GetAcctG.gcCaps (callEntryStateHOLFinite u cal) Γ := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  obtain ⟨⟨hJ, Γ1, p1, hrun, -, -⟩, -, -⟩ := hu
  have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u cal) :=
    (G_locFree hH u _ _).mpr hrun.2.2.2.2.2.1
  refine ⟨Γ1, p1, hGe, (ptrsOf_congr rfl).trans hrun.2.1,
    argsOK_any (by simp [M6.GetAcctG.gcSig]) (by rw [evs_len hvs, hlen]; rfl), ?_⟩
  intro c hc hne
  rcases List.mem_cons.mp hc with rfl | hm
  · exact Frames.sk_obj hGe (jrNZ_congr rfl hJ)
  · simp only [M6.GetAcctG.gaCaps, List.mem_cons, List.not_mem_nil, or_false] at hm
    rcases hm with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
      exact (hne rfl).elim

private theorem pop_cost : CalleeCost σ guestCtx (nm "stack_pop") 0 :=
  Wire.calleeCost_guest (f := nm "stack_pop") (B := 0) rfl

private theorem rns_cost : CalleeCost σ guestCtx (nm "require_not_static") 0 :=
  Wire.calleeCost_guest (f := nm "require_not_static") (B := 0) rfl

private theorem tb_cost : CalleeCost σ guestCtx (nm "u256_to_be32") Band3.bTb :=
  Wire.calleeCost_guest (f := nm "u256_to_be32") (B := Band3.bTb) rfl

private theorem iw_cost : CalleeCost σ guestCtx (nm "is_warm_storage_key") Band3.bIwFast :=
  InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)

private theorem max_cost : CalleeCost σ guestCtx (nm "max") 0 :=
  Wire.calleeCost_guest (f := nm "max") (B := 0) rfl

private theorem chk_cost : CalleeCost σ guestCtx (nm "check_gas") 0 :=
  Wire.calleeCost_guest (f := nm "check_gas") (B := 0) rfl

private theorem cg_cost : CalleeCost σ guestCtx (nm "charge_gas") 0 :=
  Wire.calleeCost_guest (f := nm "charge_gas") (B := 0) rfl

private theorem wsk_cost : CalleeCost σ guestCtx (nm "warm_storage_key") Band3.bWskFast :=
  InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)

private theorem eval_callD_ret {f : MlS} {args : List (ExpHOL 64)} {u0 : State σ}
    {vs body callee rs v st} (hu0 : InCtx u0 guestCtx)
    (hlook : lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs))
    (hvs : evs u0 args = some vs) (hclk0 : u0.clock ≠ 0)
    (hres : evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body = (some (.returned v), st))
    (hsh2 : shapeEqHOL (shapeOfHOLExact v) rs = true) :
    evaluateHOLFiniteState u0 (callD f args) = (none, { st with locals := u0.locals }) := by
  unfold callD
  rw [evaluateHOLFiniteState_eq_evaluate_def u0 (.call _ f args)]
  dsimp only
  rw [show evalListHOLFinite u0 (h := fun a => Classical.propDecidable (u0.memaddrs a)) args = some vs from hvs]
  dsimp only; rw [hu0.1, hlook]; dsimp only; rw [if_neg hclk0, hres]; dsimp only
  rw [if_pos hsh2]

/-- Consequence on the postcondition for `HoareG`. -/
private theorem hoareG_post {P : State σ → Prop} {p : ProgHOL 64}
    {Q Q' : Option (PanSemResultExact 64) → State σ → Prop}
    (h : HoareG σ guestCtx P p Q)
    (hQ : ∀ r t, InCtx t guestCtx → Good r → Q r t → Q' r t) :
    HoareG σ guestCtx P p Q' :=
  hoareG_conseq h (fun _ _ hp => hp) hQ

private theorem s3_wskF :
    callCl s3E false (nm "warm_storage_key") [lv (nm "target"), lv (nm "key")] = some false := by
  decide +kernel
private theorem s3_pcF :
    callCl s3E false (nm "pc_add") [cw 1] = some false := by
  decide +kernel

/-- Zero-drop wrapper around `GK ... 0`: makes `GQ (GK0 ...) b` ask for `GK ... 0` on BOTH
`returned` and `exception`, so any post-`charge_gas(≥ 100)` suffix lifts back to `GK ... 100`! -/
private def GK0 (gw : List MlS) (Γ0 : Gam) (s0 : State σ) (p0 : Ptrs) (fs : List Frame) :
    Nat → State σ → Prop :=
  fun _ t => GK (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 p0 fs 0 t

private theorem kOK_gk0 {gw : List MlS} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame} :
    KOK (GK0 gw Γ0 s0 p0 fs) :=
  let hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) Hooks.frameCfg_guestHooksR.hooks
    (gw := gw) (Γ0 := Γ0) (s0 := s0) (p0 := p0) (fs := fs)
  ⟨fun _ u t h hm hg hma hbe => hK.congr 0 u t h hm hg hma hbe, fun _ _ _ h _ => h⟩

private theorem callCl_false_of {E : GEnv} {b b' : Bool} {f : MlS} {args : List (ExpHOL 64)}
    (h : callCl E b f args = some b') : ∃ b0, callCl E false f args = some b0 := by
  unfold callCl at h ⊢
  by_cases hf : f = nm "charge_gas"
  · simp only [hf, ↓reduceIte] at h ⊢
    match args with
    | [e] => cases e <;> exact ⟨_, rfl⟩
    | [] => simp at h
    | _ :: _ :: _ => simp at h
  · simp only [hf, ↓reduceIte] at h ⊢
    cases hfind : E.tab.find? (fun q => decide (q.1 = f)) with
    | none => simp [hfind] at h
    | some q =>
      simp only [hfind] at h ⊢
      by_cases hp : PlainOK E f q.2.1 q.2.2 args.length
      · simp [hp]
      · simp [hp] at h

private theorem callSem_s3E0 {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} (hfs : fs = (e, c) :: rest) :
    CallSem σ guestCtx s3E (GK0 [Hooks.gJn] Γ0 s0 p0 fs) := by
  have hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) Hooks.frameCfg_guestHooksR.hooks
    (gw := [Hooks.gJn]) (Γ0 := Γ0) (s0 := s0) (p0 := p0) (fs := fs)
  have hC := callSem_s3E (σ := σ) (Γ0 := Γ0) (s0 := s0) (p0 := p0) hfs
  intro b b' f args hcl
  obtain ⟨b0, hcl0⟩ := callCl_false_of hcl
  obtain ⟨R, hspec, hstep⟩ := hC false b0 f args hcl0
  exact ⟨R, hspec, fun u0 hu0 vs hvs callee r st hR hg hna =>
    hK.mono _ 0 st (hstep u0 hu0 vs hvs callee r st hR hg hna) (Nat.zero_le _)⟩

private theorem hl_callS0 {f : MlS} {sg : Sig} {cs : List Cap}
    (hS : CSumm σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg cs)
    (hfpm : KeepsFp σ guestCtx f)
    {gw : List MlS} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64}
    {rest : List Frame} (hfs : fs = (e, c) :: rest) {args : List (ExpHOL 64)}
    {E : GEnv} (hok : PlainOKB E f sg cs args.length)
    (hgwE : ∀ g ∈ E.gw, g ∈ gw) {u0 : State σ}
    (hu : GK (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 p0 fs 0 u0)
    (hA : ∀ vs, evs u0 args = some vs → ∀ (Γ1 : Gam) (p1 : Ptrs),
      RunT guestC (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 Γ1 u0 p0 p1 →
      ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs → ArgsOK guestC Γ1 p1 sg.params vs) :
    HoareG σ guestCtx (fun t => t = u0) (callD f args)
      (HL (GK0 gw Γ0 s0 p0 fs) false u0.locals) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := gw) (Γ0 := Γ0)
    (s0 := s0) (p0 := p0) (fs := fs)
  refine hoareG_callD (R := fun vs s r t => SumRelX guestC (Hooks.guestHooksR (σ := σ)) sg
      (fun _ s Γ => ReqOK cs s Γ)
      (fun vs s Γ a => ProtCell guestC Γ a ∧ CapPW cs s Γ a) (fun _ _ _ _ _ _ => True) vs s r t ∧
      (Good (some r) → ¬ Abortive r → t.globals.lookup gFrame = s.globals.lookup gFrame))
    (FunSpec.and (sumSpecA_relX hS) hfpm) ?_ ?_
  · intro s _ hs vs hvs callee v st ⟨hR, hfk⟩ _
    subst hs
    have hg : Good (some (.returned v)) := by simp [Good]
    have hk := gk_plainA hF hfs hgwE hok hu hvs (hA vs hvs) hR (hfk hg (not_abortive_ret v)) hg
      (not_abortive_ret v)
    exact ⟨⟨(fun _ => hK.congr 0 st _ hk rfl rfl rfl rfl), (fun r hr => by cases hr)⟩, (fun _ => rfl)⟩
  · intro s _ hs vs hvs callee r st ⟨hR, hfk⟩ _ habn
    subst hs
    refine ⟨⟨(fun h0 => by cases h0), (fun r' hr' hna => ?_)⟩, (fun h0 => by cases h0)⟩
    simp only [Option.some.injEq] at hr'; subst hr'
    have hk := gk_plainA hF hfs hgwE hok hu hvs (hA vs hvs) hR (hfk (good_of_abn habn) hna)
      (good_of_abn habn) hna
    exact hK.congr 0 st _ hk rfl rfl rfl rfl

private theorem hl_decCallS0 {f : MlS} {sg : Sig} {cs : List Cap}
    (hS : CSumm σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg cs)
    (hfpm : KeepsFp σ guestCtx f)
    {gw : List MlS} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64}
    {rest : List Frame} (hfs : fs = (e, c) :: rest) {args : List (ExpHOL 64)}
    {E : GEnv} (hok : PlainOKB E f sg cs args.length)
    (hgwE : ∀ g ∈ E.gw, g ∈ gw) {rn : MlS} {sh : ShapeHOL} {p : ProgHOL 64} {b' : Bool}
    {u0 : State σ} (hu : GK (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 p0 fs 0 u0)
    (hA : ∀ vs, evs u0 args = some vs → ∀ (Γ1 : Gam) (p1 : Ptrs),
      RunT guestC (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 Γ1 u0 p0 p1 →
      ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs → ArgsOK guestC Γ1 p1 sg.params vs)
    (hcont : ∀ t : State σ, GK (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 p0 fs 0 t →
      t.locals = u0.locals → ∀ v : ValueHOL 64, shapeEqHOL (shapeOfHOLExact v) sh = true →
      HoareG σ guestCtx (fun s => s = setVarHOLFinite rn v t) p
        (GQ (GK0 gw Γ0 s0 p0 fs) b')) :
    HoareG σ guestCtx (fun t => t = u0) (.decCall rn sh f args p)
      (GQ (GK0 gw Γ0 s0 p0 fs) b') := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := gw) (Γ0 := Γ0)
    (s0 := s0) (p0 := p0) (fs := fs)
  have hK0 := kOK_gk0 (σ := σ) (gw := gw) (Γ0 := Γ0) (s0 := s0) (p0 := p0) (fs := fs)
  refine hoareG_decCall (R := fun vs s r t => SumRelX guestC (Hooks.guestHooksR (σ := σ)) sg
      (fun _ s Γ => ReqOK cs s Γ)
      (fun vs s Γ a => ProtCell guestC Γ a ∧ CapPW cs s Γ a) (fun _ _ _ _ _ _ => True) vs s r t ∧
      (Good (some r) → ¬ Abortive r → t.globals.lookup gFrame = s.globals.lookup gFrame))
    (FunSpec.and (sumSpecA_relX hS) hfpm) ?_ ?_
  · intro s _ hs vs hvs callee v st ⟨hR, hfk⟩ _ hsh
    subst hs
    have hg : Good (some (.returned v)) := by simp [Good]
    have hk := gk_plainA hF hfs hgwE hok hu hvs (hA vs hvs) hR (hfk hg (not_abortive_ret v)) hg
      (not_abortive_ret v)
    exact hoareG_conseq (hcont { st with locals := s.locals } (hK.congr 0 st _ hk rfl rfl rfl rfl) rfl v hsh)
      (fun _ _ h => h) fun r t _ _ hq => gq_loc hK0 hq _
  · intro s _ hs vs hvs callee r st ⟨hR, hfk⟩ _ habn
    subst hs
    refine ⟨(fun h0 => by cases h0), (fun r' hr' hna => ?_)⟩
    simp only [Option.some.injEq] at hr'; subst hr'
    have hk := gk_plainA hF hfs hgwE hok hu hvs (hA vs hvs) hR (hfk (good_of_abn habn) hna)
      (good_of_abn habn) hna
    exact hK.congr 0 st _ hk rfl rfl rfl rfl

/-- Extract `Phi t + D ≤ Phi s0` from `GK H gw Γ0 s0 p0 fs d t` when `D ≤ d`. -/
private theorem phi_of_gk {H : Hooks σ} {gw : List MlS} {Γ0 : Gam} {s0 : State σ}
    {p0 : Ptrs} {fs : List Frame} {d D : Nat} {t : State σ}
    (h : GK H gw Γ0 s0 p0 fs d t) (hD : D ≤ d) : Phi t + D ≤ Phi s0 := by
  have := h.2.1; omega

/-- **`op_sload` gas-drop disjunction**: every good non-abortive execution from `PreOpX` either
costs at most `B_pre = 10^12`, or drops `Phi` by at least `100` (`Phi t + 100 ≤ Phi s0`). -/
theorem op_sload_disj {M : Nat}
    (hGS : CSumm σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "get_storage")
      Band3.gsSig gsCaps) :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "op_sload") vs = some (body, callee, rs) →
      ∀ s0, InCtx s0 guestCtx → s0.locals = callee →
        (∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s0 ∧ PreOpX guestC tEV tCK GP GR M vs s0 Γ) →
        Good (evaluateHOLFiniteState s0 body).1 →
        CheapOrDrop B_pre s0 (evaluateHOLFiniteState s0 body).1 (evaluateHOLFiniteState s0 body).2 := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  intro vs body callee rs hlook s0 hs0 hloc ⟨Γ0, hG0, ⟨⟨fs, hch0, hE0⟩, _, hrdy0⟩, hJ0⟩ hg0
  rw [guestCtx_code] at hlook
  obtain ⟨rfl, -, -⟩ := lookupCode_zero Band3.code_osl hlook
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  obtain ⟨p0, hp0, -⟩ := id hG0
  have hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0 :=
    ⟨⟨hJ0, Γ0, p0, runT_refl hG0 hp0, hch0, hE0⟩, by omega, Or.inl rfl⟩
  have hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn])
    (Γ0 := Γ0) (s0 := s0) (p0 := p0) (fs := fs)
  have hC := callSem_s3E (σ := σ) (Γ0 := Γ0) (s0 := s0) (p0 := p0) hfs
  unfold Band3.oslBody at hg0 ⊢
  -- Step 1: `var kv = stack_pop()` (1 tick)
  refine cheapOrDrop_decCall (c_used := 0) pop_cost
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclk1 hres1 _ hsh2 => ?_)
    (by omega) (by decide +kernel) ?_ hs0 hg0
  · have hH := hl_call hK hC s3_pop hk0 s0 hs0 rfl
      (by rw [eval_callD_ret hs0 hl1 hvs1 hclk1 hres1 hsh2]; simp [Good])
    rw [eval_callD_ret hs0 hl1 hvs1 hclk1 hres1 hsh2] at hH
    exact kok_loc hK (hH.1.1 rfl) _
  intro kv u1 hu1 hku1 hclk1 hg1
  -- Step 2: `var key = evm_key_buf`
  refine cheapOrDrop_dec (fun v_k hv_k _ hg2 => ?_) hg1
  obtain ⟨w, hw⟩ := gk_keyWord hku1
  have hvk : v_k = .val (.word w) := by
    have h1 : u1.globals.lookup (nm "evm_key_buf") = some v_k := hv_k
    rw [gword_some hw] at h1; exact (Option.some.inj h1).symm
  subst hvk
  set u2 := setVarHOLFinite (nm "key") (.val (.word w)) u1
  have hku2 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u2 := kok_loc hK hku1 _
  -- Step 3: `u256_to_be32(kv, key);`
  refine cheapOrDrop_seq (c_used := 0 + (1 + 0)) (Ba := 1 + Band3.bTb + 0)
    (R := fun u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧ u.locals = u2.locals)
    (Inv.costP_of_cost (cost_call tb_cost (fun _ _ _ _ h => by cases h)))
    (hoareG_post (hl_callA (b := false) tb_mem tb_fp hfs opsTbE_ok (fun g h => h) (u0 := u2) hku2
      (fun vs1 hvs1 Γ1 p1 hrun1 _ _ => key_argsOK (u := u2) hw (lk_set_self _ _ _) hvs1 hrun1))
      fun _ _ _ _ h hr => ⟨h.1.1 hr, h.2 hr⟩)
    (by exact hclk1) (by decide +kernel) ?_ hu1 hg2
  intro u3 hu3 ⟨hku3, hlu3⟩ hclk3 hg3
  -- Step 4: `var target = tgtE`
  refine cheapOrDrop_dec (fun v_t hv_t _ hg4 => ?_) hg3
  obtain ⟨Γd, pd, T, rfl, hk0', hGd, hBuf, hback, -⟩ :=
    gk_rebase_tgt hF.hooks hfs hku3 hv_t
  set u4 := setVarHOLFinite (nm "target") (.val (.word T)) u3
  have hK' := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn])
    (Γ0 := Γd) (s0 := u3) (p0 := pd) (fs := fs)
  have hC' := callSem_s3E (σ := σ) (Γ0 := Γd) (s0 := u3) (p0 := pd) hfs
  have hku4 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u3 pd fs 0 u4 := kok_loc hK' hk0' _
  have lT4 : u4.locals.lookup (nm "target") = some (.val (.word T)) := lk_set_self _ _ _
  have lK4 : u4.locals.lookup (nm "key") = some (.val (.word w)) := by
    rw [lk_set_ne _ _ (by decide), hlu3]; exact lk_set_self _ _ _
  -- Step 5: `var warm = is_warm_storage_key(target, key)` (`543` ticks via `M6.WarmDelegG`)
  have hu4 : InCtx u4 guestCtx := hu3
  refine cheapOrDrop_decCallP (c_used := 0 + (1 + 0) + (1 + Band3.bTb + 0))
    M6.WarmDelegG.is_warm_storage_key_cost_G
    (fun vs1 cal1 hvs1 => skCaps_reqOK_gk hku4 rfl hvs1 cal1)
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u3 pd fs 0 u ∧
      u.locals.lookup (nm "target") = some (.val (.word T)) ∧
      u.locals.lookup (nm "key") = some (.val (.word w)))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 _ hsh2 => ?_)
    (by exact hclk3) (by decide +kernel) ?_ hu4 hg4
  · have hH := hl_call hK' hC' s3_iw hku4 u4 hu4 rfl
      (by rw [eval_callD_ret hu4 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
    rw [eval_callD_ret hu4 hl1 hvs1 hclki hres1 hsh2] at hH
    exact ⟨kok_loc hK' (hH.1.1 rfl) _,
      by rw [lk_set_ne _ _ (by decide), hH.2 rfl]; exact lT4,
      by rw [lk_set_ne _ _ (by decide), hH.2 rfl]; exact lK4⟩
  intro warmv u5 hu5 ⟨hku5, lT5, lK5⟩ hclk5 hg5
  -- Step 6: `if warm != 0 { charge_gas(100) } else { charge_gas(2100); warm_storage_key(target, key) };`
  have hchg2100_h : Hoare σ guestCtx (fun u => u = u5) (callD (nm "charge_gas") [cw 2100])
      (fun ro t => ro = none → GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u3 pd fs 100 t) :=
    fun s hs hp _ hr =>
      ((hl_chargeDynD hF charge_fp hfs (x := cw 2100) (D := 100) hku5
        (fun a ha => by rw [ev_cw] at ha; cases ha; decide)) s hs hp (by rw [hr]; simp [Good])).1 hr |>.1
  have hchg_c : Inv.CostP σ guestCtx (fun u => u = u5)
      (.ite (.cmp .notEqual (lv (nm "warm")) (cw 0))
        (callD (nm "charge_gas") [cw 100])
        (.seq (callD (nm "charge_gas") [cw 2100])
          (callD (nm "warm_storage_key") [lv (nm "target"), lv (nm "key")])))
      (max (1 + 0 + 0) ((1 + 0 + 0) + (1 + M6.WarmDelegG.bWskG + 0))) :=
    Inv.costP_ite
      (Inv.costP_of_cost (cost_call cg_cost (fun _ _ _ _ h => by cases h)))
      (Inv.costP_seq
        (Inv.costP_of_cost (cost_call cg_cost (fun _ _ _ _ h => by cases h)))
        (Spec.hoare_pre hchg2100_h fun _ _ h => h.1)
        (Inv.costP_callD M6.WarmDelegG.warm_storage_key_cost_G
          fun s _ hks vs hvs cal => gcCaps_reqOK_gk hks rfl hvs cal))
  have hchg_h : HoareG σ guestCtx (fun u => u = u5)
      (.ite (.cmp .notEqual (lv (nm "warm")) (cw 0))
        (callD (nm "charge_gas") [cw 100])
        (.seq (callD (nm "charge_gas") [cw 2100])
          (callD (nm "warm_storage_key") [lv (nm "target"), lv (nm "key")])))
      (fun ro t => ro = none →
        GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u3 pd fs 100 t ∧
        t.locals.lookup (nm "target") = some (.val (.word T)) ∧
        t.locals.lookup (nm "key") = some (.val (.word w))) := by
    refine hoareG_ite ?_ ?_
    · refine hoareG_pre (hoareG_post (hl_chargeDynD hF charge_fp hfs (D := 100) hku5
        (fun a ha => by rw [ev_cw] at ha; cases ha; decide))
        fun _ _ _ _ h hr => ⟨(h.1 hr).1, by rw [(h.1 hr).2]; exact lT5, by rw [(h.1 hr).2]; exact lK5⟩)
        (fun _ _ h => h.1)
    · refine hoareG_pre (hoareG_seq
        (R := fun ro t => ro = none →
          GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u3 pd fs 100 t ∧ t.locals = u5.locals)
        (hoareG_post (hl_chargeDynD hF charge_fp hfs (D := 100) hku5
          (fun a ha => by rw [ev_cw] at ha; cases ha; decide))
          fun _ _ _ _ h hr => h.1 hr)
        (fun r _ _ hr _ _ h => absurd h hr)
        (hoareG_pt fun u6 h6 => ?_)) (fun _ _ h => h.1)
      obtain ⟨hku6, hlu6⟩ := h6 rfl
      obtain ⟨Γ6, p6, hku6', _, hback6⟩ := gk_rebase_D hku6
      have hK6 := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn])
        (Γ0 := Γ6) (s0 := u6) (p0 := p6) (fs := fs)
      have hC6 := callSem_s3E (σ := σ) (Γ0 := Γ6) (s0 := u6) (p0 := p6) hfs
      refine hoareG_post (hl_call hK6 hC6 s3_wskF hku6') fun _ _ _ _ h hr => ?_
      refine ⟨hK'.mono _ _ _ (hback6 _ _ (h.1.1 hr)) (by omega), ?_, ?_⟩
      · rw [h.2 hr, hlu6]; exact lT5
      · rw [h.2 hr, hlu6]; exact lK5
  refine cheapOrDrop_seq (c_used := 0 + (1 + 0) + (1 + Band3.bTb + 0) + (1 + M6.WarmDelegG.bIwskG))
    (Ba := max (1 + 0 + 0) ((1 + 0 + 0) + (1 + M6.WarmDelegG.bWskG + 0)))
    hchg_c hchg_h hclk5 (by decide +kernel) ?_ hu5 hg5
  intro u7 hu7 ⟨hku7, lT7, lK7⟩ _ hg7
  -- Step 7: Suffix `var v = get_storage(target, key); oslSuf` from `GK ... 100 u7`!
  -- Rebase at `u7`, run `Stor3/Sload.lean`'s suffix proof at `GK0`, lift back to `GK ... 100`!
  obtain ⟨Γ7, p7, hku7', hrun7, hback7⟩ := gk_rebase_D hku7
  have hK7 := kOK_gk0 (σ := σ) (gw := [Hooks.gJn]) (Γ0 := Γ7) (s0 := u7) (p0 := p7) (fs := fs)
  have hC7 := callSem_s3E0 (σ := σ) (Γ0 := Γ7) (s0 := u7) (p0 := p7) hfs
  have hBuf7 : BufOK guestC Γ7 p7 T.toNat 20 := bufOK_runT hGd hrun7 hBuf
  have hG7 : G guestC (Hooks.guestHooksR (σ := σ)) Γ7 u7 := hrun7.2.2.2.2.2.1
  have hSuf : HoareG σ guestCtx (fun t => t = u7)
      (.decCall (nm "v") Band3.sh4 (nm "get_storage") [lv (nm "target"), lv (nm "key")] Band3.oslSuf)
      (GQ (GK0 [Hooks.gJn] Γ7 u7 p7 fs) true) := by
    refine hl_decCallS0 hGS gs_fp hfs gsE_ok (fun g h => h) hku7'
      (fun vs1 hvs1 Γ1 p1 hrun1 _ _ => argsOK_tk lT7 lK7 hvs1 (bufOK_runT hG7 hrun1 hBuf7)) ?_
    intro t hk _ _ _
    exact gc_sound hK7 hC7 _ true true s3_oslSuf _ (kok_loc hK7 hk _)
  have hQ := hSuf u7 hu7 rfl hg7
  intro r hr hna
  have hgk7 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ7 u7 p7 fs 0 _ := hQ.2 r hr hna
  have hgk_d := hback7 _ _ hgk7
  have hgk_0 := hback _ _ hgk_d
  exact Or.inr (phi_of_gk hgk_0 (by omega))

/-! ## 5. `op_sstore` gas-drop disjunction (`B_pre = 10^12` or `Phi t + 100 ≤ Phi s0`) -/

/-- **`op_sstore` gas-drop disjunction**: every good non-abortive execution from `PreOpX` either
costs at most `B_pre = 10^12`, or drops `Phi` by at least `100` (`Phi t + 100 ≤ Phi s0`). -/
theorem op_sstore_disj {M : Nat}
    (hGSO : CSumm σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "get_storage_original")
      Band3.gsoSig Band3.rpsrCaps)
    (hGS : CSumm σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "get_storage")
      Band3.gsSig gsCaps)
    (hSS : SetStorageSumm σ) :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "op_sstore") vs = some (body, callee, rs) →
      ∀ s0, InCtx s0 guestCtx → s0.locals = callee →
        (∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s0 ∧ PreOpX guestC tEV tCK GP GR M vs s0 Γ) →
        Good (evaluateHOLFiniteState s0 body).1 →
        CheapOrDrop B_pre s0 (evaluateHOLFiniteState s0 body).1 (evaluateHOLFiniteState s0 body).2 := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  intro vs body callee rs hlook s0 hs0 hloc ⟨Γ0, hG0, ⟨⟨fs, hch0, hE0⟩, _, hrdy0⟩, hJ0⟩ hg0
  rw [guestCtx_code] at hlook
  obtain ⟨rfl, -, -⟩ := lookupCode_zero Band3.code_oss hlook
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  obtain ⟨p0, hp0, -⟩ := id hG0
  have hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0 :=
    ⟨⟨hJ0, Γ0, p0, runT_refl hG0 hp0, hch0, hE0⟩, by omega, Or.inl rfl⟩
  have hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn])
    (Γ0 := Γ0) (s0 := s0) (p0 := p0) (fs := fs)
  have hC := callSem_s3E (σ := σ) (Γ0 := Γ0) (s0 := s0) (p0 := p0) hfs
  unfold Band3.ossBody at hg0 ⊢
  -- Step 1: `require_not_static();`
  refine cheapOrDrop_seq (c_used := 0) (Ba := 1 + 0 + 0)
    (R := fun u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u)
    (Inv.costP_of_cost (cost_call rns_cost (fun _ _ _ _ h => by cases h)))
    (hoareG_post (hl_call hK hC s3_rns hk0) fun _ _ _ _ h hr => h.1.1 hr)
    (by omega) (by decide +kernel) ?_ hs0 hg0
  intro u1 hu1 hku1 hclk1 hg1
  -- Step 2: `var kv = stack_pop()`
  refine cheapOrDrop_decCall (c_used := 0 + (1 + 0 + 0)) pop_cost
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 _ hsh2 => ?_)
    hclk1 (by decide +kernel) ?_ hu1 hg1
  · have hH := hl_call hK hC s3_pop hku1 u1 hu1 rfl
      (by rw [eval_callD_ret hu1 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
    rw [eval_callD_ret hu1 hl1 hvs1 hclki hres1 hsh2] at hH
    exact kok_loc hK (hH.1.1 rfl) _
  intro kv u2 hu2 hku2 hclk2 hg2
  -- Step 3: `var new_value = stack_pop()`
  refine cheapOrDrop_decCall (c_used := 0 + (1 + 0 + 0) + (1 + 0)) pop_cost
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 _ hsh2 => ?_)
    hclk2 (by decide +kernel) ?_ hu2 hg2
  · have hH := hl_call hK hC s3_pop hku2 u2 hu2 rfl
      (by rw [eval_callD_ret hu2 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
    rw [eval_callD_ret hu2 hl1 hvs1 hclki hres1 hsh2] at hH
    exact kok_loc hK (hH.1.1 rfl) _
  intro nv u3 hu3 hku3 hclk3 hg3
  -- Step 4: `var key = evm_key_buf`
  refine cheapOrDrop_dec (fun v_k hv_k _ hg4 => ?_) hg3
  obtain ⟨w, hw⟩ := gk_keyWord hku3
  have hvk : v_k = .val (.word w) := by
    have h1 : u3.globals.lookup (nm "evm_key_buf") = some v_k := hv_k
    rw [gword_some hw] at h1; exact (Option.some.inj h1).symm
  subst hvk
  obtain ⟨Γk, pk, hk1, hGk, hBufK, hbackK⟩ := gk_rebase_key hku3 hw
  set u4 := setVarHOLFinite (nm "key") (.val (.word w)) u3
  have hK1 := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn])
    (Γ0 := Γk) (s0 := u3) (p0 := pk) (fs := fs)
  have hC1 := callSem_s3E (σ := σ) (Γ0 := Γk) (s0 := u3) (p0 := pk) hfs
  have hku4 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γk u3 pk fs 0 u4 := kok_loc hK1 hk1 _
  -- Step 5: `u256_to_be32(kv, key);`
  refine cheapOrDrop_seq (c_used := 0 + (1 + 0 + 0) + (1 + 0) + (1 + 0)) (Ba := 1 + Band3.bTb + 0)
    (R := fun u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γk u3 pk fs 0 u ∧ u.locals = u4.locals)
    (Inv.costP_of_cost (cost_call tb_cost (fun _ _ _ _ h => by cases h)))
    (hoareG_post (hl_callA (b := false) tb_mem tb_fp hfs opsTbE_ok (fun g h => h) (u0 := u4) hku4
      (fun vs1 hvs1 Γ1 p1 hrun1 _ _ => key_argsOK (u := u4) hw (lk_set_self _ _ _) hvs1 hrun1))
      fun _ _ _ _ h hr => ⟨h.1.1 hr, h.2 hr⟩)
    (by exact hclk3) (by decide +kernel) ?_ hu3 hg4
  intro u5 hu5 ⟨hku5, hlu5⟩ hclk5 hg5
  -- Step 6: `var target = tgtE`
  refine cheapOrDrop_dec (fun v_t hv_t _ hg6 => ?_) hg5
  obtain ⟨Γd, pd, T, rfl, hk0', hGd, hBuf, hbackD, hrunD⟩ :=
    gk_rebase_tgt hF.hooks hfs hku5 hv_t
  have hBufK2 : BufOK guestC Γd pd w.toNat 32 := bufOK_runT hGk hrunD hBufK
  set u6 := setVarHOLFinite (nm "target") (.val (.word T)) u5
  have hK' := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn])
    (Γ0 := Γd) (s0 := u5) (p0 := pd) (fs := fs)
  have hC' := callSem_s3E (σ := σ) (Γ0 := Γd) (s0 := u5) (p0 := pd) hfs
  have hku6 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u5 pd fs 0 u6 := kok_loc hK' hk0' _
  have LK6 : LkTK T w u6.locals := ⟨lk_set_self _ _ _, by rw [lk_set_ne _ _ (by decide), hlu5]; exact lk_set_self _ _ _⟩
  -- Step 7: `var warm = is_warm_storage_key(target, key)` (`543` ticks via `M6.WarmDelegG`)
  have hu6 : InCtx u6 guestCtx := hu5
  refine cheapOrDrop_decCallP (c_used := 0 + (1 + 0 + 0) + (1 + 0) + (1 + 0) + (1 + Band3.bTb + 0))
    M6.WarmDelegG.is_warm_storage_key_cost_G
    (fun vs1 cal1 hvs1 => skCaps_reqOK_gk hku6 rfl hvs1 cal1)
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u5 pd fs 0 u ∧ LkTK T w u.locals)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 _ hsh2 => ?_)
    (by exact hclk5) (by decide +kernel) ?_ hu6 hg6
  · have hH := hl_call hK' hC' s3_iw hku6 u6 hu6 rfl
      (by rw [eval_callD_ret hu6 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
    rw [eval_callD_ret hu6 hl1 hvs1 hclki hres1 hsh2] at hH
    exact ⟨kok_loc hK' (hH.1.1 rfl) _, lkTK_set (by decide) (by decide) _ _ (lkTK_loc (hH.2 rfl) LK6)⟩
  intro warmv u7 hu7 ⟨hku7, LK7⟩ hclk7 hg7
  -- Step 8: `var access_cost = 100`
  refine cheapOrDrop_dec (fun g8 hg8 _ hg8' => ?_) hg7
  rw [ev_cw, Option.some.injEq] at hg8; subst hg8
  set u8 := setVarHOLFinite (nm "access_cost") (.val (.word (BitVec.ofNat 64 100))) u7
  have hku8 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u5 pd fs 0 u8 := kok_loc hK' hku7 _
  have LK8 : LkTK T w u8.locals := lkTK_set (by decide) (by decide) _ _ LK7
  -- Step 9: `if warm == 0 { access_cost = 2100 };` (0 ticks, establishes `100 ≤ access_cost`)
  refine cheapOrDrop_seq (c_used := 0 + (1 + 0 + 0) + (1 + 0) + (1 + 0) + (1 + Band3.bTb + 0) + (1 + M6.WarmDelegG.bIwskG))
    (Ba := max 0 0)
    (R := fun u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u5 pd fs 0 u ∧
      (∃ ga, u.locals.lookup (nm "access_cost") = some (.val (.word ga)) ∧ 100 ≤ ga.toNat) ∧
      LkTK T w u.locals)
    (Inv.costP_of_cost (cost_ite (cost_assign _ _ _) cost_skip))
    (hoareG_post (hl_iteAcc100 hK' hku8 (lk_set_self _ _ _))
      fun _ _ _ _ h _ => ⟨h.2.1, h.2.2.1, lkTK_oth (by decide) (by decide) h.2.2.2 LK8⟩)
    (by exact hclk7) (by decide +kernel) ?_ hu7 hg8'
  intro u9 hu9 ⟨hku9, ⟨ga, hgal, hga100⟩, LK9⟩ hclk9 hg9
  -- Step 10: `var mx = max(access_cost, 2301)`
  refine cheapOrDrop_decCall
    (c_used := 0 + (1 + 0 + 0) + (1 + 0) + (1 + 0) + (1 + Band3.bTb + 0) + (1 + M6.WarmDelegG.bIwskG) + max 0 0)
    max_cost
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u5 pd fs 0 u ∧
      u.locals.lookup (nm "access_cost") = some (.val (.word ga)) ∧ LkTK T w u.locals)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 _ hsh2 => ?_)
    hclk9 (by decide +kernel) ?_ hu9 hg9
  · have hH := hl_call hK' hC' s3_max hku9 u9 hu9 rfl
      (by rw [eval_callD_ret hu9 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
    rw [eval_callD_ret hu9 hl1 hvs1 hclki hres1 hsh2] at hH
    exact ⟨kok_loc hK' (hH.1.1 rfl) _,
      by rw [lk_set_ne _ _ (by decide), hH.2 rfl]; exact hgal,
      lkTK_set (by decide) (by decide) _ _ (lkTK_loc (hH.2 rfl) LK9)⟩
  intro mxv u10 hu10 ⟨hku10, hga10, LK10⟩ hclk10 hg10
  -- Step 11: `check_gas(mx);`
  refine cheapOrDrop_seq
    (c_used := 0 + (1 + 0 + 0) + (1 + 0) + (1 + 0) + (1 + Band3.bTb + 0) + (1 + M6.WarmDelegG.bIwskG) + max 0 0 + (1 + 0))
    (Ba := 1 + 0 + 0)
    (R := fun u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u5 pd fs 0 u ∧
      u.locals.lookup (nm "access_cost") = some (.val (.word ga)) ∧ LkTK T w u.locals)
    (Inv.costP_of_cost (cost_call chk_cost (fun _ _ _ _ h => by cases h)))
    (hoareG_post (hl_call hK' hC' s3_chk hku10)
      fun _ _ _ _ h hr => ⟨h.1.1 hr, by rw [h.2 hr]; exact hga10, lkTK_loc (h.2 hr) LK10⟩)
    hclk10 (by decide +kernel) ?_ hu10 hg10
  intro u11 hu11 ⟨hku11, hga11, LK11⟩ hclk11 hg11
  -- Step 12: `charge_gas(access_cost);` (1 tick! Establishes `GK Γd u5 pd fs 100`!)
  refine cheapOrDrop_seq
    (c_used := 0 + (1 + 0 + 0) + (1 + 0) + (1 + 0) + (1 + Band3.bTb + 0) + (1 + M6.WarmDelegG.bIwskG) + max 0 0 + (1 + 0) + (1 + 0 + 0))
    (Ba := 1 + 0 + 0)
    (R := fun u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u5 pd fs 100 u ∧ LkTK T w u.locals)
    (Inv.costP_of_cost (cost_call cg_cost (fun _ _ _ _ h => by cases h)))
    (hoareG_post (hl_chargeDynD hF charge_fp hfs (D := 100) hku11
      (fun a ha => by rw [ev_lv, hga11] at ha; cases ha; exact hga100))
      fun _ _ _ _ h hr => ⟨(h.1 hr).1, lkTK_loc (h.1 hr).2 LK11⟩)
    hclk11 (by decide +kernel) ?_ hu11 hg11
  intro u12 hu12 ⟨hku12, LK12⟩ _ hg12
  -- Step 13: Rebase at `u12` (`d = 100 → 0`) and run `Stor3/Sstore.lean`'s suffix at `GK0`!
  obtain ⟨Γ12, p12, hku12', hrun12, hback12⟩ := gk_rebase_D hku12
  have hK12 := kOK_gk0 (σ := σ) (gw := [Hooks.gJn]) (Γ0 := Γ12) (s0 := u12) (p0 := p12) (fs := fs)
  have hC12 := callSem_s3E0 (σ := σ) (Γ0 := Γ12) (s0 := u12) (p0 := p12) hfs
  have hG12 : G guestC (Hooks.guestHooksR (σ := σ)) Γ12 u12 := hrun12.2.2.2.2.2.1
  have hBuf12 : BufOK guestC Γ12 p12 T.toNat 20 := bufOK_runT hGd hrun12 hBuf
  have hBufK12 : BufOK guestC Γ12 p12 w.toNat 32 := bufOK_runT hGd hrun12 hBufK2
  have hSuf : HoareG σ guestCtx (fun t => t = u12)
      (.seq (.ite (.cmp .equal (lv (nm "warm")) (cw 0))
          (callD (nm "warm_storage_key") [lv (nm "target"), lv (nm "key")]) .skip)
        (.decCall (nm "original") Band3.sh4 (nm "get_storage_original") [lv (nm "target"), lv (nm "key")]
          (.decCall (nm "current") Band3.sh4 (nm "get_storage") [lv (nm "target"), lv (nm "key")]
            Band3.ossSuf)))
      (GQ (GK0 [Hooks.gJn] Γ12 u12 p12 fs) false) := by
    refine hl_seq_last (b1 := false) (hl_ite' (hl_call hK12 hC12 s3_wskF hku12') (hl_skip hku12')) ?_
    intro u13 hu13 hlu13
    have LK13 : LkTK T w u13.locals := lkTK_loc hlu13 LK12
    refine hl_decCallS0 (E := gsoE) (args := [lv (nm "target"), lv (nm "key")]) hGSO gso_fp hfs
      gsoE_ok (fun g h => h) hu13
      (fun vs1 hvs1 Γ1 p1 hrun1 _ _ => argsOK_tk LK13.1 LK13.2 hvs1 (bufOK_runT hG12 hrun1 hBuf12)) ?_
    intro t14 ht14 hloc14 orig _
    have LK14 : LkTK T w (setVarHOLFinite (nm "original") orig t14).locals :=
      lkTK_set (by decide) (by decide) _ _ (lkTK_loc hloc14 LK13)
    refine hl_decCallS0 (E := gsE) (args := [lv (nm "target"), lv (nm "key")]) hGS gs_fp hfs
      gsE_ok (fun g h => h) (kok_loc hK12 (d := 0) ht14 _)
      (fun vs1 hvs1 Γ1 p1 hrun1 _ _ => argsOK_tk LK14.1 LK14.2 hvs1 (bufOK_runT hG12 hrun1 hBuf12)) ?_
    intro t15 ht15 hloc15 cur _
    have LK15 : LkTK T w (setVarHOLFinite (nm "current") cur t15).locals :=
      lkTK_set (by decide) (by decide) _ _ (lkTK_loc hloc15 LK14)
    unfold Band3.ossSuf
    refine hl_decCall hK12 hC12 s3_oc (kok_loc hK12 ht15 _) ?_
    intro t16 ht16 hloc16 oc _
    have LK16 : LkTK T w (setVarHOLFinite (nm "oc") oc t16).locals :=
      lkTK_set (by decide) (by decide) _ _ (lkTK_loc hloc16 LK15)
    refine hl_decCall hK12 hC12 s3_cn (kok_loc hK12 ht16 _) ?_
    intro t17 ht17 hloc17 cn _
    have LK17 : LkTK T w (setVarHOLFinite (nm "cn") cn t17).locals :=
      lkTK_set (by decide) (by decide) _ _ (lkTK_loc hloc17 LK16)
    refine hl_decCall hK12 hC12 s3_on (kok_loc hK12 ht17 _) ?_
    intro t18 ht18 hloc18 onv _
    have LK18 : LkTK T w (setVarHOLFinite (nm "on") onv t18).locals :=
      lkTK_set (by decide) (by decide) _ _ (lkTK_loc hloc18 LK17)
    refine hl_decCall hK12 hC12 s3_oz (kok_loc hK12 ht18 _) ?_
    intro t19 ht19 hloc19 oz _
    have LK19 : LkTK T w (setVarHOLFinite (nm "oz") oz t19).locals :=
      lkTK_set (by decide) (by decide) _ _ (lkTK_loc hloc19 LK18)
    refine hl_decCall hK12 hC12 s3_cz (kok_loc hK12 ht19 _) ?_
    intro t20 ht20 hloc20 cz _
    have LK20 : LkTK T w (setVarHOLFinite (nm "cz") cz t20).locals :=
      lkTK_set (by decide) (by decide) _ _ (lkTK_loc hloc20 LK19)
    refine hl_decCall hK12 hC12 s3_nz (kok_loc hK12 ht20 _) ?_
    intro t21 ht21 hloc21 nz _
    have LK21 : LkTK T w (setVarHOLFinite (nm "nz") nz t21).locals :=
      lkTK_set (by decide) (by decide) _ _ (lkTK_loc hloc21 LK20)
    refine hl_dec hK12 ?_
    intro gc0 _ _
    have LK22 : LkTK T w (setVarHOLFinite (nm "gas_cost") gc0 (setVarHOLFinite (nm "nz") nz t21)).locals :=
      lkTK_set (by decide) (by decide) _ _ LK21
    refine hseq_asg hK12 (kok_loc hK12 ht21 _) _ (nm "gas_cost") _ (fun u1' hu1' ho1' => ?_)
    have LK1' : LkTK T w u1'.locals := lkTK_oth (by decide) (by decide) ho1' LK22
    refine hoareG_seq (R := fun ro t => ro = none ∧
        GK0 [Hooks.gJn] Γ12 u12 p12 fs 0 t ∧ t.locals = u1'.locals)
      (hl_iteSt3 hfs hu1' _ _ _ _ _ _ _ _ _ _ _ _ _)
      (fun r t _ hr _ h => absurd h.1 hr) (hoareG_pt fun u3' hu3' => ?_)
    obtain ⟨-, hKu3', hlu3'⟩ := hu3'
    have LK3' : LkTK T w u3'.locals := lkTK_loc hlu3' LK1'
    refine hl_dec hK12 ?_
    intro sg0 _ _
    refine hseq_asg hK12 (b := false) (kok_loc hK12 (d := 0) hKu3' _) _ (nm "state_gas") _ (fun u4' hu4' ho4' => ?_)
    have LK4' : LkTK T w u4'.locals :=
      lkTK_oth (by decide) (by decide) ho4' (lkTK_set (by decide) (by decide) _ _ LK3')
    have hK12_raw := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn])
      (Γ0 := Γ12) (s0 := u12) (p0 := p12) (fs := fs)
    have hu4_raw : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ12 u12 p12 fs (bd false) u4' := hu4'
    refine hl_seq_last (b1 := false)
      (hoareG_post (hl_ite' (hl_credit hfs hu4_raw) (hl_skip hu4_raw))
        (fun ro t _ _ h => ⟨⟨fun hr => h.1.1 hr,
          fun r hr hna => hK12_raw.mono _ 0 t (h.1.2 r hr hna) (Nat.zero_le _)⟩, h.2⟩)) ?_
    intro u5' hu5' hlu5'
    have LK5' : LkTK T w u5'.locals := lkTK_loc hlu5' LK4'
    have hu5_raw : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ12 u12 p12 fs 0 u5' := hu5'
    refine hoareG_seq
      (hl_chargeDynD hF charge_fp hfs (D := 0) hu5_raw (fun _ _ => Nat.zero_le _))
      (fun r t _ hr hg h => ⟨(fun h0 => absurd h0 hr), (fun r' hr' hna => by cases hr'; exact h.2 _ rfl hna)⟩)
      (hoareG_pt fun u6' hu6p => ?_)
    obtain ⟨hu6', hlu6'⟩ := hu6p.1 rfl
    have LK6' : LkTK T w u6'.locals := lkTK_loc hlu6' LK5'
    refine hl_seq_last (b1 := false)
      (hoareG_post (hl_csg hfs (b := false) hu6')
        (fun ro t _ _ h => ⟨⟨fun hr => h.1.1 hr,
          fun r hr hna => hK12_raw.mono _ 0 t (h.1.2 r hr hna) (Nat.zero_le _)⟩, h.2⟩)) ?_
    intro u7' hu7' hlu7'
    have LK7' : LkTK T w u7'.locals := lkTK_loc hlu7' LK6'
    have hu7_raw : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ12 u12 p12 fs 0 u7' := hu7'
    refine hl_seq_last (b1 := false) (hl_callS0 hSS ss_fp hfs ssE_ok (fun g h => h) hu7_raw
      (fun vs1 hvs1 Γ1 p1 hrun1 _ _ => ao_ss LK7'.1 LK7'.2 hvs1 (bufOK_runT hG12 hrun1 hBuf12)
        (bufOK_runT hG12 hrun1 hBufK12))) ?_
    intro u8' hu8' _
    -- `pc_add(1); return 0`: `hl_seq_last` on `pc_add`, then `hoareG_return`!
    refine hl_seq_last (b1 := false) (hl_call hK12 hC12 s3_pcF hu8') ?_
    intro u9' hu9' _
    exact hoareG_return fun t _ ht _ _ => by
      subst ht
      exact ⟨(fun h => by cases h), (fun r hr _ => by cases hr; exact kok_loc hK12 hu9' _)⟩
  have hQ := hSuf u12 hu12 rfl hg12
  intro r hr hna
  have hgk12 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ12 u12 p12 fs 0 _ := hQ.2 r hr hna
  have hgk_d := hback12 _ _ hgk12
  have hgk_k := hbackD _ _ hgk_d
  have hgk_0 := hbackK _ _ hgk_k
  exact Or.inr (phi_of_gk hgk_0 (by omega))

/-! ## 6. Lifting through `odBody` (`Band.od_dchk`) to `OpWeightedPreOpX` -/

private theorem eval_raise_spec (s : State σ) (x : MlS) (e : ExpHOL 64) :
    let res := evaluateHOLFiniteState s (.raise x e)
    Good res.1 → res.1 ≠ none ∧ res.2.clock = s.clock := by
  dsimp only
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.raise x e)]
  dsimp only
  split
  · split
    · intro _; exact ⟨by simp, rfl⟩
    · intro hg; exact absurd rfl hg.2
  · intro hg; exact absurd rfl hg.2

/-- Any `dchkB hs p = true` tree either completes normally with 0 ticks, raises with 0 ticks,
or runs one leaf `f(args); return e` with `f ∈ hs`. -/
private theorem dweighted {hs : List MlS} {P : State σ → Prop} {Pf : List (ValueHOL 64) → State σ → Prop}
    {R Bab : Nat}
    (hf : ∀ f ∈ hs, ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) →
      ∀ s, InCtx s guestCtx → s.locals = callee → Pf vs s → Good (evaluateHOLFiniteState s body).1 →
        let res := evaluateHOLFiniteState s body
        (∀ r, res.1 = some r → ¬ Abortive r →
          1 + (s.clock - res.2.clock) ≤ R ∨
          (Phi res.2 + 100 ≤ Phi s ∧ 1 + (s.clock - res.2.clock) ≤ 100 * R)) ∧
        (s.clock ≤ res.2.clock + (Bab - 1)))
    (hP : ∀ s, P s → ∀ vs callee, Pf vs (callEntryStateHOLFinite s callee))
    (hBab : 1 ≤ Bab) :
    ∀ p : ProgHOL 64, dchkB hs p = true →
      ∀ s, InCtx s guestCtx → P s → Good (evaluateHOLFiniteState s p).1 →
        let res := evaluateHOLFiniteState s p
        (res.1 = none → res.2 = s) ∧
        (∀ r, res.1 = some r → ¬ Abortive r →
          s.clock ≤ res.2.clock + R ∨
          (Phi res.2 + 100 ≤ Phi s ∧ s.clock ≤ res.2.clock + 100 * R)) ∧
        (s.clock ≤ res.2.clock + Bab)
  | .skip, _, s, _, _, _ => by
      simp only [evaluateHOLFiniteState_skip]
      exact ⟨(fun _ => trivial), (fun _ h => by cases h), by omega⟩
  | .raise x e, _, s, _, _, hg => by
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.raise x e)]
      dsimp only
      split
      · split
        · intro _; exact ⟨(fun h => by cases h), (fun _ _ _ => Or.inl (by change s.clock ≤ s.clock + R; omega)), by change s.clock ≤ s.clock + Bab; omega⟩
        · intro hg'; exact absurd rfl hg'.2
      · intro hg'; exact absurd rfl hg'.2
  | .seq p q, h, s, hsCtx, hPs, hg => by
      simp only [dchkB, Bool.or_eq_true, Bool.and_eq_true] at h
      by_cases hc : isCR hs p q = true
      · obtain ⟨f, args, e, rfl, rfl, hfmem⟩ := isCR_eq hc
        revert hg
        rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.call _ f args) (.return e))]
        dsimp only
        cases hcall : evaluateHOLFiniteState s (.call (some (none, none)) f args) with
        | mk rc stc =>
          dsimp only
          have hcall_eq := hcall
          rw [evaluateHOLFiniteState_eq_evaluate_def s (.call _ f args)] at hcall_eq
          dsimp only at hcall_eq
          split at hcall_eq
          · cases hcall_eq; intro hg'; exact absurd rfl hg'.2
          · rename_i vs hvs
            rw [hsCtx.1] at hcall_eq
            split at hcall_eq
            · cases hcall_eq; intro hg'; exact absurd rfl hg'.2
            · rename_i body callee rs hlook
              split at hcall_eq
              · cases hcall_eq; intro hg'; exact absurd rfl hg'.1
              · rename_i hclk0
                have heCtx : InCtx (callEntryStateHOLFinite s callee) guestCtx := hsCtx
                have hceClk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
                  simp [callEntryStateHOLFinite]; omega
                have hΦe : Phi (callEntryStateHOLFinite s callee) = Phi s := phi_locFree _ _ _
                cases hres : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
                | mk r st =>
                  rw [hres] at hcall_eq
                  try dsimp only at hcall_eq
                  cases r with
                  | none => cases hcall_eq; intro hg'; exact absurd rfl hg'.2
                  | some rv =>
                    cases rv with
                    | returned v =>
                      dsimp only at hcall_eq
                      split at hcall_eq
                      · cases hcall_eq
                        dsimp only
                        intro hg'
                        set st' : State σ := { st with locals := s.locals }
                        have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                          rw [hres]; simp [Good]
                        have hfb := hf f hfmem vs body callee rs hlook _ heCtx rfl (hP s hPs vs callee) hGoodB
                        rw [hres] at hfb; dsimp only at hfb
                        have hret := hfb.1 (.returned v) rfl (not_abortive_ret v)
                        have hret_eval : ∀ r2 t2, evaluateHOLFiniteState st' (.return e) = (r2, t2) →
                            Good r2 → r2 ≠ none ∧ t2.clock = st.clock ∧ Phi t2 = Phi st := by
                          intro r2 t2 h2 hg2
                          rw [evaluateHOLFiniteState_eq_evaluate_def st' (.return e)] at h2
                          dsimp only at h2
                          split at h2
                          · cases h2; exact absurd rfl hg2.2
                          · split at h2
                            · cases h2; exact ⟨by simp, rfl, phi_locFree st s.locals st.clock⟩
                            · cases h2; exact absurd rfl hg2.2
                        cases h2 : evaluateHOLFiniteState st' (.return e) with
                        | mk r2 t2 =>
                          rw [h2] at hg'
                          dsimp only at hg' ⊢
                          obtain ⟨hr2ne, ht2clk, ht2Phi⟩ := hret_eval r2 t2 h2 hg'
                          refine ⟨fun h0 => absurd h0 hr2ne, fun _ _ _ => ?_, by omega⟩
                          rw [ht2clk, ht2Phi]
                          rw [hΦe] at hret
                          rcases hret with h1 | ⟨h1, h2'⟩
                          · exact Or.inl (by omega)
                          · exact Or.inr ⟨h1, by omega⟩
                      · cases hcall_eq; intro hg'; exact absurd rfl hg'.2
                    | exception eid v =>
                      dsimp only at hcall_eq
                      cases hcall_eq
                      dsimp only
                      intro hg'
                      have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                        rw [hres]; exact hg'
                      have hfb := hf f hfmem vs body callee rs hlook _ heCtx rfl (hP s hPs vs callee) hGoodB
                      rw [hres] at hfb; dsimp only at hfb
                      refine ⟨(fun h => by cases h), (fun r' hr' hna => ?_),
                        by change s.clock ≤ st.clock + Bab; omega⟩
                      cases hr'
                      have hex := hfb.1 (.exception eid v) rfl hna
                      rw [hΦe] at hex
                      have hstPhi : Phi st.emptyLocalsHOLFinite = Phi st := phi_locFree _ _ _
                      have hstClk : st.emptyLocalsHOLFinite.clock = st.clock := rfl
                      rw [hstPhi, hstClk]
                      rcases hex with h1 | ⟨h1, h2'⟩
                      · exact Or.inl (by omega)
                      · exact Or.inr ⟨h1, by omega⟩
                    | finalFfi _ =>
                      dsimp only at hcall_eq
                      cases hcall_eq
                      dsimp only
                      intro hg'
                      have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                        rw [hres]; exact hg'
                      have hfb := hf f hfmem vs body callee rs hlook _ heCtx rfl (hP s hPs vs callee) hGoodB
                      rw [hres] at hfb; dsimp only at hfb
                      exact ⟨(fun h => by cases h),
                        (fun r' hr' hna => by cases hr'; simp [Abortive] at hna),
                        (by change s.clock ≤ st.clock + Bab; omega)⟩
                    | timeOut => dsimp only at hcall_eq; cases hcall_eq; intro hg'; exact absurd rfl hg'.1
                    | error => dsimp only at hcall_eq; cases hcall_eq; intro hg'; exact absurd rfl hg'.2
                    | «break» => dsimp only at hcall_eq; cases hcall_eq; intro hg'; exact absurd rfl hg'.2
                    | «continue» => dsimp only at hcall_eq; cases hcall_eq; intro hg'; exact absurd rfl hg'.2
      · by_cases hr : isRaiseB p = true
        · obtain ⟨x, e, rfl⟩ := isRaiseB_eq hr
          revert hg
          rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.raise x e) q)]
          dsimp only
          cases h1 : evaluateHOLFiniteState s (.raise x e) with
          | mk r1 t1 =>
            dsimp only
            cases r1 with
            | none =>
              intro _
              have hspec := eval_raise_spec s x e
              rw [h1] at hspec
              exact absurd rfl (hspec (by simp [Good])).1
            | some rv =>
              intro hg'
              dsimp only at hg' ⊢
              have hspec := eval_raise_spec s x e
              rw [h1] at hspec
              have hclk : t1.clock = s.clock := (hspec hg').2
              exact ⟨(fun h => by cases h), (fun _ _ _ => Or.inl (by omega)), by omega⟩
        · have hpq : dchkB hs p = true ∧ dchkB hs q = true := by
            rcases h with (h | h) | h
            · exact absurd h hc
            · exact absurd h hr
            · exact h
          revert hg
          rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq p q)]
          dsimp only
          cases h1 : evaluateHOLFiniteState s p with
          | mk r1 t1 =>
            dsimp only
            cases r1 with
            | none =>
              intro hg'
              have hg1 : Good (evaluateHOLFiniteState s p).1 := by rw [h1]; simp [Good]
              have hp1 := dweighted hf hP hBab p hpq.1 s hsCtx hPs hg1
              rw [h1] at hp1; dsimp only at hp1
              have ht1 : t1 = s := hp1.1 rfl
              subst ht1
              exact dweighted hf hP hBab q hpq.2 t1 hsCtx hPs hg'
            | some rv =>
              intro hg'
              have hg1 : Good (evaluateHOLFiniteState s p).1 := by rw [h1]; exact hg'
              have hp1 := dweighted hf hP hBab p hpq.1 s hsCtx hPs hg1
              rw [h1] at hp1; dsimp only at hp1
              exact ⟨(fun h => by cases h), hp1.2.1, hp1.2.2⟩
  | .ite c p q, h, s, hsCtx, hPs, hg => by
      simp only [dchkB, Bool.and_eq_true] at h
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c p q)]
      dsimp only
      split
      · rename_i w hw
        split
        · exact dweighted hf hP hBab q h.2 s hsCtx hPs
        · exact dweighted hf hP hBab p h.1 s hsCtx hPs
      · intro hg'; exact absurd rfl hg'.2
  | .dec _ _ _ _, h, _, _, _, _ => by simp [dchkB] at h
  | .assign _ _ _, h, _, _, _, _ => by simp [dchkB] at h
  | .primitive _ _ _, h, _, _, _, _ => by simp [dchkB] at h
  | .store _ _, h, _, _, _, _ => by simp [dchkB] at h
  | .store32 _ _, h, _, _, _, _ => by simp [dchkB] at h
  | .storeByte _ _, h, _, _, _, _ => by simp [dchkB] at h
  | .while _ _, h, _, _, _, _ => by simp [dchkB] at h
  | .call _ _ _, h, _, _, _, _ => by simp [dchkB] at h
  | .decCall _ _ _ _ _, h, _, _, _, _ => by simp [dchkB] at h
  | .extCall _ _ _ _ _, h, _, _, _, _ => by simp [dchkB] at h
  | .return _, h, _, _, _, _ => by simp [dchkB] at h
  | .break, h, _, _, _, _ => by simp [dchkB] at h
  | .continue, h, _, _, _, _ => by simp [dchkB] at h
  | .tick, h, _, _, _, _ => by simp [dchkB] at h
  | .annot _ _, h, _, _, _, _ => by simp [dchkB] at h
  | .shMemLoad _ _ _ _, h, _, _, _, _ => by simp [dchkB] at h
  | .shMemStore _ _ _, h, _, _, _, _ => by simp [dchkB] at h

/-- **`op_dispatch` gas-weighted cost** (`OpWeightedPreOpX`) for any `M ≤ 30000002`, with
`R_step = boundR + 1` and `Bab_step = DispG.bOpG + 3`. -/
theorem op_dispatch_weighted {M : Nat} (hM : M ≤ 30000002) :
    OpWeightedPreOpX σ M R_step Bab_step := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have staged := MemSafe.Dn.staged_of_tv (σ := σ) MemSafe.Dn.vty_tVAL MemSafe.Dn.nval_tVAL
  have hGSO := MemSafe.St2.gsoSumm_of_wgs (MemSafe.Dn.csumm_wgs_Fin staged MemSafe.Dn.cfg_hWSz MemSafe.Dn.cfg_hWS4)
  have hGS := MemSafe.Stor3.csumm_gs_of_wgs (MemSafe.Dn.csumm_wgs_Fin staged MemSafe.Dn.cfg_hWSz MemSafe.Dn.cfg_hWS4)
  have hslC := Band3.osl_condCost_fast (σ := σ) (M := M) MemSafe.Dn.cfg_hGT
  have hssC := Band3.oss_condCost_fast (σ := σ) (M := M) MemSafe.Dn.cfg_hGT hGSO
  have hslD := op_sload_disj (σ := σ) (M := M) hGS
  have hssD := op_sstore_disj (σ := σ) (M := M) hGSO hGS MemSafe.Stor4.setStorageSumm
  have hDispS := op_dispatch_jSpecB (fhypsB_of_stage (σ := σ)) M (by omega)
  let Pf : List (ValueHOL 64) → State σ → Prop := fun _ s =>
    ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
      PreOpX guestC tEV tCK GP GR M [] s Γ
  have hHandlers : ∀ f ∈ odNames, ∀ vs body callee rs,
      lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) →
      ∀ s, InCtx s guestCtx → s.locals = callee → Pf vs s → Good (evaluateHOLFiniteState s body).1 →
        let res := evaluateHOLFiniteState s body
        (∀ r, res.1 = some r → ¬ Abortive r →
          1 + (s.clock - res.2.clock) ≤ R_step ∨
          (Phi res.2 + 100 ≤ Phi s ∧ 1 + (s.clock - res.2.clock) ≤ 100 * R_step)) ∧
        (s.clock ≤ res.2.clock + (Bab_step - 1)) := by
    intro f hf vs body callee rs hlook s hs hloc ⟨Γ, p, hG, hp, hpre⟩ hg
    simp only [odNames, List.mem_cons] at hf
    rcases hf with rfl | rfl | hf
    · -- `op_sload`
      obtain ⟨rs', hc⟩ := sload_code
      have hcc := condCost_nil (by rw [guestCtx_code]; exact hc) rfl hslC vs body callee rs hlook
        s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
      have hdisj := hslD vs body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hg
      have hBpre : 1 + B_pre ≤ R_step := by unfold B_pre R_step; omega
      have hOsl100 := osl100_le
      have hOslBab := oslBab_le
      refine ⟨fun r hr hna => ?_, by omega⟩
      rcases hdisj r hr hna with h1 | h2
      · exact Or.inl (by omega)
      · exact Or.inr ⟨h2, by omega⟩
    · -- `op_sstore`
      obtain ⟨rs', hc⟩ := sstore_code
      have hcc := condCost_nil (by rw [guestCtx_code]; exact hc) rfl hssC vs body callee rs hlook
        s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
      have hdisj := hssD vs body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hg
      have hBpre : 1 + B_pre ≤ R_step := by unfold B_pre R_step; omega
      have hOss100 := oss100_le
      have hOssBab := ossBab_le
      refine ⟨fun r hr hna => ?_, by omega⟩
      rcases hdisj r hr hna with h1 | h2
      · exact Or.inl (by omega)
      · exact Or.inr ⟨h2, by omega⟩
    · -- All other 85 handlers cost `≤ R_step - 1`!
      have hleR : s.clock ≤ (evaluateHOLFiniteState s body).2.clock + (R_step - 1) := by
        rcases mem_split hf with h | h
        · have hR := (handlerR_cost h vs body callee rs hlook s hs hg).1
          unfold boundR R_step at *; omega
        · simp only [dear, List.mem_cons, List.not_mem_nil, or_false] at h
          rcases h with rfl | rfl | rfl | rfl | rfl | rfl | rfl
          · obtain ⟨rs', hc⟩ := create_code
            have := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (DearG.create_g hM)
              vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
            exact le_trans this (Nat.add_le_add_left bCreateG_le _)
          · obtain ⟨rs', hc⟩ := create2_code
            have := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (DearG.create2_g hM)
              vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
            exact le_trans this (Nat.add_le_add_left bCreate2G_le _)
          · obtain ⟨rs', hc⟩ := call_code
            have := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (DearG.call_g hM)
              vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
            exact le_trans this (Nat.add_le_add_left bCallG_le _)
          · obtain ⟨rs', hc⟩ := callcode_code
            have := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (DearG.callcode_g hM)
              vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
            exact le_trans this (Nat.add_le_add_left bCallcodeG_le _)
          · obtain ⟨rs', hc⟩ := static_code
            have := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (DearG.static_g hM)
              vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
            exact le_trans this (Nat.add_le_add_left bStaticG_le _)
          · obtain ⟨rs', hc⟩ := delegate_code
            have := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (DearG.delegate_g hM)
              vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
            exact le_trans this (Nat.add_le_add_left bDelegateG_le _)
          · obtain ⟨rs', hc⟩ := sd_code
            have := condCost_nil (by rw [guestCtx_code]; exact hc) rfl
              (MemSafe.Stor3.op_selfdestruct_condCost (by omega))
              vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
            exact le_trans this (Nat.add_le_add_left bSdG_le _)
      exact ⟨fun _ _ _ => Or.inl (by unfold R_step at *; omega),
        le_trans hleR (Nat.add_le_add_left (by unfold R_step Bab_step; omega) _)⟩
  -- Apply `dweighted` on `odBody` and combine with `hDispS`!
  intro vs body callee rs hl s hs hloc hlen ⟨⟨Γ, hG, hch⟩, hJ⟩ hΦM hrdy hg
  have hl' := hl
  rw [guestCtx_code] at hl'
  obtain ⟨rs', hc⟩ := od_code
  obtain rfl := lookupCode_body hc hl'
  obtain ⟨p, hp, -⟩ := id hG
  have hpre : PreOpX guestC tEV tCK GP GR M [] s Γ := ⟨⟨hch, hΦM, hrdy⟩, hJ⟩
  have hdw := dweighted (P := fun u => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ u ∧
      ptrsOf u = some p ∧ PreOpX guestC tEV tCK GP GR M [] u Γ)
    hHandlers
    (fun u ⟨Γ', p', hG', hp', hpre'⟩ vs' cal' =>
      ⟨Γ', p', (Frames.G_locFree hH u _ _).mpr hG', by rw [ptrsOf_congr rfl]; exact hp',
        preOpX_entry cal' hpre'⟩)
    (by unfold Bab_step; omega) odBody od_dchk s hs ⟨Γ, p, hG, hp, hpre⟩ hg
  refine ⟨fun v hv => ?_, fun v hv => ?_, fun r hr _ _ => hdw.2.2⟩
  · -- `returned v`: `Phi t < Phi s` from `hDispS`!
    obtain ⟨Γ', -, ⟨hq1, -⟩, -⟩ := hDispS vs odBody callee rs hl s hs hloc (.returned v) hv
      (by simp [Good]) (not_abortive_ret v) Γ hG ⟨hlen, ⟨hch, hΦM, hrdy⟩, hJ⟩
    have hlt : Phi (evaluateHOLFiniteState s odBody).2 < Phi s := (hq1 v rfl).2
    rcases hdw.2.1 (.returned v) hv (not_abortive_ret v) with h1 | ⟨h1, h2⟩
    · have hΔ : 1 ≤ Phi s - Phi (evaluateHOLFiniteState s odBody).2 := by omega
      have : R_step ≤ R_step * (Phi s - Phi (evaluateHOLFiniteState s odBody).2) :=
        Nat.le_mul_of_pos_right R_step hΔ
      omega
    · have hΔ : 100 ≤ Phi s - Phi (evaluateHOLFiniteState s odBody).2 := by omega
      have : 100 * R_step ≤ R_step * (Phi s - Phi (evaluateHOLFiniteState s odBody).2) := by
        rw [Nat.mul_comm R_step]; exact Nat.mul_le_mul_right R_step hΔ
      omega
  · -- `exception nmEvmErr v`: `Phi t + 1 ≤ Phi s + act t` from `hDispS`!
    obtain ⟨Γ', -, ⟨-, hq2⟩, -⟩ := hDispS vs odBody callee rs hl s hs hloc (.exception nmEvmErr v) hv
      (by simp [Good]) (not_abortive_evm v) Γ hG ⟨hlen, ⟨hch, hΦM, hrdy⟩, hJ⟩
    have hle : Phi (evaluateHOLFiniteState s odBody).2 + 1 ≤ Phi s + act (evaluateHOLFiniteState s odBody).2 :=
      (hq2 v rfl).2
    rcases hdw.2.1 (.exception nmEvmErr v) hv (not_abortive_evm v) with h1 | ⟨h1, h2⟩
    · have hΔ : 1 ≤ Phi s + act (evaluateHOLFiniteState s odBody).2 - Phi (evaluateHOLFiniteState s odBody).2 := by
        omega
      have : R_step ≤ R_step * (Phi s + act (evaluateHOLFiniteState s odBody).2 - Phi (evaluateHOLFiniteState s odBody).2) :=
        Nat.le_mul_of_pos_right R_step hΔ
      omega
    · have hΔ : 100 ≤ Phi s + act (evaluateHOLFiniteState s odBody).2 - Phi (evaluateHOLFiniteState s odBody).2 := by
        omega
      have : 100 * R_step ≤ R_step * (Phi s + act (evaluateHOLFiniteState s odBody).2 - Phi (evaluateHOLFiniteState s odBody).2) := by
        rw [Nat.mul_comm R_step]; exact Nat.mul_le_mul_right R_step hΔ
      omega

end InitECandidate.Solver.Stage4

#print axioms InitECandidate.Solver.Stage4.op_dispatch_weighted
