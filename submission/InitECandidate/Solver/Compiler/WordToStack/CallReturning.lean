import InitECandidate.Solver.Compiler.WordToStack.CallTail

/-!
# Bounded word → stack `comp_correct`: returning calls without handler

Copies of the clock-producing theorems of Flapjack's `CompCorrect/CallReturning.lean` and
`CompCorrect/CallReturning/Execution.lean` (pinned flapjack rev
034bb5a1ed0b757082768d5406206bd2f8e31b7c) with the bounded induction hypotheses
`InductionHypothesesB`. Every theorem that does not produce a clock witness is reused from
Flapjack; those taking Flapjack's unbounded `InductionHypotheses` only for source-side facts
receive it from `ihAll` (Flapjack's `compCorrect`). The witness of a returning call is the
callee's plus the continuation's; the call's own tick pays for the callee size.
-/

set_option autoImplicit false
set_option linter.unusedVariables false

namespace Flapjack.WordToStackProofs.CompCorrect.CallReturning
open Flapjack.Compiler.Encoders.Asm Flapjack.Compiler.Backend.StackLang
open Flapjack.Compiler.Backend.WordToStack.Native
open InitECandidate.Solver.Compiler.WordToStack

def InductionHypothesesB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (S : Nat) (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode : WordLangProgHOL (BitVec width)) (l1 l2 : Nat)
    (dest : Option Nat) (args : List Nat)
    (source : WordSemStateFiniteExact width (Nat × C) F) : Prop :=
  (∀ (xs args1 : List (WordLocW width)) (prog : WordLangProgHOL (BitVec width))
    (ss : Option Nat) (envs : Spt (WordLocW width) × Spt (WordLocW width))
    (location : WordLocW width) (ys : List (WordLocW width))
    (calleePost popped : WordSemStateFiniteExact width (Nat × C) F),
    SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs ∧
    source.clock ≠ 0 ∧
    WordSemStateFiniteExact.evaluate prog
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs none
          (WordSemStateFiniteExact.decClock source))) =
      (some (.result location ys), calleePost) ∧
    ¬ (location ≠ .loc l1 l2 ∨ ys.length ≠ values.length) ∧
    WordSemStateFiniteExact.popEnv calleePost = some popped ∧
    sptDomainEqUnion popped.locals envs.1 envs.2 →
    SimB ac S retCode (WordSemStateFiniteExact.setVars values ys popped)) ∧
  (∀ (xs args1 : List (WordLocW width)) (prog : WordLangProgHOL (BitVec width))
    (ss : Option Nat) (envs : Spt (WordLocW width) × Spt (WordLocW width)),
    SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs ∧
    source.clock ≠ 0 →
    SimB ac S prog
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs none
          (WordSemStateFiniteExact.decClock source))))

theorem ihAll {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode : WordLangProgHOL (BitVec width)) (l1 l2 : Nat)
    (dest : Option Nat) (args : List Nat)
    (source : WordSemStateFiniteExact width (Nat × C) F) :
    InductionHypotheses ac values names retCode l1 l2 dest args source :=
  ⟨fun _ _ _ _ _ _ _ _ _ _ => simAll ac _ _, fun _ _ _ _ _ _ => simAll ac _ _⟩

theorem stackRvBudget_clock_zero {width : Nat} [NeZero width] {C F : Type}
    (Sc Sl Sr : Nat) (p : HolProg width) (s : StackSemStateFiniteExact width C F)
    (h0 : s.clock = 0) :
    InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr p s = 0 := by
  induction hn : sizeOf p using Nat.strong_induction_on generalizing p s with
  | h n ih =>
  subst hn
  cases p with
  | seq c1 c2 =>
    rcases h1 : StackSemEvaluate.evaluate (c1, s) with ⟨r1, s1⟩
    conv_lhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]
    simp only [h1]
    have hc1 : s1.clock = 0 := by
      have := StackSemEvaluateClock.evaluateClock c1 s r1 s1 h1; omega
    have hlt1 : sizeOf c1 < sizeOf (Compiler.Backend.StackLang.Prog.seq c1 c2) := by simp; omega
    have hlt2 : sizeOf c2 < sizeOf (Compiler.Backend.StackLang.Prog.seq c1 c2) := by simp
    cases r1 with
    | none => rw [ih _ hlt1 c1 s h0 rfl, ih _ hlt2 c2 s1 hc1 rfl]
    | some _ => exact ih _ hlt1 c1 s h0 rfl
  | ite cmp r1 ri c1 c2 =>
    conv_lhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]
    have hlt1 : sizeOf c1 < sizeOf (Compiler.Backend.StackLang.Prog.ite cmp r1 ri c1 c2) := by simp; omega
    have hlt2 : sizeOf c2 < sizeOf (Compiler.Backend.StackLang.Prog.ite cmp r1 ri c1 c2) := by simp
    cases StackSemStateOps.getVar r1 s with
    | none => rfl
    | some vx =>
      cases StackSemStateOps.getVarImm ri.toWordRegImm s with
      | none => rfl
      | some vy =>
        dsimp only
        cases wordSemWordCmp cmp vx vy with
        | none => rfl
        | some b => cases b <;> [exact ih _ hlt2 c2 s h0 rfl; exact ih _ hlt1 c1 s h0 rfl]
  | loop body =>
    rcases h1 : StackSemEvaluate.evaluate (body, s) with ⟨r1, s1⟩
    conv_lhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]
    simp only [h1]
    have hc1 : s1.clock = 0 := by
      have := StackSemEvaluateClock.evaluateClock body s r1 s1 h1; omega
    have hlt : sizeOf body < sizeOf (Compiler.Backend.StackLang.Prog.loop body) := by simp
    split_ifs <;> simp [ih _ hlt body s h0 rfl]
  | jumpLower r1 r2 dest =>
    conv_lhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]
    cases StackSemStateOps.getVar r1 s with
    | none => rfl
    | some vx =>
      cases StackSemStateOps.getVar r2 s with
      | none => cases vx <;> rfl
      | some vy =>
        cases vx with
        | loc _ _ => rfl
        | word wx =>
          cases vy with
          | loc _ _ => rfl
          | word wy =>
            dsimp only
            split_ifs
            · cases StackSemControl.findCode (.inl dest) s.regs s.code <;> simp
            · rfl
  | call ret dest hnd =>
    cases ret with
    | none =>
      conv_lhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]
      cases StackSemControl.findCode dest s.regs s.code with
      | none => rfl
      | some _ => cases hnd <;> simp [h0]
    | some r =>
      rcases r with ⟨handler, lr, l1, l2⟩
      conv_lhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]
      cases StackSemControl.findCode dest (s.regs.eraseEq lr) s.code <;> simp [h0]
  | rawCall dest =>
    conv_lhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]
    cases sptLookup dest s.code with
    | none => rfl
    | some body =>
      cases hds : StackSemControl.destSeq body with
      | none => simp [hds]
      | some p => rcases p with ⟨_, _⟩; simp [hds, h0]
  | shMemOp op r ad =>
    conv_lhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]
    cases StackSemExpressions.wordExp s (.op .add [.var ad.1, .const ad.2]) <;> simp [h0]
  | _ => simp only [InitECandidate.Solver.RvBound.stackRvBudget]

theorem stackRvBudget_seq_assoc {width : Nat} [NeZero width] {C F : Type}
    (Sc Sl Sr : Nat) (a b c : HolProg width) (s : StackSemStateFiniteExact width C F) :
    InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr (.seq (.seq a b) c) s =
      InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr (.seq a (.seq b c)) s := by
  rcases ha : StackSemEvaluate.evaluate (a, s) with ⟨ra, s1⟩
  have hle1 : s1.clock ≤ s.clock := StackSemEvaluateClock.evaluateClock a s ra s1 ha
  conv_lhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]
  conv_rhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]
  simp only [StackSemEvaluate.evaluate_seq, StackSemControl.fixClock, ha, Nat.min_eq_right hle1]
  cases ra with
  | some v =>
    simp only
    conv_lhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]; simp only [ha]
  | none =>
    simp only
    rcases hb : StackSemEvaluate.evaluate (b, s1) with ⟨rb, s2⟩
    cases rb with
    | none =>
      simp only
      conv_lhs => arg 1; rw [InitECandidate.Solver.RvBound.stackRvBudget]; simp only [ha]
      conv_rhs => arg 2; rw [InitECandidate.Solver.RvBound.stackRvBudget]; simp only [hb]
      simp only [Nat.add_assoc]
    | some _ =>
      simp only
      conv_lhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]; simp only [ha]
      conv_rhs => arg 2; rw [InitECandidate.Solver.RvBound.stackRvBudget]; simp only [hb]

theorem budgetZero_copyRetAuxNative {width : Nat} [NeZero width] (k f n : Nat) :
    InitECandidate.Solver.RvBound.budgetZero (copyRetAuxNative (width := width) k f n) = true := by
  induction n with
  | zero => rfl
  | succ n ih =>
    simp [copyRetAuxNative, listSeq, InitECandidate.Solver.RvBound.budgetZero, ih]

theorem stackRvBudget_copyRetNative_eq {width : Nat} [NeZero width] {C F : Type} {β γ : Type}
    (Sc Sl Sr : Nat) (perf isHandle : Bool) (kf : Nat × Nat × γ) (vs : List β)
    (kont : HolProg width) (target restored : StackSemStateFiniteExact width C F)
    (copyRun : StackSemEvaluate.evaluate (copyRetNative perf isHandle kf vs .skip, target) = (none, restored)) :
    InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr (copyRetNative perf isHandle kf vs kont) target =
      InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr kont restored := by
  unfold copyRetNative at copyRun ⊢
  dsimp only at copyRun ⊢
  rcases hnum : Compiler.Backend.WordToStack.numStackRet kf.1 vs with _ | m
  · simp only [hnum, ↓reduceIte, StackSemEvaluate.evaluate_skip] at copyRun ⊢
    rw [(Prod.mk.inj copyRun).2]
  · simp only [hnum, Nat.succ_ne_zero, ↓reduceIte] at copyRun ⊢
    rw [StackSemEvaluate.evaluate_seq, StackSemEvaluateClock.fixClockEvaluate] at copyRun
    rcases h1 : StackSemEvaluate.evaluate
        (copyRetAuxNative kf.1 (if isHandle then kf.2.1 + Compiler.Backend.WordToStack.handlerSlots perf else kf.2.1)
          (m + 1), target) with ⟨r1, mid⟩
    rw [h1] at copyRun
    cases r1 with
    | some _ => cases (Prod.mk.inj copyRun).1
    | none =>
      rw [InitECandidate.Solver.RvBound.stackRvBudget_seq_budgetZero_none Sc Sl Sr
        (budgetZero_copyRetAuxNative _ _ _) h1]
      simp only [seqStackFreeNative, Nat.succ_ne_zero, ↓reduceIte] at copyRun ⊢
      rw [StackSemEvaluate.evaluate_seq, StackSemEvaluateClock.fixClockEvaluate] at copyRun
      rcases h2 : StackSemEvaluate.evaluate
          (.stackFree (m + 1), mid) with ⟨r2, s2⟩
      rw [h2] at copyRun
      cases r2 with
      | some _ => cases (Prod.mk.inj copyRun).1
      | none =>
        dsimp only at copyRun
        rw [StackSemEvaluate.evaluate_skip] at copyRun
        rw [← (Prod.mk.inj copyRun).2]
        exact InitECandidate.Solver.RvBound.stackRvBudget_seq_budgetZero_none Sc Sl Sr rfl h2

