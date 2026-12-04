import InitECandidate.Solver.KeyF.Loop
import InitECandidate.Solver.Fe.Nf

/-!
# `costF`: straight-line code and counted loops over bounded facts

`costF tU tC L p = some (B, L')`: from a state where the facts `L` hold, `p` costs at most `B`, and when it completes
normally the facts `L'` hold (it never ends in `break` / `continue`). Calls use the unconditional table `tU` or, when an
argument is a fact or literal `≤ 4096`, the conditional table `tC` (`KeyL.PreI`). Loops `while i <+ n` (literal),
`while i <+ x`, `while x >=+ i` (facts `x`) with `i = i + 1`, and `while 0 <+ i` with `i = i - 1` (`i` a fact) are
bounded by the fact bounds (`KeyF.Loop`).
-/

set_option autoImplicit false

namespace InitECandidate.Solver.KeyF
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.KeyL (Fact Fact.e Fact.vars matchF matchF_eq evs_getK)

variable {σ : Type}

/-- Argument `i` is a word `≤ b`. -/
def PreB (i b : Nat) (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, vs[i]? = some (.val (.word N)) ∧ N.toNat ≤ b

def firstC (tC : MlS → Nat → Nat → Option Nat) (L : List BFact) (f : MlS) :
    Nat → List (ExpHOL 64) → Option (Nat × Nat)
  | _, [] => none
  | i, a :: rest =>
      match argB L a with
      | some b =>
        match tC f i b with
        | some p => some (i, p)
        | none => firstC tC L f (i + 1) rest
      | none => firstC tC L f (i + 1) rest

def priceF (tU : MlS → Option Nat) (tC : MlS → Nat → Nat → Option Nat) (L : List BFact) (f : MlS)
    (args : List (ExpHOL 64)) : Option Nat :=
  match firstC tC L f 0 args with
  | some (_, b) => some b
  | none => tU f

theorem firstC_spec (tC : MlS → Nat → Nat → Option Nat) (L : List BFact) (f : MlS) :
    ∀ (i0 : Nat) (args : List (ExpHOL 64)) (i p : Nat), firstC tC L f i0 args = some (i, p) →
      i0 ≤ i ∧ ∃ a b, tC f i b = some p ∧ args[i - i0]? = some a ∧ argB L a = some b
  | _, [], i, p, h => by simp [firstC] at h
  | i0, a :: rest, i, p, h => by
      simp only [firstC] at h
      split at h
      · rename_i b hb
        split at h
        · rename_i p' hp'
          simp only [Option.some.injEq, Prod.mk.injEq] at h
          obtain ⟨rfl, rfl⟩ := h
          exact ⟨le_refl _, a, b, hp', by simp, hb⟩
        · obtain ⟨h1, a', b', h2, h3, h4⟩ := firstC_spec tC L f (i0 + 1) rest i p h
          refine ⟨by omega, a', b', h2, ?_, h4⟩
          rw [show i - i0 = (i - (i0 + 1)) + 1 by omega]
          simpa using h3
      · obtain ⟨h1, a', b', h2, h3, h4⟩ := firstC_spec tC L f (i0 + 1) rest i p h
        refine ⟨by omega, a', b', h2, ?_, h4⟩
        rw [show i - i0 = (i - (i0 + 1)) + 1 by omega]
        simpa using h3

theorem price_calleeF (tU : MlS → Option Nat) (tC : MlS → Nat → Nat → Option Nat) (htU : TblSound σ guestCtx tU)
    (htC : ∀ f i b p, tC f i b = some p → Inv.CalleeCostP σ guestCtx f (PreB i b) p)
    {L : List BFact} {f : MlS} {args : List (ExpHOL 64)} {B : Nat} (h : priceF tU tC L f args = some B) :
    ∃ Pre : List (ValueHOL 64) → PanSemStateFiniteExact 64 σ → Prop, Inv.CalleeCostP σ guestCtx f Pre B ∧
      ∀ s : PanSemStateFiniteExact 64 σ, FL s L → ∀ vs, evs s args = some vs → ∀ callee,
        Pre vs (callEntryStateHOLFinite s callee) := by
  unfold priceF at h
  split at h
  · rename_i i p hfc
    simp only [Option.some.injEq] at h
    subst h
    obtain ⟨-, a, b, hp, ha, hb⟩ := firstC_spec tC L f 0 args i p hfc
    refine ⟨PreB i b, htC f i b p hp, fun s hs vs hvs callee => ?_⟩
    simp only [Nat.sub_zero] at ha
    obtain ⟨v, hv, hev⟩ := evs_getK hvs i _ ha
    obtain ⟨w, rfl, hw⟩ := argB_sound hs hb v hev
    exact ⟨w, hv, hw⟩
  · exact ⟨fun _ _ => True, fun vs body callee rs hl =>
      Inv.CostP.pre (Inv.costP_of_cost (htU f B h vs body callee rs hl)) (fun _ _ _ => trivial),
      fun _ _ _ _ _ => trivial⟩

inductive LK where
  | upC (i : MlS) (n : BitVec 64)
  | upLt (i x : MlS)
  | upLe (i x : MlS)
  | down (i : MlS)
  | upSub (i x : MlS)

def matchL : ExpHOL 64 → Option LK
  | .cmp .lower (.var .local i) (.const n) => some (.upC i n)
  | .cmp .lower (.var .local i) (.var .local x) => some (.upLt i x)
  | .cmp .lower (.var .local i) (.op .sub [.var .local x, .var .local i']) =>
      if i' = i then some (.upSub i x) else none
  | .cmp .notLower (.var .local x) (.var .local i) => some (.upLe i x)
  | .cmp .lower (.const z) (.var .local i) => if z = 0 then some (.down i) else none
  | _ => none

theorem matchL_eq {c : ExpHOL 64} {k : LK} (h : matchL c = some k) :
    match k with
    | .upC i n => c = .cmp .lower (.var .local i) (.const n)
    | .upLt i x => c = .cmp .lower (.var .local i) (.var .local x)
    | .upLe i x => c = .cmp .notLower (.var .local x) (.var .local i)
    | .down i => c = .cmp .lower (.const 0) (.var .local i)
    | .upSub i x => c = .cmp .lower (.var .local i) (.op .sub [.var .local x, .var .local i]) := by
  unfold matchL at h
  split at h <;> (try simp only [Option.some.injEq] at h) <;> (try subst h) <;> (try rfl)
  · split at h
    · rename_i hz; simp only [Option.some.injEq] at h; subst h; subst hz; rfl
    · cases h
  · split at h
    · rename_i hz; simp only [Option.some.injEq] at h; subst h; subst hz; rfl
    · cases h
  · cases h

def costF (tU : MlS → Option Nat) (tC : MlS → Nat → Nat → Option Nat) : List BFact → ProgHOL 64 → Option (Nat × List BFact)
  | L, .skip => some (0, L)
  | L, .store a e => some (0, keepF L (.store a e))
  | L, .storeByte a e => some (0, keepF L (.storeByte a e))
  | _, .return _ => some (0, [])
  | L, .assign .local x e => some (0, asgF L x e)
  | L, .seq a b =>
      match costF tU tC L a with
      | some (x, La) =>
        match costF tU tC La b with
        | some (y, Lb) => some (x + y, Lb)
        | none => none
      | none => none
  | L, .ite c a b =>
      match costF tU tC (addEq L c) a, costF tU tC L b with
      | some (x, La), some (y, Lb) =>
        some (max x y, if InitECandidate.Solver.Fe.nf a then Lb else if InitECandidate.Solver.Fe.nf b then La else mergeF La Lb)
      | _, _ => none
  | L, .dec x _ e b =>
      match costF tU tC (asgF L x e) b with
      | some (y, Lb) => some (y, dropF Lb x)
      | none => none
  | L, .decCall x _ f args k =>
      match priceF tU tC L f args, costF tU tC (dropF L x) k with
      | some bf, some (y, Lk) => some (1 + bf + y, dropF Lk x)
      | _, _ => none
  | L, .call (some (none, none)) f args => (priceF tU tC L f args).map fun bf => (1 + bf + 0, L)
  | L, .call (some (some (.local, r), none)) f args => (priceF tU tC L f args).map fun bf => (1 + bf + 0, dropF L r)
  | L, .call none f args => (priceF tU tC L f args).map fun bf => (1 + bf + 0, [])
  | L, .while c body =>
      match matchL c with
      | some (.upC i n) =>
        if decide (n.toNat ≤ 2 ^ 20) && stepsB i true body then
          match costF tU tC ((Fact.v i, n.toNat - 1) :: keepF L body) body with
          | some (Bb, _) => some ((n.toNat + 1) * (Bb + 1), keepF L body)
          | none => none
        else none
      | some (.upLt i x) =>
        match bndOf (keepF L body) (.v x) with
        | some bx =>
          if decide (bx ≤ 2 ^ 20) && stepsB i true body then
            match costF tU tC ((Fact.v i, bx - 1) :: keepF L body) body with
            | some (Bb, _) => some ((bx + 1) * (Bb + 1), keepF L body)
            | none => none
          else none
        | none => none
      | some (.upLe i x) =>
        match bndOf (keepF L body) (.v x) with
        | some bx =>
          if decide (bx ≤ 2 ^ 20) && stepsB i true body then
            match costF tU tC ((Fact.v i, bx) :: keepF L body) body with
            | some (Bb, _) => some ((bx + 1 + 1) * (Bb + 1), keepF L body)
            | none => none
          else none
        | none => none
      | some (.down i) =>
        match bndOf L (.v i) with
        | some bi =>
          if decide (bi ≤ 2 ^ 20) && stepsB i false body then
            match costF tU tC ((Fact.v i, bi) :: keepF L body) body with
            | some (Bb, _) => some ((bi + 1) * (Bb + 1), (Fact.v i, bi) :: keepF L body)
            | none => none
          else none
        | none => none
      | some (.upSub i x) =>
        match bndOf L (.d x i) with
        | some b =>
          if decide (b ≤ 2 ^ 20) && keepsB x body && stepsB i true body then
            match costF tU tC ((Fact.d x i, b) :: keepF L body) body with
            | some (Bb, _) => some ((b + 1) * (Bb + 1), (Fact.d x i, b) :: keepF L body)
            | none => none
          else none
        | none => none
      | none => none
  | _, _ => none

end InitECandidate.Solver.KeyF
