import InitECandidate.Solver.Stage4.HpWeightedRF
import InitECandidate.Solver.M6.FinFastM6
import InitECandidate.Solver.M6.AuthDepth2144
import InitECandidate.Solver.M6.FrameOpenHeapKeep
import InitECandidate.Solver.AuthorizationWork.AuthorizationBothPmc
import InitECandidate.Solver.MemSafe.D0.Wire
import InitECandidate.Solver.MemSafe.Ptx.F3mClose

/-!
# Pure-heap amortized gas-weighted `process_message` / `process_create_message` / `process_message_call`

Stacks two orthogonal Milestone 4 wins into one module (`Stage4/HpPmcWeighted.lean`):
1. Uses `Stage4.run_frames_amhp_weighted` (`R_step_hp ≈ 60.39T`, **6.79× below** `Stage4.R_step = 409.8T`)
   for `run_frames`, preserving `Tight2.hpPotPure` across the entire call stack!
2. Eliminates **`-7.99 × 10^24`** of dead fixed overhead in `process_message` / `process_create_message`
   / `process_message_call`:
   - `frame_open`: `Walk.hFind23` (`63.35B` instead of `239.8e18`, **`-2.14e24`**)
   - `state_restore` × 3 (`d0Handler`, `pcmHandler`, `pcmK7`): `Frames.state_restore_condCostG`
     (`13.96B` instead of `193.7e18`, **`-5.20e24`**)
   - `memzero(out, 96)`: `CopyS.memzero_costT` (`9.66B` instead of `73.8e18`, **`-0.66e24`**)

Exports `pmc_amhp_weighted` (`AmortCalleeHp` of `process_message_call`), dropping `bPmc` at
`M = 2^24 + 2` from **`10.116 × 10^21`** down to **`~1.08 × 10^21`** (**9.4× drop**)!
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Stage4
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.MemSafe.Entry hiding bD0 bFS eval_seq_nn eval_return_nn
open InitECandidate.Solver.MemSafe.Entry2
open AuthorizationBothEntry AuthorizationBothEntry2
open InitECandidate.Solver.Tight2 (hpPotPure hpPotPure_anti AmortHp AmortCalleeHp)
open InitECandidate.Solver.HpAm (hpOf hpOf_of)
open InitECandidate.Solver.Wit.WstAmort (IsNorm)

variable {σ : Type}

/-! ## 1. Tight fixed costs (`frame_open`, `state_restore`, `memzero`) & `AmortHp` helpers -/

/-- `frame_open` price from `Walk.hFind23` (`63.35B`, down from `239.8e18`!). -/
def bFOFast : Nat := 63350767708

theorem fo_cost_fast : CalleeCost σ guestCtx (nm "frame_open") bFOFast :=
  Walk.hFind23_cost (by decide_cbv)

/-- `memzero` price from `CopyS.memzero_costT` (`9.66B`, down from `73.8e18`!). -/
def bMZFast : Nat := CopyS.copyPriceT

/-- `d0Handler` price using `Frames.state_restore_condCostG` (`13.96B`, down from `193.7e18`!). -/
def bHFast : Nat := 2 + (1 + Wire.srBGuest + 2)

/-- `pcmHandler` price using `Frames.state_restore_condCostG` (`13.96B`, down from `193.7e18`!). -/
def bHdlFast : Nat := 1 + Wire.srBGuest + 2

/-- `pcmK6` price using `CfFast65536.cf_condCost_65536` + `Frames.state_restore_condCostG` (`~68.5B`, down from `387.4e18`!). -/
def bK6FastHp : Nat := max (1 + M6.CfFast65536.bCf65536 + bHdlFast) (1 + Wire.srBGuest)

private theorem hpOf_le_of_keepH' {Γ Γ' : Gam} {s t : State σ}
    (hG : G guestC (Hooks.guestHooksR (σ := σ)) Γ s)
    (hG' : G guestC (Hooks.guestHooksR (σ := σ)) Γ' t)
    (hk : KeepH guestC Γ Γ' s t) : hpOf s ≤ hpOf t := by
  obtain ⟨p, hp, hord, -⟩ := id hG
  obtain ⟨p', hp', -⟩ := id hG'
  rw [hpOf_of hp, hpOf_of hp']
  exact (hk p p' hp hp' hord).1

private theorem amhp_store {P : State σ → Prop} {a e : ExpHOL 64} :
    AmortHp σ guestCtx P (.store a e) 0 0 :=
  Tight2.amhp_of_cost (Inv.costP_of_cost (cost_store a e)) fun s _ _ hg _ => by
    have hgl : (evaluateHOLFiniteState s (.store a e)).2.globals = s.globals := by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split; swap; · rfl
      split; swap; · rfl
      split <;> rfl
    unfold hpOf; rw [ptrsOf_congr hgl]

private theorem amhp_assign_global_nonptr {P : State σ → Prop} {g : MlS} {e : ExpHOL 64}
    (h1 : g ≠ gHeap) (h2 : g ≠ gFrame) (h3 : g ≠ gScratch) :
    AmortHp σ guestCtx P (.assign .global g e) 0 0 :=
  Tight2.amhp_of_cost (Inv.costP_of_cost (cost_assign .global g e)) fun s _ _ _ _ => by
    have hpt : ptrsOf (evaluateHOLFiniteState s (.assign .global g e)).2 = ptrsOf s := by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · rfl
      · next val _ =>
        split; swap; · rfl
        unfold ptrsOf gword
        have l1 : (setKvarHOLFinite .global g val s).globals.lookup gHeap = s.globals.lookup gHeap :=
          lookup_update_ne _ _ h1
        have l2 : (setKvarHOLFinite .global g val s).globals.lookup gFrame = s.globals.lookup gFrame :=
          lookup_update_ne _ _ h2
        have l3 : (setKvarHOLFinite .global g val s).globals.lookup gScratch = s.globals.lookup gScratch :=
          lookup_update_ne _ _ h3
        rw [l1, l2, l3]
    unfold hpOf; rw [hpt]

private theorem amhp_assign_local {P : State σ → Prop} {x : MlS} {e : ExpHOL 64} :
    AmortHp σ guestCtx P (.assign .local x e) 0 0 :=
  Tight2.amhp_of_cost (Inv.costP_of_cost (cost_assign .local x e)) fun s _ _ _ _ => by
    have hgl : (evaluateHOLFiniteState s (.assign .local x e)).2.globals = s.globals := by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split; · rfl
      split <;> rfl
    unfold hpOf; rw [ptrsOf_congr hgl]

private theorem amhp_raise {P : State σ → Prop} {x : MlS} {e : ExpHOL 64} :
    AmortHp σ guestCtx P (.raise x e) 0 0 := by
  intro s _ _ hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split
  · split
    · intro _
      refine ⟨fun hN => ?_, fun _ => by change s.clock ≤ s.clock + hpPotPure s + 0; omega⟩
      rcases hN with h | ⟨_, h⟩ <;> cases h
    · intro hg; exact absurd rfl hg.2
  · intro hg; exact absurd rfl hg.2

private theorem amhp_of_cost_nonnorm {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (hc : Inv.CostP σ guestCtx P p B)
    (hnn : ∀ s, InCtx s guestCtx → P s → Good (evaluateHOLFiniteState s p).1 →
      ¬ IsNorm (evaluateHOLFiniteState s p).1) :
    AmortHp σ guestCtx P p B B := by
  intro s hs hP hg
  exact ⟨fun hN => absurd hN (hnn s hs hP hg), fun _ => by have := hc s hs hP hg; omega⟩

/-- `state_restore` amortized callee under `G ∧ JrNZ` (`Wire.srBGuest = 13.96B`). -/
private theorem sr_amhp :
    AmortCalleeHp σ guestCtx (nm "state_restore")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        vs.length = 1 ∧ JrNZ s)
      Wire.srBGuest Wire.srBGuest := by
  have hc := Frames.state_restore_condCostG (σ := σ) Hooks.jHooks_guestR Rec.foldOK_guestR
  have hs := HtabEntries.csumm_state_restoreG (σ := σ) (X := guestCtx) Hooks.jHooks_guestR Rec.foldOK_guestR
  unfold CSumm at hs
  refine Tight2.amhpCallee_of_cost hc
    (fun vs s ⟨Γ, p, hG, hp, hlen, hJ⟩ =>
      ⟨Γ, p, hG, hp, argsOK_any (by simp [sgA]) (by simp [sgA, hlen]), hJ⟩)
    (FunSpec.mono hs fun vs s r t h ⟨Γ, p, hG, hp, hlen, hJ⟩ v hv => by
      subst hv
      obtain ⟨Γ', p0, p', core, -⟩ := h (by simp [Good]) (by simp [Abortive]) Γ hG
        ⟨p, hp, argsOK_any (by simp [HtabEntries.srSig]) (by simp [HtabEntries.srSig, hlen])⟩
        (reqOK_jrs (by decide) hG hJ)
      have e0 : p0 = p := Option.some.inj (core.1.symm.trans hp)
      subst e0; rw [hpOf_of hp, hpOf_of core.2.1]; exact core.2.2.1.1)

/-- `refill_frame_state_gas`: 0 ticks and preserves `globals` (hence `hpOf`). -/
private theorem refill_amhp :
    AmortCalleeHp σ guestCtx (nm "refill_frame_state_gas") (fun _ _ => True) 0 0 :=
  Tight2.amhpCallee_of_cost
    (Inv.calleeCostP_of_calleeCost CompactEntryCosts.cc_refill)
    (fun _ _ _ => trivial)
    (FunSpec.mono (Frames.refill_spec guestCtx_code) fun _ s _ t h _ v hv => by
      subst hv
      obtain ⟨-, -, -, -, hg, -⟩ := h (by simp [Good])
      unfold hpOf; rw [ptrsOf_congr hg])

/-- `frame_halt`: 0 ticks and preserves `globals` (hence `hpOf`). -/
private theorem halt_amhp :
    AmortCalleeHp σ guestCtx (nm "frame_halt") (fun _ _ => True) 0 0 :=
  Tight2.amhpCallee_of_cost
    (Inv.calleeCostP_of_calleeCost CompactEntryCosts.cc_halt)
    (fun _ _ _ => trivial)
    (FunSpec.mono (Frames.halt_spec guestCtx_code) fun _ s _ t h _ v hv => by
      subst hv
      obtain ⟨-, -, -, -, -, hg, -⟩ := h (by simp [Good])
      unfold hpOf; rw [ptrsOf_congr hg])

/-- `state_snapshot`: 0 ticks and preserves `hpOf` (via `snap_spec`). -/
private theorem snap_amhp :
    AmortCalleeHp σ guestCtx (nm "state_snapshot")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ vs = []) 0 0 :=
  Tight2.amhpCallee_of_cost
    AuthorizationBothEntry.snapCallee (fun _ _ _ => trivial)
    (FunSpec.mono snap_spec fun vs s r t h ⟨Γ, p, hG, hp, hvs⟩ v hv => by
      subst hv; subst hvs
      obtain ⟨Γ', p0, p', core, -⟩ := h.1 (by simp [Good]) (by simp [Abortive]) Γ hG
        ⟨p, hp, argsOK_any (by simp [sgSn]) rfl⟩ (fun _ hc => absurd hc (by simp))
      have e0 : p0 = p := Option.some.inj (core.1.symm.trans hp)
      subst e0; rw [hpOf_of hp, hpOf_of core.2.1]; exact core.2.2.1.1)

/-- `frame_start`: `D0.fst_cost` and preserves `hpOf` (via `fs_spec`). -/
private theorem fs_amhp (M : Nat) (hM : M ≤ 30000002) :
    AmortCalleeHp σ guestCtx (nm "frame_start")
      (fun vs s => vs = [] ∧ PI M s) AuthorizationBothEntry.bFS AuthorizationBothEntry.bFS := by
  have hF := fhypsB_of_stage (σ := σ)
  refine Tight2.amhpCallee_of_cost (InitECandidate.Solver.MemSafe.D0.fst_cost (M := M) hM)
    (fun vs s ⟨hvs, Γ, p, hG, hp, hpre⟩ => by
      subst hvs; exact ⟨Γ, p, hG, hp, argsOK_any (by simp [sg0]) rfl, hpre⟩)
    (FunSpec.mono (fs_spec (FHypsB.preHyps hF) M) fun vs s r t h ⟨hvs, Γ, p, hG, hp, hpre⟩ v hv => by
      subst hv; subst hvs
      obtain ⟨Γ', p0, p', core, -⟩ := h (by simp [Good]) (not_abortive_ret v) Γ hG
        ⟨p, hp, argsOK_any (by simp [sg0]) rfl⟩ hpre
      have e0 : p0 = p := Option.some.inj (core.1.symm.trans hp)
      subst e0; rw [hpOf_of hp, hpOf_of core.2.1]; exact core.2.2.1.1)

/-- `frame_open`: `bFOFast = 63.35B` and preserves `hpOf` (via `fo_spec`). -/
private theorem fo_amhp (M : Nat) (msg : BitVec 64) :
    AmortCalleeHp σ guestCtx (nm "frame_open")
      (fun vs s => vs = [.val (.word msg), .val (.word (BitVec.ofNat 64 0))] ∧
        ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ FoPre M msg Γ s)
      bFOFast bFOFast :=
  Tight2.amhpCallee_of_cost (Inv.calleeCostP_of_calleeCost fo_cost_fast) (fun _ _ _ => trivial)
    (FunSpec.mono (fo_spec (σ := σ)) fun vs s r t h ⟨hvs, Γ, p, hG, hp, ⟨_, hnp, ⟨e0, he0, _⟩, ⟨c0, hc0, _⟩, _, _⟩⟩ v hv => by
      subst hv; subst hvs
      obtain ⟨Γ', p0, p', core, -⟩ := h (by simp [Good]) (by simp [Abortive]) Γ hG
        ⟨p, hp, argsOK_any (by simp [sgFO]) rfl⟩ ⟨msg, 0, rfl, hnp, ⟨e0, he0⟩, ⟨c0, hc0⟩⟩
      have e0' : p0 = p := Option.some.inj (core.1.symm.trans hp)
      subst e0'; rw [hpOf_of hp, hpOf_of core.2.1]; exact core.2.2.1.1)

/-- Generic `try f(args) catch EvmErr => hv { hprog }` amortized rule where `f` has plain cost `Bf`,
keeps `hpOf` on both `.returned` and `.exception nmEvmErr`, and `hprog` has `AmortHp` `(Bhn, Bha)`. -/
private theorem amhp_call_catchEvm {P : State σ → Prop} {f hv : MlS}
    {args : List (ExpHOL 64)} {hprog : ProgHOL 64}
    {PreC : List (ValueHOL 64) → State σ → Prop}
    {R : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    {Bf Bhn Bha : Nat}
    (hf : Inv.CalleeCostP σ guestCtx f PreC Bf)
    (hpre : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee, PreC vs (callEntryStateHOLFinite s callee))
    (hspec : FunSpec σ guestCtx f R)
    (hhp_ret : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs → ∀ callee v st,
      R vs (callEntryStateHOLFinite s callee) (.returned v) st → hpOf s ≤ hpOf st)
    (hhp_evm : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs → ∀ callee v st,
      R vs (callEntryStateHOLFinite s callee) (.exception nmEvmErr v) st →
        hpOf s ≤ hpOf st ∧
        AmortHp σ guestCtx (fun u => u = setVarHOLFinite hv v { st with locals := s.locals })
          hprog Bhn Bha) :
    AmortHp σ guestCtx P (.call (some (none, some (nmEvmErr, hv, hprog))) f args)
      (1 + Bf + Bhn) (1 + Bf + Bha) := by
  intro s hs hP hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call _ f args)]; dsimp only
  split; · intro hg; exact absurd rfl hg.2
  rename_i vs hvs
  split; · intro hg; exact absurd rfl hg.2
  rename_i body callee rs hlk
  have hlkX : lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) := by
    rw [← hs.1]; exact hlk
  split; · intro hg; exact absurd rfl hg.1
  rename_i hclk0
  have hce_clk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
    simp [callEntryStateHOLFinite]; omega
  cases hcall : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
  | mk r1 st =>
    try dsimp only
    cases r1 with
    | none => intro hg; exact absurd rfl hg.2
    | some rv =>
      cases rv with
      | returned v =>
        dsimp only; split; swap; · intro hg; exact absurd rfl hg.2
        intro _
        have hc := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs
          ⟨rfl, hpre s hs hP vs hvs callee⟩ (by rw [hcall]; simp [Good])
        rw [hcall] at hc; dsimp only at hc
        have hR := hspec vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs rfl (.returned v) (by rw [hcall])
        rw [hcall] at hR; dsimp only at hR
        have hpot := hpPotPure_anti (hhp_ret s hs hP vs hvs callee v st hR)
        have hpst : hpPotPure { st with locals := s.locals } = hpPotPure st := rfl
        refine ⟨fun _ => ?_, fun hA => absurd (Or.inl rfl) hA⟩
        change s.clock + hpPotPure { st with locals := s.locals } ≤ st.clock + hpPotPure s + (1 + Bf + Bhn)
        rw [hpst]; omega
      | exception eid ev =>
        dsimp only
        have hc := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs
          ⟨rfl, hpre s hs hP vs hvs callee⟩ (by rw [hcall]; simp [Good])
        rw [hcall] at hc; dsimp only at hc
        split
        · rename_i heid; subst heid
          split; swap; · intro hg; exact absurd rfl hg.2
          split; swap; · intro hg; exact absurd rfl hg.2
          intro hgh
          have hR := hspec vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs rfl (.exception nmEvmErr ev) (by rw [hcall])
          rw [hcall] at hR; dsimp only at hR
          obtain ⟨hhp, hhprog⟩ := hhp_evm s hs hP vs hvs callee ev st hR
          have hst_ctx : InCtx st guestCtx := by
            have := inCtx_eval (s := callEntryStateHOLFinite s callee) hs body; rw [hcall] at this; exact this
          have hhp_pot := hpPotPure_anti hhp
          set u := setVarHOLFinite hv ev { st with locals := s.locals }
          have hh1 := hhprog u hst_ctx rfl hgh
          have hu_clk : u.clock = st.clock := rfl
          have hu_pot : hpPotPure u = hpPotPure st := rfl
          have hpot2 : hpPotPure { (evaluateHOLFiniteState u hprog).2 with
              locals := (evaluateHOLFiniteState u hprog).2.locals.resVarEq (hv, s.locals.lookup hv) } =
              hpPotPure (evaluateHOLFiniteState u hprog).2 := rfl
          have hclk2 : ({ (evaluateHOLFiniteState u hprog).2 with
              locals := (evaluateHOLFiniteState u hprog).2.locals.resVarEq (hv, s.locals.lookup hv) } : State σ).clock =
              (evaluateHOLFiniteState u hprog).2.clock := rfl
          rw [hu_clk, hu_pot] at hh1
          refine ⟨fun hN => ?_, fun hA => ?_⟩
          · have := hh1.1 hN
            change s.clock + hpPotPure { (evaluateHOLFiniteState u hprog).2 with
                locals := (evaluateHOLFiniteState u hprog).2.locals.resVarEq (hv, s.locals.lookup hv) } ≤
              ({ (evaluateHOLFiniteState u hprog).2 with
                locals := (evaluateHOLFiniteState u hprog).2.locals.resVarEq (hv, s.locals.lookup hv) } : State σ).clock +
                hpPotPure s + (1 + Bf + Bhn)
            rw [hpot2, hclk2]; omega
          · have := hh1.2 hA
            change s.clock ≤ ({ (evaluateHOLFiniteState u hprog).2 with
                locals := (evaluateHOLFiniteState u hprog).2.locals.resVarEq (hv, s.locals.lookup hv) } : State σ).clock +
                hpPotPure s + (1 + Bf + Bha)
            rw [hclk2]; omega
        · intro _
          have hclk_el : st.emptyLocalsHOLFinite.clock = st.clock := rfl
          refine ⟨(fun hN => by rcases hN with h | ⟨_, h⟩ <;> cases h), ?_⟩
          intro _
          change s.clock ≤ st.emptyLocalsHOLFinite.clock + hpPotPure s + (1 + Bf + Bha)
          rw [hclk_el]; omega
      | finalFfi _ =>
        intro hg
        have hc := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs
          ⟨rfl, hpre s hs hP vs hvs callee⟩ (by rw [hcall]; exact hg)
        rw [hcall] at hc; dsimp only at hc
        have hclk_el : st.emptyLocalsHOLFinite.clock = st.clock := rfl
        refine ⟨(fun hN => by rcases hN with h | ⟨_, h⟩ <;> cases h), ?_⟩
        intro _
        change s.clock ≤ st.emptyLocalsHOLFinite.clock + hpPotPure s + (1 + Bf + Bha)
        rw [hclk_el]; omega
      | timeOut => intro hg; exact absurd rfl hg.1
      | error | «break» | «continue» => intro hg; exact absurd rfl hg.2

