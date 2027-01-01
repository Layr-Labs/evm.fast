import InitECandidate.Solver.HpAm.Core
import InitECandidate.Solver.Band5.Idx

/-!
# Cut #6 (Part 1) — Pure-Heap Amortized Cost (`Tight2/HpAmort.lean`)

Drops `wstPot` (`stCnt`) completely and uses a **pure-heap potential**:
  `hpU_pure := Band5.isB / 32 + 1`  (`≈ 1.958 × 10^15`)
  `hpPotPure s := hpU_pure * (MemSafe.heapEnd - HpAm.hpOf s)`
  `hpPotMaxPure := hpU_pure * (MemSafe.heapEnd - MemSafe.heapBase)`  (`≈ 4.93 × 10^23`)

Why this is a massive win:
1. Every step in the entire `execute_block` transaction loop (`ebS28`: `decode_transaction` +
   `process_transaction`) already satisfies `HpAm.hpOf s ≤ HpAm.hpOf t` via `EbRun` / `PtRun` /
   `KeepH` / `TlS` — no `stCnt` / `KeepStCnt` / `process_message_call` proofs are needed at all!
2. On a miss of `idx_start_storage`, `Band5.gpts_condCost` + `Band5.cost_suf` has cost
   `≤ Band5.isB ≤ 32 * hpU_pure`, and `Bal.is_miss_x` proves `hpOf s + 32 ≤ hpOf t ∧ hpOf t ≤ heapEnd`,
   so the entire miss path pays **0** amortized ticks!
3. Lifting `AmortHp` out of `Band6.ubLoop2` → `incorporate_tx_into_block` → `process_transaction` →
   `ebS28` pays `hpPotMaxPure ≈ 4.93 × 10^23` **ONCE per block** instead of `8,940 × 1.085 × 10^23 = 9.70 × 10^26`!
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 2000000

namespace InitECandidate.Solver.Tight2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe hiding Mem rd InR ModifiesOnly
open InitECandidate.Solver.Wit.WstAmort (IsNorm)
open InitECandidate.Solver.HpAm (hpOf hpOf_of)

variable {σ : Type}

/-- Pure-heap ticks charged per byte of bump-allocated heap (`390,050,123,988`; `hpPotMaxPure ≈ 9.816 × 10^19`). -/
@[irreducible] def hpU_pure : Nat := 165174751665

/-- Pure-heap potential: `hpU_pure` ticks for every byte of unallocated heap. -/
def hpPotPure (s : State σ) : Nat := hpU_pure * (MemSafe.heapEnd - hpOf s)

/-- Maximum pure-heap potential when `heapBase ≤ hpOf s` (`≈ 4.93 × 10^23`, paid ONCE per block!). -/
def hpPotMaxPure : Nat := hpU_pure * (MemSafe.heapEnd - MemSafe.heapBase)

theorem hpPotPure_le_tight {s : State σ} (hb : MemSafe.heapBase ≤ hpOf s) :
    hpPotPure s ≤ hpPotMaxPure :=
  Nat.mul_le_mul_left _ (by omega)

theorem hpPotPure_anti {s t : State σ} (h : hpOf s ≤ hpOf t) :
    hpPotPure t ≤ hpPotPure s :=
  Nat.mul_le_mul_left _ (by omega)

theorem hpPotPure_decClock (s : State σ) : hpPotPure (decClockHOLFinite s) = hpPotPure s := rfl

/-- Pure-heap amortized conditional cost. -/
def AmortHp (σ : Type) (X : Ctx 64) (P : State σ → Prop) (p : ProgHOL 64) (Bn Ba : Nat) : Prop :=
  ∀ s, InCtx s X → P s → Good (evaluateHOLFiniteState s p).1 →
    (IsNorm (evaluateHOLFiniteState s p).1 →
      s.clock + hpPotPure (evaluateHOLFiniteState s p).2 ≤ (evaluateHOLFiniteState s p).2.clock + hpPotPure s + Bn) ∧
    (¬ IsNorm (evaluateHOLFiniteState s p).1 →
      s.clock ≤ (evaluateHOLFiniteState s p).2.clock + hpPotPure s + Ba)

