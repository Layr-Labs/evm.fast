import InitECandidate.Solver.Tight2.HpAmort
import InitECandidate.Solver.Wit.DecFast
import InitECandidate.Solver.Wit.WstAmort
import InitECandidate.Solver.Spec.GlobalFree
import InitECandidate.Solver.MemSafe.Loc.LeafPtrs

/-!
# Pure-heap `AmortHpE` combinators and syntactic storage checkers (`Stage4/StorageCheckers.lean`)

Cached helper module providing:
1. `IsNormOrEvm`, `AmortHpE`, `AmortCalleeHpE`, and composition rules preserving `hpPotPure`
   across normal returns AND caught `EvmErr`.
2. `noEvmClosed_storage` (`get_storage_original`, `get_storage`, `set_storage` never raise `EvmErr`).
3. `hpMonoClosed_storage` + `hpMono_prog` (`_decode_witness_node_body` and storage helpers only
   advance `heap_ptr` via `alloc` and never overwrite `frame_mem_ptr`).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Stage4
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe hiding Mem rd InR ModifiesOnly
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.Tight2 (hpU_pure hpPotPure hpPotPure_anti AmortHp AmortCalleeHp)
open InitECandidate.Solver.HpAm (hpOf hpOf_of)
open InitECandidate.Solver.Wit.WstAmort (IsNorm)

variable {σ : Type}

/-! ## 1. `IsNormOrEvm` and `AmortHpE` (preserving `hpPotPure` on normal returns AND caught `EvmErr`) -/

/-- Normal fallthrough (`none`), return (`returned v`), or caught `EvmErr`.
Every other result is a fatal abort that exits `run_frames` and `process_transaction` immediately. -/
def IsNormOrEvm : Option (PanSemResultExact 64) → Prop
  | none => True
  | some (.returned _) => True
  | some (.exception eid _) => eid = nmEvmErr
  | _ => False

theorem isNormOrEvm_of_isNorm {r : Option (PanSemResultExact 64)} (h : IsNorm r) : IsNormOrEvm r := by
  rcases h with rfl | ⟨v, rfl⟩ <;> trivial

/-- Pure-heap amortized conditional cost preserving `hpPotPure` on `IsNormOrEvm`. -/
def AmortHpE (σ : Type) (X : Ctx 64) (P : State σ → Prop) (p : ProgHOL 64) (Bn Ba : Nat) : Prop :=
  ∀ s, InCtx s X → P s → Good (evaluateHOLFiniteState s p).1 →
    (IsNormOrEvm (evaluateHOLFiniteState s p).1 →
      s.clock + hpPotPure (evaluateHOLFiniteState s p).2 ≤
        (evaluateHOLFiniteState s p).2.clock + hpPotPure s + Bn) ∧
    (¬ IsNormOrEvm (evaluateHOLFiniteState s p).1 →
      s.clock ≤ (evaluateHOLFiniteState s p).2.clock + hpPotPure s + Ba)

/-- Pure-heap amortized callee cost preserving `hpPotPure` on `IsNormOrEvm`. -/
def AmortCalleeHpE (σ : Type) (X : Ctx 64) (f : MlS)
    (Pre : List (ValueHOL 64) → State σ → Prop) (Bn Ba : Nat) : Prop :=
  ∀ vs body callee rs, lookupCodeHOLFinite X.code.lookup f vs = some (body, callee, rs) →
    AmortHpE σ X (fun s => s.locals = callee ∧ Pre vs s ∧ (evaluateHOLFiniteState s body).1 ≠ none) body Bn Ba

theorem AmortHpE.mono {X : Ctx 64} {P : State σ → Prop} {p : ProgHOL 64} {Bn Ba Bn' Ba' : Nat}
    (h : AmortHpE σ X P p Bn Ba) (hn : Bn ≤ Bn') (ha : Ba ≤ Ba') :
    AmortHpE σ X P p Bn' Ba' := fun s hs hP hg =>
  ⟨fun hN => by have := (h s hs hP hg).1 hN; omega,
   fun hA => by have := (h s hs hP hg).2 hA; omega⟩

theorem AmortHpE.pre {X : Ctx 64} {P P' : State σ → Prop} {p : ProgHOL 64} {Bn Ba : Nat}
    (h : AmortHpE σ X P p Bn Ba) (hP : ∀ s, InCtx s X → P' s → P s) :
    AmortHpE σ X P' p Bn Ba := fun s hs hp hg => h s hs (hP s hs hp) hg

theorem amhpE_of_cost {X : Ctx 64} {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (hc : Inv.CostP σ X P p B)
    (hm : ∀ s, InCtx s X → P s → Good (evaluateHOLFiniteState s p).1 →
      IsNormOrEvm (evaluateHOLFiniteState s p).1 → hpOf s ≤ hpOf (evaluateHOLFiniteState s p).2) :
    AmortHpE σ X P p B B := by
  intro s hs hP hg
  have h1 := hc s hs hP hg
  refine ⟨fun hN => ?_, fun _ => by omega⟩
  have h2 := hpPotPure_anti (hm s hs hP hg hN)
  omega

theorem amhpE_of_cost_pure {X : Ctx 64} {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (hc : Inv.CostP σ X P p B)
    (hm : ∀ s, InCtx s X → P s → Good (evaluateHOLFiniteState s p).1 →
      (evaluateHOLFiniteState s p).2.globals = s.globals) :
    AmortHpE σ X P p B B :=
  amhpE_of_cost hc fun s hs hP hg _ => by
    unfold hpOf; rw [Frames.ptrsOf_congr (hm s hs hP hg)]

theorem amhpE_skip {X : Ctx 64} {P : State σ → Prop} : AmortHpE σ X P .skip 0 0 := by
  intro s _ _ _; simp only [evaluateHOLFiniteState_skip]
  exact ⟨fun _ => le_add_right (le_refl _), fun h => absurd trivial h⟩

theorem amhpE_assign_local {X : Ctx 64} {P : State σ → Prop} {x : MlS} {e : ExpHOL 64} :
    AmortHpE σ X P (.assign .local x e) 0 0 := by
  refine amhpE_of_cost_pure (Inv.costP_of_cost (cost_assign .local x e)) fun s _ _ _ => ?_
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split <;> [rfl; split <;> rfl]

theorem amhpE_return {X : Ctx 64} {P : State σ → Prop} {e : ExpHOL 64} :
    AmortHpE σ X P (.return e) 0 0 := by
  refine amhpE_of_cost_pure (Inv.costP_of_cost (cost_return e)) fun s _ _ _ => ?_
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split <;> (try split) <;> rfl

theorem amhpE_of_amhp_noEvm {X : Ctx 64} {f : MlS}
    {Pre : List (ValueHOL 64) → State σ → Prop} {Bn Ba : Nat}
    (h : AmortCalleeHp σ X f Pre Bn Ba)
    (hne : FunSpec σ X f (fun _ _ r _ => ∀ v, r ≠ .exception nmEvmErr v)) :
    AmortCalleeHpE σ X f Pre Bn Ba := by
  intro vs body callee rs hl s hs ⟨hloc, hpre, hne0⟩ hg
  have ha := h vs body callee rs hl s hs ⟨hloc, hpre, hne0⟩ hg
  refine ⟨fun hNE => ?_, fun hANE => ha.2 (fun hN => hANE (isNormOrEvm_of_isNorm hN))⟩
  cases hres : (evaluateHOLFiniteState s body).1 with
  | none => exact absurd hres hne0
  | some rv =>
    rw [hres] at hNE
    cases rv with
    | returned v => exact ha.1 (by rw [hres]; exact Or.inr ⟨v, rfl⟩)
    | exception eid v =>
      simp only [IsNormOrEvm] at hNE; subst hNE
      exact absurd rfl (hne vs body callee rs hl s hs hloc (.exception nmEvmErr v) hres v)
    | _ => simp [IsNormOrEvm] at hNE

theorem amhpE_seq {X : Ctx 64} {P R : State σ → Prop} {a b : ProgHOL 64} {B1n B1a B2n B2a : Nat}
    (ha : AmortHpE σ X P a B1n B1a)
    (hR : Hoare σ X P a (fun r t => r = none → R t))
    (hb : AmortHpE σ X R b B2n B2a) :
    AmortHpE σ X P (.seq a b) (B1n + B2n) (max B1a (B1n + B2a)) := by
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
      have ha1 := (ha s hs hP hg1).1 (by rw [h1]; trivial)
      rw [h1] at ha1; dsimp only at ha1
      have hRt1 : R t1 := by
        have := hR s hs hP (by rw [h1]; trivial)
        rw [h1] at this; exact this rfl
      have ht1 : InCtx t1 X := by have := inCtx_eval hs a; rw [h1] at this; exact this
      have hb1 := hb t1 ht1 hRt1 hg2
      refine ⟨fun hN => ?_, fun hA => ?_⟩
      · have h2 := hb1.1 hN
        change s.clock + hpPotPure (evaluateHOLFiniteState t1 b).2 ≤
          (evaluateHOLFiniteState t1 b).2.clock + hpPotPure s + (B1n + B2n); omega
      · have h2 := hb1.2 hA
        change s.clock ≤ (evaluateHOLFiniteState t1 b).2.clock + hpPotPure s + max B1a (B1n + B2a); omega
    | some rv =>
      intro hg1
      have ha' := ha s hs hP (by rw [h1]; exact hg1)
      rw [h1] at ha'; dsimp only at ha'
      refine ⟨fun hN => ?_, fun hA => ?_⟩
      · have h2 := ha'.1 hN; change s.clock + hpPotPure t1 ≤ t1.clock + hpPotPure s + (B1n + B2n); omega
      · have h2 := ha'.2 hA; change s.clock ≤ t1.clock + hpPotPure s + max B1a (B1n + B2a); omega

theorem amhpE_ite {X : Ctx 64} {P : State σ → Prop} {c : ExpHOL 64} {a b : ProgHOL 64}
    {B1n B1a B2n B2a : Nat}
    (ha : AmortHpE σ X (fun s => P s ∧ CondTrue s c) a B1n B1a)
    (hb : AmortHpE σ X (fun s => P s ∧ ev s c = some (.val (.word 0))) b B2n B2a) :
    AmortHpE σ X P (.ite c a b) (max B1n B2n) (max B1a B2a) := by
  intro s hs hP hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a b)]
  dsimp only
  split
  · rename_i w hw
    by_cases h0 : w = 0
    · subst h0; rw [if_pos rfl]; intro hg
      have := hb s hs ⟨hP, hw⟩ hg
      exact ⟨fun hN => by have := this.1 hN; omega, fun hA => by have := this.2 hA; omega⟩
    · rw [if_neg h0]; intro hg
      have := ha s hs ⟨hP, w, hw, h0⟩ hg
      exact ⟨fun hN => by have := this.1 hN; omega, fun hA => by have := this.2 hA; omega⟩
  · intro hg; exact absurd rfl hg.2

theorem amhpE_dec {X : Ctx 64} {P : State σ → Prop} {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64}
    {k : ProgHOL 64} {Bn Ba : Nat}
    (hk : ∀ s, InCtx s X → P s → ∀ v, ev s e = some v →
      shapeEqHOL sh (shapeOfHOLExact v) = true →
      AmortHpE σ X (fun u => u = setVarHOLFinite x v s) k Bn Ba) :
    AmortHpE σ X P (.dec x sh e k) Bn Ba := by
  intro s hs hP hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec x sh e k)]
  dsimp only
  split
  · intro hg; exact absurd rfl hg.2
  · rename_i v hv
    split
    · rename_i hsh
      intro hg
      have h1 := hk s hs hP v hv hsh (setVarHOLFinite x v s) hs rfl hg
      have hclk : (setVarHOLFinite x v s).clock = s.clock := rfl
      have hpot : hpPotPure (setVarHOLFinite x v s) = hpPotPure s := rfl
      have hpot2 : hpPotPure { (evaluateHOLFiniteState (setVarHOLFinite x v s) k).2 with
          locals := (evaluateHOLFiniteState (setVarHOLFinite x v s) k).2.locals.resVarEq (x, s.locals.lookup x) } =
          hpPotPure (evaluateHOLFiniteState (setVarHOLFinite x v s) k).2 := rfl
      rw [hclk, hpot] at h1
      exact ⟨fun hN => by rw [hpot2]; exact h1.1 hN, fun hA => h1.2 hA⟩
    · intro hg; exact absurd rfl hg.2