/-! ## 2. Amortized `d0Handler`, `d0Block`, and `process_message` (`pm_amhp_weighted`) -/

private theorem d0Handler_amhp :
    AmortHp σ guestCtx
      (fun s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ JrNZ s)
      d0Handler bHFast bHFast := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have hScrRel : CalleeCost σ guestCtx (nm "scratch_release") 0 := Walk.hFind23_cost (by decide_cbv)
  have hFmRel : CalleeCost σ guestCtx (nm "frame_mem_release") 0 := Wire.calleeCost_guest rfl
  have hBranch1 : AmortHp σ guestCtx
      (fun s => (∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ JrNZ s) ∧
        CondTrue s (.cmp .equal (lv (nm "perr")) (cw 1)))
      (.seq (callD (nm "scratch_release") [ldW (nm "child") 208])
        (.seq (callD (nm "frame_mem_release") [ldW (nm "child") 224])
          (.seq (.assign .global (nm "ev") (lv (nm "parent")))
            (.seq (.assign .global (nm "cur_cont") (lv (nm "parent_cont")))
              (.raise (nm "EvmErr") (lv (nm "perr"))))))) 2 2 := by
    refine amhp_of_cost_nonnorm
      (Inv.costP_of_cost ((cost_seq (cost_call (Bh := 0) hScrRel (by intro _ _ _ _ h; cases h))
        (cost_seq (cost_call (Bh := 0) hFmRel (by intro _ _ _ _ h; cases h))
          (cost_seq (cost_assign _ _ _) (cost_seq (cost_assign _ _ _) (cost_raise _ _))))).mono (by omega))) ?_
    intro s _ _ hg
    -- Prove directly that `seq (callD ...) ... (raise ...)` never returns `IsNorm`!
    have hstep_nn : ∀ (p : ProgHOL 64) (u : State σ),
        (∀ v, (evaluateHOLFiniteState u p).1 ≠ some (.returned v)) →
        ∀ q, (∀ w : State σ, Good (evaluateHOLFiniteState w q).1 → ¬ IsNorm (evaluateHOLFiniteState w q).1) →
        Good (evaluateHOLFiniteState u (.seq p q)).1 → ¬ IsNorm (evaluateHOLFiniteState u (.seq p q)).1 := by
      intro p u hp q hq hgs
      revert hgs
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      cases h1 : evaluateHOLFiniteState u p with
      | mk r1 t1 =>
        dsimp only
        cases r1 with
        | none => intro hgq; exact hq t1 hgq
        | some rv =>
          intro _; rintro (h | ⟨v, h⟩)
          · cases h
          · cases h; exact hp v (congrArg Prod.fst h1)
    have hcallD_nr : ∀ (f : MlS) (as : List (ExpHOL 64)) (u : State σ) (v : ValueHOL 64),
        (evaluateHOLFiniteState u (callD f as)).1 ≠ some (.returned v) := by
      intro f as u v; unfold callD; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split; · simp
      split; · simp
      split; · simp
      rename_i body callee rs _ _
      cases hres : evaluateHOLFiniteState (callEntryStateHOLFinite u callee) body with
      | mk r st =>
        cases r with
        | none => simp
        | some rv => cases rv with | returned _ => dsimp only; split <;> simp | _ => simp
    have hass_nr : ∀ (k : VarKind) (n : MlS) (e : ExpHOL 64) (u : State σ) (v : ValueHOL 64),
        (evaluateHOLFiniteState u (.assign k n e)).1 ≠ some (.returned v) := by
      intro k n e u v; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split; · simp
      split <;> simp
    have hraise_nn : ∀ (u : State σ), Good (evaluateHOLFiniteState u (.raise (nm "EvmErr") (lv (nm "perr")))).1 →
        ¬ IsNorm (evaluateHOLFiniteState u (.raise (nm "EvmErr") (lv (nm "perr")))).1 := by
      intro u hgu; revert hgu; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · split
        · intro _ hN; rcases hN with h | ⟨_, h⟩ <;> cases h
        · intro h; exact absurd rfl h.2
      · intro h; exact absurd rfl h.2
    exact hstep_nn _ s (hcallD_nr _ _ s) _ (fun u1 =>
      hstep_nn _ u1 (hcallD_nr _ _ u1) _ (fun u2 =>
        hstep_nn _ u2 (hass_nr _ _ _ u2) _ (fun u3 =>
          hstep_nn _ u3 (hass_nr _ _ _ u3) _ hraise_nn))) hg
  have hTail : AmortHp σ guestCtx
      (fun s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ JrNZ s)
      (.seq (callD (nm "state_restore") [lv (nm "prep_snapshot")])
        (.seq (.store (.op .add [lv (nm "msg"), cw 48]) (lv (nm "prep_reservoir")))
          (.seq (.store (.op .add [gv (nm "ev"), cw 200]) (cw 0))
            (.seq (callD (nm "refill_frame_state_gas") [])
              (.seq (callD (nm "frame_halt") [lv (nm "perr")])
                (.seq (.assign .global (nm "ev") (lv (nm "parent")))
                  (.seq (.assign .global (nm "cur_cont") (lv (nm "parent_cont")))
                    (.return (lv (nm "child"))))))))))
      (1 + Wire.srBGuest + 2) (1 + Wire.srBGuest + 2) := by
    have hSrC : AmortHp σ guestCtx
        (fun s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ JrNZ s)
        (callD (nm "state_restore") [lv (nm "prep_snapshot")])
        (1 + Wire.srBGuest) (1 + Wire.srBGuest) :=
      Tight2.amhp_callD sr_amhp fun s _ ⟨Γ, p, hG, hp, hJ⟩ vs hvs callee =>
        ⟨Γ, p, (G_locFree hH s _ _).mpr hG, (ptrsOf_congr rfl).trans hp, evs_one hvs, jrNZ_congr rfl hJ⟩
    have hRest : AmortHp σ guestCtx (fun _ => True)
        (.seq (.store (.op .add [lv (nm "msg"), cw 48]) (lv (nm "prep_reservoir")))
          (.seq (.store (.op .add [gv (nm "ev"), cw 200]) (cw 0))
            (.seq (callD (nm "refill_frame_state_gas") [])
              (.seq (callD (nm "frame_halt") [lv (nm "perr")])
                (.seq (.assign .global (nm "ev") (lv (nm "parent")))
                  (.seq (.assign .global (nm "cur_cont") (lv (nm "parent_cont")))
                    (.return (lv (nm "child"))))))))) 2 2 := by
      refine (Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
        Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
        Tight2.amhp_seq (R := fun _ => True) (Tight2.amhp_callD refill_amhp fun _ _ _ _ _ _ => trivial) (fun _ _ _ _ _ => trivial) <|
        Tight2.amhp_seq (R := fun _ => True) (Tight2.amhp_callD halt_amhp fun _ _ _ _ _ _ => trivial) (fun _ _ _ _ _ => trivial) <|
        Tight2.amhp_seq (R := fun _ => True) (amhp_assign_global_nonptr (by decide) (by decide) (by decide)) (fun _ _ _ _ _ => trivial) <|
        Tight2.amhp_seq (R := fun _ => True) (amhp_assign_global_nonptr (by decide) (by decide) (by decide)) (fun _ _ _ _ _ => trivial) <|
        Tight2.amhp_return).mono (by omega) (by omega)
    exact (Tight2.amhp_seq (R := fun _ => True) hSrC (fun _ _ _ _ _ => trivial) hRest).mono (by omega) (by omega)
  unfold d0Handler bHFast
  refine (Tight2.amhp_seq
    (R := fun s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ JrNZ s)
    (Tight2.amhp_ite hBranch1 Tight2.amhp_skip)
    (hoare_ite (fun s _ _ htr hr => by
      exfalso
      have hraise_nn : ∀ u : State σ, (evaluateHOLFiniteState u (.raise (nm "EvmErr") (lv (nm "perr")))).1 ≠ none := by
        intro u; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        split; · split <;> simp
        · simp
      exact eval_seq_nn (fun u1 => eval_seq_nn (fun u2 => eval_seq_nn (fun u3 =>
        eval_seq_nn hraise_nn u3) u2) u1) s hr)
      (hoare_skip fun _ _ h _ => h.1))
    hTail).mono (by omega) (by omega)

/-- Fixed prefix bound of `process_message` (`≈ 60.5e18`, dominated solely by `bD0`!). -/
def pmPrefixFast : Nat := bFOFast + bD0 + bFS + bHFast + 6

/-- Normal amortized bound of `process_message`. -/
def pmBnFast (M : Nat) : Nat := pmPrefixFast + M6.FinFastM6.bRFHpM6FastN M

/-- Abnormal-exit amortized bound of `process_message`. -/
def pmBaFast (M : Nat) : Nat := pmPrefixFast + M6.FinFastM6.bRFHpM6FastA M