theorem wordRvBudget_returningCall_ge_Sc {width : Nat} [NeZero width] {C F : Type}
    (Sc Sl Sr : Nat) (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode : WordLangProgHOL (BitVec width)) (l1 l2 : Nat)
    (dest : Option Nat) (args : List Nat)
    (handler : Option (Nat × WordLangProgHOL (BitVec width) × Nat × Nat))
    (source : WordSemStateFiniteExact width (Nat × C) F)
    (xs args1 : List (WordLocW width))
    (prog : WordLangProgHOL (BitVec width)) (ss : Option Nat)
    (envs : Spt (WordLocW width) × Spt (WordLocW width))
    (guards : SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs)
    (nonzero : source.clock ≠ 0) :
    Sc ≤ InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr
      (.call (some (values, names, retCode, l1, l2)) dest args handler) source := by
  obtain ⟨gGet, gBad, gFind, gValid, gCut⟩ := guards
  conv_rhs => rw [InitECandidate.Solver.RvBound.wordRvBudget]
  simp only [gGet, gBad, Bool.false_eq_true, ↓reduceIte, gFind, gValid, gCut, nonzero, ↓reduceDIte]
  generalize WordSemStateFiniteExact.fixClock
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs handler (WordSemStateFiniteExact.decClock source)))
      (WordSemStateFiniteExact.evaluate prog
        (WordSemStateFiniteExact.callEnv args1 ss
          (WordSemStateFiniteExact.pushEnv envs handler (WordSemStateFiniteExact.decClock source)))) = p
  rcases p with ⟨resB, sB⟩
  rcases resB with _ | r
  · dsimp only; omega
  · cases r with
    | result x ys =>
      dsimp only; split_ifs
      · omega
      · cases WordSemStateFiniteExact.popEnv sB <;> (dsimp only; try split_ifs) <;> omega
    | exception x y =>
      cases handler with
      | none => dsimp only; omega
      | some h => dsimp only; split_ifs <;> omega
    | _ => dsimp only; omega

theorem completeCallFromPreludeRv {width : Nat} [NeZero width] {C F : Type}
    (Sc Sl Sr : Nat)
    (ac : Compiler.Encoders.Asm.AsmConfigExact width) (k f frame : Nat)
    (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode : WordLangProgHOL (BitVec width)) (l1 l2 : Nat)
    (dest : Option Nat) (args : List Nat)
    (bs savedBitmaps finalBitmaps : AppList (BitVec width)) (n savedIndex finalIndex : Nat)
    (destinationCode savedCode returnCode compiled : HolProg width)
    (destination : Sum Nat Nat)
    (target moved : StackSemStateFiniteExact width C F) (extra : Nat)
    (destinationCompile : callDestNative dest args (k, f, frame) = (destinationCode, destination))
    (savedCompile : wLiveNative names (bs, n) (k, f, frame) =
      (savedCode, (savedBitmaps, savedIndex)))
    (returnCompile : compNative ac false retCode (savedBitmaps, savedIndex) (k, f, frame) =
      (returnCode, (finalBitmaps, finalIndex)))
    (compilation : compNative ac false
      (.call (some (values, names, retCode, l1, l2)) dest args none) (bs, n) (k, f, frame) =
      (compiled, (finalBitmaps, finalIndex)))
    (preludeRun : StackSemEvaluate.evaluate
      (.seq destinationCode (.seq savedCode
        (stackArgsNative destination (args.length + 1) (k, f, frame))), target) = (none, moved)) :
    InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr compiled
        {target with clock := target.clock + extra} =
      InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr
        (.call (some (.seq .skip (copyRetNative false false (k, f, frame) values returnCode),
          0, l1, l2)) destination none)
        {moved with clock := moved.clock + extra} := by
  have free := completePreludeClockFree (C := C) (F := F) k f frame dest args names
    (bs, n) (savedBitmaps, savedIndex) destinationCode savedCode destination
    destinationCompile savedCompile
  have fixed := free target target.clock
  change StackSemEvaluate.evaluate
    (.seq destinationCode (.seq savedCode
      (stackArgsNative destination (args.length + 1) (k, f, frame))), target) =
    (Prod.map id (fun state => {state with clock := target.clock}))
      (StackSemEvaluate.evaluate
        (.seq destinationCode (.seq savedCode
          (stackArgsNative destination (args.length + 1) (k, f, frame))), target)) at fixed
  rw [preludeRun] at fixed
  have clockEq : moved.clock = target.clock := congrArg (fun state => state.clock) (Prod.mk.inj fixed).2
  have shifted := free target (target.clock + extra)
  rw [preludeRun] at shifted
  simp only [Prod.map, id_eq] at shifted
  have outputClock : {moved with clock := target.clock + extra} =
      {moved with clock := moved.clock + extra} := by rw [clockEq]
  rw [outputClock] at shifted
  simp only [compNative, destinationCompile, savedCompile, returnCompile,
    Bool.false_eq_true, if_false, Prod.mk.injEq] at compilation
  obtain ⟨rfl, _⟩ := compilation
  have shifted' : StackSemEvaluate.evaluate
      (.seq (.seq destinationCode savedCode) (stackArgsNative destination (args.length + 1) (k, f, frame)),
        {target with clock := target.clock + extra}) =
      (none, {moved with clock := moved.clock + extra}) := by
    simpa only [Compiler.Backend.StackRemove.CopyLoopProof.sequenceAssoc] using shifted
  rw [← stackRvBudget_seq_assoc Sc Sl Sr destinationCode savedCode,
    ← stackRvBudget_seq_assoc Sc Sl Sr (.seq destinationCode savedCode)]
  rw [stackRvBudget_seq_clock_eq_none Sc Sl Sr shifted' (by dsimp only; omega)]
  exact InitECandidate.Solver.RvBound.stackRvBudget_seq_budgetZero_none Sc Sl Sr rfl
    (StackSemEvaluate.evaluate_skip _)

theorem executeReturningContinuationB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (k f frame : Nat) (values : List Nat)
    (retCode : WordLangProgHOL (BitVec width))
    (source sourcePost : WordSemStateFiniteExact width (Nat × C) F)
    (target restored : StackSemStateFiniteExact width C F)
    (result : Option (WordSemResult width))
    (bs bsPost : AppList (BitVec width)) (n nPost : Nat)
    (compiled : HolProg width) (lens : List Nat)
    (S : Nat) (ih : SimB ac S retCode source)
    (sourceRun : WordSemStateFiniteExact.evaluate retCode source = (result, sourcePost))
    (notError : result ≠ some .error)
    (related : stateRel ac k f frame source restored lens 0)
    (conventions : postAllocConventionsHOL k retCode = true)
    (flat : flatExpConventions retCode = true)
    (compilation : compNative ac false retCode (bs, n) (k, f, frame) = (compiled, (bsPost, nPost)))
    (lengthBound : (appListAppend bs).length ≤ n)
    (bitmapBound : n - (appListAppend bs).length ≤ restored.bitmaps.length)
    (bitmapPrefix : (appListAppend bsPost).IsPrefix
      (restored.bitmaps.drop (n - (appListAppend bs).length)))
    (labels : ∀ loc, StackSem.getLabelsExact compiled loc → StackSem.locCheckExact restored.code loc)
    (maximum : maxVarHOL retCode < 2 * frame + 2 * k)
    (copyRun : StackSemEvaluate.evaluate
      (copyRetNative false false (k, f, frame) values .skip, target) = (none, restored))
    (bndSize : wsize retCode ≤ S) (bndCode : CodeBoundedW S source) :
    ∃ (extraClock : Nat) (targetPost : StackSemStateFiniteExact width C F)
      (targetResult : Option (StackSemResult width)),
      StackSemEvaluate.evaluate
        (copyRetNative false false (k, f, frame) values compiled,
          {target with clock := target.clock + extraClock}) = (targetResult, targetPost) ∧
      compCorrectResult ac k f frame source sourcePost targetPost result targetResult lens ∧
      extraClock + S * sourcePost.clock ≤ S * source.clock + wsizeRes retCode result ∧
      (∀ Sc Sl Sr, Sr ≤ Sc →
        InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr
          (copyRetNative false false (k, f, frame) values compiled)
          {target with clock := target.clock + extraClock} ≤
          InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr retCode source) := by
  obtain ⟨extraClock, targetPost, targetResult, continuationRun, conclusion, bound, hrv⟩ :=
    ih k f frame sourcePost restored result bs bsPost n nPost compiled lens
      ⟨sourceRun, notError, related, conventions, flat, compilation, lengthBound,
        bitmapBound, bitmapPrefix, labels, maximum⟩ bndSize bndCode
  have clockFree := returnCopyClockFree (width := width) (C := C) (F := F) k f frame values
  have sameClock := clockFree target target.clock
  rw [show {target with clock := target.clock} = target from rfl, copyRun] at sameClock
  simp only [Prod.map, id_eq, Prod.mk.injEq] at sameClock
  have clockEq : restored.clock = target.clock := by
    have projected := congrArg
      (fun state : StackSemStateFiniteExact width C F => state.clock) sameClock.2
    exact projected
  have clockedCopy := clockFree target (target.clock + extraClock)
  rw [copyRun] at clockedCopy
  simp only [Prod.map, id_eq] at clockedCopy
  have outputClock : {restored with clock := target.clock + extraClock} =
      {restored with clock := restored.clock + extraClock} := by rw [clockEq]
  rw [outputClock] at clockedCopy
  refine ⟨extraClock, targetPost, targetResult, ?_, conclusion, bound, ?_⟩
  · rw [CallReturnEval.evaluateCopyRetSeq, StackSemEvaluate.evaluate_seq,
      StackSemEvaluateClock.fixClockEvaluate, clockedCopy]
    simp only
    exact continuationRun
  · intro Sc Sl Sr hSr
    rw [stackRvBudget_copyRetNative_eq Sc Sl Sr false false (k, f, frame) values compiled _ _ clockedCopy]
    exact hrv Sc Sl Sr hSr

theorem simulateReturningContinuationFromHistoryB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (k callerSize frame calleeSize calleeFrame : Nat)
    (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode : WordLangProgHOL (BitVec width)) (l1 l2 : Nat)
    (dest : Option Nat) (args : List Nat)
    (source sourcePost bodyPost : WordSemStateFiniteExact width (Nat × C) F)
    (result : Option (WordSemResult width))
    (location : WordLocW width) (returned : List (WordLocW width))
    (saved target : StackSemStateFiniteExact width C F) (lens : List Nat)
    (xs args1 : List (WordLocW width)) (prog : WordLangProgHOL (BitVec width))
    (ss : Option Nat) (envs : Spt (WordLocW width) × Spt (WordLocW width))
    (guards : SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs)
    (callerRelation : stateRel ac k callerSize frame source saved lens 0)
    (conventions : postAllocConventionsHOL k
      (.call (some (values, names, retCode, l1, l2)) dest args none) = true)
    (maximum : maxVarHOL
      (.call (some (values, names, retCode, l1, l2)) dest args none) < 2 * frame + 2 * k)
    (ih : InductionHypotheses ac values names retCode l1 l2 dest args source)
    (nonzero : source.clock ≠ 0)
    (execution : WordSemStateFiniteExact.evaluate
      (.call (some (values, names, retCode, l1, l2)) dest args none) source =
      (result, sourcePost)) (notError : result ≠ some .error)
    (bodyRun : WordSemStateFiniteExact.evaluate prog
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs none (WordSemStateFiniteExact.decClock source))) =
      (some (.result location returned), bodyPost))
    (bodyConclusion : compCorrectResult ac k calleeSize calleeFrame
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs none (WordSemStateFiniteExact.decClock source)))
      bodyPost target (some (.result location returned)) (some (.result location)) (frame :: lens))
    (initial moved : StackSemStateFiniteExact width C F)
    (bs savedBitmaps finalBitmaps : AppList (BitVec width)) (n savedIndex finalIndex : Nat)
    (destinationCode savedCode returnCode compiled callee : HolProg width)
    (destination : Sum Nat Nat) (bodyExtraClock : Nat)
    (flat : flatExpConventions
      (.call (some (values, names, retCode, l1, l2)) dest args none) = true)
    (destinationCompile : callDestNative dest args (k, callerSize, frame) =
      (destinationCode, destination))
    (savedCompile : wLiveNative names (bs, n) (k, callerSize, frame) =
      (savedCode, (savedBitmaps, savedIndex)))
    (returnCompile : compNative ac false retCode (savedBitmaps, savedIndex) (k, callerSize, frame) =
      (returnCode, (finalBitmaps, finalIndex)))
    (compilation : compNative ac false
      (.call (some (values, names, retCode, l1, l2)) dest args none) (bs, n) (k, callerSize, frame) =
      (compiled, (finalBitmaps, finalIndex)))
    (lengthBound : (appListAppend bs).length ≤ n)
    (bitmapBound : n - (appListAppend bs).length ≤ initial.bitmaps.length)
    (bitmapPrefix : (appListAppend finalBitmaps).IsPrefix
      (initial.bitmaps.drop (n - (appListAppend bs).length)))
    (labels : ∀ loc, StackSem.getLabelsExact compiled loc → StackSem.locCheckExact initial.code loc)
    (preludeRun : StackSemEvaluate.evaluate (.seq destinationCode savedCode, initial) = (none, saved))
    (argumentsRun : StackSemEvaluate.evaluate
      (stackArgsNative destination (args.length + 1) (k, callerSize, frame), saved) = (none, moved))
    (calleeRun : StackSemEvaluate.evaluate
      (callee, {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
        clock := (StackSemStateOps.decClock moved).clock + bodyExtraClock}) =
      (some (.result location), target))
    (S : Nat) (ihB : InductionHypothesesB ac S values names retCode l1 l2 dest args source)
    (bndSize : wsize retCode ≤ S) (bndCode : CodeBoundedW S source) :
    ∃ (popped : WordSemStateFiniteExact width (Nat × C) F)
      (restored : StackSemStateFiniteExact width C F)
      (extraClock : Nat) (targetPost : StackSemStateFiniteExact width C F)
      (targetResult : Option (StackSemResult width)),
      WordSemStateFiniteExact.popEnv bodyPost = some popped ∧
      StackSemEvaluate.evaluate
        (copyRetNative false false (k, callerSize, frame) values .skip, target) = (none, restored) ∧
      StackSemEvaluate.evaluate
        (copyRetNative false false (k, callerSize, frame) values returnCode,
          {target with clock := target.clock + extraClock}) = (targetResult, targetPost) ∧
      compCorrectResult ac k callerSize frame source sourcePost targetPost result targetResult lens ∧
      extraClock + S * sourcePost.clock ≤ S * bodyPost.clock + wsizeRes retCode result ∧
      (∀ Sc Sl Sr, Sr ≤ Sc →
        InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr
          (copyRetNative false false (k, callerSize, frame) values returnCode)
          {target with clock := target.clock + extraClock} ≤
          InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr retCode
            (WordSemStateFiniteExact.setVars values returned popped)) := by
  obtain ⟨popped, restored, popRun, sourceContinuation, continuationIH, copyRun, restoredRelation⟩ :=
    restoreCallerFromBodyReturn ac k callerSize frame calleeSize calleeFrame values names
      retCode l1 l2 dest args source sourcePost bodyPost result location returned saved target
      lens xs args1 prog ss envs guards callerRelation conventions maximum ih nonzero
      execution notError bodyRun bodyConclusion
  obtain ⟨_, _, popped', _, _, _, _, _, popRun', domain', invalid', _, _⟩ :=
    sourceReturningContinuation ac values names retCode l1 l2 dest args source sourcePost
      bodyPost result xs args1 prog ss envs location returned guards ih nonzero execution
      notError bodyRun
  have poppedEq : popped' = popped := Option.some.inj (popRun'.symm.trans popRun)
  rw [poppedEq] at domain'
  have continuationIHB := ihB.1 xs args1 prog ss envs location returned bodyPost popped
    ⟨guards, nonzero, bodyRun, invalid', popRun, domain'⟩
  have popClock : popped.clock = bodyPost.clock :=
    (WordSemStateFiniteExact.popEnvConst _ _ popRun).1
  have contCode : CodeBoundedW S (WordSemStateFiniteExact.setVars values returned popped) :=
    CodeBoundedW.setVars _ _ (CodeBoundedW.popEnv popRun
      (codeBoundedW_evaluate S bodyRun (CodeBoundedW.callEnv_pushEnv args1 ss envs none bndCode)))
  obtain ⟨retConventions, retFlat, retMaximum, retLength, retBitmapBound, retBitmapPrefix, retLabels⟩ :=
    continuationCompilationFacts ac k callerSize frame values names retCode l1 l2 dest args
      initial bs savedBitmaps finalBitmaps n savedIndex finalIndex destinationCode savedCode
      returnCode compiled destination conventions flat maximum destinationCompile savedCompile
      returnCompile compilation lengthBound bitmapBound bitmapPrefix labels
  obtain ⟨bitmapGrowth, codeGrowth⟩ := returningHistoryGrowth initial saved moved target restored
    (.seq destinationCode savedCode)
    (stackArgsNative destination (args.length + 1) (k, callerSize, frame)) callee
    k callerSize frame l1 l2 bodyExtraClock values (some (.result location))
    preludeRun argumentsRun calleeRun copyRun
  have restoredLabels : ∀ loc, StackSem.getLabelsExact returnCode loc →
      StackSem.locCheckExact restored.code loc := by
    intro loc member
    exact LocationLabels.locCheckSubset initial.code restored.code codeGrowth loc (retLabels loc member)
  obtain ⟨extraClock, targetPost, targetResult, targetContinuation, conclusion, bound, hrv⟩ :=
    executeReturningContinuationB ac k callerSize frame values retCode
      (WordSemStateFiniteExact.setVars values returned popped) sourcePost target restored result
      savedBitmaps finalBitmaps savedIndex finalIndex returnCode lens S continuationIHB
      sourceContinuation notError restoredRelation retConventions retFlat returnCompile retLength
      (retBitmapBound.trans bitmapGrowth.length_le)
      (retBitmapPrefix.trans (bitmapGrowth.drop _)) restoredLabels retMaximum copyRun bndSize contCode
  obtain ⟨gc, tail, sourceFrame, _, _, sourceHandler, _, _⟩ :=
    returnedCallerFrame prog source bodyPost envs args1 ss location returned bodyRun
  have poppedHandler : popped.handler = bodyPost.handler := by
    have pop := popRun
    rw [WordSemStateFiniteExact.popEnv, sourceFrame] at pop
    have shape := Option.some.inj pop
    rw [← shape]
  have handler : (WordSemStateFiniteExact.setVars values returned popped).handler = source.handler :=
    poppedHandler.trans sourceHandler
  rw [returningResultInitialHandler ac k callerSize frame source
    (WordSemStateFiniteExact.setVars values returned popped) sourcePost targetPost
    result targetResult lens handler] at conclusion
  change extraClock + S * sourcePost.clock ≤ S * popped.clock + wsizeRes retCode result at bound
  rw [popClock] at bound
  exact ⟨popped, restored, extraClock, targetPost, targetResult, popRun, copyRun,
    targetContinuation, conclusion, bound, hrv⟩

