import InitECandidate.Solver.RvBound.FlattenBasic

/-!
# RISC-V-weighted `flatten_correct`: leaf cases

Weighted counterparts of `Compiler/Flatten/Leaves.lean`.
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

theorem flattenCorrectSkipW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F) :
    FlattenPropW Sc Sl Sr (.skip : HolProg 64) s1 := by
  rintro t r s2 n l cs bs t1 ⟨ev, -, rel, -, -, -⟩ - -
  rw [StackSemEvaluate.evaluate_skip] at ev
  cases ev
  exact flattenConclStayW rel (by simp [flattenHOL, (appListAppend_thm .nil .nil []).2.1])

theorem flattenCorrectHaltW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F) (v : Nat) :
    FlattenPropW Sc Sl Sr (.halt v : HolProg 64) s1 := by
  rintro t r s2 n l cs bs t1 ⟨ev, nerr, rel, ca, inst, -⟩ - -
  rw [StackSemEvaluate.evaluate_halt] at ev
  have fetch : asmFetchAux t1.pc t1.code = some (.labAsm .halt 0 [] 0) :=
    fetchSingle rfl (by simpa [flattenHOL, appListAppendList] using inst)
  simp only [StackProps.callArgs] at ca
  split at ev
  · rename_i w hw
    simp only [Prod.mk.injEq] at ev
    obtain ⟨rfl, rfl⟩ := ev
    have hreg : t1.regs t1.ptrReg = w := by
      rw [← ca]; exact InstCorrect.regOfLookup rel hw
    refine ⟨1, { t1 with clock := t1.clock + 1 }, ?_, ?_, ?_⟩
    · rw [evaluate]
      simp only [Nat.add_one_ne_zero, if_false, asmFetch, fetch, hreg]
      cases w with
      | word value =>
        by_cases hv : value = 0#64
        · simp [haltWordView, hv]
        · simp [haltWordView, hv]
      | loc a b => simp [haltWordView]
    · rw [labRvCost]
      simp only [Nat.add_one_ne_zero, ↓reduceIte, asmFetch, fetch, hreg, stackRvBudget, rvSize]
      cases w <;> dsimp only <;> omega
    · simp [StackSemStateOps.emptyEnv, relFfi rel]
  · simp only [Prod.mk.injEq] at ev
    exact absurd ev.1.symm nerr

theorem flattenCorrectInstW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F)
    (i : HolInst 64) : FlattenPropW Sc Sl Sr (.inst i : HolProg 64) s1 := by
  rintro t r s2 n l cs bs t1 ⟨ev, nerr, rel, -, inst, -⟩ - -
  rw [StackSemEvaluate.evaluate_inst] at ev
  have fetch : asmFetchAux t1.pc t1.code = some (.asm (.asmi (.inst i)) [] 0) :=
    fetchSingle rfl (by simpa [flattenHOL, appListAppendList] using inst)
  split at ev
  · rename_i s1' hi
    simp only [Prod.mk.injEq] at ev
    obtain ⟨rfl, rfl⟩ := ev
    have rel2 := InstCorrect.instCorrect ⟨hi, rel⟩
    obtain ⟨cpc, ccode, cclock, -, -, -, -, -, cptr, clen, cptr2, clen2, clink⟩ :=
      asmInstConsts i t1
    have nf := InstCorrect.notFailed rel2
    refine ⟨1, incPc (asmInst i t1), fun ck1 => ?_, fun ck1 => ?_, ?_, ?_, ?_,
      ?_, ?_, ?_, ?_, rel2⟩
    · rw [evaluate]
      simp only [show t1.clock + 1 + ck1 ≠ 0 by omega, if_false, asmFetch, fetch,
        LabProps.asmInstWithClock, nf, Bool.false_eq_true]
      congr 1
      simp only [incPc, decClock, cclock, cpc]
      congr 1 <;> first | omega | exact nf.symm
    · rw [labRvCost]
      simp only [show t1.clock + 1 + ck1 ≠ 0 by omega, ↓reduceIte, asmFetch, fetch,
        LabProps.asmInstWithClock, nf, Bool.false_eq_true, stackRvBudget, rvSize, Nat.zero_add]
      have hst : incPc (decClock { asmInst i t1 with clock := t1.clock + 1 + ck1, failed := false }) =
          { incPc (asmInst i t1) with clock := (incPc (asmInst i t1)).clock + ck1 } := by
        simp only [incPc, decClock, cclock, cpc]
        congr 1 <;> first | omega | exact nf.symm
      rw [hst]
    all_goals simp [incPc, cptr, clen, cptr2, clen2, clink, ccode, cpc, flattenHOL,
      appListAppendList, isLabelHOL]
  · simp only [Prod.mk.injEq] at ev
    exact absurd ev.1.symm nerr

