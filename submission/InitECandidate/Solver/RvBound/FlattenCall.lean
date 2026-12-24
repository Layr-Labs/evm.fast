import InitECandidate.Solver.RvBound.FlattenLeaves

/-!
# RISC-V-weighted `flatten_correct`: `JumpLower`, `RawCall`, `Call`

Weighted counterparts of `Compiler/Flatten/Call.lean`.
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

theorem findCode_rvBounded {Sc Sl Sr : Nat} {s : StackSemStateFiniteExact 64 C F}
    {dest : Nat ⊕ Nat} {regs : HolFiniteMapExact Nat (WordLocW 64)} {prog : HolProg 64}
    (hcb : CodeRvBounded Sc Sl Sr s)
    (h : StackSemControl.findCode dest regs s.code = some prog) :
    rvSize prog ≤ callDestWeight Sc Sr dest ∧ maxLoopRv prog ≤ Sl := by
  cases dest with
  | inl d =>
    have hlook : sptLookup d s.code = some prog := by simpa [StackSemControl.findCode] using h
    have ⟨h1, h2, h3⟩ := hcb.1 d prog hlook
    refine ⟨?_, h2⟩
    simp only [callDestWeight]
    split_ifs with heq
    · exact h3 heq
    · exact h1
  | inr r =>
    simp only [StackSemControl.findCode] at h
    split at h
    · obtain ⟨h1, h2, -⟩ := hcb.1 _ prog h
      exact ⟨h1, h2⟩
    · simp at h