theorem amhpE_decCall {X : Ctx 64} {P : State σ → Prop} {x : MlS} {sh : ShapeHOL} {f : MlS}
    {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {PreC : List (ValueHOL 64) → State σ → Prop}
    {R : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    {Bfn Bfa Bkn Bka : Nat}
    (hf : AmortCalleeHpE σ X f PreC Bfn Bfa)
    (hpre : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee, PreC vs (callEntryStateHOLFinite s callee))
    (hspec : FunSpec σ X f R)
    (hk : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs → ∀ callee v st,
      R vs (callEntryStateHOLFinite s callee) (.returned v) st →
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      AmortHpE σ X (fun u => u = setVarHOLFinite x v { st with locals := s.locals }) k Bkn Bka) :
    AmortHpE σ X P (.decCall x sh f args k) (1 + Bfn + Bkn) (max (1 + Bfa) (1 + Bfn + Bka)) := by
  intro s hs hP hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall x sh f args k)]
  dsimp only
  split
  · intro hg; exact absurd rfl hg.2
  · rename_i vs hvs
    split
    · intro hg; exact absurd rfl hg.2
    · rename_i body callee rs hlk
      have hlkX : lookupCodeHOLFinite X.code.lookup f vs = some (body, callee, rs) := by
        rw [← hs.1]; exact hlk
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk0
        have he : InCtx (callEntryStateHOLFinite s callee) X := hs
        have hce_clk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
          simp only [callEntryStateHOLFinite]; omega
        have hce_pot : hpPotPure (callEntryStateHOLFinite s callee) = hpPotPure s := rfl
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
                have hsh1 : shapeEqHOL (shapeOfHOLExact v) sh = true := (Bool.and_eq_true _ _ |>.mp hsh).1
                have hf1 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                  ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; simp [Good])).1
                  (by rw [hcall]; trivial)
                rw [hcall] at hf1; dsimp only at hf1
                have hR := hspec vs body callee rs hlkX (callEntryStateHOLFinite s callee) he rfl (.returned v) (by rw [hcall])
                rw [hcall] at hR; dsimp only at hR
                have hst_ctx : InCtx st X := by have := inCtx_eval he body; rw [hcall] at this; exact this
                have hk1 := hk s hs hP vs hvs callee v st hR hsh1
                  (setVarHOLFinite x v { st with locals := s.locals }) hst_ctx rfl hgk
                have hu_clk : (setVarHOLFinite x v { st with locals := s.locals }).clock = st.clock := rfl
                have hu_pot : hpPotPure (setVarHOLFinite x v { st with locals := s.locals }) = hpPotPure st := rfl
                have hpot2 : hpPotPure { (evaluateHOLFiniteState (setVarHOLFinite x v { st with locals := s.locals }) k).2 with
                    locals := (evaluateHOLFiniteState (setVarHOLFinite x v { st with locals := s.locals }) k).2.locals.resVarEq (x, s.locals.lookup x) } =
                    hpPotPure (evaluateHOLFiniteState (setVarHOLFinite x v { st with locals := s.locals }) k).2 := rfl
                rw [hu_clk, hu_pot] at hk1
                refine ⟨fun hN => ?_, fun hA => ?_⟩
                · have h2 := hk1.1 hN; dsimp only; rw [hpot2]; omega
                · have h2 := hk1.2 hA; dsimp only; omega
              · intro hg; exact absurd rfl hg.2
            | exception eid ev =>
              intro hg
              have hf_all := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)
              rw [hcall] at hf_all; dsimp only at hf_all
              have hpot_el : hpPotPure (emptyLocalsHOLFinite st) = hpPotPure st := rfl
              have hclk_el : (emptyLocalsHOLFinite st).clock = st.clock := rfl
              refine ⟨fun hN => ?_, fun hA => ?_⟩
              · have h1 := hf_all.1 hN
                change s.clock + hpPotPure (emptyLocalsHOLFinite st) ≤
                  (emptyLocalsHOLFinite st).clock + hpPotPure s + (1 + Bfn + Bkn)
                rw [hpot_el, hclk_el]; omega
              · have h2 := hf_all.2 hA
                change s.clock ≤ (emptyLocalsHOLFinite st).clock + hpPotPure s + max (1 + Bfa) (1 + Bfn + Bka)
                rw [hclk_el]; omega
            | finalFfi ev =>
              intro hg
              have hf2 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)).2
                (by rw [hcall]; simp [IsNormOrEvm])
              rw [hcall] at hf2; dsimp only at hf2
              have hclk_el : (emptyLocalsHOLFinite st).clock = st.clock := rfl
              refine ⟨fun hN => by simp [IsNormOrEvm] at hN,
                fun _ => by change s.clock ≤ (emptyLocalsHOLFinite st).clock + hpPotPure s + max (1 + Bfa) (1 + Bfn + Bka); rw [hclk_el]; omega⟩
            | timeOut => intro hg; exact absurd rfl hg.1
            | error => intro hg; exact absurd rfl hg.2
            | «break» => intro hg; exact absurd rfl hg.2
            | «continue» => intro hg; exact absurd rfl hg.2

theorem amhpE_callD {X : Ctx 64} {P : State σ → Prop} {f : MlS} {args : List (ExpHOL 64)}
    {PreC : List (ValueHOL 64) → State σ → Prop} {Bfn Bfa : Nat}
    (hf : AmortCalleeHpE σ X f PreC Bfn Bfa)
    (hpre : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee, PreC vs (callEntryStateHOLFinite s callee)) :
    AmortHpE σ X P (callD f args) (1 + Bfn) (1 + Bfa) := by
  intro s hs hP hg
  revert hg
  unfold callD
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call (some (none, none)) f args)]
  dsimp only
  split
  · intro hg; exact absurd rfl hg.2
  · rename_i vs hvs
    split
    · intro hg; exact absurd rfl hg.2
    · rename_i body callee rs hlk
      have hlkX : lookupCodeHOLFinite X.code.lookup f vs = some (body, callee, rs) := by
        rw [← hs.1]; exact hlk
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk0
        have he : InCtx (callEntryStateHOLFinite s callee) X := hs
        have hce_clk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
          simp only [callEntryStateHOLFinite]; omega
        have hce_pot : hpPotPure (callEntryStateHOLFinite s callee) = hpPotPure s := rfl
        cases hcall : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r1 st =>
          cases r1 with
          | none => intro hg; exact absurd rfl hg.2
          | some r =>
            cases r with
            | returned v =>
              dsimp only
              split
              · intro _
                have hf1 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                  ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; simp [Good])).1
                  (by rw [hcall]; trivial)
                rw [hcall] at hf1; dsimp only at hf1
                have hpst : hpPotPure { st with locals := s.locals } = hpPotPure st := rfl
                refine ⟨fun _ => by change s.clock + hpPotPure { st with locals := s.locals } ≤ st.clock + hpPotPure s + (1 + Bfn); rw [hpst]; omega,
                        fun hA => absurd trivial hA⟩
              · intro hg; exact absurd rfl hg.2
            | exception eid ev =>
              intro hg
              have hf_all := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)
              rw [hcall] at hf_all; dsimp only at hf_all
              have hpot_el : hpPotPure (emptyLocalsHOLFinite st) = hpPotPure st := rfl
              have hclk_el : (emptyLocalsHOLFinite st).clock = st.clock := rfl
              refine ⟨fun hN => ?_, fun hA => ?_⟩
              · have h1 := hf_all.1 hN
                change s.clock + hpPotPure (emptyLocalsHOLFinite st) ≤
                  (emptyLocalsHOLFinite st).clock + hpPotPure s + (1 + Bfn)
                rw [hpot_el, hclk_el]; omega
              · have h2 := hf_all.2 hA
                change s.clock ≤ (emptyLocalsHOLFinite st).clock + hpPotPure s + (1 + Bfa)
                rw [hclk_el]; omega
            | finalFfi ev =>
              intro hg
              have hf2 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)).2
                (by rw [hcall]; simp [IsNormOrEvm])
              rw [hcall] at hf2; dsimp only at hf2
              have hclk_el : (emptyLocalsHOLFinite st).clock = st.clock := rfl
              refine ⟨fun hN => by simp [IsNormOrEvm] at hN,
                fun _ => by change s.clock ≤ (emptyLocalsHOLFinite st).clock + hpPotPure s + (1 + Bfa); rw [hclk_el]; omega⟩
            | timeOut => intro hg; exact absurd rfl hg.1
            | error => intro hg; exact absurd rfl hg.2
            | «break» => intro hg; exact absurd rfl hg.2
            | «continue» => intro hg; exact absurd rfl hg.2

theorem amhpE_callA {X : Ctx 64} {P : State σ → Prop} {x f : MlS} {args : List (ExpHOL 64)}
    {PreC : List (ValueHOL 64) → State σ → Prop} {Bfn Bfa : Nat}
    (hf : AmortCalleeHpE σ X f PreC Bfn Bfa)
    (hpre : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee, PreC vs (callEntryStateHOLFinite s callee)) :
    AmortHpE σ X P (.call (some (some (.local, x), none)) f args) (1 + Bfn) (1 + Bfa) := by
  intro s hs hP hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call (some (some (.local, x), none)) f args)]
  dsimp only
  split
  · intro hg; exact absurd rfl hg.2
  · rename_i vs hvs
    split
    · intro hg; exact absurd rfl hg.2
    · rename_i body callee rs hlk
      have hlkX : lookupCodeHOLFinite X.code.lookup f vs = some (body, callee, rs) := by
        rw [← hs.1]; exact hlk
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk0
        have he : InCtx (callEntryStateHOLFinite s callee) X := hs
        have hce_clk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
          simp only [callEntryStateHOLFinite]; omega
        have hce_pot : hpPotPure (callEntryStateHOLFinite s callee) = hpPotPure s := rfl
        cases hcall : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r1 st =>
          cases r1 with
          | none => intro hg; exact absurd rfl hg.2
          | some r =>
            cases r with
            | returned v =>
              dsimp only
              split
              · split
                · intro _
                  have hf1 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                    ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; simp [Good])).1
                    (by rw [hcall]; trivial)
                  rw [hcall] at hf1; dsimp only at hf1
                  have hpst : hpPotPure (setKvarHOLFinite .local x v { st with locals := s.locals }) = hpPotPure st := rfl
                  have hclkst : (setKvarHOLFinite .local x v { st with locals := s.locals }).clock = st.clock := rfl
                  refine ⟨fun _ => by
                    change s.clock + hpPotPure (setKvarHOLFinite .local x v { st with locals := s.locals }) ≤
                      (setKvarHOLFinite .local x v { st with locals := s.locals }).clock + hpPotPure s + (1 + Bfn)
                    rw [hpst, hclkst]; omega,
                    fun hA => absurd trivial hA⟩
                · intro hg; exact absurd rfl hg.2
              · intro hg; exact absurd rfl hg.2
            | exception eid ev =>
              intro hg
              have hf_all := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)
              rw [hcall] at hf_all; dsimp only at hf_all
              have hpot_el : hpPotPure (emptyLocalsHOLFinite st) = hpPotPure st := rfl
              have hclk_el : (emptyLocalsHOLFinite st).clock = st.clock := rfl
              refine ⟨fun hN => ?_, fun hA => ?_⟩
              · have h1 := hf_all.1 hN
                change s.clock + hpPotPure (emptyLocalsHOLFinite st) ≤
                  (emptyLocalsHOLFinite st).clock + hpPotPure s + (1 + Bfn)
                rw [hpot_el, hclk_el]; omega
              · have h2 := hf_all.2 hA
                change s.clock ≤ (emptyLocalsHOLFinite st).clock + hpPotPure s + (1 + Bfa)
                rw [hclk_el]; omega
            | finalFfi ev =>
              intro hg
              have hf2 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)).2
                (by rw [hcall]; simp [IsNormOrEvm])
              rw [hcall] at hf2; dsimp only at hf2
              have hclk_el : (emptyLocalsHOLFinite st).clock = st.clock := rfl
              refine ⟨fun hN => by simp [IsNormOrEvm] at hN,
                fun _ => by change s.clock ≤ (emptyLocalsHOLFinite st).clock + hpPotPure s + (1 + Bfa); rw [hclk_el]; omega⟩
            | timeOut => intro hg; exact absurd rfl hg.1
            | error => intro hg; exact absurd rfl hg.2
            | «break» => intro hg; exact absurd rfl hg.2
            | «continue» => intro hg; exact absurd rfl hg.2

theorem amhpE_guard_return {X : Ctx 64} {P : State σ → Prop} {c e : ExpHOL 64} {k : ProgHOL 64}
    {Bn Ba : Nat} (hk : AmortHpE σ X P k Bn Ba) :
    AmortHpE σ X P (.seq (.ite c (.return e) .skip) k) Bn Ba := by
  have h0 : AmortHpE σ X P (.ite c (.return e) .skip) 0 0 :=
    (amhpE_ite amhpE_return amhpE_skip).mono (by decide) (by decide)
  have hR : Hoare σ X P (.ite c (.return e) .skip) (fun r t => r = none → P t) :=
    hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h) (hoare_skip fun _ _ h _ => h.1)
  exact (amhpE_seq h0 hR hk).mono (by omega) (by omega)

/-- Any `SumSpecA` + `CalleeCostP` gives `AmortCalleeHpE` (since `SumCore` has `p.Mono p'` on all
non-abortive results, including `returned v` AND `exception nmEvmErr v`!). -/
theorem amhpE_of_sumSpecA {C : Cfg} {H : Hooks σ} {f : MlS} {sg : Sig}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hs : SumSpecA σ guestCtx C H f sg Pre PW Q)
    {PreC : List (ValueHOL 64) → State σ → Prop} {B : Nat}
    (hc : Inv.CalleeCostP σ guestCtx f PreC B)
    (hpreC : ∀ vs s, (∃ Γ p, G C H Γ s ∧ ptrsOf s = some p ∧ ArgsOK C Γ p sg.params vs ∧ Pre vs s Γ) → PreC vs s) :
    AmortCalleeHpE σ guestCtx f
      (fun vs s => ∃ Γ p, G C H Γ s ∧ ptrsOf s = some p ∧ ArgsOK C Γ p sg.params vs ∧ Pre vs s Γ) B B := by
  intro vs body callee rs hl s hctx ⟨hloc, hpre, hne⟩ hg
  have hc1 := hc vs body callee rs hl s hctx ⟨hloc, hpreC vs s hpre⟩ hg
  refine ⟨fun hNE => ?_, fun _ => by omega⟩
  cases hr : (evaluateHOLFiniteState s body).1 with
  | none => exact absurd hr hne
  | some rv =>
    rw [hr] at hNE hg
    have hna : ¬ Abortive rv := by
      cases rv with
      | returned _ => simp [Abortive]
      | exception eid _ =>
        simp only [IsNormOrEvm] at hNE; subst hNE; simp [Abortive, nmEvmErr, trapErr]; decide
      | _ => simp [IsNormOrEvm] at hNE
    obtain ⟨Γ, p, hG, hp, hargs, hP⟩ := hpre
    obtain ⟨Γ', p0, p', hcore, -⟩ := hs vs body callee rs hl s hctx hloc rv hr hg hna Γ hG ⟨p, hp, hargs⟩ hP
    have hp0 : p0 = p := Option.some.inj (hcore.1.symm.trans hp)
    subst hp0
    have hle : hpOf s ≤ hpOf (evaluateHOLFiniteState s body).2 := by
      rw [hpOf_of hp, hpOf_of hcore.2.1]; exact hcore.2.2.1.1
    have hpot := hpPotPure_anti hle
    omega