/-- Pure-heap amortized callee cost. -/
def AmortCalleeHp (σ : Type) (X : Ctx 64) (f : MlS)
    (Pre : List (ValueHOL 64) → State σ → Prop) (Bn Ba : Nat) : Prop :=
  ∀ vs body callee rs, lookupCodeHOLFinite X.code.lookup f vs = some (body, callee, rs) →
    AmortHp σ X (fun s => s.locals = callee ∧ Pre vs s ∧ (evaluateHOLFiniteState s body).1 ≠ none) body Bn Ba

theorem AmortHp.mono {X : Ctx 64} {P : State σ → Prop} {p : ProgHOL 64} {Bn Ba Bn' Ba' : Nat}
    (h : AmortHp σ X P p Bn Ba) (hn : Bn ≤ Bn') (ha : Ba ≤ Ba') :
    AmortHp σ X P p Bn' Ba' := fun s hs hP hg =>
  ⟨fun hN => by have := (h s hs hP hg).1 hN; omega,
   fun hA => by have := (h s hs hP hg).2 hA; omega⟩

theorem AmortHp.pre {X : Ctx 64} {P P' : State σ → Prop} {p : ProgHOL 64} {Bn Ba : Nat}
    (h : AmortHp σ X P p Bn Ba) (hP : ∀ s, InCtx s X → P' s → P s) :
    AmortHp σ X P' p Bn Ba := fun s hs hp hg => h s hs (hP s hs hp) hg

/-- Convert `AmortHp` to `Inv.CostP` ONCE at a state with `heapBase ≤ hpOf s`. -/
theorem amhp_to_costP_tight {X : Ctx 64} {P : State σ → Prop} {p : ProgHOL 64} {Bn Ba : Nat}
    (h : AmortHp σ X P p Bn Ba) (hb : ∀ s, P s → MemSafe.heapBase ≤ hpOf s) :
    Inv.CostP σ X P p (hpPotMaxPure + max Bn Ba) := by
  intro s hs hP hg
  have hple := hpPotPure_le_tight (hb s hP)
  by_cases hN : IsNorm (evaluateHOLFiniteState s p).1
  · have := (h s hs hP hg).1 hN; omega
  · have := (h s hs hP hg).2 hN; omega

/-- **Lift**: any `Inv.CostP` step that does not lower `hpOf` lifts to `AmortHp` with identical bound. -/
theorem amhp_of_cost {X : Ctx 64} {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (hc : Inv.CostP σ X P p B)
    (hm : ∀ s, InCtx s X → P s → Good (evaluateHOLFiniteState s p).1 →
      IsNorm (evaluateHOLFiniteState s p).1 → hpOf s ≤ hpOf (evaluateHOLFiniteState s p).2) :
    AmortHp σ X P p B B := by
  intro s hs hP hg
  have h1 := hc s hs hP hg
  refine ⟨fun hN => ?_, fun _ => by omega⟩
  have h2 := hpPotPure_anti (hm s hs hP hg hN)
  omega

/-- **Allocation pays**: an `Inv.CostP` step that raises `hpOf` by at least `32` bytes (staying in
`≤ heapEnd`) pays its cost `B ≤ 32 * hpU_pure` completely out of `hpPotPure`! -/
theorem amhp_of_cost_alloc {X : Ctx 64} {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (hc : Inv.CostP σ X P p B) (hB : B ≤ 32 * hpU_pure)
    (hm : ∀ s, InCtx s X → P s → Good (evaluateHOLFiniteState s p).1 →
      IsNorm (evaluateHOLFiniteState s p).1 →
        hpOf s + 32 ≤ hpOf (evaluateHOLFiniteState s p).2 ∧
        hpOf (evaluateHOLFiniteState s p).2 ≤ MemSafe.heapEnd) :
    AmortHp σ X P p 0 B := by
  intro s hs hP hg
  have h1 := hc s hs hP hg
  refine ⟨fun hN => ?_, fun _ => by omega⟩
  obtain ⟨h3, h3'⟩ := hm s hs hP hg hN
  have h4 : hpPotPure (evaluateHOLFiniteState s p).2 + hpU_pure * 32 ≤ hpPotPure s := by
    unfold hpPotPure
    rw [← Nat.mul_add]
    exact Nat.mul_le_mul_left _ (by omega)
  have hcomm : hpU_pure * 32 = 32 * hpU_pure := Nat.mul_comm _ _
  omega

theorem amhpCallee_of_cost {X : Ctx 64} {f : MlS} {Pre PreC : List (ValueHOL 64) → State σ → Prop}
    {B : Nat} (hc : Inv.CalleeCostP σ X f PreC B) (hsub : ∀ vs s, Pre vs s → PreC vs s)
    (hm : FunSpec σ X f (fun vs s r t => Pre vs s → ∀ v, r = .returned v → hpOf s ≤ hpOf t)) :
    AmortCalleeHp σ X f Pre B B := by
  intro vs body callee rs hl
  refine amhp_of_cost ((hc vs body callee rs hl).pre (fun _ _ ⟨hl, hp, _⟩ => ⟨hl, hsub _ _ hp⟩)) ?_
  intro s hs ⟨hloc, hpre, hne⟩ _ hN
  rcases hN with h0 | ⟨v, hv⟩
  · exact absurd h0 hne
  · exact hm vs body callee rs hl s hs hloc _ hv hpre v rfl

theorem amhp_of_cost_pure {X : Ctx 64} {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (hc : Inv.CostP σ X P p B)
    (hm : ∀ s, InCtx s X → P s → Good (evaluateHOLFiniteState s p).1 →
      (evaluateHOLFiniteState s p).2.globals = s.globals) :
    AmortHp σ X P p B B :=
  amhp_of_cost hc fun s hs hP hg _ => by
    unfold hpOf
    rw [Frames.ptrsOf_congr (hm s hs hP hg)]

theorem amhp_skip {X : Ctx 64} {P : State σ → Prop} : AmortHp σ X P .skip 0 0 := by
  intro s _ _ _; simp only [evaluateHOLFiniteState_skip]
  exact ⟨fun _ => le_add_right (le_refl _), fun h => absurd (Or.inl rfl) h⟩

theorem amhp_assign_local {X : Ctx 64} {P : State σ → Prop} {x : MlS} {e : ExpHOL 64} :
    AmortHp σ X P (.assign .local x e) 0 0 := by
  refine amhp_of_cost_pure (Inv.costP_of_cost (cost_assign .local x e)) fun s _ _ _ => ?_
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split <;> [rfl; split <;> rfl]

theorem amhp_return {X : Ctx 64} {P : State σ → Prop} {e : ExpHOL 64} :
    AmortHp σ X P (.return e) 0 0 := by
  refine amhp_of_cost_pure (Inv.costP_of_cost (cost_return e)) fun s _ _ _ => ?_
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split <;> [rfl; split <;> rfl]

theorem amhp_seq {X : Ctx 64} {P R : State σ → Prop} {a b : ProgHOL 64} {B1n B1a B2n B2a : Nat}
    (ha : AmortHp σ X P a B1n B1a)
    (hR : Hoare σ X P a (fun r t => r = none → R t))
    (hb : AmortHp σ X R b B2n B2a) :
    AmortHp σ X P (.seq a b) (B1n + B2n) (max B1a (B1n + B2a)) := by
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

theorem amhp_ite {X : Ctx 64} {P : State σ → Prop} {c : ExpHOL 64} {a b : ProgHOL 64}
    {B1n B1a B2n B2a : Nat}
    (ha : AmortHp σ X (fun s => P s ∧ CondTrue s c) a B1n B1a)
    (hb : AmortHp σ X (fun s => P s ∧ ev s c = some (.val (.word 0))) b B2n B2a) :
    AmortHp σ X P (.ite c a b) (max B1n B2n) (max B1a B2a) := by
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

theorem amhp_dec {X : Ctx 64} {P : State σ → Prop} {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64}
    {k : ProgHOL 64} {Bn Ba : Nat}
    (hk : ∀ s, InCtx s X → P s → ∀ v, ev s e = some v →
      shapeEqHOL sh (shapeOfHOLExact v) = true →
      AmortHp σ X (fun u => u = setVarHOLFinite x v s) k Bn Ba) :
    AmortHp σ X P (.dec x sh e k) Bn Ba := by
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

theorem amhp_decCall {X : Ctx 64} {P : State σ → Prop} {x : MlS} {sh : ShapeHOL} {f : MlS}
    {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {PreC : List (ValueHOL 64) → State σ → Prop}
    {R : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    {Bfn Bfa Bkn Bka : Nat}
    (hf : AmortCalleeHp σ X f PreC Bfn Bfa)
    (hpre : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee, PreC vs (callEntryStateHOLFinite s callee))
    (hspec : FunSpec σ X f R)
    (hk : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs → ∀ callee v st,
      R vs (callEntryStateHOLFinite s callee) (.returned v) st →
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      AmortHp σ X (fun u => u = setVarHOLFinite x v { st with locals := s.locals }) k Bkn Bka) :
    AmortHp σ X P (.decCall x sh f args k) (1 + Bfn + Bkn) (max (1 + Bfa) (1 + Bfn + Bka)) := by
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
                  (by rw [hcall]; exact Or.inr ⟨v, rfl⟩)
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
              have hf2 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)).2
                (by rw [hcall]; rintro (h | ⟨_, h⟩) <;> cases h)
              rw [hcall] at hf2; dsimp only at hf2
              refine ⟨fun hN => ?_, fun _ => by change s.clock ≤ st.clock + hpPotPure s + max (1 + Bfa) (1 + Bfn + Bka); omega⟩
              rcases hN with h | ⟨_, h⟩ <;> cases h
            | finalFfi ev =>
              intro hg
              have hf2 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)).2
                (by rw [hcall]; rintro (h | ⟨_, h⟩) <;> cases h)
              rw [hcall] at hf2; dsimp only at hf2
              refine ⟨fun hN => ?_, fun _ => by change s.clock ≤ st.clock + hpPotPure s + max (1 + Bfa) (1 + Bfn + Bka); omega⟩
              rcases hN with h | ⟨_, h⟩ <;> cases h
            | timeOut => intro hg; exact absurd rfl hg.1
            | error => intro hg; exact absurd rfl hg.2
            | «break» => intro hg; exact absurd rfl hg.2
            | «continue» => intro hg; exact absurd rfl hg.2

theorem amhp_callD {X : Ctx 64} {P : State σ → Prop} {f : MlS} {args : List (ExpHOL 64)}
    {PreC : List (ValueHOL 64) → State σ → Prop} {Bfn Bfa : Nat}
    (hf : AmortCalleeHp σ X f PreC Bfn Bfa)
    (hpre : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee, PreC vs (callEntryStateHOLFinite s callee)) :
    AmortHp σ X P (callD f args) (1 + Bfn) (1 + Bfa) := by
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
                  (by rw [hcall]; exact Or.inr ⟨v, rfl⟩)
                rw [hcall] at hf1; dsimp only at hf1
                have hpst : hpPotPure { st with locals := s.locals } = hpPotPure st := rfl
                refine ⟨fun _ => by change s.clock + hpPotPure { st with locals := s.locals } ≤ st.clock + hpPotPure s + (1 + Bfn); rw [hpst]; omega,
                        fun hA => absurd (Or.inl rfl) hA⟩
              · intro hg; exact absurd rfl hg.2
            | exception eid ev =>
              intro hg
              have hf2 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)).2
                (by rw [hcall]; rintro (h | ⟨_, h⟩) <;> cases h)
              rw [hcall] at hf2; dsimp only at hf2
              refine ⟨fun hN => ?_, fun _ => by change s.clock ≤ st.clock + hpPotPure s + (1 + Bfa); omega⟩
              rcases hN with h | ⟨_, h⟩ <;> cases h
            | finalFfi ev =>
              intro hg
              have hf2 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) he
                ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)).2
                (by rw [hcall]; rintro (h | ⟨_, h⟩) <;> cases h)
              rw [hcall] at hf2; dsimp only at hf2
              refine ⟨fun hN => ?_, fun _ => by change s.clock ≤ st.clock + hpPotPure s + (1 + Bfa); omega⟩
              rcases hN with h | ⟨_, h⟩ <;> cases h
            | timeOut => intro hg; exact absurd rfl hg.1
            | error => intro hg; exact absurd rfl hg.2
            | «break» => intro hg; exact absurd rfl hg.2
            | «continue» => intro hg; exact absurd rfl hg.2