private theorem d0_block_amhp (M : Nat) :
    AmortHp σ guestCtx (PI M) d0Block (1 + 0 + (1 + bD0 + bHFast)) (1 + 0 + (1 + bD0 + bHFast)) := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold d0Block
  refine (Tight2.amhp_decCall (Bkn := 1 + bD0 + bHFast) (Bka := 1 + bD0 + bHFast) snap_amhp
    (fun s _ ⟨Γ, p, hG, hp, _⟩ vs hvs cal =>
      ⟨Γ, p, (G_locFree hH s _ _).mpr hG, (ptrsOf_congr rfl).trans hp, evs_zero hvs⟩)
    snap_spec fun s _ hP vs hvs cal v st hR _ => ?_).mono (by omega) (by omega)
  obtain rfl := evs_zero hvs
  have hP1 : PI M (setVarHOLFinite (nm "prep_snapshot") v { st with locals := s.locals }) :=
    pi_set (pi_loc (pi_snap hP hR) s.locals st.clock) _ _
  refine Tight2.amhp_dec fun s1 _ hs1 _ _ _ => ?_
  subst hs1
  refine Tight2.amhp_dec fun s2 _ hs2 _ _ _ => ?_
  subst hs2
  refine amhp_call_catchEvm (Bhn := bHFast) (Bha := bHFast) (AuthorizationBothProof.authorizationDepth_cost M)
    (fun t _ ht _ _ cal => by subst ht; exact pi_entry (pi_set (pi_set hP1 _ _) _ _) cal)
    (D0.d0SpecH_final M) ?_ ?_
  · intro t _ ht vs1 hvs1 cal v1 st1 hR1
    subst ht
    obtain ⟨Γ, p, hG, hp, hpre⟩ := pi_entry (pi_set (pi_set hP1 _ _) _ _) cal
    obtain ⟨Γ', hG', -, hk1, -⟩ := hR1 (by simp [Good]) (not_abortive_ret v1) Γ hG ⟨evs_zero hvs1, hpre⟩
    exact hpOf_le_of_keepH' hG hG' (hk1 v1 rfl)
  · intro t _ ht vs1 hvs1 cal v1 st1 hR1
    subst ht
    obtain ⟨Γ, p, hG, hp, hpre⟩ := pi_entry (pi_set (pi_set hP1 _ _) _ _) cal
    obtain ⟨Γ', hG', ⟨-, -, hJ'⟩, -, hk2, -⟩ := hR1 (by simp [Good]) (not_abortive_evm v1) Γ hG ⟨evs_zero hvs1, hpre⟩
    obtain ⟨p', hp', -⟩ := id hG'
    refine ⟨hpOf_le_of_keepH' hG hG' (hk2 v1 rfl), d0Handler_amhp.pre fun u _ hu => ?_⟩
    subst hu
    exact ⟨Γ', p', (G_locFree hH st1 _ _).mpr hG', (ptrsOf_congr rfl).trans hp', jrNZ_congr rfl (hJ' v1 rfl)⟩

theorem pm_amhp_weighted {M : Nat} (hM : M ≤ 30000002) :
    AmortCalleeHp σ guestCtx (nm "process_message")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p (sg1 []).params vs ∧ AuthorizationBothEntry.PmPre M vs s Γ)
      (pmBnFast M) (pmBaFast M) := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have hF := fhypsB_of_stage (σ := σ)
  have hk3 : AmortHp σ guestCtx (AuthorizationBothEntry.P2 M) pmK3
      (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastN M + 0))) (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastA M + 0))) := by
    have rfC : AmortHp σ guestCtx (PI M) (callD (nm "run_frames") []) (1 + M6.FinFastM6.bRFHpM6FastN M) (1 + M6.FinFastM6.bRFHpM6FastA M) :=
      Tight2.amhp_callD (M6.FinFastM6.run_frames_amhp_m6_fast hM) fun s _ hP vs hvs cal => by
        obtain rfl := evs_zero hvs
        obtain ⟨Γ, p, hG, hp, hpre⟩ := pi_entry hP cal
        exact ⟨Γ, p, hG, hp, argsOK_any (by simp [sg0]) rfl, hpre⟩
    have tailC : AmortHp σ guestCtx (PI M)
        (.seq (callD (nm "run_frames") []) (.return (lv (nm "child"))))
        (1 + M6.FinFastM6.bRFHpM6FastN M + 0) (1 + M6.FinFastM6.bRFHpM6FastA M + 0) :=
      (Tight2.amhp_seq (R := fun _ => True) rfC (fun _ _ _ _ _ => trivial) Tight2.amhp_return).mono
        (by omega) (by unfold M6.FinFastM6.bRFHpM6FastN M6.FinFastM6.bRFHpM6FastA; omega)
    have fsC : AmortHp σ guestCtx (PI M) (callD (nm "frame_start") []) (1 + bFS) (1 + bFS) :=
      Tight2.amhp_callD (fs_amhp M hM) fun s _ hP vs hvs cal => ⟨evs_zero hvs, pi_entry hP cal⟩
    have fsH : Hoare σ guestCtx (PI M) (callD (nm "frame_start") []) (PIQ M) :=
      hoare_PI_callD (fs_spec (FHypsB.preHyps hF) M) (fun u callee v st hP h => pi_fs hP h)
    have hRfLe : M6.FinFastM6.bRFHpM6FastN M ≤ M6.FinFastM6.bRFHpM6FastA M := by
      unfold M6.FinFastM6.bRFHpM6FastN M6.FinFastM6.bRFHpM6FastA; omega
    have K3b : AmortHp σ guestCtx (PI M)
        (.seq (callD (nm "frame_start") []) (.seq (callD (nm "run_frames") []) (.return (lv (nm "child")))))
        (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastN M + 0)) (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastA M + 0)) :=
      (Tight2.amhp_seq (R := PI M) fsC fsH tailC).mono (by omega) (by omega)
    have storeH : Hoare σ guestCtx (AuthorizationBothEntry.P2 M)
        (.store (.op .add [gv (nm "cur_cont"), cw 24]) (lv (nm "snapshot"))) (PIQ M) := by
      refine hoare_of_hoareG (hoareG_stG (g := "cur_cont") (k := 24) ?_)
      intro s _ ⟨hP, w, hw⟩ G v hG hv; rw [ev_lv, hw] at hv; cases hv
      exact ⟨w, rfl, fun _ _ => pi_ck3 hP hG rfl rfl rfl rfl⟩
    exact (Tight2.amhp_seq (R := PI M) amhp_store storeH K3b).mono (by omega) (by omega)
  have hk2 : AmortHp σ guestCtx (PI M) pmK2
      (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastN M + 0))))
      (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastA M + 0)))) := by
    unfold pmK2
    have hSnap : AmortHp σ guestCtx (PI M)
        (.decCall (nm "snapshot") .one (nm "state_snapshot") [] pmK3)
        (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastN M + 0))))
        (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastA M + 0)))) := by
      refine (Tight2.amhp_decCall (Bkn := 0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastN M + 0)))
        (Bka := 0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastA M + 0))) snap_amhp
        (fun s _ ⟨Γ, p, hG, hp, _⟩ vs hvs cal =>
          ⟨Γ, p, (G_locFree hH s _ _).mpr hG, (ptrsOf_congr rfl).trans hp, evs_zero hvs⟩)
        snap_spec fun s _ hP vs hvs cal v st hR hsh => ?_).mono (by omega) (by omega)
      obtain rfl := evs_zero hvs
      obtain ⟨w, rfl⟩ := val_of_shapeEq_one' hsh
      exact hk3.pre fun t _ ht => by
        rw [ht]; exact ⟨pi_set (pi_loc (pi_snap hP hR) s.locals st.clock) _ _, w, lk_set_self _ _ _⟩
    exact (Tight2.amhp_seq (R := PI M) Tight2.amhp_skip (hoare_skip fun _ _ h _ => h) hSnap).mono (by omega) (by omega)
  have hk1 : AmortHp σ guestCtx (PI M) pmK1
      ((1 + 0 + (1 + bD0 + bHFast)) + (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastN M + 0)))))
      ((1 + 0 + (1 + bD0 + bHFast)) + (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastA M + 0))))) := by
    unfold pmK1
    have dC := d0_block_amhp (σ := σ) M
    have dH := (AuthorizationBothEntry.d0_block (σ := σ) M D0.d0Spec_final).2
    have iteC : AmortHp σ guestCtx (PI M)
        (.ite (.cmp .equal (ldW (nm "msg") 128) (cw 0)) d0Block .skip)
        (1 + 0 + (1 + bD0 + bHFast)) (1 + 0 + (1 + bD0 + bHFast)) :=
      (Tight2.amhp_ite (dC.pre fun _ _ h => h.1) Tight2.amhp_skip).mono (by omega) (by omega)
    have iteH : Hoare σ guestCtx (PI M)
        (.ite (.cmp .equal (ldW (nm "msg") 128) (cw 0)) d0Block .skip) (PIQ M) :=
      hoare_ite (hoare_pre dH fun _ _ h => h.1) (hoare_skip fun _ _ h _ => h.1)
    have hSeq2 : AmortHp σ guestCtx (PI M)
        (.seq (.ite (.cmp .equal (ldW (nm "msg") 128) (cw 0)) d0Block .skip) pmK2)
        ((1 + 0 + (1 + bD0 + bHFast)) + (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastN M + 0)))))
        ((1 + 0 + (1 + bD0 + bHFast)) + (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastA M + 0))))) :=
      (Tight2.amhp_seq (R := PI M) iteC iteH hk2).mono (by omega) (by omega)
    exact (Tight2.amhp_seq (R := PI M) Tight2.amhp_skip (hoare_skip fun _ _ h _ => h) hSeq2).mono (by omega) (by omega)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, -, hlk⟩ := lookupCode_one code_pm hl
  rintro s hs ⟨hloc, ⟨Γ, p, hG, hp, hargs, msg, hvs, hfo⟩, _⟩ hg
  obtain rfl : A = .val (.word msg) := List.head_eq_of_cons_eq hvs
  have hbody : AmortHp σ guestCtx (P0 M msg) pmBody (pmBnFast M) (pmBaFast M) := by
    unfold pmBody
    have hfoC : AmortHp σ guestCtx (P0 M msg)
        (.decCall (nm "child") .one (nm "frame_open") [lv (nm "msg"), cw 0] pmK1)
        (1 + bFOFast + ((1 + 0 + (1 + bD0 + bHFast)) + (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastN M + 0))))))
        (1 + bFOFast + ((1 + 0 + (1 + bD0 + bHFast)) + (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastA M + 0)))))) := by
      refine (Tight2.amhp_decCall
        (Bkn := (1 + 0 + (1 + bD0 + bHFast)) + (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastN M + 0)))))
        (Bka := (1 + 0 + (1 + bD0 + bHFast)) + (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastA M + 0)))))
        (fo_amhp M msg) ?_ (fo_spec (σ := σ)) ?_).mono (by omega) (by omega)
      · intro s1 _ ⟨Γ1, p1, hG1, hp1, hf1, hl1⟩ vs1 hvs1 cal1
        have hev : evs s1 [lv (nm "msg"), cw 0] = some [.val (.word msg), .val (.word 0)] :=
          evs_cons (by rw [ev_lv]; exact hl1) (evs_cons (ev_cw s1 0) evs_nil)
        rw [hev] at hvs1; cases hvs1
        exact ⟨rfl, Γ1, p1, (G_locFree hH s1 _ _).mpr hG1, (ptrsOf_congr rfl).trans hp1, hf1⟩
      · intro s1 _ hP vs1 hvs1 cal1 v1 st1 hR' _
        obtain ⟨Γ1, p1, hG1, hp1, hf1, hl1⟩ := hP
        have hev : evs s1 [lv (nm "msg"), cw 0] = some [.val (.word msg), .val (.word 0)] :=
          evs_cons (by rw [ev_lv]; exact hl1) (evs_cons (ev_cw s1 0) evs_nil)
        rw [hev] at hvs1; cases hvs1
        exact AmortHp.pre hk1 fun t _ ht => by
          rw [ht]; exact pi_set (pi_loc (pi_fo ⟨Γ1, p1, hG1, hp1, hf1, hl1⟩ hR') s1.locals st1.clock) _ _
    have hd2 := Tight2.amhp_dec (P := P0 M msg) (x := nm "parent_cont") (sh := .one) (e := gv (nm "cur_cont"))
      fun s1 _ hP v _ _ => hfoC.pre fun t _ ht => by subst ht; exact p0_set hP (by decide) v
    have hd1 := Tight2.amhp_dec (P := P0 M msg) (x := nm "parent") (sh := .one) (e := gv (nm "ev"))
      fun s1 _ hP v _ _ => hd2.pre fun t _ ht => by subst ht; exact p0_set hP (by decide) v
    have guardC : AmortHp σ guestCtx (P0 M msg)
        (.ite (.cmp .lower (cw 1024) (ldW (nm "msg") 128)) (.raise (nm "EvmErr") (cw 7)) .skip) 0 0 :=
      (Tight2.amhp_ite amhp_raise Tight2.amhp_skip).mono (by decide) (by decide)
    have guardH : Hoare σ guestCtx (P0 M msg)
        (.ite (.cmp .lower (cw 1024) (ldW (nm "msg") 128)) (.raise (nm "EvmErr") (cw 7)) .skip)
        (fun r t => r = none → P0 M msg t) :=
      hoare_ite hoare_raise (hoare_skip fun _ _ h _ => h.1)
    have hseq := Tight2.amhp_seq (R := P0 M msg) guardC guardH
      (Tight2.amhp_seq (R := P0 M msg) Tight2.amhp_skip (hoare_skip fun _ _ h _ => h) hd1)
    exact hseq.mono (by unfold pmBnFast pmPrefixFast; omega) (by unfold pmBaFast pmPrefixFast; omega)
  exact hbody s hs ⟨Γ, p, hG, hp, hfo, by rw [hloc]; exact hlk⟩ hg

/-! ## 3. Amortized `pcmHandler`, `pcmK6`, and `process_create_message` (`pcm_amhp_weighted`) -/

private theorem pcmHandler_amhp :
    AmortHp σ guestCtx
      (fun s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ JrNZ s)
      pcmHandler bHdlFast bHdlFast := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold pcmHandler bHdlFast
  have hSrC := Tight2.amhp_callD sr_amhp (P := fun s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧
      ptrsOf s = some p ∧ JrNZ s) (args := [lv (nm "snapshot")])
    fun s _ ⟨Γ, p, hG, hp, hJ⟩ vs hvs cal =>
      ⟨Γ, p, (G_locFree hH s _ _).mpr hG, (ptrsOf_congr rfl).trans hp, evs_one hvs, jrNZ_congr rfl hJ⟩
  have hRest : AmortHp σ guestCtx (fun _ => True)
      (.seq (callD (nm "refill_frame_state_gas") [])
        (.seq (callD (nm "frame_halt") [lv (nm "err")])
          (.seq (.store (.op .add [gv (nm "ev"), cw 120]) (gv (nm "evm_empty")))
            (.store (.op .add [gv (nm "ev"), cw 128]) (cw 0))))) 2 2 :=
    (Tight2.amhp_seq (R := fun _ => True) (Tight2.amhp_callD refill_amhp fun _ _ _ _ _ _ => trivial) (fun _ _ _ _ _ => trivial) <|
      Tight2.amhp_seq (R := fun _ => True) (Tight2.amhp_callD halt_amhp fun _ _ _ _ _ _ => trivial) (fun _ _ _ _ _ => trivial) <|
      Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) amhp_store).mono (by omega) (by omega)
  exact (Tight2.amhp_seq (R := fun _ => True) hSrC (fun _ _ _ _ _ => trivial) hRest).mono (by omega) (by omega)

private theorem pcmThen_amhp (msg child : BitVec 64) :
    AmortHp σ guestCtx (P6 msg child) pcmThen
      (1 + M6.CfFast65536.bCf65536 + bHdlFast) (1 + M6.CfFast65536.bCf65536 + bHdlFast) := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold pcmThen
  refine Tight2.amhp_dec fun s _ hP v _ _ => ?_
  obtain ⟨⟨Γ, p, hG, hp, ⟨o, ho, hob, hot⟩, hJ, htg⟩, hlm, hlc⟩ := hP
  have hassH : Hoare σ guestCtx (fun t => t = setVarHOLFinite (nm "parent") v s)
      (.assign .global (nm "ev") (lv (nm "child"))) (fun r t => r = none → P6Ev msg child t) := by
    refine hoare_of_hoareG (hoareG_assignK fun t _ ht v' hv' _ => ?_)
    subst ht
    have hlc1 : (setVarHOLFinite (nm "parent") v s).locals.lookup (nm "child") =
        some (.val (.word child)) := (lk_set_ne _ _ (by decide)).trans hlc
    have hlm1 : (setVarHOLFinite (nm "parent") v s).locals.lookup (nm "msg") =
        some (.val (.word msg)) := (lk_set_ne _ _ (by decide)).trans hlm
    rw [ev_lv, hlc1] at hv'; cases hv'
    intro _
    let u := setGlobalHOLFinite nmEv (.val (.word child)) (setVarHOLFinite (nm "parent") v s)
    change P6Ev msg child u
    have hG1 : G guestC (Hooks.guestHooksR (σ := σ)) Γ (setVarHOLFinite (nm "parent") v s) :=
      (G_locFree hH s _ _).mpr hG
    have hgo : ∀ g, g ≠ nmEv → u.globals.lookup g = (setVarHOLFinite (nm "parent") v s).globals.lookup g := by
      intro g hg; show (s.globals.update (nmEv, _)).lookup g = _; rw [lookup_update_ne _ _ (Ne.symm hg)]; rfl
    have hge : gword u nmEv = some child := by
      refine gword_of ?_; show (s.globals.update (nmEv, _)).lookup nmEv = _; rw [lookup_update_self]
    have hp1 : ptrsOf u = some p := by
      have : ptrsOf u = ptrsOf (setVarHOLFinite (nm "parent") v s) := by
        unfold ptrsOf gword; rw [hgo gHeap (by decide), hgo gFrame (by decide), hgo gScratch (by decide)]
      exact this.trans ((ptrsOf_congr rfl).trans hp)
    have hGu : G guestC (Hooks.guestHooksR (σ := σ)) Γ u :=
      Ptx.G_ev_set hG1 rfl rfl rfl hgo ⟨child, hge, Or.inr ⟨o, ho, hob, hot⟩⟩
    have hJu : JrNZ u := jrNZ_of_lookup
      (fun g hg => hgo g (by simp [jrGs] at hg; rcases hg with rfl | rfl <;> decide)) (jrNZ_congr rfl hJ)
    exact ⟨⟨Γ, p, hGu, hp1, ⟨o, ho, hot, by rw [hob]; exact hge⟩, hJu, htg⟩, hlm1, hlc1⟩
  refine (Tight2.amhp_seq (R := P6Ev msg child)
    (B2n := 1 + M6.CfFast65536.bCf65536 + bHdlFast) (B2a := 1 + M6.CfFast65536.bCf65536 + bHdlFast)
    (amhp_assign_global_nonptr (by decide) (by decide) (by decide)) hassH ?_).mono (by omega) (by omega)
  refine Tight2.amhp_dec fun s2 _ hP2 v2 _ _ => ?_
  have hCfPre : ∀ t, t = setVarHOLFinite (nm "err") v2 s2 →
      ∀ vs, evs t [lv (nm "msg"), lv (nm "child")] = some vs → ∀ cal,
        ∃ Γ2 p2, G guestC (Hooks.guestHooksR (σ := σ)) Γ2 (callEntryStateHOLFinite t cal) ∧
          ptrsOf (callEntryStateHOLFinite t cal) = some p2 ∧
          ArgsOK guestC Γ2 p2 (sgA 2 [Hooks.gJn]).params vs ∧
          CfPre guestC tEV vs (callEntryStateHOLFinite t cal) Γ2 := by
    intro t ht vs hvs cal; subst ht
    obtain ⟨⟨Γ2, p2, hG2, hp2, ⟨o2, ho2⟩, hJ2, htg2⟩, hlm2, hlc2⟩ := hP2
    have hlm3 : (setVarHOLFinite (nm "err") v2 s2).locals.lookup (nm "msg") =
        some (.val (.word msg)) := (lk_set_ne _ _ (by decide)).trans hlm2
    have hlc3 : (setVarHOLFinite (nm "err") v2 s2).locals.lookup (nm "child") =
        some (.val (.word child)) := (lk_set_ne _ _ (by decide)).trans hlc2
    rw [evs_cons (ev_lv_eq hlm3) (evs_cons (ev_lv_eq hlc3) evs_nil)] at hvs; cases hvs
    have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ2 (callEntryStateHOLFinite (setVarHOLFinite (nm "err") v2 s2) cal) :=
      (G_locFree hH s2 _ _).mpr hG2
    have hpe : ptrsOf (callEntryStateHOLFinite (setVarHOLFinite (nm "err") v2 s2) cal) = some p2 :=
      (ptrsOf_congr rfl).trans hp2
    refine ⟨Γ2, p2, hGe, hpe, argsOK_any (by simp [sgA]) rfl, ⟨o2, ho2⟩, jrNZ_congr rfl hJ2, ?_⟩
    intro m hm p' hp'
    simp only [List.head?_cons, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hm
    subst hm
    have hpp' : p' = p2 := Option.some.inj (hp'.symm.trans hpe); subst hpp'
    exact Ptx.cfOK_of_tgtB (Ptx.ordered_of_G hGe hpe) (Ptx.layout_of_G hGe hpe) htg2
  have hCfCall : AmortHp σ guestCtx (fun t => t = setVarHOLFinite (nm "err") v2 s2)
      (.call (some (none, some (nmEvmErr, nm "err", pcmHandler))) (nm "create_finish") [lv (nm "msg"), lv (nm "child")])
      (1 + M6.CfFast65536.bCf65536 + bHdlFast) (1 + M6.CfFast65536.bCf65536 + bHdlFast) :=
    amhp_call_catchEvm (hv := nm "err") (Bhn := bHdlFast) (Bha := bHdlFast) (M6.CfFast65536.cf_condCost_65536 (σ := σ))
      (fun t _ ht vs hvs cal => hCfPre t ht vs hvs cal)
      (Frames.cf_guestR (σ := σ))
      (fun t _ ht vs hvs cal v1 st1 hR1 => by
        obtain ⟨Γ2, p2, hGe, hpe, hargs, hcfp⟩ := hCfPre t ht vs hvs cal
        obtain ⟨Γ', p0, p', core, -⟩ := hR1 (by simp [Good]) (not_abortive_ret v1) Γ2 hGe ⟨p2, hpe, hargs⟩ hcfp
        have e0 : p0 = p2 := Option.some.inj (core.1.symm.trans hpe)
        subst e0
        have hpt : ptrsOf t = some p0 := (ptrsOf_congr rfl).symm.trans hpe
        rw [hpOf_of hpt, hpOf_of core.2.1]; exact core.2.2.1.1)
      (fun t _ ht vs hvs cal v1 st1 hR1 => by
        obtain ⟨Γ2, p2, hGe, hpe, hargs, hcfp⟩ := hCfPre t ht vs hvs cal
        obtain ⟨Γ', p0, p', core, -⟩ := hR1 (by simp [Good]) (not_abortive_evm v1) Γ2 hGe ⟨p2, hpe, hargs⟩ hcfp
        have e0 : p0 = p2 := Option.some.inj (core.1.symm.trans hpe)
        subst e0
        have hpt : ptrsOf t = some p0 := (ptrsOf_congr rfl).symm.trans hpe
        have hJ' : JrNZ st1 := jrNZ_sumCore (by decide) (by decide) core hcfp.2.1
        refine ⟨by rw [hpOf_of hpt, hpOf_of core.2.1]; exact core.2.2.1.1,
          pcmHandler_amhp.pre fun u _ hu => ?_⟩
        subst hu
        exact ⟨Γ', p', (G_locFree hH st1 _ _).mpr core.2.2.2.2.2.1, (ptrsOf_congr rfl).trans core.2.1,
          jrNZ_congr rfl hJ'⟩)
  refine (Tight2.amhp_seq (R := fun _ => True) hCfCall (fun _ _ _ _ _ => trivial)
    (Tight2.amhp_seq (R := fun _ => True) (amhp_assign_global_nonptr (by decide) (by decide) (by decide))
      (fun _ _ _ _ _ => trivial) Tight2.amhp_return)).mono (by omega) (by omega)

private theorem pcmThen_ne_none (s : State σ) : (evaluateHOLFiniteState s pcmThen).1 ≠ none := by
  have hdec : ∀ {x sh e k} {u : State σ}, (∀ w : State σ, (evaluateHOLFiniteState w k).1 ≠ none) →
      (evaluateHOLFiniteState u (.dec x sh e k)).1 ≠ none := by
    intro x sh e k u hk; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split; · simp
    split; · exact hk _
    · simp
  unfold pcmThen
  exact hdec fun u1 => eval_seq_nn (fun u2 => hdec fun u3 =>
    eval_seq_nn (fun u4 => eval_seq_nn (eval_return_nn _) u4) u3) u1

private theorem pcmK6_amhp (msg child : BitVec 64) :
    AmortHp σ guestCtx (P6 msg child) pcmK6 bK6FastHp bK6FastHp := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have hK7 : AmortHp σ guestCtx (P6 msg child) pcmK7 (1 + Wire.srBGuest) (1 + Wire.srBGuest) := by
    unfold pcmK7
    refine (Tight2.amhp_seq (R := fun _ => True)
      (Tight2.amhp_callD sr_amhp fun s _ ⟨⟨Γ, p, hG, hp, _, hJ, _⟩, _, _⟩ vs hvs cal =>
        ⟨Γ, p, (G_locFree hH s _ _).mpr hG, (ptrsOf_congr rfl).trans hp, evs_one hvs, jrNZ_congr rfl hJ⟩)
      (fun _ _ _ _ _ => trivial) Tight2.amhp_return).mono (by omega) (by omega)
  unfold pcmK6 bK6FastHp
  intro s hs hP hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.ite (.cmp .equal (ldW (nm "child") 160) (cw 0)) pcmThen .skip) pcmK7)]
  dsimp only
  cases hite : evaluateHOLFiniteState s (.ite (.cmp .equal (ldW (nm "child") 160) (cw 0)) pcmThen .skip) with
  | mk r1 t1 =>
    dsimp only
    have hite' := hite
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite _ pcmThen .skip)] at hite'
    dsimp only at hite'
    split at hite'
    · rename_i w _
      by_cases h0 : w = 0
      · subst h0; rw [if_pos rfl, evaluateHOLFiniteState_skip] at hite'
        cases hite'; dsimp only; intro hg
        have h1 := hK7 s hs hP hg
        exact ⟨fun hN => by have := h1.1 hN; omega, fun hA => by have := h1.2 hA; omega⟩
      · rw [if_neg h0] at hite'
        cases r1 with
        | none => exact absurd (congrArg Prod.fst hite') (pcmThen_ne_none s)
        | some rv =>
          dsimp only; intro hg
          have ht := pcmThen_amhp msg child s hs hP (by rw [hite']; exact hg)
          rw [hite'] at ht; dsimp only at ht
          exact ⟨fun hN => by have := ht.1 hN; omega, fun hA => by have := ht.2 hA; omega⟩
    · cases hite'; intro hg; exact absurd rfl hg.2

/-- Normal amortized bound of `process_create_message`. -/
def pcmBnFast (M : Nat) : Nat :=
  1 + (1 + Dst.bDS) + (1 + CompactEntryCosts.bMA) + (1 + Dst.bIN) + 1 + bK6FastHp + pmBnFast M

/-- Abnormal-exit amortized bound of `process_create_message`. -/
def pcmBaFast (M : Nat) : Nat :=
  1 + (1 + Dst.bDS) + (1 + CompactEntryCosts.bMA) + (1 + Dst.bIN) + 1 + bK6FastHp + pmBaFast M

private theorem stSum_amhp {f : MlS} {Bf : Nat}
    {PreC : List (ValueHOL 64) → State σ → Prop}
    (hc : Inv.CalleeCostP σ guestCtx f PreC Bf)
    (hs : StSum σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) guestSt f (sgB [Hooks.gJn])) :
    AmortCalleeHp σ guestCtx f
      (fun vs s => PreC vs s ∧ ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p (sgB [Hooks.gJn]).params vs ∧ JrNZ s) Bf Bf :=
  Tight2.amhpCallee_of_cost hc (fun _ _ h => h.1)
    (FunSpec.mono (sumSpecA_relX hs) fun vs s r t h ⟨_, Γ, p, hG, hp, hargs, hJ⟩ v hv => by
      subst hv
      obtain ⟨Γ', p0, p', core, -⟩ := h (by simp [Good]) (by simp [Abortive]) Γ hG ⟨p, hp, hargs⟩ hJ
      have e0 : p0 = p := Option.some.inj (core.1.symm.trans hp)
      subst e0; rw [hpOf_of hp, hpOf_of core.2.1]; exact core.2.2.1.1)

theorem pcm_amhp_weighted {M : Nat} (hM : M ≤ 30000002) :
    AmortCalleeHp σ guestCtx (nm "process_create_message")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p (sg1 []).params vs ∧ PmPreT M vs s Γ)
      (pcmBnFast M) (pcmBaFast M) := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, -, hlk⟩ := lookupCode_one code_pcm hl
  rintro s hs ⟨hloc, ⟨Γ, p, hG, hp, hargs, msg, hvs, hfo, htg⟩, _⟩ hg
  obtain rfl : A = .val (.word msg) := List.head_eq_of_cons_eq hvs
  have hpcmK5 : ∀ tgt, AmortHp σ guestCtx (J3T M msg tgt) pcmK5
      (1 + pmBnFast M + bK6FastHp) (1 + pmBaFast M + bK6FastHp) := by
    intro tgt
    have hPmLe : pmBnFast M ≤ pmBaFast M := by
      unfold pmBnFast pmBaFast M6.FinFastM6.bRFHpM6FastN M6.FinFastM6.bRFHpM6FastA; omega
    refine (Tight2.amhp_decCall (Bkn := bK6FastHp) (Bka := bK6FastHp) (pm_amhp_weighted hM) ?_ (Entry2.pm_post_closed (M := M) (by omega)) ?_).mono
      (by omega) (by omega)
    · intro s1 _ hP vs1 hvs1 cal1
      obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, -, -⟩, hl1, -⟩ := hP
      rw [evs_cons (ev_lv_eq hl1) evs_nil] at hvs1; cases hvs1
      exact ⟨Γ1, p1, (G_locFree hH s1 _ _).mpr hG1, (ptrsOf_congr rfl).trans hp1,
        argsOK_any (by simp [sg1]) rfl, msg, rfl, hfo1⟩
    · intro s1 _ hP vs1 hvs1 cal1 v1 st1 hR _
      obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, htg1, -⟩, hl1, -⟩ := hP
      rw [evs_cons (ev_lv_eq hl1) evs_nil] at hvs1; cases hvs1
      have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite s1 cal1) :=
        (G_locFree hH s1 _ _).mpr hG1
      have hpe : ptrsOf (callEntryStateHOLFinite s1 cal1) = some p1 := (ptrsOf_congr rfl).trans hp1
      obtain ⟨child, rfl, -, ⟨Γ', hG', hob, hk, hb', -, -⟩, -, -, hJ⟩ :=
        hR Γ1 hGe ⟨msg, rfl, hfo1⟩ v1 rfl
      obtain ⟨p', hp', -⟩ := id hG'
      have htg' := tgtB_step hGe hpe htg1 hk hb' hp'
      exact AmortHp.pre (pcmK6_amhp msg child) fun t _ ht => by
        rw [ht]
        exact ⟨⟨Γ', p', (G_locFree hH st1 _ _).mpr hG', (ptrsOf_congr rfl).trans hp',
          hob, jrNZ_congr rfl hJ, htg'⟩, (lk_set_ne _ _ (by decide)).trans hl1, lk_set_self _ _ _⟩
  have hpcmK2 : ∀ tgt, AmortHp σ guestCtx (J3T M msg tgt) pcmK2
      ((1 + Dst.bDS) + ((1 + CompactEntryCosts.bMA) + ((1 + Dst.bIN) + (1 + pmBnFast M + bK6FastHp))))
      ((1 + Dst.bDS) + ((1 + CompactEntryCosts.bMA) + ((1 + Dst.bIN) + (1 + pmBaFast M + bK6FastHp)))) := by
    intro tgt
    have hInAm := stSum_amhp (Dst.in_cost (σ := σ)) stSum_inc
    have hMaAm := stSum_amhp (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) (CompactEntryCosts.cc_ma (σ := σ)))
      (stSum_mac guestCtx_code (tabJL_guestR (σ := σ)))
    have hDsAm := stSum_amhp (Dst.ds_cost (σ := σ) (sg := sgB [Hooks.gJn]) (Pre := fun _ _ _ => True)) stSum_ds
    have hk4 : AmortHp σ guestCtx (J3T M msg tgt)
        (.seq (callD (nm "increment_nonce") [lv (nm "target")]) pcmK5)
        ((1 + Dst.bIN) + (1 + pmBnFast M + bK6FastHp))
        ((1 + Dst.bIN) + (1 + pmBaFast M + bK6FastHp)) :=
      (Tight2.amhp_seq (R := J3T M msg tgt)
        (Tight2.amhp_callD hInAm fun s1 _ hP vs1 hvs1 cal1 => by
          obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, -, hb1⟩, -, hl2⟩ := hP
          rw [evs_cons (ev_lv_eq hl2) evs_nil] at hvs1; cases hvs1
          have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite s1 cal1) :=
            (G_locFree hH s1 cal1 (s1.clock - 1)).mpr hG1
          have hpe : ptrsOf (callEntryStateHOLFinite s1 cal1) = some p1 := (ptrsOf_congr rfl).trans hp1
          have hJ := jrNZ_congr rfl hfo1.2.2.2.2.1
          exact ⟨⟨Γ1, p1, hGe, hpe, argsOK_sgB hb1, reqOK_jrs incCaps_g hGe hJ⟩,
            Γ1, p1, hGe, hpe, argsOK_sgB hb1, hJ⟩)
        (j3T_call M msg tgt stSum_inc) (hpcmK5 tgt)).mono (by omega) (by omega)
    have hk3 : AmortHp σ guestCtx (J3T M msg tgt)
        (.seq (callD (nm "mark_account_created") [lv (nm "target")])
          (.seq (callD (nm "increment_nonce") [lv (nm "target")]) pcmK5))
        ((1 + CompactEntryCosts.bMA) + ((1 + Dst.bIN) + (1 + pmBnFast M + bK6FastHp)))
        ((1 + CompactEntryCosts.bMA) + ((1 + Dst.bIN) + (1 + pmBaFast M + bK6FastHp))) :=
      (Tight2.amhp_seq (R := J3T M msg tgt)
        (Tight2.amhp_callD hMaAm fun s1 _ hP vs1 hvs1 cal1 => by
          obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, -, hb1⟩, -, hl2⟩ := hP
          rw [evs_cons (ev_lv_eq hl2) evs_nil] at hvs1; cases hvs1
          exact ⟨trivial, Γ1, p1, (G_locFree hH s1 cal1 (s1.clock - 1)).mpr hG1, (ptrsOf_congr rfl).trans hp1,
            argsOK_sgB hb1, jrNZ_congr rfl hfo1.2.2.2.2.1⟩)
        (j3T_call M msg tgt (stSum_mac guestCtx_code tabJL_guestR)) hk4).mono (by omega) (by omega)
    exact (Tight2.amhp_seq (R := J3T M msg tgt)
      (Tight2.amhp_callD hDsAm fun s1 _ hP vs1 hvs1 cal1 => by
        obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, -, hb1⟩, -, hl2⟩ := hP
        rw [evs_cons (ev_lv_eq hl2) evs_nil] at hvs1; cases hvs1
        have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite s1 cal1) :=
          (G_locFree hH s1 cal1 (s1.clock - 1)).mpr hG1
        have hpe : ptrsOf (callEntryStateHOLFinite s1 cal1) = some p1 := (ptrsOf_congr rfl).trans hp1
        exact ⟨⟨Γ1, p1, hGe, hpe, argsOK_sgB hb1, trivial⟩,
          Γ1, p1, hGe, hpe, argsOK_sgB hb1, jrNZ_congr rfl hfo1.2.2.2.2.1⟩)
      (j3T_call M msg tgt stSum_ds) hk3).mono (by omega) (by omega)
  have hpcmK1 : AmortHp σ guestCtx (FLT M msg) pcmK1
      ((1 + Dst.bDS) + ((1 + CompactEntryCosts.bMA) + ((1 + Dst.bIN) + (1 + pmBnFast M + bK6FastHp))))
      ((1 + Dst.bDS) + ((1 + CompactEntryCosts.bMA) + ((1 + Dst.bIN) + (1 + pmBaFast M + bK6FastHp)))) := by
    refine Tight2.amhp_dec fun s1 _ hP v hv _ => ?_
    obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, htg1⟩, hl1⟩ := hP
    have hv' := ev_lLoad_eq (x := "msg") (k := 32) hl1 hv; subst hv'
    exact (hpcmK2 (fld s1.memory msg 32)).pre fun t _ ht => by
      subst ht
      exact ⟨⟨Γ1, p1, (G_locFree hH s1 _ s1.clock).mpr hG1, (ptrsOf_congr rfl).trans hp1,
        hfo1, htg1, hfo1.1.2 p1 hp1 32 (by simp [msgXOffs])⟩,
        by rw [lk_set_ne _ _ (by decide)]; exact hl1, lk_set_self _ _ _⟩
  have hpcmBody : AmortHp σ guestCtx (FLT M msg) pcmBody (pcmBnFast M) (pcmBaFast M) := by
    unfold pcmBody
    refine (Tight2.amhp_decCall
      (Bkn := (1 + Dst.bDS) + ((1 + CompactEntryCosts.bMA) + ((1 + Dst.bIN) + (1 + pmBnFast M + bK6FastHp))))
      (Bka := (1 + Dst.bDS) + ((1 + CompactEntryCosts.bMA) + ((1 + Dst.bIN) + (1 + pmBaFast M + bK6FastHp))))
      snap_amhp
      (fun s1 _ ⟨⟨Γ1, p1, hG1, hp1, _, _⟩, _⟩ vs1 hvs1 cal1 =>
        ⟨Γ1, p1, (G_locFree hH s1 _ _).mpr hG1, (ptrsOf_congr rfl).trans hp1, evs_zero hvs1⟩)
      snap_spec fun s1 _ hs1 vs1 hvs1 cal1 v1 st1 hR _ => ?_).mono
      (by unfold pcmBnFast; omega) (by unfold pcmBaFast; omega)
    obtain rfl := evs_zero hvs1
    obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, htg1⟩, hl1⟩ := hs1
    have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite s1 cal1) :=
      (G_locFree hH s1 cal1 (s1.clock - 1)).mpr hG1
    have hpe : ptrsOf (callEntryStateHOLFinite s1 cal1) = some p1 := (ptrsOf_congr rfl).trans hp1
    obtain ⟨Γ', p', -, hG', hp', hfo', hrun⟩ := fi_rel (M := M) (msg := msg) hR.1 hGe hpe hfo1
      (argsOK_any (by simp [sgSn]) rfl) (by simp [sgSn]) (by simp [sgSn])
      (fun c hc => absurd hc (by simp))
      (fun a h => absurd h.2 (by rintro ⟨c, hc, -⟩; exact absurd hc (by simp)))
    have htg' := tgtB_step hGe hpe htg1 (keepH_of_runT hrun) (bkeep_of_runT hrun) hp'
    exact hpcmK1.pre fun t _ ht => by
      subst ht
      exact ⟨⟨Γ', p', (G_locFree hH st1 s1.locals st1.clock).mpr hG', (ptrsOf_congr rfl).trans hp',
        hfo', htg'⟩, by rw [lk_set_ne _ _ (by decide)]; exact hl1⟩
  exact hpcmBody s hs ⟨⟨Γ, p, hG, hp, hfo, htg⟩, by rw [hloc]; exact hlk⟩ hg

