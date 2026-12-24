import InitECandidate.Solver.Compiler.WordToStack.CallReturning

/-!
# Bounded word → stack `comp_correct`: returning calls with an exception handler

Copies of the clock-producing theorems of Flapjack's `CompCorrect/CallReturningHandler.lean` and
`CompCorrect/CallReturningHandler/Execution.lean` (pinned flapjack rev
034bb5a1ed0b757082768d5406206bd2f8e31b7c) with the bounded induction hypotheses. The witness of a
handled call is the callee's plus the return continuation's (normal return) or the handler's
(caught exception); witness-free helpers are reused from Flapjack, fed with `ihAllH`.
-/

set_option autoImplicit false
set_option linter.unusedVariables false

namespace Flapjack.WordToStackProofs.CompCorrect.CallReturningHandler
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Backend.StackLang
open Flapjack.Compiler.Backend.WordToStack.Native
open CallReturnHandler
open InitECandidate.Solver.Compiler.WordToStack

def InductionHypothesesB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (S : Nat) (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode : WordLangProgHOL (BitVec width)) (l1 l2 : Nat)
    (dest : Option Nat) (args : List Nat)
    (handlerVar h1 h2 : Nat) (handlerCode : WordLangProgHOL (BitVec width))
    (source : WordSemStateFiniteExact width (Nat × C) F) : Prop :=
  (∀ (xs args1 : List (WordLocW width)) (prog : WordLangProgHOL (BitVec width))
    (ss : Option Nat) (envs : Spt (WordLocW width) × Spt (WordLocW width))
    (location : WordLocW width) (ys : List (WordLocW width))
    (calleePost popped : WordSemStateFiniteExact width (Nat × C) F),
    CallReturning.SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs ∧
    source.clock ≠ 0 ∧
    WordSemStateFiniteExact.evaluate prog
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
          (WordSemStateFiniteExact.decClock source))) =
      (some (.result location ys), calleePost) ∧
    ¬ (location ≠ .loc l1 l2 ∨ ys.length ≠ values.length) ∧
    WordSemStateFiniteExact.popEnv calleePost = some popped ∧
    sptDomainEqUnion popped.locals envs.1 envs.2 →
    SimB ac S retCode (WordSemStateFiniteExact.setVars values ys popped)) ∧
  (∀ (xs args1 : List (WordLocW width)) (prog : WordLangProgHOL (BitVec width))
    (ss : Option Nat) (envs : Spt (WordLocW width) × Spt (WordLocW width))
    (location value : WordLocW width)
    (calleePost : WordSemStateFiniteExact width (Nat × C) F),
    CallReturning.SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs ∧
    source.clock ≠ 0 ∧
    WordSemStateFiniteExact.evaluate prog
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
          (WordSemStateFiniteExact.decClock source))) =
      (some (.exception location value),calleePost) ∧
    ¬ location ≠ .loc h1 h2 ∧
    sptDomainEqUnion calleePost.locals envs.1 envs.2 →
    SimB ac S handlerCode (WordSemStateFiniteExact.setVar handlerVar value calleePost)) ∧
  (∀ (xs args1 : List (WordLocW width)) (prog : WordLangProgHOL (BitVec width))
    (ss : Option Nat) (envs : Spt (WordLocW width) × Spt (WordLocW width)),
    CallReturning.SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs ∧
    source.clock ≠ 0 →
    SimB ac S prog
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
          (WordSemStateFiniteExact.decClock source))))

theorem ihAllH {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode : WordLangProgHOL (BitVec width)) (l1 l2 : Nat)
    (dest : Option Nat) (args : List Nat)
    (handlerVar h1 h2 : Nat) (handlerCode : WordLangProgHOL (BitVec width))
    (source : WordSemStateFiniteExact width (Nat × C) F) :
    InductionHypotheses ac values names retCode l1 l2 dest args handlerVar h1 h2 handlerCode source :=
  ⟨fun _ _ _ _ _ _ _ _ _ _ => simAll ac _ _, fun _ _ _ _ _ _ _ _ _ => simAll ac _ _,
    fun _ _ _ _ _ _ => simAll ac _ _⟩

theorem inductionHypothesesOfOriginalB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (S : Nat) (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode : WordLangProgHOL (BitVec width)) (l1 l2 : Nat)
    (dest : Option Nat) (args : List Nat)
    (handlerVar h1 h2 : Nat) (handlerCode : WordLangProgHOL (BitVec width))
    (source : WordSemStateFiniteExact width (Nat × C) F)
    (original :
    (∀ xs v3 args1 v10 prog ss v1 n v6 originalNames v9 retHandler v11 originalL1 originalL2 envs v5 s2 v8 x ys s1,
        WordSemStateFiniteExact.getVars args source = some xs ∧ ¬ wordSemBadDestArgs dest args = true ∧
        wordSemFindCode dest (wordSemAddRetLoc (some (values,names,retCode,l1,l2)) xs) source.code source.stackSize = some v3 ∧
        v3 = (args1, v10) ∧ v10 = (prog, ss) ∧ (some (values,names,retCode,l1,l2)) = some v1 ∧ v1 = (n, v6) ∧ v6 = (originalNames, v9) ∧
        v9 = (retHandler, v11) ∧ v11 = (originalL1, originalL2) ∧ ¬ (sptDomainEmpty originalNames.1 ∨ ¬ n.Nodup) ∧
        wordSemCutEnvs originalNames source.locals = some envs ∧ source.clock ≠ 0 ∧
        WordSemStateFiniteExact.evaluate prog (WordSemStateFiniteExact.callEnv args1 ss (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2)) (WordSemStateFiniteExact.decClock source))) = (v5, s2) ∧
        v5 = some v8 ∧ v8 = .result x ys ∧ ¬ (x ≠ .loc originalL1 originalL2 ∨ ys.length ≠ n.length) ∧
        WordSemStateFiniteExact.popEnv s2 = some s1 ∧ sptDomainEqUnion s1.locals envs.1 envs.2 →
      SimB ac S retHandler (WordSemStateFiniteExact.setVars n ys s1)) ∧
    (∀ xs v3 args1 v10 prog ss v1 n v6 originalNames v9 retHandler v11 originalL1 originalL2 envs v5 s2 v8 x' y v n' v2 h
        v4 originalL1' originalL2',
        WordSemStateFiniteExact.getVars args source = some xs ∧ ¬ wordSemBadDestArgs dest args = true ∧
        wordSemFindCode dest (wordSemAddRetLoc (some (values,names,retCode,l1,l2)) xs) source.code source.stackSize = some v3 ∧
        v3 = (args1, v10) ∧ v10 = (prog, ss) ∧ (some (values,names,retCode,l1,l2)) = some v1 ∧ v1 = (n, v6) ∧ v6 = (originalNames, v9) ∧
        v9 = (retHandler, v11) ∧ v11 = (originalL1, originalL2) ∧ ¬ (sptDomainEmpty originalNames.1 ∨ ¬ n.Nodup) ∧
        wordSemCutEnvs originalNames source.locals = some envs ∧ source.clock ≠ 0 ∧
        WordSemStateFiniteExact.evaluate prog (WordSemStateFiniteExact.callEnv args1 ss (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2)) (WordSemStateFiniteExact.decClock source))) = (v5, s2) ∧
        v5 = some v8 ∧ v8 = .exception x' y ∧ (some (handlerVar,handlerCode,h1,h2)) = some v ∧ v = (n', v2) ∧ v2 = (h, v4) ∧
        v4 = (originalL1', originalL2') ∧ x' = .loc originalL1' originalL2' ∧ sptDomainEqUnion s2.locals envs.1 envs.2 →
      SimB ac S h (WordSemStateFiniteExact.setVar n' y s2)) ∧
    (∀ xs v3 args1 v10 prog ss v1 n v6 originalNames v9 retHandler v11 originalL1 originalL2 envs,
        WordSemStateFiniteExact.getVars args source = some xs ∧ ¬ wordSemBadDestArgs dest args = true ∧
        wordSemFindCode dest (wordSemAddRetLoc (some (values,names,retCode,l1,l2)) xs) source.code source.stackSize = some v3 ∧
        v3 = (args1, v10) ∧ v10 = (prog, ss) ∧ (some (values,names,retCode,l1,l2)) = some v1 ∧ v1 = (n, v6) ∧ v6 = (originalNames, v9) ∧
        v9 = (retHandler, v11) ∧ v11 = (originalL1, originalL2) ∧ ¬ (sptDomainEmpty originalNames.1 ∨ ¬ n.Nodup) ∧
        wordSemCutEnvs originalNames source.locals = some envs ∧ source.clock ≠ 0 →
      SimB ac S prog (WordSemStateFiniteExact.callEnv args1 ss (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2)) (WordSemStateFiniteExact.decClock source))))) :
    InductionHypothesesB ac S values names retCode l1 l2 dest args handlerVar h1 h2 handlerCode
      source := by
  refine ⟨?_,?_,?_⟩
  · intro xs args1 prog ss envs location ys calleePost popped facts
    rcases facts with ⟨⟨get,bad,find,valid,cut⟩,clock,run,checked,pop,domain⟩
    exact original.1 xs (args1,prog,ss) args1 (prog,ss) prog ss
      (values,names,retCode,l1,l2) values (names,retCode,l1,l2) names (retCode,l1,l2)
      retCode (l1,l2) l1 l2 envs (some (.result location ys)) calleePost
      (.result location ys) location ys popped
      ⟨get,bad,find,rfl,rfl,rfl,rfl,rfl,rfl,rfl,valid,cut,clock,run,rfl,rfl,checked,pop,domain⟩
  · intro xs args1 prog ss envs location value calleePost facts
    rcases facts with ⟨⟨get,bad,find,valid,cut⟩,clock,run,checked,domain⟩
    exact original.2.1 xs (args1,prog,ss) args1 (prog,ss) prog ss
      (values,names,retCode,l1,l2) values (names,retCode,l1,l2) names (retCode,l1,l2)
      retCode (l1,l2) l1 l2 envs (some (.exception location value)) calleePost
      (.exception location value) location value (handlerVar,handlerCode,h1,h2)
      handlerVar (handlerCode,h1,h2) handlerCode (h1,h2) h1 h2
      ⟨get,bad,find,rfl,rfl,rfl,rfl,rfl,rfl,rfl,valid,cut,clock,run,rfl,rfl,rfl,rfl,
        rfl,rfl,by simpa only [not_ne_iff] using checked,domain⟩
  · intro xs args1 prog ss envs facts
    rcases facts with ⟨⟨get,bad,find,valid,cut⟩,clock⟩
    exact original.2.2 xs (args1,prog,ss) args1 (prog,ss) prog ss
      (values,names,retCode,l1,l2) values (names,retCode,l1,l2) names (retCode,l1,l2)
      retCode (l1,l2) l1 l2 envs
      ⟨get,bad,find,rfl,rfl,rfl,rfl,rfl,rfl,rfl,valid,cut,clock⟩

theorem stackRvBudget_popHandlerNative_eq {width : Nat} [NeZero width] {C F : Type} {β γ : Type}
    (Sc Sl Sr : Nat) (kf : Nat × β × γ) (kont : HolProg width)
    (target restored : StackSemStateFiniteExact width C F)
    (popRun : StackSemEvaluate.evaluate (popHandlerNative false kf .skip, target) = (none, restored)) :
    InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr (popHandlerNative false kf kont) target =
      InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr kont restored := by
  unfold popHandlerNative at popRun ⊢
  rw [StackSemEvaluate.evaluate_seq, StackSemEvaluateClock.fixClockEvaluate] at popRun
  rcases h1 : StackSemEvaluate.evaluate (.stackLoad kf.1 2, target) with ⟨r1, s1⟩
  rw [h1] at popRun
  cases r1 with
  | some _ => cases (Prod.mk.inj popRun).1
  | none =>
    dsimp only at popRun
    rw [InitECandidate.Solver.RvBound.stackRvBudget_seq_budgetZero_none Sc Sl Sr rfl h1]
    rw [StackSemEvaluate.evaluate_seq, StackSemEvaluateClock.fixClockEvaluate] at popRun
    rcases h2 : StackSemEvaluate.evaluate (.set .handler kf.1, s1) with ⟨r2, s2⟩
    rw [h2] at popRun
    cases r2 with
    | some _ => cases (Prod.mk.inj popRun).1
    | none =>
      dsimp only at popRun
      rw [InitECandidate.Solver.RvBound.stackRvBudget_seq_budgetZero_none Sc Sl Sr rfl h2]
      rw [StackSemEvaluate.evaluate_seq, StackSemEvaluateClock.fixClockEvaluate] at popRun
      rcases h3 : StackSemEvaluate.evaluate
          (.stackFree (Compiler.Backend.WordToStack.handlerSlots false), s2) with ⟨r3, s3⟩
      rw [h3] at popRun
      cases r3 with
      | some _ => cases (Prod.mk.inj popRun).1
      | none =>
        dsimp only at popRun
        rw [InitECandidate.Solver.RvBound.stackRvBudget_seq_budgetZero_none Sc Sl Sr rfl h3]
        rw [StackSemEvaluate.evaluate_skip] at popRun
        rw [(Prod.mk.inj popRun).2]

theorem stackRvBudget_copyRet_popHandler_eq {width : Nat} [NeZero width] {C F : Type} {β γ : Type}
    (Sc Sl Sr : Nat) (kf : Nat × Nat × γ) (vs : List β) (kont : HolProg width)
    (target restored : StackSemStateFiniteExact width C F)
    (restoreRun : StackSemEvaluate.evaluate
      (copyRetNative false true kf vs (popHandlerNative false kf .skip), target) = (none, restored)) :
    InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr
      (copyRetNative false true kf vs (popHandlerNative false kf kont)) target =
      InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr kont restored := by
  unfold copyRetNative at restoreRun ⊢
  dsimp only at restoreRun ⊢
  rcases hnum : Compiler.Backend.WordToStack.numStackRet kf.1 vs with _ | m
  · simp only [hnum, ↓reduceIte] at restoreRun ⊢
    exact stackRvBudget_popHandlerNative_eq Sc Sl Sr kf kont target restored restoreRun
  · simp only [hnum, Nat.succ_ne_zero, ↓reduceIte] at restoreRun ⊢
    rw [StackSemEvaluate.evaluate_seq, StackSemEvaluateClock.fixClockEvaluate] at restoreRun
    rcases h1 : StackSemEvaluate.evaluate
        (copyRetAuxNative kf.1 (kf.2.1 + Compiler.Backend.WordToStack.handlerSlots false) (m + 1),
          target) with ⟨r1, mid⟩
    rw [h1] at restoreRun
    cases r1 with
    | some _ => cases (Prod.mk.inj restoreRun).1
    | none =>
      dsimp only at restoreRun
      rw [InitECandidate.Solver.RvBound.stackRvBudget_seq_budgetZero_none Sc Sl Sr
        (CallReturning.budgetZero_copyRetAuxNative _ _ _) h1]
      simp only [seqStackFreeNative, Nat.succ_ne_zero, ↓reduceIte] at restoreRun ⊢
      rw [StackSemEvaluate.evaluate_seq, StackSemEvaluateClock.fixClockEvaluate] at restoreRun
      rcases h2 : StackSemEvaluate.evaluate (.stackFree (m + 1), mid) with ⟨r2, s2⟩
      rw [h2] at restoreRun
      cases r2 with
      | some _ => cases (Prod.mk.inj restoreRun).1
      | none =>
        dsimp only at restoreRun
        rw [InitECandidate.Solver.RvBound.stackRvBudget_seq_budgetZero_none Sc Sl Sr rfl h2]
        exact stackRvBudget_popHandlerNative_eq Sc Sl Sr kf kont s2 restored restoreRun

