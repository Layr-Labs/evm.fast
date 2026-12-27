import InitECandidate.Solver.M6.OpDisj1
import InitECandidate.Solver.MemSafe.Ops.SelfBalance
import InitECandidate.Solver.MemSafe.Ops.Balance
import InitECandidate.Solver.MemSafe.Ops.ExtCode
import InitECandidate.Solver.MemSafe.Ops.Tload
import InitECandidate.Solver.MemSafe.Ops.Tstore
import InitECandidate.Solver.MemSafe.Ops3.Keccak
import InitECandidate.Solver.MemSafe.Ops5.Ece
import InitECandidate.Solver.MemSafe.Ops6.OpLog

/-!
# M6: `CheapOrDropD` gas-drop disjunctions for 9 opcodes (`M6/OpDropFast.lean`)

Proves `CheapOrDropD D B_pre` (`B_pre = 100M << 38.65B`) for the remaining 9 EVM opcodes above
`38.65B` (`op_mcopy`), allowing `OpDispM6` to lower `boundR_m6` from `351.11B` → `38.65B`:
1. `op_selfbalance` (`D = 5`, total `74.65B ≤ 5 * 38.65B = 193.3B`)
2. `op_tload` (`D = 98`, total `73.0B ≤ 98 * 38.65B = 3.788T`)
3. `op_tstore` (`D = 98`, total `351.1B ≤ 3.788T`)
4. `op_balance` (`D = 98`, total `118.7B ≤ 3.788T`)
5. `op_extcodesize` (`D = 98`, total `182.1B ≤ 3.788T`)
6. `op_extcodehash` (`D = 98`, total `118.7B ≤ 3.788T`)
7. `op_keccak` (`D = 29`, total `114.2B ≤ 29 * 38.65B = 1.121T`)
8. `op_log` (`D = 98`, total `73.1B ≤ 3.788T`)
9. `op_extcodecopy` (`D = 98`, total `211.1B ≤ 3.788T`)
-/

set_option autoImplicit false
set_option maxRecDepth 400000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.M6
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.Stage4

variable {σ : Type}

/-! ## 1. Parametric `CheapOrDropD` combinators, `GK0Ops`, and `gk_ghostSub` -/

/-- Either a normal/`EvmErr` exit stays within cheap prefix budget `B`, OR `Φ` drops by `≥ D`
(modulo `+ act t` on `EvmErr`, matching `Stage4.OpAmortHpCost`). -/
def CheapOrDropD (D B : Nat) (s0 : State σ) (ro : Option (PanSemResultExact 64)) (t : State σ) : Prop :=
  (∀ v, ro = some (.returned v) → s0.clock ≤ t.clock + B ∨ Phi t + D ≤ Phi s0) ∧
  (∀ v, ro = some (.exception nmEvmErr v) → s0.clock ≤ t.clock + B ∨ Phi t + D ≤ Phi s0 + act t)

theorem cdD_of_cd98 {B : Nat} {s0 t : State σ} {ro : Option (PanSemResultExact 64)}
    (h : CheapOrDrop98 B s0 ro t) : CheapOrDropD 98 B s0 ro t := h

theorem cdD_mono {D B B' : Nat} {s0 t : State σ} {ro : Option (PanSemResultExact 64)}
    (hle : B ≤ B') (h : CheapOrDropD D B s0 ro t) : CheapOrDropD D B' s0 ro t :=
  ⟨fun v hv => (h.1 v hv).imp (by omega) id, fun v hv => (h.2 v hv).imp (by omega) id⟩

theorem cdD_dec {D : Nat} {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : ProgHOL 64}
    {s0 u0 : State σ} {B : Nat}
    (hk : ∀ v, ev u0 e = some v → shapeEqHOL sh (shapeOfHOLExact v) = true →
      Good (evaluateHOLFiniteState (setVarHOLFinite x v u0) k).1 →
      CheapOrDropD D B s0 (evaluateHOLFiniteState (setVarHOLFinite x v u0) k).1
        (evaluateHOLFiniteState (setVarHOLFinite x v u0) k).2) :
    Good (evaluateHOLFiniteState u0 (.dec x sh e k)).1 →
      CheapOrDropD D B s0 (evaluateHOLFiniteState u0 (.dec x sh e k)).1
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
      have h1 := hk v hv hsh hg'
      cases hres : evaluateHOLFiniteState (setVarHOLFinite x v u0) k with
      | mk r st =>
        rw [hres] at h1; dsimp only at h1 ⊢
        have hph : Phi { st with locals := st.locals.resVarEq (x, u0.locals.lookup x) } = Phi st := phi_locFree st _ _
        have hac : act { st with locals := st.locals.resVarEq (x, u0.locals.lookup x) } = act st := act_locFree st _ _
        exact ⟨fun w hw => by rw [hph]; exact h1.1 w hw,
          fun w hw => by rw [hph, hac]; exact h1.2 w hw⟩
    · intro hg'; exact absurd rfl hg'.2

theorem cdD_seq {D : Nat} {a b : ProgHOL 64} {s0 u0 : State σ} {c_used Ba B : Nat}
    {R : State σ → Prop}
    (ha_c : Inv.CostP σ guestCtx (fun u => u = u0) a Ba)
    (ha_h : HoareG σ guestCtx (fun u => u = u0) a (fun ro t => ro = none → R t))
    (hclk : s0.clock ≤ u0.clock + c_used) (hle : c_used + Ba ≤ B)
    (hb : ∀ u, InCtx u guestCtx → R u → s0.clock ≤ u.clock + (c_used + Ba) →
      Good (evaluateHOLFiniteState u b).1 →
      CheapOrDropD D B s0 (evaluateHOLFiniteState u b).1 (evaluateHOLFiniteState u b).2) :
    InCtx u0 guestCtx → Good (evaluateHOLFiniteState u0 (.seq a b)).1 →
      CheapOrDropD D B s0 (evaluateHOLFiniteState u0 (.seq a b)).1
        (evaluateHOLFiniteState u0 (.seq a b)).2 := by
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
      exact ⟨fun _ _ => Or.inl (by change s0.clock ≤ t1.clock + B; omega),
        fun _ _ => Or.inl (by change s0.clock ≤ t1.clock + B; omega)⟩

theorem cdD_decCallP {D : Nat} {x : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)}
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
      CheapOrDropD D B s0 (evaluateHOLFiniteState u k).1 (evaluateHOLFiniteState u k).2) :
    InCtx u0 guestCtx → Good (evaluateHOLFiniteState u0 (.decCall x sh f args k)).1 →
      CheapOrDropD D B s0 (evaluateHOLFiniteState u0 (.decCall x sh f args k)).1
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
                have hR := hf_h vs body callee rs v st hlook hvs hclk0 hres hsh1 hsh2
                have h1 := hk v u1 hu1Ctx hR (by change s0.clock ≤ st.clock + _; omega) hg'
                cases hresk : evaluateHOLFiniteState u1 k with
                | mk rk stk =>
                  rw [hresk] at h1; dsimp only at h1 ⊢
                  have hph : Phi { stk with locals := stk.locals.resVarEq (x, u0.locals.lookup x) } = Phi stk := phi_locFree stk _ _
                  have hac : act { stk with locals := stk.locals.resVarEq (x, u0.locals.lookup x) } = act stk := act_locFree stk _ _
                  exact ⟨fun w hw => by rw [hph]; exact h1.1 w hw,
                    fun w hw => by rw [hph, hac]; exact h1.2 w hw⟩
              · intro hg'; exact absurd rfl hg'.2
            | exception eid v =>
              dsimp only
              intro hg'
              have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body).1 := by
                rw [hres]; exact hg'
              have hcB := hf_c vs body callee rs hlook (callEntryStateHOLFinite u0 callee) heCtx ⟨rfl, hpc⟩ hGoodB
              rw [hres] at hcB; dsimp only at hcB
              exact ⟨(fun _ h => by cases h), (fun _ _ => Or.inl (by change s0.clock ≤ st.clock + B; omega))⟩
            | finalFfi _ =>
              dsimp only; intro _; exact ⟨(fun _ h => by cases h), (fun _ h => by cases h)⟩
            | timeOut => dsimp only; intro hg'; exact absurd rfl hg'.1
            | error | «break» | «continue» => dsimp only; intro hg'; exact absurd rfl hg'.2

theorem cdD_decCall {D : Nat} {x : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)}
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
      CheapOrDropD D B s0 (evaluateHOLFiniteState u k).1 (evaluateHOLFiniteState u k).2) :
    InCtx u0 guestCtx → Good (evaluateHOLFiniteState u0 (.decCall x sh f args k)).1 →
      CheapOrDropD D B s0 (evaluateHOLFiniteState u0 (.decCall x sh f args k)).1
        (evaluateHOLFiniteState u0 (.decCall x sh f args k)).2 :=
  cdD_decCallP (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hf_c) (fun _ _ _ => trivial)
    hf_h hclk hle hk

private theorem eval_callD_ret' {f : MlS} {args : List (ExpHOL 64)} {u st : State σ}
    {vs : List (ValueHOL 64)} {body : ProgHOL 64} {callee : Locs} {rs : ShapeHOL} {v : ValueHOL 64}
    (hu : InCtx u guestCtx)
    (hl : lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs))
    (hvs : evs u args = some vs) (hclk : u.clock ≠ 0)
    (hres : evaluateHOLFiniteState (callEntryStateHOLFinite u callee) body = (some (.returned v), st))
    (hsh : shapeEqHOL (shapeOfHOLExact v) rs = true) :
    evaluateHOLFiniteState u (callD f args) = (none, { st with locals := u.locals }) := by
  unfold callD; unfold evs at hvs; rw [evaluateHOLFiniteState_eq_evaluate_def]
  simp [hvs, hu.1, hl, hclk, hres, hsh]

private theorem cost_mul64 : CalleeCost σ guestCtx (nm "mul64x64") 0 :=
  Walk.hFind23_cost (by decide_cbv)

/-! ### `GK0Ops` (zero-drop wrapper over `opsE`) & `gk_ghostSub` -/

private def GK0Ops (Γ0 : Gam) (s0 : State σ) (p0 : Ptrs) (fs : List Frame) : Nat → State σ → Prop :=
  fun _ t => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 t

private theorem kOK_gk0Ops {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame} :
    KOK (GK0Ops Γ0 s0 p0 fs) :=
  let hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) Hooks.frameCfg_guestHooksR.hooks
    (gw := [Hooks.gJn]) (Γ0 := Γ0) (s0 := s0) (p0 := p0) (fs := fs)
  ⟨fun _ u t h hm hg hma hbe => hK.congr 0 u t h hm hg hma hbe, fun _ _ _ h _ => h⟩

private theorem callCl_false_of' {E : GEnv} {b b' : Bool} {f : MlS} {args : List (ExpHOL 64)}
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

private theorem callSem_opsE0 {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} (hfs : fs = (e, c) :: rest) :
    CallSem σ guestCtx opsE (GK0Ops Γ0 s0 p0 fs) := by
  have hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) Hooks.frameCfg_guestHooksR.hooks
    (gw := [Hooks.gJn]) (Γ0 := Γ0) (s0 := s0) (p0 := p0) (fs := fs)
  have hC := callSem_opsE (σ := σ) (Γ0 := Γ0) (s0 := s0) (p0 := p0) hfs
  intro b b' f args hcl
  obtain ⟨b0, hcl0⟩ := callCl_false_of' hcl
  obtain ⟨R, hspec, hstep⟩ := hC false b0 f args hcl0
  exact ⟨R, hspec, fun u0 hu0 vs hvs callee r st hR hg hna =>
    hK.mono _ 0 st (hstep u0 hu0 vs hvs callee r st hR hg hna) (Nat.zero_le _)⟩

private theorem hl_callA0 {f : MlS} {sg : Sig} {cs : List Cap}
    (hmem : (f, sg, cs) ∈ ShardsJL.tab26) (hfpm : KeepsFp σ guestCtx f)
    {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64}
    {rest : List Frame} (hfs : fs = (e, c) :: rest) {args : List (ExpHOL 64)}
    {E : GEnv} (hok : PlainOKB E f sg cs args.length)
    (hgwE : ∀ g ∈ E.gw, g ∈ [Hooks.gJn]) {u0 : State σ}
    (hu : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u0)
    (hA : ∀ vs, evs u0 args = some vs → ∀ (Γ1 : Gam) (p1 : Ptrs),
      RunT guestC (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 Γ1 u0 p0 p1 →
      ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs → ArgsOK guestC Γ1 p1 sg.params vs) :
    HoareG σ guestCtx (fun t => t = u0) (callD f args)
      (HL (GK0Ops Γ0 s0 p0 fs) false u0.locals) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn])
    (Γ0 := Γ0) (s0 := s0) (p0 := p0) (fs := fs)
  have hS := tabJL_guestR (σ := σ) f sg cs hmem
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

