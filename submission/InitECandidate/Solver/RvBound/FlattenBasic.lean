import InitECandidate.Solver.RvBound.StackCost
import Flapjack.Compiler.Backend.StackToLab.Proofs.FlattenCallCorrect

/-!
# RISC-V-weighted `flatten_correct`: statement, step lemmas, and composition

Weighted counterpart of `Compiler/Flatten/Basic.lean`: instead of bounding the LabSem clock
witness `ck`, `FlattenConclW W` directly bounds `labRvCost`:

* on halt (`haltView r = some res`): `labRvCost { t1 with clock := t1.clock + ck } ≤ W`;
* on non-halt (`haltView r = none`):
  `∀ ck1, labRvCost { t1 with clock := t1.clock + ck + ck1 } ≤ W + labRvCost { t2 with clock := t2.clock + ck1 }`.

The main invariant `FlattenPropW Sc Sl Sr prog s1` proves `FlattenConclW` with
`W = stackRvBudget Sc Sl Sr prog s1 + rvSize prog` under `CodeRvBounded Sc Sl Sr s1` and
`maxLoopRv prog ≤ Sl`.
-/

set_option autoImplicit false

namespace InitECandidate.Solver.RvBound

open Flapjack hiding flattenHOL findLabHOL
open Flapjack.Compiler.Backend Flapjack.Compiler.Backend.StackToLab.Proofs
open Flapjack.Compiler.Backend.StackToLab (flattenHOL findLabHOL negateHOL compileJumpHOL isSeqHOL
  progToSectionHOL stackIsSkip)
open Flapjack.Compiler.Backend.LabLang Flapjack.Compiler.Backend.LabSem
open Flapjack.Compiler.Encoders.Asm Flapjack.Compiler.Backend.StackLang
open Flapjack.Compiler.Backend.StackToLab.Proofs.CodeInstalled
open Flapjack.Compiler.Backend.StackToLab.Proofs.StateRel
open Flapjack.Compiler.Backend.StackToLab.Proofs.FlattenHelpers
open Flapjack.Compiler.Backend.StackToLab.Proofs.FlattenCorrect

section
variable {C F : Type}

/-- Weighted `FlattenConcl`: bounds `labRvCost` by `W`. -/
def FlattenConclW (W : Nat) (prog : HolProg 64) (t : Bool)
    (r : Option (StackSemResult 64)) (s2 : StackSemStateFiniteExact 64 C F)
    (n l : Nat) (cs bs : List Nat) (t1 : LabSem.State 64 C F) : Prop :=
  ∃ (ck : Nat) (t2 : LabSem.State 64 C F),
    match haltView r with
    | some res =>
      evaluate { t1 with clock := t1.clock + ck } = (res, t2) ∧
      labRvCost { t1 with clock := t1.clock + ck } ≤ W ∧
      t2.ffi = s2.ffi
    | none =>
      (∀ ck1, evaluate { t1 with clock := t1.clock + ck + ck1 } =
        evaluate { t2 with clock := t2.clock + ck1 }) ∧
      (∀ ck1, labRvCost { t1 with clock := t1.clock + ck + ck1 } ≤
        W + labRvCost { t2 with clock := t2.clock + ck1 }) ∧
      t2.lenReg = t1.lenReg ∧ t2.ptrReg = t1.ptrReg ∧ t2.len2Reg = t1.len2Reg ∧
      t2.ptr2Reg = t1.ptr2Reg ∧ t2.linkReg = t1.linkReg ∧ t1.code <+: t2.code ∧
      match r.map (fun w => resultView w n cs bs) with
      | none =>
        t2.pc = t1.pc + ((appListAppend (flattenHOL t prog n l cs bs).1).filter
          (fun x => !isLabelHOL x)).length ∧ stateRel s2 t2
      | some (.vloc n1 n2) =>
        (∀ k, (sptLookup k s2.code).isSome → (locToPc k 0 t2.code).isSome) ∧
          ∀ w, locToPc n1 n2 t2.code = some w → w = t2.pc ∧ stateRel s2 t2
      | some (.vcont n1 n2) =>
        stateRel s2 t2 ∧ codeInstalled t2.pc [.labAsm (.jump (.lab n1 n2)) 0 [] 0] t2.code
      | some .vtimeout => t2.ffi = s2.ffi ∧ t2.clock = 0
      | some .verr => False

