import InitECandidate.Solver.RvBound.StackPassesNamesAlloc
import InitECandidate.Solver.Compiler.StackPasses

/-!
# `stackRvBudget` preservation for `stack_remove` and `stack_rawcall`, and composed stack chain

* `stackRvBudget_stackRemove`: under `okP X` and `CodeOk X` (for non-error, non-timeout runs),
  `stackRvBudget Sc Sl Sr (StackRemove.comp j off k p) { t with clock := extra + t.clock } ≤
    stackRvBudget Sc Sl Sr p s + Sc * Remove.extraR r`.
  Every clock-free leaf (including `StackAlloc`, `StackFree`, `StackLoad`, `StackStore`, etc.)
  is handled uniformly in 3 lines by `stackRvBudget_le_mul_clock`!
* `stackRvBudget_stackRawCall`: for non-error, non-timeout runs,
  `stackRvBudget Sc Sl Sr (StackRawCall.comp info p) { t with clock := ck + t.clock } ≤
    stackRvBudget Sc Sl Sr p s` (and same for `compTop`): the `.tick` inserted by the greater-frame
  tail-call optimization has `stackRvBudget = 0`, so `stack_rawcall` adds **zero** RV cost!
* `stackChain_entry_rvBounded`: composes all 4 passes at Flapjack's `full_make_init`:
  a non-error, non-timeout entry call from the `word_to_stack` state `s` at clock `k` is matched
  by procedure `0` from `s3` at clock `k + e + 1` with
  `stackRvBudget Sc Sl Sr (.call none (.inl 0) none) { s3 with clock := k + e + 1 } ≤
    stackRvBudget Sc Sl Sr (.call none (.inl initGlobalsLocation) none) { s with clock := k } +
    Sc + Sc * Remove.extraR res`.
-/

set_option autoImplicit false

namespace InitECandidate.Solver.RvBound

open Flapjack Flapjack.Compiler.Backend.StackLang Flapjack.StackSemEvaluate
open Flapjack.StackSemStateOps Flapjack.StackSemControl Flapjack.StackSemMeasure
open Flapjack.StackSemExpressions Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Backend Flapjack.Compiler.Backend.StackProps
open Flapjack.Compiler.Backend.StackProps.EvaluateAddClock
open InitECandidate.Solver.Compiler.StackPasses

section
variable {C F : Type}

/-! ## `stack_remove` -/