/-- `Tick` case: emits `.asm (.asmi (.inst .skip))` with `asmWeight = 0`! -/
theorem flattenCorrectTickW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F) :
    FlattenPropW Sc Sl Sr (.tick : HolProg 64) s1 := by
  rintro t r s2 n l cs bs t1 ⟨ev, nerr, rel, -, inst, -⟩ - -
  rw [StackSemEvaluate.evaluate_tick] at ev
  have fetch : asmFetchAux t1.pc t1.code = some (.asm (.asmi (.inst .skip)) [] 0) :=
    fetchSingle rfl (by simpa [flattenHOL, appListAppendList] using inst)
  have nf := InstCorrect.notFailed rel
  have clk := relClock rel
  split_ifs at ev with h0
  · simp only [Prod.mk.injEq] at ev
    obtain ⟨rfl, rfl⟩ := ev
    refine ⟨1, incPc t1, fun ck1 => ?_, fun ck1 => ?_, rfl, rfl, rfl, rfl, rfl,
      List.prefix_refl _, ?_, ?_⟩
    · rw [evaluate]
      simp only [show t1.clock + 1 + ck1 ≠ 0 by omega, if_false, asmFetch, fetch, asmInst, nf,
        Bool.false_eq_true]
      congr 1
      simp only [incPc, decClock]
      congr 1 <;> first | omega | exact nf.symm
    · rw [labRvCost]
      simp only [show t1.clock + 1 + ck1 ≠ 0 by omega, ↓reduceIte, asmFetch, fetch, asmInst, nf,
        Bool.false_eq_true, asmWeight, stackRvBudget, rvSize, Nat.zero_add]
      have hst : incPc (decClock { t1 with clock := t1.clock + 1 + ck1, failed := false }) =
          { incPc t1 with clock := (incPc t1).clock + ck1 } := by
        simp only [incPc, decClock]; congr 1 <;> first | omega | exact nf.symm
      rw [hst]
    · simp [incPc, StackSemStateOps.emptyEnv, relFfi rel]
    · simp [incPc]; omega
  · simp only [Prod.mk.injEq] at ev
    obtain ⟨rfl, rfl⟩ := ev
    refine ⟨0, incPc (decClock t1), fun ck1 => ?_, fun ck1 => ?_, rfl, rfl, rfl, rfl, rfl,
      List.prefix_refl _, ?_, StateRel.stateRelDecClock rel⟩
    · rw [evaluate]
      simp only [show t1.clock + 0 + ck1 ≠ 0 by omega, if_false, asmFetch, fetch, asmInst, nf,
        Bool.false_eq_true]
      congr 1
      simp only [incPc, decClock]
      congr 1 <;> first | omega | exact nf.symm
    · rw [labRvCost]
      simp only [show t1.clock + 0 + ck1 ≠ 0 by omega, ↓reduceIte, asmFetch, fetch, asmInst, nf,
        Bool.false_eq_true, asmWeight, stackRvBudget, rvSize, Nat.zero_add]
      have hst : incPc (decClock { t1 with clock := t1.clock + 0 + ck1, failed := false }) =
          { incPc (decClock t1) with clock := (incPc (decClock t1)).clock + ck1 } := by
        simp only [incPc, decClock]; congr 1 <;> first | omega | exact nf.symm
      rw [hst]
    · simp [incPc, decClock, flattenHOL, appListAppendList, isLabelHOL]

