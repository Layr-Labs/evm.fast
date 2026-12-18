import InitECandidate.Solver.RvBound.FlattenControl
import InitECandidate.Solver.RvBound.FlattenCall
import InitECandidate.Solver.RvBound.FlattenFfi
import InitECandidate.Solver.RvBound.LabFilter
import Flapjack.Compiler.Backend.StackToLab.Proofs.FlattenSemantics

/-!
# RISC-V-weighted `flatten_correct`: induction and entry-call semantics

Assembles the constructor cases of `Flatten{Leaves,Control,Call,Ffi}.lean` by well-founded
induction on `measureLtWf`, proves `flattenCallCorrect_rvBounded` and
`stackCall_labHalt_rvBounded`: a halting `StackSem` entry call of `start` from clock `k` is
matched by a halting `LabSem` run with `labRvCost ≤ stackRvBudget Sc Sl Sr (.call none (.inl start) none) { s1 with clock := k } + Sc`.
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
open Flapjack.Compiler.Backend.StackToLab.Proofs.FlattenCallCorrect
open Flapjack.Compiler.Backend.StackToLab.Proofs.FlattenSemantics

section
variable {C F : Type}

theorem flattenPropWOfIH (Sc Sl Sr : Nat) (prog : HolProg 64)
    (s1 : StackSemStateFiniteExact 64 C F) (ih : FlattenIHW Sc Sl Sr prog s1) :
    FlattenPropW Sc Sl Sr prog s1 := by
  cases prog with
  | skip => exact flattenCorrectSkipW Sc Sl Sr s1
  | inst i => exact flattenCorrectInstW Sc Sl Sr s1 i
  | get v name => exact flattenCorrectGetW Sc Sl Sr s1 v name
  | set name v => exact flattenCorrectSetW Sc Sl Sr s1 v name
  | opCurrHeap op v src => exact flattenCorrectOpCurrHeapW Sc Sl Sr s1 op v src
  | call ret dest handler =>
    rcases ret with _ | ⟨rp, link, l1, l2⟩
    · exact flattenCorrectCallTailW Sc Sl Sr s1 dest handler ih
    · exact flattenCorrectCallRetW Sc Sl Sr s1 rp link l1 l2 dest handler ih
  | seq c1 c2 => exact flattenCorrectSeqW Sc Sl Sr s1 c1 c2 ih
  | ite cmp reg ri c1 c2 => exact flattenCorrectIfW Sc Sl Sr s1 cmp reg ri c1 c2 ih
  | loop body => exact flattenCorrectLoopW Sc Sl Sr s1 body ih
  | jumpLower r1 r2 dest => exact flattenCorrectJumpLowerW Sc Sl Sr s1 r1 r2 dest ih
  | alloc k => exact flattenCorrectAllocW Sc Sl Sr s1 k
  | storeConsts a b stub => exact flattenCorrectStoreConstsW Sc Sl Sr s1 a b stub
  | raise v => exact flattenCorrectRaiseW Sc Sl Sr s1 v
  | ret v => exact flattenCorrectRetW Sc Sl Sr s1 v
  | «break» k => exact flattenCorrectBreakW Sc Sl Sr s1 k
  | «continue» k => exact flattenCorrectContinueW Sc Sl Sr s1 k
  | ffi f ptr len ptr2 len2 ret => exact flattenCorrectFfiW Sc Sl Sr s1 f ptr len ptr2 len2 ret
  | tick => exact flattenCorrectTickW Sc Sl Sr s1
  | locValue reg l1 l2 => exact flattenCorrectLocValueW Sc Sl Sr s1 reg l1 l2
  | install ptr len dptr dlen ret =>
    exact flattenCorrectInstallW Sc Sl Sr s1 ptr len dptr dlen ret
  | shMemOp op reg addr =>
    rcases addr with ⟨a, w⟩
    exact flattenCorrectShMemOpW Sc Sl Sr s1 op reg a w
  | codeBufferWrite r1 r2 => exact flattenCorrectCodeBufferWriteW Sc Sl Sr s1 r1 r2
  | dataBufferWrite r1 r2 => exact flattenCorrectDataBufferWriteW Sc Sl Sr s1 r1 r2
  | rawCall dest => exact flattenCorrectRawCallW Sc Sl Sr s1 dest ih
  | stackAlloc k => exact flattenCorrectStackAllocW Sc Sl Sr s1 k
  | stackFree k => exact flattenCorrectStackFreeW Sc Sl Sr s1 k
  | stackStore r k => exact flattenCorrectStackStoreW Sc Sl Sr s1 r k
  | stackStoreAny r rn => exact flattenCorrectStackStoreAnyW Sc Sl Sr s1 r rn
  | stackLoad r k => exact flattenCorrectStackLoadW Sc Sl Sr s1 r k
  | stackLoadAny r rn => exact flattenCorrectStackLoadAnyW Sc Sl Sr s1 r rn
  | stackGetSize r => exact flattenCorrectStackGetSizeW Sc Sl Sr s1 r
  | stackSetSize r => exact flattenCorrectStackSetSizeW Sc Sl Sr s1 r
  | bitmapLoad r v => exact flattenCorrectBitmapLoadW Sc Sl Sr s1 r v
  | halt v => exact flattenCorrectHaltW Sc Sl Sr s1 v