theorem completeHandlerCallFromPreludeRv {width : Nat} [NeZero width] {C F : Type}
    (Sc Sl Sr : Nat) (ac : AsmConfigExact width) (k frame payload : Nat)
    (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode handlerCode : WordLangProgHOL (BitVec width))
    (l1 l2 handlerVar h1 h2 : Nat) (dest : Option Nat) (args : List Nat)
    (bs savedBs retBs handlerBs : AppList (BitVec width))
    (n savedIndex retIndex handlerIndex : Nat)
    (destinationCode savedCode returnCode handlerTarget compiled : HolProg width)
    (destination : Sum Nat Nat)
    (originalTarget moved : StackSemStateFiniteExact width C F) (extra : Nat)
    (destinationCompile : callDestNative dest args (k, frame, payload) = (destinationCode, destination))
    (savedCompile : wLiveNative names (bs, n) (k, frame, payload) = (savedCode, (savedBs, savedIndex)))
    (returnCompile : compNative ac false retCode (savedBs, savedIndex) (k, frame, payload) =
      (returnCode, (retBs, retIndex)))
    (handlerCompile : compNative ac false handlerCode (retBs, retIndex) (k, frame, payload) =
      (handlerTarget, (handlerBs, handlerIndex)))
    (compilation : compNative ac false
      (.call (some (values, names, retCode, l1, l2)) dest args
        (some (handlerVar, handlerCode, h1, h2))) (bs, n) (k, frame, payload) =
      (compiled, (handlerBs, handlerIndex)))
    (preludeRun : StackSemEvaluate.evaluate
      (.seq destinationCode (.seq savedCode (.seq (pushHandlerNative false h1 h2 (k, frame, payload))
        (stackHandlerArgsNative false destination (args.length + 1) (k, frame, payload)))),
        originalTarget) = (none, moved)) :
    InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr compiled
        {originalTarget with clock := originalTarget.clock + extra} =
      InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr
        (.call (some (.seq .skip (copyRetNative false true (k, frame, payload) values
            (popHandlerNative false (k, frame, payload) returnCode)), 0, l1, l2))
          destination (some (handlerTarget, h1, h2)))
        {moved with clock := moved.clock + extra} := by
  have free := completeHandlerPreludeClockFree (C := C) (F := F) k frame payload h1 h2 dest args names
    (bs, n) (savedBs, savedIndex) destinationCode savedCode destination destinationCompile savedCompile
  have fixed := free originalTarget originalTarget.clock
  change StackSemEvaluate.evaluate
    (.seq destinationCode (.seq savedCode (.seq (pushHandlerNative false h1 h2 (k, frame, payload))
      (stackHandlerArgsNative false destination (args.length + 1) (k, frame, payload)))),
      originalTarget) =
    (Prod.map id (fun state => {state with clock := originalTarget.clock}))
      (StackSemEvaluate.evaluate
        (.seq destinationCode (.seq savedCode (.seq (pushHandlerNative false h1 h2 (k, frame, payload))
          (stackHandlerArgsNative false destination (args.length + 1) (k, frame, payload)))),
          originalTarget)) at fixed
  rw [preludeRun] at fixed
  have clockEq : moved.clock = originalTarget.clock :=
    congrArg (fun state => state.clock) (Prod.mk.inj fixed).2
  have shifted := free originalTarget (originalTarget.clock + extra)
  rw [preludeRun] at shifted
  simp only [Prod.map, id_eq] at shifted
  have outputClock : {moved with clock := originalTarget.clock + extra} =
      {moved with clock := moved.clock + extra} := by rw [clockEq]
  rw [outputClock] at shifted
  have shifted' : StackSemEvaluate.evaluate
      (.seq (.seq (.seq destinationCode savedCode) (pushHandlerNative false h1 h2 (k, frame, payload)))
        (stackHandlerArgsNative false destination (args.length + 1) (k, frame, payload)),
        {originalTarget with clock := originalTarget.clock + extra}) =
      (none, {moved with clock := moved.clock + extra}) := by
    simpa only [Compiler.Backend.StackRemove.CopyLoopProof.sequenceAssoc] using shifted
  simp only [compNative, destinationCompile, savedCompile, returnCompile, handlerCompile,
    Bool.false_eq_true, if_false, Prod.mk.injEq] at compilation
  obtain ⟨rfl, _⟩ := compilation
  rw [← CallReturning.stackRvBudget_seq_assoc Sc Sl Sr destinationCode savedCode,
    ← CallReturning.stackRvBudget_seq_assoc Sc Sl Sr (.seq destinationCode savedCode),
    ← CallReturning.stackRvBudget_seq_assoc Sc Sl Sr
      (.seq (.seq destinationCode savedCode) (pushHandlerNative false h1 h2 (k, frame, payload)))]
  rw [stackRvBudget_seq_clock_eq_none Sc Sl Sr shifted' (by dsimp only; omega)]
  exact InitECandidate.Solver.RvBound.stackRvBudget_seq_budgetZero_none Sc Sl Sr rfl
    (StackSemEvaluate.evaluate_skip _)

theorem simulateHandlerCalleeBodyB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (k f frame : Nat)
    (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode : WordLangProgHOL (BitVec width)) (l1 l2 : Nat)
    (dest : Option Nat) (args : List Nat)
    (handlerVar h1 h2 : Nat) (handlerCode : WordLangProgHOL (BitVec width))
    (source sourcePost bodyPost : WordSemStateFiniteExact width (Nat × C) F)
    (result bodyResult : Option (WordSemResult width))
    (target : StackSemStateFiniteExact width C F) (lens : List Nat)
    (xs args1 : List (WordLocW width)) (prog : WordLangProgHOL (BitVec width))
    (ss : Option Nat) (envs : Spt (WordLocW width) × Spt (WordLocW width))
    (bs savedBitmaps : AppList (BitVec width)) (n savedIndex : Nat)
    (destinationCode savedCode : HolProg width) (destination : Sum Nat Nat)
    (guards : CallReturning.SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs)
    (related : stateRel ac k f frame source target lens 0)
    (conventions : postAllocConventionsHOL k
      (.call (some (values, names, retCode, l1, l2)) dest args (some (handlerVar,handlerCode,h1,h2))) = true)
    (maximum : maxVarHOL
      (.call (some (values, names, retCode, l1, l2)) dest args (some (handlerVar,handlerCode,h1,h2))) < 2 * frame + 2 * k)
    (destinationCompile : callDestNative dest args (k, f, frame) = (destinationCode, destination))
    (savedCompile : wLiveNative names (bs, n) (k, f, frame) = (savedCode, (savedBitmaps, savedIndex)))
    (bitmapLength : (appListAppend bs).length ≤ n)
    (bitmapBound : n - (appListAppend bs).length ≤ target.bitmaps.length)
    (bitmapPrefix : (appListAppend savedBitmaps).IsPrefix
      (target.bitmaps.drop (n - (appListAppend bs).length)))
    (room : 3 ≤ target.stackSpace)
    (location : StackSem.locCheckExact target.code (h1,h2))
    (space : (if max (maxVarHOL prog / 2 + 1-k) (args1.length-k) = 0 then 0
      else max (maxVarHOL prog / 2 + 1-k) (args1.length-k)+1) ≤ target.stackSpace-3)
    (nonzero : source.clock ≠ 0)
    (wholeExecution : WordSemStateFiniteExact.evaluate
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) source = (result,sourcePost))
    (notError : result ≠ some .error)
    (bodyRun : WordSemStateFiniteExact.evaluate prog
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
          (WordSemStateFiniteExact.decClock source))) = (bodyResult,bodyPost))
    (hypotheses : InductionHypotheses ac values names retCode l1 l2 dest args
      handlerVar h1 h2 handlerCode source)
    (S : Nat) (ihB : InductionHypothesesB ac S values names retCode l1 l2 dest args
      handlerVar h1 h2 handlerCode source) (bndCode : CodeBoundedW S source) :
    ∃ (destinationTarget saved header moved entry targetPost : StackSemStateFiniteExact width C F)
      (calleeCode body : HolProg width) (calleeSize calleeFrame extra : Nat)
      (targetResult : Option (StackSemResult width)),
      StackSemEvaluate.evaluate (destinationCode,target) = (none,destinationTarget) ∧
      StackSemEvaluate.evaluate (savedCode,destinationTarget) = (none,saved) ∧
      StackSemEvaluate.evaluate (pushHandlerNative false h1 h2 (k,f,frame),saved) = (none,header) ∧
      StackSemEvaluate.evaluate
        (stackHandlerArgsNative false destination (args.length+1) (k,f,frame),header) =
          (none,moved) ∧
      StackSemControl.findCode destination (moved.regs.eraseEq 0) moved.code = some calleeCode ∧
      calleeCode = .seq (.stackAlloc (calleeSize-(args1.length-k))) body ∧
      StackSemEvaluate.evaluate (.stackAlloc (calleeSize-(args1.length-k)),
        StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved)) =
          (none,entry) ∧
      StackSemEvaluate.evaluate (body,{entry with clock := entry.clock+extra}) =
        (targetResult,targetPost) ∧
      StackSemEvaluate.evaluate
        (calleeCode,{StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved)
          with clock := (StackSemStateOps.decClock moved).clock + extra}) =
        (targetResult,targetPost) ∧
      compCorrectResult ac k calleeSize calleeFrame
        (WordSemStateFiniteExact.callEnv args1 ss
          (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
            (WordSemStateFiniteExact.decClock source))) bodyPost targetPost bodyResult
        targetResult (frame :: lens) ∧
      extra + S * bodyPost.clock ≤ S * (source.clock - 1) + wsize prog ∧
      (∀ Sc Sl Sr, Sr ≤ Sc →
        InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr calleeCode
          {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved)
            with clock := (StackSemStateOps.decClock moved).clock + extra} ≤
          InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr prog
            (WordSemStateFiniteExact.callEnv args1 ss
              (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
                (WordSemStateFiniteExact.decClock source)))) := by
  let expectedFrame := max (maxVarHOL prog / 2 + 1-k) (args1.length-k)
  have countEq := CallReturning.stackArgumentCount values names retCode l1 l2 dest args
    source xs args1 prog ss envs k f frame destinationCode destination guards destinationCompile
  have countBound : Compiler.Backend.WordToStack.stackArgCount destination (args.length+1) k ≤
      target.stackSpace-3 := by
    rw [countEq]
    have capacity : args1.length-k ≤ expectedFrame := Nat.le_max_right _ _
    change (if expectedFrame = 0 then 0 else expectedFrame+1) ≤ _ at space
    split_ifs at space <;> omega
  obtain ⟨destinationTarget,saved,header,moved,calleeCode,calleeSize,calleeBs,calleeBsPost,
    calleeIndex,calleeIndexPost,savedHandler,destinationRun,savedRun,pushRun,moveRun,
    savedRelation,prePushRelation,headerRelation,calleeCompile,calleeBitmapLength,
    calleeBitmapBound,calleeBitmapPrefix,calleeLocalsSize,found,savedLookup,headerState,
    savedSpace,_,_⟩ := prepareHandlerCalleeDestination ac k f frame values names retCode l1 l2
      dest args handlerVar h1 h2 handlerCode source target lens xs args1 prog ss envs bs
      savedBitmaps n savedIndex destinationCode savedCode destination guards related conventions
      maximum destinationCompile savedCompile bitmapLength bitmapBound bitmapPrefix room
      location countBound
  obtain ⟨body,calleeFrame,codeEq,bodyCompile,shape,argumentBound,bodyMaximum,frameEq⟩ :=
    calleeBodyCompilation ac k args1.length prog calleeBs calleeBsPost calleeIndex
      calleeIndexPost calleeCode calleeSize calleeCompile
  have frameSpace : calleeSize ≤ (pushedHandlerState saved h1 h2 k savedHandler).stackSpace := by
    change calleeSize ≤ saved.stackSpace-3
    rw [savedSpace]
    change calleeFrame = expectedFrame at frameEq
    rw [frameEq] at shape
    change (if expectedFrame = 0 then 0 else expectedFrame+1) ≤ _ at space
    split_ifs at shape space <;> omega
  obtain ⟨movedAgain,entry,moveAgain,allocateRun,entryRelation⟩ := enterHandlerCallee ac k f frame
    calleeSize calleeFrame values names retCode l1 l2 dest args handlerVar h1 h2 handlerCode
    savedHandler source saved lens xs args1 prog ss envs destinationCode destination guards
    savedRelation prePushRelation conventions maximum destinationCompile savedLookup
    (by rw [savedSpace]; exact room) shape calleeLocalsSize argumentBound frameSpace
  rw [← headerState] at moveAgain
  have movedEq : movedAgain = moved := congrArg Prod.snd (moveAgain.symm.trans moveRun)
  subst movedAgain
  have destinationMono := Compiler.Backend.StackProps.EvaluateMono.evaluateMono
    destinationCode target destinationTarget none destinationRun
  have savedMono := Compiler.Backend.StackProps.EvaluateMono.evaluateMono
    savedCode destinationTarget saved none savedRun
  have headerMono := Compiler.Backend.StackProps.EvaluateMono.evaluateMono
    (pushHandlerNative false h1 h2 (k,f,frame)) saved header none pushRun
  have movedMono := Compiler.Backend.StackProps.EvaluateMono.evaluateMono
    (stackHandlerArgsNative false destination (args.length+1) (k,f,frame)) header moved none moveRun
  have allocationMono := Compiler.Backend.StackProps.EvaluateMono.evaluateMono
    (.stackAlloc (calleeSize-(args1.length-k)))
    (StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved)) entry none allocateRun
  have allocationBitmaps : moved.bitmaps.IsPrefix entry.bitmaps := allocationMono.1
  have allocationCode : sptSubspt moved.code entry.code := allocationMono.2
  have bitmapGrowth := destinationMono.1.trans (savedMono.1.trans
    (headerMono.1.trans (movedMono.1.trans allocationBitmaps)))
  have entryBitmapBound := calleeBitmapBound.trans bitmapGrowth.length_le
  have entryBitmapPrefix := calleeBitmapPrefix.trans
    (bitmapGrowth.drop (calleeIndex-(appListAppend calleeBs).length))
  have bodyLabels : ∀ label, StackSem.getLabelsExact body label →
      StackSem.locCheckExact entry.code label := by
    intro label member
    apply LocationLabels.locCheckSubset moved.code entry.code allocationCode label
    apply StackPropsCodeLabels.findCodeImpGetLabels destination (moved.regs.eraseEq 0)
      moved.code calleeCode found label
    rw [codeEq,StackSem.getLabelsExact]
    exact Or.inr member
  obtain ⟨_,_,_,_,_,_,_,_,_,_,bodyConventions,bodyFlat,_⟩ :=
    CallReturning.calleeCompilation ac k f frame values names retCode l1 l2 dest args
      source target lens xs args1 prog ss envs guards related
  have bodyNotError := handlerCalleeNotError values names retCode l1 l2 dest args
    (some (handlerVar,handlerCode,h1,h2)) source sourcePost bodyPost result bodyResult
    xs args1 prog ss envs guards nonzero wholeExecution notError bodyRun
  have simulation := ihB.2.2 xs args1 prog ss envs ⟨guards,nonzero⟩
  obtain ⟨extra,targetPost,targetResult,execution,conclusion,bndBody,rvBody⟩ :=
    simulation k calleeSize calleeFrame bodyPost entry bodyResult calleeBs calleeBsPost
      calleeIndex calleeIndexPost body (frame :: lens)
      ⟨bodyRun,bodyNotError,entryRelation,bodyConventions,bodyFlat,bodyCompile,
        calleeBitmapLength,entryBitmapBound,entryBitmapPrefix,bodyLabels,bodyMaximum⟩
      (CodeBoundedW.findCode guards.2.2.1 bndCode)
      (CodeBoundedW.callEnv_pushEnv args1 ss envs _ bndCode)
  rw [clock_callEnv_pushEnv_decClock] at bndBody
  have bndBody := Nat.le_trans bndBody (Nat.add_le_add_left (wsizeRes_le_wsize prog _) _)
  have allocationClock (bump : Nat) : StackSemEvaluate.evaluate
      (.stackAlloc (calleeSize-(args1.length-k)),
        {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved)
          with clock := (StackSemStateOps.decClock moved).clock + bump}) =
      (none,{entry with clock := entry.clock + bump}) := by
    have success := allocateRun
    rw [StackSemEvaluate.evaluate_stackAlloc] at success
    split_ifs at success with disabled insufficient
    · cases (Prod.mk.inj success).1
    · cases (Prod.mk.inj success).1
    obtain ⟨_,rfl⟩ := Prod.mk.inj success
    rw [StackSemEvaluate.evaluate_stackAlloc,if_neg disabled,if_neg insufficient]
    rfl
  have calleeExecution : StackSemEvaluate.evaluate
      (calleeCode,{StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved)
        with clock := (StackSemStateOps.decClock moved).clock + extra}) =
      (targetResult,targetPost) := by
    rw [codeEq,StackSemEvaluate.evaluate_seq,StackSemEvaluateClock.fixClockEvaluate,
      allocationClock extra]
    exact execution
  exact ⟨destinationTarget,saved,header,moved,entry,targetPost,calleeCode,body,calleeSize,
    calleeFrame,extra,targetResult,destinationRun,savedRun,pushRun,moveRun,found,codeEq,
    allocateRun,execution,calleeExecution,conclusion,bndBody, fun Sc Sl Sr hSr => by
      rw [codeEq, InitECandidate.Solver.RvBound.stackRvBudget_seq_budgetZero_none Sc Sl Sr rfl
        (allocationClock extra)]
      exact rvBody Sc Sl Sr hSr⟩

