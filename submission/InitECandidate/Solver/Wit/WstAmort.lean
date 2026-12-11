import InitECandidate.Solver.Wit.WsTrie
import InitECandidate.Solver.MemSafe.Dn.Wst
import InitECandidate.Solver.MemSafe.HtabEntries.Set
import InitECandidate.Solver.Improvements.BuilderHeapCountFast
import InitECandidate.Solver.Improvements.BoundedInitializedLoop

/-!
# Amortized `ws_storage_trie` cost (`Wit/WstAmort.lean`)

Every cache miss in `ws_storage_trie(root)` runs `decode_witness_to_mpt` (`dwtmBFast = 6.208e16`)
and then calls `htab_set(ws.storage_tries, root, node + 1)`, which strictly increments
`ws.storage_tries.cnt` (`rd mem (t + 24)`) by `+1` (up to `cap32 = 1,747,626`).

Using potential `wstPot s = (cap32 - min cap32 (stCnt s)) * dwtmBFast`:
- On every returning call to `ws_storage_trie(root)`,
  `s.clock + wstPot t ≤ t.clock + wstPot s + bWstAmort`
  where `bWstAmort = 1 + bHtabGet + (1 + 1 + bHtabSet) = 224,412,041,490` (`276,000×` smaller!).
- On any aborting call (exception), `s.clock ≤ t.clock + wstPot s + wstB`.
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Wit.WstAmort
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe hiding Mem rd InR ModifiesOnly
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.MemSafe.HtabEntries

variable {σ : Type}

/-! ## 1. Potential and `AmortCostP` combinators -/

/-- Entry count of `ws.storage_tries` (`rd mem (rd mem (ws + 32) + 24)`), or `0` if `ws` is null. -/
def stCnt (s : State σ) : Nat :=
  match s.globals.lookup (nm "ws") with
  | some (.val (.word w)) =>
    if w.toNat < nullMax then 0 else
      (rd s.memory (rd s.memory (w + BitVec.ofNat 64 32) + BitVec.ofNat 64 24)).toNat
  | _ => 0

abbrev wstCap : Nat := BuilderHeapCountFast.cap32
abbrev wstUnit : Nat := DecFast.dwtmBFast

/-- Remaining cache-miss budget across `ws.storage_tries`. -/
def wstPot (s : State σ) : Nat :=
  (wstCap - min wstCap (stCnt s)) * wstUnit

theorem wstPot_le (s : State σ) : wstPot s ≤ wstCap * wstUnit :=
  Nat.mul_le_mul_right _ (Nat.sub_le _ _)

theorem wstPot_anti {s t : State σ} (h : stCnt s ≤ stCnt t) : wstPot t ≤ wstPot s := by
  unfold wstPot
  exact Nat.mul_le_mul_right _ (by omega)

theorem wstPot_step {s t : State σ} (h1 : stCnt t = stCnt s + 1) (h2 : stCnt t ≤ wstCap) :
    wstPot t + wstUnit = wstPot s := by
  unfold wstPot
  have hm1 : min wstCap (stCnt t) = stCnt s + 1 := by omega
  have hm2 : min wstCap (stCnt s) = stCnt s := by omega
  rw [hm1, hm2]
  have he : wstCap - stCnt s = (wstCap - (stCnt s + 1)) + 1 := by omega
  rw [he, Nat.add_mul, Nat.one_mul]

/-- Normal completion or value return (does not exit enclosing loops abnormally). -/
def IsNorm (r : Option (PanSemResultExact 64)) : Prop :=
  r = none ∨ ∃ v, r = some (.returned v)

/-- Amortized conditional cost under potential `wstPot`:
- normal/return results pay `Bn` plus potential drop `wstPot s - wstPot t`;
- abnormal results (exceptions/break/continue) pay at most `wstPot s + Ba`. -/
def AmortCostP (σ : Type) (X : Ctx 64) (P : State σ → Prop) (p : ProgHOL 64) (Bn Ba : Nat) : Prop :=
  ∀ s, InCtx s X → P s → Good (evaluateHOLFiniteState s p).1 →
    (IsNorm (evaluateHOLFiniteState s p).1 →
      s.clock + wstPot (evaluateHOLFiniteState s p).2 ≤ (evaluateHOLFiniteState s p).2.clock + wstPot s + Bn) ∧
    (¬ IsNorm (evaluateHOLFiniteState s p).1 →
      s.clock ≤ (evaluateHOLFiniteState s p).2.clock + wstPot s + Ba)

def AmortCalleeCostP (σ : Type) (X : Ctx 64) (f : MlS)
    (Pre : List (ValueHOL 64) → State σ → Prop) (Bn Ba : Nat) : Prop :=
  ∀ vs body callee rs, lookupCodeHOLFinite X.code.lookup f vs = some (body, callee, rs) →
    AmortCostP σ X (fun s => s.locals = callee ∧ Pre vs s ∧ (evaluateHOLFiniteState s body).1 ≠ none) body Bn Ba

theorem AmortCostP.mono {X : Ctx 64} {P : State σ → Prop} {p : ProgHOL 64} {Bn Ba Bn' Ba' : Nat}
    (h : AmortCostP σ X P p Bn Ba) (hn : Bn ≤ Bn') (ha : Ba ≤ Ba') :
    AmortCostP σ X P p Bn' Ba' := fun s hs hP hg =>
  ⟨fun hN => by have := (h s hs hP hg).1 hN; omega,
   fun hA => by have := (h s hs hP hg).2 hA; omega⟩

theorem AmortCostP.pre {X : Ctx 64} {P P' : State σ → Prop} {p : ProgHOL 64} {Bn Ba : Nat}
    (h : AmortCostP σ X P p Bn Ba) (hP : ∀ s, InCtx s X → P' s → P s) :
    AmortCostP σ X P' p Bn Ba := fun s hs hp hg => h s hs (hP s hs hp) hg

theorem amort_to_costP {X : Ctx 64} {P : State σ → Prop} {p : ProgHOL 64} {Bn Ba : Nat}
    (h : AmortCostP σ X P p Bn Ba) :
    Inv.CostP σ X P p (wstCap * wstUnit + max Bn Ba) := by
  intro s hs hP hg
  have hple := wstPot_le s
  by_cases hN : IsNorm (evaluateHOLFiniteState s p).1
  · have := (h s hs hP hg).1 hN; omega
  · have := (h s hs hP hg).2 hN; omega

theorem amort_of_cost_keep {X : Ctx 64} {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (hc : Inv.CostP σ X P p B)
    (hkeep : ∀ s, InCtx s X → P s → Good (evaluateHOLFiniteState s p).1 →
      IsNorm (evaluateHOLFiniteState s p).1 → stCnt s ≤ stCnt (evaluateHOLFiniteState s p).2) :
    AmortCostP σ X P p B B := by
  intro s hs hP hg
  have h1 := hc s hs hP hg
  refine ⟨fun hN => ?_, fun _ => by omega⟩
  have h2 := wstPot_anti (hkeep s hs hP hg hN)
  omega

theorem amort_of_cost_pure {X : Ctx 64} {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (hc : Inv.CostP σ X P p B)
    (hm : ∀ s, InCtx s X → P s → Good (evaluateHOLFiniteState s p).1 →
      (evaluateHOLFiniteState s p).2.memory = s.memory ∧
      (evaluateHOLFiniteState s p).2.globals.lookup (nm "ws") = s.globals.lookup (nm "ws")) :
    AmortCostP σ X P p B B :=
  amort_of_cost_keep hc (fun s hs hP hg _ => by
    obtain ⟨hm', hg'⟩ := hm s hs hP hg
    unfold stCnt; rw [hg', hm'])

theorem amort_skip {X : Ctx 64} {P : State σ → Prop} : AmortCostP σ X P .skip 0 0 := by
  intro s _ _ _; simp only [evaluateHOLFiniteState_skip]
  exact ⟨fun _ => le_add_right (le_refl _), fun h => absurd (Or.inl rfl) h⟩

theorem amort_assign_local {X : Ctx 64} {P : State σ → Prop} {x : MlS} {e : ExpHOL 64} :
    AmortCostP σ X P (.assign .local x e) 0 0 := by
  refine amort_of_cost_pure (Inv.costP_of_cost (cost_assign .local x e)) fun s _ _ _ => ?_
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split <;> [exact ⟨rfl, rfl⟩; split <;> exact ⟨rfl, rfl⟩]

theorem amort_return {X : Ctx 64} {P : State σ → Prop} {e : ExpHOL 64} :
    AmortCostP σ X P (.return e) 0 0 := by
  refine amort_of_cost_pure (Inv.costP_of_cost (cost_return e)) fun s _ _ _ => ?_
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split <;> [exact ⟨rfl, rfl⟩; (split <;> exact ⟨rfl, rfl⟩)]

theorem amort_seq {X : Ctx 64} {P R : State σ → Prop} {a b : ProgHOL 64} {B1n B1a B2n B2a : Nat}
    (ha : AmortCostP σ X P a B1n B1a)
    (hR : Hoare σ X P a (fun r t => r = none → R t))
    (hb : AmortCostP σ X R b B2n B2a) :
    AmortCostP σ X P (.seq a b) (B1n + B2n) (max B1a (B1n + B2a)) := by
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
      have ha1 := (ha s hs hP hg1).1 (by rw [h1]; exact Or.inl rfl)
      rw [h1] at ha1; dsimp only at ha1
      have hRt1 : R t1 := by
        have := hR s hs hP (by rw [h1]; trivial)
        rw [h1] at this; exact this rfl
      have ht1 : InCtx t1 X := by
        have := inCtx_eval hs a; rw [h1] at this; exact this
      have hb1 := hb t1 ht1 hRt1 hg2
      refine ⟨fun hN => ?_, fun hA => ?_⟩
      · have h2 := hb1.1 hN; change s.clock + wstPot (evaluateHOLFiniteState t1 b).2 ≤ (evaluateHOLFiniteState t1 b).2.clock + wstPot s + (B1n + B2n); omega
      · have h2 := hb1.2 hA; change s.clock ≤ (evaluateHOLFiniteState t1 b).2.clock + wstPot s + max B1a (B1n + B2a); omega
    | some rv =>
      intro hg1
      have hg1' : Good (evaluateHOLFiniteState s a).1 := by rw [h1]; exact hg1
      have ha' := ha s hs hP hg1'
      rw [h1] at ha'; dsimp only at ha'
      refine ⟨fun hN => ?_, fun hA => ?_⟩
      · have h2 := ha'.1 hN; change s.clock + wstPot t1 ≤ t1.clock + wstPot s + (B1n + B2n); omega
      · have h2 := ha'.2 hA; change s.clock ≤ t1.clock + wstPot s + max B1a (B1n + B2a); omega

theorem amort_ite {X : Ctx 64} {P : State σ → Prop} {c : ExpHOL 64} {a b : ProgHOL 64} {B1n B1a B2n B2a : Nat}
    (ha : AmortCostP σ X (fun s => P s ∧ CondTrue s c) a B1n B1a)
    (hb : AmortCostP σ X (fun s => P s ∧ ev s c = some (.val (.word 0))) b B2n B2a) :
    AmortCostP σ X P (.ite c a b) (max B1n B2n) (max B1a B2a) := by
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

theorem amort_dec {X : Ctx 64} {P : State σ → Prop} {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64}
    {k : ProgHOL 64} {Bn Ba : Nat}
    (hk : ∀ s, InCtx s X → P s → ∀ v, ev s e = some v →
      shapeEqHOL sh (shapeOfHOLExact v) = true →
      AmortCostP σ X (fun u => u = setVarHOLFinite x v s) k Bn Ba) :
    AmortCostP σ X P (.dec x sh e k) Bn Ba := by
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
      have hs' : InCtx (setVarHOLFinite x v s) X := hs
      have h1 := hk s hs hP v hv hsh (setVarHOLFinite x v s) hs' rfl hg
      have hclk : (setVarHOLFinite x v s).clock = s.clock := rfl
      have hpot : wstPot (setVarHOLFinite x v s) = wstPot s := rfl
      have hpot2 : wstPot { (evaluateHOLFiniteState (setVarHOLFinite x v s) k).2 with
          locals := (evaluateHOLFiniteState (setVarHOLFinite x v s) k).2.locals.resVarEq (x, s.locals.lookup x) } =
          wstPot (evaluateHOLFiniteState (setVarHOLFinite x v s) k).2 := rfl
      rw [hclk, hpot] at h1
      exact ⟨fun hN => by rw [hpot2]; exact h1.1 hN, fun hA => h1.2 hA⟩
    · intro hg; exact absurd rfl hg.2

theorem amort_decCall {X : Ctx 64} {P : State σ → Prop} {x : MlS} {sh : ShapeHOL} {f : MlS}
    {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {PreC : List (ValueHOL 64) → State σ → Prop}
    {R : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    {Bfn Bfa Bkn Bka : Nat}
    (hf : AmortCalleeCostP σ X f PreC Bfn Bfa)
    (hpre : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee, PreC vs (callEntryStateHOLFinite s callee))
    (hspec : FunSpec σ X f R)
    (hk : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs → ∀ callee v st,
      R vs (callEntryStateHOLFinite s callee) (.returned v) st →
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      AmortCostP σ X (fun u => u = setVarHOLFinite x v { st with locals := s.locals }) k Bkn Bka) :
    AmortCostP σ X P (.decCall x sh f args k) (1 + Bfn + Bkn) (max (1 + Bfa) (1 + Bfn + Bka)) := by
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
        have hce_pot : wstPot (callEntryStateHOLFinite s callee) = wstPot s := rfl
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
                  ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; simp [Good])).1 (by rw [hcall]; exact Or.inr ⟨v, rfl⟩)
                rw [hcall] at hf1; dsimp only at hf1
                have hR := hspec vs body callee rs hlkX (callEntryStateHOLFinite s callee) he rfl (.returned v) (by rw [hcall])
                rw [hcall] at hR; dsimp only at hR
                have hst_ctx : InCtx st X := by have := inCtx_eval he body; rw [hcall] at this; exact this
                have hu_ctx : InCtx (setVarHOLFinite x v { st with locals := s.locals }) X := hst_ctx
                have hk1 := hk s hs hP vs hvs callee v st hR hsh1
                  (setVarHOLFinite x v { st with locals := s.locals }) hu_ctx rfl hgk
                have hu_clk : (setVarHOLFinite x v { st with locals := s.locals }).clock = st.clock := rfl
                have hu_pot : wstPot (setVarHOLFinite x v { st with locals := s.locals }) = wstPot st := rfl
                have hpot2 : wstPot { (evaluateHOLFiniteState (setVarHOLFinite x v { st with locals := s.locals }) k).2 with
                    locals := (evaluateHOLFiniteState (setVarHOLFinite x v { st with locals := s.locals }) k).2.locals.resVarEq (x, s.locals.lookup x) } =
                    wstPot (evaluateHOLFiniteState (setVarHOLFinite x v { st with locals := s.locals }) k).2 := rfl
                rw [hu_clk, hu_pot] at hk1
                refine ⟨fun hN => ?_, fun hA => ?_⟩
                · have h2 := hk1.1 hN; dsimp only; rw [hpot2]; omega
                · have h2 := hk1.2 hA; dsimp only; omega
              · intro hg; exact absurd rfl hg.2
            | exception eid ev =>
              intro hg
              have hf2 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)).2
                (by rw [hcall]; rintro (h | ⟨_, h⟩) <;> cases h)
              rw [hcall] at hf2; dsimp only at hf2
              refine ⟨fun hN => ?_, fun _ => by change s.clock ≤ st.clock + wstPot s + max (1 + Bfa) (1 + Bfn + Bka); omega⟩
              rcases hN with h | ⟨_, h⟩ <;> cases h
            | finalFfi ev =>
              intro hg
              have hf2 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)).2
                (by rw [hcall]; rintro (h | ⟨_, h⟩) <;> cases h)
              rw [hcall] at hf2; dsimp only at hf2
              refine ⟨fun hN => ?_, fun _ => by change s.clock ≤ st.clock + wstPot s + max (1 + Bfa) (1 + Bfn + Bka); omega⟩
              rcases hN with h | ⟨_, h⟩ <;> cases h
            | timeOut => intro hg; exact absurd rfl hg.1
            | error => intro hg; exact absurd rfl hg.2
            | «break» => intro hg; exact absurd rfl hg.2
            | «continue» => intro hg; exact absurd rfl hg.2

theorem amort_callD {X : Ctx 64} {P : State σ → Prop} {f : MlS} {args : List (ExpHOL 64)}
    {PreC : List (ValueHOL 64) → State σ → Prop} {Bfn Bfa : Nat}
    (hf : AmortCalleeCostP σ X f PreC Bfn Bfa)
    (hpre : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee, PreC vs (callEntryStateHOLFinite s callee)) :
    AmortCostP σ X P (callD f args) (1 + Bfn) (1 + Bfa) := by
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
        have hce_pot : wstPot (callEntryStateHOLFinite s callee) = wstPot s := rfl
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
                  ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; simp [Good])).1 (by rw [hcall]; exact Or.inr ⟨v, rfl⟩)
                rw [hcall] at hf1; dsimp only at hf1
                have hpst : wstPot { st with locals := s.locals } = wstPot st := rfl
                refine ⟨fun _ => by change s.clock + wstPot { st with locals := s.locals } ≤ st.clock + wstPot s + (1 + Bfn); rw [hpst]; omega,
                        fun hA => absurd (Or.inl rfl) hA⟩
              · intro hg; exact absurd rfl hg.2
            | exception eid ev =>
              intro hg
              have hf2 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)).2
                (by rw [hcall]; rintro (h | ⟨_, h⟩) <;> cases h)
              rw [hcall] at hf2; dsimp only at hf2
              refine ⟨fun hN => ?_, fun _ => by change s.clock ≤ st.clock + wstPot s + (1 + Bfa); omega⟩
              rcases hN with h | ⟨_, h⟩ <;> cases h
            | finalFfi ev =>
              intro hg
              have hf2 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)).2
                (by rw [hcall]; rintro (h | ⟨_, h⟩) <;> cases h)
              rw [hcall] at hf2; dsimp only at hf2
              refine ⟨fun hN => ?_, fun _ => by change s.clock ≤ st.clock + wstPot s + (1 + Bfa); omega⟩
              rcases hN with h | ⟨_, h⟩ <;> cases h
            | timeOut => intro hg; exact absurd rfl hg.1
            | error => intro hg; exact absurd rfl hg.2
            | «break» => intro hg; exact absurd rfl hg.2
            | «continue» => intro hg; exact absurd rfl hg.2

/-- Clean `NoBrk` amortized `while` rule with `i < cap`, `cap ≤ C`: pays `C * (Bn + 1)` (+ `Ba` on abort). -/
theorem amort_while_local_cap {X : Ctx 64} {I : State σ → Prop} {i cap : MlS} {C : Nat}
    {body : ProgHOL 64} {Bn Ba : Nat}
    (hC : C < 2 ^ 63)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hbody : AmortCostP σ X (fun s => I s ∧ CondTrue s (.cmp .less (lv i) (lv cap))) body Bn Ba)
    (hinv : Hoare σ X (fun s => I s ∧ CondTrue s (.cmp .less (lv i) (lv cap))) body
      (fun r t => r = none ∨ r = some .continue → I t))
    (hnc : NoCont σ body) (hnb : InitECandidate.Solver.Copy.NoBrk (σ := σ) body)
    (hstep : Steps σ i (· + 1) body) (hkeep : Keeps σ cap body) :
    AmortCostP σ X
      (fun s => I s ∧ AcceptedInitializedLoopCost.Nonneg i s ∧ BoundedInitializedLoop.LocalCap cap C s)
      (.while (.cmp .less (lv i) (lv cap)) body) (C * (Bn + 1)) (C * (Bn + 1) + Ba) := by
  let J : State σ → Prop := fun s =>
    I s ∧ AcceptedInitializedLoopCost.Nonneg i s ∧ BoundedInitializedLoop.LocalCap cap C s
  let μ : State σ → Nat := fun s =>
    match s.locals.lookup cap, s.locals.lookup i with
    | some (.val (.word K)), some (.val (.word V)) => K.toNat - V.toNat - 1
    | _, _ => 0
  have hSlt : ∀ a b : BitVec 64, a.toNat < 2 ^ 63 → b.toNat < 2 ^ 63 →
      wordCmpHOL .less a b = true → a.toNat < b.toNat := by
    intro a b ha hb h
    have h1 : a.toNat < 9223372036854775808 := by omega
    have h2 : b.toNat < 9223372036854775808 := by omega
    simpa [wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess, h1, h2] using h
  have aux : ∀ n s, InCtx s X → J s → (CondTrue s (.cmp .less (lv i) (lv cap)) → μ s < n) →
      Good (evaluateHOLFiniteState s (.while (.cmp .less (lv i) (lv cap)) body)).1 →
      (IsNorm (evaluateHOLFiniteState s (.while (.cmp .less (lv i) (lv cap)) body)).1 →
        s.clock + wstPot (evaluateHOLFiniteState s (.while (.cmp .less (lv i) (lv cap)) body)).2 ≤
          (evaluateHOLFiniteState s (.while (.cmp .less (lv i) (lv cap)) body)).2.clock + wstPot s + n * (Bn + 1)) ∧
      (¬ IsNorm (evaluateHOLFiniteState s (.while (.cmp .less (lv i) (lv cap)) body)).1 →
        s.clock ≤ (evaluateHOLFiniteState s (.while (.cmp .less (lv i) (lv cap)) body)).2.clock + wstPot s + (n * (Bn + 1) + Ba)) := by
    intro n
    induction n with
    | zero =>
      intro s hs hJ hμ hg
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while _ _)]
      dsimp only
      split
      · rename_i w hw
        by_cases h0 : w = 0
        · subst h0; rw [if_neg (not_not.mpr rfl)]; intro _; exact ⟨fun _ => by dsimp only; omega, fun hA => absurd (Or.inl rfl) hA⟩
        · exfalso; exact Nat.not_lt_zero _ (hμ ⟨w, hw, h0⟩)
      · intro hg; exact absurd rfl hg.2
    | succ n ih =>
      intro s hs hJ hμ hg
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while _ _)]
      dsimp only
      split
      · rename_i w hw
        by_cases h0 : w = 0
        · subst h0; rw [if_neg (not_not.mpr rfl)]; intro _; exact ⟨fun _ => by dsimp only; omega, fun hA => absurd (Or.inl rfl) hA⟩
        · rw [if_pos h0]
          split
          · intro hg; exact absurd rfl hg.1
          · rename_i hclk0
            have hc : CondTrue s (.cmp .less (lv i) (lv cap)) := ⟨w, hw, h0⟩
            have hs' : InCtx (decClockHOLFinite s) X := hs
            have hI' : I (decClockHOLFinite s) := hclk s hJ.1
            have hck : (decClockHOLFinite s).clock + 1 = s.clock := by simp [decClockHOLFinite]; omega
            have hdpot : wstPot (decClockHOLFinite s) = wstPot s := rfl
            obtain ⟨V, hV, hVnn⟩ := hJ.2.1
            obtain ⟨K, hK, hKC⟩ := hJ.2.2
            have hVK : V.toNat < K.toNat := by
              obtain ⟨a, b, ha, hb', hab⟩ := cmp_true hw h0
              rw [ev_lw hV] at ha; rw [ev_lw hK] at hb'; cases ha; cases hb'
              exact hSlt V K hVnn (by omega) hab
            cases hb : evaluateHOLFiniteState (decClockHOLFinite s) body with
            | mk r1 t1 =>
              dsimp only
              cases r1 with
              | none =>
                intro hgw
                have hb1 := (hbody (decClockHOLFinite s) hs' ⟨hI', hc⟩ (by rw [hb]; simp [Good])).1
                  (by rw [hb]; exact Or.inl rfl)
                rw [hb] at hb1; dsimp only at hb1
                have hIt1 : I t1 := by
                  have := hinv (decClockHOLFinite s) hs' ⟨hI', hc⟩ (by rw [hb]; trivial)
                  rw [hb] at this; exact this (Or.inl rfl)
                have hV1 : t1.locals.lookup i = some (.val (.word (V + 1))) := by
                  have := hstep (decClockHOLFinite s) V hV (Or.inl (by rw [hb]))
                  rw [hb] at this; exact this
                have hK1 : t1.locals.lookup cap = some (.val (.word K)) := by
                  have := hkeep (decClockHOLFinite s) (by rw [hb]; simp [LoopExit])
                  rw [hb] at this; rw [this]; exact hK
                have hVadd : (V + 1).toNat = V.toNat + 1 := by
                  rw [BitVec.toNat_add]; simp; omega
                have hJt1 : J t1 := ⟨hIt1, ⟨V + 1, hV1, by omega⟩, ⟨K, hK1, hKC⟩⟩
                have hμ1 : CondTrue t1 (.cmp .less (lv i) (lv cap)) → μ t1 < n := by
                  intro hc1
                  obtain ⟨w1, hw1, h01⟩ := hc1
                  obtain ⟨a1, b1, ha1, hb1', hab1⟩ := cmp_true hw1 h01
                  rw [ev_lw hV1] at ha1; rw [ev_lw hK1] at hb1'; cases ha1; cases hb1'
                  have hlt1 : (V + 1).toNat < K.toNat :=
                    hSlt (V + 1) K (by omega) (by omega) hab1
                  have hμs := hμ hc
                  simp only [μ, hK, hV, hK1, hV1, hVadd] at hμs ⊢; omega
                have ht1 : InCtx t1 X := by have := inCtx_eval hs' body; rw [hb] at this; exact this
                have hrec := ih t1 ht1 hJt1 hμ1 hgw
                have hmul : (n + 1) * (Bn + 1) = n * (Bn + 1) + (Bn + 1) := by ring
                refine ⟨fun hN => ?_, fun hA => ?_⟩
                · have h2 := hrec.1 hN
                  change s.clock + wstPot (evaluateHOLFiniteState t1 (.while (.cmp .less (lv i) (lv cap)) body)).2 ≤
                    (evaluateHOLFiniteState t1 (.while (.cmp .less (lv i) (lv cap)) body)).2.clock + wstPot s + (n + 1) * (Bn + 1)
                  omega
                · have h2 := hrec.2 hA
                  change s.clock ≤ (evaluateHOLFiniteState t1 (.while (.cmp .less (lv i) (lv cap)) body)).2.clock +
                    wstPot s + ((n + 1) * (Bn + 1) + Ba)
                  omega
              | some rv =>
                cases rv with
                | «break» => exfalso; exact hnb (decClockHOLFinite s) (by rw [hb])
                | «continue» => exfalso; exact hnc (decClockHOLFinite s) (by rw [hb])
                | returned v =>
                  intro _
                  have hb1 := (hbody (decClockHOLFinite s) hs' ⟨hI', hc⟩ (by rw [hb]; simp [Good])).1
                    (by rw [hb]; exact Or.inr ⟨v, rfl⟩)
                  rw [hb] at hb1; dsimp only at hb1
                  have hmul : (n + 1) * (Bn + 1) = n * (Bn + 1) + (Bn + 1) := by ring
                  exact ⟨fun _ => by dsimp only; omega, fun hA => absurd (Or.inr ⟨v, rfl⟩) hA⟩
                | exception eid ev =>
                  intro hg
                  have hb2 := (hbody (decClockHOLFinite s) hs' ⟨hI', hc⟩ (by rw [hb]; exact hg)).2
                    (by rw [hb]; rintro (h | ⟨_, h⟩) <;> cases h)
                  rw [hb] at hb2; dsimp only at hb2
                  have hmul : (n + 1) * (Bn + 1) = n * (Bn + 1) + (Bn + 1) := by ring
                  refine ⟨fun hN => ?_, fun _ => by dsimp only; omega⟩
                  rcases hN with h | ⟨_, h⟩ <;> cases h
                | finalFfi ev =>
                  intro hg
                  have hb2 := (hbody (decClockHOLFinite s) hs' ⟨hI', hc⟩ (by rw [hb]; exact hg)).2
                    (by rw [hb]; rintro (h | ⟨_, h⟩) <;> cases h)
                  rw [hb] at hb2; dsimp only at hb2
                  have hmul : (n + 1) * (Bn + 1) = n * (Bn + 1) + (Bn + 1) := by ring
                  refine ⟨fun hN => ?_, fun _ => by dsimp only; omega⟩
                  rcases hN with h | ⟨_, h⟩ <;> cases h
                | timeOut => intro hg; exact absurd rfl hg.1
                | error => intro hg; exact absurd rfl hg.2
      · intro hg; exact absurd rfl hg.2
  intro s hs hJ hg
  exact aux C s hs hJ (fun hc => by
    obtain ⟨V, hV, hVnn⟩ := hJ.2.1
    obtain ⟨K, hK, hKC⟩ := hJ.2.2
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨a, b, ha, hb', hab⟩ := cmp_true hw hw0
    rw [ev_lw hV] at ha; rw [ev_lw hK] at hb'; cases ha; cases hb'
    have hlt0 : V.toNat < K.toNat := hSlt V K hVnn (by omega) hab
    simp only [μ, hK, hV]; omega) hg

