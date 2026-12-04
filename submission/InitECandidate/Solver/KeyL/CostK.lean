import InitECandidate.Solver.Fe.CostC
import InitECandidate.Solver.Spec.CostInv
import InitECandidate.Solver.Spec.Inv.HtabCode

/-!
# Straight-line code with bounded-value facts

`costK tU tC L p`: a structural price of `p` (sequences, branches, binders, calls, stores, returns) under a list `L`
of *facts*: expressions `x` or `x - y` (locals) whose value is a word `≤ 4096`. A call one of whose arguments
(index `i`) is a fact may use the conditional table `tC f i` (a callee cost under `PreI i`: argument `i` a word
`≤ 4096`), every other call the unconditional table `tU`. Facts survive statements that keep their locals
(`keepsB`); `if x == y` adds `x` in its then-branch when `y` is a fact (and conversely). `costK_sound`: from a state
where every fact of `L` holds (`FL`), `p` costs at most that price.
-/

set_option autoImplicit false

namespace InitECandidate.Solver.KeyL
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

inductive Fact where
  | v (x : MlS)
  | d (x y : MlS)
  deriving DecidableEq

def Fact.e : Fact → ExpHOL 64
  | .v x => .var .local x
  | .d x y => .op .sub [.var .local x, .var .local y]

def Fact.vars : Fact → List MlS
  | .v x => [x]
  | .d x y => [x, y]

def matchF : ExpHOL 64 → Option Fact
  | .var .local x => some (.v x)
  | .op .sub [.var .local x, .var .local y] => some (.d x y)
  | _ => none

theorem matchF_eq {a : ExpHOL 64} {f : Fact} (h : matchF a = some f) : a = f.e := by
  unfold matchF at h
  split at h <;> first | (cases h; rfl) | cases h

/-- If the fact's expression evaluates, it is a word `≤ 4096`. -/
def FOK (s : PanSemStateFiniteExact 64 σ) (f : Fact) : Prop :=
  ∀ v, ev s f.e = some v → ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ 4096

def FL (s : PanSemStateFiniteExact 64 σ) (L : List Fact) : Prop := ∀ f ∈ L, FOK s f

