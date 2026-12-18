import InitECandidate.Solver.RvBound.FlattenLeaves

/-!
# RISC-V-weighted `flatten_correct`: `Seq`, `If`, `Loop`

Weighted counterparts of `Compiler/Flatten/Control.lean`.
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

theorem flattenCorrectSeqW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F)
    (c1 c2 : HolProg 64) (ih : FlattenIHW Sc Sl Sr (.seq c1 c2) s1) :
    FlattenPropW Sc Sl Sr (.seq c1 c2) s1 := by
  rintro t r s2 n l cs bs t1 ⟨ev, nerr, rel, ca, inst, labs⟩ hcb hml
  have hml1 : maxLoopRv c1 ≤ Sl := by simp only [maxLoopRv] at hml; omega
  have hml2 : maxLoopRv c2 ≤ Sl := by simp only [maxLoopRv] at hml; omega
  rw [StackSemEvaluate.evaluate_seq, StackSemEvaluateClock.fixClockEvaluate] at ev
  simp only [StackProps.callArgs] at ca
  rcases h1 : flattenHOL false c1 n l cs bs with ⟨xs, nr1, l1⟩
  rcases h2 : flattenHOL false c2 n l1 cs bs with ⟨ys, nr2, l2⟩
  have hflat : appListAppend (flattenHOL t (.seq c1 c2) n l cs bs).1 =
      appListAppend xs ++ ((if t then [.label n 1 0] else []) ++ appListAppend ys) := by
    rw [flattenHOL]
    cases t <;> simp [h1, h2, appListAppendAppend, appListAppendList]
  rw [hflat] at inst
  obtain ⟨instXs, instRest⟩ := codeInstalledAppendImp _ _ _ _ inst
  have instYs : codeInstalled (t1.pc + ((appListAppend xs).filter
      (fun x => !isLabelHOL x)).length) (appListAppend ys) t1.code := by
    cases t
    · simpa using instRest
    · simp only [if_true, List.singleton_append, codeInstalled_cons, isLabelHOL] at instRest
      exact instRest.2
  have lenFlat : ((appListAppend (flattenHOL t (.seq c1 c2) n l cs bs).1).filter
      (fun x => !isLabelHOL x)).length =
      ((appListAppend xs).filter (fun x => !isLabelHOL x)).length +
        ((appListAppend ys).filter (fun x => !isLabelHOL x)).length := by
    rw [hflat]; cases t <;> simp [List.filter_append, isLabelHOL]
  rcases e1 : StackSemEvaluate.evaluate (c1, s1) with ⟨r1, s1'⟩
  rw [e1] at ev
  have lt1 : MeasureLt c1 s1 (.seq c1 c2) s1 :=
    .inr ⟨rfl, StackSemMeasure.seq_first_size_lt c1 c2⟩
  cases r1 with
  | some x =>
    simp only [Prod.mk.injEq] at ev
    obtain ⟨rfl, rfl⟩ := ev
    have := ih c1 s1 lt1 false (some x) s1' n l cs bs t1
      ⟨e1, nerr, rel, ca.1, by rw [h1]; exact instXs, labs⟩ hcb hml1
    refine (flattenConclSomeW this).mono ?_
    rw [stackRvBudget]; simp only [e1, rvSize]; omega
  | none =>
    simp only at ev
    have c1h := ih c1 s1 lt1 false none s1' n l cs bs t1
      ⟨e1, by simp, rel, ca.1, by rw [h1]; exact instXs, labs⟩ hcb hml1
    obtain ⟨ck, t2, run, cost1, f1, f2, f3, f4, f5, pre, hpc, rel2⟩ := flattenConclNoneW c1h
    rw [h1] at hpc
    have lt2 : MeasureLt c2 s1' (.seq c1 c2) s1 :=
      measureLtOfClockLe (StackSemEvaluateClock.evaluateClock _ _ _ _ e1)
        (StackSemMeasure.seq_second_size_lt c1 c2)
    have c2h := ih c2 s1' lt2 false r s2 n l1 cs bs t2
      (flattenHypsMid ev nerr rel2 ca.2 f1 f2 f3 f4 f5 pre
        (by rw [h2, hpc]; exact instYs) labs) (codeRvBounded_evaluate e1 hcb) hml2
    refine (flattenConclComposeW run cost1 f1 f2 f3 f4 f5 pre ?_ c2h).mono ?_
    · simp only [lenFlat, hpc, h2]; omega
    · rw [stackRvBudget]; simp only [e1, rvSize]; omega