/-! ## 2. `memeq` returns nonzero only when all bytes match (`¬ Dif`) -/

private def EqPre (m : Mem) (d : BitVec 64 → Prop) (be : Bool) (A B : BitVec 64) (k : Nat) : Prop :=
  ∀ j : Nat, j < k → kbyte m d be (A + BitVec.ofNat 64 j) = kbyte m d be (B + BitVec.ofNat 64 j)

private theorem eqPre_word {m : Mem} {d : BitVec 64 → Prop} {be : Bool} {A B : BitVec 64} {o : Nat}
    {u : State σ} (hm : u.memory = m) (hd : u.memaddrs = d) (hbe : u.be = be)
    (hA8 : A.toNat % 8 = 0) (hB8 : B.toNat % 8 = 0) (ho8 : o % 8 = 0)
    {ea eb : ExpHOL 64}
    (ha : ev u ea = some (.val (.word (A + BitVec.ofNat 64 o))))
    (hb : ev u eb = some (.val (.word (B + BitVec.ofNat 64 o))))
    (heq : ev u (.cmp .notEqual (.load .one ea) (.load .one eb)) = some (.val (.word 0))) :
    ∀ j < 8, kbyte m d be (A + BitVec.ofNat 64 (o + j)) = kbyte m d be (B + BitVec.ofNat 64 (o + j)) := by
  obtain ⟨wx, wy, hx, hy, hxy⟩ := cmp_false heq
  have hweq : wx = wy := by
    simp only [wordCmpHOL, Bool.not_eq_false', beq_iff_eq] at hxy; exact hxy
  obtain ⟨a', ha', hda, hxv⟩ := ev_load_one hx
  rw [ha] at ha'; cases ha'
  obtain ⟨b', hb', hdb, hyv⟩ := ev_load_one hy
  rw [hb] at hb'; cases hb'
  rw [mem_word u.memory] at hxv hyv
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hxv hyv
  have hAa := aligned_add hA8 ho8
  have hBa := aligned_add hB8 ho8
  intro j hj
  rw [← add_ofNat_add, ← add_ofNat_add, ← hm, ← hd, ← hbe,
    kbyte_eq, kbyte_eq, align_of_aligned hAa hj, align_of_aligned hBa hj, if_pos hda, if_pos hdb]
  rw [← hxv, ← hyv, hweq]
  congr 1
  exact getByte_congr (by
    simp only [BitVec.toNat_add, BitVec.toNat_ofNat]
    omega)

private theorem eqPre_byte {m : Mem} {d : BitVec 64 → Prop} {be : Bool} {A B : BitVec 64} {o : Nat}
    {u : State σ} (hm : u.memory = m) (hd : u.memaddrs = d) (hbe : u.be = be)
    {ea eb : ExpHOL 64}
    (ha : ev u ea = some (.val (.word (A + BitVec.ofNat 64 o))))
    (hb : ev u eb = some (.val (.word (B + BitVec.ofNat 64 o))))
    (heq : ev u (.cmp .notEqual (.loadByte ea) (.loadByte eb)) = some (.val (.word 0))) :
    kbyte m d be (A + BitVec.ofNat 64 o) = kbyte m d be (B + BitVec.ofNat 64 o) := by
  obtain ⟨wx, wy, hx, hy, hxy⟩ := cmp_false heq
  have hweq : wx = wy := by
    simp only [wordCmpHOL, Bool.not_eq_false', beq_iff_eq] at hxy; exact hxy
  obtain ⟨a', ha', ba, hba, hxv⟩ := ev_loadByte_inv hx
  rw [ha] at ha'; cases ha'
  obtain ⟨b', hb', bb, hbb, hyv⟩ := ev_loadByte_inv hy
  rw [hb] at hb'; cases hb'
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hxv hyv
  rw [hxv, hyv] at hweq
  have hba_eq : ba = bb := by
    have htn := congrArg BitVec.toNat hweq
    simp only [BitVec.toNat_ofNat] at htn
    have := ba.toNat_lt; have := bb.toNat_lt
    rw [Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)] at htn
    cases ba; cases bb; congr 1; exact BitVec.eq_of_toNat_eq htn
  have hka : kbyte u.memory u.memaddrs u.be (A + BitVec.ofNat 64 o) = some ba := hba
  have hkb : kbyte u.memory u.memaddrs u.be (B + BitVec.ofNat 64 o) = some bb := hbb
  rw [← hm, ← hd, ← hbe, hka, hkb, hba_eq]

private def MQ1 (s0 : State σ) (A B N : BitVec 64)
    (r : Option (PanSemResultExact 64)) (_ : State σ) : Prop :=
  ∀ w : BitVec 64, r = some (.returned (.val (.word w))) → w ≠ 0 →
    EqPre s0.memory s0.memaddrs s0.be A B N.toNat

private abbrev LQ1 (s0 : State σ) (A B N : BitVec 64) (J : State σ → Prop)
    (r : Option (PanSemResultExact 64)) (u : State σ) : Prop :=
  (r = none → J u) ∧ MQ1 s0 A B N r u

private theorem hseqL1 {s0 : State σ} {A B N : BitVec 64} {P R J : State σ → Prop} {a b : ProgHOL 64}
    (ha : Hoare σ guestCtx P a (LQ1 s0 A B N R))
    (hb : Hoare σ guestCtx R b (LQ1 s0 A B N J)) :
    Hoare σ guestCtx P (.seq a b) (LQ1 s0 A B N J) :=
  hoare_seq ha (fun _ _ _ hr _ h => ⟨fun h' => absurd h' hr, h.2⟩) (hoare_pre hb fun _ _ h => h.1 rfl)

private theorem hne1 {s0 : State σ} {A B N : BitVec 64} {P P' J : State σ → Prop}
    {x y : ExpHOL 64} {k : ProgHOL 64}
    (hstep : ∀ u, P u → ev u (.cmp .notEqual x y) = some (.val (.word 0)) → P' u)
    (hk : Hoare σ guestCtx P' k (LQ1 s0 A B N J)) :
    Hoare σ guestCtx P (.seq (Spec.neRet x y) k) (LQ1 s0 A B N J) := by
  refine hoare_seq (R := fun r u => (r = none ∧ P' u) ∨ (r ≠ none ∧ LQ1 s0 A B N J r u)) ?_ ?_ ?_
  · refine hoare_ite ?_ (hoare_skip fun u _ ⟨hp, hc⟩ => Or.inl ⟨rfl, hstep u hp hc⟩)
    refine hoare_return fun u _ _ v hv => Or.inr ⟨by simp, ⟨(fun h => by cases h), fun w hw hw0 => ?_⟩⟩
    rw [ev_cw] at hv; cases hv
    simp only [Option.some.injEq, PanSemResultExact.returned.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
    exact absurd hw.symm hw0
  · intro r t _ hr _ h
    rcases h with h | h
    · exact absurd h.1 hr
    · exact h.2
  · exact hoare_pre hk fun u _ h => by
      rcases h with h | h
      · exact h.2
      · exact absurd rfl h.1

private theorem hret1_eq {s0 : State σ} {A B N : BitVec 64} {P J : State σ → Prop}
    (hP : ∀ u, P u → EqPre s0.memory s0.memaddrs s0.be A B N.toNat) :
    Hoare σ guestCtx P ret1 (LQ1 s0 A B N J) := by
  refine hoare_return fun u _ hp v hv => ?_
  rw [ev_cw] at hv; cases hv
  exact ⟨(fun h => by cases h), fun _ _ _ => hP u hp⟩

private theorem hcWf1 {s0 : State σ} {A B N : BitVec 64} {P J : State σ → Prop} {k : Nat} {c : ProgHOL 64}
    (hP : ∀ u, P u → ∃ I, MS s0 A B N I u)
    (hA8 : A.toNat % 8 = 0) (hB8 : B.toNat % 8 = 0) (hk8 : k % 8 = 0)
    (hc : Hoare σ guestCtx (fun u => P u ∧ EqPre s0.memory s0.memaddrs s0.be A B (k + 8)) c (LQ1 s0 A B N J)) :
    Hoare σ guestCtx (fun u => P u ∧ EqPre s0.memory s0.memaddrs s0.be A B k) (.seq (cW fE k) c) (LQ1 s0 A B N J) := by
  refine hne1 (fun u ⟨hp, heq⟩ h0 => ⟨hp, fun j hj => ?_⟩) hc
  by_cases hjk : j < k
  · exact heq j hjk
  · obtain ⟨I, hms⟩ := hP u hp
    have h8 := eqPre_word hms.2.2.2.2.1 hms.2.2.2.2.2.1 hms.2.2.2.2.2.2 hA8 hB8 hk8
      (ev_fE hms.1 k) (ev_fE hms.2.1 k) h0 (j - k) (by omega)
    rwa [show k + (j - k) = j by omega] at h8

private theorem hcBf1 {s0 : State σ} {A B N : BitVec 64} {P J : State σ → Prop} {k : Nat} {c : ProgHOL 64}
    (hP : ∀ u, P u → ∃ I, MS s0 A B N I u)
    (hc : Hoare σ guestCtx (fun u => P u ∧ EqPre s0.memory s0.memaddrs s0.be A B (k + 1)) c (LQ1 s0 A B N J)) :
    Hoare σ guestCtx (fun u => P u ∧ EqPre s0.memory s0.memaddrs s0.be A B k) (.seq (cB fE k) c) (LQ1 s0 A B N J) := by
  refine hne1 (fun u ⟨hp, heq⟩ h0 => ⟨hp, fun j hj => ?_⟩) hc
  by_cases hjk : j < k
  · exact heq j hjk
  · obtain ⟨I, hms⟩ := hP u hp
    have hb := eqPre_byte hms.2.2.2.2.1 hms.2.2.2.2.2.1 hms.2.2.2.2.2.2
      (ev_fE hms.1 k) (ev_fE hms.2.1 k) h0
    rwa [show k = j by omega] at hb

private theorem ev_oE {u : State σ} {x : String} {Bx I : BitVec 64} (hB : DLk u x Bx) (hI : DLk u "i" I)
    (k : Nat) : ev u (oE x k) = some (.val (.word (Bx + BitVec.ofNat 64 (I.toNat + k)))) := by
  cases k with
  | zero =>
    rw [oE, ev_add2 (ev_lv_w hB) (ev_lv_w hI)]
    congr 3; apply BitVec.eq_of_toNat_eq; simp [BitVec.toNat_add, BitVec.toNat_ofNat]
  | succ k =>
    rw [oE, ev_add3 (ev_lv_w hB) (ev_lv_w hI) (ev_cw u (k + 1))]
    congr 3; apply BitVec.eq_of_toNat_eq; simp [BitVec.toNat_add, BitVec.toNat_ofNat]

private theorem hcWo1 {s0 : State σ} {A B N I : BitVec 64} {J : State σ → Prop} {k : Nat} {c : ProgHOL 64}
    (hA8 : A.toNat % 8 = 0) (hB8 : B.toNat % 8 = 0) (hI8 : I.toNat % 8 = 0) (hk8 : k % 8 = 0)
    (hc : Hoare σ guestCtx (fun u => MS s0 A B N I u ∧ EqPre s0.memory s0.memaddrs s0.be A B (I.toNat + k + 8)) c (LQ1 s0 A B N J)) :
    Hoare σ guestCtx (fun u => MS s0 A B N I u ∧ EqPre s0.memory s0.memaddrs s0.be A B (I.toNat + k)) (.seq (cW oE k) c) (LQ1 s0 A B N J) := by
  refine hne1 (fun u ⟨hms, heq⟩ h0 => ⟨hms, fun j hj => ?_⟩) hc
  by_cases hjk : j < I.toNat + k
  · exact heq j hjk
  · have h8 := eqPre_word hms.2.2.2.2.1 hms.2.2.2.2.2.1 hms.2.2.2.2.2.2 hA8 hB8 (by omega : (I.toNat + k) % 8 = 0)
      (ev_oE hms.1 hms.2.2.2.1 k) (ev_oE hms.2.1 hms.2.2.2.1 k) h0 (j - (I.toNat + k)) (by omega)
    rwa [show I.toNat + k + (j - (I.toNat + k)) = j by omega] at h8

private theorem hcBo1 {s0 : State σ} {A B N I : BitVec 64} {J : State σ → Prop} {k : Nat} {c : ProgHOL 64}
    (hc : Hoare σ guestCtx (fun u => MS s0 A B N I u ∧ EqPre s0.memory s0.memaddrs s0.be A B (I.toNat + k + 1)) c (LQ1 s0 A B N J)) :
    Hoare σ guestCtx (fun u => MS s0 A B N I u ∧ EqPre s0.memory s0.memaddrs s0.be A B (I.toNat + k)) (.seq (cB oE k) c) (LQ1 s0 A B N J) := by
  refine hne1 (fun u ⟨hms, heq⟩ h0 => ⟨hms, fun j hj => ?_⟩) hc
  by_cases hjk : j < I.toNat + k
  · exact heq j hjk
  · have hb := eqPre_byte hms.2.2.2.2.1 hms.2.2.2.2.2.1 hms.2.2.2.2.2.2
      (ev_oE hms.1 hms.2.2.2.1 k) (ev_oE hms.2.1 hms.2.2.2.1 k) h0
    rwa [show I.toNat + k = j by omega] at hb

private theorem hincI1 {s0 : State σ} {A B N I : BitVec 64} {step : Nat}
    (hN : I.toNat + step ≤ N.toNat) (hn : N.toNat < 2 ^ 62) :
    Hoare σ guestCtx
      (fun u => MS s0 A B N I u ∧ EqPre s0.memory s0.memaddrs s0.be A B (I.toNat + step))
      (incI step)
      (LQ1 s0 A B N (fun u => MS s0 A B N (I + BitVec.ofNat 64 step) u ∧
        (I + BitVec.ofNat 64 step).toNat = I.toNat + step ∧
        EqPre s0.memory s0.memaddrs s0.be A B (I + BitVec.ofNat 64 step).toNat)) := by
  refine hoare_assign fun u _ ⟨hms, heq⟩ v hv _ => ?_
  rw [ev_add2 (ev_lv_w hms.2.2.2.1) (ev_cw u step)] at hv; cases hv
  have hadd : (I + BitVec.ofNat 64 step).toNat = I.toNat + step := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
  refine ⟨fun _ => ⟨⟨dlk_set hms.1 (by decide), dlk_set hms.2.1 (by decide),
      dlk_set hms.2.2.1 (by decide), dlk_self, hms.2.2.2.2.1, hms.2.2.2.2.2.1, hms.2.2.2.2.2.2⟩,
      hadd, by rw [hadd]; exact heq⟩, fun _ h _ => by cases h⟩

private def MW1 (s0 : State σ) (A B N : BitVec 64) (u : State σ) : Prop :=
  ∃ I : BitVec 64, MS s0 A B N I u ∧ I.toNat ≤ N.toNat ∧ I.toNat % 8 = 0 ∧
    EqPre s0.memory s0.memaddrs s0.be A B I.toNat

private def MB1 (s0 : State σ) (A B N : BitVec 64) (u : State σ) : Prop :=
  ∃ I : BitVec 64, MS s0 A B N I u ∧ I.toNat ≤ N.toNat ∧
    EqPre s0.memory s0.memaddrs s0.be A B I.toNat

/-- **`memeq` returns nonzero only when all `N` bytes agree (`¬ Dif`).** -/
theorem funSpec_memeq_nonzero :
    FunSpec σ guestCtx (nm "memeq") (fun vs s r _ => ∀ A B N : BitVec 64,
      vs = [.val (.word A), .val (.word B), .val (.word N)] → N.toNat < 2 ^ 62 →
      ∀ w : BitVec 64, r = .returned (.val (.word w)) → w ≠ 0 →
      ¬ Dif s.memory s.memaddrs s.be A B N) := by
  have hwl : ∀ {s0 : State σ} {A B N : BitVec 64} {J : State σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64},
      (∀ u, J u → J (decClockHOLFinite u)) →
      InitECandidate.Solver.Copy.NoBrk (σ := σ) body → NoCont σ body →
      Hoare σ guestCtx (fun u => J u ∧ CondTrue u c) body (LQ1 s0 A B N J) →
      Hoare σ guestCtx J (.while c body) (LQ1 s0 A B N (fun u => J u ∧ ev u c = some (.val (.word 0)))) := by
    intro s0 A B N J c body hclk hnb hnc hb s hs hJ htr
    have aux : ∀ k (u : State σ), u.clock = k → InCtx u guestCtx → J u →
        Tracked (evaluateHOLFiniteState u (.while c body)).1 →
        LQ1 s0 A B N (fun t => J t ∧ ev t c = some (.val (.word 0)))
          (evaluateHOLFiniteState u (.while c body)).1 (evaluateHOLFiniteState u (.while c body)).2 := by
      intro k
      induction k using Nat.strongRecOn with
      | ind k ih =>
        intro u hk hu hJu htu
        revert htu
        rw [evaluateHOLFiniteState_eq_evaluate_def u (.while c body)]
        dsimp only
        split
        · rename_i w hw
          by_cases h0 : w = 0
          · subst h0; rw [if_neg (not_not.mpr rfl)]; intro _; exact ⟨fun _ => ⟨hJu, hw⟩, fun _ h _ => by cases h⟩
          · rw [if_pos h0]
            split
            · intro ht; exact absurd ht (by simp)
            · rename_i hclk0
              have hu' : InCtx (decClockHOLFinite u) guestCtx := hu
              have hJu' : J (decClockHOLFinite u) := hclk u hJu
              have hc : CondTrue (decClockHOLFinite u) c := Spec.Inv.condTrue_decClock.mpr ⟨w, hw, h0⟩
              cases h1 : evaluateHOLFiniteState (decClockHOLFinite u) body with
              | mk r1 t1 =>
                dsimp only
                cases r1 with
                | none =>
                  intro ht2
                  have hres := hb (decClockHOLFinite u) hu' ⟨hJu', hc⟩ (by rw [h1]; trivial)
                  rw [h1] at hres; dsimp only at hres
                  have hJt1 := hres.1 rfl
                  have ht1_ctx : InCtx t1 guestCtx := by have := inCtx_eval hu' body; rw [h1] at this; exact this
                  have ht1_clk : t1.clock < k := by
                    have := evaluateHOLFiniteState_clock_le (decClockHOLFinite u) body
                    rw [h1] at this; dsimp only at this; simp only [decClockHOLFinite] at this; omega
                  exact ih t1.clock ht1_clk t1 rfl ht1_ctx hJt1 ht2
                | some rv =>
                  cases rv with
                  | «break» => exfalso; exact hnb (decClockHOLFinite u) (by rw [h1])
                  | «continue» => exfalso; exact hnc (decClockHOLFinite u) (by rw [h1])
                  | returned v =>
                    intro _
                    have hres := hb (decClockHOLFinite u) hu' ⟨hJu', hc⟩ (by rw [h1]; trivial)
                    rw [h1] at hres; dsimp only at hres
                    exact ⟨(fun h => by cases h), hres.2⟩
                  | exception eid ev =>
                    intro _; exact ⟨(fun h => by cases h), fun _ h _ => by cases h⟩
                  | finalFfi ev =>
                    intro _; exact ⟨(fun h => by cases h), fun _ h _ => by cases h⟩
                  | timeOut => intro ht; exact absurd ht (by simp)
                  | error => intro ht; exact absurd ht (by simp)
        · intro ht; exact absurd ht (by simp)
    exact aux s.clock s rfl hs hJ htr
  have nb_neRet : ∀ x y : ExpHOL 64, InitECandidate.Solver.Copy.NoBrk (σ := σ) (Spec.neRet x y) := by
    intro x y s; unfold Spec.neRet
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · split
      · rw [evaluateHOLFiniteState_skip]; simp
      · rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only; split <;> [simp; (split <;> simp)]
    · simp
  have nb_incI : ∀ k : Nat, InitECandidate.Solver.Copy.NoBrk (σ := σ) (incI k) := by
    intro k s; unfold incI
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only; split <;> [simp; split <;> simp]
  have nb_seq : ∀ {a b : ProgHOL 64}, InitECandidate.Solver.Copy.NoBrk (σ := σ) a →
      InitECandidate.Solver.Copy.NoBrk (σ := σ) b → InitECandidate.Solver.Copy.NoBrk (σ := σ) (.seq a b) := by
    intro a b ha hb s
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    cases h : evaluateHOLFiniteState s a with
    | mk r t =>
      cases r with
      | none => exact hb t
      | some rv => intro hbr; exact ha s (by rw [h]; exact hbr)
  have hnbW32 : InitECandidate.Solver.Copy.NoBrk (σ := σ) mqW32 :=
    nb_seq (nb_neRet _ _) (nb_seq (nb_neRet _ _) (nb_seq (nb_neRet _ _) (nb_seq (nb_neRet _ _) (nb_incI 32))))
  have hnbW8 : InitECandidate.Solver.Copy.NoBrk (σ := σ) mqW8 := nb_seq (nb_neRet _ _) (nb_incI 8)
  have hnbB8 : InitECandidate.Solver.Copy.NoBrk (σ := σ) mqB8 :=
    nb_seq (nb_neRet _ _) (nb_seq (nb_neRet _ _) (nb_seq (nb_neRet _ _) (nb_seq (nb_neRet _ _)
      (nb_seq (nb_neRet _ _) (nb_seq (nb_neRet _ _) (nb_seq (nb_neRet _ _) (nb_seq (nb_neRet _ _) (nb_incI 8))))))))
  have hnbB1 : InitECandidate.Solver.Copy.NoBrk (σ := σ) mqB1 := nb_seq (nb_neRet _ _) (nb_incI 1)
  have hncW32 : NoCont σ mqW32 := noContB_sound _ (by decide_cbv)
  have hncW8 : NoCont σ mqW8 := noContB_sound _ (by decide_cbv)
  have hncB8 : NoCont σ mqB8 := noContB_sound _ (by decide_cbv)
  have hncB1 : NoCont σ mqB1 := noContB_sound _ (by decide_cbv)
  intro vs body callee rs hl s hs hloc r hr A B N hvs hn w hret hw0 hdif
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A', B', C', hABC, -, -, -, hA, hB, hC'⟩ :=
    lookupCode_three_full Spec.code_memeq (by decide) (by decide) (by decide) hl
  rw [hvs] at hABC; simp only [List.cons.injEq, and_true] at hABC
  obtain ⟨rfl, rfl, rfl⟩ := hABC
  have hA0 : DLk s "a" A := by unfold DLk; rw [hloc]; exact hA
  have hB0 : DLk s "b" B := by unfold DLk; rw [hloc]; exact hB
  have hN0 : DLk s "n" N := by unfold DLk; rw [hloc]; exact hC'
  rw [mqBody_eq] at hr
  have hBody : Hoare σ guestCtx (fun t => t = s) mqBody (LQ1 s A B N (fun _ => True)) := by
    unfold mqBody
    refine hoare_dec fun u _ hu v hv _ => ?_
    rcases hu.symm with rfl
    rw [ev_cw] at hv; cases hv
    have hms0 : MS s A B N 0 (setVarHOLFinite (nm "i") (.val (.word (BitVec.ofNat 64 0))) s) :=
      ⟨dlk_set hA0 (by decide), dlk_set hB0 (by decide), dlk_set hN0 (by decide), dlk_self, rfl, rfl, rfl⟩
    refine hseqL1 (R := MB1 s A B N) ?_ ?_
    · refine hoare_ite ?_ (hoare_skip fun t _ ⟨ht0, _⟩ => by
        subst ht0; exact ⟨fun _ => ⟨0, hms0, by simp, fun j hj => by simp at hj⟩, fun _ h _ => by cases h⟩)
      intro t ht ⟨ht0, w1, hw1, h01⟩ htr
      subst ht0
      obtain ⟨hA8, hB8⟩ := alE_true hms0.1 hms0.2.1 hw1 h01
      have hP0 : ∀ u, u = setVarHOLFinite (nm "i") (.val (.word 0)) s → ∃ I, MS s A B N I u :=
        fun u hu => ⟨0, hu ▸ hms0⟩
      have hAl : Hoare σ guestCtx (fun u => u = setVarHOLFinite (nm "i") (.val (.word 0)) s ∧
          EqPre s.memory s.memaddrs s.be A B 0) mqAl (LQ1 s A B N (MB1 s A B N)) := by
        unfold mqAl
        refine hseqL1 (R := fun u => u = setVarHOLFinite (nm "i") (.val (.word 0)) s ∧ EqPre s.memory s.memaddrs s.be A B 0) ?_ ?_
        · refine hoare_ite ?_ (hoare_skip fun u _ h => ⟨fun _ => h.1, fun _ h' _ => by cases h'⟩)
          intro u hu ⟨⟨hu0, heq0⟩, w2, hw2, h02⟩ htr2
          have h20 : N.toNat = 20 := by
            have e := cmp_eq_true (ev_lv_w (hu0 ▸ hms0.2.2.1)) (ev_cw u 20) hw2 h02
            rw [e]; rfl
          exact (hcWf1 hP0 hA8 hB8 (by decide) (hcWf1 hP0 hA8 hB8 (by decide)
            (hcBf1 hP0 (hcBf1 hP0 (hcBf1 hP0 (hcBf1 hP0 (hret1_eq (fun _ h => by rw [h20]; exact h.2))))))))
            u hu ⟨hu0, heq0⟩ htr2
        refine hseqL1 (R := fun u => u = setVarHOLFinite (nm "i") (.val (.word 0)) s ∧ EqPre s.memory s.memaddrs s.be A B 0) ?_ ?_
        · refine hoare_ite ?_ (hoare_skip fun u _ h => ⟨fun _ => h.1, fun _ h' _ => by cases h'⟩)
          intro u hu ⟨⟨hu0, heq0⟩, w2, hw2, h02⟩ htr2
          have h32 : N.toNat = 32 := by
            have e := cmp_eq_true (ev_lv_w (hu0 ▸ hms0.2.2.1)) (ev_cw u 32) hw2 h02
            rw [e]; rfl
          exact (hcWf1 hP0 hA8 hB8 (by decide) (hcWf1 hP0 hA8 hB8 (by decide)
            (hcWf1 hP0 hA8 hB8 (by decide) (hcWf1 hP0 hA8 hB8 (by decide)
              (hret1_eq (fun _ h => by rw [h32]; exact h.2))))))
            u hu ⟨hu0, heq0⟩ htr2
        refine hseqL1 (R := fun u => u = setVarHOLFinite (nm "i") (.val (.word 0)) s ∧ EqPre s.memory s.memaddrs s.be A B 0) ?_ ?_
        · refine hoare_ite ?_ (hoare_skip fun u _ h => ⟨fun _ => h.1, fun _ h' _ => by cases h'⟩)
          intro u hu ⟨⟨hu0, heq0⟩, w2, hw2, h02⟩ htr2
          have h52 : N.toNat = 52 := by
            have e := cmp_eq_true (ev_lv_w (hu0 ▸ hms0.2.2.1)) (ev_cw u 52) hw2 h02
            rw [e]; rfl
          exact (hcWf1 hP0 hA8 hB8 (by decide) (hcWf1 hP0 hA8 hB8 (by decide)
            (hcWf1 hP0 hA8 hB8 (by decide) (hcWf1 hP0 hA8 hB8 (by decide)
              (hcWf1 hP0 hA8 hB8 (by decide) (hcWf1 hP0 hA8 hB8 (by decide)
                (hcBf1 hP0 (hcBf1 hP0 (hcBf1 hP0 (hcBf1 hP0
                  (hret1_eq (fun _ h => by rw [h52]; exact h.2))))))))))))
            u hu ⟨hu0, heq0⟩ htr2
        have hW32 : Hoare σ guestCtx (MW1 s A B N) (.while (geN 32) mqW32) (LQ1 s A B N (MW1 s A B N)) := by
          refine hoare_post (hwl (fun _ ⟨I, h1, h2, h3, h4⟩ => ⟨I, h1, h2, h3, h4⟩) hnbW32 hncW32 ?_)
            (fun r t _ _ h => ⟨fun hr => (h.1 hr).1, h.2⟩)
          intro u hu ⟨⟨I, hms, hIN, hI8, heq⟩, hc⟩ htr2
          have h32 : I.toNat + 32 ≤ N.toNat := geN_true hms.2.2.1 hms.2.2.2.1 hc (by omega)
          refine hoare_post (hcWo1 hA8 hB8 hI8 (by decide) (hcWo1 hA8 hB8 hI8 (by decide)
            (hcWo1 hA8 hB8 hI8 (by decide) (hcWo1 hA8 hB8 hI8 (by decide) (hincI1 h32 hn)))))
            (fun r t _ _ h => ⟨fun hr => let ⟨h1, h2, h3⟩ := h.1 hr; ⟨_, h1, by omega, by omega, h3⟩, h.2⟩)
            u hu ⟨hms, by simpa using heq⟩ htr2
        have hW8 : Hoare σ guestCtx (MW1 s A B N) (.while (geN 8) mqW8) (LQ1 s A B N (MB1 s A B N)) := by
          refine hoare_post (hwl (fun _ ⟨I, h1, h2, h3, h4⟩ => ⟨I, h1, h2, h3, h4⟩) hnbW8 hncW8 ?_)
            (fun r t _ _ h => ⟨fun hr => let ⟨I, h1, h2, _, h4⟩ := (h.1 hr).1; ⟨I, h1, h2, h4⟩, h.2⟩)
          intro u hu ⟨⟨I, hms, hIN, hI8, heq⟩, hc⟩ htr2
          have h8 : I.toNat + 8 ≤ N.toNat := geN_true hms.2.2.1 hms.2.2.2.1 hc (by omega)
          refine hoare_post (hcWo1 hA8 hB8 hI8 (by decide) (hincI1 h8 hn))
            (fun r t _ _ h => ⟨fun hr => let ⟨h1, h2, h3⟩ := h.1 hr; ⟨_, h1, by omega, by omega, h3⟩, h.2⟩)
            u hu ⟨hms, by simpa using heq⟩ htr2
        exact hoare_pre (hseqL1 hW32 hW8) fun u _ ⟨hu0, heq0⟩ =>
          ⟨0, hu0 ▸ hms0, by simp, by simp, by simpa using heq0⟩
      exact hAl _ ht ⟨rfl, fun j hj => by simp at hj⟩ htr
    · unfold mqTail
      have hB8 : Hoare σ guestCtx (MB1 s A B N) (.while (geN 8) mqB8) (LQ1 s A B N (MB1 s A B N)) := by
        refine hoare_post (hwl (fun _ ⟨I, h1, h2, h3⟩ => ⟨I, h1, h2, h3⟩) hnbB8 hncB8 ?_)
          (fun r t _ _ h => ⟨fun hr => (h.1 hr).1, h.2⟩)
        intro u hu ⟨⟨I, hms, hIN, heq⟩, hc⟩ htr2
        have h8 : I.toNat + 8 ≤ N.toNat := geN_true hms.2.2.1 hms.2.2.2.1 hc (by omega)
        refine hoare_post (hcBo1 (hcBo1 (hcBo1 (hcBo1 (hcBo1 (hcBo1 (hcBo1 (hcBo1 (hincI1 h8 hn)))))))))
          (fun r t _ _ h => ⟨fun hr => let ⟨h1, h2, h3⟩ := h.1 hr; ⟨_, h1, by omega, h3⟩, h.2⟩)
          u hu ⟨hms, by simpa using heq⟩ htr2
      have hB1 : Hoare σ guestCtx (MB1 s A B N) (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) mqB1)
          (LQ1 s A B N (fun u => EqPre s.memory s.memaddrs s.be A B N.toNat)) := by
        refine hoare_post (hwl (fun _ ⟨I, h1, h2, h3⟩ => ⟨I, h1, h2, h3⟩) hnbB1 hncB1 ?_)
          (fun r t _ _ h => ⟨fun hr => ?_, h.2⟩)
        · intro u hu ⟨⟨I, hms, hIN, heq⟩, w2, hw2, h02⟩ htr2
          obtain ⟨a, b, ha, hb', hab⟩ := cmp_true hw2 h02
          rw [ev_lv_w hms.2.2.2.1] at ha; rw [ev_lv_w hms.2.2.1] at hb'; cases ha; cases hb'
          have hlt : I.toNat < N.toNat := by simp only [wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hab; exact hab
          refine hoare_post (hcBo1 (hincI1 (by omega : I.toNat + 1 ≤ N.toNat) hn))
            (fun r t _ _ h => ⟨fun hr => let ⟨h1, h2, h3⟩ := h.1 hr; ⟨_, h1, by omega, h3⟩, h.2⟩)
            u hu ⟨hms, by simpa using heq⟩ htr2
        · obtain ⟨⟨I, hms, hIN, heq⟩, hc0⟩ := h.1 hr
          obtain ⟨a, b, ha, hb', hab⟩ := cmp_false hc0
          rw [ev_lv_w hms.2.2.2.1] at ha; rw [ev_lv_w hms.2.2.1] at hb'; cases ha; cases hb'
          have hge : N.toNat ≤ I.toNat := by simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def] at hab; omega
          have : I.toNat = N.toNat := by omega
          rwa [this] at heq
      exact hseqL1 hB8 (hseqL1 hB1 (hret1_eq fun _ h => h))
  have H := hBody s hs rfl (by rw [hr, hret]; trivial)
  rw [hr, hret] at H
  have heq := H.2 w rfl hw0
  obtain ⟨j, hj, hne⟩ := hdif
  exact hne (heq j hj)

/-! ## 3. `htab_get` returning `0` ⇒ `WalkFrom` miss; `htab_set` on a miss increments `CNT` by `+1` -/

def HtabMiss (m : Mem) (d : BitVec 64 → Prop) (be : Bool) (T key : BitVec 64) : Prop :=
  ∃ ℓ : BitVec 64, WalkFrom m d be T key (hdr m T 56) ℓ ∧
    (ℓ = 0 ∨ Dif m d be (keyPtr m T ℓ) key (hdr m T 0))

theorem funSpec_htab_get_miss :
    FunSpec σ guestCtx (nm "htab_get") (fun vs s r _ => ∀ T key : BitVec 64,
      vs = [.val (.word T), .val (.word key)] → (hdr s.memory T 0).toNat < 2 ^ 62 →
      ∀ v1 : BitVec 64, r = .returned (wv [0, v1]) →
      HtabMiss s.memory s.memaddrs s.be T key) := by
  intro vs body callee rs hl s hs hloc r hr T key hvs hKL v1 hret
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, hAB, -, -, hA, hB⟩ :=
    lookupCode_two Spec.Mpt.Leaves.code_htab_get (by decide) hl
  rw [hvs] at hAB; simp only [List.cons.injEq, and_true] at hAB
  obtain ⟨rfl, rfl⟩ := hAB
  have hT0 : DLk s "t" T := by unfold DLk; rw [hloc]; exact hA
  have hk0 : DLk s "key" key := by unfold DLk; rw [hloc]; exact hB
  have H : Hoare σ guestCtx (fun u => u = s) Spec.Mpt.Leaves.hgBody
      (fun r' _ => ∀ v', r' = some (.returned (wv [0, v'])) → HtabMiss s.memory s.memaddrs s.be T key) := by
    unfold Spec.Mpt.Leaves.hgBody
    refine hoare_decCallS (funSpec_find_set guestCtx_code) fun u _ hu vs1 hvs1 callee1 v st hRf _ hsh => ?_
    rcases hu.symm with rfl
    obtain ⟨hfind, hmst, hbst, hdst, -⟩ := hRf
    obtain ⟨va, vb, rfl, hva, hvb⟩ := evs_two_inv hvs1
    rw [ev_lv_w hT0] at hva; rw [ev_lv_w hk0] at hvb; cases hva; cases hvb
    obtain ⟨ℓ, rfl⟩ := val_of_shapeEq_one' hsh
    have hw : WalkFrom s.memory s.memaddrs s.be T key (hdr s.memory T 56) ℓ := hfind T key rfl ℓ rfl
    set u1 := setVarHOLFinite (nm "leaf") (.val (.word ℓ)) { st with locals := s.locals }
    have hT1 : DLk u1 "t" T := dlk_set hT0 (by decide)
    have hk1 : DLk u1 "key" key := dlk_set hk0 (by decide)
    have hL1 : DLk u1 "leaf" ℓ := dlk_self
    refine hoare_seq (R := fun r' t => (r' = none ∧ t = u1 ∧ ℓ ≠ 0) ∨
        (r' ≠ none ∧ ∀ v', r' = some (.returned (wv [0, v'])) → HtabMiss s.memory s.memaddrs s.be T key)) ?_ ?_ ?_
    · refine hoare_ite ?_ (hoare_skip fun t _ ⟨ht0, hc0⟩ => Or.inl ⟨rfl, ht0, cmp_eq_false (ev_lv_w (ht0 ▸ hL1)) (ev_cw t 0) hc0⟩)
      refine hoare_return fun t _ ⟨ht0, w, hw', h0⟩ v' _ => Or.inr ⟨by simp, fun _ _ => ?_⟩
      have hℓ0 := cmp_eq_true (ev_lv_w (ht0 ▸ hL1)) (ev_cw t 0) hw' h0
      exact ⟨ℓ, hw, Or.inl hℓ0⟩
    · intro r' t _ hr' _ h; exact h.elim (fun h1 => absurd h1.1 hr') (fun h2 => h2.2)
    · refine hoare_pre (P := fun t => t = u1 ∧ ℓ ≠ 0) ?_ (fun t _ h => by rcases h with ⟨-, h1, h2⟩ | ⟨h1, -⟩; exact ⟨h1, h2⟩; exact absurd rfl h1)
      refine hoare_dec fun t _ ⟨ht0, hℓ⟩ vkl hvkl _ => ?_
      subst ht0
      have ekl : vkl = .val (.word (hdr s.memory T 0)) := by
        have h1 := ev_tLoad_w hT1 hvkl; rw [h1]; show ValueHOL.val (.word (rd st.memory _)) = _; rw [hmst]; rfl
      subst ekl
      refine hoare_dec fun t2 _ ht2 vst hvst _ => ?_
      subst ht2
      have hT1b : DLk (setVarHOLFinite (nm "klen") (.val (.word (hdr s.memory T 0))) u1) "t" T :=
        dlk_set hT1 (by decide)
      have est : vst = .val (.word (hdr s.memory T 8)) := by
        have h1 := ev_tLoad_w hT1b hvst; rw [h1]; show ValueHOL.val (.word (rd st.memory _)) = _; rw [hmst]; rfl
      subst est
      refine hoare_dec fun t3 _ ht3 vks hvks _ => ?_
      subst ht3
      have hT1c : DLk (setVarHOLFinite (nm "stride") (.val (.word (hdr s.memory T 8)))
          (setVarHOLFinite (nm "klen") (.val (.word (hdr s.memory T 0))) u1)) "t" T :=
        dlk_set hT1b (by decide)
      have eks : vks = .val (.word (hdr s.memory T 32)) := by
        have h1 := ev_tLoad_w hT1c hvks; rw [h1]; show ValueHOL.val (.word (rd st.memory _)) = _; rw [hmst]; rfl
      subst eks
      refine hoare_decCallS (funSpec_memeq_set guestCtx_code) fun t4 _ ht4 vs2 hvs2 callee2 vm st2 hRm _ hshm => ?_
      subst ht4
      obtain ⟨hdz, hm2, hb2, hd2, -⟩ := hRm
      obtain ⟨a1, a2, a3, rfl, ha1, ha2, ha3⟩ := evs_three_inv hvs2
      have hL4 : DLk (setVarHOLFinite (nm "keys") (.val (.word (hdr s.memory T 32)))
          (setVarHOLFinite (nm "stride") (.val (.word (hdr s.memory T 8)))
            (setVarHOLFinite (nm "klen") (.val (.word (hdr s.memory T 0))) u1))) "leaf" ℓ :=
        dlk_set (dlk_set (dlk_set hL1 (by decide)) (by decide)) (by decide)
      have hk4 : DLk (setVarHOLFinite (nm "keys") (.val (.word (hdr s.memory T 32)))
          (setVarHOLFinite (nm "stride") (.val (.word (hdr s.memory T 8)))
            (setVarHOLFinite (nm "klen") (.val (.word (hdr s.memory T 0))) u1))) "key" key :=
        dlk_set (dlk_set (dlk_set hk1 (by decide)) (by decide)) (by decide)
      have hkl4 : DLk (setVarHOLFinite (nm "keys") (.val (.word (hdr s.memory T 32)))
          (setVarHOLFinite (nm "stride") (.val (.word (hdr s.memory T 8)))
            (setVarHOLFinite (nm "klen") (.val (.word (hdr s.memory T 0))) u1))) "klen" (hdr s.memory T 0) :=
        dlk_set (dlk_set dlk_self (by decide)) (by decide)
      have hst4 : DLk (setVarHOLFinite (nm "keys") (.val (.word (hdr s.memory T 32)))
          (setVarHOLFinite (nm "stride") (.val (.word (hdr s.memory T 8)))
            (setVarHOLFinite (nm "klen") (.val (.word (hdr s.memory T 0))) u1))) "stride" (hdr s.memory T 8) :=
        dlk_set dlk_self (by decide)
      have hks4 : DLk (setVarHOLFinite (nm "keys") (.val (.word (hdr s.memory T 32)))
          (setVarHOLFinite (nm "stride") (.val (.word (hdr s.memory T 8)))
            (setVarHOLFinite (nm "klen") (.val (.word (hdr s.memory T 0))) u1))) "keys" (hdr s.memory T 32) :=
        dlk_self
      rw [ev_add2 (ev_lv_w hks4) (ev_mul2 (ev_lv_w hL4) (ev_lv_w hst4))] at ha1
      rw [ev_lv_w hk4] at ha2; rw [ev_lv_w hkl4] at ha3
      cases ha1; cases ha2; cases ha3
      obtain ⟨wm, rfl⟩ := val_of_shapeEq_one' hshm
      set u5 := setVarHOLFinite (nm "eq") (.val (.word wm)) { st2 with locals := _ }
      have heq5 : DLk u5 "eq" wm := dlk_self
      refine hoare_seq (R := fun r' t => (r' = none ∧ t = u5) ∨
          (r' ≠ none ∧ ∀ v', r' = some (.returned (wv [0, v'])) → HtabMiss s.memory s.memaddrs s.be T key)) ?_ ?_ ?_
      · refine hoare_ite ?_ (hoare_skip fun t _ ⟨ht0, _⟩ => Or.inl ⟨rfl, ht0⟩)
        refine hoare_return fun t _ ⟨ht0, w, hw', h0⟩ v' _ => Or.inr ⟨by simp, fun _ _ => ?_⟩
        have hwm0 := cmp_eq_true (ev_lv_w (ht0 ▸ heq5)) (ev_cw t 0) hw' h0
        subst hwm0
        have hd0 := hdz (keyPtr s.memory T ℓ) key (hdr s.memory T 0) rfl
          (by show (hdr s.memory T 0).toNat < 2 ^ 62; exact hKL) rfl
        have e1 : (callEntryStateHOLFinite (setVarHOLFinite (nm "keys") (.val (.word (hdr s.memory T 32)))
          (setVarHOLFinite (nm "stride") (.val (.word (hdr s.memory T 8)))
            (setVarHOLFinite (nm "klen") (.val (.word (hdr s.memory T 0))) u1))) callee2).memory = s.memory := hmst
        have e2 : (callEntryStateHOLFinite (setVarHOLFinite (nm "keys") (.val (.word (hdr s.memory T 32)))
          (setVarHOLFinite (nm "stride") (.val (.word (hdr s.memory T 8)))
            (setVarHOLFinite (nm "klen") (.val (.word (hdr s.memory T 0))) u1))) callee2).memaddrs = s.memaddrs := hdst
        have e3 : (callEntryStateHOLFinite (setVarHOLFinite (nm "keys") (.val (.word (hdr s.memory T 32)))
          (setVarHOLFinite (nm "stride") (.val (.word (hdr s.memory T 8)))
            (setVarHOLFinite (nm "klen") (.val (.word (hdr s.memory T 0))) u1))) callee2).be = s.be := hbst
        rw [e1, e2, e3] at hd0
        exact ⟨ℓ, hw, Or.inr hd0⟩
      · intro r' t _ hr' _ h; exact h.elim (fun h1 => absurd h1.1 hr') (fun h2 => h2.2)
      · refine hoare_pre (P := fun t => t = u5) ?_ (fun t _ h => by rcases h with ⟨-, h1⟩ | ⟨h1, -⟩; exact h1; exact absurd rfl h1)
        refine hoare_return fun t _ _ v' hv' v'' hret' => ?_
        exfalso
        simp only [ev, evalHOLExact] at hv'
        obtain ⟨xs, hls, hv''⟩ := Option.map_eq_some_iff.mp hv'
        obtain ⟨x1, xs1, rfl, hx1, _⟩ := evs_cons_inv hls
        rw [ev_cw] at hx1; cases hx1
        rw [← hv''] at hret'
        simp only [wv, List.map, Option.some.injEq, PanSemResultExact.returned.injEq, ValueHOL.rStruct.injEq,
          List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hret'
        exact absurd hret'.1 (by decide)
  have hres := H s hs rfl (by rw [hr, hret]; trivial)
  rw [hr, hret] at hres
  exact hres v1 rfl

private theorem setSplice_miss_hoare (s0 : State σ)
    {T key val H0 dv ℓ : BitVec 64} {L : BitVec 64 → Prop} {fl : List (BitVec 64)}
    (hctx : SetCtx s0.memory s0.memaddrs s0.be T key H0 L fl)
    (hhp : s0.globals.lookup hpN = some (.val (.word H0))) (hℓ : ℓ ≠ 0)
    (hw : WalkFrom s0.memory s0.memaddrs s0.be T key (hdr s0.memory T 56) ℓ)
    (hdif0 : Dif s0.memory s0.memaddrs s0.be (keyPtr s0.memory T ℓ) key (hdr s0.memory T 0))
    (hfd : FDPost s0.memory s0.memaddrs s0.be key (keyPtr s0.memory T ℓ) (hdr s0.memory T 0) dv) :
    Hoare σ guestCtx (SLE s0 T key val dv ℓ) setSplice
      (fun r' u => ∀ v', r' = some (.returned v') →
        CNT u.memory T = CNT s0.memory T + 1 ∧ ∀ g, g ≠ hpN → u.globals.lookup g = s0.globals.lookup g) := by
  unfold setSplice
  refine hoare_decCallS (funSpec_new_leaf guestCtx_code)
    fun t _ ⟨⟨hFm, hFmd, hFb, hFg, hFt, hFk, hFv, hFd, _⟩, p, n, hp, hn, hpth, hwn, hn0, hdn⟩ vs4 hvs4 callee4 vnl stL hRL _ _ => ?_
  obtain ⟨a1, a2, a3, rfl, h1, h2, h3⟩ := evs_three_inv hvs4
  rw [ev_lv_w hFt] at h1; rw [ev_lv_w hFk] at h2; rw [ev_lv_w hFv] at h3; cases h1; cases h2; cases h3
  obtain ⟨nl, H1, rfl, hp1, ⟨mN, mC, hNN, hcp, hmem⟩, hgo, hgd, hgb⟩ :=
    hRL T key val H0 fl rfl (by show NLPre t.memory _ _ _ _; rw [hFm]; exact setCtx_nlpre hctx)
      (by show t.globals.lookup hpN = _; rw [hFg]; exact hhp) vnl rfl
  dsimp only [callEntryStateHOLFinite] at hNN hcp
  rw [hFm, hFmd, hFb] at hNN; rw [hFmd, hFb] at hcp
  have hL := nl_post (setCtx_nlpre hctx) hNN hcp (val := val)
  rw [← hmem] at hL
  set unl := setVarHOLFinite (nm "nl") (.val (.word nl)) { stL with locals := t.locals }
  have hT1 : DLk unl "t" T := dlk_set hFt (by decide)
  have hk1 : DLk unl "key" key := dlk_set hFk (by decide)
  have hd1 : DLk unl "d" dv := dlk_set hFd (by decide)
  have hp1' : DLk unl "p" p := dlk_set hp (by decide)
  have hn1 : DLk unl "n" n := dlk_set hn (by decide)
  have hnl1 : DLk unl "nl" nl := dlk_self
  refine hoare_decCallS (funSpec_new_internal guestCtx_code) fun u' _ hu' vs5 hvs5 callee5 vni stN hRN _ _ => ?_
  subst hu'
  obtain ⟨b1, b2, rfl, hb1, hb2⟩ := evs_two_inv hvs5
  rw [ev_lv_w hT1] at hb1; rw [ev_lv_w hd1] at hb2; cases hb1; cases hb2
  obtain ⟨ni, H2, rfl, hp2, ⟨mN2, hNN2, hmem2⟩, hgo2, hgd2, hgb2⟩ :=
    hRN T dv H1 fl.tail rfl (nl_nnpre hctx hL) hp1 vni rfl
  dsimp only [callEntryStateHOLFinite] at hNN2 hgd2 hgb2 hgd hgb
  change NNPost stL.memory mN2 stL.memaddrs stL.be T fl.tail H1 H2 ni at hNN2
  change stN.memaddrs = stL.memaddrs at hgd2
  change stN.be = stL.be at hgb2
  rw [hgd, hFmd] at hNN2 hgd2
  rw [hgb, hFb] at hNN2 hgb2
  set uni := setVarHOLFinite (nm "ni") (.val (.word ni)) { stN with locals := unl.locals }
  have hT2 : DLk uni "t" T := dlk_set hT1 (by decide)
  have hk2 : DLk uni "key" key := dlk_set hk1 (by decide)
  have hd2 : DLk uni "d" dv := dlk_set hd1 (by decide)
  have hp2' : DLk uni "p" p := dlk_set hp1' (by decide)
  have hn2 : DLk uni "n" n := dlk_set hn1 (by decide)
  have hnl2 : DLk uni "nl" nl := dlk_set hnl1 (by decide)
  have hni2 : DLk uni "ni" ni := dlk_self
  generalize huni : uni = u2 at hT2 hk2 hd2 hp2' hn2 hnl2 hni2 ⊢
  have hu2_st : u2.memory = stN.memory ∧ u2.globals = stN.globals ∧ u2.memaddrs = stN.memaddrs ∧ u2.be = stN.be := by
    subst huni; exact ⟨rfl, rfl, rfl, rfl⟩
  refine hoare_seq (R := fun r' u => r' = none ∧ u = setVarHOLFinite (nm "nodes") (.val (.word (hdr stN.memory T 40))) u2)
    (hoare_assign fun u _ hu v6 hv6 _ => by
      subst hu; rw [ev_tLoad_w hT2 hv6, hu2_st.1]; exact ⟨rfl, rfl⟩)
    (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
  refine hoare_pre (P := fun u => u = setVarHOLFinite (nm "nodes") (.val (.word (hdr stN.memory T 40))) u2) ?_ (fun _ _ h => h.2)
  have L3 : ∀ {x : String} {w : BitVec 64}, DLk u2 x w → nm "nodes" ≠ nm x →
      ∀ t' : State σ, t'.locals = (setVarHOLFinite (nm "nodes") (.val (.word (hdr stN.memory T 40))) u2).locals → DLk t' x w :=
    fun h hne t' hl => dlk_of hl (dlk_set h hne)
  refine hoare_post (X := guestCtx) (hoare_pre (setStores_hoare (X := guestCtx) (mI := stN.memory) (G := stN.globals) (D0 := s0.memaddrs) (B0 := s0.be)
    (L3 hT2 (by decide)) (fun t' hl => dlk_of hl dlk_self) (L3 hni2 (by decide)) (L3 hnl2 (by decide))
    (L3 hn2 (by decide)) (L3 hp2' (by decide)) (L3 hk2 (by decide)) (L3 hd2 (by decide))
    (fun c hc t' hsl w => ?_))
    (fun _ _ hu3 => by subst hu3; exact ⟨hu2_st.1, rfl, hu2_st.2.1, hu2_st.2.2.1.trans hgd2, hu2_st.2.2.2.trans hgb2⟩))
    (fun r' t' _ _ h => h)
  intro v' _
  rw [hmem2] at hc hsl
  obtain ⟨hdlt, hpre, x, y, hx, hy, hxy⟩ : dv.toNat < 8 * (hdr s0.memory T 0).toNat ∧
      (∀ c' : BitVec 64, c'.toNat < dv.toNat → kbit s0.memory s0.memaddrs s0.be key c' = kbit s0.memory s0.memaddrs s0.be (keyPtr s0.memory T ℓ) c') ∧
      ∃ x y, kbit s0.memory s0.memaddrs s0.be key dv = some x ∧ kbit s0.memory s0.memaddrs s0.be (keyPtr s0.memory T ℓ) dv = some y ∧ x ≠ y := by
    rcases hfd with h | ⟨-, heq⟩
    · exact h
    · exfalso; obtain ⟨j, hj, hne⟩ := hdif0; exact hne (heq j hj).symm
  have hr0 : hdr s0.memory T 56 ≠ 0 := fun h => hℓ (by rw [h] at hw; exact walkFrom_functional hw .zero)
  have rl := (hctx.sh.root_live hr0).1
  obtain ⟨ln, -, hpc⟩ := pth_live hctx.sh hpth rl
  have hKB : (KB s0.memory T).toNat = 8 * (hdr s0.memory T 0).toNat := kb_toNat (by have := (lay_of_sep hctx.sep).KL; have := hctx.ex.bnd.1; omega)
  have hdv : dv.toNat < (KB s0.memory T).toNat := by rw [hKB]; exact hdlt
  obtain ⟨-, -, -, -, hnlf, hnif, -, -, -, -, -⟩ :=
    ins_alloc hctx.chain hctx.nd (fun x h => ⟨(hctx.fel x h).1, (hctx.fel x h).2.1⟩) hctx.ex.nx_le hL hNN2
  have nll : ∀ {z : BitVec 64}, (z ∈ fl ∨ NX s0.memory T ≤ z.toNat) → ¬ L z := fun hz h => by
    rcases hz with h1 | h1
    · exact (hctx.fel _ h1).2.2 h
    · have := hctx.ex.live_lt _ h; omega
  have hnnl : n ≠ nl := fun e => nll hnlf (e ▸ ln)
  have hnni : n ≠ ni := fun e => nll hnif (e ▸ ln)
  have hp' : p = 0 ∨ (p.toNat ≤ CAP s0.memory T ∧ p ≠ nl ∧ p ≠ ni ∧ p ≠ n) := by
    rcases hpc with ⟨h, -⟩ | ⟨lp, -, hlt, -⟩
    · exact Or.inl h
    · refine Or.inr ⟨live_le hctx.sh lp, fun e => nll hnlf (e ▸ lp), fun e => nll hnif (e ▸ lp), fun e => ?_⟩
      rw [e] at hlt; omega
  obtain ⟨hv, -, -, -, -, -⟩ := ins_view hctx.sep hctx.ex.bnd.1 hctx.sh.cnt_le hctx.chain hctx.nd
    (fun x h => ⟨(hctx.fel x h).1, (hctx.fel x h).2.1⟩) hctx.ex.nx_le hctx.h8 hctx.kw hctx.kout hL hNN2
    (live_le hctx.sh ln) hnnl hnni hp' hdv hc
  have hins := ins_ctx hctx.sh hctx.ex hctx.fel hv.nlfree hv.nifree hr0 hpth hwn hdv hdn hpre hx hy hxy
  have hcnt := ins_cnt hctx.sh hv hins
  rw [← hsl.1] at hcnt
  exact ⟨hcnt, fun g hgn => by
    show t'.globals.lookup g = s0.globals.lookup g
    rw [hsl.2.2.1, hgo2 g hgn]
    change stL.globals.lookup g = s0.globals.lookup g
    rw [hgo g hgn]
    change t.globals.lookup g = s0.globals.lookup g
    exact hFg g⟩

private theorem setC_miss_hoare (s0 : State σ)
    {T key val H0 ℓ : BitVec 64} {L : BitVec 64 → Prop} {fl : List (BitVec 64)}
    (hctx : SetCtx s0.memory s0.memaddrs s0.be T key H0 L fl)
    (hhp : s0.globals.lookup hpN = some (.val (.word H0))) (U : State σ)
    (hSU2 : SU s0 T key val ℓ U) (hℓ : ℓ ≠ 0)
    (hw : WalkFrom s0.memory s0.memaddrs s0.be T key (hdr s0.memory T 56) ℓ)
    (hdif0 : Dif s0.memory s0.memaddrs s0.be (keyPtr s0.memory T ℓ) key (hdr s0.memory T 0)) :
    Hoare σ guestCtx (fun t => t = U) setC
      (fun r' u => ∀ v', r' = some (.returned v') →
        CNT u.memory T = CNT s0.memory T + 1 ∧ ∀ g, g ≠ hpN → u.globals.lookup g = s0.globals.lookup g) := by
  unfold setC
  refine hoare_decCallS (funSpec_fd_set guestCtx_code) fun u _ hu vs3 hvs3 callee3 vfd st3 hRfd _ hshfd => ?_
  subst hu
  obtain ⟨hfd0, hm3, hb3, hd3, hg3⟩ := hRfd
  obtain ⟨a1, a2, a3, rfl, h1, h2, h3⟩ := evs_three_inv hvs3
  rw [ev_lv_w hSU2.k] at h1
  rw [setKey, ev_add2 (ev_lv_w hSU2.ks) (ev_mul2 (ev_lv_w hSU2.lf) (ev_lv_w hSU2.st))] at h2
  rw [ev_lv_w hSU2.kl] at h3; cases h1; cases h2; cases h3
  obtain ⟨dv, rfl⟩ := val_of_shapeEq_one' hshfd
  have hKL20 : (hdr s0.memory T 0).toNat ≤ 2 ^ 20 := by
    have := (lay_of_sep hctx.sep).KL; have := hctx.ex.bnd.1; omega
  have hfd : FDPost s0.memory s0.memaddrs s0.be key (keyPtr s0.memory T ℓ) (hdr s0.memory T 0) dv := by
    have h1 := hfd0 key (keyPtr s0.memory T ℓ) (hdr s0.memory T 0) rfl hKL20 dv rfl
    change FDPost u.memory u.memaddrs u.be key (keyPtr s0.memory T ℓ) (hdr s0.memory T 0) dv at h1
    rwa [hSU2.m, hSU2.md, hSU2.b] at h1
  have hm30 : st3.memory = s0.memory := hm3.trans hSU2.m
  have hd30 : st3.memaddrs = s0.memaddrs := hd3.trans hSU2.md
  have hb30 : st3.be = s0.be := hb3.trans hSU2.b
  have hg30 : ∀ g, st3.globals.lookup g = s0.globals.lookup g := fun g => (hg3 g).trans (hSU2.g g)
  set ud := setVarHOLFinite (nm "d") (.val (.word dv)) { st3 with locals := u.locals }
  have hTd : DLk ud "t" T := dlk_set hSU2.t (by decide)
  have hkd : DLk ud "key" key := dlk_set hSU2.k (by decide)
  have hvd : DLk ud "value" val := dlk_set hSU2.v (by decide)
  have hdd : DLk ud "d" dv := dlk_self
  refine hoare_dec fun u2 _ hu2 vn hvn _ => ?_; subst hu2
  have evn : vn = .val (.word (hdr s0.memory T 40)) := by
    rw [ev_tLoad_w hTd hvn]; show ValueHOL.val (HolWordLab.word (rd st3.memory _)) = _; rw [hm30]; rfl
  subst evn
  have hSFr : SFr s0 T key val dv (setVarHOLFinite (nm "nodes") (.val (.word (hdr s0.memory T 40))) ud) :=
    ⟨hm30, hd30, hb30, hg30, dlk_set hTd (by decide), dlk_set hkd (by decide),
      dlk_set hvd (by decide), dlk_set hdd (by decide), dlk_self⟩
  refine hoare_dec fun u3 _ hu3 vp hvp _ => ?_; subst hu3
  rw [ev_cw] at hvp; cases hvp
  have hF1 : SFr s0 T key val dv (setVarHOLFinite (nm "p") (.val (.word 0))
      (setVarHOLFinite (nm "nodes") (.val (.word (hdr s0.memory T 40))) ud)) :=
    sfr_set hSFr (by decide) (by decide) (by decide) (by decide) (by decide)
  refine hoare_dec fun u4 _ hu4 vr hvr _ => ?_; subst hu4
  have evr : vr = .val (.word (hdr s0.memory T 56)) := by
    rw [ev_tLoad_w hF1.2.2.2.2.1 hvr]
    show ValueHOL.val (HolWordLab.word (rd st3.memory _)) = _; rw [hm30]; rfl
  subst evr
  set un := setVarHOLFinite (nm "n") (.val (.word (hdr s0.memory T 56)))
      (setVarHOLFinite (nm "p") (.val (.word 0))
        (setVarHOLFinite (nm "nodes") (.val (.word (hdr s0.memory T 40))) ud))
  have hF0 : SFr s0 T key val dv un :=
    sfr_set hF1 (by decide) (by decide) (by decide) (by decide) (by decide)
  have hP0 : DLk un "p" 0 := dlk_set dlk_self (by decide)
  have hR0 : DLk un "n" (hdr s0.memory T 56) := dlk_self
  have hKB0 : (KB s0.memory T).toNat = 8 * (hdr s0.memory T 0).toNat := kb_toNat (by have := hctx.ex.bnd.1; omega)
  have hdK : dv.toNat ≤ (KB s0.memory T).toNat := by
    rw [hKB0]
    rcases hfd with h | ⟨-, heq⟩
    · exact le_of_lt h.1
    · exfalso; obtain ⟨j, hj, hne⟩ := hdif0; exact hne (heq j hj).symm
  refine hoare_seq (R := fun r' t => r' = none ∧ SLE s0 T key val dv ℓ t) ?_
    (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
  · refine hoare_pre (hoare_while (I := SLI s0 T key val dv ℓ) (fun _ h => h)
      (setLoop_body s0 T key val dv ℓ hdK) ?_)
      (fun t _ ht => by subst ht; exact ⟨hF0, 0, hdr s0.memory T 56, hP0, hR0, .start, hw⟩)
    rintro t _ ⟨-, p, n, -, hn, -, hwn⟩ h0
    exfalso
    obtain ⟨a, b, ha, hb, hne⟩ := cmp_false h0
    rw [ev_lv_w hn] at ha; rw [ev_cw] at hb; cases ha; cases hb
    have hz : n = 0 := by simpa [wordCmpHOL] using hne
    subst hz; exact hℓ (walkFrom_functional hwn .zero)
  exact hoare_post (X := guestCtx) (hoare_pre (setSplice_miss_hoare s0 hctx hhp hℓ hw hdif0 hfd) (fun _ _ h => h.2))
    (fun _ _ _ _ h v' hret' => h v' hret')

/-- On a miss (`HtabMiss`), a returning `htab_set(T, key, val)` strictly increments `CNT` by `+1`
and keeps every global other than `hpN`. -/
theorem funSpec_htab_set_miss :
    FunSpec σ guestCtx (nm "htab_set") (fun vs s r u => ∀ T key val H0 : BitVec 64,
      vs = [.val (.word T), .val (.word key), .val (.word val)] → TableWF s T →
      HtabMiss s.memory s.memaddrs s.be T key →
      s.globals.lookup hpN = some (.val (.word H0)) → H0.toNat ≤ Inv.heapEnd → H0.toNat % 8 = 0 →
      (∀ a, TableRegion s.memory T a → ¬ (H0.toNat ≤ a.toNat ∧ a.toNat < Inv.heapEnd)) →
      key.toNat + (hdr s.memory T 0).toNat ≤ 2 ^ 64 →
      (∀ a : BitVec 64, key.toNat ≤ a.toNat → a.toNat < key.toNat + (hdr s.memory T 0).toNat →
        ¬ TableRegion s.memory T a ∧ ¬ (H0.toNat ≤ a.toNat ∧ a.toNat < Inv.heapEnd)) →
      ∀ v, r = .returned v →
      CNT u.memory T = CNT s.memory T + 1 ∧ ∀ g, g ≠ hpN → u.globals.lookup g = s.globals.lookup g) := by
  intro vs body callee rs hl s0 hs hloc r hr T key val H0 hvs hwf hmiss hhp hhe h8 hout hkw hkout v hret
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, hABC, -, -, -, hA, hB, hC⟩ :=
    lookupCode_three_full code_htab_set (by decide) (by decide) (by decide) hl
  rw [hvs] at hABC; simp only [List.cons.injEq, and_true] at hABC
  obtain ⟨rfl, rfl, rfl⟩ := hABC
  have hT0 : DLk s0 "t" T := by unfold DLk; rw [hloc]; exact hA
  have hk0 : DLk s0 "key" key := by unfold DLk; rw [hloc]; exact hB
  have hv0 : DLk s0 "value" val := by unfold DLk; rw [hloc]; exact hC
  obtain ⟨hsep, L, hsh, hex⟩ := hwf
  obtain ⟨fl, hchain, hnd, hfel, hacc⟩ := hex.free
  have hctx : SetCtx s0.memory s0.memaddrs s0.be T key H0 L fl :=
    ⟨hsep, hsh, hex, hchain, hnd, hfel, hacc, hhe, h8, hout, hkw, hkout⟩
  obtain ⟨ℓ0, hw0, hmiss0⟩ := hmiss
  -- Re-walk `setBody` to witness `CNT u.memory T = CNT s0.memory T + 1` in both Branch A and Branch C
  -- (and rule out the `eq ≠ 0` overwrite branch via `funSpec_memeq_nonzero`!).
  have H : Hoare σ guestCtx (fun t => t = s0) setBody
      (fun r' u => ∀ v', r' = some (.returned v') →
        CNT u.memory T = CNT s0.memory T + 1 ∧ ∀ g, g ≠ hpN → u.globals.lookup g = s0.globals.lookup g) := by
    unfold setBody
    refine hoare_dec fun u _ hu v1 hv1 _ => ?_; rcases hu.symm with rfl
    have e1 : v1 = .val (.word (hdr s0.memory T 0)) := ev_tLoad_w hT0 hv1; subst e1
    refine hoare_dec fun u1 _ hu1 v2 hv2 _ => ?_; subst hu1
    have hT0a : DLk (setVarHOLFinite (nm "klen") (.val (.word (hdr s0.memory T 0))) s0) "t" T :=
      dlk_set hT0 (by decide)
    have e2 : v2 = .val (.word (hdr s0.memory T 8)) := ev_tLoad_w hT0a hv2; subst e2
    refine hoare_decCallS (funSpec_find_set guestCtx_code) fun s2 _ hs2 vs1 hvs1 callee1 v3 st hRf _ hsh3 => ?_
    subst hs2
    obtain ⟨hfind, hmst, hbst, hdst, hgst⟩ := hRf
    obtain ⟨va, vb, rfl, hva, hvb⟩ := evs_two_inv hvs1
    have hT0b : DLk (setVarHOLFinite (nm "stride") (.val (.word (hdr s0.memory T 8)))
        (setVarHOLFinite (nm "klen") (.val (.word (hdr s0.memory T 0))) s0)) "t" T :=
      dlk_set hT0a (by decide)
    have hk0b : DLk (setVarHOLFinite (nm "stride") (.val (.word (hdr s0.memory T 8)))
        (setVarHOLFinite (nm "klen") (.val (.word (hdr s0.memory T 0))) s0)) "key" key :=
      dlk_set (dlk_set hk0 (by decide)) (by decide)
    rw [ev_lv_w hT0b] at hva; rw [ev_lv_w hk0b] at hvb
    cases hva; cases hvb
    obtain ⟨ℓ, rfl⟩ := val_of_shapeEq_one' hsh3
    have hw : WalkFrom s0.memory s0.memaddrs s0.be T key (hdr s0.memory T 56) ℓ := hfind T key rfl ℓ rfl
    have hℓeq : ℓ = ℓ0 := walkFrom_functional hw hw0
    subst hℓeq
    refine hoare_dec fun u4 _ hu4 v4 hv4 _ => ?_; subst hu4
    set s3 := setVarHOLFinite (nm "leaf") (.val (.word ℓ))
        { st with locals := (setVarHOLFinite (nm "stride") (.val (.word (hdr s0.memory T 8)))
          (setVarHOLFinite (nm "klen") (.val (.word (hdr s0.memory T 0))) s0)).locals }
    have hT4 : DLk s3 "t" T := dlk_set hT0b (by decide)
    have e4 : v4 = .val (.word (hdr s0.memory T 32)) := by
      have h1 := ev_tLoad_w hT4 hv4; rw [h1]; show ValueHOL.val (.word (rd st.memory _)) = _; rw [hmst]; rfl
    subst e4
    set U := setVarHOLFinite (nm "keys") (.val (.word (hdr s0.memory T 32))) s3
    have hSU : SU s0 T key val ℓ U := ⟨hmst, hdst, hbst, hgst, dlk_set hT4 (by decide),
      dlk_set (dlk_set hk0b (by decide)) (by decide),
      dlk_set (dlk_set (dlk_set (dlk_set hv0 (by decide)) (by decide)) (by decide)) (by decide),
      dlk_set (dlk_set (dlk_set dlk_self (by decide)) (by decide)) (by decide),
      dlk_set (dlk_set dlk_self (by decide)) (by decide),
      dlk_set dlk_self (by decide), dlk_self⟩
    refine hoare_seq (R := fun r' t => (r' = none ∧ t = U ∧ ℓ ≠ 0) ∨
        (r' ≠ none ∧ ∀ v', r' = some (.returned v') →
          CNT t.memory T = CNT s0.memory T + 1 ∧ ∀ g, g ≠ hpN → t.globals.lookup g = s0.globals.lookup g)) ?_ ?_ ?_
    · refine hoare_ite ?_ (hoare_skip fun t _ ⟨ht0, hc0⟩ => Or.inl ⟨rfl, ht0, cmp_eq_false (ev_lv_w (ht0 ▸ hSU.lf)) (ev_cw t 0) hc0⟩)
      -- Branch A (`ℓ = 0`): `nl := htab_new_leaf; st (t + 56) nl; return 0`
      refine hoare_pre (P := fun t => t = U ∧ ℓ = 0) ?_
        (fun t _ ⟨ht0, w, hw', h0⟩ => ⟨ht0, cmp_eq_true (ev_lv_w (ht0 ▸ hSU.lf)) (ev_cw t 0) hw' h0⟩)
      refine hoare_decCallS (funSpec_new_leaf guestCtx_code) fun u _ ⟨hu, hℓ0⟩ vs2 hvs2 callee2 vnl stL hRL _ _ => ?_
      subst hu; subst hℓ0
      obtain ⟨a1, a2, a3, rfl, h1, h2, h3⟩ := evs_three_inv hvs2
      rw [ev_lv_w hSU.t] at h1; rw [ev_lv_w hSU.k] at h2; rw [ev_lv_w hSU.v] at h3; cases h1; cases h2; cases h3
      obtain ⟨nl, H1, rfl, hp1, ⟨mN, mC, hNN, hcp, hmem⟩, hgo, hgd, hgb⟩ :=
        hRL T key val H0 fl rfl (by show NLPre U.memory _ _ _ _; rw [hSU.m]; exact setCtx_nlpre hctx)
          (by show U.globals.lookup hpN = _; rw [hSU.g]; exact hhp) vnl rfl
      dsimp only [callEntryStateHOLFinite] at hNN hcp
      rw [hSU.m, hSU.md, hSU.b] at hNN; rw [hSU.md, hSU.b] at hcp
      have hL := nl_post (setCtx_nlpre hctx) hNN hcp (val := val)
      rw [← hmem] at hL
      have hT1 : DLk (setVarHOLFinite (nm "nl") (.val (.word nl)) { stL with locals := U.locals }) "t" T := dlk_set hSU.t (by decide)
      have hn1 : DLk (setVarHOLFinite (nm "nl") (.val (.word nl)) { stL with locals := U.locals }) "nl" nl := dlk_self
      refine hoare_pre (P := SL stL.memory _ stL.globals stL.memaddrs stL.be) ?_ (fun _ _ h => by subst h; exact ⟨rfl, rfl, rfl, rfl, rfl⟩)
      refine hseq (hstL (X := guestCtx) stL.memory (T + BitVec.ofNat 64 56) nl
        (fun _ _ hl => ev_fwdw (ev_tAddr (dlk_of hl hT1))) (fun _ _ hl => ev_fwd (ev_lv_w (dlk_of hl hn1)))) ?_
      refine hoare_return fun t' _ ⟨hm', _, hg', _, _⟩ _ _ => Or.inr ⟨by simp, fun _ _ => ?_⟩
      have h24 : hdr t'.memory T 24 = hdr s0.memory T 24 + BitVec.ofNat 64 1 := by
        rw [hm']; unfold hdr rd
        rw [upd_out (by intro heq; have := congrArg BitVec.toNat heq; simp [BitVec.toNat_add, BitVec.toNat_ofNat] at this; omega)]
        exact hL.e24
      have hc0 : CNT s0.memory T = 0 := by
        have hr0 : hdr s0.memory T 56 = 0 := by
          by_contra hne
          have hL0 : L 0 := by
            have hrl := (hsh.root_live hne).1
            generalize h0 : (0 : BitVec 64) = y at hw
            generalize hdr s0.memory T 56 = x at hw hrl
            induction hw with
            | zero => exact hrl
            | leaf _ _ => subst h0; exact hrl
            | left _ hne2 _ _ ih => exact ih h0 (hsh.internal _ hrl hne2).1
            | right _ hne2 _ _ ih => exact ih h0 (hsh.internal _ hrl hne2).2.1
          have := (hsh.live_range 0 hL0).1; simp at this
        by_contra hpos
        exact hsh.root_empty hr0 _ (hsh.order_live (BitVec.ofNat 64 0) (by simp; omega)).1
      refine ⟨?_, fun g hgn => by
        show t'.globals.lookup g = s0.globals.lookup g
        rw [hg', hgo g hgn]; dsimp only [callEntryStateHOLFinite]; exact hSU.g g⟩
      show CNT t'.memory T = CNT s0.memory T + 1
      unfold CNT; rw [h24, BitVec.toNat_add, BitVec.toNat_ofNat]; unfold CNT at hc0; omega
    · intro r' t _ hr' _ h; exact h.elim (fun h1 => absurd h1.1 hr') (fun h2 => h2.2)
    · -- Branch B/C (`ℓ ≠ 0`, so `Dif` holds!)
      refine hoare_pre (P := fun t => t = U ∧ ℓ ≠ 0) ?_
        (fun _ _ h => h.elim (fun h1 => ⟨h1.2.1, h1.2.2⟩) (fun h2 => absurd rfl h2.1))
      unfold setB
      refine hoare_decCallS ((funSpec_memeq_set guestCtx_code).and (funSpec_memeq_nonzero (σ := σ)))
        fun u _ ⟨hu, hℓ⟩ vs2 hvs2 callee2 v5 st2 ⟨hRm, hRnz⟩ _ hsh5 => ?_
      subst hu
      have hdif0 : Dif s0.memory s0.memaddrs s0.be (keyPtr s0.memory T ℓ) key (hdr s0.memory T 0) :=
        hmiss0.resolve_left hℓ
      obtain ⟨-, hmst2, hbst2, hdst2, hgst2⟩ := hRm
      obtain ⟨a1, a2, a3, rfl, h1, h2, h3⟩ := evs_three_inv hvs2
      rw [setKey, ev_add2 (ev_lv_w hSU.ks) (ev_mul2 (ev_lv_w hSU.lf) (ev_lv_w hSU.st))] at h1
      rw [ev_lv_w hSU.k] at h2; rw [ev_lv_w hSU.kl] at h3; cases h1; cases h2; cases h3
      obtain ⟨wm, rfl⟩ := val_of_shapeEq_one' hsh5
      have hKL : (hdr s0.memory T 0).toNat < 2 ^ 62 := by
        have := (lay_of_sep hctx.sep).KL; have := hctx.ex.bnd.1; omega
      have hwm0 : wm = 0 := by
        by_contra hne
        exact hRnz (keyPtr s0.memory T ℓ) key (hdr s0.memory T 0) rfl hKL wm rfl hne
          (by show Dif U.memory U.memaddrs U.be _ _ _; rw [hSU.m, hSU.md, hSU.b]; exact hdif0)
      subst hwm0
      have e1 : st2.memory = s0.memory := hmst2.trans hSU.m
      have e2 : st2.memaddrs = s0.memaddrs := hdst2.trans hSU.md
      have e3 : st2.be = s0.be := hbst2.trans hSU.b
      have hSU2 : SU s0 T key val ℓ (setVarHOLFinite (nm "eq") (.val (.word 0)) { st2 with locals := U.locals }) :=
        ⟨e1, e2, e3, fun g => (hgst2 g).trans (hSU.g g), dlk_set hSU.t (by decide), dlk_set hSU.k (by decide),
          dlk_set hSU.v (by decide), dlk_set hSU.kl (by decide), dlk_set hSU.st (by decide),
          dlk_set hSU.lf (by decide), dlk_set hSU.ks (by decide)⟩
      have heq2 : DLk (setVarHOLFinite (nm "eq") (.val (.word 0)) { st2 with locals := U.locals }) "eq" 0 := dlk_self
      generalize setVarHOLFinite (nm "eq") (.val (.word 0)) { st2 with locals := U.locals } = u1 at hSU2 heq2 ⊢
      refine hoare_seq (R := fun r' t => r' = none ∧ t = u1) ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
      · refine hoare_ite ?_ (hoare_skip fun t' _ ⟨ht0, _⟩ => ⟨rfl, ht0⟩)
        intro t' _ ⟨ht0, w, hw', h0⟩
        exfalso
        rw [ht0, ev_cmp (ev_lv_w heq2) (ev_cw u1 0)] at hw'; cases hw'
        simp [wordCmpHOL] at h0
      · -- Branch C: `d := htab_first_diff`; search loop; `setSplice`!
        exact hoare_post (X := guestCtx) (hoare_pre (setC_miss_hoare s0 hctx hhp u1 hSU2 hℓ hw hdif0) (fun _ _ h => h.2))
          (fun _ _ _ _ h v' hret' => h v' hret')
  have hres := H s0 hs rfl (by rw [hr, hret]; trivial)
  rw [hr, hret] at hres
  exact hres v rfl

/-! ## 4. Congruence of `HtabMiss` and memory preservation of `decode_witness_to_mpt` -/

abbrev bWstAmort : Nat := 1 + Wit.bHtabGet + (1 + (1 + Wit.bHtabSet))

private theorem kbyte_congr_at {m1 m2 : Mem} {d : BitVec 64 → Prop} {be : Bool} {a : BitVec 64}
    (hm : m2 (panByteAlignHOL a) = m1 (panByteAlignHOL a)) :
    kbyte m2 d be a = kbyte m1 d be a := by
  rw [kbyte_eq, kbyte_eq, show rd m2 (panByteAlignHOL a) = rd m1 (panByteAlignHOL a) by unfold rd; rw [hm]]

private theorem walkFrom_live_local {m : Mem} {d : BitVec 64 → Prop} {be : Bool} {T key : BitVec 64}
    {L : BitVec 64 → Prop} (hsh : Shape m d be T L) {n ℓ : BitVec 64} (hn : L n)
    (hw : WalkFrom m d be T key n ℓ) : L ℓ := by
  induction hw with
  | zero => have := (hsh.live_range 0 hn).1; simp at this
  | leaf _ _ => exact hn
  | left _ hne _ _ ih => exact ih (hsh.internal _ hn hne).1
  | right _ hne _ _ ih => exact ih (hsh.internal _ hn hne).2.1

private theorem nodeF_congr_tab {m1 m2 : Mem} {T i : BitVec 64} {off : Nat}
    (hsep : Sep m1 T) (hm : ∀ a, TableRegion m1 T a → m2 a = m1 a)
    (hi : i.toNat ≤ CAP m1 T) (hoff : off < 32) :
    nodeF m2 T i off = nodeF m1 T i off := by
  have hl := lay_of_sep hsep
  have h40 : hdr m2 T 40 = hdr m1 T 40 := by
    unfold hdr rd
    rw [hm _ (Or.inl ⟨by rw [hA_toNat hl.ht (by decide)]; omega,
      by rw [hA_toNat hl.ht (by decide)]; omega⟩)]
  unfold nodeF rd
  rw [h40]
  have hna : (hdr m1 T 40 + i * BitVec.ofNat 64 32 + BitVec.ofNat 64 off).toNat =
      (hdr m1 T 40).toNat + 32 * i.toNat + off := na_toNat hl.hN hi hoff
  have hin : TableRegion m1 T (hdr m1 T 40 + i * BitVec.ofNat 64 32 + BitVec.ofNat 64 off) := by
    right; left; unfold InR; rw [hna]; omega
  rw [hm _ hin]

private theorem walkFrom_congr_tab {m1 m2 : Mem} {d : BitVec 64 → Prop} {be : Bool}
    {T key : BitVec 64} {L : BitVec 64 → Prop}
    (hsep : Sep m1 T) (hsh : Shape m1 d be T L) (hkl : (hdr m1 T 0).toNat ≤ 2 ^ 20)
    (hkw : key.toNat + (hdr m1 T 0).toNat ≤ 2 ^ 64)
    (hm_tab : ∀ a, TableRegion m1 T a → m2 a = m1 a)
    (hm_key : ∀ j : Nat, j < (hdr m1 T 0).toNat → m2 (panByteAlignHOL (key + BitVec.ofNat 64 j)) = m1 (panByteAlignHOL (key + BitVec.ofNat 64 j)))
    {n ℓ : BitVec 64} (hn : n = 0 ∨ L n) (hw : WalkFrom m1 d be T key n ℓ) :
    WalkFrom m2 d be T key n ℓ := by
  have hl := lay_of_sep hsep
  have h0 : hdr m2 T 0 = hdr m1 T 0 := by
    unfold hdr rd
    rw [hm_tab _ (Or.inl ⟨by rw [hA_toNat hl.ht (by decide)]; omega,
      by rw [hA_toNat hl.ht (by decide)]; omega⟩)]
  have hkb_eq : KB m2 T = KB m1 T := by unfold KB; rw [h0]
  have hkbit : ∀ b : BitVec 64, b.toNat < (KB m1 T).toNat → kbit m2 d be key b = kbit m1 d be key b := by
    intro b hb
    have hKB8 : (KB m1 T).toNat = 8 * (hdr m1 T 0).toNat := kb_toNat (by omega)
    have hsh3 : (b >>> (3 : Nat)).toNat = b.toNat / 8 := by
      rw [BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow]
    have hlt : (b >>> (3 : Nat)).toNat < (hdr m1 T 0).toNat := by omega
    have hbv : b >>> (3 : Nat) = BitVec.ofNat 64 (b >>> (3 : Nat)).toNat := by
      apply BitVec.eq_of_toNat_eq; rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (b >>> (3 : Nat)).isLt]
    unfold kbit
    rw [hbv, kbyte_congr_at (hm_key _ hlt)]
  induction hw with
  | zero => exact .zero
  | leaf hne hkb =>
    have hLn : L _ := hn.resolve_left hne
    have hcap := (hsh.live_range _ hLn).2
    have hKeq : KIND m2 T _ = KIND m1 T _ := nodeF_congr_tab hsep hm_tab hcap (by decide)
    refine WalkFrom.leaf hne ?_
    rw [hKeq, hkb_eq]; exact hkb
  | @left x _ hne hne2 hbit _ ih =>
    have hLn : L x := hn.resolve_left hne
    have hcap := (hsh.live_range x hLn).2
    have hKeq : KIND m2 T x = KIND m1 T x := nodeF_congr_tab hsep hm_tab hcap (by decide)
    have hLeq : LEFT m2 T x = LEFT m1 T x := nodeF_congr_tab hsep hm_tab hcap (by decide)
    have hKLt : (KIND m1 T x).toNat < (KB m1 T).toNat := by
      have hle := hsh.kind_le x hLn
      have : (KIND m1 T x).toNat ≠ (KB m1 T).toNat := fun e => hne2 (BitVec.eq_of_toNat_eq e)
      omega
    refine WalkFrom.left hne (by rw [hKeq, hkb_eq]; exact hne2) ?_ ?_
    · rw [hKeq, hkbit _ hKLt]; exact hbit
    · rw [hLeq]; exact ih (Or.inr (hsh.internal x hLn hne2).1)
  | @right x _ hne hne2 hbit _ ih =>
    have hLn : L x := hn.resolve_left hne
    have hcap := (hsh.live_range x hLn).2
    have hKeq : KIND m2 T x = KIND m1 T x := nodeF_congr_tab hsep hm_tab hcap (by decide)
    have hReq : RIGHT m2 T x = RIGHT m1 T x := nodeF_congr_tab hsep hm_tab hcap (by decide)
    have hKLt : (KIND m1 T x).toNat < (KB m1 T).toNat := by
      have hle := hsh.kind_le x hLn
      have : (KIND m1 T x).toNat ≠ (KB m1 T).toNat := fun e => hne2 (BitVec.eq_of_toNat_eq e)
      omega
    refine WalkFrom.right hne (by rw [hKeq, hkb_eq]; exact hne2) ?_ ?_
    · rw [hKeq, hkbit _ hKLt]; exact hbit
    · rw [hReq]; exact ih (Or.inr (hsh.internal x hLn hne2).2.1)

private theorem htabMiss_congr_tab {m1 m2 : Mem} {d : BitVec 64 → Prop} {be : Bool}
    {T key : BitVec 64} {L : BitVec 64 → Prop}
    (hsep : Sep m1 T) (hsh : Shape m1 d be T L) (hex : Extra m1 d be T L)
    (hkw : key.toNat + (hdr m1 T 0).toNat ≤ 2 ^ 64)
    (hm_tab : ∀ a, TableRegion m1 T a → m2 a = m1 a)
    (hm_key : ∀ j : Nat, j < (hdr m1 T 0).toNat → m2 (panByteAlignHOL (key + BitVec.ofNat 64 j)) = m1 (panByteAlignHOL (key + BitVec.ofNat 64 j)))
    (hmiss : HtabMiss m1 d be T key) :
    HtabMiss m2 d be T key := by
  have hl := lay_of_sep hsep
  have hhdr : ∀ o < 88, hdr m2 T o = hdr m1 T o := fun o ho => by
    unfold hdr rd
    rw [hm_tab _ (Or.inl ⟨by rw [hA_toNat hl.ht ho]; omega, by rw [hA_toNat hl.ht ho]; omega⟩)]
  obtain ⟨ℓ, hw, hrest⟩ := hmiss
  have hrn : hdr m1 T 56 = 0 ∨ L (hdr m1 T 56) := by
    by_cases h0 : hdr m1 T 56 = 0
    · exact Or.inl h0
    · exact Or.inr (hsh.root_live h0).1
  have hkl20 : (hdr m1 T 0).toNat ≤ 2 ^ 20 := by have := hl.KL; have := hex.bnd.1; omega
  have hw2 : WalkFrom m2 d be T key (hdr m2 T 56) ℓ := by
    rw [hhdr 56 (by decide)]
    exact walkFrom_congr_tab hsep hsh hkl20 hkw hm_tab hm_key hrn hw
  refine ⟨ℓ, hw2, ?_⟩
  by_cases hℓ0 : ℓ = 0
  · exact Or.inl hℓ0
  · rcases hrest with h0 | ⟨j, hj, hne⟩
    · exact absurd h0 hℓ0
    · right
      have hLℓ : L ℓ := by
        rcases hrn with hr0 | hLr
        · rw [hr0] at hw; exact absurd (walkFrom_functional hw .zero) hℓ0
        · exact walkFrom_live_local hsh hLr hw
      have hcap := (hsh.live_range ℓ hLℓ).2
      have hkp : keyPtr m2 T ℓ = keyPtr m1 T ℓ := by unfold keyPtr; rw [hhdr 32 (by decide), hhdr 8 (by decide)]
      refine ⟨j, by rw [hhdr 0 (by decide)]; exact hj, ?_⟩
      rw [hkp]
      have hkp_tn : (keyPtr m1 T ℓ + BitVec.ofNat 64 j).toNat =
          (hdr m1 T 32).toNat + ℓ.toNat * (hdr m1 T 8).toNat + j := by
        have hS := hl.KL
        have hK := hl.hK
        have hcap' : ℓ.toNat + 1 ≤ CAP m1 T + 1 := by omega
        have hmul_le : (ℓ.toNat + 1) * (hdr m1 T 8).toNat ≤ (hdr m1 T 8).toNat * (CAP m1 T + 1) := by
          rw [Nat.mul_comm]; exact Nat.mul_le_mul_left _ hcap'
        have hstep1 : ℓ.toNat * (hdr m1 T 8).toNat + (hdr m1 T 8).toNat = (ℓ.toNat + 1) * (hdr m1 T 8).toNat := by ring
        have hm1 : (ℓ * hdr m1 T 8).toNat = ℓ.toNat * (hdr m1 T 8).toNat := by
          rw [BitVec.toNat_mul, Nat.mod_eq_of_lt (by omega)]
        have ha1 : (keyPtr m1 T ℓ).toNat = (hdr m1 T 32).toNat + ℓ.toNat * (hdr m1 T 8).toNat := by
          unfold keyPtr; rw [BitVec.toNat_add, hm1, Nat.mod_eq_of_lt (by omega)]
        rw [BitVec.toNat_add, ha1, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega),
          Nat.mod_eq_of_lt (by omega)]
      have hkp_al : TableRegion m1 T (panByteAlignHOL (keyPtr m1 T ℓ + BitVec.ofNat 64 j)) := by
        right; right; right; unfold InR
        have hS := hl.KL
        have hK8 : (hdr m1 T 32).toNat % 8 = 0 := hsep.2.2.2.1
        have hS8 : (hdr m1 T 8).toNat % 8 = 0 := hsep.2.2.2.2.1
        have hal_tn : (panByteAlignHOL (keyPtr m1 T ℓ + BitVec.ofNat 64 j)).toNat =
            ((keyPtr m1 T ℓ + BitVec.ofNat 64 j).toNat / 8) * 8 := align_toNat _
        rw [hal_tn, hkp_tn]
        have hdiv : (hdr m1 T 32).toNat ≤ ((hdr m1 T 32).toNat + ℓ.toNat * (hdr m1 T 8).toNat + j) / 8 * 8 := by omega
        refine ⟨hdiv, ?_⟩
        calc ((hdr m1 T 32).toNat + ℓ.toNat * (hdr m1 T 8).toNat + j) / 8 * 8
            ≤ (hdr m1 T 32).toNat + ℓ.toNat * (hdr m1 T 8).toNat + j := by omega
          _ < (hdr m1 T 32).toNat + ℓ.toNat * (hdr m1 T 8).toNat + (hdr m1 T 8).toNat := by omega
          _ = (hdr m1 T 32).toNat + (ℓ.toNat + 1) * (hdr m1 T 8).toNat := by ring
          _ ≤ (hdr m1 T 32).toNat + (CAP m1 T + 1) * (hdr m1 T 8).toNat := by
              have := Nat.mul_le_mul_right (hdr m1 T 8).toNat (Nat.add_le_add_right hcap 1); omega
          _ = (hdr m1 T 32).toNat + (hdr m1 T 8).toNat * (CAP m1 T + 1) := by rw [Nat.mul_comm]
      rw [kbyte_congr_at (hm_tab _ hkp_al), kbyte_congr_at (hm_key j hj)]
      exact hne

/-! ### `decode_witness_to_mpt` keeps global `ws` and all non-`nodeU` heap objects below `p0.hp` -/

private def dwtmFns : EntryList :=
  [fnEntry Guest.Software.guestFn__decode_step,
   fnEntry Guest.Software.guestFn__decode_witness_node,
   fnEntry Guest.Software.guestFn__decode_witness_node_body,
   fnEntry Guest.Software.guestFn__decode_witness_node_mpt,
   fnEntry Guest.Software.guestFn__resolve_step,
   fnEntry Guest.Software.guestFn__rlp_validate_items_body,
   fnEntry Guest.Software.guestFn_alloc,
   fnEntry Guest.Software.guestFn_compact_to_nibbles,
   fnEntry Guest.Software.guestFn_decode_witness_to_mpt,
   fnEntry Guest.Software.guestFn_htab_find_leaf,
   fnEntry Guest.Software.guestFn_htab_get,
   fnEntry Guest.Software.guestFn_key_to_nibbles,
   fnEntry Guest.Software.guestFn_memcpy,
   fnEntry Guest.Software.guestFn_memeq,
   fnEntry Guest.Software.guestFn_memzero,
   fnEntry Guest.Software.guestFn_mpt_fail,
   fnEntry Guest.Software.guestFn_node_new_branch,
   fnEntry Guest.Software.guestFn_node_new_ext,
   fnEntry Guest.Software.guestFn_node_new_hashed,
   fnEntry Guest.Software.guestFn_node_new_leaf,
   fnEntry Guest.Software.guestFn_nodedb_lookup,
   fnEntry Guest.Software.guestFn_rlp_decode_fully,
   fnEntry Guest.Software.guestFn_rlp_fail,
   fnEntry Guest.Software.guestFn_rlp_item,
   fnEntry Guest.Software.guestFn_rlp_item_header,
   fnEntry Guest.Software.guestFn_rlp_item_total,
   fnEntry Guest.Software.guestFn_rlp_item_total_unchecked,
   fnEntry Guest.Software.guestFn_rlp_list_count,
   fnEntry Guest.Software.guestFn_rlp_list_to_slices,
   fnEntry Guest.Software.guestFn_rlp_read_length,
   fnEntry Guest.Software.guestFn_rlp_validate_items,
   fnEntry Guest.Software.guestFn_scratch_alloc,
   fnEntry Guest.Software.guestFn_scratch_mark,
   fnEntry Guest.Software.guestFn_scratch_release,
   fnEntry Guest.Software.guestFn_trap_with]

private def dwtmNames : List MlS := dwtmFns.map Prod.fst

private theorem dwtmFns_valid : ∀ e ∈ dwtmFns, guestCode e.1 = some e.2 := by
  intro e he
  simp only [dwtmFns, List.mem_cons, List.not_mem_nil, or_false] at he
  rcases he with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
    rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
    rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
    rfl | rfl | rfl | rfl | rfl
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 261) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 264) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 262) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 263) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 260) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 110) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 7) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 249) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 265) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 131) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 132) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 248) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 16) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 18) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 17) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 246) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 258) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 257) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 255) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 256) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 254) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 108) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 105) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 107) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 109) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 112) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 114) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 113) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 115) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 106) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 111) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 13) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 14) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 15) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 3) (by decide)) ⟨_, rfl⟩