theorem flattenPropWAll (Sc Sl Sr : Nat) (prog : HolProg 64)
    (s1 : StackSemStateFiniteExact 64 C F) : FlattenPropW Sc Sl Sr prog s1 :=
  (measureLtWf.induction (C := fun a => FlattenPropW Sc Sl Sr a.1 a.2) (prog, s1)
    fun a ih => flattenPropWOfIH Sc Sl Sr a.1 a.2 fun p' s' h => ih (p', s') h :)

/-- Weighted `flatten_call_correct`: bounds `labRvCost` of the matching LabSem run by
`stackRvBudget Sc Sl Sr (.call none (.inl start) none) s1 + Sc`. -/
theorem flattenCallCorrect_rvBounded {Sc Sl Sr start : Nat}
    {s1 s2 : StackSemStateFiniteExact 64 C F} {res : Option (StackSemResult 64)}
    {t1 : LabSem.State 64 C F} :
    StackSemEvaluate.evaluate ((.call none (.inl start) none : HolProg 64), s1) = (res, s2) ∧
    stateRel s1 t1 ∧
    locToPc start 0 t1.code = some t1.pc ∧
    res ≠ some .error ∧
    (res ≠ some .timeOut →
      (∃ w : BitVec 64, res = some (.halt (.word w))) ∨
      (∃ f, res = some (.finalFFI f)) ∨
      (∃ n, res = some (.result (.loc n 0)) ∧
        ∀ s : StackSemStateFiniteExact 64 C F, sptSubspt s1.code s.code ∧ s.clock ≠ 0 →
          ∃ t, StackSemEvaluate.evaluate ((.call none (.inl n) none : HolProg 64), s) =
              (some (.halt (.word 0)), t) ∧
            t.ffi = s.ffi ∧ t.clock = s.clock - 1)) →
    CodeRvBounded Sc Sl Sr s1 →
    ∃ (ck : Nat) (r2 : MachineResult) (t2 : LabSem.State 64 C F),
      evaluate { t1 with clock := t1.clock - 1 + ck } = (r2, t2) ∧
      labRvCost { t1 with clock := t1.clock - 1 + ck } ≤
        stackRvBudget Sc Sl Sr (.call none (.inl start) none) s1 + Sc ∧
      (∀ f, res = some (.finalFFI f) → r2 = .halt (.ffiOutcome f)) ∧
      (∀ w, res = some (.halt w) → r2 =
        match w with
        | .word w => if w = 0 then .halt .success else .halt .resourceLimitHit
        | _ => .error) ∧
      (∀ n, res = some (.result (.loc n 0)) → r2 = .halt .success) ∧
      t2.ffi = s2.ffi ∧
      r2 ≠ .error ∧ (res = some .timeOut → r2 = .timeOut) := by
  rintro ⟨ev, rel, hpc, nerr, hres⟩ hcb
  have clk := relClock rel
  obtain ⟨prog, hlook, ⟨h0, rfl, rfl⟩ | ⟨h0, x, rfl, hbad, e2⟩⟩ := callNoneInlCases ev nerr
  · refine ⟨0, .timeOut, { t1 with clock := t1.clock - 1 + 0 }, ?_, ?_, by simp,
      by simp, by simp, ?_, by simp, fun _ => rfl⟩
    · rw [evaluate, if_pos (by simp; omega)]
    · rw [labRvCost_clock_zero _ (by simp; omega)]; exact Nat.zero_le _
    · simp [StackSemStateOps.emptyEnv, relFfi rel]
  obtain ⟨caP, pc', instP, entry⟩ := relCode rel hlook
  rw [hpc] at entry
  cases entry
  have rel' : stateRel (StackSemStateOps.decClock s1) { t1 with clock := t1.clock - 1 } :=
    StateRel.stateRelDecClock rel
  have nx : x ≠ .error := fun h => nerr (by rw [h])
  obtain ⟨hrvP, hmlP, hrSrP⟩ := hcb.1 start prog hlook
  have hrvBound : rvSize prog ≤ callDestWeight Sc Sr (.inl start) := by
    simp only [callDestWeight]
    split_ifs with heq
    · exact hrSrP heq
    · exact hrvP
  have hbudgTop : stackRvBudget Sc Sl Sr (.call none (.inl start) none) s1 =
      callDestWeight Sc Sr (.inl start) +
        stackRvBudget Sc Sl Sr prog (StackSemStateOps.decClock s1) := by
    rw [stackRvBudget]
    simp only [StackSemControl.findCode, hlook, h0, ↓reduceDIte]
  obtain ⟨ck, t2, h⟩ := flattenPropWAll Sc Sl Sr prog (StackSemStateOps.decClock s1) true
    (some x) s2 start (StackAlloc.nextLabHOL prog 2) [] [] { t1 with clock := t1.clock - 1 }
    ⟨e2, nerr, rel', caP, instP, by simp [hpc]⟩ (codeRvBounded_decClock hcb) hmlP
  have hW1 : stackRvBudget Sc Sl Sr prog (StackSemStateOps.decClock s1) + rvSize prog ≤
      stackRvBudget Sc Sl Sr (.call none (.inl start) none) s1 := by
    rw [hbudgTop]; omega
  rcases x with v | v | k | k | v | _ | f | _
  · obtain ⟨w, hw⟩ | ⟨f, hf⟩ | ⟨n, hn, hh⟩ := hres (by simp)
    · simp at hw
    · simp at hf
    simp only [Option.some.injEq, StackSemResult.result.injEq] at hn
    subst hn
    simp only [haltView, Option.map_some, resultView] at h
    obtain ⟨run, cost1, -, -, -, -, -, -, hcover, hw⟩ := h
    have hsub : sptSubspt s1.code s2.code := by
      simpa [StackSemStateOps.decClock] using
        (StackProps.EvaluateMono.evaluateMono _ _ _ _ e2).2
    obtain ⟨t, evh, tffi, tclk⟩ := hh { s2 with clock := s2.clock + 1 } ⟨hsub, by simp⟩
    obtain ⟨prog2, hlook2, ⟨h0', -⟩ | ⟨-, x2, hx2, -, e3⟩⟩ := callNoneInlCases evh (by simp)
    · simp at h0'
    simp only [Option.some.injEq] at hx2
    subst hx2
    have hdc : StackSemStateOps.decClock { s2 with clock := s2.clock + 1 } = s2 := by
      simp [StackSemStateOps.decClock]
    rw [hdc] at e3
    simp only at hlook2
    obtain ⟨w, hw'⟩ := Option.isSome_iff_exists.mp (hcover n (by simp [hlook2]))
    obtain ⟨rfl, rel2⟩ := hw w hw'
    obtain ⟨caP2, pc2, instP2, entry2⟩ := relCode rel2 hlook2
    rw [hw'] at entry2
    cases entry2
    have hcb2 : CodeRvBounded Sc Sl Sr s2 := codeRvBounded_evaluate e2 (codeRvBounded_decClock hcb)
    obtain ⟨hrv2, hml2, -⟩ := hcb2.1 n prog2 hlook2
    obtain ⟨ck', t3, h3⟩ := flattenPropWAll Sc Sl Sr prog2 s2 true (some (.halt (.word 0))) t n
      (StackAlloc.nextLabHOL prog2 2) [] [] t2 ⟨e3, by simp, rel2, caP2, instP2, by simp [hw']⟩
      hcb2 hml2
    simp only [haltView, haltWordView, if_true] at h3
    have tclk' : t.clock = s2.clock := by simpa using tclk
    have hb2zero : stackRvBudget Sc Sl Sr prog2 s2 = 0 :=
      stackRvBudget_eq_zero_of_clock_eq Sc Sl Sr prog2 s2 _ t e3 (by simp) (by simp) tclk'
    refine ⟨ck + ck', .halt .success, t3, ?_, ?_, by simp, by simp, fun _ _ => rfl, ?_,
      by simp, by simp⟩
    · have r1 := run ck'
      rw [show t1.clock - 1 + (ck + ck') = t1.clock - 1 + ck + ck' by omega, r1]
      exact h3.1
    · rw [show t1.clock - 1 + (ck + ck') = t1.clock - 1 + ck + ck' by omega]
      have c1 := cost1 ck'
      have c2 := h3.2.1
      rw [hb2zero, Nat.zero_add] at c2
      omega
    · rw [h3.2.2, tffi]
  · rcases hres (by simp) with ⟨w, hw⟩ | ⟨f, hf⟩ | ⟨n, hn, -⟩
    · simp at hw
    · simp at hf
    · simp at hn
  · simp [StackSemControl.badFunReturn] at hbad
  · simp [StackSemControl.badFunReturn] at hbad
  · obtain ⟨w, hw⟩ | ⟨f, hf⟩ | ⟨n, hn, -⟩ := hres (by simp)
    · simp only [Option.some.injEq, StackSemResult.halt.injEq] at hw
      subst hw
      simp only [haltView] at h
      refine ⟨ck, haltWordView (.word w), t2, h.1, by omega, by simp, ?_, by simp, h.2.2, ?_,
        by simp⟩
      · intro w' hw'
        simp only [Option.some.injEq, StackSemResult.halt.injEq] at hw'
        subst hw'; rfl
      · simp only [haltWordView]; split <;> simp
    · simp at hf
    · simp at hn
  · simp only [haltView, Option.map_some, resultView] at h
    obtain ⟨run, cost1, -, -, -, -, -, -, hffi, hclk⟩ := h
    refine ⟨ck, .timeOut, { t2 with clock := t2.clock + 0 }, ?_, ?_, by simp, by simp,
      by simp, hffi, by simp, fun _ => rfl⟩
    · have r0 := run 0; simp only [Nat.add_zero] at r0 ⊢
      rw [r0, evaluate, if_pos (by simp [hclk])]
    · have c0 := cost1 0; simp only [Nat.add_zero] at c0 ⊢
      rw [labRvCost_clock_zero _ hclk, Nat.add_zero] at c0
      omega
  · simp only [haltView] at h
    have hf2 : ∀ f', (some (.finalFFI f) : Option (StackSemResult 64)) = some (.finalFFI f') →
        MachineResult.halt (.ffiOutcome f) = .halt (.ffiOutcome f') := by
      intro f' hf'; simp only [Option.some.injEq, StackSemResult.finalFFI.injEq] at hf'; rw [hf']
    exact ⟨ck, _, t2, h.1, by omega, hf2, by simp, by simp, h.2.2, by simp, by simp⟩
  · exact (nx rfl).elim

/-- **Halting StackSem entry run → halting LabSem run with bounded `labRvCost`.** -/
theorem stackCall_labHalt_rvBounded {Sc Sl Sr start : Nat}
    {s1 : StackSemStateFiniteExact 64 C F}
    {t : LabSem.State 64 C F}
    (halt : haltAssum C F s1.code) (rel : stateRel s1 t)
    (hpc : locToPc start 0 t.code = some t.pc) (hcb : CodeRvBounded Sc Sl Sr s1)
    (k : Nat) (res : Option (StackSemResult 64)) (s2 : StackSemStateFiniteExact 64 C F)
    (hev : StackSemEvaluate.evaluate ((.call none (.inl start) none : HolProg 64),
      { s1 with clock := k }) = (res, s2))
    (o : HolOutcome) (hres : stackEntryClass res = .CompleteResult o) :
    ∃ (ck : Nat) (t3 : LabSem.State 64 C F),
      evaluate { t with clock := k - 1 + ck } = (.halt o, t3) ∧
      labRvCost { t with clock := k - 1 + ck } ≤
        stackRvBudget Sc Sl Sr (.call none (.inl start) none) { s1 with clock := k } + Sc ∧
      t3.ffi = s2.ffi := by
  have cases_ : (∃ w : BitVec 64, res = some (.halt (.word w)) ∧
        o = if w = 0 then HolOutcome.success else HolOutcome.resourceLimitHit) ∨
      (∃ e, res = some (.finalFFI e) ∧ o = HolOutcome.ffiOutcome e) ∨
      (res = some (.result (.loc 1 0)) ∧ o = HolOutcome.success) := by
    rcases res with _ | x
    · simp [stackEntryClass] at hres
    rcases x with v | v | _ | _ | v | _ | e | _
    · rcases v with w | ⟨a, b⟩
      · simp [stackEntryClass] at hres
      · by_cases hab : a = 1 ∧ b = 0
        · obtain ⟨rfl, rfl⟩ := hab
          simp only [stackEntryClass, if_true, CrepToLoopSemanticsRunRes.CompleteResult.injEq] at hres
          exact .inr (.inr ⟨rfl, hres.symm⟩)
        · simp only [stackEntryClass] at hres; rw [if_neg (by simpa using hab)] at hres; cases hres
    · simp [stackEntryClass] at hres
    · simp [stackEntryClass] at hres
    · simp [stackEntryClass] at hres
    · rcases v with w | ⟨a, b⟩
      · simp only [stackEntryClass, CrepToLoopSemanticsRunRes.CompleteResult.injEq] at hres
        exact .inl ⟨w, rfl, hres.symm⟩
      · simp [stackEntryClass] at hres
    · simp [stackEntryClass] at hres
    · simp only [stackEntryClass, CrepToLoopSemanticsRunRes.CompleteResult.injEq] at hres
      exact .inr (.inl ⟨e, rfl, hres.symm⟩)
    · simp [stackEntryClass] at hres
  have nerr : res ≠ some .error := by
    rcases cases_ with ⟨w, rfl, -⟩ | ⟨e, rfl, -⟩ | ⟨rfl, -⟩ <;> simp
  have hdisj : res ≠ some .timeOut →
      (∃ w : BitVec 64, res = some (.halt (.word w))) ∨
      (∃ f, res = some (.finalFFI f)) ∨
      (∃ n, res = some (.result (.loc n 0)) ∧
        ∀ s : StackSemStateFiniteExact 64 C F,
          sptSubspt { s1 with clock := k }.code s.code ∧ s.clock ≠ 0 →
          ∃ t, StackSemEvaluate.evaluate ((.call none (.inl n) none : HolProg 64), s) =
              (some (.halt (.word 0)), t) ∧
            t.ffi = s.ffi ∧ t.clock = s.clock - 1) := fun _ => by
    rcases cases_ with ⟨w, rfl, -⟩ | ⟨e, rfl, -⟩ | ⟨rfl, -⟩
    · exact .inl ⟨w, rfl⟩
    · exact .inr (.inl ⟨e, rfl⟩)
    · exact .inr (.inr ⟨1, rfl, halt⟩)
  obtain ⟨ck, r2, t3, he2, hcost, hf, hh, hrs, hffi, -, -⟩ :=
    flattenCallCorrect_rvBounded (Sc := Sc) (Sl := Sl) (Sr := Sr) (start := start)
      (s1 := { s1 with clock := k }) (t1 := { t with clock := k }) (res := res) (s2 := s2)
      ⟨hev, stateRelWithClock rel, by simpa using hpc, nerr, hdisj⟩ hcb
  have hr2 : r2 = .halt o := by
    rcases cases_ with ⟨w, rfl, rfl⟩ | ⟨e, rfl, rfl⟩ | ⟨rfl, rfl⟩
    · rw [hh _ rfl]
      show (if w = 0 then MachineResult.halt .success else MachineResult.halt .resourceLimitHit) =
        MachineResult.halt (if w = 0 then .success else .resourceLimitHit)
      split_ifs <;> rfl
    · exact hf e rfl
    · exact hrs 1 rfl
  subst hr2
  exact ⟨ck, t3, by simpa using he2, by simpa using hcost, hffi⟩

end

end InitECandidate.Solver.RvBound

#print axioms InitECandidate.Solver.RvBound.stackCall_labHalt_rvBounded
