import InitECandidate.Solver.RvBound.LabCost
import InitECandidate.Solver.Compiler.Flatten.Basic
import Flapjack.Compiler.Backend.StackNames.ProgramNames
import Flapjack.Compiler.Backend.WordToStack.NativeStubs
import Flapjack.Compiler.Backend.StackProps.EvaluateAddClock

/-!
# RISC-V-weighted StackSem cost (`rvSize`, `maxLoopRv`, `stackRvBudget`)

* `rvSize p`: worst-case straight-line RISC-V step weight along one path through `p`
  (without re-entering loops or callees; `.tick` and `.shMemOp` have `rvSize = 0`).
* `maxLoopRv p`: maximum `rvSize b` over all `.loop b` subprograms in `p`.
* `CodeRvBounded Sc Sl Sr s`: every procedure body in `s.code` and `s.compileOracle` has
  `rvSize ≤ Sc` and `maxLoopRv ≤ Sl`, and any body at `raiseStubLocation` has `rvSize ≤ Sr`.
* `stackRvBudget Sc Sl Sr p s`: weighted clock-tick budget along `StackSemEvaluate.evaluate (p, s)`:
  - `.tick` contributes `0`;
  - `.shMemOp` contributes `1` (when `s.clock ≠ 0`);
  - `.loop b` contributes `Sl + 2` per back-edge tick;
  - `.call` / `.rawCall` / `.jumpLower` to `.inl raiseStubLocation` contributes `Sr`;
  - `.call` / `.rawCall` / `.jumpLower` to any other target contributes `Sc`.
-/

set_option autoImplicit false

namespace InitECandidate.Solver.RvBound

open Flapjack Flapjack.Compiler.Encoders.Asm Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend Flapjack.Compiler.Backend.StackLang
open Flapjack.StackSemEvaluate Flapjack.StackSemStateOps Flapjack.StackSemControl
open Flapjack.StackSemMeasure Flapjack.Compiler.Backend.StackNames
open Flapjack.StackSemExpressions Flapjack.Compiler.Backend.StackProps
open InitECandidate.Solver.Compiler.Flatten (sptAListLookup_mem lookup_foldl_union)

/-- Straight-line RISC-V step allowance for a `StackLang.HolProg 64`.
`.tick` has allowance `0` (deleted by `filterSkip`), `.shMemOp` is paid by `stackRvBudget`. -/
def rvSize : HolProg 64 → Nat
  | .seq c1 c2 => rvSize c1 + rvSize c2
  | .ite _ _ _ c1 c2 => max (rvSize c1) (rvSize c2) + 4
  | .loop b => rvSize b + 2
  | .call none _ none => 2
  | .call (some (r, _, _, _)) _ none => rvSize r + 4
  | .call none _ (some (h, _, _)) => rvSize h + 4
  | .call (some (r, _, _, _)) _ (some (h, _, _)) => max (rvSize r) (rvSize h) + 6
  | .inst i => asmWeight (.inst i)
  | .skip | .continue _ | .tick | .shMemOp _ _ _ => 0
  | .ret _ | .raise _ => 1
  | .break _ | .halt _ | .locValue _ _ _ | .rawCall _ | .jumpLower _ _ _ => 2
  | .ffi _ _ _ _ _ _ => 5
  | .codeBufferWrite _ _ => 6
  | .install _ _ _ _ _ => 12
  | _ => 6

/-- Maximum `rvSize b` of any `.loop b` subprogram inside `p`. -/
def maxLoopRv : HolProg 64 → Nat
  | .seq c1 c2 => max (maxLoopRv c1) (maxLoopRv c2)
  | .ite _ _ _ c1 c2 => max (maxLoopRv c1) (maxLoopRv c2)
  | .loop b => max (rvSize b) (maxLoopRv b)
  | .call none _ none => 0
  | .call (some (r, _, _, _)) _ none => maxLoopRv r
  | .call none _ (some (h, _, _)) => maxLoopRv h
  | .call (some (r, _, _, _)) _ (some (h, _, _)) => max (maxLoopRv r) (maxLoopRv h)
  | _ => 0

theorem asmWeight_instFindNameHOL (names : Spt Nat) (i : HolInst 64) :
    asmWeight (.inst (instFindNameHOL names i)) = asmWeight (.inst i) := by
  cases i with
  | skip => rfl
  | const r c =>
    simp only [instFindNameHOL, asmWeight, riscvAst]
    split_ifs <;> simp [EncoderBound.riscvConst32_length]
  | arith a =>
    cases a with
    | binop op r1 r2 ri =>
      cases ri <;> cases op <;> rfl
    | shift sh r1 r2 ri =>
      cases ri <;> cases sh <;> rfl
    | div r1 r2 r3 => rfl
    | longMul r1 r2 r3 r4 => rfl
    | longDiv r1 r2 r3 r4 r5 => rfl
    | addCarry r1 r2 r3 r4 => rfl
    | addOverflow r1 r2 r3 r4 => rfl
    | subOverflow r1 r2 r3 r4 => rfl
  | mem m r a =>
    rcases a with ⟨base, off⟩
    cases m <;> rfl

set_option linter.unusedTactic false in
theorem rvSize_progCompHOL (f : Spt Nat) (p : HolProg 64) :
    rvSize (progCompHOL f p) = rvSize p := by
  induction p using progCompHOL.induct
  all_goals first
    | (simp_all [progCompHOL, rvSize, asmWeight_instFindNameHOL]; done)
    | (rename_i ret dest handler ih1 ih2
       rcases ret with _ | ⟨r, a, b, c⟩ <;> rcases handler with _ | ⟨h, d, e⟩ <;>
         simp_all [progCompHOL, rvSize])

set_option linter.unusedTactic false in
theorem maxLoopRv_progCompHOL (f : Spt Nat) (p : HolProg 64) :
    maxLoopRv (progCompHOL f p) = maxLoopRv p := by
  induction p using progCompHOL.induct
  all_goals first
    | (simp_all [progCompHOL, maxLoopRv, rvSize_progCompHOL]; done)
    | (rename_i ret dest handler ih1 ih2
       rcases ret with _ | ⟨r, a, b, c⟩ <;> rcases handler with _ | ⟨h, d, e⟩ <;>
         simp_all [progCompHOL, maxLoopRv, rvSize_progCompHOL])

/-- Procedure-body RISC-V size bounds for a `StackSem` state. -/
def CodeRvBounded {C F : Type} (Sc Sl Sr : Nat) (s : StackSemStateFiniteExact 64 C F) : Prop :=
  (∀ k p, sptLookup k s.code = some p →
    rvSize p ≤ Sc ∧ maxLoopRv p ≤ Sl ∧ (k = raiseStubLocation → rvSize p ≤ Sr)) ∧
  (∀ i, ∀ np ∈ (s.compileOracle i).2.1,
    rvSize np.2 ≤ Sc ∧ maxLoopRv np.2 ≤ Sl ∧ (np.1 = raiseStubLocation → rvSize np.2 ≤ Sr))

theorem codeRvBounded_of_compileHOL {Sc Sl Sr : Nat} {f : Spt Nat} {code : List (Nat × HolProg 64)}
    (h : ∀ np ∈ code, rvSize np.2 ≤ Sc ∧ maxLoopRv np.2 ≤ Sl ∧
      (np.1 = raiseStubLocation → rvSize np.2 ≤ Sr)) :
    ∀ k q, sptLookup k (sptFromAList (StackNames.compileHOL f code)) = some q →
      rvSize q ≤ Sc ∧ maxLoopRv q ≤ Sl ∧ (k = raiseStubLocation → rvSize q ≤ Sr) := by
  intro k q hq
  rw [sptLookup_sptFromAList] at hq
  have hm := sptAListLookup_mem hq
  simp only [StackNames.compileHOL, List.mem_map, StackNames.progCompEntryHOL] at hm
  obtain ⟨⟨k', q'⟩, hmem, he⟩ := hm
  simp only [Prod.mk.injEq] at he
  obtain ⟨rfl, rfl⟩ := he
  rw [rvSize_progCompHOL, maxLoopRv_progCompHOL]
  exact h _ hmem