private theorem dwtmFns_gw_ws :
    dwtmFns.all (fun e => gwFreeB (nm "ws") dwtmNames e.2.2.1) = true := by decide_cbv

private theorem dwtm_mem_names : dwtmNames.contains (nm "decode_witness_to_mpt") = true := by decide_cbv

theorem dwtm_gw_ws :
    FunSpec σ guestCtx (nm "decode_witness_to_mpt")
      (fun _ s _ t => t.globals.lookup (nm "ws") = s.globals.lookup (nm "ws")) :=
  funSpec_gw (σ := σ) (X := guestCtx) (by
    rw [guestCtx_code]; exact closed_of_entries (chk := gwFreeB (nm "ws")) dwtmFns_valid dwtmFns_gw_ws)
    dwtm_mem_names

private def NdbEq (M0 : Mem) (db : BitVec 64) (H : Nat) (M : Mem) : Prop :=
  Spec.Mpt.Leaves.NdbW db H M ∧ ∀ a : BitVec 64, heapBase ≤ a.toNat → a.toNat < H → M a = M0 a

private theorem ndbEq_frame (M0 : Mem) : Spec.Mpt.Dec.WFrame (NdbEq M0) := by
  intro db H M M' ⟨h1, h2⟩ heq
  exact ⟨Spec.Mpt.Leaves.wFrame_ndbW db H M M' h1 heq, fun a ha1 ha2 => (heq a ha1 ha2).trans (h2 a ha1 ha2)⟩

