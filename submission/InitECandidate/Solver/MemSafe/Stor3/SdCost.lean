import InitECandidate.Solver.MemSafe.Stor3.Etl
import InitECandidate.Solver.MemSafe.Stor3.Final
import InitECandidate.Solver.Dst.Me
import InitECandidate.Solver.MemSafe.Frames.HC
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Band3.GetAcctFast
import InitECandidate.Solver.M6.GetAcctG

/-!
# `op_selfdestruct` under `G`: the cost

The memory-safety proof of `op_selfdestruct` (`j_op_selfdestruct`, built from the `HL` step lemmas)
is paired with its cost (`HC = HoareG ∧ CostP`). Each step lemma gets a twin: a call priced from the
table takes `hc_cost` over the existing Hoare lemma, and the continuations (`decCall`, `dec`, `seq`,
`ite`) carry the cost of the rest. `move_ether` is priced under `G` (`Dst.me_cost`), its
precondition (`G`, the arguments, `ReqOK meCaps`) taken from the tracker `GK` at the call.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.MemSafe.Stor3
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.Spec.Mpt.Leaves (ev_load1_inv' ev_add2_inv')

variable {σ : Type}

open Lean Elab Tactic Meta in
/-- Moves the goals of type `Nat` (cost bounds still to be fixed by unification) behind the others. -/
elab "defer_nats" : tactic => do
  let gs ← getGoals
  let mut a : Array MVarId := #[]
  let mut b : Array MVarId := #[]
  for g in gs do
    if ← g.isAssigned then continue
    let t ← instantiateMVars (← g.getType)
    if t.isConstOf ``Nat then b := b.push g else a := a.push g
  setGoals (a ++ b).toList