/-! ## 4. Amortized `process_message_call` (`pmc_amhp_weighted`) -/

/-- Normal amortized bound of `process_message_call` at gas bound `M`. -/
def pmcBnFast (M : Nat) : Nat :=
  (1 + bALLOC) + (1 + bMZFast) + (1 + CompactEntryCosts.bDEP) + 2 + pcmBnFast M

/-- Abnormal-exit amortized bound of `process_message_call` at gas bound `M`. -/
def pmcBaFast (M : Nat) : Nat :=
  (1 + bALLOC) + (1 + bMZFast) + (1 + CompactEntryCosts.bDEP) + 2 + pcmBaFast M

private theorem amhp_callA_local {P : State σ → Prop} {x f : MlS} {args : List (ExpHOL 64)}
    {PreC : List (ValueHOL 64) → State σ → Prop} {Bfn Bfa : Nat}
    (hf : AmortCalleeHp σ guestCtx f PreC Bfn Bfa)
    (hpre : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee, PreC vs (callEntryStateHOLFinite s callee)) :
    AmortHp σ guestCtx P (.call (some (some (.local, x), none)) f args) (1 + Bfn) (1 + Bfa) := by
  intro s hs hP hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call _ f args)]; dsimp only
  split; · intro hg; exact absurd rfl hg.2
  rename_i vs hvs
  split; · intro hg; exact absurd rfl hg.2
  rename_i body callee rs hlk
  have hlkX : lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) := by
    rw [← hs.1]; exact hlk
  split; · intro hg; exact absurd rfl hg.1
  rename_i hclk0
  have hce_clk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
    simp [callEntryStateHOLFinite]; omega
  cases hcall : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
  | mk r1 st =>
    try dsimp only
    cases r1 with
    | none => intro hg; exact absurd rfl hg.2
    | some rv =>
      cases rv with
      | returned v =>
        dsimp only; split; swap; · intro hg; exact absurd rfl hg.2
        split; swap; · intro hg; exact absurd rfl hg.2
        intro _
        have hf1 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs
          ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; simp [Good])).1
          (by rw [hcall]; exact Or.inr ⟨v, rfl⟩)
        rw [hcall] at hf1; dsimp only at hf1
        have hp1 : hpPotPure (setKvarHOLFinite .local x v { st with locals := s.locals }) = hpPotPure st := rfl
        have hp0 : hpPotPure (callEntryStateHOLFinite s callee) = hpPotPure s := rfl
        have hc1 : (setKvarHOLFinite .local x v { st with locals := s.locals }).clock = st.clock := rfl
        rw [hp0] at hf1
        exact ⟨fun _ => by dsimp only; rw [hp1, hc1]; omega, fun hA => absurd (Or.inl rfl) hA⟩
      | exception _ _ | finalFfi _ =>
        intro hg
        have hf2 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs
          ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)).2
          (by rw [hcall]; rintro (h | ⟨_, h⟩) <;> cases h)
        rw [hcall] at hf2; dsimp only at hf2
        have hp0 : hpPotPure (callEntryStateHOLFinite s callee) = hpPotPure s := rfl
        have hce : st.emptyLocalsHOLFinite.clock = st.clock := rfl
        rw [hp0] at hf2
        refine ⟨(fun hN => by rcases hN with h | ⟨_, h⟩ <;> cases h), ?_⟩
        intro _
        change s.clock ≤ st.emptyLocalsHOLFinite.clock + hpPotPure s + (1 + Bfa)
        rw [hce]; omega
      | timeOut => intro hg; exact absurd rfl hg.1
      | error | «break» | «continue» => intro hg; exact absurd rfl hg.2