theorem simulateHandlerNormalContinuationB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (k frame payload : Nat)
    (source sourcePost bodyPost : WordSemStateFiniteExact width (Nat × C) F)
    (originalTarget target : StackSemStateFiniteExact width C F) (lens : List Nat)
    (prior : stateRel ac k frame payload source originalTarget lens 0)
    (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode handlerCode : WordLangProgHOL (BitVec width))
    (l1 l2 h1 h2 handlerVar : Nat) (dest : Option Nat) (args : List Nat)
    (xs args1 : List (WordLocW width)) (prog : WordLangProgHOL (BitVec width))
    (ss : Option Nat) (envs : Spt (WordLocW width) × Spt (WordLocW width))
    (guards : CallReturning.SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs)
    (ih : InductionHypotheses ac values names retCode l1 l2 dest args handlerVar h1 h2 handlerCode source)
    (conventions : postAllocConventionsHOL k
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) = true)
    (flat : flatExpConventions
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) = true)
    (maximum : maxVarHOL
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) < 2*payload+2*k)
    (nonzero : source.clock ≠ 0) (result : Option (WordSemResult width))
    (wholeRun : WordSemStateFiniteExact.evaluate
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) source = (result,sourcePost))
    (notError : result ≠ some .error)
    (location : WordLocW width) (returnedValues : List (WordLocW width))
    (bodyRun : WordSemStateFiniteExact.evaluate prog
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
          (WordSemStateFiniteExact.decClock source))) =
      (some (.result location returnedValues),bodyPost))
    (calleeSize calleeFrame : Nat)
    (bodyConclusion : compCorrectResult ac k calleeSize calleeFrame
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
          (WordSemStateFiniteExact.decClock source))) bodyPost target
      (some (.result location returnedValues)) (some (.result location)) (payload::lens))
    (bs bsPost : AppList (BitVec width)) (n nPost : Nat) (compiled : HolProg width)
    (compilation : compNative ac false retCode (bs,n) (k,frame,payload) = (compiled,(bsPost,nPost)))
    (lengthBound : (appListAppend bs).length ≤ n)
    (bitmapBound : n-(appListAppend bs).length ≤ target.bitmaps.length)
    (bitmapPrefix : (appListAppend bsPost).IsPrefix (target.bitmaps.drop (n-(appListAppend bs).length)))
    (labels : ∀ loc, StackSem.getLabelsExact compiled loc → StackSem.locCheckExact target.code loc)
    (S : Nat) (ihB : InductionHypothesesB ac S values names retCode l1 l2 dest args
      handlerVar h1 h2 handlerCode source) (bndCode : CodeBoundedW S source)
    (bndSize : wsize retCode ≤ S) :
    ∃ extraClock targetPost targetResult,
      StackSemEvaluate.evaluate
        (copyRetNative false true (k,frame,payload) values
          (popHandlerNative false (k,frame,payload) compiled),
          {target with clock := target.clock+extraClock}) = (targetResult,targetPost) ∧
      compCorrectResult ac k frame payload source sourcePost targetPost result targetResult lens ∧
      extraClock + S * sourcePost.clock ≤ S * bodyPost.clock + wsizeRes retCode result ∧
      (∀ Sc Sl Sr, Sr ≤ Sc →
        InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr
          (copyRetNative false true (k,frame,payload) values
            (popHandlerNative false (k,frame,payload) compiled))
          {target with clock := target.clock+extraClock} ≤
          InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr retCode
            (WordSemStateFiniteExact.setVars values returnedValues
              (bodyPost.popEnv.getD bodyPost))) := by
  obtain ⟨gc,rest,popped,sourceFrame,keys,tailKeys,handlerEq,poppedEq,popRun,domain,
    valid,sourceContinuation,continuationIH⟩ := sourceHandlerReturningContinuation
      ac values names retCode l1 l2 dest args handlerVar h1 h2 handlerCode source sourcePost bodyPost
      result xs args1 prog ss envs location returnedValues guards ih nonzero wholeRun notError bodyRun
  have lengthEq : returnedValues.length = values.length := by omega
  obtain ⟨restoredSource,restored,restoredPop,restoreRun,restoredRelation⟩ :=
    restoreHandlerCallerFromBodyReturn ac k frame payload source bodyPost originalTarget target lens prior
      values names retCode handlerCode l1 l2 h1 h2 handlerVar dest args xs args1 prog ss envs guards
      conventions maximum location returnedValues lengthEq bodyRun calleeSize calleeFrame bodyConclusion
  have sourceSame : restoredSource = popped := Option.some.inj (restoredPop.symm.trans popRun)
  rw [sourceSame] at restoredRelation
  have mono := Compiler.Backend.StackProps.EvaluateMono.evaluateMono
    (copyRetNative false true (k,frame,payload) values
      (popHandlerNative false (k,frame,payload) .skip)) target restored none restoreRun
  have restoredBitmapBound : n-(appListAppend bs).length ≤ restored.bitmaps.length :=
    bitmapBound.trans mono.1.length_le
  have restoredBitmapPrefix : (appListAppend bsPost).IsPrefix
      (restored.bitmaps.drop (n-(appListAppend bs).length)) := bitmapPrefix.trans (mono.1.drop _)
  have restoredLabels : ∀ loc, StackSem.getLabelsExact compiled loc →
      StackSem.locCheckExact restored.code loc := by
    intro loc member
    exact LocationLabels.locCheckSubset target.code restored.code mono.2 loc (labels loc member)
  have retConventions := (CallReturning.returningConventions k values names retCode l1 l2 dest args
    (conventionsWithoutHandler k values names retCode l1 l2 dest args
      (some (handlerVar,handlerCode,h1,h2)) conventions)).1
  have retFlat : flatExpConventions retCode = true := by
    simp only [flatExpConventions,Bool.and_eq_true] at flat
    exact flat.1
  have retMax : maxVarHOL retCode < 2*payload+2*k := by
    simp only [maxVarHOL,Flapjack.WordAlloc.max3Eq] at maximum
    omega
  have contCode : CodeBoundedW S (WordSemStateFiniteExact.setVars values returnedValues popped) :=
    CodeBoundedW.setVars _ _ (CodeBoundedW.popEnv popRun
      (codeBoundedW_evaluate S bodyRun (CodeBoundedW.callEnv_pushEnv args1 ss envs _ bndCode)))
  have popClock : popped.clock = bodyPost.clock :=
    (WordSemStateFiniteExact.popEnvConst _ _ popRun).1
  obtain ⟨extraClock,targetPost,targetResult,continuationRun,conclusion,bndCont,rvCont⟩ :=
    (ihB.1 xs args1 prog ss envs location returnedValues bodyPost popped
      ⟨guards, nonzero, bodyRun, valid, popRun, domain⟩)
      k frame payload sourcePost restored result bs bsPost n nPost compiled lens
      ⟨sourceContinuation,notError,restoredRelation,retConventions,retFlat,compilation,
        lengthBound,restoredBitmapBound,restoredBitmapPrefix,restoredLabels,retMax⟩ bndSize contCode
  change extraClock + S * sourcePost.clock ≤ S * popped.clock + wsizeRes retCode result at bndCont
  rw [popClock] at bndCont
  have extendedRestore := Compiler.Backend.StackProps.evaluateAddClock extraClock
    (copyRetNative false true (k,frame,payload) values
      (popHandlerNative false (k,frame,payload) .skip)) target none restored ⟨restoreRun,by simp⟩
  have sourceHandler : (WordSemStateFiniteExact.setVars values returnedValues popped).handler =
      source.handler := by rw [poppedEq]; rfl
  refine ⟨extraClock,targetPost,targetResult,?_,?_,bndCont,?_⟩
  · rw [handlerRestoreContinuationSequence,StackSemEvaluate.evaluate_seq,
      StackSemEvaluateClock.fixClockEvaluate,extendedRestore]
    exact continuationRun
  · unfold compCorrectResult at conclusion ⊢
    rw [sourceHandler] at conclusion
    exact conclusion
  · intro Sc Sl Sr hSr
    rw [stackRvBudget_copyRet_popHandler_eq Sc Sl Sr (k,frame,payload) values compiled
      {target with clock := target.clock + extraClock} {restored with clock := restored.clock + extraClock}
      extendedRestore]
    rw [popRun, Option.getD_some]
    exact rvCont Sc Sl Sr hSr

theorem simulateHandlerExceptionContinuationB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (k frame payload : Nat)
    (source sourcePost bodyPost : WordSemStateFiniteExact width (Nat × C) F)
    (originalTarget target : StackSemStateFiniteExact width C F) (lens : List Nat)
    (prior : stateRel ac k frame payload source originalTarget lens 0)
    (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode handlerCode : WordLangProgHOL (BitVec width))
    (l1 l2 h1 h2 handlerVar : Nat) (dest : Option Nat) (args : List Nat)
    (xs args1 : List (WordLocW width)) (prog : WordLangProgHOL (BitVec width))
    (ss : Option Nat) (envs : Spt (WordLocW width) × Spt (WordLocW width))
    (guards : CallReturning.SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs)
    (ih : InductionHypotheses ac values names retCode l1 l2 dest args handlerVar h1 h2 handlerCode source)
    (conventions : postAllocConventionsHOL k
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) = true)
    (flat : flatExpConventions
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) = true)
    (maximum : maxVarHOL
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) < 2*payload+2*k)
    (nonzero : source.clock ≠ 0) (result : Option (WordSemResult width))
    (wholeRun : WordSemStateFiniteExact.evaluate
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) source = (result,sourcePost))
    (notError : result ≠ some .error)
    (location value : WordLocW width)
    (bodyRun : WordSemStateFiniteExact.evaluate prog
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
          (WordSemStateFiniteExact.decClock source))) =
      (some (.exception location value),bodyPost))
    (calleeSize calleeFrame : Nat)
    (bodyConclusion : compCorrectResult ac k calleeSize calleeFrame
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
          (WordSemStateFiniteExact.decClock source))) bodyPost target
      (some (.exception location value)) (some (.exception location)) (payload::lens))
    (bs bsPost : AppList (BitVec width)) (n nPost : Nat) (compiled : HolProg width)
    (compilation : compNative ac false handlerCode (bs,n) (k,frame,payload) = (compiled,(bsPost,nPost)))
    (lengthBound : (appListAppend bs).length ≤ n)
    (bitmapBound : n-(appListAppend bs).length ≤ target.bitmaps.length)
    (bitmapPrefix : (appListAppend bsPost).IsPrefix (target.bitmaps.drop (n-(appListAppend bs).length)))
    (labels : ∀ loc, StackSem.getLabelsExact compiled loc → StackSem.locCheckExact target.code loc)
    (S : Nat) (ihB : InductionHypothesesB ac S values names retCode l1 l2 dest args
      handlerVar h1 h2 handlerCode source) (bndCode : CodeBoundedW S source)
    (bndSize : wsize handlerCode ≤ S) :
    ∃ extraClock targetPost targetResult,
      StackSemEvaluate.evaluate
        (compiled,
          {target with clock := target.clock+extraClock}) = (targetResult,targetPost) ∧
      compCorrectResult ac k frame payload source sourcePost targetPost result targetResult lens ∧
      extraClock + S * sourcePost.clock ≤ S * bodyPost.clock + wsizeRes handlerCode result ∧
      (∀ Sc Sl Sr, Sr ≤ Sc →
        InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr compiled
          {target with clock := target.clock+extraClock} ≤
          InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr handlerCode
            (WordSemStateFiniteExact.setVar handlerVar value bodyPost)) := by
  obtain ⟨valid,domain,sourceContinuation,continuationIH⟩ := sourceHandlerExceptionContinuation
    ac values names retCode l1 l2 dest args handlerVar h1 h2 handlerCode source sourcePost bodyPost
    result xs args1 prog ss envs location value guards ih nonzero wholeRun notError bodyRun
  obtain ⟨restoredRelation,handlerEq⟩ := restoreHandlerCallerFromBodyException ac k frame payload
    source sourcePost bodyPost originalTarget target lens prior values names retCode handlerCode
    l1 l2 h1 h2 handlerVar dest args conventions maximum xs args1 prog ss envs guards ih nonzero
    result wholeRun notError location value bodyRun calleeSize calleeFrame bodyConclusion
  have handlerConventions : postAllocConventionsHOL k handlerCode = true := by
    simp only [postAllocConventionsHOL,everyVarHOL,everyStackVarHOL,
      callArgConventionHOL,Bool.and_eq_true] at conventions ⊢
    aesop (config := { enableSimp := false })
  have handlerFlat : flatExpConventions handlerCode = true := by
    simp only [flatExpConventions,Bool.and_eq_true] at flat
    exact flat.2
  have handlerMax : maxVarHOL handlerCode < 2*payload+2*k := by
    simp only [maxVarHOL,Flapjack.WordAlloc.max3Eq] at maximum
    omega
  have contCode : CodeBoundedW S (WordSemStateFiniteExact.setVar handlerVar value bodyPost) :=
    CodeBoundedW.setVar _ _
      (codeBoundedW_evaluate S bodyRun (CodeBoundedW.callEnv_pushEnv args1 ss envs _ bndCode))
  obtain ⟨extraClock,targetPost,targetResult,continuationRun,conclusion,bndCont,rvCont⟩ :=
    (ihB.2.1 xs args1 prog ss envs location value bodyPost ⟨guards,nonzero,bodyRun,valid,domain⟩)
      k frame payload sourcePost target result bs bsPost n nPost compiled lens
      ⟨sourceContinuation,notError,restoredRelation,handlerConventions,handlerFlat,compilation,
        lengthBound,bitmapBound,bitmapPrefix,labels,handlerMax⟩ bndSize contCode
  refine ⟨extraClock,targetPost,targetResult,continuationRun,?_,bndCont,rvCont⟩
  unfold compCorrectResult at conclusion ⊢
  change bodyPost.handler = source.handler at handlerEq
  simp only [WordSemStateFiniteExact.setVar,handlerEq] at conclusion
  exact conclusion