/-- Shared step of `Return` and `Raise`: register jump to a `Loc`, with RV cost `≤ 1`. -/
theorem jumpRegLocW {s : StackSemStateFiniteExact 64 C F}
    {t1 : LabSem.State 64 C F} {reg l1 l2 : Nat}
    (rel : stateRel s t1)
    (fetch : asmFetchAux t1.pc t1.code = some (.asm (.asmi (.jumpReg reg)) [] 0))
    (hreg : t1.regs reg = .loc l1 l2) :
    ∃ (ck : Nat) (t2 : LabSem.State 64 C F),
      (∀ ck1, evaluate { t1 with clock := t1.clock + ck + ck1 } =
        evaluate { t2 with clock := t2.clock + ck1 }) ∧
      (∀ ck1, labRvCost { t1 with clock := t1.clock + ck + ck1 } ≤
        1 + labRvCost { t2 with clock := t2.clock + ck1 }) ∧
      t2.lenReg = t1.lenReg ∧ t2.ptrReg = t1.ptrReg ∧ t2.len2Reg = t1.len2Reg ∧
      t2.ptr2Reg = t1.ptr2Reg ∧ t2.linkReg = t1.linkReg ∧ t1.code <+: t2.code ∧
      (∀ k, (sptLookup k s.code).isSome → (locToPc k 0 t2.code).isSome) ∧
      ∀ w, locToPc l1 l2 t2.code = some w → w = t2.pc ∧ stateRel s t2 := by
  cases hpc : locToPc l1 l2 t1.code with
  | none =>
    refine ⟨1, { t1 with clock := t1.clock + 1 }, fun ck1 => ?_, fun ck1 => ?_, rfl, rfl, rfl,
      rfl, rfl, List.prefix_refl _, fun k hk => codeLookupLocToPc rel k hk, ?_⟩
    · simp only [Nat.add_assoc]
    · simp only [Nat.add_assoc]; omega
    · intro w hw; simp [hpc] at hw
  | some pc =>
    refine ⟨1, updPc pc t1, fun ck1 => ?_, fun ck1 => ?_, rfl, rfl, rfl, rfl, rfl,
      List.prefix_refl _, codeLookupLocToPc rel, fun w hw => ?_⟩
    · rw [evaluate]
      simp only [show t1.clock + 1 + ck1 ≠ 0 by omega, if_false, asmFetch, fetch, hreg, hpc]
      congr 1; simp only [updPc, decClock]; congr 1; omega
    · rw [show t1.clock + 1 + ck1 = (t1.clock + ck1) + 1 by omega,
        labRvCost_jumpRegStep (t1.clock + ck1) fetch hreg hpc]
      exact le_rfl
    · simp only [updPc] at hw ⊢
      rw [hpc] at hw
      exact ⟨(Option.some.inj hw).symm, rel⟩

theorem flattenCorrectRetW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F) (v : Nat) :
    FlattenPropW Sc Sl Sr (.ret v : HolProg 64) s1 := by
  rintro t r s2 n l cs bs t1 ⟨ev, nerr, rel, -, inst, -⟩ - -
  rw [StackSemEvaluate.evaluate_ret] at ev
  have fetch : asmFetchAux t1.pc t1.code = some (.asm (.asmi (.jumpReg v)) [] 0) :=
    fetchSingle rfl (by simpa [flattenHOL, appListAppendList] using inst)
  split at ev
  · rename_i l1 l2 hv
    simp only [Prod.mk.injEq] at ev
    obtain ⟨rfl, rfl⟩ := ev
    obtain ⟨ck, t2, h⟩ := jumpRegLocW rel fetch (InstCorrect.regOfLookup rel hv)
    exact ⟨ck, t2, by simpa [haltView, resultView, stackRvBudget, rvSize] using h⟩
  · simp only [Prod.mk.injEq] at ev
    exact absurd ev.1.symm nerr

theorem flattenCorrectRaiseW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F) (v : Nat) :
    FlattenPropW Sc Sl Sr (.raise v : HolProg 64) s1 := by
  rintro t r s2 n l cs bs t1 ⟨ev, nerr, rel, -, inst, -⟩ - -
  rw [StackSemEvaluate.evaluate_raise] at ev
  have fetch : asmFetchAux t1.pc t1.code = some (.asm (.asmi (.jumpReg v)) [] 0) :=
    fetchSingle rfl (by simpa [flattenHOL, appListAppendList] using inst)
  split at ev
  · rename_i l1 l2 hv
    simp only [Prod.mk.injEq] at ev
    obtain ⟨rfl, rfl⟩ := ev
    obtain ⟨ck, t2, h⟩ := jumpRegLocW rel fetch (InstCorrect.regOfLookup rel hv)
    exact ⟨ck, t2, by simpa [haltView, resultView, stackRvBudget, rvSize] using h⟩
  · simp only [Prod.mk.injEq] at ev
    exact absurd ev.1.symm nerr

