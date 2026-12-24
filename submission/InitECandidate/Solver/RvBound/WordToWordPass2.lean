import Flapjack.Compiler.Backend.WordAlloc.Proofs.EvaluateRemoveDead
import Flapjack.Compiler.Backend.WordCse.Proofs.CompCorrect
import Flapjack.Compiler.Backend.WordCopy.Proofs.Correct
import Flapjack.Compiler.Backend.WordUnreach.Proofs
import InitECandidate.Solver.RvBound.WordBudgetProps

/-!
# `word_to_word` RISC-V budget preservation — Pass 2

Proves that the four middle optimization passes in `WordToWord.compileSingle`
preserve `wordRvBudget`:
1. `WordCse.wordCommonSubexpElim`
2. `WordCopy.copyProp`
3. `WordUnreach.removeUnreach`
4. `WordAlloc.removeDeadProg`
-/

namespace InitECandidate.Solver.RvBound

open Flapjack
open Flapjack.WordSemStateFiniteExact
open Flapjack.Compiler.Backend

/-! ## Shared loop congruence helper for same-state body equivalence -/

section LoopSameState
variable {width : Nat} [NeZero width] {C F : Type}
variable (Sc Sl Sr : Nat)

private theorem wordRvBudget_loop_sameState (names exitNames : WordLangNumSetHOL)
    (b1 b2 : WordLangProgHOL (BitVec width))
    (hEv : ∀ (v : WordSemStateFiniteExact width C F) (r : Option (WordSemResult width))
      (s' : WordSemStateFiniteExact width C F),
      evaluate b1 v = (r, s') → r ≠ some .error → evaluate b2 v = (r, s'))
    (hBud : ∀ (v : WordSemStateFiniteExact width C F) (r : Option (WordSemResult width))
      (s' : WordSemStateFiniteExact width C F),
      evaluate b1 v = (r, s') → r ≠ some .error →
      wordRvBudget Sc Sl Sr b2 v = wordRvBudget Sc Sl Sr b1 v) :
    ∀ (s : WordSemStateFiniteExact width C F) (res : Option (WordSemResult width))
      (s' : WordSemStateFiniteExact width C F),
      evaluate (.loop names b1 exitNames) s = (res, s') → res ≠ some .error →
      wordRvBudget Sc Sl Sr (.loop names b2 exitNames) s =
        wordRvBudget Sc Sl Sr (.loop names b1 exitNames) s := by
  intro s
  induction hcl : (s.termdep, s.clock) using
      (Prod.lex Nat.lt_wfRel Nat.lt_wfRel).wf.induction generalizing s with
  | _ mm ih =>
  subst hcl
  intro res s' he herr
  have ht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
  rw [ht] at he
  rw [wordRvBudget, wordRvBudget]
  cases hcs : cutState (names, .ln) s with
  | none => rfl
  | some s0 =>
    rw [hcs] at he
    simp only [fix_clock_evaluate] at he ⊢
    rcases hb : evaluate b1 s0 with ⟨r1, s1⟩
    rw [hb] at he
    have hr1 : r1 ≠ some .error := by
      rintro rfl; simp [wordSemContLoop, wordSemExitLoop] at he; exact herr he.1.symm
    rw [hEv s0 r1 s1 hb hr1, hBud s0 r1 s1 hb hr1]
    by_cases hcont : wordSemContLoop r1 = true
    · simp only [hcont, ↓reduceIte] at he ⊢
      by_cases hz : s1.clock = 0
      · simp [hz]
      · simp only [hz, ↓reduceDIte, wordSemSTOP] at he ⊢
        obtain ⟨hclk1, htd1⟩ := evaluate_clock b1 s0 r1 s1 hb
        have hcx : s0.clock = s.clock ∧ s0.termdep = s.termdep := by
          unfold cutState at hcs; cases h : wordSemCutEnv (names, .ln) s.locals with
          | none => simp [h] at hcs
          | some e => simp [h] at hcs; cases hcs; exact ⟨rfl, rfl⟩
        have hlt : Prod.Lex (· < ·) (· < ·) ((decClock s1).termdep, (decClock s1).clock)
            (s.termdep, s.clock) := by
          rw [show (decClock s1).termdep = s.termdep by simp [decClock, htd1, hcx.2]]
          exact Prod.Lex.right _ (by simp [decClock]; omega)
        rw [ih _ hlt (decClock s1) rfl res s' he herr]
    · simp [hcont]

end LoopSameState

/-! ## 1. `WordCse.wordCommonSubexpElim` -/

section WordCseBudget
variable {width : Nat} [NeZero width] {C F : Type}
variable (Sc Sl Sr : Nat)
open WordCse

private theorem wordRvBudget_addToDataAux (data : Knowledge) (dst : Nat) (key : List Nat)
    (orig : WordLangProgHOL (BitVec width)) (s : WordSemStateFiniteExact width C F)
    (horig : wordRvBudget Sc Sl Sr orig s = 0) :
    wordRvBudget Sc Sl Sr (addToDataAux data dst key orig).2 s = 0 := by
  unfold addToDataAux
  cases Misc.BalancedMap.lookup listCmp key data.instrsMem <;>
    (simp only; split <;> simp [horig, wordRvBudget])

private theorem wordRvBudget_addToLoadAux (data : Knowledge) (dst : Nat) (key : List Nat)
    (orig : WordLangProgHOL (BitVec width)) (s : WordSemStateFiniteExact width C F)
    (horig : wordRvBudget Sc Sl Sr orig s = 0) :
    wordRvBudget Sc Sl Sr (addToLoadAux data dst key orig).2 s = 0 := by
  unfold addToLoadAux
  cases Misc.BalancedMap.lookup listCmp key data.loadsMem <;>
    (simp only; split <;> simp [horig, wordRvBudget])

private theorem wordRvBudget_addToDataConst (data : Knowledge) (dst : Nat) (w : BitVec width)
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (addToDataConst data dst w).2 s = 0 := by
  unfold addToDataConst
  dsimp only
  cases Misc.BalancedMap.lookup listCmp (instToNumList (.const dst w)) data.instrsMem <;>
    simp [wordRvBudget]

private theorem wordRvBudget_wordCseInst (data : Knowledge) (i : Compiler.Encoders.Asm.HolInst width)
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (wordCseInst data i).2 s = 0 := by
  cases i with
  | skip => simp [wordCseInst, wordRvBudget]
  | const r w =>
    simp only [wordCseInst]
    split
    · simp [wordRvBudget]
    · exact wordRvBudget_addToDataConst Sc Sl Sr _ r w s
  | arith a =>
    simp only [wordCseInst]
    split
    · exact wordRvBudget_addToDataAux Sc Sl Sr _ _ _ _ s (by simp [wordRvBudget])
    · simp [wordRvBudget]
  | mem op r addr =>
    cases addr with
    | addr a ofs =>
      simp only [wordCseInst]
      split
      · simp [wordRvBudget]
      · split
        · simp [wordRvBudget]
        · exact wordRvBudget_addToLoadAux Sc Sl Sr _ _ _ _ s (by simp [wordRvBudget])

private theorem wordRvBudget_getClause (data : Knowledge) (r : Nat) (x : WordStoreHOL)
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (getClause data r x).2 s = 0 := by
  unfold getClause
  dsimp only
  cases (invalidateData data r).getsMem.lookup x <;>
    (simp only; split <;> simp [wordRvBudget])

private theorem wordRvBudget_setClause (data : Knowledge) (x : WordStoreHOL)
    (e : WordLangExpHOL (BitVec width)) (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (setClause data x e).2 s = 0 := by
  unfold setClause
  split
  · simp [wordRvBudget]
  · cases destVar e with
    | none => simp [wordRvBudget]
    | some _ => simp only; split <;> simp [wordRvBudget]

theorem wordRvBudget_wordCse :
    ∀ (p : WordLangProgHOL (BitVec width)) (data : Knowledge) (p' : WordLangProgHOL (BitVec width))
      (data' : Knowledge) (s : WordSemStateFiniteExact width C F)
      (res : Option (WordSemResult width)) (s' : WordSemStateFiniteExact width C F),
      evaluate p s = (res, s') → flatExpConventions p = true → dataInv data s →
      res ≠ some .error → wordCse data p = (data', p') →
      wordRvBudget Sc Sl Sr p' s = wordRvBudget Sc Sl Sr p s
  | .skip, _, _, _, _, _, _, _, _, _, _, hc => by simp [wordCse] at hc; cases hc.2; rfl
  | .move _ _, _, _, _, _, _, _, _, _, _, _, hc => by simp [wordCse] at hc; cases hc.2; rfl
  | .inst i, data, p', data', s, _, _, _, _, _, _, hc => by
      simp only [wordCse] at hc
      have hp : p' = (wordCseInst data (Compiler.Encoders.Asm.HolInst.ofWordLangInst i)).2 := by
        cases h : wordCseInst data (Compiler.Encoders.Asm.HolInst.ofWordLangInst i) with
        | mk d q => rw [h] at hc; cases hc; rfl
      rw [hp, wordRvBudget_inst, wordRvBudget_wordCseInst]
  | .get r x, data, p', data', s, _, _, _, _, _, _, hc => by
      simp only [wordCse] at hc
      have hp : p' = (getClause data r x).2 := congrArg Prod.snd hc.symm
      rw [hp, wordRvBudget_get, wordRvBudget_getClause]
  | .set x e, data, p', data', s, _, _, _, _, _, _, hc => by
      simp only [wordCse] at hc
      have hp : p' = (setClause data x e).2 := congrArg Prod.snd hc.symm
      rw [hp, wordRvBudget_set, wordRvBudget_setClause]
  | .opCurrHeap b r1 r2, data, p', data', s, _, _, _, _, _, _, hc => by
      simp only [wordCse] at hc
      rw [wordRvBudget_opCurrHeap]
      split at hc
      · cases hc; simp [wordRvBudget]
      · have hp : p' = (addToDataAux _ r1 _ (.opCurrHeap b r1 r2)).2 := congrArg Prod.snd hc.symm
        rw [hp]; exact wordRvBudget_addToDataAux Sc Sl Sr _ r1 _ _ s (by simp [wordRvBudget])
  | .locValue r l, data, p', data', s, _, _, _, _, _, _, hc => by
      simp only [wordCse] at hc
      have hp : p' = (addToDataAux _ r _ (.locValue r l)).2 := congrArg Prod.snd hc.symm
      rw [hp, wordRvBudget_locValue]
      exact wordRvBudget_addToDataAux Sc Sl Sr _ r _ _ s (by simp [wordRvBudget])
  | .store _ _, _, _, _, _, _, _, _, _, _, _, hc | .assign _ _, _, _, _, _, _, _, _, _, _, _, hc
  | .raise _, _, _, _, _, _, _, _, _, _, _, hc | .return _ _, _, _, _, _, _, _, _, _, _, _, hc
  | .tick, _, _, _, _, _, _, _, _, _, _, hc | .alloc _ _, _, _, _, _, _, _, _, _, _, _, hc
  | .install _ _ _ _ _, _, _, _, _, _, _, _, _, _, _, hc | .codeBufferWrite _ _, _, _, _, _, _, _, _, _, _, _, hc
  | .dataBufferWrite _ _, _, _, _, _, _, _, _, _, _, _, hc | .ffi _ _ _ _ _ _, _, _, _, _, _, _, _, _, _, _, hc
  | .storeConsts _ _ _ _ _, _, _, _, _, _, _, _, _, _, _, hc | .shareInst _ _ _, _, _, _, _, _, _, _, _, _, _, hc
  | .break _, _, _, _, _, _, _, _, _, _, _, hc | .continue _, _, _, _, _, _, _, _, _, _, _, hc
  | .call _ _ _ _, _, _, _, _, _, _, _, _, _, _, hc => by
      simp only [wordCse, Prod.mk.injEq] at hc; cases hc.2; rfl
  | .mustTerminate q, data, p', data', s, res, s', he, hf, hinv, herr, hc => by
      simp only [wordCse] at hc
      rcases hq : wordCse data q with ⟨dq, q'⟩
      rw [hq] at hc; cases hc
      have hm := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.1
      rw [hm] at he
      rw [wordRvBudget, wordRvBudget]
      by_cases hz : s.termdep = 0
      · simp [hz]
      · simp only [hz, ↓reduceDIte] at he ⊢
        rcases heq : evaluate q { s with clock := wordSemMustTerminateLimit width, termdep := s.termdep - 1 } with ⟨rq, sq⟩
        rw [heq] at he
        have hrq : rq ≠ some .error := by rintro rfl; simp at he; exact herr he.1.symm
        exact wordRvBudget_wordCse q data q' dq _ rq sq heq hf
          (data_inv_clock data s (wordSemMustTerminateLimit width) (s.termdep - 1) hinv) hrq hq
  | .seq p1 p2, data, p', data', s, res, s', he, hf, hinv, herr, hc => by
      simp only [wordCse] at hc
      rcases hc1 : wordCse data p1 with ⟨d1, q1⟩
      rcases hc2 : wordCse d1 p2 with ⟨d2, q2⟩
      rw [hc1, hc2] at hc; cases hc
      simp only [flatExpConventions, Bool.and_eq_true] at hf
      rw [evaluate_seq_eq] at he
      rw [wordRvBudget_seq_eq, wordRvBudget_seq_eq]
      rcases he1 : evaluate p1 s with ⟨r1, s1⟩
      rw [he1] at he
      have hr1 : r1 ≠ some .error := by rintro rfl; simp at he; exact herr he.1.symm
      obtain ⟨he1', hinv1⟩ := comp_correct p1 s r1 s1 data q1 d1 ⟨he1, hf.1, hinv, hr1, hc1⟩
      rw [he1', wordRvBudget_wordCse p1 data q1 d1 s r1 s1 he1 hf.1 hinv hr1 hc1]
      cases r1 with
      | some _ => rfl
      | none =>
        simp only
        rw [wordRvBudget_wordCse p2 d1 q2 d2 s1 res s' he hf.2 (hinv1 rfl) herr hc2]
  | .ite cmp r1 r2 p1 p2, data, p', data', s, res, s', he, hf, hinv, herr, hc => by
      simp only [wordCse] at hc
      rcases hc1 : wordCse data p1 with ⟨d1, q1⟩
      rcases hc2 : wordCse data p2 with ⟨d2, q2⟩
      rw [hc1, hc2] at hc; cases hc
      simp only [flatExpConventions, Bool.and_eq_true] at hf
      have hi := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
      rw [hi] at he
      rw [wordRvBudget_ite_eq, wordRvBudget_ite_eq]
      cases hx : getVar r1 s with
      | none => rfl
      | some x =>
        cases hy : getVarImm r2 s with
        | none => rfl
        | some y =>
          simp only
          rw [hx, hy] at he; simp only at he
          cases hcmp : wordSemWordCmp cmp x y with
          | none => rfl
          | some b =>
            rw [hcmp] at he
            cases b
            · exact wordRvBudget_wordCse p2 data q2 d2 s res s' he hf.2 hinv herr hc2
            · exact wordRvBudget_wordCse p1 data q1 d1 s res s' he hf.1 hinv herr hc1
  | .loop names c exitNames, data, p', data', s, res, s', he, hf, _, herr, hc => by
      simp only [wordCse] at hc
      rcases hcc : wordCse emptyData c with ⟨dc, c'⟩
      rw [hcc] at hc; cases hc
      simp only [flatExpConventions] at hf
      exact wordRvBudget_loop_sameState Sc Sl Sr names exitNames c c'
        (fun v r st h1 h2 => (comp_correct c v r st emptyData c' dc ⟨h1, hf, dataInvEmpty v, h2, hcc⟩).1)
        (fun v r st h1 h2 => wordRvBudget_wordCse c emptyData c' dc v r st h1 hf (dataInvEmpty v) h2 hcc)
        s res s' he herr

theorem wordRvBudget_wordCommonSubexpElim (p : WordLangProgHOL (BitVec width))
    (s : WordSemStateFiniteExact width C F) (res : Option (WordSemResult width))
    (s' : WordSemStateFiniteExact width C F)
    (he : evaluate p s = (res, s')) (hf : flatExpConventions p = true) (herr : res ≠ some .error) :
    wordRvBudget Sc Sl Sr (wordCommonSubexpElim p) s = wordRvBudget Sc Sl Sr p s := by
  unfold wordCommonSubexpElim
  rcases hc : wordCse emptyData p with ⟨d', p'⟩
  exact wordRvBudget_wordCse Sc Sl Sr p emptyData p' d' s res s' he hf (dataInvEmpty s) herr hc

end WordCseBudget

/-! ## 2. `WordCopy.copyProp` -/

section WordCopyBudget
variable {width : Nat} [NeZero width] {C F : Type}
variable (Sc Sl Sr : Nat)
open WordCopy

private theorem wordRvBudget_copyPropInst (i : WordLangInst (BitVec width)) (cs : CopyState)
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (copyPropInst i cs).1 s = 0 := by
  cases i with
  | skip => simp [copyPropInst, wordRvBudget]
  | const _ _ => simp [copyPropInst, wordRvBudget]
  | arith a => cases a <;> simp [copyPropInst, wordRvBudget]
  | mem op _ a => cases op <;> cases a <;> simp [copyPropInst, wordRvBudget]

theorem wordRvBudget_copyPropProg :
    ∀ (p : WordLangProgHOL (BitVec width)) (cs : CopyState) (p' : WordLangProgHOL (BitVec width))
      (cs' : CopyState) (s : WordSemStateFiniteExact width C F)
      (res : Option (WordSemResult width)) (s' : WordSemStateFiniteExact width C F),
      cpStateInv cs → cpStateModels cs s → copyPropProg p cs = (p', cs') →
      res ≠ some .error → evaluate p s = (res, s') →
      wordRvBudget Sc Sl Sr p' s = wordRvBudget Sc Sl Sr p s
  | .skip, _, _, _, _, _, _, _, _, hp, _, _ => by simp [copyPropProg] at hp; cases hp.1; rfl
  | .move pri xs, cs, p', cs', s, _, _, _, _, hp, _, _ => by
      simp only [copyPropProg] at hp
      split at hp
      · rcases h : copyPropMove xs cs with ⟨xs', c1⟩; rw [h] at hp; cases hp; simp [wordRvBudget]
      · cases hp; simp [wordRvBudget]
  | .inst i, cs, p', cs', s, _, _, _, _, hp, _, _ => by
      simp only [copyPropProg] at hp
      have h1 : p' = (copyPropInst i cs).1 := congrArg Prod.fst hp.symm
      rw [h1, wordRvBudget_inst, wordRvBudget_copyPropInst]
  | .return _ _, _, _, _, _, _, _, _, _, hp, _, _ => by simp [copyPropProg] at hp; cases hp.1; simp [wordRvBudget]
  | .raise _, _, _, _, _, _, _, _, _, hp, _, _ => by simp [copyPropProg] at hp; cases hp.1; simp [wordRvBudget]
  | .opCurrHeap _ _ _, _, _, _, _, _, _, _, _, hp, _, _ => by simp [copyPropProg] at hp; cases hp.1; simp [wordRvBudget]
  | .tick, _, _, _, _, _, _, _, _, hp, _, _ => by simp [copyPropProg] at hp; cases hp.1; rfl
  | .set name exp, cs, p', cs', s, _, _, _, _, hp, _, _ => by
      simp only [copyPropProg] at hp
      cases exp <;> simp at hp <;> cases hp.1 <;> simp [wordRvBudget]
  | .get n name, cs, p', cs', s, _, _, _, _, hp, _, _ => by
      simp only [copyPropProg] at hp
      cases hlu : lookupStoreEq cs name with
      | none => simp only [hlu] at hp; cases hp; simp [wordRvBudget]
      | some v =>
        simp only [hlu] at hp
        split at hp
        · rcases h : copyPropMove [(n, v)] cs with ⟨xs', c1⟩; rw [h] at hp; cases hp; simp [wordRvBudget]
        · cases hp; simp [wordRvBudget]
  | .call _ _ _ _, _, _, _, _, _, _, _, _, hp, _, _ | .alloc _ _, _, _, _, _, _, _, _, _, hp, _, _
  | .storeConsts _ _ _ _ _, _, _, _, _, _, _, _, _, hp, _, _ | .locValue _ _, _, _, _, _, _, _, _, _, hp, _, _
  | .install _ _ _ _ _, _, _, _, _, _, _, _, _, hp, _, _ | .codeBufferWrite _ _, _, _, _, _, _, _, _, _, hp, _, _
  | .dataBufferWrite _ _, _, _, _, _, _, _, _, _, hp, _, _ | .ffi _ _ _ _ _ _, _, _, _, _, _, _, _, _, hp, _, _
  | .shareInst _ _ _, _, _, _, _, _, _, _, _, hp, _, _ | .break _, _, _, _, _, _, _, _, _, hp, _, _
  | .continue _, _, _, _, _, _, _, _, _, hp, _, _ | .assign _ _, _, _, _, _, _, _, _, _, hp, _, _
  | .store _ _, _, _, _, _, _, _, _, _, hp, _, _ => by
      simp only [copyPropProg, Prod.mk.injEq] at hp; cases hp.1; simp [wordRvBudget]
  | .mustTerminate q, cs, p', cs', s, res, s', hinv, hm, hp, herr, he => by
      simp only [copyPropProg] at hp
      rcases hq : copyPropProg q cs with ⟨q', c1⟩
      rw [hq] at hp; cases hp
      have hmEv := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.1
      rw [hmEv] at he
      rw [wordRvBudget, wordRvBudget]
      by_cases hz : s.termdep = 0
      · simp [hz]
      · simp only [hz, ↓reduceDIte] at he ⊢
        rcases heq : evaluate q { s with clock := wordSemMustTerminateLimit width, termdep := s.termdep - 1 } with ⟨rq, sq⟩
        rw [heq] at he
        have hrq : rq ≠ some .error := by rintro rfl; simp at he; exact herr he.1.symm
        exact wordRvBudget_copyPropProg q cs q' c1 _ rq sq hinv (cpStateModelsSame ⟨hm, rfl, rfl⟩) hq hrq heq
  | .seq p1 p2, cs, p', cs', s, res, s', hinv, hm, hp, herr, he => by
      simp only [copyPropProg] at hp
      rcases hq1 : copyPropProg p1 cs with ⟨q1, cs1⟩
      rcases hq2 : copyPropProg p2 cs1 with ⟨q2, cs2⟩
      rw [hq1, hq2] at hp; cases hp
      rw [evaluate_seq_eq] at he
      rw [wordRvBudget_seq_eq, wordRvBudget_seq_eq]
      rcases he1 : evaluate p1 s with ⟨r1, s1⟩
      rw [he1] at he
      have hr1 : r1 ≠ some .error := by rintro rfl; simp at he; exact herr he.1.symm
      obtain ⟨he1', hm1⟩ := copyPropCorrect p1 cs s q1 cs1 r1 s1 ⟨hinv, hm, hq1, hr1, he1⟩
      rw [he1', wordRvBudget_copyPropProg p1 cs q1 cs1 s r1 s1 hinv hm hq1 hr1 he1]
      cases r1 with
      | some _ => rfl
      | none =>
        simp only
        rw [wordRvBudget_copyPropProg p2 cs1 q2 cs2 s1 res s'
          (copyPropProgInv ⟨hinv, hq1⟩) (hm1 rfl) hq2 herr he]
  | .ite cmp r ri p1 p2, cs, p', cs', s, res, s', hinv, hm, hp, herr, he => by
      simp only [copyPropProg] at hp
      rcases hq1 : copyPropProg p1 cs with ⟨q1, cs1⟩
      rcases hq2 : copyPropProg p2 cs with ⟨q2, cs2⟩
      rw [hq1, hq2] at hp; cases hp
      have hi := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
      rw [hi] at he
      rw [wordRvBudget_ite_eq, wordRvBudget_ite_eq]
      rw [cpStateModelsDGetVar ⟨hinv, hm⟩, cpStateModelsDGetVarImm ⟨hinv, hm⟩]
      cases hx : getVar r s with
      | none => rfl
      | some x =>
        cases hy : getVarImm ri s with
        | none => rfl
        | some y =>
          simp only
          rw [hx, hy] at he; simp only at he
          cases hc : wordSemWordCmp cmp x y with
          | none => rfl
          | some b =>
            rw [hc] at he
            cases b
            · exact wordRvBudget_copyPropProg p2 cs q2 cs2 s res s' hinv hm hq2 herr he
            · exact wordRvBudget_copyPropProg p1 cs q1 cs1 s res s' hinv hm hq1 herr he
  | .loop names c exitNames, cs, p', cs', s, res, s', _, _, hp, herr, he => by
      simp only [copyPropProg] at hp
      rcases hq : copyPropProg c emptyEq with ⟨c', cx⟩
      rw [hq] at hp; cases hp
      exact wordRvBudget_loop_sameState Sc Sl Sr names exitNames c c'
        (fun v r st h1 h2 => (copyPropCorrect c emptyEq v c' cx r st ⟨emptyEqInv, emptyEqModel, hq, h2, h1⟩).1)
        (fun v r st h1 h2 => wordRvBudget_copyPropProg c emptyEq c' cx v r st emptyEqInv emptyEqModel hq h2 h1)
        s res s' he herr

theorem wordRvBudget_copyProp (p : WordLangProgHOL (BitVec width))
    (s : WordSemStateFiniteExact width C F) (res : Option (WordSemResult width))
    (s' : WordSemStateFiniteExact width C F)
    (he : evaluate p s = (res, s')) (herr : res ≠ some .error) :
    wordRvBudget Sc Sl Sr (copyProp p) s = wordRvBudget Sc Sl Sr p s := by
  unfold copyProp
  rcases hq : copyPropProg p emptyEq with ⟨p', cs'⟩
  exact wordRvBudget_copyPropProg Sc Sl Sr p emptyEq p' cs' s res s' emptyEqInv emptyEqModel hq herr he

end WordCopyBudget

/-! ## 3. `WordUnreach.removeUnreach` -/

section WordUnreachBudget
variable {width : Nat} [NeZero width] {C F : Type}
variable (Sc Sl Sr : Nat)
open WordUnreach

private theorem eval_isSome_seq_budget (p1 p2 : WordLangProgHOL (BitVec width))
    (s : WordSemStateFiniteExact width C F) (h : (evaluate p1 s).1.isSome) :
    wordRvBudget Sc Sl Sr (.seq p1 p2) s = wordRvBudget Sc Sl Sr p1 s := by
  rw [wordRvBudget_seq_eq]
  rcases he : evaluate p1 s with ⟨r1, s1⟩
  rw [he] at h
  cases r1 with
  | none => simp at h
  | some _ => rfl

private theorem wordRvBudget_simpSeq (p1 p2 : WordLangProgHOL (BitVec width))
    (s : WordSemStateFiniteExact width C F) (res : Option (WordSemResult width))
    (s1 : WordSemStateFiniteExact width C F)
    (he : evaluate (.seq p1 p2) s = (res, s1)) (herr : res ≠ some .error) :
    wordRvBudget Sc Sl Sr (simpSeq p1 p2) s = wordRvBudget Sc Sl Sr (.seq p1 p2) s := by
  unfold simpSeq
  by_cases hp2 : p2 = .skip
  · subst hp2; simp only [↓reduceIte]; exact (wordRvBudget_seq_skip_right Sc Sl Sr p1 s).symm
  simp only [hp2, ↓reduceIte]
  cases p1 with
  | skip => exact (wordRvBudget_seq_skip_left Sc Sl Sr p2 s).symm
  | raise v =>
    refine (eval_isSome_seq_budget Sc Sl Sr (.raise v) p2 s ?_).symm
    have ht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
    rw [ht]; cases getVar v s <;> [simp; cases jumpExc s <;> simp]
  | «return» v1 v2 =>
    refine (eval_isSome_seq_budget Sc Sl Sr (.return v1 v2) p2 s ?_).symm
    have ht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.1
    rw [ht]
    cases getVar v1 s with
    | none => simp
    | some w => cases w with | word _ => simp | loc _ _ => cases WordSemStateFiniteExact.getVars v2 s <;> simp
  | «break» k =>
    refine (eval_isSome_seq_budget Sc Sl Sr (.break k) p2 s ?_).symm
    have ht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
    rw [ht]; simp
  | «continue» k =>
    refine (eval_isSome_seq_budget Sc Sl Sr (.continue k) p2 s ?_).symm
    have ht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
    rw [ht]; simp
  | move n1 l1 =>
    cases hd : destSeqMove p2 with
    | none => rfl
    | some triple =>
      rcases triple with ⟨n2, l2, rest⟩
      have hp2Eq : p2 = .move n2 l2 ∧ rest = .skip ∨ p2 = .seq (.move n2 l2) rest := by
        cases p2 with
        | move m2 lm => simp [destSeqMove] at hd; obtain ⟨rfl, rfl, rfl⟩ := hd; exact Or.inl ⟨rfl, rfl⟩
        | seq a b =>
          cases a with
          | move m2 lm => simp [destSeqMove] at hd; obtain ⟨rfl, rfl, rfl⟩ := hd; exact Or.inr rfl
          | _ => simp [destSeqMove] at hd
        | _ => simp [destSeqMove] at hd
      rcases hp2Eq with ⟨rfl, rfl⟩ | rfl
      · simp only [↓reduceIte, wordRvBudget_move]
        rw [wordRvBudget_seq_eq, wordRvBudget_move]
        cases evaluate (.move n1 l1) s with | mk r _ => cases r <;> simp [wordRvBudget]
      · by_cases hr : rest = .skip
        · subst hr
          simp only [↓reduceIte, wordRvBudget_move]
          rw [wordRvBudget_seq_eq, wordRvBudget_move]
          cases evaluate (.move n1 l1) s with
          | mk r u =>
            cases r with
            | some _ => rfl
            | none =>
              simp only [Nat.zero_add]
              rw [wordRvBudget_seq_eq, wordRvBudget_move]
              cases evaluate (.move n2 l2) u with | mk r' _ => cases r' <;> simp [wordRvBudget]
        · simp only [hr, ↓reduceIte]
          rw [← wordRvBudget_seq_assoc Sc Sl Sr (.move n1 l1) (.move n2 l2) rest s]
          rw [wordRvBudget_seq_eq, wordRvBudget_seq_eq]
          have he' : evaluate (.seq (.seq (.move n1 l1) (.move n2 l2)) rest) s = (res, s1) := by
            rw [← evaluateSeqAssoc]; exact he
          rw [evaluate_seq_eq] at he'
          rcases hm12 : evaluate (.seq (.move n1 l1) (.move n2 l2)) s with ⟨r12, s12⟩
          rw [hm12] at he'
          have hr12 : r12 ≠ some .error := by rintro rfl; simp at he'; exact herr he'.1.symm
          have hmm : evaluate (.move (max n1 n2) (mergeMoves l1 l2)) s = (r12, s12) := by
            have h1 := mergeMovesThm n1 n2 (max n1 n2) .skip l1 l2 s r12 s12
              ⟨by rw [evaluateSeqAssoc, evaluateSeqSkip]; exact hm12, hr12⟩
            rw [evaluateSeqSkip] at h1; exact h1
          rw [hmm, wordRvBudget_move]
          have h0 : wordRvBudget Sc Sl Sr (.seq (.move n1 l1) (.move n2 l2)) s = 0 := by
            rw [wordRvBudget_seq_eq, wordRvBudget_move]
            cases evaluate (.move n1 l1) s with | mk r _ => cases r <;> simp [wordRvBudget]
          rw [h0]
  | _ => rfl

private theorem callNone_isSome_eval (dest : Option Nat) (args : List Nat)
    (handler : Option (Nat × WordLangProgHOL (BitVec width) × Nat × Nat))
    (s : WordSemStateFiniteExact width C F) :
    (evaluate (.call none dest args handler) s).1.isSome := by
  have ht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2
  rw [ht]
  cases WordSemStateFiniteExact.getVars args s with
  | none => simp
  | some xs =>
    simp only
    split
    · simp
    · cases wordSemFindCode dest (wordSemAddRetLoc (none : Option (List Nat × WordLangCutsetsHOL × WordLangProgHOL (BitVec width) × Nat × Nat)) xs) s.code s.stackSize with
      | none => simp
      | some triple =>
        rcases triple with ⟨args1, prog, ss⟩
        cases handler with
        | some _ => simp
        | none =>
          simp only; split
          · simp
          · rcases evaluate prog (callEnv args1 ss (decClock s)) with ⟨r, _⟩
            cases r with | none => simp [wordSemBadFunReturn] | some v => cases v <;> simp [wordSemBadFunReturn]

theorem wordRvBudget_seqAssocRight :
    ∀ (p1 p2 : WordLangProgHOL (BitVec width)) (s : WordSemStateFiniteExact width C F)
      (res : Option (WordSemResult width)) (s1 : WordSemStateFiniteExact width C F),
      evaluate (.seq p1 p2) s = (res, s1) → res ≠ some .error →
      wordRvBudget Sc Sl Sr (seqAssocRight p1 p2) s = wordRvBudget Sc Sl Sr (.seq p1 p2) s
  | .skip, p2, s, _, _, _, _ => by
      simp only [seqAssocRight]; exact (wordRvBudget_seq_skip_left Sc Sl Sr p2 s).symm
  | .seq q1 q2, p2, s, res, s1, he, herr => by
      simp only [seqAssocRight]
      have he1 : evaluate (.seq q1 (.seq q2 p2)) s = (res, s1) := by rw [evaluateSeqAssoc]; exact he
      rw [evaluate_seq_eq] at he1
      rcases hq1 : evaluate q1 s with ⟨r1, t1⟩
      rw [hq1] at he1
      have he2 : evaluate (.seq q1 (seqAssocRight q2 p2)) s = (res, s1) := by
        rw [evaluate_seq_eq, hq1]
        cases r1 with
        | some _ => exact he1
        | none => exact evaluateSeqAssocRightLemma q2 p2 t1 res s1 ⟨he1, herr⟩
      rw [wordRvBudget_seqAssocRight q1 (seqAssocRight q2 p2) s res s1 he2 herr]
      rw [wordRvBudget_seq_assoc Sc Sl Sr q1 q2 p2 s, wordRvBudget_seq_eq, wordRvBudget_seq_eq, hq1]
      cases r1 with
      | some _ => rfl
      | none =>
        simp only; congr 1
        exact wordRvBudget_seqAssocRight q2 p2 t1 res s1 he1 herr
  | .ite cmp r1 ri q1 q2, p2, s, res, s1, he, herr => by
      simp only [seqAssocRight]
      have he' : evaluate (.seq (.ite cmp r1 ri (seqAssocRight q1 .skip) (seqAssocRight q2 .skip)) p2) s = (res, s1) := by
        rw [evaluate_seq_eq] at he ⊢
        rcases hi : evaluate (.ite cmp r1 ri q1 q2) s with ⟨ri0, ti0⟩
        rw [hi] at he
        have hri0 : ri0 ≠ some .error := by rintro rfl; simp at he; exact herr he.1.symm
        have hi' : evaluate (.ite cmp r1 ri (seqAssocRight q1 .skip) (seqAssocRight q2 .skip)) s = (ri0, ti0) := by
          have hite := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
          rw [hite] at hi ⊢
          cases hx : getVar r1 s with
          | none => rw [hx] at hi; exact hi
          | some x =>
            cases hy : getVarImm ri s with
            | none => rw [hx, hy] at hi; exact hi
            | some y =>
              rw [hx, hy] at hi; simp only at hi ⊢
              cases hc : wordSemWordCmp cmp x y with
              | none => rw [hc] at hi; exact hi
              | some b =>
                rw [hc] at hi; cases b
                · exact evaluateSeqAssocRightLemma q2 .skip s ri0 ti0 ⟨by rw [evaluateSeqSkip]; exact hi, hri0⟩
                · exact evaluateSeqAssocRightLemma q1 .skip s ri0 ti0 ⟨by rw [evaluateSeqSkip]; exact hi, hri0⟩
        rw [hi']; exact he
      rw [wordRvBudget_simpSeq Sc Sl Sr _ p2 s res s1 he' herr]
      rw [wordRvBudget_seq_eq, wordRvBudget_seq_eq]
      rw [evaluate_seq_eq] at he
      rcases hi : evaluate (.ite cmp r1 ri q1 q2) s with ⟨ri0, ti0⟩
      rw [hi] at he
      have hri0 : ri0 ≠ some .error := by rintro rfl; simp at he; exact herr he.1.symm
      have hi' : evaluate (.ite cmp r1 ri (seqAssocRight q1 .skip) (seqAssocRight q2 .skip)) s = (ri0, ti0) := by
        have hite := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
        rw [hite] at hi ⊢
        cases hx : getVar r1 s with
        | none => rw [hx] at hi; exact hi
        | some x =>
          cases hy : getVarImm ri s with
          | none => rw [hx, hy] at hi; exact hi
          | some y =>
            rw [hx, hy] at hi; simp only at hi ⊢
            cases hc : wordSemWordCmp cmp x y with
            | none => rw [hc] at hi; exact hi
            | some b =>
              rw [hc] at hi; cases b
              · exact evaluateSeqAssocRightLemma q2 .skip s ri0 ti0 ⟨by rw [evaluateSeqSkip]; exact hi, hri0⟩
              · exact evaluateSeqAssocRightLemma q1 .skip s ri0 ti0 ⟨by rw [evaluateSeqSkip]; exact hi, hri0⟩
      rw [hi']
      have hbudIte : wordRvBudget Sc Sl Sr (.ite cmp r1 ri (seqAssocRight q1 .skip) (seqAssocRight q2 .skip)) s =
          wordRvBudget Sc Sl Sr (.ite cmp r1 ri q1 q2) s := by
        have hite := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
        rw [hite] at hi
        rw [wordRvBudget_ite_eq, wordRvBudget_ite_eq]
        cases hx : getVar r1 s with
        | none => rfl
        | some x =>
          cases hy : getVarImm ri s with
          | none => rfl
          | some y =>
            simp only; rw [hx, hy] at hi; simp only at hi
            cases hc : wordSemWordCmp cmp x y with
            | none => rfl
            | some b =>
              rw [hc] at hi; cases b
              · rw [wordRvBudget_seqAssocRight q2 .skip s ri0 ti0 (by rw [evaluateSeqSkip]; exact hi) hri0,
                  wordRvBudget_seq_skip_right]
              · rw [wordRvBudget_seqAssocRight q1 .skip s ri0 ti0 (by rw [evaluateSeqSkip]; exact hi) hri0,
                  wordRvBudget_seq_skip_right]
      rw [hbudIte]
  | .mustTerminate q, p2, s, res, s1, he, herr => by
      simp only [seqAssocRight]
      rw [evaluate_seq_eq] at he
      rcases hm0 : evaluate (.mustTerminate q) s with ⟨rm, tm⟩
      rw [hm0] at he
      have hrm : rm ≠ some .error := by rintro rfl; simp at he; exact herr he.1.symm
      have hmEv := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.1
      have hm0' : evaluate (.mustTerminate (seqAssocRight q .skip)) s = (rm, tm) := by
        rw [hmEv] at hm0 ⊢
        by_cases hz : s.termdep = 0
        · rw [if_pos hz] at hm0 ⊢; exact hm0
        · rw [if_neg hz] at hm0 ⊢
          rcases hq : evaluate q { s with clock := wordSemMustTerminateLimit width, termdep := s.termdep - 1 } with ⟨rq, sq⟩
          rw [hq] at hm0
          have hrq : rq ≠ some .error := by rintro rfl; simp at hm0; exact hrm hm0.1.symm
          rw [evaluateSeqAssocRightLemma q .skip _ rq sq ⟨by rw [evaluateSeqSkip]; exact hq, hrq⟩]; exact hm0
      rw [wordRvBudget_simpSeq Sc Sl Sr _ p2 s res s1 (by rw [evaluate_seq_eq, hm0']; exact he) herr]
      rw [wordRvBudget_seq_eq, wordRvBudget_seq_eq, hm0, hm0']
      have hbudM : wordRvBudget Sc Sl Sr (.mustTerminate (seqAssocRight q .skip)) s =
          wordRvBudget Sc Sl Sr (.mustTerminate q) s := by
        rw [hmEv] at hm0
        rw [wordRvBudget, wordRvBudget]
        by_cases hz : s.termdep = 0
        · simp [hz]
        · simp only [hz, ↓reduceDIte] at hm0 ⊢
          rcases hq : evaluate q { s with clock := wordSemMustTerminateLimit width, termdep := s.termdep - 1 } with ⟨rq, sq⟩
          rw [hq] at hm0
          have hrq : rq ≠ some .error := by rintro rfl; simp at hm0; exact hrm hm0.1.symm
          rw [wordRvBudget_seqAssocRight q .skip _ rq sq (by rw [evaluateSeqSkip]; exact hq) hrq,
            wordRvBudget_seq_skip_right]
      rw [hbudM]
  | .call none dest args handler, p2, s, _, _, _, _ => by
      simp only [seqAssocRight]
      exact (eval_isSome_seq_budget Sc Sl Sr (.call none dest args handler) p2 s
        (callNone_isSome_eval dest args handler s)).symm
  | .call (some (n, names, rh, l1, l2)) dest args handler, p2, s, res, s1, he, herr => by
      rw [seqAssocRight.eq_def]; simp only
      rw [evaluate_seq_eq] at he
      rcases hc0 : evaluate (.call (some (n, names, rh, l1, l2)) dest args handler) s with ⟨rc, tc⟩
      rw [hc0] at he
      have hrc : rc ≠ some .error := by rintro rfl; simp at he; exact herr he.1.symm
      have hcal := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2
      cases handler with
      | none =>
        have hc0' : evaluate (.call (some (n, names, seqAssocRight rh .skip, l1, l2)) dest args none) s = (rc, tc) := by
          have := evaluateSeqAssocRightLemma (.call (some (n, names, rh, l1, l2)) dest args none) .skip s rc tc
            ⟨by rw [evaluateSeqSkip]; exact hc0, hrc⟩
          simpa [seqAssocRight, simpSeq] using this
        rw [wordRvBudget_simpSeq Sc Sl Sr _ p2 s res s1 (by rw [evaluate_seq_eq, hc0']; exact he) herr]
        rw [wordRvBudget_seq_eq, wordRvBudget_seq_eq, hc0, hc0']
        have hbudC : wordRvBudget Sc Sl Sr (.call (some (n, names, seqAssocRight rh .skip, l1, l2)) dest args none) s =
            wordRvBudget Sc Sl Sr (.call (some (n, names, rh, l1, l2)) dest args none) s := by
          rw [hcal] at hc0
          rw [wordRvBudget_call_eq, wordRvBudget_call_eq]
          cases hga : WordSemStateFiniteExact.getVars args s with
          | none => rfl
          | some xs =>
            rw [hga] at hc0; simp only at hc0 ⊢
            by_cases hbad : wordSemBadDestArgs dest args = true
            · simp [hbad]
            simp only [hbad, Bool.false_eq_true, ↓reduceIte, wordSemAddRetLoc] at hc0 ⊢
            cases hfc : wordSemFindCode dest (.loc l1 l2 :: xs) s.code s.stackSize with
            | none => rfl
            | some triple =>
              rw [hfc] at hc0; rcases triple with ⟨args1, prog, ss⟩; simp only at hc0 ⊢
              by_cases hdom : sptDomainEmpty names.1 ∨ ¬ n.Nodup
              · simp [hdom]
              simp only [hdom, ↓reduceIte] at hc0 ⊢
              cases hce : wordSemCutEnvs names s.locals with
              | none => rfl
              | some envs =>
                rw [hce] at hc0; simp only at hc0 ⊢
                by_cases hz : s.clock = 0
                · simp [hz]
                simp only [hz, ↓reduceIte] at hc0 ⊢
                rcases hcv : evaluate prog (callEnv args1 ss (pushEnv envs none (decClock s))) with ⟨rp, s2⟩
                rw [hcv] at hc0
                rcases rp with _ | v
                · rfl
                · cases v with
                  | result x ys =>
                    simp only at hc0 ⊢
                    by_cases hx : x ≠ .loc l1 l2 ∨ ys.length ≠ n.length
                    · simp [hx]
                    simp only [hx, ↓reduceIte] at hc0 ⊢
                    cases hpop : popEnv s2 with
                    | none => rfl
                    | some st1 =>
                      rw [hpop] at hc0; simp only at hc0 ⊢
                      by_cases hdu : sptDomainEqUnion st1.locals envs.1 envs.2
                      · simp only [hdu, ↓reduceIte] at hc0 ⊢
                        rw [wordRvBudget_seqAssocRight rh .skip (setVars n ys st1) rc tc
                          (by rw [evaluateSeqSkip]; exact hc0) hrc, wordRvBudget_seq_skip_right]
                      · simp [hdu]
                  | _ => rfl
        rw [hbudC]
      | some hdp =>
        cases hdp with | mk hn hdp1 => cases hdp1 with | mk hp hdp2 => cases hdp2 with | mk hl1 hl2 =>
        have hc0' : evaluate (.call (some (n, names, seqAssocRight rh .skip, l1, l2)) dest args
            (some (hn, seqAssocRight hp .skip, hl1, hl2))) s = (rc, tc) := by
          have := evaluateSeqAssocRightLemma (.call (some (n, names, rh, l1, l2)) dest args (some (hn, hp, hl1, hl2)))
            .skip s rc tc ⟨by rw [evaluateSeqSkip]; exact hc0, hrc⟩
          simpa [seqAssocRight, simpSeq] using this
        rw [wordRvBudget_simpSeq Sc Sl Sr _ p2 s res s1 (by rw [evaluate_seq_eq, hc0']; exact he) herr]
        rw [wordRvBudget_seq_eq, wordRvBudget_seq_eq, hc0, hc0']
        have hbudC : wordRvBudget Sc Sl Sr (.call (some (n, names, seqAssocRight rh .skip, l1, l2)) dest args
              (some (hn, seqAssocRight hp .skip, hl1, hl2))) s =
            wordRvBudget Sc Sl Sr (.call (some (n, names, rh, l1, l2)) dest args (some (hn, hp, hl1, hl2))) s := by
          rw [hcal] at hc0
          rw [wordRvBudget_call_eq, wordRvBudget_call_eq]
          cases hga : WordSemStateFiniteExact.getVars args s with
          | none => rfl
          | some xs =>
            rw [hga] at hc0; simp only at hc0 ⊢
            by_cases hbad : wordSemBadDestArgs dest args = true
            · simp [hbad]
            simp only [hbad, Bool.false_eq_true, ↓reduceIte, wordSemAddRetLoc] at hc0 ⊢
            cases hfc : wordSemFindCode dest (.loc l1 l2 :: xs) s.code s.stackSize with
            | none => rfl
            | some triple =>
              rw [hfc] at hc0; rcases triple with ⟨args1, prog, ss⟩; simp only at hc0 ⊢
              by_cases hdom : sptDomainEmpty names.1 ∨ ¬ n.Nodup
              · simp [hdom]
              simp only [hdom, ↓reduceIte] at hc0 ⊢
              cases hce : wordSemCutEnvs names s.locals with
              | none => rfl
              | some envs =>
                rw [hce] at hc0; simp only at hc0 ⊢
                by_cases hz : s.clock = 0
                · simp [hz]
                simp only [hz, ↓reduceIte] at hc0 ⊢
                have hp' : pushEnv envs (some (hn, seqAssocRight hp .skip, hl1, hl2)) (decClock s) =
                    pushEnv envs (some (hn, hp, hl1, hl2)) (decClock s) := rfl
                rw [hp']
                rcases hcv : evaluate prog (callEnv args1 ss (pushEnv envs (some (hn, hp, hl1, hl2)) (decClock s))) with ⟨rp, s2⟩
                rw [hcv] at hc0
                rcases rp with _ | v
                · rfl
                · cases v with
                  | result x ys =>
                    simp only at hc0 ⊢
                    by_cases hx : x ≠ .loc l1 l2 ∨ ys.length ≠ n.length
                    · simp [hx]
                    simp only [hx, ↓reduceIte] at hc0 ⊢
                    cases hpop : popEnv s2 with
                    | none => rfl
                    | some st1 =>
                      rw [hpop] at hc0; simp only at hc0 ⊢
                      by_cases hdu : sptDomainEqUnion st1.locals envs.1 envs.2
                      · simp only [hdu, ↓reduceIte] at hc0 ⊢
                        rw [wordRvBudget_seqAssocRight rh .skip (setVars n ys st1) rc tc
                          (by rw [evaluateSeqSkip]; exact hc0) hrc, wordRvBudget_seq_skip_right]
                      · simp [hdu]
                  | exception x y =>
                    simp only at hc0 ⊢
                    by_cases hx : x ≠ .loc hl1 hl2
                    · simp [hx]
                    simp only [hx, ↓reduceIte] at hc0 ⊢
                    by_cases hdu : sptDomainEqUnion s2.locals envs.1 envs.2
                    · simp only [hdu, ↓reduceIte] at hc0 ⊢
                      rw [wordRvBudget_seqAssocRight hp .skip (setVar hn y s2) rc tc
                        (by rw [evaluateSeqSkip]; exact hc0) hrc, wordRvBudget_seq_skip_right]
                    · simp [hdu]
                  | _ => rfl
        rw [hbudC]
  | .loop names body exitNames, p2, s, res, s1, he, herr => by
      simp only [seqAssocRight]
      rw [evaluate_seq_eq] at he
      rcases hl0 : evaluate (.loop names body exitNames) s with ⟨rl, tl⟩
      rw [hl0] at he
      have hrl : rl ≠ some .error := by rintro rfl; simp at he; exact herr he.1.symm
      have hl0' : evaluate (.loop names (seqAssocRight body .skip) exitNames) s = (rl, tl) :=
        evaluateLoopBodyEq body (seqAssocRight body .skip) names exitNames
          (fun v r st ⟨h1, h2⟩ => evaluateSeqAssocRightLemma body .skip v r st ⟨by rw [evaluateSeqSkip]; exact h1, h2⟩)
          s rl tl ⟨hl0, hrl⟩
      rw [wordRvBudget_simpSeq Sc Sl Sr _ p2 s res s1 (by rw [evaluate_seq_eq, hl0']; exact he) herr]
      rw [wordRvBudget_seq_eq, wordRvBudget_seq_eq, hl0, hl0']
      have hbudL := wordRvBudget_loop_sameState Sc Sl Sr names exitNames body (seqAssocRight body .skip)
        (fun v r st h1 h2 => evaluateSeqAssocRightLemma body .skip v r st ⟨by rw [evaluateSeqSkip]; exact h1, h2⟩)
        (fun v r st h1 h2 => by
          rw [wordRvBudget_seqAssocRight body .skip v r st (by rw [evaluateSeqSkip]; exact h1) h2,
            wordRvBudget_seq_skip_right])
        s rl tl hl0 hrl
      rw [hbudL]
  | .move _ _, p2, s, res, s1, he, herr | .inst _, p2, s, res, s1, he, herr
  | .assign _ _, p2, s, res, s1, he, herr | .get _ _, p2, s, res, s1, he, herr
  | .set _ _, p2, s, res, s1, he, herr | .store _ _, p2, s, res, s1, he, herr
  | .alloc _ _, p2, s, res, s1, he, herr | .storeConsts _ _ _ _ _, p2, s, res, s1, he, herr
  | .raise _, p2, s, res, s1, he, herr | .return _ _, p2, s, res, s1, he, herr
  | .break _, p2, s, res, s1, he, herr | .continue _, p2, s, res, s1, he, herr
  | .tick, p2, s, res, s1, he, herr | .opCurrHeap _ _ _, p2, s, res, s1, he, herr
  | .locValue _ _, p2, s, res, s1, he, herr | .install _ _ _ _ _, p2, s, res, s1, he, herr
  | .codeBufferWrite _ _, p2, s, res, s1, he, herr | .dataBufferWrite _ _, p2, s, res, s1, he, herr
  | .ffi _ _ _ _ _ _, p2, s, res, s1, he, herr | .shareInst _ _ _, p2, s, res, s1, he, herr =>
      wordRvBudget_simpSeq Sc Sl Sr _ p2 s res s1 he herr
termination_by p1 _ _ _ _ _ _ => sizeOf p1
decreasing_by
  all_goals simp_wf
  all_goals (try subst_vars)
  all_goals (try simp only [Option.some.sizeOf_spec, Prod.mk.sizeOf_spec])
  all_goals omega

theorem wordRvBudget_removeUnreach (p : WordLangProgHOL (BitVec width))
    (s : WordSemStateFiniteExact width C F) (res : Option (WordSemResult width))
    (s1 : WordSemStateFiniteExact width C F)
    (he : evaluate p s = (res, s1)) (herr : res ≠ some .error) :
    wordRvBudget Sc Sl Sr (removeUnreach p) s = wordRvBudget Sc Sl Sr p s := by
  unfold removeUnreach
  rw [wordRvBudget_seqAssocRight Sc Sl Sr p .skip s res s1 (by rw [evaluateSeqSkip]; exact he) herr,
    wordRvBudget_seq_skip_right]

end WordUnreachBudget

/-! ## 4. `WordAlloc.removeDeadProg` -/

section RemoveDeadBudget
variable {width : Nat} [NeZero width] {C F : Type}
variable (Sc Sl Sr : Nat)
open WordAlloc

private theorem wordRvBudget_removeDead_loop (names exitNames : WordLangNumSetHOL)
    (body body' : WordLangProgHOL (BitVec width)) (lt : List (NumSet × NumSet))
    (hflat : flatExpConventions body = true)
    (hrd : (removeDead body names [] ((names, exitNames) :: lt)).1 = body')
    (hBud : ∀ (st rst : WordSemStateFiniteExact width C F) (t : Spt (WordLocW width))
      (tstore : HolFiniteMapExact WordStoreHOL (WordLocW width)) (r : Option (WordSemResult width))
      (livein : NumSet) (nlivein : List WordStoreHOL),
      removeDead body names [] ((names, exitNames) :: lt) = (body', livein, nlivein) →
      strongLocalsRel id (sptDomain livein) st.locals t →
      liveStoreRel nlivein st.store tstore →
      evaluate body st = (r, rst) → r ≠ some .error →
      wordRvBudget Sc Sl Sr body' { st with locals := t, store := tstore } =
        wordRvBudget Sc Sl Sr body st) :
    ∀ (st rst : WordSemStateFiniteExact width C F) (t : Spt (WordLocW width))
      (tstore : HolFiniteMapExact WordStoreHOL (WordLocW width)) (res : Option (WordSemResult width)),
      strongLocalsRel id (sptDomain names) st.locals t →
      st.store = tstore →
      evaluate (.loop names body exitNames) st = (res, rst) → res ≠ some .error →
      wordRvBudget Sc Sl Sr (.loop names body' exitNames) { st with locals := t, store := tstore } =
        wordRvBudget Sc Sl Sr (.loop names body exitNames) st := by
  intro st
  induction hcl : (st.termdep, st.clock) using
      (Prod.lex Nat.lt_wfRel Nat.lt_wfRel).wf.induction generalizing st with
  | _ mm ih =>
  subst hcl
  intro rst t tstore res hl hs he herr
  subst hs
  have ht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
  rw [ht] at he
  rw [wordRvBudget, wordRvBudget]
  cases hcs : cutState (names, .ln) st with
  | none =>
    rw [hcs] at he; simp only [Prod.mk.injEq] at he; exact absurd he.1.symm herr
  | some s0 =>
    rw [hcs] at he
    have ⟨env, hce, hs0eq⟩ : ∃ env, wordSemCutEnv (names, .ln) st.locals = some env ∧
        s0 = { st with locals := env } := by
      unfold cutState at hcs; cases h : wordSemCutEnv (names, .ln) st.locals with
      | none => simp [h] at hcs
      | some e => simp [h] at hcs; exact ⟨e, rfl, hcs.symm⟩
    subst hs0eq
    have hce' : wordSemCutEnv (names, .ln) t = some env :=
      strongLocalsRelICutEnv (names, .ln) st t env
        ⟨strongLocalsRelSubset id _ (sptDomain names) st.locals t ⟨fun x hx => by
          rcases hx with h1 | h2
          · exact h1
          · simp [sptDomain, sptLookup] at h2, hl⟩, hce⟩
    have hcs' : cutState (names, .ln) { st with locals := t, store := st.store } =
        some { st with locals := env } := by
      simp [cutState, hce']
    rw [hcs']
    simp only [fix_clock_evaluate] at he ⊢
    rcases hb : evaluate body { st with locals := env } with ⟨r1, s1⟩
    rw [hb] at he
    have hr1 : r1 ≠ some .error := by
      rintro rfl; simp [wordSemContLoop, wordSemExitLoop] at he; exact herr he.1.symm
    rcases hrdFull : removeDead body names [] ((names, exitNames) :: lt) with ⟨b'', lin, nlin⟩
    have hbEq : b'' = body' := by rw [hrdFull] at hrd; exact hrd
    subst hbEq
    have hstEq : ({ { st with locals := env } with locals := env, store := st.store } :
        WordSemStateFiniteExact width C F) = { st with locals := env } := rfl
    obtain ⟨t1, ts1, hb', hpost1⟩ := evaluateRemoveDead body names [] ((names, exitNames) :: lt) b'' lin nlin
      { st with locals := env } env st.store r1 s1
      ⟨strongLocalsRelIdRefl _ _, liveStoreRelRefl _ _, hb, hflat, hrdFull, hr1⟩
    have hbud1 := hBud { st with locals := env } s1 env st.store r1 lin nlin hrdFull
      (strongLocalsRelIdRefl _ _) (liveStoreRelRefl _ _) hb hr1
    rw [hstEq] at hb' hbud1
    rw [hb', hbud1]
    by_cases hcont : wordSemContLoop r1 = true
    · simp only [hcont, ↓reduceIte] at he ⊢
      by_cases hz : s1.clock = 0
      · simp [hz]
      · simp only [hz, ↓reduceDIte, wordSemSTOP] at he ⊢
        obtain ⟨hclk1, htd1⟩ := evaluate_clock body { st with locals := env } r1 s1 hb
        dsimp only at hclk1 htd1
        have hlt : Prod.Lex (· < ·) (· < ·) ((decClock s1).termdep, (decClock s1).clock)
            (st.termdep, st.clock) := by
          rw [show (decClock s1).termdep = st.termdep by simp [decClock, htd1]]
          exact Prod.Lex.right _ (by simp [decClock]; omega)
        have ⟨hl1, hs1⟩ : strongLocalsRel id (sptDomain names) (decClock s1).locals t1 ∧
            (decClock s1).store = ts1 := by
          rcases r1 with _ | v
          · exact ⟨hpost1.1, (liveStoreRelNil _ _).mp hpost1.2⟩
          · cases v with
            | «continue» k =>
              cases k with
              | zero =>
                simp only [removeDeadPost, sptOel] at hpost1
                exact ⟨hpost1.2, hpost1.1⟩
              | succ _ => simp [wordSemContLoop] at hcont
            | _ => simp [wordSemContLoop] at hcont
        have hdecEq : (decClock { s1 with locals := t1, store := ts1 } :
            WordSemStateFiniteExact width C F) = { decClock s1 with locals := t1, store := ts1 } := rfl
        rw [hdecEq]
        rw [ih _ hlt (decClock s1) rfl rst t1 ts1 res hl1 hs1 he herr]
    · simp [hcont]

theorem wordRvBudget_removeDead :
    ∀ (prog : WordLangProgHOL (BitVec width)) (live : NumSet) (nlive : List WordStoreHOL)
      (lt : List (NumSet × NumSet)) (prog' : WordLangProgHOL (BitVec width))
      (livein : NumSet) (nlivein : List WordStoreHOL)
      (st : WordSemStateFiniteExact width C F) (t : Spt (WordLocW width))
      (tstore : HolFiniteMapExact WordStoreHOL (WordLocW width))
      (res : Option (WordSemResult width)) (rst : WordSemStateFiniteExact width C F),
      strongLocalsRel id (sptDomain livein) st.locals t →
      liveStoreRel nlivein st.store tstore →
      evaluate prog st = (res, rst) →
      flatExpConventions prog = true →
      removeDead prog live nlive lt = (prog', livein, nlivein) →
      res ≠ some .error →
      wordRvBudget Sc Sl Sr prog' { st with locals := t, store := tstore } =
        wordRvBudget Sc Sl Sr prog st
  | .move _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _ => by
      rw [removeDead] at hrd; split at hrd <;> (cases hrd; simp [wordRvBudget])
  | .inst _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _ => by
      rw [removeDead] at hrd; split at hrd <;> (cases hrd; simp [wordRvBudget])
  | .get _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _ => by
      rw [removeDead] at hrd; split at hrd <;> (cases hrd; simp [wordRvBudget])
  | .opCurrHeap _ _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _ => by
      rw [removeDead] at hrd; split at hrd <;> (cases hrd; simp [wordRvBudget])
  | .locValue _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _ => by
      rw [removeDead] at hrd; split at hrd <;> (cases hrd; simp [wordRvBudget])
  | .set storeName exp, _, nlive, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _ => by
      rw [removeDead.eq_def] at hrd; simp only at hrd
      cases exp with
      | var _ =>
        by_cases hm : storeName ∈ nlive
        · simp only [hm, ↓reduceIte, Prod.mk.injEq] at hrd; obtain ⟨rfl, _, _⟩ := hrd; simp [wordRvBudget]
        · simp only [hm, ↓reduceIte, Prod.mk.injEq] at hrd; obtain ⟨rfl, _, _⟩ := hrd; simp [wordRvBudget]
      | _ => simp only [Prod.mk.injEq] at hrd; obtain ⟨rfl, _, _⟩ := hrd; simp [wordRvBudget]
  | .skip, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _
  | .assign _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _
  | .store _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _
  | .alloc _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _
  | .storeConsts _ _ _ _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _
  | .raise _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _
  | .return _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _
  | .break _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _
  | .continue _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _
  | .tick, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _
  | .install _ _ _ _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _
  | .codeBufferWrite _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _
  | .dataBufferWrite _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _
  | .ffi _ _ _ _ _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _
  | .shareInst _ _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hrd, _ => by
      rw [removeDead.eq_def] at hrd; simp only [Prod.mk.injEq] at hrd; obtain ⟨rfl, _, _⟩ := hrd; simp [wordRvBudget]
  | .seq s1 s2, live, nlive, lt, prog', livein, nlivein, st, t, tstore, res, rst, hl, hs, hev, hflat, hrd, herr => by
      simp only [flatExpConventions, Bool.and_eq_true] at hflat
      rw [removeDead] at hrd
      rcases h2 : removeDead s2 live nlive lt with ⟨s2', l2, n2⟩
      rw [h2] at hrd; dsimp only at hrd
      rcases h1 : removeDead s1 l2 n2 lt with ⟨s1', l1, n1⟩
      rw [h1] at hrd; dsimp only at hrd
      simp only [Prod.mk.injEq] at hrd; obtain ⟨hp, rfl, rfl⟩ := hrd; subst hp
      rw [evaluate_seq_eq] at hev
      rcases he1 : evaluate s1 st with ⟨r1, st1⟩
      rw [he1] at hev
      have herr1 : r1 ≠ some .error := by rintro rfl; simp at hev; exact herr hev.1.symm
      obtain ⟨t1, ts1, hT1, hp1⟩ := evaluateRemoveDead s1 l2 n2 lt s1' l1 n1 st t tstore r1 st1
        ⟨hl, hs, he1, hflat.1, h1, herr1⟩
      have hbud1 := wordRvBudget_removeDead s1 l2 n2 lt s1' l1 n1 st t tstore r1 st1
        hl hs he1 hflat.1 h1 herr1
      rw [wordRvBudget_seq_eq, he1]
      cases r1 with
      | some r =>
        have hns : s1' ≠ .skip := by
          rintro rfl; rw [(evaluate_def_rebound (width := width) (C := C) (F := F)).1] at hT1; cases hT1
        split
        · exact absurd rfl hns
        · exact hbud1
        · rw [wordRvBudget_seq_eq, hT1]; exact hbud1
      | none =>
        obtain ⟨hl1, hs1⟩ := hp1
        have hbud2 := wordRvBudget_removeDead s2 live nlive lt s2' l2 n2 st1 t1 ts1 res rst
          hl1 hs1 hev hflat.2 h2 herr
        split
        · rw [(evaluate_def_rebound (width := width) (C := C) (F := F)).1] at hT1
          simp only [Prod.mk.injEq] at hT1
          have h0 : wordRvBudget Sc Sl Sr s1 st = 0 := by rw [← hbud1, wordRvBudget_skip]
          simp only; rw [hT1.2, hbud2, h0, Nat.zero_add]
        · have h0 : wordRvBudget Sc Sl Sr s2 st1 = 0 := by rw [← hbud2, wordRvBudget_skip]
          simp only; rw [hbud1, h0, Nat.add_zero]
        · rw [wordRvBudget_seq_eq, hT1]; simp only [hbud1, hbud2]
  | .mustTerminate q, live, nlive, lt, prog', livein, nlivein, st, t, tstore, res, rst, hl, hs, hev, hflat, hrd, herr => by
      rw [removeDead] at hrd
      rcases hq : removeDead q live nlive lt with ⟨q', l1, n1⟩
      rw [hq] at hrd; cases hrd
      have hmEv := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.1
      rw [hmEv] at hev
      rw [wordRvBudget, wordRvBudget]
      by_cases hz : st.termdep = 0
      · simp [hz]
      · simp only [hz, ↓reduceDIte] at hev ⊢
        rcases heq : evaluate q { st with clock := wordSemMustTerminateLimit width, termdep := st.termdep - 1 } with ⟨rq, sq⟩
        rw [heq] at hev
        have hrq : rq ≠ some .error := by rintro rfl; simp at hev; exact herr hev.1.symm
        exact wordRvBudget_removeDead q live nlive lt q' livein nlivein
          { st with clock := wordSemMustTerminateLimit width, termdep := st.termdep - 1 } t tstore rq sq hl hs heq hflat hq hrq
  | .ite cmp r1 ri e2 e3, live, nlive, lt, prog', livein, nlivein, st, t, tstore, res, rst, hl, hs, hev, hflat, hrd, herr => by
      simp only [flatExpConventions, Bool.and_eq_true] at hflat
      rw [removeDead] at hrd
      rcases h2 : removeDead e2 live nlive lt with ⟨e2', l2, n2⟩
      rcases h3 : removeDead e3 live nlive lt with ⟨e3', l3, n3⟩
      rw [h2, h3] at hrd; dsimp only at hrd
      simp only [Prod.mk.injEq] at hrd; obtain ⟨hp, rfl, rfl⟩ := hrd; subst hp
      have hi := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
      rw [hi] at hev
      have hdom1 : sptDomain (match ri with
          | .reg r2 => sptInsert r2 () (sptInsert r1 () (sptUnion l2 l3))
          | _ => sptInsert r1 () (sptUnion l2 l3)) r1 := by
        cases ri <;> simp [sptDomain, sptLookup_sptInsert]
      have hl1 : strongLocalsRel id (sptDomain l2) st.locals t :=
        strongLocalsRelSubset id (sptDomain l2) _ st.locals t ⟨fun x hx => by
          cases ri with
          | imm _ =>
            simp only [sptDomain, sptLookup_sptInsert, sptLookup_sptUnion]
            by_cases h1 : x = r1
            · simp [h1]
            · simp only [h1, ↓reduceIte]
              cases h : sptLookup x l2 with
              | none => simp [sptDomain, h] at hx
              | some _ => simp
          | reg r2 =>
            simp only [sptDomain, sptLookup_sptInsert, sptLookup_sptUnion]
            by_cases h2' : x = r2
            · simp [h2']
            · simp only [h2', ↓reduceIte]
              by_cases h1 : x = r1
              · simp [h1]
              · simp only [h1, ↓reduceIte]
                cases h : sptLookup x l2 with
                | none => simp [sptDomain, h] at hx
                | some _ => simp, hl⟩
      have hl2 : strongLocalsRel id (sptDomain l3) st.locals t :=
        strongLocalsRelSubset id (sptDomain l3) _ st.locals t ⟨fun x hx => by
          cases ri with
          | imm _ =>
            simp only [sptDomain, sptLookup_sptInsert, sptLookup_sptUnion]
            by_cases h1 : x = r1
            · simp [h1]
            · simp only [h1, ↓reduceIte]
              cases h : sptLookup x l2 with
              | some _ => simp
              | none =>
                cases h' : sptLookup x l3 with
                | none => simp [sptDomain, h'] at hx
                | some _ => simp
          | reg r2 =>
            simp only [sptDomain, sptLookup_sptInsert, sptLookup_sptUnion]
            by_cases h2' : x = r2
            · simp [h2']
            · simp only [h2', ↓reduceIte]
              by_cases h1 : x = r1
              · simp [h1]
              · simp only [h1, ↓reduceIte]
                cases h : sptLookup x l2 with
                | some _ => simp
                | none =>
                  cases h' : sptLookup x l3 with
                  | none => simp [sptDomain, h'] at hx
                  | some _ => simp, hl⟩
      have hs1 : liveStoreRel n2 st.store tstore := fun s hs' => hs s (by
        simp only [List.mem_filter, decide_eq_true_eq, not_and]; exact fun h => absurd h hs')
      have hs2 : liveStoreRel n3 st.store tstore := fun s hs' => hs s (by
        simp only [List.mem_filter, decide_eq_true_eq, not_and]; exact fun _ h => absurd h hs')
      cases hx : getVar r1 st with
      | none => rw [hx] at hev; simp at hev; exact absurd hev.1.symm herr
      | some x =>
        have hx' : getVar r1 { st with locals := t, store := tstore } = some x :=
          hl r1 x ⟨hdom1, hx⟩
        cases hy : getVarImm ri st with
        | none => rw [hx, hy] at hev; simp at hev; exact absurd hev.1.symm herr
        | some y =>
          have hy' : getVarImm ri { st with locals := t, store := tstore } = some y := by
            cases ri with
            | imm _ => exact hy
            | reg r2 =>
              have hdom2 : sptDomain (sptInsert r2 () (sptInsert r1 () (sptUnion l2 l3))) r2 := by
                simp [sptDomain, sptLookup_sptInsert]
              exact hl r2 y ⟨hdom2, hy⟩
          rw [hx, hy] at hev; simp only at hev
          cases hcmp : wordSemWordCmp cmp x y with
          | none => rw [hcmp] at hev; simp at hev; exact absurd hev.1.symm herr
          | some b =>
            rw [hcmp] at hev
            cases b with
            | false =>
              have hbud := wordRvBudget_removeDead e3 live nlive lt e3' l3 n3 st t tstore res rst
                hl2 hs2 hev hflat.2 h3 herr
              rw [wordRvBudget_ite_eq, hx, hy]; simp only [hcmp]
              split
              · exact hbud
              · rw [wordRvBudget_ite_eq, hx', hy']; simp only [hcmp]; exact hbud
            | true =>
              have hbud := wordRvBudget_removeDead e2 live nlive lt e2' l2 n2 st t tstore res rst
                hl1 hs1 hev hflat.1 h2 herr
              rw [wordRvBudget_ite_eq, hx, hy]; simp only [hcmp]
              split
              · exact hbud
              · rw [wordRvBudget_ite_eq, hx', hy']; simp only [hcmp]; exact hbud
  | .call none dest args h, live, nlive, lt, prog', livein, nlivein, st, t, tstore, res, rst, hl, hs, hev, _, hrd, herr => by
      rw [removeDead.eq_def] at hrd; simp only [getLive, Prod.mk.injEq] at hrd
      obtain ⟨rfl, rfl, rfl⟩ := hrd
      have hst : st.store = tstore := (liveStoreRelNil _ _).mp hs
      subst hst
      have hcal := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2
      rw [hcal] at hev
      rw [wordRvBudget_call_eq, wordRvBudget_call_eq]
      cases hga : WordSemStateFiniteExact.getVars args st with
      | none => rw [hga] at hev; simp at hev; exact absurd hev.1.symm herr
      | some xs =>
        rw [hga] at hev
        have hga' : WordSemStateFiniteExact.getVars args { st with locals := t, store := st.store } = some xs :=
          strongLocalsRelIGetVars' args _ st t xs
            ⟨fun x hx => (sptDomain_numsetIns _ _ _).mpr (Or.inr hx), hl, hga⟩
        rw [hga']; simp only at hev ⊢
        by_cases hbad : wordSemBadDestArgs dest args = true
        · simp [hbad]
        simp only [hbad, Bool.false_eq_true, ↓reduceIte] at hev ⊢
        cases hfc : wordSemFindCode dest (wordSemAddRetLoc (none : Option (List Nat × WordLangCutsetsHOL × WordLangProgHOL (BitVec width) × Nat × Nat)) xs) st.code st.stackSize with
        | none => rfl
        | some triple =>
          rcases triple with ⟨args1, prog, ss⟩
          cases h <;> rfl
  | .call (some (v, cutsets, retHandler, l1, l2)) dest args h, live, nlive, lt, prog', livein, nlivein,
      st, t, tstore, res, rst, hl, hs, hev, hflat, hrd, herr => by
      rw [removeDead.eq_def] at hrd; simp only [Prod.mk.injEq] at hrd
      obtain ⟨hp', rfl, rfl⟩ := hrd; subst hp'
      have hst : st.store = tstore := (liveStoreRelNil _ _).mp hs
      subst hst
      have hcal := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2
      rw [hcal] at hev
      rw [wordRvBudget_call_eq, wordRvBudget_call_eq]
      cases hga : WordSemStateFiniteExact.getVars args st with
      | none => rw [hga] at hev; simp at hev; exact absurd hev.1.symm herr
      | some xs =>
        rw [hga] at hev
        have hga' : WordSemStateFiniteExact.getVars args { st with locals := t, store := st.store } = some xs :=
          strongLocalsRelIGetVars' args _ st t xs
            ⟨fun x hx => by
              simp only [sptDomain]
              rw [sptLookup_sptUnion]
              cases sptLookup x (sptUnion cutsets.1 cutsets.2) with
              | some _ => simp
              | none => exact (sptDomain_numsetIns _ _ _).mpr (Or.inr hx), hl, hga⟩
        rw [hga']; simp only at hev ⊢
        by_cases hbad : wordSemBadDestArgs dest args = true
        · simp [hbad]
        simp only [hbad, Bool.false_eq_true, ↓reduceIte, wordSemAddRetLoc] at hev ⊢
        cases hfc : wordSemFindCode dest (.loc l1 l2 :: xs) st.code st.stackSize with
        | none => rfl
        | some triple =>
          rw [hfc] at hev; rcases triple with ⟨args1, prog, ss⟩; simp only at hev ⊢
          by_cases hdom : sptDomainEmpty cutsets.1 ∨ ¬ v.Nodup
          · simp [hdom]
          simp only [hdom, ↓reduceIte] at hev ⊢
          cases hce : wordSemCutEnvs cutsets st.locals with
          | none => rw [hce] at hev; simp at hev; exact absurd hev.1.symm herr
          | some envs =>
            rw [hce] at hev
            have hce' : wordSemCutEnvs cutsets t = some envs :=
              strongLocalsRelICutEnvs cutsets st t envs
                ⟨strongLocalsRelSubset id _ _ st.locals t ⟨fun x hx => by
                  simp only [sptDomain, sptLookup_sptUnion]
                  rcases hx with h1 | h2
                  · cases hu : sptLookup x cutsets.1 with
                    | none => simp [sptDomain, hu] at h1
                    | some _ => simp
                  · cases hu : sptLookup x cutsets.1 with
                    | some _ => simp
                    | none =>
                      cases hu2 : sptLookup x cutsets.2 with
                      | none => simp [sptDomain, hu2] at h2
                      | some _ => simp, hl⟩, hce⟩
            rw [hce']; simp only at hev ⊢
            by_cases hz : st.clock = 0
            · simp [hz]
            simp only [hz, ↓reduceIte] at hev ⊢
            cases h with
            | none =>
              have hflatR : flatExpConventions retHandler = true := by
                simp [flatExpConventions] at hflat; exact hflat
              have hp' : callEnv args1 ss (pushEnv envs none (decClock { st with locals := t, store := st.store })) =
                  callEnv args1 ss (pushEnv envs none (decClock st)) := rfl
              rw [hp']
              rcases hcv : evaluate prog (callEnv args1 ss (pushEnv envs none (decClock st))) with ⟨rp, s2⟩
              rw [hcv] at hev
              rcases rp with _ | val
              · rfl
              · cases val with
                | result x ys =>
                  simp only at hev ⊢
                  by_cases hx : x ≠ .loc l1 l2 ∨ ys.length ≠ v.length
                  · simp [hx]
                  simp only [hx, ↓reduceIte] at hev ⊢
                  cases hpop : popEnv s2 with
                  | none => rfl
                  | some st1 =>
                    rw [hpop] at hev; simp only at hev ⊢
                    by_cases hdu : sptDomainEqUnion st1.locals envs.1 envs.2
                    · simp only [hdu, ↓reduceIte] at hev ⊢
                      rcases hrR : removeDead retHandler live nlive lt with ⟨r', lr, nr⟩
                      have hbudR := wordRvBudget_removeDead retHandler live nlive lt r' lr nr
                        (setVars v ys st1) (setVars v ys st1).locals (setVars v ys st1).store res rst
                        (strongLocalsRelIdRefl _ _) (liveStoreRelRefl _ _) hev hflatR hrR herr
                      dsimp only; rw [hbudR]
                    · simp [hdu]
                | _ => rfl
            | some hdp =>
              cases hdp with | mk hn hdp1 => cases hdp1 with | mk hp hdp2 => cases hdp2 with | mk hl1 hl2 =>
              have hflatR : flatExpConventions retHandler = true := by
                simp [flatExpConventions] at hflat; exact hflat.1
              have hflatH : flatExpConventions hp = true := by
                simp [flatExpConventions] at hflat; exact hflat.2
              have hp' : callEnv args1 ss (pushEnv envs (some (hn, (removeDead hp live nlive lt).1, hl1, hl2))
                  (decClock { st with locals := t, store := st.store })) =
                  callEnv args1 ss (pushEnv envs (some (hn, hp, hl1, hl2)) (decClock st)) := rfl
              rw [hp']
              rcases hcv : evaluate prog (callEnv args1 ss (pushEnv envs (some (hn, hp, hl1, hl2)) (decClock st))) with ⟨rp, s2⟩
              rw [hcv] at hev
              rcases rp with _ | val
              · rfl
              · cases val with
                | result x ys =>
                  simp only at hev ⊢
                  by_cases hx : x ≠ .loc l1 l2 ∨ ys.length ≠ v.length
                  · simp [hx]
                  simp only [hx, ↓reduceIte] at hev ⊢
                  cases hpop : popEnv s2 with
                  | none => rfl
                  | some st1 =>
                    rw [hpop] at hev; simp only at hev ⊢
                    by_cases hdu : sptDomainEqUnion st1.locals envs.1 envs.2
                    · simp only [hdu, ↓reduceIte] at hev ⊢
                      rcases hrR : removeDead retHandler live nlive lt with ⟨r', lr, nr⟩
                      have hbudR := wordRvBudget_removeDead retHandler live nlive lt r' lr nr
                        (setVars v ys st1) (setVars v ys st1).locals (setVars v ys st1).store res rst
                        (strongLocalsRelIdRefl _ _) (liveStoreRelRefl _ _) hev hflatR hrR herr
                      dsimp only; rw [hbudR]
                    · simp [hdu]
                | exception x y =>
                  simp only at hev ⊢
                  by_cases hx : x ≠ .loc hl1 hl2
                  · simp [hx]
                  simp only [hx, ↓reduceIte] at hev ⊢
                  by_cases hdu : sptDomainEqUnion s2.locals envs.1 envs.2
                  · simp only [hdu, ↓reduceIte] at hev ⊢
                    rcases hrH : removeDead hp live nlive lt with ⟨h', lh, nh⟩
                    have hbudH := wordRvBudget_removeDead hp live nlive lt h' lh nh
                      (setVar hn y s2) (setVar hn y s2).locals (setVar hn y s2).store res rst
                      (strongLocalsRelIdRefl _ _) (liveStoreRelRefl _ _) hev hflatH hrH herr
                    dsimp only; rw [hbudH]
                  · simp [hdu]
                | _ => rfl
  | .loop names body exitNames, live, nlive, lt, prog', livein, nlivein, st, t, tstore, res, rst, hl, hs, hev, hflat, hrd, herr => by
      rw [removeDead.eq_def] at hrd; simp only [Prod.mk.injEq] at hrd
      obtain ⟨hp', rfl, rfl⟩ := hrd; subst hp'
      have hst : st.store = tstore := (liveStoreRelNil _ _).mp hs
      simp only [flatExpConventions] at hflat
      exact wordRvBudget_removeDead_loop Sc Sl Sr names exitNames body
        (removeDead body names [] ((names, exitNames) :: lt)).1 lt hflat rfl
        (fun st' rst' t' ts' r' lin nlin h' hl' hs' he' hr' =>
          wordRvBudget_removeDead body names [] ((names, exitNames) :: lt) _ lin nlin
            st' t' ts' r' rst' hl' hs' he' hflat h' hr')
        st rst t tstore res hl hst hev herr
termination_by prog _ _ _ _ _ _ _ _ _ _ _ => sizeOf prog
decreasing_by
  all_goals simp_wf
  all_goals (try subst_vars)
  all_goals (try simp only [Option.some.sizeOf_spec, Prod.mk.sizeOf_spec])
  all_goals omega

theorem wordRvBudget_removeDeadProg (prog : WordLangProgHOL (BitVec width))
    (st rst : WordSemStateFiniteExact width C F) (res : Option (WordSemResult width))
    (hflat : flatExpConventions prog = true) (hev : evaluate prog st = (res, rst))
    (herr : res ≠ some .error) :
    wordRvBudget Sc Sl Sr (removeDeadProg prog) st = wordRvBudget Sc Sl Sr prog st := by
  unfold removeDeadProg
  rcases hrd : removeDead prog .ln [] [] with ⟨prog', livein, nlivein⟩
  exact wordRvBudget_removeDead Sc Sl Sr prog .ln [] [] prog' livein nlivein st st.locals st.store
    res rst (strongLocalsRelIdRefl _ _) (liveStoreRelRefl _ _) hev hflat hrd herr

end RemoveDeadBudget

end InitECandidate.Solver.RvBound
