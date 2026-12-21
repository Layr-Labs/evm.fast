import InitECandidate.Solver.RvBound.WordBudget
import Flapjack.Compiler.Backend.Semantics.WordSem.Props.EvaluateAddClock
import Flapjack.Compiler.Backend.Semantics.WordSem.Props.PermuteSwapStack
import Flapjack.Compiler.Backend.WordToWord.Proofs.NoInstallCompileSingle

/-!
# Properties of `wordRvBudget`

Structural lemmas, clock-addition invariance, compile-fields frame invariance, and
permutation/stack-permutation invariance for `wordRvBudget Sc Sl Sr`.
-/

set_option autoImplicit false

namespace InitECandidate.Solver.RvBound

open Flapjack Flapjack.WordSemStateFiniteExact Flapjack.WordProps
open Flapjack.Compiler.Backend.WordToWord Flapjack.Compiler.Encoders.Asm
open Basis.Pure.MlString

section Basic
variable {width : Nat} [NeZero width] {C F : Type}
variable (Sc Sl Sr : Nat)

@[simp] theorem wordRvBudget_skip (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr .skip s = 0 := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_tick (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr .tick s = 0 := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_move (pri : Nat) (ms : List (Nat × Nat))
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.move pri ms) s = 0 := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_inst (i : WordLangInst (BitVec width))
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.inst i) s = 0 := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_assign (v : Nat) (e : WordLangExpHOL (BitVec width))
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.assign v e) s = 0 := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_get (v : Nat) (st : WordStoreHOL)
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.get v st) s = 0 := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_set (st : WordStoreHOL) (e : WordLangExpHOL (BitVec width))
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.set st e) s = 0 := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_store (e : WordLangExpHOL (BitVec width)) (v : Nat)
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.store e v) s = 0 := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_alloc (v : Nat) (ns : WordLangCutsetsHOL)
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.alloc v ns) s = 0 := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_storeConsts (a b c d : Nat) (ws : List (Bool × BitVec width))
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.storeConsts a b c d ws) s = 0 := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_raise (v : Nat) (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.raise v) s = Sr := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_return (v : Nat) (vs : List Nat)
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.return v vs) s = 0 := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_break (v : Nat) (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.break v) s = 0 := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_continue (v : Nat) (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.continue v) s = 0 := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_opCurrHeap (op : BinOp) (d s1 : Nat)
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.opCurrHeap op d s1) s = 0 := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_locValue (r l : Nat) (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.locValue r l) s = 0 := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_install (a b c d : Nat) (ns : WordLangCutsetsHOL)
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.install a b c d ns) s = 0 := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_codeBufferWrite (a b : Nat)
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.codeBufferWrite a b) s = 0 := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_dataBufferWrite (a b : Nat)
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.dataBufferWrite a b) s = 0 := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_ffi (f : MlString) (a b c d : Nat) (ns : WordLangCutsetsHOL)
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.ffi f a b c d ns) s = 0 := by simp [wordRvBudget]

@[simp] theorem wordRvBudget_shareInst (op : WordMemOp) (v : Nat)
    (e : WordLangExpHOL (BitVec width)) (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.shareInst op v e) s = 1 := by simp [wordRvBudget]

theorem wordRvBudget_seq_eq (c1 c2 : WordLangProgHOL (BitVec width))
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.seq c1 c2) s =
      match evaluate c1 s with
      | (none, s1) => wordRvBudget Sc Sl Sr c1 s + wordRvBudget Sc Sl Sr c2 s1
      | (some _, _) => wordRvBudget Sc Sl Sr c1 s := by
  rw [wordRvBudget]
  have hf := fix_clock_evaluate s c1
  rcases h : evaluate c1 s with ⟨r1, s1⟩
  rw [h] at hf
  split
  · rename_i s1' hm; rw [hf] at hm; cases hm; rfl
  · rename_i v s1' hm; rw [hf] at hm; cases hm; rfl

theorem wordRvBudget_ite_eq (cmp : Cmp) (r1 : Nat) (ri : WordRegImm (BitVec width))
    (c1 c2 : WordLangProgHOL (BitVec width)) (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.ite cmp r1 ri c1 c2) s =
      match getVar r1 s, getVarImm ri s with
      | some x, some y =>
          match wordSemWordCmp cmp x y with
          | some true => wordRvBudget Sc Sl Sr c1 s
          | some false => wordRvBudget Sc Sl Sr c2 s
          | none => 0
      | _, _ => 0 := by
  rw [wordRvBudget.eq_def]; simp only
  cases getVar r1 s <;> cases getVarImm ri s <;> rfl