theorem flattenCorrectIfW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F) (cmp : HolCmp)
    (reg : Nat) (ri : HolRegImm 64) (c1 c2 : HolProg 64)
    (ih : FlattenIHW Sc Sl Sr (.ite cmp reg ri c1 c2) s1) :
    FlattenPropW Sc Sl Sr (.ite cmp reg ri c1 c2) s1 := by
  rintro t res s2 n l cs bs t1 ⟨ev, nerr, rel, ca, inst, labs⟩ hcb hml
  have hml1 : maxLoopRv c1 ≤ Sl := by simp only [maxLoopRv] at hml; omega
  have hml2 : maxLoopRv c2 ≤ Sl := by simp only [maxLoopRv] at hml; omega
  rw [StackSemEvaluate.evaluate_ite] at ev
  simp only [StackProps.callArgs] at ca
  have err : ∀ {x : StackSemStateFiniteExact 64 C F},
      (some StackSemResult.error, x) = (res, s2) → False := fun e => by
    simp only [Prod.mk.injEq] at e; exact nerr e.1.symm
  split at ev
  swap; · exact (err ev).elim
  rename_i x y hx hy
  have rx : t1.regs reg = x := InstCorrect.regOfLookup rel hx
  have ry : regImm ri t1 = y := StateRel.stateRelGetVarImm ⟨rel, hy⟩
  rcases hc : wordSemWordCmp cmp x y with _ | b
  · rw [hc] at ev; exact (err ev).elim
  have hcmp : wordSemWordCmp cmp (t1.regs reg) (regImm ri t1) = some b := by rw [rx, ry, hc]
  have hneg : wordSemWordCmp (negateHOL cmp) (t1.regs reg) (regImm ri t1) = some (!b) := by
    rw [Prelude.wordCmpNegate, hcmp]; rfl
  have hbudg : stackRvBudget Sc Sl Sr (.ite cmp reg ri c1 c2) s1 =
      if b then stackRvBudget Sc Sl Sr c1 s1 else stackRvBudget Sc Sl Sr c2 s1 := by
    rw [stackRvBudget]; simp only [hx, hy, hc]; cases b <;> rfl
  have lt1 : MeasureLt c1 s1 (.ite cmp reg ri c1 c2) s1 :=
    .inr ⟨rfl, StackSemMeasure.if_first_size_lt cmp reg ri c1 c2⟩
  have lt2 : MeasureLt c2 s1 (.ite cmp reg ri c1 c2) s1 :=
    .inr ⟨rfl, StackSemMeasure.if_second_size_lt cmp reg ri c1 c2⟩
  have evb : StackSemEvaluate.evaluate (if b then c1 else c2, s1) = (res, s2) := by
    rw [hc] at ev; cases b <;> exact ev
  rcases h1 : flattenHOL false c1 n l cs bs with ⟨xs, nr1, l1⟩
  rcases h2 : flattenHOL false c2 n l1 cs bs with ⟨ys, nr2, l2⟩
  have unfold := (show flattenHOL t (.ite cmp reg ri c1 c2) n l cs bs =
      flattenHOL t (.ite cmp reg ri c1 c2) n l cs bs from rfl)
  conv at unfold => rhs; rw [flattenHOL]
  simp only [h1, h2] at unfold
  have nolab : ∀ (a : AsmWithLab HolCmp (HolRegImm 64) Basis.Pure.MlString.MlString),
      isLabelHOL (Line.labAsm a 0 [] 0 : LabLineHOL 64) = false := fun _ => rfl
  have hlenOf : ∀ (L : List (LabLineHOL 64)),
      appListAppend (flattenHOL t (.ite cmp reg ri c1 c2) n l cs bs).1 = L →
      ((appListAppend (flattenHOL t (.ite cmp reg ri c1 c2) n l cs bs).1).filter
        (fun x => !isLabelHOL x)).length = (L.filter (fun x => !isLabelHOL x)).length :=
    fun L h => by rw [h]
  split_ifs at unfold with k1 k2 k3 k4 k5
  · -- both branches `Skip`
    simp only [Bool.and_eq_true] at k1
    rw [isSkipEq k1.1, isSkipEq k1.2] at evb
    have : (if b then (StackLang.Prog.skip : HolProg 64) else .skip) = .skip := by
      cases b <;> rfl
    rw [this, StackSemEvaluate.evaluate_skip] at evb
    simp only [Prod.mk.injEq] at evb
    obtain ⟨rfl, rfl⟩ := evb
    exact flattenConclStayW rel (by rw [unfold]; simp [appListAppendList])
  · -- then-branch `Skip`
    have hflat : appListAppend (flattenHOL t (.ite cmp reg ri c1 c2) n l cs bs).1 =
        .labAsm (.jumpCmp cmp reg ri (.lab n l2)) 0 [] 0 :: (appListAppend ys ++
          [.label n l2 0]) := by
      rw [unfold]; simp [appListAppendAppend, appListAppendList]
    rw [hflat] at inst
    obtain ⟨fetch0, instRest⟩ := lineAt (nolab _) inst
    obtain ⟨instYs, instLab⟩ := codeInstalledAppendImp _ _ _ _ instRest
    obtain ⟨locL, -⟩ := labelAt instLab
    cases b
    · have step := fun c => (jumpCmpStep (b := false) c fetch0 hcmp)
      simp only [Bool.false_eq_true, if_false] at step
      have cstep : ∀ c, labRvCost { t1 with clock := c + 1 } ≤
          2 + labRvCost { t1 with pc := t1.pc + 1, clock := c } :=
        fun c => le_of_eq (labRvCost_jumpCmpStep_false c fetch0 hcmp)
      refine (flattenConclComposeW (runToPc step) (costToPc cstep) rfl rfl rfl rfl rfl
        (List.prefix_refl _) ?_
        (ih c2 s1 lt2 false res s2 n l1 cs bs { t1 with pc := t1.pc + 1 }
          ⟨evb, nerr, rel, ca.2, by rw [h2]; exact instYs, labs⟩ hcb hml2)).mono ?_
      · rw [hlenOf _ hflat, h2]; simp [List.filter_append, isLabelHOL]; omega
      · rw [hbudg]; simp only [Bool.false_eq_true, ↓reduceIte, rvSize]; omega
    · simp only [if_true] at evb
      rw [isSkipEq k2, StackSemEvaluate.evaluate_skip] at evb
      simp only [Prod.mk.injEq] at evb
      obtain ⟨rfl, rfl⟩ := evb
      have step := fun c => (jumpCmpStep (b := true) c fetch0 hcmp)
      simp only [if_true, locL] at step
      have cstep : ∀ c, labRvCost { t1 with clock := c + 1 } ≤
          2 + labRvCost { t1 with pc := t1.pc + 1 + ((appListAppend ys).filter
            (fun x => !isLabelHOL x)).length, clock := c } :=
        fun c => le_of_eq (labRvCost_jumpCmpStep_true c fetch0 hcmp locL)
      refine ⟨1, { t1 with pc := t1.pc + 1 + ((appListAppend ys).filter
          (fun x => !isLabelHOL x)).length }, runToPc step, fun ck1 => ?_, rfl,
        rfl, rfl, rfl, rfl, List.prefix_refl _, ?_, rel⟩
      · have h0 := costToPc cstep ck1
        simp only [rvSize] at *; omega
      · rw [hlenOf _ hflat]; simp [List.filter_append, isLabelHOL]; omega
  · -- else-branch `Skip`
    have hflat : appListAppend (flattenHOL t (.ite cmp reg ri c1 c2) n l cs bs).1 =
        .labAsm (.jumpCmp (negateHOL cmp) reg ri (.lab n l2)) 0 [] 0 :: (appListAppend xs ++
          [.label n l2 0]) := by
      rw [unfold]; simp [appListAppendAppend, appListAppendList]
    rw [hflat] at inst
    obtain ⟨fetch0, instRest⟩ := lineAt (nolab _) inst
    obtain ⟨instXs, instLab⟩ := codeInstalledAppendImp _ _ _ _ instRest
    obtain ⟨locL, -⟩ := labelAt instLab
    cases b
    · simp only [Bool.false_eq_true, if_false] at evb
      rw [isSkipEq k3, StackSemEvaluate.evaluate_skip] at evb
      simp only [Prod.mk.injEq] at evb
      obtain ⟨rfl, rfl⟩ := evb
      have step := fun c => (jumpCmpStep (b := true) c fetch0 hneg)
      simp only [if_true, locL] at step
      have cstep : ∀ c, labRvCost { t1 with clock := c + 1 } ≤
          2 + labRvCost { t1 with pc := t1.pc + 1 + ((appListAppend xs).filter
            (fun x => !isLabelHOL x)).length, clock := c } :=
        fun c => le_of_eq (labRvCost_jumpCmpStep_true c fetch0 hneg locL)
      refine ⟨1, { t1 with pc := t1.pc + 1 + ((appListAppend xs).filter
          (fun x => !isLabelHOL x)).length }, runToPc step, fun ck1 => ?_, rfl,
        rfl, rfl, rfl, rfl, List.prefix_refl _, ?_, rel⟩
      · have h0 := costToPc cstep ck1
        simp only [rvSize] at *; omega
      · rw [hlenOf _ hflat]; simp [List.filter_append, isLabelHOL]; omega
    · have step := fun c => (jumpCmpStep (b := false) c fetch0 hneg)
      simp only [Bool.false_eq_true, if_false] at step
      have cstep : ∀ c, labRvCost { t1 with clock := c + 1 } ≤
          2 + labRvCost { t1 with pc := t1.pc + 1, clock := c } :=
        fun c => le_of_eq (labRvCost_jumpCmpStep_false c fetch0 hneg)
      refine (flattenConclComposeW (runToPc step) (costToPc cstep) rfl rfl rfl rfl rfl
        (List.prefix_refl _) ?_
        (ih c1 s1 lt1 false res s2 n l cs bs { t1 with pc := t1.pc + 1 }
          ⟨evb, nerr, rel, ca.1, by rw [h1]; exact instXs, labs⟩ hcb hml1)).mono ?_
      · rw [hlenOf _ hflat, h1]; simp [List.filter_append, isLabelHOL]; omega
      · rw [hbudg]; simp only [↓reduceIte, rvSize]; omega
  · -- then-branch never returns
    have hflat : appListAppend (flattenHOL t (.ite cmp reg ri c1 c2) n l cs bs).1 =
        .labAsm (.jumpCmp (negateHOL cmp) reg ri (.lab n l2)) 0 [] 0 :: (appListAppend xs ++
          (.label n l2 0 :: appListAppend ys)) := by
      rw [unfold]; simp [appListAppendAppend, appListAppendList]
    rw [hflat] at inst
    obtain ⟨fetch0, instRest⟩ := lineAt (nolab _) inst
    obtain ⟨instXs, instLab⟩ := codeInstalledAppendImp _ _ _ _ instRest
    obtain ⟨locL, instYs⟩ := labelAt instLab
    cases b
    · have step := fun c => (jumpCmpStep (b := true) c fetch0 hneg)
      simp only [if_true, locL] at step
      have cstep : ∀ c, labRvCost { t1 with clock := c + 1 } ≤
          2 + labRvCost { t1 with pc := t1.pc + 1 + ((appListAppend xs).filter
            (fun x => !isLabelHOL x)).length, clock := c } :=
        fun c => le_of_eq (labRvCost_jumpCmpStep_true c fetch0 hneg locL)
      refine (flattenConclComposeW (runToPc step) (costToPc cstep) rfl rfl rfl rfl rfl
        (List.prefix_refl _) ?_
        (ih c2 s1 lt2 false res s2 n l1 cs bs _
          ⟨evb, nerr, rel, ca.2, by rw [h2]; exact instYs, labs⟩ hcb hml2)).mono ?_
      · rw [hlenOf _ hflat, h2]; simp [List.filter_append, isLabelHOL]; omega
      · rw [hbudg]; simp only [Bool.false_eq_true, ↓reduceIte, rvSize]; omega
    · have some_ := FlattenHelpers.noRetCorrect false c1 n l cs bs (by rw [h1]; exact k4) s1
      simp only [if_true] at evb
      rw [evb] at some_
      obtain ⟨x, rfl⟩ := Option.isSome_iff_exists.mp some_
      have step := fun c => (jumpCmpStep (b := false) c fetch0 hneg)
      simp only [Bool.false_eq_true, if_false] at step
      have cstep : ∀ c, labRvCost { t1 with clock := c + 1 } ≤
          2 + labRvCost { t1 with pc := t1.pc + 1, clock := c } :=
        fun c => le_of_eq (labRvCost_jumpCmpStep_false c fetch0 hneg)
      refine (flattenConclComposeSomeW (runToPc step) (costToPc cstep) rfl rfl rfl rfl rfl
        (List.prefix_refl _)
        (ih c1 s1 lt1 false (some x) s2 n l cs bs { t1 with pc := t1.pc + 1 }
          ⟨evb, nerr, rel, ca.1, by rw [h1]; exact instXs, labs⟩ hcb hml1)).mono ?_
      rw [hbudg]; simp only [↓reduceIte, rvSize]; omega
  · -- else-branch never returns
    have hflat : appListAppend (flattenHOL t (.ite cmp reg ri c1 c2) n l cs bs).1 =
        .labAsm (.jumpCmp cmp reg ri (.lab n l2)) 0 [] 0 :: (appListAppend ys ++
          (.label n l2 0 :: appListAppend xs)) := by
      rw [unfold]; simp [appListAppendAppend, appListAppendList]
    rw [hflat] at inst
    obtain ⟨fetch0, instRest⟩ := lineAt (nolab _) inst
    obtain ⟨instYs, instLab⟩ := codeInstalledAppendImp _ _ _ _ instRest
    obtain ⟨locL, instXs⟩ := labelAt instLab
    cases b
    · have some_ := FlattenHelpers.noRetCorrect false c2 n l1 cs bs (by rw [h2]; exact k5) s1
      simp only [Bool.false_eq_true, if_false] at evb
      rw [evb] at some_
      obtain ⟨x, rfl⟩ := Option.isSome_iff_exists.mp some_
      have step := fun c => (jumpCmpStep (b := false) c fetch0 hcmp)
      simp only [Bool.false_eq_true, if_false] at step
      have cstep : ∀ c, labRvCost { t1 with clock := c + 1 } ≤
          2 + labRvCost { t1 with pc := t1.pc + 1, clock := c } :=
        fun c => le_of_eq (labRvCost_jumpCmpStep_false c fetch0 hcmp)
      refine (flattenConclComposeSomeW (runToPc step) (costToPc cstep) rfl rfl rfl rfl rfl
        (List.prefix_refl _)
        (ih c2 s1 lt2 false (some x) s2 n l1 cs bs { t1 with pc := t1.pc + 1 }
          ⟨evb, nerr, rel, ca.2, by rw [h2]; exact instYs, labs⟩ hcb hml2)).mono ?_
      rw [hbudg]; simp only [Bool.false_eq_true, ↓reduceIte, rvSize]; omega
    · have step := fun c => (jumpCmpStep (b := true) c fetch0 hcmp)
      simp only [if_true, locL] at step
      have cstep : ∀ c, labRvCost { t1 with clock := c + 1 } ≤
          2 + labRvCost { t1 with pc := t1.pc + 1 + ((appListAppend ys).filter
            (fun x => !isLabelHOL x)).length, clock := c } :=
        fun c => le_of_eq (labRvCost_jumpCmpStep_true c fetch0 hcmp locL)
      refine (flattenConclComposeW (runToPc step) (costToPc cstep) rfl rfl rfl rfl rfl
        (List.prefix_refl _) ?_
        (ih c1 s1 lt1 false res s2 n l cs bs _
          ⟨evb, nerr, rel, ca.1, by rw [h1]; exact instXs, labs⟩ hcb hml1)).mono ?_
      · rw [hlenOf _ hflat, h1]; simp [List.filter_append, isLabelHOL]; omega
      · rw [hbudg]; simp only [↓reduceIte, rvSize]; omega
  · -- general shape with a join jump
    have hflat : appListAppend (flattenHOL t (.ite cmp reg ri c1 c2) n l cs bs).1 =
        .labAsm (.jumpCmp cmp reg ri (.lab n l2)) 0 [] 0 :: (appListAppend ys ++
          (.labAsm (.jump (.lab n (l2 + 1))) 0 [] 0 :: .label n l2 0 ::
            (appListAppend xs ++ [.label n (l2 + 1) 0]))) := by
      rw [unfold]; simp [appListAppendAppend, appListAppendList]
    rw [hflat] at inst
    obtain ⟨fetch0, instRest⟩ := lineAt (nolab _) inst
    obtain ⟨instYs, instRest2⟩ := codeInstalledAppendImp _ _ _ _ instRest
    obtain ⟨fetchJ, instRest3⟩ := lineAt (nolab _) instRest2
    obtain ⟨locL, instRest4⟩ := labelAt instRest3
    obtain ⟨instXs, instLab2⟩ := codeInstalledAppendImp _ _ _ _ instRest4
    obtain ⟨locL2, -⟩ := labelAt instLab2
    have total : ((appListAppend (flattenHOL t (.ite cmp reg ri c1 c2) n l cs bs).1).filter
        (fun x => !isLabelHOL x)).length =
        ((appListAppend ys).filter (fun x => !isLabelHOL x)).length +
          ((appListAppend xs).filter (fun x => !isLabelHOL x)).length + 2 := by
      rw [hflat]; simp [List.filter_append, isLabelHOL]; omega
    cases b
    · simp only [Bool.false_eq_true, if_false] at evb
      have step := fun c => (jumpCmpStep (b := false) c fetch0 hcmp)
      simp only [Bool.false_eq_true, if_false] at step
      have cstep : ∀ c, labRvCost { t1 with clock := c + 1 } ≤
          2 + labRvCost { t1 with pc := t1.pc + 1, clock := c } :=
        fun c => le_of_eq (labRvCost_jumpCmpStep_false c fetch0 hcmp)
      have c2h := ih c2 s1 lt2 false res s2 n l1 cs bs { t1 with pc := t1.pc + 1 }
        ⟨evb, nerr, rel, ca.2, by rw [h2]; exact instYs, labs⟩ hcb hml2
      cases res with
      | some x =>
        refine (flattenConclComposeSomeW (runToPc step) (costToPc cstep) rfl rfl rfl rfl rfl
          (List.prefix_refl _) c2h).mono ?_
        rw [hbudg]; simp only [Bool.false_eq_true, ↓reduceIte, rvSize]; omega
      | none =>
        obtain ⟨ck2, t3, run2, cost2, f1, f2, f3, f4, f5, pre2, hpc2, rel3⟩ :=
          flattenConclNoneW c2h
        rw [h2] at hpc2
        simp only at hpc2 f1 f2 f3 f4 f5 pre2
        have fetchJ3 : asmFetchAux t3.pc t3.code =
            some (.labAsm (.jump (.lab n (l2 + 1))) 0 [] 0) := by
          rw [hpc2]; exact asmFetchAuxSomeIsPrefix _ _ _ _ ⟨fetchJ, pre2⟩
        have locL23 := locToPcIsPrefix _ _ _ _ _ ⟨locL2, pre2⟩
        refine ⟨1 + ck2 + 1, { t3 with pc := t1.pc + 1 +
            ((appListAppend ys).filter (fun x => !isLabelHOL x)).length + 1 +
            ((appListAppend xs).filter (fun x => !isLabelHOL x)).length },
          fun ck1 => ?_, fun ck1 => ?_, f1, f2, f3, f4, f5, pre2, ?_, rel3⟩
        · rw [show t1.clock + (1 + ck2 + 1) + ck1 = t1.clock + 1 + (ck2 + (ck1 + 1)) by omega,
            runToPc step,
            show t1.clock + (ck2 + (ck1 + 1)) = t1.clock + ck2 + (ck1 + 1) by omega,
            run2, show t3.clock + (ck1 + 1) = (t3.clock + ck1) + 1 by omega,
            jumpStep (t3.clock + ck1) fetchJ3 locL23]
        · rw [show t1.clock + (1 + ck2 + 1) + ck1 = t1.clock + 1 + (ck2 + (ck1 + 1)) by omega]
          have hA := costToPc cstep (ck2 + (ck1 + 1))
          have hB := cost2 (ck1 + 1)
          have hC := labRvCost_jumpStep (t3.clock + ck1) fetchJ3 locL23
          rw [show t1.clock + (ck2 + (ck1 + 1)) = t1.clock + ck2 + (ck1 + 1) by omega] at hA
          rw [show t3.clock + (ck1 + 1) = (t3.clock + ck1) + 1 by omega] at hB
          rw [hC] at hB
          rw [hbudg]; simp only [Bool.false_eq_true, ↓reduceIte, rvSize]
          dsimp only at hA hB
          omega
        · simp only [total]; omega
    · simp only [if_true] at evb
      have step := fun c => (jumpCmpStep (b := true) c fetch0 hcmp)
      simp only [if_true, locL] at step
      have cstep : ∀ c, labRvCost { t1 with clock := c + 1 } ≤
          2 + labRvCost { t1 with pc := t1.pc + 1 + ((appListAppend ys).filter
            (fun x => !isLabelHOL x)).length + 1, clock := c } :=
        fun c => le_of_eq (labRvCost_jumpCmpStep_true c fetch0 hcmp locL)
      refine (flattenConclComposeW (runToPc step) (costToPc cstep) rfl rfl rfl rfl rfl
        (List.prefix_refl _) ?_
        (ih c1 s1 lt1 false res s2 n l cs bs _
          ⟨evb, nerr, rel, ca.1, by rw [h1]; exact instXs, labs⟩ hcb hml1)).mono ?_
      · rw [total, h1]; simp; omega
      · rw [hbudg]; simp only [↓reduceIte, rvSize]; omega

