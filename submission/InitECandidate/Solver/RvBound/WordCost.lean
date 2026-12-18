import InitECandidate.Solver.RvBound.WordBudget
import InitECandidate.Solver.Compiler.WordToStack.Basic
import InitECandidate.Solver.Compiler.WordToStack.Preserve

/-!
# RISC-V-weighted WordSem cost (`wordRvBudget`)

`wordRvBudget Sc Sl Sr p s` sums the RISC-V-weighted execution cost along
`WordSemStateFiniteExact.evaluate p s`:

* `.tick` and all pure arithmetic / memory / move / stack leaves: `0`
* `.shareInst`: `1`
* `.raise`: `Sr`
* `.loop`: `Sl + 2` per back-edge tick
* `.call`: `Sc` per call tick.

In Wave 1, `wordRvBudget_le_ticks` bounds `wordRvBudget` by `(Sc + max 1 Sr * Sw) * Δ` using the
existing `CodeBoundedW Sw` (`Sw = 4`). In Wave 2, `wordRvBudget` can be bounded directly through
`CrepToLoop → LoopToWord → WordToWord` so that `WordLang.tick` costs `0` and `WordLang.loop`
costs `Sl + 2`.
-/

set_option autoImplicit false

namespace InitECandidate.Solver.RvBound

open Flapjack Flapjack.WordSemStateFiniteExact
open InitECandidate.Solver.Compiler.WordToStack

section
variable {width : Nat} [NeZero width] {C F : Type}

