import InitECandidate.Solver.RvBound.WordBudgetProps
import InitECandidate.Solver.RvBound.LoopCost
import Flapjack.Pancake.LoopToWord.Proofs.CompileCorrect.Assembly

/-!
# `loop_to_word` preserves `loopRvBudget` (`wordRvBudget = loopRvBudget`)

Using Flapjack's `LoopToWord.CompileCorrect.compileCorrect` and `LoopSemStateFiniteExact.evaluate_induct`,
proves that for every non-error Loop execution of `prog` from `s` related to Word state `t`,
`wordRvBudget Sc Sl Sr (LoopToWord.compHOL ctxt prog l).1 t = loopRvBudget Sc Sl Sr prog s`.

Also proves `loopRvBudget_optimise` (`loop_live` + `loop_call`) so that `CrepToLoop` can compose
directly with `LoopToWord`.
-/

set_option autoImplicit false

namespace InitECandidate.Solver.RvBound

open Flapjack Flapjack.LoopToWord.CompileCorrect Flapjack.Compiler.Encoders.Asm

section LoopToWord
variable {width : Nat} [NeZero width] {C F : Type}

/-- `wordRvBudget` of a `LoopToWord.compHOL` program equals `loopRvBudget` of the source
Loop program on every non-error run under the `compileCorrect` preconditions. -/
theorem loopToWord_rvBudget_eq (Sc Sl Sr : Nat) :
    ∀ (prog : HolLoopProg width) (s : LoopSemStateFiniteExact width F)
      (res : Option (LoopSemStateFiniteExact.LoopResultExact width))
      (s1 : LoopSemStateFiniteExact width F) (t : WordSemStateFiniteExact width C F)
      (ctxt : Spt Nat) (retv : WordLocW width) (l : Nat × Nat),
      LoopSemStateFiniteExact.evaluate prog s = (res, s1) ∧ res ≠ some .error ∧
        loopToWordStateRelHOLExact s t ∧ LoopToWord.localsRelHOL ctxt s.locals t.locals ∧
        sptLookup 0 t.locals = some retv ∧ goodDimindex width ∧
        ¬ wordSemIsWordLoc retv = true ∧
        (∀ k, sptMem k (accVarsHOL prog .ln) → sptMem k ctxt) →
      wordRvBudget Sc Sl Sr (LoopToWord.compHOL ctxt prog l).1 t =
        loopRvBudget Sc Sl Sr prog s := by
  intro prog s
  induction hcl : (s.clock, sizeOf prog) using
      (Prod.lex Nat.lt_wfRel Nat.lt_wfRel).wf.induction generalizing prog s with
  | _ mm ih =>
  subst hcl
  have ih' : ∀ q u rq uq tu ctx rv lbl,
      Prod.Lex (· < ·) (· < ·) (u.clock, sizeOf q) (s.clock, sizeOf prog) →
      LoopSemStateFiniteExact.evaluate q u = (rq, uq) ∧ rq ≠ some .error ∧
        loopToWordStateRelHOLExact u tu ∧ LoopToWord.localsRelHOL ctx u.locals tu.locals ∧
        sptLookup 0 tu.locals = some rv ∧ goodDimindex width ∧
        ¬ wordSemIsWordLoc rv = true ∧
        (∀ k, sptMem k (accVarsHOL q .ln) → sptMem k ctx) →
      wordRvBudget Sc Sl Sr (LoopToWord.compHOL ctx q lbl).1 tu =
        loopRvBudget Sc Sl Sr q u :=
    fun q u rq uq tu ctx rv lbl hlt h => ih _ hlt q u rfl rq uq tu ctx rv lbl h
  rintro res s1 t ctxt retv l ⟨hEval, hNE, hState, hLocals, hRetv, hgd, hWord, hAcc⟩
  cases prog with
  | skip | fail | assign _ _ | store _ _ | setGlobal _ _ | load32 _ _ | loadByte _ _
  | store32 _ _ | storeByte _ _ | «break» _ | «continue» _ | «return» _ | tick | locValue _ _
  | ffi _ _ _ _ _ _ =>
    simp [LoopToWord.compHOL, wordRvBudget, loopRvBudget]
  | arith a =>
    cases a <;> simp [LoopToWord.compHOL, wordRvBudget, loopRvBudget]
  | primitive dsts pop args =>
    cases pop
    cases dsts with
    | nil => simp [LoopToWord.compHOL, wordRvBudget, loopRvBudget]
    | cons d1 tl =>
      cases tl with
      | nil => simp [LoopToWord.compHOL, wordRvBudget, loopRvBudget]
      | cons d2 tl2 =>
        cases tl2 with
        | cons _ _ => simp [LoopToWord.compHOL, wordRvBudget, loopRvBudget]
        | nil =>
          cases args with
          | nil => simp [LoopToWord.compHOL, wordRvBudget, loopRvBudget]
          | cons a1 as1 =>
            cases as1 with
            | nil => simp [LoopToWord.compHOL, wordRvBudget, loopRvBudget]
            | cons a2 as2 =>
              cases as2 with
              | nil => simp [LoopToWord.compHOL, wordRvBudget, loopRvBudget]
              | cons a3 as3 =>
                cases as3 with
                | cons _ _ => simp [LoopToWord.compHOL, wordRvBudget, loopRvBudget]
                | nil =>
                  simp only [LoopToWord.compHOL, loopRvBudget_primitive]
                  simp only [wordRvBudget_seq_eq, wordRvBudget_assign, wordRvBudget_inst, Nat.zero_add]
                  cases WordSemStateFiniteExact.evaluate (.assign _ _) t with
                  | mk r1 s1 =>
                    cases r1 <;> simp only [wordRvBudget_seq_eq, wordRvBudget_assign,
                      wordRvBudget_inst, Nat.zero_add]
                    cases WordSemStateFiniteExact.evaluate (.inst _) s1 with
                    | mk r2 s2 =>
                      cases r2 <;> simp only [wordRvBudget_seq_eq, wordRvBudget_assign,
                        wordRvBudget_inst, Nat.zero_add]
                      cases WordSemStateFiniteExact.evaluate (.assign _ _) s2 with
                      | mk r3 s3 => cases r3 <;> simp
  | raise _ =>
    simp [LoopToWord.compHOL, wordRvBudget, loopRvBudget]
  | shMem _ _ _ =>
    simp [LoopToWord.compHOL, wordRvBudget, loopRvBudget]
  | mark body =>
    simp only [LoopToWord.compHOL, loopRvBudget_mark]
    rw [LoopSemStateFiniteExact.evaluate] at hEval
    exact ih' body s res s1 t ctxt retv l (Prod.Lex.right _ (by simp))
      ⟨hEval, hNE, hState, hLocals, hRetv, hgd, hWord,
        fun k hk => hAcc k (by simpa [accVarsHOL] using hk)⟩
  | seq c1 c2 =>
    have hacc1 : ∀ k, sptMem k (accVarsHOL c1 .ln) → sptMem k ctxt := fun k hk => by
      apply hAcc k
      have hs : sptDomain (accVarsHOL c1 (accVarsHOL c2 .ln)) k ↔
          sptDomain (accVarsHOL c1 .ln) k ∨ sptDomain (accVarsHOL c2 .ln) k :=
        iff_of_eq (congrFun (accVarsAccHOL c1 (accVarsHOL c2 .ln)) k)
      simpa [accVarsHOL, sptMem] using hs.mpr (Or.inl hk)
    have hacc2 : ∀ k, sptMem k (accVarsHOL c2 .ln) → sptMem k ctxt := fun k hk => by
      apply hAcc k
      have hs : sptDomain (accVarsHOL c1 (accVarsHOL c2 .ln)) k ↔
          sptDomain (accVarsHOL c1 .ln) k ∨ sptDomain (accVarsHOL c2 .ln) k :=
        iff_of_eq (congrFun (accVarsAccHOL c1 (accVarsHOL c2 .ln)) k)
      simpa [accVarsHOL, sptMem] using hs.mpr (Or.inr hk)
    rw [LoopSemStateFiniteExact.evaluate_seq] at hEval
    rcases he1 : LoopSemStateFiniteExact.evaluate c1 s with ⟨r1, s1'⟩
    rw [he1] at hEval
    have hr1ne : r1 ≠ some .error := by
      rintro rfl; simp only [Prod.mk.injEq] at hEval; exact hNE hEval.1.symm
    obtain ⟨t1, res1, hrun1, _, hrc1⟩ := compileCorrect c1 s r1 s1' t ctxt retv l
      ⟨he1, hr1ne, hState, hLocals, hRetv, hgd, hWord, hacc1⟩
    have hb1 := ih' c1 s r1 s1' t ctxt retv l (Prod.Lex.right _ (by simp; omega))
      ⟨he1, hr1ne, hState, hLocals, hRetv, hgd, hWord, hacc1⟩
    rcases hcomp1 : LoopToWord.compHOL ctxt c1 l with ⟨wc1, l1⟩
    rcases hcomp2 : LoopToWord.compHOL ctxt c2 l1 with ⟨wc2, l2⟩
    rw [hcomp1] at hrun1 hb1
    simp only [LoopToWord.compHOL, hcomp1, hcomp2, wordRvBudget_seq_eq, loopRvBudget_seq_eq,
      he1, hrun1]
    cases r1 with
    | some v =>
      have hres1 : res1 ≠ none := by
        cases v <;> simp [resultCase] at hrc1
        all_goals first
          | (subst hrc1; simp)
          | (obtain ⟨_, h, _⟩ := hrc1; subst h; simp)
          | (obtain ⟨_, h, _⟩ := hrc1
             by_cases he : res1 = some .error
             · subst he; simp
             · obtain ⟨u1, u2, h'⟩ := h he; subst h'; simp)
      cases res1 with
      | none => exact absurd rfl hres1
      | some _ => exact hb1
    | none =>
      obtain ⟨hSt1, rfl, hRet1, hLoc1, -, -⟩ := hrc1
      have hc1 := LoopSemStateFiniteExact.evaluate_clock_snd c1 s; rw [he1] at hc1
      have hlt2 : Prod.Lex (· < ·) (· < ·) (s1'.clock, sizeOf c2)
          (s.clock, sizeOf (HolLoopProg.seq c1 c2)) := by
        rcases Nat.lt_or_eq_of_le hc1 with hlt | heq
        · exact Prod.Lex.left _ _ hlt
        · exact heq ▸ Prod.Lex.right _ (by simp; omega)
      have hb2 := ih' c2 s1' res s1 t1 ctxt retv l1 hlt2
        ⟨hEval, hNE, hSt1, hLoc1, hRet1, hgd, hWord, hacc2⟩
      rw [hcomp2] at hb2
      simp only [hb1, hb2]
  | ite cmp r1 ri c1 c2 live =>
    have haccC : ∀ b : Bool, ∀ k, sptMem k (accVarsHOL (if b then c1 else c2) .ln) → sptMem k ctxt := by
      intro b k hk
      apply hAcc k
      have hs : sptDomain (accVarsHOL c1 (accVarsHOL c2 .ln)) k ↔
          sptDomain (accVarsHOL c1 .ln) k ∨ sptDomain (accVarsHOL c2 .ln) k :=
        iff_of_eq (congrFun (accVarsAccHOL c1 (accVarsHOL c2 .ln)) k)
      simp only [accVarsHOL, sptMem]
      apply hs.mpr
      cases b <;> simp only [Bool.false_eq_true, ↓reduceIte] at hk
      · exact Or.inr hk
      · exact Or.inl hk
    rw [LoopSemStateFiniteExact.evaluate] at hEval
    cases hx : sptLookup r1 s.locals with
    | none => simp [hx] at hEval; exact absurd hEval.1.symm hNE
    | some xv =>
      cases xv with
      | loc _ _ => simp [hx] at hEval; exact absurd hEval.1.symm hNE
      | word x =>
        cases hy : LoopSemStateFiniteExact.getVarImm ri s with
        | none => simp [hx, hy] at hEval; exact absurd hEval.1.symm hNE
        | some yv =>
          cases yv with
          | loc _ _ => simp [hx, hy] at hEval; exact absurd hEval.1.symm hNE
          | word y =>
            have htx := LoopToWord.localsRelHOLGetVar ctxt s.locals t r1 (.word x) ⟨hLocals, hx⟩
            rcases hcomp1 : LoopToWord.compHOL ctxt c1 l with ⟨wc1, l1⟩
            rcases hcomp2 : LoopToWord.compHOL ctxt c2 l1 with ⟨wc2, l2⟩
            have hseqTick : ∀ p : WordLangProgHOL (BitVec width),
                wordRvBudget Sc Sl Sr (.seq p .tick) t = wordRvBudget Sc Sl Sr p t := by
              intro p; rw [wordRvBudget_seq_eq]
              cases WordSemStateFiniteExact.evaluate p t with | mk r _ => cases r <;> simp
            have hty : WordSemStateFiniteExact.getVarImm
                (match ri with
                | .imm value => WordRegImm.imm value
                | .reg name => WordRegImm.reg (LoopToWord.findVarHOL ctxt name)) t = some (.word y) := by
              cases ri with
              | imm w => simpa [LoopSemStateFiniteExact.getVarImm,
                  WordSemStateFiniteExact.getVarImm] using hy
              | reg n => exact LoopToWord.localsRelHOLGetVar ctxt s.locals t n (.word y) ⟨hLocals, hy⟩
            cases ri with
            | imm w =>
              simp only [LoopToWord.compHOL, hcomp1, hcomp2]
              rw [hseqTick, wordRvBudget_ite_eq, htx, hty, loopRvBudget.eq_def]
              simp only [hx, hy, wordSemWordCmp]
              by_cases hb : wordCmpHOL cmp x y = true
              · simp only [hx, hy, wordSemWordCmp, hb, ↓reduceIte] at hEval
                simp only [hb, ↓reduceIte]
                rcases hc1 : LoopSemStateFiniteExact.evaluate c1 s with ⟨r1', s1'⟩
                rw [hc1] at hEval
                have hr1ne : r1' ≠ some .error := by
                  rintro rfl; simp [LoopSemStateFiniteExact.cutRes] at hEval; exact hNE hEval.1.symm
                have hres := ih' c1 s r1' s1' t ctxt retv l (Prod.Lex.right _ (by simp; omega))
                  ⟨hc1, hr1ne, hState, hLocals, hRetv, hgd, hWord, by simpa using haccC true⟩
                rw [hcomp1] at hres; exact hres
              · simp only [hx, hy, wordSemWordCmp, hb, Bool.false_eq_true, ↓reduceIte] at hEval
                simp only [hb, Bool.false_eq_true, ↓reduceIte]
                rcases hc2 : LoopSemStateFiniteExact.evaluate c2 s with ⟨r2', s2'⟩
                rw [hc2] at hEval
                have hr2ne : r2' ≠ some .error := by
                  rintro rfl; simp [LoopSemStateFiniteExact.cutRes] at hEval; exact hNE hEval.1.symm
                have hres := ih' c2 s r2' s2' t ctxt retv l1 (Prod.Lex.right _ (by simp; omega))
                  ⟨hc2, hr2ne, hState, hLocals, hRetv, hgd, hWord, by simpa using haccC false⟩
                rw [hcomp2] at hres; exact hres
            | reg n =>
              simp only [LoopToWord.compHOL, hcomp1, hcomp2]
              rw [hseqTick, wordRvBudget_ite_eq, htx, hty, loopRvBudget.eq_def]
              simp only [hx, hy, wordSemWordCmp]
              by_cases hb : wordCmpHOL cmp x y = true
              · simp only [hx, hy, wordSemWordCmp, hb, ↓reduceIte] at hEval
                simp only [hb, ↓reduceIte]
                rcases hc1 : LoopSemStateFiniteExact.evaluate c1 s with ⟨r1', s1'⟩
                rw [hc1] at hEval
                have hr1ne : r1' ≠ some .error := by
                  rintro rfl; simp [LoopSemStateFiniteExact.cutRes] at hEval; exact hNE hEval.1.symm
                have hres := ih' c1 s r1' s1' t ctxt retv l (Prod.Lex.right _ (by simp; omega))
                  ⟨hc1, hr1ne, hState, hLocals, hRetv, hgd, hWord, by simpa using haccC true⟩
                rw [hcomp1] at hres; exact hres
              · simp only [hx, hy, wordSemWordCmp, hb, Bool.false_eq_true, ↓reduceIte] at hEval
                simp only [hb, Bool.false_eq_true, ↓reduceIte]
                rcases hc2 : LoopSemStateFiniteExact.evaluate c2 s with ⟨r2', s2'⟩
                rw [hc2] at hEval
                have hr2ne : r2' ≠ some .error := by
                  rintro rfl; simp [LoopSemStateFiniteExact.cutRes] at hEval; exact hNE hEval.1.symm
                have hres := ih' c2 s r2' s2' t ctxt retv l1 (Prod.Lex.right _ (by simp; omega))
                  ⟨hc2, hr2ne, hState, hLocals, hRetv, hgd, hWord, by simpa using haccC false⟩
                rw [hcomp2] at hres; exact hres
  | loop liveIn body liveOut =>
    have hbodyAcc : ∀ k, sptMem k (accVarsHOL body .ln) → sptMem k ctxt := fun k hk =>
      hAcc k (by simpa [accVarsHOL] using hk)
    obtain ⟨len, hm, hmd, hsmd, hclock, hbe, hffi, hcur, hlen, htop, hglob, hcode⟩ := hState
    rw [LoopSemStateFiniteExact.evaluate] at hEval
    rcases hcompB : LoopToWord.compHOL ctxt body l with ⟨wb, lb⟩
    simp only [LoopToWord.compHOL, hcompB]
    rw [loopRvBudget_loop_eq]
    rcases hcr : LoopSemStateFiniteExact.cutRes liveIn (none, s) with ⟨rc, s1c⟩
    rw [hcr] at hEval
    cases rc with
    | some v =>
      -- either error (impossible) or timeOut (s.clock = 0)
      have hv : v = .timeOut := by
        unfold LoopSemStateFiniteExact.cutRes at hcr; simp only at hcr
        cases hcs : LoopSemStateFiniteExact.cutState liveIn s with
        | none =>
          simp [hcs] at hcr; obtain ⟨rfl, rfl⟩ := hcr
          simp at hEval; exact absurd hEval.1.symm hNE
        | some cs =>
          simp only [hcs] at hcr
          by_cases h0 : cs.clock = 0
          · simp [h0] at hcr; exact hcr.1.symm
          · simp [h0] at hcr
      subst hv
      have hs0 : s.clock = 0 := by
        unfold LoopSemStateFiniteExact.cutRes at hcr; simp only at hcr
        cases hcs : LoopSemStateFiniteExact.cutState liveIn s with
        | none => simp [hcs] at hcr
        | some cs =>
          simp only [hcs] at hcr
          have hcl := LoopSemStateFiniteExact.cutState_clock hcs
          by_cases h0 : cs.clock = 0
          · omega
          · simp [h0] at hcr
      have ht0 : t.clock = 0 := by rw [hclock, hs0]
      rw [wordRvBudget_seq_eq, wordRvBudget_tick]
      have htk : WordSemStateFiniteExact.evaluate .tick t =
          (some .timeOut, WordSemStateFiniteExact.flushState true t) := by
        rw [WordSemStateFiniteExact.evaluate]; simp [ht0]
      rw [htk]
    | none =>
      have ⟨cs, hcs, hsz, hs1eq⟩ : ∃ cs, LoopSemStateFiniteExact.cutState liveIn s = some cs ∧
          s.clock ≠ 0 ∧ s1c = LoopSemStateFiniteExact.decClock cs := by
        unfold LoopSemStateFiniteExact.cutRes at hcr; simp only at hcr
        cases hcs : LoopSemStateFiniteExact.cutState liveIn s with
        | none => simp [hcs] at hcr
        | some cs =>
          simp only [hcs] at hcr
          have hcl := LoopSemStateFiniteExact.cutState_clock hcs
          by_cases hz : s.clock = 0
          · simp [hcl, hz] at hcr
          · simp only [hcl, hz, ↓reduceIte, Prod.mk.injEq, true_and] at hcr
            exact ⟨cs, rfl, hz, hcr.symm⟩
      subst hs1eq
      have ⟨hsub, hcsEq⟩ : LoopSemStateFiniteExact.sptSubsetLive liveIn s.locals ∧
          cs = { s with locals := sptInter s.locals liveIn } := by
        unfold LoopSemStateFiniteExact.cutState at hcs
        split at hcs
        · exact ⟨‹_›, (Option.some.inj hcs).symm⟩
        · cases hcs
      subst hcsEq
      obtain ⟨env1, hce, hlr⟩ := LoopToWord.wordSemCutEnvMkNewCutsetHOL ctxt liveIn s.locals
        t.locals retv ⟨hLocals, hsub, hRetv⟩
      have h0e := (LoopToWord.wordSemCutEnvMkNewCutsetIMPHOL ctxt liveIn t.locals env1 hce).trans hRetv
      have htz : t.clock ≠ 0 := by rw [hclock]; exact hsz
      rw [wordRvBudget_seq_eq, wordRvBudget_tick]
      have htk : WordSemStateFiniteExact.evaluate .tick t =
          (none, WordSemStateFiniteExact.decClock t) := by
        rw [WordSemStateFiniteExact.evaluate]; simp [htz]
      rw [htk]; simp only [Nat.zero_add]
      have hseqTick : ∀ (p : WordLangProgHOL (BitVec width)) (u : WordSemStateFiniteExact width C F),
          wordRvBudget Sc Sl Sr (.seq p .tick) u = wordRvBudget Sc Sl Sr p u := by
        intro p u; rw [wordRvBudget_seq_eq]
        cases WordSemStateFiniteExact.evaluate p u with | mk r _ => cases r <;> simp
      rw [hseqTick]
      rw [wordRvBudget]
      have hcsW : WordSemStateFiniteExact.cutState (LoopToWord.mkNewCutsetHOL ctxt liveIn, .ln)
          (WordSemStateFiniteExact.decClock t) =
          some { t with clock := t.clock - 1, locals := env1 } := by
        simp [WordSemStateFiniteExact.cutState, WordSemStateFiniteExact.decClock, hce]
      rw [hcsW]
      simp only [WordSemStateFiniteExact.fix_clock_evaluate]
      rcases heB : LoopSemStateFiniteExact.evaluate body
          (LoopSemStateFiniteExact.decClock { s with locals := sptInter s.locals liveIn }) with ⟨rb, sb⟩
      simp only at hEval
      rw [LoopSemStateFiniteExact.fix_clock_evaluate] at hEval
      rw [heB] at hEval
      have hrbne : rb ≠ some .error := by
        rintro rfl; simp [LoopSemStateFiniteExact.exitLoop] at hEval; exact hNE hEval.1.symm
      have hStB : loopToWordStateRelHOLExact
          (LoopSemStateFiniteExact.decClock { s with locals := sptInter s.locals liveIn })
          { t with clock := t.clock - 1, locals := env1 } :=
        ⟨len, hm, hmd, hsmd, by simp [LoopSemStateFiniteExact.decClock, hclock], hbe, hffi,
          hcur, hlen, htop, hglob, hcode⟩
      obtain ⟨tb, resb, hrunB, _, hrcB⟩ := compileCorrect body
          (LoopSemStateFiniteExact.decClock { s with locals := sptInter s.locals liveIn })
          rb sb { t with clock := t.clock - 1, locals := env1 } ctxt retv l
          ⟨heB, hrbne, hStB, hlr, h0e, hgd, hWord, hbodyAcc⟩
      rw [hcompB] at hrunB
      rw [hrunB]
      have hbudB := ih' body
          (LoopSemStateFiniteExact.decClock { s with locals := sptInter s.locals liveIn })
          rb sb { t with clock := t.clock - 1, locals := env1 } ctxt retv l
          (Prod.Lex.left _ _ (by simp [LoopSemStateFiniteExact.decClock]; omega))
          ⟨heB, hrbne, hStB, hlr, h0e, hgd, hWord, hbodyAcc⟩
      rw [hcompB] at hbudB
      have hsbclk : sb.clock < s.clock := by
        have := LoopSemStateFiniteExact.evaluate_clock_snd body
          (LoopSemStateFiniteExact.decClock { s with locals := sptInter s.locals liveIn })
        rw [heB] at this; simp [LoopSemStateFiniteExact.decClock] at this; omega
      have hcontStep : ∀ (hresb : resb = none ∨ resb = some (.continue 0))
          (hSt1 : loopToWordStateRelHOLExact sb tb) (hRet1 : sptLookup 0 tb.locals = some retv)
          (hLoc1 : LoopToWord.localsRelHOL ctxt sb.locals tb.locals)
          (hEvalL : LoopSemStateFiniteExact.evaluate (.loop liveIn body liveOut) sb = (res, s1)),
          (if wordSemContLoop resb = true then
            if tb.clock = 0 then wordRvBudget Sc Sl Sr wb { t with clock := t.clock - 1, locals := env1 }
            else wordRvBudget Sc Sl Sr wb { t with clock := t.clock - 1, locals := env1 } + (Sl + 2) +
              wordRvBudget Sc Sl Sr (wordSemSTOP (.loop (LoopToWord.mkNewCutsetHOL ctxt liveIn) wb
                (LoopToWord.mkNewCutsetHOL ctxt liveOut))) (WordSemStateFiniteExact.decClock tb)
           else wordRvBudget Sc Sl Sr wb { t with clock := t.clock - 1, locals := env1 }) =
          (if sb.clock = 0 then loopRvBudget Sc Sl Sr body
              (LoopSemStateFiniteExact.decClock { s with locals := sptInter s.locals liveIn })
           else loopRvBudget Sc Sl Sr body
              (LoopSemStateFiniteExact.decClock { s with locals := sptInter s.locals liveIn }) + (Sl + 2) +
              loopRvBudget Sc Sl Sr (.loop liveIn body liveOut) sb) := by
        intro hresb hSt1 hRet1 hLoc1 hEvalL
        have hwc : wordSemContLoop resb = true := by
          rcases hresb with rfl | rfl <;> simp [wordSemContLoop]
        simp only [hwc, ↓reduceIte, wordSemSTOP]
        have hclkEq : tb.clock = sb.clock := by
          obtain ⟨_, _, _, _, h, _⟩ := hSt1; exact h
        by_cases h0 : sb.clock = 0
        · simp [hclkEq, h0, hbudB]
        · simp only [hclkEq, h0, ↓reduceIte]
          have hbudL := ih' (.loop liveIn body liveOut) sb res s1 tb ctxt retv l
            (Prod.Lex.left _ _ hsbclk)
            ⟨hEvalL, hNE, hSt1, hLoc1, hRet1, hgd, hWord, hAcc⟩
          simp only [LoopToWord.compHOL, hcompB] at hbudL
          rw [wordRvBudget_seq_eq, wordRvBudget_tick] at hbudL
          have htk2 : WordSemStateFiniteExact.evaluate .tick tb =
              (none, WordSemStateFiniteExact.decClock tb) := by
            rw [WordSemStateFiniteExact.evaluate]; simp [hclkEq, h0]
          rw [htk2] at hbudL
          simp only [Nat.zero_add, hseqTick] at hbudL
          rw [hbudB, hbudL]
      cases rb with
      | none =>
        obtain ⟨hSt1, rfl, hRet1, hLoc1, -, -⟩ := hrcB
        exact hcontStep (.inl rfl) hSt1 hRet1 hLoc1 hEval
      | some v =>
        cases v with
        | «continue» n =>
          cases n with
          | zero =>
            obtain ⟨hSt1, rfl, hRet1, hLoc1, -, -⟩ := hrcB
            exact hcontStep (.inr rfl) hSt1 hRet1 hLoc1 hEval
          | succ m =>
            obtain ⟨_, rfl, _⟩ := hrcB
            simp [wordSemContLoop, hbudB]
        | «break» n =>
          obtain ⟨_, rfl, _⟩ := hrcB
          simp [wordSemContLoop, hbudB]
        | result _ =>
          obtain ⟨_, rfl, _⟩ := hrcB
          simp [wordSemContLoop, hbudB]
        | exception _ =>
          have hwc : wordSemContLoop resb = false := by
            by_cases he : resb = some .error
            · subst he; rfl
            · obtain ⟨u1, u2, h'⟩ := hrcB.2.1 he; subst h'; rfl
          simp [hwc, hbudB]
        | timeOut =>
          rw [hrcB]; simp [wordSemContLoop, hbudB]
        | finalFfi _ =>
          rw [hrcB]; simp [wordSemContLoop, hbudB]
        | error => exact absurd rfl hrbne
  | call ret dest argvars handler =>
    obtain ⟨len, hm, hmd, hsmd, hclock, hbe, hffi, hcur, hlen, htop, hglob, hcode⟩ := hState
    rw [LoopSemStateFiniteExact.evaluate] at hEval
    rw [loopRvBudget_call_eq]
    cases hgv : LoopSemStateFiniteExact.getVars argvars s with
    | none => simp [hgv] at hEval; exact absurd hEval.1.symm hNE
    | some argvals =>
      simp only [hgv] at hEval ⊢
      cases hfc : LoopSemStateFiniteExact.findCode dest argvals s.code with
      | none => simp [hfc] at hEval; exact absurd hEval.1.symm hNE
      | some ep =>
        rcases ep with ⟨env, prog⟩
        simp only [hfc] at hEval ⊢
        have hgvW : WordSemStateFiniteExact.getVars (argvars.map (LoopToWord.findVarHOL ctxt)) t =
            some argvals :=
          (LoopToWord.localsRelHOLGetVars ctxt s t argvars argvals ⟨hLocals, hgv⟩).1
        cases ret with
        | none =>
          by_cases hh : handler.isSome = true
          · simp [hh] at hEval; exact absurd hEval.1.symm hNE
          have hhn : handler = none := by cases handler <;> simp_all
          subst hhn
          simp only [Option.isSome_none, Bool.false_eq_true, ↓reduceIte] at hEval ⊢
          simp only [LoopToWord.compHOL]
          rw [wordRvBudget_call_eq]
          have hgv0 : WordSemStateFiniteExact.getVars
              (0 :: argvars.map (LoopToWord.findVarHOL ctxt)) t = some (retv :: argvals) := by
            simp [WordSemStateFiniteExact.getVars, WordSemStateFiniteExact.getVar, hRetv, hgvW]
          rw [hgv0]
          have hbad : wordSemBadDestArgs dest (0 :: argvars.map (LoopToWord.findVarHOL ctxt)) = false := by
            cases dest <;> simp [wordSemBadDestArgs]
          simp only [hbad, Bool.false_eq_true, ↓reduceIte, wordSemAddRetLoc]
          obtain ⟨args1, ss1, ctxt1, l1, hfcW, h01, hloc1, hacc1⟩ :=
            findCode_rel s.code t.code t.stackSize dest argvals env prog retv hcode hfc
          rw [hfcW]
          by_cases hz : s.clock = 0
          · have htz : t.clock = 0 := by rw [hclock, hz]
            simp [hz, htz]
          · have htz : t.clock ≠ 0 := by rw [hclock]; exact hz
            simp only [hz, htz, ↓reduceDIte, ↓reduceIte] at hEval ⊢
            rcases heP : LoopSemStateFiniteExact.evaluate prog
                { LoopSemStateFiniteExact.decClock s with locals := env } with ⟨rp, sp⟩
            rw [heP] at hEval
            have hrpne : rp ≠ some .error := by
              rintro rfl; simp at hEval; exact hNE hEval.1.symm
            have hStP : loopToWordStateRelHOLExact
                { LoopSemStateFiniteExact.decClock s with locals := env }
                (WordSemStateFiniteExact.callEnv args1 ss1 (WordSemStateFiniteExact.decClock t)) :=
              ⟨len, hm, hmd, hsmd, by simp [LoopSemStateFiniteExact.decClock,
                WordSemStateFiniteExact.callEnv, WordSemStateFiniteExact.decClock, hclock],
                hbe, hffi, hcur, hlen, htop, hglob, hcode⟩
            have hbudP := ih' prog
              { LoopSemStateFiniteExact.decClock s with locals := env } rp sp
              (WordSemStateFiniteExact.callEnv args1 ss1 (WordSemStateFiniteExact.decClock t))
              ctxt1 retv l1 (Prod.Lex.left _ _ (by simp [LoopSemStateFiniteExact.decClock]; omega))
              ⟨heP, hrpne, hStP, hloc1, h01, hgd, hWord, hacc1⟩
            rw [hbudP]
        | some rl =>
          rcases rl with ⟨ns, live⟩
          simp only at hEval ⊢
          by_cases hnd : ¬ ns.Nodup
          · simp [hnd] at hEval; exact absurd hEval.1.symm hNE
          have hnd' : ns.Nodup := Classical.not_not.mp hnd
          rw [if_neg hnd]
          rw [if_neg hnd] at hEval
          have hnsctx : ∀ k, k ∈ ns → sptMem k ctxt := fun k hk => hAcc k (by
            rcases handler with _ | ⟨hn, hh, hr, lo⟩
            · simp only [accVarsHOL]
              exact (sptMem_sptListInsert_iff k ns .ln).mpr (Or.inl hk)
            · simp only [accVarsHOL, sptMem]
              have hs1 := iff_of_eq (congrFun (accVarsAccHOL hh (accVarsHOL hr (sptInsert hn () (sptListInsert ns .ln)))) k)
              have hs2 := iff_of_eq (congrFun (accVarsAccHOL hr (sptInsert hn () (sptListInsert ns .ln))) k)
              have hmem : sptMem k (sptListInsert ns .ln) := (sptMem_sptListInsert_iff k ns .ln).mpr (Or.inl hk)
              exact hs1.mpr (Or.inr (hs2.mpr (Or.inr (by
                simp only [sptDomain, sptLookup_sptInsert]
                split
                · rfl
                · exact hmem)))))
          have hnsW : (ns.map (LoopToWord.findVarHOL ctxt)).Nodup :=
            LoopToWord.localsRelHOLAllDistinctMap ctxt s.locals t.locals ns ⟨hLocals, hnsctx, hnd'⟩
          have hdomN : ¬ sptDomainEmpty (LoopToWord.mkNewCutsetHOL ctxt live) := by
            intro he
            have h0 : sptDomain (LoopToWord.mkNewCutsetHOL ctxt live) 0 := by
              simp [LoopToWord.mkNewCutsetHOL, sptDomain, sptLookup_sptInsert]
            exact he 0 h0
          rcases hcr : LoopSemStateFiniteExact.cutRes live (none, s) with ⟨rc, s1c⟩
          rw [hcr] at hEval
          cases rc with
          | some v =>
            have hv : v = .timeOut := by
              unfold LoopSemStateFiniteExact.cutRes at hcr; simp only at hcr
              cases hcs : LoopSemStateFiniteExact.cutState live s with
              | none =>
                simp [hcs] at hcr; obtain ⟨rfl, rfl⟩ := hcr
                simp at hEval; exact absurd hEval.1.symm hNE
              | some cs =>
                simp only [hcs] at hcr
                by_cases h0 : cs.clock = 0
                · simp [h0] at hcr; exact hcr.1.symm
                · simp [h0] at hcr
            subst hv
            have hs0 : s.clock = 0 := by
              unfold LoopSemStateFiniteExact.cutRes at hcr; simp only at hcr
              cases hcs : LoopSemStateFiniteExact.cutState live s with
              | none => simp [hcs] at hcr
              | some cs =>
                simp only [hcs] at hcr
                have hcl := LoopSemStateFiniteExact.cutState_clock hcs
                by_cases h0 : cs.clock = 0
                · omega
                · simp [h0] at hcr
            have ht0 : t.clock = 0 := by rw [hclock, hs0]
            have hseqTick : ∀ p : WordLangProgHOL (BitVec width),
                wordRvBudget Sc Sl Sr (.seq p .tick) t = wordRvBudget Sc Sl Sr p t := by
              intro p; rw [wordRvBudget_seq_eq]
              cases WordSemStateFiniteExact.evaluate p t with | mk r _ => cases r <;> simp
            rcases handler with _ | ⟨hn, hh, hr, lo⟩
            · simp only [LoopToWord.compHOL]
              rw [wordRvBudget_call_eq, hgvW]
              repeat' (split <;> simp [ht0])
            · rcases hcompH : LoopToWord.compHOL ctxt hh (l.1, l.2 + 1) with ⟨wh, lh⟩
              rcases hcompR : LoopToWord.compHOL ctxt hr lh with ⟨wr, lr⟩
              simp only [LoopToWord.compHOL, hcompH, hcompR]
              rw [hseqTick, wordRvBudget_call_eq, hgvW]
              repeat' (split <;> simp [ht0])
          | none =>
            have ⟨cs, hcs, hsz, hs1eq⟩ : ∃ cs, LoopSemStateFiniteExact.cutState live s = some cs ∧
                s.clock ≠ 0 ∧ s1c = LoopSemStateFiniteExact.decClock cs := by
              unfold LoopSemStateFiniteExact.cutRes at hcr; simp only at hcr
              cases hcs : LoopSemStateFiniteExact.cutState live s with
              | none => simp [hcs] at hcr
              | some cs =>
                simp only [hcs] at hcr
                have hcl := LoopSemStateFiniteExact.cutState_clock hcs
                by_cases hz : s.clock = 0
                · simp [hcl, hz] at hcr
                · simp only [hcl, hz, ↓reduceIte, Prod.mk.injEq, true_and] at hcr
                  exact ⟨cs, rfl, hz, hcr.symm⟩
            subst hs1eq
            have ⟨hsub, hcsEq⟩ : LoopSemStateFiniteExact.sptSubsetLive live s.locals ∧
                cs = { s with locals := sptInter s.locals live } := by
              unfold LoopSemStateFiniteExact.cutState at hcs
              split at hcs
              · exact ⟨‹_›, (Option.some.inj hcs).symm⟩
              · cases hcs
            subst hcsEq
            obtain ⟨env1, hce, hlr⟩ := LoopToWord.wordSemCutEnvMkNewCutsetHOL ctxt live s.locals
              t.locals retv ⟨hLocals, hsub, hRetv⟩
            have h0e := (LoopToWord.wordSemCutEnvMkNewCutsetIMPHOL ctxt live t.locals env1 hce).trans hRetv
            have hcutEnvs : wordSemCutEnvs (LoopToWord.mkNewCutsetHOL ctxt live, .ln) t.locals =
                some (env1, .ln) :=
              LoopToWord.wordSemCutEnvLNIMPHOL _ _ _ hce
            have hbad : wordSemBadDestArgs dest (argvars.map (LoopToWord.findVarHOL ctxt)) = false := by
              cases dest with
              | some _ => rfl
              | none =>
                cases argvars with
                | nil =>
                  simp only [LoopSemStateFiniteExact.getVars] at hgv
                  cases hgv
                  simp [LoopSemStateFiniteExact.findCode] at hfc
                | cons _ _ => rfl
            have htz : t.clock ≠ 0 := by rw [hclock]; exact hsz
            obtain ⟨args1, ss1, ctxt1, l1, hfcW, h01, hloc1, hacc1⟩ :=
              findCode_rel s.code t.code t.stackSize dest argvals env prog (.loc l.1 l.2) hcode hfc
            have hNotWordLoc : ¬ wordSemIsWordLoc (.loc l.1 l.2 : WordLocW width) = true := by
              simp [wordSemIsWordLoc]
            have hdomCond : ¬ (sptDomainEmpty (LoopToWord.mkNewCutsetHOL ctxt live) ∨
                ¬ (ns.map (LoopToWord.findVarHOL ctxt)).Nodup) := by
              push_neg; exact ⟨hdomN, hnsW⟩
            rcases heP : LoopSemStateFiniteExact.evaluate prog
                { LoopSemStateFiniteExact.decClock { s with locals := sptInter s.locals live } with
                  locals := env } with ⟨rp, st⟩
            have hfixP : LoopSemStateFiniteExact.fixClock
                { LoopSemStateFiniteExact.decClock { s with locals := sptInter s.locals live } with locals := env }
                (LoopSemStateFiniteExact.evaluate prog
                  { LoopSemStateFiniteExact.decClock { s with locals := sptInter s.locals live } with locals := env }) =
                (rp, st) := by
              rw [LoopSemStateFiniteExact.fix_clock_evaluate, heP]
            simp only at hEval
            rw [hfixP] at hEval
            have hrpne : rp ≠ some .error := by
              rintro rfl; simp at hEval; exact hNE hEval.1.symm
            have hstclk : st.clock < s.clock := by
              have := LoopSemStateFiniteExact.evaluate_clock_snd prog
                { LoopSemStateFiniteExact.decClock { s with locals := sptInter s.locals live } with
                  locals := env }
              rw [heP] at this; simp [LoopSemStateFiniteExact.decClock] at this; omega
            have hseqTick : ∀ p : WordLangProgHOL (BitVec width),
                wordRvBudget Sc Sl Sr (.seq p .tick) t = wordRvBudget Sc Sl Sr p t := by
              intro p; rw [wordRvBudget_seq_eq]
              cases WordSemStateFiniteExact.evaluate p t with | mk r _ => cases r <;> simp
            cases handler with
            | none =>
              simp only [LoopToWord.compHOL, heP]
              rw [wordRvBudget_call_eq, hgvW]
              simp only [hbad, Bool.false_eq_true, ↓reduceIte, wordSemAddRetLoc, hfcW, hdomCond,
                hcutEnvs, htz, ↓reduceIte]
              set w0 := WordSemStateFiniteExact.callEnv args1 ss1
                (WordSemStateFiniteExact.pushEnv (env1, .ln) none (WordSemStateFiniteExact.decClock t))
              have hStP : loopToWordStateRelHOLExact
                  { LoopSemStateFiniteExact.decClock { s with locals := sptInter s.locals live } with
                    locals := env } w0 :=
                ⟨len, hm, hmd, hsmd, by simp [w0, LoopSemStateFiniteExact.decClock,
                  WordSemStateFiniteExact.callEnv, WordSemStateFiniteExact.pushEnv_clock,
                  WordSemStateFiniteExact.decClock, hclock], hbe, hffi, hcur, hlen, htop, hglob, hcode⟩
              have hbudP := ih' prog
                { LoopSemStateFiniteExact.decClock { s with locals := sptInter s.locals live } with
                  locals := env } rp st w0 ctxt1 (.loc l.1 l.2) l1
                (Prod.Lex.left _ _ (by simp [LoopSemStateFiniteExact.decClock]; omega))
                ⟨heP, hrpne, hStP, hloc1, h01, hgd, hNotWordLoc, hacc1⟩
              rcases WordSemStateFiniteExact.evaluate (LoopToWord.compHOL ctxt1 prog l1).1 w0 with ⟨rw', tw'⟩
              simp only [LoopSemStateFiniteExact.decClock] at hbudP ⊢
              rcases rp with _ | (_ | _ | _ | _ | _ | _ | _) <;>
                simp only [ite_self] <;>
                (rcases rw' with _ | v
                 · simp only [hbudP]
                 · cases v <;> simp only [hbudP]
                   all_goals
                     repeat' (split <;> simp [hbudP]))
            | some hd =>
              rcases hd with ⟨hn, hh, hr, lo⟩
              rcases hcompH : LoopToWord.compHOL ctxt hh (l.1, l.2 + 1) with ⟨wh, lh⟩
              rcases hcompR : LoopToWord.compHOL ctxt hr lh with ⟨wr, lr⟩
              simp only [LoopToWord.compHOL, hcompH, hcompR, heP]
              rw [hseqTick, wordRvBudget_call_eq, hgvW]
              simp only [hbad, Bool.false_eq_true, ↓reduceIte, wordSemAddRetLoc, hfcW, hdomCond,
                hcutEnvs, htz, ↓reduceIte]
              set whand : Option (Nat × WordLangProgHOL (BitVec width) × Nat × Nat) :=
                some (LoopToWord.findVarHOL ctxt hn, wh, lr.1, lr.2)
              set w0 := WordSemStateFiniteExact.callEnv args1 ss1
                (WordSemStateFiniteExact.pushEnv (env1, .ln) whand (WordSemStateFiniteExact.decClock t))
              have hStP : loopToWordStateRelHOLExact
                  { LoopSemStateFiniteExact.decClock { s with locals := sptInter s.locals live } with
                    locals := env } w0 :=
                ⟨len, hm, hmd, hsmd, by simp [w0, LoopSemStateFiniteExact.decClock,
                  WordSemStateFiniteExact.callEnv, WordSemStateFiniteExact.pushEnv_clock,
                  WordSemStateFiniteExact.decClock, hclock], hbe, hffi, hcur, hlen, htop, hglob, hcode⟩
              obtain ⟨t2, res2, hrunP, _, hrcP⟩ := compileCorrect prog
                { LoopSemStateFiniteExact.decClock { s with locals := sptInter s.locals live } with
                  locals := env } rp st w0 ctxt1 (.loc l.1 l.2) l1
                ⟨heP, hrpne, hStP, hloc1, h01, hgd, hNotWordLoc, hacc1⟩
              have hbudP := ih' prog
                { LoopSemStateFiniteExact.decClock { s with locals := sptInter s.locals live } with
                  locals := env } rp st w0 ctxt1 (.loc l.1 l.2) l1
                (Prod.Lex.left _ _ (by simp [LoopSemStateFiniteExact.decClock]; omega))
                ⟨heP, hrpne, hStP, hloc1, h01, hgd, hNotWordLoc, hacc1⟩
              rw [hrunP]
              have haccH : ∀ k, sptMem k (accVarsHOL hh .ln) → sptMem k ctxt := fun k hk => by
                apply hAcc k
                simp only [accVarsHOL, sptMem]
                have hs1 := iff_of_eq (congrFun (accVarsAccHOL hh (accVarsHOL hr (sptInsert hn () (sptListInsert ns .ln)))) k)
                exact hs1.mpr (Or.inl hk)
              have haccR : ∀ k, sptMem k (accVarsHOL hr .ln) → sptMem k ctxt := fun k hk => by
                apply hAcc k
                simp only [accVarsHOL, sptMem]
                have hs1 := iff_of_eq (congrFun (accVarsAccHOL hh (accVarsHOL hr (sptInsert hn () (sptListInsert ns .ln)))) k)
                have hs2 := iff_of_eq (congrFun (accVarsAccHOL hr (sptInsert hn () (sptListInsert ns .ln))) k)
                exact hs1.mpr (Or.inr (hs2.mpr (Or.inl hk)))
              have hhnctx : sptMem hn ctxt := by
                apply hAcc hn
                simp only [accVarsHOL, sptMem]
                have hs1 := iff_of_eq (congrFun (accVarsAccHOL hh (accVarsHOL hr (sptInsert hn () (sptListInsert ns .ln)))) hn)
                have hs2 := iff_of_eq (congrFun (accVarsAccHOL hr (sptInsert hn () (sptListInsert ns .ln))) hn)
                exact hs1.mpr (Or.inr (hs2.mpr (Or.inr (by simp [sptDomain, sptLookup_sptInsert]))))
              have hpush : w0.stack =
                  .stackFrame t.localsSize (sptToAList env1) [] (some (t.handler, lr.1, lr.2)) :: t.stack := by
                have hx := LoopToWord.envToListLNIMPHOL (width := width) t.permute _ _ (Prod.eta _).symm
                simp [w0, WordSemStateFiniteExact.callEnv, WordSemStateFiniteExact.pushEnv,
                  WordSemStateFiniteExact.decClock, whand, hx]
              have hhand : w0.handler = t.stack.length := by
                simp [w0, WordSemStateFiniteExact.callEnv, WordSemStateFiniteExact.pushEnv,
                  WordSemStateFiniteExact.decClock, whand]
              have hdom : sptDomainEqUnion (sptUnion (sptFromAList [])
                  (sptFromAList (sptToAList env1))) env1 (Spt.ln : Spt (WordLocW width)) := by
                intro k
                simp [sptUnion, sptFromAList, sptMem_iff_lookup, sptLookup_sptFromAList_sptToAList, sptLookup]
              cases rp with
              | none => simp at hEval; exact absurd hEval.1.symm hNE
              | some v =>
                cases v with
                | result retvs =>
                  obtain ⟨hSt2, rfl, hstk2, hhd2⟩ := hrcP
                  by_cases hlenR : retvs.length ≠ ns.length
                  · simp [hlenR] at hEval; exact absurd hEval.1.symm hNE
                  simp only [hlenR, ↓reduceIte] at hEval ⊢
                  have hbadR : ¬ ((WordLocW.loc l.1 l.2 : WordLocW width) ≠ .loc l.1 l.2 ∨
                      retvs.length ≠ (ns.map (LoopToWord.findVarHOL ctxt)).length) := by
                    simp [hlenR]
                  simp only [hbadR, ↓reduceIte]
                  let t2' : WordSemStateFiniteExact width C F :=
                    { t2 with
                      locals := sptUnion (sptFromAList []) (sptFromAList (sptToAList env1))
                      stack := t.stack
                      localsSize := t.localsSize
                      handler := t.handler }
                  have hpop : WordSemStateFiniteExact.popEnv t2 = some t2' := by
                    unfold WordSemStateFiniteExact.popEnv
                    rw [hstk2, hpush]
                  rw [hpop]
                  simp only
                  have hdom' : sptDomainEqUnion t2'.locals env1 (Spt.ln : Spt (WordLocW width)) := hdom
                  rw [if_pos hdom']
                  simp only [LoopSemStateFiniteExact.decClock] at hEval ⊢
                  rcases heR : LoopSemStateFiniteExact.evaluate hr
                      (LoopSemStateFiniteExact.setVars ns retvs { st with locals := sptInter s.locals live }) with ⟨rr, sr⟩
                  rw [heR] at hEval
                  have hrrne : rr ≠ some .error := by
                    rintro rfl; simp [LoopSemStateFiniteExact.cutRes] at hEval; exact hNE hEval.1.symm
                  have hStR : loopToWordStateRelHOLExact
                      (LoopSemStateFiniteExact.setVars ns retvs { st with locals := sptInter s.locals live })
                      (WordSemStateFiniteExact.setVars (ns.map (LoopToWord.findVarHOL ctxt)) retvs t2') := by
                    obtain ⟨l2, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11⟩ := hSt2
                    exact ⟨l2, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11⟩
                  have hLocR : LoopToWord.localsRelHOL ctxt
                      (LoopSemStateFiniteExact.setVars ns retvs { st with locals := sptInter s.locals live }).locals
                      (WordSemStateFiniteExact.setVars (ns.map (LoopToWord.findVarHOL ctxt)) retvs t2').locals := by
                    have h := LoopToWord.localsRelHOLAlistInsertToAList ctxt ns retvs
                      (sptInter s.locals live) env1 ⟨hlr, hnsctx⟩
                    simpa [t2', WordSemStateFiniteExact.setVars, LoopSemStateFiniteExact.setVars, sptUnion, sptFromAList] using h
                  have h0R : sptLookup 0 (WordSemStateFiniteExact.setVars (ns.map (LoopToWord.findVarHOL ctxt)) retvs t2').locals = some retv := by
                    have h0n : 0 ∉ ns.map (LoopToWord.findVarHOL ctxt) := by
                      intro hm
                      obtain ⟨k, hk, hfk⟩ := List.mem_map.mp hm
                      exact LoopToWord.findVarHOL_ne_zero ctxt s.locals t.locals k ⟨hnsctx k hk, hLocals⟩ hfk
                    simp only [WordSemStateFiniteExact.setVars, t2']
                    rw [LoopSemStateFiniteExact.sptLookup_sptAlistInsert_not_mem 0 _ _ _ h0n]
                    simpa [sptUnion, sptFromAList, sptLookup_sptFromAList_sptToAList] using h0e
                  have hbudR := ih' hr
                    (LoopSemStateFiniteExact.setVars ns retvs { st with locals := sptInter s.locals live })
                    rr sr
                    (WordSemStateFiniteExact.setVars (ns.map (LoopToWord.findVarHOL ctxt)) retvs t2')
                    ctxt retv lh (Prod.Lex.left _ _ (by simp [LoopSemStateFiniteExact.setVars]; exact hstclk))
                    ⟨heR, hrrne, hStR, hLocR, h0R, hgd, hWord, haccR⟩
                  rw [hcompR] at hbudR
                  rw [hbudP, hbudR]
                  simp only [LoopSemStateFiniteExact.decClock]
                | exception exn =>
                  obtain ⟨hSt2, _, hjmp⟩ := hrcP
                  have hj : WordSemStateFiniteExact.jumpExc { t2 with stack := w0.stack, handler := w0.handler } =
                      some ({ t2 with
                        locals := sptUnion (sptFromAList []) (sptFromAList (sptToAList env1))
                        stack := t.stack
                        localsSize := t.localsSize
                        handler := t.handler }, lr.1, lr.2) := by
                    unfold WordSemStateFiniteExact.jumpExc
                    simp only [hpush, hhand]
                    rw [if_pos (by simp)]
                    have hfull : wordSemLastN (t.stack.length + 1)
                        (.stackFrame t.localsSize (sptToAList env1) [] (some (t.handler, lr.1, lr.2)) :: t.stack) =
                        .stackFrame t.localsSize (sptToAList env1) [] (some (t.handler, lr.1, lr.2)) :: t.stack := by
                      simp only [wordSemLastN, List.reverse_cons]
                      rw [List.take_of_length_le (by simp)]; simp
                    rw [hfull]
                  obtain ⟨rfl, ht2eq⟩ := hjmp _ _ _ hj
                  have ht2loc : t2.locals = sptUnion (sptFromAList []) (sptFromAList (sptToAList env1)) := by
                    rw [← ht2eq]
                  simp only [ne_eq, not_true_eq_false, ↓reduceIte]
                  rw [ht2loc, if_pos hdom]
                  simp only [LoopSemStateFiniteExact.decClock] at hEval ⊢
                  rcases heH : LoopSemStateFiniteExact.evaluate hh
                      (LoopSemStateFiniteExact.setVar hn exn { st with locals := sptInter s.locals live }) with ⟨rh, sh⟩
                  rw [heH] at hEval
                  have hrhne : rh ≠ some .error := by
                    rintro rfl; simp [LoopSemStateFiniteExact.cutRes] at hEval; exact hNE hEval.1.symm
                  have hStH : loopToWordStateRelHOLExact
                      (LoopSemStateFiniteExact.setVar hn exn { st with locals := sptInter s.locals live })
                      (WordSemStateFiniteExact.setVar (LoopToWord.findVarHOL ctxt hn) exn t2) := by
                    obtain ⟨l2, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11⟩ := hSt2
                    exact ⟨l2, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11⟩
                  have hLocH : LoopToWord.localsRelHOL ctxt
                      (LoopSemStateFiniteExact.setVar hn exn { st with locals := sptInter s.locals live }).locals
                      (WordSemStateFiniteExact.setVar (LoopToWord.findVarHOL ctxt hn) exn t2).locals := by
                    have h := LoopToWord.localsRelHOLAlistInsertToAList ctxt [hn] [exn]
                      (sptInter s.locals live) env1 ⟨hlr, fun k hk => by simp at hk; subst hk; exact hhnctx⟩
                    simpa [WordSemStateFiniteExact.setVar, LoopSemStateFiniteExact.setVar,
                      ht2loc, sptUnion, sptFromAList, LoopSemStateFiniteExact.sptAlistInsert] using h
                  have h0H : sptLookup 0 (WordSemStateFiniteExact.setVar (LoopToWord.findVarHOL ctxt hn) exn t2).locals =
                      some retv := by
                    have hne0 := LoopToWord.findVarHOL_ne_zero ctxt s.locals t.locals hn ⟨hhnctx, hLocals⟩
                    simp only [WordSemStateFiniteExact.setVar, sptLookup_sptInsert, hne0.symm, ↓reduceIte, ht2loc]
                    simpa [sptUnion, sptFromAList, sptLookup_sptFromAList_sptToAList] using h0e
                  have hbudH := ih' hh
                    (LoopSemStateFiniteExact.setVar hn exn { st with locals := sptInter s.locals live })
                    rh sh (WordSemStateFiniteExact.setVar (LoopToWord.findVarHOL ctxt hn) exn t2)
                    ctxt retv (l.1, l.2 + 1)
                    (Prod.Lex.left _ _ (by simp [LoopSemStateFiniteExact.setVar]; exact hstclk))
                    ⟨heH, hrhne, hStH, hLocH, h0H, hgd, hWord, haccH⟩
                  rw [hcompH] at hbudH
                  rw [hbudP, hbudH]
                  simp only [LoopSemStateFiniteExact.decClock]
                | timeOut => rw [hrcP]; simp [hbudP]
                | finalFfi _ => rw [hrcP]; simp [hbudP]
                | «break» _ | «continue» _ => simp at hEval; exact absurd hEval.1.symm hNE
                | error => exact absurd rfl hrpne

/-- Entry-call version of `loopToWord_rvBudget_eq`, matching `FrontEnd.loopToWord_runStep`. -/
theorem loopToWord_entry_rvBudget (Sc Sl Sr : Nat)
    (s : LoopSemStateFiniteExact width F) (t : WordSemStateFiniteExact width C F) (start : Nat)
    (hsr : loopToWordStateRelHOLExact s t) (hemp : sptIsEmpty s.locals = true)
    (hdim : goodDimindex width) (hret : sptLookup 0 t.locals = some (WordLocW.loc 1 0))
    (k : Nat) (r : Option (LoopSemStateFiniteExact.LoopResultExact width))
    (s1 : LoopSemStateFiniteExact width F)
    (hev : LoopSemStateFiniteExact.evaluate (.call none (some start) [] none : HolLoopProg width)
      { s with clock := k } = (r, s1)) (hne : r ≠ some .error) :
    wordRvBudget Sc Sl Sr (.call none (some start) [0] none : WordLangProgHOL (BitVec width))
        { t with clock := k } =
      loopRvBudget Sc Sl Sr (.call none (some start) [] none : HolLoopProg width)
        { s with clock := k } := by
  have hloc : s.locals = .ln := by cases h : s.locals <;> simp_all [sptIsEmpty]
  have hlocals : LoopToWord.localsRelHOL (makeCtxtHOL 2 [] .ln)
      ({ s with clock := k } : LoopSemStateFiniteExact width F).locals
      ({ t with clock := k } : WordSemStateFiniteExact width C F).locals := by
    show LoopToWord.localsRelHOL _ s.locals t.locals
    rw [hloc]
    exact LoopToWord.localsRelHOLMkCtxtLn 2 [] _ ⟨by decide, by decide⟩
  have h := loopToWord_rvBudget_eq Sc Sl Sr (.call none (some start) [] none)
    { s with clock := k } r s1 { t with clock := k } (makeCtxtHOL 2 [] .ln)
    (WordLocW.loc 1 0) (0, 0)
    ⟨hev, hne, loopToWordStateRelWithClockHOLExact s t k hsr, hlocals, hret, hdim,
      by simp [wordSemIsWordLoc], by intro x hx; simp [accVarsHOL, sptMem, sptDomain] at hx⟩
  simpa [LoopToWord.compHOL] using h

end LoopToWord

end InitECandidate.Solver.RvBound