/-! ## 2. Syntactic `noEvmErrB` and `hpMonoB` checkers (explicit `EntryList`, fast `decide_cbv`) -/

/-! ### 2a. Syntactic `noEvmErrB` checker -/

def noEvmErrB (S : List MlS) : ProgHOL 64 → Bool
  | .raise e _ => e != nmEvmErr
  | .seq a b => noEvmErrB S a && noEvmErrB S b
  | .ite _ a b => noEvmErrB S a && noEvmErrB S b
  | .while _ b => noEvmErrB S b
  | .dec _ _ _ b => noEvmErrB S b
  | .decCall _ _ f _ k => S.contains f && noEvmErrB S k
  | .call (some (_, some (_, _, h))) f _ => S.contains f && noEvmErrB S h
  | .call _ f _ => S.contains f
  | _ => true

def NoEvmClosed (S : List MlS) (code : MlS → Option (List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL)) : Prop :=
  ∀ f, S.contains f = true → ∀ params body rs, code f = some (params, body, rs) → noEvmErrB S body = true

theorem noEvmClosed_of_entries {entries : EntryList}
    (hvalid : ∀ e ∈ entries, guestCode e.1 = some e.2)
    (hall : entries.all (fun e => noEvmErrB (entries.map Prod.fst) e.2.2.1) = true) :
    NoEvmClosed (entries.map Prod.fst) guestCode := by
  intro f hf params body rs hcode
  obtain ⟨e, he, rfl⟩ := List.mem_map.mp (List.contains_iff_mem.mp hf)
  have he_valid := hvalid e he
  rw [hcode] at he_valid
  have heq : e.2 = (params, body, rs) := Option.some.inj he_valid.symm
  have hchk := List.all_eq_true.mp hall e he
  rw [heq] at hchk; exact hchk

private theorem shMemLoad_noEvm (s : State σ) {inst : DecidablePred s.shMemaddrs}
    (vk : VarKind) (x : MlS) (addr : BitVec 64) (nb : Nat) (v : ValueHOL 64) :
    (shMemLoadHOLFiniteExact s vk x addr nb).1 ≠ some (.exception nmEvmErr v) := by
  unfold shMemLoadHOLFiniteExact
  split
  · split
    · split <;> simp
    · simp
  · split
    · split <;> simp
    · simp

private theorem shMemStore_noEvm (st : PanSemStateExact 64 σ) {inst : DecidablePred st.shMemaddrs}
    (w a : BitVec 64) (nb : Nat) (v : ValueHOL 64) :
    (shMemStoreHOLExact st w a nb).1 ≠ some (.exception nmEvmErr v) := by
  unfold shMemStoreHOLExact
  split
  · split
    · split <;> simp
    · simp
  · split
    · split <;> simp
    · simp

private theorem noEvmErr_step {S : List MlS} (hC : NoEvmClosed S guestCtx.code.lookup) {k : Nat}
    (ih : ∀ m < k, ∀ (p : ProgHOL 64) (s : State σ), s.clock ≤ m → InCtx s guestCtx →
      noEvmErrB S p = true → ∀ v, (evaluateHOLFiniteState s p).1 ≠ some (.exception nmEvmErr v)) :
    ∀ (p : ProgHOL 64) (s : State σ), s.clock ≤ k → InCtx s guestCtx →
      noEvmErrB S p = true → ∀ v, (evaluateHOLFiniteState s p).1 ≠ some (.exception nmEvmErr v)
  | .skip, s, _, _, _, _ => by rw [evaluateHOLFiniteState_skip]; simp
  | .raise e ex, s, _, _, hp, v => by
      simp only [noEvmErrB, bne_iff_ne, ne_eq] at hp
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat' split
      all_goals simp [hp]
  | .assign _ _ _, s, _, _, _, _ => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat' split
      all_goals simp
  | .store _ _, s, _, _, _, _ | .store32 _ _, s, _, _, _, _ | .storeByte _ _, s, _, _, _, _ => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat' split
      all_goals simp
  | .return _, s, _, _, _, _ => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat' split
      all_goals simp
  | .break, s, _, _, _, _ | .continue, s, _, _, _, _ | .annot _ _, s, _, _, _, _ => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; simp
  | .tick, s, _, _, _, _ => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only; split <;> simp
  | .primitive _ _ _, s, _, _, _, _ => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat' split
      all_goals simp
  | .shMemLoad _ _ _ _, s, _, _, _, v => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · split
        · dsimp only; exact shMemLoad_noEvm s _ _ _ _ v
        · simp
      · simp
  | .shMemStore _ _ _, s, _, _, _, v => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · dsimp only; exact shMemStore_noEvm s.toExact _ _ _ v
      · simp
  | .extCall _ _ _ _ _, s, _, _, _, _ => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat' split
      all_goals simp
  | .seq a b, s, hclk, hs, hp, v => by
      simp only [noEvmErrB, Bool.and_eq_true] at hp
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      cases h1 : evaluateHOLFiniteState s a with
      | mk r1 t1 =>
        dsimp only
        cases r1 with
        | none =>
          have ht1c : t1.clock ≤ s.clock := by have := evaluateHOLFiniteState_clock_le s a; rw [h1] at this; exact this
          have ht1x : InCtx t1 guestCtx := by have := inCtx_eval hs a; rw [h1] at this; exact this
          exact noEvmErr_step hC ih b t1 (by omega) ht1x hp.2 v
        | some rv =>
          have := noEvmErr_step hC ih a s hclk hs hp.1 v; rw [h1] at this; exact this
  | .ite c a b, s, hclk, hs, hp, v => by
      simp only [noEvmErrB, Bool.and_eq_true] at hp
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · split
        · exact noEvmErr_step hC ih b s hclk hs hp.2 v
        · exact noEvmErr_step hC ih a s hclk hs hp.1 v
      · simp
  | .dec x sh e b, s, hclk, hs, hp, v => by
      simp only [noEvmErrB] at hp
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · simp
      · rename_i val _
        split
        · exact noEvmErr_step hC ih b (setVarHOLFinite x val s) hclk hs hp v
        · simp
  | .while c b, s, hclk, hs, hp, v => by
      simp only [noEvmErrB] at hp
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · split
        · split
          · simp
          · rename_i hclk0
            have hlt : (decClockHOLFinite s).clock < k := by simp [decClockHOLFinite]; omega
            cases h1 : evaluateHOLFiniteState (decClockHOLFinite s) b with
            | mk r1 t1 =>
              dsimp only
              cases r1 with
              | none =>
                have ht1c : t1.clock ≤ (decClockHOLFinite s).clock := by
                  have := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) b; rw [h1] at this; exact this
                have ht1x : InCtx t1 guestCtx := by have := inCtx_eval (s := decClockHOLFinite s) hs b; rw [h1] at this; exact this
                exact ih (decClockHOLFinite s).clock hlt (.while c b) t1 ht1c ht1x hp v
              | some rv =>
                cases rv with
                | «continue» =>
                  have ht1c : t1.clock ≤ (decClockHOLFinite s).clock := by
                    have := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) b; rw [h1] at this; exact this
                  have ht1x : InCtx t1 guestCtx := by have := inCtx_eval (s := decClockHOLFinite s) hs b; rw [h1] at this; exact this
                  exact ih (decClockHOLFinite s).clock hlt (.while c b) t1 ht1c ht1x hp v
                | «break» => simp
                | _ =>
                  have := noEvmErr_step hC ih b (decClockHOLFinite s) (by omega) hs hp v
                  rw [h1] at this; exact this
        · simp
      · simp
  | .decCall x sh f args b, s, hclk, hs, hp, v => by
      simp only [noEvmErrB, Bool.and_eq_true] at hp
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · simp
      · rename_i vs hvs
        split
        · simp
        · rename_i body callee rs hlk
          split
          · simp
          · rename_i hclk0
            have hlkX : PanSemStateFiniteExact.lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) := by
              rw [← hs.1]; exact hlk
            obtain ⟨params, hcode⟩ := Spec.lookupCode_some' hlkX
            have hbody_ne := hC f hp.1 params body rs hcode
            have hlt : (callEntryStateHOLFinite s callee).clock < k := by simp [callEntryStateHOLFinite]; omega
            cases hc : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
            | mk r1 t1 =>
              dsimp only
              cases r1 with
              | none => simp
              | some rv =>
                cases rv with
                | returned w =>
                  dsimp only
                  split
                  · have ht1c : t1.clock ≤ k := by
                      have := evaluateHOLFiniteState_clock_le (callEntryStateHOLFinite s callee) body; rw [hc] at this
                      simp [callEntryStateHOLFinite] at this; omega
                    have ht1x : InCtx t1 guestCtx := by have := inCtx_eval (s := callEntryStateHOLFinite s callee) hs body; rw [hc] at this; exact this
                    exact noEvmErr_step hC ih b (setVarHOLFinite x w { t1 with locals := s.locals }) ht1c ht1x hp.2 v
                  · simp
                | exception eid ev =>
                  have := ih _ hlt body (callEntryStateHOLFinite s callee) le_rfl hs hbody_ne v
                  rw [hc] at this; exact this
                | _ => simp
  | .call ret f args, s, hclk, hs, hp, v => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · simp
      · rename_i vs hvs
        split
        · simp
        · rename_i body callee rs hlk
          split
          · simp
          · rename_i hclk0
            have hlkX : PanSemStateFiniteExact.lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) := by
              rw [← hs.1]; exact hlk
            obtain ⟨params, hcode⟩ := Spec.lookupCode_some' hlkX
            have hfS : S.contains f = true := by
              cases ret with
              | none => exact hp
              | some p => rcases p with ⟨_, hdl⟩; cases hdl with | none => exact hp | some _ => exact (Bool.and_eq_true _ _ |>.mp hp).1
            have hbody_ne := hC f hfS params body rs hcode
            have hlt : (callEntryStateHOLFinite s callee).clock < k := by simp [callEntryStateHOLFinite]; omega
            cases hc : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
            | mk r1 t1 =>
              cases ret with
              | none =>
                cases r1 with
                | none => simp
                | some rv =>
                  cases rv with
                  | returned _ => dsimp only; split <;> simp
                  | exception eid ev =>
                    have := ih _ hlt body (callEntryStateHOLFinite s callee) le_rfl hs hbody_ne v
                    rw [hc] at this; exact this
                  | _ => simp
              | some p =>
                rcases p with ⟨dst, hdl⟩
                cases r1 with
                | none => simp
                | some rv =>
                  cases rv with
                  | returned w =>
                    dsimp only
                    split
                    · cases dst with
                      | none => simp
                      | some d => rcases d with ⟨vk, vn⟩; dsimp only; split <;> simp
                    · simp
                  | exception eid ev =>
                    have hne_body := ih _ hlt body (callEntryStateHOLFinite s callee) le_rfl hs hbody_ne v
                    rw [hc] at hne_body
                    cases hdl with
                    | none => exact hne_body
                    | some htriple =>
                      rcases htriple with ⟨hid, hv, hprog⟩
                      have hh_ne : noEvmErrB S hprog = true := (Bool.and_eq_true _ _ |>.mp hp).2
                      dsimp only
                      split
                      · split
                        · split
                          · have ht1c : t1.clock ≤ (callEntryStateHOLFinite s callee).clock := by
                              have := evaluateHOLFiniteState_clock_le (callEntryStateHOLFinite s callee) body; rw [hc] at this; exact this
                            have ht1x : InCtx t1 guestCtx := by have := inCtx_eval (s := callEntryStateHOLFinite s callee) hs body; rw [hc] at this; exact this
                            exact ih _ hlt hprog (setVarHOLFinite hv ev { t1 with locals := s.locals }) ht1c ht1x hh_ne v
                          · simp
                        · simp
                      · exact hne_body
                  | _ => simp

theorem noEvmErr_sound {S : List MlS} (hC : NoEvmClosed S guestCtx.code.lookup) :
    ∀ k (p : ProgHOL 64) (s : State σ), s.clock ≤ k → InCtx s guestCtx →
      noEvmErrB S p = true → ∀ v, (evaluateHOLFiniteState s p).1 ≠ some (.exception nmEvmErr v) := by
  intro k
  induction k using Nat.strongRecOn with
  | ind k ih => exact noEvmErr_step hC ih

theorem funSpec_noEvmErr {S : List MlS} (hC : NoEvmClosed S guestCode) {f : MlS}
    (hf : S.contains f = true) :
    FunSpec σ guestCtx f (fun _ _ r _ => ∀ v, r ≠ .exception nmEvmErr v) := by
  intro vs body callee rs hl s hs _ r hr v heq
  subst heq
  have hC' : NoEvmClosed S guestCtx.code.lookup := by rw [guestCtx_code]; exact hC
  obtain ⟨params, hcode⟩ := Spec.lookupCode_some' hl
  exact noEvmErr_sound hC' s.clock body s le_rfl hs (hC' f hf params body rs hcode) v hr

