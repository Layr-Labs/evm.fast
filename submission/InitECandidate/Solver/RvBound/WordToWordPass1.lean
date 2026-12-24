import InitECandidate.Solver.RvBound.WordBudgetProps
import Flapjack.Compiler.Backend.WordSimp.Proofs.CompileExp
import Flapjack.Compiler.Backend.WordInst.Proofs.InstSelect
import Flapjack.Compiler.Backend.WordInst.Proofs.ThreeToTwo

/-!
# `wordRvBudget` preservation for `word_simp`, `inst_select`, and `three_to_two_reg`

Proves exact `wordRvBudget` preservation across:
* `WordSimp.compileExp` (`seqAssoc`, `constFp`, `simpDuplicateIf`, `pushOutIf`);
* `WordInst.instSelect`;
* `WordInst.threeToTwoRegProg`.
-/

set_option autoImplicit false

namespace InitECandidate.Solver.RvBound

open Flapjack Flapjack.WordSemStateFiniteExact Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Backend
open Flapjack.Compiler.Backend.WordInst
open Flapjack.Compiler.Backend.WordSimp (constFpLoop constFp simpDuplicateIf
  pushOutIfAux pushOutIf tryIfHoist1 tryIfHoist2 isGcConst allNames deleteAll getVarImmCs
  dropConsts gcFunConstOk)

section Helpers
variable {width : Nat} [NeZero width] {C F : Type}
variable (Sc Sl Sr : Nat)

theorem wordRvBudget_smartSeq (p1 p2 : WordLangProgHOL (BitVec width))
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (WordSimp.smartSeqHOL p1 p2) s = wordRvBudget Sc Sl Sr (.seq p1 p2) s := by
  cases p1 <;> simp [WordSimp.smartSeqHOL, wordRvBudget_seq_skip_left]

