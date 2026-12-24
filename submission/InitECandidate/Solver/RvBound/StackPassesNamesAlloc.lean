import InitECandidate.Solver.RvBound.StackCost
import InitECandidate.Solver.Compiler.StackPasses.Alloc
import InitECandidate.Solver.Compiler.StackPasses.Names

/-!
# `stackRvBudget` preservation for `stack_names` and `stack_alloc`

* `stackRvBudget_stackNames`: `stack_names` (`progCompHOL` / `renameState`) preserves
  `stackRvBudget` identically.
* `stackRvBudget_stackAlloc`: `stack_alloc` on `noA` programs in `CodeNoA` states preserves
  `stackRvBudget` identically (using `Alloc.comp_correct_noA` for intermediate states).
-/

set_option autoImplicit false

namespace InitECandidate.Solver.RvBound

open Flapjack Flapjack.Compiler.Backend.StackLang Flapjack.StackSemEvaluate
open Flapjack.StackSemStateOps Flapjack.StackSemControl Flapjack.StackSemMeasure
open Flapjack.StackSemExpressions Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Backend Flapjack.Compiler.Backend.WordGcFunctions
open Flapjack.Compiler.Backend.StackNames
open InitECandidate.Solver.Compiler.StackPasses

section
variable {C F : Type}

/-! ## `stack_names` -/