theorem flattenCorrectBreakW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F) (k : Nat) :
    FlattenPropW Sc Sl Sr (.break k : HolProg 64) s1 := by
  rintro t r s2 n l cs bs t1 ⟨ev, -, rel, -, inst, labs⟩ - -
  rw [StackSemEvaluate.evaluate_break] at ev
  simp only [Prod.mk.injEq] at ev
  obtain ⟨rfl, rfl⟩ := ev
  have fetch : asmFetchAux t1.pc t1.code =
      some (.labAsm (.jump (.lab n (findLabHOL k bs))) 0 [] 0) :=
    fetchSingle rfl (by simpa [flattenHOL, appListAppendList] using inst)
  have some_ : (locToPc n (findLabHOL k bs) t1.code).isSome := by
    by_cases hm : findLabHOL k bs ∈ bs
    · exact labs _ (by simp [hm])
    · rw [notMemFindLabImp bs k hm]; exact labs 0 (by simp)
  obtain ⟨pc, hpc⟩ := Option.isSome_iff_exists.mp some_
  refine ⟨1, updPc pc t1, fun ck1 => ?_, fun ck1 => ?_, rfl, rfl, rfl, rfl, rfl,
    List.prefix_refl _, codeLookupLocToPc rel, fun w hw => ?_⟩
  · rw [evaluate]
    simp only [show t1.clock + 1 + ck1 ≠ 0 by omega, if_false, asmFetch, fetch, getPcValue, hpc]
    congr 1; simp only [updPc, decClock]; congr 1; omega
  · rw [show t1.clock + 1 + ck1 = (t1.clock + ck1) + 1 by omega,
      labRvCost_jumpStep (t1.clock + ck1) fetch hpc]
    simp only [stackRvBudget, rvSize, updPc]; omega
  · simp only [updPc] at hw ⊢
    rw [hpc] at hw
    exact ⟨(Option.some.inj hw).symm, rel⟩

theorem flattenCorrectLocValueW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F)
    (reg l1 l2 : Nat) : FlattenPropW Sc Sl Sr (.locValue reg l1 l2 : HolProg 64) s1 := by
  rintro t r s2 n l cs bs t1 ⟨ev, nerr, rel, -, inst, -⟩ - -
  rw [StackSemEvaluate.evaluate_locValue] at ev
  have fetch : asmFetchAux t1.pc t1.code =
      some (.labAsm (.locValue reg (.lab l1 l2)) 0 [] 0) :=
    fetchSingle rfl (by simpa [flattenHOL, appListAppendList] using inst)
  split_ifs at ev with check
  · simp only [Prod.mk.injEq] at ev
    obtain ⟨rfl, rfl⟩ := ev
    obtain ⟨pc, hpc⟩ := StateRel.locCheckImpLocToPc ⟨check, rel⟩
    refine ⟨1, incPc (updReg reg (.loc l1 l2) t1), fun ck1 => ?_, fun ck1 => ?_,
      rfl, rfl, rfl, rfl, rfl, List.prefix_refl _, ?_, StateRel.setVarUpdReg rel⟩
    · rw [evaluate]
      simp only [show t1.clock + 1 + ck1 ≠ 0 by omega, if_false, asmFetch, fetch, getPcValue,
        hpc, reduceCtorEq]
      congr 1; simp only [incPc, decClock, updReg, labToLoc]; congr 1; omega
    · rw [show t1.clock + 1 + ck1 = (t1.clock + ck1) + 1 by omega,
        labRvCost_locValueStep (t1.clock + ck1) fetch hpc]
      simp only [stackRvBudget, rvSize, incPc, updReg]; omega
    · simp [incPc, updReg, flattenHOL, appListAppendList, isLabelHOL]
  · simp only [Prod.mk.injEq] at ev
    exact absurd ev.1.symm nerr