theorem simulateCalleeBodyAtB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (k callerSize callerFrame : Nat)
    (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode : WordLangProgHOL (BitVec width)) (l1 l2 : Nat)
    (dest : Option Nat) (args : List Nat)
    (source sourcePost bodyPost : WordSemStateFiniteExact width (Nat × C) F)
    (result bodyResult : Option (WordSemResult width))
    (saved : StackSemStateFiniteExact width C F) (lens : List Nat)
    (xs args1 : List (WordLocW width)) (prog : WordLangProgHOL (BitVec width))
    (ss : Option Nat) (envs : Spt (WordLocW width) × Spt (WordLocW width))
    (destinationCode : HolProg width) (destination : Sum Nat Nat)
    (guards : SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs)
    (callerRelation : stateRel ac k callerSize callerFrame source saved lens 0)
    (pushedRelation : stateRel ac k 0 0
      {WordSemStateFiniteExact.pushEnv envs none source with locals := .ln, localsSize := some 0}
      saved (callerFrame :: lens) 0)
    (conventions : postAllocConventionsHOL k
      (.call (some (values, names, retCode, l1, l2)) dest args none) = true)
    (maximum : maxVarHOL
      (.call (some (values, names, retCode, l1, l2)) dest args none) < 2 * callerFrame + 2 * k)
    (destinationCompile : callDestNative dest args (k, callerSize, callerFrame) =
      (destinationCode, destination))
    (ih : InductionHypotheses ac values names retCode l1 l2 dest args source)
    (nonzero : source.clock ≠ 0)
    (execution : WordSemStateFiniteExact.evaluate
      (.call (some (values, names, retCode, l1, l2)) dest args none) source =
      (result, sourcePost))
    (notError : result ≠ some .error)
    (bodyRun : WordSemStateFiniteExact.evaluate prog
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs none (WordSemStateFiniteExact.decClock source))) =
      (bodyResult, bodyPost))
    (location calleeSize calleeFrame : Nat) (body : HolProg width)
    (bs bsPost : AppList (BitVec width)) (n nPost : Nat)
    (targetCode : sptLookup location saved.code = some
      (.seq (.stackAlloc (calleeSize - (args1.length - k))) body))
    (bodyCompile : compNative ac false prog (bs, n) (k, calleeSize, calleeFrame) =
      (body, (bsPost, nPost)))
    (bodyConventions : postAllocConventionsHOL k prog = true)
    (bodyFlat : flatExpConventions prog = true)
    (bitmapLength : (appListAppend bs).length ≤ n)
    (bitmapBound : n - (appListAppend bs).length ≤ saved.bitmaps.length)
    (bitmapPrefix : (appListAppend bsPost).IsPrefix
      (saved.bitmaps.drop (n - (appListAppend bs).length)))
    (calleeLocalsSize : ss.getD calleeSize = calleeSize)
    (calleeShape : if calleeFrame = 0 then calleeSize = 0 else calleeSize = calleeFrame + 1)
    (argumentBound : args1.length - k ≤ calleeFrame)
    (bodyMaximum : maxVarHOL prog < 2 * calleeFrame + 2 * k)
    (space : calleeSize ≤ saved.stackSpace)
    (S : Nat) (ihB : InductionHypothesesB ac S values names retCode l1 l2 dest args source)
    (bndCode : CodeBoundedW S source) :
    ∃ (moved entry : StackSemStateFiniteExact width C F)
          (extraClock : Nat) (targetPost : StackSemStateFiniteExact width C F)
          (targetResult : Option (StackSemResult width)),
          StackSemEvaluate.evaluate (stackArgsNative destination (args.length + 1)
            (k, callerSize, callerFrame), saved) = (none, moved) ∧
          StackSemEvaluate.evaluate
            (.stackAlloc (calleeSize - (args1.length - k)),
              StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved)) =
            (none, entry) ∧
          StackSemEvaluate.evaluate (body, {entry with clock := entry.clock + extraClock}) =
            (targetResult, targetPost) ∧
          StackSemEvaluate.evaluate
            (.seq (.stackAlloc (calleeSize - (args1.length - k))) body,
              {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
                clock := (StackSemStateOps.decClock moved).clock + extraClock}) =
            (targetResult, targetPost) ∧
          compCorrectResult ac k calleeSize calleeFrame
            (WordSemStateFiniteExact.callEnv args1 ss
              (WordSemStateFiniteExact.pushEnv envs none
                (WordSemStateFiniteExact.decClock source)))
            bodyPost targetPost bodyResult targetResult (callerFrame :: lens) ∧
          extraClock + S * bodyPost.clock ≤ S * (source.clock - 1) + wsize prog ∧
          (∀ Sc Sl Sr, Sr ≤ Sc →
            InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr
              (.seq (.stackAlloc (calleeSize - (args1.length - k))) body)
              {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
                clock := (StackSemStateOps.decClock moved).clock + extraClock} ≤
              InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr prog
                (WordSemStateFiniteExact.callEnv args1 ss
                  (WordSemStateFiniteExact.pushEnv envs none
                    (WordSemStateFiniteExact.decClock source)))) := by
  obtain ⟨moved, entry, moveRun, allocationRun, entryRelation⟩ :=
    enterCallee ac k callerSize callerFrame calleeSize calleeFrame values names retCode
      l1 l2 dest args source saved lens xs args1 prog ss envs destinationCode destination
      guards callerRelation pushedRelation conventions maximum destinationCompile
      calleeShape calleeLocalsSize argumentBound space
  have moveGrowth := Compiler.Backend.StackProps.EvaluateMono.evaluateMono
    (stackArgsNative destination (args.length + 1) (k, callerSize, callerFrame))
    saved moved none moveRun
  have entryGrowth := Compiler.Backend.StackProps.EvaluateMono.evaluateMono
    (.stackAlloc (calleeSize - (args1.length - k)))
    (StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved))
    entry none allocationRun
  have bitmapGrowth : saved.bitmaps.IsPrefix entry.bitmaps :=
    moveGrowth.1.trans entryGrowth.1
  have codeGrowth : sptSubspt saved.code entry.code :=
    sptSubsptTrans _ _ _ ⟨moveGrowth.2, entryGrowth.2⟩
  have labels : ∀ loc, StackSem.getLabelsExact body loc →
      StackSem.locCheckExact entry.code loc := by
    intro loc member
    apply LocationLabels.locCheckSubset saved.code entry.code codeGrowth loc
    exact Or.inr ⟨location, .seq (.stackAlloc (calleeSize - (args1.length - k))) body,
      targetCode, by unfold StackSem.getLabelsExact; exact Or.inr member⟩
  have bodyNotError := calleeNotError values names retCode l1 l2 dest args source
    sourcePost bodyPost result bodyResult xs args1 prog ss envs guards nonzero execution
    notError bodyRun
  obtain ⟨extraClock, targetPost, targetResult, targetRun, conclusion, bound, hrv⟩ :=
    ihB.2 xs args1 prog ss envs ⟨guards, nonzero⟩ k calleeSize calleeFrame bodyPost entry
      bodyResult bs bsPost n nPost body (callerFrame :: lens)
      ⟨bodyRun, bodyNotError, entryRelation, bodyConventions, bodyFlat, bodyCompile,
        bitmapLength, bitmapBound.trans bitmapGrowth.length_le,
        bitmapPrefix.trans (bitmapGrowth.drop _), labels, bodyMaximum⟩
      (CodeBoundedW.findCode guards.2.2.1 bndCode)
      (CodeBoundedW.callEnv_pushEnv args1 ss envs none bndCode)
  rw [clock_callEnv_pushEnv_decClock] at bound
  have allocationClock : ∀ extra : Nat,
      StackSemEvaluate.evaluate
        (.stackAlloc (calleeSize - (args1.length - k)),
          {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
            clock := (StackSemStateOps.decClock moved).clock + extra}) =
        (none, {entry with clock := entry.clock + extra}) := by
    intro extra
    have success := allocationRun
    rw [StackSemEvaluate.evaluate_stackAlloc] at success
    split_ifs at success with disabled insufficient
    · cases (Prod.mk.inj success).1
    · cases (Prod.mk.inj success).1
    obtain ⟨_, rfl⟩ := Prod.mk.inj success
    rw [StackSemEvaluate.evaluate_stackAlloc, if_neg disabled, if_neg insufficient]
    rfl
  have calleeRun : StackSemEvaluate.evaluate
      (.seq (.stackAlloc (calleeSize - (args1.length - k))) body,
        {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
          clock := (StackSemStateOps.decClock moved).clock + extraClock}) =
      (targetResult, targetPost) := by
    rw [StackSemEvaluate.evaluate_seq, StackSemEvaluateClock.fixClockEvaluate,
      allocationClock extraClock]
    exact targetRun
  exact ⟨moved, entry, extraClock, targetPost, targetResult, moveRun, allocationRun,
    targetRun, calleeRun, conclusion, Nat.le_trans bound (Nat.add_le_add_left (wsizeRes_le_wsize prog _) _),
    fun Sc Sl Sr hSr => by
      rw [InitECandidate.Solver.RvBound.stackRvBudget_seq_budgetZero_none Sc Sl Sr rfl (allocationClock extraClock)]
      exact hrv Sc Sl Sr hSr⟩