theorem stackRvBudget_stackNames (Sc Sl Sr : Nat)
    {c : C → List (Nat × HolProg 64) → Option (List (BitVec 8) × C)} {f : Spt Nat}
    (p : HolProg 64) (s : StackSemStateFiniteExact 64 C F)
    (r : Option (StackSemResult 64)) (t : StackSemStateFiniteExact 64 C F)
    (hev : evaluate (p, s) = (r, t)) (hne : r ≠ some .error)
    (hf : Function.Bijective (findNameSpt f))
    (ha : ¬s.useAlloc) (hs : ¬s.useStore) (hk : ¬s.useStack)
    (hcomp : s.compile = (fun cfg => c cfg ∘ compileHOL f)) :
    stackRvBudget Sc Sl Sr (progCompHOL f p) (renameState c f s) = stackRvBudget Sc Sl Sr p s := by
  induction hmm : stackSemMeasure p s using
      (WellFounded.prod_lex Nat.lt_wfRel.wf Nat.lt_wfRel.wf).induction generalizing p s r t with
  | _ mm ih =>
  subst hmm
  have ih' : ∀ q u rq uq, LexNat (stackSemMeasure q u) (stackSemMeasure p s) →
      evaluate (q, u) = (rq, uq) → rq ≠ some .error →
      ¬u.useAlloc → ¬u.useStore → ¬u.useStack →
      u.compile = (fun cfg => c cfg ∘ compileHOL f) →
      stackRvBudget Sc Sl Sr (progCompHOL f q) (renameState c f u) = stackRvBudget Sc Sl Sr q u :=
    fun q u rq uq hlt heq hne' ha' hs' hk' hc' =>
      ih _ hlt q u rq uq heq hne' ha' hs' hk' hc' rfl
  have hpres : ∀ (q : HolProg 64) (u : StackSemStateFiniteExact 64 C F)
      (rq : Option (StackSemResult 64)) (uq : StackSemStateFiniteExact 64 C F),
      evaluate (q, u) = (rq, uq) →
      ¬u.useAlloc → ¬u.useStore → ¬u.useStack →
      u.compile = (fun cfg => c cfg ∘ compileHOL f) →
      ¬uq.useAlloc ∧ ¬uq.useStore ∧ ¬uq.useStack ∧
        uq.compile = (fun cfg => c cfg ∘ compileHOL f) := by
    intro q u rq uq heq ha' hs' hk' hc'
    have hconst := Compiler.Backend.StackProps.evaluateConsts q u rq uq heq
    exact ⟨by rw [hconst.1]; exact ha',
      by rw [hconst.2.1]; exact hs',
      by rw [hconst.2.2.1]; exact hk',
      by rw [hconst.2.2.2.2.2.2.2]; exact hc'⟩
  cases p with
  | seq c1 c2 =>
    rw [evaluate_seq, StackSemEvaluateClock.fixClockEvaluate] at hev
    rcases h1 : evaluate (c1, s) with ⟨r1, s1⟩
    rw [h1] at hev
    have hr1 : r1 ≠ some .error := by
      cases r1 with
      | none => simp
      | some v => simp only [Prod.mk.injEq] at hev; rw [hev.1]; exact hne
    have h1' := StackNames.compCorrect c1 s r1 s1 ⟨h1, hf, ha, hs, hk, hcomp⟩
    simp only [progCompHOL]
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    simp only [h1, h1']
    cases r1 with
    | some v =>
      exact ih' c1 s (some v) s1 (Prod.Lex.right _ (seq_first_size_lt _ _)) h1 hr1 ha hs hk hcomp
    | none =>
      have heq1 := ih' c1 s none s1 (Prod.Lex.right _ (seq_first_size_lt _ _)) h1 (by simp)
        ha hs hk hcomp
      have hclk1 := StackSemEvaluateClock.evaluateClock _ _ _ _ h1
      have hlt2 : LexNat (stackSemMeasure c2 s1) (stackSemMeasure (.seq c1 c2) s) :=
        lexNat_of_le_of_size_lt hclk1 (seq_second_size_lt _ _)
      obtain ⟨ha1, hs1, hk1, hc1⟩ := hpres c1 s none s1 h1 ha hs hk hcomp
      have heq2 := ih' c2 s1 r t hlt2 hev hne ha1 hs1 hk1 hc1
      rw [heq1, heq2]
  | ite cmp r1 ri c1 c2 =>
    rw [evaluate_ite] at hev
    simp only [progCompHOL]
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    rw [getVar_findName hf, getVarImm_findName hf]
    cases hx : getVar r1 s <;> cases hy : getVarImm (HolRegImm.toWordRegImm ri) s <;>
      simp only [hx, hy] at hev ⊢
    rename_i vx vy
    cases hc : wordSemWordCmp cmp vx vy with
    | none => rfl
    | some b =>
      cases b with
      | true =>
        simp only [hc] at hev ⊢
        exact ih' c1 s r t (Prod.Lex.right _ (if_first_size_lt (width := 64) _ _ _ _ _)) hev hne ha hs hk hcomp
      | false =>
        simp only [hc] at hev ⊢
        exact ih' c2 s r t (Prod.Lex.right _ (if_second_size_lt (width := 64) _ _ _ _ _)) hev hne ha hs hk hcomp
  | loop body =>
    rw [evaluate_loop, StackSemEvaluateClock.fixClockEvaluate] at hev
    rcases h1 : evaluate (body, s) with ⟨r1, s1⟩
    rw [h1] at hev
    have hr1 : r1 ≠ some .error := by
      rintro rfl; simp [contLoop, StackSemControl.exitLoop] at hev; exact hne hev.1.symm
    have h1' := StackNames.compCorrect body s r1 s1 ⟨h1, hf, ha, hs, hk, hcomp⟩
    simp only [progCompHOL]
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    simp only [h1, h1']
    have heq1 := ih' body s r1 s1 (Prod.Lex.right _ (loop_body_size_lt _)) h1 hr1 ha hs hk hcomp
    by_cases hcont : contLoop r1 = true
    · simp only [hcont, ↓reduceIte] at hev ⊢
      by_cases h0 : s1.clock = 0
      · have h0' : (renameState c f s1).clock = 0 := h0
        rw [dif_pos h0', dif_pos h0]; exact heq1
      · have h0' : (renameState c f s1).clock ≠ 0 := h0
        rw [if_neg h0] at hev
        rw [dif_neg h0', dif_neg h0, decClock_renameState]
        have hclk1 := StackSemEvaluateClock.evaluateClock _ _ _ _ h1
        obtain ⟨ha1, hs1, hk1, hc1⟩ := hpres body s r1 s1 h1 ha hs hk hcomp
        have heq2 := ih' (.loop body) (decClock s1) r t
          (Prod.Lex.left _ _ (by simp [decClock]; omega)) hev hne ha1 hs1 hk1 hc1
        simp only [progCompHOL] at heq2
        rw [heq1, heq2]
    · simp only [hcont, Bool.false_eq_true, ↓reduceIte]
      exact heq1
  | jumpLower r1 r2 dest =>
    rw [evaluate_jumpLower] at hev
    simp only [progCompHOL]
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    rw [getVar_findName hf, getVar_findName hf]
    cases hx : getVar r1 s <;> cases hy : getVar r2 s <;> simp only [hx, hy] at hev ⊢
    rename_i vx vy; cases vx <;> cases vy <;> simp only at hev ⊢
    rename_i wx wy
    by_cases hlow : wordCmpHOL .lower wx wy = true
    · simp only [hlow, ↓reduceIte] at hev ⊢
      have hfc := findCode_renameState (c := c) (f := f) (s := s) (dest := .inl dest) hf
      rw [show findCode (.inl dest) (renameState c f s).regs (renameState c f s).code =
          (findCode (.inl dest) s.regs s.code).map (progCompHOL f) from hfc]
      cases hlook : findCode (.inl dest) s.regs s.code with
      | none => rfl
      | some prog =>
        simp only [hlook, Option.map_some] at hev ⊢
        by_cases h0 : s.clock = 0
        · have h0' : (renameState c f s).clock = 0 := h0
          rw [dif_pos h0', dif_pos h0]
        · have h0' : (renameState c f s).clock ≠ 0 := h0
          rw [if_neg h0] at hev
          rw [dif_neg h0', dif_neg h0, decClock_renameState]
          rcases h2 : evaluate (prog, decClock s) with ⟨r2, s2⟩
          rw [h2] at hev
          have hr2 : r2 ≠ some .error := by
            rintro rfl; simp [badFunReturn] at hev; exact hne hev.1.symm
          rw [ih' prog (decClock s) r2 s2 (Prod.Lex.left _ _ (by simp [decClock]; omega))
            h2 hr2 ha hs hk hcomp]
    · simp only [hlow, Bool.false_eq_true, ↓reduceIte]
  | rawCall dest =>
    rw [evaluate_rawCall] at hev
    simp only [progCompHOL]
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    rw [sptLookup_renameState_code]
    cases hlook : sptLookup dest s.code with
    | none => rfl
    | some prog =>
      simp only [hlook, Option.map_some] at hev ⊢
      cases prog with
      | seq p1 body =>
        simp only [progCompHOL, destSeq] at hev ⊢
        by_cases h0 : s.clock = 0
        · have h0' : (renameState c f s).clock = 0 := h0
          rw [dif_pos h0', dif_pos h0]
        · have h0' : (renameState c f s).clock ≠ 0 := h0
          rw [if_neg h0] at hev
          rw [dif_neg h0', dif_neg h0, decClock_renameState]
          rcases h2 : evaluate (body, decClock s) with ⟨r2, s2⟩
          rw [h2] at hev
          have hr2 : r2 ≠ some .error := by
            rintro rfl; simp [badFunReturn] at hev; exact hne hev.1.symm
          rw [ih' body (decClock s) r2 s2 (Prod.Lex.left _ _ (by simp [decClock]; omega))
            h2 hr2 ha hs hk hcomp]
      | call r1 d1 h1 =>
        rcases r1 with _ | ⟨_, _, _, _⟩ <;> rcases h1 with _ | ⟨_, _, _⟩ <;> rfl
      | _ =>
        simp [progCompHOL, destSeq]
  | call ret dest handler =>
    rw [evaluate_call] at hev
    rcases ret with _ | ⟨rp, link, l1, l2⟩
    · rcases handler with _ | ⟨h, hl1, hl2⟩
      · simp only [progCompHOL]
        conv_lhs => rw [stackRvBudget]
        conv_rhs => rw [stackRvBudget]
        rw [findCode_renameState hf]
        cases hlook : findCode dest s.regs s.code with
        | none => rfl
        | some prog =>
          simp only [hlook, Option.map_some] at hev ⊢
          by_cases h0 : s.clock = 0
          · have h0' : (renameState c f s).clock = 0 := h0
            rw [dif_pos h0', dif_pos h0]
          · have h0' : (renameState c f s).clock ≠ 0 := h0
            rw [if_neg h0, StackSemEvaluateClock.fixClockEvaluate] at hev
            rw [dif_neg h0', dif_neg h0, callDestWeight_destFindName, decClock_renameState]
            rcases h2 : evaluate (prog, decClock s) with ⟨r2, s2⟩
            rw [h2] at hev
            have hr2 : r2 ≠ some .error := by
              rintro rfl; simp [badFunReturn] at hev; exact hne hev.1.symm
            rw [ih' prog (decClock s) r2 s2 (Prod.Lex.left _ _ (by simp [decClock]; omega))
              h2 hr2 ha hs hk hcomp]
      · simp only [progCompHOL]
        conv_lhs => rw [stackRvBudget]
        conv_rhs => rw [stackRvBudget]
        rw [findCode_renameState hf]
        cases findCode dest s.regs s.code <;> rfl
    · have hpc : progCompHOL f (.call (some (rp, link, l1, l2)) dest handler) =
          .call (some (progCompHOL f rp, findNameSpt f link, l1, l2)) (destFindNameHOL f dest)
            (match handler with
             | none => none
             | some (h, hl1, hl2) => some (progCompHOL f h, hl1, hl2)) := by
        rcases handler with _ | ⟨h, hl1, hl2⟩ <;> simp [progCompHOL]
      rw [hpc]
      conv_lhs => rw [stackRvBudget]
      conv_rhs => rw [stackRvBudget]
      have hfc : findCode (destFindNameHOL f dest)
          ((renameState c f s).regs.eraseEq (findNameSpt f link)) (renameState c f s).code =
          (findCode dest (s.regs.eraseEq link) s.code).map (progCompHOL f) := by
        have h1 := findCode_renameState (c := c) (f := f)
          (s := { s with regs := s.regs.eraseEq link }) (dest := dest) hf
        have herase : (renameState c f { s with regs := s.regs.eraseEq link }).regs =
            (renameState c f s).regs.eraseEq (findNameSpt f link) := by
          apply HolFiniteMapExact.ext
          funext r
          obtain ⟨a, rfl⟩ := hf.2 r
          simp only [renameState, HolFiniteMapExact.eraseEq]
          rw [HolFiniteMapExact.lookup_mapKeys_of_injective hf.1]
          unfold FDOMSUB_HOL
          by_cases hne : a = link
          · subst hne; simp
          · have hne' : findNameSpt f a ≠ findNameSpt f link := fun h => hne (hf.1 h)
            simp only [hne, hne', ↓reduceIte]
            exact (HolFiniteMapExact.lookup_mapKeys_of_injective hf.1 s.regs a).symm
        have hcodeEq : (renameState c f { s with regs := s.regs.eraseEq link }).code =
            (renameState c f s).code := rfl
        rw [herase, hcodeEq] at h1
        exact h1
      rw [hfc]
      cases hlook : findCode dest (s.regs.eraseEq link) s.code with
      | none => rfl
      | some prog =>
        simp only [hlook, Option.map_some] at hev ⊢
        by_cases h0 : s.clock = 0
        · have h0' : (renameState c f s).clock = 0 := h0
          rw [dif_pos h0', dif_pos h0]
        · have h0' : (renameState c f s).clock ≠ 0 := h0
          rw [if_neg h0, StackSemEvaluateClock.fixClockEvaluate] at hev
          rw [dif_neg h0', dif_neg h0, callDestWeight_destFindName]
          let s1 := decClock (setVar link (.loc l1 l2) s)
          have hs1eq : decClock (setVar (findNameSpt f link) (.loc l1 l2) (renameState c f s)) =
              renameState c f s1 := by
            simp only [s1, ← setVar_findName hf, decClock_renameState]
          rw [hs1eq]
          rcases h2 : evaluate (prog, s1) with ⟨r2, s2⟩
          rw [h2] at hev
          have hr2 : r2 ≠ some .error := by
            rintro rfl; simp only [Prod.mk.injEq] at hev; exact hne hev.1.symm
          have h2' := StackNames.compCorrect prog s1 r2 s2 ⟨h2, hf, ha, hs, hk, hcomp⟩
          simp only [h2, h2']
          have heq2 := ih' prog s1 r2 s2
            (Prod.Lex.left _ _ (by simp [s1, decClock, setVar]; omega)) h2 hr2 ha hs hk hcomp
          have hs2lt : s2.clock < s.clock :=
            Nat.lt_of_le_of_lt (StackSemEvaluateClock.evaluateClock _ _ _ _ h2)
              (by simp [s1, decClock, setVar]; omega)
          obtain ⟨ha2, hs2, hk2, hc2⟩ := hpres prog s1 r2 s2 h2 ha hs hk hcomp
          rcases r2 with _ | v
          · rw [heq2]
          · cases v with
            | result x =>
              simp only at hev ⊢
              split_ifs at hev ⊢ with hx
              · rw [heq2]
              · rw [heq2, ih' rp s2 r t (Prod.Lex.left _ _ hs2lt) hev hne ha2 hs2 hk2 hc2]
            | exception x =>
              rcases handler with _ | ⟨h, hl1, hl2⟩
              · simp only [Option.map_none]; rw [heq2]
              · simp only [Option.map_some] at hev ⊢
                split_ifs at hev ⊢ with hx
                · rw [heq2]
                · rw [heq2, ih' h s2 r t (Prod.Lex.left _ _ hs2lt) hev hne ha2 hs2 hk2 hc2]
            | _ => simp only; rw [heq2]
  | shMemOp op reg ad =>
    rcases ad with ⟨a, w⟩
    rw [evaluate_shMemOp] at hev
    simp only [progCompHOL]
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    have hwe : wordExp (renameState c f s) (.op .add [.var (findNameSpt f a), .const w]) =
        wordExp s (.op .add [.var a, .const w]) := by
      simp only [wordExp, List.attach, List.attachWith, List.pmap, List.map_cons, List.map_nil,
        lookup_renameState_findName hf]
    rw [hwe]
    cases wordExp s (.op .add [.var a, .const w]) with
    | none => rfl
    | some _ => rfl
  | _ =>
    simp only [progCompHOL, stackRvBudget]

/-! ## `stack_alloc` (for `noA` programs) -/

open Flapjack.Compiler.Backend.StackAlloc
open Flapjack.Compiler.Backend.StackAlloc.CompCorrect
open InitECandidate.Solver.Compiler.StackPasses.Alloc

theorem stackRvBudget_stackAlloc (Sc Sl Sr : Nat)
    (anything : WordSemGcFun 64) (cr : CompileFn 64 C)
    (p : HolProg 64) (s : StackSemStateFiniteExact 64 C F)
    (r : Option (StackSemResult 64)) (t : StackSemStateFiniteExact 64 C F)
    (m n : Nat) (c : DataToWord.Config) (regs : HolFiniteMapExact Nat (WordLocW 64))
    (hev : evaluate (p, s) = (r, t)) (hne : r ≠ some .error)
    (ha : StackProps.allocArg p) (hno : noA p = true) (hcode : CodeNoA s)
    (hpre : Pre cr c s regs) :
    stackRvBudget Sc Sl Sr (StackAlloc.comp n m p).1 (Tgt anything cr c s 0 regs) =
      stackRvBudget Sc Sl Sr p s := by
  induction hmm : stackSemMeasure p s using
      (WellFounded.prod_lex Nat.lt_wfRel.wf Nat.lt_wfRel.wf).induction generalizing p s r t m n regs with
  | _ mm ih =>
  subst hmm
  have ih' : ∀ q u rq uq mq nq regsq, LexNat (stackSemMeasure q u) (stackSemMeasure p s) →
      evaluate (q, u) = (rq, uq) → rq ≠ some .error →
      StackProps.allocArg q → noA q = true → CodeNoA u → Pre cr c u regsq →
      stackRvBudget Sc Sl Sr (StackAlloc.comp nq mq q).1 (Tgt anything cr c u 0 regsq) =
        stackRvBudget Sc Sl Sr q u :=
    fun q u rq uq mq nq regsq hlt heq hne' ha' hno' hcode' hpre' =>
      ih _ hlt q u rq uq mq nq regsq heq hne' ha' hno' hcode' hpre' rfl
  cases p with
  | seq c1 c2 =>
    obtain ⟨ha1, ha2⟩ := ha
    simp only [noA_seq, Bool.and_eq_true] at hno
    rw [evaluate_seq, StackSemEvaluateClock.fixClockEvaluate] at hev
    rcases h1 : evaluate (c1, s) with ⟨r1, s1⟩
    rw [h1] at hev
    have hr1 : r1 ≠ some .error := by
      cases r1 with
      | none => simp
      | some v => simp only [Prod.mk.injEq] at hev; rw [hev.1]; exact hne
    obtain ⟨regs1, he1, hpost1⟩ :=
      goalZ_all anything cr _ c1 s rfl r1 s1 m n c regs h1 hr1 ha1 hno.1 hcode hpre
    change stackRvBudget Sc Sl Sr
        (.seq (StackAlloc.comp n m c1).1 (StackAlloc.comp n (StackAlloc.comp n m c1).2 c2).1)
        (Tgt anything cr c s 0 regs) = _
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    simp only [h1, he1]
    cases r1 with
    | some v =>
      exact ih' c1 s (some v) s1 m n regs (Prod.Lex.right _ (seq_first_size_lt _ _))
        h1 hr1 ha1 hno.1 hcode hpre
    | none =>
      have heq1 := ih' c1 s none s1 m n regs (Prod.Lex.right _ (seq_first_size_lt _ _))
        h1 (by simp) ha1 hno.1 hcode hpre
      have hclk1 := StackSemEvaluateClock.evaluateClock _ _ _ _ h1
      have hlt2 : LexNat (stackSemMeasure c2 s1) (stackSemMeasure (.seq c1 c2) s) :=
        lexNat_of_le_of_size_lt hclk1 (seq_second_size_lt _ _)
      have hpre1 : Pre cr c s1 regs1 :=
        Pre.of_evaluate h1 hpre hpost1.1 hpost1.2.1 (hpost1.2.2 (by simp))
      have heq2 := ih' c2 s1 r t (StackAlloc.comp n m c1).2 n regs1 hlt2 hev hne ha2 hno.2
        (codeNoA_evaluate h1 hcode) hpre1
      have hresEq : Res anything cr c s1 regs1 = Tgt anything cr c s1 0 regs1 := by
        simp [Tgt, Res]
      rw [heq1, hresEq, heq2]
  | ite cmp r1 ri c1 c2 =>
    obtain ⟨ha1, ha2⟩ := ha
    simp only [noA_ite, Bool.and_eq_true] at hno
    rw [evaluate_ite] at hev
    change stackRvBudget Sc Sl Sr
        (.ite cmp r1 ri (StackAlloc.comp n m c1).1 (StackAlloc.comp n (StackAlloc.comp n m c1).2 c2).1)
        (Tgt anything cr c s 0 regs) = _
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    cases hx : getVar r1 s with
    | none => simp [hx] at hev; exact absurd hev.1.symm hne
    | some vx =>
      cases hy : getVarImm (HolRegImm.toWordRegImm ri) s with
      | none => simp [hx, hy] at hev; exact absurd hev.1.symm hne
      | some vy =>
        have gx : getVar r1 (Tgt anything cr c s 0 regs) = some vx := hpre.regs _ _ hx
        have gy : getVarImm (HolRegImm.toWordRegImm ri) (Tgt anything cr c s 0 regs) = some vy := by
          cases ri with
          | reg r' => exact hpre.regs _ _ hy
          | imm w => exact hy
        simp only [hx, hy, gx, gy] at hev ⊢
        cases hc : wordSemWordCmp cmp vx vy with
        | none => simp [hc] at hev; exact absurd hev.1.symm hne
        | some b =>
          cases b with
          | true =>
            simp only [hc] at hev ⊢
            exact ih' c1 s r t m n regs (Prod.Lex.right _ (if_first_size_lt (width := 64) _ _ _ _ _))
              hev hne ha1 hno.1 hcode hpre
          | false =>
            simp only [hc] at hev ⊢
            exact ih' c2 s r t (StackAlloc.comp n m c1).2 n regs
              (Prod.Lex.right _ (if_second_size_lt (width := 64) _ _ _ _ _)) hev hne ha2 hno.2 hcode hpre
  | loop body =>
    simp only [noA_loop] at hno
    rw [evaluate_loop, StackSemEvaluateClock.fixClockEvaluate] at hev
    rcases h1 : evaluate (body, s) with ⟨r1, s1⟩
    rw [h1] at hev
    have hr1 : r1 ≠ some .error := by
      rintro rfl; simp [contLoop, StackSemControl.exitLoop] at hev; exact hne hev.1.symm
    obtain ⟨regs1, he1, hpost1⟩ :=
      goalZ_all anything cr _ body s rfl r1 s1 m n c regs h1 hr1 ha hno hcode hpre
    change stackRvBudget Sc Sl Sr (.loop (StackAlloc.comp n m body).1) (Tgt anything cr c s 0 regs) = _
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    simp only [h1, he1]
    have heq1 := ih' body s r1 s1 m n regs (Prod.Lex.right _ (loop_body_size_lt _))
      h1 hr1 ha hno hcode hpre
    by_cases hcont : contLoop r1 = true
    · simp only [hcont, ↓reduceIte] at hev ⊢
      by_cases h0 : s1.clock = 0
      · have h0' : (Res anything cr c s1 regs1).clock = 0 := h0
        rw [dif_pos h0', dif_pos h0]; exact heq1
      · have h0' : (Res anything cr c s1 regs1).clock ≠ 0 := h0
        rw [if_neg h0] at hev
        rw [dif_neg h0', dif_neg h0]
        have hclk1 := StackSemEvaluateClock.evaluateClock _ _ _ _ h1
        have hpre1 : Pre cr c (decClock s1) regs1 :=
          (Pre.of_evaluate h1 hpre hpost1.1 hpost1.2.1 (hpost1.2.2 (by
            rintro w rfl; simp [contLoop] at hcont))).decClock
        have hdec : decClock (Res anything cr c s1 regs1) = Tgt anything cr c (decClock s1) 0 regs1 := by
          simp [Tgt, Res, decClock]
        rw [hdec, heq1]
        exact congrArg _ (ih' (.loop body) (decClock s1) r t m n regs1
          (Prod.Lex.left _ _ (by simp [decClock]; omega)) hev hne ha hno
          (codeNoA_decClock (codeNoA_evaluate h1 hcode)) hpre1)
    · simp only [hcont, Bool.false_eq_true, ↓reduceIte]; exact heq1
  | jumpLower r1 r2 dest =>
    rw [evaluate_jumpLower] at hev
    change stackRvBudget Sc Sl Sr (.jumpLower r1 r2 dest) (Tgt anything cr c s 0 regs) = _
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    cases hx : getVar r1 s with
    | none => simp [hx] at hev; exact absurd hev.1.symm hne
    | some vx =>
      cases hy : getVar r2 s with
      | none => simp [hx, hy] at hev; exact absurd hev.1.symm hne
      | some vy =>
        have gx : getVar r1 (Tgt anything cr c s 0 regs) = some vx := hpre.regs _ _ hx
        have gy : getVar r2 (Tgt anything cr c s 0 regs) = some vy := hpre.regs _ _ hy
        simp only [hx, hy, gx, gy] at hev ⊢
        cases vx <;> cases vy <;> simp only at hev ⊢
        rename_i wx wy
        by_cases hlow : wordCmpHOL .lower wx wy = true
        · simp only [hlow, ↓reduceIte] at hev ⊢
          cases hf : findCode (.inl dest) s.regs s.code with
          | none => simp [hf] at hev; exact absurd hev.1.symm hne
          | some prog =>
            have hprog' : sptLookup dest s.code = some prog := hf
            obtain ⟨hk, hap⟩ := hpre.code dest prog hprog'
            obtain ⟨m1, n1, hcl⟩ := lookup_IMP_lookup_compile (c := c) ⟨hprog', hk⟩
            have hft : findCode (.inl dest) (Tgt anything cr c s 0 regs).regs
                (Tgt anything cr c s 0 regs).code = some (StackAlloc.comp m1 n1 prog).1 := hcl
            simp only [hf, hft] at hev ⊢
            by_cases h0 : s.clock = 0
            · have h0' : (Tgt anything cr c s 0 regs).clock = 0 := by simp [Tgt, h0]
              rw [dif_pos h0', dif_pos h0]
            · have h0' : (Tgt anything cr c s 0 regs).clock ≠ 0 := by simp [Tgt, h0]
              rw [if_neg h0] at hev
              rw [dif_neg h0', dif_neg h0, decClock_tgt anything cr c s regs 0 h0]
              rcases h2 : evaluate (prog, decClock s) with ⟨r2, s2⟩
              rw [h2] at hev
              have hr2 : r2 ≠ some .error := by
                rintro rfl; simp [badFunReturn] at hev; exact hne hev.1.symm
              rw [ih' prog (decClock s) r2 s2 n1 m1 regs
                (Prod.Lex.left _ _ (by simp [decClock]; omega)) h2 hr2 hap
                (hcode.1 dest prog hprog') (codeNoA_decClock hcode) hpre.decClock]
        · simp only [hlow, Bool.false_eq_true, ↓reduceIte]
  | rawCall dest =>
    rw [evaluate_rawCall] at hev
    change stackRvBudget Sc Sl Sr (.rawCall dest) (Tgt anything cr c s 0 regs) = _
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    cases hf : sptLookup dest s.code with
    | none => simp [hf] at hev; exact absurd hev.1.symm hne
    | some prog =>
      obtain ⟨hk, hap⟩ := hpre.code dest prog hf
      obtain ⟨m1, n1, hcl⟩ := lookup_IMP_lookup_compile (c := c) ⟨hf, hk⟩
      have hft : sptLookup dest (Tgt anything cr c s 0 regs).code =
          some (StackAlloc.comp m1 n1 prog).1 := hcl
      simp only [hf, hft] at hev ⊢
      cases prog with
      | seq p1 body =>
        simp only [StackAlloc.comp, destSeq] at hev ⊢
        have hnoP := hcode.1 dest (.seq p1 body) hf
        simp only [noA_seq, Bool.and_eq_true] at hnoP
        by_cases h0 : s.clock = 0
        · have h0' : (Tgt anything cr c s 0 regs).clock = 0 := by simp [Tgt, h0]
          rw [dif_pos h0', dif_pos h0]
        · have h0' : (Tgt anything cr c s 0 regs).clock ≠ 0 := by simp [Tgt, h0]
          rw [if_neg h0] at hev
          rw [dif_neg h0', dif_neg h0, decClock_tgt anything cr c s regs 0 h0]
          rcases h2 : evaluate (body, decClock s) with ⟨r2, s2⟩
          rw [h2] at hev
          have hr2 : r2 ≠ some .error := by
            rintro rfl; simp [badFunReturn] at hev; exact hne hev.1.symm
          rw [ih' body (decClock s) r2 s2 (StackAlloc.comp m1 n1 p1).2 m1 regs
            (Prod.Lex.left _ _ (by simp [decClock]; omega)) h2 hr2 hap.2
            hnoP.2 (codeNoA_decClock hcode) hpre.decClock]
      | _ =>
        simp only [destSeq] at hev; exact absurd (Prod.mk.inj hev).1.symm hne
  | call ret dest handler =>
    rw [evaluate_call] at hev
    rcases ret with _ | ⟨rp, link, l1, l2⟩
    · rcases handler with _ | ⟨h, hl1, hl2⟩
      · change stackRvBudget Sc Sl Sr (.call none dest none) (Tgt anything cr c s 0 regs) = _
        conv_lhs => rw [stackRvBudget]
        conv_rhs => rw [stackRvBudget]
        cases hf : findCode dest s.regs s.code with
        | none => simp [hf] at hev; exact absurd hev.1.symm hne
        | some prog =>
          obtain ⟨d, hlook, hfeq⟩ := find_code_IMP_lookup (find_code_regs_SUBMAP ⟨hpre.regs, hf⟩)
          obtain ⟨hk, hap⟩ := hpre.code d prog hlook
          obtain ⟨m1, n1, hcl⟩ := lookup_IMP_lookup_compile (c := c) ⟨hlook, hk⟩
          have hft : findCode dest (Tgt anything cr c s 0 regs).regs
              (Tgt anything cr c s 0 regs).code = some (StackAlloc.comp m1 n1 prog).1 := by
            show findCode dest regs (sptFromAList (StackAlloc.compile c (sptToAList s.code))) = _
            rw [hfeq]; exact hcl
          simp only [hf, hft] at hev ⊢
          by_cases h0 : s.clock = 0
          · have h0' : (Tgt anything cr c s 0 regs).clock = 0 := by simp [Tgt, h0]
            rw [dif_pos h0', dif_pos h0]
          · have h0' : (Tgt anything cr c s 0 regs).clock ≠ 0 := by simp [Tgt, h0]
            rw [if_neg h0, StackSemEvaluateClock.fixClockEvaluate] at hev
            rw [dif_neg h0', dif_neg h0, decClock_tgt anything cr c s regs 0 h0]
            rcases h2 : evaluate (prog, decClock s) with ⟨r2, s2⟩
            rw [h2] at hev
            have hr2 : r2 ≠ some .error := by
              rintro rfl; simp [badFunReturn] at hev; exact hne hev.1.symm
            rw [ih' prog (decClock s) r2 s2 n1 m1 regs
              (Prod.Lex.left _ _ (by simp [decClock]; omega)) h2 hr2 hap
              (hcode.1 d prog hlook) (codeNoA_decClock hcode) hpre.decClock]
      · cases hf : findCode dest s.regs s.code <;> simp [hf] at hev <;> exact absurd hev.1.symm hne
    · have ⟨hnoR, hnoH⟩ := noA_call hno
      unfold StackProps.allocArg at ha
      obtain ⟨haR, haH⟩ := ha
      cases hf : findCode dest (s.regs.eraseEq link) s.code with
      | none => simp [hf] at hev; exact absurd hev.1.symm hne
      | some prog =>
        obtain ⟨d, hlook, hfeq⟩ :=
          find_code_IMP_lookup (find_code_regs_SUBMAP ⟨submap_domsub_both (c := link) hpre.regs, hf⟩)
        obtain ⟨hk, hap⟩ := hpre.code d prog hlook
        obtain ⟨m1, n1, hcl⟩ := lookup_IMP_lookup_compile (c := c) ⟨hlook, hk⟩
        have hft : findCode dest ((Tgt anything cr c s 0 regs).regs.eraseEq link)
            (Tgt anything cr c s 0 regs).code = some (StackAlloc.comp m1 n1 prog).1 := by
          show findCode dest (regs.eraseEq link)
            (sptFromAList (StackAlloc.compile c (sptToAList s.code))) = _
          rw [hfeq]; exact hcl
        rcases handler with _ | ⟨h, hl1, hl2⟩
        · change stackRvBudget Sc Sl Sr
              (.call (some ((StackAlloc.comp n m rp).1, link, l1, l2)) dest none)
              (Tgt anything cr c s 0 regs) = _
          conv_lhs => rw [stackRvBudget]
          conv_rhs => rw [stackRvBudget]
          simp only [hf, hft] at hev ⊢
          by_cases h0 : s.clock = 0
          · have h0' : (Tgt anything cr c s 0 regs).clock = 0 := by simp [Tgt, h0]
            rw [dif_pos h0', dif_pos h0]
          · have h0' : (Tgt anything cr c s 0 regs).clock ≠ 0 := by simp [Tgt, h0]
            rw [if_neg h0, StackSemEvaluateClock.fixClockEvaluate] at hev
            rw [dif_neg h0', dif_neg h0]
            let s1 := decClock (setVar link (.loc l1 l2) s)
            let regs' := regs.updateEq (link, .loc l1 l2)
            have hs1eq : decClock (setVar link (.loc l1 l2) (Tgt anything cr c s 0 regs)) =
                Tgt anything cr c s1 0 regs' := callSite_tgt anything cr c s regs 0 link _ h0
            rw [hs1eq]
            rcases h2 : evaluate (prog, s1) with ⟨r2, s2⟩
            rw [h2] at hev
            have hr2 : r2 ≠ some .error := by
              rintro rfl; simp only [Prod.mk.injEq] at hev; exact hne hev.1.symm
            have hpre1 : Pre cr c s1 regs' := (hpre.setVar link (.loc l1 l2)).decClock
            obtain ⟨regs2, he2, hpost2⟩ :=
              goalZ_all anything cr _ prog s1 rfl r2 s2 n1 m1 c regs' h2 hr2 hap
                (hcode.1 d prog hlook) (codeNoA_decClock (codeNoA_setVar hcode)) hpre1
            simp only [h2, he2]
            have heq2 := ih' prog s1 r2 s2 n1 m1 regs'
              (Prod.Lex.left _ _ (by simp [s1, decClock, setVar]; omega)) h2 hr2 hap
              (hcode.1 d prog hlook) (codeNoA_decClock (codeNoA_setVar hcode)) hpre1
            have hs2lt : s2.clock < s.clock :=
              Nat.lt_of_le_of_lt (StackSemEvaluateClock.evaluateClock _ _ _ _ h2)
                (by simp [s1, decClock, setVar]; omega)
            rcases r2 with _ | v
            · rw [heq2]
            · cases v with
              | result x =>
                simp only at hev ⊢
                split_ifs at hev ⊢ with hx
                · rw [heq2]
                · have hresEq : Res anything cr c s2 regs2 = Tgt anything cr c s2 0 regs2 := by
                    simp [Tgt, Res]
                  rw [heq2, hresEq, ih' rp s2 r t m n regs2 (Prod.Lex.left _ _ hs2lt) hev hne
                    haR (hnoR rp link l1 l2 rfl)
                    (codeNoA_evaluate h2 (codeNoA_decClock (codeNoA_setVar hcode)))
                    (Pre.of_evaluate h2 hpre1 hpost2.1 hpost2.2.1 (hpost2.2.2 (by simp)))]
              | _ => simp only; rw [heq2]
        · change stackRvBudget Sc Sl Sr
              (.call (some ((StackAlloc.comp n m rp).1, link, l1, l2)) dest
                (some ((StackAlloc.comp n (StackAlloc.comp n m rp).2 h).1, hl1, hl2)))
              (Tgt anything cr c s 0 regs) = _
          conv_lhs => rw [stackRvBudget]
          conv_rhs => rw [stackRvBudget]
          simp only [hf, hft] at hev ⊢
          by_cases h0 : s.clock = 0
          · have h0' : (Tgt anything cr c s 0 regs).clock = 0 := by simp [Tgt, h0]
            rw [dif_pos h0', dif_pos h0]
          · have h0' : (Tgt anything cr c s 0 regs).clock ≠ 0 := by simp [Tgt, h0]
            rw [if_neg h0, StackSemEvaluateClock.fixClockEvaluate] at hev
            rw [dif_neg h0', dif_neg h0]
            let s1 := decClock (setVar link (.loc l1 l2) s)
            let regs' := regs.updateEq (link, .loc l1 l2)
            have hs1eq : decClock (setVar link (.loc l1 l2) (Tgt anything cr c s 0 regs)) =
                Tgt anything cr c s1 0 regs' := callSite_tgt anything cr c s regs 0 link _ h0
            rw [hs1eq]
            rcases h2 : evaluate (prog, s1) with ⟨r2, s2⟩
            rw [h2] at hev
            have hr2 : r2 ≠ some .error := by
              rintro rfl; simp only [Prod.mk.injEq] at hev; exact hne hev.1.symm
            have hpre1 : Pre cr c s1 regs' := (hpre.setVar link (.loc l1 l2)).decClock
            obtain ⟨regs2, he2, hpost2⟩ :=
              goalZ_all anything cr _ prog s1 rfl r2 s2 n1 m1 c regs' h2 hr2 hap
                (hcode.1 d prog hlook) (codeNoA_decClock (codeNoA_setVar hcode)) hpre1
            simp only [h2, he2]
            have heq2 := ih' prog s1 r2 s2 n1 m1 regs'
              (Prod.Lex.left _ _ (by simp [s1, decClock, setVar]; omega)) h2 hr2 hap
              (hcode.1 d prog hlook) (codeNoA_decClock (codeNoA_setVar hcode)) hpre1
            have hs2lt : s2.clock < s.clock :=
              Nat.lt_of_le_of_lt (StackSemEvaluateClock.evaluateClock _ _ _ _ h2)
                (by simp [s1, decClock, setVar]; omega)
            rcases r2 with _ | v
            · rw [heq2]
            · cases v with
              | result x =>
                simp only at hev ⊢
                split_ifs at hev ⊢ with hx
                · rw [heq2]
                · have hresEq : Res anything cr c s2 regs2 = Tgt anything cr c s2 0 regs2 := by
                    simp [Tgt, Res]
                  rw [heq2, hresEq, ih' rp s2 r t m n regs2 (Prod.Lex.left _ _ hs2lt) hev hne
                    haR (hnoR rp link l1 l2 rfl)
                    (codeNoA_evaluate h2 (codeNoA_decClock (codeNoA_setVar hcode)))
                    (Pre.of_evaluate h2 hpre1 hpost2.1 hpost2.2.1 (hpost2.2.2 (by simp)))]
              | exception x =>
                simp only at hev ⊢
                split_ifs at hev ⊢ with hx
                · rw [heq2]
                · have hresEq : Res anything cr c s2 regs2 = Tgt anything cr c s2 0 regs2 := by
                    simp [Tgt, Res]
                  rw [heq2, hresEq, ih' h s2 r t (StackAlloc.comp n m rp).2 n regs2
                    (Prod.Lex.left _ _ hs2lt) hev hne haH (hnoH h hl1 hl2 rfl)
                    (codeNoA_evaluate h2 (codeNoA_decClock (codeNoA_setVar hcode)))
                    (Pre.of_evaluate h2 hpre1 hpost2.1 hpost2.2.1 (hpost2.2.2 (by simp)))]
              | _ => simp only; rw [heq2]
  | shMemOp op reg ad =>
    rcases ad with ⟨a, w⟩
    rw [evaluate_shMemOp] at hev
    change stackRvBudget Sc Sl Sr (.shMemOp op reg (.addr a w)) (Tgt anything cr c s 0 regs) = _
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    cases hw : wordExp s (.op .add [.var a, .const w]) with
    | none => simp [hw] at hev; exact absurd hev.1.symm hne
    | some addr =>
      have hw' : wordExp (Tgt anything cr c s 0 regs) (.op .add [.var a, .const w]) = some addr := by
        simp only [wordExp, List.attach, List.attachWith, List.pmap, List.map_cons, List.map_nil] at hw ⊢
        cases ha' : s.regs.lookup a with
        | none => simp [getVar, ha'] at hw
        | some va =>
          have ga : regs.lookup a = some va := hpre.regs a va ha'
          simp only [Tgt, ga]
          rw [ha'] at hw
          exact hw
      simp only [hw, hw']
      by_cases h0 : s.clock = 0
      · have h0' : (Tgt anything cr c s 0 regs).clock = 0 := by simp [Tgt, h0]
        rw [if_pos h0', if_pos h0]
      · have h0' : (Tgt anything cr c s 0 regs).clock ≠ 0 := by simp [Tgt, h0]
        rw [if_neg h0', if_neg h0]
  | alloc _ => simp at hno
  | storeConsts t1 t2 stub =>
    rcases stub with _ | loc
    · simp only [StackAlloc.comp, stackRvBudget]
    · simp at hno
  | _ =>
    simp only [StackAlloc.comp, stackRvBudget]

end

end InitECandidate.Solver.RvBound