private def noBrkFullB : ProgHOL 64 → Bool
  | .skip => true
  | .return _ => true
  | .assign .local _ _ => true
  | .store _ _ => true
  | .storeByte _ _ => true
  | .seq a b => noBrkFullB a && noBrkFullB b
  | .ite _ a b => noBrkFullB a && noBrkFullB b
  | .dec _ _ _ k => noBrkFullB k
  | .decCall _ _ _ _ k => noBrkFullB k
  | .call (some (_, none)) _ _ => true
  | _ => false

private def noRetFullB : ProgHOL 64 → Bool
  | .skip => true
  | .assign .local _ _ => true
  | .store _ _ => true
  | .storeByte _ _ => true
  | .seq a b => noRetFullB a && noRetFullB b
  | .ite _ a b => noRetFullB a && noRetFullB b
  | .dec _ _ _ k => noRetFullB k
  | .decCall _ _ _ _ k => noRetFullB k
  | .call (some (_, none)) _ _ => true
  | _ => false

private theorem noRetFullB_sound : ∀ p : ProgHOL 64, noRetFullB p = true →
    ∀ (s : State σ) (v : ValueHOL 64), (evaluateHOLFiniteState s p).1 ≠ some (.returned v)
  | .skip, _, s, _ => by rw [evaluateHOLFiniteState_skip]; simp
  | .assign .local _ _, _, s, _ => by rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only; split <;> [simp; (split <;> simp)]
  | .store _ _, _, s, _ => by
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · split
      · split <;> simp
      · simp
    · simp
  | .storeByte _ _, _, s, _ => by
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · split
      · split <;> simp
      · simp
    · simp
  | .seq a b, h, s, v => by
    simp only [noRetFullB, Bool.and_eq_true] at h
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    cases h1 : evaluateHOLFiniteState s a with
    | mk r1 t1 =>
      dsimp only
      cases r1 with
      | none => exact noRetFullB_sound b h.2 t1 v
      | some rv => intro hr; exact noRetFullB_sound a h.1 s v (by rw [h1]; exact hr)
  | .ite c a b, h, s, v => by
    simp only [noRetFullB, Bool.and_eq_true] at h
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · split
      · exact noRetFullB_sound b h.2 s v
      · exact noRetFullB_sound a h.1 s v
    · simp
  | .dec x sh e k, h, s, v => by
    simp only [noRetFullB] at h
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · simp
    · split
      · exact noRetFullB_sound k h _ v
      · simp
  | .decCall x sh f args k, h, s, v => by
    simp only [noRetFullB] at h
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall x sh f args k)]; dsimp only
    split
    · simp
    · split
      · simp
      · rename_i vs hvs body callee rs hlk
        split
        · simp
        · cases evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
          | mk r1 t1 =>
            cases r1 with
            | none => simp
            | some rv =>
              cases rv with
              | returned v' =>
                dsimp only
                split
                · exact noRetFullB_sound k h _ v
                · simp
              | _ => simp
  | .call (some (ret, none)) f args, _, s, v => by
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.call (some (ret, none)) f args)]; dsimp only
    split
    · simp
    · split
      · simp
      · rename_i vs hvs body callee rs hlk
        split
        · simp
        · cases evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
          | mk r1 t1 =>
            cases r1 with
            | none => simp
            | some rv =>
              cases rv with
              | returned v' =>
                dsimp only
                split
                · cases ret with
                  | none => simp
                  | some p =>
                    rcases p with ⟨vk, vn⟩
                    cases vk <;> (dsimp only; split <;> simp)
                · simp
              | _ => simp
  | .return _, h, _, _ | .assign .global _ _, h, _, _ | .break, h, _, _ | .continue, h, _, _
  | .tick, h, _, _ | .annot _ _, h, _, _ | .primitive _ _ _, h, _, _ | .store32 _ _, h, _, _
  | .extCall _ _ _ _ _, h, _, _ | .raise _ _, h, _, _ | .shMemLoad _ _ _ _, h, _, _
  | .shMemStore _ _ _, h, _, _ | .while _ _, h, _, _ | .call none _ _, h, _, _
  | .call (some (_, some _)) _ _, h, _, _ => by simp [noRetFullB] at h