theorem simulatePreparedCalleeBodyB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (k f frame : Nat)
    (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode : WordLangProgHOL (BitVec width)) (l1 l2 : Nat)
    (dest : Option Nat) (args : List Nat)
    (source : WordSemStateFiniteExact width (Nat × C) F)
    (target : StackSemStateFiniteExact width C F) (lens : List Nat)
    (xs args1 : List (WordLocW width)) (prog : WordLangProgHOL (BitVec width))
    (ss : Option Nat) (envs : Spt (WordLocW width) × Spt (WordLocW width))
    (bs savedBitmaps : AppList (BitVec width)) (n savedIndex : Nat)
    (destinationCode savedCode : HolProg width) (destination : Sum Nat Nat)
    (guards : SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs)
    (related : stateRel ac k f frame source target lens 0)
    (conventions : postAllocConventionsHOL k
      (.call (some (values, names, retCode, l1, l2)) dest args none) = true)
    (maximum : maxVarHOL
      (.call (some (values, names, retCode, l1, l2)) dest args none) < 2 * frame + 2 * k)
    (destinationCompile : callDestNative dest args (k, f, frame) = (destinationCode, destination))
    (savedCompile : wLiveNative names (bs, n) (k, f, frame) = (savedCode, (savedBitmaps, savedIndex)))
    (bitmapLength : (appListAppend bs).length ≤ n)
    (bitmapBound : n - (appListAppend bs).length ≤ target.bitmaps.length)
    (bitmapPrefix : (appListAppend savedBitmaps).IsPrefix
      (target.bitmaps.drop (n - (appListAppend bs).length)))
    (sourcePost bodyPost : WordSemStateFiniteExact width (Nat × C) F)
    (result bodyResult : Option (WordSemResult width))
    (ih : InductionHypotheses ac values names retCode l1 l2 dest args source)
    (nonzero : source.clock ≠ 0)
    (execution : WordSemStateFiniteExact.evaluate
      (.call (some (values, names, retCode, l1, l2)) dest args none) source =
      (result, sourcePost))
    (notError : result ≠ some .error)
    (bodyRun : WordSemStateFiniteExact.evaluate prog
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs none (WordSemStateFiniteExact.decClock source))) =
      (bodyResult, bodyPost))
    (space : Compiler.Backend.WordToStack.stackArgCount destination (args.length + 1) k ≤ target.stackSpace)
    (S : Nat) (ihB : InductionHypothesesB ac S values names retCode l1 l2 dest args source)
    (bndCode : CodeBoundedW S source) :
    ∃ (destinationTarget saved moved : StackSemStateFiniteExact width C F)
      (location calleeSize calleeFrame : Nat) (body : HolProg width)
      (calleeBs calleeBsPost : AppList (BitVec width)) (calleeIndex calleeIndexPost : Nat),
      StackSemEvaluate.evaluate (destinationCode, target) = (none, destinationTarget) ∧
      StackSemEvaluate.evaluate (savedCode, destinationTarget) = (none, saved) ∧
      StackSemEvaluate.evaluate (stackArgsNative destination (args.length + 1) (k, f, frame), saved) =
        (none, moved) ∧
      stateRel ac k f frame source saved lens 0 ∧
      stateRel ac k 0 0
        {WordSemStateFiniteExact.pushEnv envs none source with locals := .ln, localsSize := some 0}
        saved (frame :: lens) 0 ∧
      sptLookup location source.code = some (args1.length, prog) ∧
      sptLookup location saved.code = some
        (.seq (.stackAlloc (calleeSize - (args1.length - k))) body) ∧
      compNative ac false prog (calleeBs, calleeIndex) (k, calleeSize, calleeFrame) =
        (body, (calleeBsPost, calleeIndexPost)) ∧
      postAllocConventionsHOL k prog = true ∧ flatExpConventions prog = true ∧
      (appListAppend calleeBs).length ≤ calleeIndex ∧
      calleeIndex - (appListAppend calleeBs).length ≤ target.bitmaps.length ∧
      (appListAppend calleeBsPost).IsPrefix
        (target.bitmaps.drop (calleeIndex - (appListAppend calleeBs).length)) ∧
      ss.getD calleeSize = calleeSize ∧
      (if calleeFrame = 0 then calleeSize = 0 else calleeSize = calleeFrame + 1) ∧
      args1.length - k ≤ calleeFrame ∧ maxVarHOL prog < 2 * calleeFrame + 2 * k ∧
      calleeFrame = max (maxVarHOL prog / 2 + 1 - k) (args1.length - k) ∧
      StackSemControl.findCode destination (moved.regs.eraseEq 0) moved.code =
        some (.seq (.stackAlloc (calleeSize - (args1.length - k))) body) ∧
      saved.stackSpace = target.stackSpace ∧
      (calleeSize ≤ target.stackSpace →
        ∃ (entry : StackSemStateFiniteExact width C F) (extraClock : Nat)
          (targetPost : StackSemStateFiniteExact width C F)
          (targetResult : Option (StackSemResult width)),
          StackSemEvaluate.evaluate
            (.stackAlloc (calleeSize - (args1.length - k)),
              StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved)) =
            (none, entry) ∧
          StackSemEvaluate.evaluate (body, {entry with clock := entry.clock + extraClock}) =
            (targetResult, targetPost) ∧
          StackSemEvaluate.evaluate
            (.seq (.stackAlloc (calleeSize - (args1.length - k))) body,
              {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
                clock := (StackSemStateOps.decClock moved).clock + extraClock}) =
            (targetResult, targetPost) ∧
          compCorrectResult ac k calleeSize calleeFrame
            (WordSemStateFiniteExact.callEnv args1 ss
              (WordSemStateFiniteExact.pushEnv envs none (WordSemStateFiniteExact.decClock source)))
            bodyPost targetPost bodyResult targetResult (frame :: lens) ∧
          extraClock + S * bodyPost.clock ≤ S * (source.clock - 1) + wsize prog ∧
          (∀ Sc Sl Sr, Sr ≤ Sc →
            InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr
              (.seq (.stackAlloc (calleeSize - (args1.length - k))) body)
              {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
                clock := (StackSemStateOps.decClock moved).clock + extraClock} ≤
              InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr prog
                (WordSemStateFiniteExact.callEnv args1 ss
                  (WordSemStateFiniteExact.pushEnv envs none
                    (WordSemStateFiniteExact.decClock source))))) := by
  obtain ⟨destinationTarget, saved, moved, location, calleeSize, calleeFrame, body,
    calleeBs, calleeBsPost, calleeIndex, calleeIndexPost, destinationRun, savedRun, moveRun,
    savedRelation, pushedRelation, sourceCode, savedLookup, bodyCompile, bodyConventions,
    bodyFlat, calleeBitmapLength, calleeBitmapBound, calleeBitmapPrefix, calleeLocalsSize,
    calleeShape, calleeArgumentBound, bodyMaximum, calleeFrameEq, found, savedSpace, movedState⟩ :=
    prepareCalleeDestinationAt ac k f frame values names retCode l1 l2 dest args source target
      lens xs args1 prog ss envs bs savedBitmaps n savedIndex destinationCode savedCode destination
      guards related conventions maximum destinationCompile savedCompile bitmapLength bitmapBound
      bitmapPrefix space
  refine ⟨destinationTarget, saved, moved, location, calleeSize, calleeFrame, body,
    calleeBs, calleeBsPost, calleeIndex, calleeIndexPost, destinationRun, savedRun, moveRun,
    savedRelation, pushedRelation, sourceCode, savedLookup, bodyCompile, bodyConventions,
    bodyFlat, calleeBitmapLength, calleeBitmapBound, calleeBitmapPrefix, calleeLocalsSize,
    calleeShape, calleeArgumentBound, bodyMaximum, calleeFrameEq, found, savedSpace, ?_⟩
  intro calleeSpace
  have destinationGrowth := (Compiler.Backend.StackProps.EvaluateMono.evaluateMono
    destinationCode target destinationTarget none destinationRun).1
  have savedGrowth := (Compiler.Backend.StackProps.EvaluateMono.evaluateMono
    savedCode destinationTarget saved none savedRun).1
  have bitmapGrowth : target.bitmaps.IsPrefix saved.bitmaps :=
    destinationGrowth.trans savedGrowth
  obtain ⟨movedAgain, entry, extraClock, targetPost, targetResult, moveAgain,
    allocationRun, targetRun, calleeRun, conclusion, bound, hrv⟩ :=
    simulateCalleeBodyAtB ac k f frame values names retCode l1 l2 dest args source sourcePost
      bodyPost result bodyResult saved lens xs args1 prog ss envs destinationCode destination
      guards savedRelation pushedRelation conventions maximum destinationCompile ih nonzero
      execution notError bodyRun location calleeSize calleeFrame body calleeBs calleeBsPost
      calleeIndex calleeIndexPost savedLookup bodyCompile bodyConventions bodyFlat
      calleeBitmapLength (calleeBitmapBound.trans bitmapGrowth.length_le)
      (calleeBitmapPrefix.trans (bitmapGrowth.drop _)) calleeLocalsSize calleeShape
      calleeArgumentBound bodyMaximum (by rwa [savedSpace]) S ihB bndCode
  have movedEq : movedAgain = moved := congrArg Prod.snd (moveAgain.symm.trans moveRun)
  subst movedAgain
  exact ⟨entry, extraClock, targetPost, targetResult, allocationRun, targetRun, calleeRun,
    conclusion, bound, hrv⟩

