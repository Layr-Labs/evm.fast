import InitECandidate.Solver.Band6.WgsAmort

/-!
# Heap-pointer amortization on top of `WstAmort` (`HpAm/Core.lean`)

`AmortH` is `WstAmort.AmortCostP` with the potential `hPot = wstPot + hpU * (heapEnd - hp)`:
the `ws_storage_trie` miss budget plus `hpU` ticks for every byte of heap still unallocated.
A step that keeps `stCnt` monotone and does not lower the heap pointer lifts from `AmortCostP`
(`amh_of_amort`); a step that allocates at least `32` bytes pays up to `32 * hpU` ticks out of
the potential (`amh_of_amort_alloc`). The combinators are those of `WstAmort` with `hPot`.
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.HpAm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe hiding Mem rd InR ModifiesOnly
open InitECandidate.Solver.Wit.WstAmort

variable {σ : Type}

/-- Ticks charged per heap byte. -/
@[irreducible] def hpU : Nat := Band6.WgsAmort.bIskAmort / 32 + 1

/-- The heap pointer (`heapEnd` when the allocator globals are missing). -/
def hpOf (s : State σ) : Nat :=
  match ptrsOf s with
  | some p => p.hp
  | none => MemSafe.heapEnd

def hPot (s : State σ) : Nat := wstPot s + hpU * (MemSafe.heapEnd - hpOf s)

abbrev hPotMax : Nat := wstCap * wstUnit + hpU * MemSafe.heapEnd

abbrev hPotMaxBase : Nat := wstCap * wstUnit + hpU * (MemSafe.heapEnd - MemSafe.heapBase)

theorem hPot_le (s : State σ) : hPot s ≤ hPotMax := by
  unfold hPot hPotMax
  have := wstPot_le s
  have : hpU * (MemSafe.heapEnd - hpOf s) ≤ hpU * MemSafe.heapEnd := Nat.mul_le_mul_left _ (Nat.sub_le _ _)
  omega

theorem hPot_le_base {s : State σ} (hb : MemSafe.heapBase ≤ hpOf s) : hPot s ≤ hPotMaxBase := by
  unfold hPot hPotMaxBase
  have := wstPot_le s
  have : hpU * (MemSafe.heapEnd - hpOf s) ≤ hpU * (MemSafe.heapEnd - MemSafe.heapBase) :=
    Nat.mul_le_mul_left _ (by omega)
  omega

theorem hpOf_of {s : State σ} {p : MemSafe.Ptrs} (h : ptrsOf s = some p) : hpOf s = p.hp := by
  unfold hpOf; rw [h]

def AmortH (σ : Type) (X : Ctx 64) (P : State σ → Prop) (p : ProgHOL 64) (Bn Ba : Nat) : Prop :=
  ∀ s, InCtx s X → P s → Good (evaluateHOLFiniteState s p).1 →
    (IsNorm (evaluateHOLFiniteState s p).1 →
      s.clock + hPot (evaluateHOLFiniteState s p).2 ≤ (evaluateHOLFiniteState s p).2.clock + hPot s + Bn) ∧
    (¬ IsNorm (evaluateHOLFiniteState s p).1 →
      s.clock ≤ (evaluateHOLFiniteState s p).2.clock + hPot s + Ba)

def AmortCalleeH (σ : Type) (X : Ctx 64) (f : MlS)
    (Pre : List (ValueHOL 64) → State σ → Prop) (Bn Ba : Nat) : Prop :=
  ∀ vs body callee rs, lookupCodeHOLFinite X.code.lookup f vs = some (body, callee, rs) →
    AmortH σ X (fun s => s.locals = callee ∧ Pre vs s ∧ (evaluateHOLFiniteState s body).1 ≠ none) body Bn Ba

theorem AmortH.mono {X : Ctx 64} {P : State σ → Prop} {p : ProgHOL 64} {Bn Ba Bn' Ba' : Nat}
    (h : AmortH σ X P p Bn Ba) (hn : Bn ≤ Bn') (ha : Ba ≤ Ba') :
    AmortH σ X P p Bn' Ba' := fun s hs hP hg =>
  ⟨fun hN => by have := (h s hs hP hg).1 hN; omega,
   fun hA => by have := (h s hs hP hg).2 hA; omega⟩