theorem wordRvBudget_call_eq
    (ret : Option (List Nat × WordLangCutsetsHOL × WordLangProgHOL (BitVec width) × Nat × Nat))
    (dest : Option Nat) (args : List Nat)
    (handler : Option (Nat × WordLangProgHOL (BitVec width) × Nat × Nat))
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.call ret dest args handler) s =
      match getVars args s with
      | none => 0
      | some xs =>
          if wordSemBadDestArgs dest args then 0
          else
            match wordSemFindCode dest (wordSemAddRetLoc ret xs) s.code s.stackSize with
            | none => 0
            | some (args1, prog, ss) =>
                match ret with
                | none =>
                    match handler with
                    | none =>
                        if s.clock = 0 then 0
                        else Sc + wordRvBudget Sc Sl Sr prog
                          (WordSemStateFiniteExact.callEnv args1 ss (decClock s))
                    | some _ => 0
                | some (n, names, retHandler, l1, l2) =>
                    if sptDomainEmpty names.1 ∨ ¬ n.Nodup then 0
                    else
                      match wordSemCutEnvs names s.locals with
                      | none => 0
                      | some envs =>
                          if s.clock = 0 then 0
                          else
                            let s0 := WordSemStateFiniteExact.callEnv args1 ss
                              (pushEnv envs handler (decClock s))
                            match evaluate prog s0 with
                            | (some (.result x ys), s2) =>
                                if x ≠ .loc l1 l2 ∨ ys.length ≠ n.length then
                                  Sc + wordRvBudget Sc Sl Sr prog s0
                                else
                                  match popEnv s2 with
                                  | none => Sc + wordRvBudget Sc Sl Sr prog s0
                                  | some s1 =>
                                      if sptDomainEqUnion s1.locals envs.1 envs.2 then
                                        Sc + wordRvBudget Sc Sl Sr prog s0 +
                                          wordRvBudget Sc Sl Sr retHandler (setVars n ys s1)
                                      else Sc + wordRvBudget Sc Sl Sr prog s0
                            | (some (.exception x y), s2) =>
                                match handler with
                                | none => Sc + wordRvBudget Sc Sl Sr prog s0
                                | some (hn, hprog, hl1, hl2) =>
                                    if x ≠ .loc hl1 hl2 then Sc + wordRvBudget Sc Sl Sr prog s0
                                    else if sptDomainEqUnion s2.locals envs.1 envs.2 then
                                      Sc + wordRvBudget Sc Sl Sr prog s0 +
                                        wordRvBudget Sc Sl Sr hprog (setVar hn y s2)
                                    else Sc + wordRvBudget Sc Sl Sr prog s0
                            | (_, _) => Sc + wordRvBudget Sc Sl Sr prog s0 := by
  rw [wordRvBudget.eq_def]; simp only
  cases getVars args s; · rfl
  rename_i xs; simp only
  by_cases hbad : wordSemBadDestArgs dest args = true
  · simp [hbad]
  simp only [hbad, Bool.false_eq_true, ↓reduceIte]
  cases wordSemFindCode dest (wordSemAddRetLoc ret xs) s.code s.stackSize; · rfl
  rename_i triple; rcases triple with ⟨args1, prog, ss⟩; simp only
  cases ret; · rfl
  rename_i rv; rcases rv with ⟨n, names, retHandler, l1, l2⟩; simp only
  by_cases hdom : sptDomainEmpty names.1 ∨ ¬ n.Nodup
  · simp [hdom]
  simp only [hdom, ↓reduceIte]
  cases wordSemCutEnvs names s.locals; · rfl
  rename_i envs; simp only
  by_cases hz : s.clock = 0
  · simp [hz]
  simp only [hz, ↓reduceDIte, ↓reduceIte]
  set s0 := WordSemStateFiniteExact.callEnv args1 ss (pushEnv envs handler (decClock s))
  split
  · rename_i x ys s2 hm; rw [fix_clock_evaluate] at hm; rw [hm]; simp only
    by_cases hbr : x ≠ .loc l1 l2 ∨ ys.length ≠ n.length
    · simp [hbr]
    simp only [hbr, ↓reduceIte]
    split
    · rename_i hm2; rw [hm2]
    · rename_i s1 hm2; rw [hm2]
  · rename_i x y s2 hm; rw [fix_clock_evaluate] at hm; rw [hm]; rfl
  · rename_i rP s2 hne1 hne2 hm; rw [fix_clock_evaluate] at hm; rw [hm]
    cases rP with
    | none => rfl
    | some v =>
      cases v with
      | result x ys => exact absurd rfl (hne1 x ys)
      | exception x y => exact absurd rfl (hne2 x y)
      | _ => rfl

theorem wordRvBudget_seq_assoc (c1 c2 c3 : WordLangProgHOL (BitVec width))
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.seq (.seq c1 c2) c3) s =
      wordRvBudget Sc Sl Sr (.seq c1 (.seq c2 c3)) s := by
  rw [wordRvBudget_seq_eq, wordRvBudget_seq_eq, wordRvBudget_seq_eq, evaluate_seq_eq]
  rcases h1 : evaluate c1 s with ⟨r1, s1⟩
  cases r1 with
  | some v => simp
  | none =>
    simp only [wordRvBudget_seq_eq]
    rcases h2 : evaluate c2 s1 with ⟨r2, s2⟩
    cases r2 <;> simp [Nat.add_assoc]

theorem wordRvBudget_seq_skip_left (c : WordLangProgHOL (BitVec width))
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.seq .skip c) s = wordRvBudget Sc Sl Sr c s := by
  simp [wordRvBudget_seq_eq, evaluate]

theorem wordRvBudget_seq_skip_right (c : WordLangProgHOL (BitVec width))
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.seq c .skip) s = wordRvBudget Sc Sl Sr c s := by
  rw [wordRvBudget_seq_eq]
  rcases evaluate c s with ⟨r, s1⟩
  cases r <;> simp

theorem wordRvBudget_ite_seq (cmp : Cmp) (r1 : Nat) (ri : WordRegImm (BitVec width))
    (b1 b2 q : WordLangProgHOL (BitVec width)) (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.seq (.ite cmp r1 ri b1 b2) q) s =
      wordRvBudget Sc Sl Sr (.ite cmp r1 ri (.seq b1 q) (.seq b2 q)) s := by
  rw [wordRvBudget_seq_eq, wordRvBudget_ite_eq, wordRvBudget_ite_eq, evaluate_ite_read]
  rcases getVar r1 s with _ | x <;> rcases getVarImm ri s with _ | y <;> simp only
  rcases wordSemWordCmp cmp x y with _ | b
  · simp
  · cases b <;> simp only [wordRvBudget_seq_eq]