theorem amhp_guard_return {X : Ctx 64} {P : State σ → Prop} {c e : ExpHOL 64} {k : ProgHOL 64}
    {Bn Ba : Nat} (hk : AmortHp σ X P k Bn Ba) :
    AmortHp σ X P (.seq (.ite c (.return e) .skip) k) Bn Ba := by
  have h0 : AmortHp σ X P (.ite c (.return e) .skip) 0 0 :=
    (amhp_ite amhp_return amhp_skip).mono (by decide) (by decide)
  have hR : Hoare σ X P (.ite c (.return e) .skip) (fun r t => r = none → P t) :=
    hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h) (hoare_skip fun _ _ h _ => h.1)
  exact (amhp_seq h0 hR hk).mono (by omega) (by omega)

/-- Clean `NoBrk` pure-heap amortized `while` rule with `i < cap`, `cap ≤ C`:
pays `C * (Bn + 1)` (+ `Ba` on abort). -/
theorem amhp_while_local_cap {X : Ctx 64} {I : State σ → Prop} {i cap : MlS} {C : Nat}
    {body : ProgHOL 64} {Bn Ba : Nat}
    (hC : C < 2 ^ 63)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hbody : AmortHp σ X (fun s => I s ∧ CondTrue s (.cmp .less (lv i) (lv cap))) body Bn Ba)
    (hinv : Hoare σ X (fun s => I s ∧ CondTrue s (.cmp .less (lv i) (lv cap))) body
      (fun r t => r = none ∨ r = some .continue → I t))
    (hnc : NoCont σ body) (hnb : InitECandidate.Solver.Copy.NoBrk (σ := σ) body)
    (hstep : Steps σ i (· + 1) body) (hkeep : Keeps σ cap body) :
    AmortHp σ X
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
        s.clock + hpPotPure (evaluateHOLFiniteState s (.while (.cmp .less (lv i) (lv cap)) body)).2 ≤
          (evaluateHOLFiniteState s (.while (.cmp .less (lv i) (lv cap)) body)).2.clock + hpPotPure s + n * (Bn + 1)) ∧
      (¬ IsNorm (evaluateHOLFiniteState s (.while (.cmp .less (lv i) (lv cap)) body)).1 →
        s.clock ≤ (evaluateHOLFiniteState s (.while (.cmp .less (lv i) (lv cap)) body)).2.clock + hpPotPure s + (n * (Bn + 1) + Ba)) := by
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
            have hdpot : hpPotPure (decClockHOLFinite s) = hpPotPure s := rfl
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
                have hVadd : (V + 1).toNat = V.toNat + 1 := by rw [BitVec.toNat_add]; simp; omega
                have hJt1 : J t1 := ⟨hIt1, ⟨V + 1, hV1, by omega⟩, ⟨K, hK1, hKC⟩⟩
                have hμ1 : CondTrue t1 (.cmp .less (lv i) (lv cap)) → μ t1 < n := by
                  intro hc1
                  obtain ⟨w1, hw1, h01⟩ := hc1
                  obtain ⟨a1, b1, ha1, hb1', hab1⟩ := cmp_true hw1 h01
                  rw [ev_lw hV1] at ha1; rw [ev_lw hK1] at hb1'; cases ha1; cases hb1'
                  have hlt1 : (V + 1).toNat < K.toNat := hSlt (V + 1) K (by omega) (by omega) hab1
                  have hμs := hμ hc
                  simp only [μ, hK, hV, hK1, hV1, hVadd] at hμs ⊢; omega
                have ht1 : InCtx t1 X := by have := inCtx_eval hs' body; rw [hb] at this; exact this
                have hrec := ih t1 ht1 hJt1 hμ1 hgw
                have hmul : (n + 1) * (Bn + 1) = n * (Bn + 1) + (Bn + 1) := by ring
                refine ⟨fun hN => ?_, fun hA => ?_⟩
                · have h2 := hrec.1 hN
                  change s.clock + hpPotPure (evaluateHOLFiniteState t1 (.while (.cmp .less (lv i) (lv cap)) body)).2 ≤
                    (evaluateHOLFiniteState t1 (.while (.cmp .less (lv i) (lv cap)) body)).2.clock + hpPotPure s + (n + 1) * (Bn + 1)
                  omega
                · have h2 := hrec.2 hA
                  change s.clock ≤ (evaluateHOLFiniteState t1 (.while (.cmp .less (lv i) (lv cap)) body)).2.clock +
                    hpPotPure s + ((n + 1) * (Bn + 1) + Ba)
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