theorem normalCompiledCallFromHistoryB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (k callerSize frame calleeSize calleeFrame : Nat)
    (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode : WordLangProgHOL (BitVec width)) (l1 l2 : Nat)
    (dest : Option Nat) (args : List Nat)
    (source sourcePost bodyPost : WordSemStateFiniteExact width (Nat × C) F)
    (result : Option (WordSemResult width))
    (location : WordLocW width) (returned : List (WordLocW width))
    (saved target : StackSemStateFiniteExact width C F) (lens : List Nat)
    (xs args1 : List (WordLocW width)) (prog : WordLangProgHOL (BitVec width))
    (ss : Option Nat) (envs : Spt (WordLocW width) × Spt (WordLocW width))
    (guards : SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs)
    (callerRelation : stateRel ac k callerSize frame source saved lens 0)
    (conventions : postAllocConventionsHOL k
      (.call (some (values, names, retCode, l1, l2)) dest args none) = true)
    (maximum : maxVarHOL
      (.call (some (values, names, retCode, l1, l2)) dest args none) < 2 * frame + 2 * k)
    (ih : InductionHypotheses ac values names retCode l1 l2 dest args source)
    (nonzero : source.clock ≠ 0)
    (execution : WordSemStateFiniteExact.evaluate
      (.call (some (values, names, retCode, l1, l2)) dest args none) source =
      (result, sourcePost)) (notError : result ≠ some .error)
    (bodyRun : WordSemStateFiniteExact.evaluate prog
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs none (WordSemStateFiniteExact.decClock source))) =
      (some (.result location returned), bodyPost))
    (bodyConclusion : compCorrectResult ac k calleeSize calleeFrame
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs none (WordSemStateFiniteExact.decClock source)))
      bodyPost target (some (.result location returned)) (some (.result location)) (frame :: lens))
    (initial moved : StackSemStateFiniteExact width C F)
    (bs savedBitmaps finalBitmaps : AppList (BitVec width)) (n savedIndex finalIndex : Nat)
    (destinationCode savedCode returnCode compiled callee : HolProg width)
    (destination : Sum Nat Nat) (bodyExtraClock : Nat)
    (flat : flatExpConventions
      (.call (some (values, names, retCode, l1, l2)) dest args none) = true)
    (destinationCompile : callDestNative dest args (k, callerSize, frame) =
      (destinationCode, destination))
    (savedCompile : wLiveNative names (bs, n) (k, callerSize, frame) =
      (savedCode, (savedBitmaps, savedIndex)))
    (returnCompile : compNative ac false retCode (savedBitmaps, savedIndex) (k, callerSize, frame) =
      (returnCode, (finalBitmaps, finalIndex)))
    (compilation : compNative ac false
      (.call (some (values, names, retCode, l1, l2)) dest args none) (bs, n) (k, callerSize, frame) =
      (compiled, (finalBitmaps, finalIndex)))
    (lengthBound : (appListAppend bs).length ≤ n)
    (bitmapBound : n - (appListAppend bs).length ≤ initial.bitmaps.length)
    (bitmapPrefix : (appListAppend finalBitmaps).IsPrefix
      (initial.bitmaps.drop (n - (appListAppend bs).length)))
    (labels : ∀ loc, StackSem.getLabelsExact compiled loc → StackSem.locCheckExact initial.code loc)
    (preludeRun : StackSemEvaluate.evaluate (.seq destinationCode savedCode, initial) = (none, saved))
    (argumentsRun : StackSemEvaluate.evaluate
      (stackArgsNative destination (args.length + 1) (k, callerSize, frame), saved) = (none, moved))
    (calleeRun : StackSemEvaluate.evaluate
      (callee, {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
        clock := (StackSemStateOps.decClock moved).clock + bodyExtraClock}) =
      (some (.result location), target))
    (found : StackSemControl.findCode destination (moved.regs.eraseEq 0) moved.code = some callee)
    (S : Nat) (ihB : InductionHypothesesB ac S values names retCode l1 l2 dest args source)
    (bndCode : CodeBoundedW S source)
    (bndSize : wsize ((.call (some (values, names, retCode, l1, l2)) dest args none) :
      WordLangProgHOL (BitVec width)) ≤ S)
    (bodyBound : bodyExtraClock + S * bodyPost.clock ≤ S * (source.clock - 1) + wsize prog)
    (bodyRv : ∀ Sc Sl Sr, Sr ≤ Sc →
      InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr callee
        {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
          clock := (StackSemStateOps.decClock moved).clock + bodyExtraClock} ≤
        InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr prog
          (WordSemStateFiniteExact.callEnv args1 ss
            (WordSemStateFiniteExact.pushEnv envs none (WordSemStateFiniteExact.decClock source)))) :
    ∃ (extraClock : Nat) (targetPost : StackSemStateFiniteExact width C F)
      (targetResult : Option (StackSemResult width)),
      StackSemEvaluate.evaluate (compiled, {initial with clock := initial.clock + extraClock}) =
        (targetResult, targetPost) ∧
      compCorrectResult ac k callerSize frame source sourcePost targetPost result targetResult lens ∧
      extraClock + S * sourcePost.clock ≤ S * source.clock +
        wsizeRes ((.call (some (values, names, retCode, l1, l2)) dest args none) :
          WordLangProgHOL (BitVec width)) result ∧
      (∀ Sc Sl Sr, Sr ≤ Sc →
        InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr compiled
          {initial with clock := initial.clock + extraClock} ≤
          InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr
            (.call (some (values, names, retCode, l1, l2)) dest args none) source) := by
  have retSize : wsize retCode ≤ S := by simpa only [wsize, wsizePair] using bndSize
  obtain ⟨_, _, _, _, _, _, _, _, _, _, valid, _, _⟩ := sourceReturningContinuation ac values names
    retCode l1 l2 dest args source sourcePost bodyPost result xs args1 prog ss envs location
    returned guards ih nonzero execution notError bodyRun
  have locationEq : location = .loc l1 l2 := by
    by_contra different
    exact valid (Or.inl different)
  obtain ⟨popped, restored, continuationClock, finalTarget, finalResult, popRun, _, continuationRun,
    conclusion, contBound, contRv⟩ := simulateReturningContinuationFromHistoryB ac k callerSize frame calleeSize
    calleeFrame values names retCode l1 l2 dest args source sourcePost bodyPost result location
    returned saved target lens xs args1 prog ss envs guards callerRelation conventions maximum
    ih nonzero execution notError bodyRun bodyConclusion initial moved bs savedBitmaps finalBitmaps
    n savedIndex finalIndex destinationCode savedCode returnCode compiled callee destination
    bodyExtraClock flat destinationCompile savedCompile returnCompile compilation lengthBound
    bitmapBound bitmapPrefix labels preludeRun argumentsRun calleeRun S ihB retSize bndCode
  have argumentClock := stackArgumentsClockFree (C := C) (F := F) k callerSize frame
    destination (args.length + 1) saved saved.clock
  change StackSemEvaluate.evaluate
      (stackArgsNative destination (args.length + 1) (k, callerSize, frame), saved) =
    Prod.map id (fun state => {state with clock := saved.clock})
      (StackSemEvaluate.evaluate
        (stackArgsNative destination (args.length + 1) (k, callerSize, frame), saved)) at argumentClock
  rw [argumentsRun] at argumentClock
  have movedClock : moved.clock = saved.clock :=
    congrArg (fun state => state.clock) (Prod.mk.inj argumentClock).2
  have movedNonzero : moved.clock ≠ 0 := by
    rw [movedClock, ← callerRelation.1]
    exact nonzero
  have actualContinuation : StackSemEvaluate.evaluate
      (.seq .skip (copyRetNative false false (k, callerSize, frame) values returnCode),
        {target with clock := target.clock + continuationClock}) = (finalResult, finalTarget) := by
    rw [StackSemEvaluate.evaluate_seq, StackSemEvaluateClock.fixClockEvaluate,
      StackSemEvaluate.evaluate_skip]
    exact continuationRun
  rw [locationEq] at calleeRun
  have callRun := returningCallContinuationRun moved target finalTarget l1 l2 bodyExtraClock
    continuationClock destination callee
    (.seq .skip (copyRetNative false false (k, callerSize, frame) values returnCode)) finalResult
    found movedNonzero calleeRun actualContinuation
  have completePrelude : StackSemEvaluate.evaluate
      (.seq destinationCode (.seq savedCode
        (stackArgsNative destination (args.length + 1) (k, callerSize, frame))), initial) =
      (none, moved) := by
    rw [Compiler.Backend.StackRemove.CopyLoopProof.sequenceAssoc,
      StackSemEvaluate.evaluate_seq, StackSemEvaluateClock.fixClockEvaluate, preludeRun]
    exact argumentsRun
  refine ⟨bodyExtraClock + continuationClock, finalTarget, finalResult, ?_, conclusion,
    callBound nonzero (CodeBoundedW.findCode guards.2.2.1 bndCode) bodyBound contBound
      (wsizeRes_call_ret values names retCode l1 l2 dest args none result), ?_⟩
  · exact completeCallFromPrelude ac k callerSize frame values names retCode l1 l2 dest args
      bs savedBitmaps finalBitmaps n savedIndex finalIndex destinationCode savedCode returnCode compiled
      destination initial moved finalTarget (bodyExtraClock + continuationClock) finalResult
      destinationCompile savedCompile returnCompile compilation completePrelude callRun
  · intro Sc Sl Sr hSr
    rw [completeCallFromPreludeRv Sc Sl Sr ac k callerSize frame values names retCode l1 l2 dest args
      bs savedBitmaps finalBitmaps n savedIndex finalIndex destinationCode savedCode returnCode compiled
      destination initial moved (bodyExtraClock + continuationClock) destinationCompile savedCompile
      returnCompile compilation completePrelude]
    have hnzM : moved.clock + (bodyExtraClock + continuationClock) ≠ 0 := by omega
    have hdecM : StackSemStateOps.decClock
        (StackSemStateOps.setVar 0 (.loc l1 l2) {moved with clock := moved.clock + (bodyExtraClock + continuationClock)}) =
        {{StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
            clock := (StackSemStateOps.decClock moved).clock + bodyExtraClock} with
          clock := ((StackSemStateOps.decClock moved).clock + bodyExtraClock) + continuationClock} := by
      simp only [StackSemStateOps.setVar, StackSemStateOps.decClock]; congr 1; omega
    have hextCallee := Compiler.Backend.StackProps.evaluateAddClock continuationClock callee
      {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
        clock := (StackSemStateOps.decClock moved).clock + bodyExtraClock}
      (some (.result (.loc l1 l2))) target ⟨calleeRun, by simp⟩
    conv_lhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]
    simp only [found, hnzM, ↓reduceDIte, hdecM, hextCallee, ne_eq, not_true_eq_false, ↓reduceIte]
    rw [InitECandidate.Solver.RvBound.stackRvBudget_addClock Sc Sl Sr callee _ _ target
      continuationClock calleeRun (by simp)]
    rw [InitECandidate.Solver.RvBound.stackRvBudget_seq_budgetZero_none Sc Sl Sr rfl
      (StackSemEvaluate.evaluate_skip _)]
    -- Unfold `wordRvBudget` on the returning call
    obtain ⟨gGet, gBad, gFind, gValid, gCut⟩ := guards
    obtain ⟨_, _, popped', _, _, _, _, _, hpop2, hdom2, hval2, _, _⟩ := sourceReturningContinuation ac values names
      retCode l1 l2 dest args source sourcePost bodyPost result xs args1 prog ss envs location
      returned ⟨gGet, gBad, gFind, gValid, gCut⟩ ih nonzero execution notError bodyRun
    have hpopEq : popped = popped' := Option.some.inj (popRun.symm.trans hpop2)
    conv_rhs => rw [InitECandidate.Solver.RvBound.wordRvBudget]
    simp only [gGet, gBad, Bool.false_eq_true, ↓reduceIte, gFind, gValid, gCut, nonzero, ↓reduceDIte]
    rw [WordSemStateFiniteExact.fix_clock_evaluate, bodyRun]
    dsimp only
    simp only [locationEq, not_or] at hval2
    have hneCheck : ¬ (location ≠ WordLocW.loc l1 l2 ∨ returned.length ≠ values.length) := by
      simp [locationEq, hval2.2]
    rw [if_neg hneCheck, popRun]
    dsimp only
    rw [if_pos (by rw [hpopEq]; exact hdom2)]
    have hcw := callDestWeight_le_Sc hSr destination
    have hb1 := bodyRv Sc Sl Sr hSr
    have hb2 := contRv Sc Sl Sr hSr
    exact Nat.add_le_add (Nat.add_le_add hcw hb1) hb2