def noEvmEntries : EntryList := [
  fnEntry Guest.Software.guestFn_jset, fnEntry Guest.Software.guestFn_htab_new, fnEntry Guest.Software.guestFn_get_pre_state_account_optional, fnEntry Guest.Software.guestFn_get_account_optional,
  fnEntry Guest.Software.guestFn_set_storage, fnEntry Guest.Software.guestFn_sk_make, fnEntry Guest.Software.guestFn_get_storage, fnEntry Guest.Software.guestFn_bswap64,
  fnEntry Guest.Software.guestFn_u256_from_be, fnEntry Guest.Software.guestFn_node_new_ext, fnEntry Guest.Software.guestFn_node_new_hashed, fnEntry Guest.Software.guestFn__resolve_step,
  fnEntry Guest.Software.guestFn_node_new_branch, fnEntry Guest.Software.guestFn_node_new_leaf, fnEntry Guest.Software.guestFn_compact_to_nibbles, fnEntry Guest.Software.guestFn__decode_step,
  fnEntry Guest.Software.guestFn__decode_witness_node_body, fnEntry Guest.Software.guestFn__decode_witness_node_mpt, fnEntry Guest.Software.guestFn__decode_witness_node, fnEntry Guest.Software.guestFn_nodedb_lookup,
  fnEntry Guest.Software.guestFn_decode_witness_to_mpt, fnEntry Guest.Software.guestFn_ws_storage_trie, fnEntry Guest.Software.guestFn_rlp_item_total_unchecked, fnEntry Guest.Software.guestFn_rlp_list_to_slices,
  fnEntry Guest.Software.guestFn_scratch_release, fnEntry Guest.Software.guestFn_scratch_alloc, fnEntry Guest.Software.guestFn__rlp_validate_items_body, fnEntry Guest.Software.guestFn_scratch_mark,
  fnEntry Guest.Software.guestFn_rlp_validate_items, fnEntry Guest.Software.guestFn_rlp_item_header, fnEntry Guest.Software.guestFn_rlp_item_total, fnEntry Guest.Software.guestFn_rlp_list_count,
  fnEntry Guest.Software.guestFn_rlp_read_length, fnEntry Guest.Software.guestFn_rlp_fail, fnEntry Guest.Software.guestFn_rlp_item, fnEntry Guest.Software.guestFn_rlp_decode_fully,
  fnEntry Guest.Software.guestFn_decode_account_from_leaf, fnEntry Guest.Software.guestFn_heap_release, fnEntry Guest.Software.guestFn_mpt_fail, fnEntry Guest.Software.guestFn_trie_walk,
  fnEntry Guest.Software.guestFn_key_to_nibbles, fnEntry Guest.Software.guestFn_trie_lookup, fnEntry Guest.Software.guestFn_keccak_f1600, fnEntry Guest.Software.guestFn_keccak_absorb_block,
  fnEntry Guest.Software.guestFn_memzero, fnEntry Guest.Software.guestFn_keccak256, fnEntry Guest.Software.guestFn_heap_mark, fnEntry Guest.Software.guestFn_ws_account_leaf,
  fnEntry Guest.Software.guestFn_ws_get_account_optional, fnEntry Guest.Software.guestFn_ws_storage_root_of, fnEntry Guest.Software.guestFn_ws_get_storage, fnEntry Guest.Software.guestFn_htab_new_internal,
  fnEntry Guest.Software.guestFn_htab_first_diff, fnEntry Guest.Software.guestFn_memcpy, fnEntry Guest.Software.guestFn_trap_with, fnEntry Guest.Software.guestFn_alloc,
  fnEntry Guest.Software.guestFn_htab_grow, fnEntry Guest.Software.guestFn_htab_new_node, fnEntry Guest.Software.guestFn_htab_new_leaf, fnEntry Guest.Software.guestFn_htab_set,
  fnEntry Guest.Software.guestFn_record_pre_state_read, fnEntry Guest.Software.guestFn_htab_get, fnEntry Guest.Software.guestFn_stor_lookup, fnEntry Guest.Software.guestFn_memeq,
  fnEntry Guest.Software.guestFn_htab_find_leaf, fnEntry Guest.Software.guestFn_htab_has, fnEntry Guest.Software.guestFn_get_storage_original
]
def noEvmNames : List MlS := noEvmEntries.map Prod.fst
theorem noEvmEntries_valid : ∀ e ∈ noEvmEntries, guestCode e.1 = some e.2 := by
  intro e he
  simp only [noEvmEntries, List.mem_cons, List.not_mem_nil, or_false] at he
  rcases he with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 356) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 128) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 372) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 374) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 388) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 360) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 378) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 23) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 86) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 257) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 255) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 260) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 258) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 256) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 249) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 261) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 262) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 263) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 264) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 254) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 265) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 368) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 114) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 115) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 15) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 13) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 110) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 14) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 111) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 109) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 112) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 113) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 106) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 105) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 107) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 108) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 293) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 9) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 246) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 266) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 248) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 267) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 101) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 102) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 17) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 103) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 8) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 365) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 366) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 367) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 369) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 136) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 130) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 16) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 3) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 7) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 137) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 134) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 135) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 138) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 364) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 132) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 377) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 18) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 131) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 133) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 379) (by decide)) ⟨_, rfl⟩

theorem noEvmClosed_storage : NoEvmClosed noEvmNames guestCode :=
  noEvmClosed_of_entries noEvmEntries_valid (by decide_cbv)

theorem noEvm_gso : FunSpec σ guestCtx (nm "get_storage_original") (fun _ _ r _ => ∀ v, r ≠ .exception nmEvmErr v) :=
  funSpec_noEvmErr noEvmClosed_storage (by decide_cbv)

theorem noEvm_gs : FunSpec σ guestCtx (nm "get_storage") (fun _ _ r _ => ∀ v, r ≠ .exception nmEvmErr v) :=
  funSpec_noEvmErr noEvmClosed_storage (by decide_cbv)

theorem noEvm_setStorage : FunSpec σ guestCtx (nm "set_storage") (fun _ _ r _ => ∀ v, r ≠ .exception nmEvmErr v) :=
  funSpec_noEvmErr noEvmClosed_storage (by decide_cbv)

/-! ### 2b. Syntactic `hpMonoB` checker (`alloc` is the ONLY `heap_ptr` writer; `frame_mem_ptr` never written) -/

/-- Well-formed allocator-global state: all three pointers are words, and `heap_ptr ≤ heapEnd`. -/
def HpState (s : State σ) : Prop :=
  ∃ a b c : BitVec 64, gword s MemSafe.gHeap = some a ∧ gword s MemSafe.gFrame = some b ∧
    gword s MemSafe.gScratch = some c ∧ a.toNat ≤ MemSafe.heapEnd

theorem hpState_of_ptrs {s : State σ} {p : Ptrs} (hp : ptrsOf s = some p) (hle : p.hp ≤ MemSafe.heapEnd) :
    HpState s := by
  obtain ⟨a, b, c, ha, hb, hc, rfl⟩ := AllocImpl.ptrsOf_some hp
  exact ⟨a, b, c, ha, hb, hc, hle⟩

theorem hpState_of_G {H : Hooks σ} {Γ : Gam} {s : State σ} (hG : G guestC H Γ s) : HpState s := by
  obtain ⟨p, hp, hord, -⟩ := hG
  exact hpState_of_ptrs hp hord.2.1

theorem hpState_ptrs {s : State σ} (h : HpState s) :
    ∃ p : Ptrs, ptrsOf s = some p ∧ p.hp ≤ MemSafe.heapEnd := by
  obtain ⟨a, b, c, ha, hb, hc, hle⟩ := h
  refine ⟨⟨a.toNat, b.toNat, c.toNat⟩, ?_, hle⟩
  unfold ptrsOf; rw [ha, hb, hc]

theorem hpOf_congr_glob {s t : State σ} (hg : t.globals = s.globals) : hpOf t = hpOf s := by
  unfold hpOf; rw [Frames.ptrsOf_congr hg]

theorem hpState_congr_glob {s t : State σ} (hg : t.globals = s.globals) (h : HpState s) : HpState t := by
  obtain ⟨a, b, c, ha, hb, hc, hle⟩ := h
  exact ⟨a, b, c, by unfold gword at ha ⊢; rw [hg]; exact ha,
    by unfold gword at hb ⊢; rw [hg]; exact hb,
    by unfold gword at hc ⊢; rw [hg]; exact hc, hle⟩

/-- `alloc` preserves `HpState` and only moves `heap_ptr` upward (without needing `p.Ordered` on `frame`/`scratch`!). -/
theorem alloc_hpState :
    FunSpec σ guestCtx (nm "alloc") (fun _ s r t =>
      Good (some r) → HpState s → HpState t ∧ hpOf s ≤ hpOf t) := by
  intro vs body callee rs hl s0 hs hloc r hr hg hHp
  have hcode : guestCtx.code.lookup (nm "alloc") = some ([(nm "n", .one)], AllocImpl.heapAllocBody, .one) := by
    rw [guestCtx_code]; exact AllocImpl.code_alloc
  obtain ⟨rfl, -, A, rfl, hsa, hla⟩ := Spec.lookupCode_one hcode hl
  obtain ⟨N, rfl⟩ := val_of_shapeEq_one hsa
  have hn : s0.locals.lookup (nm "n") = some (.val (.word N)) := by rw [hloc]; exact hla
  obtain ⟨a, b, c, ha, hb, hc, hale⟩ := hHp
  have hp0 : ptrsOf s0 = some ⟨a.toNat, b.toNat, c.toNat⟩ := by unfold ptrsOf; rw [ha, hb, hc]
  have hH : HoareG σ guestCtx (fun t => t = s0) AllocImpl.heapAllocBody
      (fun ro t => ∀ r', ro = some r' → HpState t ∧ hpOf s0 ≤ hpOf t) := by
    refine AllocImpl.hoareG_allocSkel guestCtx_code (AllocImpl.lookup_of_gword ha)
      (fun r' t _ _ hg' _ _ => ⟨hpState_congr_glob hg' ⟨a, b, c, ha, hb, hc, hale⟩, by
        unfold hpOf; rw [Frames.ptrsOf_congr hg']⟩) ?_
    intro Qw v t hc1 hw hc2 _ _ hG1 hG2 r' _
    have hp1 : (setVarHOLFinite (nm "p") (.val (.word a)) s0).locals.lookup (nm "p") =
        some (.val (.word a)) := lk_set_self _ _ _
    have hn1 : (setVarHOLFinite (nm "p") (.val (.word a)) s0).locals.lookup (nm "n") =
        some (.val (.word N)) := by rw [lk_set_ne _ _ (by decide)]; exact hn
    obtain ⟨x, y, hx, hy, hxy⟩ := Spec.cmp_false hc1
    rw [ev_sub2 (ev_cw _ _) (ev_lw hp1)] at hx
    rw [ev_lw hn1] at hy
    obtain rfl := AllocImpl.word_inj hx
    obtain rfl := AllocImpl.word_inj hy
    have h1 := Wit.DecFast.lower_false_le hxy
    rw [AllocImpl.ev_roundUp hp1 hn1] at hw
    have hQ := AllocImpl.mask8_toNat (a + (N + BitVec.ofNat 64 7))
    rw [AllocImpl.word_inj hw] at hQ
    obtain ⟨x2, y2, hx2, hy2, hxy2⟩ := Spec.cmp_false hc2
    rw [ev_cw] at hx2
    rw [ev_lw (lk_set_self _ _ _)] at hy2
    obtain rfl := AllocImpl.word_inj hx2
    obtain rfl := AllocImpl.word_inj hy2
    have h2 := Wit.DecFast.lower_false_le hxy2
    have hE64 : MemSafe.heapEnd + 7 < 2 ^ 64 := by decide
    have hEtn : (BitVec.ofNat 64 MemSafe.heapEnd).toNat = MemSafe.heapEnd := by
      rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
    have hsub : (BitVec.ofNat 64 MemSafe.heapEnd - a).toNat = MemSafe.heapEnd - a.toNat := by
      rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def, hEtn]; exact hale), hEtn]
    change N.toNat ≤ (BitVec.ofNat 64 MemSafe.heapEnd - a).toNat at h1
    change Qw.toNat ≤ (BitVec.ofNat 64 MemSafe.heapEnd).toNat at h2
    rw [hsub] at h1
    rw [hEtn] at h2
    have haN : (a + (N + BitVec.ofNat 64 7)).toNat = a.toNat + N.toNat + 7 := by
      have h7 : (BitVec.ofNat 64 7).toNat = 7 := by decide
      have hN7 : (N + BitVec.ofNat 64 7).toNat = N.toNat + 7 := by
        rw [BitVec.toNat_add, h7, Nat.mod_eq_of_lt (by omega)]
      rw [BitVec.toNat_add, hN7, Nat.mod_eq_of_lt (by omega)]
      omega
    rw [haN] at hQ
    have haQw : a.toNat ≤ Qw.toNat := by omega
    have hta : gword t MemSafe.gHeap = some Qw := by
      unfold gword; rw [hG1]
    have htb : gword t MemSafe.gFrame = some b := by
      unfold gword at hb ⊢; rw [hG2 MemSafe.gFrame (by decide)]; exact hb
    have htc : gword t MemSafe.gScratch = some c := by
      unfold gword at hc ⊢; rw [hG2 MemSafe.gScratch (by decide)]; exact hc
    have hpt : ptrsOf t = some ⟨Qw.toNat, b.toNat, c.toNat⟩ := by unfold ptrsOf; rw [hta, htb, htc]
    exact ⟨⟨Qw, b, c, hta, htb, htc, h2⟩, by rw [hpOf_of hp0, hpOf_of hpt]; exact haQw⟩
  have hres := hH s0 hs rfl (by rw [hr]; exact hg)
  rw [hr] at hres
  exact hres r rfl

theorem hpState_of_ptrs_eq {s t : State σ} (heq : ptrsOf t = ptrsOf s) (h : HpState s) :
    HpState t ∧ hpOf s = hpOf t := by
  obtain ⟨p, hp, hle⟩ := hpState_ptrs h
  have hpt : ptrsOf t = some p := heq.trans hp
  exact ⟨hpState_of_ptrs hpt hle, by rw [hpOf_of hp, hpOf_of hpt]⟩