theorem AmortH.pre {X : Ctx 64} {P P' : State σ → Prop} {p : ProgHOL 64} {Bn Ba : Nat}
    (h : AmortH σ X P p Bn Ba) (hP : ∀ s, InCtx s X → P' s → P s) :
    AmortH σ X P' p Bn Ba := fun s hs hp hg => h s hs (hP s hs hp) hg

theorem amh_to_costP {X : Ctx 64} {P : State σ → Prop} {p : ProgHOL 64} {Bn Ba : Nat}
    (h : AmortH σ X P p Bn Ba) :
    Inv.CostP σ X P p (hPotMax + max Bn Ba) := by
  intro s hs hP hg
  have hple := hPot_le s
  by_cases hN : IsNorm (evaluateHOLFiniteState s p).1
  · have := (h s hs hP hg).1 hN; omega
  · have := (h s hs hP hg).2 hN; omega

theorem amh_to_costP_base {X : Ctx 64} {P : State σ → Prop} {p : ProgHOL 64} {Bn Ba : Nat}
    (h : AmortH σ X P p Bn Ba)
    (hb : ∀ s, P s → MemSafe.heapBase ≤ hpOf s) :
    Inv.CostP σ X P p (hPotMaxBase + max Bn Ba) := by
  intro s hs hP hg
  have hple := hPot_le_base (hb s hP)
  by_cases hN : IsNorm (evaluateHOLFiniteState s p).1
  · have := (h s hs hP hg).1 hN; omega
  · have := (h s hs hP hg).2 hN; omega

/-- **Lift**: an `AmortCostP` step whose normal results keep the heap pointer from going down. -/
theorem amh_of_amort {X : Ctx 64} {P : State σ → Prop} {p : ProgHOL 64} {Bn Ba : Nat}
    (h : AmortCostP σ X P p Bn Ba)
    (hm : ∀ s, InCtx s X → P s → Good (evaluateHOLFiniteState s p).1 →
      IsNorm (evaluateHOLFiniteState s p).1 → hpOf s ≤ hpOf (evaluateHOLFiniteState s p).2) :
    AmortH σ X P p Bn Ba := by
  intro s hs hP hg
  have h1 := h s hs hP hg
  refine ⟨fun hN => ?_, fun hA => ?_⟩
  · have h2 := h1.1 hN
    have h3 := hm s hs hP hg hN
    have h4 : hpU * (MemSafe.heapEnd - hpOf (evaluateHOLFiniteState s p).2) ≤
        hpU * (MemSafe.heapEnd - hpOf s) := Nat.mul_le_mul_left _ (by omega)
    unfold hPot; omega
  · have h2 := h1.2 hA
    unfold hPot; omega

/-- **Allocation pays**: an `AmortCostP` step that raises the heap pointer by at least `32`
(staying within the heap) on every normal result pays its `Bn ≤ 32 * hpU` out of the potential. -/
theorem amh_of_amort_alloc {X : Ctx 64} {P : State σ → Prop} {p : ProgHOL 64} {Bn Ba : Nat}
    (h : AmortCostP σ X P p Bn Ba) (hB : Bn ≤ 32 * hpU)
    (hm : ∀ s, InCtx s X → P s → Good (evaluateHOLFiniteState s p).1 →
      IsNorm (evaluateHOLFiniteState s p).1 →
        hpOf s + 32 ≤ hpOf (evaluateHOLFiniteState s p).2 ∧
        hpOf (evaluateHOLFiniteState s p).2 ≤ MemSafe.heapEnd) :
    AmortH σ X P p 0 Ba := by
  intro s hs hP hg
  have h1 := h s hs hP hg
  refine ⟨fun hN => ?_, fun hA => ?_⟩
  · have h2 := h1.1 hN
    obtain ⟨h3, h3'⟩ := hm s hs hP hg hN
    have h4 : hpU * (MemSafe.heapEnd - hpOf (evaluateHOLFiniteState s p).2) + hpU * 32 ≤
        hpU * (MemSafe.heapEnd - hpOf s) := by
      rw [← Nat.mul_add]; exact Nat.mul_le_mul_left _ (by omega)
    unfold hPot; omega
  · have h2 := h1.2 hA
    unfold hPot; omega

theorem amhCallee_of_amort {X : Ctx 64} {f : MlS} {Pre : List (ValueHOL 64) → State σ → Prop}
    {Bn Ba : Nat} (h : AmortCalleeCostP σ X f Pre Bn Ba)
    (hm : FunSpec σ X f (fun vs s r t => Pre vs s → ∀ v, r = .returned v → hpOf s ≤ hpOf t)) :
    AmortCalleeH σ X f Pre Bn Ba := by
  intro vs body callee rs hl
  refine amh_of_amort (h vs body callee rs hl) fun s hs ⟨hloc, hpre, hne⟩ _ hN => ?_
  rcases hN with h0 | ⟨v, hv⟩
  · exact absurd h0 hne
  · exact hm vs body callee rs hl s hs hloc _ hv hpre v rfl

theorem amh_of_cost_pure {X : Ctx 64} {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (hc : Inv.CostP σ X P p B)
    (hm : ∀ s, InCtx s X → P s → Good (evaluateHOLFiniteState s p).1 →
      (evaluateHOLFiniteState s p).2.memory = s.memory ∧
      (evaluateHOLFiniteState s p).2.globals = s.globals) :
    AmortH σ X P p B B := by
  intro s hs hP hg
  have h1 := hc s hs hP hg
  obtain ⟨hm1, hg1⟩ := hm s hs hP hg
  have : hPot (evaluateHOLFiniteState s p).2 = hPot s := by
    unfold hPot wstPot stCnt hpOf ptrsOf gword; rw [hm1, hg1]
  refine ⟨fun _ => by omega, fun _ => by omega⟩

theorem amh_skip {X : Ctx 64} {P : State σ → Prop} : AmortH σ X P .skip 0 0 := by
  intro s _ _ _; simp only [evaluateHOLFiniteState_skip]
  exact ⟨fun _ => le_add_right (le_refl _), fun h => absurd (Or.inl rfl) h⟩

theorem amh_assign_local {X : Ctx 64} {P : State σ → Prop} {x : MlS} {e : ExpHOL 64} :
    AmortH σ X P (.assign .local x e) 0 0 := by
  refine amh_of_cost_pure (Inv.costP_of_cost (cost_assign .local x e)) fun s _ _ _ => ?_
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split <;> [exact ⟨rfl, rfl⟩; split <;> exact ⟨rfl, rfl⟩]

theorem amh_return {X : Ctx 64} {P : State σ → Prop} {e : ExpHOL 64} :
    AmortH σ X P (.return e) 0 0 := by
  refine amh_of_cost_pure (Inv.costP_of_cost (cost_return e)) fun s _ _ _ => ?_
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split <;> [exact ⟨rfl, rfl⟩; (split <;> exact ⟨rfl, rfl⟩)]

theorem amh_seq {X : Ctx 64} {P R : State σ → Prop} {a b : ProgHOL 64} {B1n B1a B2n B2a : Nat}
    (ha : AmortH σ X P a B1n B1a)
    (hR : Hoare σ X P a (fun r t => r = none → R t))
    (hb : AmortH σ X R b B2n B2a) :
    AmortH σ X P (.seq a b) (B1n + B2n) (max B1a (B1n + B2a)) := by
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
      · have h2 := hb1.1 hN; change s.clock + hPot (evaluateHOLFiniteState t1 b).2 ≤ (evaluateHOLFiniteState t1 b).2.clock + hPot s + (B1n + B2n); omega
      · have h2 := hb1.2 hA; change s.clock ≤ (evaluateHOLFiniteState t1 b).2.clock + hPot s + max B1a (B1n + B2a); omega
    | some rv =>
      intro hg1
      have hg1' : Good (evaluateHOLFiniteState s a).1 := by rw [h1]; exact hg1
      have ha' := ha s hs hP hg1'
      rw [h1] at ha'; dsimp only at ha'
      refine ⟨fun hN => ?_, fun hA => ?_⟩
      · have h2 := ha'.1 hN; change s.clock + hPot t1 ≤ t1.clock + hPot s + (B1n + B2n); omega
      · have h2 := ha'.2 hA; change s.clock ≤ t1.clock + hPot s + max B1a (B1n + B2a); omega

theorem amh_ite {X : Ctx 64} {P : State σ → Prop} {c : ExpHOL 64} {a b : ProgHOL 64} {B1n B1a B2n B2a : Nat}
    (ha : AmortH σ X (fun s => P s ∧ CondTrue s c) a B1n B1a)
    (hb : AmortH σ X (fun s => P s ∧ ev s c = some (.val (.word 0))) b B2n B2a) :
    AmortH σ X P (.ite c a b) (max B1n B2n) (max B1a B2a) := by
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

theorem amh_dec {X : Ctx 64} {P : State σ → Prop} {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64}
    {k : ProgHOL 64} {Bn Ba : Nat}
    (hk : ∀ s, InCtx s X → P s → ∀ v, ev s e = some v →
      shapeEqHOL sh (shapeOfHOLExact v) = true →
      AmortH σ X (fun u => u = setVarHOLFinite x v s) k Bn Ba) :
    AmortH σ X P (.dec x sh e k) Bn Ba := by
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
      have hpot : hPot (setVarHOLFinite x v s) = hPot s := rfl
      have hpot2 : hPot { (evaluateHOLFiniteState (setVarHOLFinite x v s) k).2 with
          locals := (evaluateHOLFiniteState (setVarHOLFinite x v s) k).2.locals.resVarEq (x, s.locals.lookup x) } =
          hPot (evaluateHOLFiniteState (setVarHOLFinite x v s) k).2 := rfl
      rw [hclk, hpot] at h1
      exact ⟨fun hN => by rw [hpot2]; exact h1.1 hN, fun hA => h1.2 hA⟩
    · intro hg; exact absurd rfl hg.2

theorem amh_decCall {X : Ctx 64} {P : State σ → Prop} {x : MlS} {sh : ShapeHOL} {f : MlS}
    {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {PreC : List (ValueHOL 64) → State σ → Prop}
    {R : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    {Bfn Bfa Bkn Bka : Nat}
    (hf : AmortCalleeH σ X f PreC Bfn Bfa)
    (hpre : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee, PreC vs (callEntryStateHOLFinite s callee))
    (hspec : FunSpec σ X f R)
    (hk : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs → ∀ callee v st,
      R vs (callEntryStateHOLFinite s callee) (.returned v) st →
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      AmortH σ X (fun u => u = setVarHOLFinite x v { st with locals := s.locals }) k Bkn Bka) :
    AmortH σ X P (.decCall x sh f args k) (1 + Bfn + Bkn) (max (1 + Bfa) (1 + Bfn + Bka)) := by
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
        have hce_pot : hPot (callEntryStateHOLFinite s callee) = hPot s := rfl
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
                have hu_pot : hPot (setVarHOLFinite x v { st with locals := s.locals }) = hPot st := rfl
                have hpot2 : hPot { (evaluateHOLFiniteState (setVarHOLFinite x v { st with locals := s.locals }) k).2 with
                    locals := (evaluateHOLFiniteState (setVarHOLFinite x v { st with locals := s.locals }) k).2.locals.resVarEq (x, s.locals.lookup x) } =
                    hPot (evaluateHOLFiniteState (setVarHOLFinite x v { st with locals := s.locals }) k).2 := rfl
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
              refine ⟨fun hN => ?_, fun _ => by change s.clock ≤ st.clock + hPot s + max (1 + Bfa) (1 + Bfn + Bka); omega⟩
              rcases hN with h | ⟨_, h⟩ <;> cases h
            | finalFfi ev =>
              intro hg
              have hf2 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)).2
                (by rw [hcall]; rintro (h | ⟨_, h⟩) <;> cases h)
              rw [hcall] at hf2; dsimp only at hf2
              refine ⟨fun hN => ?_, fun _ => by change s.clock ≤ st.clock + hPot s + max (1 + Bfa) (1 + Bfn + Bka); omega⟩
              rcases hN with h | ⟨_, h⟩ <;> cases h
            | timeOut => intro hg; exact absurd rfl hg.1
            | error => intro hg; exact absurd rfl hg.2
            | «break» => intro hg; exact absurd rfl hg.2
            | «continue» => intro hg; exact absurd rfl hg.2

theorem amh_callD {X : Ctx 64} {P : State σ → Prop} {f : MlS} {args : List (ExpHOL 64)}
    {PreC : List (ValueHOL 64) → State σ → Prop} {Bfn Bfa : Nat}
    (hf : AmortCalleeH σ X f PreC Bfn Bfa)
    (hpre : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee, PreC vs (callEntryStateHOLFinite s callee)) :
    AmortH σ X P (callD f args) (1 + Bfn) (1 + Bfa) := by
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
        have hce_pot : hPot (callEntryStateHOLFinite s callee) = hPot s := rfl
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
                have hpst : hPot { st with locals := s.locals } = hPot st := rfl
                refine ⟨fun _ => by change s.clock + hPot { st with locals := s.locals } ≤ st.clock + hPot s + (1 + Bfn); rw [hpst]; omega,
                        fun hA => absurd (Or.inl rfl) hA⟩
              · intro hg; exact absurd rfl hg.2
            | exception eid ev =>
              intro hg
              have hf2 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)).2
                (by rw [hcall]; rintro (h | ⟨_, h⟩) <;> cases h)
              rw [hcall] at hf2; dsimp only at hf2
              refine ⟨fun hN => ?_, fun _ => by change s.clock ≤ st.clock + hPot s + (1 + Bfa); omega⟩
              rcases hN with h | ⟨_, h⟩ <;> cases h
            | finalFfi ev =>
              intro hg
              have hf2 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)).2
                (by rw [hcall]; rintro (h | ⟨_, h⟩) <;> cases h)
              rw [hcall] at hf2; dsimp only at hf2
              refine ⟨fun hN => ?_, fun _ => by change s.clock ≤ st.clock + hPot s + (1 + Bfa); omega⟩
              rcases hN with h | ⟨_, h⟩ <;> cases h
            | timeOut => intro hg; exact absurd rfl hg.1
            | error => intro hg; exact absurd rfl hg.2
            | «break» => intro hg; exact absurd rfl hg.2
            | «continue» => intro hg; exact absurd rfl hg.2