theorem simulateSuccessfulCallB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (k f frame : Nat)
    (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode : WordLangProgHOL (BitVec width)) (l1 l2 : Nat)
    (dest : Option Nat) (args : List Nat)
    (source : WordSemStateFiniteExact width (Nat × C) F)
    (target : StackSemStateFiniteExact width C F) (lens : List Nat)
    (xs args1 : List (WordLocW width)) (prog : WordLangProgHOL (BitVec width))
    (ss : Option Nat) (envs : Spt (WordLocW width) × Spt (WordLocW width))
    (bs savedBitmaps finalBitmaps : AppList (BitVec width)) (n savedIndex finalIndex : Nat)
    (destinationCode savedCode returnCode compiled : HolProg width) (destination : Sum Nat Nat)
    (guards : SourceGuards values names retCode l1 l2 dest args source xs args1 prog ss envs)
    (related : stateRel ac k f frame source target lens 0)
    (conventions : postAllocConventionsHOL k
      (.call (some (values, names, retCode, l1, l2)) dest args none) = true)
    (maximum : maxVarHOL
      (.call (some (values, names, retCode, l1, l2)) dest args none) < 2 * frame + 2 * k)
    (destinationCompile : callDestNative dest args (k, f, frame) = (destinationCode, destination))
    (savedCompile : wLiveNative names (bs, n) (k, f, frame) = (savedCode, (savedBitmaps, savedIndex)))
    (returnCompile : compNative ac false retCode (savedBitmaps, savedIndex) (k, f, frame) =
      (returnCode, (finalBitmaps, finalIndex)))
    (compilation : compNative ac false
      (.call (some (values, names, retCode, l1, l2)) dest args none) (bs, n) (k, f, frame) =
      (compiled, (finalBitmaps, finalIndex)))
    (flat : flatExpConventions
      (.call (some (values, names, retCode, l1, l2)) dest args none) = true)
    (labels : ∀ loc, StackSem.getLabelsExact compiled loc → StackSem.locCheckExact target.code loc)
    (bitmapLength : (appListAppend bs).length ≤ n)
    (bitmapBound : n - (appListAppend bs).length ≤ target.bitmaps.length)
    (bitmapPrefix : (appListAppend finalBitmaps).IsPrefix
      (target.bitmaps.drop (n - (appListAppend bs).length)))
    (sourcePost bodyPost : WordSemStateFiniteExact width (Nat × C) F)
    (result bodyResult : Option (WordSemResult width))
    (ih : InductionHypotheses ac values names retCode l1 l2 dest args source)
    (nonzero : source.clock ≠ 0)
    (execution : WordSemStateFiniteExact.evaluate
      (.call (some (values, names, retCode, l1, l2)) dest args none) source =
      (result, sourcePost))
    (notError : result ≠ some .error)
    (bodyRun : WordSemStateFiniteExact.evaluate prog
      (WordSemStateFiniteExact.callEnv args1 ss
        (WordSemStateFiniteExact.pushEnv envs none (WordSemStateFiniteExact.decClock source))) =
      (bodyResult, bodyPost))
    (space : (if max (maxVarHOL prog / 2 + 1 - k) (args1.length - k) = 0 then 0
      else max (maxVarHOL prog / 2 + 1 - k) (args1.length - k) + 1) ≤ target.stackSpace)
    (S : Nat) (ihB : InductionHypothesesB ac S values names retCode l1 l2 dest args source)
    (bndCode : CodeBoundedW S source)
    (bndSize : wsize ((.call (some (values, names, retCode, l1, l2)) dest args none) :
      WordLangProgHOL (BitVec width)) ≤ S) :
    ∃ (extra : Nat) (targetFinal : StackSemStateFiniteExact width C F)
      (targetResult : Option (StackSemResult width)),
      StackSemEvaluate.evaluate (compiled, {target with clock := target.clock + extra}) =
        (targetResult, targetFinal) ∧
      compCorrectResult ac k f frame source sourcePost targetFinal result targetResult lens ∧
      extra + S * sourcePost.clock ≤ S * source.clock +
        wsizeRes ((.call (some (values, names, retCode, l1, l2)) dest args none) :
          WordLangProgHOL (BitVec width)) result ∧
      (∀ Sc Sl Sr, Sr ≤ Sc →
        InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr compiled
          {target with clock := target.clock + extra} ≤
          InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr
            (.call (some (values, names, retCode, l1, l2)) dest args none) source) := by
  have postClock : sourcePost.clock ≤ bodyPost.clock :=
    returningCallPostClock values names retCode l1 l2 dest args none source sourcePost bodyPost
      result bodyResult xs args1 prog ss envs guards.1 guards.2.1 guards.2.2.1 guards.2.2.2.1
      guards.2.2.2.2 nonzero bodyRun execution
  have progSize := CodeBoundedW.findCode guards.2.2.1 bndCode
  let expectedFrame := max (maxVarHOL prog / 2 + 1 - k) (args1.length - k)
  have countEq := stackArgumentCount values names retCode l1 l2 dest args source xs args1
    prog ss envs k f frame destinationCode destination guards destinationCompile
  have argumentsSpace : Compiler.Backend.WordToStack.stackArgCount destination (args.length + 1) k ≤
      target.stackSpace := by
    rw [countEq]
    have bound : args1.length - k ≤ expectedFrame := Nat.le_max_right _ _
    change (if expectedFrame = 0 then 0 else expectedFrame + 1) ≤ _ at space
    split_ifs at space <;> omega
  have savedPrefix := (compImpIsPrefix ac false retCode (savedBitmaps, savedIndex) (k, f, frame)
    returnCode (finalBitmaps, finalIndex) returnCompile).trans bitmapPrefix
  obtain ⟨destinationTarget, saved, moved, location, calleeSize, calleeFrame, body,
    calleeBs, calleeBsPost, calleeIndex, calleeIndexPost, destinationRun, savedRun, argumentsRun,
    savedRelation, pushedRelation, sourceCode, savedLookup, bodyCompile, bodyConventions,
    bodyFlat, calleeBitmapLength, calleeBitmapBound, calleeBitmapPrefix, calleeLocalsSize,
    calleeShape, calleeArgumentBound, bodyMaximum, calleeFrameEq, found, savedSpace, simulation⟩ :=
    simulatePreparedCalleeBodyB ac k f frame values names retCode l1 l2 dest args source target lens
      xs args1 prog ss envs bs savedBitmaps n savedIndex destinationCode savedCode destination
      guards related conventions maximum destinationCompile savedCompile bitmapLength bitmapBound
      savedPrefix sourcePost bodyPost result bodyResult ih nonzero execution notError bodyRun argumentsSpace
      S ihB bndCode
  have calleeSpace : calleeSize ≤ target.stackSpace := by
    change calleeFrame = expectedFrame at calleeFrameEq
    change (if expectedFrame = 0 then 0 else expectedFrame + 1) ≤ _ at space
    rw [calleeFrameEq] at calleeShape
    split_ifs at calleeShape space <;> omega
  obtain ⟨entry, bodyExtra, calleeTarget, targetResult, allocationRun, bodyTargetRun,
    calleeRun, bodyConclusion, bodyBound, bodyRv⟩ := simulation calleeSpace
  have witnessBound : bodyExtra + S * sourcePost.clock ≤ S * source.clock +
      wsizeRes ((.call (some (values, names, retCode, l1, l2)) dest args none) :
        WordLangProgHOL (BitVec width)) result :=
    callBound1 nonzero progSize bodyBound postClock
  have savedPrelude : StackSemEvaluate.evaluate (.seq destinationCode savedCode, target) =
      (none, saved) := by
    rw [StackSemEvaluate.evaluate_seq, StackSemEvaluateClock.fixClockEvaluate, destinationRun]
    exact savedRun
  have preludeRun : StackSemEvaluate.evaluate
      (.seq destinationCode (.seq savedCode
        (stackArgsNative destination (args.length + 1) (k, f, frame))), target) = (none, moved) := by
    rw [StackSemEvaluate.evaluate_seq, StackSemEvaluateClock.fixClockEvaluate, destinationRun]
    simp only
    rw [StackSemEvaluate.evaluate_seq, StackSemEvaluateClock.fixClockEvaluate, savedRun]
    exact argumentsRun
  have free := completePreludeClockFree (C := C) (F := F) k f frame dest args names
    (bs, n) (savedBitmaps, savedIndex) destinationCode savedCode destination destinationCompile savedCompile
  have fixed := free target target.clock
  change StackSemEvaluate.evaluate
    (.seq destinationCode (.seq savedCode
      (stackArgsNative destination (args.length + 1) (k, f, frame))), target) =
    (Prod.map id (fun state => {state with clock := target.clock}))
      (StackSemEvaluate.evaluate
        (.seq destinationCode (.seq savedCode
          (stackArgsNative destination (args.length + 1) (k, f, frame))), target)) at fixed
  rw [preludeRun] at fixed
  have clockEq : moved.clock = target.clock := congrArg (fun state => state.clock) (Prod.mk.inj fixed).2
  have movedNonzero : moved.clock ≠ 0 := by rw [clockEq, ← related.1]; exact nonzero
  have hwordBase : ∀ Sc Sl Sr,
      Sc + InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr prog
        (WordSemStateFiniteExact.callEnv args1 ss
          (WordSemStateFiniteExact.pushEnv envs none (WordSemStateFiniteExact.decClock source))) ≤
        InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr
          (.call (some (values, names, retCode, l1, l2)) dest args none) source := by
    intro Sc Sl Sr
    obtain ⟨gGet, gBad, gFind, gValid, gCut⟩ := guards
    conv_rhs => rw [InitECandidate.Solver.RvBound.wordRvBudget]
    simp only [gGet, gBad, Bool.false_eq_true, ↓reduceIte, gFind, gValid, gCut, nonzero, ↓reduceDIte]
    rw [WordSemStateFiniteExact.fix_clock_evaluate, bodyRun]
    rcases bodyResult with _ | r
    · exact le_rfl
    · cases r with
      | result loc ys =>
        dsimp only
        split_ifs
        · exact le_rfl
        · cases WordSemStateFiniteExact.popEnv bodyPost with
          | none => exact le_rfl
          | some s1 => dsimp only; split_ifs <;> omega
      | exception loc y => exact le_rfl
      | _ => exact le_rfl
  let callee : HolProg width := .seq (.stackAlloc (calleeSize - (args1.length - k))) body
  let continuation : HolProg width := .seq .skip (copyRetNative false false (k, f, frame) values returnCode)
  have finishTerminal
      (terminal : targetResult = some .timeOut ∨ (∃ value, targetResult = some (.halt value)) ∨
        ∃ event, targetResult = some (.finalFFI event)) :
      ∃ extra targetFinal finalResult,
        StackSemEvaluate.evaluate (compiled, {target with clock := target.clock + extra}) =
          (finalResult, targetFinal) ∧
        compCorrectResult ac k f frame source sourcePost targetFinal result finalResult lens ∧
        extra + S * sourcePost.clock ≤ S * source.clock +
          wsizeRes ((.call (some (values, names, retCode, l1, l2)) dest args none) :
            WordLangProgHOL (BitVec width)) result ∧
        (∀ Sc Sl Sr, Sr ≤ Sc →
          InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr compiled
            {target with clock := target.clock + extra} ≤
            InitECandidate.Solver.RvBound.wordRvBudget Sc Sl Sr
              (.call (some (values, names, retCode, l1, l2)) dest args none) source) := by
    obtain ⟨callRun, conclusion⟩ := terminalCallFromCallee ac k f frame calleeSize calleeFrame values
      names retCode l1 l2 dest args source sourcePost bodyPost result bodyResult target moved calleeTarget
      targetResult lens xs args1 prog ss envs bodyExtra destination callee continuation guards related
      nonzero execution bodyRun found movedNonzero calleeRun bodyConclusion terminal
    refine ⟨bodyExtra, calleeTarget, targetResult,
      completeCallFromPrelude ac k f frame values names retCode l1 l2 dest args bs savedBitmaps
        finalBitmaps n savedIndex finalIndex destinationCode savedCode returnCode compiled destination
        target moved calleeTarget bodyExtra targetResult destinationCompile savedCompile returnCompile
        compilation preludeRun callRun, conclusion, witnessBound, ?_⟩
    intro Sc Sl Sr hSr
    rw [completeCallFromPreludeRv Sc Sl Sr ac k f frame values names retCode l1 l2 dest args bs savedBitmaps
      finalBitmaps n savedIndex finalIndex destinationCode savedCode returnCode compiled destination
      target moved bodyExtra destinationCompile savedCompile returnCompile compilation preludeRun]
    have hnzM : moved.clock + bodyExtra ≠ 0 := by omega
    have hdecM : StackSemStateOps.decClock
        (StackSemStateOps.setVar 0 (.loc l1 l2) {moved with clock := moved.clock + bodyExtra}) =
        {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
          clock := (StackSemStateOps.decClock moved).clock + bodyExtra} := by
      simp only [StackSemStateOps.setVar, StackSemStateOps.decClock]; congr 1; omega
    conv_lhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]
    simp only [found, hnzM, ↓reduceDIte, hdecM]
    dsimp only [callee] at *
    simp only [calleeRun]
    have hcw := callDestWeight_le_Sc hSr destination
    have hb1 := bodyRv Sc Sl Sr hSr
    have hwb := hwordBase Sc Sl Sr
    rcases terminal with rfl | ⟨v, rfl⟩ | ⟨e, rfl⟩ <;>
      exact Nat.le_trans (Nat.add_le_add hcw hb1) hwb
  by_cases matching : bodyResult.map compileResult = targetResult
  · have outcomes := calleeOutcomeCases values names retCode l1 l2 dest args source sourcePost
      bodyPost result bodyResult xs args1 prog ss envs guards nonzero execution bodyRun notError
    rcases outcomes with ⟨returnLocation, returned, rfl⟩ | ⟨exceptionLocation, value, rfl⟩ |
      timeout | resource | ⟨event, ffi⟩
    · have targetEq : targetResult = some (.result returnLocation) := by
        simpa only [Option.map_some, compileResult] using matching.symm
      subst targetResult
      exact normalCompiledCallFromHistoryB ac k f frame calleeSize calleeFrame values names retCode
        l1 l2 dest args source sourcePost bodyPost result returnLocation returned saved calleeTarget lens
        xs args1 prog ss envs guards savedRelation conventions maximum ih nonzero execution notError
        bodyRun bodyConclusion target moved bs savedBitmaps finalBitmaps n savedIndex finalIndex
        destinationCode savedCode returnCode compiled callee destination bodyExtra flat destinationCompile
        savedCompile returnCompile compilation bitmapLength bitmapBound bitmapPrefix labels savedPrelude
        argumentsRun calleeRun found S ihB bndCode bndSize bodyBound bodyRv
    · have targetEq : targetResult = some (.exception exceptionLocation) := by
        simpa only [Option.map_some, compileResult] using matching.symm
      subst targetResult
      obtain ⟨callRun, conclusion⟩ := exceptionCallFromCallee ac k f frame calleeSize calleeFrame values
        names retCode l1 l2 dest args source sourcePost bodyPost result exceptionLocation value target moved
        calleeTarget lens xs args1 prog ss envs bodyExtra destination callee continuation guards related
        nonzero execution bodyRun found movedNonzero calleeRun bodyConclusion
      refine ⟨bodyExtra, calleeTarget, some (.exception exceptionLocation),
        completeCallFromPrelude ac k f frame values names retCode l1 l2 dest args bs savedBitmaps
          finalBitmaps n savedIndex finalIndex destinationCode savedCode returnCode compiled destination
          target moved calleeTarget bodyExtra (some (.exception exceptionLocation)) destinationCompile
          savedCompile returnCompile compilation preludeRun callRun, conclusion, witnessBound, ?_⟩
      intro Sc Sl Sr hSr
      rw [completeCallFromPreludeRv Sc Sl Sr ac k f frame values names retCode l1 l2 dest args bs savedBitmaps
        finalBitmaps n savedIndex finalIndex destinationCode savedCode returnCode compiled destination
        target moved bodyExtra destinationCompile savedCompile returnCompile compilation preludeRun]
      have hnzM : moved.clock + bodyExtra ≠ 0 := by omega
      have hdecM : StackSemStateOps.decClock
          (StackSemStateOps.setVar 0 (.loc l1 l2) {moved with clock := moved.clock + bodyExtra}) =
          {StackSemStateOps.setVar 0 (.loc l1 l2) (StackSemStateOps.decClock moved) with
            clock := (StackSemStateOps.decClock moved).clock + bodyExtra} := by
        simp only [StackSemStateOps.setVar, StackSemStateOps.decClock]; congr 1; omega
      conv_lhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]
      simp only [found, hnzM, ↓reduceDIte, hdecM]
      dsimp only [callee] at *
      simp only [calleeRun]
      have hcw := callDestWeight_le_Sc hSr destination
      have hb1 := bodyRv Sc Sl Sr hSr
      have hwb := hwordBase Sc Sl Sr
      exact Nat.le_trans (Nat.add_le_add hcw hb1) hwb
    · apply finishTerminal; left
      simpa only [timeout, Option.map_some, compileResult] using matching.symm
    · apply finishTerminal; right; left
      exact ⟨.word 1, by simpa only [resource, Option.map_some, compileResult] using matching.symm⟩
    · apply finishTerminal; right; right
      exact ⟨event, by simpa only [ffi, Option.map_some, compileResult] using matching.symm⟩
  · have mismatch := bodyConclusion
    unfold compCorrectResult at mismatch
    rw [if_pos matching] at mismatch
    exact finishTerminal (Or.inr (Or.inl ⟨.word 2, mismatch.1⟩))