def PreI (i : Nat) (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, vs[i]? = some (.val (.word N)) ∧ N.toNat ≤ 4096

theorem fact_congr {s t : PanSemStateFiniteExact 64 σ} {f : Fact}
    (hk : ∀ x ∈ f.vars, t.locals.lookup x = s.locals.lookup x) (h : FOK s f) : FOK t f := by
  intro v hv
  cases f with
  | v x =>
    apply h v
    change s.locals.lookup x = _
    rw [← hk x (by simp [Fact.vars])]
    exact hv
  | d x y =>
    obtain ⟨a, b, ha, hb, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_sub2_inv (s := t) hv
    apply h
    refine ev_sub2 ?_ ?_
    · change s.locals.lookup x = _
      rw [← hk x (by simp [Fact.vars])]
      exact ha
    · change s.locals.lookup y = _
      rw [← hk y (by simp [Fact.vars])]
      exact hb

/-- Facts kept by `a`. -/
def keepF (L : List Fact) (a : ProgHOL 64) : List Fact :=
  L.filter fun f => f.vars.all fun x => keepsB x a

/-- Facts not reading `x`. -/
def dropF (L : List Fact) (x : MlS) : List Fact :=
  L.filter fun f => !(f.vars.contains x)

/-- Facts in the then-branch of `if c`. -/
def addEq (L : List Fact) : ExpHOL 64 → List Fact
  | .cmp .equal (.var .local x) (.var .local y) =>
      if L.contains (.v y) then .v x :: L
      else if L.contains (.v x) then .v y :: L else L
  | _ => L

/-- An argument known to be a word `≤ 4096`: a fact, or a small literal. -/
def okArg (L : List Fact) : ExpHOL 64 → Bool
  | .const k => decide (k.toNat ≤ 4096)
  | a => match matchF a with
    | some g => L.contains g
    | none => false

/-- The first argument index that is a fact and has a conditional price. -/
def firstC (tC : MlS → Nat → Option Nat) (L : List Fact) (f : MlS) :
    Nat → List (ExpHOL 64) → Option (Nat × Nat)
  | _, [] => none
  | i, a :: rest =>
      if okArg L a then
        match tC f i with
        | some b => some (i, b)
        | none => firstC tC L f (i + 1) rest
      else firstC tC L f (i + 1) rest

def priceK (tU : MlS → Option Nat) (tC : MlS → Nat → Option Nat) (L : List Fact) (f : MlS)
    (args : List (ExpHOL 64)) : Option Nat :=
  match firstC tC L f 0 args with
  | some (_, b) => some b
  | none => tU f

def costK (tU : MlS → Option Nat) (tC : MlS → Nat → Option Nat) (L : List Fact) : ProgHOL 64 → Option Nat
  | .skip => some 0
  | .store _ _ => some 0
  | .storeByte _ _ => some 0
  | .return _ => some 0
  | .assign .local _ _ => some 0
  | .seq a b =>
      match costK tU tC L a, costK tU tC (keepF L a) b with
      | some x, some y => some (x + y)
      | _, _ => none
  | .ite c a b =>
      match costK tU tC (addEq L c) a, costK tU tC L b with
      | some x, some y => some (max x y)
      | _, _ => none
  | .dec x _ _ b => costK tU tC (dropF L x) b
  | .decCall x _ f args k =>
      match priceK tU tC L f args, costK tU tC (dropF L x) k with
      | some bf, some bk => some (1 + bf + bk)
      | _, _ => none
  | .call (some (_, none)) f args => (priceK tU tC L f args).map fun bf => 1 + bf + 0
  | .call none f args => (priceK tU tC L f args).map fun bf => 1 + bf + 0
  | _ => none

/-! ## Soundness -/

theorem fl_keep {s t : PanSemStateFiniteExact 64 σ} {L : List Fact} {a : ProgHOL 64}
    (h : FL s L) (hk : ∀ x, keepsB x a = true → t.locals.lookup x = s.locals.lookup x) :
    FL t (keepF L a) := by
  intro f hf
  simp only [keepF, List.mem_filter] at hf
  exact fact_congr (fun x hx => hk x (List.all_eq_true.mp hf.2 x hx)) (h f hf.1)

theorem fl_drop {s t : PanSemStateFiniteExact 64 σ} {L : List Fact} {x : MlS}
    (h : FL s L) (hk : ∀ y, y ≠ x → t.locals.lookup y = s.locals.lookup y) :
    FL t (dropF L x) := by
  intro f hf
  simp only [dropF, List.mem_filter, Bool.not_eq_true'] at hf
  refine fact_congr (fun y hy => hk y ?_) (h f hf.1)
  rintro rfl
  simp_all

theorem evs_getK {s : PanSemStateFiniteExact 64 σ} : ∀ {es : List (ExpHOL 64)} {vs : List (ValueHOL 64)},
    evs s es = some vs → ∀ (i : Nat) (e : ExpHOL 64), es[i]? = some e →
      ∃ v, vs[i]? = some v ∧ ev s e = some v
  | [], vs, _, i, e, he => by simp at he
  | a :: es, vs, h, i, e, he => by
      obtain ⟨v, vs', rfl, hv, h'⟩ := evs_cons_inv h
      cases i with
      | zero =>
          simp only [List.getElem?_cons_zero, Option.some.injEq] at he
          subst he
          exact ⟨v, rfl, hv⟩
      | succ i =>
          simp only [List.getElem?_cons_succ] at he ⊢
          exact evs_getK h' i e he

theorem addEq_sound {s : PanSemStateFiniteExact 64 σ} {L : List Fact} {c : ExpHOL 64}
    (h : FL s L) (hc : ∃ w, ev s c = some (.val (.word w)) ∧ w ≠ 0) : FL s (addEq L c) := by
  unfold addEq
  split
  · rename_i x y
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_true hw hw0
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, beq_iff_eq] at hab
    subst hab
    split
    · rename_i hy
      intro f hf
      simp only [List.mem_cons] at hf
      rcases hf with rfl | hf
      · intro v hv
        change ev s (.var .local x) = _ at hv
        rw [ha] at hv
        cases hv
        exact h _ (List.contains_iff_mem.mp hy) _ hb
      · exact h f hf
    · split
      · rename_i _ hx
        intro f hf
        simp only [List.mem_cons] at hf
        rcases hf with rfl | hf
        · intro v hv
          change ev s (.var .local y) = _ at hv
          rw [hb] at hv
          cases hv
          exact h _ (List.contains_iff_mem.mp hx) _ ha
        · exact h f hf
      · exact h
  · exact h

theorem okArg_sound {s : PanSemStateFiniteExact 64 σ} {L : List Fact} {a : ExpHOL 64} (hs : FL s L)
    (h : okArg L a = true) : ∀ v, ev s a = some v → ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ 4096 := by
  unfold okArg at h
  split at h
  · rename_i k
    intro v hv
    cases hv
    exact ⟨k, rfl, by simpa using h⟩
  · split at h
    · rename_i g hg
      rw [matchF_eq hg]
      exact hs g (List.contains_iff_mem.mp h)
    · cases h

theorem firstC_spec (tC : MlS → Nat → Option Nat) (L : List Fact) (f : MlS) :
    ∀ (i0 : Nat) (args : List (ExpHOL 64)) (i b : Nat), firstC tC L f i0 args = some (i, b) →
      i0 ≤ i ∧ tC f i = some b ∧ ∃ a, args[i - i0]? = some a ∧ okArg L a = true
  | _, [], i, b, h => by simp [firstC] at h
  | i0, a :: rest, i, b, h => by
      simp only [firstC] at h
      split at h
      · rename_i hok
        split at h
        · rename_i b' hb'
          simp only [Option.some.injEq, Prod.mk.injEq] at h
          obtain ⟨rfl, rfl⟩ := h
          exact ⟨le_refl _, hb', a, by simp, hok⟩
        · obtain ⟨h1, h2, a', h3, h4⟩ := firstC_spec tC L f (i0 + 1) rest i b h
          refine ⟨by omega, h2, a', ?_, h4⟩
          rw [show i - i0 = (i - (i0 + 1)) + 1 by omega]
          simpa using h3
      · obtain ⟨h1, h2, a', h3, h4⟩ := firstC_spec tC L f (i0 + 1) rest i b h
        refine ⟨by omega, h2, a', ?_, h4⟩
        rw [show i - i0 = (i - (i0 + 1)) + 1 by omega]
        simpa using h3

theorem price_calleeK (tU : MlS → Option Nat) (tC : MlS → Nat → Option Nat) (htU : TblSound σ guestCtx tU)
    (htC : ∀ f i B, tC f i = some B → Inv.CalleeCostP σ guestCtx f (PreI i) B)
    {L : List Fact} {f : MlS} {args : List (ExpHOL 64)} {B : Nat} (h : priceK tU tC L f args = some B) :
    ∃ Pre : List (ValueHOL 64) → PanSemStateFiniteExact 64 σ → Prop, Inv.CalleeCostP σ guestCtx f Pre B ∧
      ∀ s : PanSemStateFiniteExact 64 σ, FL s L → ∀ vs, evs s args = some vs → ∀ callee,
        Pre vs (callEntryStateHOLFinite s callee) := by
  unfold priceK at h
  split at h
  · rename_i i b hfc
    simp only [Option.some.injEq] at h
    subst h
    obtain ⟨-, hb, a, ha, hok⟩ := firstC_spec tC L f 0 args i b hfc
    refine ⟨PreI i, htC f i b hb, fun s hs vs hvs callee => ?_⟩
    simp only [Nat.sub_zero] at ha
    obtain ⟨v, hv, hev⟩ := evs_getK hvs i _ ha
    obtain ⟨w, rfl, hle⟩ := okArg_sound hs hok v hev
    exact ⟨w, hv, hle⟩
  · exact ⟨fun _ _ => True, fun vs body callee rs hl =>
      Inv.CostP.pre (Inv.costP_of_cost (htU f B h vs body callee rs hl)) (fun _ _ _ => trivial),
      fun _ _ _ _ _ => trivial⟩

theorem costK_sound (tU : MlS → Option Nat) (tC : MlS → Nat → Option Nat) (htU : TblSound σ guestCtx tU)
    (htC : ∀ f i B, tC f i = some B → Inv.CalleeCostP σ guestCtx f (PreI i) B) :
    ∀ (p : ProgHOL 64) (L : List Fact) (B : Nat), costK tU tC L p = some B →
      Inv.CostP σ guestCtx (fun s => FL s L) p B
  | .skip, L, B, h => by simp only [costK, Option.some.injEq] at h; subst h; exact Inv.costP_of_cost cost_skip
  | .store _ _, L, B, h => by simp only [costK, Option.some.injEq] at h; subst h; exact Inv.costP_of_cost (cost_store _ _)
  | .storeByte _ _, L, B, h => by
      simp only [costK, Option.some.injEq] at h; subst h; exact Inv.costP_of_cost (cost_storeByte _ _)
  | .return _, L, B, h => by simp only [costK, Option.some.injEq] at h; subst h; exact Inv.costP_of_cost (cost_return _)
  | .assign .local x e, L, B, h => by
      simp only [costK, Option.some.injEq] at h; subst h; exact Inv.costP_of_cost (cost_assign _ _ _)
  | .seq a b, L, B, h => by
      simp only [costK] at h
      split at h
      · rename_i x y ha hb
        simp only [Option.some.injEq] at h; subst h
        refine Inv.costP_seq (costK_sound tU tC htU htC a L x ha) ?_ (costK_sound tU tC htU htC b _ y hb)
        intro s _ hs _ hn
        exact fl_keep hs (fun z hz => keepsB_sound (σ := σ) z a hz s (Or.inl hn))
      · cases h
  | .ite c a b, L, B, h => by
      simp only [costK] at h
      split at h
      · rename_i x y ha hb
        simp only [Option.some.injEq] at h; subst h
        exact Inv.costP_ite (Inv.CostP.pre (costK_sound tU tC htU htC a _ x ha) (fun _ _ h => addEq_sound h.1 h.2))
          (Inv.CostP.pre (costK_sound tU tC htU htC b L y hb) (fun _ _ h => h.1))
      · cases h
  | .dec x sh e b, L, B, h => by
      simp only [costK] at h
      refine Inv.costP_dec fun s _ hs v _ _ => Inv.CostP.pre (costK_sound tU tC htU htC b _ B h) ?_
      rintro t _ rfl
      exact fl_drop hs (fun y hy => lk_set_ne s v (Ne.symm hy))
  | .decCall x sh f args k, L, B, h => by
      simp only [costK] at h
      split at h
      · rename_i bf bk hf hk
        simp only [Option.some.injEq] at h; subst h
        obtain ⟨Pre, hPre, hpre⟩ := price_calleeK tU tC htU htC hf
        refine FourthConditionalCallCost.costP_decCall hPre
          (fun s _ hs vs hvs callee => hpre s hs vs hvs callee) (funSpec_true _) ?_
        intro s _ hs vs _ cl v st _ _ _
        refine Inv.CostP.pre (costK_sound tU tC htU htC k _ bk hk) ?_
        rintro t _ rfl
        exact fl_drop hs (fun y hy => lk_set_ne _ v (Ne.symm hy))
      · cases h
  | .call (some (r, none)) f args, L, B, h => by
      simp only [costK] at h
      obtain ⟨bf, hf, rfl⟩ := Option.map_eq_some_iff.mp h
      obtain ⟨Pre, hPre, hpre⟩ := price_calleeK tU tC htU htC hf
      exact Inv.costP_call (Bh := 0) hPre (fun s _ hs vs hvs callee => hpre s hs vs hvs callee)
        (by intro _ _ _ _ h; cases h)
  | .call none f args, L, B, h => by
      simp only [costK] at h
      obtain ⟨bf, hf, rfl⟩ := Option.map_eq_some_iff.mp h
      obtain ⟨Pre, hPre, hpre⟩ := price_calleeK tU tC htU htC hf
      exact Inv.costP_call (Bh := 0) hPre (fun s _ hs vs hvs callee => hpre s hs vs hvs callee)
        (by intro _ _ _ _ h; cases h)
  | .tick, L, B, h | .break, L, B, h | .continue, L, B, h | .annot _ _, L, B, h | .primitive _ _ _, L, B, h
  | .store32 _ _, L, B, h | .extCall _ _ _ _ _, L, B, h | .raise _ _, L, B, h | .shMemLoad _ _ _ _, L, B, h
  | .shMemStore _ _ _, L, B, h | .while _ _, L, B, h | .assign .global _ _, L, B, h
  | .call (some (_, some _)) _ _, L, B, h => by simp [costK] at h

end InitECandidate.Solver.KeyL