private theorem fsgu_amhp :
    AmortCalleeHp σ guestCtx (nm "frame_state_gas_used") (fun _ _ => True) 0 0 :=
  Tight2.amhpCallee_of_cost
    (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "frame_state_gas_used") (B := 0) rfl))
    (fun _ _ _ => trivial)
    (FunSpec.mono (Ptx.fsgu_spec (σ := σ)) fun _ s _ t h _ v hv => by
      subst hv
      obtain ⟨-, hgl, -⟩ := h (by simp [Good])
      unfold hpOf; rw [ptrsOf_congr hgl])

/-- **`process_message_call` pure-heap amortized weighted cost** at `M ≤ 30,000,002`! -/
theorem pmc_amhp_weighted {M : Nat} (hM : M ≤ 30000002) :
    AmortCalleeHp σ guestCtx (nm "process_message_call")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p (sg1 []).params vs ∧ PmPreC M vs s Γ)
      (pmcBnFast M) (pmcBaFast M) := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, -, hlk⟩ := lookupCode_one code_pmc hl
  rintro s hs ⟨hloc, ⟨Γ, p, hG, hp, hargs, msg, hvs, hfo, htc⟩, _⟩ hg
  obtain rfl : A = .val (.word msg) := List.head_eq_of_cons_eq hvs
  have hDepAm : AmortCalleeHp σ guestCtx (nm "account_deployable")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p (sgB [Hooks.gJn]).params vs ∧ JrNZ s)
      CompactEntryCosts.bDEP CompactEntryCosts.bDEP :=
    Tight2.amhpCallee_of_cost (Inv.calleeCostP_of_calleeCost CompactEntryCosts.cc_dep) (fun _ _ _ => trivial)
      (FunSpec.mono (sumSpecA_relX AuthorizationBothEntry2.stSum_dep) fun vs s r t h ⟨Γ, p, hG, hp, hargs, hJ⟩ v hv => by
        subst hv
        obtain ⟨Γ', p0, p', core, -⟩ := h (by simp [Good]) (by simp [Abortive]) Γ hG ⟨p, hp, hargs⟩ hJ
        have e0 : p0 = p := Option.some.inj (core.1.symm.trans hp)
        subst e0; rw [hpOf_of hp, hpOf_of core.2.1]; exact core.2.2.1.1)
  have hAllocAm : AmortCalleeHp σ guestCtx (nm "alloc")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ vs.length = 1)
      bALLOC bALLOC :=
    Tight2.amhpCallee_of_cost (Inv.calleeCostP_of_calleeCost cc_alloc) (fun _ _ _ => trivial)
      (FunSpec.mono (sumSpecA_relX AuthorizationBothEntry2.alloc_R) fun vs s r t h ⟨Γ, p, hG, hp, hlen⟩ v hv => by
        subst hv
        obtain ⟨Γ', p0, p', core, -⟩ := h (by simp [Good]) (by simp [Abortive]) Γ hG
          ⟨p, hp, argsOK_any (by simp) (by simp [hlen])⟩ (fun _ hc => absurd hc (by simp))
        have e0 : p0 = p := Option.some.inj (core.1.symm.trans hp)
        subst e0; rw [hpOf_of hp, hpOf_of core.2.1]; exact core.2.2.1.1)
  have hMzAm : AmortCalleeHp σ guestCtx (nm "memzero")
      (fun vs s => ∃ Γ p o, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        vs = [.val (.word o), .val (.word (BitVec.ofNat 64 96))] ∧ BufOK guestC Γ p o.toNat AuthorizationBothEntry2.n96)
      bMZFast bMZFast :=
    Tight2.amhpCallee_of_cost (Inv.calleeCostP_of_calleeCost CopyS.memzero_costT) (fun _ _ _ => trivial)
      (FunSpec.mono (sumSpecA_relX AuthorizationBothEntry2.mz_R) fun vs s r t h ⟨Γ, p, o, hG, hp, hvs, hb⟩ v hv => by
        subst hv; subst hvs
        obtain ⟨Γ', p0, p', core, -⟩ := h (by simp [Good]) (by simp [Abortive]) Γ hG
          ⟨p, hp, AuthorizationBothEntry2.argsOK_mz hb⟩ (fun _ hc => absurd hc (by simp))
        have e0 : p0 = p := Option.some.inj (core.1.symm.trans hp)
        subst e0; rw [hpOf_of hp, hpOf_of core.2.1]; exact core.2.2.1.1)
  have hCreate : AmortHp σ guestCtx (FLT M msg) pmcCreate
      (1 + CompactEntryCosts.bDEP + (1 + pcmBnFast M))
      (1 + CompactEntryCosts.bDEP + (1 + pcmBaFast M)) := by
    unfold pmcCreate
    refine (Tight2.amhp_decCall (Bkn := 1 + pcmBnFast M) (Bka := 1 + pcmBaFast M) hDepAm ?_
      (sumSpecA_relX AuthorizationBothEntry2.stSum_dep) ?_).mono (by omega) (by omega)
    · intro s1 _ ⟨⟨Γ1, p1, hG1, hp1, hfo1, _⟩, hl1⟩ vs1 hvs1 cal1
      obtain ⟨v1, vs', rfl, hv1, h'⟩ := evs_cons_inv hvs1
      rw [evs_nil] at h'; cases h'
      have hve := ev_lLoad_eq (x := "msg") (k := 32) hl1 hv1; subst hve
      exact ⟨Γ1, p1, (G_locFree hH s1 _ _).mpr hG1, (ptrsOf_congr rfl).trans hp1,
        argsOK_sgB (hfo1.1.2 p1 hp1 32 (by simp [msgXOffs])), jrNZ_congr rfl hfo1.2.2.2.2.1⟩
    · intro s1 _ hs1 vs1 hvs1 cal1 v1 st1 hR hsh
      have hFlt := fl_dep M msg hs1 hvs1 hR
      have hStoresDep : AmortHp σ guestCtx (fun _ => True) pmcStoresDep 0 0 := by
        unfold pmcStoresDep
        exact (Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
          Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
          Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
          Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) Tight2.amhp_return).mono
          (by omega) (by omega)
      have hIteDep : AmortHp σ guestCtx (fun t => t = setVarHOLFinite (nm "dep") v1 { st1 with locals := s1.locals })
          (.ite (.cmp .equal (lv (nm "dep")) (cw 0)) pmcStoresDep .skip) 0 0 :=
        (Tight2.amhp_ite (hStoresDep.pre fun _ _ _ => trivial) Tight2.amhp_skip).mono (by decide) (by decide)
      have hPcmCall : AmortHp σ guestCtx (FLT M msg)
          (.call (some (some (.local, nm "frame"), none)) (nm "process_create_message") [lv (nm "msg")])
          (1 + pcmBnFast M) (1 + pcmBaFast M) :=
        amhp_callA_local (pcm_amhp_weighted hM) fun t _ hP vs2 hvs2 cal2 => prePT_of_flt hP cal2 hvs2
      have hSeq : AmortHp σ guestCtx
          (fun t => t = setVarHOLFinite (nm "dep") v1 { st1 with locals := s1.locals })
          (.seq (.ite (.cmp .equal (lv (nm "dep")) (cw 0)) pmcStoresDep .skip)
            (.call (some (some (.local, nm "frame"), none)) (nm "process_create_message") [lv (nm "msg")]))
          (1 + pcmBnFast M) (1 + pcmBaFast M) :=
        (Tight2.amhp_seq (R := FLT M msg) hIteDep
          (hoare_ite (fun t _ _ _ hr => absurd hr (AuthorizationBothEntry2.storesDep_nn t))
            (hoare_skip fun t _ ht _ => by rw [ht.1]; exact hFlt))
          hPcmCall).mono (by omega) (by omega)
      exact hSeq
  have hPm : AmortHp σ guestCtx (FLC M msg)
      (.call (some (some (.local, nm "frame"), none)) (nm "process_message") [lv (nm "msg")])
      (1 + pmBnFast M) (1 + pmBaFast M) :=
    amhp_callA_local (pm_amhp_weighted hM) fun s1 _ hP vs1 hvs1 cal1 => preP_of_flc hP cal1 hvs1
  have hCall : AmortHp σ guestCtx (FLC M msg) pmcCall
      (1 + CompactEntryCosts.bDEP + (1 + pcmBnFast M))
      (1 + CompactEntryCosts.bDEP + (1 + pcmBaFast M)) := by
    unfold pmcCall
    refine (Tight2.amhp_ite (hCreate.pre fun s1 _ h => ?_) (hPm.pre fun _ _ h => h.1)).mono
      (by unfold pcmBnFast; omega) (by unfold pcmBaFast; omega)
    obtain ⟨⟨⟨Γ1, p1, hG1, hp1, hfo1, htc1⟩, hl1⟩, hcond⟩ := h
    exact ⟨⟨Γ1, p1, hG1, hp1, hfo1, htc1 (Ptx.cond24 hl1 hcond)⟩, hl1⟩
  have hTail : AmortHp σ guestCtx (fun _ => True) pmcTail 1 1 := by
    unfold pmcTail
    refine (Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
      Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
      Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
      Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
      Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
      Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
      Tight2.amhp_decCall fsgu_amhp (fun _ _ _ _ _ _ => trivial) (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ =>
        Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
        Tight2.amhp_seq (R := fun _ => True)
          (Tight2.amhp_ite
            (Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
              Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
              Tight2.amhp_dec fun _ _ _ _ _ _ =>
                Tight2.amhp_seq (R := fun _ => True)
                  (Tight2.amhp_ite amhp_assign_local Tight2.amhp_skip)
                  (fun _ _ _ _ _ => trivial) amhp_store)
            Tight2.amhp_skip)
          (fun _ _ _ _ _ => trivial) <|
        Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
        Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) Tight2.amhp_return).mono
      (by omega) (by omega)
  have hFrame : AmortHp σ guestCtx (FLC M msg)
      (.dec (nm "frame") .one (cw 0) (.seq pmcCall pmcTail))
      (1 + CompactEntryCosts.bDEP + (1 + pcmBnFast M) + 1)
      (1 + CompactEntryCosts.bDEP + (1 + pcmBaFast M) + 1) := by
    refine Tight2.amhp_dec fun s1 _ hP _ _ _ => ?_
    refine (Tight2.amhp_seq (R := fun _ => True) hCall (fun _ _ _ _ _ => trivial) hTail).mono
      (by omega) (by unfold pcmBnFast pcmBaFast pmBnFast pmBaFast M6.FinFastM6.bRFHpM6FastN M6.FinFastM6.bRFHpM6FastA; omega) |>.pre fun t _ ht => by
      subst ht
      obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, htc1⟩, hl1⟩ := hP
      exact ⟨⟨Γ1, p1, (G_locFree hH s1 _ s1.clock).mpr hG1, (ptrsOf_congr rfl).trans hp1,
        hfo1, htc1⟩, by rw [lk_set_ne _ _ (by decide)]; exact hl1⟩
  have hMz : AmortHp σ guestCtx (fun t => ∃ o, JOC M msg o t)
      (.seq (callD (nm "memzero") [lv (nm "out"), cw 96]) (.dec (nm "frame") .one (cw 0) (.seq pmcCall pmcTail)))
      ((1 + bMZFast) + (1 + CompactEntryCosts.bDEP + (1 + pcmBnFast M) + 1))
      ((1 + bMZFast) + (1 + CompactEntryCosts.bDEP + (1 + pcmBaFast M) + 1)) :=
    (Tight2.amhp_seq (R := FLC M msg)
      (B2n := 1 + CompactEntryCosts.bDEP + (1 + pcmBnFast M) + 1)
      (B2a := 1 + CompactEntryCosts.bDEP + (1 + pcmBaFast M) + 1)
      (Tight2.amhp_callD hMzAm fun s1 _ ⟨o, ⟨⟨Γ1, p1, hG1, hp1, _, _, hb1⟩, _, hl2⟩⟩ vs1 hvs1 cal1 => by
        rw [evs_cons (ev_lv_eq hl2) (evs_cons (ev_cw s1 96) evs_nil)] at hvs1; cases hvs1
        exact ⟨Γ1, p1, o, (G_locFree hH s1 _ _).mpr hG1, (ptrsOf_congr rfl).trans hp1, rfl, hb1⟩)
      (hoare_mz M msg) hFrame).mono (by omega) (by omega)
  have hBody : AmortHp σ guestCtx (FLC M msg) pmcBody (pmcBnFast M) (pmcBaFast M) := by
    unfold pmcBody
    have hAlloc : AmortHp σ guestCtx (FLC M msg)
        (.decCall (nm "out") .one (nm "alloc") [cw 96]
          (.seq (callD (nm "memzero") [lv (nm "out"), cw 96]) (.dec (nm "frame") .one (cw 0) (.seq pmcCall pmcTail))))
        (pmcBnFast M) (pmcBaFast M) :=
      (Tight2.amhp_decCall
        (Bkn := (1 + bMZFast) + (1 + CompactEntryCosts.bDEP + (1 + pcmBnFast M) + 1))
        (Bka := (1 + bMZFast) + (1 + CompactEntryCosts.bDEP + (1 + pcmBaFast M) + 1))
        hAllocAm
        (fun s1 _ ⟨⟨Γ1, p1, hG1, hp1, _, _⟩, _⟩ vs1 hvs1 cal1 =>
          ⟨Γ1, p1, (G_locFree hH s1 _ _).mpr hG1, (ptrsOf_congr rfl).trans hp1, evs_one hvs1⟩)
        (sumSpecA_relX AuthorizationBothEntry2.alloc_R)
        (fun s1 _ hs1 vs1 hvs1 cal1 v1 st1 hR hsh =>
          hMz.pre fun t _ ht => by subst ht; exact AuthorizationBothEntry2.jo_alloc M msg hs1 hvs1 hR hsh)).mono
        (by unfold pmcBnFast; omega) (by unfold pmcBaFast; omega)
    exact (Tight2.amhp_seq (R := FLC M msg) Tight2.amhp_skip (hoare_skip fun _ _ h _ => h) hAlloc).mono
      (by omega) (by omega)
  exact hBody s hs ⟨⟨Γ, p, hG, hp, hfo, htc⟩, by rw [hloc]; exact hlk⟩ hg

/-! ## 5. Authorization-capped (`te[152] ≤ 2144`) `process_message` / `process_create_message` / `process_message_call` -/

/-- Fixed prefix bound of `process_message` under `te[152] ≤ 2144` (`~0.00205 × 10^18`, down `978×`!). -/
def pmPrefixFast2144 : Nat := bFOFast + M6.AuthDepth2144.authorizationDepthPrice2144 + bFS + bHFast + 6

def pmBnFast2144 (M : Nat) : Nat := pmPrefixFast2144 + M6.FinFastM6.bRFHpM6FastN M

def pmBaFast2144 (M : Nat) : Nat := pmPrefixFast2144 + M6.FinFastM6.bRFHpM6FastA M

def pcmBnFast2144 (M : Nat) : Nat :=
  1 + (1 + Dst.bDS) + (1 + CompactEntryCosts.bMA) + (1 + Dst.bIN) + 1 + bK6FastHp + pmBnFast2144 M

def pcmBaFast2144 (M : Nat) : Nat :=
  1 + (1 + Dst.bDS) + (1 + CompactEntryCosts.bMA) + (1 + Dst.bIN) + 1 + bK6FastHp + pmBaFast2144 M

def pmcBnFast2144 (M : Nat) : Nat :=
  (1 + bALLOC) + (1 + bMZFast) + (1 + CompactEntryCosts.bDEP) + 2 + pcmBnFast2144 M

def pmcBaFast2144 (M : Nat) : Nat :=
  (1 + bALLOC) + (1 + bMZFast) + (1 + CompactEntryCosts.bDEP) + 2 + pcmBaFast2144 M

private def EvAuth2144 (s : State σ) : Prop :=
  ∀ e, gword s nmEv = some e →
    (fld s.memory (fld s.memory (fld s.memory e 112) 8) 152).toNat ≤ 2144