theorem wordRvBudget_dropConsts (cs : Spt (BitVec width)) (args : List Nat)
    (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (WordSimp.dropConsts cs args) s = 0 := by
  induction args with
  | nil => simp [WordSimp.dropConsts]
  | cons n ns ih =>
    simp only [WordSimp.dropConsts]
    cases sptLookup n cs with
    | none => exact ih
    | some w =>
      rw [wordRvBudget_smartSeq, wordRvBudget_seq_eq, ih]
      cases evaluate (WordSimp.dropConsts cs ns) s with
      | mk r _ => cases r <;> simp

/-- Helper: if `evaluate p1 s = evaluate p2 s` for all `s` (under `P`), and `wordRvBudget p1 = wordRvBudget p2`,
then `.call` / `.loop` / `.seq` / `.ite` preserve equality. -/
theorem wordRvBudget_loop_congr {names exitNames : WordLangNumSetHOL}
    {b1 b2 : WordLangProgHOL (BitVec width)} {P : WordSemStateFiniteExact width C F → Prop}
    (hP_cut : ∀ s s', P s → cutState (names, .ln) s = some s' → P s')
    (hP_ev : ∀ s r s', P s → evaluate b1 s = (r, s') → P s')
    (hP_dec : ∀ s, P s → P (decClock s))
    (hEv : ∀ s, P s → evaluate b2 s = evaluate b1 s)
    (hBud : ∀ s, P s → wordRvBudget Sc Sl Sr b2 s = wordRvBudget Sc Sl Sr b1 s) :
    ∀ s, P s →
      wordRvBudget Sc Sl Sr (.loop names b2 exitNames) s =
        wordRvBudget Sc Sl Sr (.loop names b1 exitNames) s := by
  intro s hPs
  induction hcl : (s.termdep, s.clock) using
      (Prod.lex Nat.lt_wfRel Nat.lt_wfRel).wf.induction generalizing s with
  | _ mm ih =>
  subst hcl
  rw [wordRvBudget, wordRvBudget]
  cases hcs : cutState (names, .ln) s with
  | none => rfl
  | some s0 =>
    simp only [fix_clock_evaluate]
    have hPs0 := hP_cut s s0 hPs hcs
    have ⟨hclk0, htd0⟩ := cutState_clock_termdep (names, .ln) s s0 hcs
    rw [hEv s0 hPs0, hBud s0 hPs0]
    rcases he1 : evaluate b1 s0 with ⟨r1, s1⟩
    by_cases hcont : wordSemContLoop r1 = true
    · simp only [hcont, ↓reduceIte]
      by_cases hz : s1.clock = 0
      · simp [hz]
      · simp only [hz, ↓reduceDIte, wordSemSTOP]
        have hclk1 := evaluate_clock b1 s0 r1 s1 he1
        have hPs1 := hP_dec s1 (hP_ev s0 r1 s1 hPs0 he1)
        have hlt : Prod.Lex (· < ·) (· < ·) ((decClock s1).termdep, (decClock s1).clock)
            (s.termdep, s.clock) := by
          rw [show (decClock s1).termdep = s.termdep by simp [decClock]; omega]
          exact Prod.Lex.right _ (by simp [decClock]; omega)
        rw [ih _ hlt (decClock s1) hPs1 rfl]
    · simp [hcont]

end Helpers

/-! ## 1. `WordSimp` (`seqAssoc`, `constFp`, `simpDuplicateIf`, `pushOutIf`, `compileExp`) -/

section WordSimpBudget
variable {width : Nat} [NeZero width] {C F : Type}
variable (Sc Sl Sr : Nat)

theorem wordRvBudget_seqAssoc :
    ∀ (p2 p1 : WordLangProgHOL (BitVec width)) (s : WordSemStateFiniteExact width C F),
      wordRvBudget Sc Sl Sr (WordSimp.seqAssoc p1 p2) s = wordRvBudget Sc Sl Sr (.seq p1 p2) s
  | .skip, p1, s => by simp [WordSimp.seqAssoc, wordRvBudget_seq_skip_right]
  | .seq q1 q2, p1, s => by
      simp only [WordSimp.seqAssoc]
      rw [wordRvBudget_seqAssoc q2 (WordSimp.seqAssoc p1 q1) s, wordRvBudget_seq_eq,
        evaluate_Seq_assoc_lemma p1 q1 s, wordRvBudget_seqAssoc q1 p1 s, ← wordRvBudget_seq_eq,
        wordRvBudget_seq_assoc]
  | .ite cmp r ri q1 q2, p1, s => by
      simp only [WordSimp.seqAssoc]
      rw [wordRvBudget_smartSeq, wordRvBudget_seq_eq, wordRvBudget_seq_eq]
      rcases evaluate p1 s with ⟨r1, s1⟩
      cases r1 with
      | some _ => rfl
      | none =>
        simp only; congr 1
        rw [wordRvBudget_ite_eq, wordRvBudget_ite_eq]
        cases getVar r s1 <;> cases getVarImm ri s1 <;> try rfl
        simp only
        rename_i x y
        cases wordSemWordCmp cmp x y with
        | none => rfl
        | some b =>
          cases b
          · rw [wordRvBudget_seqAssoc q2 .skip s1, wordRvBudget_seq_skip_left]
          · rw [wordRvBudget_seqAssoc q1 .skip s1, wordRvBudget_seq_skip_left]
  | .mustTerminate q, p1, s => by
      simp only [WordSimp.seqAssoc]
      rw [wordRvBudget_smartSeq, wordRvBudget_seq_eq, wordRvBudget_seq_eq]
      rcases evaluate p1 s with ⟨r1, s1⟩
      cases r1 with
      | some _ => rfl
      | none =>
        simp only; congr 1
        rw [wordRvBudget, wordRvBudget]
        split
        · rfl
        · rw [wordRvBudget_seqAssoc q .skip _, wordRvBudget_seq_skip_left]
  | .call ret dest args handler, p1, s => by
      rw [WordSimp.seqAssoc.eq_def]
      simp only
      rw [wordRvBudget_smartSeq, wordRvBudget_seq_eq, wordRvBudget_seq_eq]
      rcases evaluate p1 s with ⟨r1, s1⟩
      cases r1 with
      | some _ => rfl
      | none =>
        simp only; congr 1
        rw [wordRvBudget_call_eq, wordRvBudget_call_eq]
        cases getVars args s1 with
        | none => rfl
        | some xs =>
          simp only
          by_cases hbad : wordSemBadDestArgs dest args = true
          · simp [hbad]
          simp only [hbad, Bool.false_eq_true, ↓reduceIte]
          rcases ret with _ | ⟨n, names, rh, l1, l2⟩
          · cases wordSemFindCode dest (wordSemAddRetLoc (none : Option (List Nat × WordLangCutsetsHOL × WordLangProgHOL (BitVec width) × Nat × Nat)) xs) s1.code s1.stackSize with
            | none => rfl
            | some triple =>
              rcases triple with ⟨args1, prog, ss⟩
              rcases handler with _ | ⟨_, _, _, _⟩ <;> rfl
          · simp only [wordSemAddRetLoc]
            cases wordSemFindCode dest (.loc l1 l2 :: xs) s1.code s1.stackSize with
            | none => rfl
            | some triple =>
              rcases triple with ⟨args1, prog, ss⟩
              simp only
              by_cases hdom : sptDomainEmpty names.1 ∨ ¬ n.Nodup
              · simp [hdom]
              simp only [hdom, ↓reduceIte]
              cases wordSemCutEnvs names s1.locals with
              | none => rfl
              | some envs =>
                simp only
                by_cases hz : s1.clock = 0
                · simp [hz]
                simp only [hz, ↓reduceDIte, fix_clock_evaluate]
                have hpush : ∀ h', (match h' with
                    | none => pushEnv envs none (decClock s1)
                    | some (y1, q2, y2, y3) => pushEnv envs (some (y1, WordSimp.seqAssoc .skip q2, y2, y3)) (decClock s1)) =
                    pushEnv envs h' (decClock s1) := by
                  intro h'; rcases h' with _ | ⟨_, _, _, _⟩ <;> rfl
                rcases handler with _ | ⟨hn, hp, hl1, hl2⟩
                · rcases evaluate prog (callEnv args1 ss (pushEnv envs none (decClock s1))) with ⟨rp, s2⟩
                  rcases rp with _ | v
                  · rfl
                  · cases v with
                    | result x ys =>
                      simp only
                      split
                      · rfl
                      · cases popEnv s2 with
                        | none => rfl
                        | some s1' =>
                          simp only
                          by_cases hdu : sptDomainEqUnion s1'.locals envs.1 envs.2
                          · simp only [hdu, ↓reduceIte]
                            rw [wordRvBudget_seqAssoc rh .skip _, wordRvBudget_seq_skip_left]
                          · simp [hdu]
                    | _ => rfl
                · have hp' : pushEnv envs (some (hn, WordSimp.seqAssoc .skip hp, hl1, hl2)) (decClock s1) =
                      pushEnv envs (some (hn, hp, hl1, hl2)) (decClock s1) := rfl
                  rw [hp']
                  rcases evaluate prog (callEnv args1 ss (pushEnv envs (some (hn, hp, hl1, hl2)) (decClock s1))) with ⟨rp, s2⟩
                  rcases rp with _ | v
                  · rfl
                  · cases v with
                    | result x ys =>
                      simp only
                      split
                      · rfl
                      · cases popEnv s2 with
                        | none => rfl
                        | some s1' =>
                          simp only
                          by_cases hdu : sptDomainEqUnion s1'.locals envs.1 envs.2
                          · simp only [hdu, ↓reduceIte]
                            rw [wordRvBudget_seqAssoc rh .skip _, wordRvBudget_seq_skip_left]
                          · simp [hdu]
                    | exception x y =>
                      simp only
                      split
                      · rfl
                      · by_cases hdu : sptDomainEqUnion s2.locals envs.1 envs.2
                        · simp only [hdu, ↓reduceIte]
                          rw [wordRvBudget_seqAssoc hp .skip _, wordRvBudget_seq_skip_left]
                        · simp [hdu]
                    | _ => rfl
  | .loop names body exitNames, p1, s => by
      simp only [WordSimp.seqAssoc]
      rw [wordRvBudget_smartSeq, wordRvBudget_seq_eq, wordRvBudget_seq_eq]
      rcases evaluate p1 s with ⟨r1, s1⟩
      cases r1 with
      | some _ => rfl
      | none =>
        simp only; congr 1
        refine wordRvBudget_loop_congr Sc Sl Sr (P := fun _ => True)
          (fun _ _ _ _ => trivial) (fun _ _ _ _ _ => trivial) (fun _ _ => trivial)
          (fun u _ => by rw [evaluate_Seq_assoc body u])
          (fun u _ => by rw [wordRvBudget_seqAssoc body .skip u, wordRvBudget_seq_skip_left]) s1 trivial
  | .move _ _, p1, s | .inst _, p1, s | .assign _ _, p1, s | .get _ _, p1, s | .set _ _, p1, s
  | .store _ _, p1, s | .alloc _ _, p1, s | .storeConsts _ _ _ _ _, p1, s | .raise _, p1, s
  | .return _ _, p1, s | .break _, p1, s | .continue _, p1, s | .tick, p1, s
  | .opCurrHeap _ _ _, p1, s | .locValue _ _, p1, s | .install _ _ _ _ _, p1, s
  | .codeBufferWrite _ _, p1, s | .dataBufferWrite _ _, p1, s | .ffi _ _ _ _ _ _, p1, s
  | .shareInst _ _ _, p1, s => by
      simp [WordSimp.seqAssoc, wordRvBudget_smartSeq]

/-- `constFpLoop` preserves `wordRvBudget` under `gcFunConstOk` and `CsOk`. -/
theorem wordRvBudget_constFpLoop :
    ∀ (p : WordLangProgHOL (BitVec width)) (cs : Spt (BitVec width))
      (s : WordSemStateFiniteExact width C F),
      gcFunConstOk s.gcFun →
      (∀ v w, sptLookup v cs = some w → getVar v s = some (.word w)) →
      wordRvBudget Sc Sl Sr (constFpLoop p cs).1 s = wordRvBudget Sc Sl Sr p s
  | .move _ _, _, _, _, _ | .inst _, _, _, _, _ | .get _ _, _, _, _, _
  | .opCurrHeap _ _ _, _, _, _, _ | .locValue _ _, _, _, _, _ | .storeConsts _ _ _ _ _, _, _, _, _
  | .store _ _, _, _, _, _ | .skip, _, _, _, _ | .set _ _, _, _, _, _ | .tick, _, _, _, _
  | .raise _, _, _, _, _ | .return _ _, _, _, _, _ | .break _, _, _, _, _ | .continue _, _, _, _, _
  | .codeBufferWrite _ _, _, _, _, _ | .dataBufferWrite _ _, _, _, _, _ => by
      simp [constFpLoop, wordRvBudget]
  | .assign v e, cs, s, _, _ => by
      simp only [constFpLoop]; split <;> simp
  | .shareInst op v e, cs, s, _, _ => by
      cases op <;> simp [constFpLoop]
  | .ffi x0 x1 x2 x3 x4 names, cs, s, _, _ => by
      simp only [constFpLoop]
      rw [wordRvBudget_smartSeq, wordRvBudget_seq_eq, wordRvBudget_dropConsts]
      cases evaluate (dropConsts cs [x1, x2, x3, x4]) s with | mk r _ => cases r <;> simp
  | .alloc n names, cs, s, _, _ => by
      simp only [constFpLoop]
      rw [wordRvBudget_smartSeq, wordRvBudget_seq_eq, wordRvBudget_dropConsts]
      cases evaluate (dropConsts cs [n]) s with | mk r _ => cases r <;> simp
  | .install r1 r2 r3 r4 names, cs, s, _, _ => by
      simp only [constFpLoop]
      rw [wordRvBudget_smartSeq, wordRvBudget_seq_eq, wordRvBudget_dropConsts]
      cases evaluate (dropConsts cs [r1, r2, r3, r4]) s with | mk r _ => cases r <;> simp
  | .mustTerminate q, cs, s, hok, hcs => by
      simp only [constFpLoop]
      rw [wordRvBudget, wordRvBudget]
      split
      · rfl
      · exact wordRvBudget_constFpLoop q cs _ hok hcs
  | .seq p1 p2, cs, s, hok, hcs => by
      simp only [constFpLoop]
      rcases hc1 : constFpLoop p1 cs with ⟨p1', cs1⟩
      rcases hc2 : constFpLoop p2 cs1 with ⟨p2', cs2⟩
      simp only [wordRvBudget_seq_eq]
      rcases he1 : evaluate p1 s with ⟨r1, s1⟩
      obtain ⟨he1', hcs1⟩ := evaluate_const_fp_loop p1 cs p1' cs1 s r1 s1 ⟨he1, hc1, hok, hcs⟩
      rw [he1']
      have hb1 := wordRvBudget_constFpLoop p1 cs s hok hcs
      rw [hc1] at hb1
      cases r1 with
      | some _ => exact hb1
      | none =>
        simp only
        have hok1 := evaluate_gc_fun_const_ok p1 s none s1 ⟨he1, hok⟩
        have hb2 := wordRvBudget_constFpLoop p2 cs1 s1 hok1 (hcs1 rfl)
        rw [hc2] at hb2
        rw [hb1, hb2]
  | .ite cmp lhs rhs p1 p2, cs, s, hok, hcs => by
      simp only [constFpLoop]
      cases hl : sptLookup lhs cs with
      | none =>
        rcases h1 : constFpLoop p1 cs with ⟨p1', _⟩
        rcases h2 : constFpLoop p2 cs with ⟨p2', _⟩
        simp only [wordRvBudget_ite_eq]
        cases getVar lhs s <;> cases getVarImm rhs s <;> try rfl
        simp only
        rename_i x y
        cases wordSemWordCmp cmp x y with
        | none => rfl
        | some b =>
          have ih1 := wordRvBudget_constFpLoop p1 cs s hok hcs; rw [h1] at ih1
          have ih2 := wordRvBudget_constFpLoop p2 cs s hok hcs; rw [h2] at ih2
          cases b <;> [exact ih2; exact ih1]
      | some clhs =>
        cases hr : getVarImmCs rhs cs with
        | none =>
          rcases h1 : constFpLoop p1 cs with ⟨p1', _⟩
          rcases h2 : constFpLoop p2 cs with ⟨p2', _⟩
          simp only [wordRvBudget_ite_eq]
          cases getVar lhs s <;> cases getVarImm rhs s <;> try rfl
          simp only
          rename_i x y
          cases wordSemWordCmp cmp x y with
          | none => rfl
          | some b =>
            have ih1 := wordRvBudget_constFpLoop p1 cs s hok hcs; rw [h1] at ih1
            have ih2 := wordRvBudget_constFpLoop p2 cs s hok hcs; rw [h2] at ih2
            cases b <;> [exact ih2; exact ih1]
        | some crhs =>
          have hgl : getVar lhs s = some (.word clhs) := hcs lhs clhs hl
          have hgr : getVarImm rhs s = some (.word crhs) := by
            cases rhs with
            | imm w => simp [getVarImmCs] at hr; subst hr; rfl
            | reg r => exact hcs r crhs hr
          rw [wordRvBudget_ite_eq, hgl, hgr]
          simp only [wordSemWordCmp]
          by_cases hc : wordCmpHOL cmp clhs crhs = true
          · simp only [hc, ↓reduceIte]; exact wordRvBudget_constFpLoop p1 cs s hok hcs
          · simp only [hc, Bool.false_eq_true, ↓reduceIte]; exact wordRvBudget_constFpLoop p2 cs s hok hcs
  | .loop names body exitNames, cs, s, hok, _ => by
      simp only [constFpLoop]
      refine wordRvBudget_loop_congr Sc Sl Sr (P := fun u => gcFunConstOk u.gcFun)
        (fun u u' hu hcs => by unfold cutState at hcs; split at hcs; · cases hcs
                               · cases hcs; exact hu)
        (fun u r u' hu he => evaluate_gc_fun_const_ok body u r u' ⟨he, hu⟩)
        (fun u hu => hu)
        (fun u hu => evaluate_const_fp body u hu)
        (fun u hu => wordRvBudget_constFpLoop body .ln u hu (fun _ _ h => by simp [sptLookup] at h)) s hok
  | .call ret dest args handler, cs, s, hok, hcs => by
      have hdrop : evaluate (dropConsts cs args) s = (none, s) := evaluate_drop_consts_1 cs args 0 s hcs
      rcases ret with _ | ⟨n, names, rh, l1, l2⟩
      · simp only [constFpLoop]
        rw [wordRvBudget_smartSeq, wordRvBudget_seq_eq, hdrop]
        simp only [wordRvBudget_dropConsts, Nat.zero_add]
      · rcases handler with _ | ⟨hn, hp, hl1, hl2⟩
        · simp only [constFpLoop]
          rcases hcr : constFpLoop rh (deleteAll n (sptFilterV isGcConst (sptInter cs (allNames names)))) with ⟨rh', cs''⟩
          rw [wordRvBudget_smartSeq, wordRvBudget_seq_eq, hdrop]
          simp only [wordRvBudget_dropConsts, Nat.zero_add]
          rw [wordRvBudget_call_eq, wordRvBudget_call_eq]
          cases getVars args s with
          | none => rfl
          | some xs =>
            simp only
            by_cases hbad : wordSemBadDestArgs dest args = true
            · simp [hbad]
            simp only [hbad, Bool.false_eq_true, ↓reduceIte, wordSemAddRetLoc]
            cases wordSemFindCode dest (.loc l1 l2 :: xs) s.code s.stackSize with
            | none => rfl
            | some triple =>
              rcases triple with ⟨args1, prog, ss⟩
              simp only
              by_cases hdom : sptDomainEmpty names.1 ∨ ¬ n.Nodup
              · simp [hdom]
              simp only [hdom, ↓reduceIte]
              cases hcut : wordSemCutEnvs names s.locals with
              | none => rfl
              | some envs =>
                simp only
                by_cases hz : s.clock = 0
                · simp [hz]
                simp only [hz, ↓reduceDIte, fix_clock_evaluate]
                rcases heP : evaluate prog (callEnv args1 ss (pushEnv envs none (decClock s))) with ⟨rp, s2⟩
                rcases rp with _ | v
                · rfl
                · cases v with
                  | result x ys =>
                    simp only
                    split
                    · rfl
                    · cases hpop : popEnv s2 with
                      | none => rfl
                      | some s1 =>
                        simp only
                        by_cases hdu : sptDomainEqUnion s1.locals envs.1 envs.2
                        · simp only [hdu, ↓reduceIte]
                          have hgf : (callEnv args1 ss (pushEnv envs none (decClock s))).gcFun = s.gcFun := rfl
                          have hok2 : gcFunConstOk s2.gcFun := by
                            rw [← (evaluate_consts prog _ _ s2 heP).1, hgf]; exact hok
                          have hok1 : gcFunConstOk (setVars n ys s1).gcFun :=
                            pop_env_gc_fun_const_ok s2 s1 ⟨hpop, hok2⟩
                          have hsf := evaluate_sf_gc_consts prog _ s2 _ ⟨heP, by rw [hgf]; exact hok⟩
                          have hcs1 : ∀ v w, sptLookup v (deleteAll n (sptFilterV isGcConst (sptInter cs (allNames names)))) = some w →
                              getVar v (setVars n ys s1) = some (.word w) := by
                            intro v w hv
                            obtain ⟨hv1, hvn⟩ := lookup_FOLDR_delete n _ v w hv
                            have hgc := lookup_filter_v_SOME _ v w _ hv1
                            have hv2 := lookup_filter_v_SOME_imp _ v w _ hv1
                            rw [sptLookup_sptInterCases] at hv2
                            rcases h1 : sptLookup v cs with _ | c <;>
                              rcases h2 : sptLookup v (allNames names) with _ | u <;>
                              simp only [h1, h2, reduceCtorEq] at hv2
                            simp only [Option.some.injEq] at hv2; subst hv2
                            rw [get_var_set_vars_ignore v n ys s1 hvn]
                            exact push_env_pop_env_locals_thm (decClock s) _ s2 s1 envs names none
                              ⟨hcut, rfl, hsf.1, hpop⟩ v (.word c) ⟨hcs v c h1, hgc, by rw [h2]; simp⟩
                          have hbud := wordRvBudget_constFpLoop rh _ (setVars n ys s1) hok1 hcs1
                          rw [hcr] at hbud; rw [hbud]
                        · simp [hdu]
                  | _ => rfl
        · simp only [constFpLoop]
          rw [wordRvBudget_smartSeq, wordRvBudget_seq_eq, hdrop]
          simp only [wordRvBudget_dropConsts, Nat.zero_add]

theorem wordRvBudget_constFp (p : WordLangProgHOL (BitVec width))
    (s : WordSemStateFiniteExact width C F) (hok : gcFunConstOk s.gcFun) :
    wordRvBudget Sc Sl Sr (constFp p) s = wordRvBudget Sc Sl Sr p s :=
  wordRvBudget_constFpLoop Sc Sl Sr p .ln s hok (fun _ _ h => by simp [sptLookup] at h)

theorem wordRvBudget_hoist_ite (cmp : Cmp) (lhs : Nat) (rhs : WordRegImm (BitVec width))
    (br1 br2 interm p2 : WordLangProgHOL (BitVec width)) (s : WordSemStateFiniteExact width C F) :
    wordRvBudget Sc Sl Sr (.ite cmp lhs rhs (.seq (.seq br1 interm) p2) (.seq (.seq br2 interm) p2)) s =
      wordRvBudget Sc Sl Sr (.seq (.seq (.ite cmp lhs rhs br1 br2) interm) p2) s := by
  rw [wordRvBudget_seq_assoc, wordRvBudget_ite_seq]
  rw [wordRvBudget_ite_eq, wordRvBudget_ite_eq]
  cases getVar lhs s <;> cases getVarImm rhs s <;> try rfl
  simp only
  rename_i x y
  cases wordSemWordCmp cmp x y with
  | none => rfl
  | some b => cases b <;> exact wordRvBudget_seq_assoc Sc Sl Sr _ _ _ s

theorem wordRvBudget_tryIfHoist2 (p3 : WordLangProgHOL (BitVec width)) :
    ∀ (N : Nat) (p1 interm dummy p2 : WordLangProgHOL (BitVec width))
      (s : WordSemStateFiniteExact width C F),
      tryIfHoist2 N p1 interm dummy p2 = some p3 → gcFunConstOk s.gcFun →
      wordRvBudget Sc Sl Sr p3 s = wordRvBudget Sc Sl Sr (.seq (.seq p1 interm) p2) s
  | 0, _, _, _, _, _, h, _ => by simp [tryIfHoist2] at h
  | n + 1, p1, interm, dummy, p2, s, h, hok => by
      simp only [tryIfHoist2] at h
      cases p1 with
      | ite cmp lhs rhs br1 br2 =>
        simp only at h
        split at h; · cases h
        split at h; · cases h
        simp only [Option.some.injEq] at h; subst h
        rw [wordRvBudget_constFp Sc Sl Sr _ s hok, wordRvBudget_hoist_ite]
      | seq f q =>
        simp only at h
        split at h
        · rename_i cmp lhs rhs br1 br2 hd
          have hq : q = .ite cmp lhs rhs br1 br2 := (dest_If_thm q cmp lhs rhs br1 br2).mp hd
          subst hq
          split at h; · cases h
          split at h; · cases h
          simp only [Option.some.injEq] at h; subst h
          rw [wordRvBudget_seq_assoc, wordRvBudget_seq_assoc, wordRvBudget_seq_eq, wordRvBudget_seq_eq]
          rcases hf : evaluate f s with ⟨r1, s1⟩
          cases r1 with
          | some _ => rfl
          | none =>
            simp only
            have hok1 := evaluate_gc_fun_const_ok f s none s1 ⟨hf, hok⟩
            rw [wordRvBudget_constFp Sc Sl Sr _ s1 hok1, wordRvBudget_hoist_ite, wordRvBudget_seq_assoc]
        · split at h
          · rw [wordRvBudget_tryIfHoist2 p3 n f (.seq q interm) dummy p2 s h hok,
              wordRvBudget_seq_assoc Sc Sl Sr (.seq f q) interm p2,
              wordRvBudget_seq_assoc Sc Sl Sr f q (.seq interm p2),
              wordRvBudget_seq_assoc Sc Sl Sr f (.seq q interm) p2]
            rw [wordRvBudget_seq_eq, wordRvBudget_seq_eq]
            rcases evaluate f s with ⟨r1, s1⟩
            cases r1 with
            | some _ => rfl
            | none => simp only; congr 1; exact wordRvBudget_seq_assoc Sc Sl Sr q interm p2 s1
          · cases h
      | _ => simp at h

theorem wordRvBudget_tryIfHoist1 (p1 p2 p3 : WordLangProgHOL (BitVec width))
    (s : WordSemStateFiniteExact width C F) (h : tryIfHoist1 p1 p2 = some p3)
    (hok : gcFunConstOk s.gcFun) :
    wordRvBudget Sc Sl Sr p3 s = wordRvBudget Sc Sl Sr (.seq p1 p2) s := by
  simp only [tryIfHoist1] at h
  split at h; · cases h
  · rw [wordRvBudget_tryIfHoist2 Sc Sl Sr p3 _ p1 .skip _ p2 s h hok,
      wordRvBudget_seq_eq, evaluate_Seq_Skip, wordRvBudget_seq_skip_right, ← wordRvBudget_seq_eq]

theorem wordRvBudget_simpDuplicateIf :
    ∀ (p : WordLangProgHOL (BitVec width)) (s : WordSemStateFiniteExact width C F),
      gcFunConstOk s.gcFun →
      wordRvBudget Sc Sl Sr (simpDuplicateIf p) s = wordRvBudget Sc Sl Sr p s
  | .mustTerminate q, s, hok => by
      simp only [simpDuplicateIf]; rw [wordRvBudget, wordRvBudget]
      split; · rfl
      · exact wordRvBudget_simpDuplicateIf q _ hok
  | .ite cmp lhs rhs br1 br2, s, hok => by
      simp only [simpDuplicateIf]; rw [wordRvBudget_ite_eq, wordRvBudget_ite_eq]
      cases getVar lhs s <;> cases getVarImm rhs s <;> try rfl
      simp only
      rename_i x y
      cases wordSemWordCmp cmp x y with
      | none => rfl
      | some b => cases b <;> [exact wordRvBudget_simpDuplicateIf br2 s hok;
          exact wordRvBudget_simpDuplicateIf br1 s hok]
  | .seq p1 p2, s, hok => by
      simp only [simpDuplicateIf]
      have hsub : wordRvBudget Sc Sl Sr (.seq (simpDuplicateIf p1) (simpDuplicateIf p2)) s =
          wordRvBudget Sc Sl Sr (.seq p1 p2) s := by
        rw [wordRvBudget_seq_eq, wordRvBudget_seq_eq, evaluate_simp_duplicate_if p1 s hok,
          wordRvBudget_simpDuplicateIf p1 s hok]
        rcases he1 : evaluate p1 s with ⟨r1, s1⟩
        cases r1 with
        | some _ => rfl
        | none =>
          simp only
          have hok1 := evaluate_gc_fun_const_ok p1 s none s1 ⟨he1, hok⟩
          rw [wordRvBudget_simpDuplicateIf p2 s1 hok1]
      cases hh : tryIfHoist1 (simpDuplicateIf p1) (simpDuplicateIf p2) with
      | none => exact hsub
      | some p3 =>
        rw [wordRvBudget_seqAssoc, wordRvBudget_seq_skip_left,
          wordRvBudget_tryIfHoist1 Sc Sl Sr _ _ p3 s hh hok, hsub]
  | .loop names body exitNames, s, hok => by
      simp only [simpDuplicateIf]
      refine wordRvBudget_loop_congr Sc Sl Sr (P := fun u => gcFunConstOk u.gcFun)
        (fun u u' hu hcs => by unfold cutState at hcs; split at hcs; · cases hcs
                               · cases hcs; exact hu)
        (fun u r u' hu he => evaluate_gc_fun_const_ok body u r u' ⟨he, hu⟩)
        (fun u hu => hu)
        (fun u hu => evaluate_simp_duplicate_if body u hu)
        (fun u hu => wordRvBudget_simpDuplicateIf body u hu) s hok
  | .call ret dest args handler, s, hok => by
      rw [simpDuplicateIf.eq_def]; simp only; rw [wordRvBudget_call_eq, wordRvBudget_call_eq]
      cases getVars args s with
      | none => rfl
      | some xs =>
        simp only
        by_cases hbad : wordSemBadDestArgs dest args = true
        · simp [hbad]
        simp only [hbad, Bool.false_eq_true, ↓reduceIte]
        rcases ret with _ | ⟨n, names, rh, l1, l2⟩
        · cases wordSemFindCode dest (wordSemAddRetLoc (none : Option (List Nat × WordLangCutsetsHOL × WordLangProgHOL (BitVec width) × Nat × Nat)) xs) s.code s.stackSize with
          | none => rfl
          | some triple =>
            rcases triple with ⟨args1, prog, ss⟩
            rcases handler with _ | ⟨_, _, _, _⟩ <;> rfl
        · simp only [wordSemAddRetLoc]
          cases wordSemFindCode dest (.loc l1 l2 :: xs) s.code s.stackSize with
          | none => rfl
          | some triple =>
            rcases triple with ⟨args1, prog, ss⟩
            simp only
            by_cases hdom : sptDomainEmpty names.1 ∨ ¬ n.Nodup
            · simp [hdom]
            simp only [hdom, ↓reduceIte]
            cases wordSemCutEnvs names s.locals with
            | none => rfl
            | some envs =>
              simp only
              by_cases hz : s.clock = 0
              · simp [hz]
              simp only [hz, ↓reduceDIte, fix_clock_evaluate]
              rcases handler with _ | ⟨hn, hp, hl1, hl2⟩
              · rcases heP : evaluate prog (callEnv args1 ss (pushEnv envs none (decClock s))) with ⟨rp, s2⟩
                have hok2 : gcFunConstOk s2.gcFun :=
                  evaluate_gc_fun_const_ok prog _ rp s2 ⟨heP, by
                    rw [gcFun_callEnv_pushEnv]; exact hok⟩
                rcases rp with _ | v
                · rfl
                · cases v with
                  | result x ys =>
                    simp only
                    split
                    · rfl
                    · cases hpop : popEnv s2 with
                      | none => rfl
                      | some s1 =>
                        simp only
                        by_cases hdu : sptDomainEqUnion s1.locals envs.1 envs.2
                        · simp only [hdu, ↓reduceIte]
                          have hok1 : gcFunConstOk (setVars n ys s1).gcFun :=
                            pop_env_gc_fun_const_ok s2 s1 ⟨hpop, hok2⟩
                          rw [wordRvBudget_simpDuplicateIf rh _ hok1]
                        · simp [hdu]
                  | _ => rfl
              · have hp' : pushEnv envs (some (hn, simpDuplicateIf hp, hl1, hl2)) (decClock s) =
                    pushEnv envs (some (hn, hp, hl1, hl2)) (decClock s) := rfl
                rw [hp']
                rcases heP : evaluate prog (callEnv args1 ss (pushEnv envs (some (hn, hp, hl1, hl2)) (decClock s))) with ⟨rp, s2⟩
                have hok2 : gcFunConstOk s2.gcFun :=
                  evaluate_gc_fun_const_ok prog _ rp s2 ⟨heP, by
                    rw [gcFun_callEnv_pushEnv]; exact hok⟩
                rcases rp with _ | v
                · rfl
                · cases v with
                  | result x ys =>
                    simp only
                    split
                    · rfl
                    · cases hpop : popEnv s2 with
                      | none => rfl
                      | some s1 =>
                        simp only
                        by_cases hdu : sptDomainEqUnion s1.locals envs.1 envs.2
                        · simp only [hdu, ↓reduceIte]
                          have hok1 : gcFunConstOk (setVars n ys s1).gcFun :=
                            pop_env_gc_fun_const_ok s2 s1 ⟨hpop, hok2⟩
                          rw [wordRvBudget_simpDuplicateIf rh _ hok1]
                        · simp [hdu]
                  | exception x y =>
                    simp only
                    split
                    · rfl
                    · by_cases hdu : sptDomainEqUnion s2.locals envs.1 envs.2
                      · simp only [hdu, ↓reduceIte]
                        rw [wordRvBudget_simpDuplicateIf hp (setVar hn y s2) hok2]
                      · simp [hdu]
                  | _ => rfl
  | .skip, _, _ | .move _ _, _, _ | .inst _, _, _ | .assign _ _, _, _ | .get _ _, _, _
  | .set _ _, _, _ | .store _ _, _, _ | .alloc _ _, _, _ | .storeConsts _ _ _ _ _, _, _
  | .raise _, _, _ | .return _ _, _, _ | .break _, _, _ | .continue _, _, _ | .tick, _, _
  | .opCurrHeap _ _ _, _, _ | .locValue _ _, _, _ | .install _ _ _ _ _, _, _
  | .codeBufferWrite _ _, _, _ | .dataBufferWrite _ _, _, _ | .ffi _ _ _ _ _ _, _, _
  | .shareInst _ _ _, _, _ => by simp [simpDuplicateIf]

theorem wordRvBudget_pushOutIfAux :
    ∀ (p : WordLangProgHOL (BitVec width)) (s : WordSemStateFiniteExact width C F),
      wordRvBudget Sc Sl Sr (pushOutIfAux p).1 s = wordRvBudget Sc Sl Sr p s
  | .mustTerminate q, s => by
      simp only [pushOutIfAux]; rw [wordRvBudget, wordRvBudget]
      split; · rfl
      · exact wordRvBudget_pushOutIfAux q _
  | .ite cmp r1 ri c1 c2, s => by
      simp only [pushOutIfAux]
      rcases h1 : pushOutIfAux c1 with ⟨c1', b1⟩
      rcases h2 : pushOutIfAux c2 with ⟨c2', b2⟩
      have ih1 := wordRvBudget_pushOutIfAux c1 s; rw [h1] at ih1
      have ih2 := wordRvBudget_pushOutIfAux c2 s; rw [h2] at ih2
      cases b1 <;> cases b2
      · simp only [wordRvBudget_ite_eq]
        cases getVar r1 s <;> cases getVarImm ri s <;> try rfl
        simp only
        rename_i x y; cases wordSemWordCmp cmp x y with
        | none => rfl | some b => cases b <;> [exact ih2; exact ih1]
      · simp only [wordRvBudget_seq_eq, wordRvBudget_ite_eq, evaluate_ite_eq]
        cases getVar r1 s <;> cases getVarImm ri s <;> try simp
        rename_i x y; cases wordSemWordCmp cmp x y with
        | none => simp
        | some b =>
          cases b
          · simp only
            rcases hce : evaluate c2' s with ⟨r2, s2⟩
            have hce' : evaluate c2 s = (r2, s2) := by
              have := evaluate_simp_push_out_if c2 s; rw [pushOutIf, h2] at this; exact this.symm.trans hce
            have hne := push_out_if_aux_T c2 c2' r2 s s2 h2 hce'
            cases r2 with | none => exact absurd rfl hne | some _ => exact ih2
          · rw [(evaluate_def_rebound (width := width) (C := C) (F := F)).1]
            simp only [wordRvBudget_skip, Nat.zero_add]; exact ih1
      · simp only [wordRvBudget_seq_eq, wordRvBudget_ite_eq, evaluate_ite_eq]
        cases getVar r1 s <;> cases getVarImm ri s <;> try simp
        rename_i x y; cases wordSemWordCmp cmp x y with
        | none => simp
        | some b =>
          cases b
          · rw [(evaluate_def_rebound (width := width) (C := C) (F := F)).1]
            simp only [wordRvBudget_skip, Nat.zero_add]; exact ih2
          · simp only
            rcases hce : evaluate c1' s with ⟨r1', s1'⟩
            have hce' : evaluate c1 s = (r1', s1') := by
              have := evaluate_simp_push_out_if c1 s; rw [pushOutIf, h1] at this; exact this.symm.trans hce
            have hne := push_out_if_aux_T c1 c1' r1' s s1' h1 hce'
            cases r1' with | none => exact absurd rfl hne | some _ => exact ih1
      · simp only [wordRvBudget_ite_eq]
        cases getVar r1 s <;> cases getVarImm ri s <;> try rfl
        simp only
        rename_i x y; cases wordSemWordCmp cmp x y with
        | none => rfl | some b => cases b <;> [exact ih2; exact ih1]
  | .seq c1 c2, s => by
      simp only [pushOutIfAux]
      rcases h1 : pushOutIfAux c1 with ⟨c1', b1⟩
      have hev1 : evaluate c1' s = evaluate c1 s := by
        have := evaluate_simp_push_out_if c1 s; rw [pushOutIf, h1] at this; exact this
      have ih1 := wordRvBudget_pushOutIfAux c1 s; rw [h1] at ih1
      cases b1
      · rcases h2 : pushOutIfAux c2 with ⟨c2', b2⟩
        simp only [wordRvBudget_seq_eq, hev1, ih1]
        rcases evaluate c1 s with ⟨r1, s1⟩
        cases r1 with
        | some _ => rfl
        | none => simp only; have ih2 := wordRvBudget_pushOutIfAux c2 s1; rw [h2] at ih2; rw [ih2]
      · simp only [wordRvBudget_seq_eq, hev1, ih1]
  | .loop names body exitNames, s => by
      simp only [pushOutIfAux]
      refine wordRvBudget_loop_congr Sc Sl Sr (P := fun _ => True)
        (fun _ _ _ _ => trivial) (fun _ _ _ _ _ => trivial) (fun _ _ => trivial)
        (fun u _ => evaluate_simp_push_out_if body u)
        (fun u _ => wordRvBudget_pushOutIfAux body u) s trivial
  | .skip, _ | .move _ _, _ | .inst _, _ | .assign _ _, _ | .get _ _, _
  | .set _ _, _ | .store _ _, _ | .alloc _ _, _ | .storeConsts _ _ _ _ _, _
  | .raise _, _ | .return _ _, _ | .break _, _ | .continue _, _ | .tick, _
  | .opCurrHeap _ _ _, _ | .locValue _ _, _ | .install _ _ _ _ _, _
  | .codeBufferWrite _ _, _ | .dataBufferWrite _ _, _ | .ffi _ _ _ _ _ _, _
  | .shareInst _ _ _, _ | .call none _ _ _, _ | .call (some _) _ _ _, _ => by
      simp [pushOutIfAux]

/-- `WordSimp.compileExp` preserves `wordRvBudget`. -/
theorem wordRvBudget_compileExp (p : WordLangProgHOL (BitVec width))
    (s : WordSemStateFiniteExact width C F) (hok : gcFunConstOk s.gcFun) :
    wordRvBudget Sc Sl Sr (WordSimp.compileExp p) s = wordRvBudget Sc Sl Sr p s := by
  unfold WordSimp.compileExp pushOutIf
  rw [wordRvBudget_pushOutIfAux, wordRvBudget_simpDuplicateIf Sc Sl Sr _ s hok,
    wordRvBudget_constFp Sc Sl Sr _ s hok, wordRvBudget_seqAssoc, wordRvBudget_seq_skip_left]

end WordSimpBudget

/-! ## 2. `WordInst.instSelect` -/

section InstSelectBudget
variable {width : Nat} [NeZero width] {C F : Type}
variable (Sc Sl Sr : Nat)

private def isPureStraight : WordLangProgHOL (BitVec width) → Prop
  | .skip | .assign _ _ | .inst _ | .move _ _ | .get _ _ | .set _ _
  | .store _ _ | .opCurrHeap _ _ _ => True
  | .seq p1 p2 => isPureStraight p1 ∧ isPureStraight p2
  | _ => False

private theorem isPureStraight_budget_zero :
    ∀ {p : WordLangProgHOL (BitVec width)},
      isPureStraight p → ∀ (s : WordSemStateFiniteExact width C F),
        wordRvBudget Sc Sl Sr p s = 0
  | .skip, _, _ | .assign _ _, _, _ | .inst _, _, _ | .move _ _, _, _
  | .get _ _, _, _ | .set _ _, _, _ | .store _ _, _, _ | .opCurrHeap _ _ _, _, _ => by
      simp [wordRvBudget]
  | .seq p1 p2, hp, s => by
      rw [wordRvBudget_seq_eq, isPureStraight_budget_zero hp.1]
      rcases evaluate p1 s with ⟨r1, s1⟩
      cases r1 with | some _ => rfl | none => simp [isPureStraight_budget_zero hp.2]
  | .alloc _ _, hp, _ | .storeConsts _ _ _ _ _, hp, _ | .mustTerminate _, hp, _
  | .call _ _ _ _, hp, _ | .ite _ _ _ _ _, hp, _ | .loop _ _ _, hp, _
  | .raise _, hp, _ | .return _ _, hp, _ | .break _, hp, _ | .continue _, hp, _
  | .tick, hp, _ | .locValue _ _, hp, _ | .install _ _ _ _ _, hp, _
  | .codeBufferWrite _ _, hp, _ | .dataBufferWrite _ _, hp, _
  | .ffi _ _ _ _ _ _, hp, _ | .shareInst _ _ _, hp, _ => False.elim hp

private theorem isPureStraight_seq {p1 p2 : WordLangProgHOL (BitVec width)}
    (h1 : isPureStraight p1) (h2 : isPureStraight p2) : isPureStraight (.seq p1 p2) := ⟨h1, h2⟩

private theorem isPureStraight_eval_none_or_error :
    ∀ {p : WordLangProgHOL (BitVec width)},
      isPureStraight p →
      ∀ (s : WordSemStateFiniteExact width C F) (r : Option (WordSemResult width))
        (s' : WordSemStateFiniteExact width C F),
        evaluate p s = (r, s') → r = none ∨ r = some .error
  | .skip, _, s, r, s', he => by
      rw [(evaluate_def_rebound (width := width) (C := C) (F := F)).1] at he; cases he; exact Or.inl rfl
  | .move _ _, _, s, r, s', he => by
      have ht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.1
      rw [ht] at he; split at he
      · cases h : WordSemStateFiniteExact.getVars _ s with
        | none => rw [h] at he; cases he; exact Or.inr rfl
        | some _ => rw [h] at he; cases he; exact Or.inl rfl
      · cases he; exact Or.inr rfl
  | .inst _, _, s, r, s', he => by
      have ht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.1
      rw [ht] at he; cases h : inst _ s with
      | none => rw [h] at he; cases he; exact Or.inr rfl
      | some _ => rw [h] at he; cases he; exact Or.inl rfl
  | .assign _ _, _, s, r, s', he => by
      have ht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.1
      rw [ht] at he; cases h : wordExp s _ with
      | none => rw [h] at he; cases he; exact Or.inr rfl
      | some _ => rw [h] at he; cases he; exact Or.inl rfl
  | .get _ _, _, s, r, s', he => by
      have ht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.1
      rw [ht] at he; cases h : getStore _ s with
      | none => rw [h] at he; cases he; exact Or.inr rfl
      | some _ => rw [h] at he; cases he; exact Or.inl rfl
  | .set _ _, _, s, r, s', he => by
      have ht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.1
      rw [ht] at he; split at he
      · cases he; exact Or.inr rfl
      · cases h : wordExp s _ with
        | none => rw [h] at he; cases he; exact Or.inr rfl
        | some _ => rw [h] at he; cases he; exact Or.inl rfl
  | .opCurrHeap _ _ _, _, s, r, s', he => by
      have ht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.1
      rw [ht] at he; cases h : wordExp s _ with
      | none => rw [h] at he; cases he; exact Or.inr rfl
      | some _ => rw [h] at he; cases he; exact Or.inl rfl
  | .store _ _, _, s, r, s', he => by
      have ht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.1
      rw [ht] at he; cases h1 : wordExp s _ with
      | none => rw [h1] at he; cases he; exact Or.inr rfl
      | some w =>
        rw [h1] at he
        cases w with
        | loc _ _ => cases he; exact Or.inr rfl
        | word a =>
          cases h2 : getVar _ s with
          | none => rw [h2] at he; cases he; exact Or.inr rfl
          | some v =>
            rw [h2] at he; simp only at he
            cases h3 : memStore a v s with
            | none => rw [h3] at he; cases he; exact Or.inr rfl
            | some _ => rw [h3] at he; cases he; exact Or.inl rfl
  | .seq p1 p2, hp, s, r, s', he => by
      rw [evaluate_seq_eq] at he
      rcases h1 : evaluate p1 s with ⟨r1, s1⟩
      rw [h1] at he
      rcases isPureStraight_eval_none_or_error hp.1 s r1 s1 h1 with rfl | rfl
      · exact isPureStraight_eval_none_or_error hp.2 s1 r s' he
      · simp at he; exact Or.inr he.1.symm
  | .alloc _ _, hp, _, _, _, _ | .storeConsts _ _ _ _ _, hp, _, _, _, _
  | .mustTerminate _, hp, _, _, _, _ | .call _ _ _ _, hp, _, _, _, _
  | .ite _ _ _ _ _, hp, _, _, _, _ | .loop _ _ _, hp, _, _, _, _
  | .raise _, hp, _, _, _, _ | .return _ _, hp, _, _, _, _
  | .break _, hp, _, _, _, _ | .continue _, hp, _, _, _, _
  | .tick, hp, _, _, _, _ | .locValue _ _, hp, _, _, _, _
  | .install _ _ _ _ _, hp, _, _, _, _ | .codeBufferWrite _ _, hp, _, _, _, _
  | .dataBufferWrite _ _, hp, _, _, _, _ | .ffi _ _ _ _ _ _, hp, _, _, _, _
  | .shareInst _ _ _, hp, _, _, _, _ => False.elim hp

private theorem isPureStraight_instSelectExp (c : AsmConfigExact width) :
    ∀ (e : WordLangExpHOL (BitVec width)) (tar temp : Nat),
      isPureStraight (instSelectExp c tar temp e)
  | .const _, _, _ | .var _, _, _ | .lookup _, _, _ => by simp [instSelectExp, isPureStraight]
  | .load e, tar, temp => by
      cases e with
      | op op es =>
        cases op with
        | add =>
          cases es with
          | cons exp' rest =>
            cases rest with
            | cons e2 rest2 =>
              cases e2 with
              | const w =>
                cases rest2 with
                | nil =>
                  unfold instSelectExp; simp only
                  split
                  · exact isPureStraight_seq (isPureStraight_instSelectExp c exp' temp temp) (by simp [isPureStraight])
                  · exact isPureStraight_seq (isPureStraight_instSelectExp c (.op .add [exp', .const w]) temp temp) (by simp [isPureStraight])
                | cons _ _ =>
                  unfold instSelectExp; simp only
                  exact isPureStraight_seq (isPureStraight_instSelectExp c _ temp temp) (by simp [isPureStraight])
              | _ =>
                unfold instSelectExp; simp only
                exact isPureStraight_seq (isPureStraight_instSelectExp c _ temp temp) (by simp [isPureStraight])
            | nil =>
              unfold instSelectExp; simp only
              exact isPureStraight_seq (isPureStraight_instSelectExp c _ temp temp) (by simp [isPureStraight])
          | nil =>
            unfold instSelectExp; simp only
            exact isPureStraight_seq (isPureStraight_instSelectExp c _ temp temp) (by simp [isPureStraight])
        | _ =>
          unfold instSelectExp; simp only
          exact isPureStraight_seq (isPureStraight_instSelectExp c _ temp temp) (by simp [isPureStraight])
      | _ =>
        unfold instSelectExp; simp only
        exact isPureStraight_seq (isPureStraight_instSelectExp c _ temp temp) (by simp [isPureStraight])
  | .shift sh e1 e2, tar, temp => by
      have ih1 := isPureStraight_instSelectExp c e1
      have ih2 := isPureStraight_instSelectExp c e2
      unfold instSelectExp
      repeat' (first | split | simp [isPureStraight, ih1, ih2])
  | .op op es, tar, temp => by
      cases es with
      | nil => simp [instSelectExp, isPureStraight]
      | cons e1 rest =>
        cases rest with
        | nil => simp [instSelectExp, isPureStraight]
        | cons e2 rest2 =>
          cases rest2 with
          | cons _ _ => simp [instSelectExp, isPureStraight]
          | nil =>
            have ih1 := isPureStraight_instSelectExp c e1
            have ih2 := isPureStraight_instSelectExp c e2
            simp only [instSelectExp]
            repeat' (first | split | simp [isPureStraight, ih1, ih2])

private theorem wordRvBudget_instSelect_loop (c : AsmConfigExact width) (temp : Nat)
    (names exitNames : WordLangNumSetHOL) (body : WordLangProgHOL (BitVec width))
    (hbodyEv : ∀ (st : WordSemStateFiniteExact width C F) (r : Option (WordSemResult width))
      (rst : WordSemStateFiniteExact width C F) (loc : Spt (WordLocW width)),
      evaluate body st = (r, rst) → r ≠ some .error →
      wordLocalsRel temp st.locals loc →
      ∃ loc', evaluate (instSelect c temp body) { st with locals := loc } =
        (r, { rst with locals := loc' }) ∧
        match r with
        | none | some (.break _) | some (.continue _) => wordLocalsRel temp rst.locals loc'
        | some _ => rst.locals = loc')
    (hbodyBud : ∀ (st : WordSemStateFiniteExact width C F) (r : Option (WordSemResult width))
      (rst : WordSemStateFiniteExact width C F) (loc : Spt (WordLocW width)),
      evaluate body st = (r, rst) → r ≠ some .error →
      wordLocalsRel temp st.locals loc →
      wordRvBudget Sc Sl Sr (instSelect c temp body) { st with locals := loc } =
        wordRvBudget Sc Sl Sr body st)
    (hn : everyNameHOL (fun x => decide (x < temp)) (names, .ln) = true) :
    ∀ (s : WordSemStateFiniteExact width C F) (res : Option (WordSemResult width))
      (rst : WordSemStateFiniteExact width C F) (loc : Spt (WordLocW width)),
      evaluate (.loop names body exitNames) s = (res, rst) → res ≠ some .error →
      wordLocalsRel temp s.locals loc →
      wordRvBudget Sc Sl Sr (.loop names (instSelect c temp body) exitNames) { s with locals := loc } =
        wordRvBudget Sc Sl Sr (.loop names body exitNames) s := by
  intro s
  induction hcl : (s.termdep, s.clock) using
      (Prod.lex Nat.lt_wfRel Nat.lt_wfRel).wf.induction generalizing s with
  | _ mm ih =>
  subst hcl
  intro res rst loc he herr hl
  have ht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
  rw [ht] at he
  rw [wordRvBudget, wordRvBudget]
  cases hcs : cutState (names, .ln) s with
  | none =>
    rw [hcs] at he; simp only [Prod.mk.injEq] at he; exact absurd he.1.symm herr
  | some s0 =>
    rw [hcs] at he
    have ⟨env, hce, hs0eq⟩ : ∃ env, wordSemCutEnv (names, .ln) s.locals = some env ∧
        s0 = { s with locals := env } := by
      unfold cutState at hcs; cases h : wordSemCutEnv (names, .ln) s.locals with
      | none => simp [h] at hcs
      | some e => simp [h] at hcs; exact ⟨e, rfl, hcs.symm⟩
    subst hs0eq
    have hce' : wordSemCutEnv (names, .ln) loc = some env := by
      unfold wordSemCutEnv at hce ⊢
      cases h2 : wordSemCutEnvs (names, .ln) s.locals with
      | none => simp [h2] at hce
      | some p =>
        rw [locals_rel_cut_envs temp s.locals loc (names, .ln) p ⟨hl, hn, h2⟩]
        simpa [h2] using hce
    have hcs' : cutState (names, .ln) { s with locals := loc } = some { s with locals := env } := by
      simp [cutState, hce']
    rw [hcs']
    simp only [fix_clock_evaluate] at he ⊢
    rcases hb : evaluate body { s with locals := env } with ⟨r1, s1⟩
    rw [hb] at he
    have hr1 : r1 ≠ some .error := by
      rintro rfl; simp [wordSemContLoop, wordSemExitLoop] at he; exact herr he.1.symm
    obtain ⟨loc1, hb', hpost1⟩ := hbodyEv { s with locals := env } r1 s1 env hb hr1 (fun _ _ => rfl)
    have hbud1 := hbodyBud { s with locals := env } r1 s1 env hb hr1 (fun _ _ => rfl)
    have hsEq : ({ { s with locals := env } with locals := env } :
        WordSemStateFiniteExact width C F) = { s with locals := env } := rfl
    rw [hsEq] at hb' hbud1
    rw [hb', hbud1]
    by_cases hcont : wordSemContLoop r1 = true
    · simp only [hcont, ↓reduceIte] at he ⊢
      by_cases hz : s1.clock = 0
      · simp [hz]
      · simp only [hz, ↓reduceDIte, wordSemSTOP] at he ⊢
        obtain ⟨hclk1, htd1⟩ := evaluate_clock body { s with locals := env } r1 s1 hb
        dsimp only at hclk1 htd1
        have hlt : Prod.Lex (· < ·) (· < ·) ((decClock s1).termdep, (decClock s1).clock)
            (s.termdep, s.clock) := by
          rw [show (decClock s1).termdep = s.termdep by simp [decClock, htd1]]
          exact Prod.Lex.right _ (by simp [decClock]; omega)
        have hl1 : wordLocalsRel temp (decClock s1).locals loc1 := by
          rcases r1 with _ | (_ | _ | _ | _ | _ | _ | _ | _) <;>
            simp [wordSemContLoop] at hcont <;> exact hpost1
        have hdecEq : (decClock { s1 with locals := loc1 } : WordSemStateFiniteExact width C F) =
            { decClock s1 with locals := loc1 } := rfl
        rw [hdecEq]
        rw [ih _ hlt (decClock s1) rfl res rst loc1 he herr hl1]
    · simp [hcont]

/-- `WordInst.instSelect` preserves `wordRvBudget`. -/
theorem wordRvBudget_instSelect (c : AsmConfigExact width) (temp : Nat) :
    ∀ (p : WordLangProgHOL (BitVec width)) (s : WordSemStateFiniteExact width C F)
      (res : Option (WordSemResult width)) (rst : WordSemStateFiniteExact width C F)
      (loc : Spt (WordLocW width)),
      evaluate p s = (res, rst) → everyVarHOL (fun x => decide (x < temp)) p = true →
      res ≠ some .error → wordLocalsRel temp s.locals loc →
      wordRvBudget Sc Sl Sr (instSelect c temp p) { s with locals := loc } =
        wordRvBudget Sc Sl Sr p s
  | .skip, _, _, _, _, _, _, _, _ | .move _ _, _, _, _, _, _, _, _, _
  | .inst _, _, _, _, _, _, _, _, _ | .get _ _, _, _, _, _, _, _, _, _
  | .alloc _ _, _, _, _, _, _, _, _, _ | .storeConsts _ _ _ _ _, _, _, _, _, _, _, _, _
  | .raise _, _, _, _, _, _, _, _, _ | .return _ _, _, _, _, _, _, _, _, _
  | .break _, _, _, _, _, _, _, _, _ | .continue _, _, _, _, _, _, _, _, _
  | .opCurrHeap _ _ _, _, _, _, _, _, _, _, _ | .tick, _, _, _, _, _, _, _, _
  | .locValue _ _, _, _, _, _, _, _, _, _ | .install _ _ _ _ _, _, _, _, _, _, _, _, _
  | .codeBufferWrite _ _, _, _, _, _, _, _, _, _ | .dataBufferWrite _ _, _, _, _, _, _, _, _, _
  | .ffi _ _ _ _ _ _, _, _, _, _, _, _, _, _ => by
      simp [instSelect, wordRvBudget]
  | .assign v e, _, _, _, _, _, _, _, _ => by
      simp only [instSelect, wordRvBudget]
      exact isPureStraight_budget_zero Sc Sl Sr (isPureStraight_instSelectExp c _ _ _) _
  | .set n e, _, _, _, _, _, _, _, _ => by
      simp only [instSelect, wordRvBudget_set]
      exact isPureStraight_budget_zero Sc Sl Sr
        (isPureStraight_seq (isPureStraight_instSelectExp c _ _ _) (by simp [isPureStraight])) _
  | .store a v, _, _, _, _, _, _, _, _ => by
      simp only [instSelect, wordRvBudget_store]
      split
      · split
        · exact isPureStraight_budget_zero Sc Sl Sr
            (isPureStraight_seq (isPureStraight_instSelectExp c _ _ _) (by simp [isPureStraight])) _
        · exact isPureStraight_budget_zero Sc Sl Sr
            (isPureStraight_seq (isPureStraight_instSelectExp c _ _ _) (by simp [isPureStraight])) _
      · exact isPureStraight_budget_zero Sc Sl Sr
          (isPureStraight_seq (isPureStraight_instSelectExp c _ _ _) (by simp [isPureStraight])) _
  | .shareInst op v exp, s, res, rst, loc, he, hv, herr, hl => by
      obtain ⟨loc', he', _⟩ := inst_select_thm c temp (.shareInst op v exp) s res rst loc ⟨he, hv, herr, hl⟩
      have hshape : ∃ e1 e2, instSelect c temp (.shareInst op v exp) =
          .seq (instSelectExp c temp temp e1) (.shareInst op v e2) := by
        simp only [instSelect]
        split
        · split
          · exact ⟨_, _, rfl⟩
          · exact ⟨_, _, rfl⟩
        · exact ⟨_, _, rfl⟩
      obtain ⟨e1, e2, hsh⟩ := hshape
      rw [hsh] at he' ⊢
      rw [evaluate_seq_eq] at he'
      rcases h1 : evaluate (instSelectExp c temp temp e1) { s with locals := loc } with ⟨r1, s1⟩
      rw [h1] at he'
      rw [wordRvBudget_seq_eq, h1, isPureStraight_budget_zero Sc Sl Sr (isPureStraight_instSelectExp c e1 temp temp)]
      rcases isPureStraight_eval_none_or_error (isPureStraight_instSelectExp c e1 temp temp) _ r1 s1 h1 with rfl | rfl
      · simp [wordRvBudget]
      · simp at he'; exact absurd he'.1.symm herr
  | .seq p1 p2, s, res, rst, loc, he, hv, herr, hl => by
      simp only [everyVarHOL, Bool.and_eq_true] at hv
      simp only [instSelect]
      rw [evaluate_seq_eq] at he
      rw [wordRvBudget_seq_eq, wordRvBudget_seq_eq]
      rcases h1 : evaluate p1 s with ⟨r1, s1⟩
      rw [h1] at he
      have hr1 : r1 ≠ some .error := by
        rintro rfl; simp at he; exact herr he.1.symm
      obtain ⟨loc1, h1', hpost1⟩ := inst_select_thm c temp p1 s r1 s1 loc ⟨h1, hv.1, hr1, hl⟩
      have hbud1 := wordRvBudget_instSelect c temp p1 s r1 s1 loc h1 hv.1 hr1 hl
      rw [h1', hbud1]
      cases r1 with
      | some _ => rfl
      | none =>
        simp only
        rw [wordRvBudget_instSelect c temp p2 s1 res rst loc1 he hv.2 herr hpost1]
  | .mustTerminate q, s, res, rst, loc, he, hv, herr, hl => by
      simp only [everyVarHOL] at hv
      simp only [instSelect]
      have hm := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.1
      rw [hm] at he
      rw [wordRvBudget, wordRvBudget]
      by_cases hz : s.termdep = 0
      · simp [hz]
      · simp only [hz, ↓reduceDIte] at he ⊢
        rcases hq : evaluate q { s with clock := wordSemMustTerminateLimit width, termdep := s.termdep - 1 } with ⟨rq, sq⟩
        rw [hq] at he
        have hrq : rq ≠ some .error := by rintro rfl; simp at he; exact herr he.1.symm
        exact wordRvBudget_instSelect c temp q _ rq sq loc hq hv hrq hl
  | .ite cmp r1 ri c1 c2, s, res, rst, loc, he, hv, herr, hl => by
      simp only [everyVarHOL, Bool.and_eq_true, decide_eq_true_eq] at hv
      simp only [instSelect]
      have hi := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
      rw [hi] at he
      rw [wordRvBudget_ite_eq, wordRvBudget_ite_eq]
      have hg1 : getVar r1 { s with locals := loc } = getVar r1 s := by
        show sptLookup r1 loc = sptLookup r1 s.locals
        exact (hl r1 hv.1.1.1).symm
      have hg2 : getVarImm ri { s with locals := loc } = getVarImm ri s := by
        cases ri with
        | imm _ => rfl
        | reg r2 =>
          simp only [everyVarImmHOL, decide_eq_true_eq] at hv
          exact (hl r2 hv.1.1.2).symm
      rw [hg1, hg2]
      cases hx : getVar r1 s with
      | none => rfl
      | some x =>
        cases hy : getVarImm ri s with
        | none => rfl
        | some y =>
          simp only
          rw [hx, hy] at he
          simp only at he
          cases hc : wordSemWordCmp cmp x y with
          | none => rfl
          | some b =>
            rw [hc] at he
            cases b
            · exact wordRvBudget_instSelect c temp c2 s res rst loc he hv.2 herr hl
            · exact wordRvBudget_instSelect c temp c1 s res rst loc he hv.1.2 herr hl
  | .loop names body exitNames, s, res, rst, loc, he, hv, herr, hl => by
      simp only [everyVarHOL, Bool.and_eq_true] at hv
      have hn : everyNameHOL (fun x => decide (x < temp)) (names, .ln) = true := by
        simp [everyNameHOL, hv.1.1]
      simp only [instSelect]
      exact wordRvBudget_instSelect_loop Sc Sl Sr c temp names exitNames body
        (fun st r rs l h1 h2 h3 => inst_select_thm c temp body st r rs l ⟨h1, hv.1.2, h2, h3⟩)
        (fun st r rs l h1 h2 h3 => wordRvBudget_instSelect c temp body st r rs l h1 hv.1.2 h2 h3)
        hn s res rst loc he herr hl
  | .call ret dest args handler, s, res, rst, loc, he, hv, herr, hl => by
      have ht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2
      rw [ht] at he
      rw [instSelect.eq_def]; simp only
      rw [wordRvBudget_call_eq, wordRvBudget_call_eq]
      have hargsLt : ∀ a ∈ args, a < temp := by
        rw [everyVarHOL.eq_def] at hv
        simp only [Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at hv
        exact hv.1
      have hgv : WordSemStateFiniteExact.getVars args { s with locals := loc } = WordSemStateFiniteExact.getVars args s := by
        clear he hv herr
        induction args with
        | nil => rfl
        | cons a as ihA =>
          simp only [WordSemStateFiniteExact.getVars, getVar]
          rw [(hl a (hargsLt a (by simp))).symm, ihA (fun x hx => hargsLt x (by simp [hx]))]
      rw [hgv]
      cases hga : WordSemStateFiniteExact.getVars args s with
      | none => rfl
      | some xs =>
        rw [hga] at he
        by_cases hbad : wordSemBadDestArgs dest args = true
        · simp [hbad]
        simp only [hbad, Bool.false_eq_true, ↓reduceIte] at he ⊢
        cases ret with
        | none =>
          cases hfc : wordSemFindCode dest (wordSemAddRetLoc (none : Option (List Nat × WordLangCutsetsHOL × WordLangProgHOL (BitVec width) × Nat × Nat)) xs) s.code s.stackSize with
          | none => rfl
          | some triple =>
            rcases triple with ⟨args1, prog, ss⟩
            rcases handler with _ | ⟨_, _, _, _⟩ <;> rfl
        | some rtp =>
          cases rtp with | mk n rtp1 => cases rtp1 with | mk names rtp2 => cases rtp2 with | mk rh rtp3 => cases rtp3 with | mk l1 l2 =>
          simp only [wordSemAddRetLoc] at he ⊢
          cases hfc : wordSemFindCode dest (.loc l1 l2 :: xs) s.code s.stackSize with
          | none => rfl
          | some triple =>
            rw [hfc] at he
            rcases triple with ⟨args1, prog, ss⟩
            have hvNames : everyNameHOL (fun x => decide (x < temp)) names = true := by
              cases handler with
              | none => simp only [everyVarHOL, Bool.and_true, Bool.and_eq_true] at hv; exact hv.2.1.2
              | some hdp =>
                rcases hdp with ⟨_, _, _, _⟩
                simp only [everyVarHOL, Bool.and_eq_true] at hv; exact hv.2.1.1.2
            have hvRh : everyVarHOL (fun x => decide (x < temp)) rh = true := by
              cases handler with
              | none => simp only [everyVarHOL, Bool.and_true, Bool.and_eq_true] at hv; exact hv.2.2
              | some hdp =>
                rcases hdp with ⟨_, _, _, _⟩
                simp only [everyVarHOL, Bool.and_eq_true] at hv; exact hv.2.1.2
            simp only at he ⊢
            by_cases hdom : sptDomainEmpty names.1 ∨ ¬ n.Nodup
            · simp [hdom]
            simp only [hdom, ↓reduceIte] at he ⊢
            cases hce : wordSemCutEnvs names s.locals with
            | none =>
              rw [hce] at he; simp only [Prod.mk.injEq] at he; exact absurd he.1.symm herr
            | some envs =>
              rw [hce] at he
              have hce' : wordSemCutEnvs names loc = some envs :=
                locals_rel_cut_envs temp s.locals loc names envs ⟨hl, hvNames, hce⟩
              rw [hce']
              by_cases hz : s.clock = 0
              · simp [hz]
              simp only [hz, ↓reduceIte] at he ⊢
              cases handler with
              | none =>
                have hp' : callEnv args1 ss (pushEnv envs none (decClock { s with locals := loc })) =
                    callEnv args1 ss (pushEnv envs none (decClock s)) := rfl
                rw [hp']
                rcases hcv : evaluate prog (callEnv args1 ss (pushEnv envs none (decClock s))) with ⟨rp, s2⟩
                rw [hcv] at he
                rcases rp with _ | v
                · rfl
                · cases v with
                  | result x ys =>
                    simp only at he ⊢
                    by_cases hx : x ≠ .loc l1 l2 ∨ ys.length ≠ n.length
                    · simp [hx]
                    simp only [hx, ↓reduceIte] at he ⊢
                    cases hpop : popEnv s2 with
                    | none => rfl
                    | some s1 =>
                      rw [hpop] at he
                      simp only at he ⊢
                      by_cases hdu : sptDomainEqUnion s1.locals envs.1 envs.2
                      · simp only [hdu, ↓reduceIte] at he ⊢
                        rw [wordRvBudget_instSelect c temp rh (setVars n ys s1) res rst (setVars n ys s1).locals
                          he hvRh herr (fun _ _ => rfl)]
                      · simp [hdu]
                  | _ => rfl
              | some hdp =>
                cases hdp with | mk hn hdp1 => cases hdp1 with | mk hp hdp2 => cases hdp2 with | mk hl1 hl2 =>
                have hvHp : everyVarHOL (fun x => decide (x < temp)) hp = true := by
                  simp only [everyVarHOL, Bool.and_eq_true] at hv; exact hv.2.2.2
                have hp' : callEnv args1 ss (pushEnv envs (some (hn, instSelect c temp hp, hl1, hl2))
                    (decClock { s with locals := loc })) =
                    callEnv args1 ss (pushEnv envs (some (hn, hp, hl1, hl2)) (decClock s)) := rfl
                rw [hp']
                rcases hcv : evaluate prog (callEnv args1 ss (pushEnv envs (some (hn, hp, hl1, hl2)) (decClock s))) with ⟨rp, s2⟩
                rw [hcv] at he
                rcases rp with _ | v
                · rfl
                · cases v with
                  | result x ys =>
                    simp only at he ⊢
                    by_cases hx : x ≠ .loc l1 l2 ∨ ys.length ≠ n.length
                    · simp [hx]
                    simp only [hx, ↓reduceIte] at he ⊢
                    cases hpop : popEnv s2 with
                    | none => rfl
                    | some s1 =>
                      rw [hpop] at he
                      simp only at he ⊢
                      by_cases hdu : sptDomainEqUnion s1.locals envs.1 envs.2
                      · simp only [hdu, ↓reduceIte] at he ⊢
                        rw [wordRvBudget_instSelect c temp rh (setVars n ys s1) res rst (setVars n ys s1).locals
                          he hvRh herr (fun _ _ => rfl)]
                      · simp [hdu]
                  | exception x y =>
                    simp only at he ⊢
                    by_cases hx : x ≠ .loc hl1 hl2
                    · simp [hx]
                    simp only [hx, ↓reduceIte] at he ⊢
                    by_cases hdu : sptDomainEqUnion s2.locals envs.1 envs.2
                    · simp only [hdu, ↓reduceIte] at he ⊢
                      rw [wordRvBudget_instSelect c temp hp (setVar hn y s2) res rst (setVar hn y s2).locals
                        he hvHp herr (fun _ _ => rfl)]
                    · simp [hdu]
                  | _ => rfl
termination_by p => sizeOf p
decreasing_by
  all_goals simp_wf
  all_goals (try subst_vars)
  all_goals (try simp only [Option.some.sizeOf_spec, Prod.mk.sizeOf_spec])
  all_goals omega

end InstSelectBudget

/-! ## 3. `WordInst.threeToTwoRegProg` -/

section ThreeToTwoBudget
variable {width : Nat} [NeZero width] {C F : Type}
variable (Sc Sl Sr : Nat)

private theorem wordRvBudget_threeToTwoReg_loop (names exitNames : WordLangNumSetHOL)
    (body : WordLangProgHOL (BitVec width))
    (hEv : ∀ (v : WordSemStateFiniteExact width C F) (r : Option (WordSemResult width))
      (s' : WordSemStateFiniteExact width C F),
      evaluate body v = (r, s') → r ≠ some .error → evaluate (threeToTwoReg body) v = (r, s'))
    (hBud : ∀ (v : WordSemStateFiniteExact width C F) (r : Option (WordSemResult width))
      (s' : WordSemStateFiniteExact width C F),
      evaluate body v = (r, s') → r ≠ some .error →
      wordRvBudget Sc Sl Sr (threeToTwoReg body) v = wordRvBudget Sc Sl Sr body v) :
    ∀ (s : WordSemStateFiniteExact width C F) (res : Option (WordSemResult width))
      (s' : WordSemStateFiniteExact width C F),
      evaluate (.loop names body exitNames) s = (res, s') → res ≠ some .error →
      wordRvBudget Sc Sl Sr (.loop names (threeToTwoReg body) exitNames) s =
        wordRvBudget Sc Sl Sr (.loop names body exitNames) s := by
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
    rcases hb : evaluate body s0 with ⟨r1, s1⟩
    rw [hb] at he
    have hr1 : r1 ≠ some .error := by
      rintro rfl; simp [wordSemContLoop, wordSemExitLoop] at he; exact herr he.1.symm
    rw [hEv s0 r1 s1 hb hr1, hBud s0 r1 s1 hb hr1]
    by_cases hcont : wordSemContLoop r1 = true
    · simp only [hcont, ↓reduceIte] at he ⊢
      by_cases hz : s1.clock = 0
      · simp [hz]
      · simp only [hz, ↓reduceDIte, wordSemSTOP] at he ⊢
        obtain ⟨hclk1, htd1⟩ := evaluate_clock body s0 r1 s1 hb
        have hcx := cutState_clock_termdep (names, .ln) s s0 hcs
        have hlt : Prod.Lex (· < ·) (· < ·) ((decClock s1).termdep, (decClock s1).clock)
            (s.termdep, s.clock) := by
          rw [show (decClock s1).termdep = s.termdep by simp [decClock, htd1, hcx.2]]
          exact Prod.Lex.right _ (by simp [decClock]; omega)
        rw [ih _ hlt (decClock s1) rfl res s' he herr]
    · simp [hcont]

/-- `WordInst.threeToTwoReg` preserves `wordRvBudget`. -/
theorem wordRvBudget_threeToTwoReg :
    ∀ (p : WordLangProgHOL (BitVec width)) (s : WordSemStateFiniteExact width C F)
      (res : Option (WordSemResult width)) (s' : WordSemStateFiniteExact width C F),
      everyInst distinctTarReg p = true → evaluate p s = (res, s') → res ≠ some .error →
      wordRvBudget Sc Sl Sr (threeToTwoReg p) s = wordRvBudget Sc Sl Sr p s
  | .inst i, s, _, _, _, _, _ => by
      cases i with
      | arith a =>
        cases a with
        | binop _ _ _ _ | shift _ _ _ _ | addCarry _ _ _ _ | addOverflow _ _ _ _
        | subOverflow _ _ _ _ =>
          simp only [threeToTwoReg, wordRvBudget_inst]
          exact isPureStraight_budget_zero Sc Sl Sr
            (isPureStraight_seq (by simp [isPureStraight]) (by simp [isPureStraight])) s
        | _ => simp [threeToTwoReg]
      | _ => simp [threeToTwoReg]
  | .opCurrHeap _ _ _, s, _, _, _, _, _ => by
      simp only [threeToTwoReg]
      rw [wordRvBudget_opCurrHeap]
      exact isPureStraight_budget_zero Sc Sl Sr
        (isPureStraight_seq (by simp [isPureStraight]) (by simp [isPureStraight])) s
  | .seq p1 p2, s, res, s', hd, he, herr => by
      simp only [everyInst, Bool.and_eq_true] at hd
      rw [evaluate_seq_eq] at he
      simp only [threeToTwoReg]
      rw [wordRvBudget_seq_eq, wordRvBudget_seq_eq]
      rcases h1 : evaluate p1 s with ⟨r1, s1⟩
      rw [h1] at he
      have hr1 : r1 ≠ some .error := by rintro rfl; simp at he; exact herr he.1.symm
      rw [three_to_two_reg_correct p1 s r1 s1 ⟨hd.1, h1, hr1⟩,
        wordRvBudget_threeToTwoReg p1 s r1 s1 hd.1 h1 hr1]
      cases r1 with
      | some _ => rfl
      | none => simp only; rw [wordRvBudget_threeToTwoReg p2 s1 res s' hd.2 he herr]
  | .mustTerminate q, s, res, s', hd, he, herr => by
      simp only [everyInst] at hd
      have hm := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.1
      rw [hm] at he
      simp only [threeToTwoReg]
      rw [wordRvBudget, wordRvBudget]
      by_cases hz : s.termdep = 0
      · simp [hz]
      · simp only [hz, ↓reduceDIte] at he ⊢
        rcases hq : evaluate q { s with clock := wordSemMustTerminateLimit width, termdep := s.termdep - 1 } with ⟨rq, sq⟩
        rw [hq] at he
        have hrq : rq ≠ some .error := by rintro rfl; simp at he; exact herr he.1.symm
        exact wordRvBudget_threeToTwoReg q _ rq sq hd hq hrq
  | .ite cmp r1 ri c1 c2, s, res, s', hd, he, herr => by
      simp only [everyInst, Bool.and_eq_true] at hd
      have hi := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
      rw [hi] at he
      simp only [threeToTwoReg]
      rw [wordRvBudget_ite_eq, wordRvBudget_ite_eq]
      cases hx : getVar r1 s with
      | none => rfl
      | some x =>
        cases hy : getVarImm ri s with
        | none => rfl
        | some y =>
          simp only
          rw [hx, hy] at he
          simp only at he
          cases hc : wordSemWordCmp cmp x y with
          | none => rfl
          | some b =>
            rw [hc] at he
            cases b
            · exact wordRvBudget_threeToTwoReg c2 s res s' hd.2 he herr
            · exact wordRvBudget_threeToTwoReg c1 s res s' hd.1 he herr
  | .loop names body exitNames, s, res, s', hd, he, herr => by
      simp only [everyInst] at hd
      simp only [threeToTwoReg]
      exact wordRvBudget_threeToTwoReg_loop Sc Sl Sr names exitNames body
        (fun v r s'' h1 h2 => three_to_two_reg_correct body v r s'' ⟨hd, h1, h2⟩)
        (fun v r s'' h1 h2 => wordRvBudget_threeToTwoReg body v r s'' hd h1 h2)
        s res s' he herr
  | .call none dest args handler, s, res, s', hd, he, herr => by
      cases handler with
      | none => simp [threeToTwoReg]
      | some _ =>
        have ht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2
        rw [ht] at he
        rcases hg : getVars args s with _ | xs <;> simp only [hg] at he
        · exact absurd (Prod.mk.inj he).1.symm herr
        by_cases hbad : wordSemBadDestArgs dest args = true
        · simp only [hbad, ↓reduceIte] at he; exact absurd (Prod.mk.inj he).1.symm herr
        simp only [hbad, Bool.false_eq_true, ↓reduceIte] at he
        rcases hf : wordSemFindCode dest (wordSemAddRetLoc (none : Option (List Nat × WordLangCutsetsHOL × WordLangProgHOL (BitVec width) × Nat × Nat)) xs) s.code s.stackSize with
          _ | ⟨_, _, _⟩ <;> simp only [hf] at he <;> exact absurd (Prod.mk.inj he).1.symm herr
  | .call (some (n, names, rh, l1, l2)) dest args handler, s, res, s', hd, he, herr => by
      have ht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2
      rw [ht] at he
      rw [threeToTwoReg.eq_def]; simp only
      rw [wordRvBudget_call_eq, wordRvBudget_call_eq]
      cases hga : getVars args s with
      | none => rfl
      | some xs =>
        rw [hga] at he
        by_cases hbad : wordSemBadDestArgs dest args = true
        · simp [hbad]
        simp only [hbad, Bool.false_eq_true, ↓reduceIte, wordSemAddRetLoc] at he ⊢
        cases hfc : wordSemFindCode dest (.loc l1 l2 :: xs) s.code s.stackSize with
        | none => rfl
        | some triple =>
          rw [hfc] at he
          rcases triple with ⟨args1, prog, ss⟩
          simp only at he ⊢
          by_cases hdom : sptDomainEmpty names.1 ∨ ¬ n.Nodup
          · simp [hdom]
          simp only [hdom, ↓reduceIte] at he ⊢
          cases hce : wordSemCutEnvs names s.locals with
          | none => rfl
          | some envs =>
            rw [hce] at he
            by_cases hz : s.clock = 0
            · simp [hz]
            simp only [hz, ↓reduceIte] at he ⊢
            cases handler with
            | none =>
              rcases hcv : evaluate prog (callEnv args1 ss (pushEnv envs none (decClock s))) with ⟨rp, s2⟩
              rw [hcv] at he
              rcases rp with _ | v
              · rfl
              · cases v with
                | result x ys =>
                  simp only at he ⊢
                  by_cases hx : x ≠ .loc l1 l2 ∨ ys.length ≠ n.length
                  · simp [hx]
                  simp only [hx, ↓reduceIte] at he ⊢
                  cases hpop : popEnv s2 with
                  | none => rfl
                  | some s1 =>
                    rw [hpop] at he
                    simp only at he ⊢
                    by_cases hdu : sptDomainEqUnion s1.locals envs.1 envs.2
                    · simp only [hdu, ↓reduceIte] at he ⊢
                      have hdr : everyInst distinctTarReg rh = true := by simp [everyInst] at hd; exact hd
                      rw [wordRvBudget_threeToTwoReg rh (setVars n ys s1) res s' hdr he herr]
                    · simp [hdu]
                | _ => rfl
            | some hdp =>
              cases hdp with | mk hn hdp1 => cases hdp1 with | mk hp hdp2 => cases hdp2 with | mk hl1 hl2 =>
              have hp' : pushEnv envs (some (hn, threeToTwoReg hp, hl1, hl2)) (decClock s) =
                  pushEnv envs (some (hn, hp, hl1, hl2)) (decClock s) := rfl
              rw [hp']
              rcases hcv : evaluate prog (callEnv args1 ss (pushEnv envs (some (hn, hp, hl1, hl2)) (decClock s))) with ⟨rp, s2⟩
              rw [hcv] at he
              rcases rp with _ | v
              · rfl
              · cases v with
                | result x ys =>
                  simp only at he ⊢
                  by_cases hx : x ≠ .loc l1 l2 ∨ ys.length ≠ n.length
                  · simp [hx]
                  simp only [hx, ↓reduceIte] at he ⊢
                  cases hpop : popEnv s2 with
                  | none => rfl
                  | some s1 =>
                    rw [hpop] at he
                    simp only at he ⊢
                    by_cases hdu : sptDomainEqUnion s1.locals envs.1 envs.2
                    · simp only [hdu, ↓reduceIte] at he ⊢
                      have hdr : everyInst distinctTarReg rh = true := by simp [everyInst] at hd; exact hd.1
                      rw [wordRvBudget_threeToTwoReg rh (setVars n ys s1) res s' hdr he herr]
                    · simp [hdu]
                | exception x y =>
                  simp only at he ⊢
                  by_cases hx : x ≠ .loc hl1 hl2
                  · simp [hx]
                  simp only [hx, ↓reduceIte] at he ⊢
                  by_cases hdu : sptDomainEqUnion s2.locals envs.1 envs.2
                  · simp only [hdu, ↓reduceIte] at he ⊢
                    have hdh : everyInst distinctTarReg hp = true := by simp [everyInst] at hd; exact hd.2
                    rw [wordRvBudget_threeToTwoReg hp (setVar hn y s2) res s' hdh he herr]
                  · simp [hdu]
                | _ => rfl
  | .skip, _, _, _, _, _, _ | .move _ _, _, _, _, _, _, _ | .assign _ _, _, _, _, _, _, _
  | .get _ _, _, _, _, _, _, _ | .set _ _, _, _, _, _, _, _ | .store _ _, _, _, _, _, _, _
  | .alloc _ _, _, _, _, _, _, _ | .storeConsts _ _ _ _ _, _, _, _, _, _, _
  | .raise _, _, _, _, _, _, _ | .return _ _, _, _, _, _, _, _ | .break _, _, _, _, _, _, _
  | .continue _, _, _, _, _, _, _ | .tick, _, _, _, _, _, _ | .locValue _ _, _, _, _, _, _, _
  | .install _ _ _ _ _, _, _, _, _, _, _ | .codeBufferWrite _ _, _, _, _, _, _, _
  | .dataBufferWrite _ _, _, _, _, _, _, _ | .ffi _ _ _ _ _ _, _, _, _, _, _, _
  | .shareInst _ _ _, _, _, _, _, _, _ => by simp [threeToTwoReg]
termination_by p => sizeOf p
decreasing_by
  all_goals simp_wf
  all_goals (try subst_vars)
  all_goals (try simp only [Option.some.sizeOf_spec, Prod.mk.sizeOf_spec])
  all_goals omega

theorem wordRvBudget_threeToTwoRegProg (t : Bool) (p : WordLangProgHOL (BitVec width))
    (s : WordSemStateFiniteExact width C F) (res : Option (WordSemResult width))
    (s' : WordSemStateFiniteExact width C F)
    (he : evaluate p s = (res, s')) (herr : res ≠ some .error)
    (hd : everyInst distinctTarReg p = true) :
    wordRvBudget Sc Sl Sr (threeToTwoRegProg t p) s = wordRvBudget Sc Sl Sr p s := by
  cases t
  · rfl
  · exact wordRvBudget_threeToTwoReg Sc Sl Sr p s res s' hd he herr

end ThreeToTwoBudget

end InitECandidate.Solver.RvBound
