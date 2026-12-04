import InitECandidate.Solver.Improvements.FourthConditionalCallCost
import InitECandidate.Solver.Spec.Inv.CostI
import InitECandidate.Solver.SourceCost.Frame
import InitECandidate.Solver.Improvements.ModexpGuardedCost

/-!
# Facts about several locals carried through straight-line code

`Hold L s`: every `(x, F)` of `L` has `F (s.locals.lookup x)`. Statements that do not assign any listed local keep it;
`var n = e` / `var n = f(args)` may add a fact about the new local.
-/

set_option autoImplicit false

namespace InitECandidate.Solver.ModB
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

abbrev LF := List (MlS × (Option (ValueHOL 64) → Prop))

def Hold (L : LF) (s : PanSemStateFiniteExact 64 σ) : Prop := ∀ p ∈ L, p.2 (s.locals.lookup p.1)

def freshIn (L : LF) (n : MlS) : Bool := (L.map Prod.fst).all (fun x => decide (x ≠ n))

def keptBy (L : LF) (p : ProgHOL 64) : Bool := (L.map Prod.fst).all (fun x => keepsB x p)

theorem hold_set {L : LF} {n : MlS} (hf : freshIn L n = true) {s : PanSemStateFiniteExact 64 σ}
    (v : ValueHOL 64) (h : Hold L s) : Hold L (setVarHOLFinite n v s) := by
  intro p hp
  have hne : p.1 ≠ n := by
    unfold freshIn at hf
    have := List.all_eq_true.mp hf p.1 (List.mem_map.mpr ⟨p, hp, rfl⟩)
    simpa using this
  have := h p hp
  simpa [setVarHOLFinite, FUPDATE, Ne.symm hne, HolFiniteMapExact.lookup_update] using this

theorem hold_locals {L : LF} {s t : PanSemStateFiniteExact 64 σ} (h : t.locals = s.locals) (hs : Hold L s) :
    Hold L t := by
  intro p hp; rw [h]; exact hs p hp

theorem hold_keep {L : LF} {p : ProgHOL 64} (hk : keptBy L p = true) {s : PanSemStateFiniteExact 64 σ}
    (hn : (evaluateHOLFiniteState s p).1 = none) (h : Hold L s) : Hold L (evaluateHOLFiniteState s p).2 := by
  intro q hq
  have hkq : keepsB q.1 p = true := List.all_eq_true.mp hk q.1 (List.mem_map.mpr ⟨q, hq, rfl⟩)
  rw [keepsB_sound (σ := σ) q.1 p hkq s (Or.inl hn)]
  exact h q hq

theorem hold_cons {L : LF} {x : MlS} {F : Option (ValueHOL 64) → Prop} {s : PanSemStateFiniteExact 64 σ}
    (hx : F (s.locals.lookup x)) (h : Hold L s) : Hold ((x, F) :: L) s := by
  intro p hp
  rcases List.mem_cons.mp hp with rfl | hp
  · exact hx
  · exact h p hp

theorem seqK {L : LF} {p q : ProgHOL 64} {b k : Nat} (hp : Cost σ guestCtx p b) (hk : keptBy L p = true)
    (hq : Inv.CostP σ guestCtx (Hold L) q k) : Inv.CostP σ guestCtx (Hold L) (.seq p q) (b + k) :=
  Inv.costP_seq (Inv.costP_of_cost hp) (fun s _ h _ hn => hold_keep hk hn h) hq

theorem seqKP {L : LF} {p q : ProgHOL 64} {b k : Nat} (hp : Inv.CostP σ guestCtx (Hold L) p b)
    (hk : keptBy L p = true)
    (hq : Inv.CostP σ guestCtx (Hold L) q k) : Inv.CostP σ guestCtx (Hold L) (.seq p q) (b + k) :=
  Inv.costP_seq hp (fun s _ h _ hn => hold_keep hk hn h) hq