private theorem wdLoopBody_noRet :
    ∀ (s : State σ) (v : ValueHOL 64), (evaluateHOLFiniteState s Spec.Mpt.Dec.wdLoopBody).1 ≠ some (.returned v) :=
  noRetFullB_sound _ (by decide_cbv)

private theorem noBrkFullB_sound : ∀ p : ProgHOL 64, noBrkFullB p = true →
    ∀ s : State σ, (evaluateHOLFiniteState s p).1 ≠ some .break
  | .skip, _, s => by rw [evaluateHOLFiniteState_skip]; simp
  | .return _, _, s => by rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only; split <;> [simp; (split <;> simp)]
  | .assign .local _ _, _, s => by rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only; split <;> [simp; (split <;> simp)]
  | .store _ _, _, s => by
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · split
      · split <;> simp
      · simp
    · simp
  | .storeByte _ _, _, s => by
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · split
      · split <;> simp
      · simp
    · simp
  | .seq a b, h, s => by
    simp only [noBrkFullB, Bool.and_eq_true] at h
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    cases h1 : evaluateHOLFiniteState s a with
    | mk r1 t1 =>
      dsimp only
      cases r1 with
      | none => exact noBrkFullB_sound b h.2 t1
      | some rv => intro hbr; exact noBrkFullB_sound a h.1 s (by rw [h1]; exact hbr)
  | .ite c a b, h, s => by
    simp only [noBrkFullB, Bool.and_eq_true] at h
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · split
      · exact noBrkFullB_sound b h.2 s
      · exact noBrkFullB_sound a h.1 s
    · simp
  | .dec x sh e k, h, s => by
    simp only [noBrkFullB] at h
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · simp
    · split
      · exact noBrkFullB_sound k h _
      · simp
  | .decCall x sh f args k, h, s => by
    simp only [noBrkFullB] at h
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall x sh f args k)]; dsimp only
    split
    · simp
    · split
      · simp
      · rename_i vs hvs body callee rs hlk
        split
        · simp
        · cases evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
          | mk r1 t1 =>
            cases r1 with
            | none => simp
            | some rv =>
              cases rv with
              | returned v =>
                dsimp only
                split
                · exact noBrkFullB_sound k h _
                · simp
              | _ => simp
  | .call (some (ret, none)) f args, _, s => by
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.call (some (ret, none)) f args)]; dsimp only
    split
    · simp
    · split
      · simp
      · rename_i vs hvs body callee rs hlk
        split
        · simp
        · cases evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
          | mk r1 t1 =>
            cases r1 with
            | none => simp
            | some rv =>
              cases rv with
              | returned v =>
                dsimp only
                split
                · cases ret with
                  | none => simp
                  | some p =>
                    rcases p with ⟨vk, vn⟩
                    cases vk <;> (dsimp only; split <;> simp)
                · simp
              | _ => simp
  | .assign .global _ _, h, _ | .break, h, _ | .continue, h, _ | .tick, h, _ | .annot _ _, h, _
  | .primitive _ _ _, h, _ | .store32 _ _, h, _ | .extCall _ _ _ _ _, h, _ | .raise _ _, h, _
  | .shMemLoad _ _ _ _, h, _ | .shMemStore _ _ _, h, _ | .while _ _, h, _
  | .call none _ _, h, _ | .call (some (_, some _)) _ _, h, _ => by simp [noBrkFullB] at h

private theorem wdLoopBody_noBrk :
    ∀ s : State σ, (evaluateHOLFiniteState s Spec.Mpt.Dec.wdLoopBody).1 ≠ some .break :=
  noBrkFullB_sound _ (by decide_cbv)

private theorem dwnb_heap_keep :
    FunSpec σ guestCtx (nm "_decode_witness_node_body") (fun vs s r t =>
      ∀ p0 : Ptrs, ptrsOf s = some p0 → Spec.Mpt.Dec.DecPre Spec.Mpt.Leaves.NdbW vs s →
        ∀ v, r = .returned v →
          ∃ p' : Ptrs, ptrsOf t = some p' ∧ p'.Ordered ∧ p0.hp ≤ p'.hp ∧
            ∀ a : BitVec 64, heapBase ≤ a.toNat → a.toNat < p0.hp → t.memory a = s.memory a) := by
  have hdsF : ∀ H, Spec.Mpt.Dec.FreshFoot σ guestCtx (nm "_decode_step")
      (Spec.Mpt.Dec.DecPreS H) (Spec.Mpt.Dec.DecQ H) := fun H =>
    Spec.Mpt.Dec.freshFoot_decode_step guestCtx_code
      (Spec.Mpt.Leaves.freshFoot_rlp_decode_fully guestCtx_code)
      (Spec.Mpt.Leaves.freshFoot_rlp_list_to_slices guestCtx_code)
      (Spec.Mpt.Leaves.freshFoot_rlp_item guestCtx_code)
      (Spec.Mpt.Leaves.freshFoot_compact_to_nibbles guestCtx_code)
      (Spec.Mpt.Leaves.freshFoot_node_new_branch guestCtx_code MemSafe.Helpers.alignedDom_guestCtx) H
  have hriF : Spec.Mpt.Dec.FreshFoot σ guestCtx (nm "rlp_item")
      (fun _ _ => True) (fun _ _ _ _ _ => True) :=
    Spec.Mpt.Dec.freshFoot_weaken (Spec.Mpt.Leaves.freshFoot_rlp_item guestCtx_code) (fun _ _ _ _ _ _ => trivial)
  have hrsF : ∀ M0 H, Spec.Mpt.Dec.FreshFoot σ guestCtx (nm "_resolve_step")
      (Spec.Mpt.Dec.ResPre (NdbEq M0) H) (Spec.Mpt.Dec.ResQ H) := fun M0 H =>
    FunSpec.mono (Spec.Mpt.Dec.freshFoot_resolve_step guestCtx_code Spec.Mpt.Leaves.wFrame_ndbW hriF
      (Spec.Mpt.Leaves.freshFoot_nodedb_lookup guestCtx_code H))
      fun _ _ _ _ h v hv p hp ho ⟨db, P, N, hvs, h1, h2, p', hp', hH, hW⟩ =>
        h v hv p hp ho ⟨db, P, N, hvs, h1, h2, p', hp', hH, hW.1⟩
  intro vs body callee rs hl s0 hs0 hloc r hr p0 hp0 hpre v hret
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, Cc, rfl, -, -, -, hA, hB, hCc⟩ :=
    Spec.lookupCode_three Spec.Mpt.Dec.code_decode_witness_node_body (by decide) (by decide) (by decide) hl
  obtain ⟨db, q, n, hvs, ⟨p, hp, hord⟩, H, p', hp', hqb, hqn, hHp, hWm⟩ := hpre
  rw [hp0] at hp hp'; cases hp; cases hp'
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hWm0 : NdbEq s0.memory db p0.hp s0.memory := by
    refine ⟨?_, fun _ _ _ => rfl⟩
    obtain ⟨h0, h40, h56, hkl, S, hr, hS⟩ := hWm
    refine ⟨⟨h0.1, by have := h0.2; omega⟩, ⟨h40.1, by have := h40.2; omega⟩,
      ⟨h56.1, by have := h56.2; omega⟩, hkl, S, hr, fun n hn hn0 => ?_⟩
    obtain ⟨k24, k8, hkb, hleaf, hint⟩ := hS n hn hn0
    refine ⟨⟨k24.1, by have := k24.2; omega⟩, ⟨k8.1, by have := k8.2; omega⟩, hkb, fun hk => ?_, fun hk => ?_⟩
    · obtain ⟨a1, a2, a3, a4⟩ := hleaf hk
      exact ⟨⟨a1.1, by have := a1.2; omega⟩, ⟨a2.1, by have := a2.2; omega⟩, a3, by omega⟩
    · obtain ⟨a1, a2⟩ := hint hk
      exact ⟨⟨a1.1, by have := a1.2; omega⟩, a2⟩
  have hstep := fun k => Spec.Mpt.Dec.wd_step guestCtx_code (ndbEq_frame s0.memory) (hdsF p0.hp)
    (hrsF s0.memory p0.hp) hriF (DB := db) (sp0 := p0.sp) (k := k)
  have hwhile : Hoare σ guestCtx (Spec.Mpt.Dec.WI (NdbEq s0.memory) db p0.hp p0.sp)
      (.while Spec.Mpt.goCond Spec.Mpt.Dec.wdLoopBody)
      (fun r' t => (r' = none → Spec.Mpt.Dec.WI (NdbEq s0.memory) db p0.hp p0.sp t) ∧
        ∀ v', r' ≠ some (.returned v')) := by
    intro s hs hI htr
    have aux : ∀ k (u : State σ), u.clock = k → InCtx u guestCtx →
        Spec.Mpt.Dec.WI (NdbEq s0.memory) db p0.hp p0.sp u →
        Tracked (evaluateHOLFiniteState u (.while Spec.Mpt.goCond Spec.Mpt.Dec.wdLoopBody)).1 →
        ((evaluateHOLFiniteState u (.while Spec.Mpt.goCond Spec.Mpt.Dec.wdLoopBody)).1 = none →
          Spec.Mpt.Dec.WI (NdbEq s0.memory) db p0.hp p0.sp
            (evaluateHOLFiniteState u (.while Spec.Mpt.goCond Spec.Mpt.Dec.wdLoopBody)).2) ∧
        ∀ v', (evaluateHOLFiniteState u (.while Spec.Mpt.goCond Spec.Mpt.Dec.wdLoopBody)).1 ≠ some (.returned v') := by
      intro k
      induction k using Nat.strongRecOn with
      | ind k ih =>
        intro u hk hu hIu htu
        revert htu
        rw [evaluateHOLFiniteState_eq_evaluate_def u (.while Spec.Mpt.goCond Spec.Mpt.Dec.wdLoopBody)]
        dsimp only
        split
        · rename_i w hw
          by_cases h0 : w = 0
          · subst h0; rw [if_neg (not_not.mpr rfl)]; intro _; exact ⟨fun _ => hIu, fun _ h => by cases h⟩
          · rw [if_pos h0]
            split
            · intro ht; exact absurd ht (by simp)
            · rename_i hclk0
              have hu' : InCtx (decClockHOLFinite u) guestCtx := hu
              have hIu' : Spec.Mpt.Dec.WI (NdbEq s0.memory) db p0.hp p0.sp (decClockHOLFinite u) := hIu
              have hc : CondTrue (decClockHOLFinite u) Spec.Mpt.goCond := Spec.Inv.condTrue_decClock.mpr ⟨w, hw, h0⟩
              cases h1 : evaluateHOLFiniteState (decClockHOLFinite u) Spec.Mpt.Dec.wdLoopBody with
              | mk r1 t1 =>
                dsimp only
                cases r1 with
                | none =>
                  intro ht2
                  have hst := hstep (Spec.Mpt.Dec.wdMu p0.sp (decClockHOLFinite u)) (decClockHOLFinite u) hu'
                    ⟨hIu', hc, rfl⟩ (by rw [h1]; trivial)
                  rw [h1] at hst; dsimp only at hst
                  have hIt1 := (hst (Or.inl rfl)).1
                  have ht1_ctx : InCtx t1 guestCtx := by have := inCtx_eval hu' Spec.Mpt.Dec.wdLoopBody; rw [h1] at this; exact this
                  have ht1_clk : t1.clock < k := by
                    have := evaluateHOLFiniteState_clock_le (decClockHOLFinite u) Spec.Mpt.Dec.wdLoopBody
                    rw [h1] at this; dsimp only at this; simp only [decClockHOLFinite] at this; omega
                  exact ih t1.clock ht1_clk t1 rfl ht1_ctx hIt1 ht2
                | some rv =>
                  cases rv with
                  | «break» =>
                    exfalso; exact wdLoopBody_noBrk (decClockHOLFinite u) (by rw [h1])
                  | «continue» =>
                    intro ht2
                    have hst := hstep (Spec.Mpt.Dec.wdMu p0.sp (decClockHOLFinite u)) (decClockHOLFinite u) hu'
                      ⟨hIu', hc, rfl⟩ (by rw [h1]; trivial)
                    rw [h1] at hst; dsimp only at hst
                    have hIt1 := (hst (Or.inr rfl)).1
                    have ht1_ctx : InCtx t1 guestCtx := by have := inCtx_eval hu' Spec.Mpt.Dec.wdLoopBody; rw [h1] at this; exact this
                    have ht1_clk : t1.clock < k := by
                      have := evaluateHOLFiniteState_clock_le (decClockHOLFinite u) Spec.Mpt.Dec.wdLoopBody
                      rw [h1] at this; dsimp only at this; simp only [decClockHOLFinite] at this; omega
                    exact ih t1.clock ht1_clk t1 rfl ht1_ctx hIt1 ht2
                  | returned v' => exfalso; exact wdLoopBody_noRet (decClockHOLFinite u) v' (by rw [h1])
                  | exception _ _ => intro _; exact ⟨(fun h => by cases h), fun _ h => by cases h⟩
                  | finalFfi _ => intro _; exact ⟨(fun h => by cases h), fun _ h => by cases h⟩
                  | timeOut => intro _; exact ⟨(fun h => by cases h), fun _ h => by cases h⟩
                  | error => intro _; exact ⟨(fun h => by cases h), fun _ h => by cases h⟩
        · intro ht; exact absurd ht (by simp)
    exact aux s.clock s rfl hs hI htr
  have H : Hoare σ guestCtx (fun s => s = s0) Spec.Mpt.Dec.wdBody
      (fun r' t => ∀ v', r' = some (.returned v') →
        ∃ p' : Ptrs, ptrsOf t = some p' ∧ p'.Ordered ∧ p0.hp ≤ p'.hp ∧
          ∀ a : BitVec 64, heapBase ≤ a.toNat → a.toNat < p0.hp → t.memory a = s0.memory a) := by
    unfold Spec.Mpt.Dec.wdBody
    refine hoare_dec fun s _ hs v0 hv0 _ => ?_; rcases hs.symm with rfl; rw [ev_cw] at hv0; cases hv0
    refine hoare_dec fun s1 _ hs1 v1 hv1 _ => ?_; subst hs1; rw [ev_cw] at hv1; cases hv1
    refine hoare_dec fun s2 _ hs2 v2 hv2 _ => ?_; subst hs2
    rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc, hB] at hv2; cases hv2
    refine hoare_dec fun s3 _ hs3 v3 hv3 _ => ?_; subst hs3
    rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc, hCc] at hv3; cases hv3
    refine hoare_dec fun s4 _ hs4 v4 hv4 _ => ?_; subst hs4; rw [ev_cw] at hv4; cases hv4
    refine hoare_dec fun s5 _ hs5 v5 hv5 _ => ?_; subst hs5; rw [ev_cw] at hv5; cases hv5
    refine hoare_dec fun s6 _ hs6 v6 hv6 _ => ?_; subst hs6; rw [ev_cw] at hv6; cases hv6
    refine hoare_seq (R := fun r' t => (r' = none → Spec.Mpt.Dec.WI (NdbEq s0.memory) db p0.hp p0.sp t) ∧
        ∀ v', r' ≠ some (.returned v'))
      (hoare_pre hwhile fun t _ ht => ?_) (fun _ _ _ _ _ h v' hret' => absurd hret' (h.2 v')) ?_
    · subst ht
      have hsp0 := hord.2.2.2.2.1
      have hHb : heapBase ≤ p0.hp := hord.1
      refine ⟨p0, 0, 0, 1, q, n, 1, p0.hp, (Band.ptrsOf_glob rfl).trans hp0, ?_,
        hsp0, hHb, hWm0, hord, le_rfl, le_rfl, le_rfl, Spec.Mpt.Dec.wChain_zero _ _ _ _ _,
        fun h => absurd rfl h, fun _ => ⟨hqb, by omega⟩, fun h => absurd h (by decide)⟩
      refine ⟨?_, ?_, ?_, ?_, fun h => absurd h (by decide), fun _ => ⟨?_, ?_⟩, ?_⟩
      all_goals simp (disch := decide) only [lk_set_ne, lk_set_self]
      all_goals first | rfl | (rw [hloc]; exact hA)
    · refine hoare_pre (hoare_return fun t _ hI _ _ _ _ => ?_) (fun _ _ h => h.1 rfl)
      obtain ⟨p', -, -, -, -, -, -, U, hp', -, -, -, hW', hord', -, hU1, hU2, -⟩ := hI
      exact ⟨p', hp', hord', by omega, hW'.2⟩
  have hres := H s0 hs0 rfl (by rw [hr, hret]; trivial)
  rw [hr, hret] at hres
  exact hres v rfl