/-- `wordRvBudget` is invariant under replacing `compileOracle` and `compile` on programs and
code tables without `Install`. -/
theorem wordRvBudget_compileFields
    (o : Nat → C × List (Nat × Nat × WordLangProgHOL (BitVec width)))
    (cc : C → List (Nat × Nat × WordLangProgHOL (BitVec width)) →
      Option (List (BitVec 8) × List (BitVec width) × C)) :
    ∀ (p : WordLangProgHOL (BitVec width)) (s : WordSemStateFiniteExact width C F),
      noInstallSubprogsHOL p = true → noInstallCode s.code →
      wordRvBudget Sc Sl Sr p (cfState o cc s) = wordRvBudget Sc Sl Sr p s := by
  intro p s hni hc
  induction hcl : (s.termdep, s.clock, sizeOf p) using
      (Prod.lex Nat.lt_wfRel (Prod.lex Nat.lt_wfRel Nat.lt_wfRel)).wf.induction
      generalizing p s with
  | _ mm ih =>
  subst hcl
  have ih' : ∀ q u,
      Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·)) (u.termdep, u.clock, sizeOf q)
        (s.termdep, s.clock, sizeOf p) →
      noInstallSubprogsHOL q = true → noInstallCode u.code →
      wordRvBudget Sc Sl Sr q (cfState o cc u) = wordRvBudget Sc Sl Sr q u :=
    fun q u hlt h1 h2 => ih _ hlt q u h1 h2 rfl
  cases p with
  | mustTerminate q =>
    simp only [noInstallSubprogsHOL, notCreatedSubprogsWithMemOp, Bool.true_and] at hni
    rw [wordRvBudget, wordRvBudget]
    by_cases hz : s.termdep = 0
    · simp [cfState, hz]
    · simp only [cfState, hz, ↓reduceDIte]
      exact ih' q { s with clock := wordSemMustTerminateLimit width, termdep := s.termdep - 1 }
        (Prod.Lex.left _ _ (by simp; omega)) hni hc
  | seq c1 c2 =>
    simp only [noInstallSubprogsHOL, notCreatedSubprogsWithMemOp, Bool.and_eq_true] at hni
    rw [wordRvBudget_seq_eq, wordRvBudget_seq_eq]
    have hcf1 := evaluate_compileFields_frame o cc c1 s hni.1 hc
    rcases he1 : evaluate c1 s with ⟨r1, s1⟩
    rw [he1] at hcf1
    rw [hcf1]
    have hb1 := ih' c1 s (Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega))) hni.1 hc
    cases r1 with
    | some _ => exact hb1
    | none =>
      have hclk1 := evaluate_clock c1 s none s1 he1
      have hcode1 : s1.code = s.code := by
        have := code_evaluate c1 s hni.1 hc; rw [he1] at this; exact this
      have hlt2 : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
          (s1.termdep, s1.clock, sizeOf c2) (s.termdep, s.clock, sizeOf (WordLangProgHOL.seq c1 c2)) := by
        rw [hclk1.2]
        rcases Nat.lt_or_eq_of_le hclk1.1 with hlt | heq
        · exact Prod.Lex.right _ (Prod.Lex.left _ _ hlt)
        · exact heq ▸ Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega))
      have hb2 := ih' c2 s1 hlt2 hni.2 (hcode1 ▸ hc)
      simp only [hb1, hb2]
  | ite cmp r1 ri c1 c2 =>
    have ⟨hni1, hni2⟩ : noInstallSubprogsHOL c1 = true ∧ noInstallSubprogsHOL c2 = true := by
      simpa [noInstallSubprogsHOL, notCreatedSubprogsWithMemOp] using hni
    rw [wordRvBudget_ite_eq, wordRvBudget_ite_eq, cf_getVar, cf_getVarImm]
    cases getVar r1 s <;> cases getVarImm ri s <;> try rfl
    rename_i x y
    simp only
    cases wordSemWordCmp cmp x y with
    | none => rfl
    | some b =>
      cases b
      · exact ih' c2 s (Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega))) hni2 hc
      · exact ih' c1 s (Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega))) hni1 hc
  | loop names body exitNames =>
    simp only [noInstallSubprogsHOL, notCreatedSubprogsWithMemOp, Bool.true_and] at hni
    rw [wordRvBudget, wordRvBudget, cf_cutState]
    cases hcs : cutState (names, .ln) s with
    | none => rfl
    | some s0 =>
      simp only [Option.map_some, fix_clock_evaluate]
      have ⟨hclk0, htd0⟩ := cutState_clock_termdep (names, .ln) s s0 hcs
      have hcode0 : s0.code = s.code := by
        unfold cutState at hcs; split at hcs; · cases hcs
        cases hcs; rfl
      have hcf1 := evaluate_compileFields_frame o cc body s0 hni (hcode0 ▸ hc)
      rcases he1 : evaluate body s0 with ⟨r1, s1⟩
      rw [he1] at hcf1
      simp only [hcf1, he1]
      have hb1 := ih' body s0 (by rw [htd0, hclk0]; exact Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega)))
        hni (hcode0 ▸ hc)
      by_cases hcont : wordSemContLoop r1 = true
      · simp only [hcont, ↓reduceIte]
        by_cases hz : s1.clock = 0
        · simp only [cfState, hz, ↓reduceDIte]; exact hb1
        · simp only [cfState, hz, ↓reduceDIte, wordSemSTOP]
          have hclk1 := evaluate_clock body s0 r1 s1 he1
          have hcode1 : s1.code = s0.code := by
            have := code_evaluate body s0 hni (hcode0 ▸ hc); rw [he1] at this; exact this
          have hdec : decClock (cfState o cc s1) = cfState o cc (decClock s1) := rfl
          rw [hdec]
          have htd1 : (decClock s1).termdep = s.termdep := by simp [decClock]; omega
          have hltL : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
              ((decClock s1).termdep, (decClock s1).clock, sizeOf (WordLangProgHOL.loop names body exitNames))
              (s.termdep, s.clock, sizeOf (WordLangProgHOL.loop names body exitNames)) := by
            rw [htd1]; exact Prod.Lex.right _ (Prod.Lex.left _ _ (by simp [decClock]; omega))
          have hb2 := ih' (.loop names body exitNames) (decClock s1) hltL
            (by simp [noInstallSubprogsHOL, notCreatedSubprogsWithMemOp, hni])
            (by show noInstallCode s1.code; rw [hcode1, hcode0]; exact hc)
          simp only [hb1, hb2]
      · simp only [hcont, Bool.false_eq_true, ↓reduceIte]; exact hb1
  | call ret dest args handler =>
    have hni_ret : ∀ n names rh l1 l2, ret = some (n, names, rh, l1, l2) → noInstallSubprogsHOL rh = true := by
      intro n names rh l1 l2 hr; subst hr
      rcases handler with _ | ⟨_, _, _, _⟩ <;>
        simp [noInstallSubprogsHOL, notCreatedSubprogsWithMemOp] at hni <;> tauto
    have hni_h : ∀ hn hp hl1 hl2, handler = some (hn, hp, hl1, hl2) → noInstallSubprogsHOL hp = true := by
      intro hn hp hl1 hl2 hh; subst hh
      rcases ret with _ | ⟨_, _, _, _, _⟩ <;>
        simp [noInstallSubprogsHOL, notCreatedSubprogsWithMemOp] at hni <;> tauto
    rw [wordRvBudget_call_eq, wordRvBudget_call_eq, cf_getVars]
    cases getVars args s with
    | none => rfl
    | some xs =>
      simp only
      by_cases hbad : wordSemBadDestArgs dest args = true
      · simp [hbad]
      simp only [hbad, Bool.false_eq_true, ↓reduceIte]
      cases hfc : wordSemFindCode dest (wordSemAddRetLoc ret xs) s.code s.stackSize with
      | none => simp [cfState, hfc]
      | some triple =>
        rcases triple with ⟨args1, prog, ss⟩
        simp only [cfState, hfc]
        have hniP : noInstallSubprogsHOL prog = true :=
          noInstallFindCode s.code dest _ _ _ prog _ ⟨hc, hfc⟩
        rcases ret with _ | ⟨n, names, rh, l1, l2⟩
        · rcases handler with _ | hnd
          · simp only
            by_cases hz : s.clock = 0
            · simp [hz]
            · simp only [hz, ↓reduceIte]
              have hce : WordSemStateFiniteExact.callEnv args1 ss (decClock (cfState o cc s)) =
                  cfState o cc (WordSemStateFiniteExact.callEnv args1 ss (decClock s)) := rfl
              rw [hce]
              have hb := ih' prog (WordSemStateFiniteExact.callEnv args1 ss (decClock s))
                (Prod.Lex.right _ (Prod.Lex.left _ _ (by simp [WordSemStateFiniteExact.callEnv, decClock]; omega)))
                hniP hc
              rw [hb]
          · rfl
        · simp only
          by_cases hdom : sptDomainEmpty names.1 ∨ ¬ n.Nodup
          · simp [hdom]
          simp only [hdom, ↓reduceIte]
          cases hcut : wordSemCutEnvs names s.locals with
          | none => rfl
          | some envs =>
            simp only
            by_cases hz : s.clock = 0
            · simp [hz]
            · simp only [hz, ↓reduceIte]
              set s0 := WordSemStateFiniteExact.callEnv args1 ss (pushEnv envs handler (decClock s))
              have hs0cf : WordSemStateFiniteExact.callEnv args1 ss (pushEnv envs handler (decClock (cfState o cc s))) =
                  cfState o cc s0 := by
                cases handler <;> rfl
              have hs0code : s0.code = s.code := by
                cases handler <;> rfl
              have hs0clk : s0.clock = s.clock - 1 := by
                simp only [s0, WordSemStateFiniteExact.callEnv, pushEnv_clock, decClock]
              have hs0td : s0.termdep = s.termdep := by
                simp only [s0, WordSemStateFiniteExact.callEnv, pushEnv_termdep, decClock]
              rw [hs0cf]
              have hcfP := evaluate_compileFields_frame o cc prog s0 hniP (hs0code ▸ hc)
              rcases heP : evaluate prog s0 with ⟨rP, s2⟩
              rw [heP] at hcfP
              rw [hcfP]
              have hltP : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
                  (s0.termdep, s0.clock, sizeOf prog)
                  (s.termdep, s.clock, sizeOf (WordLangProgHOL.call (some (n, names, rh, l1, l2)) dest args handler)) := by
                rw [hs0td]; exact Prod.Lex.right _ (Prod.Lex.left _ _ (by omega))
              have hbP := ih' prog s0 hltP hniP (hs0code ▸ hc)
              have hclkP := evaluate_clock prog s0 rP s2 heP
              have hcode2 : s2.code = s0.code := by
                have := code_evaluate prog s0 hniP (hs0code ▸ hc); rw [heP] at this; exact this
              rcases rP with _ | v
              · simp [hbP]
              · cases v with
                | result x ys =>
                  simp only
                  by_cases hbadR : x ≠ .loc l1 l2 ∨ ys.length ≠ n.length
                  · simp [hbadR, hbP]
                  simp only [hbadR, ↓reduceIte, cf_popEnv]
                  cases hpop : popEnv s2 with
                  | none => simp [hbP]
                  | some s1 =>
                    simp only [Option.map_some]
                    by_cases hdu : sptDomainEqUnion s1.locals envs.1 envs.2
                    · simp only [cfState, hdu, ↓reduceIte]
                      have hpopF := popEnv_fields hpop
                      have hset : setVars n ys (cfState o cc s1) = cfState o cc (setVars n ys s1) := rfl
                      rw [hset]
                      have hltR : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
                          ((setVars n ys s1).termdep, (setVars n ys s1).clock, sizeOf rh)
                          (s.termdep, s.clock, sizeOf (WordLangProgHOL.call (some (n, names, rh, l1, l2)) dest args handler)) := by
                        rw [show (setVars n ys s1).termdep = s.termdep by
                          simp only [setVars]; rw [hpopF.2.2.2.2.2, hclkP.2, hs0td]]
                        exact Prod.Lex.right _ (Prod.Lex.left _ _ (by
                          simp only [setVars]; rw [hpopF.2.2.2.2.1]; omega))
                      have hbR := ih' rh (setVars n ys s1) hltR
                        (hni_ret n names rh l1 l2 rfl)
                        (by show noInstallCode s1.code; rw [hpopF.1, hcode2, hs0code]; exact hc)
                      simp only [hbP, hbR]
                    · simp [cfState, hdu, hbP]
                | exception x y =>
                  rcases handler with _ | ⟨hn, hp, hl1, hl2⟩
                  · simp [hbP]
                  · simp only
                    by_cases hbadH : x ≠ .loc hl1 hl2
                    · simp [hbadH, hbP]
                    simp only [hbadH, ↓reduceIte]
                    by_cases hdu : sptDomainEqUnion s2.locals envs.1 envs.2
                    · simp only [cfState, hdu, ↓reduceIte]
                      have hset : setVar hn y (cfState o cc s2) = cfState o cc (setVar hn y s2) := rfl
                      rw [hset]
                      have hltH : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
                          ((setVar hn y s2).termdep, (setVar hn y s2).clock, sizeOf hp)
                          (s.termdep, s.clock, sizeOf (WordLangProgHOL.call (some (n, names, rh, l1, l2)) dest args (some (hn, hp, hl1, hl2)))) := by
                        rw [show (setVar hn y s2).termdep = s.termdep by
                          simp only [setVar]; rw [hclkP.2, hs0td]]
                        exact Prod.Lex.right _ (Prod.Lex.left _ _ (by simp only [setVar]; omega))
                      have hbH := ih' hp (setVar hn y s2) hltH
                        (hni_h hn hp hl1 hl2 rfl)
                        (by show noInstallCode s2.code; rw [hcode2, hs0code]; exact hc)
                      simp only [hbP, hbH]
                    · simp [cfState, hdu, hbP]
                | _ => simp [hbP]
  | _ => simp [wordRvBudget]