theorem compileJumpEnterW {s : StackSemStateFiniteExact 64 C F}
    {t1 : LabSem.State 64 C F} {dest : Nat ⊕ Nat}
    {regs : HolFiniteMapExact Nat (WordLocW 64)} {prog : HolProg 64}
    (hregs : ∀ r v, regs.lookup r = some v → t1.regs r = v)
    (rel : stateRel s t1)
    (fetch : asmFetchAux t1.pc t1.code = some (compileJumpHOL dest))
    (hfind : StackSemControl.findCode dest regs s.code = some prog) :
    ∃ d pc', sptLookup d s.code = some prog ∧ locToPc d 0 t1.code = some pc' ∧
      StackProps.callArgs prog t1.ptrReg t1.lenReg t1.ptr2Reg t1.len2Reg t1.linkReg ∧
      codeInstalled pc' (appListAppend (flattenHOL true prog d
        (StackAlloc.nextLabHOL prog 2) [] []).1) t1.code ∧
      (∀ c, evaluate { t1 with clock := c + 1 } = evaluate { t1 with pc := pc', clock := c }) ∧
      (∀ c, labRvCost { t1 with clock := c + 1 } ≤
        2 + labRvCost { t1 with pc := pc', clock := c }) := by
  cases dest with
  | inl d =>
    have hlook : sptLookup d s.code = some prog := by
      simpa [StackSemControl.findCode] using hfind
    obtain ⟨ca, pc', inst, entry⟩ := relCode rel hlook
    exact ⟨d, pc', hlook, entry, ca, inst,
      fun c => jumpStep c fetch entry,
      fun c => le_of_eq (labRvCost_jumpStep c fetch entry)⟩
  | inr r =>
    simp only [StackSemControl.findCode] at hfind
    split at hfind
    · rename_i d hr
      obtain ⟨ca, pc', inst, entry⟩ := relCode rel hfind
      exact ⟨d, pc', hfind, entry, ca, inst,
        fun c => jumpRegStep c fetch (hregs r _ hr) entry,
        fun c => by
          rw [labRvCost_jumpRegStep c fetch (hregs r _ hr) entry]; omega⟩
    · simp at hfind

theorem callEnterW {s1 : StackSemStateFiniteExact 64 C F}
    {t1 : LabSem.State 64 C F} {link l1 l2 : Nat}
    {dest : Nat ⊕ Nat} {prog : HolProg 64} (rel : stateRel s1 t1) (h0 : s1.clock ≠ 0)
    (fetchA : asmFetchAux t1.pc t1.code =
      some (.labAsm (.locValue link (.lab l1 l2)) 0 [] 0))
    (fetchB : asmFetchAux (t1.pc + 1) t1.code = some (compileJumpHOL dest))
    (locL : locToPc l1 l2 t1.code = some (t1.pc + 2))
    (hfind : StackSemControl.findCode dest (s1.regs.eraseEq link) s1.code = some prog) :
    ∃ (d pc' : Nat) (tE : LabSem.State 64 C F),
      (∀ ck1, evaluate { t1 with clock := t1.clock + 1 + ck1 } =
        evaluate { tE with clock := tE.clock + ck1 }) ∧
      (∀ ck1, labRvCost { t1 with clock := t1.clock + 1 + ck1 } ≤
        4 + labRvCost { tE with clock := tE.clock + ck1 }) ∧
      tE.lenReg = t1.lenReg ∧ tE.ptrReg = t1.ptrReg ∧ tE.len2Reg = t1.len2Reg ∧
      tE.ptr2Reg = t1.ptr2Reg ∧ tE.linkReg = t1.linkReg ∧ tE.code = t1.code ∧ tE.pc = pc' ∧
      stateRel (StackSemStateOps.decClock (StackSemStateOps.setVar link (.loc l1 l2) s1)) tE ∧
      locToPc d 0 t1.code = some pc' ∧
      StackProps.callArgs prog t1.ptrReg t1.lenReg t1.ptr2Reg t1.len2Reg t1.linkReg ∧
      codeInstalled pc' (appListAppend (flattenHOL true prog d
        (StackAlloc.nextLabHOL prog 2) [] []).1) t1.code := by
  have clk := relClock rel
  let tB : LabSem.State 64 C F :=
    { t1 with
      regs := fun key => if key = link then .loc l1 l2 else t1.regs key
      pc := t1.pc + 1 }
  have relB : stateRel (StackSemStateOps.setVar link (.loc l1 l2) s1) tB :=
    StateRel.setVarUpdReg rel
  have hregs : ∀ r v, (s1.regs.eraseEq link).lookup r = some v → tB.regs r = v := by
    intro r v h
    simp only [HolFiniteMapExact.eraseEq, FDOMSUB_HOL] at h
    split_ifs at h with e
    simp only [tB, e, if_false]
    exact InstCorrect.regOfLookup rel h
  obtain ⟨d, pc', -, entry, caP, instP, stepB, costB⟩ :=
    compileJumpEnterW (t1 := tB) (s := StackSemStateOps.setVar link (.loc l1 l2) s1) hregs relB
      fetchB hfind
  refine ⟨d, pc', { tB with pc := pc', clock := t1.clock - 1 }, fun ck1 => ?_, fun ck1 => ?_,
    rfl, rfl, rfl, rfl, rfl, rfl, rfl, StateRel.stateRelDecClock relB, entry, caP, instP⟩
  · rw [show t1.clock + 1 + ck1 = (t1.clock - 1 + ck1 + 1) + 1 by omega,
      locValueStep _ fetchA locL]
    exact stepB (t1.clock - 1 + ck1)
  · rw [show t1.clock + 1 + ck1 = (t1.clock - 1 + ck1 + 1) + 1 by omega,
      labRvCost_locValueStep _ fetchA locL]
    have hB := costB (t1.clock - 1 + ck1)
    have hEq : { incPc (updReg link (.loc l1 l2) t1) with clock := t1.clock - 1 + ck1 + 1 } =
        { tB with clock := t1.clock - 1 + ck1 + 1 } := rfl
    rw [hEq]; dsimp only
    omega

theorem flattenCorrectJumpLowerW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F)
    (r1 r2 dest : Nat) (ih : FlattenIHW Sc Sl Sr (.jumpLower r1 r2 dest) s1) :
    FlattenPropW Sc Sl Sr (.jumpLower r1 r2 dest) s1 := by
  rintro t r s2 n l cs bs t1 ⟨ev, nerr, rel, -, inst, -⟩ hcb -
  rw [StackSemEvaluate.evaluate_jumpLower] at ev
  have fetch : asmFetchAux t1.pc t1.code =
      some (.labAsm (.jumpCmp .lower r1 (.reg r2) (.lab dest 0)) 0 [] 0) :=
    fetchSingle rfl (by simpa [flattenHOL, appListAppendList] using inst)
  have err : ∀ {x : StackSemStateFiniteExact 64 C F},
      (some StackSemResult.error, x) = (r, s2) → False := fun e => by
    simp only [Prod.mk.injEq] at e; exact nerr e.1.symm
  rcases hx : StackSemStateOps.getVar r1 s1 with _ | ⟨x | ⟨_, _⟩⟩ <;>
    rcases hy : StackSemStateOps.getVar r2 s1 with _ | ⟨y | ⟨_, _⟩⟩ <;>
    simp only [hx, hy] at ev <;> try exact (err ev).elim
  have hcmp : wordSemWordCmp .lower (t1.regs r1) (regImm (.reg r2) t1) =
      some (wordCmpHOL .lower x y) := by
    simp [regImm, InstCorrect.regOfLookup rel hx, InstCorrect.regOfLookup rel hy,
      wordSemWordCmp]
  have clk := relClock rel
  by_cases hlow : wordCmpHOL .lower x y = true
  · rw [if_pos hlow] at ev
    rw [hlow] at hcmp
    split at ev
    · exact (err ev).elim
    rename_i prog hfind
    have hlook : sptLookup dest s1.code = some prog := by
      simpa [StackSemControl.findCode] using hfind
    obtain ⟨caP, pc', instP, entry⟩ := relCode rel hlook
    by_cases h0 : s1.clock = 0
    · rw [if_pos h0] at ev
      simp only [Prod.mk.injEq] at ev
      obtain ⟨rfl, rfl⟩ := ev
      refine ⟨0, t1, fun _ => by simp, fun _ => by simp, rfl, rfl, rfl, rfl, rfl,
        List.prefix_refl _, ?_, ?_⟩
      · simp [StackSemStateOps.emptyEnv, relFfi rel]
      · omega
    · rw [if_neg h0] at ev
      rcases e2 : StackSemEvaluate.evaluate (prog, StackSemStateOps.decClock s1) with ⟨res, s'⟩
      rw [e2] at ev
      simp only at ev
      by_cases hbad : StackSemControl.badFunReturn res = true
      · rw [if_pos hbad] at ev; exact (err ev).elim
      rw [if_neg hbad] at ev
      simp only [Prod.mk.injEq] at ev
      obtain ⟨rfl, rfl⟩ := ev
      obtain ⟨x', rfl⟩ := notBadFunReturnImpSome _ hbad
      have rel' : stateRel (StackSemStateOps.decClock s1)
          { t1 with pc := pc', clock := t1.clock - 1 } := StateRel.stateRelDecClock rel
      have lt : MeasureLt prog (StackSemStateOps.decClock s1) (.jumpLower r1 r2 dest) s1 :=
        .inl (by simp [StackSemStateOps.decClock]; omega)
      have ⟨hrv, hml⟩ := findCode_rvBounded hcb hfind
      have ph := ih prog _ lt true (some x') s' dest (StackAlloc.nextLabHOL prog 2) [] []
        { t1 with pc := pc', clock := t1.clock - 1 }
        ⟨e2, nerr, rel', caP, instP, by simp [entry]⟩ (codeRvBounded_decClock hcb) hml
      have step := fun c => (jumpCmpStep (b := true) c fetch hcmp)
      simp only [if_true, entry] at step
      have cstep : ∀ c, labRvCost { t1 with clock := c + 1 } ≤
          2 + labRvCost { t1 with pc := pc', clock := c } :=
        fun c => le_of_eq (labRvCost_jumpCmpStep_true c fetch hcmp entry)
      refine (flattenConclComposeSomeW (runEnter (by omega) step) (costEnter (by omega) cstep)
        rfl rfl rfl rfl rfl (List.prefix_refl _)
        (flattenConclResultW (p' := prog) (t' := true) (l' := 0) (h := ph) rfl
          (resultViewIndep hbad _ _ _ _ _ _))).mono ?_
      rw [stackRvBudget]
      simp only [hx, hy, hlow, ↓reduceIte, hfind, h0, ↓reduceDIte, rvSize]
      omega
  · have hlow' : wordCmpHOL .lower x y = false := by simpa using hlow
    rw [if_neg hlow] at ev
    rw [hlow'] at hcmp
    simp only [Prod.mk.injEq] at ev
    obtain ⟨rfl, rfl⟩ := ev
    have step := fun c => (jumpCmpStep (b := false) c fetch hcmp)
    simp only [Bool.false_eq_true, if_false] at step
    have cstep : ∀ c, labRvCost { t1 with clock := c + 1 } ≤
        2 + labRvCost { t1 with pc := t1.pc + 1, clock := c } :=
      fun c => le_of_eq (labRvCost_jumpCmpStep_false c fetch hcmp)
    refine ⟨1, { t1 with pc := t1.pc + 1 }, runToPc step, fun ck1 => ?_, rfl,
      rfl, rfl, rfl, rfl, List.prefix_refl _, ?_, rel⟩
    · have h0 := costToPc cstep ck1
      simp only [rvSize] at *; omega
    · simp [flattenHOL, appListAppendList, isLabelHOL]

theorem flattenCorrectRawCallW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F)
    (dest : Nat) (ih : FlattenIHW Sc Sl Sr (.rawCall dest) s1) :
    FlattenPropW Sc Sl Sr (.rawCall dest) s1 := by
  rintro t r s2 n l cs bs t1 ⟨ev, nerr, rel, -, inst, -⟩ hcb -
  rw [StackSemEvaluate.evaluate_rawCall] at ev
  have fetch : asmFetchAux t1.pc t1.code = some (.labAsm (.jump (.lab dest 1)) 0 [] 0) :=
    fetchSingle rfl (by simpa [flattenHOL, appListAppendList] using inst)
  have err : ∀ {x : StackSemStateFiniteExact 64 C F},
      (some StackSemResult.error, x) = (r, s2) → False := fun e => by
    simp only [Prod.mk.injEq] at e; exact nerr e.1.symm
  have clk := relClock rel
  rcases hlook : sptLookup dest s1.code with _ | prog
  · rw [hlook] at ev; exact (err ev).elim
  rw [hlook] at ev
  simp only at ev
  rcases prog with _ | _ | _ | _ | _ | _ | ⟨p1, body⟩ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _ |
    _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _
  all_goals try (simp only [StackSemControl.destSeq] at ev; exact (err ev).elim)
  simp only [StackSemControl.destSeq] at ev
  have ⟨hrvP, hmlP, hrSrP⟩ := hcb.1 dest _ hlook
  have hrv : rvSize body ≤ callDestWeight Sc Sr (.inl dest) := by
    simp only [rvSize] at hrvP hrSrP
    simp only [callDestWeight]
    split_ifs with heq
    · have := hrSrP heq; omega
    · omega
  have hml : maxLoopRv body ≤ Sl := by simp only [maxLoopRv] at hmlP; omega
  obtain ⟨caP, pc', instP, entry⟩ := relCode rel hlook
  simp only [StackProps.callArgs] at caP
  rcases h1 : flattenHOL false p1 dest (StackAlloc.nextLabHOL (.seq p1 body) 2) [] [] with
    ⟨xs, nr1, l1⟩
  rcases h2 : flattenHOL false body dest l1 [] [] with ⟨ys, nr2, l2⟩
  have hflat : appListAppend (flattenHOL true (.seq p1 body) dest
      (StackAlloc.nextLabHOL (.seq p1 body) 2) [] []).1 =
      appListAppend xs ++ (.label dest 1 0 :: appListAppend ys) := by
    rw [flattenHOL]; simp [h1, h2, appListAppendAppend, appListAppendList]
  rw [hflat] at instP
  obtain ⟨-, instRest⟩ := codeInstalledAppendImp _ _ _ _ instP
  obtain ⟨loc1, instYs⟩ := labelAt instRest
  set lenXs := ((appListAppend xs).filter (fun x => !isLabelHOL x)).length with hLenXs
  by_cases h0 : s1.clock = 0
  · rw [if_pos h0] at ev
    simp only [Prod.mk.injEq] at ev
    obtain ⟨rfl, rfl⟩ := ev
    refine ⟨0, t1, fun _ => by simp, fun _ => by simp, rfl, rfl, rfl, rfl, rfl, List.prefix_refl _,
      ?_, ?_⟩
    · simp [StackSemStateOps.emptyEnv, relFfi rel]
    · omega
  rw [if_neg h0] at ev
  rcases e2 : StackSemEvaluate.evaluate (body, StackSemStateOps.decClock s1) with ⟨res, s'⟩
  rw [e2] at ev
  simp only at ev
  by_cases hbad : StackSemControl.badFunReturn res = true
  · rw [if_pos hbad] at ev; exact (err ev).elim
  rw [if_neg hbad] at ev
  simp only [Prod.mk.injEq] at ev
  obtain ⟨rfl, rfl⟩ := ev
  obtain ⟨x', rfl⟩ := notBadFunReturnImpSome _ hbad
  have rel' : stateRel (StackSemStateOps.decClock s1)
      { t1 with pc := pc' + lenXs, clock := t1.clock - 1 } := StateRel.stateRelDecClock rel
  have lt : MeasureLt body (StackSemStateOps.decClock s1) (.rawCall dest) s1 :=
    .inl (by simp [StackSemStateOps.decClock]; omega)
  have ph := ih body _ lt false (some x') s' dest l1 [] []
    { t1 with pc := pc' + lenXs, clock := t1.clock - 1 }
    ⟨e2, nerr, rel', caP.2, by rw [h2]; exact instYs, by simp [entry]⟩
    (codeRvBounded_decClock hcb) hml
  have step := fun c => jumpStep c fetch loc1
  have cstep : ∀ c, labRvCost { t1 with clock := c + 1 } ≤
      2 + labRvCost { t1 with pc := pc' + lenXs, clock := c } :=
    fun c => le_of_eq (labRvCost_jumpStep c fetch loc1)
  refine (flattenConclComposeSomeW (runEnter (by omega) step) (costEnter (by omega) cstep)
    rfl rfl rfl rfl rfl (List.prefix_refl _)
    (flattenConclResultW (p' := body) (t' := false) (l' := 0) (h := ph) rfl
      (resultViewIndep hbad _ _ _ _ _ _))).mono ?_
  rw [stackRvBudget]
  simp only [hlook, StackSemControl.destSeq, h0, ↓reduceDIte, rvSize]
  omega

theorem flattenCorrectCallTailW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F)
    (dest : Nat ⊕ Nat) (handler : Option (HolProg 64 × Nat × Nat))
    (ih : FlattenIHW Sc Sl Sr (.call none dest handler) s1) :
    FlattenPropW Sc Sl Sr (.call none dest handler) s1 := by
  rintro t r s2 n l cs bs t1 ⟨ev, nerr, rel, -, inst, -⟩ hcb -
  rw [StackSemEvaluate.evaluate_call] at ev
  simp only at ev
  have fetch : asmFetchAux t1.pc t1.code = some (compileJumpHOL dest) :=
    fetchSingle (Prelude.notIsLabelCompileJump dest)
      (by simpa [flattenHOL, appListAppendList] using inst)
  have err : ∀ {x : StackSemStateFiniteExact 64 C F},
      (some StackSemResult.error, x) = (r, s2) → False := fun e => by
    simp only [Prod.mk.injEq] at e; exact nerr e.1.symm
  have clk := relClock rel
  rcases hfind : StackSemControl.findCode dest s1.regs s1.code with _ | prog
  · rw [hfind] at ev; exact (err ev).elim
  rw [hfind] at ev
  simp only at ev
  rcases handler with _ | hd
  swap; · exact (err ev).elim
  simp only at ev
  have ⟨hrv, hml⟩ := findCode_rvBounded hcb hfind
  obtain ⟨d, pc', -, entry, caP, instP, step, cstep⟩ :=
    compileJumpEnterW (fun r v h => InstCorrect.regOfLookup rel h) rel fetch hfind
  by_cases h0 : s1.clock = 0
  · rw [if_pos h0] at ev
    simp only [Prod.mk.injEq] at ev
    obtain ⟨rfl, rfl⟩ := ev
    refine ⟨0, t1, fun _ => by simp, fun _ => by simp, rfl, rfl, rfl, rfl, rfl, List.prefix_refl _,
      ?_, ?_⟩
    · simp [StackSemStateOps.emptyEnv, relFfi rel]
    · omega
  rw [if_neg h0, StackSemEvaluateClock.fixClockEvaluate] at ev
  rcases e2 : StackSemEvaluate.evaluate (prog, StackSemStateOps.decClock s1) with ⟨res, s'⟩
  rw [e2] at ev
  simp only at ev
  by_cases hbad : StackSemControl.badFunReturn res = true
  · rw [if_pos hbad] at ev; exact (err ev).elim
  rw [if_neg hbad] at ev
  simp only [Prod.mk.injEq] at ev
  obtain ⟨rfl, rfl⟩ := ev
  obtain ⟨x', rfl⟩ := notBadFunReturnImpSome _ hbad
  have rel' : stateRel (StackSemStateOps.decClock s1)
      { t1 with pc := pc', clock := t1.clock - 1 } := StateRel.stateRelDecClock rel
  have lt : MeasureLt prog (StackSemStateOps.decClock s1) (.call none dest none) s1 :=
    .inl (by simp [StackSemStateOps.decClock]; omega)
  have ph := ih prog _ lt true (some x') s' d (StackAlloc.nextLabHOL prog 2) [] []
    { t1 with pc := pc', clock := t1.clock - 1 }
    ⟨e2, nerr, rel', caP, instP, by simp [entry]⟩ (codeRvBounded_decClock hcb) hml
  refine (flattenConclComposeSomeW (runEnter (by omega) step) (costEnter (by omega) cstep)
    rfl rfl rfl rfl rfl (List.prefix_refl _)
    (flattenConclResultW (p' := prog) (t' := true) (l' := 0) (h := ph) rfl
      (resultViewIndep hbad _ _ _ _ _ _))).mono ?_
  rw [stackRvBudget]
  simp only [hfind, h0, ↓reduceDIte, rvSize]
  omega

theorem callPropagateW {W : Nat} {p p' : HolProg 64} {t : Bool} {x : StackSemResult 64}
    {s2 : StackSemStateFiniteExact 64 C F} {d n l l' : Nat} {cs bs : List Nat}
    {t1 tE : LabSem.State 64 C F}
    (run1 : ∀ ck1, evaluate { t1 with clock := t1.clock + 1 + ck1 } =
      evaluate { tE with clock := tE.clock + ck1 })
    (cost1 : ∀ ck1, labRvCost { t1 with clock := t1.clock + 1 + ck1 } ≤
      4 + labRvCost { tE with clock := tE.clock + ck1 })
    (f1 : tE.lenReg = t1.lenReg) (f2 : tE.ptrReg = t1.ptrReg) (f3 : tE.len2Reg = t1.len2Reg)
    (f4 : tE.ptr2Reg = t1.ptr2Reg) (f5 : tE.linkReg = t1.linkReg) (fcode : tE.code = t1.code)
    (hind : ∀ cs bs cs' bs' : List Nat, ∀ m m', resultView x m cs bs = resultView x m' cs' bs')
    (ph : FlattenConclW W p true (some x) s2 d l' [] [] tE) :
    FlattenConclW (4 + W) p' t (some x) s2 n l cs bs t1 :=
  flattenConclComposeSomeW run1 cost1 f1 f2 f3 f4 f5 (by rw [fcode])
    (flattenConclResultW (p' := p) (t' := true) (l' := 0) (h := ph) rfl (hind _ _ _ _ _ _))

theorem flattenCorrectCallRetW (Sc Sl Sr : Nat) (s1 : StackSemStateFiniteExact 64 C F)
    (rp : HolProg 64) (link l1 l2 : Nat) (dest : Nat ⊕ Nat)
    (handler : Option (HolProg 64 × Nat × Nat))
    (ih : FlattenIHW Sc Sl Sr (.call (some (rp, link, l1, l2)) dest handler) s1) :
    FlattenPropW Sc Sl Sr (.call (some (rp, link, l1, l2)) dest handler) s1 := by
  rintro t r s2 n l cs bs t1 ⟨ev, nerr, rel, ca, inst, labs⟩ hcb hml
  have hmlR : maxLoopRv rp ≤ Sl := by
    rcases handler with _ | ⟨hp, hs, hl⟩ <;> simp only [maxLoopRv] at hml <;> omega
  rw [StackSemEvaluate.evaluate_call] at ev
  simp only at ev
  have err : ∀ {x : StackSemStateFiniteExact 64 C F},
      (some StackSemResult.error, x) = (r, s2) → False := fun e => by
    simp only [Prod.mk.injEq] at e; exact nerr e.1.symm
  have clk := relClock rel
  unfold StackProps.callArgs at ca
  simp only at ca
  have caR := ca.1
  have caH := ca.2.2
  rcases h1 : flattenHOL false rp n l cs bs with ⟨xs, nr1, m1⟩
  obtain ⟨rest, hflat, hrest⟩ := callRetPrelude (t := t) (link := link) (l1 := l1) (l2 := l2)
    (dest := dest) (handler := handler) h1
  have inst0 := inst
  rw [hflat] at inst
  obtain ⟨fetchA, inst2⟩ := lineAt rfl inst
  obtain ⟨fetchB, inst3⟩ := lineAt (Prelude.notIsLabelCompileJump dest) inst2
  obtain ⟨locL, inst4⟩ := labelAt inst3
  obtain ⟨instXs, instRest⟩ := codeInstalledAppendImp _ _ _ _ inst4
  rcases hfind : StackSemControl.findCode dest (s1.regs.eraseEq link) s1.code with _ | prog
  · rw [hfind] at ev; exact (err ev).elim
  rw [hfind] at ev
  simp only at ev
  have ⟨hrvP, hmlP⟩ := findCode_rvBounded hcb hfind
  by_cases h0 : s1.clock = 0
  · rw [if_pos h0] at ev
    simp only [Prod.mk.injEq] at ev
    obtain ⟨rfl, rfl⟩ := ev
    refine ⟨0, t1, fun _ => by simp, fun _ => by simp, rfl, rfl, rfl, rfl, rfl, List.prefix_refl _,
      ?_, ?_⟩
    · simp [StackSemStateOps.emptyEnv, relFfi rel]
    · omega
  rw [if_neg h0] at ev
  let sE := StackSemStateOps.decClock (StackSemStateOps.setVar link (.loc l1 l2) s1)
  rcases e2 : StackSemEvaluate.evaluate (prog, sE) with ⟨res0, s2'⟩
  have ev' := callRetEval e2 ev
  obtain ⟨d, pc', tE, run1, cost1, f1, f2, f3, f4, f5, fcode, fpc, relE, entry, caP, instP⟩ :=
    callEnterW rel h0 fetchA fetchB (by simpa using locL) hfind
  have nerr0 : res0 ≠ some .error := by
    rintro rfl; exact err ev'
  have lt : MeasureLt prog sE (.call (some (rp, link, l1, l2)) dest handler) s1 :=
    .inl (setVarDecClockLt h0)
  have hcbE : CodeRvBounded Sc Sl Sr sE := codeRvBounded_decClock (codeRvBounded_setVar hcb)
  have ph := ih prog _ lt true res0 s2' d (StackAlloc.nextLabHOL prog 2) [] [] tE
    ⟨e2, nerr0, relE, by rw [f1, f2, f3, f4, f5]; exact caP, by rw [fcode, fpc]; exact instP,
      by simp [fcode, entry]⟩ hcbE hmlP
  have hs2clk : s2'.clock < s1.clock :=
    Nat.lt_of_le_of_lt (StackSemEvaluateClock.evaluateClock _ _ _ _ e2) (setVarDecClockLt h0)
  have hcb2 : CodeRvBounded Sc Sl Sr s2' := codeRvBounded_evaluate e2 hcbE
  have hrvGe4 : 4 ≤ rvSize (.call (some (rp, link, l1, l2)) dest handler) := by
    rcases handler with _ | ⟨hp, hs, hl⟩ <;> simp only [rvSize] <;> omega
  have prop : ∀ (x : StackSemResult 64), (∀ cs bs cs' bs' : List Nat, ∀ m m',
      resultView x m cs bs = resultView x m' cs' bs') →
      callDestWeight Sc Sr dest + stackRvBudget Sc Sl Sr prog sE ≤
        stackRvBudget Sc Sl Sr (.call (some (rp, link, l1, l2)) dest handler) s1 →
      FlattenConclW (stackRvBudget Sc Sl Sr prog sE + rvSize prog)
        prog true (some x) s2' d (StackAlloc.nextLabHOL prog 2) [] [] tE →
      FlattenConclW (stackRvBudget Sc Sl Sr (.call (some (rp, link, l1, l2)) dest handler) s1 +
          rvSize (.call (some (rp, link, l1, l2)) dest handler))
        (.call (some (rp, link, l1, l2)) dest handler) t (some x) s2' n l cs bs t1 :=
    fun x hind hle phx =>
      (callPropagateW run1 cost1 f1 f2 f3 f4 f5 fcode hind phx).mono (by omega)
  rcases res0 with _ | x
  · exact (err ev').elim
  rcases x with v | v | k | k | v | _ | o | _
  · -- callee returned
    simp only at ev'
    by_cases hv : v = .loc l1 l2
    swap; · rw [if_pos hv] at ev'; exact (err ev').elim
    rw [if_neg (not_not.mpr hv)] at ev'
    subst hv
    obtain ⟨ck', t3, run3, cost3, g1, g2, g3, g4, g5, pre3, hw⟩ :=
      flattenConclVlocW (n1 := l1) (n2 := l2) rfl rfl ph
    rw [fcode] at pre3
    obtain ⟨hpc3, rel3⟩ := hw (t1.pc + 1 + 1) (locToPcIsPrefix _ _ _ _ _ ⟨locL, pre3⟩)
    have rh := ih rp s2' (.inl hs2clk) false r s2 n l cs bs t3
      ⟨ev', nerr, rel3, by rw [g1, g2, g3, g4, g5, f1, f2, f3, f4, f5]; exact caR,
        by rw [← hpc3, h1]; exact codeInstalledIsPrefix _ _ _ _ ⟨instXs, pre3⟩,
        fun k hk => isSomeLocToPcPrefix ⟨labs k hk, pre3⟩⟩ hcb2 hmlR
    have run13 := chainRun run1 run3
    have cost13 := chainCost cost1 cost3
    have hbudg : stackRvBudget Sc Sl Sr (.call (some (rp, link, l1, l2)) dest handler) s1 =
        callDestWeight Sc Sr dest + stackRvBudget Sc Sl Sr prog sE + stackRvBudget Sc Sl Sr rp s2' := by
      rw [stackRvBudget]; simp only [hfind, h0, ↓reduceDIte, sE, e2, ne_eq, not_true_eq_false, ↓reduceIte]
    rcases handler with _ | ⟨hp, hs, hl⟩
    · rw [hrest rfl] at hflat
      refine (flattenConclComposeW run13 cost13 (by rw [g1, f1]) (by rw [g2, f2]) (by rw [g3, f3])
        (by rw [g4, f4]) (by rw [g5, f5]) pre3 ?_ rh).mono ?_
      · rw [hflat, ← hpc3, h1]
        cases dest <;> simp [isLabelHOL, compileJumpHOL] <;> omega
      · rw [hbudg]; simp only [rvSize]; omega
    · obtain ⟨ys, m2, fetchJ, locH, instYs, locEnd, total, -⟩ := callHandlerCode h1 inst0
      cases r with
      | some x =>
        refine (flattenConclComposeSomeW run13 cost13 (by rw [g1, f1]) (by rw [g2, f2])
          (by rw [g3, f3]) (by rw [g4, f4]) (by rw [g5, f5]) pre3 rh).mono ?_
        rw [hbudg]; simp only [rvSize]; omega
      | none =>
        obtain ⟨ck2, t4, run4, cost4, k1, k2, k3, k4, k5, pre4, hpc4, rel4⟩ :=
          flattenConclNoneW rh
        rw [h1] at hpc4
        have pre34 := pre3.trans pre4
        have fetchJ4 : asmFetchAux t4.pc t4.code =
            some (.labAsm (.jump (.lab n m2)) 0 [] 0) := by
          rw [hpc4, ← hpc3]; exact asmFetchAuxSomeIsPrefix _ _ _ _ ⟨fetchJ, pre34⟩
        have locEnd4 := locToPcIsPrefix _ _ _ _ _ ⟨locEnd, pre34⟩
        refine ⟨(1 + ck') + ck2 + 1, { t4 with pc := t1.pc + 1 + 1 +
            ((appListAppend xs).filter (fun x => !isLabelHOL x)).length + 1 +
            ((appListAppend ys).filter (fun x => !isLabelHOL x)).length },
          fun ck1 => ?_, fun ck1 => ?_,
          by rw [k1, g1, f1], by rw [k2, g2, f2], by rw [k3, g3, f3], by rw [k4, g4, f4],
          by rw [k5, g5, f5], pre34, ?_, rel4⟩
        · rw [show t1.clock + ((1 + ck') + ck2 + 1) + ck1 =
              t1.clock + ((1 + ck') + ck2) + (ck1 + 1) by omega, chainRun run13 run4,
            show t4.clock + (ck1 + 1) = (t4.clock + ck1) + 1 by omega,
            jumpStep (t4.clock + ck1) fetchJ4 locEnd4]
        · rw [show t1.clock + ((1 + ck') + ck2 + 1) + ck1 =
              t1.clock + ((1 + ck') + ck2) + (ck1 + 1) by omega]
          have hA := chainCost cost13 cost4 (ck1 + 1)
          have hJ := labRvCost_jumpStep (t4.clock + ck1) fetchJ4 locEnd4
          rw [show t4.clock + (ck1 + 1) = (t4.clock + ck1) + 1 by omega] at hA
          rw [hJ] at hA
          rw [hbudg]; simp only [rvSize]; omega
        · simp only [total]; omega
  · -- callee raised
    rcases handler with _ | ⟨hp, hs, hl⟩
    · simp only at ev'
      simp only [Prod.mk.injEq] at ev'
      obtain ⟨rfl, rfl⟩ := ev'
      exact prop _ (fun _ _ _ _ _ _ => by cases v <;> rfl) (by
        rw [stackRvBudget]; simp only [hfind, h0, ↓reduceDIte, sE, e2]; exact le_rfl) ph
    · simp only at ev'
      by_cases hv : v = .loc hs hl
      swap; · rw [if_pos hv] at ev'; exact (err ev').elim
      rw [if_neg (not_not.mpr hv)] at ev'
      subst hv
      have hmlH : maxLoopRv hp ≤ Sl := by simp only [maxLoopRv] at hml; omega
      obtain ⟨ys, m2, -, locH, instYs, -, total, h2⟩ := callHandlerCode h1 inst0
      obtain ⟨ck', t3, run3, cost3, g1, g2, g3, g4, g5, pre3, hw⟩ :=
        flattenConclVlocW (n1 := hs) (n2 := hl) rfl rfl ph
      rw [fcode] at pre3
      obtain ⟨hpc3, rel3⟩ := hw _ (locToPcIsPrefix _ _ _ _ _ ⟨locH, pre3⟩)
      simp only at caH
      have lt3 : MeasureLt hp s2' (.call (some (rp, link, l1, l2)) dest (some (hp, hs, hl)))
          s1 := .inl hs2clk
      have rh := ih hp s2' lt3 false r s2 n m1 cs bs t3
        ⟨ev', nerr, rel3, by rw [g1, g2, g3, g4, g5, f1, f2, f3, f4, f5]; exact caH,
          by rw [← hpc3, h2]; exact codeInstalledIsPrefix _ _ _ _ ⟨instYs, pre3⟩,
          fun k hk => isSomeLocToPcPrefix ⟨labs k hk, pre3⟩⟩ hcb2 hmlH
      refine (flattenConclComposeW (chainRun run1 run3) (chainCost cost1 cost3)
        (by rw [g1, f1]) (by rw [g2, f2]) (by rw [g3, f3]) (by rw [g4, f4]) (by rw [g5, f5])
        pre3 ?_ rh).mono ?_
      · rw [total, ← hpc3, h2]; omega
      · rw [stackRvBudget]; simp only [hfind, h0, ↓reduceDIte, sE, e2, ne_eq, not_true_eq_false, ↓reduceIte, rvSize]; omega
  · exact (err ev').elim
  · exact (err ev').elim
  all_goals
    simp only [Prod.mk.injEq] at ev'
    obtain ⟨rfl, rfl⟩ := ev'
    exact prop _ (fun _ _ _ _ _ _ => rfl) (by
      rw [stackRvBudget]; simp only [hfind, h0, ↓reduceDIte, sE, e2]; exact le_rfl) ph

end

end InitECandidate.Solver.RvBound