private theorem d0_block_amhp_2144 (M : Nat) :
    AmortHp σ guestCtx (fun s => PI M s ∧ EvAuth2144 s) d0Block
      (1 + 0 + (1 + M6.AuthDepth2144.authorizationDepthPrice2144 + bHFast))
      (1 + 0 + (1 + M6.AuthDepth2144.authorizationDepthPrice2144 + bHFast)) := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold d0Block
  refine (Tight2.amhp_decCall
    (Bkn := 1 + M6.AuthDepth2144.authorizationDepthPrice2144 + bHFast)
    (Bka := 1 + M6.AuthDepth2144.authorizationDepthPrice2144 + bHFast) snap_amhp
    (fun s _ ⟨⟨Γ, p, hG, hp, _⟩, _⟩ vs hvs cal =>
      ⟨Γ, p, (G_locFree hH s _ _).mpr hG, (ptrsOf_congr rfl).trans hp, evs_zero hvs⟩)
    (FunSpec.and snap_spec (Frames.snapshot_spec guestCtx_code)) fun s _ ⟨hP, hEv⟩ vs hvs cal v st ⟨hR, hSn⟩ _ => ?_).mono (by omega) (by omega)
  obtain rfl := evs_zero hvs
  obtain ⟨-, -, hmem, hgl⟩ := hSn (by simp [Good])
  have hP1 : PI M (setVarHOLFinite (nm "prep_snapshot") v { st with locals := s.locals }) :=
    pi_set (pi_loc (pi_snap hP hR) s.locals st.clock) _ _
  have hEv1 : EvAuth2144 (setVarHOLFinite (nm "prep_snapshot") v { st with locals := s.locals }) := by
    intro e he
    have he' : gword s nmEv = some e := by
      change gword st nmEv = some e at he
      unfold gword at he ⊢
      rw [hgl] at he; exact he
    have h1 := hEv e he'
    change (fld st.memory (fld st.memory (fld st.memory e 112) 8) 152).toNat ≤ 2144
    unfold fld MemSafe.rd at h1 ⊢
    rw [hmem]; exact h1
  refine Tight2.amhp_dec fun s1 _ hs1 _ _ _ => ?_
  subst hs1
  refine Tight2.amhp_dec fun s2 _ hs2 _ _ _ => ?_
  subst hs2
  refine amhp_call_catchEvm (Bhn := bHFast) (Bha := bHFast) (M6.AuthDepth2144.authorizationDepth_cost_2144 M)
    (fun t _ ht _ _ cal => by
      subst ht
      refine ⟨pi_entry (pi_set (pi_set hP1 _ _) _ _) cal, ?_⟩
      intro e he; exact hEv1 e he)
    (D0.d0SpecH_final M) ?_ ?_
  · intro t _ ht vs1 hvs1 cal v1 st1 hR1
    subst ht
    obtain ⟨Γ, p, hG, hp, hpre⟩ := pi_entry (pi_set (pi_set hP1 _ _) _ _) cal
    obtain ⟨Γ', hG', -, hk1, -⟩ := hR1 (by simp [Good]) (not_abortive_ret v1) Γ hG ⟨evs_zero hvs1, hpre⟩
    exact hpOf_le_of_keepH' hG hG' (hk1 v1 rfl)
  · intro t _ ht vs1 hvs1 cal v1 st1 hR1
    subst ht
    obtain ⟨Γ, p, hG, hp, hpre⟩ := pi_entry (pi_set (pi_set hP1 _ _) _ _) cal
    obtain ⟨Γ', hG', ⟨-, -, hJ'⟩, -, hk2, -⟩ := hR1 (by simp [Good]) (not_abortive_evm v1) Γ hG ⟨evs_zero hvs1, hpre⟩
    obtain ⟨p', hp', -⟩ := id hG'
    refine ⟨hpOf_le_of_keepH' hG hG' (hk2 v1 rfl), d0Handler_amhp.pre fun u _ hu => ?_⟩
    subst hu
    exact ⟨Γ', p', (G_locFree hH st1 _ _).mpr hG', (ptrsOf_congr rfl).trans hp', jrNZ_congr rfl (hJ' v1 rfl)⟩

theorem pm_amhp_weighted_2144 {M : Nat} (hM : M ≤ 30000002) :
    AmortCalleeHp σ guestCtx (nm "process_message")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p (sg1 []).params vs ∧
        ∃ msg, vs = [.val (.word msg)] ∧ FoPre M msg Γ s ∧ M6.FrameOpenHeapKeep.AuthPre2144 msg s)
      (pmBnFast2144 M) (pmBaFast2144 M) := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have hF := fhypsB_of_stage (σ := σ)
  have hk3 : AmortHp σ guestCtx (AuthorizationBothEntry.P2 M) pmK3
      (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastN M + 0))) (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastA M + 0))) := by
    have rfC : AmortHp σ guestCtx (PI M) (callD (nm "run_frames") []) (1 + M6.FinFastM6.bRFHpM6FastN M) (1 + M6.FinFastM6.bRFHpM6FastA M) :=
      Tight2.amhp_callD (M6.FinFastM6.run_frames_amhp_m6_fast hM) fun s _ hP vs hvs cal => by
        obtain rfl := evs_zero hvs
        obtain ⟨Γ, p, hG, hp, hpre⟩ := pi_entry hP cal
        exact ⟨Γ, p, hG, hp, argsOK_any (by simp [sg0]) rfl, hpre⟩
    have tailC : AmortHp σ guestCtx (PI M)
        (.seq (callD (nm "run_frames") []) (.return (lv (nm "child"))))
        (1 + M6.FinFastM6.bRFHpM6FastN M + 0) (1 + M6.FinFastM6.bRFHpM6FastA M + 0) :=
      (Tight2.amhp_seq (R := fun _ => True) rfC (fun _ _ _ _ _ => trivial) Tight2.amhp_return).mono
        (by omega) (by unfold M6.FinFastM6.bRFHpM6FastN M6.FinFastM6.bRFHpM6FastA; omega)
    have fsC : AmortHp σ guestCtx (PI M) (callD (nm "frame_start") []) (1 + bFS) (1 + bFS) :=
      Tight2.amhp_callD (fs_amhp M hM) fun s _ hP vs hvs cal => ⟨evs_zero hvs, pi_entry hP cal⟩
    have fsH : Hoare σ guestCtx (PI M) (callD (nm "frame_start") []) (PIQ M) :=
      hoare_PI_callD (fs_spec (FHypsB.preHyps hF) M) (fun u callee v st hP h => pi_fs hP h)
    have hRfLe : M6.FinFastM6.bRFHpM6FastN M ≤ M6.FinFastM6.bRFHpM6FastA M := by
      unfold M6.FinFastM6.bRFHpM6FastN M6.FinFastM6.bRFHpM6FastA; omega
    have K3b : AmortHp σ guestCtx (PI M)
        (.seq (callD (nm "frame_start") []) (.seq (callD (nm "run_frames") []) (.return (lv (nm "child")))))
        (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastN M + 0)) (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastA M + 0)) :=
      (Tight2.amhp_seq (R := PI M) fsC fsH tailC).mono (by omega) (by omega)
    have storeH : Hoare σ guestCtx (AuthorizationBothEntry.P2 M)
        (.store (.op .add [gv (nm "cur_cont"), cw 24]) (lv (nm "snapshot"))) (PIQ M) := by
      refine hoare_of_hoareG (hoareG_stG (g := "cur_cont") (k := 24) ?_)
      intro s _ ⟨hP, w, hw⟩ G v hG hv; rw [ev_lv, hw] at hv; cases hv
      exact ⟨w, rfl, fun _ _ => pi_ck3 hP hG rfl rfl rfl rfl⟩
    exact (Tight2.amhp_seq (R := PI M) amhp_store storeH K3b).mono (by omega) (by omega)
  have hk2 : AmortHp σ guestCtx (PI M) pmK2
      (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastN M + 0))))
      (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastA M + 0)))) := by
    unfold pmK2
    have hSnap : AmortHp σ guestCtx (PI M)
        (.decCall (nm "snapshot") .one (nm "state_snapshot") [] pmK3)
        (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastN M + 0))))
        (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastA M + 0)))) := by
      refine (Tight2.amhp_decCall (Bkn := 0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastN M + 0)))
        (Bka := 0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastA M + 0))) snap_amhp
        (fun s _ ⟨Γ, p, hG, hp, _⟩ vs hvs cal =>
          ⟨Γ, p, (G_locFree hH s _ _).mpr hG, (ptrsOf_congr rfl).trans hp, evs_zero hvs⟩)
        snap_spec fun s _ hP vs hvs cal v st hR hsh => ?_).mono (by omega) (by omega)
      obtain rfl := evs_zero hvs
      obtain ⟨w, rfl⟩ := val_of_shapeEq_one' hsh
      exact hk3.pre fun t _ ht => by
        rw [ht]; exact ⟨pi_set (pi_loc (pi_snap hP hR) s.locals st.clock) _ _, w, lk_set_self _ _ _⟩
    exact (Tight2.amhp_seq (R := PI M) Tight2.amhp_skip (hoare_skip fun _ _ h _ => h) hSnap).mono (by omega) (by omega)
  have hk1 : AmortHp σ guestCtx (fun s => PI M s ∧ EvAuth2144 s) pmK1
      ((1 + 0 + (1 + M6.AuthDepth2144.authorizationDepthPrice2144 + bHFast)) +
        (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastN M + 0)))))
      ((1 + 0 + (1 + M6.AuthDepth2144.authorizationDepthPrice2144 + bHFast)) +
        (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastA M + 0))))) := by
    unfold pmK1
    have dC := d0_block_amhp_2144 (σ := σ) M
    have dH := (AuthorizationBothEntry.d0_block (σ := σ) M D0.d0Spec_final).2
    have iteC : AmortHp σ guestCtx (fun s => PI M s ∧ EvAuth2144 s)
        (.ite (.cmp .equal (ldW (nm "msg") 128) (cw 0)) d0Block .skip)
        (1 + 0 + (1 + M6.AuthDepth2144.authorizationDepthPrice2144 + bHFast))
        (1 + 0 + (1 + M6.AuthDepth2144.authorizationDepthPrice2144 + bHFast)) :=
      (Tight2.amhp_ite (dC.pre fun _ _ h => h.1) Tight2.amhp_skip).mono (by omega) (by omega)
    have iteH : Hoare σ guestCtx (fun s => PI M s ∧ EvAuth2144 s)
        (.ite (.cmp .equal (ldW (nm "msg") 128) (cw 0)) d0Block .skip) (PIQ M) :=
      hoare_ite (hoare_pre dH fun _ _ h => h.1.1) (hoare_skip fun _ _ h _ => h.1.1)
    have hSeq2 : AmortHp σ guestCtx (fun s => PI M s ∧ EvAuth2144 s)
        (.seq (.ite (.cmp .equal (ldW (nm "msg") 128) (cw 0)) d0Block .skip) pmK2)
        ((1 + 0 + (1 + M6.AuthDepth2144.authorizationDepthPrice2144 + bHFast)) +
          (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastN M + 0)))))
        ((1 + 0 + (1 + M6.AuthDepth2144.authorizationDepthPrice2144 + bHFast)) +
          (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastA M + 0))))) :=
      (Tight2.amhp_seq (R := PI M) iteC iteH hk2).mono (by omega) (by omega)
    exact (Tight2.amhp_seq (R := fun s => PI M s ∧ EvAuth2144 s) Tight2.amhp_skip
      (hoare_skip fun _ _ h _ => h) hSeq2).mono (by omega) (by omega)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, -, hlk⟩ := lookupCode_one code_pm hl
  rintro s hs ⟨hloc, ⟨Γ, p, hG, hp, hargs, msg, hvs, hfo, hAuth⟩, _⟩ hg
  obtain rfl : A = .val (.word msg) := List.head_eq_of_cons_eq hvs
  let P0A (u : State σ) : Prop := P0 M msg u ∧ M6.FrameOpenHeapKeep.AuthPre2144 msg u
  have hbody : AmortHp σ guestCtx P0A pmBody (pmBnFast2144 M) (pmBaFast2144 M) := by
    unfold pmBody
    have hfoC : AmortHp σ guestCtx P0A
        (.decCall (nm "child") .one (nm "frame_open") [lv (nm "msg"), cw 0] pmK1)
        (1 + bFOFast + ((1 + 0 + (1 + M6.AuthDepth2144.authorizationDepthPrice2144 + bHFast)) +
          (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastN M + 0))))))
        (1 + bFOFast + ((1 + 0 + (1 + M6.AuthDepth2144.authorizationDepthPrice2144 + bHFast)) +
          (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastA M + 0)))))) := by
      refine (Tight2.amhp_decCall
        (Bkn := (1 + 0 + (1 + M6.AuthDepth2144.authorizationDepthPrice2144 + bHFast)) +
          (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastN M + 0)))))
        (Bka := (1 + 0 + (1 + M6.AuthDepth2144.authorizationDepthPrice2144 + bHFast)) +
          (1 + 0 + (0 + (1 + bFS + (1 + M6.FinFastM6.bRFHpM6FastA M + 0)))))
        (fo_amhp M msg) ?_ (FunSpec.and (fo_spec (σ := σ)) M6.FrameOpenHeapKeep.frame_open_allocKeep) ?_).mono
        (by omega) (by omega)
      · intro s1 _ ⟨⟨Γ1, p1, hG1, hp1, hf1, hl1⟩, _⟩ vs1 hvs1 cal1
        have hev : evs s1 [lv (nm "msg"), cw 0] = some [.val (.word msg), .val (.word 0)] :=
          evs_cons (by rw [ev_lv]; exact hl1) (evs_cons (ev_cw s1 0) evs_nil)
        rw [hev] at hvs1; cases hvs1
        exact ⟨rfl, Γ1, p1, (G_locFree hH s1 _ _).mpr hG1, (ptrsOf_congr rfl).trans hp1, hf1⟩
      · intro s1 _ ⟨hP1, hA1⟩ vs1 hvs1 cal1 v1 st1 ⟨hR', hAK⟩ _
        obtain ⟨Γ1, p1, hG1, hp1, hf1, hl1⟩ := hP1
        have hev : evs s1 [lv (nm "msg"), cw 0] = some [.val (.word msg), .val (.word 0)] :=
          evs_cons (by rw [ev_lv]; exact hl1) (evs_cons (ev_cw s1 0) evs_nil)
        rw [hev] at hvs1; cases hvs1
        have hEvSt : EvAuth2144 st1 :=
          M6.FrameOpenHeapKeep.ev_te152_after_frame_open ⟨Γ1, p1, hG1, hp1, hf1, hl1⟩ hA1 hR'
            (fun msg' kind p0 ee cc hvs' hp0 hord hee hcc ha120 h120 =>
              hAK (by simp [Good]) (not_abortive_ret v1) msg' kind p0 ee cc hvs' hp0 hord hee hcc ha120 h120)
        exact AmortHp.pre hk1 fun t _ ht => by
          rw [ht]
          exact ⟨pi_set (pi_loc (pi_fo ⟨Γ1, p1, hG1, hp1, hf1, hl1⟩ hR') s1.locals st1.clock) _ _, fun e he => hEvSt e he⟩
    have hd2 := Tight2.amhp_dec (P := P0A) (x := nm "parent_cont") (sh := .one) (e := gv (nm "cur_cont"))
      fun s1 _ ⟨hP1, hA1⟩ v _ _ => hfoC.pre fun t _ ht => by
        subst ht; exact ⟨p0_set hP1 (by decide) v, M6.FrameOpenHeapKeep.authPre2144_loc hA1 _ _⟩
    have hd1 := Tight2.amhp_dec (P := P0A) (x := nm "parent") (sh := .one) (e := gv (nm "ev"))
      fun s1 _ ⟨hP1, hA1⟩ v _ _ => hd2.pre fun t _ ht => by
        subst ht; exact ⟨p0_set hP1 (by decide) v, M6.FrameOpenHeapKeep.authPre2144_loc hA1 _ _⟩
    have guardC : AmortHp σ guestCtx P0A
        (.ite (.cmp .lower (cw 1024) (ldW (nm "msg") 128)) (.raise (nm "EvmErr") (cw 7)) .skip) 0 0 :=
      (Tight2.amhp_ite amhp_raise Tight2.amhp_skip).mono (by decide) (by decide)
    have guardH : Hoare σ guestCtx P0A
        (.ite (.cmp .lower (cw 1024) (ldW (nm "msg") 128)) (.raise (nm "EvmErr") (cw 7)) .skip)
        (fun r t => r = none → P0A t) :=
      hoare_ite hoare_raise (hoare_skip fun _ _ h _ => h.1)
    have hseq := Tight2.amhp_seq (R := P0A) guardC guardH
      (Tight2.amhp_seq (R := P0A) Tight2.amhp_skip (hoare_skip fun _ _ h _ => h) hd1)
    exact hseq.mono (by unfold pmBnFast2144 pmPrefixFast2144; omega) (by unfold pmBaFast2144 pmPrefixFast2144; omega)
  exact hbody s hs ⟨⟨Γ, p, hG, hp, hfo, by rw [hloc]; exact hlk⟩, hAuth⟩ hg

private theorem hoare_and_none {P Q1 Q2 : State σ → Prop} {c : ProgHOL 64}
    (h1 : Hoare σ guestCtx P c (fun r t => r = none → Q1 t))
    (h2 : Hoare σ guestCtx P c (fun r t => r = none → Q2 t)) :
    Hoare σ guestCtx P c (fun r t => r = none → Q1 t ∧ Q2 t) :=
  fun s hs hP htr hr => ⟨h1 s hs hP htr hr, h2 s hs hP htr hr⟩

private theorem stSum_keeps_msg32 {msg : BitVec 64} {s t : State σ} {v : ValueHOL 64}
    (h : M6.FrameOpenHeapKeep.AuthPre2144 msg s) (hJ : JrNZ s)
    (hR : SumRelX guestC (Hooks.guestHooksR (σ := σ)) (sgB [Hooks.gJn]) (fun _ s _ => JrNZ s)
      (fun _ _ Γ a => ProtCell guestC Γ a ∧ StCell guestSt Γ a)
      (fun _ s _ _ t _ => FpQ s t) [.val (.word (fld s.memory msg 32))] s (.returned v) t) :
    fld t.memory msg 32 = fld s.memory msg 32 := by
  obtain ⟨-, Γv, p, hG, hp, ⟨om, hom, homb, homt, homs⟩, -, hbuf⟩ := h
  obtain ⟨p0, hp0, hord, hL, -⟩ := id hG
  have hp_eq : p0 = p := Option.some.inj (hp0.symm.trans hp)
  subst hp_eq
  have hargs : ArgsOK guestC Γv p0 (sgB [Hooks.gJn]).params [.val (.word (fld s.memory msg 32))] :=
    Entry2.argsOK_sgB hbuf
  obtain ⟨Γv', p1, p', core, -⟩ := hR (by simp [Good]) (by simp [Abortive]) Γv hG ⟨p0, hp, hargs⟩ hJ
  have hs4 : om.HasSlot 4 := by unfold Obj.HasSlot; omega
  have hpc4 : ProtCell guestC Γv (om.cell 4) := ⟨om, hom, 4, hs4, by rw [homt]; exact Hooks.acc_prot 4, rfl⟩
  have hnoSt : ¬ StCell guestSt Γv (om.cell 4) := by
    rintro ⟨o, ho, host, j, hj, hce⟩
    obtain ⟨rfl, -⟩ := cell_inj hord hL hom ho hs4 hj hce
    rw [homt] at host; exact absurd host (by decide)
  have hmem := sumCore_prot core hG (fun a ha => argCells_not_prot hord hL hargs ha) _ hpc4 hnoSt
  unfold fld MemSafe.rd
  have hc4 : om.cell 4 = msg + BitVec.ofNat 64 32 := by unfold Obj.cell; rw [homb]
  rw [← hc4, hmem]

private theorem j3T_auth_call (M : Nat) (msg tgt : BitVec 64) {f : MlS}
    (hs : StSum σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) guestSt f (sgB [Hooks.gJn])) :
    Hoare σ guestCtx (fun t => J3T M msg tgt t ∧ M6.FrameOpenHeapKeep.AuthPre2144 msg t ∧
        tgt = fld t.memory msg 32)
      (callD f [lv (nm "target")])
      (fun r t => r = none → J3T M msg tgt t ∧ M6.FrameOpenHeapKeep.AuthPre2144 msg t ∧
        tgt = fld t.memory msg 32) := by
  refine hoare_and_none (hoare_pre (j3T_call M msg tgt hs) fun _ _ h => h.1) ?_
  refine hoare_callD (sumSpecA_relX hs) fun s _ ⟨hJ3, hAuth, htgt⟩ vs hvs cal v st hR _ _ => ?_
  obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, -, -⟩, -, hl2⟩ := hJ3
  rw [evs_cons (ev_lv_eq hl2) evs_nil] at hvs; cases hvs
  have hAe := M6.FrameOpenHeapKeep.authPre2144_loc hAuth cal (s.clock - 1)
  have hJe : JrNZ (callEntryStateHOLFinite s cal) := jrNZ_congr rfl hfo1.2.2.2.2.1
  have hR' : SumRelX guestC (Hooks.guestHooksR (σ := σ)) (sgB [Hooks.gJn]) (fun _ s _ => JrNZ s)
      (fun _ _ Γ a => ProtCell guestC Γ a ∧ StCell guestSt Γ a) (fun _ s _ _ t _ => FpQ s t)
      [.val (.word (fld (callEntryStateHOLFinite s cal).memory msg 32))]
      (callEntryStateHOLFinite s cal) (.returned v) st := by
    simpa [callEntryStateHOLFinite, htgt] using hR
  have hAst := M6.FrameOpenHeapKeep.authPre2144_stSum hAe hJe hR'
  have hm32 := stSum_keeps_msg32 hAe hJe hR'
  exact ⟨M6.FrameOpenHeapKeep.authPre2144_loc hAst s.locals st.clock, htgt.trans hm32.symm⟩

theorem pcm_amhp_weighted_2144 {M : Nat} (hM : M ≤ 30000002) :
    AmortCalleeHp σ guestCtx (nm "process_create_message")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p (sg1 []).params vs ∧ PmPreT M vs s Γ ∧
        ∀ msg, vs = [.val (.word msg)] → M6.FrameOpenHeapKeep.AuthPre2144 msg s)
      (pcmBnFast2144 M) (pcmBaFast2144 M) := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, -, hlk⟩ := lookupCode_one code_pcm hl
  rintro s hs ⟨hloc, ⟨Γ, p, hG, hp, hargs, ⟨msg, hvs, hfo, htg⟩, hAuthAll⟩, _⟩ hg
  obtain rfl : A = .val (.word msg) := List.head_eq_of_cons_eq hvs
  have hAuth := hAuthAll msg rfl
  let J3A (tgt : BitVec 64) (u : State σ) : Prop :=
    J3T M msg tgt u ∧ M6.FrameOpenHeapKeep.AuthPre2144 msg u ∧ tgt = fld u.memory msg 32
  have hpcmK5 : ∀ tgt, AmortHp σ guestCtx (J3A tgt) pcmK5
      (1 + pmBnFast2144 M + bK6FastHp) (1 + pmBaFast2144 M + bK6FastHp) := by
    intro tgt
    have hPmLe : pmBnFast2144 M ≤ pmBaFast2144 M := by
      unfold pmBnFast2144 pmBaFast2144 M6.FinFastM6.bRFHpM6FastN M6.FinFastM6.bRFHpM6FastA; omega
    refine (Tight2.amhp_decCall (Bkn := bK6FastHp) (Bka := bK6FastHp) (pm_amhp_weighted_2144 hM) ?_
      (Entry2.pm_post_closed (M := M) (by omega)) ?_).mono (by omega) (by omega)
    · intro s1 _ ⟨hP, hA1, _⟩ vs1 hvs1 cal1
      obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, -, -⟩, hl1, -⟩ := hP
      rw [evs_cons (ev_lv_eq hl1) evs_nil] at hvs1; cases hvs1
      exact ⟨Γ1, p1, (G_locFree hH s1 _ _).mpr hG1, (ptrsOf_congr rfl).trans hp1,
        argsOK_any (by simp [sg1]) rfl, msg, rfl, hfo1, M6.FrameOpenHeapKeep.authPre2144_loc hA1 _ _⟩
    · intro s1 _ ⟨hP, _, _⟩ vs1 hvs1 cal1 v1 st1 hR _
      obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, htg1, -⟩, hl1, -⟩ := hP
      rw [evs_cons (ev_lv_eq hl1) evs_nil] at hvs1; cases hvs1
      have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite s1 cal1) :=
        (G_locFree hH s1 _ _).mpr hG1
      have hpe : ptrsOf (callEntryStateHOLFinite s1 cal1) = some p1 := (ptrsOf_congr rfl).trans hp1
      obtain ⟨child, rfl, -, ⟨Γ', hG', hob, hk, hb', -, -⟩, -, -, hJ⟩ :=
        hR Γ1 hGe ⟨msg, rfl, hfo1⟩ v1 rfl
      obtain ⟨p', hp', -⟩ := id hG'
      have htg' := tgtB_step hGe hpe htg1 hk hb' hp'
      exact AmortHp.pre (pcmK6_amhp msg child) fun t _ ht => by
        rw [ht]
        exact ⟨⟨Γ', p', (G_locFree hH st1 _ _).mpr hG', (ptrsOf_congr rfl).trans hp',
          hob, jrNZ_congr rfl hJ, htg'⟩, (lk_set_ne _ _ (by decide)).trans hl1, lk_set_self _ _ _⟩
  have hpcmK2 : ∀ tgt, AmortHp σ guestCtx (J3A tgt) pcmK2
      ((1 + Dst.bDS) + ((1 + CompactEntryCosts.bMA) + ((1 + Dst.bIN) + (1 + pmBnFast2144 M + bK6FastHp))))
      ((1 + Dst.bDS) + ((1 + CompactEntryCosts.bMA) + ((1 + Dst.bIN) + (1 + pmBaFast2144 M + bK6FastHp)))) := by
    intro tgt
    have hInAm := stSum_amhp (Dst.in_cost (σ := σ)) stSum_inc
    have hMaAm := stSum_amhp (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) (CompactEntryCosts.cc_ma (σ := σ)))
      (stSum_mac guestCtx_code (tabJL_guestR (σ := σ)))
    have hDsAm := stSum_amhp (Dst.ds_cost (σ := σ) (sg := sgB [Hooks.gJn]) (Pre := fun _ _ _ => True)) stSum_ds
    have hk4 : AmortHp σ guestCtx (J3A tgt)
        (.seq (callD (nm "increment_nonce") [lv (nm "target")]) pcmK5)
        ((1 + Dst.bIN) + (1 + pmBnFast2144 M + bK6FastHp))
        ((1 + Dst.bIN) + (1 + pmBaFast2144 M + bK6FastHp)) :=
      (Tight2.amhp_seq (R := J3A tgt)
        (Tight2.amhp_callD hInAm fun s1 _ ⟨hP, _, _⟩ vs1 hvs1 cal1 => by
          obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, -, hb1⟩, -, hl2⟩ := hP
          rw [evs_cons (ev_lv_eq hl2) evs_nil] at hvs1; cases hvs1
          have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite s1 cal1) :=
            (G_locFree hH s1 cal1 (s1.clock - 1)).mpr hG1
          have hpe : ptrsOf (callEntryStateHOLFinite s1 cal1) = some p1 := (ptrsOf_congr rfl).trans hp1
          have hJ := jrNZ_congr rfl hfo1.2.2.2.2.1
          exact ⟨⟨Γ1, p1, hGe, hpe, argsOK_sgB hb1, reqOK_jrs incCaps_g hGe hJ⟩,
            Γ1, p1, hGe, hpe, argsOK_sgB hb1, hJ⟩)
        (j3T_auth_call M msg tgt stSum_inc) (hpcmK5 tgt)).mono (by omega) (by omega)
    have hk3 : AmortHp σ guestCtx (J3A tgt)
        (.seq (callD (nm "mark_account_created") [lv (nm "target")])
          (.seq (callD (nm "increment_nonce") [lv (nm "target")]) pcmK5))
        ((1 + CompactEntryCosts.bMA) + ((1 + Dst.bIN) + (1 + pmBnFast2144 M + bK6FastHp)))
        ((1 + CompactEntryCosts.bMA) + ((1 + Dst.bIN) + (1 + pmBaFast2144 M + bK6FastHp))) :=
      (Tight2.amhp_seq (R := J3A tgt)
        (Tight2.amhp_callD hMaAm fun s1 _ ⟨hP, _, _⟩ vs1 hvs1 cal1 => by
          obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, -, hb1⟩, -, hl2⟩ := hP
          rw [evs_cons (ev_lv_eq hl2) evs_nil] at hvs1; cases hvs1
          exact ⟨trivial, Γ1, p1, (G_locFree hH s1 cal1 (s1.clock - 1)).mpr hG1, (ptrsOf_congr rfl).trans hp1,
            argsOK_sgB hb1, jrNZ_congr rfl hfo1.2.2.2.2.1⟩)
        (j3T_auth_call M msg tgt (stSum_mac guestCtx_code tabJL_guestR)) hk4).mono (by omega) (by omega)
    exact (Tight2.amhp_seq (R := J3A tgt)
      (Tight2.amhp_callD hDsAm fun s1 _ ⟨hP, _, _⟩ vs1 hvs1 cal1 => by
        obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, -, hb1⟩, -, hl2⟩ := hP
        rw [evs_cons (ev_lv_eq hl2) evs_nil] at hvs1; cases hvs1
        have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite s1 cal1) :=
          (G_locFree hH s1 cal1 (s1.clock - 1)).mpr hG1
        have hpe : ptrsOf (callEntryStateHOLFinite s1 cal1) = some p1 := (ptrsOf_congr rfl).trans hp1
        exact ⟨⟨Γ1, p1, hGe, hpe, argsOK_sgB hb1, trivial⟩,
          Γ1, p1, hGe, hpe, argsOK_sgB hb1, jrNZ_congr rfl hfo1.2.2.2.2.1⟩)
      (j3T_auth_call M msg tgt stSum_ds) hk3).mono (by omega) (by omega)
  have hpcmK1 : AmortHp σ guestCtx (fun u => FLT M msg u ∧ M6.FrameOpenHeapKeep.AuthPre2144 msg u) pcmK1
      ((1 + Dst.bDS) + ((1 + CompactEntryCosts.bMA) + ((1 + Dst.bIN) + (1 + pmBnFast2144 M + bK6FastHp))))
      ((1 + Dst.bDS) + ((1 + CompactEntryCosts.bMA) + ((1 + Dst.bIN) + (1 + pmBaFast2144 M + bK6FastHp)))) := by
    refine Tight2.amhp_dec fun s1 _ ⟨hP, hA1⟩ v hv _ => ?_
    obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, htg1⟩, hl1⟩ := hP
    have hv' := ev_lLoad_eq (x := "msg") (k := 32) hl1 hv; subst hv'
    exact (hpcmK2 (fld s1.memory msg 32)).pre fun t _ ht => by
      subst ht
      exact ⟨⟨⟨Γ1, p1, (G_locFree hH s1 _ s1.clock).mpr hG1, (ptrsOf_congr rfl).trans hp1,
        hfo1, htg1, hfo1.1.2 p1 hp1 32 (by simp [msgXOffs])⟩,
        by rw [lk_set_ne _ _ (by decide)]; exact hl1, lk_set_self _ _ _⟩,
        M6.FrameOpenHeapKeep.authPre2144_loc hA1 _ _, rfl⟩
  have hpcmBody : AmortHp σ guestCtx (fun u => FLT M msg u ∧ M6.FrameOpenHeapKeep.AuthPre2144 msg u)
      pcmBody (pcmBnFast2144 M) (pcmBaFast2144 M) := by
    unfold pcmBody
    refine (Tight2.amhp_decCall
      (Bkn := (1 + Dst.bDS) + ((1 + CompactEntryCosts.bMA) + ((1 + Dst.bIN) + (1 + pmBnFast2144 M + bK6FastHp))))
      (Bka := (1 + Dst.bDS) + ((1 + CompactEntryCosts.bMA) + ((1 + Dst.bIN) + (1 + pmBaFast2144 M + bK6FastHp))))
      snap_amhp
      (fun s1 _ ⟨⟨⟨Γ1, p1, hG1, hp1, _, _⟩, _⟩, _⟩ vs1 hvs1 cal1 =>
        ⟨Γ1, p1, (G_locFree hH s1 _ _).mpr hG1, (ptrsOf_congr rfl).trans hp1, evs_zero hvs1⟩)
      (FunSpec.and snap_spec (FunSpec.and (Frames.snapshot_spec guestCtx_code)
        (FunSpec.and (Spec.Inv.funSpec_md _) (Spec.Inv.funSpec_be _))))
      fun s1 _ ⟨hs1, hA1⟩ vs1 hvs1 cal1 v1 st1 ⟨hR, hSn, hmd, hbe⟩ _ => ?_).mono
      (by unfold pcmBnFast2144; omega) (by unfold pcmBaFast2144; omega)
    obtain rfl := evs_zero hvs1
    obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, htg1⟩, hl1⟩ := hs1
    have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite s1 cal1) :=
      (G_locFree hH s1 cal1 (s1.clock - 1)).mpr hG1
    have hpe : ptrsOf (callEntryStateHOLFinite s1 cal1) = some p1 := (ptrsOf_congr rfl).trans hp1
    obtain ⟨Γ', p', -, hG', hp', hfo', hrun⟩ := fi_rel (M := M) (msg := msg) hR.1 hGe hpe hfo1
      (argsOK_any (by simp [sgSn]) rfl) (by simp [sgSn]) (by simp [sgSn])
      (fun c hc => absurd hc (by simp))
      (fun a h => absurd h.2 (by rintro ⟨c, hc, -⟩; exact absurd hc (by simp)))
    have htg' := tgtB_step hGe hpe htg1 (keepH_of_runT hrun) (bkeep_of_runT hrun) hp'
    have hA' := M6.FrameOpenHeapKeep.authPre2144_snap (M6.FrameOpenHeapKeep.authPre2144_loc hA1 cal1 (s1.clock - 1))
      hSn hmd hbe
    exact hpcmK1.pre fun t _ ht => by
      subst ht
      exact ⟨⟨⟨Γ', p', (G_locFree hH st1 s1.locals st1.clock).mpr hG', (ptrsOf_congr rfl).trans hp',
        hfo', htg'⟩, by rw [lk_set_ne _ _ (by decide)]; exact hl1⟩,
        M6.FrameOpenHeapKeep.authPre2144_loc hA' _ _⟩
  exact hpcmBody s hs ⟨⟨⟨Γ, p, hG, hp, hfo, htg⟩, by rw [hloc]; exact hlk⟩, hAuth⟩ hg

