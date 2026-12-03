import InitECandidate.Solver.Improvements.FourthConditionalCallCost
import InitECandidate.Solver.Spec.Inv.CostI
import InitECandidate.Solver.SourceCost.Frame
import InitECandidate.Solver.Walk.HFind

/-!
# Straight-line code under `fld ∈ {1, 2}`

`costC tU tC p`: a structural price of `p` (sequences, branches, binders, calls, stores, returns) where a call whose
first argument is the local `fld` may use the conditional table `tC` (callee costs under `PreF`: first argument a word
in `[1, 2]`), every other call the unconditional table `tU`. `costC_sound`: from a state with `fld ∈ {1, 2}` (`F12`), `p`
costs at most that price. No statement may assign or re-bind `fld`.
-/

set_option autoImplicit false

namespace InitECandidate.Solver.Fe
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def fldN : MlS := nm "fld"

def F12 (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ F : BitVec 64, s.locals.lookup fldN = some (.val (.word F)) ∧ 1 ≤ F.toNat ∧ F.toNat ≤ 2

def PreF (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ F : BitVec 64, vs[0]? = some (.val (.word F)) ∧ 1 ≤ F.toNat ∧ F.toNat ≤ 2

def isFldArg : List (ExpHOL 64) → Bool
  | .var .local x :: _ => decide (x = fldN)
  | _ => false

def price (tU tC : MlS → Option Nat) (f : MlS) (args : List (ExpHOL 64)) : Option Nat :=
  match isFldArg args with
  | true => (tC f).orElse fun _ => tU f
  | false => tU f

def costC (tU tC : MlS → Option Nat) : ProgHOL 64 → Option Nat
  | .skip => some 0
  | .store _ _ => some 0
  | .storeByte _ _ => some 0
  | .return _ => some 0
  | .assign .local x _ => if x = fldN then none else some 0
  | .seq a b =>
      match keepsB fldN a, costC tU tC a, costC tU tC b with
      | true, some x, some y => some (x + y)
      | _, _, _ => none
  | .ite _ a b =>
      match costC tU tC a, costC tU tC b with
      | some x, some y => some (max x y)
      | _, _ => none
  | .dec x _ _ b => if x = fldN then none else costC tU tC b
  | .decCall x _ f args k =>
      if x = fldN then none else
      match price tU tC f args, costC tU tC k with
      | some bf, some bk => some (1 + bf + bk)
      | _, _ => none
  | .call (some (none, none)) f args => (price tU tC f args).map fun bf => 1 + bf + 0
  | .call none f args => (price tU tC f args).map fun bf => 1 + bf + 0
  | _ => none

theorem f12_set {s : PanSemStateFiniteExact 64 σ} {x : MlS} (hx : x ≠ fldN) (v : ValueHOL 64) (h : F12 s) :
    F12 (setVarHOLFinite x v s) := by
  obtain ⟨F, hF, h1, h2⟩ := h
  exact ⟨F, by simp [setVarHOLFinite, FUPDATE, hx, HolFiniteMapExact.lookup_update]; exact hF, h1, h2⟩

theorem orElse_some' {α : Type} {a : Option α} {b : Unit → Option α} {r : α} (h : (a.orElse b) = some r) :
    a = some r ∨ b () = some r := by
  cases a with
  | none => exact Or.inr h
  | some x => exact Or.inl h

/-- A call through the tables. -/
theorem price_callee (tU tC : MlS → Option Nat) (htU : TblSound σ guestCtx tU)
    (htC : ∀ f B, tC f = some B → Inv.CalleeCostP σ guestCtx f PreF B)
    {f : MlS} {args : List (ExpHOL 64)} {B : Nat} (h : price tU tC f args = some B) :
    Inv.CalleeCostP σ guestCtx f (fun vs s => (isFldArg args = true → PreF vs s)) B := by
  unfold price at h
  split at h
  · rename_i hfa
    rcases orElse_some' h with h | h
    · intro vs body callee rs hl s hs hp hg
      exact htC f B h vs body callee rs hl s hs ⟨hp.1, hp.2 hfa⟩ hg
    · intro vs body callee rs hl
      exact Inv.CostP.pre (Inv.costP_of_cost (htU f B h vs body callee rs hl)) (fun _ _ _ => trivial)
  · intro vs body callee rs hl
    exact Inv.CostP.pre (Inv.costP_of_cost (htU f B h vs body callee rs hl)) (fun _ _ _ => trivial)

theorem fld_pre {s : PanSemStateFiniteExact 64 σ} {args : List (ExpHOL 64)} {vs : List (ValueHOL 64)}
    (h : F12 s) (hvs : evs s args = some vs) (hfa : isFldArg args = true) {callee : HolFiniteMapExact MlS (ValueHOL 64)} :
    PreF vs (callEntryStateHOLFinite s callee) := by
  unfold isFldArg at hfa
  split at hfa
  · rename_i x rest
    simp only [decide_eq_true_eq] at hfa
    subst hfa
    obtain ⟨F, hF, h1, h2⟩ := h
    obtain ⟨a, r, rfl, ha, -⟩ := evs_cons_inv hvs
    change s.locals.lookup fldN = some a at ha
    rw [hF] at ha
    cases ha
    exact ⟨F, rfl, h1, h2⟩
  · cases hfa

theorem costC_sound (tU tC : MlS → Option Nat) (htU : TblSound σ guestCtx tU)
    (htC : ∀ f B, tC f = some B → Inv.CalleeCostP σ guestCtx f PreF B) :
    ∀ (p : ProgHOL 64) (B : Nat), costC tU tC p = some B → Inv.CostP σ guestCtx F12 p B
  | .skip, B, h => by simp only [costC, Option.some.injEq] at h; subst h; exact Inv.costP_of_cost cost_skip
  | .store _ _, B, h => by simp only [costC, Option.some.injEq] at h; subst h; exact Inv.costP_of_cost (cost_store _ _)
  | .storeByte _ _, B, h => by
      simp only [costC, Option.some.injEq] at h; subst h; exact Inv.costP_of_cost (cost_storeByte _ _)
  | .return _, B, h => by simp only [costC, Option.some.injEq] at h; subst h; exact Inv.costP_of_cost (cost_return _)
  | .assign .local x e, B, h => by
      simp only [costC] at h
      split at h
      · cases h
      · simp only [Option.some.injEq] at h; subst h; exact Inv.costP_of_cost (cost_assign _ _ _)
  | .seq a b, B, h => by
      simp only [costC] at h
      split at h
      · rename_i x y hk ha hb
        simp only [Option.some.injEq] at h; subst h
        refine Inv.costP_seq (costC_sound tU tC htU htC a x ha) ?_ (costC_sound tU tC htU htC b y hb)
        intro s _ hs _ hn
        obtain ⟨F, hF, h1, h2⟩ := hs
        exact ⟨F, (keepsB_sound (σ := σ) fldN a hk s (Or.inl hn)).trans hF, h1, h2⟩
      · cases h
  | .ite _ a b, B, h => by
      simp only [costC] at h
      split at h
      · rename_i x y ha hb
        simp only [Option.some.injEq] at h; subst h
        exact Inv.costP_ite (Inv.CostP.pre (costC_sound tU tC htU htC a x ha) (fun _ _ h => h.1))
          (Inv.CostP.pre (costC_sound tU tC htU htC b y hb) (fun _ _ h => h.1))
      · cases h
  | .dec x sh e b, B, h => by
      simp only [costC] at h
      split at h
      · cases h
      · rename_i hx
        refine Inv.costP_dec fun s _ hs v _ _ => Inv.CostP.pre (costC_sound tU tC htU htC b B h) ?_
        rintro t _ rfl
        exact f12_set hx v hs
  | .decCall x sh f args k, B, h => by
      simp only [costC] at h
      split at h
      · cases h
      · rename_i hx
        split at h
        · rename_i bf bk hf hk
          simp only [Option.some.injEq] at h; subst h
          refine FourthConditionalCallCost.costP_decCall (price_callee tU tC htU htC hf)
            (fun s _ hs vs hvs callee hfa => fld_pre hs hvs hfa) (funSpec_true _) ?_
          intro s _ hs vs _ cl v st _ _ _
          refine Inv.CostP.pre (costC_sound tU tC htU htC k bk hk) ?_
          rintro t _ rfl
          obtain ⟨F, hF, h1, h2⟩ := hs
          exact f12_set hx v ⟨F, hF, h1, h2⟩
        · cases h
  | .call (some (none, none)) f args, B, h => by
      simp only [costC] at h
      obtain ⟨bf, hf, rfl⟩ := Option.map_eq_some_iff.mp h
      exact Inv.costP_callD (price_callee tU tC htU htC hf)
        (fun s _ hs vs hvs callee hfa => fld_pre hs hvs hfa)
  | .call none f args, B, h => by
      simp only [costC] at h
      obtain ⟨bf, hf, rfl⟩ := Option.map_eq_some_iff.mp h
      exact Inv.costP_call (Bh := 0) (price_callee tU tC htU htC hf)
        (fun s _ hs vs hvs callee hfa => fld_pre hs hvs hfa) (by intro _ _ _ _ h; cases h)
  | .tick, B, h | .break, B, h | .continue, B, h | .annot _ _, B, h | .primitive _ _ _, B, h
  | .store32 _ _, B, h | .extCall _ _ _ _ _, B, h | .raise _ _, B, h | .shMemLoad _ _ _ _, B, h
  | .shMemStore _ _ _, B, h | .while _ _, B, h | .assign .global _ _, B, h
  | .call (some (some _, _)) _ _, B, h | .call (some (none, some _)) _ _, B, h => by simp [costC] at h

end InitECandidate.Solver.Fe