private theorem hl_decCallA0 {f : MlS} {sg : Sig} {cs : List Cap}
    (hmem : (f, sg, cs) ∈ ShardsJL.tab26) (hfpm : KeepsFp σ guestCtx f)
    {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64}
    {rest : List Frame} (hfs : fs = (e, c) :: rest) {args : List (ExpHOL 64)}
    {E : GEnv} (hok : PlainOKB E f sg cs args.length)
    (hgwE : ∀ g ∈ E.gw, g ∈ [Hooks.gJn]) {rn : MlS} {sh : ShapeHOL} {p : ProgHOL 64} {b' : Bool}
    {u0 : State σ} (hu : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u0)
    (hA : ∀ vs, evs u0 args = some vs → ∀ (Γ1 : Gam) (p1 : Ptrs),
      RunT guestC (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 Γ1 u0 p0 p1 →
      ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs → ArgsOK guestC Γ1 p1 sg.params vs)
    (hcont : ∀ t : State σ, GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 t →
      t.locals = u0.locals → ∀ v : ValueHOL 64, shapeEqHOL (shapeOfHOLExact v) sh = true →
      HoareG σ guestCtx (fun s => s = setVarHOLFinite rn v t) p (GQ (GK0Ops Γ0 s0 p0 fs) b')) :
    HoareG σ guestCtx (fun t => t = u0) (.decCall rn sh f args p) (GQ (GK0Ops Γ0 s0 p0 fs) b') := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn])
    (Γ0 := Γ0) (s0 := s0) (p0 := p0) (fs := fs)
  have hK0 := kOK_gk0Ops (σ := σ) (Γ0 := Γ0) (s0 := s0) (p0 := p0) (fs := fs)
  have hS := tabJL_guestR (σ := σ) f sg cs hmem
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

private theorem cdD_of_gk0 {D B : Nat} {Γ0 Γu : Gam} {s0 u t : State σ} {p0 pu : Ptrs}
    {fs : List Frame} {ro : Option (PanSemResultExact 64)} {b : Bool}
    (hback : ∀ d' t', GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γu u pu fs d' t' →
      GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs (d' + D) t')
    (hQ : GQ (GK0Ops Γu u pu fs) b ro t) :
    CheapOrDropD D B s0 ro t := by
  refine ⟨fun v hv => Or.inr ?_, fun v hv => Or.inr ?_⟩
  · have := (hback 0 t (hQ.2 (.returned v) hv (not_abortive_ret v))).2.1; omega
  · have := (hback 0 t (hQ.2 (.exception nmEvmErr v) hv (not_abortive_evm v))).2.1; omega

/-- Ghost-`Φ` subtraction on `GK` (identical to `ops7_kcall_ghostSub`, without `ChainOf` `Fact`). -/
private theorem gk_ghostSub {Γu : Gam} {u st : State σ} {pu : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} {a : BitVec 64} {d : Nat}
    (hGu : G guestC (Hooks.guestHooksR (σ := σ)) Γu u)
    (hchu : ChainL guestC tEV tCK Γu u fs) (hfs : fs = (e, c) :: rest)
    (hle : a ≤ fld u.memory e 64)
    (hK : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γu u pu fs d st) (hd : a.toNat + 1 ≤ d) :
    let u' : State σ := { u with memory := Frames.upd u.memory (e + 64#64) (fld u.memory e 64 - a) }
    Phi u' + a.toNat = Phi u ∧
    GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γu u' pu fs (d - a.toNat) st := by
  obtain ⟨_, hact', hphi', hbk'⟩ := ghostSub hGu hchu hfs hle
  obtain ⟨⟨hJ, Γ1, p1, hrun, hch1, hE1⟩, hΦ, hact⟩ := hK
  refine ⟨hphi', ⟨hJ, Γ1, p1, ?_, hch1, hE1⟩, ?_, ?_⟩
  · exact ⟨hrun.1, hrun.2.1, hrun.2.2.1, hrun.2.2.2.1, hrun.2.2.2.2.1, hrun.2.2.2.2.2.1,
      hrun.2.2.2.2.2.2.1, hbk' st hrun.2.2.2.2.2.2.2⟩
  · change Phi st + (d - a.toNat) ≤ Phi { u with memory := Frames.upd u.memory (e + 64#64) (fld u.memory e 64 - a) }
    omega
  · rcases hact with h | h
    · exact Or.inl (h.trans hact'.symm)
    · refine Or.inr ?_
      change Phi st < Phi { u with memory := Frames.upd u.memory (e + 64#64) (fld u.memory e 64 - a) }
      omega

private theorem cdD_of_gq_ghost {D B : Nat} {Γu : Gam} {s0 u' t : State σ} {pu : Ptrs}
    {fs : List Frame} {ro : Option (PanSemResultExact 64)}
    (hPhi : Phi u' + D ≤ Phi s0)
    (hQ : GQ (GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γu u' pu fs) true ro t) :
    CheapOrDropD D B s0 ro t := by
  refine ⟨fun v hv => Or.inr ?_, fun v hv => Or.inr ?_⟩
  · have h1 := (hQ.2 (.returned v) hv (not_abortive_ret v)).2.1; omega
  · have h1 := (hQ.2 (.exception nmEvmErr v) hv (not_abortive_evm v)).2.1; omega

/-! ## 2. `op_selfbalance` (`D = 5`), `op_tload` (`D = 98`), `op_tstore` (`D = 98`) -/

theorem op_selfbalance_disj {M : Nat} :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "op_selfbalance") vs = some (body, callee, rs) →
      ∀ s0, InCtx s0 guestCtx → s0.locals = callee →
        (∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s0 ∧ PreOpX guestC tEV tCK GP GR M vs s0 Γ) →
        Good (evaluateHOLFiniteState s0 body).1 →
        CheapOrDropD 5 B_pre s0 (evaluateHOLFiniteState s0 body).1 (evaluateHOLFiniteState s0 body).2 := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  intro vs body callee rs hlook s0 hs0 _ ⟨Γ0, hG0, ⟨⟨fs, hch0, hE0⟩, _, _⟩, hJ0⟩ hg0
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_selfbalance) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 549) (by decide +kernel)) ⟨_, rfl⟩
  rw [guestCtx_code] at hlook
  obtain ⟨rfl, -, -⟩ := lookupCode_zero hcode hlook
  rw [selfbalBody_eq] at hg0 ⊢
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  obtain ⟨p0, hp0, -⟩ := id hG0
  have hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0 :=
    ⟨⟨hJ0, Γ0, p0, runT_refl hG0 hp0, hch0, hE0⟩, by omega, Or.inl rfl⟩
  unfold selfbalBody at hg0 ⊢
  refine cdD_seq (c_used := 0) (Ba := 1 + 0 + 0)
    (Inv.costP_of_cost (cost_call cost_cg (fun _ _ _ _ h => by cases h)))
    (hoareG_conseq (hl_chargeDynD hF charge_fp hfs (D := 5) hk0
      (fun a ha => by rw [ev_cw] at ha; cases ha; decide)) (fun _ _ h => h)
      (fun _ _ _ _ h hr => (h.1 hr).1))
    (by omega) (by decide +kernel) ?_ hs0 hg0
  intro u hu hku _ hg1
  obtain ⟨Γu, pu, hku', _, hback⟩ := gk_rebase_D hku
  have hK0 := kOK_gk0Ops (σ := σ) (Γ0 := Γu) (s0 := u) (p0 := pu) (fs := fs)
  have hC0 := callSem_opsE0 (σ := σ) (Γ0 := Γu) (s0 := u) (p0 := pu) hfs
  have hSuf : HoareG σ guestCtx (fun t => t = u)
      (.decCall (nm "a") .one (nm "get_account") [tgtE] selfbalTail)
      (GQ (GK0Ops Γu u pu fs) true) :=
    hl_decCallA0 ga_mem ga_fp hfs (ga_ok 1 rfl) (fun g h => h) hku'
      (fun vs hvs Γ1 p1 hrun _ hE => tgt_argsOK hfs hku' hvs hrun hE)
      (fun t ht _ _ _ => gc_sound hK0 hC0 _ true true selfbal_tail _ (kok_loc hK0 ht _))
  exact cdD_of_gk0 hback (hSuf u hu rfl hg1)

theorem op_tload_disj {M : Nat} :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "op_tload") vs = some (body, callee, rs) →
      ∀ s0, InCtx s0 guestCtx → s0.locals = callee →
        (∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s0 ∧ PreOpX guestC tEV tCK GP GR M vs s0 Γ) →
        Good (evaluateHOLFiniteState s0 body).1 →
        CheapOrDropD 98 B_pre s0 (evaluateHOLFiniteState s0 body).1 (evaluateHOLFiniteState s0 body).2 := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  intro vs body callee rs hlook s0 hs0 _ ⟨Γ0, hG0, ⟨⟨fs, hch0, hE0⟩, _, _⟩, hJ0⟩ hg0
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_tload) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 529) (by decide +kernel)) ⟨_, rfl⟩
  rw [guestCtx_code] at hlook
  obtain ⟨rfl, -, -⟩ := lookupCode_zero hcode hlook
  rw [tlBody_eq] at hg0 ⊢
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  obtain ⟨p0, hp0, -⟩ := id hG0
  have hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0 :=
    ⟨⟨hJ0, Γ0, p0, runT_refl hG0 hp0, hch0, hE0⟩, by omega, Or.inl rfl⟩
  have hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn]) (Γ0 := Γ0) (s0 := s0) (p0 := p0) (fs := fs)
  have hC := callSem_opsE (σ := σ) (Γ0 := Γ0) (s0 := s0) (p0 := p0) hfs
  unfold tlBody at hg0 ⊢
  refine cdD_decCall (c_used := 0) cost_pop
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 _ hsh2 => by
      have hH := hl_call hK hC opsPfx_pop hk0 s0 hs0 rfl
        (by rw [eval_callD_ret' hs0 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
      rw [eval_callD_ret' hs0 hl1 hvs1 hclki hres1 hsh2] at hH
      exact kok_loc hK (hH.1.1 rfl) _)
    (by omega) (by decide +kernel) ?_ hs0 hg0
  intro kv u1 hu1 hku1 hclk1 hg1
  refine cdD_seq (c_used := 0 + (1 + 0)) (Ba := 1 + 0 + 0)
    (Inv.costP_of_cost (cost_call cost_cg (fun _ _ _ _ h => by cases h)))
    (hoareG_conseq (hl_chargeDynD hF charge_fp hfs (D := 98) hku1
      (fun a ha => by rw [ev_cw] at ha; cases ha; decide)) (fun _ _ h => h)
      (fun _ _ _ _ h hr => (h.1 hr).1))
    hclk1 (by decide +kernel) ?_ hu1 hg1
  intro u2 hu2 hku2 _ hg2
  obtain ⟨Γ2, p2, hku2', _, hback⟩ := gk_rebase_D hku2
  have hK0 := kOK_gk0Ops (σ := σ) (Γ0 := Γ2) (s0 := u2) (p0 := p2) (fs := fs)
  have hC0 := callSem_opsE0 (σ := σ) (Γ0 := Γ2) (s0 := u2) (p0 := p2) hfs
  have hSuf : HoareG σ guestCtx (fun t => t = u2)
      (.dec (nm "key") .one (gv (nm "evm_key_buf"))
        (.seq (callD (nm "u256_to_be32") [lv (nm "kv"), lv (nm "key")]) tlInner))
      (GQ (GK0Ops Γ2 u2 p2 fs) true) := by
    obtain ⟨w, hw⟩ := gk_keyWord hku2'
    refine hl_dec hK0 fun v' hv' _ => ?_
    have hv'w : v' = .val (.word w) := by
      have h1 : u2.globals.lookup (nm "evm_key_buf") = some v' := hv'
      rw [gword_some hw] at h1; exact (Option.some.inj h1).symm
    subst hv'w
    have hS : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ2 u2 p2 fs 0
        (setVarHOLFinite (nm "key") (.val (.word w)) u2) := kok_loc hK0 (d := 0) hku2' _
    refine hl_seq_last (b1 := false) (hl_callA0 tb_mem tb_fp hfs opsTbE_ok (fun g h => h) hS
      (fun vs hvs Γ1 p1 hrun _ _ => key_argsOK (u := setVarHOLFinite (nm "key") (.val (.word w)) u2)
        hw (lk_set_self _ _ _) hvs hrun)) ?_
    intro u3 hu3 _
    refine hl_dec hK0 fun v2 _ _ => ?_
    refine hl_decCall hK0 hC0 tl_gts (kok_loc hK0 hu3 _) fun t3 ht3 _ _ _ => ?_
    exact gc_sound hK0 hC0 _ true true tl_tail _ (kok_loc hK0 ht3 _)
  exact cdD_of_gk0 hback (hSuf u2 hu2 rfl hg2)

theorem op_tstore_disj {M : Nat} :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "op_tstore") vs = some (body, callee, rs) →
      ∀ s0, InCtx s0 guestCtx → s0.locals = callee →
        (∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s0 ∧ PreOpX guestC tEV tCK GP GR M vs s0 Γ) →
        Good (evaluateHOLFiniteState s0 body).1 →
        CheapOrDropD 98 B_pre s0 (evaluateHOLFiniteState s0 body).1 (evaluateHOLFiniteState s0 body).2 := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  intro vs body callee rs hlook s0 hs0 _ ⟨Γ0, hG0, ⟨⟨fs, hch0, hE0⟩, _, _⟩, hJ0⟩ hg0
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_tstore) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 530) (by decide +kernel)) ⟨_, rfl⟩
  rw [guestCtx_code] at hlook
  obtain ⟨rfl, -, -⟩ := lookupCode_zero hcode hlook
  rw [tsBody_eq] at hg0 ⊢
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  obtain ⟨p0, hp0, -⟩ := id hG0
  have hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0 :=
    ⟨⟨hJ0, Γ0, p0, runT_refl hG0 hp0, hch0, hE0⟩, by omega, Or.inl rfl⟩
  have hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn]) (Γ0 := Γ0) (s0 := s0) (p0 := p0) (fs := fs)
  have hC := callSem_opsE (σ := σ) (Γ0 := Γ0) (s0 := s0) (p0 := p0) hfs
  unfold tsBody at hg0 ⊢
  refine cdD_seq (c_used := 0) (Ba := 1 + 0 + 0)
    (Inv.costP_of_cost (cost_call cost_rns (fun _ _ _ _ h => by cases h)))
    (hoareG_conseq (hl_call hK hC ts_rns hk0) (fun _ _ h => h) (fun _ _ _ _ h hr => h.1.1 hr))
    (by omega) (by decide +kernel) ?_ hs0 hg0
  intro u1 hu1 hku1 hclk1 hg1
  refine cdD_decCall (c_used := 0 + (1 + 0 + 0)) cost_pop
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 _ hsh2 => by
      have hH := hl_call hK hC opsPfx_pop hku1 u1 hu1 rfl
        (by rw [eval_callD_ret' hu1 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
      rw [eval_callD_ret' hu1 hl1 hvs1 hclki hres1 hsh2] at hH
      exact kok_loc hK (hH.1.1 rfl) _)
    hclk1 (by decide +kernel) ?_ hu1 hg1
  intro kv u2 hu2 hku2 hclk2 hg2
  refine cdD_decCall (c_used := 0 + (1 + 0 + 0) + (1 + 0)) cost_pop
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 _ hsh2 => by
      have hH := hl_call hK hC opsPfx_pop hku2 u2 hu2 rfl
        (by rw [eval_callD_ret' hu2 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
      rw [eval_callD_ret' hu2 hl1 hvs1 hclki hres1 hsh2] at hH
      exact kok_loc hK (hH.1.1 rfl) _)
    hclk2 (by decide +kernel) ?_ hu2 hg2
  intro vv u3 hu3 hku3 hclk3 hg3
  refine cdD_seq (c_used := 0 + (1 + 0 + 0) + (1 + 0) + (1 + 0)) (Ba := 1 + 0 + 0)
    (Inv.costP_of_cost (cost_call cost_cg (fun _ _ _ _ h => by cases h)))
    (hoareG_conseq (hl_chargeDynD hF charge_fp hfs (D := 98) hku3
      (fun a ha => by rw [ev_cw] at ha; cases ha; decide)) (fun _ _ h => h)
      (fun _ _ _ _ h hr => (h.1 hr).1))
    hclk3 (by decide +kernel) ?_ hu3 hg3
  intro u4 hu4 hku4 _ hg4
  obtain ⟨Γ4, p4, hku4', _, hback⟩ := gk_rebase_D hku4
  have hK0 := kOK_gk0Ops (σ := σ) (Γ0 := Γ4) (s0 := u4) (p0 := p4) (fs := fs)
  have hC0 := callSem_opsE0 (σ := σ) (Γ0 := Γ4) (s0 := u4) (p0 := p4) hfs
  have hSuf : HoareG σ guestCtx (fun t => t = u4)
      (.dec (nm "key") .one (gv (nm "evm_key_buf"))
        (.seq (callD (nm "u256_to_be32") [lv (nm "kv"), lv (nm "key")])
          (.dec (nm "target") .one tgtE tsTail)))
      (GQ (GK0Ops Γ4 u4 p4 fs) true) := by
    obtain ⟨w, hw⟩ := gk_keyWord hku4'
    refine hl_dec hK0 fun v' hv' _ => ?_
    have hv'w : v' = .val (.word w) := by
      have h1 : u4.globals.lookup (nm "evm_key_buf") = some v' := hv'
      rw [gword_some hw] at h1; exact (Option.some.inj h1).symm
    subst hv'w
    have hS : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ4 u4 p4 fs 0
        (setVarHOLFinite (nm "key") (.val (.word w)) u4) := kok_loc hK0 (d := 0) hku4' _
    refine hl_seq_last (b1 := false) (hl_callA0 tb_mem tb_fp hfs opsTbE_ok (fun g h => h) hS
      (fun vs hvs Γ1 p1 hrun _ _ => key_argsOK (u := setVarHOLFinite (nm "key") (.val (.word w)) u4)
        hw (lk_set_self _ _ _) hvs hrun)) ?_
    intro u5 hu5 _
    refine hl_dec hK0 fun v2 _ _ => ?_
    exact gc_sound hK0 hC0 _ true true ts_tail _ (kok_loc hK0 hu5 _)
  exact cdD_of_gk0 hback (hSuf u4 hu4 rfl hg4)

/-! ## 3. Shared `addrPrefix_cd98` → `op_balance`, `op_extcodesize`, `op_extcodehash` (`D = 98`) -/

private theorem addrPrefix_cd98 {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} (hfs : fs = (e, c) :: rest)
    (hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0)
    {T : ProgHOL 64}
    (hT : ∀ (u : State σ) (cv : BitVec 64), InCtx u guestCtx →
      GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u →
      u.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))) →
      u.locals.lookup (nm "c") = some (.val (.word cv)) →
      (cv = 100#64 ∨ cv = 3000#64) →
      s0.clock ≤ u.clock + (0 + (1 + 0) + (1 + 9) + (1 + M6.WarmDelegG.bAgcG)) →
      Good (evaluateHOLFiniteState u T).1 →
      CheapOrDropD 98 B_pre s0 (evaluateHOLFiniteState u T).1 (evaluateHOLFiniteState u T).2) :
    InCtx s0 guestCtx → Good (evaluateHOLFiniteState s0 (opsPfx T)).1 →
      CheapOrDropD 98 B_pre s0 (evaluateHOLFiniteState s0 (opsPfx T)).1
        (evaluateHOLFiniteState s0 (opsPfx T)).2 := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn]) (Γ0 := Γ0) (s0 := s0) (p0 := p0) (fs := fs)
  have hC := callSem_opsE (σ := σ) (Γ0 := Γ0) (s0 := s0) (p0 := p0) hfs
  intro hs0 hg0
  unfold opsPfx at hg0 ⊢
  refine cdD_decCall (c_used := 0) cost_pop
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 _ hsh2 => by
      have hH := hl_call hK hC opsPfx_pop hk0 s0 hs0 rfl
        (by rw [eval_callD_ret' hs0 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
      rw [eval_callD_ret' hs0 hl1 hvs1 hclki hres1 hsh2] at hH
      exact kok_loc hK (hH.1.1 rfl) _)
    (by omega) (by decide +kernel) ?_ hs0 hg0
  intro av u1 hu1 hku1 hclk1 hg1
  refine cdD_decCall (c_used := 0 + (1 + 0)) cost_tam
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 _ hsh2 => by
      have hH := hl_call hK hC opsPfx_tam hku1 u1 hu1 rfl
        (by rw [eval_callD_ret' hu1 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
      rw [eval_callD_ret' hu1 hl1 hvs1 hclki hres1 hsh2] at hH
      have hRv := tam_spec (σ := σ) vs1 b1 cal1 rs1 hl1 (callEntryStateHOLFinite u1 cal1) hu1 rfl (.returned v1) (by rw [hres1])
      obtain ⟨G, hG', rfl⟩ := hRv (by simp [Good]) v1 rfl
      have hGu1 : gword u1 nmEv = some e := gk_gword hfs hku1
      have hGG : e = G := (Option.some.inj (hG'.symm.trans hGu1)).symm
      subst hGG
      exact ⟨kok_loc hK (hH.1.1 rfl) _, lk_set_self _ _ _⟩)
    hclk1 (by decide +kernel) ?_ hu1 hg1
  intro addr u2 hu2 ⟨hku2, lA2⟩ hclk2 hg2
  refine cdD_decCallP (c_used := 0 + (1 + 0) + (1 + 9))
    M6.WarmDelegG.access_gas_cost_G
    (fun vs1 cal1 hvs1 => any1_reqOK_gk hku2 rfl hvs1 cal1)
    (R := fun _ u => ∃ cv : BitVec 64, GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))) ∧
      u.locals.lookup (nm "c") = some (.val (.word cv)) ∧ (cv = 100#64 ∨ cv = 3000#64))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 _ hsh2 => by
      have hH := hl_call hK hC opsPfx_agc hku2 u2 hu2 rfl
        (by rw [eval_callD_ret' hu2 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
      rw [eval_callD_ret' hu2 hl1 hvs1 hclki hres1 hsh2] at hH
      have hRv := agc_spec (σ := σ) vs1 b1 cal1 rs1 hl1 (callEntryStateHOLFinite u2 cal1) hu2 rfl (.returned v1) (by rw [hres1])
      have hv1 := hRv (by simp [Good]) v1 rfl
      have lA' : (setVarHOLFinite (nm "c") v1 { st1 with locals := u2.locals }).locals.lookup (nm "addr") =
          some (.val (.word (e + 240#64))) := by rw [lk_set_ne _ _ (by decide), hH.2 rfl]; exact lA2
      rcases hv1 with rfl | rfl
      · exact ⟨100#64, kok_loc hK (hH.1.1 rfl) _, lA', lk_set_self _ _ _, Or.inl rfl⟩
      · exact ⟨3000#64, kok_loc hK (hH.1.1 rfl) _, lA', lk_set_self _ _ _, Or.inr rfl⟩)
    hclk2 (by decide +kernel) ?_ hu2 hg2
  intro cv0 u3 hu3 ⟨cv, hku3, lA3, lC3, hcv⟩ hclk3 hg3
  exact hT u3 cv hu3 hku3 lA3 lC3 hcv hclk3 hg3

theorem op_balance_disj {M : Nat} :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "op_balance") vs = some (body, callee, rs) →
      ∀ s0, InCtx s0 guestCtx → s0.locals = callee →
        (∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s0 ∧ PreOpX guestC tEV tCK GP GR M vs s0 Γ) →
        Good (evaluateHOLFiniteState s0 body).1 →
        CheapOrDropD 98 B_pre s0 (evaluateHOLFiniteState s0 body).1 (evaluateHOLFiniteState s0 body).2 := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  intro vs body callee rs hlook s0 hs0 _ ⟨Γ0, hG0, ⟨⟨fs, hch0, hE0⟩, _, _⟩, hJ0⟩ hg0
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_balance) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 532) (by decide +kernel)) ⟨_, rfl⟩
  rw [guestCtx_code] at hlook
  obtain ⟨rfl, -, -⟩ := lookupCode_zero hcode hlook
  rw [balBody_eq] at hg0 ⊢
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  obtain ⟨p0, hp0, -⟩ := id hG0
  have hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0 :=
    ⟨⟨hJ0, Γ0, p0, runT_refl hG0 hp0, hch0, hE0⟩, by omega, Or.inl rfl⟩
  refine addrPrefix_cd98 hfs hk0 (fun u cv hu hku lA lC hcv hclk hg1 => ?_) hs0 hg0
  unfold balT at hg1 ⊢
  refine cdD_seq (c_used := 0 + (1 + 0) + (1 + 9) + (1 + M6.WarmDelegG.bAgcG)) (Ba := 1 + 0 + 0)
    (Inv.costP_of_cost (cost_call cost_cg (fun _ _ _ _ h => by cases h)))
    (hoareG_conseq (hl_chargeDynD hF charge_fp hfs (D := 98) hku
      (fun a ha => by rw [ev_lv, lC] at ha; cases ha; rcases hcv with rfl | rfl <;> decide))
      (fun _ _ h => h) (fun _ _ _ _ h hr => h.1 hr))
    hclk (by decide +kernel) ?_ hu hg1
  intro u2 hu2 ⟨hku2, hlu2⟩ _ hg2
  obtain ⟨Γ2, p2, hku2', _, hback⟩ := gk_rebase_D hku2
  have hK0 := kOK_gk0Ops (σ := σ) (Γ0 := Γ2) (s0 := u2) (p0 := p2) (fs := fs)
  have hC0 := callSem_opsE0 (σ := σ) (Γ0 := Γ2) (s0 := u2) (p0 := p2) hfs
  have lA2 : u2.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))) := by rw [hlu2]; exact lA
  have lC2 : u2.locals.lookup (nm "c") = some (.val (.word cv)) := by rw [hlu2]; exact lC
  have hSuf : HoareG σ guestCtx (fun t => t = u2)
      (.seq (callD (nm "warm_after_charge") [lv (nm "addr"), lv (nm "c")])
        (.decCall (nm "a") .one (nm "get_account") [lv (nm "addr")] selfbalTail))
      (GQ (GK0Ops Γ2 u2 p2 fs) true) := by
    refine hl_seq_last (b1 := false) (hl_callA0 wam_mem wam_fp hfs opsBE_wam (fun g h => h) hku2'
      (fun vs hvs Γ1 p1 hrun hch _ => addr_argsOK2 hfs lA2 lC2 hvs hrun hch)) ?_
    intro u3 hu3 hlu3
    have lA3 : u3.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))) := by rw [hlu3]; exact lA2
    exact hl_decCallA0 ga_mem ga_fp hfs opsBE_ga (fun g h => h) hu3
      (fun vs hvs Γ1 p1 hrun hch _ => addr_argsOK1 hfs lA3 hvs hrun hch)
      (fun t' ht' _ _ _ => gc_sound hK0 hC0 _ true true selfbal_tail _ (kok_loc hK0 ht' _))
  exact cdD_of_gk0 hback (hSuf u2 hu2 rfl hg2)

theorem op_extcodesize_disj {M : Nat} :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "op_extcodesize") vs = some (body, callee, rs) →
      ∀ s0, InCtx s0 guestCtx → s0.locals = callee →
        (∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s0 ∧ PreOpX guestC tEV tCK GP GR M vs s0 Γ) →
        Good (evaluateHOLFiniteState s0 body).1 →
        CheapOrDropD 98 B_pre s0 (evaluateHOLFiniteState s0 body).1 (evaluateHOLFiniteState s0 body).2 := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  intro vs body callee rs hlook s0 hs0 _ ⟨Γ0, hG0, ⟨⟨fs, hch0, hE0⟩, _, _⟩, hJ0⟩ hg0
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_extcodesize) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 544) (by decide +kernel)) ⟨_, rfl⟩
  rw [guestCtx_code] at hlook
  obtain ⟨rfl, -, -⟩ := lookupCode_zero hcode hlook
  rw [esBody_eq] at hg0 ⊢
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  obtain ⟨p0, hp0, -⟩ := id hG0
  have hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0 :=
    ⟨⟨hJ0, Γ0, p0, runT_refl hG0 hp0, hch0, hE0⟩, by omega, Or.inl rfl⟩
  refine addrPrefix_cd98 hfs hk0 (fun u cv hu hku lA lC hcv hclk hg1 => ?_) hs0 hg0
  unfold esT at hg1 ⊢
  refine cdD_seq (c_used := 0 + (1 + 0) + (1 + 9) + (1 + M6.WarmDelegG.bAgcG)) (Ba := 1 + 0 + 0)
    (Inv.costP_of_cost (cost_call cost_cg (fun _ _ _ _ h => by cases h)))
    (hoareG_conseq (hl_chargeDynD hF charge_fp hfs (D := 98) hku
      (fun a ha => by
        have hc : ev u (lv (nm "c")) = some (.val (.word cv)) := by rw [ev_lv]; exact lC
        rw [ev_add2 hc (ev_cw u 100)] at ha; cases ha; rcases hcv with rfl | rfl <;> decide))
      (fun _ _ h => h) (fun _ _ _ _ h hr => h.1 hr))
    hclk (by decide +kernel) ?_ hu hg1
  intro u2 hu2 ⟨hku2, hlu2⟩ _ hg2
  obtain ⟨Γ2, p2, hku2', _, hback⟩ := gk_rebase_D hku2
  have hK0 := kOK_gk0Ops (σ := σ) (Γ0 := Γ2) (s0 := u2) (p0 := p2) (fs := fs)
  have hC0 := callSem_opsE0 (σ := σ) (Γ0 := Γ2) (s0 := u2) (p0 := p2) hfs
  have lA2 : u2.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))) := by rw [hlu2]; exact lA
  have lC2 : u2.locals.lookup (nm "c") = some (.val (.word cv)) := by rw [hlu2]; exact lC
  have hSuf : HoareG σ guestCtx (fun t => t = u2)
      (.seq (callD (nm "warm_after_charge") [lv (nm "addr"), lv (nm "c")])
        (.decCall (nm "code") (shK 2) (nm "ext_code_of") [lv (nm "addr")] esTail))
      (GQ (GK0Ops Γ2 u2 p2 fs) true) := by
    refine hl_seq_last (b1 := false) (hl_callA0 wam_mem wam_fp hfs opsBE_wam (fun g h => h) hku2'
      (fun vs hvs Γ1 p1 hrun hch _ => addr_argsOK2 hfs lA2 lC2 hvs hrun hch)) ?_
    intro u3 hu3 hlu3
    have lA3 : u3.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))) := by rw [hlu3]; exact lA2
    exact hl_decCallA0 eoc_mem eoc_fp hfs opsBE_eoc (fun g h => h) hu3
      (fun vs hvs Γ1 p1 hrun hch _ => addr_argsOK1 hfs lA3 hvs hrun hch)
      (fun t' ht' _ _ _ => gc_sound hK0 hC0 _ true true es_tail _ (kok_loc hK0 ht' _))
  exact cdD_of_gk0 hback (hSuf u2 hu2 rfl hg2)

theorem op_extcodehash_disj {M : Nat} :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "op_extcodehash") vs = some (body, callee, rs) →
      ∀ s0, InCtx s0 guestCtx → s0.locals = callee →
        (∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s0 ∧ PreOpX guestC tEV tCK GP GR M vs s0 Γ) →
        Good (evaluateHOLFiniteState s0 body).1 →
        CheapOrDropD 98 B_pre s0 (evaluateHOLFiniteState s0 body).1 (evaluateHOLFiniteState s0 body).2 := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  intro vs body callee rs hlook s0 hs0 _ ⟨Γ0, hG0, ⟨⟨fs, hch0, hE0⟩, _, _⟩, hJ0⟩ hg0
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_extcodehash) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 548) (by decide +kernel)) ⟨_, rfl⟩
  rw [guestCtx_code] at hlook
  obtain ⟨rfl, -, -⟩ := lookupCode_zero hcode hlook
  rw [ehBody_eq] at hg0 ⊢
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  obtain ⟨p0, hp0, -⟩ := id hG0
  have hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0 :=
    ⟨⟨hJ0, Γ0, p0, runT_refl hG0 hp0, hch0, hE0⟩, by omega, Or.inl rfl⟩
  refine addrPrefix_cd98 hfs hk0 (fun u cv hu hku lA lC hcv hclk hg1 => ?_) hs0 hg0
  unfold ehT at hg1 ⊢
  refine cdD_seq (c_used := 0 + (1 + 0) + (1 + 9) + (1 + M6.WarmDelegG.bAgcG)) (Ba := 1 + 0 + 0)
    (Inv.costP_of_cost (cost_call cost_cg (fun _ _ _ _ h => by cases h)))
    (hoareG_conseq (hl_chargeDynD hF charge_fp hfs (D := 98) hku
      (fun a ha => by rw [ev_lv, lC] at ha; cases ha; rcases hcv with rfl | rfl <;> decide))
      (fun _ _ h => h) (fun _ _ _ _ h hr => h.1 hr))
    hclk (by decide +kernel) ?_ hu hg1
  intro u2 hu2 ⟨hku2, hlu2⟩ _ hg2
  obtain ⟨Γ2, p2, hku2', _, hback⟩ := gk_rebase_D hku2
  have hK0 := kOK_gk0Ops (σ := σ) (Γ0 := Γ2) (s0 := u2) (p0 := p2) (fs := fs)
  have hC0 := callSem_opsE0 (σ := σ) (Γ0 := Γ2) (s0 := u2) (p0 := p2) hfs
  have lA2 : u2.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))) := by rw [hlu2]; exact lA
  have lC2 : u2.locals.lookup (nm "c") = some (.val (.word cv)) := by rw [hlu2]; exact lC
  have hSuf : HoareG σ guestCtx (fun t => t = u2)
      (.seq (callD (nm "warm_after_charge") [lv (nm "addr"), lv (nm "c")])
        (.decCall (nm "a") .one (nm "get_account") [lv (nm "addr")] ehTail))
      (GQ (GK0Ops Γ2 u2 p2 fs) true) := by
    refine hl_seq_last (b1 := false) (hl_callA0 wam_mem wam_fp hfs opsBE_wam (fun g h => h) hku2'
      (fun vs hvs Γ1 p1 hrun hch _ => addr_argsOK2 hfs lA2 lC2 hvs hrun hch)) ?_
    intro u3 hu3 hlu3
    have lA3 : u3.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))) := by rw [hlu3]; exact lA2
    exact hl_decCallA0 ga_mem ga_fp hfs opsBE_ga (fun g h => h) hu3
      (fun vs hvs Γ1 p1 hrun hch _ => addr_argsOK1 hfs lA3 hvs hrun hch)
      (fun t' ht' _ _ _ => gc_sound hK0 hC0 _ true true eh_tail _ (kok_loc hK0 ht' _))
  exact cdD_of_gk0 hback (hSuf u2 hu2 rfl hg2)

/-! ## 4. `op_keccak` (`D = 29`), `op_log` (`D = 98`), `op_extcodecopy` (`D = 98`) via `gk_ghostSub` -/

private theorem kc_cost_ge30 (W : BitVec 64) (hW : W.toNat < 2 ^ 59) (X : BitVec 64) :
    30 ≤ (Struct.addSatF (BitVec.ofNat 64 30 + BitVec.ofNat 64 6 * W) X).toNat := by
  have h1 := Struct.addSatF_ge (BitVec.ofNat 64 30 + BitVec.ofNat 64 6 * W) X
  rw [BitVec.toNat_add, BitVec.toNat_mul] at h1
  simp only [BitVec.toNat_ofNat] at h1
  have h6 : 6 % 2 ^ 64 = 6 := by norm_num
  have h30 : 30 % 2 ^ 64 = 30 := by norm_num
  rw [h6, h30, Nat.mod_eq_of_lt (a := 6 * W.toNat) (by omega), Nat.mod_eq_of_lt (by omega)] at h1
  omega

private theorem ece_cost_ge200 (acc W X : BitVec 64)
    (hacc : acc = 100#64 ∨ acc = 3000#64) (hW : W.toNat < 2 ^ 59) :
    200 ≤ (Struct.addSatF (acc + (100#64 + 3#64 * W)) X).toNat := by
  have h1 := Struct.addSatF_ge (acc + (100#64 + 3#64 * W)) X
  have ha : 100 ≤ acc.toNat ∧ acc.toNat < 2 ^ 12 := by
    rcases hacc with rfl | rfl <;> simp [BitVec.toNat_ofNat]
  rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_mul] at h1
  simp only [BitVec.toNat_ofNat] at h1
  have h3 : 3 % 2 ^ 64 = 3 := by norm_num
  have h100 : 100 % 2 ^ 64 = 100 := by norm_num
  rw [h3, h100, Nat.mod_eq_of_lt (a := 3 * W.toNat) (by omega),
    Nat.mod_eq_of_lt (a := 100 + 3 * W.toNat) (by omega), Nat.mod_eq_of_lt (by omega)] at h1
  omega

/-- Rebase a `GK ... 0 u` state to `GK Γu u pu fs 0 u` plus `G`, `ChainL`, `Phi u ≤ Phi s0`. -/
private theorem gk0_rebase {Γ0 : Gam} {s0 u : State σ} {p0 : Ptrs} {fs : List Frame}
    (hu : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u) :
    ∃ Γu pu, G guestC (Hooks.guestHooksR (σ := σ)) Γu u ∧ ptrsOf u = some pu ∧
      ChainL guestC tEV tCK Γu u fs ∧ Phi u ≤ Phi s0 ∧
      GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γu u pu fs 0 u := by
  obtain ⟨⟨hJ, Γu, pu, hrun, hch, hE⟩, hΦ, _⟩ := hu
  have hGu := hrun.2.2.2.2.2.1
  have hpu := hrun.2.1
  exact ⟨Γu, pu, hGu, hpu, hch, by omega, ⟨⟨hJ, Γu, pu, runT_refl hGu hpu, hch, hE⟩, by omega, Or.inl rfl⟩⟩

/-- Shared `charge_gas(cost)` step for `GK` with `gk_ghostSub`: exits cheap if OOG, else rebases
and ghost-subtracts `D` from `EV_GAS_LEFT` to hand `GK Γu u' pu fs 1 st` to the existing suffix! -/
private theorem gk_charge_ghost {D : Nat} {Γ0 : Gam} {s0 u : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} (hfs : fs = (e, c) :: rest) (hPh : Phi s0 < 2 ^ 64)
    (hu : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u)
    {cv : BitVec 64} (hDge : D + 1 ≤ cv.toNat) (hDlt : D < 2 ^ 64)
    (hev : ev u (lv (nm "cost")) = some (.val (.word cv)))
    {K : ProgHOL 64} {c_used : Nat} (hclk : s0.clock ≤ u.clock + c_used) (hleC : c_used + 2 ≤ B_pre)
    (hk : ∀ (Γu : Gam) (u' st : State σ) (pu : Ptrs),
      Phi u' + D ≤ Phi s0 →
      GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γu u' pu fs (cv.toNat - D) st →
      st.locals = u.locals → cv.toNat + 1 < 2 ^ 64 →
      st.memory = chargeMem u.memory e cv →
      HoareG σ guestCtx (fun t => t = st) K
        (GQ (GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γu u' pu fs) true)) :
    InCtx u guestCtx → Good (evaluateHOLFiniteState u (.seq (callD (nm "charge_gas") [lv (nm "cost")]) K)).1 →
      CheapOrDropD D B_pre s0
        (evaluateHOLFiniteState u (.seq (callD (nm "charge_gas") [lv (nm "cost")]) K)).1
        (evaluateHOLFiniteState u (.seq (callD (nm "charge_gas") [lv (nm "cost")]) K)).2 := by
  intro huCtx hg
  obtain ⟨Γu, pu, hGu, hpu, hchu, hΦu, hKu⟩ := gk0_rebase hu
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hChgSpec : HoareG σ guestCtx (fun t => t = u) (callD (nm "charge_gas") [lv (nm "cost")])
      (fun ro st => ro = none →
        GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γu u pu fs cv.toNat st ∧ st.locals = u.locals ∧
        cv.toNat + 1 < 2 ^ 64 ∧ cv ≤ fld u.memory e 64 ∧ st.memory = chargeMem u.memory e cv) := by
    refine hoareG_callD
      (FunSpec.and (FunSpec.and (sumSpecA_relX (sumSpecA_of_sumSpec (charge_evSpec guestCtx_code hF)))
        charge_fp) (charge_sumSpec guestCtx_code hF)) ?_ ?_
    · intro s _ hs vs hvs cal v st ⟨⟨hR, hfk⟩, hΦR⟩ _
      subst hs
      rw [evs_cons hev evs_nil] at hvs; cases hvs
      have hg' : Good (some (.returned v)) := by simp [Good]
      obtain ⟨hb, hΦ1, hact1, hret⟩ := gk_charge hF hfs hKu (evs_cons hev evs_nil) hR
        (hfk hg' (not_abortive_ret v)) hΦR hg' (not_abortive_ret v)
      obtain ⟨a, hva, hΦa⟩ := hret v rfl
      simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hva; subst hva
      obtain ⟨oe, hoe, hoeb, hoet⟩ := ev_obj hchu (by rw [hfs]; exact List.mem_cons_self ..)
      have hEvRun : EvRun tEV Γu (callEntryStateHOLFinite s cal) oe :=
        ⟨hoe, hoet, by show gword s nmEv = some oe.base; rw [hoeb]; exact gk_gword hfs hKu⟩
      obtain ⟨Γ', _, _, _, _, _, _, e', a', he', hvs', hcase⟩ := hR hg' (not_abortive_ret v) Γu
        ((G_locFree hF.hooks s _ _).mpr hGu) ⟨pu, (ptrsOf_congr rfl).trans hpu,
          argsOK_any (by simp [sg1n]) rfl⟩ ⟨oe, hEvRun⟩
      simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs'; subst hvs'
      have he_eq : e' = e := Option.some.inj ((show gword s nmEv = some e' from he').symm.trans (gk_gword hfs hKu))
      subst he_eq
      rcases hcase with ⟨hbad, -⟩ | ⟨_, hle_cv, hmem_cv⟩
      · cases hbad
      · intro _
        have hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn]) (Γ0 := Γu) (s0 := s) (p0 := pu) (fs := fs)
        have hKst : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γu s pu fs cv.toNat { st with locals := s.locals } :=
          hK.congr _ st _ ⟨hb, by omega, Or.inl hact1⟩ rfl rfl rfl rfl
        have hcvlt : cv.toNat + 1 < 2 ^ 64 := by
          obtain ⟨_, _, _, _, hch2, _⟩ := hb
          have hpos : 1 ≤ Phi st := by
            rw [phi_eq hch2.chain]
            have hlen := length_le_wsum st.memory fs
            rw [hfs] at hlen ⊢; simp only [List.length_cons] at hlen; omega
          omega
        exact ⟨hKst, rfl, hcvlt, hle_cv, hmem_cv⟩
    · intro _ _ _ _ _ _ _ _ _ _ _; exact fun h => by cases h
  refine cdD_seq (c_used := c_used) (Ba := 1 + 0 + 0)
    (Inv.costP_of_cost (cost_call cost_cg (fun _ _ _ _ h => by cases h)))
    hChgSpec hclk (by omega) ?_ huCtx hg
  intro st hst ⟨hKst, hloc, hlt, hle_cv, hmem⟩ _ hgst
  have hDnat : (BitVec.ofNat 64 D).toNat = D := by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hDlt]
  have hleD : BitVec.ofNat 64 D ≤ fld u.memory e 64 :=
    BitVec.le_trans (by rw [BitVec.le_def, hDnat]; omega) hle_cv
  obtain ⟨hphi', hKst'⟩ := gk_ghostSub hGu hchu hfs hleD hKst (by rw [hDnat]; omega)
  rw [hDnat] at hphi' hKst'
  have hQ := hk Γu _ st pu (by omega) hKst' hloc hlt hmem st hst rfl hgst
  exact cdD_of_gq_ghost (by omega) hQ

theorem op_keccak_disj {M : Nat} (hM : M ≤ 30000002) :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "op_keccak") vs = some (body, callee, rs) →
      ∀ s0, InCtx s0 guestCtx → s0.locals = callee →
        (∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s0 ∧ PreOpX guestC tEV tCK GP GR M vs s0 Γ) →
        Good (evaluateHOLFiniteState s0 body).1 →
        CheapOrDropD 29 B_pre s0 (evaluateHOLFiniteState s0 body).1 (evaluateHOLFiniteState s0 body).2 := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  intro vs body callee rs hlook s0 hs0 _ ⟨Γ0, hG0, ⟨⟨fs, hch0, hE0⟩, hΦM, _⟩, hJ0⟩ hg0
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_keccak) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 501) (by decide +kernel)) ⟨_, rfl⟩
  rw [guestCtx_code] at hlook
  obtain ⟨rfl, -, -⟩ := lookupCode_zero hcode hlook
  rw [kcBody_eq] at hg0 ⊢
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  obtain ⟨p0, hp0, -⟩ := id hG0
  have hPh : Phi s0 < 2 ^ 64 := by omega
  have hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0 :=
    ⟨⟨hJ0, Γ0, p0, runT_refl hG0 hp0, hch0, hE0⟩, by omega, Or.inl rfl⟩
  have hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn]) (Γ0 := Γ0) (s0 := s0) (p0 := p0) (fs := fs)
  have hC := callSem_opsE (σ := σ) (Γ0 := Γ0) (s0 := s0) (p0 := p0) hfs
  unfold kcBody at hg0 ⊢
  -- 1-2: `start = stack_pop()`, `size = stack_pop()`
  refine cdD_decCall (c_used := 0) cost_pop
    (R := fun v u => ∃ a0 a1 a2 a3 : BitVec 64, v = wv [a0, a1, a2, a3] ∧
      GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.locals.lookup (nm "start") = some (wv [a0, a1, a2, a3]))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 hsh1 hsh2 => by
      obtain ⟨ws1, hws1, rfl⟩ := eq_wv_of_shapeEq' hsh1
      obtain ⟨a0, a1, a2, a3, rfl⟩ := Struct.wv4 hws1
      have hH := hl_call hK hC opsPfx_pop hk0 s0 hs0 rfl
        (by rw [eval_callD_ret' hs0 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
      rw [eval_callD_ret' hs0 hl1 hvs1 hclki hres1 hsh2] at hH
      exact ⟨a0, a1, a2, a3, rfl, kok_loc hK (hH.1.1 rfl) _, lk_set_self _ _ _⟩)
    (by omega) (by decide +kernel) ?_ hs0 hg0
  intro v1 u1 hu1 ⟨a0, a1, a2, a3, _, hku1, lSt1⟩ hclk1 hg1
  refine cdD_decCall (c_used := 0 + (1 + 0)) cost_pop
    (R := fun v u => ∃ b0 b1 b2 b3 : BitVec 64, v = wv [b0, b1, b2, b3] ∧
      GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.locals.lookup (nm "start") = some (wv [a0, a1, a2, a3]) ∧
      u.locals.lookup (nm "size") = some (wv [b0, b1, b2, b3]))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 hsh1 hsh2 => by
      obtain ⟨ws2, hws2, rfl⟩ := eq_wv_of_shapeEq' hsh1
      obtain ⟨b0, b1, b2, b3, rfl⟩ := Struct.wv4 hws2
      have hH := hl_call hK hC opsPfx_pop hku1 u1 hu1 rfl
        (by rw [eval_callD_ret' hu1 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
      rw [eval_callD_ret' hu1 hl1 hvs1 hclki hres1 hsh2] at hH
      exact ⟨b0, b1, b2, b3, rfl, kok_loc hK (hH.1.1 rfl) _,
        by rw [lk_set_ne _ _ (by decide), hH.2 rfl]; exact lSt1, lk_set_self _ _ _⟩)
    hclk1 (by decide +kernel) ?_ hu1 hg1
  intro v2 u2 hu2 ⟨b0, b1, b2, b3, _, hku2, lSt2, lSz2⟩ hclk2 hg2
  -- 3: `n = sat_word(size)`
  set N := Struct.satWordF b0 b1 b2 b3
  refine cdD_decCall (c_used := 0 + (1 + 0) + (1 + 0)) cost_sw
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.locals.lookup (nm "start") = some (wv [a0, a1, a2, a3]) ∧
      u.locals.lookup (nm "size") = some (wv [b0, b1, b2, b3]) ∧
      u.locals.lookup (nm "n") = some (.val (.word N)))
    (fun vs1 body1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 _ _ => by
      have hP := Struct.pure_sat_word (σ := σ) guestCtx_code vs1 body1 cal1 rs1 hl1
        (callEntryStateHOLFinite u2 cal1) hu2 rfl (.returned v1) (by rw [hres1]) (by simp [Good])
      have hdm := memaddrs_preserved (callEntryStateHOLFinite u2 cal1) body1
      have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite u2 cal1) body1
      rw [hres1] at hP hdm hbe; dsimp only at hP hdm hbe
      rw [evs_cons (by rw [ev_lv]; exact lSz2) evs_nil] at hvs1; cases hvs1
      obtain ⟨hm, hg, _, hv', hRv⟩ := hP; cases hv'; have := hRv b0 b1 b2 b3 rfl; subst this
      exact ⟨hK.congr 0 _ _ hku2 hm hg hdm hbe,
        by rw [lk_set_ne _ _ (by decide)]; exact lSt2,
        by rw [lk_set_ne _ _ (by decide)]; exact lSz2, lk_set_self _ _ _⟩)
    hclk2 (by decide +kernel) ?_ hu2 hg2
  intro vn u3 hu3 ⟨hku3, lSt3, lSz3, lN3⟩ hclk3 hg3
  -- 4: `w = words_of(n)`
  set W := Struct.wordsOfF N
  refine cdD_decCall (c_used := 0 + (1 + 0) + (1 + 0) + (1 + 0)) cost_wo
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.locals.lookup (nm "start") = some (wv [a0, a1, a2, a3]) ∧
      u.locals.lookup (nm "size") = some (wv [b0, b1, b2, b3]) ∧
      u.locals.lookup (nm "w") = some (.val (.word W)))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 _ _ => by
      have hP := Struct.pure_words_of (σ := σ) guestCtx_code vs1 b1 cal1 rs1 hl1
        (callEntryStateHOLFinite u3 cal1) hu3 rfl (.returned v1) (by rw [hres1]) (by simp [Good])
      have hdm := memaddrs_preserved (callEntryStateHOLFinite u3 cal1) b1
      have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite u3 cal1) b1
      rw [hres1] at hP hdm hbe; dsimp only at hP hdm hbe
      rw [evs_cons (by rw [ev_lv]; exact lN3) evs_nil] at hvs1; cases hvs1
      obtain ⟨hm, hg, _, hv', hRv⟩ := hP; cases hv'; have := hRv N rfl; subst this
      exact ⟨hK.congr 0 _ _ hku3 hm hg hdm hbe,
        by rw [lk_set_ne _ _ (by decide)]; exact lSt3,
        by rw [lk_set_ne _ _ (by decide)]; exact lSz3, lk_set_self _ _ _⟩)
    hclk3 (by decide +kernel) ?_ hu3 hg3
  intro vw u4 hu4 ⟨hku4, lSt4, lSz4, lW4⟩ hclk4 hg4
  -- 5: `x = extend_memory_cost1(start, size)`
  set cur := fld u4.memory e 32
  obtain ⟨X1, X2, hCX⟩ : ∃ X1 X2, Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3 cur = (X1, X2) := ⟨_, _, rfl⟩
  refine cdD_decCall (c_used := 0 + (1 + 0) + (1 + 0) + (1 + 0) + (1 + 2)) cost_emc1
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.memory = u4.memory ∧
      u.locals.lookup (nm "w") = some (.val (.word W)) ∧
      u.locals.lookup (nm "x") = some (wv [X1, X2]))
    (fun vs1 body1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 _ _ => by
      have hP := Struct.pure_extend_memory_cost1 (σ := σ) guestCtx_code vs1 body1 cal1 rs1 hl1
        (callEntryStateHOLFinite u4 cal1) hu4 rfl (.returned v1) (by rw [hres1]) (by simp [Good])
      have hdm := memaddrs_preserved (callEntryStateHOLFinite u4 cal1) body1
      have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite u4 cal1) body1
      rw [hres1] at hP hdm hbe; dsimp only at hP hdm hbe
      rw [evs_cons (by rw [ev_lv]; exact lSt4) (evs_cons (by rw [ev_lv]; exact lSz4) evs_nil)] at hvs1; cases hvs1
      have hE : (callEntryStateHOLFinite u4 cal1).globals.lookup Struct.gEv = some (.val (.word e)) :=
        AllocImpl.lookup_of_gword (s := callEntryStateHOLFinite u4 cal1) (by change gword u4 nmEv = some e; exact gk_gword hfs hku4)
      obtain ⟨hm, hg, _, hv', hRv⟩ := hP; cases hv'
      have hvv := hRv a0 a1 a2 a3 b0 b1 b2 b3 e rfl hE
      change v1 = wv [(Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3 cur).1, (Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3 cur).2] at hvv
      rw [hCX] at hvv; dsimp only at hvv; subst hvv
      exact ⟨hK.congr 0 _ _ hku4 hm hg hdm hbe, hm,
        by rw [lk_set_ne _ _ (by decide)]; exact lW4, lk_set_self _ _ _⟩)
    hclk4 (by decide +kernel) ?_ hu4 hg4
  intro vx u5 hu5 ⟨hku5, hm5, lW5, lX5⟩ hclk5 hg5
  -- 6: `cost = add_sat(30 + 6 * w, x.0)`
  set cv := Struct.addSatF (30#64 + 6#64 * W) X1
  refine cdD_decCall (c_used := 0 + (1 + 0) + (1 + 0) + (1 + 0) + (1 + 2) + (1 + 20)) cost_as
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.memory = u4.memory ∧
      u.locals.lookup (nm "x") = some (wv [X1, X2]) ∧
      u.locals.lookup (nm "cost") = some (.val (.word cv)))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 _ _ => by
      have hP := Struct.pure_add_sat (σ := σ) guestCtx_code vs1 b1 cal1 rs1 hl1
        (callEntryStateHOLFinite u5 cal1) hu5 rfl (.returned v1) (by rw [hres1]) (by simp [Good])
      have hdm := memaddrs_preserved (callEntryStateHOLFinite u5 cal1) b1
      have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite u5 cal1) b1
      rw [hres1] at hP hdm hbe; dsimp only at hP hdm hbe
      have hcost : ev u5 kcCostE = some (.val (.word (30#64 + 6#64 * W))) :=
        ev_add2 (ev_cw _ 30) (ev_mul2 (ev_cw _ 6) (by rw [ev_lv]; exact lW5))
      have hx0 : ev u5 (Struct.rf 0 "x") = some (.val (.word X1)) := Struct.ev_wv_word lX5 (i := 0) (by simp)
      rw [evs_cons hcost (evs_cons hx0 evs_nil)] at hvs1; cases hvs1
      obtain ⟨hm, hg, _, hv', hRv⟩ := hP; cases hv'; have := hRv _ _ rfl; subst this
      exact ⟨hK.congr 0 _ _ hku5 hm hg hdm hbe, hm.trans hm5,
        by rw [lk_set_ne _ _ (by decide)]; exact lX5, lk_set_self _ _ _⟩)
    hclk5 (by decide +kernel) ?_ hu5 hg5
  intro vcost u6 hu6 ⟨hku6, hm6, lX6, lC6⟩ hclk6 hg6
  -- 7: `charge_gas(cost)` (`cv ≥ 30`) → ghost-subtract `29` → `hoareG_gkEm` + `kc_win`!
  have hge30 : 29 + 1 ≤ cv.toNat := kc_cost_ge30 W (wordsOfF_lt N) X1
  refine gk_charge_ghost (D := 29) hfs hPh hku6 hge30 (by decide) (by rw [ev_lv]; exact lC6)
    hclk6 (by decide +kernel) (fun Γu u' st pu _ hKst hloc hlt hmem => ?_) hu6 hg6
  obtain ⟨hc32, hcb⟩ := gk_memlen hfs hku6
  have hne : X1 ≠ Struct.wMax := fun h => by
    have : cv = Struct.wMax := by dsimp only [cv]; rw [h]; exact Struct.addSatF_max _
    rw [this, Struct.wMax_toNat] at hlt; omega
  have hem : (Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3 cur).1 ≠ Struct.wMax := by rw [hCX]; exact hne
  obtain ⟨h32, hltE, -⟩ := Struct.emc1_ok (cur := cur) (by rw [hm6] at hc32; exact hc32) (by rw [hm6] at hcb; exact hcb) hem
  rw [hCX] at h32 hltE; dsimp only at h32 hltE
  have hmemst : (fld st.memory e 32).toNat = cur.toNat := by
    rw [hmem, fld_charge32, hm6]
  refine hoareG_gkEm hfs (P := fun s => s = st) (d := cv.toNat - 29) (X := X2) ?_ ?_
  · intro s hs; subst hs
    refine ⟨hKst, Struct.ev_wv_word (by rw [hloc]; exact lX6) (i := 1) (by simp), h32, ?_⟩
    have h37 : (2 : Nat) ^ 37 ≤ 2 ^ 40 := by decide
    rw [hmemst]; omega
  · refine hoareG_pt fun t ⟨s, hs, _, hKt, _, _⟩ => ?_
    subst hs
    have hK' := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn]) (Γ0 := Γu) (s0 := u') (p0 := pu) (fs := fs)
    exact kc_win hfs (hK'.mono _ 1 _ hKt (by omega))

theorem op_log_disj {M : Nat} (hM : M ≤ 30000002) :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "op_log") vs = some (body, callee, rs) →
      ∀ s0, InCtx s0 guestCtx → s0.locals = callee →
        (∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s0 ∧ PreOpX guestC tEV tCK GP GR M [] s0 Γ) →
        Good (evaluateHOLFiniteState s0 body).1 →
        CheapOrDropD 98 B_pre s0 (evaluateHOLFiniteState s0 body).1 (evaluateHOLFiniteState s0 body).2 := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  intro vs body callee rs hlook s0 hs0 _ ⟨Γ0, hG0, ⟨⟨fs, hch0, hE0⟩, hΦM, _⟩, hJ0⟩ hg0
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_log) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 524) (by decide +kernel)) ⟨_, rfl⟩
  rw [guestCtx_code] at hlook
  obtain ⟨ps', hps, -⟩ := lookupCode_k hlook
  rw [show nm "op_log" = (declPair Guest.Software.guestFn_op_log).1 from rfl, hcode] at hps
  simp only [Option.some.injEq, Prod.mk.injEq] at hps
  obtain ⟨-, rfl, -⟩ := hps
  rw [logBody_eq] at hg0 ⊢
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  obtain ⟨p0, hp0, -⟩ := id hG0
  have hPh : Phi s0 < 2 ^ 64 := by omega
  have hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0 :=
    ⟨⟨hJ0, Γ0, p0, runT_refl hG0 hp0, hch0, hE0⟩, by omega, Or.inl rfl⟩
  have hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn]) (Γ0 := Γ0) (s0 := s0) (p0 := p0) (fs := fs)
  have hC := callSem_opsE (σ := σ) (Γ0 := Γ0) (s0 := s0) (p0 := p0) hfs
  unfold logBody at hg0 ⊢
  -- 1-2: `start = stack_pop()`, `size = stack_pop()`
  refine cdD_decCall (c_used := 0) cost_pop
    (R := fun v u => ∃ a0 a1 a2 a3 : BitVec 64, v = wv [a0, a1, a2, a3] ∧
      GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.locals.lookup (nm "start") = some (wv [a0, a1, a2, a3]))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 hsh1 hsh2 => by
      obtain ⟨ws1, hws1, rfl⟩ := eq_wv_of_shapeEq' hsh1
      obtain ⟨a0, a1, a2, a3, rfl⟩ := Struct.wv4 hws1
      have hH := hl_call hK hC opsPfx_pop hk0 s0 hs0 rfl
        (by rw [eval_callD_ret' hs0 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
      rw [eval_callD_ret' hs0 hl1 hvs1 hclki hres1 hsh2] at hH
      exact ⟨a0, a1, a2, a3, rfl, kok_loc hK (hH.1.1 rfl) _, lk_set_self _ _ _⟩)
    (by omega) (by decide +kernel) ?_ hs0 hg0
  intro v1 u1 hu1 ⟨a0, a1, a2, a3, _, hku1, lSt1⟩ hclk1 hg1
  refine cdD_decCall (c_used := 0 + (1 + 0)) cost_pop
    (R := fun v u => ∃ b0 b1 b2 b3 : BitVec 64, v = wv [b0, b1, b2, b3] ∧
      GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.locals.lookup (nm "start") = some (wv [a0, a1, a2, a3]) ∧
      u.locals.lookup (nm "size") = some (wv [b0, b1, b2, b3]))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 hsh1 hsh2 => by
      obtain ⟨ws2, hws2, rfl⟩ := eq_wv_of_shapeEq' hsh1
      obtain ⟨b0, b1, b2, b3, rfl⟩ := Struct.wv4 hws2
      have hH := hl_call hK hC opsPfx_pop hku1 u1 hu1 rfl
        (by rw [eval_callD_ret' hu1 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
      rw [eval_callD_ret' hu1 hl1 hvs1 hclki hres1 hsh2] at hH
      exact ⟨b0, b1, b2, b3, rfl, kok_loc hK (hH.1.1 rfl) _,
        by rw [lk_set_ne _ _ (by decide), hH.2 rfl]; exact lSt1, lk_set_self _ _ _⟩)
    hclk1 (by decide +kernel) ?_ hu1 hg1
  intro v2 u2 hu2 ⟨b0, b1, b2, b3, _, hku2, lSt2, lSz2⟩ hclk2 hg2
  -- 3: `lgGuard` (`if SP <+ ntopics { raise EvmErr 2 }`), 0 ticks
  refine cdD_seq (c_used := 0 + (1 + 0) + (1 + 0)) (Ba := max 0 0)
    (R := fun u => u = u2 ∧ ∃ nt : BitVec 64, u.locals.lookup (nm "ntopics") = some (.val (.word nt)) ∧ nt.toNat ≤ 1024)
    (Inv.costP_of_cost (cost_ite (cost_raise _ _) cost_skip))
    (hoareG_ite
      (hoareG_raise fun _ _ _ _ _ h => by cases h)
      (hoareG_skip fun s _ ⟨hs, hc⟩ _ => by
        subst s
        obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
        have hlt := Struct.cmp_lower_false hxy
        have hE : u2.globals.lookup Struct.gEv = some (.val (.word e)) := AllocImpl.lookup_of_gword (gk_gword hfs hku2)
        have hxv : x = MemSafe.rd u2.memory (e + 16#64) := by simpa using (Struct.ev_evL hE hx).1
        have hsp := gk_sp hfs hku2
        exact ⟨rfl, y, hy, by rw [hxv] at hlt; exact le_trans hlt hsp⟩))
    hclk2 (by decide +kernel) ?_ hu2 hg2
  intro u2' hu2' ⟨hu2eq, nt, lNt2, hnt1024⟩ hclk2' hg2'
  subst hu2eq
  -- 4: `n = sat_word(size)`
  set N := Struct.satWordF b0 b1 b2 b3
  refine cdD_decCall (c_used := 0 + (1 + 0) + (1 + 0) + max 0 0) cost_sw
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.locals.lookup (nm "ntopics") = some (.val (.word nt)) ∧
      u.locals.lookup (nm "start") = some (wv [a0, a1, a2, a3]) ∧
      u.locals.lookup (nm "size") = some (wv [b0, b1, b2, b3]) ∧
      u.locals.lookup (nm "n") = some (.val (.word N)))
    (fun vs1 body1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 _ _ => by
      have hP := Struct.pure_sat_word (σ := σ) guestCtx_code vs1 body1 cal1 rs1 hl1
        (callEntryStateHOLFinite u2' cal1) hu2' rfl (.returned v1) (by rw [hres1]) (by simp [Good])
      have hdm := memaddrs_preserved (callEntryStateHOLFinite u2' cal1) body1
      have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite u2' cal1) body1
      rw [hres1] at hP hdm hbe; dsimp only at hP hdm hbe
      rw [evs_cons (by rw [ev_lv]; exact lSz2) evs_nil] at hvs1; cases hvs1
      obtain ⟨hm, hg, _, hv', hRv⟩ := hP; cases hv'; have := hRv b0 b1 b2 b3 rfl; subst this
      exact ⟨hK.congr 0 _ _ hku2 hm hg hdm hbe,
        by rw [lk_set_ne _ _ (by decide)]; exact lNt2,
        by rw [lk_set_ne _ _ (by decide)]; exact lSt2,
        by rw [lk_set_ne _ _ (by decide)]; exact lSz2, lk_set_self _ _ _⟩)
    hclk2' (by decide +kernel) ?_ hu2' hg2'
  intro vn u3 hu3 ⟨hku3, lNt3, lSt3, lSz3, lN3⟩ hclk3 hg3
  -- 5: `x = extend_memory_cost1(start, size)`
  set cur := fld u3.memory e 32
  obtain ⟨X1, X2, hCX⟩ : ∃ X1 X2, Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3 cur = (X1, X2) := ⟨_, _, rfl⟩
  refine cdD_decCall (c_used := 0 + (1 + 0) + (1 + 0) + max 0 0 + (1 + 0)) cost_emc1
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.memory = u3.memory ∧
      u.locals.lookup (nm "ntopics") = some (.val (.word nt)) ∧
      u.locals.lookup (nm "start") = some (wv [a0, a1, a2, a3]) ∧
      u.locals.lookup (nm "n") = some (.val (.word N)) ∧
      u.locals.lookup (nm "x") = some (wv [X1, X2]))
    (fun vs1 body1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 _ _ => by
      have hP := Struct.pure_extend_memory_cost1 (σ := σ) guestCtx_code vs1 body1 cal1 rs1 hl1
        (callEntryStateHOLFinite u3 cal1) hu3 rfl (.returned v1) (by rw [hres1]) (by simp [Good])
      have hdm := memaddrs_preserved (callEntryStateHOLFinite u3 cal1) body1
      have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite u3 cal1) body1
      rw [hres1] at hP hdm hbe; dsimp only at hP hdm hbe
      rw [evs_cons (by rw [ev_lv]; exact lSt3) (evs_cons (by rw [ev_lv]; exact lSz3) evs_nil)] at hvs1; cases hvs1
      have hE : (callEntryStateHOLFinite u3 cal1).globals.lookup Struct.gEv = some (.val (.word e)) :=
        AllocImpl.lookup_of_gword (s := callEntryStateHOLFinite u3 cal1) (by change gword u3 nmEv = some e; exact gk_gword hfs hku3)
      obtain ⟨hm, hg, _, hv', hRv⟩ := hP; cases hv'
      have hvv := hRv a0 a1 a2 a3 b0 b1 b2 b3 e rfl hE
      change v1 = wv [(Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3 cur).1, (Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3 cur).2] at hvv
      rw [hCX] at hvv; dsimp only at hvv; subst hvv
      exact ⟨hK.congr 0 _ _ hku3 hm hg hdm hbe, hm,
        by rw [lk_set_ne _ _ (by decide)]; exact lNt3,
        by rw [lk_set_ne _ _ (by decide)]; exact lSt3,
        by rw [lk_set_ne _ _ (by decide)]; exact lN3, lk_set_self _ _ _⟩)
    hclk3 (by decide +kernel) ?_ hu3 hg3
  intro vx u4 hu4 ⟨hku4, hm4, lNt4, lSt4, lN4, lX4⟩ hclk4 hg4
  -- 6: `dc = mul64x64(8, n)`
  set D0 : BitVec 64 := BitVec.ofNat 64 (8 * N.toNat)
  set D1 : BitVec 64 := BitVec.ofNat 64 (8 * N.toNat / 2 ^ 64)
  refine cdD_decCall (c_used := 0 + (1 + 0) + (1 + 0) + max 0 0 + (1 + 0) + (1 + 20)) cost_mul64
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.memory = u3.memory ∧
      u.locals.lookup (nm "ntopics") = some (.val (.word nt)) ∧
      u.locals.lookup (nm "start") = some (wv [a0, a1, a2, a3]) ∧
      u.locals.lookup (nm "n") = some (.val (.word N)) ∧
      u.locals.lookup (nm "x") = some (wv [X1, X2]) ∧
      u.locals.lookup (nm "dc") = some (wv [D0, D1]))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 _ _ => by
      have hP := Struct.pure_mul64x64 (σ := σ) guestCtx_code vs1 b1 cal1 rs1 hl1
        (callEntryStateHOLFinite u4 cal1) hu4 rfl (.returned v1) (by rw [hres1]) (by simp [Good])
      have hdm := memaddrs_preserved (callEntryStateHOLFinite u4 cal1) b1
      have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite u4 cal1) b1
      rw [hres1] at hP hdm hbe; dsimp only at hP hdm hbe
      rw [evs_cons (ev_cw _ 8) (evs_cons (by rw [ev_lv]; exact lN4) evs_nil)] at hvs1; cases hvs1
      obtain ⟨hm, hg, _, hv', hRv⟩ := hP; cases hv'
      have h8 : (8#64 : BitVec 64).toNat = 8 := rfl
      have := hRv 8#64 N rfl; rw [h8] at this; subst this
      exact ⟨hK.congr 0 _ _ hku4 hm hg hdm hbe, hm.trans hm4,
        by rw [lk_set_ne _ _ (by decide)]; exact lNt4,
        by rw [lk_set_ne _ _ (by decide)]; exact lSt4,
        by rw [lk_set_ne _ _ (by decide)]; exact lN4,
        by rw [lk_set_ne _ _ (by decide)]; exact lX4, lk_set_self _ _ _⟩)
    hclk4 (by decide +kernel) ?_ hu4 hg4
  intro vdc u5 hu5 ⟨hku5, hm5, lNt5, lSt5, lN5, lX5, lDc5⟩ hclk5 hg5
  -- 7: `cost = add_sat(375 + 375 * ntopics, x.0)`
  set cv1 := Struct.addSatF (375#64 + 375#64 * nt) X1
  refine cdD_decCall (c_used := 0 + (1 + 0) + (1 + 0) + max 0 0 + (1 + 0) + (1 + 20) + (1 + 0)) cost_as
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.memory = u3.memory ∧
      u.locals.lookup (nm "ntopics") = some (.val (.word nt)) ∧
      u.locals.lookup (nm "start") = some (wv [a0, a1, a2, a3]) ∧
      u.locals.lookup (nm "n") = some (.val (.word N)) ∧
      u.locals.lookup (nm "x") = some (wv [X1, X2]) ∧
      u.locals.lookup (nm "dc") = some (wv [D0, D1]) ∧
      u.locals.lookup (nm "cost") = some (.val (.word cv1)))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 _ _ => by
      have hP := Struct.pure_add_sat (σ := σ) guestCtx_code vs1 b1 cal1 rs1 hl1
        (callEntryStateHOLFinite u5 cal1) hu5 rfl (.returned v1) (by rw [hres1]) (by simp [Good])
      have hdm := memaddrs_preserved (callEntryStateHOLFinite u5 cal1) b1
      have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite u5 cal1) b1
      rw [hres1] at hP hdm hbe; dsimp only at hP hdm hbe
      have hc0 : ev u5 lgCost0 = some (.val (.word (375#64 + 375#64 * nt))) :=
        ev_add2 (ev_cw _ 375) (ev_mul2 (ev_cw _ 375) (by rw [ev_lv]; exact lNt5))
      have hx0 : ev u5 (Struct.rf 0 "x") = some (.val (.word X1)) := Struct.ev_wv_word lX5 (i := 0) (by simp)
      rw [evs_cons hc0 (evs_cons hx0 evs_nil)] at hvs1; cases hvs1
      obtain ⟨hm, hg, _, hv', hRv⟩ := hP; cases hv'; have := hRv _ _ rfl; subst this
      exact ⟨hK.congr 0 _ _ hku5 hm hg hdm hbe, hm.trans hm5,
        by rw [lk_set_ne _ _ (by decide)]; exact lNt5,
        by rw [lk_set_ne _ _ (by decide)]; exact lSt5,
        by rw [lk_set_ne _ _ (by decide)]; exact lN5,
        by rw [lk_set_ne _ _ (by decide)]; exact lX5,
        by rw [lk_set_ne _ _ (by decide)]; exact lDc5, lk_set_self _ _ _⟩)
    hclk5 (by decide +kernel) ?_ hu5 hg5
  intro vc1 u6 hu6 ⟨hku6, hm6, lNt6, lSt6, lN6, lX6, lDc6, lC6⟩ hclk6 hg6
  -- 8: `lgIte` (`if dc.1 != 0 { cost = wMax } else { cost = add_sat(cost, dc.0) }`)
  have hD1ev : ev u6 (Struct.rf 1 "dc") = some (.val (.word D1)) := Struct.ev_wv_word lDc6 (i := 1) (by simp)
  have hD0ev : ev u6 (Struct.rf 0 "dc") = some (.val (.word D0)) := Struct.ev_wv_word lDc6 (i := 0) (by simp)
  refine cdD_seq (c_used := 0 + (1 + 0) + (1 + 0) + max 0 0 + (1 + 0) + (1 + 20) + (1 + 0) + (1 + 0))
    (Ba := max 0 (1 + 0 + 0))
    (R := fun u => ∃ cv : BitVec 64, GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.memory = u3.memory ∧
      u.locals.lookup (nm "cost") = some (.val (.word cv)) ∧
      (∀ y, y ≠ nm "cost" → u.locals.lookup y = u6.locals.lookup y) ∧
      ((D1 ≠ 0 ∧ cv = Struct.wMax) ∨ (D1 = 0 ∧ cv = Struct.addSatF cv1 D0)))
    (Inv.costP_of_cost (cost_ite (cost_assign _ _ _) (cost_call cost_as (fun _ _ _ _ h => by cases h))))
    (hoareG_ite
      (hoareG_assign fun s _ ⟨hs, w, hw, hne⟩ v hv _ _ => by
        subst hs; rw [ev_cw] at hv; cases hv
        exact ⟨Struct.wMax, kok_loc hK hku6 _, hm6, lk_set_self _ _ _,
          fun y hy => lk_set_ne _ _ (Ne.symm hy), Or.inl ⟨(ne_zero_of_cmp (ev_cmp0 hD1ev hw)).1 hne, rfl⟩⟩)
      (hoareG_callA (k := .local) (x := nm "cost")
        (FunSpec.and (Struct.pure_add_sat guestCtx_code) (funSpec_dom (σ := σ) (nm "add_sat")))
        (fun s _ ⟨hs, hcond0⟩ vs hvs _ v st ⟨hR, hd, hbe⟩ _ _ _ => by
          subst hs
          rw [evs_cons (by rw [ev_lv]; exact lC6) (evs_cons hD0ev evs_nil)] at hvs; cases hvs
          obtain ⟨hm, hg, _, hv', hRv⟩ := hR (by simp [Good]); cases hv'
          have := hRv _ _ rfl; subst this
          exact ⟨Struct.addSatF cv1 D0, hK.congr 0 _ _ hku6 hm hg hd hbe, hm.trans hm6,
            lk_set_self _ _ _, fun y hy => lk_set_ne _ _ (Ne.symm hy),
            Or.inr ⟨(ne_zero_of_cmp (ev_cmp0 hD1ev hcond0)).2 rfl, rfl⟩⟩)
        (fun _ _ _ _ _ _ _ _ ⟨hR, _⟩ _ habn h0 => by cases h0)))
    hclk6 (by decide +kernel) ?_ hu6 hg6
  intro u7 hu7 ⟨cv, hku7, hm7, lC7, hlk7, hcases⟩ hclk7 hg7
  -- 9: `charge_gas(cost)` (`cv ≥ 375 ≥ 99`) → ghost-subtract `98` → `lg_topics`!
  have hc0n : (375#64 + 375#64 * nt).toNat = 375 + 375 * nt.toNat := by
    rw [BitVec.toNat_add, BitVec.toNat_mul, BitVec.toNat_ofNat]
    have h375 : 375 % 2 ^ 64 = 375 := by norm_num
    rw [h375, Nat.mod_eq_of_lt (a := 375 * nt.toNat) (by omega), Nat.mod_eq_of_lt (by omega)]
  have hcvge : 98 + 1 ≤ cv.toNat := by
    rcases hcases with ⟨-, rfl⟩ | ⟨-, rfl⟩
    · rw [Struct.wMax_toNat]; decide
    · have h1 : (375#64 + 375#64 * nt).toNat ≤ cv1.toNat := Struct.addSatF_ge (375#64 + 375#64 * nt) X1
      have h2 := Struct.addSatF_ge cv1 D0
      omega
  refine gk_charge_ghost (D := 98) hfs hPh hku7 hcvge (by decide) (by rw [ev_lv]; exact lC7)
    hclk7 (by decide +kernel) (fun Γu u' st pu _ hKst hloc hlt hmem => ?_) hu7 hg7
  have hD1z : D1 = 0 ∧ cv = Struct.addSatF cv1 D0 := by
    rcases hcases with ⟨_, hcv⟩ | h
    · exfalso; rw [hcv, Struct.wMax_toNat] at hlt; omega
    · exact h
  have hnn : N.toNat < 2 ^ 61 := by
    have hD := hD1z.1
    have h0 := congrArg BitVec.toNat hD
    rw [BitVec.toNat_ofNat] at h0
    have h64 : (2 : Nat) ^ 64 = 18446744073709551616 := by norm_num
    have h61 : (2 : Nat) ^ 61 = 2305843009213693952 := by norm_num
    have hltN := N.isLt
    have hz : (0 : BitVec 64).toNat = 0 := rfl
    rw [h64] at h0 hltN; rw [h61]; rw [hz] at h0; omega
  have hX1 : X1 ≠ Struct.wMax := fun h => by
    have h1 : cv1 = Struct.wMax := by dsimp only [cv1]; rw [h]; exact Struct.addSatF_max _
    have h2 := Struct.addSatF_ge cv1 D0
    rw [← hD1z.2, h1, Struct.wMax_toNat] at h2; omega
  obtain ⟨hc32, hcb⟩ := gk_memlen hfs hku3
  have hem : (Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3 cur).1 ≠ Struct.wMax := by rw [hCX]; exact hX1
  obtain ⟨h32, hltE, -⟩ := Struct.emc1_ok (cur := cur) hc32 hcb hem
  rw [hCX] at h32 hltE; dsimp only at h32 hltE
  have hmst : (fld st.memory e 32).toNat = cur.toNat := by rw [hmem, fld_charge32, hm7]
  have hXb : (fld st.memory e 32).toNat + X2.toNat ≤ 2 ^ 40 := by
    have h37 : (2 : Nat) ^ 37 ≤ 2 ^ 40 := by decide
    rw [hmst]; omega
  exact lg_topics hfs hKst (nt := nt) (nn := N) (X1 := X1) (X2 := X2) (A0 := a0) (A1 := a1) (A2 := a2) (A3 := a3)
    (by rw [hloc, hlk7 _ (by decide)]; exact lNt6)
    (by rw [hloc, hlk7 _ (by decide)]; exact lN6) hnn
    (by rw [hloc, hlk7 _ (by decide)]; exact lSt6)
    (by rw [hloc, hlk7 _ (by decide)]; exact lX6)
    h32 hXb (by omega) hnt1024

theorem op_extcodecopy_disj {M : Nat} (hM : M ≤ 30000002) :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "op_extcodecopy") vs = some (body, callee, rs) →
      ∀ s0, InCtx s0 guestCtx → s0.locals = callee →
        (∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s0 ∧ PreOpX guestC tEV tCK GP GR M vs s0 Γ) →
        Good (evaluateHOLFiniteState s0 body).1 →
        CheapOrDropD 98 B_pre s0 (evaluateHOLFiniteState s0 body).1 (evaluateHOLFiniteState s0 body).2 := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  intro vs body callee rs hlook s0 hs0 _ ⟨Γ0, hG0, ⟨⟨fs, hch0, hE0⟩, hΦM, _⟩, hJ0⟩ hg0
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_extcodecopy) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 545) (by decide +kernel)) ⟨_, rfl⟩
  rw [guestCtx_code] at hlook
  obtain ⟨rfl, -, -⟩ := lookupCode_zero hcode hlook
  rw [eceBody_eq] at hg0 ⊢
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  obtain ⟨p0, hp0, -⟩ := id hG0
  have hPh : Phi s0 < 2 ^ 64 := by omega
  have hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0 :=
    ⟨⟨hJ0, Γ0, p0, runT_refl hG0 hp0, hch0, hE0⟩, by omega, Or.inl rfl⟩
  have hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn]) (Γ0 := Γ0) (s0 := s0) (p0 := p0) (fs := fs)
  have hC := callSem_opsE (σ := σ) (Γ0 := Γ0) (s0 := s0) (p0 := p0) hfs
  unfold eceBody at hg0 ⊢
  -- 1: `av = stack_pop()`
  refine cdD_decCall (c_used := 0) cost_pop
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 _ hsh2 => by
      have hH := hl_call hK hC opsPfx_pop hk0 s0 hs0 rfl
        (by rw [eval_callD_ret' hs0 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
      rw [eval_callD_ret' hs0 hl1 hvs1 hclki hres1 hsh2] at hH
      exact kok_loc hK (hH.1.1 rfl) _)
    (by omega) (by decide +kernel) ?_ hs0 hg0
  intro av u1 hu1 hku1 hclk1 hg1
  -- 2: `addr = to_address_masked(av)`
  refine cdD_decCall (c_used := 0 + (1 + 0)) cost_tam
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 _ hsh2 => by
      have hH := hl_call hK hC opsPfx_tam hku1 u1 hu1 rfl
        (by rw [eval_callD_ret' hu1 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
      rw [eval_callD_ret' hu1 hl1 hvs1 hclki hres1 hsh2] at hH
      have hRv := tam_spec (σ := σ) vs1 b1 cal1 rs1 hl1 (callEntryStateHOLFinite u1 cal1) hu1 rfl (.returned v1) (by rw [hres1])
      obtain ⟨G, hG', rfl⟩ := hRv (by simp [Good]) v1 rfl
      have hGu1 : gword u1 nmEv = some e := gk_gword hfs hku1
      have hGG : e = G := (Option.some.inj (hG'.symm.trans hGu1)).symm
      subst hGG
      exact ⟨kok_loc hK (hH.1.1 rfl) _, lk_set_self _ _ _⟩)
    hclk1 (by decide +kernel) ?_ hu1 hg1
  intro addr u2 hu2 ⟨hku2, lA2⟩ hclk2 hg2
  -- 3-5: `mstart`, `cstart`, `size` pops
  refine cdD_decCall (c_used := 0 + (1 + 0) + (1 + 9)) cost_pop
    (R := fun v u => ∃ a0 a1 a2 a3 : BitVec 64, v = wv [a0, a1, a2, a3] ∧
      GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))) ∧
      u.locals.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 hsh1 hsh2 => by
      obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' hsh1; obtain ⟨a0, a1, a2, a3, rfl⟩ := Struct.wv4 hws
      have hH := hl_call hK hC opsPfx_pop hku2 u2 hu2 rfl
        (by rw [eval_callD_ret' hu2 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
      rw [eval_callD_ret' hu2 hl1 hvs1 hclki hres1 hsh2] at hH
      exact ⟨a0, a1, a2, a3, rfl, kok_loc hK (hH.1.1 rfl) _,
        by rw [lk_set_ne _ _ (by decide), hH.2 rfl]; exact lA2, lk_set_self _ _ _⟩)
    hclk2 (by decide +kernel) ?_ hu2 hg2
  intro vm u3 hu3 ⟨a0, a1, a2, a3, _, hku3, lA3, lMs3⟩ hclk3 hg3
  refine cdD_decCall (c_used := 0 + (1 + 0) + (1 + 9) + (1 + 0)) cost_pop
    (R := fun v u => ∃ d0 d1 d2 d3 : BitVec 64, v = wv [d0, d1, d2, d3] ∧
      GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))) ∧
      u.locals.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]) ∧
      u.locals.lookup (nm "cstart") = some (wv [d0, d1, d2, d3]))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 hsh1 hsh2 => by
      obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' hsh1; obtain ⟨d0, d1, d2, d3, rfl⟩ := Struct.wv4 hws
      have hH := hl_call hK hC opsPfx_pop hku3 u3 hu3 rfl
        (by rw [eval_callD_ret' hu3 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
      rw [eval_callD_ret' hu3 hl1 hvs1 hclki hres1 hsh2] at hH
      exact ⟨d0, d1, d2, d3, rfl, kok_loc hK (hH.1.1 rfl) _,
        by rw [lk_set_ne _ _ (by decide), hH.2 rfl]; exact lA3,
        by rw [lk_set_ne _ _ (by decide), hH.2 rfl]; exact lMs3, lk_set_self _ _ _⟩)
    hclk3 (by decide +kernel) ?_ hu3 hg3
  intro vc u4 hu4 ⟨d0, d1, d2, d3, _, hku4, lA4, lMs4, lCs4⟩ hclk4 hg4
  refine cdD_decCall (c_used := 0 + (1 + 0) + (1 + 9) + (1 + 0) + (1 + 0)) cost_pop
    (R := fun v u => ∃ b0 b1 b2 b3 : BitVec 64, v = wv [b0, b1, b2, b3] ∧
      GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))) ∧
      u.locals.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]) ∧
      u.locals.lookup (nm "cstart") = some (wv [d0, d1, d2, d3]) ∧
      u.locals.lookup (nm "size") = some (wv [b0, b1, b2, b3]))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 hsh1 hsh2 => by
      obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' hsh1; obtain ⟨b0, b1, b2, b3, rfl⟩ := Struct.wv4 hws
      have hH := hl_call hK hC opsPfx_pop hku4 u4 hu4 rfl
        (by rw [eval_callD_ret' hu4 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
      rw [eval_callD_ret' hu4 hl1 hvs1 hclki hres1 hsh2] at hH
      exact ⟨b0, b1, b2, b3, rfl, kok_loc hK (hH.1.1 rfl) _,
        by rw [lk_set_ne _ _ (by decide), hH.2 rfl]; exact lA4,
        by rw [lk_set_ne _ _ (by decide), hH.2 rfl]; exact lMs4,
        by rw [lk_set_ne _ _ (by decide), hH.2 rfl]; exact lCs4, lk_set_self _ _ _⟩)
    hclk4 (by decide +kernel) ?_ hu4 hg4
  intro vsz u5 hu5 ⟨b0, b1, b2, b3, _, hku5, lA5, lMs5, lCs5, lSz5⟩ hclk5 hg5
  -- 6: `n = sat_word(size)`
  set N := Struct.satWordF b0 b1 b2 b3
  refine cdD_decCall (c_used := 0 + (1 + 0) + (1 + 9) + (1 + 0) + (1 + 0) + (1 + 0)) cost_sw
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))) ∧
      u.locals.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]) ∧
      u.locals.lookup (nm "cstart") = some (wv [d0, d1, d2, d3]) ∧
      u.locals.lookup (nm "size") = some (wv [b0, b1, b2, b3]) ∧
      u.locals.lookup (nm "n") = some (.val (.word N)))
    (fun vs1 body1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 _ _ => by
      have hP := Struct.pure_sat_word (σ := σ) guestCtx_code vs1 body1 cal1 rs1 hl1
        (callEntryStateHOLFinite u5 cal1) hu5 rfl (.returned v1) (by rw [hres1]) (by simp [Good])
      have hdm := memaddrs_preserved (callEntryStateHOLFinite u5 cal1) body1
      have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite u5 cal1) body1
      rw [hres1] at hP hdm hbe; dsimp only at hP hdm hbe
      rw [evs_cons (by rw [ev_lv]; exact lSz5) evs_nil] at hvs1; cases hvs1
      obtain ⟨hm, hg, _, hv', hRv⟩ := hP; cases hv'; have := hRv b0 b1 b2 b3 rfl; subst this
      exact ⟨hK.congr 0 _ _ hku5 hm hg hdm hbe,
        by rw [lk_set_ne _ _ (by decide)]; exact lA5,
        by rw [lk_set_ne _ _ (by decide)]; exact lMs5,
        by rw [lk_set_ne _ _ (by decide)]; exact lCs5,
        by rw [lk_set_ne _ _ (by decide)]; exact lSz5, lk_set_self _ _ _⟩)
    hclk5 (by decide +kernel) ?_ hu5 hg5
  intro vn u6 hu6 ⟨hku6, lA6, lMs6, lCs6, lSz6, lN6⟩ hclk6 hg6
  -- 7: `w = words_of(n)`
  set W := Struct.wordsOfF N
  refine cdD_decCall (c_used := 0 + (1 + 0) + (1 + 9) + (1 + 0) + (1 + 0) + (1 + 0) + (1 + 0)) cost_wo
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))) ∧
      u.locals.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]) ∧
      u.locals.lookup (nm "cstart") = some (wv [d0, d1, d2, d3]) ∧
      u.locals.lookup (nm "size") = some (wv [b0, b1, b2, b3]) ∧
      u.locals.lookup (nm "n") = some (.val (.word N)) ∧
      u.locals.lookup (nm "w") = some (.val (.word W)))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 _ _ => by
      have hP := Struct.pure_words_of (σ := σ) guestCtx_code vs1 b1 cal1 rs1 hl1
        (callEntryStateHOLFinite u6 cal1) hu6 rfl (.returned v1) (by rw [hres1]) (by simp [Good])
      have hdm := memaddrs_preserved (callEntryStateHOLFinite u6 cal1) b1
      have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite u6 cal1) b1
      rw [hres1] at hP hdm hbe; dsimp only at hP hdm hbe
      rw [evs_cons (by rw [ev_lv]; exact lN6) evs_nil] at hvs1; cases hvs1
      obtain ⟨hm, hg, _, hv', hRv⟩ := hP; cases hv'; have := hRv N rfl; subst this
      exact ⟨hK.congr 0 _ _ hku6 hm hg hdm hbe,
        by rw [lk_set_ne _ _ (by decide)]; exact lA6,
        by rw [lk_set_ne _ _ (by decide)]; exact lMs6,
        by rw [lk_set_ne _ _ (by decide)]; exact lCs6,
        by rw [lk_set_ne _ _ (by decide)]; exact lSz6,
        by rw [lk_set_ne _ _ (by decide)]; exact lN6, lk_set_self _ _ _⟩)
    hclk6 (by decide +kernel) ?_ hu6 hg6
  intro vw u7 hu7 ⟨hku7, lA7, lMs7, lCs7, lSz7, lN7, lW7⟩ hclk7 hg7
  -- 8: `x = extend_memory_cost1(mstart, size)`
  set cur := fld u7.memory e 32
  obtain ⟨X1, X2, hCX⟩ : ∃ X1 X2, Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3 cur = (X1, X2) := ⟨_, _, rfl⟩
  refine cdD_decCall (c_used := 0 + (1 + 0) + (1 + 9) + (1 + 0) + (1 + 0) + (1 + 0) + (1 + 0) + (1 + 2)) cost_emc1
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      fld u.memory e 32 = cur ∧
      u.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))) ∧
      u.locals.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]) ∧
      u.locals.lookup (nm "cstart") = some (wv [d0, d1, d2, d3]) ∧
      u.locals.lookup (nm "n") = some (.val (.word N)) ∧
      u.locals.lookup (nm "w") = some (.val (.word W)) ∧
      u.locals.lookup (nm "x") = some (wv [X1, X2]))
    (fun vs1 body1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 _ _ => by
      have hP := Struct.pure_extend_memory_cost1 (σ := σ) guestCtx_code vs1 body1 cal1 rs1 hl1
        (callEntryStateHOLFinite u7 cal1) hu7 rfl (.returned v1) (by rw [hres1]) (by simp [Good])
      have hdm := memaddrs_preserved (callEntryStateHOLFinite u7 cal1) body1
      have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite u7 cal1) body1
      rw [hres1] at hP hdm hbe; dsimp only at hP hdm hbe
      rw [evs_cons (by rw [ev_lv]; exact lMs7) (evs_cons (by rw [ev_lv]; exact lSz7) evs_nil)] at hvs1; cases hvs1
      have hE : (callEntryStateHOLFinite u7 cal1).globals.lookup Struct.gEv = some (.val (.word e)) :=
        AllocImpl.lookup_of_gword (s := callEntryStateHOLFinite u7 cal1) (by change gword u7 nmEv = some e; exact gk_gword hfs hku7)
      obtain ⟨hm, hg, _, hv', hRv⟩ := hP; cases hv'
      have hvv := hRv a0 a1 a2 a3 b0 b1 b2 b3 e rfl hE
      change v1 = wv [(Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3 cur).1, (Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3 cur).2] at hvv
      rw [hCX] at hvv; dsimp only at hvv; subst hvv
      exact ⟨hK.congr 0 _ _ hku7 hm hg hdm hbe, by show MemSafe.rd st1.memory (e + 32#64) = cur; rw [hm]; rfl,
        by rw [lk_set_ne _ _ (by decide)]; exact lA7,
        by rw [lk_set_ne _ _ (by decide)]; exact lMs7,
        by rw [lk_set_ne _ _ (by decide)]; exact lCs7,
        by rw [lk_set_ne _ _ (by decide)]; exact lN7,
        by rw [lk_set_ne _ _ (by decide)]; exact lW7, lk_set_self _ _ _⟩)
    hclk7 (by decide +kernel) ?_ hu7 hg7
  intro vx u8 hu8 ⟨hku8, hm32_8, lA8, lMs8, lCs8, lN8, lW8, lX8⟩ hclk8 hg8
  -- 9: `acc = access_gas_cost(addr)` (`507` ticks via `M6.WarmDelegG.access_gas_cost_G`!)
  refine cdD_decCallP (c_used := 0 + (1 + 0) + (1 + 9) + (1 + 0) + (1 + 0) + (1 + 0) + (1 + 0) + (1 + 2) + (1 + 20))
    M6.WarmDelegG.access_gas_cost_G
    (fun vs1 cal1 hvs1 => any1_reqOK_gk hku8 rfl hvs1 cal1)
    (R := fun _ u => ∃ A : BitVec 64, (A = 100#64 ∨ A = 3000#64) ∧
      GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      fld u.memory e 32 = cur ∧
      u.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))) ∧
      u.locals.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]) ∧
      u.locals.lookup (nm "cstart") = some (wv [d0, d1, d2, d3]) ∧
      u.locals.lookup (nm "n") = some (.val (.word N)) ∧
      u.locals.lookup (nm "w") = some (.val (.word W)) ∧
      u.locals.lookup (nm "x") = some (wv [X1, X2]) ∧
      u.locals.lookup (nm "acc") = some (.val (.word A)))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 _ hsh2 => by
      have hS := sumSpecA_relX (tabJL_guestR (σ := σ) _ _ _ ece_agc_mem)
        vs1 b1 cal1 rs1 hl1 (callEntryStateHOLFinite u8 cal1) hu8 rfl (.returned v1) (by rw [hres1])
      have hfk := ece_agc_fp (σ := σ) vs1 b1 cal1 rs1 hl1 (callEntryStateHOLFinite u8 cal1) hu8 rfl (.returned v1) (by rw [hres1])
      rw [hres1] at hS hfk; dsimp only at hS hfk
      obtain ⟨hku9, hsl9⟩ := gk_plainAK hF hfs (fun g h => h) ece_opsE_agc hku8 hvs1
        (fun _ _ _ _ _ => argsOK_any (by simp) (by simp [Struct.evs_len1 hvs1]))
        hS (hfk (by simp [Good]) (not_abortive_ret _)) (by simp [Good]) (not_abortive_ret _)
      have hRv := agc_spec (σ := σ) vs1 b1 cal1 rs1 hl1 (callEntryStateHOLFinite u8 cal1) hu8 rfl (.returned v1) (by rw [hres1])
      have hv1 := hRv (by simp [Good]) v1 rfl
      have h32' : fld st1.memory e 32 = cur := (hsl9 4 ece_4_prot ece_4_agc).trans hm32_8
      rcases hv1 with rfl | rfl
      · exact ⟨100#64, Or.inl rfl, hK.congr 0 _ _ hku9 rfl rfl rfl rfl, h32',
          by rw [lk_set_ne _ _ (by decide)]; exact lA8,
          by rw [lk_set_ne _ _ (by decide)]; exact lMs8,
          by rw [lk_set_ne _ _ (by decide)]; exact lCs8,
          by rw [lk_set_ne _ _ (by decide)]; exact lN8,
          by rw [lk_set_ne _ _ (by decide)]; exact lW8,
          by rw [lk_set_ne _ _ (by decide)]; exact lX8, lk_set_self _ _ _⟩
      · exact ⟨3000#64, Or.inr rfl, hK.congr 0 _ _ hku9 rfl rfl rfl rfl, h32',
          by rw [lk_set_ne _ _ (by decide)]; exact lA8,
          by rw [lk_set_ne _ _ (by decide)]; exact lMs8,
          by rw [lk_set_ne _ _ (by decide)]; exact lCs8,
          by rw [lk_set_ne _ _ (by decide)]; exact lN8,
          by rw [lk_set_ne _ _ (by decide)]; exact lW8,
          by rw [lk_set_ne _ _ (by decide)]; exact lX8, lk_set_self _ _ _⟩)
    hclk8 (by decide +kernel) ?_ hu8 hg8
  intro vacc u9 hu9 ⟨A, hA, hku9, hm32_9, lA9, lMs9, lCs9, lN9, lW9, lX9, lAc9⟩ hclk9 hg9
  -- 10: `cost = add_sat(acc + 100 + 3 * w, x.0)`
  set cv := Struct.addSatF (A + (100#64 + 3#64 * W)) X1
  refine cdD_decCall (c_used := 0 + (1 + 0) + (1 + 9) + (1 + 0) + (1 + 0) + (1 + 0) + (1 + 0) + (1 + 2) + (1 + 20) + (1 + M6.WarmDelegG.bAgcG))
    cost_as
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      fld u.memory e 32 = cur ∧
      u.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))) ∧
      u.locals.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]) ∧
      u.locals.lookup (nm "cstart") = some (wv [d0, d1, d2, d3]) ∧
      u.locals.lookup (nm "n") = some (.val (.word N)) ∧
      u.locals.lookup (nm "x") = some (wv [X1, X2]) ∧
      u.locals.lookup (nm "acc") = some (.val (.word A)) ∧
      u.locals.lookup (nm "cost") = some (.val (.word cv)))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 _ _ => by
      have hP := Struct.pure_add_sat (σ := σ) guestCtx_code vs1 b1 cal1 rs1 hl1
        (callEntryStateHOLFinite u9 cal1) hu9 rfl (.returned v1) (by rw [hres1]) (by simp [Good])
      have hdm := memaddrs_preserved (callEntryStateHOLFinite u9 cal1) b1
      have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite u9 cal1) b1
      rw [hres1] at hP hdm hbe; dsimp only at hP hdm hbe
      have hcost : ev u9 eceCostE = some (.val (.word (A + (100#64 + 3#64 * W)))) :=
        ev_add3 (by rw [ev_lv]; exact lAc9) (ev_cw _ 100) (ev_mul2 (ev_cw _ 3) (by rw [ev_lv]; exact lW9))
      have hx0 : ev u9 (Struct.rf 0 "x") = some (.val (.word X1)) := Struct.ev_wv_word lX9 (i := 0) (by simp)
      rw [evs_cons hcost (evs_cons hx0 evs_nil)] at hvs1; cases hvs1
      obtain ⟨hm, hg, _, hv', hRv⟩ := hP; cases hv'; have := hRv _ _ rfl; subst this
      exact ⟨hK.congr 0 _ _ hku9 hm hg hdm hbe, by show MemSafe.rd st1.memory (e + 32#64) = cur; rw [hm]; exact hm32_9,
        by rw [lk_set_ne _ _ (by decide)]; exact lA9,
        by rw [lk_set_ne _ _ (by decide)]; exact lMs9,
        by rw [lk_set_ne _ _ (by decide)]; exact lCs9,
        by rw [lk_set_ne _ _ (by decide)]; exact lN9,
        by rw [lk_set_ne _ _ (by decide)]; exact lX9,
        by rw [lk_set_ne _ _ (by decide)]; exact lAc9, lk_set_self _ _ _⟩)
    hclk9 (by decide +kernel) ?_ hu9 hg9
  intro vcst u10 hu10 ⟨hku10, hm32_10, lA10, lMs10, lCs10, lN10, lX10, lAc10, lC10⟩ hclk10 hg10
  -- 11: `charge_gas(cost)` (`cv ≥ 200 ≥ 99`) → ghost-subtract `98` → `Ece` suffix!
  have hge200 : 98 + 1 ≤ cv.toNat := by have : 200 ≤ cv.toNat := ece_cost_ge200 A W X1 hA (wordsOfF_lt N); omega
  refine gk_charge_ghost (D := 98) hfs hPh hku10 hge200 (by decide) (by rw [ev_lv]; exact lC10)
    hclk10 (by decide +kernel) (fun Γu u' st pu _ hKst hloc hlt hmem => ?_) hu10 hg10
  obtain ⟨hc32, hcb⟩ := gk_memlen hfs hku10
  have hne : X1 ≠ Struct.wMax := fun h => by
    have : cv = Struct.wMax := by dsimp only [cv]; rw [h]; exact Struct.addSatF_max _
    rw [this, Struct.wMax_toNat] at hlt; omega
  have hem : (Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3 cur).1 ≠ Struct.wMax := by rw [hCX]; exact hne
  obtain ⟨h32, hltE, hrng⟩ := Struct.emc1_ok (cur := cur) (by rw [← hm32_10]; exact hc32) (by rw [← hm32_10]; exact hcb) hem
  rw [hCX] at h32 hltE hrng; dsimp only at h32 hltE hrng
  have hmt : fld st.memory e 32 = cur := by rw [hmem, fld_charge32]; exact hm32_10
  have lA_st : st.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))) := by rw [hloc]; exact lA10
  have lAc_st : st.locals.lookup (nm "acc") = some (.val (.word A)) := by rw [hloc]; exact lAc10
  have lX_st : st.locals.lookup (nm "x") = some (wv [X1, X2]) := by rw [hloc]; exact lX10
  have lMs_st : st.locals.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]) := by rw [hloc]; exact lMs10
  have lCs_st : st.locals.lookup (nm "cstart") = some (wv [d0, d1, d2, d3]) := by rw [hloc]; exact lCs10
  have lN_st : st.locals.lookup (nm "n") = some (.val (.word N)) := by rw [hloc]; exact lN10
  have hK' := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn]) (Γ0 := Γu) (s0 := u') (p0 := pu) (fs := fs)
  refine hoareG_gkCallAK (gw := [Hooks.gJn]) (args := [lv (nm "addr"), lv (nm "acc")])
    wam_mem wam_fp hfs opsBE_wam (fun g h => h) hKst
    (fun vs hvs Γ1 p1 hrun hch _ => ece_addr_argsOK2 hfs lA_st lAc_st hvs hrun hch) ?_
  intro t' hl' hKt' hsl'
  have hmemw : fld t'.memory e 32 = cur := (hsl' 4 ece_4_prot ece_4_ga).trans hmt
  refine hoareG_gkEm hfs (P := fun s => s = t') (d := cv.toNat - 98) (X := X2) ?_ ?_
  · intro s hs; subst hs
    have h37 : (2 : Nat) ^ 37 ≤ 2 ^ 40 := by decide
    refine ⟨hKt', Struct.ev_wv_word (by rw [hl']; exact lX_st) (i := 1) (by simp), h32, ?_⟩
    rw [hmemw]; omega
  refine hoareG_pt fun t'' ⟨s, hs, hl'', hKt'', hlen, _⟩ => ?_
  subst hs
  have lA'' : t''.locals.lookup (nm "addr") = some (.val (.word (e + 240#64))) := by rw [hl'', hl']; exact lA_st
  refine hoareG_gkDecAK (gw := [Hooks.gJn]) (args := [lv (nm "addr")])
    eoc_mem eoc_fp hfs opsBE_eoc (fun g h => h) hKt''
    (fun vs hvs Γ1 p1 hrun hch _ => addr_argsOK1 hfs lA'' hvs hrun hch) ?_
  intro t4 hKt4 hsl4 v4 _
  have hmem4 : fld t4.memory e 32 = fld t''.memory e 32 := hsl4 4 ece_4_prot ece_4_eoc
  refine hoareG_pt fun V hV => ?_
  have hnV : ev V (lv (nm "n")) = some (.val (.word N)) := by
    rw [ev_lv, lk_step hV (by decide), hl'', hl']; exact lN_st
  have hmsV : ev V (lv (nm "mstart")) = some (wv [a0, a1, a2, a3]) := by
    rw [ev_lv, lk_step hV (by decide), hl'', hl']; exact lMs_st
  have hcsV : ev V (lv (nm "cstart")) = some (wv [d0, d1, d2, d3]) := by
    rw [ev_lv, lk_step hV (by decide), hl'', hl']; exact lCs_st
  have hK1 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γu u' pu fs 1 V := by
    rw [hV]; exact hK'.congr _ _ _ (hK'.mono _ 1 _ hKt4 (by omega)) rfl rfl rfl rfl
  have hlenV : (fld V.memory e 32).toNat = cur.toNat + X2.toNat := by
    have : V.memory = t4.memory := by rw [hV]; rfl
    rw [this, hmem4, hlen, hmemw]
  refine hoareG_seq (R := GQ (GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γu u' pu fs) true)
    (hoareG_ite ?_ ?_) (fun _ _ _ _ _ h => h)
    (hoareG_pt fun t5 ht5 => gc_sound hK' (callSem_gE hfs) _ true true cfbTail_gc t5 (ht5.1 rfl))
  · refine hoareG_pt fun t5 ⟨ht5, w, hw, hw0⟩ => ?_
    rw [ht5] at hw ⊢
    rw [Struct.cmp_ne_val hnV (ev_cw _ 0)] at hw; cases hw
    have hN : N ≠ 0 := fun h0 => by simp [h0] at hw0
    have hsum := hrng (iz_of_sat hN)
    refine hoareG_kPure (Struct.pure_sat_word guestCtx_code)
      fun v hv vs hvs _ _ st11 hm8 hg8 hd8 hbe8 hRv8 _ => ?_
    subst hv
    rw [evs_cons hmsV evs_nil] at hvs; cases hvs
    have := hRv8 a0 a1 a2 a3 rfl; subst this
    have hK8 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γu u' pu fs 1 st11 :=
      hK'.congr _ _ _ hK1 hm8 hg8 hd8 hbe8
    refine hoareG_kPure (Struct.pure_sat_word guestCtx_code)
      fun v2' hv2 vs9 hvs9 _ _ st12 hm9 hg9 hd9 hbe9 hRv9 _ => ?_
    have hcsV2 : ev v2' (lv (nm "cstart")) = some (wv [d0, d1, d2, d3]) := by
      rw [ev_step hv2 (by decide)]; exact hcsV
    rw [evs_cons hcsV2 evs_nil] at hvs9; cases hvs9
    have := hRv9 d0 d1 d2 d3 rfl; subst this
    have hK9 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γu u' pu fs 1 st12 :=
      hK'.congr _ _ _ (kc_kj_step hv2 hK8) hm9 hg9 hd9 hbe9
    have hmm : st12.memory = v.memory := hm9.trans (by rw [hv2]; exact hm8)
    refine hoareG_end_skip ?_
    refine hoareG_gkSumm hfs (sg := Helpers.sigBufferRead) rfl
      (Helpers.summ_buffer_read Hooks.guestHooksR_lawful Helpers.tagSlots_guestC guestCtx_code
        (Rec.foldOK_guestR (σ := σ)).hal) br_fp (d := 1) ?_ ?_
    · intro u hu; subst hu
      refine ⟨kc_kj_step rfl hK9, fun vs hvs Γ1 p1 hG hp hch => ?_⟩
      refine argsOK_brMem hfs hG hp hch (S := Struct.satWordF a0 a1 a2 a3) (N := N) (a3 := lv (nm "n")) ?_ ?_ ?_ hvs
      · exact (ev_step (y := nm "cs") (x := nm "ms") rfl (by decide)).trans (ev_self hv2)
      · exact (ev_step (y := nm "cs") (x := nm "n") rfl (by decide)).trans ((ev_step hv2 (by decide)).trans hnV)
      · show _ ≤ (fld st12.memory e 32).toNat; rw [hmm, hlenV]; omega
    · exact hoareG_skip fun _ _ ⟨_, _, _, hK, _⟩ => ⟨fun _ => hK, fun _ hr => by cases hr⟩
  · exact hoareG_skip fun _ _ ⟨hs, _⟩ => ⟨fun _ => hs ▸ hK1, fun _ hr => by cases hr⟩

end InitECandidate.Solver.M6

#print axioms InitECandidate.Solver.M6.op_selfbalance_disj
#print axioms InitECandidate.Solver.M6.op_tload_disj
#print axioms InitECandidate.Solver.M6.op_tstore_disj
#print axioms InitECandidate.Solver.M6.op_balance_disj
#print axioms InitECandidate.Solver.M6.op_extcodesize_disj
#print axioms InitECandidate.Solver.M6.op_extcodehash_disj
#print axioms InitECandidate.Solver.M6.op_keccak_disj
#print axioms InitECandidate.Solver.M6.op_log_disj
#print axioms InitECandidate.Solver.M6.op_extcodecopy_disj