theorem flattenCorrectCodeBufferWriteW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F)
    (r1 r2 : Nat) : FlattenPropW Sc Sl Sr (.codeBufferWrite r1 r2 : HolProg 64) s1 := by
  rintro t r s2 n l cs bs t1 ⟨ev, nerr, rel, -, inst, -⟩ - -
  rw [StackSemEvaluate.evaluate_codeBufferWrite] at ev
  have fetch : asmFetchAux t1.pc t1.code = some (.asm (.cbw r1 r2) [] 0) :=
    fetchSingle rfl (by simpa [flattenHOL, appListAppendList] using inst)
  have cbEq : s1.codeBuffer = t1.codeBuffer := rel.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
  split at ev
  · rename_i w1 w2 h1 h2
    split at ev
    · rename_i cb hcb
      simp only [Prod.mk.injEq] at ev
      obtain ⟨rfl, rfl⟩ := ev
      refine ⟨1, incPc { t1 with codeBuffer := cb },
        fun ck1 => ?_, fun ck1 => ?_, rfl, rfl, rfl, rfl, rfl, List.prefix_refl _, ?_,
        stateRelWithCodeBuffer rel cb⟩
      · rw [evaluate]
        simp only [show t1.clock + 1 + ck1 ≠ 0 by omega, if_false, asmFetch, fetch,
          InstCorrect.regOfLookup rel h1, InstCorrect.regOfLookup rel h2, ← cbEq, hcb]
        congr 1; simp only [incPc, decClock]; congr 1; omega
      · rw [labRvCost]
        simp only [show t1.clock + 1 + ck1 ≠ 0 by omega, ↓reduceIte, asmFetch, fetch,
          InstCorrect.regOfLookup rel h1, InstCorrect.regOfLookup rel h2, ← cbEq, hcb,
          stackRvBudget, rvSize, Nat.zero_add]
        have hst : incPc (decClock { { t1 with clock := t1.clock + 1 + ck1 } with codeBuffer := cb }) =
            { incPc { t1 with codeBuffer := cb } with clock := t1.clock + ck1 } := by
          simp only [incPc, decClock]; congr 1; omega
        rw [hst]; exact le_rfl
      · simp [incPc, flattenHOL, appListAppendList, isLabelHOL]
    · simp only [Prod.mk.injEq] at ev
      exact absurd ev.1.symm nerr
  · simp only [Prod.mk.injEq] at ev
    exact absurd ev.1.symm nerr

theorem flattenCorrectContinueW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F) (k : Nat) :
    FlattenPropW Sc Sl Sr (.continue k : HolProg 64) s1 := by
  rintro t r s2 n l cs bs t1 ⟨ev, -, rel, -, inst, -⟩ - -
  rw [StackSemEvaluate.evaluate_continue] at ev
  simp only [Prod.mk.injEq] at ev
  obtain ⟨rfl, rfl⟩ := ev
  refine ⟨0, t1, fun ck1 => rfl, fun ck1 => by simp, rfl, rfl, rfl, rfl, rfl, List.prefix_refl _,
    rel, ?_⟩
  simpa [flattenHOL, appListAppendList] using inst

theorem guardedW {Sc Sl Sr : Nat} {prog : HolProg 64} {s1 : StackSemStateFiniteExact 64 C F}
    (h : ∀ (t : LabSem.State 64 C F), stateRel s1 t →
      (StackSemEvaluate.evaluate (prog, s1)).1 = some .error) :
    FlattenPropW Sc Sl Sr prog s1 := by
  rintro t r s2 n l cs bs t1 ⟨ev, nerr, rel, -⟩ - -
  have := h t1 rel
  rw [ev] at this
  exact absurd this nerr

theorem flattenCorrectAllocW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F) (k : Nat) :
    FlattenPropW Sc Sl Sr (.alloc k : HolProg 64) s1 :=
  guardedW fun _ rel => by rw [StackSemEvaluate.evaluate_alloc]; simp [(relNoStack rel).2.2]

theorem flattenCorrectStoreConstsW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F)
    (a b : Nat) (stub : Option Nat) :
    FlattenPropW Sc Sl Sr (.storeConsts a b stub : HolProg 64) s1 :=
  guardedW fun _ rel => by rw [StackSemEvaluate.evaluate_storeConsts]; simp [(relNoStack rel).2.1]