/-- `ws_account_leaf` preserves `HpState` and `hpOf s ≤ hpOf t` on ALL `Good` results (returns & exceptions):
`heap_mark` reads `H0`, `alloc(32)` advances `heap_ptr`, `keccak256` and `trie_lookup` preserve `ptrsOf`,
and `heap_release(mark)` restores `heap_ptr` to `H0`. -/
theorem ws_account_leaf_hpState :
    FunSpec σ guestCtx (nm "ws_account_leaf") (fun _ s r t =>
      Good (some r) → HpState s → HpState t ∧ hpOf s ≤ hpOf t) := by
  intro vs body callee rs hl s0 hs0 hloc r hr hg hHp0
  have hcode : guestCtx.code.lookup (nm "ws_account_leaf") =
      some ([(nm "addr", .one)], MemSafe.Loc.leafBody, .comb [.one, .one, .one]) := by
    rw [guestCtx_code]; exact MemSafe.Loc.code_ws_account_leaf
  obtain ⟨rfl, -, A, rfl, -, -⟩ := Spec.lookupCode_one hcode hl
  obtain ⟨H0, F0, S0, hgH, hgF, hgS, hH0le⟩ := hHp0
  have hp0 : ptrsOf s0 = some ⟨H0.toNat, F0.toNat, S0.toNat⟩ := by unfold ptrsOf; rw [hgH, hgF, hgS]
  have hH0_hp : hpOf s0 = H0.toNat := hpOf_of hp0
  have hg_ev : Good (evaluateHOLFiniteState s0 MemSafe.Loc.leafBody).1 := by rw [hr]; exact hg
  suffices H : HpState (evaluateHOLFiniteState s0 MemSafe.Loc.leafBody).2 ∧
      hpOf s0 ≤ hpOf (evaluateHOLFiniteState s0 MemSafe.Loc.leafBody).2 from H
  -- Unfold `leafBody` step by step!
  revert hg_ev
  unfold MemSafe.Loc.leafBody
  -- Step 1: `mark = heap_mark()`
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split; · intro hg; exact absurd rfl hg.2
  rename_i vs1 hvs1
  split; · intro hg; exact absurd rfl hg.2
  rename_i b1 c1 r1 hlk1
  split; · intro hg; exact absurd rfl hg.1
  have hlk1X : lookupCodeHOLFinite guestCtx.code.lookup (nm "heap_mark") vs1 = some (b1, c1, r1) := by
    rw [← hs0.1]; exact hlk1
  have hvs1_nil : vs1 = [] := by
    change evs s0 [] = some vs1 at hvs1
    rw [evs_nil] at hvs1; exact (Option.some.inj hvs1).symm
  cases hc1 : evaluateHOLFiniteState (callEntryStateHOLFinite s0 c1) b1 with
  | mk res1 st1 =>
    dsimp only
    cases res1 with
    | none => intro hg; exact absurd rfl hg.2
    | some rv1 =>
      have hmk := MemSafe.markSpec'_heap_mark (σ := σ) guestCtx_code vs1 b1 c1 r1 hlk1X
        (callEntryStateHOLFinite s0 c1) hs0 rfl rv1 (by rw [hc1])
      rw [hc1] at hmk; dsimp only at hmk
      cases rv1 with
      | returned v1 =>
        dsimp only; split; swap; · intro hg; exact absurd rfl hg.2
        obtain ⟨-, hgl1, hv1⟩ := hmk (by simp [Good]) hvs1_nil
        have hv1eq : v1 = .val (.word H0) := MemSafe.mark_val_word (hv1 v1 rfl) hgH
        subst hv1eq
        set u1 := setVarHOLFinite (nm "mark") (.val (.word H0)) { st1 with locals := s0.locals }
        have hu1_ctx : InCtx u1 guestCtx := by
          have := inCtx_eval (s := callEntryStateHOLFinite s0 c1) hs0 b1; rw [hc1] at this; exact this
        have hu1_glob : u1.globals = s0.globals := hgl1
        have hu1_hp : HpState u1 := hpState_congr_glob hu1_glob ⟨H0, F0, S0, hgH, hgF, hgS, hH0le⟩
        have hu1_hpOf : hpOf u1 = hpOf s0 := hpOf_congr_glob hu1_glob
        -- Step 2: `h = alloc(32)`
        rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        split; · intro hg; exact absurd rfl hg.2
        rename_i vs2 hvs2
        split; · intro hg; exact absurd rfl hg.2
        rename_i b2 c2 r2 hlk2
        split; · intro hg; exact absurd rfl hg.1
        have hlk2X : lookupCodeHOLFinite guestCtx.code.lookup (nm "alloc") vs2 = some (b2, c2, r2) := by
          rw [← hu1_ctx.1]; exact hlk2
        cases hc2 : evaluateHOLFiniteState (callEntryStateHOLFinite u1 c2) b2 with
        | mk res2 st2 =>
          dsimp only
          cases res2 with
          | none => intro hg; exact absurd rfl hg.2
          | some rv2 =>
            have hal := alloc_hpState vs2 b2 c2 r2 hlk2X (callEntryStateHOLFinite u1 c2) hu1_ctx rfl rv2 (by rw [hc2])
            rw [hc2] at hal; dsimp only at hal
            cases rv2 with
            | returned v2 =>
              dsimp only; split; swap; · intro hg; exact absurd rfl hg.2
              obtain ⟨hHp2, hle2⟩ := hal (by simp [Good]) hu1_hp
              set u2 := setVarHOLFinite (nm "h") v2 { st2 with locals := u1.locals }
              have hu2_ctx : InCtx u2 guestCtx := by
                have := inCtx_eval (s := callEntryStateHOLFinite u1 c2) hu1_ctx b2; rw [hc2] at this; exact this
              have hu2_hp : HpState u2 := hpState_congr_glob rfl hHp2
              have hu2_hpOf : hpOf s0 ≤ hpOf u2 := by rw [← hu1_hpOf]; exact hle2
              have hmark2 : u2.locals.lookup (nm "mark") = some (.val (.word H0)) := by
                rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
              -- Step 3: `keccak256(addr, 20, h)`
              rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
              cases hc3 : evaluateHOLFiniteState u2 (callD (nm "keccak256") [lv (nm "addr"), cw 20, lv (nm "h")]) with
              | mk res3 st3 =>
                dsimp only
                have hkec : ∀ g3 : Good res3, ptrsOf st3 = ptrsOf u2 ∧ (res3 = none → st3.locals = u2.locals) := by
                  intro g3
                  unfold callD at hc3
                  rw [evaluateHOLFiniteState_eq_evaluate_def] at hc3; dsimp only at hc3
                  split at hc3; · cases hc3; exact absurd rfl g3.2
                  rename_i vs3 hvs3
                  split at hc3; · cases hc3; exact absurd rfl g3.2
                  rename_i b3 c3 r3 hlk3
                  split at hc3; · cases hc3; exact absurd rfl g3.1
                  have hlk3X : lookupCodeHOLFinite guestCtx.code.lookup (nm "keccak256") vs3 = some (b3, c3, r3) := by
                    rw [← hu2_ctx.1]; exact hlk3
                  cases h3e : evaluateHOLFiniteState (callEntryStateHOLFinite u2 c3) b3 with
                  | mk rr3 tt3 =>
                    rw [h3e] at hc3; try dsimp only at hc3
                    cases rr3 with
                    | none => cases hc3; exact absurd rfl g3.2
                    | some rv3 =>
                      have hkp3 := MemSafe.Loc.keccak_keep (σ := σ) guestCtx_code vs3 b3 c3 r3 hlk3X
                        (callEntryStateHOLFinite u2 c3) hu2_ctx rfl rv3 (by rw [h3e])
                      rw [h3e] at hkp3; dsimp only at hkp3
                      cases rv3 with
                      | returned _ =>
                        dsimp only at hc3; split at hc3
                        · cases hc3; exact ⟨hkp3, fun _ => rfl⟩
                        · cases hc3; exact absurd rfl g3.2
                      | exception _ _ | finalFfi _ => cases hc3; exact ⟨hkp3, fun h => by cases h⟩
                      | timeOut => cases hc3; exact absurd rfl g3.1
                      | error | «break» | «continue» => cases hc3; exact absurd rfl g3.2
                cases res3 with
                | some rv3 =>
                  intro hg3
                  have ⟨hpt3, _⟩ := hkec hg3
                  have ⟨hHp3, heq3⟩ := hpState_of_ptrs_eq hpt3 hu2_hp
                  exact ⟨hpState_congr_glob rfl hHp3, by
                    calc hpOf s0 ≤ hpOf u2 := hu2_hpOf
                      _ = hpOf st3 := heq3
                      _ = _ := (hpOf_congr_glob rfl).symm⟩
                | none =>
                  have ⟨hpt3, hloc3⟩ := hkec (by simp [Good])
                  have ⟨hHp3, heq3⟩ := hpState_of_ptrs_eq hpt3 hu2_hp
                  have hst3_ctx : InCtx st3 guestCtx := by
                    have := inCtx_eval hu2_ctx (callD (nm "keccak256") [lv (nm "addr"), cw 20, lv (nm "h")]); rw [hc3] at this; exact this
                  have hmark3 : st3.locals.lookup (nm "mark") = some (.val (.word H0)) := by
                    rw [hloc3 rfl]; exact hmark2
                  -- Step 4: `r = trie_lookup(...)`
                  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
                  split; · intro hg; exact absurd rfl hg.2
                  rename_i vs4 hvs4
                  split; · intro hg; exact absurd rfl hg.2
                  rename_i b4 c4 r4 hlk4
                  split; · intro hg; exact absurd rfl hg.1
                  have hlk4X : lookupCodeHOLFinite guestCtx.code.lookup (nm "trie_lookup") vs4 = some (b4, c4, r4) := by
                    rw [← hst3_ctx.1]; exact hlk4
                  cases hc4 : evaluateHOLFiniteState (callEntryStateHOLFinite st3 c4) b4 with
                  | mk res4 st4 =>
                    dsimp only
                    cases res4 with
                    | none => intro hg; exact absurd rfl hg.2
                    | some rv4 =>
                      have hkp4 := MemSafe.Loc.tl_keep (σ := σ) guestCtx_code vs4 b4 c4 r4 hlk4X
                        (callEntryStateHOLFinite st3 c4) hst3_ctx rfl rv4 (by rw [hc4])
                      rw [hc4] at hkp4; dsimp only at hkp4
                      have ⟨hHp4, heq4⟩ := hpState_of_ptrs_eq hkp4 hHp3
                      cases rv4 with
                      | returned v4 =>
                        dsimp only; split; swap; · intro hg; exact absurd rfl hg.2
                        set u4 := setVarHOLFinite (nm "r") v4 { st4 with locals := st3.locals }
                        have hu4_ctx : InCtx u4 guestCtx := by
                          have := inCtx_eval (s := callEntryStateHOLFinite st3 c4) hst3_ctx b4; rw [hc4] at this; exact this
                        have hu4_hp : HpState u4 := hpState_congr_glob rfl hHp4
                        have hmark4 : u4.locals.lookup (nm "mark") = some (.val (.word H0)) := by
                          rw [lk_set_ne _ _ (by decide)]; exact hmark3
                        -- Step 5: `heap_release(mark); return r`
                        rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
                        cases hc5 : evaluateHOLFiniteState u4 (callD (nm "heap_release") [lv (nm "mark")]) with
                        | mk res5 st5 =>
                          dsimp only
                          have hrel : ∀ g5 : Good res5, HpState st5 ∧ hpOf s0 ≤ hpOf st5 := by
                            intro g5
                            unfold callD at hc5
                            rw [evaluateHOLFiniteState_eq_evaluate_def] at hc5; dsimp only at hc5
                            split at hc5; · cases hc5; exact absurd rfl g5.2
                            rename_i vs5 hvs5
                            have hvs5_eq : vs5 = [.val (.word H0)] := by
                              have h0 : evs u4 [lv (nm "mark")] = some [.val (.word H0)] :=
                                evs_cons (ev_lw hmark4) evs_nil
                              change evs u4 [lv (nm "mark")] = some vs5 at hvs5
                              rw [h0] at hvs5; exact (Option.some.inj hvs5).symm
                            subst hvs5_eq
                            split at hc5; · cases hc5; exact absurd rfl g5.2
                            rename_i b5 c5 r5 hlk5
                            split at hc5; · cases hc5; exact absurd rfl g5.1
                            have hlk5X : lookupCodeHOLFinite guestCtx.code.lookup (nm "heap_release") [.val (.word H0)] = some (b5, c5, r5) := by
                              rw [← hu4_ctx.1]; exact hlk5
                            cases h5e : evaluateHOLFiniteState (callEntryStateHOLFinite u4 c5) b5 with
                            | mk rr5 tt5 =>
                              rw [h5e] at hc5; try dsimp only at hc5
                              cases rr5 with
                              | none => cases hc5; exact absurd rfl g5.2
                              | some rv5 =>
                                have hrl5 := MemSafe.releaseSpec_heap_release (σ := σ) guestCtx_code _ b5 c5 r5 hlk5X
                                  (callEntryStateHOLFinite u4 c5) hu4_ctx rfl rv5 (by rw [h5e])
                                rw [h5e] at hrl5; dsimp only at hrl5
                                obtain ⟨p4, hp4, _⟩ := hpState_ptrs hu4_hp
                                have hfin5 : Good (some rv5) → HpState tt5 ∧ hpOf s0 ≤ hpOf tt5 := by
                                  intro g5'
                                  obtain ⟨-, hw5, ho5⟩ := hrl5 g5' H0 rfl
                                  have hpt5 : ptrsOf tt5 = some (AllocImpl.setP p4 .heap H0.toNat) :=
                                    AllocImpl.ptrsOf_set (s := callEntryStateHOLFinite u4 c5) (t := tt5) (p := p4) hp4 .heap hw5 ho5
                                  exact ⟨hpState_of_ptrs hpt5 hH0le, by rw [hH0_hp, hpOf_of hpt5]; exact le_rfl⟩
                                cases rv5 with
                                | returned _ =>
                                  dsimp only at hc5; split at hc5
                                  · cases hc5; have h := hfin5 (by simp [Good]); exact ⟨hpState_congr_glob rfl h.1, h.2⟩
                                  · cases hc5; exact absurd rfl g5.2
                                | exception _ _ | finalFfi _ =>
                                  cases hc5; have h := hfin5 g5; exact ⟨hpState_congr_glob rfl h.1, h.2⟩
                                | timeOut => cases hc5; exact absurd rfl g5.1
                                | error | «break» | «continue» => cases hc5; exact absurd rfl g5.2
                          cases res5 with
                          | some rv5 =>
                            intro hg5; have h := hrel hg5
                            exact ⟨hpState_congr_glob rfl h.1, by
                              calc hpOf s0 ≤ hpOf st5 := h.2
                                _ = _ := (hpOf_congr_glob rfl).symm⟩
                          | none =>
                            have h5 := hrel (by simp [Good])
                            -- Step 6: `return r`
                            rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
                            split
                            · intro hg; exact absurd rfl hg.2
                            · split
                              · intro _; exact ⟨hpState_congr_glob rfl h5.1, by
                                  calc hpOf s0 ≤ hpOf st5 := h5.2
                                    _ = _ := (hpOf_congr_glob rfl).symm⟩
                              · intro hg; exact absurd rfl hg.2
                      | exception _ _ | finalFfi _ =>
                        intro _; exact ⟨hpState_congr_glob rfl hHp4, by
                          calc hpOf s0 ≤ hpOf u2 := hu2_hpOf
                            _ = hpOf st3 := heq3
                            _ = hpOf st4 := heq4
                            _ = _ := (hpOf_congr_glob rfl).symm⟩
                      | timeOut => intro hg; exact absurd rfl hg.1
                      | error | «break» | «continue» => intro hg; exact absurd rfl hg.2
            | exception _ _ | finalFfi _ =>
              intro hg2
              obtain ⟨hHp2, hle2⟩ := hal hg2 hu1_hp
              exact ⟨hpState_congr_glob rfl hHp2, by
                calc hpOf s0 = hpOf u1 := hu1_hpOf.symm
                  _ ≤ hpOf st2 := hle2
                  _ = _ := (hpOf_congr_glob rfl).symm⟩
            | timeOut => intro hg; exact absurd rfl hg.1
            | error | «break» | «continue» => intro hg; exact absurd rfl hg.2
      | exception _ _ | finalFfi _ =>
        intro hg1
        obtain ⟨-, hgl1, -⟩ := hmk hg1 hvs1_nil
        have hglob : st1.globals = s0.globals := hgl1
        exact ⟨hpState_congr_glob hglob ⟨H0, F0, S0, hgH, hgF, hgS, hH0le⟩,
          le_of_eq (hpOf_congr_glob (t := st1.emptyLocalsHOLFinite) (s := s0) hglob).symm⟩
      | timeOut => intro hg; exact absurd rfl hg.1
      | error | «break» | «continue» => intro hg; exact absurd rfl hg.2

