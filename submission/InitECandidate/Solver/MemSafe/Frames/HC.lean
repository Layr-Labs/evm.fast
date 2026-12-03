import InitECandidate.Solver.MemSafe.Frames.FinCost
import InitECandidate.Solver.Band.Rules

/-!
# Paired memory-safety and cost judgments

`HC P p Q B` is `HoareG σ X P p Q ∧ Inv.CostP σ X P p B`. Its rules mirror the `hoareG_*` rules, so a
memory-safety proof becomes a cost proof by replacing each rule with its `hc_*` twin; at a call whose
callee is priced under `G`, the state predicate at the call gives the callee's conditional entry.
-/

set_option autoImplicit false
set_option maxRecDepth 100000

namespace InitECandidate.Solver.MemSafe.Frames
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

def HC (σ : Type) (X : Ctx 64) (P : State σ → Prop) (p : ProgHOL 64)
    (Q : Option (PanSemResultExact 64) → State σ → Prop) (B : Nat) : Prop :=
  HoareG σ X P p Q ∧ Inv.CostP σ X P p B

section rules
variable {P P' : State σ → Prop} {Q Q' R : Option (PanSemResultExact 64) → State σ → Prop}

theorem hc_mk {p : ProgHOL 64} {B : Nat} (h : HoareG σ X P p Q) (c : Inv.CostP σ X P p B) :
    HC σ X P p Q B := ⟨h, c⟩

theorem hc_cost {p : ProgHOL 64} {B : Nat} (h : HoareG σ X P p Q) (c : Cost σ X p B) :
    HC σ X P p Q B := ⟨h, Inv.costP_of_cost c⟩

theorem hc_conseq {p : ProgHOL 64} {B : Nat} (h : HC σ X P p Q B) (hP : ∀ s, InCtx s X → P' s → P s)
    (hQ : ∀ r t, InCtx t X → Good r → Q r t → Q' r t) : HC σ X P' p Q' B :=
  ⟨hoareG_conseq h.1 hP hQ, h.2.pre hP⟩

theorem hc_pre {p : ProgHOL 64} {B : Nat} (h : HC σ X P p Q B) (hP : ∀ s, InCtx s X → P' s → P s) :
    HC σ X P' p Q B :=
  ⟨hoareG_pre h.1 hP, h.2.pre hP⟩

theorem hc_mono {p : ProgHOL 64} {B B' : Nat} (h : HC σ X P p Q B) (hle : B ≤ B') : HC σ X P p Q B' :=
  ⟨h.1, h.2.mono hle⟩

theorem hc_pt {p : ProgHOL 64} {B : Nat} (h : ∀ u, P u → HC σ X (fun t => t = u) p Q B) :
    HC σ X P p Q B :=
  ⟨fun s hs hp hg => (h s hp).1 s hs rfl hg, fun s hs hp hg => (h s hp).2 s hs rfl hg⟩

theorem hc_skip (h : ∀ s, InCtx s X → P s → Q none s) : HC σ X P .skip Q 0 :=
  ⟨hoareG_skip h, fun s hs _ _ => by rw [evaluateHOLFiniteState_skip]; exact Nat.le_add_right _ _⟩

theorem hc_seq {a b : ProgHOL 64} {Ba Bb : Nat} (ha : HC σ X P a R Ba)
    (hab : ∀ r t, InCtx t X → r ≠ none → Good r → R r t → Q r t)
    (hb : HC σ X (R none) b Q Bb) : HC σ X P (.seq a b) Q (Ba + Bb) := by
  refine ⟨hoareG_seq ha.1 hab hb.1, Inv.costP_seq ha.2 ?_ hb.2⟩
  intro s hs hp ht hr
  have H := Frames.hoare_of_hoareG ha.1 s hs hp ht
  rw [hr] at H
  exact H

theorem hc_ite {c : ExpHOL 64} {a b : ProgHOL 64} {Ba Bb : Nat}
    (ha : HC σ X (fun s => P s ∧ ∃ w, ev s c = some (.val (.word w)) ∧ w ≠ 0) a Q Ba)
    (hb : HC σ X (fun s => P s ∧ ev s c = some (.val (.word 0))) b Q Bb) :
    HC σ X P (.ite c a b) Q (max Ba Bb) :=
  ⟨hoareG_ite ha.1 hb.1, Inv.costP_ite ha.2 hb.2⟩

theorem hc_dec {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64} {B : Nat}
    (h : ∀ s, InCtx s X → P s → ∀ v, ev s e = some v → shapeEqHOL sh (shapeOfHOLExact v) = true →
      HC σ X (fun t => t = setVarHOLFinite n v s) body
        (fun r t => Q r { t with locals := t.locals.resVarEq (n, s.locals.lookup n) }) B) :
    HC σ X P (.dec n sh e body) Q B :=
  ⟨hoareG_dec fun s hs hp v hv hsh => (h s hs hp v hv hsh).1,
    Inv.costP_dec fun s hs hp v hv hsh => (h s hs hp v hv hsh).2⟩

theorem hc_decCall {rn f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {Rf : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    {Pre : List (ValueHOL 64) → State σ → Prop} {Bf Bk : Nat}
    (hf : FunSpec σ X f Rf) (hc : Inv.CalleeCostP σ X f Pre Bf)
    (hpre : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee, Pre vs (callEntryStateHOLFinite s callee))
    (hret : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee v (st : State σ),
        Rf vs (callEntryStateHOLFinite s callee) (.returned v) st → InCtx st X →
        shapeEqHOL (shapeOfHOLExact v) sh = true →
        HC σ X (fun t => t = setVarHOLFinite rn v { st with locals := s.locals }) k
          (fun r t => Q r { t with locals := t.locals.resVarEq (rn, s.locals.lookup rn) }) Bk)
    (habn : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee r (st : State σ),
        Rf vs (callEntryStateHOLFinite s callee) r st → InCtx st X → Abn r →
        Q (some r) (emptyLocalsHOLFinite st)) :
    HC σ X P (.decCall rn sh f args k) Q (1 + Bf + Bk) := by
  refine ⟨hoareG_decCall hf (fun s hs hp vs hvs callee v st hR hst hsh =>
      (hret s hs hp vs hvs callee v st hR hst hsh).1) ?_,
    Band.costP_decCall hc hpre hf (fun s hs hp vs hvs callee v st hR hst hsh =>
      (hret s hs hp vs hvs callee v st hR hst hsh).2)⟩
  exact habn

end rules

end InitECandidate.Solver.MemSafe.Frames