/-- **`process_message_call` pure-heap amortized weighted cost under `AuthPre2144` (`te[152] ≤ 2144`)**! -/
theorem pmc_amhp_weighted_2144 {M : Nat} (hM : M ≤ 30000002) :
    AmortCalleeHp σ guestCtx (nm "process_message_call")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p (sg1 []).params vs ∧ PmPreC M vs s Γ ∧
        ∀ msg, vs = [.val (.word msg)] → M6.FrameOpenHeapKeep.AuthPre2144 msg s)
      (pmcBnFast2144 M) (pmcBaFast2144 M) := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, -, hlk⟩ := lookupCode_one code_pmc hl
  rintro s hs ⟨hloc, ⟨Γ, p, hG, hp, hargs, ⟨msg, hvs, hfo, htc⟩, hAuthAll⟩, _⟩ hg
  obtain rfl : A = .val (.word msg) := List.head_eq_of_cons_eq hvs
  have hAuth := hAuthAll msg rfl
  have hDepAm : AmortCalleeHp σ guestCtx (nm "account_deployable")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p (sgB [Hooks.gJn]).params vs ∧ JrNZ s)
      CompactEntryCosts.bDEP CompactEntryCosts.bDEP :=
    Tight2.amhpCallee_of_cost (Inv.calleeCostP_of_calleeCost CompactEntryCosts.cc_dep) (fun _ _ _ => trivial)
      (FunSpec.mono (sumSpecA_relX AuthorizationBothEntry2.stSum_dep) fun vs s r t h ⟨Γ, p, hG, hp, hargs, hJ⟩ v hv => by
        subst hv
        obtain ⟨Γ', p0, p', core, -⟩ := h (by simp [Good]) (by simp [Abortive]) Γ hG ⟨p, hp, hargs⟩ hJ
        have e0 : p0 = p := Option.some.inj (core.1.symm.trans hp)
        subst e0; rw [hpOf_of hp, hpOf_of core.2.1]; exact core.2.2.1.1)
  have hAllocAm : AmortCalleeHp σ guestCtx (nm "alloc")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ vs.length = 1)
      bALLOC bALLOC :=
    Tight2.amhpCallee_of_cost (Inv.calleeCostP_of_calleeCost cc_alloc) (fun _ _ _ => trivial)
      (FunSpec.mono (sumSpecA_relX AuthorizationBothEntry2.alloc_R) fun vs s r t h ⟨Γ, p, hG, hp, hlen⟩ v hv => by
        subst hv
        obtain ⟨Γ', p0, p', core, -⟩ := h (by simp [Good]) (by simp [Abortive]) Γ hG
          ⟨p, hp, argsOK_any (by simp) (by simp [hlen])⟩ (fun _ hc => absurd hc (by simp))
        have e0 : p0 = p := Option.some.inj (core.1.symm.trans hp)
        subst e0; rw [hpOf_of hp, hpOf_of core.2.1]; exact core.2.2.1.1)
  have hMzAm : AmortCalleeHp σ guestCtx (nm "memzero")
      (fun vs s => ∃ Γ p o, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        vs = [.val (.word o), .val (.word (BitVec.ofNat 64 96))] ∧ BufOK guestC Γ p o.toNat AuthorizationBothEntry2.n96)
      bMZFast bMZFast :=
    Tight2.amhpCallee_of_cost (Inv.calleeCostP_of_calleeCost CopyS.memzero_costT) (fun _ _ _ => trivial)
      (FunSpec.mono (sumSpecA_relX AuthorizationBothEntry2.mz_R) fun vs s r t h ⟨Γ, p, o, hG, hp, hvs, hb⟩ v hv => by
        subst hv; subst hvs
        obtain ⟨Γ', p0, p', core, -⟩ := h (by simp [Good]) (by simp [Abortive]) Γ hG
          ⟨p, hp, AuthorizationBothEntry2.argsOK_mz hb⟩ (fun _ hc => absurd hc (by simp))
        have e0 : p0 = p := Option.some.inj (core.1.symm.trans hp)
        subst e0; rw [hpOf_of hp, hpOf_of core.2.1]; exact core.2.2.1.1)
  have hCreate : AmortHp σ guestCtx (fun u => FLT M msg u ∧ M6.FrameOpenHeapKeep.AuthPre2144 msg u) pmcCreate
      (1 + CompactEntryCosts.bDEP + (1 + pcmBnFast2144 M))
      (1 + CompactEntryCosts.bDEP + (1 + pcmBaFast2144 M)) := by
    unfold pmcCreate
    refine (Tight2.amhp_decCall (Bkn := 1 + pcmBnFast2144 M) (Bka := 1 + pcmBaFast2144 M) hDepAm ?_
      (sumSpecA_relX AuthorizationBothEntry2.stSum_dep) ?_).mono (by omega) (by omega)
    · intro s1 _ ⟨⟨⟨Γ1, p1, hG1, hp1, hfo1, _⟩, hl1⟩, _⟩ vs1 hvs1 cal1
      obtain ⟨v1, vs', rfl, hv1, h'⟩ := evs_cons_inv hvs1
      rw [evs_nil] at h'; cases h'
      have hve := ev_lLoad_eq (x := "msg") (k := 32) hl1 hv1; subst hve
      exact ⟨Γ1, p1, (G_locFree hH s1 _ _).mpr hG1, (ptrsOf_congr rfl).trans hp1,
        argsOK_sgB (hfo1.1.2 p1 hp1 32 (by simp [msgXOffs])), jrNZ_congr rfl hfo1.2.2.2.2.1⟩
    · intro s1 _ ⟨hs1, hA1⟩ vs1 hvs1 cal1 v1 st1 hR hsh
      have hFlt := fl_dep M msg hs1 hvs1 hR
      obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, _⟩, hl1⟩ := hs1
      obtain ⟨v_t, vs', hvs_eq, hv_t, h'⟩ := evs_cons_inv hvs1
      rw [evs_nil] at h'; cases h'
      have hve := ev_lLoad_eq (x := "msg") (k := 32) hl1 hv_t
      subst hve; rw [hvs_eq] at hR
      have hR_jn : SumRelX guestC (Hooks.guestHooksR (σ := σ)) (sgB [Hooks.gJn]) (fun _ s _ => JrNZ s)
          (fun _ _ Γ a => ProtCell guestC Γ a ∧ StCell guestSt Γ a) (fun _ s _ _ t _ => FpQ s t)
          [.val (.word (fld (callEntryStateHOLFinite s1 cal1).memory msg 32))]
          (callEntryStateHOLFinite s1 cal1) (.returned v1) st1 := by
        intro hg' hna Γ' hG' hargs' hJ'
        obtain ⟨Γ2, p1', p2', core, hfp⟩ := hR hg' hna Γ' hG' hargs' hJ'
        exact ⟨Γ2, p1', p2', ⟨core.1, core.2.1, core.2.2.1, core.2.2.2.1, core.2.2.2.2.1,
          core.2.2.2.2.2.1, core.2.2.2.2.2.2.1, fun g hp' _ => core.2.2.2.2.2.2.2.1 g hp' (by simp [sgB20]),
          core.2.2.2.2.2.2.2.2.1, core.2.2.2.2.2.2.2.2.2⟩, hfp⟩
      have hA_st := M6.FrameOpenHeapKeep.authPre2144_stSum
        (M6.FrameOpenHeapKeep.authPre2144_loc hA1 cal1 (s1.clock - 1))
        (jrNZ_congr rfl hfo1.2.2.2.2.1) hR_jn
      have hA_dep : M6.FrameOpenHeapKeep.AuthPre2144 msg (setVarHOLFinite (nm "dep") v1 { st1 with locals := s1.locals }) :=
        M6.FrameOpenHeapKeep.authPre2144_loc hA_st _ _
      have hStoresDep : AmortHp σ guestCtx (fun _ => True) pmcStoresDep 0 0 := by
        unfold pmcStoresDep
        exact (Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
          Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
          Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
          Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) Tight2.amhp_return).mono
          (by omega) (by omega)
      have hIteDep : AmortHp σ guestCtx (fun t => t = setVarHOLFinite (nm "dep") v1 { st1 with locals := s1.locals })
          (.ite (.cmp .equal (lv (nm "dep")) (cw 0)) pmcStoresDep .skip) 0 0 :=
        (Tight2.amhp_ite (hStoresDep.pre fun _ _ _ => trivial) Tight2.amhp_skip).mono (by decide) (by decide)
      have hPcmCall : AmortHp σ guestCtx (fun u => FLT M msg u ∧ M6.FrameOpenHeapKeep.AuthPre2144 msg u)
          (.call (some (some (.local, nm "frame"), none)) (nm "process_create_message") [lv (nm "msg")])
          (1 + pcmBnFast2144 M) (1 + pcmBaFast2144 M) :=
        amhp_callA_local (pcm_amhp_weighted_2144 hM) fun t _ ⟨hP, hA'⟩ vs2 hvs2 cal2 => by
          obtain ⟨Γ2, p2, hG2, hp2, hargs2, msg2, hvs2', hfo2, htg2⟩ := prePT_of_flt hP cal2 hvs2
          rw [evs_cons (ev_lv_eq hP.2) evs_nil] at hvs2; cases hvs2
          simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs2'
          subst hvs2'
          exact ⟨Γ2, p2, hG2, hp2, hargs2, ⟨msg, rfl, hfo2, htg2⟩, fun m hm => by
            simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hm
            subst hm; exact M6.FrameOpenHeapKeep.authPre2144_loc hA' _ _⟩
      exact (Tight2.amhp_seq (R := fun u => FLT M msg u ∧ M6.FrameOpenHeapKeep.AuthPre2144 msg u) hIteDep
        (hoare_ite (fun t _ _ _ hr => absurd hr (AuthorizationBothEntry2.storesDep_nn t))
          (hoare_skip fun t _ ht _ => by rw [ht.1]; exact ⟨hFlt, hA_dep⟩))
        hPcmCall).mono (by omega) (by omega)
  have hPm : AmortHp σ guestCtx (fun u => FLC M msg u ∧ M6.FrameOpenHeapKeep.AuthPre2144 msg u)
      (.call (some (some (.local, nm "frame"), none)) (nm "process_message") [lv (nm "msg")])
      (1 + pmBnFast2144 M) (1 + pmBaFast2144 M) :=
    amhp_callA_local (pm_amhp_weighted_2144 hM) fun s1 _ ⟨hP, hA'⟩ vs1 hvs1 cal1 => by
      obtain ⟨Γ2, p2, hG2, hp2, hargs2, msg2, hvs2', hfo2⟩ := preP_of_flc hP cal1 hvs1
      rw [evs_cons (ev_lv_eq hP.2) evs_nil] at hvs1; cases hvs1
      simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs2'
      subst hvs2'
      exact ⟨Γ2, p2, hG2, hp2, hargs2, msg, rfl, hfo2, M6.FrameOpenHeapKeep.authPre2144_loc hA' _ _⟩
  have hCall : AmortHp σ guestCtx (fun u => FLC M msg u ∧ M6.FrameOpenHeapKeep.AuthPre2144 msg u) pmcCall
      (1 + CompactEntryCosts.bDEP + (1 + pcmBnFast2144 M))
      (1 + CompactEntryCosts.bDEP + (1 + pcmBaFast2144 M)) := by
    unfold pmcCall
    refine (Tight2.amhp_ite (hCreate.pre fun s1 _ h => ?_) (hPm.pre fun _ _ h => h.1)).mono
      (by unfold pcmBnFast2144; omega) (by unfold pcmBaFast2144; omega)
    obtain ⟨⟨⟨⟨Γ1, p1, hG1, hp1, hfo1, htc1⟩, hl1⟩, hA1⟩, hcond⟩ := h
    exact ⟨⟨⟨Γ1, p1, hG1, hp1, hfo1, htc1 (Ptx.cond24 hl1 hcond)⟩, hl1⟩, hA1⟩
  have hTail : AmortHp σ guestCtx (fun _ => True) pmcTail 1 1 := by
    unfold pmcTail
    refine (Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
      Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
      Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
      Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
      Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
      Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
      Tight2.amhp_decCall fsgu_amhp (fun _ _ _ _ _ _ => trivial) (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ =>
        Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
        Tight2.amhp_seq (R := fun _ => True)
          (Tight2.amhp_ite
            (Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
              Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
              Tight2.amhp_dec fun _ _ _ _ _ _ =>
                Tight2.amhp_seq (R := fun _ => True)
                  (Tight2.amhp_ite amhp_assign_local Tight2.amhp_skip)
                  (fun _ _ _ _ _ => trivial) amhp_store)
            Tight2.amhp_skip)
          (fun _ _ _ _ _ => trivial) <|
        Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) <|
        Tight2.amhp_seq (R := fun _ => True) amhp_store (fun _ _ _ _ _ => trivial) Tight2.amhp_return).mono
      (by omega) (by omega)
  have hFrame : AmortHp σ guestCtx (fun u => FLC M msg u ∧ M6.FrameOpenHeapKeep.AuthPre2144 msg u)
      (.dec (nm "frame") .one (cw 0) (.seq pmcCall pmcTail))
      (1 + CompactEntryCosts.bDEP + (1 + pcmBnFast2144 M) + 1)
      (1 + CompactEntryCosts.bDEP + (1 + pcmBaFast2144 M) + 1) := by
    refine Tight2.amhp_dec fun s1 _ ⟨hP, hA1⟩ _ _ _ => ?_
    refine (Tight2.amhp_seq (R := fun _ => True) hCall (fun _ _ _ _ _ => trivial) hTail).mono
      (by omega) (by unfold pcmBnFast2144 pcmBaFast2144 pmBnFast2144 pmBaFast2144
                      M6.FinFastM6.bRFHpM6FastN M6.FinFastM6.bRFHpM6FastA; omega) |>.pre fun t _ ht => by
      subst ht
      obtain ⟨⟨Γ1, p1, hG1, hp1, hfo1, htc1⟩, hl1⟩ := hP
      exact ⟨⟨⟨Γ1, p1, (G_locFree hH s1 _ s1.clock).mpr hG1, (ptrsOf_congr rfl).trans hp1,
        hfo1, htc1⟩, by rw [lk_set_ne _ _ (by decide)]; exact hl1⟩,
        M6.FrameOpenHeapKeep.authPre2144_loc hA1 _ _⟩
  let JoA (u : State σ) : Prop :=
    ∃ o, JOC M msg o u ∧
      (fld u.memory (fld u.memory msg 8) 152).toNat ≤ 2144 ∧
      ∃ Γv p, G guestC (Hooks.guestHooksR (σ := σ)) Γv u ∧ ptrsOf u = some p ∧
        (∃ om ∈ Γv, om.base = msg ∧ om.ty = tACC ∧ 176 ≤ om.size) ∧
        (∃ ot ∈ Γv, ot.base = fld u.memory msg 8 ∧ ot.ty = tTE) ∧
        BufOK guestC Γv p (fld u.memory msg 32).toNat 20 ∧
        BufOK guestC Γv p o.toNat AuthorizationBothEntry2.n96
  have hMzHoare : Hoare σ guestCtx JoA (callD (nm "memzero") [lv (nm "out"), cw 96])
      (fun r t => r = none → FLC M msg t ∧ M6.FrameOpenHeapKeep.AuthPre2144 msg t) := by
    refine hoare_and_none (hoare_pre (hoare_mz M msg) fun _ _ ⟨o, hjo, _⟩ => ⟨o, hjo⟩) ?_
    refine hoare_callD (sumSpecA_relX AuthorizationBothEntry2.mz_R)
      fun s1 _ ⟨o, hjo, hle, Γv, p1, hGv, hp1, hom, hot, hbuf, ho⟩ vs1 hvs1 cal1 v1 st1 hR _ _ => ?_
    rw [evs_cons (ev_lv_eq hjo.2.2) (evs_cons (ev_cw s1 96) evs_nil)] at hvs1; cases hvs1
    have hA' := M6.FrameOpenHeapKeep.authPre2144_memzero hle
      ((G_locFree hH s1 _ _).mpr hGv) ((ptrsOf_congr rfl).trans hp1) hom hot hbuf ho hR
    exact M6.FrameOpenHeapKeep.authPre2144_loc hA' _ _
  have hMz : AmortHp σ guestCtx JoA
      (.seq (callD (nm "memzero") [lv (nm "out"), cw 96]) (.dec (nm "frame") .one (cw 0) (.seq pmcCall pmcTail)))
      ((1 + bMZFast) + (1 + CompactEntryCosts.bDEP + (1 + pcmBnFast2144 M) + 1))
      ((1 + bMZFast) + (1 + CompactEntryCosts.bDEP + (1 + pcmBaFast2144 M) + 1)) :=
    (Tight2.amhp_seq (R := fun u => FLC M msg u ∧ M6.FrameOpenHeapKeep.AuthPre2144 msg u)
      (B2n := 1 + CompactEntryCosts.bDEP + (1 + pcmBnFast2144 M) + 1)
      (B2a := 1 + CompactEntryCosts.bDEP + (1 + pcmBaFast2144 M) + 1)
      (Tight2.amhp_callD hMzAm fun s1 _ ⟨o, ⟨⟨Γ1, p1, hG1, hp1, _, _, hb1⟩, _, hl2⟩, _⟩ vs1 hvs1 cal1 => by
        rw [evs_cons (ev_lv_eq hl2) (evs_cons (ev_cw s1 96) evs_nil)] at hvs1; cases hvs1
        exact ⟨Γ1, p1, o, (G_locFree hH s1 _ _).mpr hG1, (ptrsOf_congr rfl).trans hp1, rfl, hb1⟩)
      hMzHoare hFrame).mono (by omega) (by omega)
  have hBody : AmortHp σ guestCtx (fun u => FLC M msg u ∧ M6.FrameOpenHeapKeep.AuthPre2144 msg u)
      pmcBody (pmcBnFast2144 M) (pmcBaFast2144 M) := by
    unfold pmcBody
    have hAlloc : AmortHp σ guestCtx (fun u => FLC M msg u ∧ M6.FrameOpenHeapKeep.AuthPre2144 msg u)
        (.decCall (nm "out") .one (nm "alloc") [cw 96]
          (.seq (callD (nm "memzero") [lv (nm "out"), cw 96]) (.dec (nm "frame") .one (cw 0) (.seq pmcCall pmcTail))))
        (pmcBnFast2144 M) (pmcBaFast2144 M) :=
      (Tight2.amhp_decCall
        (Bkn := (1 + bMZFast) + (1 + CompactEntryCosts.bDEP + (1 + pcmBnFast2144 M) + 1))
        (Bka := (1 + bMZFast) + (1 + CompactEntryCosts.bDEP + (1 + pcmBaFast2144 M) + 1))
        hAllocAm
        (fun s1 _ ⟨⟨⟨Γ1, p1, hG1, hp1, _, _⟩, _⟩, _⟩ vs1 hvs1 cal1 =>
          ⟨Γ1, p1, (G_locFree hH s1 _ _).mpr hG1, (ptrsOf_congr rfl).trans hp1, evs_one hvs1⟩)
        (sumSpecA_relX AuthorizationBothEntry2.alloc_R)
        (fun s1 _ ⟨hs1, hA1⟩ vs1 hvs1 cal1 v1 st1 hR hsh =>
          hMz.pre fun t _ ht => by
            subst ht
            obtain ⟨o, hjo⟩ := AuthorizationBothEntry2.jo_alloc M msg hs1 hvs1 hR hsh
            obtain ⟨ov, rfl⟩ := val_of_shapeEq_one' hsh
            have hvo : ov = o := by
              have h1 := hjo.2.2
              rw [lk_set_self] at h1
              simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at h1
              exact h1
            subst hvo
            rw [evs_cons (ev_cw s1 96) evs_nil] at hvs1; cases hvs1
            obtain ⟨hAst, Γv', p', hGv', hp', hom', hot', hbuf', ho'⟩ :=
              M6.FrameOpenHeapKeep.authPre2144_alloc (M6.FrameOpenHeapKeep.authPre2144_loc hA1 cal1 (s1.clock - 1)) hR
            exact ⟨ov, hjo, hAst.1, Γv', p', (G_locFree hH st1 _ _).mpr hGv', (ptrsOf_congr rfl).trans hp',
              hom', hot', hbuf', ho'⟩)).mono
        (by unfold pmcBnFast2144; omega) (by unfold pmcBaFast2144; omega)
    exact (Tight2.amhp_seq (R := fun u => FLC M msg u ∧ M6.FrameOpenHeapKeep.AuthPre2144 msg u)
      Tight2.amhp_skip (hoare_skip fun _ _ h _ => h) hAlloc).mono (by omega) (by omega)
  exact hBody s hs ⟨⟨⟨Γ, p, hG, hp, hfo, htc⟩, by rw [hloc]; exact hlk⟩, hAuth⟩ hg