theorem normalHandlerCallFromCalleeB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (k frame payload : Nat)
    (source sourcePost bodyPost : WordSemStateFiniteExact width (Nat × C) F)
    (originalTarget target : StackSemStateFiniteExact width C F) (lens : List Nat)
    (prior : stateRel ac k frame payload source originalTarget lens 0)
    (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode handlerCode : WordLangProgHOL (BitVec width))
    (l1 l2 h1 h2 handlerVar : Nat) (dest : Option Nat) (args : List Nat)
    (xs args1 : List (WordLocW width)) (prog : WordLangProgHOL (BitVec width))
    (ss : Option Nat) (envs : Spt (WordLocW width) × Spt (WordLocW width))
    (guards : CallReturning.SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs)
    (ih : InductionHypotheses ac values names retCode l1 l2 dest args handlerVar h1 h2 handlerCode source)
    (conventions : postAllocConventionsHOL k
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) = true)
    (flat : flatExpConventions
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) = true)
    (maximum : maxVarHOL
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) < 2*payload+2*k)
    (nonzero : source.clock ≠ 0) (result : Option (WordSemResult width))
    (wholeRun : WordSemStateFiniteExact.evaluate
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) source = (result,sourcePost))
    (notError : result ≠ some .error)
    (location : WordLocW width) (returnedValues : List (WordLocW width))
    (bodyRun : WordSemStateFiniteExact.evaluate prog
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
          (WordSemStateFiniteExact.decClock source))) =
      (some (.result location returnedValues),bodyPost))
    (calleeSize calleeFrame : Nat)
    (bodyConclusion : compCorrectResult ac k calleeSize calleeFrame
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
          (WordSemStateFiniteExact.decClock source))) bodyPost target
      (some (.result location returnedValues)) (some (.result location)) (payload::lens))
    (moved : StackSemStateFiniteExact width C F) (destination : Sum Nat Nat)
    (calleeCode handlerTarget : HolProg width) (bodyExtra : Nat)
    (found : StackSemControl.findCode destination (moved.regs.eraseEq 0) moved.code = some calleeCode)
    (movedNonzero : moved.clock ≠ 0)
    (calleeRun : StackSemEvaluate.evaluate
      (calleeCode,{StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
        clock := (StackSemStateOps.decClock moved).clock+bodyExtra}) =
      (some (.result location),target))
    (bs bsPost : AppList (BitVec width)) (n nPost : Nat) (compiled : HolProg width)
    (compilation : compNative ac false retCode (bs,n) (k,frame,payload) = (compiled,(bsPost,nPost)))
    (lengthBound : (appListAppend bs).length ≤ n)
    (bitmapBound : n-(appListAppend bs).length ≤ target.bitmaps.length)
    (bitmapPrefix : (appListAppend bsPost).IsPrefix (target.bitmaps.drop (n-(appListAppend bs).length)))
    (labels : ∀ loc, StackSem.getLabelsExact compiled loc → StackSem.locCheckExact target.code loc)
    (S : Nat) (ihB : InductionHypothesesB ac S values names retCode l1 l2 dest args
      handlerVar h1 h2 handlerCode source) (bndCode : CodeBoundedW S source)
    (bndSize : wsize retCode ≤ S) :
    ∃ continuationExtra targetPost targetResult,
      StackSemEvaluate.evaluate
        (.call (some (.seq .skip (copyRetNative false true (k,frame,payload) values
          (popHandlerNative false (k,frame,payload) compiled)),0,l1,l2))
          destination (some (handlerTarget,h1,h2)),
          {moved with clock := moved.clock+(bodyExtra+continuationExtra)}) =
        (targetResult,targetPost) ∧
      compCorrectResult ac k frame payload source sourcePost targetPost result targetResult lens ∧
      continuationExtra + S * sourcePost.clock ≤ S * bodyPost.clock + wsizeRes retCode result ∧
      (∀ Sc Sl Sr, Sr ≤ Sc →
        InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr
          (copyRetNative false true (k,frame,payload) values
            (popHandlerNative false (k,frame,payload) compiled))
          {target with clock := target.clock+continuationExtra} ≤
          InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr retCode
            (WordSemStateFiniteExact.setVars values returnedValues
              (bodyPost.popEnv.getD bodyPost))) := by
  obtain ⟨gc,rest,popped,sourceFrame,keys,tailKeys,handlerEq,poppedEq,popRun,domain,
    valid,sourceContinuation,continuationIH⟩ := sourceHandlerReturningContinuation
    ac values names retCode l1 l2 dest args handlerVar h1 h2 handlerCode source sourcePost bodyPost
    result xs args1 prog ss envs location returnedValues guards ih nonzero wholeRun notError bodyRun
  have locationEq : location = .loc l1 l2 := by
    by_contra different
    exact valid (Or.inl different)
  obtain ⟨continuationExtra,targetPost,targetResult,continuationRun,conclusion,bndCont,rvCont⟩ :=
    simulateHandlerNormalContinuationB ac k frame payload source sourcePost bodyPost originalTarget target
      lens prior values names retCode handlerCode l1 l2 h1 h2 handlerVar dest args xs args1 prog ss envs
      guards ih conventions flat maximum nonzero result wholeRun notError location returnedValues
      bodyRun calleeSize calleeFrame bodyConclusion bs bsPost n nPost compiled compilation lengthBound
      bitmapBound bitmapPrefix labels S ihB bndCode bndSize
  have normalRun : StackSemEvaluate.evaluate
      (calleeCode,{StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
        clock := (StackSemStateOps.decClock moved).clock+bodyExtra}) =
      (some (.result (.loc l1 l2)),target) := by
    simpa only [locationEq] using calleeRun
  have skipped : StackSemEvaluate.evaluate
      (.seq .skip (copyRetNative false true (k,frame,payload) values
        (popHandlerNative false (k,frame,payload) compiled)),
        {target with clock := target.clock+continuationExtra}) = (targetResult,targetPost) := by
    rw [CallReturnEval.seq_skip_left]
    exact continuationRun
  exact ⟨continuationExtra,targetPost,targetResult,
    returningHandlerCallNormalRun moved target targetPost l1 l2 h1 h2 bodyExtra continuationExtra
      destination calleeCode (.seq .skip (copyRetNative false true (k,frame,payload) values
        (popHandlerNative false (k,frame,payload) compiled))) handlerTarget targetResult
      found movedNonzero normalRun skipped,conclusion,bndCont,rvCont⟩

theorem exceptionHandlerCallFromCalleeB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (k frame payload : Nat)
    (source sourcePost bodyPost : WordSemStateFiniteExact width (Nat × C) F)
    (originalTarget target : StackSemStateFiniteExact width C F) (lens : List Nat)
    (prior : stateRel ac k frame payload source originalTarget lens 0)
    (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode handlerCode : WordLangProgHOL (BitVec width))
    (l1 l2 h1 h2 handlerVar : Nat) (dest : Option Nat) (args : List Nat)
    (xs args1 : List (WordLocW width)) (prog : WordLangProgHOL (BitVec width))
    (ss : Option Nat) (envs : Spt (WordLocW width) × Spt (WordLocW width))
    (guards : CallReturning.SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs)
    (ih : InductionHypotheses ac values names retCode l1 l2 dest args handlerVar h1 h2 handlerCode source)
    (conventions : postAllocConventionsHOL k
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) = true)
    (flat : flatExpConventions
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) = true)
    (maximum : maxVarHOL
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) < 2*payload+2*k)
    (nonzero : source.clock ≠ 0) (result : Option (WordSemResult width))
    (wholeRun : WordSemStateFiniteExact.evaluate
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) source = (result,sourcePost))
    (notError : result ≠ some .error)
    (location value : WordLocW width)
    (bodyRun : WordSemStateFiniteExact.evaluate prog
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
          (WordSemStateFiniteExact.decClock source))) =
      (some (.exception location value),bodyPost))
    (calleeSize calleeFrame : Nat)
    (bodyConclusion : compCorrectResult ac k calleeSize calleeFrame
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
          (WordSemStateFiniteExact.decClock source))) bodyPost target
      (some (.exception location value)) (some (.exception location)) (payload::lens))
    (moved : StackSemStateFiniteExact width C F) (destination : Sum Nat Nat)
    (calleeCode continuationTarget : HolProg width) (bodyExtra : Nat)
    (found : StackSemControl.findCode destination (moved.regs.eraseEq 0) moved.code = some calleeCode)
    (movedNonzero : moved.clock ≠ 0)
    (calleeRun : StackSemEvaluate.evaluate
      (calleeCode,{StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
        clock := (StackSemStateOps.decClock moved).clock+bodyExtra}) =
      (some (.exception location),target))
    (bs bsPost : AppList (BitVec width)) (n nPost : Nat) (compiled : HolProg width)
    (compilation : compNative ac false handlerCode (bs,n) (k,frame,payload) = (compiled,(bsPost,nPost)))
    (lengthBound : (appListAppend bs).length ≤ n)
    (bitmapBound : n-(appListAppend bs).length ≤ target.bitmaps.length)
    (bitmapPrefix : (appListAppend bsPost).IsPrefix (target.bitmaps.drop (n-(appListAppend bs).length)))
    (labels : ∀ loc, StackSem.getLabelsExact compiled loc → StackSem.locCheckExact target.code loc)
    (S : Nat) (ihB : InductionHypothesesB ac S values names retCode l1 l2 dest args
      handlerVar h1 h2 handlerCode source) (bndCode : CodeBoundedW S source)
    (bndSize : wsize handlerCode ≤ S) :
    ∃ handlerExtra targetPost targetResult,
      StackSemEvaluate.evaluate
        (.call (some (continuationTarget,0,l1,l2)) destination (some (compiled,h1,h2)),
          {moved with clock := moved.clock+(bodyExtra+handlerExtra)}) = (targetResult,targetPost) ∧
      compCorrectResult ac k frame payload source sourcePost targetPost result targetResult lens ∧
      handlerExtra + S * sourcePost.clock ≤ S * bodyPost.clock + wsizeRes handlerCode result ∧
      (∀ Sc Sl Sr, Sr ≤ Sc →
        InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr compiled
          {target with clock := target.clock+handlerExtra} ≤
          InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr handlerCode
            (WordSemStateFiniteExact.setVar handlerVar value bodyPost)) := by
  obtain ⟨valid,domain,sourceContinuation,continuationIH⟩ := sourceHandlerExceptionContinuation
    ac values names retCode l1 l2 dest args handlerVar h1 h2 handlerCode source sourcePost bodyPost
    result xs args1 prog ss envs location value guards ih nonzero wholeRun notError bodyRun
  have locationEq : location = .loc h1 h2 := by
    by_contra different
    exact valid different
  obtain ⟨handlerExtra,targetPost,targetResult,handlerRun,conclusion,bndCont,rvCont⟩ :=
    simulateHandlerExceptionContinuationB ac k frame payload source sourcePost bodyPost originalTarget target
      lens prior values names retCode handlerCode l1 l2 h1 h2 handlerVar dest args xs args1 prog ss envs
      guards ih conventions flat maximum nonzero result wholeRun notError location value
      bodyRun calleeSize calleeFrame bodyConclusion bs bsPost n nPost compiled compilation lengthBound
      bitmapBound bitmapPrefix labels S ihB bndCode bndSize
  have exceptionRun : StackSemEvaluate.evaluate
      (calleeCode,{StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
        clock := (StackSemStateOps.decClock moved).clock+bodyExtra}) =
      (some (.exception (.loc h1 h2)),target) := by
    simpa only [locationEq] using calleeRun
  exact ⟨handlerExtra,targetPost,targetResult,
    returningHandlerCallExceptionRun moved target targetPost l1 l2 h1 h2 bodyExtra handlerExtra
      destination calleeCode continuationTarget compiled targetResult found movedNonzero exceptionRun
      handlerRun,conclusion,bndCont,rvCont⟩