theorem loopReentryW {W : Nat} {body : HolProg 64}
    {s1' : StackSemStateFiniteExact 64 C F}
    {res : Option (StackSemResult 64)} {n l l1 : Nat} {cs bs : List Nat}
    {t1 : LabSem.State 64 C F}
    {xs : AppList (LabLineHOL 64)} {nr : Bool}
    (h1 : flattenHOL false body n (l + 2) (l :: cs) ((l + 1) :: bs) = (xs, nr, l1))
    (fetchJ : asmFetchAux (t1.pc + ((appListAppend xs).filter (fun x => !isLabelHOL x)).length)
      t1.code = some (.labAsm (.jump (.lab n l)) 0 [] 0))
    (hc : StackSemControl.contLoop res = true)
    (bh : FlattenConclW W body false res s1' n (l + 2) (l :: cs) ((l + 1) :: bs) t1) :
    ∃ (ck : Nat) (t2 : LabSem.State 64 C F),
      (∀ ck1, evaluate { t1 with clock := t1.clock + ck + ck1 } =
        evaluate { t2 with clock := t2.clock + ck1 }) ∧
      (∀ ck1, labRvCost { t1 with clock := t1.clock + ck + ck1 } ≤
        W + labRvCost { t2 with clock := t2.clock + ck1 }) ∧
      t2.lenReg = t1.lenReg ∧ t2.ptrReg = t1.ptrReg ∧ t2.len2Reg = t1.len2Reg ∧
      t2.ptr2Reg = t1.ptr2Reg ∧ t2.linkReg = t1.linkReg ∧ t1.code <+: t2.code ∧
      stateRel s1' t2 ∧
      asmFetchAux t2.pc t2.code = some (.labAsm (.jump (.lab n l)) 0 [] 0) := by
  cases res with
  | none =>
    obtain ⟨ck, t2, run, cost, f1, f2, f3, f4, f5, pre, hpc, rel2⟩ := flattenConclNoneW bh
    rw [h1] at hpc
    exact ⟨ck, t2, run, cost, f1, f2, f3, f4, f5, pre, rel2, by
      rw [hpc]; exact asmFetchAuxSomeIsPrefix _ _ _ _ ⟨fetchJ, pre⟩⟩
  | some x =>
    rcases x with _ | _ | _ | k | _ | _ | _ | _
    case «continue» =>
      simp only [StackSemControl.contLoop, decide_eq_true_eq] at hc
      subst hc
      obtain ⟨ck, t2, h⟩ := bh
      simp only [haltView, Option.map_some, resultView, findLabHOL,
        List.getElem?_cons_zero, Option.getD_some] at h
      obtain ⟨run, cost, f1, f2, f3, f4, f5, pre, rel2, inst2⟩ := h
      exact ⟨ck, t2, run, cost, f1, f2, f3, f4, f5, pre, rel2, fetchSingle rfl inst2⟩
    all_goals simp [StackSemControl.contLoop] at hc

theorem flattenCorrectLoopW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F)
    (body : HolProg 64) (ih : FlattenIHW Sc Sl Sr (.loop body) s1) :
    FlattenPropW Sc Sl Sr (.loop body) s1 := by
  rintro t r s2 n l cs bs t1 ⟨ev, nerr, rel, ca, inst, labs⟩ hcb hml
  have hrvb : rvSize body ≤ Sl := by simp only [maxLoopRv] at hml; omega
  have hmlb : maxLoopRv body ≤ Sl := by simp only [maxLoopRv] at hml; omega
  rw [StackSemEvaluate.evaluate_loop, StackSemEvaluateClock.fixClockEvaluate] at ev
  simp only [StackProps.callArgs] at ca
  have tf : flattenHOL t (.loop body) n l cs bs = flattenHOL false (.loop body) n l cs bs := by
    cases t
    · rfl
    · exact flattenTF (by simp [isSeqHOL])
  rcases h1 : flattenHOL false body n (l + 2) (l :: cs) ((l + 1) :: bs) with ⟨xs, nr1, l1⟩
  have hflat : appListAppend (flattenHOL t (.loop body) n l cs bs).1 =
      .label n l 0 :: (appListAppend xs ++
        [.labAsm (.jump (.lab n l)) 0 [] 0, .label n (l + 1) 0]) := by
    rw [tf, flattenHOL]; simp [h1, appListAppendAppend, appListAppendList]
  have total : ((appListAppend (flattenHOL t (.loop body) n l cs bs).1).filter
      (fun x => !isLabelHOL x)).length =
      ((appListAppend xs).filter (fun x => !isLabelHOL x)).length + 1 := by
    rw [hflat]; simp [List.filter_append, isLabelHOL]
  have inst0 := inst
  rw [hflat] at inst
  obtain ⟨locL, inst1⟩ := labelAt inst
  obtain ⟨instXs, instRest⟩ := codeInstalledAppendImp _ _ _ _ inst1
  obtain ⟨fetchJ, instRest2⟩ := lineAt rfl instRest
  obtain ⟨locL1, -⟩ := labelAt instRest2
  rcases e1 : StackSemEvaluate.evaluate (body, s1) with ⟨res, s1'⟩
  rw [e1] at ev
  simp only at ev
  have lt1 : MeasureLt body s1 (.loop body) s1 :=
    .inr ⟨rfl, StackSemMeasure.loop_body_size_lt body⟩
  have labs' : ∀ k ∈ (l :: cs) ++ ((l + 1) :: bs) ++ [0], (locToPc n k t1.code).isSome := by
    intro k hk
    by_cases e : k = l
    · subst e; simp [locL]
    by_cases e' : k = l + 1
    · subst e'; simp [locL1]
    apply labs k
    simp only [List.cons_append, List.mem_cons, List.mem_append] at hk ⊢
    tauto
  have nerrBody : res ≠ some .error := by
    rintro rfl
    simp [StackSemControl.contLoop, StackSemControl.exitLoop] at ev
    exact nerr ev.1.symm
  have bh := ih body s1 lt1 false res s1' n (l + 2) (l :: cs) ((l + 1) :: bs) t1
    ⟨e1, nerrBody, rel, ca, by rw [h1]; exact instXs, labs'⟩ hcb hmlb
  by_cases hc : StackSemControl.contLoop res = true
  · rw [if_pos hc] at ev
    obtain ⟨ck, t2, run, cost1, f1, f2, f3, f4, f5, pre, rel2, fetch2⟩ :=
      loopReentryW h1 fetchJ hc bh
    split_ifs at ev with hz
    · simp only [Prod.mk.injEq] at ev
      obtain ⟨rfl, rfl⟩ := ev
      refine ⟨ck, t2, run, fun ck1 => ?_, f1, f2, f3, f4, f5, pre, ?_, ?_⟩
      · have h0 := cost1 ck1
        rw [stackRvBudget]; simp only [e1, hc, ↓reduceIte, hz, ↓reduceDIte, rvSize]; omega
      · simp [StackSemStateOps.emptyEnv, relFfi rel2]
      · rw [relClock rel2]; exact hz
    · have clk2 : t2.clock ≠ 0 := by rw [relClock rel2]; exact hz
      have lt2 : MeasureLt (.loop body) (StackSemStateOps.decClock s1') (.loop body) s1 := by
        left
        have := StackSemEvaluateClock.evaluateClock _ _ _ _ e1
        simp only [StackSemStateOps.decClock]
        omega
      have locL2 := locToPcIsPrefix _ _ _ _ _ ⟨locL, pre⟩
      have rel3 : stateRel (StackSemStateOps.decClock s1')
          { t2 with pc := t1.pc, clock := t2.clock - 1 } := StateRel.stateRelDecClock rel2
      have lh := ih (.loop body) (StackSemStateOps.decClock s1') lt2 t r s2 n l cs bs
        { t2 with pc := t1.pc, clock := t2.clock - 1 }
        ⟨ev, nerr, rel3, by rw [f1, f2, f3, f4, f5]; exact ca,
          codeInstalledIsPrefix _ _ _ _ ⟨inst0, pre⟩,
          fun k hk => isSomeLocToPcPrefix ⟨labs k hk, pre⟩⟩
        (codeRvBounded_decClock (codeRvBounded_evaluate e1 hcb)) hml
      refine (flattenConclComposeW (ck := ck)
        (W1 := (stackRvBudget Sc Sl Sr body s1 + rvSize body) + 2)
        (t2 := { t2 with pc := t1.pc, clock := t2.clock - 1 })
        (fun ck1 => ?_) (fun ck1 => ?_) f1 f2 f3 f4 f5 pre rfl lh).mono ?_
      · rw [run, show t2.clock + ck1 = (t2.clock - 1 + ck1) + 1 by omega,
          jumpStep (t2.clock - 1 + ck1) fetch2 locL2]
      · have hA := cost1 ck1
        have hJ := labRvCost_jumpStep (t2.clock - 1 + ck1) fetch2 locL2
        rw [show t2.clock + ck1 = (t2.clock - 1 + ck1) + 1 by omega] at hA
        rw [hJ] at hA
        dsimp only
        omega
      · conv_rhs => rw [stackRvBudget]; simp only [e1, hc, ↓reduceIte, hz, ↓reduceDIte]
        simp only [rvSize]
        omega
  · rw [if_neg hc] at ev
    simp only [Prod.mk.injEq] at ev
    obtain ⟨rfl, rfl⟩ := ev
    have hW : stackRvBudget Sc Sl Sr body s1 + rvSize body ≤
        stackRvBudget Sc Sl Sr (.loop body) s1 + rvSize (.loop body) := by
      rw [stackRvBudget]; simp only [e1, hc, Bool.false_eq_true, ↓reduceIte, rvSize]; omega
    rcases res with _ | x
    · simp [StackSemControl.contLoop] at hc
    refine FlattenConclW.mono ?_ hW
    rcases x with v | v | k | k | v | _ | o | _
    · exact flattenConclResultW (h := bh) rfl (by cases v <;> rfl)
    · exact flattenConclResultW (h := bh) rfl (by cases v <;> rfl)
    · rcases k with _ | k
      · simp only [StackSemControl.exitLoop, if_true]
        obtain ⟨ck, t2, h⟩ := bh
        simp only [haltView, Option.map_some, resultView, findLabHOL,
          List.getElem?_cons_zero, Option.getD_some] at h
        obtain ⟨run, cost, f1, f2, f3, f4, f5, pre, -, hw⟩ := h
        obtain ⟨hpc, rel2⟩ := hw _ (locToPcIsPrefix _ _ _ _ _ ⟨locL1, pre⟩)
        refine ⟨ck, t2, run, cost, f1, f2, f3, f4, f5, pre, ?_, rel2⟩
        rw [← hpc, total]; omega
      · simp only [StackSemControl.exitLoop, Nat.add_one_ne_zero, if_false, Nat.add_sub_cancel]
        refine flattenConclResultW (h := bh) (by simp [haltView]) ?_
        simp [resultView, findLabHOL]
    · rcases k with _ | k
      · simp [StackSemControl.contLoop] at hc
      · simp only [StackSemControl.exitLoop, Nat.add_sub_cancel]
        refine flattenConclResultW (h := bh) (by simp [haltView]) ?_
        simp [resultView, findLabHOL]
    all_goals exact flattenConclResultW (h := bh) rfl (by simp [resultView])

end

end InitECandidate.Solver.RvBound