theorem flattenCorrectGetW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F) (v : Nat)
    (name : StoreName) : FlattenPropW Sc Sl Sr (.get v name : HolProg 64) s1 :=
  guardedW fun _ rel => by rw [StackSemEvaluate.evaluate_get]; simp [(relNoStack rel).2.1]

theorem flattenCorrectSetW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F) (v : Nat)
    (name : StoreName) : FlattenPropW Sc Sl Sr (.set name v : HolProg 64) s1 :=
  guardedW fun _ rel => by rw [StackSemEvaluate.evaluate_set]; simp [(relNoStack rel).2.1]

theorem flattenCorrectOpCurrHeapW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F)
    (op : HolBinop) (v src : Nat) :
    FlattenPropW Sc Sl Sr (.opCurrHeap op v src : HolProg 64) s1 :=
  guardedW fun _ rel => by rw [StackSemEvaluate.evaluate_opCurrHeap]; simp [(relNoStack rel).2.1]

theorem flattenCorrectStackAllocW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F) (k : Nat) :
    FlattenPropW Sc Sl Sr (.stackAlloc k : HolProg 64) s1 :=
  guardedW fun _ rel => by rw [StackSemEvaluate.evaluate_stackAlloc]; simp [(relNoStack rel).1]

theorem flattenCorrectStackFreeW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F) (k : Nat) :
    FlattenPropW Sc Sl Sr (.stackFree k : HolProg 64) s1 :=
  guardedW fun _ rel => by rw [StackSemEvaluate.evaluate_stackFree]; simp [(relNoStack rel).1]

theorem flattenCorrectStackLoadW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F)
    (r k : Nat) : FlattenPropW Sc Sl Sr (.stackLoad r k : HolProg 64) s1 :=
  guardedW fun _ rel => by rw [StackSemEvaluate.evaluate_stackLoad]; simp [(relNoStack rel).1]

theorem flattenCorrectStackLoadAnyW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F)
    (r rn : Nat) : FlattenPropW Sc Sl Sr (.stackLoadAny r rn : HolProg 64) s1 :=
  guardedW fun _ rel => by rw [StackSemEvaluate.evaluate_stackLoadAny]; simp [(relNoStack rel).1]

theorem flattenCorrectStackStoreW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F)
    (r k : Nat) : FlattenPropW Sc Sl Sr (.stackStore r k : HolProg 64) s1 :=
  guardedW fun _ rel => by rw [StackSemEvaluate.evaluate_stackStore]; simp [(relNoStack rel).1]

theorem flattenCorrectStackStoreAnyW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F)
    (r rn : Nat) : FlattenPropW Sc Sl Sr (.stackStoreAny r rn : HolProg 64) s1 :=
  guardedW fun _ rel => by rw [StackSemEvaluate.evaluate_stackStoreAny]; simp [(relNoStack rel).1]

theorem flattenCorrectStackGetSizeW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F)
    (r : Nat) : FlattenPropW Sc Sl Sr (.stackGetSize r : HolProg 64) s1 :=
  guardedW fun _ rel => by rw [StackSemEvaluate.evaluate_stackGetSize]; simp [(relNoStack rel).1]

theorem flattenCorrectStackSetSizeW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F)
    (r : Nat) : FlattenPropW Sc Sl Sr (.stackSetSize r : HolProg 64) s1 :=
  guardedW fun _ rel => by rw [StackSemEvaluate.evaluate_stackSetSize]; simp [(relNoStack rel).1]

theorem flattenCorrectBitmapLoadW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F)
    (r v : Nat) : FlattenPropW Sc Sl Sr (.bitmapLoad r v : HolProg 64) s1 :=
  guardedW fun _ rel => by rw [StackSemEvaluate.evaluate_bitmapLoad]; simp [(relNoStack rel).1]

theorem flattenCorrectDataBufferWriteW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F)
    (r1 r2 : Nat) : FlattenPropW Sc Sl Sr (.dataBufferWrite r1 r2 : HolProg 64) s1 :=
  guardedW fun _ rel => by rw [StackSemEvaluate.evaluate_dataBufferWrite]; simp [(relNoStack rel).1]

end

end InitECandidate.Solver.RvBound