theorem normalCompiledHandlerCallFromHistoryB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (k frame payload : Nat)
    (source sourcePost bodyPost : WordSemStateFiniteExact width (Nat × C) F)
    (originalTarget target : StackSemStateFiniteExact width C F) (lens : List Nat)
    (prior : stateRel ac k frame payload source originalTarget lens 0)
    (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode handlerCode : WordLangProgHOL (BitVec width))
    (l1 l2 h1 h2 handlerVar : Nat) (dest : Option Nat) (args : List Nat)
    (xs args1 : List (WordLocW width)) (prog : WordLangProgHOL (BitVec width))
    (ss : Option Nat) (envs : Spt (WordLocW width) × Spt (WordLocW width))
    (guards : CallReturning.SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs)
    (ih : InductionHypotheses ac values names retCode l1 l2 dest args handlerVar h1 h2 handlerCode source)
    (conventions : postAllocConventionsHOL k
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) = true)
    (flat : flatExpConventions
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) = true)
    (maximum : maxVarHOL
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) < 2*payload+2*k)
    (nonzero : source.clock ≠ 0) (result : Option (WordSemResult width))
    (wholeRun : WordSemStateFiniteExact.evaluate
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) source = (result,sourcePost))
    (notError : result ≠ some .error)
    (location : WordLocW width) (returnedValues : List (WordLocW width))
    (bodyRun : WordSemStateFiniteExact.evaluate prog
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
          (WordSemStateFiniteExact.decClock source))) =
      (some (.result location returnedValues),bodyPost))
    (calleeSize calleeFrame : Nat)
    (bodyConclusion : compCorrectResult ac k calleeSize calleeFrame
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
          (WordSemStateFiniteExact.decClock source))) bodyPost target
      (some (.result location returnedValues)) (some (.result location)) (payload::lens))
    (moved : StackSemStateFiniteExact width C F) (destination : Sum Nat Nat)
    (calleeCode : HolProg width) (bodyExtra : Nat)
    (found : StackSemControl.findCode destination (moved.regs.eraseEq 0) moved.code = some calleeCode)
    (calleeRun : StackSemEvaluate.evaluate
      (calleeCode,{StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
        clock := (StackSemStateOps.decClock moved).clock+bodyExtra}) =
      (some (.result location),target))
    (bs savedBs retBs handlerBs : AppList (BitVec width))
    (n savedIndex retIndex handlerIndex : Nat)
    (destinationCode savedCode returnCode handlerTarget compiled : HolProg width)
    (destinationCompile : callDestNative dest args (k,frame,payload) = (destinationCode,destination))
    (savedCompile : wLiveNative names (bs,n) (k,frame,payload) = (savedCode,(savedBs,savedIndex)))
    (returnCompile : compNative ac false retCode (savedBs,savedIndex) (k,frame,payload) =
      (returnCode,(retBs,retIndex)))
    (handlerCompile : compNative ac false handlerCode (retBs,retIndex) (k,frame,payload) =
      (handlerTarget,(handlerBs,handlerIndex)))
    (compilation : compNative ac false
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) (bs,n) (k,frame,payload) =
      (compiled,(handlerBs,handlerIndex)))
    (lengthBound : (appListAppend bs).length ≤ n)
    (bitmapBound : n-(appListAppend bs).length ≤ originalTarget.bitmaps.length)
    (bitmapPrefix : (appListAppend handlerBs).IsPrefix
      (originalTarget.bitmaps.drop (n-(appListAppend bs).length)))
    (labels : ∀ loc, StackSem.getLabelsExact compiled loc → StackSem.locCheckExact originalTarget.code loc)
    (preludeRun : StackSemEvaluate.evaluate
      (.seq destinationCode (.seq savedCode (.seq (pushHandlerNative false h1 h2 (k,frame,payload))
        (stackHandlerArgsNative false destination (args.length+1) (k,frame,payload)))),originalTarget) =
      (none,moved))
    (S : Nat) (ihB : InductionHypothesesB ac S values names retCode l1 l2 dest args
      handlerVar h1 h2 handlerCode source) (bndCode : CodeBoundedW S source)
    (bndSize : wsize ((.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) : WordLangProgHOL (BitVec width)) ≤ S)
    (bodyBound : bodyExtra + S * bodyPost.clock ≤ S * (source.clock - 1) + wsize prog)
    (bodyRv : ∀ Sc Sl Sr, Sr ≤ Sc →
      InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr calleeCode
        {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
          clock := (StackSemStateOps.decClock moved).clock + bodyExtra} ≤
        InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr prog
          (WordSemStateFiniteExact.callEnv args1 ss
            (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
              (WordSemStateFiniteExact.decClock source)))) :
    ∃ extra targetPost targetResult,
      StackSemEvaluate.evaluate (compiled,{originalTarget with clock := originalTarget.clock+extra}) =
        (targetResult,targetPost) ∧
      compCorrectResult ac k frame payload source sourcePost targetPost result targetResult lens ∧
      extra + S * sourcePost.clock ≤ S * source.clock + wsizeRes ((.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) : WordLangProgHOL (BitVec width)) result ∧
      (∀ Sc Sl Sr, Sr ≤ Sc →
        InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr compiled
          {originalTarget with clock := originalTarget.clock + extra} ≤
          InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr
            (.call (some (values,names,retCode,l1,l2)) dest args
              (some (handlerVar,handlerCode,h1,h2))) source) := by
  have contSize : wsize retCode ≤ S := by simp only [wsize, wsizePair] at bndSize ⊢; omega
  have free := completeHandlerPreludeClockFree (C := C) (F := F) k frame payload h1 h2 dest args names
    (bs,n) (savedBs,savedIndex) destinationCode savedCode destination destinationCompile savedCompile
  have fixed := free originalTarget originalTarget.clock
  change StackSemEvaluate.evaluate
    (.seq destinationCode (.seq savedCode (.seq (pushHandlerNative false h1 h2 (k,frame,payload))
      (stackHandlerArgsNative false destination (args.length+1) (k,frame,payload)))),originalTarget) =
    (Prod.map id (fun state => {state with clock := originalTarget.clock}))
      (StackSemEvaluate.evaluate
        (.seq destinationCode (.seq savedCode (.seq (pushHandlerNative false h1 h2 (k,frame,payload))
          (stackHandlerArgsNative false destination (args.length+1) (k,frame,payload)))),originalTarget)) at fixed
  rw [preludeRun] at fixed
  have clockEq : moved.clock = originalTarget.clock :=
    congrArg (fun state => state.clock) (Prod.mk.inj fixed).2
  have movedNonzero : moved.clock ≠ 0 := by
    rw [clockEq,← prior.1]
    exact nonzero
  have growth := handlerCalleeHistoryGrowth originalTarget moved target
    (.seq destinationCode (.seq savedCode (.seq (pushHandlerNative false h1 h2 (k,frame,payload))
      (stackHandlerArgsNative false destination (args.length+1) (k,frame,payload)))))
    calleeCode l1 l2 bodyExtra (some (.result location)) preludeRun calleeRun
  obtain ⟨continuationLength,continuationBound,continuationPrefix,continuationLabels⟩ :=
    handlerReturningCompilationContext ac k frame payload values names retCode handlerCode l1 l2 h1 h2 handlerVar
      dest args bs savedBs retBs handlerBs n savedIndex retIndex handlerIndex destinationCode savedCode
      returnCode handlerTarget compiled destination originalTarget destinationCompile savedCompile
      returnCompile handlerCompile compilation lengthBound bitmapBound bitmapPrefix labels
  have bodyLabels : ∀ loc, StackSem.getLabelsExact returnCode loc →
      StackSem.locCheckExact target.code loc := by
    intro loc member
    exact LocationLabels.locCheckSubset originalTarget.code target.code growth.2 loc
      (continuationLabels loc member)
  obtain ⟨continuationExtra,targetPost,targetResult,callRun,conclusion,bndCont,rvCont⟩ :=
    normalHandlerCallFromCalleeB ac k frame payload source sourcePost bodyPost originalTarget target
      lens prior values names retCode handlerCode l1 l2 h1 h2 handlerVar dest args xs args1 prog ss envs
      guards ih conventions flat maximum nonzero result wholeRun notError location returnedValues
      bodyRun calleeSize calleeFrame bodyConclusion moved destination calleeCode handlerTarget bodyExtra found movedNonzero calleeRun
      savedBs retBs savedIndex retIndex returnCode returnCompile
      continuationLength (continuationBound.trans growth.1.length_le)
      (continuationPrefix.trans (growth.1.drop _)) bodyLabels S ihB bndCode contSize
  refine ⟨bodyExtra+continuationExtra,targetPost,targetResult,
    completeHandlerCallFromPrelude ac k frame payload values names retCode handlerCode l1 l2 handlerVar
      h1 h2 dest args bs savedBs retBs handlerBs n savedIndex retIndex handlerIndex destinationCode savedCode
      returnCode handlerTarget compiled destination originalTarget moved targetPost
      (bodyExtra+continuationExtra) targetResult destinationCompile savedCompile returnCompile handlerCompile
      compilation preludeRun callRun,conclusion,
    callBound nonzero (CodeBoundedW.findCode guards.2.2.1 bndCode) bodyBound bndCont
      (wsizeRes_call_ret values names retCode l1 l2 dest args (some (handlerVar,handlerCode,h1,h2)) result), ?_⟩
  intro Sc Sl Sr hSr
  rw [completeHandlerCallFromPreludeRv Sc Sl Sr ac k frame payload values names retCode handlerCode
    l1 l2 handlerVar h1 h2 dest args bs savedBs retBs handlerBs n savedIndex retIndex handlerIndex
    destinationCode savedCode returnCode handlerTarget compiled destination originalTarget moved
    (bodyExtra + continuationExtra) destinationCompile savedCompile returnCompile handlerCompile
    compilation preludeRun]
  have hnzM : moved.clock + (bodyExtra + continuationExtra) ≠ 0 := by omega
  have hdecM : StackSemStateOps.decClock
      (StackSemStateOps.setVar 0 (.loc l1 l2) {moved with clock := moved.clock + (bodyExtra + continuationExtra)}) =
      {{StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
          clock := (StackSemStateOps.decClock moved).clock + bodyExtra} with
        clock := ((StackSemStateOps.decClock moved).clock + bodyExtra) + continuationExtra} := by
    simp only [StackSemStateOps.setVar, StackSemStateOps.decClock]; congr 1; omega
  obtain ⟨_, _, popped, _, _, _, _, _, hpop, hdom, hval, _, _⟩ := sourceHandlerReturningContinuation
    ac values names retCode l1 l2 dest args handlerVar h1 h2 handlerCode source sourcePost bodyPost
    result xs args1 prog ss envs location returnedValues guards ih nonzero wholeRun notError bodyRun
  have locationEq : location = .loc l1 l2 := by
    by_contra different; exact hval (Or.inl different)
  have normalRun : StackSemEvaluate.evaluate
      (calleeCode, {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
        clock := (StackSemStateOps.decClock moved).clock + bodyExtra}) =
      (some (.result (.loc l1 l2)), target) := by simpa only [locationEq] using calleeRun
  have hextCallee := Compiler.Backend.StackProps.evaluateAddClock continuationExtra calleeCode
    {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
      clock := (StackSemStateOps.decClock moved).clock + bodyExtra}
    (some (.result (.loc l1 l2))) target ⟨normalRun, by simp⟩
  conv_lhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]
  simp only [found, hnzM, ↓reduceDIte, hdecM, hextCallee, ne_eq, not_true_eq_false, ↓reduceIte]
  rw [InitECandidate.Solver.RvBound.stackRvBudget_addClock Sc Sl Sr calleeCode _ _ target
    continuationExtra normalRun (by simp)]
  rw [InitECandidate.Solver.RvBound.stackRvBudget_seq_budgetZero_none Sc Sl Sr rfl
    (StackSemEvaluate.evaluate_skip _)]
  obtain ⟨gGet, gBad, gFind, gValid, gCut⟩ := guards
  conv_rhs => rw [InitECandidate.Solver.RvBound.wordRvBudget]
  simp only [gGet, gBad, Bool.false_eq_true, ↓reduceIte, gFind, gValid, gCut, nonzero, ↓reduceDIte]
  rw [WordSemStateFiniteExact.fix_clock_evaluate, bodyRun]
  dsimp only
  rw [if_neg hval, hpop]
  dsimp only
  rw [if_pos hdom]
  have hcw := callDestWeight_le_Sc hSr destination
  have hb1 := bodyRv Sc Sl Sr hSr
  have hb2 := rvCont Sc Sl Sr hSr
  rw [hpop, Option.getD_some] at hb2
  exact Nat.add_le_add (Nat.add_le_add hcw hb1) hb2

theorem exceptionCompiledHandlerCallFromHistoryB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (k frame payload : Nat)
    (source sourcePost bodyPost : WordSemStateFiniteExact width (Nat × C) F)
    (originalTarget target : StackSemStateFiniteExact width C F) (lens : List Nat)
    (prior : stateRel ac k frame payload source originalTarget lens 0)
    (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode handlerCode : WordLangProgHOL (BitVec width))
    (l1 l2 h1 h2 handlerVar : Nat) (dest : Option Nat) (args : List Nat)
    (xs args1 : List (WordLocW width)) (prog : WordLangProgHOL (BitVec width))
    (ss : Option Nat) (envs : Spt (WordLocW width) × Spt (WordLocW width))
    (guards : CallReturning.SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs)
    (ih : InductionHypotheses ac values names retCode l1 l2 dest args handlerVar h1 h2 handlerCode source)
    (conventions : postAllocConventionsHOL k
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) = true)
    (flat : flatExpConventions
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) = true)
    (maximum : maxVarHOL
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) < 2*payload+2*k)
    (nonzero : source.clock ≠ 0) (result : Option (WordSemResult width))
    (wholeRun : WordSemStateFiniteExact.evaluate
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) source = (result,sourcePost))
    (notError : result ≠ some .error)
    (location value : WordLocW width)
    (bodyRun : WordSemStateFiniteExact.evaluate prog
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
          (WordSemStateFiniteExact.decClock source))) =
      (some (.exception location value),bodyPost))
    (calleeSize calleeFrame : Nat)
    (bodyConclusion : compCorrectResult ac k calleeSize calleeFrame
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
          (WordSemStateFiniteExact.decClock source))) bodyPost target
      (some (.exception location value)) (some (.exception location)) (payload::lens))
    (moved : StackSemStateFiniteExact width C F) (destination : Sum Nat Nat)
    (calleeCode : HolProg width) (bodyExtra : Nat)
    (found : StackSemControl.findCode destination (moved.regs.eraseEq 0) moved.code = some calleeCode)
    (calleeRun : StackSemEvaluate.evaluate
      (calleeCode,{StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
        clock := (StackSemStateOps.decClock moved).clock+bodyExtra}) =
      (some (.exception location),target))
    (bs savedBs retBs handlerBs : AppList (BitVec width))
    (n savedIndex retIndex handlerIndex : Nat)
    (destinationCode savedCode returnCode handlerTarget compiled : HolProg width)
    (destinationCompile : callDestNative dest args (k,frame,payload) = (destinationCode,destination))
    (savedCompile : wLiveNative names (bs,n) (k,frame,payload) = (savedCode,(savedBs,savedIndex)))
    (returnCompile : compNative ac false retCode (savedBs,savedIndex) (k,frame,payload) =
      (returnCode,(retBs,retIndex)))
    (handlerCompile : compNative ac false handlerCode (retBs,retIndex) (k,frame,payload) =
      (handlerTarget,(handlerBs,handlerIndex)))
    (compilation : compNative ac false
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) (bs,n) (k,frame,payload) =
      (compiled,(handlerBs,handlerIndex)))
    (lengthBound : (appListAppend bs).length ≤ n)
    (bitmapBound : n-(appListAppend bs).length ≤ originalTarget.bitmaps.length)
    (bitmapPrefix : (appListAppend handlerBs).IsPrefix
      (originalTarget.bitmaps.drop (n-(appListAppend bs).length)))
    (labels : ∀ loc, StackSem.getLabelsExact compiled loc → StackSem.locCheckExact originalTarget.code loc)
    (preludeRun : StackSemEvaluate.evaluate
      (.seq destinationCode (.seq savedCode (.seq (pushHandlerNative false h1 h2 (k,frame,payload))
        (stackHandlerArgsNative false destination (args.length+1) (k,frame,payload)))),originalTarget) =
      (none,moved))
    (S : Nat) (ihB : InductionHypothesesB ac S values names retCode l1 l2 dest args
      handlerVar h1 h2 handlerCode source) (bndCode : CodeBoundedW S source)
    (bndSize : wsize ((.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) : WordLangProgHOL (BitVec width)) ≤ S)
    (bodyBound : bodyExtra + S * bodyPost.clock ≤ S * (source.clock - 1) + wsize prog)
    (bodyRv : ∀ Sc Sl Sr, Sr ≤ Sc →
      InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr calleeCode
        {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
          clock := (StackSemStateOps.decClock moved).clock + bodyExtra} ≤
        InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr prog
          (WordSemStateFiniteExact.callEnv args1 ss
            (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
              (WordSemStateFiniteExact.decClock source)))) :
    ∃ extra targetPost targetResult,
      StackSemEvaluate.evaluate (compiled,{originalTarget with clock := originalTarget.clock+extra}) =
        (targetResult,targetPost) ∧
      compCorrectResult ac k frame payload source sourcePost targetPost result targetResult lens ∧
      extra + S * sourcePost.clock ≤ S * source.clock + wsizeRes ((.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) : WordLangProgHOL (BitVec width)) result ∧
      (∀ Sc Sl Sr, Sr ≤ Sc →
        InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr compiled
          {originalTarget with clock := originalTarget.clock + extra} ≤
          InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr
            (.call (some (values,names,retCode,l1,l2)) dest args
              (some (handlerVar,handlerCode,h1,h2))) source) := by
  have contSize : wsize handlerCode ≤ S := by simp only [wsize, wsizePair] at bndSize ⊢; omega
  have free := completeHandlerPreludeClockFree (C := C) (F := F) k frame payload h1 h2 dest args names
    (bs,n) (savedBs,savedIndex) destinationCode savedCode destination destinationCompile savedCompile
  have fixed := free originalTarget originalTarget.clock
  change StackSemEvaluate.evaluate
    (.seq destinationCode (.seq savedCode (.seq (pushHandlerNative false h1 h2 (k,frame,payload))
      (stackHandlerArgsNative false destination (args.length+1) (k,frame,payload)))),originalTarget) =
    (Prod.map id (fun state => {state with clock := originalTarget.clock}))
      (StackSemEvaluate.evaluate
        (.seq destinationCode (.seq savedCode (.seq (pushHandlerNative false h1 h2 (k,frame,payload))
          (stackHandlerArgsNative false destination (args.length+1) (k,frame,payload)))),originalTarget)) at fixed
  rw [preludeRun] at fixed
  have clockEq : moved.clock = originalTarget.clock :=
    congrArg (fun state => state.clock) (Prod.mk.inj fixed).2
  have movedNonzero : moved.clock ≠ 0 := by
    rw [clockEq,← prior.1]
    exact nonzero
  have growth := handlerCalleeHistoryGrowth originalTarget moved target
    (.seq destinationCode (.seq savedCode (.seq (pushHandlerNative false h1 h2 (k,frame,payload))
      (stackHandlerArgsNative false destination (args.length+1) (k,frame,payload)))))
    calleeCode l1 l2 bodyExtra (some (.exception location)) preludeRun calleeRun
  obtain ⟨continuationLength,continuationBound,continuationPrefix,continuationLabels⟩ :=
    handlerExceptionCompilationContext ac k frame payload values names retCode handlerCode l1 l2 h1 h2 handlerVar
      dest args bs savedBs retBs handlerBs n savedIndex retIndex handlerIndex destinationCode savedCode
      returnCode handlerTarget compiled destination originalTarget destinationCompile savedCompile
      returnCompile handlerCompile compilation lengthBound bitmapBound bitmapPrefix labels
  have bodyLabels : ∀ loc, StackSem.getLabelsExact handlerTarget loc →
      StackSem.locCheckExact target.code loc := by
    intro loc member
    exact LocationLabels.locCheckSubset originalTarget.code target.code growth.2 loc
      (continuationLabels loc member)
  obtain ⟨continuationExtra,targetPost,targetResult,callRun,conclusion,bndCont,rvCont⟩ :=
    exceptionHandlerCallFromCalleeB ac k frame payload source sourcePost bodyPost originalTarget target
      lens prior values names retCode handlerCode l1 l2 h1 h2 handlerVar dest args xs args1 prog ss envs
      guards ih conventions flat maximum nonzero result wholeRun notError location value
      bodyRun calleeSize calleeFrame bodyConclusion moved destination calleeCode (.seq .skip (copyRetNative false true (k,frame,payload) values
        (popHandlerNative false (k,frame,payload) returnCode))) bodyExtra found movedNonzero calleeRun
      retBs handlerBs retIndex handlerIndex handlerTarget handlerCompile
      continuationLength (continuationBound.trans growth.1.length_le)
      (continuationPrefix.trans (growth.1.drop _)) bodyLabels S ihB bndCode contSize
  refine ⟨bodyExtra+continuationExtra,targetPost,targetResult,
    completeHandlerCallFromPrelude ac k frame payload values names retCode handlerCode l1 l2 handlerVar
      h1 h2 dest args bs savedBs retBs handlerBs n savedIndex retIndex handlerIndex destinationCode savedCode
      returnCode handlerTarget compiled destination originalTarget moved targetPost
      (bodyExtra+continuationExtra) targetResult destinationCompile savedCompile returnCompile handlerCompile
      compilation preludeRun callRun,conclusion,
    callBound nonzero (CodeBoundedW.findCode guards.2.2.1 bndCode) bodyBound bndCont
      (wsizeRes_call_handler values names retCode l1 l2 dest args handlerVar h1 h2 handlerCode result), ?_⟩
  intro Sc Sl Sr hSr
  rw [completeHandlerCallFromPreludeRv Sc Sl Sr ac k frame payload values names retCode handlerCode
    l1 l2 handlerVar h1 h2 dest args bs savedBs retBs handlerBs n savedIndex retIndex handlerIndex
    destinationCode savedCode returnCode handlerTarget compiled destination originalTarget moved
    (bodyExtra + continuationExtra) destinationCompile savedCompile returnCompile handlerCompile
    compilation preludeRun]
  have hnzM : moved.clock + (bodyExtra + continuationExtra) ≠ 0 := by omega
  have hdecM : StackSemStateOps.decClock
      (StackSemStateOps.setVar 0 (.loc l1 l2) {moved with clock := moved.clock + (bodyExtra + continuationExtra)}) =
      {{StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
          clock := (StackSemStateOps.decClock moved).clock + bodyExtra} with
        clock := ((StackSemStateOps.decClock moved).clock + bodyExtra) + continuationExtra} := by
    simp only [StackSemStateOps.setVar, StackSemStateOps.decClock]; congr 1; omega
  obtain ⟨hval, hdom, _, _⟩ := sourceHandlerExceptionContinuation
    ac values names retCode l1 l2 dest args handlerVar h1 h2 handlerCode source sourcePost bodyPost
    result xs args1 prog ss envs location value guards ih nonzero wholeRun notError bodyRun
  have locationEq : location = .loc h1 h2 := by
    by_contra different; exact hval different
  have excRun : StackSemEvaluate.evaluate
      (calleeCode, {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
        clock := (StackSemStateOps.decClock moved).clock + bodyExtra}) =
      (some (.exception (.loc h1 h2)), target) := by simpa only [locationEq] using calleeRun
  have hextCallee := Compiler.Backend.StackProps.evaluateAddClock continuationExtra calleeCode
    {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
      clock := (StackSemStateOps.decClock moved).clock + bodyExtra}
    (some (.exception (.loc h1 h2))) target ⟨excRun, by simp⟩
  conv_lhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]
  simp only [found, hnzM, ↓reduceDIte, hdecM, hextCallee, ne_eq, not_true_eq_false, ↓reduceIte]
  rw [InitECandidate.Solver.RvBound.stackRvBudget_addClock Sc Sl Sr calleeCode _ _ target
    continuationExtra excRun (by simp)]
  obtain ⟨gGet, gBad, gFind, gValid, gCut⟩ := guards
  conv_rhs => rw [InitECandidate.Solver.RvBound.wordRvBudget]
  simp only [gGet, gBad, Bool.false_eq_true, ↓reduceIte, gFind, gValid, gCut, nonzero, ↓reduceDIte]
  rw [WordSemStateFiniteExact.fix_clock_evaluate, bodyRun]
  dsimp only
  rw [if_neg hval, if_pos hdom]
  have hcw := callDestWeight_le_Sc hSr destination
  have hb1 := bodyRv Sc Sl Sr hSr
  have hb2 := rvCont Sc Sl Sr hSr
  exact Nat.add_le_add (Nat.add_le_add hcw hb1) hb2