theorem decK {L : LF} {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {q : ProgHOL 64} {k : Nat}
    (hf : freshIn L n = true) (hq : Inv.CostP σ guestCtx (Hold L) q k) :
    Inv.CostP σ guestCtx (Hold L) (.dec n sh e q) k := by
  refine Inv.costP_dec fun s _ h v _ _ => Inv.CostP.pre hq ?_
  rintro t _ rfl
  exact hold_set hf v h

theorem decA {L : LF} {n : MlS} {F : Option (ValueHOL 64) → Prop} {sh : ShapeHOL} {e : ExpHOL 64}
    {q : ProgHOL 64} {k : Nat} (hf : freshIn L n = true)
    (he : ∀ s : PanSemStateFiniteExact 64 σ, Hold L s → ∀ v, ev s e = some v → F (some v))
    (hq : Inv.CostP σ guestCtx (Hold ((n, F) :: L)) q k) :
    Inv.CostP σ guestCtx (Hold L) (.dec n sh e q) k := by
  refine Inv.costP_dec fun s _ h v hv _ => Inv.CostP.pre hq ?_
  rintro t _ rfl
  exact hold_cons (by rw [lk_set_self]; exact he s h v hv) (hold_set hf v h)

theorem decCallK {L : LF} {n f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {q : ProgHOL 64} {b k : Nat}
    (hf : freshIn L n = true) (hc : CalleeCost σ guestCtx f b) (hq : Inv.CostP σ guestCtx (Hold L) q k) :
    Inv.CostP σ guestCtx (Hold L) (.decCall n sh f args q) (1 + b + k) := by
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hc)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s _ h vs _ cl v st _ _ _
  apply Inv.CostP.pre hq
  rintro t _ rfl
  exact hold_set hf v (hold_locals rfl h)

def isW (v : Option (ValueHOL 64)) : Prop := ∃ w : BitVec 64, v = some (.val (.word w))

theorem decCallW {L : LF} {n f : MlS} {args : List (ExpHOL 64)} {q : ProgHOL 64} {b k : Nat}
    (hf : freshIn L n = true) (hc : CalleeCost σ guestCtx f b)
    (hq : Inv.CostP σ guestCtx (Hold ((n, isW) :: L)) q k) :
    Inv.CostP σ guestCtx (Hold L) (.decCall n .one f args q) (1 + b + k) := by
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hc)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s _ h vs _ cl v st _ _ hsh
  obtain ⟨w, rfl⟩ := val_of_shapeEq_one' hsh
  apply Inv.CostP.pre hq
  rintro t _ rfl
  exact hold_cons ⟨w, lk_set_self _ _ _⟩ (hold_set hf _ (hold_locals rfl h))

theorem decCallA {L : LF} {n f : MlS} {F : Option (ValueHOL 64) → Prop} {sh : ShapeHOL}
    {args : List (ExpHOL 64)} {q : ProgHOL 64} {b k : Nat}
    {R : List (ValueHOL 64) → PanSemStateFiniteExact 64 σ → PanSemResultExact 64 →
      PanSemStateFiniteExact 64 σ → Prop}
    (hf : freshIn L n = true) (hc : CalleeCost σ guestCtx f b) (hR : FunSpec σ guestCtx f R)
    (hv : ∀ s : PanSemStateFiniteExact 64 σ, Hold L s → ∀ vs, evs s args = some vs → ∀ callee v (st : PanSemStateFiniteExact 64 σ),
      R vs (callEntryStateHOLFinite s callee) (.returned v) st → F (some v))
    (hq : Inv.CostP σ guestCtx (Hold ((n, F) :: L)) q k) :
    Inv.CostP σ guestCtx (Hold L) (.decCall n sh f args q) (1 + b + k) := by
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hc)
    (fun _ _ _ _ _ _ => trivial) hR ?_
  intro s _ h vs hvs cl v st hst _ _
  apply Inv.CostP.pre hq
  rintro t _ rfl
  exact hold_cons (by rw [lk_set_self]; exact hv s h vs hvs cl v st hst) (hold_set hf _ (hold_locals rfl h))

theorem lk_of_hold {L : LF} {x : MlS} {F : Option (ValueHOL 64) → Prop} (hm : (x, F) ∈ L)
    {s : PanSemStateFiniteExact 64 σ} (h : Hold L s) : F (s.locals.lookup x) := h _ hm

end InitECandidate.Solver.ModB