/-- Pure-heap amortized exact-count `while` loop rule (mirrors `AcceptedExactWhileCost.costP_while_exact`
for `HeapRankedLoop.cw_heap_loop_walk` on `ebS28`, paying `hpPotMaxPure` ONCE for all 8,940 txs!). -/
theorem amhp_while_exact {X : Ctx 64} {I : State σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    {Bn Ba : Nat} (μ : State σ → Nat) (M : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hdec : ∀ s, μ (decClockHOLFinite s) = μ s)
    (hbody : AmortHp σ X (fun s => I s ∧ CondTrue s c) body Bn Ba)
    (hinv : Hoare σ X (fun s => I s ∧ CondTrue s c) body (fun r t => r = none ∨ r = some .continue → I t))
    (hnc : ∀ s, InCtx s X → I s → CondTrue s c → (evaluateHOLFiniteState s body).1 ≠ some .continue)
    (hnb : ∀ s, InCtx s X → I s → CondTrue s c → (evaluateHOLFiniteState s body).1 ≠ some .break)
    (hM : ∀ s, InCtx s X → I s → CondTrue s c → μ s ≤ M)
    (hpos : ∀ s, InCtx s X → I s → CondTrue s c → 0 < μ s)
    (hdrop : ∀ k, Hoare σ X (fun s => I s ∧ CondTrue s c ∧ μ s = k) body
      (fun r t => r = none ∨ r = some .continue → μ t < k)) :
    AmortHp σ X I (.while c body) (M * (Bn + 1)) (M * (Bn + 1) + Ba) := by
  have aux : ∀ n s, InCtx s X → I s → (CondTrue s c → μ s ≤ n) →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      (IsNorm (evaluateHOLFiniteState s (.while c body)).1 →
        s.clock + hpPotPure (evaluateHOLFiniteState s (.while c body)).2 ≤
          (evaluateHOLFiniteState s (.while c body)).2.clock + hpPotPure s + n * (Bn + 1)) ∧
      (¬ IsNorm (evaluateHOLFiniteState s (.while c body)).1 →
        s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock + hpPotPure s + (n * (Bn + 1) + Ba)) := by
    intro n
    induction n with
    | zero =>
      intro s hs hI hμ hg
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
      dsimp only
      split
      · rename_i w hw
        by_cases h0 : w = 0
        · subst h0; rw [if_neg (not_not.mpr rfl)]; intro _
          exact ⟨fun _ => by dsimp only; omega, fun hA => absurd (Or.inl rfl) hA⟩
        · exfalso
          have h1 := hpos s hs hI ⟨w, hw, h0⟩
          have h2 := hμ ⟨w, hw, h0⟩
          omega
      · intro hg; exact absurd rfl hg.2
    | succ n ih =>
      intro s hs hI hμ hg
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
      dsimp only
      split
      · rename_i w hw
        by_cases h0 : w = 0
        · subst h0; rw [if_neg (not_not.mpr rfl)]; intro _
          exact ⟨fun _ => by dsimp only; omega, fun hA => absurd (Or.inl rfl) hA⟩
        · rw [if_pos h0]
          split
          · intro hg; exact absurd rfl hg.1
          · rename_i hclk0
            have hc : CondTrue s c := ⟨w, hw, h0⟩
            have hs' : InCtx (decClockHOLFinite s) X := hs
            have hI' : I (decClockHOLFinite s) := hclk s hI
            have hc' : CondTrue (decClockHOLFinite s) c := Spec.condTrue_decClock.mpr hc
            have hck : (decClockHOLFinite s).clock + 1 = s.clock := by simp [decClockHOLFinite]; omega
            have hdpot : hpPotPure (decClockHOLFinite s) = hpPotPure s := rfl
            have hmul : (n + 1) * (Bn + 1) = n * (Bn + 1) + (Bn + 1) := by ring
            cases hb : evaluateHOLFiniteState (decClockHOLFinite s) body with
            | mk r1 t1 =>
              dsimp only
              cases r1 with
              | none =>
                intro hgw
                have hb1 := (hbody (decClockHOLFinite s) hs' ⟨hI', hc'⟩ (by rw [hb]; simp [Good])).1
                  (by rw [hb]; exact Or.inl rfl)
                rw [hb] at hb1; dsimp only at hb1
                have hIt1 : I t1 := by
                  have := hinv (decClockHOLFinite s) hs' ⟨hI', hc'⟩ (by rw [hb]; trivial)
                  rw [hb] at this; exact this (Or.inl rfl)
                have hμt1 : μ t1 < μ s := by
                  have := hdrop (μ s) (decClockHOLFinite s) hs' ⟨hI', hc', hdec s⟩ (by rw [hb]; trivial)
                  rw [hb] at this; exact this (Or.inl rfl)
                have hμs : μ s ≤ n + 1 := hμ hc
                have ht1 : InCtx t1 X := by have := inCtx_eval hs' body; rw [hb] at this; exact this
                have hrec := ih t1 ht1 hIt1 (fun _ => by omega) hgw
                refine ⟨fun hN => ?_, fun hA => ?_⟩
                · have h2 := hrec.1 hN
                  change s.clock + hpPotPure (evaluateHOLFiniteState t1 (.while c body)).2 ≤
                    (evaluateHOLFiniteState t1 (.while c body)).2.clock + hpPotPure s + (n + 1) * (Bn + 1)
                  omega
                · have h2 := hrec.2 hA
                  change s.clock ≤ (evaluateHOLFiniteState t1 (.while c body)).2.clock + hpPotPure s +
                    ((n + 1) * (Bn + 1) + Ba)
                  omega
              | some rv =>
                cases rv with
                | «continue» =>
                  exfalso; exact hnc (decClockHOLFinite s) hs' hI' hc' (by rw [hb])
                | «break» =>
                  exfalso; exact hnb (decClockHOLFinite s) hs' hI' hc' (by rw [hb])
                | returned v =>
                  intro _
                  have hb1 := (hbody (decClockHOLFinite s) hs' ⟨hI', hc'⟩ (by rw [hb]; simp [Good])).1
                    (by rw [hb]; exact Or.inr ⟨v, rfl⟩)
                  rw [hb] at hb1; dsimp only at hb1
                  exact ⟨fun _ => by dsimp only; omega, fun hA => absurd (Or.inr ⟨v, rfl⟩) hA⟩
                | exception eid ev =>
                  intro hg
                  have hb2 := (hbody (decClockHOLFinite s) hs' ⟨hI', hc'⟩ (by rw [hb]; exact hg)).2
                    (by rw [hb]; rintro (h | ⟨_, h⟩) <;> cases h)
                  rw [hb] at hb2; dsimp only at hb2
                  refine ⟨fun hN => ?_, fun _ => by dsimp only; omega⟩
                  rcases hN with h | ⟨_, h⟩ <;> cases h
                | finalFfi ev =>
                  intro hg
                  have hb2 := (hbody (decClockHOLFinite s) hs' ⟨hI', hc'⟩ (by rw [hb]; exact hg)).2
                    (by rw [hb]; rintro (h | ⟨_, h⟩) <;> cases h)
                  rw [hb] at hb2; dsimp only at hb2
                  refine ⟨fun hN => ?_, fun _ => by dsimp only; omega⟩
                  rcases hN with h | ⟨_, h⟩ <;> cases h
                | timeOut => intro hg; exact absurd rfl hg.1
                | error => intro hg; exact absurd rfl hg.2
      · intro hg; exact absurd rfl hg.2
  intro s hs hI hg
  exact aux M s hs hI (fun hc => hM s hs hI hc) hg

end InitECandidate.Solver.Tight2