private theorem callD_ne_ret {s : State σ} {f : MlS} {args : List (ExpHOL 64)}
    {rv : PanSemResultExact 64} {t : State σ}
    (h : evaluateHOLFiniteState s (callD f args) = (some rv, t)) :
    ∀ v', rv ≠ .returned v' := by
  unfold callD at h; rw [evaluateHOLFiniteState_eq_evaluate_def] at h; dsimp only at h
  split at h; · cases h; exact fun _ h' => by cases h'
  split at h; · cases h; exact fun _ h' => by cases h'
  rename_i body callee rs _
  split at h; · cases h; exact fun _ h' => by cases h'
  cases hsub : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
  | mk r0 t0 =>
    rw [hsub] at h
    cases r0 with
    | none => cases h; exact fun _ h' => by cases h'
    | some rv0 =>
      cases rv0 with
      | returned v =>
        dsimp only at h; split at h <;> cases h; exact fun _ h' => by cases h'
      | _ => cases h; exact fun _ h' => by cases h'

private theorem dwnm_heap_keep :
    FunSpec σ guestCtx (nm "_decode_witness_node_mpt") (fun vs s r t =>
      ∀ a b c d, vs = [a, b, c, d] → ∀ p0 : Ptrs, ptrsOf s = some p0 →
        Spec.Mpt.Dec.DecPre Spec.Mpt.Leaves.NdbW [a, b, c] s →
        ∀ v, r = .returned v →
          ∃ p' : Ptrs, ptrsOf t = some p' ∧ p'.Ordered ∧ p0.hp ≤ p'.hp ∧
            ∀ x : BitVec 64, heapBase ≤ x.toNat → x.toNat < p0.hp → t.memory x = s.memory x) := by
  intro vs body callee rs hl s0 hs0 hloc r hr a b c d hvs p0 hp0 hdec v hret
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen Band.code_dwnm hl
  subst hvs
  have hA := (hbind 0 (by decide) (by simp)).1
  have hB := (hbind 1 (by decide) (by simp)).1
  have hC := (hbind 2 (by decide) (by simp)).1
  have H : Hoare σ guestCtx (fun s => s = s0) Band.dwnmBody
      (fun r' t => ∀ v', r' = some (.returned v') →
        ∃ p' : Ptrs, ptrsOf t = some p' ∧ p'.Ordered ∧ p0.hp ≤ p'.hp ∧
          ∀ x : BitVec 64, heapBase ≤ x.toNat → x.toNat < p0.hp → t.memory x = s0.memory x) := by
    unfold Band.dwnmBody
    refine hoare_dec fun s _ hs v0 _ _ => ?_
    refine hoare_dec fun s1 _ hs1 v1 _ _ => ?_
    have hs1' : s1 = setVarHOLFinite (nm "e") v0 s0 := by rw [hs1, hs]
    subst hs1'
    have hl2 : ∀ y, nm "nd" ≠ y → nm "e" ≠ y →
        (setVarHOLFinite (nm "nd") v1 (setVarHOLFinite (nm "e") v0 s0)).locals.lookup y = callee.lookup y :=
      fun y h1 h2 => by rw [lk_set_ne _ _ h1, lk_set_ne _ _ h2, hloc]
    refine hoare_seq (R := fun r' t => (r' = none →
        ∃ p' : Ptrs, ptrsOf t = some p' ∧ p'.Ordered ∧ p0.hp ≤ p'.hp ∧
          ∀ x : BitVec 64, heapBase ≤ x.toNat → x.toNat < p0.hp → t.memory x = s0.memory x) ∧
        ∀ v', r' ≠ some (.returned v'))
      ?_ (fun _ _ _ _ _ h v' hret' => absurd hret' (h.2 v'))
      (hoare_pre (hoare_return fun t _ h _ _ _ _ => h) (fun _ _ h => h.1 rfl))
    intro u hu hu0 htr
    subst hu0
    revert htr
    rw [evaluateHOLFiniteState_eq_evaluate_def]
    dsimp only
    have hevs : evs (setVarHOLFinite (nm "nd") v1 (setVarHOLFinite (nm "e") v0 s0))
        [lv (nm "db"), lv (nm "p"), lv (nm "n")] = some [a, b, c] :=
      evs_cons (by rw [ev_lv, hl2 _ (by decide) (by decide)]; exact hA)
        (evs_cons (by rw [ev_lv, hl2 _ (by decide) (by decide)]; exact hB)
          (evs_cons (by rw [ev_lv, hl2 _ (by decide) (by decide)]; exact hC) evs_nil))
    open Classical in
    rw [show evalListHOLFinite (setVarHOLFinite (nm "nd") v1 (setVarHOLFinite (nm "e") v0 s0))
      [lv (nm "db"), lv (nm "p"), lv (nm "n")] = some [a, b, c] from hevs]
    dsimp only
    split
    · intro h; exact absurd h (by simp)
    · rename_i body1 callee1 rs1 hlk1
      have hlk1X : lookupCodeHOLFinite guestCtx.code.lookup (nm "_decode_witness_node_body") [a, b, c] =
          some (body1, callee1, rs1) := by rw [← hu.1]; exact hlk1
      split
      · intro h; exact absurd h (by simp)
      · rename_i hclk1
        cases hc1 : evaluateHOLFiniteState (callEntryStateHOLFinite _ callee1) body1 with
        | mk r1 t1 =>
          cases r1 with
          | none => intro h; exact absurd h (by simp)
          | some rv =>
            cases rv with
            | returned w1 =>
              dsimp only
              split
              · split
                · intro _
                  have hdb := dwnb_heap_keep [a, b, c] body1 callee1 rs1 hlk1X
                    (callEntryStateHOLFinite (setVarHOLFinite (nm "nd") v1 (setVarHOLFinite (nm "e") v0 s0)) callee1)
                    hu rfl (.returned w1) (congrArg Prod.fst hc1)
                    p0 hp0 (Band.decPre_congr rfl rfl hdec) w1 rfl
                  rw [hc1] at hdb
                  exact ⟨fun _ => hdb, fun _ h => by cases h⟩
                · intro h; exact absurd h (by simp)
              · intro h; exact absurd h (by simp)
            | exception eid ev =>
              dsimp only
              split
              · rename_i heid
                split
                · split
                  · intro _
                    unfold Band.relRaise
                    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
                    cases hc2 : evaluateHOLFiniteState _ (callD (nm "scratch_release") [lv (nm "mark")]) with
                    | mk r2 t2 =>
                      dsimp only
                      cases r2 with
                      | none =>
                        rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
                        split
                        · split <;> exact ⟨(fun h => by cases h), fun _ h => by cases h⟩
                        · exact ⟨(fun h => by cases h), fun _ h => by cases h⟩
                      | some rv2 =>
                        exact ⟨(fun h => by cases h), fun v' h => by cases h; exact callD_ne_ret hc2 v' rfl⟩
                  · intro h; exact absurd h (by simp)
                · intro h; exact absurd h (by simp)
              · intro _; exact ⟨(fun h => by cases h), fun _ h => by cases h⟩
            | _ => intro h; exact absurd h (by simp)
  have hres := H s0 hs0 rfl (by rw [hr, hret]; trivial)
  rw [hr, hret] at hres
  exact hres v rfl