/-- Return/assign destination does not overwrite `MemSafe.gHeap` or `MemSafe.gFrame`. -/
def dstOk : Option (VarKind × MlS) → Bool
  | some (VarKind.global, g) => (g != MemSafe.gHeap) && (g != MemSafe.gFrame)
  | _ => true

/-- Program never writes `gHeap` or `gFrame` directly, and only calls functions in `S`, `alloc`, or `ws_account_leaf`. -/
def hpMonoB (S : List MlS) : ProgHOL 64 → Bool
  | .assign vk g _ => dstOk (some (vk, g))
  | .shMemLoad _ vk g _ => dstOk (some (vk, g))
  | .seq a b => hpMonoB S a && hpMonoB S b
  | .ite _ a b => hpMonoB S a && hpMonoB S b
  | .while _ b => hpMonoB S b
  | .dec _ _ _ b => hpMonoB S b
  | .decCall _ _ f _ k => (f == nm "alloc" || f == nm "ws_account_leaf" || S.contains f) && hpMonoB S k
  | .call (some (dst, some (_, _, h))) f _ => dstOk dst && (f == nm "alloc" || f == nm "ws_account_leaf" || S.contains f) && hpMonoB S h
  | .call (some (dst, none)) f _ => dstOk dst && (f == nm "alloc" || f == nm "ws_account_leaf" || S.contains f)
  | .call none f _ => f == nm "alloc" || f == nm "ws_account_leaf" || S.contains f
  | _ => true

def HpMonoClosed (S : List MlS) (code : MlS → Option (List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL)) : Prop :=
  ∀ f, S.contains f = true → f ≠ nm "alloc" → f ≠ nm "ws_account_leaf" → ∀ params body rs, code f = some (params, body, rs) →
    hpMonoB S body = true

theorem hpMonoClosed_of_entries {entries : EntryList}
    (hvalid : ∀ e ∈ entries, guestCode e.1 = some e.2)
    (hall : entries.all (fun e => hpMonoB (entries.map Prod.fst) e.2.2.1) = true) :
    HpMonoClosed (entries.map Prod.fst) guestCode := by
  intro f hf _ _ params body rs hcode
  obtain ⟨e, he, rfl⟩ := List.mem_map.mp (List.contains_iff_mem.mp hf)
  have he_valid := hvalid e he
  rw [hcode] at he_valid
  have heq : e.2 = (params, body, rs) := Option.some.inj he_valid.symm
  have hchk := List.all_eq_true.mp hall e he
  rw [heq] at hchk; exact hchk

private theorem val_of_shapeEq_one' {v : ValueHOL 64} (h : shapeEqHOL (shapeOfHOLExact v) .one = true) :
    ∃ w : BitVec 64, v = .val (.word w) := by
  cases v with
  | val wl =>
    cases wl with
    | word w => exact ⟨w, rfl⟩
  | _ => simp [shapeOfHOLExact, shapeEqHOL] at h

private theorem gword_setGlobal_ne {s : State σ} {g g' : MlS} {v : ValueHOL 64} (hne : g ≠ g') :
    gword (setKvarHOLFinite .global g v s) g' = gword s g' := by
  unfold gword
  have h : (setKvarHOLFinite .global g v s).globals.lookup g' = s.globals.lookup g' :=
    lookup_update_ne _ _ hne
  rw [h]

private theorem gword_setGlobal_self_word {s : State σ} {g : MlS} {w : BitVec 64} :
    gword (setKvarHOLFinite .global g (.val (.word w)) s) g = some w := by
  unfold gword
  have h : (setKvarHOLFinite .global g (.val (.word w)) s).globals.lookup g = some (.val (.word w)) :=
    lookup_update_self _ _ _
  rw [h]