#eval ("bFOFast", bFOFast)
#eval ("bHFast", bHFast)
#eval ("bK6FastHp", bK6FastHp)
#eval ("pmPrefixFast", pmPrefixFast)
#eval ("pmPrefixFast2144", pmPrefixFast2144)
#eval ("pmcBnFast (2^24+2)", pmcBnFast (2 ^ 24 + 2))
#eval ("pmcBaFast (2^24+2)", pmcBaFast (2 ^ 24 + 2))
#eval ("pmcBnFast2144 (2^24+2)", pmcBnFast2144 (2 ^ 24 + 2))
#eval ("pmcBaFast2144 (2^24+2)", pmcBaFast2144 (2 ^ 24 + 2))
#eval ("pmcBaFast (30000002)", pmcBaFast 30000002)

end InitECandidate.Solver.Stage4

#print axioms InitECandidate.Solver.Stage4.pm_amhp_weighted
#print axioms InitECandidate.Solver.Stage4.pcm_amhp_weighted
#print axioms InitECandidate.Solver.Stage4.pmc_amhp_weighted
#print axioms InitECandidate.Solver.Stage4.pm_amhp_weighted_2144
#print axioms InitECandidate.Solver.Stage4.pcm_amhp_weighted_2144
#print axioms InitECandidate.Solver.Stage4.pmc_amhp_weighted_2144