/-- Wave 1 clock-tick bound on `wordRvBudget`: under `CodeBoundedW Sw s` and `s.termdep = 0`,
each WordSem tick contributes at most `Sc + max 1 Sr * Sw` (with `Sl + 2 ≤ Sc`), plus at most
`max 1 Sr * wsizeRes p r` for straight-line `shareInst`/`raise` instructions. -/
theorem wordRvBudget_le_ticks (Sc Sl Sr Sw : Nat) (hSl : Sl + 2 ≤ Sc)
    (p : WordLangProgHOL (BitVec width)) (s : WordSemStateFiniteExact width C F)
    (r : Option (WordSemResult width)) (s' : WordSemStateFiniteExact width C F)
    (hev : evaluate p s = (r, s')) (hne : r ≠ some .error) (hnt : r ≠ some .timeOut)
    (htd : s.termdep = 0) (hsz : wsize p ≤ Sw) (hcb : CodeBoundedW Sw s) :
    wordRvBudget Sc Sl Sr p s ≤
      (Sc + max 1 Sr * Sw) * (s.clock - s'.clock) + max 1 Sr * wsizeRes p r := by
  let M := max 1 Sr
  let K := Sc + M * Sw
  have hM1 : 1 ≤ M := Nat.le_max_left 1 Sr
  have hMSr : Sr ≤ M := Nat.le_max_right 1 Sr
  induction hcl : (s.clock, sizeOf p) using
      (Prod.lex Nat.lt_wfRel Nat.lt_wfRel).wf.induction generalizing p s r s' with
  | _ mm ih =>
  subst hcl
  have ih' : ∀ q u rq uq,
      Prod.Lex (· < ·) (· < ·) (u.clock, sizeOf q) (s.clock, sizeOf p) →
      evaluate q u = (rq, uq) → rq ≠ some .error → rq ≠ some .timeOut →
      u.termdep = 0 → wsize q ≤ Sw → CodeBoundedW Sw u →
      wordRvBudget Sc Sl Sr q u ≤ K * (u.clock - uq.clock) + M * wsizeRes q rq :=
    fun q u rq uq hlt h1 h2 h3 h4 h5 h6 => ih _ hlt q u rq uq h1 h2 h3 h4 h5 h6 rfl
  have hcb_find : ∀ {dest xs args1 prog ss},
      wordSemFindCode dest xs s.code s.stackSize = some (args1, prog, ss) →
      wsize prog ≤ Sw := fun h => CodeBoundedW.findCode h hcb
  cases p with
  | mustTerminate q =>
    rw [evaluate] at hev
    simp only [htd, ↓reduceDIte, Prod.mk.injEq] at hev
    exact absurd hev.1.symm hne
  | seq c1 c2 =>
    have hsz1 : wsize c1 ≤ Sw := by simp only [wsize, wsizePair] at hsz ⊢; omega
    have hsz2 : wsize c2 ≤ Sw := by simp only [wsize, wsizePair] at hsz ⊢; omega
    rw [evaluate, fix_clock_evaluate] at hev
    rw [wordRvBudget, fix_clock_evaluate]
    rcases he1 : evaluate c1 s with ⟨r1, s1⟩
    rw [he1] at hev
    have hc1 := (evaluate_clock c1 s r1 s1 he1).1
    have htd1' := (evaluate_clock c1 s r1 s1 he1).2
    cases r1 with
    | some v =>
      simp only [Prod.mk.injEq] at hev ⊢; obtain ⟨rfl, rfl⟩ := hev
      have hb1 := ih' c1 s (some v) s1 (Prod.Lex.right _ (by simp; omega)) he1 hne hnt htd hsz1 hcb
      have hw := wsizeRes_seq_left c1 c2 (some v)
      have hmw := Nat.mul_le_mul_left M hw
      dsimp only [K, M] at *; omega
    | none =>
      simp only at hev ⊢
      have hb1 := ih' c1 s none s1 (Prod.Lex.right _ (by simp; omega)) he1 (by simp) (by simp)
        htd hsz1 hcb
      have htd1 : s1.termdep = 0 := by omega
      have hcb1 : CodeBoundedW Sw s1 := codeBoundedW_evaluate Sw he1 hcb
      have hlt2 : Prod.Lex (· < ·) (· < ·) (s1.clock, sizeOf c2) (s.clock, sizeOf (WordLangProgHOL.seq c1 c2)) := by
        rcases Nat.lt_or_eq_of_le hc1 with hlt | heq
        · exact Prod.Lex.left _ _ hlt
        · exact heq ▸ Prod.Lex.right _ (by simp)
      have hb2 := ih' c2 s1 r s' hlt2 hev hne hnt htd1 hsz2 hcb1
      have hc2 := (evaluate_clock c2 s1 r s' hev).1
      have hw := wsizeRes_seq_both c1 c2 r
      have hmw := Nat.mul_le_mul_left M hw
      have hsub : s.clock - s'.clock = (s.clock - s1.clock) + (s1.clock - s'.clock) := by omega
      simp only [wsizeRes] at hb1
      rw [hsub, Nat.mul_add]
      rw [Nat.mul_add] at hmw
      dsimp only [K, M] at *; omega
  | ite cmp r1 ri c1 c2 =>
    have hsz1 : wsize c1 ≤ Sw := by simp only [wsize, wsizePair] at hsz ⊢; omega
    have hsz2 : wsize c2 ≤ Sw := by simp only [wsize, wsizePair] at hsz ⊢; omega
    rw [evaluate] at hev
    rw [wordRvBudget]
    cases hx : getVar r1 s with
    | none => simp [hx] at hev; exact absurd hev.1.symm hne
    | some vx =>
      cases hy : getVarImm ri s with
      | none => simp [hx, hy] at hev; exact absurd hev.1.symm hne
      | some vy =>
        simp only [hx, hy] at hev ⊢
        cases hc : wordSemWordCmp cmp vx vy with
        | none => simp [hc] at hev; exact absurd hev.1.symm hne
        | some b =>
          cases b with
          | true =>
            simp only [hc] at hev ⊢
            have hb := ih' c1 s r s' (Prod.Lex.right _ (by simp; omega)) hev hne hnt htd hsz1 hcb
            have hmw := Nat.mul_le_mul_left M (wsizeRes_ite_left cmp r1 ri c1 c2 r)
            dsimp only [K, M] at *; omega
          | false =>
            simp only [hc] at hev ⊢
            have hb := ih' c2 s r s' (Prod.Lex.right _ (by simp)) hev hne hnt htd hsz2 hcb
            have hmw := Nat.mul_le_mul_left M (wsizeRes_ite_right cmp r1 ri c1 c2 r)
            dsimp only [K, M] at *; omega
  | loop names body exitNames =>
    have hszb : wsize body ≤ Sw := by simpa only [wsize, wsizePair] using hsz
    rw [evaluate] at hev
    rw [wordRvBudget]
    split at hev
    · exact absurd (Prod.mk.inj hev).1.symm hne
    · rename_i s0 hcs
      split
      · rename_i hnone; rw [hcs] at hnone; cases hnone
      · rename_i s0' hcs'
        have hseq : s0' = s0 := Option.some.inj (hcs'.symm.trans hcs)
        subst s0'
        rw [fix_clock_evaluate] at hev ⊢
        have ⟨hclk0, htd0⟩ := cutState_clock_termdep (names, .ln) s s0 hcs
        have hcb0 : CodeBoundedW Sw s0 := by
          simp only [cutState] at hcs
          split at hcs; · simp at hcs
          cases hcs; exact hcb
        rcases he1 : evaluate body s0 with ⟨r1, s1⟩
        rw [he1] at hev
        have hc1 := (evaluate_clock body s0 r1 s1 he1).1
        have hr1ne : r1 ≠ some .error := by
          rintro rfl; simp [wordSemContLoop, wordSemExitLoop] at hev; exact hne hev.1.symm
        have hr1nt : r1 ≠ some .timeOut := by
          rintro rfl; simp [wordSemContLoop, wordSemExitLoop] at hev; exact hnt hev.1.symm
        have hb1 := ih' body s0 r1 s1 (by rw [hclk0]; exact Prod.Lex.right _ (by simp; omega))
          he1 hr1ne hr1nt (by omega) hszb hcb0
        by_cases hcont : wordSemContLoop r1 = true
        · simp only [hcont, ↓reduceIte] at hev ⊢
          by_cases h0 : s1.clock = 0
          · simp only [h0, ↓reduceDIte, Prod.mk.injEq] at hev; exact absurd hev.1.symm hnt
          · simp only [h0, ↓reduceDIte, wordSemSTOP] at hev ⊢
            have htd1 : (decClock s1).termdep = 0 := by
              have := (evaluate_clock body s0 r1 s1 he1).2
              simp only [decClock]; omega
            have hcb1 : CodeBoundedW Sw (decClock s1) :=
              CodeBoundedW.of_eq (s := s1) rfl rfl (codeBoundedW_evaluate Sw he1 hcb0)
            have hb2 := ih' (.loop names body exitNames) (decClock s1) r s'
              (Prod.Lex.left _ _ (by simp [decClock]; omega)) hev hne hnt htd1 hsz hcb1
            have hc2 := (evaluate_clock (.loop names body exitNames) (decClock s1) r s' hev).1
            simp only [decClock] at hc2
            have hw1 : wsizeRes body r1 ≤ Sw := Nat.le_trans (wsizeRes_le_wsize body r1) hszb
            have hmw1 := Nat.mul_le_mul_left M hw1
            have hsub : s.clock - s'.clock = (s0.clock - s1.clock) + 1 + ((decClock s1).clock - s'.clock) := by
              simp only [decClock]; omega
            rw [hsub, Nat.mul_add, Nat.mul_add, Nat.mul_one]
            show wordRvBudget Sc Sl Sr body s0 + (Sl + 2) +
                wordRvBudget Sc Sl Sr (.loop names body exitNames) (decClock s1) ≤
              K * (s0.clock - s1.clock) + K + K * ((decClock s1).clock - s'.clock) +
                M * wsizeRes (.loop names body exitNames) r
            dsimp only [K, M] at *
            omega
        · simp only [hcont, Bool.false_eq_true, ↓reduceIte] at hev ⊢
          have hwEq : wsizeRes body r1 ≤ wsizeRes (.loop names body exitNames) r := by
            cases r1 with
            | none => simp [wordSemContLoop] at hcont
            | some v =>
              cases v with
              | «break» k =>
                cases k with
                | zero =>
                  simp only at hev
                  cases hcs2 : cutState (exitNames, .ln) s1 with
                  | none => simp [hcs2] at hev; exact absurd hev.1.symm hne
                  | some s2 =>
                    simp only [hcs2, Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
                    simp only [wsizeRes, wsizeN, wsizePair]; exact le_rfl
                | succ k =>
                  simp only [wordSemExitLoop, Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
                  simp only [wsizeRes, wsizeN, wsizePair]; exact le_rfl
              | exception _ _ =>
                simp only [wordSemExitLoop, Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
                simp only [wsizeRes, wsize, wsizePair]; exact le_rfl
              | _ =>
                simp only [wordSemExitLoop, Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
                simp only [wsizeRes, wsizeN, wsize, wsizePair]
                exact le_rfl
          have hs'clk : s'.clock = s1.clock := by
            cases r1 with
            | none => simp [wordSemContLoop] at hcont
            | some v =>
              cases v with
              | «break» k =>
                cases k with
                | zero =>
                  simp only at hev
                  cases hcs2 : cutState (exitNames, .ln) s1 with
                  | none => simp [hcs2] at hev; exact absurd hev.1.symm hne
                  | some s2 =>
                    simp only [hcs2, Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
                    exact (cutState_clock_termdep (exitNames, .ln) s1 s2 hcs2).1
                | succ _ => simp only [Prod.mk.injEq] at hev; rw [← hev.2]
              | _ => simp only [Prod.mk.injEq] at hev; rw [← hev.2]
          have hmw := Nat.mul_le_mul_left M hwEq
          rw [hs'clk, ← hclk0]; dsimp only [K, M] at *; omega
  | raise v =>
    rw [evaluate] at hev
    rw [wordRvBudget]
    cases hg : getVar v s with
    | none => simp [hg] at hev; exact absurd hev.1.symm hne
    | some w =>
      simp only [hg] at hev
      cases hj : jumpExc s with
      | none => simp [hj] at hev; exact absurd hev.1.symm hne
      | some triple =>
        rcases triple with ⟨s1, l1, l2⟩
        simp only [hj, Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
        simp only [wsizeRes, wsize, wsizePair, Nat.mul_one]
        dsimp only [K, M] at *; omega
  | shareInst op v exp =>
    rw [wordRvBudget]
    rw [wsizeRes_shareInst, Nat.mul_one]
    dsimp only [K, M] at *; omega
  | call ret dest args handler =>
    rw [evaluate] at hev
    rw [wordRvBudget]
    cases hgv : getVars args s with
    | none => simp [hgv] at hev; exact absurd hev.1.symm hne
    | some xs =>
      simp only [hgv] at hev ⊢
      by_cases hbad : wordSemBadDestArgs dest args = true
      · simp [hbad] at hev; exact absurd hev.1.symm hne
      simp only [hbad, Bool.false_eq_true, ↓reduceIte] at hev ⊢
      cases hfc : wordSemFindCode dest (wordSemAddRetLoc ret xs) s.code s.stackSize with
      | none => simp [hfc] at hev; exact absurd hev.1.symm hne
      | some triple =>
        rcases triple with ⟨args1, prog, ss⟩
        simp only [hfc] at hev ⊢
        have hszP : wsize prog ≤ Sw := hcb_find hfc
        rcases ret with _ | ⟨n, names, retHandler, l1, l2⟩
        · rcases handler with _ | hnd
          · simp only at hev ⊢
            by_cases h0 : s.clock = 0
            · simp only [h0, ↓reduceDIte, Prod.mk.injEq] at hev; exact absurd hev.1.symm hnt
            · simp only [h0, ↓reduceDIte] at hev ⊢
              let s0 := WordSemStateFiniteExact.callEnv args1 ss (decClock s)
              generalize h2 : evaluate prog s0 = ev2 at hev ⊢
              rcases ev2 with ⟨r2, s2⟩
              dsimp only at hev ⊢
              split_ifs at hev with hbr
              · exact absurd (Prod.mk.inj hev).1.symm hne
              · simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
                have hcb0 : CodeBoundedW Sw s0 := hcb
                have hb2 := ih' prog s0 r2 s2
                  (Prod.Lex.left _ _ (by simp [s0, WordSemStateFiniteExact.callEnv, decClock]; omega))
                  h2 hne hnt (by simp [s0, WordSemStateFiniteExact.callEnv, decClock, htd]) hszP hcb0
                have hc2 := (evaluate_clock prog s0 r2 s2 h2).1
                have hw2 : wsizeRes prog r2 ≤ Sw := Nat.le_trans (wsizeRes_le_wsize prog r2) hszP
                have hmw2 := Nat.mul_le_mul_left M hw2
                have hsub : s.clock - s2.clock = 1 + (s0.clock - s2.clock) := by
                  simp only [s0, WordSemStateFiniteExact.callEnv, decClock] at hc2 ⊢; omega
                dsimp only [K, M, s0] at hb2 hmw2 hsub ⊢
                rw [hsub, Nat.mul_add, Nat.mul_one]
                omega
          · simp only at hev; exact absurd (Prod.mk.inj hev).1.symm hne
        · simp only at hev ⊢
          by_cases hdom : sptDomainEmpty names.1 ∨ ¬ n.Nodup
          · simp [hdom] at hev; exact absurd hev.1.symm hne
          simp only [hdom, ↓reduceIte] at hev ⊢
          cases hcut : wordSemCutEnvs names s.locals with
          | none => simp [hcut] at hev; exact absurd hev.1.symm hne
          | some envs =>
            simp only [hcut] at hev ⊢
            by_cases h0 : s.clock = 0
            · simp only [h0, ↓reduceDIte, Prod.mk.injEq] at hev; exact absurd hev.1.symm hnt
            · simp only [h0, ↓reduceDIte] at hev ⊢
              rw [fix_clock_evaluate] at hev ⊢
              set s0 := WordSemStateFiniteExact.callEnv args1 ss (pushEnv envs handler (decClock s))
              have hs0clk : s0.clock = s.clock - 1 := by
                simp [s0, WordSemStateFiniteExact.callEnv, pushEnv_clock, decClock]
              have hs0td : s0.termdep = 0 := by
                simp [s0, WordSemStateFiniteExact.callEnv, pushEnv_termdep, decClock, htd]
              have hcb0 : CodeBoundedW Sw s0 := by
                have hcEq : s0.code = s.code := by
                  simp [s0, WordSemStateFiniteExact.callEnv, pushEnv, decClock]; split <;> rfl
                have hoEq : s0.compileOracle = s.compileOracle := by
                  simp [s0, WordSemStateFiniteExact.callEnv, pushEnv, decClock]; split <;> rfl
                exact CodeBoundedW.of_eq hcEq hoEq hcb
              generalize h2 : evaluate prog s0 = ev2 at hev ⊢
              rcases ev2 with ⟨r2, s2⟩
              have hc2 := (evaluate_clock prog s0 r2 s2 h2).1
              have hr2ne : r2 ≠ some .error := by
                rintro rfl; simp only [Prod.mk.injEq] at hev; exact hne hev.1.symm
              have hr2nt : r2 ≠ some .timeOut := by
                rintro rfl; simp only [Prod.mk.injEq] at hev; exact hnt hev.1.symm
              have hb2 := ih' prog s0 r2 s2 (Prod.Lex.left _ _ (by omega))
                h2 hr2ne hr2nt hs0td hszP hcb0
              have hw2 : wsizeRes prog r2 ≤ Sw := Nat.le_trans (wsizeRes_le_wsize prog r2) hszP
              have hmw2 := Nat.mul_le_mul_left M hw2
              have htd2 : s2.termdep = 0 := by
                have := (evaluate_clock prog s0 r2 s2 h2).2
                omega
              have hcb2 : CodeBoundedW Sw s2 := codeBoundedW_evaluate Sw h2 hcb0
              rcases r2 with _ | v
              · simp only [Prod.mk.injEq] at hev; exact absurd hev.1.symm hne
              · cases v with
                | result x ys =>
                  simp only at hev ⊢
                  split_ifs at hev ⊢ with hbadR
                  · exact absurd (Prod.mk.inj hev).1.symm hne
                  · split at hev
                    · exact absurd (Prod.mk.inj hev).1.symm hne
                    · rename_i s1 hpop
                      split
                      · rename_i hnone; rw [hpop] at hnone; cases hnone
                      · rename_i s1' hpop'
                        have hs1eq : s1' = s1 := Option.some.inj (hpop'.symm.trans hpop)
                        subst s1'
                        split_ifs at hev ⊢ with hdomU
                        · have hszR : wsize retHandler ≤ Sw := by
                            rcases handler with _ | ⟨_, hc, _, _⟩ <;>
                              (simp only [wsize, wsizePair] at hsz ⊢; omega)
                          have hs1clk : (setVars n ys s1).clock = s2.clock := by
                            simp [setVars, popEnv_clock _ _ hpop]
                          have hs1td : (setVars n ys s1).termdep = 0 := by
                            simp [setVars, popEnv_termdep _ _ hpop, htd2]
                          have hcb1 : CodeBoundedW Sw (setVars n ys s1) := by
                            have hcEq : (setVars n ys s1).code = s2.code := by
                              simp only [setVars, popEnv] at hpop ⊢
                              cases hs : s2.stack with
                              | nil => simp [hs] at hpop
                              | cons hd tl =>
                                rcases hd with ⟨_, _, _, _ | ⟨_, _, _⟩⟩ <;>
                                  (simp [hs] at hpop; cases hpop; rfl)
                            have hoEq : (setVars n ys s1).compileOracle = s2.compileOracle := by
                              simp only [setVars, popEnv] at hpop ⊢
                              cases hs : s2.stack with
                              | nil => simp [hs] at hpop
                              | cons hd tl =>
                                rcases hd with ⟨_, _, _, _ | ⟨_, _, _⟩⟩ <;>
                                  (simp [hs] at hpop; cases hpop; rfl)
                            exact CodeBoundedW.of_eq hcEq hoEq hcb2
                          have hb3 := ih' retHandler (setVars n ys s1) r s'
                            (Prod.Lex.left _ _ (by omega)) hev hne hnt hs1td hszR hcb1
                          have hc3 := (evaluate_clock retHandler (setVars n ys s1) r s' hev).1
                          have hmw3 := Nat.mul_le_mul_left M
                            (wsizeRes_call_ret n names retHandler l1 l2 dest args handler r)
                          have hsub : s.clock - s'.clock =
                              1 + (s0.clock - s2.clock) + ((setVars n ys s1).clock - s'.clock) := by
                            omega
                          dsimp only [K, M, s0] at hb2 hb3 hmw2 hmw3 hsub ⊢
                          rw [hsub, Nat.mul_add, Nat.mul_add, Nat.mul_one]
                          omega
                        · exact absurd (Prod.mk.inj hev).1.symm hne
                | exception x y =>
                  rcases handler with _ | ⟨hn, hprog, hl1, hl2⟩
                  · simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
                    have hsub : s.clock - s2.clock = 1 + (s0.clock - s2.clock) := by omega
                    dsimp only [K, M, s0] at hb2 hmw2 hsub ⊢
                    rw [hsub, Nat.mul_add, Nat.mul_one]
                    omega
                  · simp only at hev ⊢
                    split_ifs at hev ⊢ with hbadH hdomU
                    · exact absurd (Prod.mk.inj hev).1.symm hne
                    · have hszH : wsize hprog ≤ Sw := by
                        simp only [wsize, wsizePair] at hsz ⊢; omega
                      have hb3 := ih' hprog (setVar hn y s2) r s'
                        (Prod.Lex.left _ _ (by simp [setVar]; omega)) hev hne hnt
                        (by simp [setVar, htd2]) hszH hcb2
                      have hc3 := (evaluate_clock hprog (setVar hn y s2) r s' hev).1
                      have hmw3 := Nat.mul_le_mul_left M
                        (wsizeRes_call_handler n names retHandler l1 l2 dest args hn hl1 hl2 hprog r)
                      have hsub : s.clock - s'.clock =
                          1 + (s0.clock - s2.clock) + ((setVar hn y s2).clock - s'.clock) := by
                        simp only [setVar] at hc3 ⊢; omega
                      dsimp only [K, M, s0] at hb2 hb3 hmw2 hmw3 hsub ⊢
                      rw [hsub, Nat.mul_add, Nat.mul_add, Nat.mul_one]
                      omega
                    · exact absurd (Prod.mk.inj hev).1.symm hne
                | finalFfi f =>
                  simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
                  have hsub : s.clock - s2.clock = 1 + (s0.clock - s2.clock) := by omega
                  dsimp only [K, M, s0] at hb2 hmw2 hsub ⊢
                  rw [hsub, Nat.mul_add, Nat.mul_one]
                  omega
                | notEnoughSpace =>
                  simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
                  have hsub : s.clock - s2.clock = 1 + (s0.clock - s2.clock) := by omega
                  dsimp only [K, M, s0] at hb2 hmw2 hsub ⊢
                  rw [hsub, Nat.mul_add, Nat.mul_one]
                  omega
                | timeOut => exact absurd rfl hr2nt
                | «break» _ | «continue» _ | error =>
                  simp only [Prod.mk.injEq] at hev; exact absurd hev.1.symm hne
  | _ =>
    simp only [wordRvBudget]; exact Nat.zero_le _

end

end InitECandidate.Solver.RvBound

#print axioms InitECandidate.Solver.RvBound.wordRvBudget_le_ticks