private theorem hpState_setKvar_word {s : State σ} {vk : VarKind} {g : MlS} {w : BitVec 64}
    (hHp : HpState s) (hdst : dstOk (some (vk, g)) = true) :
    HpState (setKvarHOLFinite vk g (.val (.word w)) s) ∧
      hpOf s ≤ hpOf (setKvarHOLFinite vk g (.val (.word w)) s) := by
  cases vk with
  | «local» => exact ⟨hpState_congr_glob rfl hHp, le_rfl⟩
  | «global» =>
    simp only [dstOk, Bool.and_eq_true, bne_iff_ne, ne_eq] at hdst
    obtain ⟨a, b, c, ha, hb, hc, hale⟩ := hHp
    have hga : gword (setKvarHOLFinite .global g (.val (.word w)) s) MemSafe.gHeap = some a := by
      rw [gword_setGlobal_ne hdst.1]; exact ha
    have hgb : gword (setKvarHOLFinite .global g (.val (.word w)) s) MemSafe.gFrame = some b := by
      rw [gword_setGlobal_ne hdst.2]; exact hb
    have hgc : ∃ c' : BitVec 64, gword (setKvarHOLFinite .global g (.val (.word w)) s) MemSafe.gScratch = some c' := by
      by_cases hgs : g = MemSafe.gScratch
      · subst hgs; exact ⟨w, gword_setGlobal_self_word⟩
      · exact ⟨c, by rw [gword_setGlobal_ne hgs]; exact hc⟩
    obtain ⟨c', hc'⟩ := hgc
    have hp0 : ptrsOf s = some ⟨a.toNat, b.toNat, c.toNat⟩ := by unfold ptrsOf; rw [ha, hb, hc]
    have hp1 : ptrsOf (setKvarHOLFinite .global g (.val (.word w)) s) = some ⟨a.toNat, b.toNat, c'.toNat⟩ := by
      unfold ptrsOf; rw [hga, hgb, hc']
    exact ⟨⟨a, b, c', hga, hgb, hc', hale⟩, by rw [hpOf_of hp0, hpOf_of hp1]⟩

private theorem hpState_setKvarFfi_word {s : State σ} {vk : VarKind} {g : MlS} {w : BitVec 64}
    {nf : HolFfiState σ} (hHp : HpState s) (hdst : dstOk (some (vk, g)) = true) :
    HpState (setKvarFfiHOLFinite vk g (.val (.word w)) s nf) ∧
      hpOf s ≤ hpOf (setKvarFfiHOLFinite vk g (.val (.word w)) s nf) := by
  have h1 := hpState_setKvar_word (w := w) hHp hdst
  have hglob : (setKvarFfiHOLFinite vk g (.val (.word w)) s nf).globals =
      (setKvarHOLFinite vk g (.val (.word w)) s).globals := by cases vk <;> rfl
  exact ⟨hpState_congr_glob hglob h1.1, by rw [hpOf_congr_glob hglob]; exact h1.2⟩

private theorem hpState_setGlobal {s : State σ} {g : MlS} {v : ValueHOL 64}
    (hHp : HpState s) (hneH : g ≠ MemSafe.gHeap) (hneF : g ≠ MemSafe.gFrame)
    (hval : isValidValueHOLFinite s .global g v = true) :
    HpState (setKvarHOLFinite .global g v s) ∧ hpOf s ≤ hpOf (setKvarHOLFinite .global g v s) := by
  obtain ⟨a, b, c, ha, hb, hc, hale⟩ := hHp
  have hga : gword (setKvarHOLFinite .global g v s) MemSafe.gHeap = some a := by
    rw [gword_setGlobal_ne hneH]; exact ha
  have hgb : gword (setKvarHOLFinite .global g v s) MemSafe.gFrame = some b := by
    rw [gword_setGlobal_ne hneF]; exact hb
  have hgc : ∃ c' : BitVec 64, gword (setKvarHOLFinite .global g v s) MemSafe.gScratch = some c' := by
    by_cases hgs : g = MemSafe.gScratch
    · subst hgs
      have hsh : shapeEqHOL (shapeOfHOLExact v) .one = true := by
        unfold isValidValueHOLFinite lookupKvarHOLFinite at hval
        dsimp only at hval
        rw [AllocImpl.lookup_of_gword hc] at hval
        simpa [shapeOfHOLExact] using hval
      obtain ⟨c', rfl⟩ := val_of_shapeEq_one' hsh
      exact ⟨c', gword_setGlobal_self_word⟩
    · exact ⟨c, by rw [gword_setGlobal_ne hgs]; exact hc⟩
  obtain ⟨c', hc'⟩ := hgc
  have hp0 : ptrsOf s = some ⟨a.toNat, b.toNat, c.toNat⟩ := by unfold ptrsOf; rw [ha, hb, hc]
  have hp1 : ptrsOf (setKvarHOLFinite .global g v s) = some ⟨a.toNat, b.toNat, c'.toNat⟩ := by
    unfold ptrsOf; rw [hga, hgb, hc']
  exact ⟨⟨a, b, c', hga, hgb, hc', hale⟩, by rw [hpOf_of hp0, hpOf_of hp1]⟩

private theorem hpState_setKvar {s : State σ} {vk : VarKind} {g : MlS} {v : ValueHOL 64}
    (hHp : HpState s) (hdst : dstOk (some (vk, g)) = true)
    (hval : isValidValueHOLFinite s vk g v = true) :
    HpState (setKvarHOLFinite vk g v s) ∧ hpOf s ≤ hpOf (setKvarHOLFinite vk g v s) := by
  cases vk with
  | «local» => exact ⟨hpState_congr_glob rfl hHp, le_rfl⟩
  | «global» =>
    simp only [dstOk, Bool.and_eq_true, bne_iff_ne, ne_eq] at hdst
    exact hpState_setGlobal hHp hdst.1 hdst.2 hval

private theorem hpState_setKvar_of_src {s t : State σ} {vk : VarKind} {g : MlS} {v : ValueHOL 64}
    (hHs : HpState s) (hHt : HpState t) (hdst : dstOk (some (vk, g)) = true)
    (hval : isValidValueHOLExact s.toExact vk g v = true) :
    HpState (setKvarHOLFinite vk g v t) ∧ hpOf t ≤ hpOf (setKvarHOLFinite vk g v t) := by
  cases vk with
  | «local» => exact ⟨hpState_congr_glob rfl hHt, le_rfl⟩
  | «global» =>
    simp only [dstOk, Bool.and_eq_true, bne_iff_ne, ne_eq] at hdst
    obtain ⟨a, b, c, ha, hb, hc, hale⟩ := hHt
    have hga : gword (setKvarHOLFinite .global g v t) MemSafe.gHeap = some a := by
      rw [gword_setGlobal_ne hdst.1]; exact ha
    have hgb : gword (setKvarHOLFinite .global g v t) MemSafe.gFrame = some b := by
      rw [gword_setGlobal_ne hdst.2]; exact hb
    have hgc : ∃ c' : BitVec 64, gword (setKvarHOLFinite .global g v t) MemSafe.gScratch = some c' := by
      by_cases hgs : g = MemSafe.gScratch
      · subst hgs
        obtain ⟨_, _, c0, _, _, hc0, _⟩ := hHs
        have hsh : shapeEqHOL (shapeOfHOLExact v) .one = true := by
          unfold isValidValueHOLExact lookupKvarHOLExact toExact at hval
          dsimp only at hval
          rw [AllocImpl.lookup_of_gword hc0] at hval
          simpa [shapeOfHOLExact] using hval
        obtain ⟨c', rfl⟩ := val_of_shapeEq_one' hsh
        exact ⟨c', gword_setGlobal_self_word⟩
      · exact ⟨c, by rw [gword_setGlobal_ne hgs]; exact hc⟩
    obtain ⟨c', hc'⟩ := hgc
    have hp0 : ptrsOf t = some ⟨a.toNat, b.toNat, c.toNat⟩ := by unfold ptrsOf; rw [ha, hb, hc]
    have hp1 : ptrsOf (setKvarHOLFinite .global g v t) = some ⟨a.toNat, b.toNat, c'.toNat⟩ := by
      unfold ptrsOf; rw [hga, hgb, hc']
    exact ⟨⟨a, b, c', hga, hgb, hc', hale⟩, by rw [hpOf_of hp0, hpOf_of hp1]⟩

private theorem shMemLoad_hpMono (s : State σ) {inst : DecidablePred s.shMemaddrs}
    (vk : VarKind) (x : MlS) (addr : BitVec 64) (nb : Nat)
    (hHp : HpState s) (hdst : dstOk (some (vk, x)) = true)
    (hg : Good (shMemLoadHOLFiniteExact s vk x addr nb).1) :
    HpState (shMemLoadHOLFiniteExact s vk x addr nb).2 ∧
      hpOf s ≤ hpOf (shMemLoadHOLFiniteExact s vk x addr nb).2 := by
  revert hg
  unfold shMemLoadHOLFiniteExact
  split
  · split
    · split
      · intro _; exact ⟨hpState_congr_glob rfl hHp, le_rfl⟩
      · intro _; exact hpState_setKvarFfi_word hHp hdst
    · intro hg; exact absurd rfl hg.2
  · split
    · split
      · intro _; exact ⟨hpState_congr_glob rfl hHp, le_rfl⟩
      · intro _; exact hpState_setKvarFfi_word hHp hdst
    · intro hg; exact absurd rfl hg.2

private theorem hpMono_step {S : List MlS} (hC : HpMonoClosed S guestCtx.code.lookup) {k : Nat}
    (ih : ∀ m < k, ∀ (p : ProgHOL 64) (s : State σ), s.clock ≤ m → InCtx s guestCtx →
      HpState s → hpMonoB S p = true → Good (evaluateHOLFiniteState s p).1 →
      HpState (evaluateHOLFiniteState s p).2 ∧ hpOf s ≤ hpOf (evaluateHOLFiniteState s p).2) :
    ∀ (p : ProgHOL 64) (s : State σ), s.clock ≤ k → InCtx s guestCtx →
      HpState s → hpMonoB S p = true → Good (evaluateHOLFiniteState s p).1 →
      HpState (evaluateHOLFiniteState s p).2 ∧ hpOf s ≤ hpOf (evaluateHOLFiniteState s p).2
  | .skip, s, _, _, hHp, _, _ => by rw [evaluateHOLFiniteState_skip]; exact ⟨hHp, le_rfl⟩
  | .break, s, _, _, hHp, _, _ | .continue, s, _, _, hHp, _, _ | .annot _ _, s, _, _, hHp, _, _ => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; exact ⟨hHp, le_rfl⟩
  | .tick, s, _, _, hHp, _, hg => by
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · intro hg; exact absurd rfl hg.1
      · intro _; exact ⟨hpState_congr_glob rfl hHp, le_rfl⟩
  | .raise _ _, s, _, _, hHp, _, hg | .return _, s, _, _, hHp, _, hg => by
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat' split
      all_goals intro hg
      all_goals first | exact absurd rfl hg.2 | exact ⟨hpState_congr_glob rfl hHp, le_rfl⟩
  | .store _ _, s, _, _, hHp, _, hg | .store32 _ _, s, _, _, hHp, _, hg | .storeByte _ _, s, _, _, hHp, _, hg => by
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat' split
      all_goals intro hg
      all_goals first | exact absurd rfl hg.2 | exact ⟨hpState_congr_glob rfl hHp, le_rfl⟩
  | .primitive _ _ _, s, _, _, hHp, _, hg => by
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat' split
      all_goals intro hg
      all_goals first | exact absurd rfl hg.2 | exact ⟨hpState_congr_glob rfl hHp, le_rfl⟩
  | .shMemLoad o vk x a, s, _, _, hHp, hp, hg => by
      simp only [hpMonoB] at hp
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · split
        · dsimp only; intro hg; exact shMemLoad_hpMono s vk x _ _ hHp hp hg
        · intro hg; exact absurd rfl hg.2
      · intro hg; exact absurd rfl hg.2
  | .shMemStore o a v, s, _, _, hHp, _, _ => by
      have hpt : ptrsOf (evaluateHOLFiniteState s (.shMemStore o a v)).2 = ptrsOf s :=
        Spec.Mpt.Leaves.ptrsOf_of_gl (Spec.gw_shs s o a v) (Spec.gw_shs s o a v) (Spec.gw_shs s o a v)
      have h := hpState_of_ptrs_eq hpt hHp
      exact ⟨h.1, by rw [h.2]⟩
  | .extCall _ _ _ _ _, s, _, _, hHp, _, hg => by
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat' split
      all_goals intro hg
      all_goals first | exact absurd rfl hg.2 | exact ⟨hpState_congr_glob rfl hHp, le_rfl⟩
  | .assign vk x e, s, _, _, hHp, hp, hg => by
      simp only [hpMonoB] at hp
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · intro hg; exact absurd rfl hg.2
      · split
        · rename_i v hv hval
          intro _; exact hpState_setKvar hHp hp hval
        · intro hg; exact absurd rfl hg.2
  | .seq a b, s, hclk, hs, hHp, hp, hg => by
      simp only [hpMonoB, Bool.and_eq_true] at hp
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      cases h1 : evaluateHOLFiniteState s a with
      | mk r1 t1 =>
        dsimp only
        cases r1 with
        | none =>
          intro hg
          have h1res := hpMono_step hC ih a s hclk hs hHp hp.1 (by rw [h1]; simp [Good])
          rw [h1] at h1res; dsimp only at h1res
          have ht1c : t1.clock ≤ s.clock := by have := evaluateHOLFiniteState_clock_le s a; rw [h1] at this; exact this
          have ht1x : InCtx t1 guestCtx := by have := inCtx_eval hs a; rw [h1] at this; exact this
          have h2res := hpMono_step hC ih b t1 (by omega) ht1x h1res.1 hp.2 hg
          exact ⟨h2res.1, le_trans h1res.2 h2res.2⟩
        | some rv =>
          intro hg
          have h1res := hpMono_step hC ih a s hclk hs hHp hp.1 (by rw [h1]; exact hg)
          rw [h1] at h1res; exact h1res
  | .ite c a b, s, hclk, hs, hHp, hp, hg => by
      simp only [hpMonoB, Bool.and_eq_true] at hp
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · split
        · exact hpMono_step hC ih b s hclk hs hHp hp.2
        · exact hpMono_step hC ih a s hclk hs hHp hp.1
      · intro hg; exact absurd rfl hg.2
  | .dec x sh e b, s, hclk, hs, hHp, hp, hg => by
      simp only [hpMonoB] at hp
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · intro hg; exact absurd rfl hg.2
      · rename_i val _
        split
        · intro hg
          have h1 := hpMono_step hC ih b (setVarHOLFinite x val s) hclk hs (hpState_congr_glob rfl hHp) hp hg
          exact ⟨hpState_congr_glob rfl h1.1, h1.2⟩
        · intro hg; exact absurd rfl hg.2
  | .while c b, s, hclk, hs, hHp, hp, hg => by
      simp only [hpMonoB] at hp
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · split
        · split
          · intro hg; exact absurd rfl hg.1
          · rename_i hclk0
            have hlt : (decClockHOLFinite s).clock < k := by simp [decClockHOLFinite]; omega
            cases h1 : evaluateHOLFiniteState (decClockHOLFinite s) b with
            | mk r1 t1 =>
              dsimp only
              cases r1 with
              | none =>
                intro hg
                have h1res := hpMono_step hC ih b (decClockHOLFinite s) (by omega) hs hHp hp (by rw [h1]; simp [Good])
                rw [h1] at h1res; dsimp only at h1res
                have ht1c : t1.clock ≤ (decClockHOLFinite s).clock := by
                  have := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) b; rw [h1] at this; exact this
                have ht1x : InCtx t1 guestCtx := by have := inCtx_eval (s := decClockHOLFinite s) hs b; rw [h1] at this; exact this
                have h2res := ih (decClockHOLFinite s).clock hlt (.while c b) t1 ht1c ht1x h1res.1 hp hg
                exact ⟨h2res.1, le_trans h1res.2 h2res.2⟩
              | some rv =>
                cases rv with
                | «continue» =>
                  intro hg
                  have h1res := hpMono_step hC ih b (decClockHOLFinite s) (by omega) hs hHp hp (by rw [h1]; simp [Good])
                  rw [h1] at h1res; dsimp only at h1res
                  have ht1c : t1.clock ≤ (decClockHOLFinite s).clock := by
                    have := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) b; rw [h1] at this; exact this
                  have ht1x : InCtx t1 guestCtx := by have := inCtx_eval (s := decClockHOLFinite s) hs b; rw [h1] at this; exact this
                  have h2res := ih (decClockHOLFinite s).clock hlt (.while c b) t1 ht1c ht1x h1res.1 hp hg
                  exact ⟨h2res.1, le_trans h1res.2 h2res.2⟩
                | «break» =>
                  intro _
                  have h1res := hpMono_step hC ih b (decClockHOLFinite s) (by omega) hs hHp hp (by rw [h1]; simp [Good])
                  rw [h1] at h1res; exact h1res
                | _ =>
                  intro hg
                  have h1res := hpMono_step hC ih b (decClockHOLFinite s) (by omega) hs hHp hp (by rw [h1]; exact hg)
                  rw [h1] at h1res; exact h1res
        · intro _; exact ⟨hHp, le_rfl⟩
      · intro hg; exact absurd rfl hg.2
  | .decCall x sh f args b, s, hclk, hs, hHp, hp, hg => by
      simp only [hpMonoB, Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq] at hp
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · intro hg; exact absurd rfl hg.2
      · rename_i vs hvs
        split
        · intro hg; exact absurd rfl hg.2
        · rename_i body callee rs hlk
          split
          · intro hg; exact absurd rfl hg.1
          · rename_i hclk0
            have hlkX : PanSemStateFiniteExact.lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) := by
              rw [← hs.1]; exact hlk
            have hlt : (callEntryStateHOLFinite s callee).clock < k := by simp [callEntryStateHOLFinite]; omega
            have hcall_res : ∀ rv t1, evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body = (some rv, t1) →
                Good (some rv) → HpState t1 ∧ hpOf s ≤ hpOf t1 := by
              intro rv t1 hc hgr1
              rcases hp.1 with (rfl | rfl) | hfS
              · have ha := alloc_hpState vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs rfl rv
                  (by rw [hc]) hgr1 hHp
                rw [hc] at ha; exact ha
              · have ha := ws_account_leaf_hpState vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs rfl rv
                  (by rw [hc]) hgr1 hHp
                rw [hc] at ha; exact ha
              · by_cases hfa : f = nm "alloc"
                · subst hfa
                  have ha := alloc_hpState vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs rfl rv
                    (by rw [hc]) hgr1 hHp
                  rw [hc] at ha; exact ha
                · by_cases hfl : f = nm "ws_account_leaf"
                  · subst hfl
                    have ha := ws_account_leaf_hpState vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs rfl rv
                      (by rw [hc]) hgr1 hHp
                    rw [hc] at ha; exact ha
                  · obtain ⟨params, hcode⟩ := Spec.lookupCode_some' hlkX
                    have hb := ih _ hlt body (callEntryStateHOLFinite s callee) le_rfl hs hHp
                      (hC f hfS hfa hfl params body rs hcode) (by rw [hc]; exact hgr1)
                    rw [hc] at hb; exact hb
            cases hc : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
            | mk r1 t1 =>
              dsimp only
              cases r1 with
              | none => intro hg; exact absurd rfl hg.2
              | some rv =>
                cases rv with
                | returned w =>
                  dsimp only
                  split
                  · intro hg
                    have h1 := hcall_res _ _ hc (by simp [Good])
                    have ht1c : t1.clock ≤ k := by
                      have := evaluateHOLFiniteState_clock_le (callEntryStateHOLFinite s callee) body; rw [hc] at this
                      simp [callEntryStateHOLFinite] at this; omega
                    have ht1x : InCtx t1 guestCtx := by have := inCtx_eval (s := callEntryStateHOLFinite s callee) hs body; rw [hc] at this; exact this
                    have h2 := hpMono_step hC ih b (setVarHOLFinite x w { t1 with locals := s.locals }) ht1c ht1x (hpState_congr_glob rfl h1.1) hp.2 hg
                    exact ⟨hpState_congr_glob rfl h2.1, le_trans h1.2 h2.2⟩
                  · intro hg; exact absurd rfl hg.2
                | exception _ _ | finalFfi _ =>
                  intro hg
                  have h1 := hcall_res _ _ hc hg
                  exact ⟨hpState_congr_glob rfl h1.1, h1.2⟩
                | timeOut => intro hg; exact absurd rfl hg.1
                | error | «break» | «continue» => intro hg; exact absurd rfl hg.2
  | .call ret f args, s, hclk, hs, hHp, hp, hg => by
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · intro hg; exact absurd rfl hg.2
      · rename_i vs hvs
        split
        · intro hg; exact absurd rfl hg.2
        · rename_i body callee rs hlk
          split
          · intro hg; exact absurd rfl hg.1
          · rename_i hclk0
            have hlkX : PanSemStateFiniteExact.lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) := by
              rw [← hs.1]; exact hlk
            have hfOK : (f = nm "alloc" ∨ f = nm "ws_account_leaf") ∨ S.contains f = true := by
              have h0 : (f == nm "alloc" || f == nm "ws_account_leaf" || S.contains f) = true := by
                cases ret with
                | none => exact hp
                | some p =>
                  rcases p with ⟨dst, hdl⟩
                  cases hdl with
                  | none => exact (Bool.and_eq_true _ _ |>.mp hp).2
                  | some _ => exact (Bool.and_eq_true _ _ |>.mp (Bool.and_eq_true _ _ |>.mp hp).1).2
              simpa [Bool.or_eq_true, beq_iff_eq] using h0
            have hlt : (callEntryStateHOLFinite s callee).clock < k := by simp [callEntryStateHOLFinite]; omega
            have hcall_res : ∀ rv t1, evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body = (some rv, t1) →
                Good (some rv) → HpState t1 ∧ hpOf s ≤ hpOf t1 := by
              intro rv t1 hc hgr1
              rcases hfOK with (rfl | rfl) | hfS
              · have ha := alloc_hpState vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs rfl rv
                  (by rw [hc]) hgr1 hHp
                rw [hc] at ha; exact ha
              · have ha := ws_account_leaf_hpState vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs rfl rv
                  (by rw [hc]) hgr1 hHp
                rw [hc] at ha; exact ha
              · by_cases hfa : f = nm "alloc"
                · subst hfa
                  have ha := alloc_hpState vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs rfl rv
                    (by rw [hc]) hgr1 hHp
                  rw [hc] at ha; exact ha
                · by_cases hfl : f = nm "ws_account_leaf"
                  · subst hfl
                    have ha := ws_account_leaf_hpState vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs rfl rv
                      (by rw [hc]) hgr1 hHp
                    rw [hc] at ha; exact ha
                  · obtain ⟨params, hcode⟩ := Spec.lookupCode_some' hlkX
                    have hb := ih _ hlt body (callEntryStateHOLFinite s callee) le_rfl hs hHp
                      (hC f hfS hfa hfl params body rs hcode) (by rw [hc]; exact hgr1)
                    rw [hc] at hb; exact hb
            cases hc : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
            | mk r1 t1 =>
              cases ret with
              | none =>
                cases r1 with
                | none => intro hg; exact absurd rfl hg.2
                | some rv =>
                  cases rv with
                  | returned w =>
                    dsimp only
                    split
                    · intro hg
                      have h1 := hcall_res _ _ hc hg
                      exact ⟨hpState_congr_glob rfl h1.1, h1.2⟩
                    · intro hg; exact absurd rfl hg.2
                  | exception _ _ | finalFfi _ =>
                    dsimp only
                    intro hg
                    have h1 := hcall_res _ _ hc hg
                    exact ⟨hpState_congr_glob rfl h1.1, h1.2⟩
                  | timeOut => intro hg; exact absurd rfl hg.1
                  | error | «break» | «continue» => intro hg; exact absurd rfl hg.2
              | some p =>
                rcases p with ⟨dst, hdl⟩
                have hdst : dstOk dst = true := by
                  cases hdl with
                  | none => exact (Bool.and_eq_true _ _ |>.mp hp).1
                  | some _ => exact (Bool.and_eq_true _ _ |>.mp (Bool.and_eq_true _ _ |>.mp hp).1).1
                cases r1 with
                | none => intro hg; exact absurd rfl hg.2
                | some rv =>
                  cases rv with
                  | returned w =>
                    dsimp only
                    split
                    · cases dst with
                      | none =>
                        intro _
                        have h1 := hcall_res _ _ hc (by simp [Good])
                        exact ⟨hpState_congr_glob rfl h1.1, h1.2⟩
                      | some d =>
                        rcases d with ⟨vk, vn⟩
                        dsimp only
                        split
                        · rename_i hval
                          intro _
                          have h1 := hcall_res _ _ hc (by simp [Good])
                          have h2 := hpState_setKvar_of_src hHp (hpState_congr_glob rfl h1.1) hdst hval
                          have hglob : (setKvarHOLFinite vk vn w { t1 with locals := s.locals }).globals =
                              (setKvarHOLFinite vk vn w t1).globals := by cases vk <;> rfl
                          exact ⟨hpState_congr_glob hglob h2.1, by
                            change hpOf s ≤ hpOf (setKvarHOLFinite vk vn w { t1 with locals := s.locals })
                            rw [hpOf_congr_glob hglob]; exact le_trans h1.2 h2.2⟩
                        · intro hg; exact absurd rfl hg.2
                    · intro hg; exact absurd rfl hg.2
                  | exception eid ev =>
                    cases hdl with
                    | none =>
                      intro hg
                      have h1 := hcall_res _ _ hc hg
                      exact ⟨hpState_congr_glob rfl h1.1, h1.2⟩
                    | some htriple =>
                      rcases htriple with ⟨hid, hv, hprog⟩
                      have hh_ok : hpMonoB S hprog = true := (Bool.and_eq_true _ _ |>.mp hp).2
                      dsimp only
                      split
                      · split
                        · split
                          · intro hg
                            have h1 := hcall_res _ _ hc (by simp [Good])
                            have ht1c : t1.clock ≤ (callEntryStateHOLFinite s callee).clock := by
                              have := evaluateHOLFiniteState_clock_le (callEntryStateHOLFinite s callee) body; rw [hc] at this; exact this
                            have ht1x : InCtx t1 guestCtx := by have := inCtx_eval (s := callEntryStateHOLFinite s callee) hs body; rw [hc] at this; exact this
                            have h2 := ih _ hlt hprog (setVarHOLFinite hv ev { t1 with locals := s.locals }) ht1c ht1x (hpState_congr_glob rfl h1.1) hh_ok hg
                            exact ⟨hpState_congr_glob rfl h2.1, le_trans h1.2 h2.2⟩
                          · intro hg; exact absurd rfl hg.2
                        · intro hg; exact absurd rfl hg.2
                      · intro hg
                        have h1 := hcall_res _ _ hc hg
                        exact ⟨hpState_congr_glob rfl h1.1, h1.2⟩
                  | finalFfi _ =>
                    intro hg
                    have h1 := hcall_res _ _ hc hg
                    exact ⟨hpState_congr_glob rfl h1.1, h1.2⟩
                  | timeOut => intro hg; exact absurd rfl hg.1
                  | error | «break» | «continue» => intro hg; exact absurd rfl hg.2

