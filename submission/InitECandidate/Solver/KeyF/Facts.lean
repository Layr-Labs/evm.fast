import InitECandidate.Solver.KeyL.CostK

/-!
# Bounded-value facts with numeric bounds

A fact `(g, b)`: the local `x` (`g = .v x`) or the difference `x - y` (`g = .d x y`) evaluates, when it evaluates, to
a word `≤ b`. Fact lists flow through straight-line code: `keepF` (statements that keep the fact's locals), `dropF`
(a binder or assignment of a fact local), `asgF` (an assignment of a bounded expression), `addEq` (`if x == y`), `mergeF`
(the join after a branch).
-/

set_option autoImplicit false

namespace InitECandidate.Solver.KeyF
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.KeyL (Fact Fact.e Fact.vars matchF matchF_eq)

variable {σ : Type}

abbrev BFact := Fact × Nat

def FOK (s : PanSemStateFiniteExact 64 σ) (f : BFact) : Prop :=
  ∀ v, ev s f.1.e = some v → ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ f.2

def FL (s : PanSemStateFiniteExact 64 σ) (L : List BFact) : Prop := ∀ f ∈ L, FOK s f

theorem fact_congr {s t : PanSemStateFiniteExact 64 σ} {f : BFact}
    (hk : ∀ x ∈ f.1.vars, t.locals.lookup x = s.locals.lookup x) (h : FOK s f) : FOK t f := by
  obtain ⟨g, b⟩ := f
  intro v hv
  cases g with
  | v x =>
    apply h v
    change s.locals.lookup x = _
    rw [← hk x (by simp [Fact.vars])]
    exact hv
  | d x y =>
    obtain ⟨a, c, ha, hc, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_sub2_inv (s := t) hv
    apply h
    refine ev_sub2 ?_ ?_
    · change s.locals.lookup x = _
      rw [← hk x (by simp [Fact.vars])]
      exact ha
    · change s.locals.lookup y = _
      rw [← hk y (by simp [Fact.vars])]
      exact hc

theorem fl_congr {s t : PanSemStateFiniteExact 64 σ} {L : List BFact}
    (hk : ∀ x, t.locals.lookup x = s.locals.lookup x) (h : FL s L) : FL t L :=
  fun f hf => fact_congr (fun x _ => hk x) (h f hf)

def bndOf (L : List BFact) (g : Fact) : Option Nat := (L.find? fun f => decide (f.1 = g)).map (·.2)

theorem bndOf_mem {L : List BFact} {g : Fact} {b : Nat} (h : bndOf L g = some b) : (g, b) ∈ L := by
  unfold bndOf at h
  obtain ⟨f, hf, rfl⟩ := Option.map_eq_some_iff.mp h
  have hm := List.mem_of_find?_eq_some hf
  have hc := List.find?_some hf
  simp only [decide_eq_true_eq] at hc
  subst hc
  exact hm

/-- A bound on a literal or a fact. -/
def argB0 (L : List BFact) : ExpHOL 64 → Option Nat
  | .const k => some k.toNat
  | a => match matchF a with
    | some g => bndOf L g
    | none => none

/-- A bound on an argument expression: a literal, a fact, `a * k`, or `a + b` of those. -/
def argB (L : List BFact) : ExpHOL 64 → Option Nat
  | .panop .mul [a, .const k] => (argB0 L a).map fun b => b * k.toNat
  | .panop .mul [.const k, a] => (argB0 L a).map fun b => k.toNat * b
  | .op .add [a, b] =>
      match argB0 L a, argB0 L b with
      | some x, some y => some (x + y)
      | _, _ => none
  | a => argB0 L a

theorem argB0_sound {s : PanSemStateFiniteExact 64 σ} {L : List BFact} {a : ExpHOL 64} {b : Nat} (hs : FL s L)
    (h : argB0 L a = some b) : ∀ v, ev s a = some v → ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ b := by
  unfold argB0 at h
  split at h
  · rename_i k
    simp only [Option.some.injEq] at h
    subst h
    intro v hv
    cases hv
    exact ⟨k, rfl, le_refl _⟩
  · split at h
    · rename_i g hg
      rw [matchF_eq hg]
      exact hs _ (bndOf_mem h)
    · cases h

theorem ev_mulK_inv {s : PanSemStateFiniteExact 64 σ} {a : ExpHOL 64} {k : BitVec 64} {v : ValueHOL 64}
    (h : ev s (.panop .mul [a, .const k]) = some v) :
    ∃ x : BitVec 64, ev s a = some (.val (.word x)) ∧ v = .val (.word (x * k)) := by
  simp only [ev, evalHOLExact] at h ⊢
  split at h
  · rename_i vs hvs
    obtain ⟨va, vs1, rfl, ha, h1⟩ := evs_cons_inv (s := s) (show evs s _ = _ from hvs)
    obtain ⟨vb, vs2, rfl, hb, h2⟩ := evs_cons_inv h1
    cases h2
    cases hb
    simp only [ev, evalHOLExact] at ha
    rw [ha]
    cases va with
    | val w =>
      cases w with
      | word x =>
        refine ⟨x, rfl, ?_⟩
        rw [if_pos (show [ValueHOL.val (HolWordLab.word x), ValueHOL.val (HolWordLab.word k)].all valueIsWord = true from rfl)] at h
        have e2 : panOpHOL PanOp.mul (List.map valueWord [ValueHOL.val (HolWordLab.word x), ValueHOL.val (HolWordLab.word k)]) = some (x * k) := rfl
        rw [e2] at h
        simp only [Option.map_some, Option.some.injEq] at h
        exact h.symm
    | _ => simp [valueIsWord] at h
  · simp at h


theorem ev_Kmul_inv {s : PanSemStateFiniteExact 64 σ} {a : ExpHOL 64} {k : BitVec 64} {v : ValueHOL 64}
    (h : ev s (.panop .mul [.const k, a]) = some v) :
    ∃ x : BitVec 64, ev s a = some (.val (.word x)) ∧ v = .val (.word (k * x)) := by
  simp only [ev, evalHOLExact] at h ⊢
  split at h
  · rename_i vs hvs
    obtain ⟨va, vs1, rfl, ha, h1⟩ := evs_cons_inv (s := s) (show evs s _ = _ from hvs)
    obtain ⟨vb, vs2, rfl, hb, h2⟩ := evs_cons_inv h1
    cases h2
    cases ha
    simp only [ev, evalHOLExact] at hb
    rw [hb]
    cases vb with
    | val w =>
      cases w with
      | word x =>
        refine ⟨x, rfl, ?_⟩
        rw [if_pos (show [ValueHOL.val (HolWordLab.word k), ValueHOL.val (HolWordLab.word x)].all valueIsWord = true from rfl)] at h
        have e2 : panOpHOL PanOp.mul (List.map valueWord [ValueHOL.val (HolWordLab.word k), ValueHOL.val (HolWordLab.word x)]) = some (k * x) := rfl
        rw [e2] at h
        simp only [Option.map_some, Option.some.injEq] at h
        exact h.symm
    | _ => simp [valueIsWord] at h
  · simp at h

theorem argB_sound {s : PanSemStateFiniteExact 64 σ} {L : List BFact} {a : ExpHOL 64} {b : Nat} (hs : FL s L)
    (h : argB L a = some b) : ∀ v, ev s a = some v → ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ b := by
  unfold argB at h
  split at h
  · rename_i a' k
    obtain ⟨b0, hb0, rfl⟩ := Option.map_eq_some_iff.mp h
    intro v hv
    obtain ⟨x, hx, rfl⟩ := ev_mulK_inv hv
    obtain ⟨w, hw, hle⟩ := argB0_sound hs hb0 _ hx
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
    subst hw
    refine ⟨_, rfl, ?_⟩
    rw [BitVec.toNat_mul]
    exact (Nat.mod_le _ _).trans (Nat.mul_le_mul_right _ hle)
  · rename_i k a'
    obtain ⟨b0, hb0, rfl⟩ := Option.map_eq_some_iff.mp h
    intro v hv
    obtain ⟨x, hx, rfl⟩ := ev_Kmul_inv hv
    obtain ⟨w, hw, hle⟩ := argB0_sound hs hb0 _ hx
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
    subst hw
    refine ⟨_, rfl, ?_⟩
    rw [BitVec.toNat_mul]
    exact (Nat.mod_le _ _).trans (Nat.mul_le_mul_left _ hle)
  · rename_i a1 a2
    split at h
    · rename_i x y hx hy
      simp only [Option.some.injEq] at h
      subst h
      intro v hv
      obtain ⟨p, q, hp, hq, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv (s := s) hv
      obtain ⟨w1, hw1, h1⟩ := argB0_sound hs hx _ hp
      obtain ⟨w2, hw2, h2⟩ := argB0_sound hs hy _ hq
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hw1 hw2
      subst hw1; subst hw2
      refine ⟨_, rfl, ?_⟩
      rw [BitVec.toNat_add]
      exact (Nat.mod_le _ _).trans (by omega)
    · cases h
  · exact argB0_sound hs h

def keepF (L : List BFact) (a : ProgHOL 64) : List BFact :=
  L.filter fun f => f.1.vars.all fun x => keepsB x a

def dropF (L : List BFact) (x : MlS) : List BFact :=
  L.filter fun f => !(f.1.vars.contains x)

/-- Difference facts created by `x := e`: `y - x = c` after `x := y - c`; `y - x = y` after `x := 0`. -/
def asgD (L : List BFact) (x : MlS) : ExpHOL 64 → List BFact
  | .op .sub [.var .local y, .const c] => if y = x then [] else [(.d y x, c.toNat)]
  | .const c => if c = 0 then (L.filterMap fun f => match f.1 with
      | .v y => if y = x then none else some (.d y x, f.2)
      | _ => none) else []
  | _ => []

def asgF (L : List BFact) (x : MlS) (e : ExpHOL 64) : List BFact :=
  asgD L x e ++ match argB L e with
  | some b => (.v x, b) :: dropF L x
  | none => dropF L x

def addEq (L : List BFact) : ExpHOL 64 → List BFact
  | .cmp .equal (.var .local x) (.var .local y) =>
      match bndOf L (.v y) with
      | some b => (.v x, b) :: L
      | none => match bndOf L (.v x) with
        | some b => (.v y, b) :: L
        | none => L
  | _ => L

def mergeF (A B : List BFact) : List BFact :=
  A.filterMap fun f => (bndOf B f.1).map fun b => (f.1, max f.2 b)

theorem fl_keep {s t : PanSemStateFiniteExact 64 σ} {L : List BFact} {a : ProgHOL 64}
    (h : FL s L) (hk : ∀ x, keepsB x a = true → t.locals.lookup x = s.locals.lookup x) :
    FL t (keepF L a) := by
  intro f hf
  simp only [keepF, List.mem_filter] at hf
  exact fact_congr (fun x hx => hk x (List.all_eq_true.mp hf.2 x hx)) (h f hf.1)

theorem fl_drop {s t : PanSemStateFiniteExact 64 σ} {L : List BFact} {x : MlS}
    (h : FL s L) (hk : ∀ y, y ≠ x → t.locals.lookup y = s.locals.lookup y) :
    FL t (dropF L x) := by
  intro f hf
  simp only [dropF, List.mem_filter, Bool.not_eq_true'] at hf
  refine fact_congr (fun y hy => hk y ?_) (h f hf.1)
  rintro rfl
  simp_all

theorem fl_sub {s : PanSemStateFiniteExact 64 σ} {L L' : List BFact} (h : FL s L) (hs : ∀ f ∈ L', f ∈ L) :
    FL s L' := fun f hf => h f (hs f hf)

theorem keepF_sub (L : List BFact) (a : ProgHOL 64) : ∀ f ∈ keepF L a, f ∈ L := by
  intro f hf; simp only [keepF, List.mem_filter] at hf; exact hf.1

theorem fl_asgD {s : PanSemStateFiniteExact 64 σ} {L : List BFact} {x : MlS} {e : ExpHOL 64}
    {v : ValueHOL 64} (h : FL s L) (hv : ev s e = some v) :
    FL (setVarHOLFinite x v s) (asgD L x e) := by
  unfold asgD
  split
  · rename_i y c
    split
    · intro f hf; simp at hf
    · rename_i hyx
      intro f hf
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hf
      subst hf
      obtain ⟨a, b, ha, hb, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_sub2_inv (s := s) hv
      cases hb
      intro w hw
      obtain ⟨p, q, hp, hq, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_sub2_inv hw
      change (setVarHOLFinite x _ s).locals.lookup y = _ at hp
      change (setVarHOLFinite x _ s).locals.lookup x = _ at hq
      rw [lk_set_ne s _ (Ne.symm hyx)] at hp
      rw [lk_set_self] at hq
      change s.locals.lookup y = _ at ha
      rw [ha] at hp
      cases hp; cases hq
      exact ⟨c, by rw [show a - (a - c) = c by bv_omega], le_refl _⟩
  · rename_i c
    split
    · rename_i hc
      subst hc
      cases hv
      intro f hf
      simp only [List.mem_filterMap] at hf
      obtain ⟨g, hg, hm⟩ := hf
      split at hm
      · rename_i y hgy
        split at hm
        · cases hm
        · rename_i hyx
          simp only [Option.some.injEq] at hm
          subst hm
          intro w hw
          obtain ⟨p, q, hp, hq, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_sub2_inv hw
          change (setVarHOLFinite x _ s).locals.lookup y = _ at hp
          change (setVarHOLFinite x _ s).locals.lookup x = _ at hq
          rw [lk_set_ne s _ (Ne.symm hyx)] at hp
          rw [lk_set_self] at hq
          cases hq
          obtain ⟨g1, g2⟩ := g
          simp only at hgy
          subst hgy
          obtain ⟨w', hw', hle⟩ := h _ hg _ hp
          simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hw'
          subst hw'
          exact ⟨_, rfl, by simpa using hle⟩
      · cases hm
    · intro f hf; simp at hf
  · intro f hf; simp at hf

theorem fl_asg {s : PanSemStateFiniteExact 64 σ} {L : List BFact} {x : MlS} {e : ExpHOL 64}
    {v : ValueHOL 64} (h : FL s L) (hv : ev s e = some v) :
    FL (setVarHOLFinite x v s) (asgF L x e) := by
  have hd : FL (setVarHOLFinite x v s) (dropF L x) :=
    fl_drop h (fun y hy => lk_set_ne s v (Ne.symm hy))
  have hD := fl_asgD (x := x) h hv
  unfold asgF
  intro f hf
  rcases List.mem_append.mp hf with hf | hf
  · exact hD f hf
  · split at hf
    · rename_i b hb
      simp only [List.mem_cons] at hf
      rcases hf with rfl | hf
      · intro v' hv'
        change (setVarHOLFinite x v s).locals.lookup x = _ at hv'
        rw [lk_set_self] at hv'
        cases hv'
        exact argB_sound h hb v hv
      · exact hd f hf
    · exact hd f hf

theorem fl_addEq {s : PanSemStateFiniteExact 64 σ} {L : List BFact} {c : ExpHOL 64}
    (h : FL s L) (hc : ∃ w, ev s c = some (.val (.word w)) ∧ w ≠ 0) : FL s (addEq L c) := by
  unfold addEq
  split
  · rename_i x y
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_true hw hw0
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, beq_iff_eq] at hab
    subst hab
    split
    · rename_i by' hby
      intro f hf
      simp only [List.mem_cons] at hf
      rcases hf with rfl | hf
      · intro v hv
        change ev s (.var .local x) = _ at hv
        rw [ha] at hv
        cases hv
        exact h _ (bndOf_mem hby) _ hb
      · exact h f hf
    · split
      · rename_i _ bx hbx
        intro f hf
        simp only [List.mem_cons] at hf
        rcases hf with rfl | hf
        · intro v hv
          change ev s (.var .local y) = _ at hv
          rw [hb] at hv
          cases hv
          exact h _ (bndOf_mem hbx) _ ha
        · exact h f hf
      · exact h
  · exact h

theorem fok_mono {s : PanSemStateFiniteExact 64 σ} {g : Fact} {b b' : Nat} (h : FOK s (g, b)) (hb : b ≤ b') :
    FOK s (g, b') := by
  intro v hv
  obtain ⟨w, rfl, hw⟩ := h v hv
  exact ⟨w, rfl, by simp only at hw ⊢; omega⟩

theorem fl_mergeL {s : PanSemStateFiniteExact 64 σ} {A B : List BFact} (h : FL s A) : FL s (mergeF A B) := by
  intro f hf
  simp only [mergeF, List.mem_filterMap] at hf
  obtain ⟨g, hg, hm⟩ := hf
  obtain ⟨b, -, rfl⟩ := Option.map_eq_some_iff.mp hm
  exact fok_mono (h g hg) (le_max_left _ _)

theorem fl_mergeR {s : PanSemStateFiniteExact 64 σ} {A B : List BFact} (h : FL s B) : FL s (mergeF A B) := by
  intro f hf
  simp only [mergeF, List.mem_filterMap] at hf
  obtain ⟨g, hg, hm⟩ := hf
  obtain ⟨b, hb, rfl⟩ := Option.map_eq_some_iff.mp hm
  exact fok_mono (h _ (bndOf_mem hb)) (le_max_right _ _)

end InitECandidate.Solver.KeyF
