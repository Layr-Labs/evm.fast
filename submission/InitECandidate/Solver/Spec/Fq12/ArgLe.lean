import InitECandidate.Solver.Spec.Fq12.Inner

/-! `ArgLe i b`: argument `i` of a call is a word `≤ b`; a literal argument establishes it in every state. -/

namespace InitECandidate.Solver.Spec.Fq12
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

def ArgLe (i b : Nat) (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, vs[i]? = some (.val (.word N)) ∧ N.toNat ≤ b

theorem evs_getL {s : PanSemStateFiniteExact 64 σ} : ∀ {es : List (ExpHOL 64)} {vs : List (ValueHOL 64)},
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
          exact evs_getL h' i e he

theorem argLe_of {s t : PanSemStateFiniteExact 64 σ} {args : List (ExpHOL 64)} {vs : List (ValueHOL 64)}
    {i b : Nat} {k : BitVec 64} (hvs : evs s args = some vs) (hi : args[i]? = some (.const k))
    (hk : k.toNat ≤ b) : ArgLe i b vs t := by
  obtain ⟨v, hv, he⟩ := evs_getL hvs i _ hi
  have : ev s (.const k : ExpHOL 64) = some (.val (.word k)) := rfl
  rw [this] at he
  cases he
  exact ⟨k, hv, hk⟩

theorem argLe_mono {f : MlS} {i b b' B : Nat} (h : Inv.CalleeCostP σ X f (ArgLe i b') B) (hb : b ≤ b') :
    Inv.CalleeCostP σ X f (ArgLe i b) B := by
  intro vs body callee rs hl s hs ⟨hloc, N, hN, hle⟩ hg
  exact h vs body callee rs hl s hs ⟨hloc, N, hN, by omega⟩ hg

theorem cost_callL {info : Option (Option (VarKind × MlS) × Option (MlS × MlS × ProgHOL 64))}
    {f : MlS} {args : List (ExpHOL 64)} {i b Bf : Nat} {k : BitVec 64}
    (hf : Inv.CalleeCostP σ X f (ArgLe i b) Bf) (hi : args[i]? = some (.const k)) (hk : k.toNat ≤ b)
    (hh : ∀ r hid hv hp, info = some (r, some (hid, hv, hp)) → Cost σ X hp 0) :
    Cost σ X (.call info f args) (1 + Bf + 0) :=
  Inv.cost_of_costP_true (Inv.costP_call hf (fun _ _ _ _ hvs _ => argLe_of hvs hi hk) hh)

end InitECandidate.Solver.Spec.Fq12