theorem simulateSuccessfulHandlerCallB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (k frame payload : Nat)
    (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode : WordLangProgHOL (BitVec width)) (l1 l2 : Nat)
    (dest : Option Nat) (args : List Nat)
    (handlerVar h1 h2 : Nat) (handlerCode : WordLangProgHOL (BitVec width))
    (source sourcePost bodyPost : WordSemStateFiniteExact width (Nat × C) F)
    (result bodyResult : Option (WordSemResult width))
    (target : StackSemStateFiniteExact width C F) (lens : List Nat)
    (xs args1 : List (WordLocW width)) (prog : WordLangProgHOL (BitVec width))
    (ss : Option Nat) (envs : Spt (WordLocW width) × Spt (WordLocW width))
    (bs savedBitmaps retBs handlerBs : AppList (BitVec width))
    (n savedIndex retIndex handlerIndex : Nat)
    (destinationCode savedCode returnCode handlerTarget compiled : HolProg width) (destination : Sum Nat Nat)
    (guards : CallReturning.SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs)
    (related : stateRel ac k frame payload source target lens 0)
    (conventions : postAllocConventionsHOL k
      (.call (some (values, names, retCode, l1, l2)) dest args (some (handlerVar,handlerCode,h1,h2))) = true)
    (flat : flatExpConventions
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) = true)
    (maximum : maxVarHOL
      (.call (some (values, names, retCode, l1, l2)) dest args (some (handlerVar,handlerCode,h1,h2))) < 2 * payload + 2 * k)
    (destinationCompile : callDestNative dest args (k, frame, payload) = (destinationCode, destination))
    (savedCompile : wLiveNative names (bs, n) (k, frame, payload) = (savedCode, (savedBitmaps, savedIndex)))
    (returnCompile : compNative ac false retCode (savedBitmaps,savedIndex) (k,frame,payload) =
      (returnCode,(retBs,retIndex)))
    (handlerCompile : compNative ac false handlerCode (retBs,retIndex) (k,frame,payload) =
      (handlerTarget,(handlerBs,handlerIndex)))
    (compilation : compNative ac false
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) (bs,n) (k,frame,payload) =
      (compiled,(handlerBs,handlerIndex)))
    (bitmapLength : (appListAppend bs).length ≤ n)
    (bitmapBound : n - (appListAppend bs).length ≤ target.bitmaps.length)
    (bitmapPrefix : (appListAppend handlerBs).IsPrefix
      (target.bitmaps.drop (n - (appListAppend bs).length)))
    (labels : ∀ loc, StackSem.getLabelsExact compiled loc → StackSem.locCheckExact target.code loc)
    (room : 3 ≤ target.stackSpace)
    (space : (if max (maxVarHOL prog / 2 + 1-k) (args1.length-k) = 0 then 0
      else max (maxVarHOL prog / 2 + 1-k) (args1.length-k)+1) ≤ target.stackSpace-3)
    (nonzero : source.clock ≠ 0)
    (wholeExecution : WordSemStateFiniteExact.evaluate
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) source = (result,sourcePost))
    (notError : result ≠ some .error)
    (bodyRun : WordSemStateFiniteExact.evaluate prog
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
          (WordSemStateFiniteExact.decClock source))) = (bodyResult,bodyPost))
    (hypotheses : InductionHypotheses ac values names retCode l1 l2 dest args
      handlerVar h1 h2 handlerCode source)
    (S : Nat) (ihB : InductionHypothesesB ac S values names retCode l1 l2 dest args
      handlerVar h1 h2 handlerCode source) (bndCode : CodeBoundedW S source)
    (bndSize : wsize ((.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) : WordLangProgHOL (BitVec width)) ≤ S) :
    ∃ extra targetFinal targetResult,
      StackSemEvaluate.evaluate (compiled,{target with clock := target.clock+extra}) =
        (targetResult,targetFinal) ∧
      compCorrectResult ac k frame payload source sourcePost targetFinal result targetResult lens ∧
      extra + S * sourcePost.clock ≤ S * source.clock + wsizeRes ((.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) : WordLangProgHOL (BitVec width)) result ∧
      (∀ Sc Sl Sr, Sr ≤ Sc →
        InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr compiled
          {target with clock := target.clock + extra} ≤
          InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr
            (.call (some (values,names,retCode,l1,l2)) dest args
              (some (handlerVar,handlerCode,h1,h2))) source) := by
  have postClock : sourcePost.clock ≤ bodyPost.clock :=
    returningCallPostClock values names retCode l1 l2 dest args (some (handlerVar,handlerCode,h1,h2))
      source sourcePost bodyPost result bodyResult xs args1 prog ss envs guards.1 guards.2.1
      guards.2.2.1 guards.2.2.2.1 guards.2.2.2.2 nonzero bodyRun wholeExecution
  have progSize := CodeBoundedW.findCode guards.2.2.1 bndCode
  have returnPrefix := compImpIsPrefix ac false retCode (savedBitmaps,savedIndex) (k,frame,payload)
    returnCode (retBs,retIndex) returnCompile
  have handlerPrefix := compImpIsPrefix ac false handlerCode (retBs,retIndex) (k,frame,payload)
    handlerTarget (handlerBs,handlerIndex) handlerCompile
  have savedPrefix := returnPrefix.trans (handlerPrefix.trans bitmapPrefix)
  have handlerLocation : StackSem.locCheckExact target.code (h1,h2) := by
    apply labels (h1,h2)
    have shape := compilation
    simp only [compNative,destinationCompile,savedCompile,returnCompile,handlerCompile,
      Bool.false_eq_true,if_false,Prod.mk.injEq] at shape
    obtain ⟨rfl,_⟩ := shape
    simp only [StackSem.getLabelsExact,or_true,true_or]
  obtain ⟨destinationTarget,saved,header,moved,entry,calleeTarget,calleeCode,body,
    calleeSize,calleeFrame,bodyExtra,targetResult,destinationRun,savedRun,pushRun,argumentsRun,
    found,calleeShape,allocationRun,bodyTargetRun,calleeRun,bodyConclusion,bodyBound,bodyRv⟩ :=
    simulateHandlerCalleeBodyB ac k frame payload values names retCode l1 l2 dest args handlerVar h1 h2
      handlerCode source sourcePost bodyPost result bodyResult target lens xs args1 prog ss envs bs
      savedBitmaps n savedIndex destinationCode savedCode destination guards related conventions maximum
      destinationCompile savedCompile bitmapLength bitmapBound savedPrefix room handlerLocation space
      nonzero wholeExecution notError bodyRun hypotheses S ihB bndCode
  have witnessBound : bodyExtra + S * sourcePost.clock ≤ S * source.clock +
      wsizeRes ((.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) : WordLangProgHOL (BitVec width)) result :=
    callBound1 nonzero progSize bodyBound postClock
  have preludeRun : StackSemEvaluate.evaluate
      (.seq destinationCode (.seq savedCode (.seq (pushHandlerNative false h1 h2 (k,frame,payload))
        (stackHandlerArgsNative false destination (args.length+1) (k,frame,payload)))),target) =
      (none,moved) := by
    rw [StackSemEvaluate.evaluate_seq,StackSemEvaluateClock.fixClockEvaluate,destinationRun]
    simp only
    rw [StackSemEvaluate.evaluate_seq,StackSemEvaluateClock.fixClockEvaluate,savedRun]
    simp only
    rw [StackSemEvaluate.evaluate_seq,StackSemEvaluateClock.fixClockEvaluate,pushRun]
    exact argumentsRun
  have free := completeHandlerPreludeClockFree (C := C) (F := F) k frame payload h1 h2 dest args names
    (bs,n) (savedBitmaps,savedIndex) destinationCode savedCode destination destinationCompile savedCompile
  have fixed := free target target.clock
  change StackSemEvaluate.evaluate
    (.seq destinationCode (.seq savedCode (.seq (pushHandlerNative false h1 h2 (k,frame,payload))
      (stackHandlerArgsNative false destination (args.length+1) (k,frame,payload)))),target) =
    (Prod.map id (fun state => {state with clock := target.clock}))
      (StackSemEvaluate.evaluate
        (.seq destinationCode (.seq savedCode (.seq (pushHandlerNative false h1 h2 (k,frame,payload))
          (stackHandlerArgsNative false destination (args.length+1) (k,frame,payload)))),target)) at fixed
  rw [preludeRun] at fixed
  have clockEq : moved.clock = target.clock := congrArg (fun state => state.clock) (Prod.mk.inj fixed).2
  have movedNonzero : moved.clock ≠ 0 := by rw [clockEq,← related.1]; exact nonzero
  have hwordBase : ∀ Sc Sl Sr,
      Sc + InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr prog
        (WordSemStateFiniteExact.callEnv args1 ss
          (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
            (WordSemStateFiniteExact.decClock source))) ≤
      InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr
        (.call (some (values,names,retCode,l1,l2)) dest args
          (some (handlerVar,handlerCode,h1,h2))) source := by
    intro Sc Sl Sr
    obtain ⟨gGet, gBad, gFind, gValid, gCut⟩ := guards
    conv_rhs => rw [InitECandidate.Solver.RvBound.wordRvBudget]
    simp only [gGet, gBad, Bool.false_eq_true, ↓reduceIte, gFind, gValid, gCut, nonzero, ↓reduceDIte]
    rw [WordSemStateFiniteExact.fix_clock_evaluate, bodyRun]
    cases bodyResult with
    | none => dsimp only; omega
    | some r =>
      cases r with
      | result loc ys =>
        dsimp only; split_ifs
        · omega
        · cases WordSemStateFiniteExact.popEnv bodyPost <;> (dsimp only; try split_ifs) <;> omega
      | exception loc val =>
        dsimp only; split_ifs <;> omega
      | _ => dsimp only; omega
  have finishTerminal
      (terminal : targetResult = some .timeOut ∨ (∃ value, targetResult = some (.halt value)) ∨
        ∃ event, targetResult = some (.finalFFI event)) :
      ∃ extra targetFinal finalResult,
        StackSemEvaluate.evaluate (compiled,{target with clock := target.clock+extra}) =
          (finalResult,targetFinal) ∧
        compCorrectResult ac k frame payload source sourcePost targetFinal result finalResult lens ∧
        extra + S * sourcePost.clock ≤ S * source.clock + wsizeRes ((.call (some (values,names,retCode,l1,l2)) dest args
          (some (handlerVar,handlerCode,h1,h2))) : WordLangProgHOL (BitVec width)) result ∧
        (∀ Sc Sl Sr, Sr ≤ Sc →
          InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr compiled
            {target with clock := target.clock + extra} ≤
            InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr
              (.call (some (values,names,retCode,l1,l2)) dest args
                (some (handlerVar,handlerCode,h1,h2))) source) := by
    obtain ⟨callRun,conclusion⟩ := terminalHandlerCallFromCallee ac k frame payload calleeSize calleeFrame
      values names retCode handlerCode l1 l2 handlerVar h1 h2 dest args source sourcePost bodyPost
      result bodyResult target moved calleeTarget targetResult lens xs args1 prog ss envs bodyExtra
      destination calleeCode (.seq .skip (copyRetNative false true (k,frame,payload) values
        (popHandlerNative false (k,frame,payload) returnCode))) handlerTarget guards related nonzero
      wholeExecution bodyRun found movedNonzero calleeRun bodyConclusion terminal
    refine ⟨bodyExtra,calleeTarget,targetResult,
      completeHandlerCallFromPrelude ac k frame payload values names retCode handlerCode l1 l2 handlerVar
        h1 h2 dest args bs savedBitmaps retBs handlerBs n savedIndex retIndex handlerIndex destinationCode
        savedCode returnCode handlerTarget compiled destination target moved calleeTarget bodyExtra targetResult
        destinationCompile savedCompile returnCompile handlerCompile compilation preludeRun callRun,conclusion,
      witnessBound, ?_⟩
    intro Sc Sl Sr hSr
    rw [completeHandlerCallFromPreludeRv Sc Sl Sr ac k frame payload values names retCode handlerCode
      l1 l2 handlerVar h1 h2 dest args bs savedBitmaps retBs handlerBs n savedIndex retIndex handlerIndex
      destinationCode savedCode returnCode handlerTarget compiled destination target moved bodyExtra
      destinationCompile savedCompile returnCompile handlerCompile compilation preludeRun]
    have hnzM : moved.clock + bodyExtra ≠ 0 := by omega
    have hdecM : StackSemStateOps.decClock
        (StackSemStateOps.setVar 0 (.loc l1 l2) {moved with clock := moved.clock + bodyExtra}) =
        {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
          clock := (StackSemStateOps.decClock moved).clock + bodyExtra} := by
      simp only [StackSemStateOps.setVar, StackSemStateOps.decClock]; congr 1; omega
    conv_lhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]
    simp only [found, hnzM, ↓reduceDIte, hdecM, calleeRun]
    have hcw := callDestWeight_le_Sc hSr destination
    have hb1 := bodyRv Sc Sl Sr hSr
    have hwb := hwordBase Sc Sl Sr
    rcases terminal with rfl | ⟨_, rfl⟩ | ⟨_, rfl⟩ <;>
      (dsimp only; exact Nat.le_trans (Nat.add_le_add hcw hb1) hwb)
  by_cases matching : bodyResult.map compileResult = targetResult
  · have outcomes := handlerCalleeOutcomeCases values names retCode handlerCode l1 l2 handlerVar h1 h2
      dest args source sourcePost bodyPost result bodyResult xs args1 prog ss envs guards nonzero
      wholeExecution bodyRun notError
    rcases outcomes with ⟨location,returned,rfl⟩ | ⟨location,value,rfl⟩ | timeout | resource | ⟨event,ffi⟩
    · have targetEq : targetResult = some (.result location) := by
        simpa only [Option.map_some,compileResult] using matching.symm
      subst targetResult
      exact normalCompiledHandlerCallFromHistoryB ac k frame payload source sourcePost bodyPost target
        calleeTarget lens related values names retCode handlerCode l1 l2 h1 h2 handlerVar dest args xs args1
        prog ss envs guards hypotheses conventions flat maximum nonzero result wholeExecution notError
        location returned bodyRun calleeSize calleeFrame bodyConclusion moved destination calleeCode
        bodyExtra found calleeRun bs savedBitmaps retBs handlerBs n savedIndex retIndex handlerIndex
        destinationCode savedCode returnCode handlerTarget compiled destinationCompile savedCompile
        returnCompile handlerCompile compilation bitmapLength bitmapBound bitmapPrefix labels preludeRun
        S ihB bndCode bndSize bodyBound bodyRv
    · have targetEq : targetResult = some (.exception location) := by
        simpa only [Option.map_some,compileResult] using matching.symm
      subst targetResult
      exact exceptionCompiledHandlerCallFromHistoryB ac k frame payload source sourcePost bodyPost target
        calleeTarget lens related values names retCode handlerCode l1 l2 h1 h2 handlerVar dest args xs args1
        prog ss envs guards hypotheses conventions flat maximum nonzero result wholeExecution notError
        location value bodyRun calleeSize calleeFrame bodyConclusion moved destination calleeCode
        bodyExtra found calleeRun bs savedBitmaps retBs handlerBs n savedIndex retIndex handlerIndex
        destinationCode savedCode returnCode handlerTarget compiled destinationCompile savedCompile
        returnCompile handlerCompile compilation bitmapLength bitmapBound bitmapPrefix labels preludeRun
        S ihB bndCode bndSize bodyBound bodyRv
    · apply finishTerminal
      left
      simpa only [timeout,Option.map_some,compileResult] using matching.symm
    · apply finishTerminal
      right; left
      exact ⟨.word 1,by simpa only [resource,Option.map_some,compileResult] using matching.symm⟩
    · apply finishTerminal
      right; right
      exact ⟨event,by simpa only [ffi,Option.map_some,compileResult] using matching.symm⟩
  · have mismatch := bodyConclusion
    unfold compCorrectResult at mismatch
    rw [if_pos matching] at mismatch
    exact finishTerminal (Or.inr (Or.inl ⟨.word 2,mismatch.1⟩))