theorem stackRvBudget_stackRemove (Sc Sl Sr : Nat)
    (hSl : Sl + 2 ≤ Sc) (hSr : Sr ≤ Sc) (h1 : 1 ≤ Sc) (X : List Nat)
    (p : HolProg 64) (s : StackSemStateFiniteExact 64 C F)
    (r : Option (StackSemResult 64)) (post t : StackSemStateFiniteExact 64 C F)
    (k : Nat) (off : BitVec 64 × BitVec 64) (j : Bool)
    (hev : evaluate (p, s) = (r, post)) (hne : r ≠ some .error) (hnt : r ≠ some .timeOut)
    (rel : StackRemove.stateRelHOL j off k s t)
    (hbnd : StackProps.regBound p k) (hno : okP X p = true) (hcode : CodeOk X s)
    (ck : Nat) (postT : StackSemStateFiniteExact 64 C F)
    (htev : evaluate (StackRemove.comp j off k p, { t with clock := ck + t.clock }) = (r, postT)) :
    stackRvBudget Sc Sl Sr (StackRemove.comp j off k p) { t with clock := ck + t.clock } ≤
      stackRvBudget Sc Sl Sr p s + Sc * Remove.extraR r := by
  induction hmm : stackSemMeasure p s using
      (WellFounded.prod_lex Nat.lt_wfRel.wf Nat.lt_wfRel.wf).induction
      generalizing p s r post t ck postT with
  | _ mm ih =>
  subst hmm
  have ih' : ∀ q u rq postu tu cku postTu, LexNat (stackSemMeasure q u) (stackSemMeasure p s) →
      evaluate (q, u) = (rq, postu) → rq ≠ some .error → rq ≠ some .timeOut →
      StackRemove.stateRelHOL j off k u tu → StackProps.regBound q k →
      okP X q = true → CodeOk X u →
      evaluate (StackRemove.comp j off k q, { tu with clock := cku + tu.clock }) = (rq, postTu) →
      stackRvBudget Sc Sl Sr (StackRemove.comp j off k q) { tu with clock := cku + tu.clock } ≤
        stackRvBudget Sc Sl Sr q u + Sc * Remove.extraR rq :=
    fun q u rq postu tu cku postTu hlt h1' h2' h3' h4' h5' h6' h7' h8' =>
      ih _ hlt q u rq postu tu h1' h2' h3' h4' h5' h6' h7' cku postTu h8' rfl
  -- Generic handler for clock-free leaves (including StackAlloc, StackFree, StackLoad, etc.)
  have leafClockFree : post.clock = s.clock →
      stackRvBudget Sc Sl Sr (StackRemove.comp j off k p) { t with clock := ck + t.clock } ≤
        stackRvBudget Sc Sl Sr p s + Sc * Remove.extraR r := by
    intro hclkEq
    obtain ⟨ck0, postT0, hck0, htev0, -, hclk0⟩ :=
      Remove.compCorrect_bounded X p s r post t k off j ⟨hev, hne, rel, hbnd⟩ hno hcode
    have hind := stackRvBudget_clock_indep Sc Sl Sr (StackRemove.comp j off k p) t
      (ck + t.clock) (ck0 + t.clock) r r postT postT0 htev hnt htev0 hnt
    rw [hind]
    have hmul := stackRvBudget_le_mul_clock Sc Sl Sr hSl hSr h1
      (StackRemove.comp j off k p) { t with clock := ck0 + t.clock } r postT0 htev0 hne hnt
    dsimp only at hmul
    have htclk : t.clock = s.clock := Remove.stateRelHOL_clock rel
    have hdiff : ck0 + t.clock - postT0.clock ≤ Remove.extraR r := by omega
    have hmul2 : Sc * (ck0 + t.clock - postT0.clock) ≤ Sc * Remove.extraR r :=
      Nat.mul_le_mul_left Sc hdiff
    omega
  cases p with
  | seq c1 c2 =>
    simp only [okP_seq, Bool.and_eq_true] at hno
    obtain ⟨hb1, hb2⟩ := hbnd
    rw [evaluate_seq, StackSemEvaluateClock.fixClockEvaluate] at hev
    rcases he1 : evaluate (c1, s) with ⟨r1, s1⟩
    rw [he1] at hev
    have hr1ne : r1 ≠ some .error := by
      cases r1 with
      | none => simp
      | some v => simp only [Prod.mk.injEq] at hev; rw [hev.1]; exact hne
    have hr1nt : r1 ≠ some .timeOut := by
      cases r1 with
      | none => simp
      | some v => simp only [Prod.mk.injEq] at hev; rw [hev.1]; exact hnt
    obtain ⟨ck1, t1, hck1, htev1, hpost1, hclk1⟩ :=
      Remove.compCorrect_bounded X c1 s r1 s1 t k off j ⟨he1, hr1ne, rel, hb1⟩ hno.1 hcode
    cases r1 with
    | some v =>
      simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
      have hseqEv : evaluate (StackRemove.comp j off k (.seq c1 c2), { t with clock := ck1 + t.clock }) =
          (some v, t1) := by
        simp only [StackRemove.comp]
        rw [evaluate_seq, StackSemEvaluateClock.fixClockEvaluate, htev1]
      rw [stackRvBudget_clock_indep Sc Sl Sr _ t (ck + t.clock) (ck1 + t.clock)
        (some v) (some v) postT t1 htev hnt hseqEv hnt]
      simp only [StackRemove.comp]
      conv_lhs => rw [stackRvBudget]
      conv_rhs => rw [stackRvBudget]
      simp only [he1, htev1]
      exact ih' c1 s (some v) s1 t ck1 t1 (Prod.Lex.right _ (seq_first_size_lt _ _))
        he1 hr1ne hr1nt rel hb1 hno.1 hcode htev1
    | none =>
      have hrel1 : StackRemove.stateRelHOL j off k s1 t1 := hpost1
      have hcode1 : CodeOk X s1 := codeOk_evaluate he1 hcode
      obtain ⟨ck2, t2, hck2, htev2, -, -⟩ :=
        Remove.compCorrect_bounded X c2 s1 r post t1 k off j ⟨hev, hne, hrel1, hb2⟩ hno.2 hcode1
      have hck1z : ck1 = 0 := by simp [Remove.extraR] at hck1; omega
      subst hck1z
      have hadd1 := StackProps.evaluateAddClock ck2
        (StackRemove.comp j off k c1) { t with clock := 0 + t.clock } none t1 ⟨htev1, by simp⟩
      have hadd1' : evaluate (StackRemove.comp j off k c1, { t with clock := ck2 + t.clock }) =
          (none, { t1 with clock := ck2 + t1.clock }) := by
        simpa only [Nat.zero_add, Nat.add_zero, Nat.add_comm] using hadd1
      have hseqEv : evaluate (StackRemove.comp j off k (.seq c1 c2), { t with clock := ck2 + t.clock }) =
          (r, t2) := by
        simp only [StackRemove.comp]
        rw [evaluate_seq, StackSemEvaluateClock.fixClockEvaluate, hadd1']
        exact htev2
      rw [stackRvBudget_clock_indep Sc Sl Sr _ t (ck + t.clock) (ck2 + t.clock)
        r r postT t2 htev hnt hseqEv hnt]
      simp only [StackRemove.comp]
      conv_lhs => rw [stackRvBudget]
      conv_rhs => rw [stackRvBudget]
      simp only [he1, hadd1']
      have hb1' := ih' c1 s none s1 t ck2 { t1 with clock := ck2 + t1.clock }
        (Prod.Lex.right _ (seq_first_size_lt _ _)) he1 (by simp) (by simp) rel hb1 hno.1 hcode hadd1'
      have hsc1 := StackSemEvaluateClock.evaluateClock _ _ _ _ he1
      have hlt2 : LexNat (stackSemMeasure c2 s1) (stackSemMeasure (.seq c1 c2) s) :=
        lexNat_of_le_of_size_lt hsc1 (seq_second_size_lt _ _)
      have hb2' := ih' c2 s1 r post t1 ck2 t2 hlt2 hev hne hnt hrel1 hb2 hno.2 hcode1 htev2
      simp only [Remove.extraR, Nat.mul_zero, Nat.add_zero] at hb1'
      omega
  | ite cmp r1 ri c1 c2 =>
    simp only [okP_ite, Bool.and_eq_true] at hno
    obtain ⟨hbr1, hbri, hbc1, hbc2⟩ := hbnd
    rw [evaluate_ite] at hev
    simp only [StackRemove.comp] at htev ⊢
    rw [evaluate_ite] at htev
    have hr1eq := StackRemove.RelationLaws.stateRelGetVar j off k r1 s t ⟨rel, hbr1⟩
    have hrieq : getVarImm (HolRegImm.toWordRegImm ri) { t with clock := ck + t.clock } =
        getVarImm (HolRegImm.toWordRegImm ri) s := by
      cases ri with
      | imm w => rfl
      | reg r2 =>
        exact (StackRemove.RelationLaws.stateRelGetVar j off k r2 s t ⟨rel, hbri⟩).symm
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    have hg1 : getVar r1 { t with clock := ck + t.clock } = getVar r1 s := hr1eq.symm
    rw [hg1, hrieq] at htev ⊢
    cases hx : getVar r1 s with
    | none => simp [hx] at hev; exact absurd hev.1.symm hne
    | some vx =>
      cases hy : getVarImm (HolRegImm.toWordRegImm ri) s with
      | none => simp [hx, hy] at hev; exact absurd hev.1.symm hne
      | some vy =>
        simp only [hx, hy] at hev htev ⊢
        cases hc : wordSemWordCmp cmp vx vy with
        | none => simp [hc] at hev; exact absurd hev.1.symm hne
        | some b =>
          cases b with
          | true =>
            simp only [hc] at hev htev ⊢
            exact ih' c1 s r post t ck postT (Prod.Lex.right _ (if_first_size_lt (width := 64) _ _ _ _ _))
              hev hne hnt rel hbc1 hno.1 hcode htev
          | false =>
            simp only [hc] at hev htev ⊢
            exact ih' c2 s r post t ck postT (Prod.Lex.right _ (if_second_size_lt (width := 64) _ _ _ _ _))
              hev hne hnt rel hbc2 hno.2 hcode htev
  | loop body =>
    simp only [okP_loop] at hno
    rw [evaluate_loop, StackSemEvaluateClock.fixClockEvaluate] at hev
    rcases he1 : evaluate (body, s) with ⟨r1, s1⟩
    rw [he1] at hev
    have hr1ne : r1 ≠ some .error := by
      rintro rfl; simp [contLoop, StackSemControl.exitLoop] at hev; exact hne hev.1.symm
    have hr1nt : r1 ≠ some .timeOut := by
      rintro rfl; simp [contLoop, StackSemControl.exitLoop] at hev; exact hnt hev.1.symm
    obtain ⟨ck1, t1, hck1, htev1, hpost1, hclk1⟩ :=
      Remove.compCorrect_bounded X body s r1 s1 t k off j ⟨he1, hr1ne, rel, hbnd⟩ hno hcode
    by_cases hcont : contLoop r1 = true
    · simp only [hcont, ↓reduceIte] at hev
      by_cases h0 : s1.clock = 0
      · rw [if_pos h0] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
      · rw [if_neg h0] at hev
        have hck1z : ck1 = 0 := by
          rcases r1 with _ | ⟨_ | _ | _ | _ | _ | _ | _ | _⟩ <;> simp [contLoop] at hcont
          all_goals (simp [Remove.extraR] at hck1; omega)
        subst hck1z
        have hrel1 : StackRemove.stateRelHOL j off k s1 t1 := by
          rcases r1 with _ | ⟨_ | _ | _ | _ | _ | _ | _ | _⟩ <;> simp [contLoop] at hcont
          all_goals exact hpost1
        have hcode1 : CodeOk X (decClock s1) := by
          have := codeOk_evaluate he1 hcode; exact this
        obtain ⟨ck2, t2, hck2, htev2, -, -⟩ :=
          Remove.compCorrect_bounded X (.loop body) (decClock s1) r post (decClock t1) k off j
            ⟨hev, hne, StackRemove.RelationLaws.stateRelDecClock j off k s1 t1 hrel1,
              hbnd⟩ hno hcode1
        have hadd1 := StackProps.evaluateAddClock ck2
          (StackRemove.comp j off k body) { t with clock := 0 + t.clock } r1 t1 ⟨htev1, hr1nt⟩
        have hadd1' : evaluate (StackRemove.comp j off k body, { t with clock := ck2 + t.clock }) =
            (r1, { t1 with clock := ck2 + t1.clock }) := by
          simpa only [Nat.zero_add, Nat.add_zero, Nat.add_comm] using hadd1
        have ht1clk : t1.clock = s1.clock := Remove.stateRelHOL_clock hrel1
        have hnz : ck2 + t1.clock ≠ 0 := by omega
        have hdecEq : decClock { t1 with clock := ck2 + t1.clock } =
            { decClock t1 with clock := ck2 + (decClock t1).clock } := by
          simp only [decClock]; congr 1; omega
        have hloopEv : evaluate (StackRemove.comp j off k (.loop body), { t with clock := ck2 + t.clock }) =
            (r, t2) := by
          simp only [StackRemove.comp] at htev2 ⊢
          rw [evaluate_loop, StackSemEvaluateClock.fixClockEvaluate, hadd1']
          dsimp only
          simp only [hcont, ↓reduceIte, hnz, hdecEq]
          exact htev2
        rw [stackRvBudget_clock_indep Sc Sl Sr _ t (ck + t.clock) (ck2 + t.clock)
          r r postT t2 htev hnt hloopEv hnt]
        simp only [StackRemove.comp]
        conv_lhs => rw [stackRvBudget]
        conv_rhs => rw [stackRvBudget]
        simp only [he1, hadd1', hcont, ↓reduceIte, h0, hnz, ↓reduceDIte, hdecEq]
        have hb1 := ih' body s r1 s1 t ck2 { t1 with clock := ck2 + t1.clock }
          (Prod.Lex.right _ (loop_body_size_lt _)) he1 hr1ne hr1nt rel hbnd hno hcode hadd1'
        have hsc1 := StackSemEvaluateClock.evaluateClock _ _ _ _ he1
        have hb2 := ih' (.loop body) (decClock s1) r post (decClock t1) ck2 t2
          (Prod.Lex.left _ _ (by simp [decClock]; omega)) hev hne hnt
          (StackRemove.RelationLaws.stateRelDecClock j off k s1 t1 hrel1)
          hbnd hno hcode1 htev2
        simp only [StackRemove.comp] at hb2
        have hex1 : Remove.extraR r1 = 0 := by
          rcases r1 with _ | ⟨_ | _ | _ | _ | _ | _ | _ | _⟩ <;> simp [contLoop] at hcont
          all_goals rfl
        rw [hex1, Nat.mul_zero, Nat.add_zero] at hb1
        omega
    · simp only [hcont, Bool.false_eq_true, ↓reduceIte, Prod.mk.injEq] at hev
      obtain ⟨rfl, rfl⟩ := hev
      have hloopEv : evaluate (StackRemove.comp j off k (.loop body), { t with clock := ck1 + t.clock }) =
          (StackSemControl.exitLoop r1, t1) := by
        simp only [StackRemove.comp]
        rw [evaluate_loop, StackSemEvaluateClock.fixClockEvaluate, htev1]
        simp only [hcont, Bool.false_eq_true, ↓reduceIte]
      rw [stackRvBudget_clock_indep Sc Sl Sr _ t (ck + t.clock) (ck1 + t.clock)
        (StackSemControl.exitLoop r1) (StackSemControl.exitLoop r1) postT t1 htev hnt hloopEv hnt]
      simp only [StackRemove.comp]
      conv_lhs => rw [stackRvBudget]
      conv_rhs => rw [stackRvBudget]
      simp only [he1, htev1, hcont, Bool.false_eq_true, ↓reduceIte]
      have hb1 := ih' body s r1 s1 t ck1 t1 (Prod.Lex.right _ (loop_body_size_lt _))
        he1 hr1ne hr1nt rel hbnd hno hcode htev1
      have hexEq : Remove.extraR r1 = Remove.extraR (StackSemControl.exitLoop r1) := by
        rcases r1 with _ | ⟨_ | _ | m | m | _ | _ | _ | _⟩
        all_goals try rfl
        all_goals (cases m <;> rfl)
      rw [hexEq] at hb1
      exact hb1
  | jumpLower r1 r2 dest =>
    have hdest : dest ∉ X := Remove.notMem_of_contains (by simpa [okP_jumpLower] using hno)
    obtain ⟨hbr1, hbr2⟩ := hbnd
    rw [evaluate_jumpLower] at hev
    simp only [StackRemove.comp] at htev ⊢
    rw [evaluate_jumpLower] at htev
    have hr1eq := (StackRemove.RelationLaws.stateRelGetVar j off k r1 s t ⟨rel, hbr1⟩).symm
    have hr2eq := (StackRemove.RelationLaws.stateRelGetVar j off k r2 s t ⟨rel, hbr2⟩).symm
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    have hg1 : getVar r1 { t with clock := ck + t.clock } = getVar r1 s := hr1eq
    have hg2 : getVar r2 { t with clock := ck + t.clock } = getVar r2 s := hr2eq
    rw [hg1, hg2] at htev ⊢
    cases hx : getVar r1 s with
    | none => simp [hx] at hev; exact absurd hev.1.symm hne
    | some vx =>
      cases hy : getVar r2 s with
      | none => cases vx <;> (simp [hx, hy] at hev; exact absurd hev.1.symm hne)
      | some vy =>
        simp only [hx, hy] at hev htev ⊢
        cases vx with
        | loc _ _ => cases vy <;> (simp at hev; exact absurd hev.1.symm hne)
        | word wx =>
          cases vy with
          | loc _ _ => simp at hev; exact absurd hev.1.symm hne
          | word wy =>
            simp only at hev htev ⊢
            by_cases hlow : wordCmpHOL .lower wx wy = true
            · simp only [hlow, ↓reduceIte] at hev htev ⊢
              cases hf : findCode (.inl dest) s.regs s.code with
              | none => simp [hf] at hev; exact absurd hev.1.symm hne
              | some prog =>
                have hlook : sptLookup dest s.code = some prog := hf
                obtain ⟨htlook, hpbnd⟩ := StackRemove.FindCode.codeLookup j off k dest
                  s t prog rel hlook
                have hft : findCode (.inl dest) { t with clock := ck + t.clock }.regs
                    { t with clock := ck + t.clock }.code = some (StackRemove.comp j off k prog) := htlook
                simp only [hf, hft] at hev htev ⊢
                by_cases h0 : s.clock = 0
                · rw [if_pos h0] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
                · have htclk : t.clock = s.clock := Remove.stateRelHOL_clock rel
                  have hnz : ck + t.clock ≠ 0 := by omega
                  rw [if_neg h0] at hev
                  rw [if_neg hnz] at htev
                  rw [dif_neg hnz, dif_neg h0]
                  rcases h2 : evaluate (prog, decClock s) with ⟨r2, s2⟩
                  rw [h2] at hev
                  split_ifs at hev with hbad
                  · exact absurd (Prod.mk.inj hev).1.symm hne
                  · simp only [Prod.mk.injEq] at hev; obtain ⟨hrEq, hsEq⟩ := hev
                    rw [hrEq, hsEq] at h2
                    have hdecEq : decClock { t with clock := ck + t.clock } =
                        { decClock t with clock := ck + (decClock t).clock } := by
                      simp only [decClock]; congr 1; omega
                    rw [hdecEq] at htev ⊢
                    rcases ht2 : evaluate (StackRemove.comp j off k prog,
                        { decClock t with clock := ck + (decClock t).clock }) with ⟨rt2, st2⟩
                    rw [ht2] at htev
                    have hrt2 : rt2 = r := by
                      split_ifs at htev
                      · exact absurd (Prod.mk.inj htev).1.symm hne
                      · exact (Prod.mk.inj htev).1
                    subst rt2
                    have hb2 := ih' prog (decClock s) r post (decClock t) ck st2
                      (Prod.Lex.left _ _ (by simp [decClock]; omega)) h2 hne hnt
                      (StackRemove.RelationLaws.stateRelDecClock j off k s t rel)
                      hpbnd (hcode.1 dest prog hdest hlook) hcode ht2
                    dsimp only at hb2 ⊢; omega
            · simp only [hlow, Bool.false_eq_true, ↓reduceIte]; exact Nat.zero_le _
  | rawCall dest =>
    have hdest : dest ∉ X := Remove.notMem_of_contains (by simpa [okP_rawCall] using hno)
    rw [evaluate_rawCall] at hev
    simp only [StackRemove.comp] at htev ⊢
    rw [evaluate_rawCall] at htev
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    cases hlook : sptLookup dest s.code with
    | none => simp [hlook] at hev; exact absurd hev.1.symm hne
    | some prog =>
      obtain ⟨htlook, hpbnd⟩ := StackRemove.FindCode.codeLookup j off k dest
        s t prog rel hlook
      simp only [hlook, htlook] at hev htev ⊢
      cases prog with
      | seq p1 body =>
        simp only [StackRemove.comp, destSeq] at hev htev ⊢
        have hnoP := hcode.1 dest (.seq p1 body) hdest hlook
        simp only [okP_seq, Bool.and_eq_true] at hnoP
        by_cases h0 : s.clock = 0
        · rw [if_pos h0] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
        · have htclk : t.clock = s.clock := Remove.stateRelHOL_clock rel
          have hnz : ck + t.clock ≠ 0 := by omega
          rw [if_neg h0] at hev; rw [if_neg hnz] at htev; rw [dif_neg hnz, dif_neg h0]
          rcases h2 : evaluate (body, decClock s) with ⟨r2, s2⟩
          rw [h2] at hev
          split_ifs at hev with hbad
          · exact absurd (Prod.mk.inj hev).1.symm hne
          · simp only [Prod.mk.injEq] at hev; obtain ⟨hrEq, hsEq⟩ := hev; rw [hrEq, hsEq] at h2
            have hdecEq : decClock { t with clock := ck + t.clock } =
                { decClock t with clock := ck + (decClock t).clock } := by
              simp only [decClock]; congr 1; omega
            rw [hdecEq] at htev ⊢
            rcases ht2 : evaluate (StackRemove.comp j off k body,
                { decClock t with clock := ck + (decClock t).clock }) with ⟨rt2, st2⟩
            rw [ht2] at htev
            have hrt2 : rt2 = r := by
              split_ifs at htev
              · exact absurd (Prod.mk.inj htev).1.symm hne
              · exact (Prod.mk.inj htev).1
            subst rt2
            have hb2 := ih' body (decClock s) r post (decClock t) ck st2
              (Prod.Lex.left _ _ (by simp [decClock]; omega)) h2 hne hnt
              (StackRemove.RelationLaws.stateRelDecClock j off k s t rel)
              hpbnd.2 hnoP.2 hcode ht2
            dsimp only at hb2 ⊢; omega
      | _ => simp only [destSeq] at hev; exact absurd (Prod.mk.inj hev).1.symm hne
  | call ret dest handler =>
    have ⟨hdOk, hnoR, hnoH⟩ := okP_call hno
    obtain ⟨d, rfl, hdNotMem⟩ := destOk_inl hdOk
    rw [evaluate_call] at hev
    rcases ret with _ | ⟨rp, link, l1, l2⟩
    · rcases handler with _ | ⟨h, hl1, hl2⟩
      · simp only [StackRemove.comp] at htev ⊢
        rw [evaluate_call] at htev
        conv_lhs => rw [stackRvBudget]
        conv_rhs => rw [stackRvBudget]
        cases hf : findCode (.inl d) s.regs s.code with
        | none => simp [hf] at hev; exact absurd hev.1.symm hne
        | some prog =>
          have hlook : sptLookup d s.code = some prog := hf
          obtain ⟨htlook, hpbnd⟩ := StackRemove.FindCode.codeLookup j off k d
            s t prog rel hlook
          have hft : findCode (.inl d) { t with clock := ck + t.clock }.regs
              { t with clock := ck + t.clock }.code = some (StackRemove.comp j off k prog) := htlook
          simp only [hf, hft] at hev htev ⊢
          by_cases h0 : s.clock = 0
          · rw [if_pos h0] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
          · have htclk : t.clock = s.clock := Remove.stateRelHOL_clock rel
            have hnz : ck + t.clock ≠ 0 := by omega
            rw [if_neg h0, StackSemEvaluateClock.fixClockEvaluate] at hev
            rw [if_neg hnz, StackSemEvaluateClock.fixClockEvaluate] at htev
            rw [dif_neg hnz, dif_neg h0]
            rcases h2 : evaluate (prog, decClock s) with ⟨r2, s2⟩
            rw [h2] at hev
            split_ifs at hev with hbad
            · exact absurd (Prod.mk.inj hev).1.symm hne
            · simp only [Prod.mk.injEq] at hev; obtain ⟨hrEq, hsEq⟩ := hev; rw [hrEq, hsEq] at h2
              have hdecEq : decClock { t with clock := ck + t.clock } =
                  { decClock t with clock := ck + (decClock t).clock } := by
                simp only [decClock]; congr 1; omega
              rw [hdecEq] at htev ⊢
              rcases ht2 : evaluate (StackRemove.comp j off k prog,
                  { decClock t with clock := ck + (decClock t).clock }) with ⟨rt2, st2⟩
              rw [ht2] at htev
              have hrt2 : rt2 = r := by
                split_ifs at htev
                · exact absurd (Prod.mk.inj htev).1.symm hne
                · exact (Prod.mk.inj htev).1
              subst rt2
              have hb2 := ih' prog (decClock s) r post (decClock t) ck st2
                (Prod.Lex.left _ _ (by simp [decClock]; omega)) h2 hne hnt
                (StackRemove.RelationLaws.stateRelDecClock j off k s t rel)
                hpbnd (hcode.1 d prog hdNotMem hlook) hcode ht2
              dsimp only at hb2 ⊢; omega
      · cases hf : findCode (.inl d) s.regs s.code <;> simp [hf] at hev <;> exact absurd hev.1.symm hne
    · cases hf : findCode (.inl d) (s.regs.eraseEq link) s.code with
      | none => simp [hf] at hev; exact absurd hev.1.symm hne
      | some prog =>
        have hlook : sptLookup d s.code = some prog := hf
        obtain ⟨htlook, hpbnd⟩ := StackRemove.FindCode.codeLookup j off k d
          s t prog rel hlook
        by_cases h0 : s.clock = 0
        · simp only [hf, h0, ↓reduceIte] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
        · simp only [hf, h0, ↓reduceIte, StackSemEvaluateClock.fixClockEvaluate] at hev
          have hlinkB : link < k := by
            rcases handler with _ | ⟨h, hl1, hl2⟩ <;>
              (simp only [StackProps.regBound] at hbnd; exact hbnd.2.2.1)
          have hrbnd : StackProps.regBound rp k := by
            rcases handler with _ | ⟨h, hl1, hl2⟩ <;>
              (simp only [StackProps.regBound] at hbnd; exact hbnd.2.1)
          let s1 := decClock (setVar link (.loc l1 l2) s)
          let t1 := decClock (setVar link (.loc l1 l2) t)
          have hrel1 : StackRemove.stateRelHOL j off k s1 t1 :=
            StackRemove.CompCorrect.CallReturnNone.entryRelation j off k link l1 l2 s t rel hlinkB
          rcases h2 : evaluate (prog, s1) with ⟨r2, s2⟩
          rw [h2] at hev
          have hr2ne : r2 ≠ some .error := by
            rintro rfl; simp only [Prod.mk.injEq] at hev; exact hne hev.1.symm
          have hr2nt : r2 ≠ some .timeOut := by
            rintro rfl; simp only [Prod.mk.injEq] at hev; exact hnt hev.1.symm
          have hcode1 : CodeOk X s1 := hcode
          obtain ⟨ck2, t2, hck2, htev2, hpost2, -⟩ :=
            Remove.compCorrect_bounded X prog s1 r2 s2 t1 k off j ⟨h2, hr2ne, hrel1, hpbnd⟩
              (hcode.1 d prog hdNotMem hlook) hcode1
          have htclk : t.clock = s.clock := Remove.stateRelHOL_clock rel
          have hs2lt : s2.clock < s.clock :=
            Nat.lt_of_le_of_lt (StackSemEvaluateClock.evaluateClock _ _ _ _ h2)
              (by simp [s1, decClock, setVar]; omega)
          have hdecSet : ∀ c, decClock (setVar link (.loc l1 l2) { t with clock := c + t.clock }) =
              { t1 with clock := c + t1.clock } := by
            intro c; simp only [t1, decClock, setVar]; congr 1; omega
          rcases r2 with _ | v
          · exact absurd (Prod.mk.inj hev).1.symm hne
          · cases v with
            | result x =>
              simp only at hev
              split_ifs at hev with hx
              · exact absurd (Prod.mk.inj hev).1.symm hne
              · have hck2z : ck2 = 0 := by simp [Remove.extraR] at hck2; omega
                subst hck2z
                have hrel2 : StackRemove.stateRelHOL j off k s2 t2 := hpost2
                have hcode2 : CodeOk X s2 := codeOk_evaluate h2 hcode1
                obtain ⟨ck3, t3, hck3, htev3, -, -⟩ :=
                  Remove.compCorrect_bounded X rp s2 r post t2 k off j ⟨hev, hne, hrel2, hrbnd⟩
                    (hnoR rp link l1 l2 rfl) hcode2
                have hadd2 := StackProps.evaluateAddClock ck3
                  (StackRemove.comp j off k prog) { t1 with clock := 0 + t1.clock }
                  (some (.result x)) t2 ⟨htev2, by simp⟩
                have hadd2' : evaluate (StackRemove.comp j off k prog, { t1 with clock := ck3 + t1.clock }) =
                    (some (.result x), { t2 with clock := ck3 + t2.clock }) := by
                  simpa only [Nat.zero_add, Nat.add_zero, Nat.add_comm] using hadd2
                have hnz3 : ck3 + t.clock ≠ 0 := by omega
                have hcallEv : evaluate (StackRemove.comp j off k
                    (.call (some (rp, link, l1, l2)) (.inl d) handler),
                    { t with clock := ck3 + t.clock }) = (r, t3) := by
                  rcases handler with _ | ⟨h, hl1, hl2⟩ <;>
                    (simp only [StackRemove.comp]; rw [evaluate_call];
                     simp only [findCode, htlook, hnz3, ↓reduceIte, StackSemEvaluateClock.fixClockEvaluate];
                     rw [hdecSet ck3, hadd2']; simp only [hx, ↓reduceIte]; exact htev3)
                rw [stackRvBudget_clock_indep Sc Sl Sr _ t (ck + t.clock) (ck3 + t.clock)
                  r r postT t3 htev hnt hcallEv hnt]
                have hb2 := ih' prog s1 (some (.result x)) s2 t1 ck3 { t2 with clock := ck3 + t2.clock }
                  (Prod.Lex.left _ _ (by simp [s1, decClock, setVar]; omega))
                  h2 (by simp) (by simp) hrel1 hpbnd (hcode.1 d prog hdNotMem hlook) hcode1 hadd2'
                have hb3 := ih' rp s2 r post t2 ck3 t3 (Prod.Lex.left _ _ hs2lt)
                  hev hne hnt hrel2 hrbnd (hnoR rp link l1 l2 rfl) hcode2 htev3
                simp only [Remove.extraR, Nat.mul_zero, Nat.add_zero] at hb2
                rcases handler with _ | ⟨h, hl1, hl2⟩ <;>
                  (simp only [StackRemove.comp]; (conv_lhs => rw [stackRvBudget]);
                   (conv_rhs => rw [stackRvBudget]);
                   simp only [findCode, hlook, htlook, h0, hnz3, ↓reduceDIte];
                   dsimp only [s1] at h2 hb2;
                   rw [hdecSet ck3, hadd2', h2]; dsimp only; simp only [hx, ↓reduceIte]; omega)
            | exception x =>
              rcases handler with _ | ⟨h, hl1, hl2⟩
              · simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
                have hnz2 : ck2 + t.clock ≠ 0 := by omega
                have hcallEv : evaluate (StackRemove.comp j off k
                    (.call (some (rp, link, l1, l2)) (.inl d) none),
                    { t with clock := ck2 + t.clock }) = (some (.exception x), t2) := by
                  simp only [StackRemove.comp]; rw [evaluate_call]
                  simp only [findCode, htlook, hnz2, ↓reduceIte,
                    StackSemEvaluateClock.fixClockEvaluate]
                  rw [hdecSet ck2, htev2]
                rw [stackRvBudget_clock_indep Sc Sl Sr _ t (ck + t.clock) (ck2 + t.clock)
                  (some (.exception x)) (some (.exception x)) postT t2 htev hnt hcallEv hnt]
                have hb2 := ih' prog s1 (some (.exception x)) s2 t1 ck2 t2
                  (Prod.Lex.left _ _ (by simp [s1, decClock, setVar]; omega))
                  h2 (by simp) (by simp) hrel1 hpbnd (hcode.1 d prog hdNotMem hlook) hcode1 htev2
                simp only [StackRemove.comp]; conv_lhs => rw [stackRvBudget]
                conv_rhs => rw [stackRvBudget]
                simp only [findCode, hlook, htlook, h0, hnz2, ↓reduceDIte]
                dsimp only [s1] at h2 hb2; rw [hdecSet ck2, htev2, h2]; dsimp only; omega
              · simp only at hev
                split_ifs at hev with hx
                · exact absurd (Prod.mk.inj hev).1.symm hne
                · have hck2z : ck2 = 0 := by simp [Remove.extraR] at hck2; omega
                  subst hck2z
                  have hrel2 : StackRemove.stateRelHOL j off k s2 t2 := hpost2
                  have hcode2 : CodeOk X s2 := codeOk_evaluate h2 hcode1
                  have hhbnd : StackProps.regBound h k := by
                    simp only [StackProps.regBound] at hbnd; exact hbnd.2.2.2
                  obtain ⟨ck3, t3, hck3, htev3, -, -⟩ :=
                    Remove.compCorrect_bounded X h s2 r post t2 k off j ⟨hev, hne, hrel2, hhbnd⟩
                      (hnoH h hl1 hl2 rfl) hcode2
                  have hadd2 := StackProps.evaluateAddClock ck3
                    (StackRemove.comp j off k prog) { t1 with clock := 0 + t1.clock }
                    (some (.exception x)) t2 ⟨htev2, by simp⟩
                  have hadd2' : evaluate (StackRemove.comp j off k prog, { t1 with clock := ck3 + t1.clock }) =
                      (some (.exception x), { t2 with clock := ck3 + t2.clock }) := by
                    simpa only [Nat.zero_add, Nat.add_zero, Nat.add_comm] using hadd2
                  have hnz3 : ck3 + t.clock ≠ 0 := by omega
                  have hcallEv : evaluate (StackRemove.comp j off k
                      (.call (some (rp, link, l1, l2)) (.inl d) (some (h, hl1, hl2))),
                      { t with clock := ck3 + t.clock }) = (r, t3) := by
                    simp only [StackRemove.comp]; rw [evaluate_call]
                    simp only [findCode, htlook, hnz3, ↓reduceIte,
                      StackSemEvaluateClock.fixClockEvaluate]
                    rw [hdecSet ck3, hadd2']; simp only [hx, ↓reduceIte]; exact htev3
                  rw [stackRvBudget_clock_indep Sc Sl Sr _ t (ck + t.clock) (ck3 + t.clock)
                    r r postT t3 htev hnt hcallEv hnt]
                  have hb2 := ih' prog s1 (some (.exception x)) s2 t1 ck3 { t2 with clock := ck3 + t2.clock }
                    (Prod.Lex.left _ _ (by simp [s1, decClock, setVar]; omega))
                    h2 (by simp) (by simp) hrel1 hpbnd (hcode.1 d prog hdNotMem hlook) hcode1 hadd2'
                  have hb3 := ih' h s2 r post t2 ck3 t3 (Prod.Lex.left _ _ hs2lt)
                    hev hne hnt hrel2 hhbnd (hnoH h hl1 hl2 rfl) hcode2 htev3
                  simp only [Remove.extraR, Nat.mul_zero, Nat.add_zero] at hb2
                  simp only [StackRemove.comp]; conv_lhs => rw [stackRvBudget]
                  conv_rhs => rw [stackRvBudget]
                  simp only [findCode, hlook, htlook, h0, hnz3, ↓reduceDIte]
                  dsimp only [s1] at h2 hb2; rw [hdecSet ck3, hadd2', h2]; dsimp only
                  simp only [hx, ↓reduceIte]; omega
            | halt w =>
              simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
              have hnz2 : ck2 + t.clock ≠ 0 := by omega
              have hcallEv : evaluate (StackRemove.comp j off k
                  (.call (some (rp, link, l1, l2)) (.inl d) handler),
                  { t with clock := ck2 + t.clock }) = (some (.halt w), t2) := by
                rcases handler with _ | ⟨h, hl1, hl2⟩ <;>
                  (simp only [StackRemove.comp]; rw [evaluate_call];
                   simp only [findCode, htlook, hnz2, ↓reduceIte,
                     StackSemEvaluateClock.fixClockEvaluate];
                   rw [hdecSet ck2, htev2])
              rw [stackRvBudget_clock_indep Sc Sl Sr _ t (ck + t.clock) (ck2 + t.clock)
                (some (.halt w)) (some (.halt w)) postT t2 htev hnt hcallEv hnt]
              have hb2 := ih' prog s1 (some (.halt w)) s2 t1 ck2 t2
                (Prod.Lex.left _ _ (by simp [s1, decClock, setVar]; omega))
                h2 (by simp) (by simp) hrel1 hpbnd (hcode.1 d prog hdNotMem hlook) hcode1 htev2
              rcases handler with _ | ⟨h, hl1, hl2⟩ <;>
                (simp only [StackRemove.comp]; (conv_lhs => rw [stackRvBudget]);
                 (conv_rhs => rw [stackRvBudget]);
                 simp only [findCode, hlook, htlook, h0, hnz2, ↓reduceDIte];
                 dsimp only [s1] at h2 hb2; rw [hdecSet ck2, htev2, h2]; dsimp only; omega)
            | finalFFI f =>
              simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
              have hnz2 : ck2 + t.clock ≠ 0 := by omega
              have hcallEv : evaluate (StackRemove.comp j off k
                  (.call (some (rp, link, l1, l2)) (.inl d) handler),
                  { t with clock := ck2 + t.clock }) = (some (.finalFFI f), t2) := by
                rcases handler with _ | ⟨h, hl1, hl2⟩ <;>
                  (simp only [StackRemove.comp]; rw [evaluate_call];
                   simp only [findCode, htlook, hnz2, ↓reduceIte,
                     StackSemEvaluateClock.fixClockEvaluate];
                   rw [hdecSet ck2, htev2])
              rw [stackRvBudget_clock_indep Sc Sl Sr _ t (ck + t.clock) (ck2 + t.clock)
                (some (.finalFFI f)) (some (.finalFFI f)) postT t2 htev hnt hcallEv hnt]
              have hb2 := ih' prog s1 (some (.finalFFI f)) s2 t1 ck2 t2
                (Prod.Lex.left _ _ (by simp [s1, decClock, setVar]; omega))
                h2 (by simp) (by simp) hrel1 hpbnd (hcode.1 d prog hdNotMem hlook) hcode1 htev2
              rcases handler with _ | ⟨h, hl1, hl2⟩ <;>
                (simp only [StackRemove.comp]; (conv_lhs => rw [stackRvBudget]);
                 (conv_rhs => rw [stackRvBudget]);
                 simp only [findCode, hlook, htlook, h0, hnz2, ↓reduceDIte];
                 dsimp only [s1] at h2 hb2; rw [hdecSet ck2, htev2, h2]; dsimp only; omega)
            | timeOut => exact absurd rfl hr2nt
            | _ => exact absurd (Prod.mk.inj hev).1.symm hne
  | tick =>
    simp only [StackRemove.comp, stackRvBudget]; exact Nat.zero_le _
  | shMemOp op reg ad =>
    rcases ad with ⟨a, w⟩
    simp only [StackRemove.comp] at htev ⊢
    rw [evaluate_shMemOp] at hev
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    cases hw : wordExp s (.op .add [.var a, .const w]) with
    | none => simp [hw] at hev; exact absurd hev.1.symm hne
    | some addr =>
      simp only [hw] at hev ⊢
      by_cases h0 : s.clock = 0
      · rw [if_pos h0] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
      · rw [if_neg h0]
        cases wordExp { t with clock := ck + t.clock } (.op .add [.var a, .const w]) with
        | none => dsimp only; omega
        | some _ => dsimp only; split_ifs <;> omega
  | alloc _ => simp at hno
  | storeConsts _ _ _ => simp at hno
  | inst i => exact leafClockFree (clockFree_clock (clockFree_inst i) hev)
  | skip | halt _ | ret _ | raise _ | «break» _ | «continue» _
  | get _ _ | set _ _ | opCurrHeap _ _ _ | ffi _ _ _ _ _ _ | locValue _ _ _
  | install _ _ _ _ _ | codeBufferWrite _ _ | dataBufferWrite _ _
  | stackAlloc _ | stackFree _ | stackLoad _ _ | stackLoadAny _ _
  | stackStore _ _ | stackStoreAny _ _ | stackGetSize _ | stackSetSize _
  | bitmapLoad _ _ =>
    exact leafClockFree (clockFree_clock (clockFree_of_ctor _ rfl) hev)

/-! ## `stack_rawcall` -/

open Flapjack.Compiler.Backend.StackRawCall

theorem stackRvBudget_stackRawCall (Sc Sl Sr : Nat)
    (p : HolProg 64) (s : StackSemStateFiniteExact 64 C F)
    (info : Spt Nat) (r : Option (StackSemResult 64))
    (post t : StackSemStateFiniteExact 64 C F)
    (hev : evaluate (p, s) = (r, post)) (hne : r ≠ some .error) (hnt : r ≠ some .timeOut)
    (rel : StackRawCall.stateRel info s t) :
    (∀ ck postT, evaluate (compTop info p, { t with clock := t.clock + ck }) = (r, postT) →
      stackRvBudget Sc Sl Sr (compTop info p) { t with clock := t.clock + ck } ≤
        stackRvBudget Sc Sl Sr p s) ∧
    (∀ ck postT, evaluate (comp info p, { t with clock := t.clock + ck }) = (r, postT) →
      stackRvBudget Sc Sl Sr (comp info p) { t with clock := t.clock + ck } ≤
        stackRvBudget Sc Sl Sr p s) := by
  induction hmm : stackSemMeasure p s using
      (WellFounded.prod_lex Nat.lt_wfRel.wf Nat.lt_wfRel.wf).induction
      generalizing p s info r post t with
  | _ mm ih =>
  subst hmm
  have ih' : ∀ q u infoq rq postu tu, LexNat (stackSemMeasure q u) (stackSemMeasure p s) →
      evaluate (q, u) = (rq, postu) → rq ≠ some .error → rq ≠ some .timeOut →
      StackRawCall.stateRel infoq u tu →
      (∀ ck postT, evaluate (compTop infoq q, { tu with clock := tu.clock + ck }) = (rq, postT) →
        stackRvBudget Sc Sl Sr (compTop infoq q) { tu with clock := tu.clock + ck } ≤
          stackRvBudget Sc Sl Sr q u) ∧
      (∀ ck postT, evaluate (comp infoq q, { tu with clock := tu.clock + ck }) = (rq, postT) →
        stackRvBudget Sc Sl Sr (comp infoq q) { tu with clock := tu.clock + ck } ≤
          stackRvBudget Sc Sl Sr q u) :=
    fun q u infoq rq postu tu hlt h1' h2' h3' h4' =>
      ih _ hlt q u infoq rq postu tu h1' h2' h3' h4' rfl
  have sameBoth : compTop info p = comp info p →
      (∀ ck postT, evaluate (comp info p, { t with clock := t.clock + ck }) = (r, postT) →
        stackRvBudget Sc Sl Sr (comp info p) { t with clock := t.clock + ck } ≤
          stackRvBudget Sc Sl Sr p s) →
      (∀ ck postT, evaluate (compTop info p, { t with clock := t.clock + ck }) = (r, postT) →
        stackRvBudget Sc Sl Sr (compTop info p) { t with clock := t.clock + ck } ≤
          stackRvBudget Sc Sl Sr p s) ∧
      (∀ ck postT, evaluate (comp info p, { t with clock := t.clock + ck }) = (r, postT) →
        stackRvBudget Sc Sl Sr (comp info p) { t with clock := t.clock + ck } ≤
          stackRvBudget Sc Sl Sr p s) := fun heq h => ⟨by rwa [heq], h⟩
  cases p with
  | seq c1 c2 =>
    -- Standard sequence bound (used for `compTop` and non-optimised `comp`)
    have hstd : ∀ ck postT,
        evaluate (.seq (comp info c1) (comp info c2), { t with clock := t.clock + ck }) = (r, postT) →
        stackRvBudget Sc Sl Sr (.seq (comp info c1) (comp info c2)) { t with clock := t.clock + ck } ≤
          stackRvBudget Sc Sl Sr (.seq c1 c2) s := by
      intro ck postT htev
      rw [evaluate_seq, StackSemEvaluateClock.fixClockEvaluate] at hev
      rcases he1 : evaluate (c1, s) with ⟨r1, s1⟩
      rw [he1] at hev
      have hr1ne : r1 ≠ some .error := by
        cases r1 with
        | none => simp
        | some v => simp only [Prod.mk.injEq] at hev; rw [hev.1]; exact hne
      have hr1nt : r1 ≠ some .timeOut := by
        cases r1 with
        | none => simp
        | some v => simp only [Prod.mk.injEq] at hev; rw [hev.1]; exact hnt
      obtain ⟨-, ck1, t1, sp1, -, hrel1, htev1, hguard1⟩ :=
        RawCall.compCorrect_bounded c1 s t info r1 s1 ⟨he1, hr1ne, rel⟩
      cases r1 with
      | some v =>
        simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
        have hseqEv : evaluate (.seq (comp info c1) (comp info c2), { t with clock := t.clock + ck1 }) =
            (some v, { t1 with stackSpace := sp1 }) := by
          rw [evaluate_seq, StackSemEvaluateClock.fixClockEvaluate, htev1]
        rw [stackRvBudget_clock_indep Sc Sl Sr _ t (t.clock + ck) (t.clock + ck1)
          (some v) (some v) postT _ htev hnt hseqEv hnt]
        conv_lhs => rw [stackRvBudget]
        conv_rhs => rw [stackRvBudget]
        simp only [he1, htev1]
        exact (ih' c1 s info (some v) s1 t (Prod.Lex.right _ (seq_first_size_lt _ _))
          he1 hr1ne hr1nt rel).2 ck1 _ htev1
      | none =>
        have hsp1 : sp1 = t1.stackSpace := hguard1 ⟨by simp, by simp⟩
        rw [hsp1] at htev1
        have hteq : ({ t1 with stackSpace := t1.stackSpace } : StackSemStateFiniteExact 64 C F) = t1 := rfl
        rw [hteq] at htev1
        obtain ⟨-, ck2, t2, sp2, -, -, htev2, -⟩ :=
          RawCall.compCorrect_bounded c2 s1 t1 info r post ⟨hev, hne, hrel1⟩
        have hadd1 := StackProps.evaluateAddClock ck2
          (comp info c1) { t with clock := t.clock + ck1 } none t1 ⟨htev1, by simp⟩
        have hadd1' : evaluate (comp info c1, { t with clock := t.clock + (ck1 + ck2) }) =
            (none, { t1 with clock := t1.clock + ck2 }) := by
          simpa [Nat.add_assoc] using hadd1
        have hseqEv : evaluate (.seq (comp info c1) (comp info c2),
            { t with clock := t.clock + (ck1 + ck2) }) = (r, { t2 with stackSpace := sp2 }) := by
          rw [evaluate_seq, StackSemEvaluateClock.fixClockEvaluate, hadd1']
          exact htev2
        rw [stackRvBudget_clock_indep Sc Sl Sr _ t (t.clock + ck) (t.clock + (ck1 + ck2))
          r r postT _ htev hnt hseqEv hnt]
        conv_lhs => rw [stackRvBudget]
        conv_rhs => rw [stackRvBudget]
        simp only [he1, hadd1']
        have hb1 := (ih' c1 s info none s1 t (Prod.Lex.right _ (seq_first_size_lt _ _))
          he1 (by simp) (by simp) rel).2 (ck1 + ck2) _ hadd1'
        have hsc1 := StackSemEvaluateClock.evaluateClock _ _ _ _ he1
        have hlt2 : LexNat (stackSemMeasure c2 s1) (stackSemMeasure (.seq c1 c2) s) :=
          lexNat_of_le_of_size_lt hsc1 (seq_second_size_lt _ _)
        have hb2 := (ih' c2 s1 info r post t1 hlt2 hev hne hnt hrel1).2 ck2 _ htev2
        omega
    refine ⟨by simpa only [compTop] using hstd, ?_⟩
    intro ck postT htev
    simp only [comp] at htev
    change stackRvBudget Sc Sl Sr (compSeq c1 c2 info (.seq (comp info c1) (comp info c2)))
      { t with clock := t.clock + ck } ≤ _
    by_cases hfb : compSeq c1 c2 info (.seq (comp info c1) (comp info c2)) =
        .seq (comp info c1) (comp info c2)
    · rw [hfb] at htev ⊢; exact hstd ck postT htev
    · obtain ⟨released, dest, rfl, rfl⟩ := compSeqNeqImp c1 c2
        (.seq (comp info c1) (comp info c2)) info hfb
      cases hframe : sptLookup dest info with
      | none => simp [compSeq, destCase, hframe] at hfb
      | some allocated =>
        have hoptEq : compSeq (.stackFree released : HolProg 64) (.call none (.inl dest) none) info
            (.seq (comp info (.stackFree released)) (comp info (.call none (.inl dest) none))) =
            SeqCase.optimizedSeq released allocated dest := by
          simp [compSeq, destCase, hframe, SeqCase.optimizedSeq]
        rw [hoptEq] at htev ⊢
        -- Unpack source execution: stackFree released; call none (inl dest) none
        obtain ⟨code, domain, targetEq, frames, entries⟩ := rel
        have targetSpace : t.stackSpace = s.stackSpace := by rw [targetEq]
        have targetClock : t.clock = s.clock := by rw [targetEq]
        rw [SeqCase.evaluateSeqUnclamped, evaluate_stackFree] at hev
        by_cases enabled : s.useStack = true
        swap
        · have hd : s.useStack = false := by cases h : s.useStack <;> simp_all
          simp only [hd, Bool.not_false, ↓reduceIte, Prod.mk.injEq] at hev
          exact absurd hev.1.symm hne
        rw [if_neg (by simp [enabled])] at hev
        by_cases badBounds : s.stack.length < s.stackSpace + released
        · rw [if_pos badBounds] at hev; simp only [Prod.mk.injEq] at hev; exact absurd hev.1.symm hne
        rw [if_neg badBounds] at hev
        dsimp only at hev
        have shiftedRel := SeqCase.stateRel_setStackSpace info s t
          ⟨code, domain, targetEq, frames, entries⟩ (s.stackSpace + released)
        obtain ⟨body, sourceEntry⟩ := frames dest allocated hframe
        obtain ⟨entryInfo, hrelEntry, targetLookup⟩ := RawCallCase.rawCallEntry info
          { s with stackSpace := s.stackSpace + released }
          { t with stackSpace := s.stackSpace + released } shiftedRel
          dest (.stackAlloc allocated) body sourceEntry
        have targetEntry : sptLookup dest t.code =
            some (.seq (.stackAlloc allocated) (comp entryInfo body)) := by
          simpa only [comp] using targetLookup
        have hcallEv : evaluate (.call none (.inl dest) none,
            { s with stackSpace := s.stackSpace + released }) = (r, post) := hev
        have hsfEv : evaluate (.stackFree released, s) =
            (none, { s with stackSpace := s.stackSpace + released }) := by
          rw [evaluate_stackFree]; simp [enabled, badBounds]
        -- Source budget = budget of call
        have hsrcB : stackRvBudget Sc Sl Sr (.seq (.stackFree released) (.call none (.inl dest) none)) s =
            stackRvBudget Sc Sl Sr (.call none (.inl dest) none)
              { s with stackSpace := s.stackSpace + released } :=
          stackRvBudget_seq_budgetZero_none Sc Sl Sr rfl hsfEv
        rw [hsrcB]
        by_cases h0 : s.clock = 0
        · rw [SeqCase.evaluateCallAlloc dest allocated body { s with stackSpace := s.stackSpace + released } sourceEntry, if_pos h0] at hev
          exact absurd (Prod.mk.inj hev).1.symm hnt
        have hsrcCall := hev
        rw [SeqCase.evaluateCallAlloc dest allocated body { s with stackSpace := s.stackSpace + released } sourceEntry, if_neg h0,
          if_neg (by simp [enabled])] at hsrcCall
        by_cases failure : s.stackSpace + released < allocated
        · rw [if_pos failure] at hsrcCall
          simp only [Prod.mk.injEq] at hsrcCall; obtain ⟨rfl, rfl⟩ := hsrcCall
          have hfailEv := SeqCase.failedOptimization released allocated dest t
            (by simpa [targetEq] using enabled) (by simpa [targetSpace] using failure)
            (by simpa [targetClock] using h0)
          have h0ev : evaluate (SeqCase.optimizedSeq released allocated dest,
              { t with clock := t.clock + 0 }) = (some (.halt (.word (BitVec.ofNat 64 2))),
              emptyEnv (decClock t)) := by simpa using hfailEv
          rw [stackRvBudget_clock_indep Sc Sl Sr _ t (t.clock + ck) (t.clock + 0)
            _ _ postT _ htev hnt h0ev (by simp)]
          -- On stack overflow during `stackAlloc (allocated - released)`, `optimizedSeq` runs `.tick` (0 budget) then stops at `stackAlloc` (budgetZero = true)!
          have hlt : released < allocated := by omega
          have hoptGt : SeqCase.optimizedSeq (width := 64) released allocated dest =
              .seq .tick (.seq (.stackAlloc (allocated - released)) (.rawCall dest)) := by
            simp only [SeqCase.optimizedSeq, show ¬allocated < released by omega,
              show ¬allocated = released by omega, ↓reduceIte]
          rw [hoptGt]
          have htnz : t.clock ≠ 0 := by rw [targetClock]; exact h0
          have htickEv : evaluate (.tick, { t with clock := t.clock + 0 }) = (none, decClock t) := by
            rw [evaluate_tick]; simp [htnz]
          have hsa : evaluate (.stackAlloc (allocated - released), decClock t) =
              (some (.halt (.word (BitVec.ofNat 64 2))), emptyEnv (decClock t)) := by
            rw [evaluate_stackAlloc]
            have hte : t.useStack = true := by simpa [targetEq] using enabled
            have hlt2 : t.stackSpace < allocated - released := by omega
            simp [decClock, hte, hlt2]
          conv_lhs => rw [stackRvBudget]
          simp only [htickEv, stackRvBudget_tick, Nat.zero_add]
          rw [stackRvBudget_seq_budgetZero_some Sc Sl Sr rfl hsa]
          exact Nat.zero_le _
        · -- Successful optimization: `optimizedSeq` runs `.rawCall dest`, which equals calling `dest`!
          have hte : t.useStack = true := by simpa [targetEq] using enabled
          have htb : t.stackSpace + released ≤ t.stack.length := by simpa [targetEq] using (show s.stackSpace + released ≤ s.stack.length by omega)
          have hta : allocated ≤ t.stackSpace + released := by omega
          -- Get target run of `call none (inl dest) none` from shifted state
          obtain ⟨ckC, tPost, spPost, -, -, hcallT, -⟩ :=
            (RawCall.compCorrect_bounded (.call none (.inl dest) none)
              { s with stackSpace := s.stackSpace + released }
              { t with stackSpace := s.stackSpace + released }
              info r post ⟨hcallEv, hne, shiftedRel⟩).1
          -- Source body budget:
          rw [evaluate_call] at hcallEv
          simp only [findCode, sourceEntry, h0, ↓reduceIte, StackSemEvaluateClock.fixClockEvaluate] at hcallEv
          have hallocEv : evaluate (.stackAlloc allocated, decClock { s with stackSpace := s.stackSpace + released }) =
              (none, { decClock { s with stackSpace := s.stackSpace + released } with
                stackSpace := s.stackSpace + released - allocated }) := by
            rw [evaluate_stackAlloc]
            simp [decClock, enabled, failure]
          rw [evaluate_seq, StackSemEvaluateClock.fixClockEvaluate, hallocEv] at hcallEv
          rcases hbEv : evaluate (body, { decClock { s with stackSpace := s.stackSpace + released } with
              stackSpace := s.stackSpace + released - allocated }) with ⟨rb, sb⟩
          simp only [hbEv] at hcallEv
          split_ifs at hcallEv with hbad
          · exact absurd (Prod.mk.inj hcallEv).1.symm hne
          simp only [Prod.mk.injEq] at hcallEv; obtain ⟨hreq, hpeq⟩ := hcallEv
          rw [hreq, hpeq] at hbEv
          have hsrcB2 : stackRvBudget Sc Sl Sr (.call none (.inl dest) none)
              { s with stackSpace := s.stackSpace + released } =
              callDestWeight Sc Sr (.inl dest) +
                stackRvBudget Sc Sl Sr body { decClock { s with stackSpace := s.stackSpace + released } with
                  stackSpace := s.stackSpace + released - allocated } := by
            rw [stackRvBudget]; simp only [findCode, sourceEntry, h0, ↓reduceDIte]
            rw [stackRvBudget_seq_budgetZero_none Sc Sl Sr rfl hallocEv]
          rw [hsrcB2]
          have htnz : t.clock ≠ 0 := by rw [targetClock]; exact h0
          -- Transport `optimizedSeq` to `rawCall dest` via `successfulOptimization`
          have hcallT' : evaluate (.call none (.inl dest) none,
              { { t with clock := t.clock + ckC } with stackSpace := t.stackSpace + released }) =
              (r, { tPost with stackSpace := spPost }) := by
            simpa [compTop, comp, targetSpace] using hcallT
          have htrans := SeqCase.successfulOptimization released allocated dest
            (comp entryInfo body) { t with clock := t.clock + ckC } targetEntry hte htb hta
            (by simp only; rw [targetClock]; omega)
          have hoptEv : evaluate (SeqCase.optimizedSeq released allocated dest,
              { t with clock := t.clock + (ckC + (if released < allocated then 1 else 0)) }) =
              (r, { tPost with stackSpace := spPost }) := by
            have heq : ({ { t with clock := t.clock + ckC } with
                clock := ({ t with clock := t.clock + ckC }).clock +
                  (if released < allocated then 1 else 0) } : StackSemStateFiniteExact 64 C F) =
                { t with clock := t.clock + (ckC + (if released < allocated then 1 else 0)) } := by
              simp [Nat.add_assoc]
            rw [← heq, htrans, hcallT']
          rw [stackRvBudget_clock_indep Sc Sl Sr _ t (t.clock + ck)
            (t.clock + (ckC + (if released < allocated then 1 else 0))) r r postT _ htev hnt hoptEv hnt]
          -- Compute `stackRvBudget` of `optimizedSeq` directly!
          let sBody := { decClock { s with stackSpace := s.stackSpace + released } with
            stackSpace := s.stackSpace + released - allocated }
          let tBody := { decClock { t with stackSpace := t.stackSpace + released } with
            stackSpace := t.stackSpace + released - allocated }
          have hrelBody : StackRawCall.stateRel entryInfo sBody tBody := by
            have h1 := SeqCase.stateRel_setStackSpace entryInfo
              { s with stackSpace := s.stackSpace + released }
              { t with stackSpace := s.stackSpace + released } hrelEntry
              (s.stackSpace + released - allocated)
            have h2 := LoopCase.stateRel_decClock entryInfo _ _ h1
            simpa only [sBody, tBody, decClock, targetSpace] using h2
          -- Evaluate `comp entryInfo body` from `{ tBody with clock := tBody.clock + ckC }`
          have htBodyEv : evaluate (comp entryInfo body, { tBody with clock := tBody.clock + ckC }) =
              (r, { tPost with stackSpace := spPost }) := by
            have hcallT2 := hcallT'
            rw [evaluate_call] at hcallT2
            have hnzC : t.clock + ckC ≠ 0 := by omega
            simp only [findCode, targetEntry, hnzC, ↓reduceIte,
              StackSemEvaluateClock.fixClockEvaluate] at hcallT2
            have htaEv : evaluate (.stackAlloc allocated,
                decClock { { t with clock := t.clock + ckC } with
                  stackSpace := t.stackSpace + released }) =
                (none, { tBody with clock := tBody.clock + ckC }) := by
              rw [evaluate_stackAlloc]
              simp only [decClock, hte, Bool.not_true, Bool.false_eq_true, ↓reduceIte,
                show ¬t.stackSpace + released < allocated by omega]
              congr 1; simp only [tBody, decClock, hte]; congr 1; omega
            rw [evaluate_seq, StackSemEvaluateClock.fixClockEvaluate, htaEv] at hcallT2
            rcases hce : evaluate (comp entryInfo body, { tBody with clock := tBody.clock + ckC }) with ⟨rc, sc⟩
            simp only [hce] at hcallT2
            split_ifs at hcallT2
            · exact absurd (Prod.mk.inj hcallT2).1.symm hne
            · simp only [Prod.mk.injEq] at hcallT2; obtain ⟨rfl, rfl⟩ := hcallT2; rfl
          have hbodyB := (ih' body sBody entryInfo r post tBody
            (Prod.Lex.left _ _ (by simp [sBody, decClock]; omega)) hbEv hne hnt hrelBody).2
            ckC _ htBodyEv
          -- Unfold `optimizedSeq` in all 3 branches (`released = allocated`, `allocated < released`, `released < allocated`)
          have hrawEv : ∀ (st : StackSemStateFiniteExact 64 C F),
              st.code = t.code → st.clock = t.clock + ckC →
              decClock st = { tBody with clock := tBody.clock + ckC } →
              stackRvBudget Sc Sl Sr (.rawCall dest) st =
                callDestWeight Sc Sr (.inl dest) +
                  stackRvBudget Sc Sl Sr (comp entryInfo body) { tBody with clock := tBody.clock + ckC } := by
            intro st hcd hcl hdec
            rw [stackRvBudget, hcd, targetEntry]
            simp only [destSeq, show st.clock ≠ 0 by omega, ↓reduceDIte, hdec]
          by_cases heqRA : released = allocated
          · have hopt1 : SeqCase.optimizedSeq (width := 64) released allocated dest = .rawCall dest := by
              simp [SeqCase.optimizedSeq, heqRA]
            have hif : (if released < allocated then 1 else 0) = 0 := by
              rw [if_neg (by omega)]
            rw [hopt1, hif, Nat.add_zero]
            rw [hrawEv { t with clock := t.clock + ckC } rfl rfl (by
              simp only [tBody, decClock]; congr 1 <;> omega)]
            exact Nat.add_le_add_left hbodyB _
          · by_cases hltAR : allocated < released
            · have hopt2 : SeqCase.optimizedSeq (width := 64) released allocated dest =
                  .seq (.stackFree (released - allocated)) (.rawCall dest) := by
                simp [SeqCase.optimizedSeq, show ¬allocated = released by omega, hltAR]
              have hif : (if released < allocated then 1 else 0) = 0 := by
                rw [if_neg (by omega)]
              rw [hopt2, hif, Nat.add_zero]
              have hsfT : evaluate (.stackFree (released - allocated), { t with clock := t.clock + ckC }) =
                  (none, { t with stackSpace := t.stackSpace + (released - allocated), clock := t.clock + ckC }) := by
                rw [evaluate_stackFree]
                simp [hte, show ¬t.stack.length < t.stackSpace + (released - allocated) by omega]
              rw [stackRvBudget_seq_budgetZero_none Sc Sl Sr rfl hsfT]
              rw [hrawEv { t with stackSpace := t.stackSpace + (released - allocated), clock := t.clock + ckC } rfl rfl (by
                simp only [tBody, decClock]; congr 1 <;> omega)]
              exact Nat.add_le_add_left hbodyB _
            · have hltRA : released < allocated := by omega
              have hopt3 : SeqCase.optimizedSeq (width := 64) released allocated dest =
                  .seq .tick (.seq (.stackAlloc (allocated - released)) (.rawCall dest)) := by
                simp [SeqCase.optimizedSeq, show ¬allocated = released by omega, hltAR]
              have hif : (if released < allocated then 1 else 0) = 1 := by
                rw [if_pos hltRA]
              rw [hopt3, hif]
              have htickT : evaluate (.tick, { t with clock := t.clock + (ckC + 1) }) =
                  (none, { t with clock := t.clock + ckC }) := by
                rw [evaluate_tick]
                simp only [show t.clock + (ckC + 1) ≠ 0 by omega, ↓reduceIte, decClock]
                rfl
              have hsaT : evaluate (.stackAlloc (allocated - released),
                    { t with clock := t.clock + ckC }) =
                  (none, { t with stackSpace := t.stackSpace - (allocated - released), clock := t.clock + ckC }) := by
                rw [evaluate_stackAlloc]
                simp [hte, show ¬t.stackSpace < allocated - released by omega]
              conv_lhs => rw [stackRvBudget]
              simp only [htickT, stackRvBudget_tick, Nat.zero_add]
              rw [stackRvBudget_seq_budgetZero_none Sc Sl Sr rfl hsaT]
              rw [hrawEv { t with stackSpace := t.stackSpace - (allocated - released), clock := t.clock + ckC } rfl rfl (by
                simp only [tBody, decClock]; congr 1 <;> omega)]
              exact Nat.add_le_add_left hbodyB _
  | ite cmp r1 ri c1 c2 =>
    refine sameBoth rfl ?_
    intro ck postT htev
    rw [evaluate_ite] at hev
    simp only [comp] at htev ⊢
    rw [evaluate_ite] at htev
    obtain ⟨_, _, htEq, _, _⟩ := id rel
    have hg1 : getVar r1 { t with clock := t.clock + ck } = getVar r1 s := by
      simp [getVar, htEq]
    have hg2 : StackSemStateOps.getVarImm (HolRegImm.toWordRegImm ri) { t with clock := t.clock + ck } =
        StackSemStateOps.getVarImm (HolRegImm.toWordRegImm ri) s := by
      cases ri <;> simp [StackSemStateOps.getVarImm, getVar, htEq]
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    rw [hg1, hg2] at htev ⊢
    cases hx : getVar r1 s with
    | none => simp [hx] at hev; exact absurd hev.1.symm hne
    | some vx =>
      cases hy : StackSemStateOps.getVarImm (HolRegImm.toWordRegImm ri) s with
      | none => simp [hx, hy] at hev; exact absurd hev.1.symm hne
      | some vy =>
        simp only [hx, hy] at hev htev ⊢
        cases hc : wordSemWordCmp cmp vx vy with
        | none => simp [hc] at hev; exact absurd hev.1.symm hne
        | some b =>
          cases b with
          | true =>
            simp only [hc] at hev htev ⊢
            exact (ih' c1 s info r post t (Prod.Lex.right _ (if_first_size_lt (width := 64) _ _ _ _ _))
              hev hne hnt rel).2 ck postT htev
          | false =>
            simp only [hc] at hev htev ⊢
            exact (ih' c2 s info r post t (Prod.Lex.right _ (if_second_size_lt (width := 64) _ _ _ _ _))
              hev hne hnt rel).2 ck postT htev
  | loop body =>
    refine sameBoth rfl ?_
    intro ck postT htev
    rw [evaluate_loop, StackSemEvaluateClock.fixClockEvaluate] at hev
    rcases he1 : evaluate (body, s) with ⟨r1, s1⟩
    rw [he1] at hev
    have hr1ne : r1 ≠ some .error := by
      rintro rfl; simp [contLoop, StackSemControl.exitLoop] at hev; exact hne hev.1.symm
    have hr1nt : r1 ≠ some .timeOut := by
      rintro rfl; simp [contLoop, StackSemControl.exitLoop] at hev; exact hnt hev.1.symm
    obtain ⟨-, ck1, t1, sp1, -, hrel1, htev1, hguard1⟩ :=
      RawCall.compCorrect_bounded body s t info r1 s1 ⟨he1, hr1ne, rel⟩
    by_cases hcont : contLoop r1 = true
    · simp only [hcont, ↓reduceIte] at hev
      by_cases h0 : s1.clock = 0
      · rw [if_pos h0] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
      · rw [if_neg h0] at hev
        have hsp1 : sp1 = t1.stackSpace := hguard1 ⟨hr1nt, by
          rcases r1 with _ | ⟨_ | _ | _ | _ | _ | _ | _ | _⟩ <;> simp [contLoop] at hcont <;> simp⟩
        rw [hsp1] at htev1
        have hteq : ({ t1 with stackSpace := t1.stackSpace } : StackSemStateFiniteExact 64 C F) = t1 := rfl
        rw [hteq] at htev1
        obtain ⟨-, ck2, t2, sp2, -, -, htev2, -⟩ :=
          RawCall.compCorrect_bounded (.loop body) (decClock s1) (decClock t1) info r post
            ⟨hev, hne, LoopCase.stateRel_decClock info s1 t1 hrel1⟩
        have hadd1 := StackProps.evaluateAddClock ck2
          (comp info body) { t with clock := t.clock + ck1 } r1 t1 ⟨htev1, hr1nt⟩
        have hadd1' : evaluate (comp info body, { t with clock := t.clock + (ck1 + ck2) }) =
            (r1, { t1 with clock := t1.clock + ck2 }) := by simpa [Nat.add_assoc] using hadd1
        have ht1clk : t1.clock = s1.clock := LoopCase.stateRel_clock info s1 t1 hrel1
        have hnz : t1.clock + ck2 ≠ 0 := by omega
        have hdecEq : decClock { t1 with clock := t1.clock + ck2 } =
            { decClock t1 with clock := (decClock t1).clock + ck2 } := by
          simp only [decClock]; congr 1; omega
        have hloopEv : evaluate (comp info (.loop body), { t with clock := t.clock + (ck1 + ck2) }) =
            (r, { t2 with stackSpace := sp2 }) := by
          simp only [comp] at htev2 ⊢
          rw [evaluate_loop, StackSemEvaluateClock.fixClockEvaluate, hadd1']
          dsimp only
          simp only [hcont, ↓reduceIte, hnz, hdecEq]
          exact htev2
        rw [stackRvBudget_clock_indep Sc Sl Sr _ t (t.clock + ck) (t.clock + (ck1 + ck2))
          r r postT _ htev hnt hloopEv hnt]
        simp only [comp]
        conv_lhs => rw [stackRvBudget]
        conv_rhs => rw [stackRvBudget]
        simp only [he1, hadd1', hcont, ↓reduceIte, h0, hnz, ↓reduceDIte, hdecEq]
        have hb1 := (ih' body s info r1 s1 t (Prod.Lex.right _ (loop_body_size_lt _))
          he1 hr1ne hr1nt rel).2 (ck1 + ck2) _ hadd1'
        have hsc1 := StackSemEvaluateClock.evaluateClock _ _ _ _ he1
        have hb2 := (ih' (.loop body) (decClock s1) info r post (decClock t1)
          (Prod.Lex.left _ _ (by simp [decClock]; omega)) hev hne hnt
          (LoopCase.stateRel_decClock info s1 t1 hrel1)).2 ck2 _ htev2
        simp only [comp] at hb2
        omega
    · simp only [hcont, Bool.false_eq_true, ↓reduceIte, Prod.mk.injEq] at hev
      obtain ⟨rfl, rfl⟩ := hev
      have hloopEv : evaluate (comp info (.loop body), { t with clock := t.clock + ck1 }) =
          (StackSemControl.exitLoop r1, { t1 with stackSpace := sp1 }) := by
        simp only [comp]
        rw [evaluate_loop, StackSemEvaluateClock.fixClockEvaluate, htev1]
        simp only [hcont, Bool.false_eq_true, ↓reduceIte]
      rw [stackRvBudget_clock_indep Sc Sl Sr _ t (t.clock + ck) (t.clock + ck1)
        (StackSemControl.exitLoop r1) (StackSemControl.exitLoop r1) postT _ htev hnt hloopEv hnt]
      simp only [comp]
      conv_lhs => rw [stackRvBudget]
      conv_rhs => rw [stackRvBudget]
      simp only [he1, htev1, hcont, Bool.false_eq_true, ↓reduceIte]
      exact (ih' body s info r1 s1 t (Prod.Lex.right _ (loop_body_size_lt _))
        he1 hr1ne hr1nt rel).2 ck1 _ htev1
  | jumpLower r1 r2 dest =>
    refine sameBoth rfl ?_
    intro ck postT htev
    rw [evaluate_jumpLower] at hev
    simp only [comp] at htev ⊢
    rw [evaluate_jumpLower] at htev
    obtain ⟨_, _, htEq, _, _⟩ := id rel
    have hg1 : getVar r1 { t with clock := t.clock + ck } = getVar r1 s := by simp [getVar, htEq]
    have hg2 : getVar r2 { t with clock := t.clock + ck } = getVar r2 s := by simp [getVar, htEq]
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    rw [hg1, hg2] at htev ⊢
    cases hx : getVar r1 s with
    | none => simp [hx] at hev; exact absurd hev.1.symm hne
    | some vx =>
      cases hy : getVar r2 s with
      | none => cases vx <;> (simp [hx, hy] at hev; exact absurd hev.1.symm hne)
      | some vy =>
        simp only [hx, hy] at hev htev ⊢
        cases vx with
        | loc _ _ => cases vy <;> (simp at hev; exact absurd hev.1.symm hne)
        | word wx =>
          cases vy with
          | loc _ _ => simp at hev; exact absurd hev.1.symm hne
          | word wy =>
            simp only at hev htev ⊢
            by_cases hlow : wordCmpHOL .lower wx wy = true
            · simp only [hlow, ↓reduceIte] at hev htev ⊢
              cases hf : findCode (.inl dest) s.regs s.code with
              | none => simp [hf] at hev; exact absurd hev.1.symm hne
              | some prog =>
                obtain ⟨eI, hrelE, htlook⟩ := CallCase.callEntry info s t rel (.inl dest) prog hf
                have hft : findCode (.inl dest) { t with clock := t.clock + ck }.regs
                    { t with clock := t.clock + ck }.code = some (compTop eI prog) := htlook
                simp only [hf, hft] at hev htev ⊢
                by_cases h0 : s.clock = 0
                · rw [if_pos h0] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
                · have htclk : t.clock = s.clock := LoopCase.stateRel_clock info s t rel
                  have hnz : t.clock + ck ≠ 0 := by omega
                  rw [if_neg h0] at hev; rw [if_neg hnz] at htev; rw [dif_neg hnz, dif_neg h0]
                  rcases h2 : evaluate (prog, decClock s) with ⟨r2, s2⟩
                  rw [h2] at hev
                  split_ifs at hev with hbad
                  · exact absurd (Prod.mk.inj hev).1.symm hne
                  · simp only [Prod.mk.injEq] at hev; obtain ⟨hrEq, hsEq⟩ := hev
                    rw [hrEq, hsEq] at h2
                    have hdecEq : decClock { t with clock := t.clock + ck } =
                        { decClock t with clock := (decClock t).clock + ck } := by
                      simp only [decClock]; congr 1; omega
                    rw [hdecEq] at htev ⊢
                    rcases ht2 : evaluate (compTop eI prog,
                        { decClock t with clock := (decClock t).clock + ck }) with ⟨rt2, st2⟩
                    rw [ht2] at htev
                    have hrt2 : rt2 = r := by
                      split_ifs at htev
                      · exact absurd (Prod.mk.inj htev).1.symm hne
                      · exact (Prod.mk.inj htev).1
                    subst rt2
                    have hb2 := (ih' prog (decClock s) eI r post (decClock t)
                      (Prod.Lex.left _ _ (by simp [decClock]; omega)) h2 hne hnt
                      (LoopCase.stateRel_decClock eI s t hrelE)).1 ck st2 ht2
                    dsimp only at hb2 ⊢; omega
            · simp only [hlow, Bool.false_eq_true, ↓reduceIte]; exact Nat.zero_le _
  | rawCall dest =>
    refine sameBoth rfl ?_
    intro ck postT htev
    rw [evaluate_rawCall] at hev
    simp only [comp] at htev ⊢
    rw [evaluate_rawCall] at htev
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    cases hlook : sptLookup dest s.code with
    | none => simp [hlook] at hev; exact absurd hev.1.symm hne
    | some prog =>
      cases prog with
      | seq p1 body =>
        obtain ⟨eI, hrelE, htlook⟩ := RawCallCase.rawCallEntry info s t rel dest p1 body hlook
        simp only [hlook, htlook, destSeq] at hev htev ⊢
        by_cases h0 : s.clock = 0
        · rw [if_pos h0] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
        · have htclk : t.clock = s.clock := LoopCase.stateRel_clock info s t rel
          have hnz : t.clock + ck ≠ 0 := by omega
          rw [if_neg h0] at hev; rw [if_neg hnz] at htev; rw [dif_neg hnz, dif_neg h0]
          rcases h2 : evaluate (body, decClock s) with ⟨r2, s2⟩
          rw [h2] at hev
          split_ifs at hev with hbad
          · exact absurd (Prod.mk.inj hev).1.symm hne
          · simp only [Prod.mk.injEq] at hev; obtain ⟨hrEq, hsEq⟩ := hev; rw [hrEq, hsEq] at h2
            have hdecEq : decClock { t with clock := t.clock + ck } =
                { decClock t with clock := (decClock t).clock + ck } := by
              simp only [decClock]; congr 1; omega
            rw [hdecEq] at htev ⊢
            rcases ht2 : evaluate (comp eI body,
                { decClock t with clock := (decClock t).clock + ck }) with ⟨rt2, st2⟩
            rw [ht2] at htev
            have hrt2 : rt2 = r := by
              split_ifs at htev
              · exact absurd (Prod.mk.inj htev).1.symm hne
              · exact (Prod.mk.inj htev).1
            subst rt2
            have hb2 := (ih' body (decClock s) eI r post (decClock t)
              (Prod.Lex.left _ _ (by simp [decClock]; omega)) h2 hne hnt
              (LoopCase.stateRel_decClock eI s t hrelE)).2 ck st2 ht2
            dsimp only at hb2 ⊢; omega
      | _ => simp only [hlook, destSeq] at hev; exact absurd (Prod.mk.inj hev).1.symm hne
  | call ret dest handler =>
    refine sameBoth rfl ?_
    intro ck postT htev
    rw [evaluate_call] at hev
    rcases ret with _ | ⟨rp, link, l1, l2⟩
    · simp only [comp] at htev ⊢
      rw [evaluate_call] at htev
      conv_lhs => rw [stackRvBudget]
      conv_rhs => rw [stackRvBudget]
      cases hf : findCode dest s.regs s.code with
      | none => simp [hf] at hev; exact absurd hev.1.symm hne
      | some prog =>
        obtain ⟨eI, hrelE, htlook⟩ := CallCase.callEntry info s t rel dest prog hf
        have hft : findCode dest { t with clock := t.clock + ck }.regs
            { t with clock := t.clock + ck }.code = some (compTop eI prog) := htlook
        simp only [hf, hft] at hev htev ⊢
        rcases handler with _ | ⟨h, hl1, hl2⟩
        · simp only at hev htev ⊢
          by_cases h0 : s.clock = 0
          · rw [if_pos h0] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
          · have htclk : t.clock = s.clock := LoopCase.stateRel_clock info s t rel
            have hnz : t.clock + ck ≠ 0 := by omega
            rw [if_neg h0, StackSemEvaluateClock.fixClockEvaluate] at hev
            rw [if_neg hnz, StackSemEvaluateClock.fixClockEvaluate] at htev
            rw [dif_neg hnz, dif_neg h0]
            rcases h2 : evaluate (prog, decClock s) with ⟨r2, s2⟩
            rw [h2] at hev
            split_ifs at hev with hbad
            · exact absurd (Prod.mk.inj hev).1.symm hne
            · simp only [Prod.mk.injEq] at hev; obtain ⟨hrEq, hsEq⟩ := hev; rw [hrEq, hsEq] at h2
              have hdecEq : decClock { t with clock := t.clock + ck } =
                  { decClock t with clock := (decClock t).clock + ck } := by
                simp only [decClock]; congr 1; omega
              rw [hdecEq] at htev ⊢
              rcases ht2 : evaluate (compTop eI prog,
                  { decClock t with clock := (decClock t).clock + ck }) with ⟨rt2, st2⟩
              rw [ht2] at htev
              have hrt2 : rt2 = r := by
                split_ifs at htev
                · exact absurd (Prod.mk.inj htev).1.symm hne
                · exact (Prod.mk.inj htev).1
              subst rt2
              have hb2 := (ih' prog (decClock s) eI r post (decClock t)
                (Prod.Lex.left _ _ (by simp [decClock]; omega)) h2 hne hnt
                (LoopCase.stateRel_decClock eI s t hrelE)).1 ck st2 ht2
              dsimp only at hb2 ⊢; omega
        · simp only at hev; exact absurd (Prod.mk.inj hev).1.symm hne
    · cases hf : findCode dest (s.regs.eraseEq link) s.code with
      | none => simp [hf] at hev; exact absurd hev.1.symm hne
      | some prog =>
        obtain ⟨eI, hrelE, htlook⟩ := CallCase.callEntryErased info s t rel dest link prog hf
        by_cases h0 : s.clock = 0
        · simp only [hf, h0, ↓reduceIte] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
        · simp only [hf, h0, ↓reduceIte, StackSemEvaluateClock.fixClockEvaluate] at hev
          let s1 := decClock (setVar link (.loc l1 l2) s)
          let t1 := decClock (setVar link (.loc l1 l2) t)
          have hrel1 : StackRawCall.stateRel eI s1 t1 :=
            LoopCase.stateRel_decClock eI _ _ (CallCase.stateRel_setVar eI s t hrelE link (.loc l1 l2))
          rcases h2 : evaluate (prog, s1) with ⟨r2, s2⟩
          rw [h2] at hev
          have hr2ne : r2 ≠ some .error := by
            rintro rfl; simp only [Prod.mk.injEq] at hev; exact hne hev.1.symm
          have hr2nt : r2 ≠ some .timeOut := by
            rintro rfl; simp only [Prod.mk.injEq] at hev; exact hnt hev.1.symm
          obtain ⟨ck2, t2, sp2, -, hrel2, htev2, hguard2⟩ :=
            (RawCall.compCorrect_bounded prog s1 t1 eI r2 s2 ⟨h2, hr2ne, hrel1⟩).1
          have htclk : t.clock = s.clock := LoopCase.stateRel_clock info s t rel
          have hs2lt : s2.clock < s.clock :=
            Nat.lt_of_le_of_lt (StackSemEvaluateClock.evaluateClock _ _ _ _ h2)
              (by simp [s1, decClock, setVar]; omega)
          have hdecSet : ∀ c, decClock (setVar link (.loc l1 l2) { t with clock := t.clock + c }) =
              { t1 with clock := t1.clock + c } := by
            intro c; simp only [t1, decClock, setVar]; congr 1; omega
          obtain ⟨_, _, _, hframes, _⟩ := id rel
          have hpostFrames := RawCallCase.stateOk_afterEvaluate info prog s1 s2 r2 hframes h2
          rcases r2 with _ | v
          · exact absurd (Prod.mk.inj hev).1.symm hne
          · cases v with
            | result x =>
              simp only at hev
              split_ifs at hev with hx
              · exact absurd (Prod.mk.inj hev).1.symm hne
              · have hsp2 : sp2 = t2.stackSpace := hguard2 ⟨by simp, by simp⟩
                rw [hsp2] at htev2
                have hteq : ({ t2 with stackSpace := t2.stackSpace } : StackSemStateFiniteExact 64 C F) = t2 := rfl
                rw [hteq] at htev2
                have hrel2' := RawCallCase.stateRel_changeInfo eI info s2 t2 hrel2 hpostFrames
                obtain ⟨-, ck3, t3, sp3, -, -, htev3, -⟩ :=
                  RawCall.compCorrect_bounded rp s2 t2 info r post ⟨hev, hne, hrel2'⟩
                have hadd2 := StackProps.evaluateAddClock ck3
                  (compTop eI prog) { t1 with clock := t1.clock + ck2 } (some (.result x)) t2
                  ⟨htev2, by simp⟩
                have hadd2' : evaluate (compTop eI prog, { t1 with clock := t1.clock + (ck2 + ck3) }) =
                    (some (.result x), { t2 with clock := t2.clock + ck3 }) := by
                  simpa [Nat.add_assoc] using hadd2
                have hnz3 : t.clock + (ck2 + ck3) ≠ 0 := by omega
                have hcallEv : evaluate (comp info (.call (some (rp, link, l1, l2)) dest handler),
                    { t with clock := t.clock + (ck2 + ck3) }) = (r, { t3 with stackSpace := sp3 }) := by
                  rcases handler with _ | ⟨h, hl1, hl2⟩ <;>
                    (simp only [comp]; rw [evaluate_call];
                     simp only [htlook, hnz3, ↓reduceIte, StackSemEvaluateClock.fixClockEvaluate];
                     rw [hdecSet (ck2 + ck3), hadd2']; simp only [hx, ↓reduceIte]; exact htev3)
                rw [stackRvBudget_clock_indep Sc Sl Sr _ t (t.clock + ck) (t.clock + (ck2 + ck3))
                  r r postT _ htev hnt hcallEv hnt]
                have hb2 := (ih' prog s1 eI (some (.result x)) s2 t1
                  (Prod.Lex.left _ _ (by simp [s1, decClock, setVar]; omega))
                  h2 (by simp) (by simp) hrel1).1 (ck2 + ck3) _ hadd2'
                have hb3 := (ih' rp s2 info r post t2 (Prod.Lex.left _ _ hs2lt)
                  hev hne hnt hrel2').2 ck3 _ htev3
                rcases handler with _ | ⟨h, hl1, hl2⟩ <;>
                  (simp only [comp]; (conv_lhs => rw [stackRvBudget]); (conv_rhs => rw [stackRvBudget]);
                   simp only [hf, htlook, h0, hnz3, ↓reduceDIte];
                   rw [hdecSet (ck2 + ck3), hadd2']; dsimp only [s1] at h2 hb2;
                   rw [h2]; simp only [hx, ↓reduceIte]; omega)
            | exception x =>
              rcases handler with _ | ⟨h, hl1, hl2⟩
              · simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
                have hnz2 : t.clock + ck2 ≠ 0 := by omega
                have hcallEv : evaluate (comp info (.call (some (rp, link, l1, l2)) dest none),
                    { t with clock := t.clock + ck2 }) = (some (.exception x), { t2 with stackSpace := sp2 }) := by
                  simp only [comp]; rw [evaluate_call]
                  simp only [htlook, hnz2, ↓reduceIte, StackSemEvaluateClock.fixClockEvaluate]
                  rw [hdecSet ck2, htev2]
                rw [stackRvBudget_clock_indep Sc Sl Sr _ t (t.clock + ck) (t.clock + ck2)
                  (some (.exception x)) (some (.exception x)) postT _ htev hnt hcallEv hnt]
                have hb2 := (ih' prog s1 eI (some (.exception x)) s2 t1
                  (Prod.Lex.left _ _ (by simp [s1, decClock, setVar]; omega))
                  h2 (by simp) (by simp) hrel1).1 ck2 _ htev2
                simp only [comp]; conv_lhs => rw [stackRvBudget]
                conv_rhs => rw [stackRvBudget]
                simp only [hf, htlook, h0, hnz2, ↓reduceDIte]
                rw [hdecSet ck2, htev2]; dsimp only [s1] at h2 hb2 ⊢; rw [h2]; dsimp only; omega
              · simp only at hev
                split_ifs at hev with hx
                · exact absurd (Prod.mk.inj hev).1.symm hne
                · have hsp2 : sp2 = t2.stackSpace := hguard2 ⟨by simp, by simp⟩
                  rw [hsp2] at htev2
                  have hteq : ({ t2 with stackSpace := t2.stackSpace } : StackSemStateFiniteExact 64 C F) = t2 := rfl
                  rw [hteq] at htev2
                  have hrel2' := RawCallCase.stateRel_changeInfo eI info s2 t2 hrel2 hpostFrames
                  obtain ⟨-, ck3, t3, sp3, -, -, htev3, -⟩ :=
                    RawCall.compCorrect_bounded h s2 t2 info r post ⟨hev, hne, hrel2'⟩
                  have hadd2 := StackProps.evaluateAddClock ck3
                    (compTop eI prog) { t1 with clock := t1.clock + ck2 } (some (.exception x)) t2
                    ⟨htev2, by simp⟩
                  have hadd2' : evaluate (compTop eI prog, { t1 with clock := t1.clock + (ck2 + ck3) }) =
                      (some (.exception x), { t2 with clock := t2.clock + ck3 }) := by
                    simpa [Nat.add_assoc] using hadd2
                  have hnz3 : t.clock + (ck2 + ck3) ≠ 0 := by omega
                  have hcallEv : evaluate (comp info (.call (some (rp, link, l1, l2)) dest (some (h, hl1, hl2))),
                      { t with clock := t.clock + (ck2 + ck3) }) = (r, { t3 with stackSpace := sp3 }) := by
                    simp only [comp]; rw [evaluate_call]
                    simp only [htlook, hnz3, ↓reduceIte, StackSemEvaluateClock.fixClockEvaluate]
                    rw [hdecSet (ck2 + ck3), hadd2']; simp only [hx, ↓reduceIte]; exact htev3
                  rw [stackRvBudget_clock_indep Sc Sl Sr _ t (t.clock + ck) (t.clock + (ck2 + ck3))
                    r r postT _ htev hnt hcallEv hnt]
                  have hb2 := (ih' prog s1 eI (some (.exception x)) s2 t1
                    (Prod.Lex.left _ _ (by simp [s1, decClock, setVar]; omega))
                    h2 (by simp) (by simp) hrel1).1 (ck2 + ck3) _ hadd2'
                  have hb3 := (ih' h s2 info r post t2 (Prod.Lex.left _ _ hs2lt)
                    hev hne hnt hrel2').2 ck3 _ htev3
                  simp only [comp]; conv_lhs => rw [stackRvBudget]
                  conv_rhs => rw [stackRvBudget]
                  simp only [hf, htlook, h0, hnz3, ↓reduceDIte]
                  rw [hdecSet (ck2 + ck3), hadd2']; dsimp only [s1] at h2 hb2
                  rw [h2]; simp only [hx, ↓reduceIte]; omega
            | halt w =>
              simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
              have hnz2 : t.clock + ck2 ≠ 0 := by omega
              have hcallEv : evaluate (comp info (.call (some (rp, link, l1, l2)) dest handler),
                  { t with clock := t.clock + ck2 }) = (some (.halt w), { t2 with stackSpace := sp2 }) := by
                rcases handler with _ | ⟨h, hl1, hl2⟩ <;>
                  (simp only [comp]; rw [evaluate_call];
                   simp only [htlook, hnz2, ↓reduceIte, StackSemEvaluateClock.fixClockEvaluate];
                   rw [hdecSet ck2, htev2])
              rw [stackRvBudget_clock_indep Sc Sl Sr _ t (t.clock + ck) (t.clock + ck2)
                (some (.halt w)) (some (.halt w)) postT _ htev hnt hcallEv hnt]
              have hb2 := (ih' prog s1 eI (some (.halt w)) s2 t1
                (Prod.Lex.left _ _ (by simp [s1, decClock, setVar]; omega))
                h2 (by simp) (by simp) hrel1).1 ck2 _ htev2
              rcases handler with _ | ⟨h, hl1, hl2⟩ <;>
                (simp only [comp]; (conv_lhs => rw [stackRvBudget]); (conv_rhs => rw [stackRvBudget]);
                 simp only [hf, htlook, h0, hnz2, ↓reduceDIte];
                 rw [hdecSet ck2, htev2]; dsimp only [s1] at h2 hb2 ⊢; rw [h2]; dsimp only; omega)
            | finalFFI f =>
              simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
              have hnz2 : t.clock + ck2 ≠ 0 := by omega
              have hcallEv : evaluate (comp info (.call (some (rp, link, l1, l2)) dest handler),
                  { t with clock := t.clock + ck2 }) = (some (.finalFFI f), { t2 with stackSpace := sp2 }) := by
                rcases handler with _ | ⟨h, hl1, hl2⟩ <;>
                  (simp only [comp]; rw [evaluate_call];
                   simp only [htlook, hnz2, ↓reduceIte, StackSemEvaluateClock.fixClockEvaluate];
                   rw [hdecSet ck2, htev2])
              rw [stackRvBudget_clock_indep Sc Sl Sr _ t (t.clock + ck) (t.clock + ck2)
                (some (.finalFFI f)) (some (.finalFFI f)) postT _ htev hnt hcallEv hnt]
              have hb2 := (ih' prog s1 eI (some (.finalFFI f)) s2 t1
                (Prod.Lex.left _ _ (by simp [s1, decClock, setVar]; omega))
                h2 (by simp) (by simp) hrel1).1 ck2 _ htev2
              rcases handler with _ | ⟨h, hl1, hl2⟩ <;>
                (simp only [comp]; (conv_lhs => rw [stackRvBudget]); (conv_rhs => rw [stackRvBudget]);
                 simp only [hf, htlook, h0, hnz2, ↓reduceDIte];
                 rw [hdecSet ck2, htev2]; dsimp only [s1] at h2 hb2 ⊢; rw [h2]; dsimp only; omega)
            | timeOut => exact absurd rfl hr2nt
            | _ => exact absurd (Prod.mk.inj hev).1.symm hne
  | shMemOp op reg ad =>
    refine sameBoth rfl ?_
    intro ck postT htev
    rcases ad with ⟨a, w⟩
    simp only [comp] at htev ⊢
    rw [evaluate_shMemOp] at hev
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    cases hw : wordExp s (.op .add [.var a, .const w]) with
    | none => simp [hw] at hev; exact absurd hev.1.symm hne
    | some addr =>
      simp only [hw] at hev ⊢
      by_cases h0 : s.clock = 0
      · rw [if_pos h0] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
      · rw [if_neg h0]
        cases wordExp { t with clock := t.clock + ck } (.op .add [.var a, .const w]) with
        | none => dsimp only; omega
        | some _ => dsimp only; split_ifs <;> omega
  | _ =>
    refine sameBoth rfl ?_
    intro ck postT htev
    simp only [comp, stackRvBudget]; exact Nat.zero_le _

/-! ## Composed 4-pass stack chain at `fullMakeInit` -/

open Flapjack.Compiler.Backend.StackToLab.Proofs
open Flapjack.Compiler.Backend.StackToLab.Proofs.FullMakeInit
open Flapjack.Compiler.Backend.StackToLab.Proofs.FullMakeInitSemantics
open Flapjack.Compiler.Backend.StackNames

/-- **`stackChain_entry_rvBounded`**: a non-error, non-timeout entry call of
`initGlobalsLocation` from the `fullMakeInit` state `s` (`word_to_stack` output) at clock `k`
is matched by procedure `0` from `s3` at some clock `k3`, with the same result and FFI state,
and `stackRvBudget` increased by at most `Sc + Sc * Remove.extraR res` (at most `Sc` for the
procedure `0` initialiser wrapper, plus `Sc` only if a stack-overflow `Halt` occurs). -/
theorem stackChain_entry_rvBounded (Sc Sl Sr : Nat)
    (hSl : Sl + 2 ≤ Sc) (hSr : Sr ≤ Sc) (h1 : 1 ≤ Sc) (X : List Nat)
    {stackConf : StackToLab.Config} {dataConf : DataToWord.Config} {maxHeap sp : Nat}
    {offset : BitVec 64 × BitVec 64} {bitmaps : List (BitVec 64)}
    {code : List (Nat × HolProg 64)} {t : Flapjack.Compiler.Backend.LabSem.State 64 C F}
    {saveRegs : Nat → Bool} {dataSp : Nat}
    {coracle : Nat → C × List (Nat × HolProg 64) × List (BitVec 64)}
    {s : StackSemStateFiniteExact 64 C F} {opt : Option (StackSemStateFiniteExact 64 C F)}
    (hfm : fullMakeInit stackConf dataConf maxHeap sp offset bitmaps code t saveRegs dataSp
      coracle = (s, opt))
    (hA : Assumptions stackConf dataConf maxHeap sp offset bitmaps code t saveRegs dataSp coracle)
    (hnoA : ∀ np ∈ code, noA np.2 = true)
    (hok : ∀ np ∈ code, np.1 ∉ X → okP X np.2 = true)
    (hokO : ∀ i, ∀ np ∈ (coracle i).2.1, okP X np.2 = true)
    (hstart : BvlToBvi.initGlobalsLocation ∉ X)
    (k : Nat) (res : Option (StackSemResult 64)) (post : StackSemStateFiniteExact 64 C F)
    (run : evaluate ((.call none (.inl BvlToBvi.initGlobalsLocation) none : HolProg 64),
      { s with clock := k }) = (res, post))
    (hne : res ≠ some .error) (hnt : res ≠ some .timeOut) :
    ∃ (k3 : Nat) (post3 : StackSemStateFiniteExact 64 C F),
      evaluate ((.call none (.inl 0) none : HolProg 64),
        { s3 stackConf dataConf maxHeap sp offset code t saveRegs coracle with
          clock := k3 }) = (res, post3) ∧
      stackRvBudget Sc Sl Sr (.call none (.inl 0) none)
        { s3 stackConf dataConf maxHeap sp offset code t saveRegs coracle with
          clock := k3 } ≤
        stackRvBudget Sc Sl Sr (.call none (.inl BvlToBvi.initGlobalsLocation) none)
          { s with clock := k } + Sc + Sc * Remove.extraR res ∧
      post3.ffi = post.ffi := by
  rw [fullMakeInit_eq] at hfm
  simp only [Prod.mk.injEq] at hfm
  obtain ⟨rfl, rfl⟩ := hfm
  obtain ⟨-, -, -, -, -, -, -, -, -, -, -, -, hgood, hgoodO, -, -, -, -, -, -, -, hbij⟩ := id hA
  obtain ⟨s1, hopt, -⟩ := StackRemove.Proofs.InitSemantics.makeInitSemantics stackConf.jump
    offset (StackToLab.isGenGc dataConf.gcKind) maxHeap sp BvlToBvi.initGlobalsLocation
    (coracle1 coracle) (code1 dataConf code)
    (s2 stackConf dataConf maxHeap sp offset code t saveRegs coracle) bitmaps dataSp
    ⟨dischargeThese_s2 hA, propagateThese_s2 hA⟩
  have hs1 : StackRemove.Proofs.InitMake.makeInitAny (StackToLab.isGenGc dataConf.gcKind) maxHeap
      bitmaps dataSp (coracle1 coracle) stackConf.jump offset sp
      (sptFromAList (code1 dataConf code))
      (s2 stackConf dataConf maxHeap sp offset code t saveRegs coracle) = s1 := by
    unfold StackRemove.Proofs.InitMake.makeInitAny; rw [hopt]
  rw [hs1] at run
  -- 1. `stack_rawcall`
  let sRaw0 := StackAlloc.makeInit dataConf (sptFromAList code) coracle s1
  let sRaw1 := StackAlloc.makeInit dataConf (sptFromAList (StackRawCall.compile code)) coracle s1
  have hrelRaw : StackRawCall.stateRel (StackRawCall.collectInfo code .ln)
      { sRaw0 with clock := k } { sRaw1 with clock := k } := by
    have h := StackRawCall.CompileSemantics.initialRelation code { sRaw0 with clock := k } hgood.1 rfl
    have heq : ({ { sRaw0 with clock := k } with code := sptFromAList (StackRawCall.compile code) } :
        StackSemStateFiniteExact 64 C F) = { sRaw1 with clock := k } := by
      simp [sRaw0, sRaw1, StackAlloc.makeInit]
    rwa [heq] at h
  obtain ⟨e1, T1, -, run1, ffi1, clk1⟩ := RawCall.entrySimulation_bounded code sRaw0
    BvlToBvi.initGlobalsLocation k res post hgood.1 rfl run hne
  have hm : ({ sRaw0 with code := sptFromAList (StackRawCall.compile code), clock := k + e1 } :
      StackSemStateFiniteExact 64 C F) = { sRaw1 with clock := k + e1 } := by
    simp [sRaw0, sRaw1, StackAlloc.makeInit]
  rw [hm] at run1
  have hbRaw : stackRvBudget Sc Sl Sr (.call none (.inl BvlToBvi.initGlobalsLocation) none)
      { sRaw1 with clock := k + e1 } ≤
      stackRvBudget Sc Sl Sr (.call none (.inl BvlToBvi.initGlobalsLocation) none)
        { sRaw0 with clock := k } := by
    have h := (stackRvBudget_stackRawCall Sc Sl Sr (.call none (.inl BvlToBvi.initGlobalsLocation) none)
      { sRaw0 with clock := k } (StackRawCall.collectInfo code .ln) res post
      { sRaw1 with clock := k } run hne hnt hrelRaw).2 e1 T1
    simpa [StackRawCall.comp] using h run1
  -- 2. `stack_alloc`
  have hu := StackRemove.Proofs.InitAny.makeInitAnyUseStack (StackToLab.isGenGc dataConf.gcKind)
    maxHeap bitmaps dataSp (coracle1 coracle) stackConf.jump offset sp
    (sptFromAList (code1 dataConf code))
    (s2 stackConf dataConf maxHeap sp offset code t saveRegs coracle)
  have hus := StackRemove.Proofs.InitAny.makeInitAnyUseStore (StackToLab.isGenGc dataConf.gcKind)
    maxHeap bitmaps dataSp (coracle1 coracle) stackConf.jump offset sp
    (sptFromAList (code1 dataConf code))
    (s2 stackConf dataConf maxHeap sp offset code t saveRegs coracle)
  have hua := StackRemove.Proofs.InitAny.makeInitAnyUseAlloc (StackToLab.isGenGc dataConf.gcKind)
    maxHeap bitmaps dataSp (coracle1 coracle) stackConf.jump offset sp
    (sptFromAList (code1 dataConf code))
    (s2 stackConf dataConf maxHeap sp offset code t saveRegs coracle)
  have hcd := StackRemove.Proofs.InitAny.makeInitAnyCode (StackToLab.isGenGc dataConf.gcKind)
    maxHeap bitmaps dataSp (coracle1 coracle) stackConf.jump offset sp
    (sptFromAList (code1 dataConf code))
    (s2 stackConf dataConf maxHeap sp offset code t saveRegs coracle)
  have hco := StackRemove.Proofs.InitAny.makeInitAnyCompileOracle
    (StackToLab.isGenGc dataConf.gcKind) maxHeap bitmaps dataSp (coracle1 coracle)
    stackConf.jump offset sp (sptFromAList (code1 dataConf code))
    (s2 stackConf dataConf maxHeap sp offset code t saveRegs coracle)
  rw [hs1] at hu hus hua hcd hco
  have hbuf : s1.bitmaps.length + s1.dataBuffer.buffer.length + s1.dataBuffer.spaceLeft <
      2 ^ 64 - 1 := by
    obtain ⟨post', hpost, hprop⟩ := StackRemove.Proofs.InitAny.makeInitOpt_eq_some hopt
    subst hpost
    rcases hprop with ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _,
      hdb, _, _, _, hbl, _⟩
    simp only [StackRemove.Proofs.InitReduce.initReduce, List.length_nil, Nat.add_zero] at hbl hdb ⊢
    omega
  have hst : s1.stack.length * (64 / 8) < 2 ^ 64 := by
    obtain ⟨post', hpost, hprop⟩ := StackRemove.Proofs.InitAny.makeInitOpt_eq_some hopt
    subst hpost
    rcases hprop with ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _,
      _, _, _, _, _, _, _, _, hsb, _⟩
    exact hsb
  have hcodeA : ∀ k' prog, sptAListLookup k' (StackRawCall.compile code) = some prog →
      k' ≠ gcStubLocation ∧ StackProps.allocArg prog := by
    intro k' prog hk
    obtain ⟨⟨n0, p0⟩, hm0, he⟩ := List.mem_map.mp (sptAListLookup_mem hk)
    simp only [Prod.mk.injEq] at he; obtain ⟨rfl, rfl⟩ := he
    obtain ⟨hst', hal⟩ := hgood.2.1 _ hm0
    exact ⟨by simp only [stackNumStubs, gcStubLocation] at hst' ⊢; omega,
      (StackRawCall.callArgComp _ _).2.mpr hal⟩
  have horacleA : ∀ (i k' : Nat) (q : HolProg 64), (k', q) ∈ (coracle i).2.1 →
      k' ≠ gcStubLocation ∧ StackProps.allocArg q := by
    intro i k' q hq
    obtain ⟨hst', hal⟩ := (hgoodO i).2.1 _ hq
    exact ⟨by simp only [stackNumStubs, gcStubLocation] at hst' ⊢; omega, hal⟩
  obtain ⟨T2, run2, ffi2, clk2⟩ := Alloc.make_init_entry_noA (code := StackRawCall.compile code)
    (oracle := coracle) (s := s1) (c := dataConf) hcodeA horacleA hu hus hua hcd hco hbuf hst
    (noA_rawcallCompile hnoA) (fun i np h => noA_of_okP (hokO i np h))
    BvlToBvi.initGlobalsLocation (k + e1) res T1 run1 hne
  have hbAlloc : stackRvBudget Sc Sl Sr (.call none (.inl BvlToBvi.initGlobalsLocation) none)
      { s1 with clock := k + e1 } =
      stackRvBudget Sc Sl Sr (.call none (.inl BvlToBvi.initGlobalsLocation) none)
        { sRaw1 with clock := k + e1 } := by
    have hpreA : StackAlloc.CompCorrect.Pre s1.compile dataConf { sRaw1 with clock := k + e1 }
        s1.regs := by
      refine ⟨fun k' p hk => ?_, fun i k' q hq => ?_, rfl, rfl, hst, fun _ _ h => h, rfl, hbuf, rfl⟩
      · simp only [sRaw1, StackAlloc.makeInit, sptLookup_sptFromAList] at hk
        exact hcodeA k' p hk
      · simp only [sRaw1, StackAlloc.makeInit] at hq
        exact horacleA i k' q hq
    have hcodeNoA : CodeNoA { sRaw1 with clock := k + e1 } := by
      refine ⟨fun k' p hk => ?_, fun i np hnp => ?_⟩
      · simp only [sRaw1, StackAlloc.makeInit, sptLookup_sptFromAList] at hk
        exact noA_rawcallCompile hnoA (k', p) (sptAListLookup_mem hk)
      · simp only [sRaw1, StackAlloc.makeInit] at hnp
        exact noA_of_okP (hokO i np hnp)
    have h := stackRvBudget_stackAlloc Sc Sl Sr s1.gcFun s1.compile
      (.call none (.inl BvlToBvi.initGlobalsLocation) none)
      { sRaw1 with clock := k + e1 } res T1 0 0 dataConf s1.regs run1 hne
      ⟨trivial, trivial⟩ rfl hcodeNoA hpreA
    have hTgtEq : StackAlloc.CompCorrect.Tgt s1.gcFun s1.compile dataConf
        { sRaw1 with clock := k + e1 } 0 s1.regs = { s1 with clock := k + e1 } := by
      have hcEq : sptFromAList (StackAlloc.compile dataConf
          (sptToAList (sptFromAList (StackRawCall.compile code)))) = s1.code := by
        rw [hcd]
        refine (sptEqThm _ _ ⟨sptWfFromAList _, sptWfFromAList _⟩).mpr fun n => ?_
        unfold code1
        rw [StackAlloc.CompCorrect.sptLookup_compile, StackAlloc.CompCorrect.sptLookup_compile,
          StackAlloc.ProgCompSupport.sptAListLookup_sptToAList, sptLookup_sptFromAList]
      have hoEq : StackAlloc.CompCorrect.oracleMap ∘ coracle = s1.compileOracle := by
        rw [hco]; rfl
      have haux : ∀ (x : StackSemStateFiniteExact 64 C F),
          x.useStack = true → x.useStore = true → ¬ x.useAlloc = true →
          sptFromAList (StackAlloc.compile dataConf (sptToAList (sptFromAList (StackRawCall.compile code)))) = x.code →
          StackAlloc.CompCorrect.oracleMap ∘ coracle = x.compileOracle →
          StackAlloc.CompCorrect.Tgt x.gcFun x.compile dataConf
            { StackAlloc.makeInit dataConf (sptFromAList (StackRawCall.compile code)) coracle x with
              clock := k + e1 } 0 x.regs = { x with clock := k + e1 } := by
        rintro ⟨regs, fpRegs, store, stack, stackSpace, memory, mdomain, shMdomain, bitmaps,
          compile, compileOracle, codeBuffer, dataBuffer, gcFun, useStack, useStore, useAlloc,
          clock, cd, ffi, ffiSaveRegs, be⟩ hu' hus' hua' hc' ho'
        simp only [Bool.not_eq_true] at hua'
        simp only [StackAlloc.CompCorrect.Tgt, StackAlloc.makeInit, Nat.add_zero] at hc' ho' hu' hus' hua' ⊢
        subst hu' hus' hua'
        rw [hc', ho']
      exact haux s1 hu hus hua hcEq hoEq
    simpa only [StackAlloc.comp, hTgtEq] using h
  -- 3. `stack_remove`
  have hokCode1 : ∀ np ∈ code1 dataConf code, np.1 ∉ X → okP X np.2 = true :=
    okP_code1 X dataConf hok
  have hokOracle1 : ∀ i, ∀ np ∈ (coracle1 coracle i).2.1, okP X np.2 = true := by
    intro i np hnp
    simp only [coracle1, Function.comp_apply, Prod.map, id, List.mem_map] at hnp
    obtain ⟨⟨n0, p0⟩, hm0, rfl⟩ := hnp
    exact okP_allocComp _ _ p0 (hokO i _ hm0)
  let s2st := s2 stackConf dataConf maxHeap sp offset code t saveRegs coracle
  have hypRem := And.intro (dischargeThese_s2 hA) (propagateThese_s2 hA)
  obtain ⟨⟨every, oracleBound, oracleEq, codeEq, k8, entry1, save, noStack, noStore, noAlloc,
    maxOk⟩, good, ptr2, ptr3, ptr4, bp, r2, r3, r4, m0, m1, m2, m3, m4, cbEmpty, le, al2, al4,
    albp, big, heap⟩ := hypRem
  have entry0 : sptLookup 0 s2st.code =
      some (.seq (StackRemove.initCode (StackToLab.isGenGc dataConf.gcKind) maxHeap sp)
        (.call none (.inl BvlToBvi.initGlobalsLocation) none)) := by
    rw [codeEq, sptLookup_sptFromAList]
    simp [StackRemove.compileHOL, StackRemove.initStubs, sptAListLookup]
  have preRem : StackRemove.Proofs.InitCodePre.initCodePre sp bitmaps dataSp s2st := by
    have sub : -1 * ptr2 + ptr4 = ptr4 - ptr2 := by
      rw [BitVec.neg_mul]; simp [BitVec.sub_eq_add_neg, BitVec.add_comm]
    rw [sub] at heap
    exact ⟨ptr2, ptr3, ptr4, bp, good, k8, entry1, save, noStack, noStore, noAlloc, r2, r3, r4,
      m0, m1, m2, m3, m4, le, big, al2, al4, albp, cbEmpty, heap⟩
  have errLab : sptLookup StackRemove.stackErrLab s2st.code =
      some (StackRemove.haltInst (BitVec.ofNat 64 2)) := by
    rw [codeEq, sptLookup_sptFromAList]
    simp [StackRemove.compileHOL, StackRemove.initStubs, sptAListLookup, StackRemove.stackErrLab]
  have codeRel := StackRemove.Proofs.InitCodeRelation.impCodeRel stackConf.jump offset
    (StackToLab.isGenGc dataConf.gcKind) maxHeap sp BvlToBvi.initGlobalsLocation
    (code1 dataConf code) s2st.code ⟨every, codeEq⟩
  have initRun := StackRemove.Proofs.InitSemantics.evaluateInitCode
    (StackToLab.isGenGc dataConf.gcKind) maxHeap bitmaps dataSp sp BvlToBvi.initGlobalsLocation
    s2st stackConf.jump offset (coracle1 coracle) (sptFromAList (code1 dataConf code))
    ⟨⟨entry0, preRem, maxOk⟩, oracleEq, oracleBound, errLab, codeRel⟩
  rcases hinitEv : evaluate (StackRemove.initCode (StackToLab.isGenGc dataConf.gcKind) maxHeap sp,
      s2st) with ⟨initRes, tInit⟩
  rw [hinitEv] at initRun
  cases initRes with
  | some _ => exact initRun.elim
  | none =>
    obtain ⟨s1', hopt', relRem, -⟩ := initRun
    have hs1eq : s1' = s1 := Option.some.inj (hopt'.symm.trans hopt)
    subst s1'
    have hcodeOk1 : CodeOk X { s1 with clock := k + e1 } := by
      refine ⟨fun k' p hk' hk => ?_, fun i np hnp => ?_⟩
      · rw [hcd, sptLookup_sptFromAList] at hk
        exact hokCode1 (k', p) (sptAListLookup_mem hk) hk'
      · rw [hco] at hnp; exact hokOracle1 i np hnp
    obtain ⟨e3, T3, -, trun3, tffi3, -⟩ :=
      Remove.entrySimulation_bounded X stackConf.jump offset sp BvlToBvi.initGlobalsLocation
        (k + e1) s1 tInit T2 res relRem run2 hne hcodeOk1 hstart
    have hbRemCall : stackRvBudget Sc Sl Sr (.call none (.inl BvlToBvi.initGlobalsLocation) none)
        { tInit with clock := e3 + (k + e1) } ≤
        stackRvBudget Sc Sl Sr (.call none (.inl BvlToBvi.initGlobalsLocation) none)
          { s1 with clock := k + e1 } + Sc * Remove.extraR res := by
      have h := stackRvBudget_stackRemove Sc Sl Sr hSl hSr h1 X
        (.call none (.inl BvlToBvi.initGlobalsLocation) none)
        { s1 with clock := k + e1 } res T2 { tInit with clock := k + e1 } sp offset stackConf.jump
        run2 hne hnt
        (StackRemove.RelationLaws.stateRelWithClock stackConf.jump offset sp (k + e1)
          s1 tInit relRem)
        (by simp [StackProps.regBound]) (by simpa [okP, destOk] using hstart) hcodeOk1 e3 T3
        (by simpa [StackRemove.comp] using trun3)
      simpa [StackRemove.comp] using h
    -- Procedure `0` = `initCode ; call initGlobalsLocation`
    have hinitClk := StackRemove.Proofs.InitClock.evaluateInitCodeClock
      (StackToLab.isGenGc dataConf.gcKind) maxHeap sp s2st tInit none (e3 + (k + e1)) hinitEv
    have hbInitZero : stackRvBudget Sc Sl Sr
        (StackRemove.initCode (StackToLab.isGenGc dataConf.gcKind) maxHeap sp)
        { s2st with clock := e3 + (k + e1) } = 0 :=
      stackRvBudget_eq_zero_of_clock_eq Sc Sl Sr _ _ none _ hinitClk (by simp) (by simp) rfl
    have he0 := Remove.init_entry_run (StackToLab.isGenGc dataConf.gcKind) maxHeap sp
      BvlToBvi.initGlobalsLocation s2st tInit entry0 hinitEv (e3 + (k + e1))
    rw [trun3] at he0
    have run3 : evaluate ((.call none (.inl 0) none : HolProg 64),
        { s2st with clock := e3 + (k + e1) + 1 }) =
        (res, (evaluate ((.call none (.inl 0) none : HolProg 64),
          { s2st with clock := e3 + (k + e1) + 1 })).2) := Prod.ext he0.1 rfl
    have hbProc0 : stackRvBudget Sc Sl Sr (.call none (.inl 0) none)
        { s2st with clock := e3 + (k + e1) + 1 } ≤
        Sc + stackRvBudget Sc Sl Sr (.call none (.inl BvlToBvi.initGlobalsLocation) none)
          { tInit with clock := e3 + (k + e1) } := by
      rw [stackRvBudget]
      simp only [findCode, entry0, Nat.add_one_ne_zero, ↓reduceDIte, decClock, Nat.add_sub_cancel]
      rw [stackRvBudget]
      simp only [hinitClk, hbInitZero, Nat.zero_add]
      have hcdw : callDestWeight Sc Sr (.inl 0) ≤ Sc := by
        simp only [callDestWeight]; split_ifs <;> omega
      omega
    -- 4. `stack_names`
    let s3st := s3 stackConf dataConf maxHeap sp offset code t saveRegs coracle
    have hren : StackNames.renameState s3st.compile stackConf.regNames s2st = s3st :=
      renameState_makeInit (s := s3st) (f := stackConf.regNames)
        (code := code2 stackConf dataConf maxHeap sp offset code)
        (oracle := coracle2 stackConf sp offset coracle) hbij rfl rfl
    have hsnRun := StackNames.compCorrect (c := s3st.compile) (f := stackConf.regNames)
      (.call none (.inl 0) none) { s2st with clock := e3 + (k + e1) + 1 } res _
      ⟨run3, hbij, by simp [s2st, s2, StackNames.makeInit, s3, MakeInit.makeInit],
        by simp [s2st, s2, StackNames.makeInit, s3, MakeInit.makeInit],
        by simp [s2st, s2, StackNames.makeInit, s3, MakeInit.makeInit], rfl⟩
    rw [progCompHOL_call_inl, StackNames.renameState_withClock, hren] at hsnRun
    have hbNames := stackRvBudget_stackNames Sc Sl Sr (c := s3st.compile) (f := stackConf.regNames)
      (.call none (.inl 0) none) { s2st with clock := e3 + (k + e1) + 1 } res _ run3 hne hbij
      (by simp [s2st, s2, StackNames.makeInit, s3, MakeInit.makeInit])
      (by simp [s2st, s2, StackNames.makeInit, s3, MakeInit.makeInit])
      (by simp [s2st, s2, StackNames.makeInit, s3, MakeInit.makeInit]) rfl
    rw [progCompHOL_call_inl, StackNames.renameState_withClock, hren] at hbNames
    refine ⟨e3 + (k + e1) + 1, _, hsnRun, ?_, ?_⟩
    · rw [hbNames]
      have hsrcEq : ({ sRaw0 with clock := k } : StackSemStateFiniteExact 64 C F) =
          { StackAlloc.makeInit dataConf (sptFromAList code) coracle
            (StackRemove.Proofs.InitMake.makeInitAny (StackToLab.isGenGc dataConf.gcKind) maxHeap
              bitmaps dataSp (coracle1 coracle) stackConf.jump offset sp
              (sptFromAList (code1 dataConf code)) s2st) with clock := k } := by
        dsimp only [sRaw0, s2st]; rw [hs1]
      rw [← hsrcEq]
      omega
    · simp only [StackNames.renameState, he0.2.1, tffi3, ffi2, ffi1]

end

end InitECandidate.Solver.RvBound

#print axioms InitECandidate.Solver.RvBound.stackChain_entry_rvBounded