private theorem dwn_heap_keep :
    FunSpec σ guestCtx (nm "_decode_witness_node") (fun vs s r t =>
      ∀ p0 : Ptrs, ptrsOf s = some p0 → Spec.Mpt.Dec.DecPre Spec.Mpt.Leaves.NdbW vs s →
        ∀ v, r = .returned v →
          ∀ x : BitVec 64, heapBase ≤ x.toNat → x.toNat < p0.hp → t.memory x = s.memory x) := by
  intro vs body callee rs hl s0 hs0 hloc r hr p0 hp0 hdec v hret
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen Band.code_dwn hl
  obtain ⟨a, b, c, hvs, -⟩ := id hdec
  subst hvs
  have hA := (hbind 0 (by decide) (by simp)).1
  have hB := (hbind 1 (by decide) (by simp)).1
  have hC := (hbind 2 (by decide) (by simp)).1
  have H : Hoare σ guestCtx (fun s => s = s0) Band.dwnBody
      (fun r' t => ∀ v', r' = some (.returned v') →
        ∀ x : BitVec 64, heapBase ≤ x.toNat → x.toNat < p0.hp → t.memory x = s0.memory x) := by
    unfold Band.dwnBody
    refine hoare_decCallS (MemSafe.markSpec'_scratch_mark guestCtx_code) fun s _ hs vs0 hvs0 callee0 vm st hR _ hsh_m => ?_
    rcases hs.symm with rfl; rw [evs_nil] at hvs0; cases hvs0
    obtain ⟨hm0, hg0, -⟩ := hR (by simp [Good]) rfl
    obtain ⟨wm, rfl⟩ := val_of_shapeEq_one' hsh_m
    have hp0' : ptrsOf st = some p0 := (Band.ptrsOf_glob (t := st) (s := s0) hg0).trans hp0
    have hdec' : Spec.Mpt.Dec.DecPre Spec.Mpt.Leaves.NdbW [.val (.word a), .val (.word b), .val (.word c)] st :=
      Band.decPre_congr hm0 hg0 hdec
    refine hoare_dec fun s1 _ hs1 v0 _ _ => ?_
    refine hoare_dec fun s2 _ hs2 v1 _ _ => ?_
    have hs2' : s2 = setVarHOLFinite (nm "e") v0 (setVarHOLFinite (nm "mark") (.val (.word wm)) { st with locals := s0.locals }) := by
      rw [hs2, hs1]
    rcases hs2'.symm with rfl
    have hl3 : ∀ y, nm "nd" ≠ y → nm "e" ≠ y → nm "mark" ≠ y →
        (setVarHOLFinite (nm "nd") v1 (setVarHOLFinite (nm "e") v0
          (setVarHOLFinite (nm "mark") (.val (.word wm)) { st with locals := s0.locals }))).locals.lookup y = callee.lookup y :=
      fun y h1 h2 h3 => by rw [lk_set_ne _ _ h1, lk_set_ne _ _ h2, lk_set_ne _ _ h3, hloc]
    have hmk3 : (setVarHOLFinite (nm "nd") v1 (setVarHOLFinite (nm "e") v0
        (setVarHOLFinite (nm "mark") (.val (.word wm)) { st with locals := s0.locals }))).locals.lookup (nm "mark") =
        some (.val (.word wm)) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_self]
    refine hoare_seq (R := fun r' t => (r' = none →
        t.locals.lookup (nm "mark") = some (.val (.word wm)) ∧
        ∀ x : BitVec 64, heapBase ≤ x.toNat → x.toNat < p0.hp → t.memory x = s0.memory x) ∧
        ∀ v', r' ≠ some (.returned v'))
      ?_ (fun _ _ _ _ _ h v' hret' => absurd hret' (h.2 v')) ?_
    · intro u hu hu0 htr; subst hu0; revert htr
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      have hevs : evs (setVarHOLFinite (nm "nd") v1 (setVarHOLFinite (nm "e") v0
          (setVarHOLFinite (nm "mark") (.val (.word wm)) { st with locals := s0.locals })))
          [lv (nm "db"), lv (nm "p"), lv (nm "n"), lv (nm "mark")] =
          some [.val (.word a), .val (.word b), .val (.word c), .val (.word wm)] :=
        evs_cons (by rw [ev_lv, hl3 _ (by decide) (by decide) (by decide)]; exact hA)
          (evs_cons (by rw [ev_lv, hl3 _ (by decide) (by decide) (by decide)]; exact hB)
            (evs_cons (by rw [ev_lv, hl3 _ (by decide) (by decide) (by decide)]; exact hC)
              (evs_cons (by rw [ev_lv, hmk3]) evs_nil)))
      open Classical in
      rw [show evalListHOLFinite (setVarHOLFinite (nm "nd") v1 (setVarHOLFinite (nm "e") v0
          (setVarHOLFinite (nm "mark") (.val (.word wm)) { st with locals := s0.locals })))
          [lv (nm "db"), lv (nm "p"), lv (nm "n"), lv (nm "mark")] =
          some [ValueHOL.val (.word a), ValueHOL.val (.word b), ValueHOL.val (.word c), ValueHOL.val (.word wm)] from hevs]
      dsimp only
      split; · intro h; exact absurd h (by simp)
      rename_i body1 callee1 rs1 hlk1
      have hlk1X : lookupCodeHOLFinite guestCtx.code.lookup (nm "_decode_witness_node_mpt")
          [.val (.word a), .val (.word b), .val (.word c), .val (.word wm)] = some (body1, callee1, rs1) := by
        rw [← hu.1]; exact hlk1
      split; · intro h; exact absurd h (by simp)
      cases hc1 : evaluateHOLFiniteState (callEntryStateHOLFinite _ callee1) body1 with
      | mk r1 t1 =>
        cases r1 with
        | none => intro h; exact absurd h (by simp)
        | some rv =>
          cases rv with
          | returned w1 =>
            dsimp only
            split
            · split
              · intro _
                have hdm := dwnm_heap_keep _ body1 callee1 rs1 hlk1X
                  (callEntryStateHOLFinite (setVarHOLFinite (nm "nd") v1 (setVarHOLFinite (nm "e") v0
                    (setVarHOLFinite (nm "mark") (.val (.word wm)) { st with locals := s0.locals }))) callee1)
                  hu rfl (.returned w1) (congrArg Prod.fst hc1)
                  _ _ _ _ rfl p0 hp0' (Band.decPre_congr rfl rfl hdec') w1 rfl
                rw [hc1] at hdm
                obtain ⟨-, -, -, -, hmem'⟩ := hdm
                refine ⟨fun _ => ⟨?_, fun x h1 h2 => (hmem' x h1 h2).trans (congrFun hm0 x)⟩, fun _ h => by cases h⟩
                show (setKvarHOLFinite .local (nm "nd") w1 _).locals.lookup (nm "mark") = _
                rw [setKvarHOLFinite, lk_set_ne _ _ (by decide)]; exact hmk3
              · intro h; exact absurd h (by simp)
            · intro h; exact absurd h (by simp)
          | exception eid ev =>
            dsimp only
            split
            · split
              · split
                · intro _
                  unfold Band.relRaise
                  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
                  cases hc2 : evaluateHOLFiniteState _ (callD (nm "scratch_release") [lv (nm "mark")]) with
                  | mk r2 t2 =>
                    dsimp only
                    cases r2 with
                    | none =>
                      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
                      split
                      · split <;> exact ⟨(fun h => by cases h), fun _ h => by cases h⟩
                      · exact ⟨(fun h => by cases h), fun _ h => by cases h⟩
                    | some rv2 =>
                      exact ⟨(fun h => by cases h), fun v' h => by cases h; exact callD_ne_ret hc2 v' rfl⟩
                · intro h; exact absurd h (by simp)
              · intro h; exact absurd h (by simp)
            · intro _; exact ⟨(fun h => by cases h), fun _ h => by cases h⟩
          | _ => intro h; exact absurd h (by simp)
    · refine hoare_pre (hoare_seq (R := fun r' t => r' = none ∧
          ∀ x : BitVec 64, heapBase ≤ x.toNat → x.toNat < p0.hp → t.memory x = s0.memory x)
        ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') (hoare_return fun t _ h _ _ _ _ => h.2)) (fun _ _ h => h.1 rfl)
      refine hoare_callD (MemSafe.releaseSpec_scratch_release guestCtx_code) fun u _ ⟨hmk_u, hmem'⟩ vs1 hvs1 callee1 v1 st1 hR1 _ => ?_
      rw [evs_cons (by rw [ev_lv, hmk_u]) evs_nil] at hvs1; cases hvs1
      obtain ⟨hm1, -, -⟩ := hR1 (by simp [Good]) wm rfl
      exact ⟨rfl, fun x h1 h2 => by show st1.memory x = _; rw [hm1]; exact hmem' x h1 h2⟩
  have hres := H s0 hs0 rfl (by rw [hr, hret]; trivial)
  rw [hr, hret] at hres
  exact hres v rfl

/-- `decode_witness_to_mpt` keeps every cell below `p0.hp` belonging to a non-`nodeU` object in `Γ0`. -/
theorem dwtm_nonnode_keep :
    FunSpec σ guestCtx (nm "decode_witness_to_mpt") (fun vs s r t =>
      ∀ Γ0 p0, G guestC (guestHooksR (σ := σ)) Γ0 s → ptrsOf s = some p0 →
        MemSafe.Dn.DwTPre vs s Γ0 → ∀ v, r = .returned v →
        ∀ a : BitVec 64, a.toNat < p0.hp →
          (∃ o ∈ Γ0, o.lo ≤ a.toNat ∧ a.toNat < o.hi ∧
            o.ty ∉ [tNHASHED, tNLEAF, tNEXT, tNBRANCH]) →
          t.memory a = s.memory a) := by
  intro vs body callee rs hl s0 hs0 hloc r hr Γ0 p0 hG0 hp0 hpre v hret
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen Band.code_dwtm hl
  obtain ⟨⟨DB, rh, rfl, pq, hpq, hord, hW⟩, DB', rh', hvs', hNR⟩ := hpre
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs'
  obtain ⟨rfl, rfl⟩ := hvs'
  rw [hp0] at hpq; cases hpq
  have hA := (hbind 0 (by decide) (by simp)).1
  have hB := (hbind 1 (by decide) (by simp)).1
  have hF := Rec.foldOK_guestR (σ := σ)
  have hGood : Good (some (.returned v)) := by simp [Good]
  have hNba : ¬ Abortive (.returned v) := by simp [Abortive]
  have H : Hoare σ guestCtx (fun s => s = s0) Band.dwtmBody
      (fun r' t => ∀ v', r' = some (.returned v') →
        ∀ a : BitVec 64, a.toNat < p0.hp →
          (∃ o ∈ Γ0, o.lo ≤ a.toNat ∧ a.toNat < o.hi ∧
            o.ty ∉ [tNHASHED, tNLEAF, tNEXT, tNBRANCH]) →
          t.memory a = s0.memory a) := by
    unfold Band.dwtmBody
    -- 1. `is_empty := memeq(...)`
    refine hoare_decCallS (((Spec.Mpt.Leaves.ndb_mw guestCtx_code Spec.Mpt.Leaves.memeq_mem').and
      (Spec.Mpt.Leaves.ndb_ptrs guestCtx_code Spec.Mpt.Leaves.memeq_mem')).and
      (MemSafe.Dn.sumA_of_csumm MemSafe.Dn.memeq_R))
      fun s _ hs vs1 hvs1 callee1 v1 st1 ⟨⟨hm1, hp1⟩, hsum1⟩ _ _ => ?_
    rcases hs.symm with rfl
    have hlen1 : vs1.length = 3 := by rw [Rec.evs_len2 hvs1]; rfl
    have hA1 : ArgsOK guestC Γ0 p0 (⟨[.any, .any, .any], [], [], false⟩ : Sig).params vs1 :=
      argsOK_any (by intro pt h; simpa using h) (by simp [hlen1])
    obtain ⟨Γ1, p0a, p1a, hcore1, -⟩ := hsum1 (by simp [Good]) (by simp [Abortive]) Γ0 hG0 ⟨p0, hp0, hA1⟩ trivial
    have hp1' : ptrsOf st1 = some p0 := hp1.trans hp0
    have hG1 : G guestC (guestHooksR (σ := σ)) Γ1 st1 := hcore1.2.2.2.2.2.1
    have hext1 : Ext Γ0 Γ1 := hcore1.2.2.2.1
    have hL1 : (setVarHOLFinite (nm "is_empty") v1 { st1 with locals := s0.locals }).locals.lookup (nm "db") =
        some (.val (.word DB)) ∧
        (setVarHOLFinite (nm "is_empty") v1 { st1 with locals := s0.locals }).locals.lookup (nm "root_hash") = some rh :=
      ⟨by rw [lk_set_ne _ _ (by decide), hloc]; exact hA, by rw [lk_set_ne _ _ (by decide), hloc]; exact hB⟩
    refine hoare_seq (R := fun r' t => (r' = none ∧ t = setVarHOLFinite (nm "is_empty") v1 { st1 with locals := s0.locals }) ∨
        (r' ≠ none ∧ ∀ v', r' = some (.returned v') → ∀ a : BitVec 64, a.toNat < p0.hp →
          (∃ o ∈ Γ0, o.lo ≤ a.toNat ∧ a.toNat < o.hi ∧ o.ty ∉ [tNHASHED, tNLEAF, tNEXT, tNBRANCH]) → t.memory a = s0.memory a))
      ?_ (fun _ _ _ hr' _ h => h.elim (fun h1 => absurd h1.1 hr') (fun h2 => h2.2)) ?_
    · refine hoare_ite (hoare_return fun t _ ht _ _ => Or.inr ⟨by simp, fun _ _ a _ _ => by rw [ht.1]; exact congrFun hm1 a⟩)
        (hoare_skip fun t _ ht => Or.inl ⟨rfl, ht.1⟩)
    · refine hoare_pre (P := fun t => t = setVarHOLFinite (nm "is_empty") v1 { st1 with locals := s0.locals }) ?_
        (fun _ _ h => h.elim (fun h1 => h1.2) (fun h2 => absurd rfl h2.1))
      -- 2. `r := nodedb_lookup(db, root_hash)`
      refine hoare_decCallS ((((Spec.Mpt.Leaves.ndb_mw guestCtx_code Spec.Mpt.Leaves.nodedb_lookup_mem).and
        (Spec.Mpt.Leaves.ndb_ptrs guestCtx_code Spec.Mpt.Leaves.nodedb_lookup_mem)).and
        ((Spec.Mpt.Leaves.funSpec_nodedb_lookup_ret guestCtx_code).and (MemSafe.Dn.funSpec_nodedb_lookup_leaf guestCtx_code))).and
        (MemSafe.Dn.sumA_of_csumm MemSafe.Dn.nodedbLookup_R))
        fun s2 _ hs2 vs2 hvs2 callee2 v2 st2 ⟨⟨⟨hm2, hp2⟩, hret2, hleaf2⟩, hsum2⟩ _ hsh2 => ?_
      subst hs2
      rw [evs_cons (ev_lw hL1.1) (evs_cons (by rw [ev_lv]; exact hL1.2) evs_nil)] at hvs2; cases hvs2
      obtain ⟨x, y, z, rfl⟩ := MemSafe.Dn.w3_of_sh hsh2
      have hm20 : st2.memory = s0.memory := hm2.trans hm1
      have hp20 : ptrsOf st2 = some p0 := hp2.trans hp1'
      have hA2 : ArgsOK guestC Γ1 p0 (⟨[.any, .any], [], [], false⟩ : Sig).params [.val (.word DB), rh] :=
        argsOK_any (by intro pt h; simpa using h) (by simp)
      obtain ⟨Γ2, p0b, p2b, hcore2, -⟩ := hsum2 (by simp [Good]) (by simp [Abortive]) Γ1
        (Frames.G_congr (s := st1) hF.hH rfl rfl rfl rfl hG1) ⟨p0, hp1', hA2⟩ trivial
      have hG2_st : G guestC (guestHooksR (σ := σ)) Γ2 st2 := hcore2.2.2.2.2.2.1
      have hext2 : Ext Γ0 Γ2 := Frames.ext_trans hext1 hcore2.2.2.2.1
      have hnl2 : Spec.Mpt.Leaves.NlRet p0.hp (wv [x, y, z]) :=
        hret2 _ rfl DB rh p0.hp rfl (by show Spec.Mpt.Leaves.NdbW DB p0.hp st1.memory; rw [hm1]; exact hW)
      have hvin2 : ∀ x' y' z' : BitVec 64, wv [x, y, z] = wv [x', y', z'] → Hooks.VInR tVAL Γ2 y' z' :=
        fun x' y' z' hvv => Hooks.vInR_ext hext2 (MemSafe.Dn.vin_of_lookup (by show Hooks.NdbR Γ0 st1.memory DB; rw [hm1]; exact hNR)
          (hleaf2 _ rfl DB rh rfl) hvv)
      set u2 := setVarHOLFinite (nm "r") (wv [x, y, z]) { st2 with locals := _ }
      have hr2 : u2.locals.lookup (nm "r") = some (wv [x, y, z]) := lk_set_self _ _ _
      have hdb2 : u2.locals.lookup (nm "db") = some (.val (.word DB)) := by rw [lk_set_ne _ _ (by decide)]; exact hL1.1
      have hrh2 : u2.locals.lookup (nm "root_hash") = some rh := by rw [lk_set_ne _ _ (by decide)]; exact hL1.2
      refine hoare_seq (R := fun r' t => (r' = none → t = u2 ∧ x ≠ 0) ∧ ∀ v', r' ≠ some (.returned v')) ?_
        (fun _ _ _ _ _ h v' hret' => absurd hret' (h.2 v')) ?_
      · refine hoare_ite ?_ (hoare_skip fun t _ ⟨ht, hc0⟩ => ⟨fun _ => ⟨ht, ?_⟩, fun _ h => by cases h⟩)
        · refine hoare_callD (funSpec_of_funRet (Spec.funRet_mpt_fail guestCtx_code))
            fun _ _ _ _ _ _ w _ hR _ => (hR w rfl).elim
        · subst ht
          exact Spec.Mpt.Dec.ne_of_else (Spec.Mpt.Dec.ev_rfield_w (i := 0) hr2 rfl) hc0
      · refine hoare_pre (P := fun t => t = u2 ∧ x ≠ 0) ?_ (fun _ _ h => h.1 rfl)
        -- 3. `nd := _decode_witness_node(db, r.1, r.2)`
        refine hoare_decCallS (dwn_heap_keep.and MemSafe.Dn.sumSpecA_dwn_G)
          fun s3 _ ⟨hs3, hx0⟩ vs3 hvs3 callee3 v3 st3 ⟨hkeep3, hsum3⟩ _ hsh3 => ?_
        subst hs3
        rw [evs_cons (ev_lw hdb2) (evs_cons (Spec.Mpt.Dec.ev_rfield_w (i := 1) hr2 rfl)
          (evs_cons (Spec.Mpt.Dec.ev_rfield_w (i := 2) hr2 rfl) evs_nil))] at hvs3; cases hvs3
        obtain ⟨ND, rfl⟩ := val_of_shapeEq_one' hsh3
        obtain ⟨hy1, hy2⟩ := hnl2 x y z rfl hx0
        have hdec3 : Spec.Mpt.Dec.DecPre Spec.Mpt.Leaves.NdbW [.val (.word DB), .val (.word y), .val (.word z)]
            (callEntryStateHOLFinite u2 callee3) :=
          ⟨DB, y, z, rfl, ⟨p0, hp20, hord⟩, p0.hp, p0, hp20, hy1, hy2, le_rfl, by show Spec.Mpt.Leaves.NdbW DB p0.hp st2.memory; rw [hm20]; exact hW⟩
        have hmk3 : ∀ a : BitVec 64, heapBase ≤ a.toNat → a.toNat < p0.hp → st3.memory a = s0.memory a := by
          intro a ha1 ha2
          have := hkeep3 p0 hp20 hdec3 (.val (.word ND)) rfl a ha1 ha2
          rw [this]; exact congrFun hm20 a
        have hG2 : G guestC (guestHooksR (σ := σ)) Γ2 (callEntryStateHOLFinite u2 callee3) :=
          Frames.G_congr (s := st2) hF.hH rfl rfl rfl rfl hG2_st
        have hS3 := hsum3 (by simp [Good]) (by simp [Abortive]) Γ2 hG2
          ⟨p0, hp20, argsOK_any (by intro pt h; simp [MemSafe.Dn.bdSig] at h; rcases h with rfl | rfl | rfl <;> rfl) (by simp [MemSafe.Dn.bdSig])⟩
          ⟨hdec3, DB, y, z, rfl, Hooks.ndbR_ext hext2 (by show Hooks.NdbR Γ0 st2.memory DB; rw [hm20]; exact hNR), hvin2 x y z rfl⟩
        obtain ⟨Γ3, p0', p3, hcore3, -⟩ := hS3
        obtain ⟨hp0'e, hp3, hmono3, hext3, -, hG3, -, -, -, hret3⟩ := hcore3
        have hp0'e2 : ptrsOf (callEntryStateHOLFinite u2 callee3) = some p0 := hp20
        rw [hp0'e2] at hp0'e; cases hp0'e
        have hext03 : Ext Γ0 Γ3 := Frames.ext_trans hext2 hext3
        have hND_fits : Fits Γ3 Types.nodeU ND := hret3 _ rfl 0 _ ND rfl (by simp [flattenHOL])
        set u3 := setVarHOLFinite (nm "nd") (.val (.word ND)) { st3 with locals := u2.locals }
        have hnd3 : u3.locals.lookup (nm "nd") = some (.val (.word ND)) := lk_set_self _ _ _
        have hrh3 : u3.locals.lookup (nm "root_hash") = some rh := by rw [lk_set_ne _ _ (by decide)]; exact hrh2
        refine hoare_seq (R := fun r' t => (r' = none →
            ∀ a : BitVec 64, a.toNat < p0.hp →
              (∃ o ∈ Γ0, o.lo ≤ a.toNat ∧ a.toNat < o.hi ∧ o.ty ∉ [tNHASHED, tNLEAF, tNEXT, tNBRANCH]) →
              t.memory a = s0.memory a) ∧ ∀ v', r' ≠ some (.returned v'))
          ?_ (fun _ _ _ _ _ h v' hret' => absurd hret' (h.2 v'))
          (hoare_pre (hoare_return fun t _ h _ _ _ _ => h) (fun _ _ h => h.1 rfl))
        refine hoare_ite ?_ (hoare_skip fun t _ ⟨ht, _⟩ => ⟨fun _ a ha ⟨o, ho, hlo, hhi, hty⟩ => ?_, fun _ h => by cases h⟩)
        · -- `if nd != 0`: `h := alloc(32); memcpy(h, root_hash, 32); st nd + 24, h`
          refine hoare_pre (P := fun t => t = u3) ?_ (fun _ _ h => h.1)
          refine hoare_decCallS (MemSafe.allocSpec_alloc guestCtx_code)
            fun s4 _ hs4 vs4 hvs4 callee4 v4 st4 hR4 _ _ => ?_
          subst hs4; rw [evs_cons (ev_cw _ 32) evs_nil] at hvs4; cases hvs4
          have hord3 : p3.Ordered := by obtain ⟨p', hp', ho', -⟩ := hG3; rw [hp3] at hp'; cases hp'; exact ho'
          obtain ⟨hm4, -, p4, hp4, hord4, hmono4, hq4⟩ := hR4 (by simp [Good]) _ p3 rfl hp3 hord3
          obtain ⟨H, rfl, hH8, ⟨hH1, hH2⟩, hHfree⟩ := hq4 _ rfl
          have hp3H : p3.hp ≤ H.toNat := by
            by_contra hlt; exact hHfree H.toNat le_rfl (by simp) (Or.inl ⟨hH1, by omega⟩)
          have hHse : H.toNat + 32 ≤ MemSafe.scratchEnd := by
            have := hord4.2.1; unfold MemSafe.heapEnd MemSafe.scratchEnd at *
            have h32 : (BitVec.ofNat 64 32).toNat = 32 := by decide
            rw [h32] at hH2; omega
          set u4 := setVarHOLFinite (nm "h") (.val (.word H)) { st4 with locals := u3.locals }
          have hh4 : u4.locals.lookup (nm "h") = some (.val (.word H)) := lk_set_self _ _ _
          have hnd4 : u4.locals.lookup (nm "nd") = some (.val (.word ND)) := by rw [lk_set_ne _ _ (by decide)]; exact hnd3
          have hrh4 : u4.locals.lookup (nm "root_hash") = some rh := by rw [lk_set_ne _ _ (by decide)]; exact hrh3
          refine hoare_seq (R := fun r' t => r' = none ∧ t.locals = u4.locals ∧
              ∀ a : BitVec 64, a.toNat < p0.hp → heapBase ≤ a.toNat → t.memory a = s0.memory a)
            ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
          · refine hoare_callD (MemSafe.Helpers.foot_memcpy guestCtx_code hF.hal)
              fun s5 _ hs5 vs5 hvs5 callee5 v5 st5 hR5 _ => ?_
            subst hs5
            rw [evs_cons (ev_lw hh4) (evs_cons (by rw [ev_lv]; exact hrh4) (evs_cons (ev_cw _ 32) evs_nil))] at hvs5
            cases hvs5
            have hbp : MemSafe.Helpers.BufPre 0 2 [.val (.word H), rh, .val (.word (BitVec.ofNat 64 32))] :=
              ⟨H, BitVec.ofNat 64 32, rfl, rfl, Or.inr (by change H.toNat + 32 ≤ MemSafe.scratchEnd; exact hHse)⟩
            have hmod5 := hR5 (by simp [Good]) hbp
            refine ⟨rfl, rfl, fun a ha1 ha2 => ?_⟩
            have hnot : ¬ MemSafe.Helpers.BufR 0 2 [.val (.word H), rh, .val (.word (BitVec.ofNat 64 32))] a := by
              rintro ⟨D', N', hD', hN', hov⟩
              simp [argW, MemSafe.wordOf] at hD' hN'; subst hD' hN'
              have := hov.1; have := hov.2.1; have := hH8; have := hmono3.1; have := hp3H; omega
            have e5 : st5.memory a = st4.memory a := hmod5.2 a hnot
            show st5.memory a = s0.memory a
            rw [e5, hm4]; exact hmk3 a ha2 ha1
          · refine hoare_pre (P := fun t => t.locals = u4.locals ∧
                ∀ a : BitVec 64, a.toNat < p0.hp → heapBase ≤ a.toNat → t.memory a = s0.memory a)
              ?_ (fun _ _ h => h.2)
            refine hoare_store fun t ht ⟨hloc_t, hmem_t⟩ w v' mem hw hv' hmem => ⟨fun _ a ha ⟨o, ho, hlo, hhi, hty⟩ => ?_, fun _ h => by cases h⟩
            rw [ev_add_cw (by rw [hloc_t]; exact hnd4) 24] at hw; cases hw
            rw [ev_lv, hloc_t, hh4] at hv'; cases hv'
            simp only [flattenHOL] at hmem
            obtain ⟨hd_nd, rfl⟩ := stores_one hmem
            have hnd_nn : nullMax ≤ ND.toNat := by
              have hns := MemSafe.nullSafe_guestCtx (ND + BitVec.ofNat 64 24) (by rw [← ht.2.1]; exact hd_nd)
              rw [BitVec.toNat_add, BitVec.toNat_ofNat] at hns
              unfold heapBase at hns; unfold nullMax
              have := ND.isLt; by_contra hlt
              rw [Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)] at hns; omega
            obtain ⟨oN, hoN, hbN, htyN⟩ : ∃ oN ∈ Γ3, oN.base = ND ∧ oN.ty ∈ [tNHASHED, tNLEAF, tNEXT, tNBRANCH] := by
              rcases hND_fits with hlt | h
              · exact absurd hlt (by omega)
              · exact h
            obtain ⟨p3', hp3', hord3', hL3, -⟩ := hG3
            rw [hp3] at hp3'; cases hp3'
            obtain ⟨o', ho', hb', hty', hsz'⟩ := hext03 o ho
            have hne_obj : o' ≠ oN := fun e => by subst e; rw [hty'] at htyN; exact hty htyN
            have hne_addr : a ≠ ND + BitVec.ofNat 64 24 := by
              intro e; subst e
              have hszN : 32 ≤ oN.size := by
                have hmin := (hL3.1 oN hoN).2.2.2.1
                simp only [List.mem_cons, List.not_mem_nil, or_false] at htyN
                rcases htyN with h | h | h | h <;> rw [h] at hmin <;> exact le_trans (by decide) hmin
              have hslot3 : oN.HasSlot 3 := by unfold Obj.HasSlot; omega
              have hcell3 : oN.cell 3 = ND + BitVec.ofNat 64 24 := by unfold Obj.cell; rw [hbN]
              obtain ⟨h3to, -⟩ := cell_toNat hord3' hL3 hoN hslot3
              rw [hcell3] at h3to
              obtain ⟨i, hi, rfl⟩ := List.mem_iff_getElem.mp ho'
              obtain ⟨j, hj, rfl⟩ := List.mem_iff_getElem.mp hoN
              have hij : i ≠ j := fun e => hne_obj (by subst e; rfl)
              have hdisj := hL3.2 i j hi hj hij
              unfold Obj.lo Obj.hi at *
              rw [hb'] at hdisj
              omega
            show (if a = ND + BitVec.ofNat 64 24 then .word H else t.memory a) = s0.memory a
            rw [if_neg hne_addr]
            have ha_hb : heapBase ≤ a.toNat := by
              obtain ⟨p0'', hp0'', hord0'', hL0, -⟩ := hG0
              rw [hp0] at hp0''; cases hp0''
              have hlive := (hL0.1 o ho).2.2.2.2
              cases hr : (guestC.ty o.ty).region <;> rw [hr] at hlive <;> simp only [Region.Live] at hlive <;>
                have := hord0''.1 <;> have := hord0''.2.1 <;> have := hord0''.2.2.1 <;>
                have := hord0''.2.2.2.1 <;> have := hord0''.2.2.2.2.1 <;>
                unfold Obj.lo Obj.hi heapBase MemSafe.heapEnd MemSafe.scratchEnd at * <;> omega
            exact hmem_t a ha ha_hb
        · subst ht
          have ha_hb : heapBase ≤ a.toNat := by
            obtain ⟨p0'', hp0'', hord0'', hL0, -⟩ := hG0
            rw [hp0] at hp0''; cases hp0''
            have hlive := (hL0.1 o ho).2.2.2.2
            cases hr : (guestC.ty o.ty).region <;> rw [hr] at hlive <;> simp only [Region.Live] at hlive <;>
              have := hord0''.1 <;> have := hord0''.2.1 <;> have := hord0''.2.2.1 <;>
              have := hord0''.2.2.2.1 <;> have := hord0''.2.2.2.2.1 <;>
              unfold Obj.lo Obj.hi heapBase MemSafe.heapEnd MemSafe.scratchEnd at * <;> omega
          exact hmk3 a ha_hb ha
  have hres := H s0 hs0 rfl (by rw [hr, hret]; trivial)
  rw [hr, hret] at hres
  exact hres v rfl

/-! ## 5. Amortized `ws_storage_trie` (`wst_amort`) -/

/-- A 32-byte key lying in a `.heap` object of `Γ` whose type is not an MPT node type (e.g. `tB32` or `tVAL`). -/
def WstAmortPre (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ Γ p R, vs = [.val (.word R)] ∧ G guestC (guestHooksR (σ := σ)) Γ s ∧
    ptrsOf s = some p ∧ BufOK guestC Γ p R.toNat 32 ∧
    ∀ a : BitVec 64, Overlap R.toNat 32 a →
      ∃ o ∈ Γ, o.lo ≤ a.toNat ∧ a.toNat < o.hi ∧ (guestC.ty o.ty).region = .heap ∧
        o.ty ∉ [tNHASHED, tNLEAF, tNEXT, tNBRANCH]

private theorem stCnt_of_ws {s : State σ} {w : BitVec 64}
    (hw : gword s (nm "ws") = some w) (hnn : nullMax ≤ w.toNat) :
    stCnt s = CNT s.memory (rd s.memory (w + BitVec.ofNat 64 32)) := by
  unfold stCnt CNT hdr gword at *
  cases h : s.globals.lookup (nm "ws") with
  | none => rw [h] at hw; cases hw
  | some v =>
    rw [h] at hw
    cases v with
    | val wl =>
      cases wl with
      | word w' =>
        simp only [Option.some.injEq] at hw; subst hw
        dsimp only; rw [if_neg (Nat.not_lt.mpr hnn)]
    | rStruct _ => cases hw
    | nStruct _ => cases hw

/-- **Main amortized theorem for `ws_storage_trie`**:
normal returning calls pay at most `bWstAmort = 224,412,041,490` plus potential drop `wstPot s - wstPot t`;
exceptions pay at most `wstPot s + wstB`. -/
theorem wst_amort :
    AmortCalleeCostP σ guestCtx (nm "ws_storage_trie") WstAmortPre bWstAmort Wit.wstB := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hGT : guestC.GT.lookup (nm "ws") = some (.nptr tWSR) := Types.gt_ws
  have hWS4 : (guestC.ty tWSR).slot 4 = .ptr tHTh32 := by decide
  have hCostGet : Inv.CalleeCostP σ guestCtx (nm "htab_get") (fun _ _ => True) Wit.bHtabGet :=
    Inv.calleeCostP_of_calleeCost (calleeCost_of_tbl (InitECandidate.Solver.Walk.HChunk.hd23B_sound (σ := σ)).1 rfl)
  have hCostSet : Inv.CalleeCostP σ guestCtx (nm "htab_set") (fun _ _ => True) Wit.bHtabSet :=
    Inv.calleeCostP_of_calleeCost InitECandidate.Solver.Walk.hs_cost3
  have hSpecGet :=
    ((((Spec.Mpt.Leaves.ndb_mw guestCtx_code Spec.Mpt.Leaves.htab_get_mem).and
      (Spec.Mpt.Leaves.ndb_ptrs guestCtx_code Spec.Mpt.Leaves.htab_get_mem)).and
      ((funSpec_gw (σ := σ) (X := guestCtx) (by rw [guestCtx_code]; exact Wit.ndb_gwClosed_ws)
        Spec.Mpt.Leaves.htab_get_mem).and funSpec_htab_get_miss)).and
      (MemSafe.Dn.sumA_of_csumm MemSafe.Dn.htabGet_R)).and
      (funSpec_be' (σ := σ) (X := guestCtx) (nm "htab_get"))
  have hSpecDwtm := ((dwtm_gw_ws (σ := σ)).and (dwtm_nonnode_keep (σ := σ))).and (MemSafe.Dn.sumSpecA_dwtm_G (σ := σ))
  have hSpecSet := ((funSpec_htab_set_miss (σ := σ)).and (setSpecK (σ := σ) guestCtx_code)).and (MemSafe.summ_funSpec (MemSafe.Dn.htabSet_R (σ := σ)))
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hbind⟩ := MemSafe.lookupCode_gen Wit.code_wst hl
  match vs, hlen with
  | [vR], _ =>
  unfold Wit.wstBody
  refine amort_dec fun s0 hs0 ⟨hloc, ⟨Γ0, p0, R, hvsR, hG0, hp0, hbuf0, hRheap⟩, _⟩ vt hvt _ => ?_
  simp only [List.cons.injEq, and_true] at hvsR; subst hvsR
  have hR0 : s0.locals.lookup (nm "root") = some (.val (.word R)) := by
    rw [hloc]; exact (hbind 0 (by decide) (by simp)).1
  obtain ⟨w, hw, hnn, rfl⟩ := MemSafe.Dn.ws_load hs0 (k := 32) (by decide) hvt
  set T : BitVec 64 := rd s0.memory (w + BitVec.ofNat 64 32)
  have hTfits0 : Fits Γ0 (.ptr tHTh32) T := MemSafe.Dn.ws_tab_fits hGT hWS4 hG0 hw hnn
  obtain ⟨oT0, hoT0, hbT0, htyT0⟩ := hTfits0
  obtain ⟨oW0, hoW0, hbW0, htyW0⟩ : ∃ oW ∈ Γ0, oW.base = w ∧ oW.ty = tWSR := by
    obtain ⟨p', hp', -, -, -, -, hGl, -⟩ := hG0
    obtain ⟨w', hw', hf⟩ := hGl _ _ hGT
    rw [hw] at hw'; cases hw'
    rcases hf with hlt | h
    · omega
    · exact h
  have hCnt0 : stCnt s0 = CNT s0.memory T := stCnt_of_ws hw hnn
  set s1 := setVarHOLFinite (nm "t") (.val (.word T)) s0
  have hT1 : s1.locals.lookup (nm "t") = some (.val (.word T)) := lk_set_self _ _ _
  have hR1 : s1.locals.lookup (nm "root") = some (.val (.word R)) := by rw [lk_set_ne _ _ (by decide)]; exact hR0
  -- Step 1: `m := htab_get(t, root)`
  refine (amort_decCall
    (Bkn := 1 + Wit.bHtabSet + 1)
    (Bka := 1 + wstUnit + (1 + Wit.bHtabSet))
    (hf := fun vs' b' c' r' hl' =>
      amort_of_cost_pure ((hCostGet vs' b' c' r' hl').pre (fun _ _ h => ⟨h.1, h.2.1⟩)) fun u hu hPu _ => by
      have hm := Spec.Mpt.Leaves.ndb_mw guestCtx_code Spec.Mpt.Leaves.htab_get_mem vs' b' c' r' hl' u hu hPu.1
      have hg := funSpec_gw (σ := σ) (X := guestCtx) (by rw [guestCtx_code]; exact Wit.ndb_gwClosed_ws)
        Spec.Mpt.Leaves.htab_get_mem vs' b' c' r' hl' u hu hPu.1
      cases h : (evaluateHOLFiniteState u b').1 with
      | none => exact absurd h hPu.2.2
      | some rv => exact ⟨hm rv h, hg rv h⟩)
    (hpre := fun _ _ _ _ _ _ => trivial)
    (hspec := hSpecGet)
    (hk := ?_)).mono (by unfold bWstAmort; omega) (by unfold Wit.wstB wstUnit; omega)
  rintro u1 hu1 rfl vs1 hvs1 callee1 vm st1 ⟨⟨⟨⟨hm1, hp1⟩, hgw1, hmiss1⟩, hsum1⟩, hbe1⟩ hshm
  change evs s1 [lv (nm "t"), lv (nm "root")] = some vs1 at hvs1
  rw [evs_cons (ev_lw hT1) (evs_cons (ev_lw hR1) evs_nil)] at hvs1; cases hvs1
  obtain ⟨ms, hms, rfl⟩ := eq_wv_of_shapeEq' (k := 2) hshm
  match ms, hms with
  | [m0, m1], _ =>
  have hA1 : ArgsOK guestC Γ0 p0 (⟨[.any, .any], [], [], false⟩ : Sig).params [.val (.word T), .val (.word R)] :=
    argsOK_any (by intro pt h; simpa using h) (by simp)
  obtain ⟨Γ1, p0a, p1a, hcore1, -⟩ := hsum1 (by simp [Good]) (by simp [Abortive]) Γ0
    (Frames.G_congr (s := s0) hF.hH rfl rfl rfl rfl hG0) ⟨p0, hp0, hA1⟩ trivial
  obtain ⟨hp0ae, hp1a, hmono1, hext1, hnf1, hG1, -⟩ := hcore1
  change ptrsOf s0 = some p0a at hp0ae
  rw [hp0] at hp0ae; cases hp0ae
  have hp1_eq : ptrsOf st1 = some p0 := hp1.trans hp0
  rw [hp1_eq] at hp1a; cases hp1a
  have hord0 : p0.Ordered := by obtain ⟨p', hp', ho', -⟩ := hG0; rw [hp0] at hp'; cases hp'; exact ho'
  have hbuf1 : BufOK guestC Γ1 p0 R.toNat 32 :=
    MemSafe.Dn.bufOK_call hord0 hord0 hmono1 hext1 hnf1 hbuf0
  have hws1 : gword st1 (nm "ws") = some w := by unfold gword at hw ⊢; rw [hgw1]; exact hw
  have hCnt1 : stCnt st1 = CNT s0.memory T := by
    rw [stCnt_of_ws hws1 hnn, hm1]; rfl
  set s2 := setVarHOLFinite (nm "m") (wv [m0, m1]) { st1 with locals := s1.locals }
  have hm2_loc : s2.locals.lookup (nm "m") = some (wv [m0, m1]) := lk_set_self _ _ _
  have hT2 : s2.locals.lookup (nm "t") = some (.val (.word T)) := by rw [lk_set_ne _ _ (by decide)]; exact hT1
  have hR2 : s2.locals.lookup (nm "root") = some (.val (.word R)) := by rw [lk_set_ne _ _ (by decide)]; exact hR1
  -- Step 2: `if m.0 != 0 { return m.1 - 1; } else { skip }`
  refine (amort_seq (R := fun u => u = s2 ∧ m0 = 0)
    (B2n := 1 + Wit.bHtabSet + 1) (B2a := 1 + wstUnit + (1 + Wit.bHtabSet))
    (amort_ite (amort_return) amort_skip)
    (hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h)
      (hoare_skip fun t _ ⟨ht, hc0⟩ _ => ⟨ht, by
        subst ht
        obtain ⟨a, b, ha, hb', hab⟩ := cmp_false hc0
        change ev s2 (ExpHOL.rfield 0 (lv (nm "m"))) = some (.val (.word a)) at ha
        rw [Spec.Mpt.Dec.ev_rfield_w (i := 0) hm2_loc rfl] at ha; rw [ev_cw] at hb'
        cases ha; cases hb'
        simp only [wordCmpHOL, Bool.not_eq_false', beq_iff_eq] at hab; exact hab⟩))
    ?_).mono (by omega) (by omega)
  -- Step 3: `m0 = 0`, so `HtabMiss` holds! Run `decode_witness_to_mpt` + `htab_set` + `return`!
  intro u2 hu2 ⟨hu2eq, hm0⟩ hg2
  subst hu2eq; subst hm0
  have hKL0 : (hdr s0.memory T 0).toNat = 32 := by
    obtain ⟨-, -, -, -, -, -, -, hW0⟩ := hG0
    have htw := (htabHooks_guestR (σ := σ)).get Γ0 s0 oT0 (by rw [htyT0]; decide) (hW0 oT0 hoT0)
    have hkl := htw.2.2.2.2.2
    unfold KLOK at hkl
    rw [← hbT0, hkl, htyT0]; decide
  have hMiss0 : HtabMiss s0.memory s0.memaddrs s0.be T R :=
    hmiss1 T R rfl (by show (hdr s0.memory T 0).toNat < 2 ^ 62; omega) m1 rfl
  -- Now evaluate `decCall (nm "node") .one (nm "decode_witness_to_mpt") ...` directly!
  revert hg2
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  split; · intro h; exact absurd h.2 (by simp)
  rename_i vs2 hvs2
  split; · intro h; exact absurd h.2 (by simp)
  rename_i body2 callee2 rs2 hlk2
  have hlk2X : lookupCodeHOLFinite guestCtx.code.lookup (nm "decode_witness_to_mpt") vs2 =
      some (body2, callee2, rs2) := by rw [← hu2.1]; exact hlk2
  split; · intro h; exact absurd h.1 (by simp)
  rename_i hclk2
  have he2 : InCtx (callEntryStateHOLFinite s2 callee2) guestCtx := hu2
  have hce2_clk : (callEntryStateHOLFinite s2 callee2).clock + 1 = s2.clock := by
    simp only [callEntryStateHOLFinite]; omega
  -- Extract `vs2 = [rd s0.memory (w + 0), R]` and `DwTPre`!
  obtain ⟨a1, vs', rfl, h1, h2⟩ := evs_cons_inv hvs2
  obtain ⟨a2, vs'', rfl, h2', h3⟩ := evs_cons_inv h2
  rw [evs_nil] at h3; cases h3
  rw [ev_lw hR2] at h2'; cases h2'
  obtain ⟨w', hw', hnn', rfl⟩ := MemSafe.Dn.ws_load hu2 (k := 0) (by decide) h1
  have hww' : w' = w := by
    change gword st1 (nm "ws") = some w' at hw'
    rw [hws1] at hw'; exact (Option.some.inj hw').symm
  rw [hww'] at hlk2 hlk2X
  have ew0 : w + BitVec.ofNat 64 0 = w := by simp
  rw [ew0] at hlk2 hlk2X
  have hdwPre : Band.DwPre [.val (.word (rd s2.memory w)), .val (.word R)] (callEntryStateHOLFinite s2 callee2) := by
    have hG1c : G guestC (guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite s2 callee2) :=
      Frames.G_congr (s := st1) hF.hH rfl rfl rfl rfl hG1
    exact Wit.dwPre_of_G hGT hG1c hws1 hnn (.val (.word R))
  have hdwTPre : MemSafe.Dn.DwTPre [.val (.word (rd s2.memory w)), .val (.word R)] (callEntryStateHOLFinite s2 callee2) Γ1 := by
    refine ⟨hdwPre, rd s2.memory w, .val (.word R), rfl, ?_⟩
    have hG1c : G guestC (guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite s2 callee2) :=
      Frames.G_congr (s := st1) hF.hH rfl rfl rfl rfl hG1
    exact Wit.ndbR_of_G hGT hG1c hws1 hnn
  cases hc2 : evaluateHOLFiniteState (callEntryStateHOLFinite s2 callee2) body2 with
  | mk r2 st2 =>
    dsimp only
    cases r2 with
    | none => intro h; exact absurd h.2 (by simp)
    | some rv2 =>
      cases rv2 with
      | returned vnd =>
        dsimp only
        split
        · rename_i hshnd
          have hshnd1 : shapeEqHOL (shapeOfHOLExact vnd) .one = true := (Bool.and_eq_true _ _ |>.mp hshnd).1
          obtain ⟨ND, rfl⟩ := val_of_shapeEq_one' hshnd1
          have hclk_dw : (callEntryStateHOLFinite s2 callee2).clock ≤ st2.clock + wstUnit := by
            have := DecFast.dwtm_costP_fast _ body2 callee2 rs2 hlk2X (callEntryStateHOLFinite s2 callee2) he2
              ⟨rfl, hdwPre⟩ (by rw [hc2]; simp [Good])
            rw [hc2] at this; exact this
          have ⟨⟨hgw2, hkeep2⟩, hsum2⟩ := hSpecDwtm _ body2 callee2 rs2 hlk2X
            (callEntryStateHOLFinite s2 callee2) he2 rfl (.returned (.val (.word ND))) (congrArg Prod.fst hc2)
          rw [hc2] at hgw2 hkeep2 hsum2; dsimp only at hgw2 hkeep2 hsum2
          have hA2 : ArgsOK guestC Γ1 p0 Stor.storDwSig.params [.val (.word (rd s2.memory w)), .val (.word R)] :=
            argsOK_any (by intro pt h; simp [Stor.storDwSig] at h; rcases h with rfl | rfl <;> rfl) (by simp [Stor.storDwSig])
          obtain ⟨Γ2, p0b, p2, hcore2, -⟩ := hsum2 (by simp [Good]) (by simp [Abortive]) Γ1
            (Frames.G_congr (s := st1) hF.hH rfl rfl rfl rfl hG1) ⟨p0, hp1_eq, hA2⟩ hdwTPre
          obtain ⟨hp0be, hp2, hmono2, hext2, hnf2, hG2, hmod2, -⟩ := hcore2
          change ptrsOf st1 = some p0b at hp0be
          rw [hp1_eq] at hp0be; cases hp0be
          have hord2 : p2.Ordered := by obtain ⟨p', hp', ho', -⟩ := id hG2; rw [hp2] at hp'; cases hp'; exact ho'
          have hbuf2 : BufOK guestC Γ2 p2 R.toNat 32 :=
            MemSafe.Dn.bufOK_call hord0 hord2 hmono2 hext2 hnf2 hbuf1
          have hws2 : gword st2 (nm "ws") = some w := by unfold gword at hws1 ⊢; rw [hgw2]; exact hws1
          -- `st2.memory (w + 32) = s0.memory (w + 32)` (so `rd st2.memory (w + 32) = T`)
          have hm_ws32 : st2.memory (w + BitVec.ofNat 64 32) = s0.memory (w + BitVec.ofNat 64 32) := by
            obtain ⟨oW1, hoW1, hbW1, htyW1, hszW1⟩ := hext1 oW0 hoW0
            obtain ⟨p', hp', hord', hL', -⟩ := id hG1
            rw [hp1_eq] at hp'; cases hp'
            have hsz40 : 40 ≤ oW1.size := by
              have := (hL'.1 oW1 hoW1).2.2.2.1; rw [htyW1, htyW0] at this; exact le_trans (by decide) this
            have hsl4 : oW1.HasSlot 4 := by unfold Obj.HasSlot; omega
            have hcell4 : oW1.cell 4 = w + BitVec.ofNat 64 32 := by unfold Obj.cell; rw [hbW1, hbW0]
            obtain ⟨hc4to, -⟩ := cell_toNat hord' hL' hoW1 hsl4
            rw [hcell4] at hc4to
            have hlive := (hL'.1 oW1 hoW1).2.2.2.2
            have hreg : (guestC.ty oW1.ty).region = .heap := by rw [htyW1, htyW0]; decide
            rw [hreg] at hlive; simp only [Region.Live, Obj.lo] at hlive
            have hkp := hkeep2 Γ1 p0 (Frames.G_congr (s := st1) hF.hH rfl rfl rfl rfl hG1) hp1_eq hdwTPre _ rfl
              (w + BitVec.ofNat 64 32) (by unfold Obj.lo at hc4to; omega)
              ⟨oW1, hoW1, by unfold Obj.lo at *; omega, by unfold Obj.hi Obj.lo at *; omega, by rw [htyW1, htyW0]; decide⟩
            exact hkp.trans (congrFun hm1 _)
          have hT_st2 : rd st2.memory (w + BitVec.ofNat 64 32) = T := by unfold T rd; rw [hm_ws32]
          -- `TableRegion s0.memory T` cells are unchanged by `decode_witness_to_mpt`!
          have hm_tab : ∀ a : BitVec 64, TableRegion s0.memory T a → st2.memory a = s0.memory a := by
            intro a ha
            by_cases h8 : a.toNat % 8 = 0
            · obtain ⟨oT1, hoT1, hbT1, htyT1, -⟩ := hext1 oT0 hoT0
              obtain ⟨p', hp', hord', hL', -, -, -, hW1⟩ := id hG1
              rw [hp1_eq] at hp'; cases hp'
              have htw1 := (htabHooks_guestR (σ := σ)).get Γ1 st1 oT1 (by rw [htyT1, htyT0]; decide) (hW1 oT1 hoT1)
              have ha1 : TableRegion st1.memory oT1.base a := by rw [hm1, hbT1, hbT0]; exact ha
              obtain ⟨x, hx, -, hxt, x1, x2⟩ := tab_obj htw1 (by rw [htyT1, htyT0]; decide) ha1
              have hx8 := (hL'.1 x hx).1
              have hsz8 := (hL'.1 x hx).2.1
              have hsl : x.HasSlot ((a.toNat - x.base.toNat) / 8) := by
                unfold Obj.HasSlot Obj.lo Obj.hi at *; omega
              have hcel : x.cell ((a.toNat - x.base.toNat) / 8) = a := by
                apply BitVec.eq_of_toNat_eq
                obtain ⟨h1, -⟩ := cell_toNat hord' hL' hx hsl
                rw [h1]; unfold Obj.lo at *; omega
              have hprot : ProtCell guestC Γ1 a := ⟨x, hx, (a.toNat - x.base.toNat) / 8, hsl, tabTy_prot hxt _, hcel.symm⟩
              have hnotW : ¬ WCell guestC Γ1 a := by
                rintro ⟨y, hy, k, hk, hnp, hyc⟩
                obtain ⟨rfl, rfl⟩ := cell_inj hord' hL' hx hy hsl hk (hcel.trans hyc)
                exact hnp (tabTy_prot hxt _)
              have hnotArg : ¬ ArgCells Stor.storDwSig.params [.val (.word (rd s2.memory w)), .val (.word R)] a :=
                argCells_any (by intro pt h; simp [Stor.storDwSig] at h; rcases h with rfl | rfl <;> rfl)
              have hal_a : p0.Allocated a.toNat := alloc_of_in hord' hL' ⟨x, hx, x1, x2⟩
              have e2 := hmod2 a (by rintro (h | h | h | ⟨-, h⟩); exact hnotW h; exact hnotArg h; exact h hal_a; exact h)
              exact e2.trans (congrFun hm1 a)
            · have hndom : ¬ (callEntryStateHOLFinite s2 callee2).memaddrs a := fun hd =>
                h8 (hF.hal a (by rw [← he2.2.1]; exact hd))
              have e2 := memOut_preserved body2 (callEntryStateHOLFinite s2 callee2) hndom
              rw [hc2] at e2; dsimp only at e2
              exact e2.trans (congrFun hm1 a)
          -- Key bytes `[R, R + 32)` aligned cells are unchanged by `decode_witness_to_mpt`!
          have hm_key : ∀ j : Nat, j < (hdr s0.memory T 0).toNat →
              st2.memory (panByteAlignHOL (R + BitVec.ofNat 64 j)) = s0.memory (panByteAlignHOL (R + BitVec.ofNat 64 j)) := by
            intro j hj
            rw [hKL0] at hj
            have hR32 : R.toNat + 32 ≤ 2 ^ 64 := by
              obtain ⟨-, -, -, -, -, -, -, hW0⟩ := id hG0
              have htw0 := (htabHooks_guestR (σ := σ)).get Γ0 s0 oT0 (by rw [htyT0]; decide) (hW0 oT0 hoT0)
              obtain ⟨p', hp', hord', hL', -⟩ := id hG0; rw [hp0] at hp'; cases hp'
              exact (buf_out hord' hL' htw0 (by rw [htyT0]; decide) R.isLt hbuf0).1
            have hRj : (R + BitVec.ofNat 64 j).toNat = R.toNat + j := by
              rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
            have hal_tn : (panByteAlignHOL (R + BitVec.ofNat 64 j)).toNat = (R.toNat + j) / 8 * 8 := by
              rw [align_toNat, hRj]
            have hov : Overlap R.toNat 32 (panByteAlignHOL (R + BitVec.ofNat 64 j)) :=
              ⟨by rw [hal_tn]; omega, by rw [hal_tn]; omega, by rw [hal_tn]; omega⟩
            obtain ⟨oR0, hoR0, hloR, hhiR, hregR, htyR⟩ := hRheap _ hov
            obtain ⟨oR1, hoR1, hbR1, htyR1, hszR1⟩ := hext1 oR0 hoR0
            obtain ⟨p', hp', hord', hL', -⟩ := id hG1; rw [hp1_eq] at hp'; cases hp'
            have hlive := (hL'.1 oR1 hoR1).2.2.2.2
            rw [htyR1, hregR] at hlive; simp only [Region.Live, Obj.lo] at hlive
            have hkp := hkeep2 Γ1 p0 (Frames.G_congr (s := st1) hF.hH rfl rfl rfl rfl hG1) hp1_eq hdwTPre _ rfl
              (panByteAlignHOL (R + BitVec.ofNat 64 j)) (by unfold Obj.lo Obj.hi at *; rw [hbR1] at hlive; omega)
              ⟨oR1, hoR1, by unfold Obj.lo at *; rw [hbR1]; exact hloR, by unfold Obj.hi Obj.lo at *; rw [hbR1]; omega,
                by rw [htyR1]; exact htyR⟩
            exact hkp.trans (congrFun hm1 _)
          -- Therefore `HtabMiss` holds in `st2` AND `CNT st2.memory T = CNT s0.memory T`!
          have hCnt2 : CNT st2.memory T = CNT s0.memory T := by
            unfold CNT hdr rd
            obtain ⟨-, -, -, -, -, -, -, hW0⟩ := id hG0
            have htw0 := (htabHooks_guestR (σ := σ)).get Γ0 s0 oT0 (by rw [htyT0]; decide) (hW0 oT0 hoT0)
            have hsep0 : Inv.Sep s0.memory T := by rw [← hbT0]; exact htw0.2.2.1.1
            have hl0 := lay_of_sep hsep0
            rw [hm_tab _ (Or.inl ⟨by rw [hA_toNat hl0.ht (by decide)]; omega,
              by rw [hA_toNat hl0.ht (by decide)]; omega⟩)]
          have hMiss2 : HtabMiss st2.memory st2.memaddrs st2.be T R := by
            have hd2 : st2.memaddrs = s0.memaddrs := by
              have hst2_ctx : InCtx st2 guestCtx := by have := inCtx_eval he2 body2; rw [hc2] at this; exact this
              exact hst2_ctx.2.1.trans hs0.2.1.symm
            have hb2 : st2.be = s0.be := by
              have h2 := Spec.Inv.be_preserved (callEntryStateHOLFinite s2 callee2) body2
              rw [hc2] at h2; exact h2.trans hbe1
            rw [hd2, hb2]
            obtain ⟨-, -, -, -, -, -, -, hW0⟩ := id hG0
            have htw0 := (htabHooks_guestR (σ := σ)).get Γ0 s0 oT0 (by rw [htyT0]; decide) (hW0 oT0 hoT0)
            have hwf0 : TableWF s0 T := by rw [← hbT0]; exact htw0.2.2.1
            obtain ⟨hsep0, L0, hsh0, hex0⟩ := hwf0
            have hkw0 : R.toNat + (hdr s0.memory T 0).toNat ≤ 2 ^ 64 := by
              obtain ⟨p', hp', hord', hL', -⟩ := id hG0; rw [hp0] at hp'; cases hp'
              rw [hKL0]; exact (buf_out hord' hL' htw0 (by rw [htyT0]; decide) R.isLt hbuf0).1
            exact htabMiss_congr_tab hsep0 hsh0 hex0 hkw0 hm_tab hm_key hMiss0
          -- Step 4: `htab_set(t, root, node + 1); return node`
          set s3 := setVarHOLFinite (nm "node") (.val (.word ND)) { st2 with locals := s2.locals }
          have hnd3 : s3.locals.lookup (nm "node") = some (.val (.word ND)) := lk_set_self _ _ _
          have hT3 : s3.locals.lookup (nm "t") = some (.val (.word T)) := by rw [lk_set_ne _ _ (by decide)]; exact hT2
          have hR3 : s3.locals.lookup (nm "root") = some (.val (.word R)) := by rw [lk_set_ne _ _ (by decide)]; exact hR2
          intro hg3
          revert hg3
          rw [evaluateHOLFiniteState_eq_evaluate_def s3 (.seq (callD (nm "htab_set") _) (.return (lv (nm "node"))))]
          dsimp only
          have hs3_ctx : InCtx s3 guestCtx := by
            have := inCtx_eval he2 body2; rw [hc2] at this; exact this
          cases hc3 : evaluateHOLFiniteState s3 (callD (nm "htab_set") [lv (nm "t"), lv (nm "root"), .op .add [lv (nm "node"), cw 1]]) with
          | mk r3 st3 =>
            dsimp only
            cases r3 with
            | none =>
              intro hg4
              -- Unpack `callD (nm "htab_set") ...`!
              have hc3' := hc3
              unfold callD at hc3'
              rw [evaluateHOLFiniteState_eq_evaluate_def] at hc3'; dsimp only at hc3'
              have hevs3 : evs s3 [lv (nm "t"), lv (nm "root"), .op .add [lv (nm "node"), cw 1]] =
                  some [.val (.word T), .val (.word R), .val (.word (ND + BitVec.ofNat 64 1))] :=
                evs_cons (ev_lw hT3) (evs_cons (ev_lw hR3) (evs_cons (ev_add2 (ev_lw hnd3) (ev_cw s3 1)) evs_nil))
              open Classical in
              rw [show evalListHOLFinite s3 [lv (nm "t"), lv (nm "root"), .op .add [lv (nm "node"), cw 1]] =
                  some [.val (.word T), .val (.word R), .val (.word (ND + BitVec.ofNat 64 1))] from hevs3] at hc3'
              dsimp only at hc3'
              split at hc3'; · cases hc3'
              rename_i body3 callee3 rs3 hlk3
              have hlk3X : lookupCodeHOLFinite guestCtx.code.lookup (nm "htab_set")
                  [.val (.word T), .val (.word R), .val (.word (ND + BitVec.ofNat 64 1))] = some (body3, callee3, rs3) := by
                rw [← hs3_ctx.1]; exact hlk3
              split at hc3'; · cases hc3'
              cases hcs : evaluateHOLFiniteState (callEntryStateHOLFinite s3 callee3) body3 with
              | mk rs_res st_s =>
                rw [hcs] at hc3'
                cases rs_res with
                | none => cases hc3'
                | some rv3 =>
                  cases rv3 with
                  | returned vset =>
                    dsimp only at hc3'
                    split at hc3'
                    swap; · cases hc3'
                    simp only [Prod.mk.injEq, true_and] at hc3'
                    have hst3_eq : st3 = { st_s with locals := s3.locals } := hc3'.symm
                    have hclk_set : s3.clock ≤ st_s.clock + 1 + Wit.bHtabSet := by
                      have h1 := hCostSet _ body3 callee3 rs3 hlk3X (callEntryStateHOLFinite s3 callee3) hs3_ctx
                        ⟨rfl, trivial⟩ (by rw [hcs]; simp [Good])
                      rw [hcs] at h1; dsimp only [callEntryStateHOLFinite] at h1; omega
                    have ⟨⟨hmiss_post, hsetk⟩, hsum3⟩ := hSpecSet _ body3 callee3 rs3 hlk3X
                      (callEntryStateHOLFinite s3 callee3) hs3_ctx rfl (.returned vset) (congrArg Prod.fst hcs)
                    rw [hcs] at hmiss_post hsetk hsum3; dsimp only at hmiss_post hsetk hsum3
                    -- Gather `TableWF`, `H0`, `buf_out`, `reg_out_free` at `st2`!
                    obtain ⟨oT2, hoT2, hbT2, htyT2, -⟩ := hext2 _ (hext1 oT0 hoT0 |>.choose_spec.1)
                    obtain ⟨oW2, hoW2, hbW2, htyW2, -⟩ := hext2 _ (hext1 oW0 hoW0 |>.choose_spec.1)
                    have hbT2' : oT2.base = T := hbT2.trans ((hext1 oT0 hoT0).choose_spec.2.1.trans hbT0)
                    have htyT2' : oT2.ty = tHTh32 := htyT2.trans ((hext1 oT0 hoT0).choose_spec.2.2.1.trans htyT0)
                    have hbW2' : oW2.base = w := hbW2.trans ((hext1 oW0 hoW0).choose_spec.2.1.trans hbW0)
                    have htyW2' : oW2.ty = tWSR := htyW2.trans ((hext1 oW0 hoW0).choose_spec.2.2.1.trans htyW0)
                    obtain ⟨p2', hp2', hord2', hL2, -, -, -, hW2⟩ := id hG2
                    rw [hp2] at hp2'; cases hp2'
                    have htw2 := (htabHooks_guestR (σ := σ)).get Γ2 st2 oT2 (by rw [htyT2']; decide) (hW2 oT2 hoT2)
                    obtain ⟨H0, F0, S0, hH0, hF0, hS0, hp2e⟩ := AllocImpl.ptrsOf_some hp2
                    have hph2 : p2.hp = H0.toNat := by rw [hp2e]
                    have hKL2 : (hdr st2.memory T 0).toNat = 32 := by
                      have hkl := htw2.2.2.2.2.2; unfold KLOK at hkl
                      rw [← hbT2', hkl, htyT2']; decide
                    obtain ⟨hkw2, hkout2⟩ := buf_out hord2' hL2 htw2 (by rw [htyT2']; decide) R.isLt hbuf2
                    have hrout2 := reg_out_free hord2' hL2 htw2 (by rw [htyT2']; decide)
                    have ⟨hcnt_inc, hgl_keep⟩ := hmiss_post T R (ND + BitVec.ofNat 64 1) H0 rfl
                      (by rw [← hbT2']; exact htw2.2.2.1) hMiss2 (AllocImpl.lookup_of_gword hH0)
                      (by rw [← hph2]; exact hord2'.2.1) (by rw [← hph2]; exact hord2'.2.2.2.2.2.1)
                      (fun a ha => by rw [← hph2]; exact hrout2 a (by rw [hbT2']; exact ha))
                      (by change R.toNat + (hdr st2.memory T 0).toNat ≤ 2 ^ 64; rw [hKL2]; exact hkw2)
                      (fun a h1 h2 => by
                        change a.toNat < R.toNat + (hdr st2.memory T 0).toNat at h2; rw [hKL2] at h2
                        show ¬ TableRegion st2.memory T a ∧ ¬ (H0.toNat ≤ a.toNat ∧ a.toNat < Inv.heapEnd)
                        rw [← hbT2', ← hph2]; exact hkout2 a h1 h2) vset rfl
                    have hsetk_post := hsetk T R (ND + BitVec.ofNat 64 1) H0 rfl
                      (by rw [← hbT2']; exact htw2.2.2.1) (AllocImpl.lookup_of_gword hH0)
                      (by rw [← hph2]; exact hord2'.2.1) (by rw [← hph2]; exact hord2'.2.2.2.2.2.1)
                      (fun a ha => by rw [← hph2]; exact hrout2 a (by rw [hbT2']; exact ha))
                      (by change R.toNat + (hdr st2.memory T 0).toNat ≤ 2 ^ 64; rw [hKL2]; exact hkw2)
                      (fun a h1 h2 => by
                        change a.toNat < R.toNat + (hdr st2.memory T 0).toNat at h2; rw [hKL2] at h2
                        show ¬ TableRegion st2.memory T a ∧ ¬ (H0.toNat ≤ a.toNat ∧ a.toNat < Inv.heapEnd)
                        rw [← hbT2', ← hph2]; exact hkout2 a h1 h2) vset rfl
                    obtain ⟨-, -, -, H1, -, -, hH1e, -, hmod_s, -, -⟩ := hsetk_post.1
                    -- `w + 32` is in `oW2` (`tWSR`), NOT in `TableRegion` and NOT in free heap → unchanged!
                    have hm_ws32_s : st_s.memory (w + BitVec.ofNat 64 32) = st2.memory (w + BitVec.ofNat 64 32) := by
                      have hsz40 : 40 ≤ oW2.size := by
                        have := (hL2.1 oW2 hoW2).2.2.2.1; rw [htyW2'] at this; exact le_trans (by decide) this
                      have hsl4 : oW2.HasSlot 4 := by unfold Obj.HasSlot; omega
                      have hcell4 : oW2.cell 4 = w + BitVec.ofNat 64 32 := by unfold Obj.cell; rw [hbW2']
                      obtain ⟨hc4to, -⟩ := cell_toNat hord2' hL2 hoW2 hsl4
                      rw [hcell4] at hc4to
                      refine hmod_s (w + BitVec.ofNat 64 32) ?_
                      rintro (hr | ⟨hf1, hf2⟩)
                      · have htt := reg_tabTy htw2 (by rw [htyT2']; decide) (by rw [hbT2']; exact hr) hoW2
                          (by unfold Obj.lo at *; omega) (by unfold Obj.hi Obj.lo at *; omega)
                        rw [htyW2'] at htt
                        exact absurd (tabTy_prot htt 4) (by decide)
                      · exact alloc_not_free hord2' (by rw [hph2]; exact hf1)
                          (by unfold Inv.heapEnd MemSafe.heapEnd at *; omega)
                          (alloc_of_in hord2' hL2 (hcell4 ▸ cell_in hord2' hL2 hoW2 hsl4))
                    -- `G` holds at `st_s` via `htabSet_R`, so `CNT st_s.memory T ≤ cap32`!
                    have hA3 : ArgsOK guestC Γ2 p2 (⟨[.fits (.ptr tHTh32), .buf 32, .any], [], [], true⟩ : Sig).params
                        [.val (.word T), .val (.word R), .val (.word (ND + BitVec.ofNat 64 1))] := by
                      refine ⟨rfl, fun i pt v hpt hv => ?_⟩
                      rcases i with _ | _ | _ | i <;> simp at hpt hv <;> subst hpt <;> subst hv
                      · exact ⟨T, rfl, ⟨oT2, hoT2, hbT2', htyT2'⟩⟩
                      · exact ⟨R, rfl, hbuf2⟩
                      · trivial
                    obtain ⟨Γ3, p3a, p3b, hcore3, -⟩ := hsum3 (by simp [Good]) (by simp [Abortive]) Γ2
                      (Frames.G_congr (s := st2) hF.hH rfl rfl rfl rfl hG2) ⟨p2, hp2, hA3⟩
                      (fun c hc hne => by simp [Stor.storWstCaps] at hc; rcases hc with rfl | rfl <;> exact absurd rfl hne)
                    obtain ⟨-, -, -, hext3, -, hG3, -⟩ := hcore3
                    obtain ⟨oT3, hoT3, hbT3, htyT3, -⟩ := hext3 oT2 hoT2
                    have hcnt_le : CNT st_s.memory T ≤ wstCap := by
                      have hle := BuilderHeapCountFast.g_table_count_heap32 (htabHooks_guestR (σ := σ)) hG3 hoT3
                        (by rw [htyT3, htyT2']; decide) (by rw [htyT3, htyT2']; decide) (by rw [htyT3, htyT2']; decide)
                      unfold CNT hdr; rw [← hbT2', ← hbT3]; exact hle
                    -- Therefore `stCnt st_s = stCnt s0 + 1` and `stCnt st_s ≤ wstCap`, so `wstPot st_s + wstUnit = wstPot s0`!
                    have hws3 : gword st_s (nm "ws") = some w := by
                      unfold gword at hws2 ⊢; rw [hgl_keep (nm "ws") (by decide)]; exact hws2
                    have hCnt3 : stCnt st_s = stCnt s0 + 1 := by
                      rw [stCnt_of_ws hws3 hnn, show rd st_s.memory (w + BitVec.ofNat 64 32) = T by
                        unfold rd; rw [hm_ws32_s]; exact hT_st2, hcnt_inc]
                      change CNT st2.memory T + 1 = stCnt s0 + 1
                      rw [hCnt2, hCnt0]
                    have hPot_step : wstPot st_s + wstUnit = wstPot s0 :=
                      wstPot_step hCnt3 (by rw [stCnt_of_ws hws3 hnn, show rd st_s.memory (w + BitVec.ofNat 64 32) = T by
                        unfold rd; rw [hm_ws32_s]; exact hT_st2]; exact hcnt_le)
                    -- Final `.return (lv (nm "node"))`: preserves clock and `wstPot`!
                    have hret_eval : evaluateHOLFiniteState st3 (.return (lv (nm "node"))) =
                        (some (.returned (.val (.word ND))), emptyLocalsHOLFinite st3) := by
                      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
                      rw [show evalHOLExact st3.toExact (lv (nm "node")) = some (.val (.word ND)) by
                        rw [hst3_eq]; exact ev_lw hnd3]
                      simp [shapeOfHOLExact, Pancake.PanLang.sizeOfShapeWithContextHOL]
                    rw [hret_eval]
                    have hpot_fin : wstPot { (emptyLocalsHOLFinite st3) with
                        locals := (emptyLocalsHOLFinite st3).locals.resVarEq (nm "node", s2.locals.lookup (nm "node")) } =
                        wstPot st_s := by unfold wstPot stCnt; rw [hst3_eq]; rfl
                    have hclk_fin : (emptyLocalsHOLFinite st3).clock = st_s.clock := by rw [hst3_eq]; rfl
                    refine ⟨fun _ => ?_, fun hA => absurd (Or.inr ⟨.val (.word ND), rfl⟩) hA⟩
                    rw [hpot_fin, hclk_fin]
                    have hpot1 : wstPot s2 = wstPot s0 := by
                      unfold wstPot
                      have hs20 : stCnt s2 = stCnt s0 := by
                        change stCnt st1 = stCnt s0
                        exact hCnt1.trans hCnt0.symm
                      rw [hs20]
                    have hclk3 : s3.clock = st2.clock := rfl
                    omega
                  | _ => cases hc3'
            | some rv3 =>
              -- `htab_set` threw an exception: bounded by `1 + bHtabSet`!
              intro hg3'
              have hclk_set : s3.clock ≤ st3.clock + (1 + Wit.bHtabSet) := by
                have h1 := Inv.costP_callD (P := fun _ => True) (Pre := fun _ _ => True)
                  (args := [lv (nm "t"), lv (nm "root"), .op .add [lv (nm "node"), cw 1]])
                  (Inv.calleeCostP_of_calleeCost InitECandidate.Solver.Walk.hs_cost3)
                  (fun _ _ _ _ _ _ => trivial) s3 hs3_ctx trivial (by show Good (evaluateHOLFiniteState s3 (callD (nm "htab_set") _)).1; rw [hc3]; exact hg3')
                change s3.clock ≤ (evaluateHOLFiniteState s3 (callD (nm "htab_set") _)).2.clock + (1 + Wit.bHtabSet) at h1
                rw [hc3] at h1; exact h1
              refine ⟨fun hN => ?_, fun _ => ?_⟩
              · -- `callD` returned `some rv3` where `rv3` is an exception / finalFfi (not `returned`!)
                rcases hN with h | ⟨v, h⟩
                · cases h
                · cases h; exact absurd rfl (callD_ne_ret hc3 v)
              · have hclk3 : s3.clock = st2.clock := rfl
                change s2.clock ≤ st3.clock + wstPot s2 + (1 + wstUnit + (1 + Wit.bHtabSet))
                omega
        · intro h; exact absurd h.2 (by simp)
      | exception eid ev =>
        intro hg2'
        have hclk_dw : (callEntryStateHOLFinite s2 callee2).clock ≤ st2.clock + wstUnit := by
          have := DecFast.dwtm_costP_fast _ body2 callee2 rs2 hlk2X (callEntryStateHOLFinite s2 callee2) he2
            ⟨rfl, hdwPre⟩ (by rw [hc2]; exact hg2')
          rw [hc2] at this; exact this
        refine ⟨fun hN => ?_, fun _ => by change s2.clock ≤ st2.clock + wstPot s2 + (1 + wstUnit + (1 + Wit.bHtabSet)); omega⟩
        rcases hN with h | ⟨_, h⟩ <;> cases h
      | finalFfi ev =>
        intro hg2'
        have hclk_dw : (callEntryStateHOLFinite s2 callee2).clock ≤ st2.clock + wstUnit := by
          have := DecFast.dwtm_costP_fast _ body2 callee2 rs2 hlk2X (callEntryStateHOLFinite s2 callee2) he2
            ⟨rfl, hdwPre⟩ (by rw [hc2]; exact hg2')
          rw [hc2] at this; exact this
        refine ⟨fun hN => ?_, fun _ => by change s2.clock ≤ st2.clock + wstPot s2 + (1 + wstUnit + (1 + Wit.bHtabSet)); omega⟩
        rcases hN with h | ⟨_, h⟩ <;> cases h
      | timeOut => intro h; exact absurd rfl h.1
      | error => intro h; exact absurd rfl h.2
      | «break» => intro h; exact absurd rfl h.2
      | «continue» => intro h; exact absurd rfl h.2

end InitECandidate.Solver.Wit.WstAmort

#print axioms InitECandidate.Solver.Wit.WstAmort.wst_amort