theorem codeRvBounded_evaluate {C F : Type} {Sc Sl Sr : Nat} {p : HolProg 64}
    {s s' : StackSemStateFiniteExact 64 C F} {r : Option (StackSemResult 64)}
    (ev : evaluate (p, s) = (r, s')) (h : CodeRvBounded Sc Sl Sr s) :
    CodeRvBounded Sc Sl Sr s' := by
  obtain ⟨count, horacle, hcode, -⟩ :=
    Compiler.Backend.StackProps.EvaluateCodeBitmaps.evaluateCodeBitmaps p s r s' ev
  refine ⟨?_, ?_⟩
  · rw [hcode]
    have hu : ∀ (l : List (Spt (HolProg 64))) (base : Spt (HolProg 64)),
          (∀ k v, sptLookup k base = some v → rvSize v ≤ Sc ∧ maxLoopRv v ≤ Sl ∧ (k = raiseStubLocation → rvSize v ≤ Sr)) →
          (∀ m ∈ l, ∀ k v, sptLookup k m = some v → rvSize v ≤ Sc ∧ maxLoopRv v ≤ Sl ∧ (k = raiseStubLocation → rvSize v ≤ Sr)) →
          ∀ k v, sptLookup k (l.foldl sptUnion base) = some v →
            rvSize v ≤ Sc ∧ maxLoopRv v ≤ Sl ∧ (k = raiseStubLocation → rvSize v ≤ Sr) := by
      intro l
      induction l with
      | nil => intro base hb _; exact hb
      | cons m ms ih =>
        intro base hb hl
        simp only [List.foldl_cons]
        refine ih _ ?_ (fun m' hm' => hl m' (List.mem_cons_of_mem _ hm'))
        intro k v hk
        rw [sptLookup_sptUnion] at hk
        split at hk
        · rename_i w hw; cases hk; exact hb k _ hw
        · exact hl m List.mem_cons_self k v hk
    refine hu _ _ h.1 ?_
    intro m hm k v hk
    simp only [List.mem_map, List.mem_range] at hm
    obtain ⟨i, -, rfl⟩ := hm
    rw [sptLookup_sptFromAList] at hk
    exact h.2 i (k, v) (sptAListLookup_mem hk)
  · intro i np hnp
    rw [horacle] at hnp
    exact h.2 (i + count) np hnp

theorem codeRvBounded_decClock {C F : Type} {Sc Sl Sr : Nat} {s : StackSemStateFiniteExact 64 C F}
    (h : CodeRvBounded Sc Sl Sr s) : CodeRvBounded Sc Sl Sr (decClock s) := h

theorem codeRvBounded_setVar {C F : Type} {Sc Sl Sr : Nat} {s : StackSemStateFiniteExact 64 C F}
    {v : Nat} {x : WordLocW 64} (h : CodeRvBounded Sc Sl Sr s) :
    CodeRvBounded Sc Sl Sr (setVar v x s) := h

/-- Target call weight: `Sr` for `.inl raiseStubLocation`, `Sc` otherwise. -/
def callDestWeight (Sc Sr : Nat) : Nat ⊕ Nat → Nat
  | .inl d => if d = raiseStubLocation then Sr else Sc
  | .inr _ => Sc

theorem callDestWeight_destFindName (Sc Sr : Nat) (f : Spt Nat) (d : Nat ⊕ Nat) :
    callDestWeight Sc Sr (StackNames.destFindNameHOL f d) = callDestWeight Sc Sr d := by
  cases d <;> rfl

/-- Exact weighted clock-tick budget along `StackSemEvaluate.evaluate (p, s)`.
Defined by well-founded recursion on `stackSemMeasure p s`. -/
noncomputable def stackRvBudget {width : Nat} [NeZero width] {C F : Type} (Sc Sl Sr : Nat)
    (p : HolProg width) (s : StackSemStateFiniteExact width C F) : Nat :=
  match p with
  | .seq c1 c2 =>
    match (evaluate (c1, s)).1 with
    | none =>
      have _hclk : (evaluate (c1, s)).2.clock ≤ s.clock :=
        StackSemEvaluateClock.evaluateClock _ _ _ _ rfl
      stackRvBudget Sc Sl Sr c1 s + stackRvBudget Sc Sl Sr c2 (evaluate (c1, s)).2
    | some _ => stackRvBudget Sc Sl Sr c1 s
  | .ite cmp r1 ri c1 c2 =>
    match getVar r1 s, getVarImm (HolRegImm.toWordRegImm ri) s with
    | some x, some y =>
      match wordSemWordCmp cmp x y with
      | some true => stackRvBudget Sc Sl Sr c1 s
      | some false => stackRvBudget Sc Sl Sr c2 s
      | none => 0
    | _, _ => 0
  | .loop body =>
    if StackSemControl.contLoop (evaluate (body, s)).1 then
      if h0 : (evaluate (body, s)).2.clock = 0 then stackRvBudget Sc Sl Sr body s
      else
        have _hclkL : (evaluate (body, s)).2.clock ≤ s.clock :=
          StackSemEvaluateClock.evaluateClock _ _ _ _ rfl
        have _hlt : (decClock (evaluate (body, s)).2).clock < s.clock := by simp [decClock]; omega
        stackRvBudget Sc Sl Sr body s + (Sl + 2) +
          stackRvBudget Sc Sl Sr (.loop body) (decClock (evaluate (body, s)).2)
    else stackRvBudget Sc Sl Sr body s
  | .jumpLower r1 r2 dest =>
    match getVar r1 s, getVar r2 s with
    | some (.word x), some (.word y) =>
      if wordCmpHOL .lower x y then
        match findCode (.inl dest) s.regs s.code with
        | none => 0
        | some prog =>
          if h0 : s.clock = 0 then 0
          else
            have _hlt : (decClock s).clock < s.clock := by simp [decClock]; omega
            callDestWeight Sc Sr (.inl dest) + stackRvBudget Sc Sl Sr prog (decClock s)
      else 0
    | _, _ => 0
  | .rawCall dest =>
    match sptLookup dest s.code with
    | none => 0
    | some prog =>
      match destSeq prog with
      | some (_, body) =>
        if h0 : s.clock = 0 then 0
        else
          have _hlt : (decClock s).clock < s.clock := by simp [decClock]; omega
          callDestWeight Sc Sr (.inl dest) + stackRvBudget Sc Sl Sr body (decClock s)
      | none => 0
  | .call ret dest handler =>
    match ret with
    | none =>
      match findCode dest s.regs s.code with
      | none => 0
      | some prog =>
        match handler with
        | some _ => 0
        | none =>
          if h0 : s.clock = 0 then 0
          else
            have _hlt : (decClock s).clock < s.clock := by simp [decClock]; omega
            callDestWeight Sc Sr dest + stackRvBudget Sc Sl Sr prog (decClock s)
    | some (rp, link, l1, l2) =>
      match findCode dest (s.regs.eraseEq link) s.code with
      | none => 0
      | some prog =>
        if h0 : s.clock = 0 then 0
        else
          let s' := decClock (setVar link (.loc l1 l2) s)
          have _hlt1 : s'.clock < s.clock := by simp [s', decClock, setVar]; omega
          have _hlt2 : (evaluate (prog, s')).2.clock < s.clock :=
            Nat.lt_of_le_of_lt (StackSemEvaluateClock.evaluateClock _ _ _ _ rfl) _hlt1
          match (evaluate (prog, s')).1 with
          | some (.result x) =>
            if x ≠ .loc l1 l2 then callDestWeight Sc Sr dest + stackRvBudget Sc Sl Sr prog s'
            else callDestWeight Sc Sr dest + stackRvBudget Sc Sl Sr prog s' +
              stackRvBudget Sc Sl Sr rp (evaluate (prog, s')).2
          | some (.exception x) =>
            match handler with
            | none => callDestWeight Sc Sr dest + stackRvBudget Sc Sl Sr prog s'
            | some (h, hl1, hl2) =>
              if x ≠ .loc hl1 hl2 then callDestWeight Sc Sr dest + stackRvBudget Sc Sl Sr prog s'
              else callDestWeight Sc Sr dest + stackRvBudget Sc Sl Sr prog s' +
                stackRvBudget Sc Sl Sr h (evaluate (prog, s')).2
          | _ => callDestWeight Sc Sr dest + stackRvBudget Sc Sl Sr prog s'
  | .shMemOp _ _ ad =>
    match ad with
    | .addr a w =>
      match wordExp s (.op .add [.var a, .const w]) with
      | some _ => if s.clock = 0 then 0 else 1
      | none => 0
  | _ => 0
termination_by stackSemMeasure p s
decreasing_by
  all_goals
    first
    | exact Prod.Lex.right _ (seq_first_size_lt _ _)
    | exact lexNat_of_le_of_size_lt _hclk (seq_second_size_lt _ _)
    | exact Prod.Lex.right _ (if_first_size_lt (width := width) _ _ _ _ _)
    | exact Prod.Lex.right _ (if_second_size_lt (width := width) _ _ _ _ _)
    | exact Prod.Lex.right _ (loop_body_size_lt _)
    | exact Prod.Lex.left _ _ _hlt
    | exact Prod.Lex.left _ _ _hlt1
    | exact Prod.Lex.left _ _ _hlt2

theorem stackRvBudget_tick {width : Nat} [NeZero width] {C F : Type} (Sc Sl Sr : Nat)
    (s : StackSemStateFiniteExact width C F) :
    stackRvBudget Sc Sl Sr .tick s = 0 := by
  simp only [stackRvBudget]

theorem stackRvBudget_skip {width : Nat} [NeZero width] {C F : Type} (Sc Sl Sr : Nat)
    (s : StackSemStateFiniteExact width C F) :
    stackRvBudget Sc Sl Sr .skip s = 0 := by
  simp only [stackRvBudget]

theorem stackRvBudget_inst {width : Nat} [NeZero width] {C F : Type} (Sc Sl Sr : Nat)
    (i : HolInst width) (s : StackSemStateFiniteExact width C F) :
    stackRvBudget Sc Sl Sr (.inst i) s = 0 := by
  simp only [stackRvBudget]

/-- Adding extra clock to a non-timeout, non-error `StackSem` run preserves `stackRvBudget`. -/
theorem stackRvBudget_addClock {width : Nat} [NeZero width] {C F : Type} (Sc Sl Sr : Nat)
    (p : HolProg width) (s : StackSemStateFiniteExact width C F)
    (r : Option (StackSemResult width)) (s' : StackSemStateFiniteExact width C F) (extra : Nat)
    (hev : evaluate (p, s) = (r, s')) (hnt : r ≠ some .timeOut) :
    stackRvBudget Sc Sl Sr p { s with clock := s.clock + extra } = stackRvBudget Sc Sl Sr p s := by
  induction hmm : stackSemMeasure p s using (WellFounded.prod_lex Nat.lt_wfRel.wf Nat.lt_wfRel.wf).induction generalizing p s r s' with
  | _ mm ih =>
  subst hmm
  have ih' : ∀ q u rq uq, LexNat (stackSemMeasure q u) (stackSemMeasure p s) →
      evaluate (q, u) = (rq, uq) → rq ≠ some .timeOut →
      stackRvBudget Sc Sl Sr q { u with clock := u.clock + extra } = stackRvBudget Sc Sl Sr q u :=
    fun q u rq uq hlt heq hnt' => ih _ hlt q u rq uq heq hnt' rfl
  cases p with
  | seq c1 c2 =>
    rw [evaluate_seq, StackSemEvaluateClock.fixClockEvaluate] at hev
    rcases h1 : evaluate (c1, s) with ⟨r1, s1⟩
    rw [h1] at hev
    have hnt1 : r1 ≠ some .timeOut := by
      cases r1 with
      | none => simp
      | some v => simp only [Prod.mk.injEq] at hev; rw [hev.1]; exact hnt
    have hadd1 : evaluate (c1, { s with clock := s.clock + extra }) =
        (r1, { s1 with clock := s1.clock + extra }) :=
      evaluateAddClock extra c1 s r1 s1 ⟨h1, hnt1⟩
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    simp only [h1, hadd1]
    cases r1 with
    | some v =>
      exact ih' c1 s (some v) s1 (Prod.Lex.right _ (seq_first_size_lt _ _)) h1 hnt1
    | none =>
      have heq1 := ih' c1 s none s1 (Prod.Lex.right _ (seq_first_size_lt _ _)) h1 (by simp)
      have hclk1 : s1.clock ≤ s.clock := StackSemEvaluateClock.evaluateClock _ _ _ _ h1
      have hlt2 : LexNat (stackSemMeasure c2 s1) (stackSemMeasure (.seq c1 c2) s) :=
        lexNat_of_le_of_size_lt hclk1 (seq_second_size_lt _ _)
      have heq2 := ih' c2 s1 r s' hlt2 hev hnt
      rw [heq1, heq2]
  | ite cmp r1 ri c1 c2 =>
    rw [evaluate_ite] at hev
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    have hg1 : getVar r1 { s with clock := s.clock + extra } = getVar r1 s := rfl
    have hg2 : getVarImm (HolRegImm.toWordRegImm ri) { s with clock := s.clock + extra } =
        getVarImm (HolRegImm.toWordRegImm ri) s := by cases ri <;> rfl
    rw [hg1, hg2]
    cases hx : getVar r1 s <;> cases hy : getVarImm (HolRegImm.toWordRegImm ri) s <;>
      simp only [hx, hy] at hev ⊢
    rename_i vx vy
    cases hc : wordSemWordCmp cmp vx vy with
    | none => rfl
    | some b =>
      cases b with
      | true =>
        simp only [hc] at hev ⊢
        exact ih' c1 s r s' (Prod.Lex.right _ (if_first_size_lt (width := width) cmp r1 ri c1 c2)) hev hnt
      | false =>
        simp only [hc] at hev ⊢
        exact ih' c2 s r s' (Prod.Lex.right _ (if_second_size_lt (width := width) cmp r1 ri c1 c2)) hev hnt
  | loop body =>
    rw [evaluate_loop, StackSemEvaluateClock.fixClockEvaluate] at hev
    rcases h1 : evaluate (body, s) with ⟨r1, s1⟩
    rw [h1] at hev
    have hnt1 : r1 ≠ some .timeOut := by
      intro hto; subst hto; simp only [StackSemControl.contLoop, StackSemControl.exitLoop,
        Bool.false_eq_true, ↓reduceIte, Prod.mk.injEq] at hev; exact hnt hev.1.symm
    have hadd1 : evaluate (body, { s with clock := s.clock + extra }) =
        (r1, { s1 with clock := s1.clock + extra }) :=
      evaluateAddClock extra body s r1 s1 ⟨h1, hnt1⟩
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    simp only [h1, hadd1]
    have heq1 := ih' body s r1 s1 (Prod.Lex.right _ (loop_body_size_lt _)) h1 hnt1
    by_cases hcont : StackSemControl.contLoop r1 = true
    · simp only [hcont, ↓reduceIte] at hev ⊢
      by_cases h0 : s1.clock = 0
      · simp only [h0, ↓reduceIte] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
      · have h0' : s1.clock + extra ≠ 0 := by omega
        simp only [h0, ↓reduceIte] at hev
        simp only [h0', h0, ↓reduceDIte]
        have hclk1 : s1.clock ≤ s.clock := StackSemEvaluateClock.evaluateClock _ _ _ _ h1
        have hdec : decClock { s1 with clock := s1.clock + extra } =
            { decClock s1 with clock := (decClock s1).clock + extra } := by
          simp only [decClock]; congr 1; omega
        rw [hdec, heq1]
        have heq2 := ih' (.loop body) (decClock s1) r s'
          (Prod.Lex.left _ _ (by simp [decClock]; omega)) hev hnt
        rw [heq2]
    · simp only [hcont, Bool.false_eq_true, ↓reduceIte]
      exact heq1
  | jumpLower r1 r2 dest =>
    rw [evaluate_jumpLower] at hev
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    have hg1 : getVar r1 { s with clock := s.clock + extra } = getVar r1 s := rfl
    have hg2 : getVar r2 { s with clock := s.clock + extra } = getVar r2 s := rfl
    rw [hg1, hg2]
    cases hx : getVar r1 s <;> cases hy : getVar r2 s <;> simp only [hx, hy] at hev ⊢
    rename_i vx vy; cases vx <;> cases vy <;> simp only at hev ⊢
    rename_i wx wy
    by_cases hlow : wordCmpHOL .lower wx wy = true
    · simp only [hlow, ↓reduceIte] at hev ⊢
      cases hf : findCode (.inl dest) s.regs s.code with
      | none => rfl
      | some prog =>
        simp only [hf] at hev ⊢
        by_cases h0 : s.clock = 0
        · simp only [h0, ↓reduceIte] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
        · have h0' : s.clock + extra ≠ 0 := by omega
          simp only [h0, ↓reduceIte] at hev
          simp only [h0', h0, ↓reduceDIte]
          rcases h2 : evaluate (prog, decClock s) with ⟨r2, s2⟩
          rw [h2] at hev
          have hnt2 : r2 ≠ some .timeOut := by
            intro hto; subst hto; simp only [badFunReturn, Bool.false_eq_true, ↓reduceIte,
              Prod.mk.injEq] at hev; exact hnt hev.1.symm
          have hdec : decClock { s with clock := s.clock + extra } =
              { decClock s with clock := (decClock s).clock + extra } := by
            simp only [decClock]; congr 1; omega
          rw [hdec, ih' prog (decClock s) r2 s2 (Prod.Lex.left _ _ (by simp [decClock]; omega)) h2 hnt2]
    · simp only [hlow, Bool.false_eq_true, ↓reduceIte]
  | rawCall dest =>
    rw [evaluate_rawCall] at hev
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    cases hf : sptLookup dest s.code with
    | none => rfl
    | some prog =>
      simp only [hf] at hev ⊢
      cases hd : destSeq prog with
      | none => rfl
      | some pair =>
        rcases pair with ⟨p1, body⟩
        simp only [hd] at hev ⊢
        by_cases h0 : s.clock = 0
        · simp only [h0, ↓reduceIte] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
        · have h0' : s.clock + extra ≠ 0 := by omega
          simp only [h0, ↓reduceIte] at hev
          simp only [h0', h0, ↓reduceDIte]
          rcases h2 : evaluate (body, decClock s) with ⟨r2, s2⟩
          rw [h2] at hev
          have hnt2 : r2 ≠ some .timeOut := by
            intro hto; subst hto; simp only [badFunReturn, Bool.false_eq_true, ↓reduceIte,
              Prod.mk.injEq] at hev; exact hnt hev.1.symm
          have hdec : decClock { s with clock := s.clock + extra } =
              { decClock s with clock := (decClock s).clock + extra } := by
            simp only [decClock]; congr 1; omega
          rw [hdec, ih' body (decClock s) r2 s2 (Prod.Lex.left _ _ (by simp [decClock]; omega)) h2 hnt2]
  | call ret dest handler =>
    rw [evaluate_call] at hev
    rcases ret with _ | ⟨rp, link, l1, l2⟩
    · conv_lhs => rw [stackRvBudget]
      conv_rhs => rw [stackRvBudget]
      simp only at hev ⊢
      cases hf : findCode dest s.regs s.code with
      | none => rfl
      | some prog =>
        simp only [hf] at hev ⊢
        rcases handler with _ | ⟨h, hl1, hl2⟩
        · simp only at hev ⊢
          by_cases h0 : s.clock = 0
          · simp only [h0, ↓reduceIte] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
          · have h0' : s.clock + extra ≠ 0 := by omega
            simp only [h0, ↓reduceIte, StackSemEvaluateClock.fixClockEvaluate] at hev
            simp only [h0', h0, ↓reduceDIte]
            rcases h2 : evaluate (prog, decClock s) with ⟨r2, s2⟩
            rw [h2] at hev
            have hnt2 : r2 ≠ some .timeOut := by
              intro hto; subst hto; simp only [badFunReturn, Bool.false_eq_true, ↓reduceIte,
                Prod.mk.injEq] at hev; exact hnt hev.1.symm
            have hdec : decClock { s with clock := s.clock + extra } =
                { decClock s with clock := (decClock s).clock + extra } := by
              simp only [decClock]; congr 1; omega
            rw [hdec, ih' prog (decClock s) r2 s2 (Prod.Lex.left _ _ (by simp [decClock]; omega)) h2 hnt2]
        · rfl
    · conv_lhs => rw [stackRvBudget]
      conv_rhs => rw [stackRvBudget]
      simp only at hev ⊢
      cases hf : findCode dest (s.regs.eraseEq link) s.code with
      | none => rfl
      | some prog =>
        simp only [hf] at hev ⊢
        by_cases h0 : s.clock = 0
        · simp only [h0, ↓reduceIte] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
        · have h0' : s.clock + extra ≠ 0 := by omega
          simp only [h0, ↓reduceIte, StackSemEvaluateClock.fixClockEvaluate] at hev
          simp only [h0', h0, ↓reduceDIte]
          let s1 := decClock (setVar link (.loc l1 l2) s)
          rcases h2 : evaluate (prog, s1) with ⟨r2, s2⟩
          rw [h2] at hev
          have hnt2 : r2 ≠ some .timeOut := by
            intro hto; subst hto; simp only [Prod.mk.injEq] at hev; exact hnt hev.1.symm
          have hdec : decClock (setVar link (.loc l1 l2) { s with clock := s.clock + extra }) =
              { s1 with clock := s1.clock + extra } := by
            simp only [s1, decClock, setVar]; congr 1; omega
          have hadd2 : evaluate (prog, { s1 with clock := s1.clock + extra }) =
              (r2, { s2 with clock := s2.clock + extra }) :=
            evaluateAddClock extra prog s1 r2 s2 ⟨h2, hnt2⟩
          have heq2 := ih' prog s1 r2 s2 (Prod.Lex.left _ _ (by simp [s1, decClock, setVar]; omega)) h2 hnt2
          have hs2lt : s2.clock < s.clock :=
            Nat.lt_of_le_of_lt (StackSemEvaluateClock.evaluateClock _ _ _ _ h2)
              (by simp [s1, decClock, setVar]; omega)
          dsimp only
          simp only [hdec, hadd2, h2]
          rcases r2 with _ | v
          · rw [heq2]
          · cases v with
            | result x =>
              simp only at hev ⊢
              split_ifs at hev ⊢ with hx
              · rw [heq2]
              · rw [heq2, ih' rp s2 r s' (Prod.Lex.left _ _ hs2lt) hev hnt]
            | exception x =>
              rcases handler with _ | ⟨h, hl1, hl2⟩
              · simp only; rw [heq2]
              · simp only at hev ⊢
                split_ifs at hev ⊢ with hx
                · rw [heq2]
                · rw [heq2, ih' h s2 r s' (Prod.Lex.left _ _ hs2lt) hev hnt]
            | _ => simp only; rw [heq2]
  | shMemOp op reg ad =>
    rcases ad with ⟨a, w⟩
    rw [evaluate_shMemOp] at hev
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    have hwe : wordExp { s with clock := s.clock + extra } (.op .add [.var a, .const w]) =
        wordExp s (.op .add [.var a, .const w]) := by
      simp only [wordExp, List.attach, List.attachWith, List.pmap, List.map_cons, List.map_nil, getVar]
    rw [hwe]
    cases hw : wordExp s (.op .add [.var a, .const w]) with
    | none => rfl
    | some a' =>
      simp only [hw] at hev ⊢
      by_cases h0 : s.clock = 0
      · simp only [h0, ↓reduceIte] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
      · have h0' : s.clock + extra ≠ 0 := by omega
        simp only [h0', h0, ↓reduceIte]
  | _ =>
    simp only [stackRvBudget]

/-- Two non-timeout evaluations of the same program from the same state (at possibly different
clocks) have identical `stackRvBudget`. -/
theorem stackRvBudget_clock_indep {width : Nat} [NeZero width] {C F : Type} (Sc Sl Sr : Nat)
    (p : HolProg width) (s : StackSemStateFiniteExact width C F) (k1 k2 : Nat)
    (r1 r2 : Option (StackSemResult width)) (s1 s2 : StackSemStateFiniteExact width C F)
    (h1 : evaluate (p, { s with clock := k1 }) = (r1, s1)) (hnt1 : r1 ≠ some .timeOut)
    (h2 : evaluate (p, { s with clock := k2 }) = (r2, s2)) (hnt2 : r2 ≠ some .timeOut) :
    stackRvBudget Sc Sl Sr p { s with clock := k1 } =
      stackRvBudget Sc Sl Sr p { s with clock := k2 } := by
  rcases Nat.le_total k1 k2 with hle | hle
  · have h := stackRvBudget_addClock Sc Sl Sr p { s with clock := k1 } r1 s1 (k2 - k1) h1 hnt1
    let sk1 : StackSemStateFiniteExact width C F := { s with clock := k1 }
    have hkeq : { sk1 with clock := sk1.clock + (k2 - k1) } = { s with clock := k2 } := by
      simp only [sk1]; congr 1; omega
    simpa only [sk1, hkeq] using h.symm
  · have h := stackRvBudget_addClock Sc Sl Sr p { s with clock := k2 } r2 s2 (k1 - k2) h2 hnt2
    let sk2 : StackSemStateFiniteExact width C F := { s with clock := k2 }
    have hkeq : { sk2 with clock := sk2.clock + (k1 - k2) } = { s with clock := k1 } := by
      simp only [sk2]; congr 1; omega
    simpa only [sk2, hkeq] using h

/-- True when a `StackLang` program contains no `.loop`, `.call`, `.rawCall`, `.jumpLower`,
or `.shMemOp` — hence has `stackRvBudget = 0` on every state. -/
def budgetZero {width : Nat} [NeZero width] : HolProg width → Bool
  | .seq c1 c2 => budgetZero c1 && budgetZero c2
  | .ite _ _ _ c1 c2 => budgetZero c1 && budgetZero c2
  | .loop _ | .call _ _ _ | .rawCall _ | .jumpLower _ _ _ | .shMemOp _ _ _ => false
  | _ => true

theorem stackRvBudget_of_budgetZero {width : Nat} [NeZero width] {C F : Type} (Sc Sl Sr : Nat) :
    ∀ (p : HolProg width) (s : StackSemStateFiniteExact width C F), budgetZero p = true →
      stackRvBudget Sc Sl Sr p s = 0
  | .seq c1 c2, s, h => by
    simp only [budgetZero, Bool.and_eq_true] at h
    rw [stackRvBudget]
    cases (evaluate (c1, s)).1 with
    | none => simp [stackRvBudget_of_budgetZero Sc Sl Sr c1 s h.1, stackRvBudget_of_budgetZero Sc Sl Sr c2 _ h.2]
    | some _ => exact stackRvBudget_of_budgetZero Sc Sl Sr c1 s h.1
  | .ite cmp r1 ri c1 c2, s, h => by
    simp only [budgetZero, Bool.and_eq_true] at h
    rw [stackRvBudget]
    cases getVar r1 s <;> cases getVarImm (HolRegImm.toWordRegImm ri) s <;> try rfl
    dsimp only
    rename_i vx vy
    cases wordSemWordCmp cmp vx vy with
    | none => rfl
    | some b => cases b <;> [exact stackRvBudget_of_budgetZero Sc Sl Sr c2 s h.2; exact stackRvBudget_of_budgetZero Sc Sl Sr c1 s h.1]
  | .loop _, _, h | .call _ _ _, _, h | .rawCall _, _, h | .jumpLower _ _ _, _, h | .shMemOp _ _ _, _, h => by
    simp [budgetZero] at h
  | .skip, _, _ | .inst _, _, _ | .get _ _, _, _ | .set _ _, _, _ | .opCurrHeap _ _ _, _, _
  | .tick, _, _ | .ret _, _, _ | .raise _, _, _ | .break _, _, _
  | .continue _, _, _ | .locValue _ _ _, _, _ | .alloc _, _, _ | .storeConsts _ _ _, _, _
  | .stackAlloc _, _, _ | .stackFree _, _, _ | .stackLoad _ _, _, _ | .stackLoadAny _ _, _, _
  | .stackStore _ _, _, _ | .stackStoreAny _ _, _, _ | .stackGetSize _, _, _ | .stackSetSize _, _, _
  | .bitmapLoad _ _, _, _ | .halt _, _, _
  | .ffi _ _ _ _ _ _, _, _ | .install _ _ _ _ _, _, _ | .codeBufferWrite _ _, _, _
  | .dataBufferWrite _ _, _, _ => by simp only [stackRvBudget]

theorem stackRvBudget_seq_budgetZero_none {width : Nat} [NeZero width] {C F : Type} (Sc Sl Sr : Nat)
    {p1 p2 : HolProg width} {s s1 : StackSemStateFiniteExact width C F}
    (hb : budgetZero p1 = true) (h1 : evaluate (p1, s) = (none, s1)) :
    stackRvBudget Sc Sl Sr (.seq p1 p2) s = stackRvBudget Sc Sl Sr p2 s1 := by
  rw [stackRvBudget]; simp only [h1, stackRvBudget_of_budgetZero Sc Sl Sr p1 s hb, Nat.zero_add]

theorem stackRvBudget_seq_budgetZero_some {width : Nat} [NeZero width] {C F : Type} (Sc Sl Sr : Nat)
    {p1 p2 : HolProg width} {s s1 : StackSemStateFiniteExact width C F} {x : StackSemResult width}
    (hb : budgetZero p1 = true) (h1 : evaluate (p1, s) = (some x, s1)) :
    stackRvBudget Sc Sl Sr (.seq p1 p2) s = 0 := by
  rw [stackRvBudget]; simp only [h1, stackRvBudget_of_budgetZero Sc Sl Sr p1 s hb]

/-- Any non-error, non-timeout `StackSem` evaluation has `stackRvBudget ≤ Sc * (s.clock - s'.clock)`
whenever `Sl + 2 ≤ Sc`, `Sr ≤ Sc`, and `1 ≤ Sc`. In particular, a `0`-tick run has `stackRvBudget = 0`
and a `≤ 1`-tick run has `stackRvBudget ≤ Sc`. -/
theorem stackRvBudget_le_mul_clock {width : Nat} [NeZero width] {C F : Type} (Sc Sl Sr : Nat)
    (hSl : Sl + 2 ≤ Sc) (hSr : Sr ≤ Sc) (h1 : 1 ≤ Sc)
    (p : HolProg width) (s : StackSemStateFiniteExact width C F)
    (r : Option (StackSemResult width)) (s' : StackSemStateFiniteExact width C F)
    (hev : evaluate (p, s) = (r, s')) (hne : r ≠ some .error) (hnt : r ≠ some .timeOut) :
    stackRvBudget Sc Sl Sr p s ≤ Sc * (s.clock - s'.clock) := by
  have hcdw : ∀ d, callDestWeight Sc Sr d ≤ Sc := by
    intro d; cases d with
    | inl n => simp only [callDestWeight]; split_ifs <;> omega
    | inr _ => exact le_rfl
  induction hmm : stackSemMeasure p s using (WellFounded.prod_lex Nat.lt_wfRel.wf Nat.lt_wfRel.wf).induction generalizing p s r s' with
  | _ mm ih =>
  subst hmm
  have ih' : ∀ q u rq uq, LexNat (stackSemMeasure q u) (stackSemMeasure p s) →
      evaluate (q, u) = (rq, uq) → rq ≠ some .error → rq ≠ some .timeOut →
      stackRvBudget Sc Sl Sr q u ≤ Sc * (u.clock - uq.clock) :=
    fun q u rq uq hlt heq hne' hnt' => ih _ hlt q u rq uq heq hne' hnt' rfl
  cases p with
  | seq c1 c2 =>
    rw [evaluate_seq, StackSemEvaluateClock.fixClockEvaluate] at hev
    rcases he1 : evaluate (c1, s) with ⟨r1, s1⟩
    rw [he1] at hev
    rw [stackRvBudget]; simp only [he1]
    have hc1 := StackSemEvaluateClock.evaluateClock _ _ _ _ he1
    cases r1 with
    | none =>
      have hc2 := StackSemEvaluateClock.evaluateClock _ _ _ _ hev
      have hb1 := ih' c1 s none s1 (Prod.Lex.right _ (seq_first_size_lt _ _)) he1 (by simp) (by simp)
      have hlt2 : LexNat (stackSemMeasure c2 s1) (stackSemMeasure (.seq c1 c2) s) :=
        lexNat_of_le_of_size_lt hc1 (seq_second_size_lt _ _)
      have hb2 := ih' c2 s1 r s' hlt2 hev hne hnt
      have hsub : s.clock - s'.clock = (s.clock - s1.clock) + (s1.clock - s'.clock) := by omega
      dsimp only
      rw [hsub, Nat.mul_add]; omega
    | some v =>
      simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
      exact ih' c1 s (some v) s1 (Prod.Lex.right _ (seq_first_size_lt _ _)) he1 hne hnt
  | ite cmp r1 ri c1 c2 =>
    rw [evaluate_ite] at hev
    rw [stackRvBudget]
    cases hx : getVar r1 s <;> cases hy : getVarImm (HolRegImm.toWordRegImm ri) s <;>
      simp only [hx, hy] at hev ⊢
    · exact Nat.zero_le _
    · exact Nat.zero_le _
    · exact Nat.zero_le _
    · rename_i vx vy; cases hc : wordSemWordCmp cmp vx vy with
      | none => exact Nat.zero_le _
      | some b =>
        cases b with
        | true =>
          simp only [hc] at hev ⊢
          exact ih' c1 s r s' (Prod.Lex.right _ (if_first_size_lt (width := width) cmp r1 ri c1 c2)) hev hne hnt
        | false =>
          simp only [hc] at hev ⊢
          exact ih' c2 s r s' (Prod.Lex.right _ (if_second_size_lt (width := width) cmp r1 ri c1 c2)) hev hne hnt
  | loop body =>
    rw [evaluate_loop, StackSemEvaluateClock.fixClockEvaluate] at hev
    rcases he1 : evaluate (body, s) with ⟨r1, s1⟩
    rw [he1] at hev
    rw [stackRvBudget]; simp only [he1]
    have hc1 := StackSemEvaluateClock.evaluateClock _ _ _ _ he1
    by_cases hcont : StackSemControl.contLoop r1 = true
    · simp only [hcont, ↓reduceIte] at hev ⊢
      have hne1 : r1 ≠ some .error := by rintro rfl; simp [StackSemControl.contLoop] at hcont
      have hnt1 : r1 ≠ some .timeOut := by rintro rfl; simp [StackSemControl.contLoop] at hcont
      have hb1 := ih' body s r1 s1 (Prod.Lex.right _ (loop_body_size_lt _)) he1 hne1 hnt1
      by_cases h0 : s1.clock = 0
      · simp only [h0, ↓reduceIte] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
      · simp only [h0, ↓reduceIte] at hev
        simp only [h0, ↓reduceDIte]
        have hc2 := StackSemEvaluateClock.evaluateClock _ _ _ _ hev
        simp only [decClock] at hc2
        have hb2 := ih' (.loop body) (decClock s1) r s'
          (Prod.Lex.left _ _ (by simp [decClock]; omega)) hev hne hnt
        have hsub : s.clock - s'.clock = (s.clock - s1.clock) + 1 + ((decClock s1).clock - s'.clock) := by
          simp only [decClock]; omega
        rw [hsub, Nat.mul_add, Nat.mul_add, Nat.mul_one]; omega
    · simp only [hcont, Bool.false_eq_true, ↓reduceIte] at hev ⊢
      simp only [Prod.mk.injEq] at hev
      have hne1 : r1 ≠ some .error := by
        rintro rfl; simp [StackSemControl.exitLoop] at hev; exact hne hev.1.symm
      have hnt1 : r1 ≠ some .timeOut := by
        rintro rfl; simp [StackSemControl.exitLoop] at hev; exact hnt hev.1.symm
      have hb1 := ih' body s r1 s1 (Prod.Lex.right _ (loop_body_size_lt _)) he1 hne1 hnt1
      rw [← hev.2]; exact hb1
  | jumpLower r1 r2 dest =>
    rw [evaluate_jumpLower] at hev
    rw [stackRvBudget]
    cases hx : getVar r1 s <;> cases hy : getVar r2 s <;> simp only [hx, hy] at hev ⊢
    · exact Nat.zero_le _
    · exact Nat.zero_le _
    · exact Nat.zero_le _
    · rename_i vx vy; cases vx <;> cases vy <;> simp only at hev ⊢
      · rename_i wx wy
        by_cases hlow : wordCmpHOL .lower wx wy = true
        · simp only [hlow, ↓reduceIte] at hev ⊢
          cases hf : findCode (.inl dest) s.regs s.code with
          | none => exact Nat.zero_le _
          | some prog =>
            simp only [hf] at hev ⊢
            by_cases h0 : s.clock = 0
            · simp only [h0, ↓reduceIte] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
            · simp only [h0, ↓reduceIte] at hev; simp only [h0, ↓reduceDIte]
              rcases h2 : evaluate (prog, decClock s) with ⟨r2, s2⟩
              rw [h2] at hev
              split_ifs at hev with hbad
              · exact absurd (Prod.mk.inj hev).1.symm hne
              · simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
                have hc2 := StackSemEvaluateClock.evaluateClock _ _ _ _ h2
                simp only [decClock] at hc2
                have hb2 := ih' prog (decClock s) r2 s2
                  (Prod.Lex.left _ _ (by simp [decClock]; omega)) h2 hne hnt
                have hsub : s.clock - s2.clock = 1 + ((decClock s).clock - s2.clock) := by
                  simp only [decClock]; omega
                have := hcdw (.inl dest)
                rw [hsub, Nat.mul_add, Nat.mul_one]; omega
        · simp only [hlow, Bool.false_eq_true, ↓reduceIte]; exact Nat.zero_le _
      all_goals exact Nat.zero_le _
  | rawCall dest =>
    rw [evaluate_rawCall] at hev
    rw [stackRvBudget]
    cases hf : sptLookup dest s.code with
    | none => exact Nat.zero_le _
    | some prog =>
      simp only [hf] at hev ⊢
      cases hd : destSeq prog with
      | none => exact Nat.zero_le _
      | some pair =>
        rcases pair with ⟨p1, body⟩
        simp only [hd] at hev ⊢
        by_cases h0 : s.clock = 0
        · simp only [h0, ↓reduceIte] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
        · simp only [h0, ↓reduceIte] at hev; simp only [h0, ↓reduceDIte]
          rcases h2 : evaluate (body, decClock s) with ⟨r2, s2⟩
          rw [h2] at hev
          split_ifs at hev with hbad
          · exact absurd (Prod.mk.inj hev).1.symm hne
          · simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
            have hc2 := StackSemEvaluateClock.evaluateClock _ _ _ _ h2
            simp only [decClock] at hc2
            have hb2 := ih' body (decClock s) r2 s2
              (Prod.Lex.left _ _ (by simp [decClock]; omega)) h2 hne hnt
            have hsub : s.clock - s2.clock = 1 + ((decClock s).clock - s2.clock) := by
              simp only [decClock]; omega
            have := hcdw (.inl dest)
            rw [hsub, Nat.mul_add, Nat.mul_one]; omega
  | call ret dest handler =>
    rw [evaluate_call] at hev
    rcases ret with _ | ⟨rp, link, l1, l2⟩
    · rw [stackRvBudget]
      simp only at hev ⊢
      cases hf : findCode dest s.regs s.code with
      | none => exact Nat.zero_le _
      | some prog =>
        simp only [hf] at hev ⊢
        rcases handler with _ | ⟨h, hl1, hl2⟩
        · simp only at hev ⊢
          by_cases h0 : s.clock = 0
          · simp only [h0, ↓reduceIte] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
          · simp only [h0, ↓reduceIte, StackSemEvaluateClock.fixClockEvaluate] at hev; simp only [h0, ↓reduceDIte]
            rcases h2 : evaluate (prog, decClock s) with ⟨r2, s2⟩
            rw [h2] at hev
            split_ifs at hev with hbad
            · exact absurd (Prod.mk.inj hev).1.symm hne
            · simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
              have hc2 := StackSemEvaluateClock.evaluateClock _ _ _ _ h2
              simp only [decClock] at hc2
              have hb2 := ih' prog (decClock s) r2 s2
                (Prod.Lex.left _ _ (by simp [decClock]; omega)) h2 hne hnt
              have hsub : s.clock - s2.clock = 1 + ((decClock s).clock - s2.clock) := by
                simp only [decClock]; omega
              have := hcdw dest
              rw [hsub, Nat.mul_add, Nat.mul_one]; omega
        · exact Nat.zero_le _
    · rw [stackRvBudget]
      simp only at hev ⊢
      cases hf : findCode dest (s.regs.eraseEq link) s.code with
      | none => exact Nat.zero_le _
      | some prog =>
        simp only [hf] at hev ⊢
        by_cases h0 : s.clock = 0
        · simp only [h0, ↓reduceIte] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
        · simp only [h0, ↓reduceIte, StackSemEvaluateClock.fixClockEvaluate] at hev; simp only [h0, ↓reduceDIte]
          let s1 := decClock (setVar link (.loc l1 l2) s)
          rcases h2 : evaluate (prog, s1) with ⟨r2, s2⟩
          rw [h2] at hev
          have hne2 : r2 ≠ some .error := by
            rintro rfl; simp only [Prod.mk.injEq] at hev; exact hne hev.1.symm
          have hnt2 : r2 ≠ some .timeOut := by
            rintro rfl; simp only [Prod.mk.injEq] at hev; exact hnt hev.1.symm
          have hc2 := StackSemEvaluateClock.evaluateClock _ _ _ _ h2
          have hs1clk : s1.clock = s.clock - 1 := rfl
          have hb2 := ih' prog s1 r2 s2 (Prod.Lex.left _ _ (by omega)) h2 hne2 hnt2
          have := hcdw dest
          dsimp only [s1] at hb2 ⊢
          rcases r2 with _ | v
          · exact absurd (Prod.mk.inj hev).1.symm hne
          · cases v with
            | result x =>
              simp only at hev ⊢
              split_ifs at hev ⊢ with hx
              · exact absurd (Prod.mk.inj hev).1.symm hne
              · have hc3 := StackSemEvaluateClock.evaluateClock _ _ _ _ hev
                have hb3 := ih' rp s2 r s' (Prod.Lex.left _ _ (by omega)) hev hne hnt
                have hsub : s.clock - s'.clock = 1 + ((decClock (setVar link (.loc l1 l2) s)).clock - s2.clock) + (s2.clock - s'.clock) := by
                  simp only [decClock, setVar]; omega
                rw [hsub, Nat.mul_add, Nat.mul_add, Nat.mul_one]; omega
            | exception x =>
              rcases handler with _ | ⟨h, hl1, hl2⟩
              · dsimp only
                simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
                have hsub : s.clock - s2.clock = 1 + ((decClock (setVar link (.loc l1 l2) s)).clock - s2.clock) := by
                  simp only [decClock, setVar]; omega
                rw [hsub, Nat.mul_add, Nat.mul_one]; omega
              · simp only at hev ⊢
                split_ifs at hev ⊢ with hx
                · exact absurd (Prod.mk.inj hev).1.symm hne
                · have hc3 := StackSemEvaluateClock.evaluateClock _ _ _ _ hev
                  have hb3 := ih' h s2 r s' (Prod.Lex.left _ _ (by omega)) hev hne hnt
                  have hsub : s.clock - s'.clock = 1 + ((decClock (setVar link (.loc l1 l2) s)).clock - s2.clock) + (s2.clock - s'.clock) := by
                    simp only [decClock, setVar]; omega
                  rw [hsub, Nat.mul_add, Nat.mul_add, Nat.mul_one]; omega
            | halt _ | timeOut | finalFFI _ =>
              dsimp only
              simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
              have hsub : s.clock - s2.clock = 1 + ((decClock (setVar link (.loc l1 l2) s)).clock - s2.clock) := by
                simp only [decClock, setVar]; omega
              rw [hsub, Nat.mul_add, Nat.mul_one]; omega
            | _ => exact absurd (Prod.mk.inj hev).1.symm hne
  | shMemOp op reg ad =>
    rcases ad with ⟨a, w⟩
    rw [evaluate_shMemOp] at hev
    rw [stackRvBudget]
    cases hw : wordExp s (.op .add [.var a, .const w]) with
    | none => exact Nat.zero_le _
    | some addr =>
      simp only [hw] at hev ⊢
      by_cases h0 : s.clock = 0
      · simp only [h0, ↓reduceIte] at hev; exact absurd (Prod.mk.inj hev).1.symm hnt
      · simp only [h0, ↓reduceIte] at hev ⊢
        have hclk' : s'.clock ≤ (decClock s).clock :=
          StackSemClock.shMemOpClock op reg addr (decClock s) s' r hev
        have hsub : 1 ≤ s.clock - s'.clock := by simp only [decClock] at hclk'; omega
        exact Nat.le_trans h1 (Nat.le_mul_of_pos_right Sc (by omega))
  | _ => simp only [stackRvBudget]; exact Nat.zero_le _

/-- `stackRvBudget` is monotone in `Sc`. -/
theorem stackRvBudget_mono_Sc {width : Nat} [NeZero width] {C F : Type}
    {Sc Sc' : Nat} (hSc : Sc ≤ Sc') (Sl Sr : Nat)
    (p : HolProg width) (s : StackSemStateFiniteExact width C F) :
    stackRvBudget Sc Sl Sr p s ≤ stackRvBudget Sc' Sl Sr p s := by
  have hcdw : ∀ d, callDestWeight Sc Sr d ≤ callDestWeight Sc' Sr d := by
    intro d; cases d with
    | inl n => simp only [callDestWeight]; split_ifs <;> omega
    | inr _ => exact hSc
  induction hmm : stackSemMeasure p s using
      (WellFounded.prod_lex Nat.lt_wfRel.wf Nat.lt_wfRel.wf).induction generalizing p s with
  | _ mm ih =>
  subst hmm
  have ih' : ∀ q u, LexNat (stackSemMeasure q u) (stackSemMeasure p s) →
      stackRvBudget Sc Sl Sr q u ≤ stackRvBudget Sc' Sl Sr q u :=
    fun q u hlt => ih _ hlt q u rfl
  cases p with
  | seq c1 c2 =>
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    have hb1 := ih' c1 s (Prod.Lex.right _ (seq_first_size_lt _ _))
    cases (evaluate (c1, s)).1 with
    | some _ => exact hb1
    | none =>
      have hc1 : (evaluate (c1, s)).2.clock ≤ s.clock :=
        StackSemEvaluateClock.evaluateClock _ _ _ _ rfl
      have hb2 := ih' c2 (evaluate (c1, s)).2 (lexNat_of_le_of_size_lt hc1 (seq_second_size_lt _ _))
      exact Nat.add_le_add hb1 hb2
  | ite cmp r1 ri c1 c2 =>
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    cases getVar r1 s <;> cases getVarImm (HolRegImm.toWordRegImm ri) s <;> try exact le_rfl
    dsimp only
    rename_i vx vy
    cases wordSemWordCmp cmp vx vy with
    | none => exact le_rfl
    | some b =>
      cases b with
      | true => exact ih' c1 s (Prod.Lex.right _ (if_first_size_lt (width := width) cmp r1 ri c1 c2))
      | false => exact ih' c2 s (Prod.Lex.right _ (if_second_size_lt (width := width) cmp r1 ri c1 c2))
  | loop body =>
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    have hb1 := ih' body s (Prod.Lex.right _ (loop_body_size_lt _))
    split_ifs with hcont h0
    · exact hb1
    · have hc1 : (evaluate (body, s)).2.clock ≤ s.clock :=
        StackSemEvaluateClock.evaluateClock _ _ _ _ rfl
      have hb2 := ih' (.loop body) (decClock (evaluate (body, s)).2)
        (Prod.Lex.left _ _ (by simp [decClock]; omega))
      dsimp only; omega
    · exact hb1
  | jumpLower r1 r2 dest =>
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    cases getVar r1 s with
    | none => exact Nat.zero_le _
    | some vx =>
      cases getVar r2 s with
      | none => cases vx <;> exact Nat.zero_le _
      | some vy =>
        cases vx with
        | loc _ _ => exact Nat.zero_le _
        | word wx =>
          cases vy with
          | loc _ _ => exact Nat.zero_le _
          | word wy =>
            dsimp only
            by_cases hlow : wordCmpHOL .lower wx wy = true
            · simp only [hlow, ↓reduceIte]
              cases findCode (.inl dest) s.regs s.code with
              | none => exact Nat.zero_le _
              | some prog =>
                dsimp only
                split_ifs with h0
                · exact Nat.zero_le _
                · have hb := ih' prog (decClock s) (Prod.Lex.left _ _ (by simp [decClock]; omega))
                  exact Nat.add_le_add (hcdw _) hb
            · simp only [hlow, Bool.false_eq_true, ↓reduceIte]; exact Nat.zero_le _
  | rawCall dest =>
    conv_lhs => rw [stackRvBudget]
    conv_rhs => rw [stackRvBudget]
    cases sptLookup dest s.code with
    | none => exact le_rfl
    | some prog =>
      dsimp only
      cases destSeq prog with
      | none => exact le_rfl
      | some pair =>
        rcases pair with ⟨p1, body⟩
        dsimp only
        split_ifs with h0
        · exact le_rfl
        · have hb := ih' body (decClock s) (Prod.Lex.left _ _ (by simp [decClock]; omega))
          exact Nat.add_le_add (hcdw _) hb
  | call ret dest handler =>
    rcases ret with _ | ⟨rp, link, l1, l2⟩
    · conv_lhs => rw [stackRvBudget]
      conv_rhs => rw [stackRvBudget]
      cases findCode dest s.regs s.code with
      | none => exact le_rfl
      | some prog =>
        dsimp only
        rcases handler with _ | ⟨h, hl1, hl2⟩
        · dsimp only
          split_ifs with h0
          · exact le_rfl
          · have hb := ih' prog (decClock s) (Prod.Lex.left _ _ (by simp [decClock]; omega))
            exact Nat.add_le_add (hcdw _) hb
        · exact le_rfl
    · conv_lhs => rw [stackRvBudget]
      conv_rhs => rw [stackRvBudget]
      cases findCode dest (s.regs.eraseEq link) s.code with
      | none => exact le_rfl
      | some prog =>
        dsimp only
        split_ifs with h0
        · exact le_rfl
        · let s1 := decClock (setVar link (.loc l1 l2) s)
          have hs1lt : s1.clock < s.clock := by simp [s1, decClock, setVar]; omega
          have hs2lt : (evaluate (prog, s1)).2.clock < s.clock :=
            Nat.lt_of_le_of_lt (StackSemEvaluateClock.evaluateClock _ _ _ _ rfl) hs1lt
          have hb1 := ih' prog s1 (Prod.Lex.left _ _ hs1lt)
          have hw := hcdw dest
          dsimp only [s1] at hb1 ⊢
          rcases (evaluate (prog, s1)).1 with _ | v
          · dsimp only; omega
          · cases v with
            | result x =>
              dsimp only
              split_ifs
              · omega
              · have hb2 := ih' rp (evaluate (prog, s1)).2 (Prod.Lex.left _ _ hs2lt)
                dsimp only [s1] at hb2; omega
            | exception x =>
              rcases handler with _ | ⟨h, hl1, hl2⟩
              · dsimp only; omega
              · dsimp only
                split_ifs
                · omega
                · have hb2 := ih' h (evaluate (prog, s1)).2 (Prod.Lex.left _ _ hs2lt)
                  dsimp only [s1] at hb2; omega
            | _ => dsimp only; omega
  | shMemOp _ _ ad =>
    rcases ad with ⟨a, w⟩
    simp only [stackRvBudget]; exact le_rfl
  | _ =>
    simp only [stackRvBudget]; exact le_rfl

/-- Any non-error, non-timeout `StackSem` evaluation that consumes `0` clock ticks has
`stackRvBudget = 0` (for arbitrary weights `Sc Sl Sr`). -/
theorem stackRvBudget_eq_zero_of_clock_eq {width : Nat} [NeZero width] {C F : Type} (Sc Sl Sr : Nat)
    (p : HolProg width) (s : StackSemStateFiniteExact width C F)
    (r : Option (StackSemResult width)) (s' : StackSemStateFiniteExact width C F)
    (hev : evaluate (p, s) = (r, s')) (hne : r ≠ some .error) (hnt : r ≠ some .timeOut)
    (hclk : s'.clock = s.clock) :
    stackRvBudget Sc Sl Sr p s = 0 := by
  let Sc' := max (max Sc (Sl + 2)) (max Sr 1)
  have hmono := stackRvBudget_mono_Sc (Sc := Sc) (Sc' := Sc') (by omega) Sl Sr p s
  have hmul := stackRvBudget_le_mul_clock Sc' Sl Sr (by omega) (by omega) (by omega) p s r s' hev hne hnt
  rw [hclk, Nat.sub_self, Nat.mul_zero] at hmul
  omega

end InitECandidate.Solver.RvBound

#print axioms InitECandidate.Solver.RvBound.rvSize_progCompHOL
#print axioms InitECandidate.Solver.RvBound.maxLoopRv_progCompHOL
#print axioms InitECandidate.Solver.RvBound.codeRvBounded_evaluate
#print axioms InitECandidate.Solver.RvBound.stackRvBudget_addClock
#print axioms InitECandidate.Solver.RvBound.stackRvBudget_clock_indep
#print axioms InitECandidate.Solver.RvBound.stackRvBudget_of_budgetZero
#print axioms InitECandidate.Solver.RvBound.stackRvBudget_le_mul_clock
#print axioms InitECandidate.Solver.RvBound.stackRvBudget_eq_zero_of_clock_eq