/-- Clean `NoBrk` amortized `while` rule with `i < cap`, `cap ≤ C`: pays `C * (Bn + 1)` (+ `Ba` on abort). -/
theorem amh_while_local_cap {X : Ctx 64} {I : State σ → Prop} {i cap : MlS} {C : Nat}
    {body : ProgHOL 64} {Bn Ba : Nat}
    (hC : C < 2 ^ 63)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hbody : AmortH σ X (fun s => I s ∧ CondTrue s (.cmp .less (lv i) (lv cap))) body Bn Ba)
    (hinv : Hoare σ X (fun s => I s ∧ CondTrue s (.cmp .less (lv i) (lv cap))) body
      (fun r t => r = none ∨ r = some .continue → I t))
    (hnc : NoCont σ body) (hnb : InitECandidate.Solver.Copy.NoBrk (σ := σ) body)
    (hstep : Steps σ i (· + 1) body) (hkeep : Keeps σ cap body) :
    AmortH σ X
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
        s.clock + hPot (evaluateHOLFiniteState s (.while (.cmp .less (lv i) (lv cap)) body)).2 ≤
          (evaluateHOLFiniteState s (.while (.cmp .less (lv i) (lv cap)) body)).2.clock + hPot s + n * (Bn + 1)) ∧
      (¬ IsNorm (evaluateHOLFiniteState s (.while (.cmp .less (lv i) (lv cap)) body)).1 →
        s.clock ≤ (evaluateHOLFiniteState s (.while (.cmp .less (lv i) (lv cap)) body)).2.clock + hPot s + (n * (Bn + 1) + Ba)) := by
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
            have hdpot : hPot (decClockHOLFinite s) = hPot s := rfl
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
                  change s.clock + hPot (evaluateHOLFiniteState t1 (.while (.cmp .less (lv i) (lv cap)) body)).2 ≤
                    (evaluateHOLFiniteState t1 (.while (.cmp .less (lv i) (lv cap)) body)).2.clock + hPot s + (n + 1) * (Bn + 1)
                  omega
                · have h2 := hrec.2 hA
                  change s.clock ≤ (evaluateHOLFiniteState t1 (.while (.cmp .less (lv i) (lv cap)) body)).2.clock +
                    hPot s + ((n + 1) * (Bn + 1) + Ba)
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

end InitECandidate.Solver.HpAm