theorem compCorrectCallReturningNoneB {width : Nat} [NeZero width] {C F : Type}
    (ac : AsmConfigExact width) (S : Nat) (values : List Nat) (names : WordLangCutsetsHOL)
    (retCode : WordLangProgHOL (BitVec width)) (l1 l2 : Nat)
    (dest : Option Nat) (args : List Nat)
    (source : WordSemStateFiniteExact width (Nat × C) F)
    (ihB : InductionHypothesesB ac S values names retCode l1 l2 dest args source) :
    SimB ac S (.call (some (values, names, retCode, l1, l2)) dest args none) source := by
  intro k f frame sourcePost target result bs finalBitmaps n finalIndex compiled lens premises
    bndSize bndCode
  have hbound0 := boundZero S premises.1
  have ih := ihAll ac values names retCode l1 l2 dest args source
  obtain ⟨execution, notError, related, conventions, flat, compilation, bitmapLength,
    bitmapBound, bitmapPrefix, labels, maximum⟩ := premises
  obtain ⟨xs, args1, prog, ss, envs, guards⟩ := sourceGuardsOfNotError values names retCode l1 l2
    dest args source sourcePost result execution notError
  rcases destinationCompile : callDestNative (width := width) dest args (k, f, frame) with ⟨destinationCode, destination⟩
  rcases savedCompile : wLiveNative names (bs, n) (k, f, frame) with
    ⟨savedCode, savedBitmaps, savedIndex⟩
  rcases returnCompile : compNative ac false retCode (savedBitmaps, savedIndex) (k, f, frame) with
    ⟨returnCode, returnBitmaps, returnIndex⟩
  have shape := compilation
  simp only [compNative, destinationCompile, savedCompile, returnCompile,
    Bool.false_eq_true, if_false, Prod.mk.injEq] at shape
  obtain ⟨bitmapsEq, indexEq⟩ := shape.2
  subst finalBitmaps
  subst finalIndex
  by_cases argumentsSpace : Compiler.Backend.WordToStack.stackArgCount destination (args.length + 1) k ≤
      target.stackSpace
  · by_cases zero : source.clock = 0
    · obtain ⟨targetPost, run, conclusion⟩ := compiledCallTimeout ac k f frame values names retCode
        l1 l2 dest args source sourcePost result target lens xs args1 prog ss envs bs savedBitmaps
        returnBitmaps n savedIndex returnIndex destinationCode savedCode returnCode destination guards
        related conventions maximum destinationCompile savedCompile returnCompile bitmapLength
        bitmapBound compiled compilation execution argumentsSpace zero bitmapPrefix
      refine ⟨0, targetPost, some .timeOut, by simpa only [Nat.add_zero] using run, conclusion, hbound0,
        fun Sc Sl Sr _ => by
          rw [stackRvBudget_clock_zero Sc Sl Sr compiled _ (by simp only [Nat.add_zero]; exact related.1.symm.trans zero)]
          exact Nat.zero_le _⟩
    · by_cases calleeSpace : (if max (maxVarHOL prog / 2 + 1 - k) (args1.length - k) = 0 then 0
          else max (maxVarHOL prog / 2 + 1 - k) (args1.length - k) + 1) ≤ target.stackSpace
      · rcases bodyRun : WordSemStateFiniteExact.evaluate prog
          (WordSemStateFiniteExact.callEnv args1 ss
            (WordSemStateFiniteExact.pushEnv envs none (WordSemStateFiniteExact.decClock source))) with
          ⟨bodyResult, bodyPost⟩
        exact simulateSuccessfulCallB ac k f frame values names retCode l1 l2 dest args source target
          lens xs args1 prog ss envs bs savedBitmaps returnBitmaps n savedIndex returnIndex
          destinationCode savedCode returnCode compiled destination guards related conventions maximum
          destinationCompile savedCompile returnCompile compilation flat labels bitmapLength bitmapBound
          bitmapPrefix sourcePost bodyPost result bodyResult ih zero execution notError bodyRun calleeSpace
          S ihB bndCode bndSize
      · obtain ⟨calleeSize, _, sizeEq, failure⟩ := compiledCalleeFrameFailure ac k f frame values names
          retCode l1 l2 dest args source sourcePost result target lens xs args1 prog ss envs bs savedBitmaps
          returnBitmaps n savedIndex returnIndex destinationCode savedCode returnCode destination guards
          related conventions maximum destinationCompile savedCompile returnCompile bitmapLength bitmapBound
          compiled compilation execution argumentsSpace zero bitmapPrefix
        obtain ⟨targetPost, run, conclusion⟩ := failure (by rw [sizeEq]; omega)
        refine ⟨0, targetPost, some (.halt (.word (BitVec.ofNat width 2))), by simpa only [Nat.add_zero] using run, conclusion, hbound0, ?_⟩
        intro Sc Sl Sr hSr
        have savedPrefix := (compImpIsPrefix ac false retCode (savedBitmaps, savedIndex)
          (k, f, frame) returnCode (returnBitmaps, returnIndex) returnCompile).trans bitmapPrefix
        obtain ⟨destinationTarget, saved, moved, calleeCode, calleeSize', _, _, _, _,
          destinationRun, savedRun, moveRun, savedRelation, _, calleeCompile, _, _, _, _,
          found, savedSpace, _, _, movedState⟩ :=
          prepareCalleeDestination ac k f frame values names retCode l1 l2 dest args source target lens
            xs args1 prog ss envs bs savedBitmaps n savedIndex destinationCode savedCode destination
            guards related conventions maximum destinationCompile savedCompile bitmapLength bitmapBound
            savedPrefix argumentsSpace
        have preludeRun : StackSemEvaluate.evaluate
            (.seq destinationCode (.seq savedCode
              (stackArgsNative destination (args.length + 1) (k, f, frame))), target) = (none, moved) := by
          rw [StackSemEvaluate.evaluate_seq, StackSemEvaluateClock.fixClockEvaluate, destinationRun]
          simp only
          rw [StackSemEvaluate.evaluate_seq, StackSemEvaluateClock.fixClockEvaluate, savedRun]
          exact moveRun
        rw [completeCallFromPreludeRv Sc Sl Sr ac k f frame values names retCode l1 l2 dest args bs savedBitmaps
          returnBitmaps n savedIndex returnIndex destinationCode savedCode returnCode compiled destination
          target moved 0 destinationCompile savedCompile returnCompile compilation preludeRun]
        have canonicalSize := calleeCompile
        simp only [compileProgNative, Prod.mk.injEq] at canonicalSize
        have countEq := stackArgumentCount values names retCode l1 l2 dest args source xs args1
          prog ss envs k f frame destinationCode destination guards destinationCompile
        have savedClock : saved.clock = source.clock := savedRelation.1.symm
        have useStack : saved.useStack = true := savedRelation.2.2.2.2.1
        have movedClock : moved.clock = source.clock := by rw [movedState]; exact savedClock
        have hnzM : moved.clock ≠ 0 := by omega
        let entry := StackSemStateOps.decClock (StackSemStateOps.setVar 0 (.loc l1 l2) moved)
        have huseE : entry.useStack = true := by
          simp only [entry, StackSemStateOps.decClock, StackSemStateOps.setVar]
          rw [movedState]; exact useStack
        have hspE : entry.stackSpace = saved.stackSpace - Compiler.Backend.WordToStack.stackArgCount destination (args.length + 1) k := by
          simp only [entry, StackSemStateOps.decClock, StackSemStateOps.setVar]
          rw [movedState]
        have calleeFail := compiledCalleeAllocationFailure ac prog args1.length k
          _ _ calleeCode calleeSize' entry calleeCompile huseE
          (by
            have hcs : calleeSize' = (if max (maxVarHOL prog / 2 + 1 - k) (args1.length - k) = 0 then 0
                else max (maxVarHOL prog / 2 + 1 - k) (args1.length - k) + 1) := canonicalSize.2.1.symm
            rw [hspE, savedSpace, countEq]; omega)
        simp only [Nat.add_zero]
        conv_lhs => rw [InitECandidate.Solver.RvBound.stackRvBudget]
        simp only [found, hnzM, ↓reduceDIte]
        have hfailB : InitECandidate.Solver.RvBound.stackRvBudget Sc Sl Sr calleeCode entry = 0 :=
          InitECandidate.Solver.RvBound.stackRvBudget_eq_zero_of_clock_eq Sc Sl Sr calleeCode entry _ _
            calleeFail (by simp) (by simp) (by simp [StackSemStateOps.emptyEnv])
        dsimp only [entry] at calleeFail hfailB
        simp only [calleeFail, hfailB, Nat.add_zero]
        exact le_trans (callDestWeight_le_Sc hSr destination)
          (wordRvBudget_returningCall_ge_Sc Sc Sl Sr values names retCode l1 l2 dest args none
            source xs args1 prog ss envs guards zero)
  · obtain ⟨targetPost, run, conclusion⟩ := compiledStackArgumentsFailure ac k f frame values names
      retCode l1 l2 dest args source sourcePost result target lens xs args1 prog ss envs bs savedBitmaps
      returnBitmaps n savedIndex returnIndex destinationCode savedCode returnCode destination guards related
      conventions maximum destinationCompile savedCompile returnCompile bitmapLength bitmapBound compiled
      compilation execution (by omega) bitmapPrefix
    refine ⟨0, targetPost, some (.halt (.word (BitVec.ofNat width 2))), by simpa only [Nat.add_zero] using run, conclusion, hbound0, ?_⟩
    intro Sc Sl Sr _
    obtain ⟨saved, preludeRun, _, savedRelation, _, savedSpace⟩ :=
      evaluatePrelude ac k f frame values names retCode l1 l2 dest args source target lens
        xs args1 prog ss envs bs savedBitmaps returnBitmaps n savedIndex returnIndex
        destinationCode savedCode returnCode destination guards related conventions maximum
        destinationCompile savedCompile returnCompile bitmapLength bitmapBound bitmapPrefix
    have useStack : saved.useStack = true := savedRelation.2.2.2.2.1
    have argumentRun := evaluateStackArgumentsInsufficient k f frame destination (args.length + 1)
      saved useStack (by rw [savedSpace]; omega)
    have savedRun := preludeRun 0
    simp only [Nat.add_zero] at savedRun
    have savedClock : saved.clock = target.clock := savedRelation.1.symm.trans related.1
    simp only [compNative, destinationCompile, savedCompile, returnCompile,
      Bool.false_eq_true, if_false, Prod.mk.injEq] at compilation
    obtain ⟨rfl, _⟩ := compilation
    simp only [Nat.add_zero]
    rw [← stackRvBudget_seq_assoc Sc Sl Sr destinationCode savedCode]
    rw [stackRvBudget_seq_clock_eq_none Sc Sl Sr savedRun savedClock]
    rw [stackRvBudget_seq_clock_eq_some Sc Sl Sr argumentRun (by simp) (by simp) (by simp [StackSemStateOps.emptyEnv])]
    exact Nat.zero_le _

end Flapjack.WordToStackProofs.CompCorrect.CallReturning