theorem hpMono_sound {S : List MlS} (hC : HpMonoClosed S guestCtx.code.lookup) :
    ∀ k (p : ProgHOL 64) (s : State σ), s.clock ≤ k → InCtx s guestCtx →
      HpState s → hpMonoB S p = true → Good (evaluateHOLFiniteState s p).1 →
      HpState (evaluateHOLFiniteState s p).2 ∧ hpOf s ≤ hpOf (evaluateHOLFiniteState s p).2 := by
  intro k
  induction k using Nat.strongRecOn with
  | ind k ih => exact hpMono_step hC ih

def hpMonoEntries : EntryList := [
  fnEntry Guest.Software.guestFn_add_sat, fnEntry Guest.Software.guestFn_charge_state_gas, fnEntry Guest.Software.guestFn_charge_gas, fnEntry Guest.Software.guestFn_min,
  fnEntry Guest.Software.guestFn_credit_state_gas_refund, fnEntry Guest.Software.guestFn_u256_is_zero, fnEntry Guest.Software.guestFn_u256_eq, fnEntry Guest.Software.guestFn_pc_add,
  fnEntry Guest.Software.guestFn_stack_push, fnEntry Guest.Software.guestFn_bswap64, fnEntry Guest.Software.guestFn_u256_from_be, fnEntry Guest.Software.guestFn_trie_walk,
  fnEntry Guest.Software.guestFn_trie_lookup, fnEntry Guest.Software.guestFn_keccak_f1600, fnEntry Guest.Software.guestFn_keccak_absorb_block, fnEntry Guest.Software.guestFn_keccak256,
  fnEntry Guest.Software.guestFn_htab_new_internal, fnEntry Guest.Software.guestFn_htab_first_diff, fnEntry Guest.Software.guestFn_memcpy, fnEntry Guest.Software.guestFn_htab_grow,
  fnEntry Guest.Software.guestFn_htab_new_node, fnEntry Guest.Software.guestFn_htab_new_leaf, fnEntry Guest.Software.guestFn_htab_set, fnEntry Guest.Software.guestFn_node_new_ext,
  fnEntry Guest.Software.guestFn_node_new_hashed, fnEntry Guest.Software.guestFn_memeq, fnEntry Guest.Software.guestFn_htab_find_leaf, fnEntry Guest.Software.guestFn_htab_get,
  fnEntry Guest.Software.guestFn_nodedb_lookup, fnEntry Guest.Software.guestFn__resolve_step, fnEntry Guest.Software.guestFn_memzero, fnEntry Guest.Software.guestFn_node_new_branch,
  fnEntry Guest.Software.guestFn_node_new_leaf, fnEntry Guest.Software.guestFn_key_to_nibbles, fnEntry Guest.Software.guestFn_compact_to_nibbles, fnEntry Guest.Software.guestFn_rlp_item_total_unchecked,
  fnEntry Guest.Software.guestFn_rlp_list_to_slices, fnEntry Guest.Software.guestFn_mpt_fail, fnEntry Guest.Software.guestFn_scratch_release, fnEntry Guest.Software.guestFn_trap_with,
  fnEntry Guest.Software.guestFn_scratch_alloc, fnEntry Guest.Software.guestFn__rlp_validate_items_body, fnEntry Guest.Software.guestFn_scratch_mark, fnEntry Guest.Software.guestFn_rlp_validate_items,
  fnEntry Guest.Software.guestFn_rlp_item_header, fnEntry Guest.Software.guestFn_rlp_item_total, fnEntry Guest.Software.guestFn_rlp_list_count, fnEntry Guest.Software.guestFn_rlp_read_length,
  fnEntry Guest.Software.guestFn_rlp_fail, fnEntry Guest.Software.guestFn_rlp_item, fnEntry Guest.Software.guestFn_rlp_decode_fully, fnEntry Guest.Software.guestFn__decode_step,
  fnEntry Guest.Software.guestFn__decode_witness_node_body, fnEntry Guest.Software.guestFn__decode_witness_node_mpt, fnEntry Guest.Software.guestFn__decode_witness_node, fnEntry Guest.Software.guestFn_decode_witness_to_mpt,
  fnEntry Guest.Software.guestFn_ws_storage_trie, fnEntry Guest.Software.guestFn_decode_account_from_leaf, fnEntry Guest.Software.guestFn_ws_get_account_optional, fnEntry Guest.Software.guestFn_get_pre_state_account_optional,
  fnEntry Guest.Software.guestFn_get_account_optional, fnEntry Guest.Software.guestFn_jset, fnEntry Guest.Software.guestFn_htab_new, fnEntry Guest.Software.guestFn_record_pre_state_read,
  fnEntry Guest.Software.guestFn_set_storage
]
def hpMonoNames : List MlS := hpMonoEntries.map Prod.fst
theorem hpMonoEntries_valid : ∀ e ∈ hpMonoEntries, guestCode e.1 = some e.2 := by
  intro e he
  simp only [hpMonoEntries, List.mem_cons, List.not_mem_nil, or_false] at he
  rcases he with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 441) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 449) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 448) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 31) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 450) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 42) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 45) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 468) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 454) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 23) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 86) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 266) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 267) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 101) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 102) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 103) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 136) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 130) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 16) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 137) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 134) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 135) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 138) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 257) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 255) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 18) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 131) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 132) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 254) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 260) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 17) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 258) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 256) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 248) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 249) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 114) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 115) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 246) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 15) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 3) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 13) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 110) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 14) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 111) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 109) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 112) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 113) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 106) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 105) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 107) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 108) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 261) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 262) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 263) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 264) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 265) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 368) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 293) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 366) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 372) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 374) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 356) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 128) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 364) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 388) (by decide)) ⟨_, rfl⟩

theorem hpMonoClosed_storage : HpMonoClosed hpMonoNames guestCode :=
  hpMonoClosed_of_entries hpMonoEntries_valid (by decide_cbv)

theorem funSpec_hpMono {f : MlS} (hf : hpMonoNames.contains f = true) :
    FunSpec σ guestCtx f (fun _ s r t =>
      Good (some r) → HpState s → HpState t ∧ hpOf s ≤ hpOf t) := by
  intro vs body callee rs hl s hs hloc r hr hg hHp
  by_cases hfa : f = nm "alloc"
  · subst hfa
    exact alloc_hpState vs body callee rs hl s hs hloc r hr hg hHp
  · by_cases hfl : f = nm "ws_account_leaf"
    · subst hfl
      exact ws_account_leaf_hpState vs body callee rs hl s hs hloc r hr hg hHp
    · have hC' : HpMonoClosed hpMonoNames guestCtx.code.lookup := by rw [guestCtx_code]; exact hpMonoClosed_storage
      obtain ⟨params, hcode⟩ := Spec.lookupCode_some' hl
      exact hpMono_sound hC' s.clock body s le_rfl hs hHp (hC' f hf hfa hfl params body rs hcode) (by rw [hr]; exact hg)

theorem hpMono_prog {p : ProgHOL 64} (hp : hpMonoB hpMonoNames p = true) :
    ∀ s : State σ, InCtx s guestCtx → HpState s → Good (evaluateHOLFiniteState s p).1 →
      HpState (evaluateHOLFiniteState s p).2 ∧ hpOf s ≤ hpOf (evaluateHOLFiniteState s p).2 := by
  intro s hs hHp hg
  have hC' : HpMonoClosed hpMonoNames guestCtx.code.lookup := by rw [guestCtx_code]; exact hpMonoClosed_storage
  exact hpMono_sound hC' s.clock p s le_rfl hs hHp hp hg


end InitECandidate.Solver.Stage4