/-- Weighted `flatten_correct` for one program and initial state. -/
def FlattenPropW (Sc Sl Sr : Nat) (prog : HolProg 64)
    (s1 : StackSemStateFiniteExact 64 C F) : Prop :=
  ∀ (t : Bool) (r : Option (StackSemResult 64)) (s2 : StackSemStateFiniteExact 64 C F)
    (n l : Nat) (cs bs : List Nat) (t1 : LabSem.State 64 C F),
    FlattenHyps prog s1 t r s2 n l cs bs t1 →
    CodeRvBounded Sc Sl Sr s1 →
    maxLoopRv prog ≤ Sl →
    FlattenConclW (stackRvBudget Sc Sl Sr prog s1 + rvSize prog) prog t r s2 n l cs bs t1

/-- Induction hypothesis for `FlattenPropW`. -/
def FlattenIHW (Sc Sl Sr : Nat) (p : HolProg 64)
    (s : StackSemStateFiniteExact 64 C F) : Prop :=
  ∀ (p' : HolProg 64) (s' : StackSemStateFiniteExact 64 C F),
    MeasureLt p' s' p s → FlattenPropW Sc Sl Sr p' s'

theorem FlattenConclW.mono {W W' : Nat} {prog : HolProg 64} {t : Bool}
    {r : Option (StackSemResult 64)} {s2 : StackSemStateFiniteExact 64 C F}
    {n l : Nat} {cs bs : List Nat} {t1 : LabSem.State 64 C F}
    (h : FlattenConclW W prog t r s2 n l cs bs t1) (hle : W ≤ W') :
    FlattenConclW W' prog t r s2 n l cs bs t1 := by
  obtain ⟨ck, t2, h⟩ := h
  refine ⟨ck, t2, ?_⟩
  revert h
  cases haltView r with
  | some res => rintro ⟨ev, hc, ffi⟩; exact ⟨ev, Nat.le_trans hc hle, ffi⟩
  | none =>
    rintro ⟨run, hc, rest⟩
    exact ⟨run, fun ck1 => Nat.le_trans (hc ck1) (Nat.add_le_add_right hle _), rest⟩

theorem flattenConclStayW {prog : HolProg 64} {W : Nat}
    {t : Bool} {s : StackSemStateFiniteExact 64 C F} {n l : Nat} {cs bs : List Nat}
    {t1 : LabSem.State 64 C F}
    (rel : stateRel s t1)
    (empty : ((appListAppend (flattenHOL t prog n l cs bs).1).filter
      (fun x => !isLabelHOL x)).length = 0) :
    FlattenConclW W prog t none s n l cs bs t1 := by
  refine ⟨0, t1, ?_⟩
  simp only [haltView, Option.map_none]
  exact ⟨fun ck1 => by simp, fun ck1 => by simp, trivial, trivial, trivial, trivial, trivial,
    List.prefix_refl _, by omega, rel⟩

theorem flattenConclSomeW {W : Nat} {p p' : HolProg 64} {t t' : Bool}
    {x : StackSemResult 64}
    {s2 : StackSemStateFiniteExact 64 C F} {n l l' : Nat} {cs bs : List Nat}
    {t1 : LabSem.State 64 C F}
    (h : FlattenConclW W p t (some x) s2 n l cs bs t1) :
    FlattenConclW W p' t' (some x) s2 n l' cs bs t1 := by
  obtain ⟨ck, t2, h⟩ := h
  refine ⟨ck, t2, ?_⟩
  revert h
  cases haltView (some x) with
  | some res => exact id
  | none =>
    simp only [Option.map_some]
    cases resultView x n cs bs <;> exact id

theorem flattenConclResultW {W : Nat} {p p' : HolProg 64} {t t' : Bool}
    {x y : StackSemResult 64}
    {s2 : StackSemStateFiniteExact 64 C F} {n n' l l' : Nat} {cs bs cs' bs' : List Nat}
    {t1 : LabSem.State 64 C F}
    (hh : haltView (some x) = haltView (some y))
    (hr : resultView x n cs bs = resultView y n' cs' bs')
    (h : FlattenConclW W p t (some x) s2 n l cs bs t1) :
    FlattenConclW W p' t' (some y) s2 n' l' cs' bs' t1 := by
  obtain ⟨ck, t2, h⟩ := h
  refine ⟨ck, t2, ?_⟩
  revert h
  rw [hh]
  cases haltView (some y) with
  | some res => exact id
  | none =>
    simp only [Option.map_some, hr]
    cases resultView y n' cs' bs' <;> exact id

/-- Composition of a weighted LabSem prefix run (extra clock `ck`, cost `W1`) reaching `t2`
with a weighted conclusion `FlattenConclW W2` started in `t2`. -/
theorem flattenConclComposeW {W1 W2 : Nat} {p p' : HolProg 64} {t t' : Bool}
    {r : Option (StackSemResult 64)} {s2 : StackSemStateFiniteExact 64 C F}
    {n l l' : Nat} {cs bs : List Nat} {ck : Nat}
    {t1 t2 : LabSem.State 64 C F}
    (run : ∀ ck1, evaluate { t1 with clock := t1.clock + ck + ck1 } =
      evaluate { t2 with clock := t2.clock + ck1 })
    (cost : ∀ ck1, labRvCost { t1 with clock := t1.clock + ck + ck1 } ≤
      W1 + labRvCost { t2 with clock := t2.clock + ck1 })
    (e1 : t2.lenReg = t1.lenReg) (e2 : t2.ptrReg = t1.ptrReg) (e3 : t2.len2Reg = t1.len2Reg)
    (e4 : t2.ptr2Reg = t1.ptr2Reg) (e5 : t2.linkReg = t1.linkReg) (pre : t1.code <+: t2.code)
    (hlen : t1.pc + ((appListAppend (flattenHOL t p n l cs bs).1).filter
        (fun x => !isLabelHOL x)).length =
      t2.pc + ((appListAppend (flattenHOL t' p' n l' cs bs).1).filter
        (fun x => !isLabelHOL x)).length)
    (h : FlattenConclW W2 p' t' r s2 n l' cs bs t2) :
    FlattenConclW (W1 + W2) p t r s2 n l cs bs t1 := by
  obtain ⟨ck', t3, h⟩ := h
  refine ⟨ck + ck', t3, ?_⟩
  revert h
  cases haltView r with
  | some res =>
    rintro ⟨ev, hc2, ffi⟩
    refine ⟨?_, ?_, ffi⟩
    · rw [← Nat.add_assoc, run ck', ev]
    · rw [← Nat.add_assoc]
      exact Nat.le_trans (cost ck') (Nat.add_le_add_left hc2 W1)
  | none =>
    rintro ⟨run2, hc2, f1, f2, f3, f4, f5, pre2, rest⟩
    refine ⟨fun ck1 => ?_, fun ck1 => ?_, by rw [f1, e1], by rw [f2, e2], by rw [f3, e3],
      by rw [f4, e4], by rw [f5, e5], pre.trans pre2, ?_⟩
    · rw [show t1.clock + (ck + ck') + ck1 = t1.clock + ck + (ck' + ck1) by omega, run,
        ← run2 ck1, Nat.add_assoc]
    · rw [show t1.clock + (ck + ck') + ck1 = t1.clock + ck + (ck' + ck1) by omega]
      have h1 := cost (ck' + ck1)
      have h2 := hc2 ck1
      rw [Nat.add_assoc t2.clock ck' ck1] at h2
      omega
    · revert rest
      cases r.map (fun w => resultView w n cs bs) with
      | none => rintro ⟨hpc, rel⟩; exact ⟨by omega, rel⟩
      | some v => cases v <;> exact id

theorem flattenConclComposeSomeW {W1 W2 : Nat} {p p' : HolProg 64} {t t' : Bool}
    {x : StackSemResult 64} {s2 : StackSemStateFiniteExact 64 C F}
    {n l l' : Nat} {cs bs : List Nat} {ck : Nat}
    {t1 t2 : LabSem.State 64 C F}
    (run : ∀ ck1, evaluate { t1 with clock := t1.clock + ck + ck1 } =
      evaluate { t2 with clock := t2.clock + ck1 })
    (cost : ∀ ck1, labRvCost { t1 with clock := t1.clock + ck + ck1 } ≤
      W1 + labRvCost { t2 with clock := t2.clock + ck1 })
    (e1 : t2.lenReg = t1.lenReg) (e2 : t2.ptrReg = t1.ptrReg) (e3 : t2.len2Reg = t1.len2Reg)
    (e4 : t2.ptr2Reg = t1.ptr2Reg) (e5 : t2.linkReg = t1.linkReg) (pre : t1.code <+: t2.code)
    (h : FlattenConclW W2 p' t' (some x) s2 n l' cs bs t2) :
    FlattenConclW (W1 + W2) p t (some x) s2 n l cs bs t1 := by
  obtain ⟨ck', t3, h⟩ := h
  refine ⟨ck + ck', t3, ?_⟩
  revert h
  cases haltView (some x) with
  | some res =>
    rintro ⟨ev, hc2, ffi⟩
    refine ⟨by rw [← Nat.add_assoc, run ck', ev], ?_, ffi⟩
    rw [← Nat.add_assoc]
    exact Nat.le_trans (cost ck') (Nat.add_le_add_left hc2 W1)
  | none =>
    rintro ⟨run2, hc2, f1, f2, f3, f4, f5, pre2, rest⟩
    refine ⟨fun ck1 => ?_, fun ck1 => ?_, by rw [f1, e1], by rw [f2, e2], by rw [f3, e3],
      by rw [f4, e4], by rw [f5, e5], pre.trans pre2, ?_⟩
    · rw [show t1.clock + (ck + ck') + ck1 = t1.clock + ck + (ck' + ck1) by omega, run,
        ← run2 ck1, Nat.add_assoc]
    · rw [show t1.clock + (ck + ck') + ck1 = t1.clock + ck + (ck' + ck1) by omega]
      have h1 := cost (ck' + ck1)
      have h2 := hc2 ck1
      rw [Nat.add_assoc t2.clock ck' ck1] at h2
      omega
    · revert rest
      simp only [Option.map_some]
      cases resultView x n cs bs <;> exact id

theorem flattenConclNoneW {W : Nat} {p : HolProg 64} {t : Bool}
    {s2 : StackSemStateFiniteExact 64 C F}
    {n l : Nat} {cs bs : List Nat} {t1 : LabSem.State 64 C F}
    (h : FlattenConclW W p t none s2 n l cs bs t1) :
    ∃ (ck : Nat) (t2 : LabSem.State 64 C F),
      (∀ ck1, evaluate { t1 with clock := t1.clock + ck + ck1 } =
        evaluate { t2 with clock := t2.clock + ck1 }) ∧
      (∀ ck1, labRvCost { t1 with clock := t1.clock + ck + ck1 } ≤
        W + labRvCost { t2 with clock := t2.clock + ck1 }) ∧
      t2.lenReg = t1.lenReg ∧ t2.ptrReg = t1.ptrReg ∧ t2.len2Reg = t1.len2Reg ∧
      t2.ptr2Reg = t1.ptr2Reg ∧ t2.linkReg = t1.linkReg ∧ t1.code <+: t2.code ∧
      t2.pc = t1.pc + ((appListAppend (flattenHOL t p n l cs bs).1).filter
        (fun x => !isLabelHOL x)).length ∧ stateRel s2 t2 := h

theorem flattenConclVlocW {W : Nat} {p : HolProg 64} {t : Bool} {x : StackSemResult 64}
    {s2 : StackSemStateFiniteExact 64 C F} {n l : Nat} {cs bs : List Nat}
    {t1 : LabSem.State 64 C F} {n1 n2 : Nat}
    (hh : haltView (some x) = none) (hr : resultView x n cs bs = .vloc n1 n2)
    (h : FlattenConclW W p t (some x) s2 n l cs bs t1) :
    ∃ (ck : Nat) (t2 : LabSem.State 64 C F),
      (∀ ck1, evaluate { t1 with clock := t1.clock + ck + ck1 } =
        evaluate { t2 with clock := t2.clock + ck1 }) ∧
      (∀ ck1, labRvCost { t1 with clock := t1.clock + ck + ck1 } ≤
        W + labRvCost { t2 with clock := t2.clock + ck1 }) ∧
      t2.lenReg = t1.lenReg ∧ t2.ptrReg = t1.ptrReg ∧ t2.len2Reg = t1.len2Reg ∧
      t2.ptr2Reg = t1.ptr2Reg ∧ t2.linkReg = t1.linkReg ∧ t1.code <+: t2.code ∧
      ∀ w, locToPc n1 n2 t2.code = some w → w = t2.pc ∧ stateRel s2 t2 := by
  obtain ⟨ck, t2, h⟩ := h
  refine ⟨ck, t2, ?_⟩
  revert h
  rw [hh]
  simp only [Option.map_some, hr]
  rintro ⟨a, b, c, d, e, f, g, hpre, -, w⟩
  exact ⟨a, b, c, d, e, f, g, hpre, w⟩

theorem chainCost {W1 W2 ck1 ck2 : Nat} {t1 t2 t3 : LabSem.State 64 C F}
    (c1 : ∀ ck, labRvCost { t1 with clock := t1.clock + ck1 + ck } ≤
      W1 + labRvCost { t2 with clock := t2.clock + ck })
    (c2 : ∀ ck, labRvCost { t2 with clock := t2.clock + ck2 + ck } ≤
      W2 + labRvCost { t3 with clock := t3.clock + ck }) :
    ∀ ck, labRvCost { t1 with clock := t1.clock + (ck1 + ck2) + ck } ≤
      (W1 + W2) + labRvCost { t3 with clock := t3.clock + ck } := by
  intro ck
  rw [show t1.clock + (ck1 + ck2) + ck = t1.clock + ck1 + (ck2 + ck) by omega]
  have h1 := c1 (ck2 + ck)
  have h2 := c2 ck
  rw [Nat.add_assoc t2.clock ck2 ck] at h2
  omega

/-! ## Single-step `labRvCost` lemmas -/

theorem labRvCost_jumpStep {t : LabSem.State 64 C F} {n l pc : Nat} (c : Nat)
    (fetch : asmFetchAux t.pc t.code = some (.labAsm (.jump (.lab n l)) 0 [] 0))
    (hpc : locToPc n l t.code = some pc) :
    labRvCost { t with clock := c + 1 } = 2 + labRvCost { t with pc := pc, clock := c } := by
  rw [labRvCost]
  simp only [Nat.add_one_ne_zero, ↓reduceIte, asmFetch, fetch, getPcValue, hpc, updPc, decClock, Nat.add_sub_cancel]

theorem labRvCost_jumpCmpStep_false {t : LabSem.State 64 C F} {cmp : HolCmp} {reg : Nat}
    {ri : HolRegImm 64} {n l : Nat} (c : Nat)
    (fetch : asmFetchAux t.pc t.code = some (.labAsm (.jumpCmp cmp reg ri (.lab n l)) 0 [] 0))
    (hcmp : wordSemWordCmp cmp (t.regs reg) (regImm ri t) = some false) :
    labRvCost { t with clock := c + 1 } =
      2 + labRvCost { t with pc := t.pc + 1, clock := c } := by
  rw [labRvCost]
  have hri : regImm ri { t with clock := c + 1 } = regImm ri t := by cases ri <;> rfl
  simp only [Nat.add_one_ne_zero, ↓reduceIte, asmFetch, fetch, hri, hcmp, incPc, decClock, Nat.add_sub_cancel]

theorem labRvCost_jumpCmpStep_true {t : LabSem.State 64 C F} {cmp : HolCmp} {reg : Nat}
    {ri : HolRegImm 64} {n l pc : Nat} (c : Nat)
    (fetch : asmFetchAux t.pc t.code = some (.labAsm (.jumpCmp cmp reg ri (.lab n l)) 0 [] 0))
    (hcmp : wordSemWordCmp cmp (t.regs reg) (regImm ri t) = some true)
    (hpc : locToPc n l t.code = some pc) :
    labRvCost { t with clock := c + 1 } = 2 + labRvCost { t with pc := pc, clock := c } := by
  rw [labRvCost]
  have hri : regImm ri { t with clock := c + 1 } = regImm ri t := by cases ri <;> rfl
  simp only [Nat.add_one_ne_zero, ↓reduceIte, asmFetch, fetch, hri, hcmp, getPcValue, hpc, updPc, decClock, Nat.add_sub_cancel]

theorem labRvCost_locValueStep {t : LabSem.State 64 C F} {reg l1 l2 pc : Nat} (c : Nat)
    (fetch : asmFetchAux t.pc t.code = some (.labAsm (.locValue reg (.lab l1 l2)) 0 [] 0))
    (hpc : locToPc l1 l2 t.code = some pc) :
    labRvCost { t with clock := c + 1 } =
      2 + labRvCost { incPc (updReg reg (.loc l1 l2) t) with clock := c } := by
  rw [labRvCost]
  simp only [Nat.add_one_ne_zero, ↓reduceIte, asmFetch, fetch, getPcValue, hpc, reduceCtorEq, incPc, decClock, updReg, labToLoc, Nat.add_sub_cancel]

theorem labRvCost_jumpRegStep {t : LabSem.State 64 C F} {reg l1 l2 pc : Nat} (c : Nat)
    (fetch : asmFetchAux t.pc t.code = some (.asm (.asmi (.jumpReg reg)) [] 0))
    (hreg : t.regs reg = .loc l1 l2) (hpc : locToPc l1 l2 t.code = some pc) :
    labRvCost { t with clock := c + 1 } = 1 + labRvCost { t with pc := pc, clock := c } := by
  rw [labRvCost]
  simp only [Nat.add_one_ne_zero, ↓reduceIte, asmFetch, fetch, hreg, hpc, updPc, decClock, Nat.add_sub_cancel]

theorem costToPc {t : LabSem.State 64 C F} {pc' W : Nat}
    (step : ∀ c, labRvCost { t with clock := c + 1 } ≤ W + labRvCost { t with pc := pc', clock := c }) :
    ∀ ck1, labRvCost { t with clock := t.clock + 1 + ck1 } ≤
      W + labRvCost { { t with pc := pc' } with clock := t.clock + ck1 } := fun ck1 => by
  rw [show t.clock + 1 + ck1 = (t.clock + ck1) + 1 by omega]
  exact step (t.clock + ck1)

theorem costEnter {t : LabSem.State 64 C F} {pc' W : Nat} (h0 : t.clock ≠ 0)
    (step : ∀ c, labRvCost { t with clock := c + 1 } ≤ W + labRvCost { t with pc := pc', clock := c }) :
    ∀ ck1, labRvCost { t with clock := t.clock + 0 + ck1 } ≤
      W + labRvCost { { t with pc := pc', clock := t.clock - 1 } with
        clock := t.clock - 1 + ck1 } := fun ck1 => by
  rw [show t.clock + 0 + ck1 = (t.clock - 1 + ck1) + 1 by omega]
  exact step (t.clock - 1 + ck1)

end

end InitECandidate.Solver.RvBound