/-- `refine'` with the open cost bounds deferred. -/
macro "rfn " e:term : tactic => `(tactic| (refine' $e; defer_nats))

/-- A callee's table price. -/
theorem tcost (f : MlS) (h : (Walk.hFind23 f).isSome = true) :
    CalleeCost σ guestCtx f ((Walk.hFind23 f).getD 0) := by
  cases hh : Walk.hFind23 f with
  | none => rw [hh] at h; cases h
  | some B => exact Walk.hFind23_cost hh

theorem hcD {P : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop} {f : MlS}
    {args : List (ExpHOL 64)} (h : HoareG σ guestCtx P (callD f args) Q)
    (hs : (Walk.hFind23 f).isSome = true) :
    HC σ guestCtx P (callD f args) Q (1 + (Walk.hFind23 f).getD 0 + 0) :=
  hc_cost h (cost_call (tcost f hs) (fun _ _ _ _ h => by cases h))

theorem hcA {P : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop} {f x : MlS}
    {args : List (ExpHOL 64)} (h : HoareG σ guestCtx P (.call (some (some (.local, x), none)) f args) Q)
    (hs : (Walk.hFind23 f).isSome = true) :
    HC σ guestCtx P (.call (some (some (.local, x), none)) f args) Q (1 + (Walk.hFind23 f).getD 0 + 0) :=
  hc_cost h (cost_call (tcost f hs) (fun _ _ _ _ h => by cases h))

theorem hcA_cc {P : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop} {f x : MlS}
    {args : List (ExpHOL 64)} {B : Nat}
    (h : HoareG σ guestCtx P (.call (some (some (.local, x), none)) f args) Q)
    (hcc : CalleeCost σ guestCtx f B) :
    HC σ guestCtx P (.call (some (some (.local, x), none)) f args) Q (1 + B + 0) :=
  hc_cost h (cost_call hcc (fun _ _ _ _ h => by cases h))

section twins
variable {X : Ctx 64} {E : GEnv} {K : Nat → State σ → Prop}

theorem hcl_seq_last {p q : ProgHOL 64} {b1 b' : Bool} {u0 : State σ} {Bp Bq : Nat}
    (hp : HC σ X (fun t => t = u0) p (HL K b1 u0.locals) Bp)
    (hq : ∀ u : State σ, K (bd b1) u → u.locals = u0.locals →
      HC σ X (fun t => t = u) q (GQ K b') Bq) :
    HC σ X (fun t => t = u0) (p.seq q) (GQ K b') (Bp + Bq) :=
  hc_seq (R := HL K b1 u0.locals) hp (fun r t _ hr _ h => ⟨fun h0 => absurd h0 hr, h.1.2⟩)
    (hc_pt fun u hu => hq u (hu.1.1 rfl) (hu.2 rfl))

theorem hcl_ite' {c : ExpHOL 64} {p q : ProgHOL 64} {b : Bool} {u0 : State σ} {l : Locs}
    {Bp Bq : Nat}
    (hp : HC σ X (fun t => t = u0) p (HL K b l) Bp) (hq : HC σ X (fun t => t = u0) q (HL K b l) Bq) :
    HC σ X (fun t => t = u0) (.ite c p q) (HL K b l) (max Bp Bq) :=
  hc_ite (hc_conseq hp (fun _ _ h => h.1) (fun _ _ _ _ h => h))
    (hc_conseq hq (fun _ _ h => h.1) (fun _ _ _ _ h => h))

theorem hcl_dec (hK : KOK K) {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {p : ProgHOL 64} {b' : Bool}
    {u0 : State σ} {B : Nat}
    (hcont : ∀ v : ValueHOL 64, ev u0 e = some v → shapeEqHOL sh (shapeOfHOLExact v) = true →
      HC σ X (fun s => s = setVarHOLFinite n v u0) p (GQ K b') B) :
    HC σ X (fun t => t = u0) (.dec n sh e p) (GQ K b') B :=
  hc_dec fun s _ hs v hv hsh => by
    subst hs
    exact hc_conseq (hcont v hv hsh) (fun _ _ h => h) fun r t _ _ hq => gq_loc hK hq _

theorem hcl_decCall {rn f : MlS} {Bf Bk : Nat} (cf : CalleeCost σ X f Bf) (hK : KOK K)
    (hC : CallSem σ X E K) {b b1 b' : Bool}
    {sh : ShapeHOL} {args : List (ExpHOL 64)} {p : ProgHOL 64}
    (h : callCl E b f args = some b1) {u0 : State σ} (hu : K (bd b) u0)
    (hcont : ∀ t : State σ, K (bd b1) t → t.locals = u0.locals → ∀ v : ValueHOL 64,
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      HC σ X (fun s => s = setVarHOLFinite rn v t) p (GQ K b') Bk) :
    HC σ X (fun t => t = u0) (.decCall rn sh f args p) (GQ K b') (1 + Bf + Bk) := by
  obtain ⟨R, hf, hstep⟩ := hC b b1 f args h
  refine hc_decCall (Pre := fun _ _ => True) hf (Inv.calleeCostP_of_calleeCost cf)
    (fun _ _ _ _ _ _ => trivial) ?_ ?_
  · intro s _ hs vs hvs callee v st hR _ hsh
    subst hs
    have hk := hstep _ hu vs hvs callee _ st hR (by simp [Good]) (not_abortive_ret v)
    exact hc_conseq (hcont { st with locals := s.locals } (kok_loc hK hk _) rfl v hsh)
      (fun _ _ h => h) fun r t _ _ hq => gq_loc hK hq _
  · intro s _ hs vs hvs callee r st hR _ habn
    subst hs
    refine ⟨fun h0 => (by cases h0), fun r' hr' hna => ?_⟩
    simp only [Option.some.injEq] at hr'; subst hr'
    have := hstep _ hu vs hvs callee r st hR (good_of_abn habn) hna
    rw [cbd_abn habn] at this
    rw [rbd_abn habn]
    exact kok_loc hK this _

theorem hcl_decCallV {rn f : MlS} {Bf Bk : Nat} (cf : CalleeCost σ X f Bf) (hK : KOK K)
    (hC : CallSem σ X E K) {b b1 b' : Bool} {sh : ShapeHOL}
    {args : List (ExpHOL 64)} {p : ProgHOL 64}
    {Rv : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    (hv : FunSpec σ X f Rv) (h : callCl E b f args = some b1) {u0 : State σ} (hu : K (bd b) u0)
    (hcont : ∀ t : State σ, K (bd b1) t → t.locals = u0.locals → ∀ v : ValueHOL 64,
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      (∃ vs callee st, evs u0 args = some vs ∧
        Rv vs (callEntryStateHOLFinite u0 callee) (.returned v) st) →
      HC σ X (fun s => s = setVarHOLFinite rn v t) p (GQ K b') Bk) :
    HC σ X (fun t => t = u0) (.decCall rn sh f args p) (GQ K b') (1 + Bf + Bk) := by
  obtain ⟨R, hf, hstep⟩ := hC b b1 f args h
  refine hc_decCall (Pre := fun _ _ => True) (FunSpec.and hf hv) (Inv.calleeCostP_of_calleeCost cf)
    (fun _ _ _ _ _ _ => trivial) ?_ ?_
  · intro s _ hs vs hvs callee v st ⟨hR, hRv⟩ _ hsh
    subst hs
    have hk := hstep _ hu vs hvs callee _ st hR (by simp [Good]) (not_abortive_ret v)
    exact hc_conseq (hcont { st with locals := s.locals } (kok_loc hK hk _) rfl v hsh
        ⟨vs, callee, st, hvs, hRv⟩)
      (fun _ _ h => h) fun r t _ _ hq => gq_loc hK hq _
  · intro s _ hs vs hvs callee r st hRR _ habn
    subst hs
    obtain ⟨hR, -⟩ := hRR
    refine ⟨fun h0 => (by cases h0), fun r' hr' hna => ?_⟩
    simp only [Option.some.injEq] at hr'; subst hr'
    have := hstep _ hu vs hvs callee r st hR (good_of_abn habn) hna
    rw [cbd_abn habn] at this
    rw [rbd_abn habn]
    exact kok_loc hK this _

end twins

theorem hcl_K2 {K' : Nat → State σ → Prop} (hK : KOK K') {b : Bool} {P : State σ → Prop}
    {p : ProgHOL 64} {l : Locs} {B : Nat} (h : HC σ guestCtx P p (HL K' false l) B) :
    HC σ guestCtx P p (HL (K2 K') b l) B :=
  ⟨hl_K2 hK h.1, h.2⟩

theorem hcl_decCallS2 {f : MlS} {Bf Bk : Nat} (cf : CalleeCost σ guestCtx f Bf) {sg : Sig}
    {cs : List Cap}
    (hS : CSumm σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg cs)
    (hfpm : KeepsFp σ guestCtx f)
    {gw : List MlS} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64}
    {rest : List Frame} (hfs : fs = (e, c) :: rest) {args : List (ExpHOL 64)}
    {E : GEnv} (hok : PlainOKB E f sg cs args.length)
    (hgwE : ∀ g ∈ E.gw, g ∈ gw) {rn : MlS} {sh : ShapeHOL} {p : ProgHOL 64} {b b' : Bool}
    {u0 : State σ}
    (hu : K2 (GK (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 p0 fs) (bd b) u0)
    (hA : ∀ vs, evs u0 args = some vs → ∀ (Γ1 : Gam) (p1 : Ptrs),
      RunT guestC (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 Γ1 u0 p0 p1 →
      ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs → ArgsOK guestC Γ1 p1 sg.params vs)
    (hcont : ∀ t : State σ, K2 (GK (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 p0 fs) (bd b) t →
      t.locals = u0.locals → ∀ v : ValueHOL 64, shapeEqHOL (shapeOfHOLExact v) sh = true →
      HC σ guestCtx (fun s => s = setVarHOLFinite rn v t) p
        (GQ (K2 (GK (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 p0 fs)) b') Bk) :
    HC σ guestCtx (fun t => t = u0) (.decCall rn sh f args p)
      (GQ (K2 (GK (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 p0 fs)) b') (1 + Bf + Bk) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hK' := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := gw) (Γ0 := Γ0)
    (s0 := s0) (p0 := p0) (fs := fs)
  have hK := kOK_K2 hK'
  have hu' := K2_of hu
  refine hc_decCall (Pre := fun _ _ => True)
    (Rf := fun vs s r t => SumRelX guestC (Hooks.guestHooksR (σ := σ)) sg
      (fun _ s Γ => ReqOK cs s Γ)
      (fun vs s Γ a => ProtCell guestC Γ a ∧ CapPW cs s Γ a) (fun _ _ _ _ _ _ => True) vs s r t ∧
      (Good (some r) → ¬ Abortive r → t.globals.lookup gFrame = s.globals.lookup gFrame))
    (FunSpec.and (sumSpecA_relX hS) hfpm) (Inv.calleeCostP_of_calleeCost cf)
    (fun _ _ _ _ _ _ => trivial) ?_ ?_
  · intro s _ hs vs hvs callee v st ⟨hR, hfk⟩ _ hsh
    subst hs
    have hg : Good (some (.returned v)) := by simp [Good]
    have hk := gk_plainA hF hfs hgwE hok hu' hvs (hA vs hvs) hR (hfk hg (not_abortive_ret v)) hg
      (not_abortive_ret v)
    exact hc_conseq (hcont { st with locals := s.locals }
        (kok_loc hK (K2_mk hk) _) rfl v hsh)
      (fun _ _ h => h) fun r t _ _ hq => gq_loc hK hq _
  · intro s _ hs vs hvs callee r st ⟨hR, hfk⟩ _ habn
    subst hs
    refine ⟨fun h0 => (by cases h0), fun r' hr' hna => ?_⟩
    simp only [Option.some.injEq] at hr'; subst hr'
    have hk := gk_plainA hF hfs hgwE hok hu' hvs (hA vs hvs) hR (hfk (good_of_abn habn) hna)
      (good_of_abn habn) hna
    rw [rbd_abn habn]
    exact hK.congr _ st _ (hK.mono _ _ _ (K2_mk (b := true) hk) (Nat.zero_le _)) rfl rfl rfl rfl

private theorem gaCaps_reqOK_sd {s : State σ} {Γ : Gam} : ReqOK M6.GetAcctG.gaCaps s Γ := by
  intro c hc hne
  simp only [M6.GetAcctG.gaCaps, List.mem_cons, List.not_mem_nil, or_false] at hc
  rcases hc with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
    exact (hne rfl).elim

theorem hcl_decCallS2_G {f : MlS} {Bf Bk : Nat} {sg : Sig} {cs : List Cap}
    (cf : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg
      (fun _ s Γ => ReqOK M6.GetAcctG.gaCaps s Γ) Bf)
    (hS : CSumm σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg cs)
    (hfpm : KeepsFp σ guestCtx f)
    {gw : List MlS} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64}
    {rest : List Frame} (hfs : fs = (e, c) :: rest) {args : List (ExpHOL 64)}
    {E : GEnv} (hok : PlainOKB E f sg cs args.length)
    (hgwE : ∀ g ∈ E.gw, g ∈ gw) {rn : MlS} {sh : ShapeHOL} {p : ProgHOL 64} {b b' : Bool}
    {u0 : State σ}
    (hu : K2 (GK (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 p0 fs) (bd b) u0)
    (hA : ∀ vs, evs u0 args = some vs → ∀ (Γ1 : Gam) (p1 : Ptrs),
      RunT guestC (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 Γ1 u0 p0 p1 →
      ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs → ArgsOK guestC Γ1 p1 sg.params vs)
    (hcont : ∀ t : State σ, K2 (GK (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 p0 fs) (bd b) t →
      t.locals = u0.locals → ∀ v : ValueHOL 64, shapeEqHOL (shapeOfHOLExact v) sh = true →
      HC σ guestCtx (fun s => s = setVarHOLFinite rn v t) p
        (GQ (K2 (GK (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 p0 fs)) b') Bk) :
    HC σ guestCtx (fun t => t = u0) (.decCall rn sh f args p)
      (GQ (K2 (GK (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 p0 fs)) b') (1 + Bf + Bk) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hK' := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := gw) (Γ0 := Γ0)
    (s0 := s0) (p0 := p0) (fs := fs)
  have hK := kOK_K2 hK'
  have hu' := K2_of hu
  refine hc_decCall
    (Rf := fun vs s r t => SumRelX guestC (Hooks.guestHooksR (σ := σ)) sg
      (fun _ s Γ => ReqOK cs s Γ)
      (fun vs s Γ a => ProtCell guestC Γ a ∧ CapPW cs s Γ a) (fun _ _ _ _ _ _ => True) vs s r t ∧
      (Good (some r) → ¬ Abortive r → t.globals.lookup gFrame = s.globals.lookup gFrame))
    (FunSpec.and (sumSpecA_relX hS) hfpm) cf ?_ ?_ ?_
  · intro s _ hs vs hvs callee
    subst hs
    obtain ⟨⟨_, Γ1, p1, hrun, hch, hE⟩, -, -⟩ := hu'
    exact ⟨Γ1, p1, (G_locFree hF.hooks s _ _).mpr hrun.2.2.2.2.2.1,
      (ptrsOf_congr rfl).trans hrun.2.1, hA vs hvs Γ1 p1 hrun hch hE, gaCaps_reqOK_sd⟩
  · intro s _ hs vs hvs callee v st ⟨hR, hfk⟩ _ hsh
    subst hs
    have hg : Good (some (.returned v)) := by simp [Good]
    have hk := gk_plainA hF hfs hgwE hok hu' hvs (hA vs hvs) hR (hfk hg (not_abortive_ret v)) hg
      (not_abortive_ret v)
    exact hc_conseq (hcont { st with locals := s.locals }
        (kok_loc hK (K2_mk hk) _) rfl v hsh)
      (fun _ _ h => h) fun r t _ _ hq => gq_loc hK hq _
  · intro s _ hs vs hvs callee r st ⟨hR, hfk⟩ _ habn
    subst hs
    refine ⟨fun h0 => (by cases h0), fun r' hr' hna => ?_⟩
    simp only [Option.some.injEq] at hr'; subst hr'
    have hk := gk_plainA hF hfs hgwE hok hu' hvs (hA vs hvs) hR (hfk (good_of_abn habn) hna)
      (good_of_abn habn) hna
    rw [rbd_abn habn]
    exact hK.congr _ st _ (hK.mono _ _ _ (K2_mk (b := true) hk) (Nat.zero_le _)) rfl rfl rfl rfl

theorem hcA_cc_G {P : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop} {f x : MlS}
    {args : List (ExpHOL 64)} {sg : Sig} {Pre : List (ValueHOL 64) → State σ → Gam → Prop} {B : Nat}
    (h : HoareG σ guestCtx P (.call (some (some (.local, x), none)) f args) Q)
    (hcc : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg Pre B)
    (hpre : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs → ∀ callee,
      ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) ∧
        ptrsOf (callEntryStateHOLFinite s callee) = some p ∧
        ArgsOK guestC Γ p sg.params vs ∧ Pre vs (callEntryStateHOLFinite s callee) Γ) :
    HC σ guestCtx P (.call (some (some (.local, x), none)) f args) Q (1 + B + 0) :=
  ⟨h, Inv.costP_call (Bh := 0) hcc hpre (fun _ _ _ _ h => by cases h)⟩

/-- **`move_ether(args)`** at its conditional price under `G`. -/
theorem hc_me {gw : List MlS} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} (hfs : fs = (e, c) :: rest) {args : List (ExpHOL 64)}
    (hgwE : ∀ g ∈ meE.gw, g ∈ gw) {b : Bool}
    {u0 : State σ} (hu : GK (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 p0 fs (bd b) u0)
    (hA : ∀ vs, evs u0 args = some vs → ∀ (Γ1 : Gam) (p1 : Ptrs),
      RunT guestC (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 Γ1 u0 p0 p1 →
      ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs → ArgsOK guestC Γ1 p1 meSg.params vs)
    (hlen : args.length = 3 := by rfl) :
    HC σ guestCtx (fun t => t = u0) (callD (nm "move_ether") args)
      (HL (GK (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 p0 fs) b u0.locals) (1 + Dst.bME + 0) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hok : PlainOKB meE (nm "move_ether") meSg meCaps args.length := by rw [hlen]; exact meE_ok
  refine ⟨hl_callS (tabJL_guestR _ _ _ me_mem) me_fp hfs hok hgwE hu hA,
    Inv.costP_callD Dst.me_cost fun s _ hs vs hvs callee => ?_⟩
  subst hs
  obtain ⟨hlen', hsgw, hev, hcc, hjo, -, hcs, hks⟩ := hok
  obtain ⟨⟨hJ, Γ1, p1, hrun, hch, hE⟩, hΦ, hact⟩ := hu
  obtain ⟨o, hevo, -⟩ := gk_head hfs hch
  have hG1 := hrun.2.2.2.2.2.1
  exact ⟨Γ1, p1, (G_locFree hF.hooks s _ _).mpr hG1, (ptrsOf_congr rfl).trans hrun.2.1,
    hA vs hvs Γ1 p1 hrun hch hE, reqOK_cs hG1 hJ hevo hcs⟩

/-- `op_selfdestruct`'s bound. -/
def bSdG : Nat :=
  1 + (Walk.hFind23 (nm "require_not_static")).getD 0 + 0 +
      (1 + (Walk.hFind23 (nm "stack_pop")).getD 0 +
        (1 + (Walk.hFind23 (nm "to_address_masked")).getD 0 +
          (1 + (Walk.hFind23 (nm "is_warm_address")).getD 0 +
            (max 0 0 +
              (1 + (Walk.hFind23 (nm "charge_gas")).getD 0 + 0 +
                (max (1 + (Walk.hFind23 (nm "warm_address")).getD 0 + 0) 0 +
                  (1 + M6.GetAcctG.bIaaG +
                    (1 + M6.GetAcctG.bGaG +
                      (1 + (Walk.hFind23 (nm "u256_is_zero")).getD 0 +
                        (max (0 + 0) 0 +
                          (1 + (Walk.hFind23 (nm "charge_gas")).getD 0 + 0 +
                            (1 + (Walk.hFind23 (nm "charge_state_gas")).getD 0 + 0 +
                              (1 + M6.GetAcctG.bGaG + 0 +
                                (1 + Dst.bME + 0 +
                                  (1 + (Walk.hFind23 (nm "memeq")).getD 0 +
                                    (max (1 + (Walk.hFind23 (nm "emit_transfer_log")).getD 0 + 0) 0 +
                                      (1 + (Walk.hFind23 (nm "htab_has")).getD 0 +
                                        (max (1 + (Walk.hFind23 (nm "htab_set")).getD 0 + 0) 0 +
                                          (0 + 0)))))))))))))))))))

/-- **`op_selfdestruct`'s body, paired with its cost.** -/
theorem sd_hc (hEtl : EtlStep σ) (Γ0 : Gam) (s0 : State σ) (p0 : Ptrs) (fs : List Frame)
    (e c : BitVec 64) (rest : List Frame) (hfs : fs = (e, c) :: rest)
    (hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0) :
    HC σ guestCtx (fun t => t = s0) sdBody
      (GQ (GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs) true) bSdG := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  apply hc_mono
  · have hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn]) (Γ0 := Γ0)
      (s0 := s0) (p0 := p0) (fs := fs)
    have hC := callSem_s3E (σ := σ) (Γ0 := Γ0) (s0 := s0) (p0 := p0) hfs
    unfold sdBody
    rfn hcl_seq_last (b1 := false) (hcD (hl_call hK hC s3_rns hk0) (by decide_cbv)) ?_
    intro u1 hu1 _
    rfn hcl_decCall (tcost _ (by decide_cbv)) hK hC s3_pop hu1 ?_
    intro t1 ht1 hloc1 bv hsh1
    have hS1 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs (bd false)
        (setVarHOLFinite (nm "bv") bv t1) := kok_loc hK ht1 _
    rfn hcl_decCallV (tcost _ (by decide_cbv)) hK hC tam_spec s3_tam hS1 ?_
    intro t2 ht2 hloc2 v2 hsh2 hRv
    obtain ⟨vs, callee, st, hvs, hR⟩ := hRv
    obtain ⟨G, hG, rfl⟩ := hR (by simp [Good]) v2 rfl
    have hGe : gword (setVarHOLFinite (nm "bv") bv t1) nmEv = some e := gk_gword hfs hS1
    have hGG : e = G := (Option.some.inj (hG.symm.trans hGe)).symm
    subst hGG
    have hS2 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs (bd false)
        (setVarHOLFinite (nm "beneficiary") (.val (.word (e + BitVec.ofNat 64 240))) t2) :=
      kok_loc hK ht2 _
    rfn hcl_decCall (tcost _ (by decide_cbv)) hK hC s3_iwa hS2 ?_
    intro t3 ht3 hloc3 warmv hsh3
    rfn hcl_dec hK ?_
    intro g4 hg4 hsh4
    rw [ev_cw] at hg4
    simp only [Option.some.injEq] at hg4
    subst hg4
    rfn hc_seq (R := fun ro t => ro = none ∧
        GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs (bd false) t ∧
        (∃ g, t.locals.lookup (nm "gas_cost") = some (.val (.word g)) ∧ 1 ≤ g.toNat) ∧
        ∀ x, x ≠ nm "gas_cost" → t.locals.lookup x =
          (setVarHOLFinite (nm "gas_cost") (.val (.word (BitVec.ofNat 64 5000)))
            (setVarHOLFinite (nm "warm") warmv t3)).locals.lookup x)
      (hc_cost (hl_iteGas hK (kok_loc hK ht3 _) (lk_set_self _ _ _)) (cost_ite (cost_assign _ _ _) cost_skip))
      (fun r t _ hr _ h => absurd h.1 hr)
      (hc_pt fun u hu => ?_)
    obtain ⟨hKu, ⟨g, hgl, hg1⟩, hother⟩ := hu.2
    rfn hcl_seq_last (b1 := true) (hcD (hl_chargeDyn hF charge_fp hfs hKu (fun a ha => ?_)) (by decide_cbv)) ?_
    · rw [ev_lv, hgl] at ha
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at ha
      subst ha; exact hg1
    intro u7 hu7 hlu7
    have lB7 : u7.locals.lookup (nm "beneficiary") =
        some (.val (.word (e + BitVec.ofNat 64 240))) := by
      rw [hlu7, hother _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc3]
      exact lk_set_self _ _ _
    rfn hcl_seq_last (b1 := true) (hcl_ite' (hcD (hl_callA wa_mem wa_fp hfs waE_ok (fun g h => h) hu7
      (fun vs hvs Γ1 p1 hrun hch _ => ao_buf1 lB7 hvs (addr_bufOK hfs hrun hch))) (by decide_cbv))
      (hc_cost (hl_skip hu7) cost_skip)) ?_
    intro u8 hu8 hlu8
    rfn hcl_dec hK ?_
    intro v9 hv9 hsh9
    obtain ⟨Γd, pd, T, rfl, hk0', hGd, hBuf, hback, -⟩ := gk_rebase_tgt hF.hooks hfs hu8 hv9
    rfn hc_conseq (P := fun s => s = setVarHOLFinite (nm "originator") (.val (.word T)) u8)
      (Q := GQ (K2 (GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u8 pd fs)) true) ?_
      (fun _ _ h => h) (fun r t _ _ hq => gq_K2 hK (fun d t h => hback d t h) hq)
    have hK' := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn]) (Γ0 := Γd)
      (s0 := u8) (p0 := pd) (fs := fs)
    have hK2 := kOK_K2 hK'
    have hC' := callSem_s3E (σ := σ) (Γ0 := Γd) (s0 := u8) (p0 := pd) hfs
    have hC2 := callSem_K2 hK' hC'
    have LK9 : LkBO e T (setVarHOLFinite (nm "originator") (.val (.word T)) u8).locals := by
      rfn ⟨?_, lk_set_self _ _ _⟩
      rw [lk_set_ne _ _ (by decide), hlu8]
      exact lB7
    have hu9 : K2 (GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u8 pd fs) (bd true)
        (setVarHOLFinite (nm "originator") (.val (.word T)) u8) := K2_mk (kok_loc hK' hk0' _)
    -- alive = is_account_alive(beneficiary)
    rfn hcl_decCallS2_G M6.GetAcctG.is_account_alive_cost_G (E := iaE) (args := [lv (nm "beneficiary")]) (tabJL_guestR _ _ _ ia_mem) ia_fp' hfs iaE_ok (fun g h => h) hu9
      (fun vs hvs Γ1 p1 hrun hch _ => ao_buf1 LK9.1 hvs (addr_bufOK hfs hrun hch)) ?_
    intro t4 ht4 hloc4 alive hsh4
    have LK4 : LkBO e T (setVarHOLFinite (nm "alive") alive t4).locals :=
      lkBO_set (by decide) (by decide) _ _ (lkBO_loc hloc4 LK9)
    -- oa = get_account(originator)
    rfn hcl_decCallS2_G M6.GetAcctG.get_account_cost_G (E := opsBE) (args := [lv (nm "originator")]) (tabJL_guestR _ _ _ ga_mem) ga_fp hfs opsBE_ga (fun g h => h)
      (kok_loc hK2 ht4 _)
      (fun vs hvs Γ1 p1 hrun hch _ => ao_buf1 LK4.2 hvs (bufOK_runT hGd hrun hBuf)) ?_
    intro t5 ht5 hloc5 oa hsh5
    have LK5 : LkBO e T (setVarHOLFinite (nm "oa") oa t5).locals :=
      lkBO_set (by decide) (by decide) _ _ (lkBO_loc hloc5 LK4)
    -- obz = u256_is_zero(bal)
    rfn hcl_decCall (tcost _ (by decide_cbv)) hK2 hC2 s3_obz (kok_loc hK2 ht5 _) ?_
    intro t6 ht6 hloc6 obz hsh6
    have LK6 : LkBO e T (setVarHOLFinite (nm "obz") obz t6).locals :=
      lkBO_set (by decide) (by decide) _ _ (lkBO_loc hloc6 LK5)
    rfn hcl_dec hK2 ?_
    intro sg0 hsg0 hshsg
    rfn hcl_dec hK2 ?_
    intro aw0 haw0 hshaw
    have LKb : LkBO e T (setVarHOLFinite (nm "aw") aw0
        (setVarHOLFinite (nm "state_gas") sg0 (setVarHOLFinite (nm "obz") obz t6))).locals :=
      lkBO_set (by decide) (by decide) _ _ (lkBO_set (by decide) (by decide) _ _ LK6)
    rfn hc_seq (R := fun ro t => ro = none ∧
        K2 (GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u8 pd fs) (bd true) t ∧
        ∀ x, x ≠ nm "state_gas" → x ≠ nm "aw" → t.locals.lookup x =
          (setVarHOLFinite (nm "aw") aw0 (setVarHOLFinite (nm "state_gas") sg0
            (setVarHOLFinite (nm "obz") obz t6))).locals.lookup x)
      (hc_cost (hl_iteSa hK2 (kok_loc hK2 ht6 _) _) (cost_ite (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)) cost_skip))
      (fun r t _ hr _ h => absurd h.1 hr)
      (hc_pt fun u hu => ?_)
    obtain ⟨hKu, hothers⟩ := hu.2
    have LKu : LkBO e T u.locals :=
      ⟨by rw [hothers _ (by decide) (by decide)]; exact LKb.1,
       by rw [hothers _ (by decide) (by decide)]; exact LKb.2⟩
    rfn hcl_seq_last (b1 := true) (hcD (hl_call hK2 hC2 s3_chgaw hKu) (by decide_cbv)) ?_
    intro u10 hu10 hlu10
    have LK10 : LkBO e T u10.locals := lkBO_loc hlu10 LKu
    rfn hcl_seq_last (b1 := true) (hcl_K2 hK' (hcD (hl_csg hfs (K2_of hu10)) (by decide_cbv))) ?_
    intro u11 hu11 hlu11
    have LK11 : LkBO e T u11.locals := lkBO_loc hlu11 LK10
    rfn hc_seq (R := fun ro t =>
        (ro = none → K2 (GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u8 pd fs) (bd true) t ∧
          ∃ v, ev t (lv (nm "oa")) = some v ∧
            ∀ y, y ≠ nm "oa" → t.locals.lookup y = u11.locals.lookup y) ∧
        ∀ r, ro = some r → ¬ Abortive r →
          K2 (GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u8 pd fs) (rbd r) t)
      (hcA_cc_G (hl_callAsgS2 (E := opsBE) (args := [lv (nm "originator")]) (tabJL_guestR _ _ _ ga_mem) ga_fp
        hfs opsBE_ga (fun g h => h) hu11
        (fun vs hvs Γ1 p1 hrun hch _ => ao_buf1 LK11.2 hvs (bufOK_runT hGd hrun hBuf)))
        M6.GetAcctG.get_account_cost_G fun s _ hs vs hvs callee => by
          subst hs
          obtain ⟨⟨_, Γ1, p1, hrun, hch, hE⟩, -, -⟩ := K2_of hu11
          exact ⟨Γ1, p1, (G_locFree hF.hooks s _ _).mpr hrun.2.2.2.2.2.1,
            (ptrsOf_congr rfl).trans hrun.2.1,
            ao_buf1 LK11.2 hvs (bufOK_runT hGd hrun hBuf), gaCaps_reqOK_sd⟩)
      (fun r t _ hr _ h => ⟨fun h0 => absurd h0 hr, h.2⟩) (hc_pt fun u hu => ?_)
    obtain ⟨hKu12, voa, hvoa, hy⟩ := hu.1 rfl
    have LK12 : LkBO e T u.locals :=
      ⟨by rw [hy _ (by decide)]; exact LK11.1, by rw [hy _ (by decide)]; exact LK11.2⟩
    rfn hcl_dec hK2 ?_
    intro vb hvb hshb
    have LKb2 : LkBO e T (setVarHOLFinite (nm "bal") vb u).locals :=
      lkBO_set (by decide) (by decide) _ _ LK12
    have hub : K2 (GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u8 pd fs) (bd true)
        (setVarHOLFinite (nm "bal") vb u) := kok_loc hK2 hKu12 _
    rfn hcl_seq_last (b1 := true) (hcl_K2 hK' (hc_me
      (args := [lv (nm "originator"), lv (nm "beneficiary"), lv (nm "bal")])
      hfs (fun g h => h) (K2_of hub)
      (fun vs hvs Γ1 p1 hrun hch _ => ao_mv LKb2.2 LKb2.1 hvs (bufOK_runT hGd hrun hBuf)
        (addr_bufOK hfs hrun hch)))) ?_
    intro u13 hu13 hlu13
    have LK13 : LkBO e T u13.locals := lkBO_loc hlu13 LKb2
    rfn hcl_decCall (tcost _ (by decide_cbv)) hK2 hC2 s3_memeq hu13 ?_
    intro t14 ht14 hloc14 same hsh14
    have LK14 : LkBO e T (setVarHOLFinite (nm "same") same t14).locals :=
      lkBO_set (by decide) (by decide) _ _ (lkBO_loc hloc14 LK13)
    have hu14 := kok_loc hK2 ht14 (setVarHOLFinite (nm "same") same t14).locals
    rfn hcl_seq_last (b1 := true) (hcl_ite' (hcl_K2 hK' (hcD (hEtl Γd u8 pd fs e c rest hfs _ _ _ _
      (K2_of hu14)) (by decide_cbv))) (hc_cost (hl_skip hu14) cost_skip)) ?_
    intro u15 hu15 hlu15
    have LK15 : LkBO e T u15.locals := lkBO_loc hlu15 LK14
    rfn hcl_decCall (tcost _ (by decide_cbv)) hK2 hC2 s3_has hu15 ?_
    intro t16 ht16 hloc16 created hsh16
    have LK16 : LkBO e T (setVarHOLFinite (nm "created") created t16).locals :=
      lkBO_set (by decide) (by decide) _ _ (lkBO_loc hloc16 LK15)
    have hu16 := kok_loc hK2 ht16 (setVarHOLFinite (nm "created") created t16).locals
    unfold sdTail
    rfn hcl_seq_last (b1 := true) (hcl_ite' (hcl_K2 hK' (hcD (hl_callS (E := hsE)
      (args := [.load .one (.op .add [.var .global (nm "ev"), cw 136]), lv (nm "originator"), cw 1])
      (tabJL_guestR _ _ _ hs_mem) hs_fp hfs hsE_ok (fun g h => h) (K2_of hu16)
      (fun vs hvs Γ1 p1 hrun hch hE1 => ao_delset hfs hrun.2.1 hE1
        (gk_gword hfs (K2_of hu16)) LK16.2 (bufOK_runT hGd hrun hBuf) hvs)) (by decide_cbv)))
      (hc_cost (hl_skip hu16) cost_skip)) ?_
    intro u17 hu17 hlu17
    rfn hc_seq (R := fun ro t => ro = none ∧
        K2 (GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u8 pd fs) (bd true) t) ?_
      (fun r t _ hr _ h => absurd h.1 hr)
      (hc_pt fun u hu => hc_conseq (hc_cost (hl_return hK2 (e := cw 0) (u0 := u)
        (K2_mk (b := true) (hK'.mono _ _ _ (K2_of hu.2) (Nat.le_refl _))) u.locals) (cost_return _))
        (fun _ _ h => h) (fun _ _ _ _ h => h.1))
    rfn hc_cost (hoareG_stG fun s _ hs G' v hG' hv => ?_) (cost_store _ _)
    subst hs
    rw [gk_gword hfs (K2_of hu17), Option.some.injEq] at hG'
    subst hG'
    rw [ev_cw] at hv
    cases hv
    exact ⟨0, rfl, fun _ => ⟨rfl, K2_mk (gk_runstore hF hfs (K2_of hu17))⟩⟩
  · exact Nat.le_refl _

/-- **`op_selfdestruct` under `PreOpX`**, `move_ether` priced under `G`. -/
theorem op_selfdestruct_condCost {M : Nat} (hM : M < 2 ^ 64) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_selfdestruct") (sg0 [])
      (PreOpX guestC tEV tCK GP GR M) bSdG := by
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_selfdestruct) :=
    declPair_valid (List.getElem_mem (n := 570) (by decide)) ⟨_, rfl⟩
  intro vs body callee rs hl s0 hs0 ⟨hloc, Γ, p, hG, hps0, _, hpre⟩
  obtain ⟨⟨⟨fs, hch, hE⟩, hΦM, hrdy⟩, hJ⟩ := hpre
  rw [guestCtx_code] at hl
  obtain ⟨ps', hps, -⟩ := lookupCode_k hl
  rw [show nm "op_selfdestruct" = (declPair Guest.Software.guestFn_op_selfdestruct).1 from rfl,
    hcode] at hps
  simp only [Option.some.injEq, Prod.mk.injEq] at hps
  obtain ⟨-, rfl, -⟩ := hps
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch.chain
  have hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ s0 p fs 0 s0 :=
    ⟨⟨hJ, Γ, p, runT_refl hG hps0, hch, hE⟩, by omega, Or.inl rfl⟩
  rw [sdBody_eq]
  exact (sd_hc etlStep Γ s0 p fs e c rest hfs hk0).2 s0 hs0 rfl

end InitECandidate.Solver.MemSafe.Stor3

#print axioms InitECandidate.Solver.MemSafe.Stor3.op_selfdestruct_condCost