theorem simulateHandlerCallWithGuardsB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (k frame payload : Nat)
    (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode : WordLangProgHOL (BitVec width)) (l1 l2 : Nat)
    (dest : Option Nat) (args : List Nat)
    (handlerVar h1 h2 : Nat) (handlerCode : WordLangProgHOL (BitVec width))
    (source sourcePost : WordSemStateFiniteExact width (Nat × C) F)
    (result : Option (WordSemResult width))
    (target : StackSemStateFiniteExact width C F) (lens : List Nat)
    (xs args1 : List (WordLocW width)) (prog : WordLangProgHOL (BitVec width))
    (ss : Option Nat) (envs : Spt (WordLocW width) × Spt (WordLocW width))
    (bs savedBitmaps retBs handlerBs : AppList (BitVec width))
    (n savedIndex retIndex handlerIndex : Nat)
    (destinationCode savedCode returnCode handlerTarget compiled : HolProg width) (destination : Sum Nat Nat)
    (guards : CallReturning.SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs)
    (related : stateRel ac k frame payload source target lens 0)
    (conventions : postAllocConventionsHOL k
      (.call (some (values, names, retCode, l1, l2)) dest args (some (handlerVar,handlerCode,h1,h2))) = true)
    (flat : flatExpConventions
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) = true)
    (maximum : maxVarHOL
      (.call (some (values, names, retCode, l1, l2)) dest args (some (handlerVar,handlerCode,h1,h2))) < 2 * payload + 2 * k)
    (destinationCompile : callDestNative dest args (k, frame, payload) = (destinationCode, destination))
    (savedCompile : wLiveNative names (bs, n) (k, frame, payload) = (savedCode, (savedBitmaps, savedIndex)))
    (returnCompile : compNative ac false retCode (savedBitmaps,savedIndex) (k,frame,payload) =
      (returnCode,(retBs,retIndex)))
    (handlerCompile : compNative ac false handlerCode (retBs,retIndex) (k,frame,payload) =
      (handlerTarget,(handlerBs,handlerIndex)))
    (compilation : compNative ac false
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) (bs,n) (k,frame,payload) =
      (compiled,(handlerBs,handlerIndex)))
    (bitmapLength : (appListAppend bs).length ≤ n)
    (bitmapBound : n - (appListAppend bs).length ≤ target.bitmaps.length)
    (bitmapPrefix : (appListAppend handlerBs).IsPrefix
      (target.bitmaps.drop (n - (appListAppend bs).length)))
    (labels : ∀ loc, StackSem.getLabelsExact compiled loc → StackSem.locCheckExact target.code loc)
    (wholeExecution : WordSemStateFiniteExact.evaluate
      (.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) source = (result,sourcePost))
    (notError : result ≠ some .error)
    (hypotheses : InductionHypotheses ac values names retCode l1 l2 dest args
      handlerVar h1 h2 handlerCode source)
    (S : Nat) (ihB : InductionHypothesesB ac S values names retCode l1 l2 dest args
      handlerVar h1 h2 handlerCode source) (bndCode : CodeBoundedW S source)
    (bndSize : wsize ((.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) : WordLangProgHOL (BitVec width)) ≤ S) :
    ∃ extra targetFinal targetResult,
      StackSemEvaluate.evaluate (compiled,{target with clock := target.clock+extra}) =
        (targetResult,targetFinal) ∧
      compCorrectResult ac k frame payload source sourcePost targetFinal result targetResult lens ∧
      extra + S * sourcePost.clock ≤ S * source.clock + wsizeRes ((.call (some (values,names,retCode,l1,l2)) dest args
        (some (handlerVar,handlerCode,h1,h2))) : WordLangProgHOL (BitVec width)) result ∧
      (∀ Sc Sl Sr, Sr ≤ Sc →
        InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr compiled
          {target with clock := target.clock + extra} ≤
          InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr
            (.call (some (values,names,retCode,l1,l2)) dest args
              (some (handlerVar,handlerCode,h1,h2))) source) := by
  have hbound0 := boundZero S wholeExecution
  by_cases room : 3 ≤ target.stackSpace
  · by_cases arguments : Compiler.Backend.WordToStack.stackArgCount destination (args.length+1) k ≤
        target.stackSpace-3
    · by_cases zero : source.clock = 0
      · have location : StackSem.locCheckExact target.code (h1,h2) := by
          apply labels (h1,h2)
          have shape := compilation
          simp only [compNative,destinationCompile,savedCompile,returnCompile,handlerCompile,
            Bool.false_eq_true,if_false,Prod.mk.injEq] at shape
          obtain ⟨rfl,_⟩ := shape
          simp only [StackSem.getLabelsExact,or_true,true_or]
        obtain ⟨targetPost,run,contract⟩ := compiledHandlerCallTimeout ac k frame payload values names
          retCode l1 l2 dest args handlerVar h1 h2 handlerCode source sourcePost result target lens xs
          args1 prog ss envs bs savedBitmaps retBs n savedIndex retIndex destinationCode savedCode
          returnCode destination guards related conventions maximum destinationCompile savedCompile
          returnCompile handlerBs handlerIndex handlerTarget handlerCompile room location bitmapLength
          bitmapBound compiled compilation wholeExecution arguments zero bitmapPrefix
        refine ⟨0,targetPost,some .timeOut,?_,contract,hbound0,?_⟩
        · have unchanged : {target with clock := target.clock+0} = target := by cases target; rfl
          rwa [unchanged]
        · intro Sc Sl Sr _
          have hcz : ({target with clock := target.clock + 0} : StackSemStateFiniteExact width C F).clock = 0 := by
            have := related.1; dsimp only; omega
          rw [CallReturning.stackRvBudget_clock_zero Sc Sl Sr compiled _ hcz]
          exact Nat.zero_le _
      · by_cases calleeSpace : (if max (maxVarHOL prog / 2 + 1-k) (args1.length-k) = 0 then 0
            else max (maxVarHOL prog / 2 + 1-k) (args1.length-k)+1) ≤ target.stackSpace-3
        · rcases bodyRun : WordSemStateFiniteExact.evaluate prog
            (WordSemStateFiniteExact.callEnv args1 ss
              (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2))
                (WordSemStateFiniteExact.decClock source))) with ⟨bodyResult,bodyPost⟩
          exact simulateSuccessfulHandlerCallB ac k frame payload values names retCode l1 l2 dest args
            handlerVar h1 h2 handlerCode source sourcePost bodyPost result bodyResult target lens xs args1
            prog ss envs bs savedBitmaps retBs handlerBs n savedIndex retIndex handlerIndex destinationCode
            savedCode returnCode handlerTarget compiled destination guards related conventions flat maximum
            destinationCompile savedCompile returnCompile handlerCompile compilation bitmapLength bitmapBound
            bitmapPrefix labels room calleeSpace zero wholeExecution notError bodyRun hypotheses
            S ihB bndCode bndSize
        · obtain ⟨targetPost,run,contract⟩ := compiledHandlerCalleeAllocationFailure ac k frame payload values names retCode l1 l2 dest args handlerVar h1 h2
            handlerCode source sourcePost result target lens xs args1 prog ss envs bs savedBitmaps retBs
            n savedIndex retIndex destinationCode savedCode returnCode destination guards related conventions
            maximum destinationCompile savedCompile returnCompile handlerBs handlerIndex handlerTarget compiled
            handlerCompile compilation wholeExecution bitmapLength bitmapBound bitmapPrefix labels
            room arguments zero (by omega)
          refine ⟨0,targetPost,some (.halt (.word 2)),?_,contract,hbound0,?_⟩
          · have unchanged : {target with clock := target.clock+0} = target := by cases target; rfl
            rwa [unchanged]
          · intro Sc Sl Sr hSr
            have retPrefix := (compImpIsPrefix ac false handlerCode (retBs,retIndex) (k,frame,payload)
              handlerTarget (handlerBs,handlerIndex) handlerCompile).trans bitmapPrefix
            have savedPrefix := (compImpIsPrefix ac false retCode (savedBitmaps,savedIndex) (k,frame,payload)
              returnCode (retBs,retIndex) returnCompile).trans retPrefix
            have hloc : StackSem.locCheckExact target.code (h1,h2) := by
              apply labels (h1,h2)
              have shape := compilation
              simp only [compNative,destinationCompile,savedCompile,returnCompile,handlerCompile,
                Bool.false_eq_true,if_false,Prod.mk.injEq] at shape
              obtain ⟨rfl,_⟩ := shape
              simp only [StackSem.getLabelsExact,or_true,true_or]
            obtain ⟨destinationTarget,saved,header,moved,calleeCode,calleeSize,calleeBs,calleePostBs,
              calleeIndex,calleePostIndex,savedHandler,destinationRun,savedRun,pushRun,moveRun,
              savedRelation,prePushRelation,headerRelation,calleeCompile,_,_,_,localSize,found,
              savedLookup,headerState,savedSpace,movedClock,_⟩ :=
              prepareHandlerCalleeDestination ac k frame payload values names retCode l1 l2 dest args
                handlerVar h1 h2 handlerCode source target lens xs args1 prog ss envs bs savedBitmaps n
                savedIndex destinationCode savedCode destination guards related conventions maximum
                destinationCompile savedCompile bitmapLength bitmapBound savedPrefix room hloc arguments
            obtain ⟨body,calleeFrame,calleeShape,_,frameShape,capacity,_,frameDef⟩ := calleeBodyCompilation ac k
              args1.length prog calleeBs calleePostBs calleeIndex calleePostIndex calleeCode calleeSize calleeCompile
            have sizeDef : calleeSize = if max (maxVarHOL prog / 2 + 1-k) (args1.length-k) = 0 then 0
                else max (maxVarHOL prog / 2 + 1-k) (args1.length-k)+1 := by
              rw [← frameDef]
              by_cases hz : calleeFrame = 0
              · simpa only [hz,if_true] using frameShape
              · simpa only [hz,if_false] using frameShape
            have count := CallReturning.stackArgumentCount values names retCode l1 l2 dest args source xs args1
              prog ss envs k frame payload destinationCode destination guards destinationCompile
            have savedUseStack : saved.useStack = true := savedRelation.2.2.2.2.1
            have savedBound := savedRelation.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
            have moveBound := CallReturning.stackArgumentFrameBound ac k frame payload values names retCode l1 l2
              dest args source saved lens xs args1 prog ss envs destinationCode destination guards savedRelation
              (conventionsWithoutHandler k values names retCode l1 l2 dest args
                (some (handlerVar,handlerCode,h1,h2)) conventions)
              (lt_of_le_of_lt (maximumWithoutHandler values names retCode l1 l2 dest args
                (some (handlerVar,handlerCode,h1,h2))) maximum) destinationCompile
            have savedRoom : 3 ≤ saved.stackSpace := by omega
            have resources := CallReturnHandler.pushedHandlerStateResources saved h1 h2 k savedHandler savedRoom
            have headerSpace : header.stackSpace + 3 = target.stackSpace := by rw [headerState]; omega
            obtain ⟨moved',_,_,moveRun',movedState,_,_,movedSpace,_,_⟩ := evaluateHandlerArguments
              k frame payload h1 h2 destination (args.length+1) saved savedHandler savedUseStack savedRoom
              savedBound moveBound (by rw [← headerState]; omega)
            rw [← headerState] at moveRun' movedState movedSpace
            have sameMoved : moved' = moved := (Prod.mk.inj (moveRun'.symm.trans moveRun)).2
            rw [sameMoved] at movedState movedSpace
            have movedUseStack : moved.useStack = true := by rw [movedState, headerState]; exact savedUseStack
            have allocInsufficient : moved.stackSpace < calleeSize - (args1.length - k) := by
              rw [count] at movedSpace; split at frameShape <;> omega
            have preludeRun : StackSemEvaluate.evaluate
                (.seq destinationCode (.seq savedCode (.seq (pushHandlerNative false h1 h2 (k,frame,payload))
                  (stackHandlerArgsNative false destination (args.length+1) (k,frame,payload)))),target) =
                (none,moved) := by
              rw [StackSemEvaluate.evaluate_seq,StackSemEvaluateClock.fixClockEvaluate,destinationRun]
              simp only
              rw [StackSemEvaluate.evaluate_seq,StackSemEvaluateClock.fixClockEvaluate,savedRun]
              simp only
              rw [StackSemEvaluate.evaluate_seq,StackSemEvaluateClock.fixClockEvaluate,pushRun]
              exact moveRun
            rw [completeHandlerCallFromPreludeRv Sc Sl Sr ac k frame payload values names retCode handlerCode
              l1 l2 handlerVar h1 h2 dest args bs savedBitmaps retBs handlerBs n savedIndex retIndex handlerIndex
              destinationCode savedCode returnCode handlerTarget compiled destination target moved 0
              destinationCompile savedCompile returnCompile handlerCompile compilation preludeRun]
            have hnzM : moved.clock ≠ 0 := by rw [movedClock, ← related.1]; exact zero
            let entry := StackSemStateOps.decClock (StackSemStateOps.setVar 0 (.loc l1 l2) moved)
            have calleeFail : StackSemEvaluate.evaluate (calleeCode, entry) =
                (some (.halt (.word 2)), StackSemStateOps.emptyEnv entry) := by
              rw [calleeShape, StackSemEvaluate.evaluate_seq, StackSemEvaluateClock.fixClockEvaluate,
                StackSemEvaluate.evaluate_stackAlloc]
              change (match (if !moved.useStack then (some .error, entry)
                else if moved.stackSpace < calleeSize - (args1.length - k) then
                  (some (.halt (.word (BitVec.ofNat width 2))), StackSemStateOps.emptyEnv entry)
                else (none, {entry with stackSpace := moved.stackSpace - (calleeSize - (args1.length - k))})) with
                  | (none, state) => StackSemEvaluate.evaluate (body, state)
                  | (res, state) => (res, state)) = _
              simp only [movedUseStack, Bool.not_true, Bool.false_eq_true, if_false, allocInsufficient, if_true]
              rfl
            have hfailB : InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr calleeCode entry = 0 :=
              InitECandidate.Solver.RvBound.stackRvBudget_eq_zero_of_clock_eq Sc Sl Sr calleeCode entry _ _
                calleeFail (by simp) (by simp) (by simp [StackSemStateOps.emptyEnv])
            simp only [Nat.add_zero]
            conv_lhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]
            simp only [found, hnzM, ↓reduceDIte]
            dsimp only [entry] at calleeFail hfailB
            simp only [calleeFail, hfailB, Nat.add_zero]
            exact le_trans (callDestWeight_le_Sc hSr destination)
              (CallReturning.wordRvBudget_returningCall_ge_Sc Sc Sl Sr values names retCode l1 l2
                dest args (some (handlerVar, handlerCode, h1, h2)) source xs args1 prog ss envs guards zero)
    · obtain ⟨targetPost,run,contract⟩ := compiledHandlerArgumentsFailure ac k frame payload values names retCode l1 l2 dest args handlerVar h1 h2
        handlerCode source sourcePost result target lens xs args1 prog ss envs bs savedBitmaps retBs
        n savedIndex retIndex destinationCode savedCode returnCode destination guards related conventions
        maximum destinationCompile savedCompile returnCompile handlerBs handlerIndex handlerTarget compiled
        handlerCompile compilation wholeExecution bitmapLength bitmapBound bitmapPrefix labels
        room (by omega)
      refine ⟨0,targetPost,some (.halt (.word 2)),?_,contract,hbound0,?_⟩
      · have unchanged : {target with clock := target.clock+0} = target := by cases target; rfl
        rwa [unchanged]
      · intro Sc Sl Sr _
        have retPrefix := (compImpIsPrefix ac false handlerCode (retBs,retIndex) (k,frame,payload)
          handlerTarget (handlerBs,handlerIndex) handlerCompile).trans bitmapPrefix
        have hloc : StackSem.locCheckExact target.code (h1,h2) := by
          apply labels (h1,h2)
          have shape := compilation
          simp only [compNative,destinationCompile,savedCompile,returnCompile,handlerCompile,
            Bool.false_eq_true,if_false,Prod.mk.injEq] at shape
          obtain ⟨rfl,_⟩ := shape
          simp only [StackSem.getLabelsExact,or_true,true_or]
        obtain ⟨header,headerRun,headerRelation,headerSpace,_⟩ := evaluateHandlerHeader ac k frame payload
          values names retCode l1 l2 dest args handlerVar h1 h2 handlerCode source target lens xs args1
          prog ss envs bs savedBitmaps retBs n savedIndex retIndex destinationCode savedCode
          returnCode destination guards related conventions maximum destinationCompile savedCompile
          returnCompile bitmapLength bitmapBound retPrefix room hloc
        have argFail := handlerArgumentsAllocationFailure header destination (args.length + 1)
          k frame payload
          (.seq .skip (.call (some (.seq .skip (copyRetNative false true (k,frame,payload) values
            (popHandlerNative false (k,frame,payload) returnCode)),0,l1,l2)) destination
            (some (handlerTarget,h1,h2))))
          headerRelation.2.2.2.2.1 (by omega)
        have hclkH : header.clock = target.clock := headerRelation.1.symm.trans related.1
        simp only [compNative,destinationCompile,savedCompile,returnCompile,handlerCompile,
          Bool.false_eq_true,if_false,Prod.mk.injEq] at compilation
        obtain ⟨rfl,_⟩ := compilation
        simp only [Nat.add_zero]
        rw [← CallReturning.stackRvBudget_seq_assoc Sc Sl Sr destinationCode savedCode,
          ← CallReturning.stackRvBudget_seq_assoc Sc Sl Sr (.seq destinationCode savedCode)]
        rw [stackRvBudget_seq_clock_eq_none Sc Sl Sr headerRun hclkH]
        rw [InitECandidate.Solver.RvBound.stackRvBudget_eq_zero_of_clock_eq Sc Sl Sr _ header _ _
          argFail (by simp) (by simp) (by simp [StackSemStateOps.emptyEnv])]
        exact Nat.zero_le _
  · obtain ⟨targetPost,run,contract⟩ := compiledHandlerHeaderFailure ac k frame payload values names retCode l1 l2 dest args handlerVar h1 h2
      handlerCode source sourcePost result target lens xs args1 prog ss envs bs savedBitmaps retBs
      n savedIndex retIndex destinationCode savedCode returnCode destination guards related conventions
      maximum destinationCompile savedCompile returnCompile handlerBs handlerIndex handlerTarget compiled
      handlerCompile compilation wholeExecution bitmapLength bitmapBound bitmapPrefix (by omega)
    refine ⟨0,targetPost,some (.halt (.word 2)),?_,contract,hbound0,?_⟩
    · have unchanged : {target with clock := target.clock+0} = target := by cases target; rfl
      rwa [unchanged]
    · intro Sc Sl Sr _
      have retPrefix := (compImpIsPrefix ac false handlerCode (retBs,retIndex) (k,frame,payload)
        handlerTarget (handlerBs,handlerIndex) handlerCompile).trans bitmapPrefix
      obtain ⟨saved, preludeRun, _, savedRelation, _, savedSpace⟩ :=
        CallReturning.evaluatePrelude ac k frame payload values names retCode l1 l2 dest args source target
          lens xs args1 prog ss envs bs savedBitmaps retBs n savedIndex retIndex destinationCode savedCode
          returnCode destination guards related
          (conventionsWithoutHandler k values names retCode l1 l2 dest args
            (some (handlerVar,handlerCode,h1,h2)) conventions)
          (lt_of_le_of_lt (maximumWithoutHandler values names retCode l1 l2 dest args
            (some (handlerVar,handlerCode,h1,h2))) maximum)
          destinationCompile savedCompile returnCompile bitmapLength bitmapBound retPrefix
      have savedRun := preludeRun 0
      simp only [Nat.add_zero] at savedRun
      have savedClock : saved.clock = target.clock := savedRelation.1.symm.trans related.1
      have pushFail : StackSemEvaluate.evaluate (pushHandlerNative false h1 h2 (k,frame,payload), saved) =
          (some (.halt (.word (BitVec.ofNat width 2))), StackSemStateOps.emptyEnv saved) := by
        unfold pushHandlerNative
        rw [StackSemEvaluate.evaluate_seq, StackSemEvaluateClock.fixClockEvaluate,
          StackSemEvaluate.evaluate_stackAlloc]
        have hu : saved.useStack = true := savedRelation.2.2.2.2.1
        have hlt : saved.stackSpace < Compiler.Backend.WordToStack.handlerSlots false := by
          simp only [Compiler.Backend.WordToStack.handlerSlots, Bool.false_eq_true, ↓reduceIte]
          omega
        simp only [hu, Bool.not_true, Bool.false_eq_true, ↓reduceIte, hlt]
      simp only [compNative,destinationCompile,savedCompile,returnCompile,handlerCompile,
        Bool.false_eq_true,if_false,Prod.mk.injEq] at compilation
      obtain ⟨rfl,_⟩ := compilation
      simp only [Nat.add_zero]
      rw [← CallReturning.stackRvBudget_seq_assoc Sc Sl Sr destinationCode savedCode]
      rw [stackRvBudget_seq_clock_eq_none Sc Sl Sr savedRun savedClock]
      rw [InitECandidate.Solver.RvBound.stackRvBudget_seq_budgetZero_some Sc Sl Sr rfl pushFail]
      exact Nat.zero_le _