/-- `wordRvBudget` is invariant under changing `permute` and applying a `permStack`-related
stack when there is no `Alloc` or `Install` (matching `permute_swap_lemma2`). -/
theorem wordRvBudget_permute_stack :
    ∀ (p : WordLangProgHOL (BitVec width)) (s : WordSemStateFiniteExact width C F)
      (perm : Nat → Nat → Nat) (stk : List (WordSemStackFrame width)),
      (evaluate p s).1 ≠ some .error →
      noAllocSubprogsHOL p = true → noInstallSubprogsHOL p = true →
      noAllocCode s.code → noInstallCode s.code →
      List.Forall₂ permStack stk s.stack →
      wordRvBudget Sc Sl Sr p { s with permute := perm, stack := stk } =
        wordRvBudget Sc Sl Sr p s := by
  intro p s perm stk hne hna hni hca hci hstk
  induction hcl : (s.termdep, s.clock, sizeOf p) using
      (Prod.lex Nat.lt_wfRel (Prod.lex Nat.lt_wfRel Nat.lt_wfRel)).wf.induction
      generalizing p s perm stk with
  | _ mm ih =>
  subst hcl
  have ih' : ∀ q u pm st',
      Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·)) (u.termdep, u.clock, sizeOf q)
        (s.termdep, s.clock, sizeOf p) →
      (evaluate q u).1 ≠ some .error →
      noAllocSubprogsHOL q = true → noInstallSubprogsHOL q = true →
      noAllocCode u.code → noInstallCode u.code →
      List.Forall₂ permStack st' u.stack →
      wordRvBudget Sc Sl Sr q { u with permute := pm, stack := st' } =
        wordRvBudget Sc Sl Sr q u :=
    fun q u pm st' hlt h1 h2 h3 h4 h5 h6 => ih _ hlt q u pm st' h1 h2 h3 h4 h5 h6 rfl
  cases p with
  | mustTerminate q =>
    simp only [noAllocSubprogsHOL, noInstallSubprogsHOL, notCreatedSubprogsWithMemOp,
      Bool.true_and] at hna hni
    rw [wordRvBudget, wordRvBudget]
    by_cases hz : s.termdep = 0
    · simp [hz]
    · simp only [hz, ↓reduceDIte]
      have hqne : (evaluate q ({ s with clock := wordSemMustTerminateLimit width, termdep := s.termdep - 1 })).1 ≠ some .error := by
        rcases hq : evaluate q ({ s with clock := wordSemMustTerminateLimit width, termdep := s.termdep - 1 }) with ⟨rq, sq⟩
        have he := evaluate_mustTerminate_run q s hz rq sq hq
        rw [he] at hne; rintro rfl; simp at hne
      exact ih' q ({ s with clock := wordSemMustTerminateLimit width, termdep := s.termdep - 1 })
        perm stk (Prod.Lex.left _ _ (by simp; omega)) hqne hna hni hca hci hstk
  | seq c1 c2 =>
    simp only [noAllocSubprogsHOL, noInstallSubprogsHOL, notCreatedSubprogsWithMemOp,
      Bool.and_eq_true] at hna hni
    rw [wordRvBudget_seq_eq, wordRvBudget_seq_eq]
    rcases he1 : evaluate c1 s with ⟨r1, s1⟩
    have hr1ne : r1 ≠ some .error := by
      rintro rfl; rw [evaluate_seq_run c1 c2 s _ s1 he1] at hne; exact hne rfl
    have hsw1 := permute_swap_lemma2 c1 s perm stk
    rw [he1] at hsw1
    obtain ⟨perm1, stk1, hrun1, hstk1⟩ := hsw1 ⟨hr1ne, hca, hna.1, hci, hni.1, hstk⟩
    rw [hrun1]
    have hb1 := ih' c1 s perm stk (Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega)))
      (by rw [he1]; exact hr1ne) hna.1 hni.1 hca hci hstk
    cases r1 with
    | some _ => exact hb1
    | none =>
      have hclk1 := evaluate_clock c1 s none s1 he1
      have hcode1 : s1.code = s.code := by
        have := code_evaluate c1 s hni.1 hci; rw [he1] at this; exact this
      have hne2 : (evaluate c2 s1).1 ≠ some .error := by
        rw [evaluate_seq_run c1 c2 s none s1 he1] at hne; simpa using hne
      have hlt2 : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
          (s1.termdep, s1.clock, sizeOf c2) (s.termdep, s.clock, sizeOf (WordLangProgHOL.seq c1 c2)) := by
        rw [hclk1.2]
        rcases Nat.lt_or_eq_of_le hclk1.1 with hlt | heq
        · exact Prod.Lex.right _ (Prod.Lex.left _ _ hlt)
        · exact heq ▸ Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega))
      have hb2 := ih' c2 s1 perm1 stk1 hlt2 hne2 hna.2 hni.2 (hcode1 ▸ hca) (hcode1 ▸ hci) hstk1
      simp only [hb1, hb2]
  | ite cmp r1 ri c1 c2 =>
    simp only [noAllocSubprogsHOL, noInstallSubprogsHOL, notCreatedSubprogsWithMemOp,
      Bool.and_eq_true] at hna hni
    rw [wordRvBudget_ite_eq, wordRvBudget_ite_eq]
    have hgx : getVar r1 { s with permute := perm, stack := stk } = getVar r1 s := rfl
    have hgy : getVarImm ri { s with permute := perm, stack := stk } = getVarImm ri s := by
      cases ri <;> rfl
    rw [hgx, hgy]
    rw [evaluate_ite_read] at hne
    cases hx : getVar r1 s with
    | none => simp [hx] at hne
    | some x =>
      cases hy : getVarImm ri s with
      | none => simp [hx, hy] at hne
      | some y =>
        simp only [hx, hy] at hne ⊢
        cases hc : wordSemWordCmp cmp x y with
        | none => simp [hc] at hne
        | some b =>
          cases b
          · simp only [hc] at hne ⊢
            exact ih' c2 s perm stk (Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega)))
              hne hna.2 hni.2 hca hci hstk
          · simp only [hc] at hne ⊢
            exact ih' c1 s perm stk (Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega)))
              hne hna.1 hni.1 hca hci hstk
  | loop names body exitNames =>
    simp only [noAllocSubprogsHOL, noInstallSubprogsHOL, notCreatedSubprogsWithMemOp,
      Bool.true_and] at hna hni
    rw [wordRvBudget, wordRvBudget]
    have hcsEq : cutState (names, .ln) { s with permute := perm, stack := stk } =
        (cutState (names, .ln) s).map (fun u => { u with permute := perm, stack := stk }) := by
      unfold cutState; dsimp only; cases wordSemCutEnv (names, .ln) s.locals <;> rfl
    rw [hcsEq]
    cases hcs : cutState (names, .ln) s with
    | none => rfl
    | some s0 =>
      simp only [Option.map_some, fix_clock_evaluate]
      have ⟨hclk0, htd0⟩ := cutState_clock_termdep (names, .ln) s s0 hcs
      have hs0f : s0.code = s.code ∧ s0.stack = s.stack := by
        unfold cutState at hcs; split at hcs; · cases hcs
        cases hcs; exact ⟨rfl, rfl⟩
      rcases he1 : evaluate body s0 with ⟨r1, s1⟩
      have hne_ev := evaluate_loop_run names exitNames body s s0 hcs r1 s1 he1
      rw [hne_ev] at hne
      have hr1ne : r1 ≠ some .error := by
        rintro rfl; simp [wordSemContLoop, wordSemExitLoop] at hne
      have hsw1 := permute_swap_lemma2 body s0 perm stk
      rw [he1] at hsw1
      obtain ⟨perm1, stk1, hrun1, hstk1⟩ := hsw1 ⟨hr1ne, hs0f.1 ▸ hca, hna, hs0f.1 ▸ hci, hni,
        hs0f.2 ▸ hstk⟩
      simp only [hrun1, he1]
      have hb1 := ih' body s0 perm stk
        (by rw [htd0, hclk0]; exact Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega)))
        (by rw [he1]; exact hr1ne) hna hni (hs0f.1 ▸ hca) (hs0f.1 ▸ hci) (hs0f.2 ▸ hstk)
      by_cases hcont : wordSemContLoop r1 = true
      · simp only [hcont, ↓reduceIte] at hne ⊢
        by_cases hz : s1.clock = 0
        · simp only [hz, ↓reduceDIte]; exact hb1
        · simp only [hz, ↓reduceDIte, wordSemSTOP] at hne ⊢
          have hclk1 := evaluate_clock body s0 r1 s1 he1
          have hcode1 : s1.code = s0.code := by
            have := code_evaluate body s0 hni (hs0f.1 ▸ hci); rw [he1] at this; exact this
          have hdec : decClock { s1 with permute := perm1, stack := stk1 } =
              { decClock s1 with permute := perm1, stack := stk1 } := rfl
          rw [hdec]
          have htd1 : (decClock s1).termdep = s.termdep := by simp [decClock]; omega
          have hltL : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
              ((decClock s1).termdep, (decClock s1).clock, sizeOf (WordLangProgHOL.loop names body exitNames))
              (s.termdep, s.clock, sizeOf (WordLangProgHOL.loop names body exitNames)) := by
            rw [htd1]; exact Prod.Lex.right _ (Prod.Lex.left _ _ (by simp [decClock]; omega))
          have hb2 := ih' (.loop names body exitNames) (decClock s1) perm1 stk1 hltL
            hne (by simp [noAllocSubprogsHOL, notCreatedSubprogsWithMemOp, hna])
            (by simp [noInstallSubprogsHOL, notCreatedSubprogsWithMemOp, hni])
            (by show noAllocCode s1.code; rw [hcode1, hs0f.1]; exact hca)
            (by show noInstallCode s1.code; rw [hcode1, hs0f.1]; exact hci) hstk1
          simp only [hb1, hb2]
      · simp only [hcont, Bool.false_eq_true, ↓reduceIte]; exact hb1
  | call ret dest args handler =>
    have hna_ret : ∀ n names rh l1 l2, ret = some (n, names, rh, l1, l2) → noAllocSubprogsHOL rh = true := by
      intro n names rh l1 l2 hr; subst hr
      rcases handler with _ | ⟨_, _, _, _⟩ <;>
        simp [noAllocSubprogsHOL, notCreatedSubprogsWithMemOp] at hna <;> tauto
    have hni_ret : ∀ n names rh l1 l2, ret = some (n, names, rh, l1, l2) → noInstallSubprogsHOL rh = true := by
      intro n names rh l1 l2 hr; subst hr
      rcases handler with _ | ⟨_, _, _, _⟩ <;>
        simp [noInstallSubprogsHOL, notCreatedSubprogsWithMemOp] at hni <;> tauto
    have hna_h : ∀ hn hp hl1 hl2, handler = some (hn, hp, hl1, hl2) → noAllocSubprogsHOL hp = true := by
      intro hn hp hl1 hl2 hh; subst hh
      rcases ret with _ | ⟨_, _, _, _, _⟩ <;>
        simp [noAllocSubprogsHOL, notCreatedSubprogsWithMemOp] at hna <;> tauto
    have hni_h : ∀ hn hp hl1 hl2, handler = some (hn, hp, hl1, hl2) → noInstallSubprogsHOL hp = true := by
      intro hn hp hl1 hl2 hh; subst hh
      rcases ret with _ | ⟨_, _, _, _, _⟩ <;>
        simp [noInstallSubprogsHOL, notCreatedSubprogsWithMemOp] at hni <;> tauto
    rw [wordRvBudget_call_eq, wordRvBudget_call_eq]
    have hgvEq : getVars args { s with permute := perm, stack := stk } = getVars args s :=
      (getVars_congr { s with permute := perm, stack := stk } s rfl args).symm
    rw [hgvEq]
    rw [evaluate_call_eq] at hne
    cases hgv : getVars args s with
    | none => simp [hgv] at hne
    | some xs =>
      simp only [hgv] at hne ⊢
      by_cases hbad : wordSemBadDestArgs dest args = true
      · simp [hbad] at hne
      simp only [hbad, Bool.false_eq_true, ↓reduceIte] at hne ⊢
      cases hfc : wordSemFindCode dest (wordSemAddRetLoc ret xs) s.code s.stackSize with
      | none => simp [hfc] at hne
      | some triple =>
        rcases triple with ⟨args1, prog, ss⟩
        simp only [hfc] at hne ⊢
        have hnaP : noAllocSubprogsHOL prog = true :=
          noAllocFindCode s.code dest _ _ _ prog _ ⟨hfc, hca⟩
        have hniP : noInstallSubprogsHOL prog = true :=
          noInstallFindCode s.code dest _ _ _ prog _ ⟨hci, hfc⟩
        rcases ret with _ | ⟨n, names, rh, l1, l2⟩
        · rcases handler with _ | hnd
          · simp only at hne ⊢
            by_cases hz : s.clock = 0
            · simp [hz]
            · simp only [hz, ↓reduceIte] at hne ⊢
              rcases heP : evaluate prog (WordSemStateFiniteExact.callEnv args1 ss (decClock s)) with ⟨rP, s2⟩
              rw [heP] at hne
              have hrPne : rP ≠ some .error := by
                rintro rfl; simp [wordSemBadFunReturn] at hne
              have hdec' : decClock { s with permute := perm, stack := stk } =
                  { decClock s with permute := perm, stack := stk } := rfl
              rw [hdec', callEnv_swap (decClock s) perm stk hstk args1 ss]
              have hb := ih' prog (WordSemStateFiniteExact.callEnv args1 ss (decClock s)) perm stk
                (Prod.Lex.right _ (Prod.Lex.left _ _ (by simp [WordSemStateFiniteExact.callEnv, decClock]; omega)))
                (by rw [heP]; exact hrPne) hnaP hniP hca hci hstk
              rw [hb]
          · simp at hne
        · simp only at hne ⊢
          by_cases hdom : sptDomainEmpty names.1 ∨ ¬ n.Nodup
          · simp [hdom] at hne
          simp only [hdom, ↓reduceIte] at hne ⊢
          cases hcut : wordSemCutEnvs names s.locals with
          | none => simp [hcut] at hne
          | some envs =>
            simp only [hcut] at hne ⊢
            by_cases hz : s.clock = 0
            · simp [hz]
            · simp only [hz, ↓reduceIte] at hne ⊢
              set s0 := WordSemStateFiniteExact.callEnv args1 ss (pushEnv envs handler (decClock s))
              have hdec' : decClock { s with permute := perm, stack := stk } =
                  { decClock s with permute := perm, stack := stk } := rfl
              obtain ⟨k1, xs1, hpe, hstk0⟩ := pushEnv_swap (decClock s) perm stk hstk envs handler
              have hs0eq : WordSemStateFiniteExact.callEnv args1 ss
                  (pushEnv envs handler (decClock { s with permute := perm, stack := stk })) =
                  { s0 with permute := k1, stack := xs1 } := by
                rw [hdec', hpe, callEnv_swap _ k1 xs1 hstk0 args1 ss]
              have hs0code : s0.code = s.code := by cases handler <;> rfl
              have hs0clk : s0.clock = s.clock - 1 := by
                simp only [s0, WordSemStateFiniteExact.callEnv, pushEnv_clock, decClock]
              have hs0td : s0.termdep = s.termdep := by
                simp only [s0, WordSemStateFiniteExact.callEnv, pushEnv_termdep, decClock]
              have hstk0' : List.Forall₂ permStack xs1 s0.stack := hstk0
              rw [hs0eq]
              rcases heP : evaluate prog s0 with ⟨rP, s2⟩
              rw [heP] at hne
              have hrPne : rP ≠ some .error := by
                rintro rfl; simp at hne
              have hswP := permute_swap_lemma2 prog s0 k1 xs1
              rw [heP] at hswP
              obtain ⟨perm2, stk2, hrunP, hstk2⟩ := hswP ⟨hrPne, hs0code ▸ hca, hnaP,
                hs0code ▸ hci, hniP, hstk0'⟩
              rw [hrunP]
              have hltP : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
                  (s0.termdep, s0.clock, sizeOf prog)
                  (s.termdep, s.clock, sizeOf (WordLangProgHOL.call (some (n, names, rh, l1, l2)) dest args handler)) := by
                rw [hs0td]; exact Prod.Lex.right _ (Prod.Lex.left _ _ (by omega))
              have hbP := ih' prog s0 k1 xs1 hltP
                (by rw [heP]; exact hrPne) hnaP hniP (hs0code ▸ hca) (hs0code ▸ hci) hstk0'
              have hclkP := evaluate_clock prog s0 rP s2 heP
              have hcode2 : s2.code = s0.code := by
                have := code_evaluate prog s0 hniP (hs0code ▸ hci); rw [heP] at this; exact this
              rcases rP with _ | v
              · simp at hne
              · cases v with
                | result x ys =>
                  simp only at hne ⊢
                  by_cases hbadR : x ≠ .loc l1 l2 ∨ ys.length ≠ n.length
                  · simp [hbadR] at hne
                  simp only [hbadR, ↓reduceIte] at hne ⊢
                  cases hpop : popEnv s2 with
                  | none => simp [hpop] at hne
                  | some s1 =>
                    simp only [hpop] at hne
                    obtain ⟨stk1, hpop', hstk1⟩ := (popEnv_swap s2 perm2 stk2 hstk2).2 s1 hpop
                    rw [hpop']
                    by_cases hdu : sptDomainEqUnion s1.locals envs.1 envs.2
                    · simp only [hdu, ↓reduceIte] at hne ⊢
                      have hpopF := popEnv_fields hpop
                      have hset : setVars n ys { s1 with permute := perm2, stack := stk1 } =
                          { setVars n ys s1 with permute := perm2, stack := stk1 } := rfl
                      rw [hset]
                      have hltR : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
                          ((setVars n ys s1).termdep, (setVars n ys s1).clock, sizeOf rh)
                          (s.termdep, s.clock, sizeOf (WordLangProgHOL.call (some (n, names, rh, l1, l2)) dest args handler)) := by
                        rw [show (setVars n ys s1).termdep = s.termdep by
                          simp only [setVars]; rw [hpopF.2.2.2.2.2, hclkP.2, hs0td]]
                        exact Prod.Lex.right _ (Prod.Lex.left _ _ (by
                          simp only [setVars]; rw [hpopF.2.2.2.2.1]; omega))
                      have hbR := ih' rh (setVars n ys s1) perm2 stk1 hltR
                        hne (hna_ret n names rh l1 l2 rfl) (hni_ret n names rh l1 l2 rfl)
                        (by show noAllocCode s1.code; rw [hpopF.1, hcode2, hs0code]; exact hca)
                        (by show noInstallCode s1.code; rw [hpopF.1, hcode2, hs0code]; exact hci)
                        hstk1
                      simp only [hbP, hbR]
                    · simp [hdu] at hne
                | exception x y =>
                  rcases handler with _ | ⟨hn, hp, hl1, hl2⟩
                  · simp [hbP]
                  · simp only at hne ⊢
                    by_cases hbadH : x ≠ .loc hl1 hl2
                    · simp [hbadH] at hne
                    simp only [hbadH, ↓reduceIte] at hne ⊢
                    by_cases hdu : sptDomainEqUnion s2.locals envs.1 envs.2
                    · simp only [hdu, ↓reduceIte] at hne ⊢
                      have hset : setVar hn y { s2 with permute := perm2, stack := stk2 } =
                          { setVar hn y s2 with permute := perm2, stack := stk2 } := rfl
                      rw [hset]
                      have hltH : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
                          ((setVar hn y s2).termdep, (setVar hn y s2).clock, sizeOf hp)
                          (s.termdep, s.clock, sizeOf (WordLangProgHOL.call (some (n, names, rh, l1, l2)) dest args (some (hn, hp, hl1, hl2)))) := by
                        rw [show (setVar hn y s2).termdep = s.termdep by
                          simp only [setVar]; rw [hclkP.2, hs0td]]
                        exact Prod.Lex.right _ (Prod.Lex.left _ _ (by simp only [setVar]; omega))
                      have hbH := ih' hp (setVar hn y s2) perm2 stk2 hltH
                        hne (hna_h hn hp hl1 hl2 rfl) (hni_h hn hp hl1 hl2 rfl)
                        (by show noAllocCode s2.code; rw [hcode2, hs0code]; exact hca)
                        (by show noInstallCode s2.code; rw [hcode2, hs0code]; exact hci)
                        hstk2
                      simp only [hbP, hbH]
                    · simp [hdu] at hne
                | _ => simp [hbP]
  | _ => simp [wordRvBudget]

end Basic

end InitECandidate.Solver.RvBound