theorem returningHandlerCaseB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (S : Nat) (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode : WordLangProgHOL (BitVec width)) (l1 l2 : Nat)
    (dest : Option Nat) (args : List Nat)
    (handlerVar h1 h2 : Nat) (handlerCode : WordLangProgHOL (BitVec width))
    (source : WordSemStateFiniteExact width (Nat × C) F)
    (ihB : InductionHypothesesB ac S values names retCode l1 l2 dest args
      handlerVar h1 h2 handlerCode source) :
    SimB ac S (.call (some (values,names,retCode,l1,l2)) dest args
      (some (handlerVar,handlerCode,h1,h2))) source := by
  intro k f frame sourcePost target result bs bsPost n nPost compiled lens facts bndSize bndCode
  have hypotheses := ihAllH ac values names retCode l1 l2 dest args handlerVar h1 h2 handlerCode source
  obtain ⟨execution,notError,related,conventions,flat,compilation,lengthBound,bitmapBound,
    bitmapPrefix,labels,maximum⟩ := facts
  obtain ⟨xs,args1,prog,ss,envs,guards⟩ := sourceGuardsOfNotErrorWithHandler values names retCode
    l1 l2 dest args (some (handlerVar,handlerCode,h1,h2)) source sourcePost result execution notError
  rcases destinationCompile : callDestNative (width := width) dest args (k,f,frame) with ⟨destinationCode,destination⟩
  rcases savedCompile : wLiveNative (width := width) names (bs,n) (k,f,frame) with ⟨savedCode,savedBitmaps,savedIndex⟩
  rcases returnCompile : compNative ac false retCode (savedBitmaps,savedIndex) (k,f,frame) with
    ⟨returnCode,retBs,retIndex⟩
  rcases handlerCompile : compNative ac false handlerCode (retBs,retIndex) (k,f,frame) with
    ⟨handlerTarget,handlerBs,handlerIndex⟩
  have shape := compilation
  simp only [compNative,destinationCompile,savedCompile,returnCompile,handlerCompile,
    Bool.false_eq_true,if_false,Prod.mk.injEq] at shape
  obtain ⟨_,rfl,rfl⟩ := shape
  exact simulateHandlerCallWithGuardsB ac k f frame values names retCode l1 l2 dest args
    handlerVar h1 h2 handlerCode source sourcePost result target lens xs args1 prog ss envs bs
    savedBitmaps retBs handlerBs n savedIndex retIndex handlerIndex destinationCode savedCode
    returnCode handlerTarget compiled destination guards related conventions flat maximum
    destinationCompile savedCompile returnCompile handlerCompile compilation lengthBound bitmapBound
    bitmapPrefix labels execution notError hypotheses S ihB bndCode bndSize

theorem compCorrectCallReturningHandlerB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (S : Nat) (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode : WordLangProgHOL (BitVec width)) (l1 l2 : Nat)
    (dest : Option Nat) (args : List Nat)
    (handlerVar h1 h2 : Nat) (handlerCode : WordLangProgHOL (BitVec width))
    (source : WordSemStateFiniteExact width (Nat × C) F)
    (original :
    (∀ xs v3 args1 v10 prog ss v1 n v6 originalNames v9 retHandler v11 originalL1 originalL2 envs v5 s2 v8 x ys s1,
        WordSemStateFiniteExact.getVars args source = some xs ∧ ¬ wordSemBadDestArgs dest args = true ∧
        wordSemFindCode dest (wordSemAddRetLoc (some (values,names,retCode,l1,l2)) xs) source.code source.stackSize = some v3 ∧
        v3 = (args1, v10) ∧ v10 = (prog, ss) ∧ (some (values,names,retCode,l1,l2)) = some v1 ∧ v1 = (n, v6) ∧ v6 = (originalNames, v9) ∧
        v9 = (retHandler, v11) ∧ v11 = (originalL1, originalL2) ∧ ¬ (sptDomainEmpty originalNames.1 ∨ ¬ n.Nodup) ∧
        wordSemCutEnvs originalNames source.locals = some envs ∧ source.clock ≠ 0 ∧
        WordSemStateFiniteExact.evaluate prog (WordSemStateFiniteExact.callEnv args1 ss (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2)) (WordSemStateFiniteExact.decClock source))) = (v5, s2) ∧
        v5 = some v8 ∧ v8 = .result x ys ∧ ¬ (x ≠ .loc originalL1 originalL2 ∨ ys.length ≠ n.length) ∧
        WordSemStateFiniteExact.popEnv s2 = some s1 ∧ sptDomainEqUnion s1.locals envs.1 envs.2 →
      SimB ac S retHandler (WordSemStateFiniteExact.setVars n ys s1)) ∧
    (∀ xs v3 args1 v10 prog ss v1 n v6 originalNames v9 retHandler v11 originalL1 originalL2 envs v5 s2 v8 x' y v n' v2 h
        v4 originalL1' originalL2',
        WordSemStateFiniteExact.getVars args source = some xs ∧ ¬ wordSemBadDestArgs dest args = true ∧
        wordSemFindCode dest (wordSemAddRetLoc (some (values,names,retCode,l1,l2)) xs) source.code source.stackSize = some v3 ∧
        v3 = (args1, v10) ∧ v10 = (prog, ss) ∧ (some (values,names,retCode,l1,l2)) = some v1 ∧ v1 = (n, v6) ∧ v6 = (originalNames, v9) ∧
        v9 = (retHandler, v11) ∧ v11 = (originalL1, originalL2) ∧ ¬ (sptDomainEmpty originalNames.1 ∨ ¬ n.Nodup) ∧
        wordSemCutEnvs originalNames source.locals = some envs ∧ source.clock ≠ 0 ∧
        WordSemStateFiniteExact.evaluate prog (WordSemStateFiniteExact.callEnv args1 ss (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2)) (WordSemStateFiniteExact.decClock source))) = (v5, s2) ∧
        v5 = some v8 ∧ v8 = .exception x' y ∧ (some (handlerVar,handlerCode,h1,h2)) = some v ∧ v = (n', v2) ∧ v2 = (h, v4) ∧
        v4 = (originalL1', originalL2') ∧ x' = .loc originalL1' originalL2' ∧ sptDomainEqUnion s2.locals envs.1 envs.2 →
      SimB ac S h (WordSemStateFiniteExact.setVar n' y s2)) ∧
    (∀ xs v3 args1 v10 prog ss v1 n v6 originalNames v9 retHandler v11 originalL1 originalL2 envs,
        WordSemStateFiniteExact.getVars args source = some xs ∧ ¬ wordSemBadDestArgs dest args = true ∧
        wordSemFindCode dest (wordSemAddRetLoc (some (values,names,retCode,l1,l2)) xs) source.code source.stackSize = some v3 ∧
        v3 = (args1, v10) ∧ v10 = (prog, ss) ∧ (some (values,names,retCode,l1,l2)) = some v1 ∧ v1 = (n, v6) ∧ v6 = (originalNames, v9) ∧
        v9 = (retHandler, v11) ∧ v11 = (originalL1, originalL2) ∧ ¬ (sptDomainEmpty originalNames.1 ∨ ¬ n.Nodup) ∧
        wordSemCutEnvs originalNames source.locals = some envs ∧ source.clock ≠ 0 →
      SimB ac S prog (WordSemStateFiniteExact.callEnv args1 ss (WordSemStateFiniteExact.pushEnv envs (some (handlerVar,handlerCode,h1,h2)) (WordSemStateFiniteExact.decClock source))))) :
    SimB ac S (.call (some (values,names,retCode,l1,l2)) dest args
      (some (handlerVar,handlerCode,h1,h2))) source :=
  returningHandlerCaseB ac S values names retCode l1 l2 dest args handlerVar h1 h2 handlerCode source
    (inductionHypothesesOfOriginalB ac S values names retCode l1 l2 dest args handlerVar h1 h2
      handlerCode source original)

end Flapjack.WordToStackProofs.CompCorrect.CallReturningHandler
