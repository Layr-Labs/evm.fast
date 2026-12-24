import Flapjack.Compiler.Backend.Semantics.WordSem.Props.EvaluateStackSwap
import Flapjack.Compiler.Backend.WordAlloc.Proofs.WordAllocCorrect
import Flapjack.Compiler.Backend.WordAlloc.Proofs.EvaluateApplyColour
import InitECandidate.Solver.RvBound.WordBudgetProps

/-!
# `word_to_word` RISC-V budget preservation — StackSwap, `applyColour`, `wordAlloc`

Proves:
1. `wordRvBudget_stack_swap`: `wordRvBudget` is invariant under replacing `s.stack`
   with any `sValEq`-related stack `xs` (matching `WordSemStackEq.evaluateStackSwap`).
2. `wordRvBudget_applyColour`: `WordAlloc.applyColour f prog` preserves `wordRvBudget`
   under `colouringOk`, `wordStateEqRel`, `strongLocalsRel`, `noAlloc`, `noInstall`,
   and `stackNodup`.
3. `wordRvBudget_wordAlloc`: `WordAlloc.wordAlloc` preserves `wordRvBudget`.
-/

namespace InitECandidate.Solver.RvBound

open Flapjack
open Flapjack.WordSemStateFiniteExact
open Flapjack.WordSemStackEq
open Flapjack.WordProps
open Flapjack.WordAlloc
open Flapjack.RegAlloc
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Backend.WordToWord

section StackSwapBudget
variable {width : Nat} [NeZero width] {C F : Type}
variable (Sc Sl Sr : Nat)

/-- Every stack frame has distinct keys in its saved environment list. -/
def stackNodup (stk : List (WordSemStackFrame width)) : Prop :=
  ∀ fr ∈ stk, match fr with
    | .stackFrame _ _ vs _ => (vs.map Prod.fst).Nodup

theorem permStack_refl_of_stackNodup {stk : List (WordSemStackFrame width)}
    (hd : stackNodup stk) : List.Forall₂ permStack stk stk := by
  refine List.forall₂_same.mpr fun fr hfr => ?_
  have hnd := hd fr hfr
  rcases fr with ⟨_, _, vs, _⟩
  exact ⟨rfl, rfl, rfl, (holPerm_iff _ _).mpr (List.Perm.refl _), hnd⟩

theorem stackNodup_of_permStack_right {stk1 stk2 : List (WordSemStackFrame width)}
    (h : List.Forall₂ permStack stk1 stk2) : stackNodup stk2 := by
  induction h with
  | nil => intro fr hfr; cases hfr
  | @cons a b l1 l2 hab _ ih =>
    intro fr hfr
    rcases List.mem_cons.mp hfr with rfl | hmem
    · rcases a with ⟨_, _, vs1, _⟩
      rcases fr with ⟨_, _, vs2, _⟩
      rcases hab with ⟨-, -, -, hperm, hnd1⟩
      have hp : List.Perm vs1 vs2 := (holPerm_iff _ _).mp hperm
      exact hnd1.perm (hp.map Prod.fst)
    · exact ih fr hmem

theorem stackNodup_evaluate {p : WordLangProgHOL (BitVec width)}
    {s s1 : WordSemStateFiniteExact width C F} {r : Option (WordSemResult width)}
    (hev : evaluate p s = (r, s1)) (hne : r ≠ some .error)
    (hna : noAllocSubprogsHOL p = true) (hni : noInstallSubprogsHOL p = true)
    (hca : noAllocCode s.code) (hci : noInstallCode s.code)
    (hd : stackNodup s.stack) : stackNodup s1.stack := by
  have h3 := permute_swap_lemma3 p s s.permute []
  rw [hev] at h3
  obtain ⟨_, _, _, hps⟩ := h3 ⟨hne, hca, hna, hci, hni, hd⟩
  exact stackNodup_of_permStack_right hps

theorem stackNodup_of_sKeyEq {stk1 stk2 : List (WordSemStackFrame width)}
    (hk : sKeyEq stk1 stk2) (hd : stackNodup stk1) : stackNodup stk2 := by
  induction stk1 generalizing stk2 with
  | nil =>
    cases stk2 with
    | nil => intro fr hfr; cases hfr
    | cons _ _ => exact absurd hk (by simp [sKeyEq])
  | cons a l1 ih =>
    cases stk2 with
    | nil => exact absurd hk (by simp [sKeyEq])
    | cons b l2 =>
      obtain ⟨hkl, hkab⟩ := hk
      intro fr hfr
      rcases List.mem_cons.mp hfr with rfl | hmem
      · rcases a with ⟨m1, e01, e1, o1⟩
        rcases fr with ⟨m2, e02, e2, o2⟩
        have hfst := ((sFrameKeyEqDef2 _ _ _ _ _ _ _ _).mp hkab).1
        dsimp only
        rw [← hfst]
        exact hd _ List.mem_cons_self
      · exact ih hkl (fun f hf => hd f (List.mem_cons_of_mem _ hf)) fr hmem

theorem wordRvBudget_permute (p : WordLangProgHOL (BitVec width))
    (s : WordSemStateFiniteExact width C F) (perm : Nat → Nat → Nat)
    (hne : (evaluate p s).1 ≠ some .error)
    (hna : noAllocSubprogsHOL p = true) (hni : noInstallSubprogsHOL p = true)
    (hca : noAllocCode s.code) (hci : noInstallCode s.code)
    (hd : stackNodup s.stack) :
    wordRvBudget Sc Sl Sr p { s with permute := perm } = wordRvBudget Sc Sl Sr p s := by
  have h := wordRvBudget_permute_stack Sc Sl Sr p s perm s.stack hne hna hni hca hci
    (permStack_refl_of_stackNodup hd)
  exact h

/-- `wordRvBudget` is invariant under replacing `s.stack` with any `sValEq`-related stack `xs`. -/
theorem wordRvBudget_stack_swap :
    ∀ (p : WordLangProgHOL (BitVec width)) (s : WordSemStateFiniteExact width C F)
      (xs : List (WordSemStackFrame width)),
      (evaluate p s).1 ≠ some .error →
      sValEq s.stack xs →
      wordRvBudget Sc Sl Sr p { s with stack := xs } = wordRvBudget Sc Sl Sr p s := by
  intro p s xs hne hv
  induction hcl : (s.termdep, s.clock, sizeOf p) using
      (Prod.lex Nat.lt_wfRel (Prod.lex Nat.lt_wfRel Nat.lt_wfRel)).wf.induction
      generalizing p s xs with
  | _ mm ih =>
  subst hcl
  have ih' : ∀ q u ys,
      Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·)) (u.termdep, u.clock, sizeOf q)
        (s.termdep, s.clock, sizeOf p) →
      (evaluate q u).1 ≠ some .error →
      sValEq u.stack ys →
      wordRvBudget Sc Sl Sr q { u with stack := ys } = wordRvBudget Sc Sl Sr q u :=
    fun q u ys hlt h1 h2 => ih _ hlt q u ys h1 h2 rfl
  cases p with
  | mustTerminate q =>
    rw [wordRvBudget, wordRvBudget]
    by_cases hz : s.termdep = 0
    · simp [hz]
    · simp only [hz, ↓reduceDIte]
      let smt : WordSemStateFiniteExact width C F := { s with clock := wordSemMustTerminateLimit width, termdep := s.termdep - 1 }
      have hqne : (evaluate q smt).1 ≠ some .error := by
        rcases hq : evaluate q smt with ⟨rq, sq⟩
        have he := evaluate_mustTerminate_run q s hz rq sq hq
        rw [he] at hne; rintro rfl; simp at hne
      exact ih' q smt xs (Prod.Lex.left _ _ (by simp [smt]; omega)) hqne hv
  | seq c1 c2 =>
    rw [wordRvBudget_seq_eq, wordRvBudget_seq_eq]
    rcases he1 : evaluate c1 s with ⟨r1, s1⟩
    have hr1ne : r1 ≠ some .error := by
      rintro rfl; rw [evaluate_seq_run c1 c2 s _ s1 he1] at hne; exact hne rfl
    have hss := evaluateStackSwap c1 s
    unfold stackSwapPost at hss
    rw [he1] at hss
    have hb1 := ih' c1 s xs (Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega)))
      (by rw [he1]; exact hr1ne) hv
    cases r1 with
    | none =>
      obtain ⟨_, _, hxs⟩ := hss
      obtain ⟨st1, hrun1, hv1, _⟩ := hxs xs hv
      rw [hrun1]
      have hclk1 := evaluate_clock c1 s none s1 he1
      have hne2 : (evaluate c2 s1).1 ≠ some .error := by
        rw [evaluate_seq_run c1 c2 s none s1 he1] at hne; simpa using hne
      have hlt2 : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
          (s1.termdep, s1.clock, sizeOf c2) (s.termdep, s.clock, sizeOf (WordLangProgHOL.seq c1 c2)) := by
        rw [hclk1.2]
        rcases Nat.lt_or_eq_of_le hclk1.1 with hlt | heq
        · exact Prod.Lex.right _ (Prod.Lex.left _ _ hlt)
        · exact heq ▸ Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega))
      have hb2 := ih' c2 s1 st1 hlt2 hne2 hv1
      simp only [hb1, hb2]
    | some v =>
      cases v with
      | error => exact absurd rfl hr1ne
      | finalFfi e =>
        obtain ⟨_, _, hxs⟩ := hss
        rw [hxs xs hv]; exact hb1
      | timeOut =>
        obtain ⟨_, _, hxs⟩ := hss
        rw [hxs xs hv]; exact hb1
      | notEnoughSpace =>
        obtain ⟨_, _, hxs⟩ := hss
        rw [hxs xs hv]; exact hb1
      | exception x y =>
        obtain ⟨_, e0, e, nn, ls, m, _, hl, _, _, _, _, hxs⟩ := hss
        obtain ⟨e0', e', ls', hl', _, _⟩ := sValEqLastNExists s.stack xs (s.handler + 1) m e0 e nn ls ⟨hv, hl⟩
        obtain ⟨st1, locs1, hrun1, _, _, _⟩ := hxs xs e0' e' ls' ⟨hl', hv⟩
        rw [hrun1]; exact hb1
      | result _ _ | «break» _ | «continue» _ =>
        obtain ⟨_, _, hxs⟩ := hss
        obtain ⟨st1, hrun1, _, _⟩ := hxs xs hv
        rw [hrun1]; exact hb1
  | ite cmp r1 ri c1 c2 =>
    rw [wordRvBudget_ite_eq, wordRvBudget_ite_eq]
    have hgx : getVar r1 { s with stack := xs } = getVar r1 s := rfl
    have hgy : getVarImm ri { s with stack := xs } = getVarImm ri s := by cases ri <;> rfl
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
            exact ih' c2 s xs (Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega))) hne hv
          · simp only [hc] at hne ⊢
            exact ih' c1 s xs (Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega))) hne hv
  | loop names body exitNames =>
    rw [wordRvBudget, wordRvBudget]
    have hcsEq : cutState (names, .ln) { s with stack := xs } =
        (cutState (names, .ln) s).map (fun u => { u with stack := xs }) := by
      unfold cutState; dsimp only; cases wordSemCutEnv (names, .ln) s.locals <;> rfl
    rw [hcsEq]
    cases hcs : cutState (names, .ln) s with
    | none => rfl
    | some s0 =>
      simp only [Option.map_some, fix_clock_evaluate]
      have ⟨hclk0, htd0⟩ := cutState_clock_termdep (names, .ln) s s0 hcs
      have hs0st : s0.stack = s.stack := by
        unfold cutState at hcs; cases h : wordSemCutEnv (names, .ln) s.locals with
        | none => simp [h] at hcs
        | some e => simp [h] at hcs; cases hcs; rfl
      rcases he1 : evaluate body s0 with ⟨r1, s1⟩
      have hne_ev := evaluate_loop_run names exitNames body s s0 hcs r1 s1 he1
      rw [hne_ev] at hne
      have hr1ne : r1 ≠ some .error := by
        rintro rfl; simp [wordSemContLoop, wordSemExitLoop] at hne
      have hb1 := ih' body s0 xs
        (by rw [htd0, hclk0]; exact Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega)))
        (by rw [he1]; exact hr1ne) (hs0st ▸ hv)
      have hss := evaluateStackSwap body s0
      unfold stackSwapPost at hss
      rw [he1] at hss
      by_cases hcont : wordSemContLoop r1 = true
      · have hrun1 : ∃ st1, evaluate body { s0 with stack := xs } = (r1, { s1 with stack := st1 }) ∧
            sValEq s1.stack st1 := by
          rcases r1 with _ | v
          · obtain ⟨_, _, hxs⟩ := hss
            obtain ⟨st1, hr, hv1, _⟩ := hxs xs (hs0st ▸ hv)
            exact ⟨st1, hr, hv1⟩
          · cases v with
            | «continue» k =>
              obtain ⟨_, _, hxs⟩ := hss
              obtain ⟨st1, hr, hv1, _⟩ := hxs xs (hs0st ▸ hv)
              exact ⟨st1, hr, hv1⟩
            | _ => simp [wordSemContLoop] at hcont
        obtain ⟨st1, hr1, hv1⟩ := hrun1
        rw [hr1]
        simp only [hcont, ↓reduceIte] at hne ⊢
        by_cases hz : s1.clock = 0
        · simp only [hz, ↓reduceDIte]; exact hb1
        · simp only [hz, ↓reduceDIte, wordSemSTOP] at hne ⊢
          have hclk1 := evaluate_clock body s0 r1 s1 he1
          have hdec : decClock { s1 with stack := st1 } = { decClock s1 with stack := st1 } := rfl
          rw [hdec]
          have htd1 : (decClock s1).termdep = s.termdep := by simp [decClock]; omega
          have hltL : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
              ((decClock s1).termdep, (decClock s1).clock, sizeOf (WordLangProgHOL.loop names body exitNames))
              (s.termdep, s.clock, sizeOf (WordLangProgHOL.loop names body exitNames)) := by
            rw [htd1]; exact Prod.Lex.right _ (Prod.Lex.left _ _ (by simp [decClock]; omega))
          have hb2 := ih' (.loop names body exitNames) (decClock s1) st1 hltL hne hv1
          simp only [hb1, hb2]
      · have hres1 : (evaluate body { s0 with stack := xs }).1 = r1 := by
          rcases r1 with _ | v
          · simp [wordSemContLoop] at hcont
          · cases v with
            | error => exact absurd rfl hr1ne
            | finalFfi e => obtain ⟨_, _, hxs⟩ := hss; rw [hxs xs (hs0st ▸ hv)]
            | timeOut => obtain ⟨_, _, hxs⟩ := hss; rw [hxs xs (hs0st ▸ hv)]
            | notEnoughSpace => obtain ⟨_, _, hxs⟩ := hss; rw [hxs xs (hs0st ▸ hv)]
            | exception x y =>
              obtain ⟨_, e0, e, nn, ls, m, _, hl, _, _, _, _, hxs⟩ := hss
              obtain ⟨e0', e', ls', hl', _, _⟩ := sValEqLastNExists s0.stack xs (s0.handler + 1) m e0 e nn ls ⟨hs0st ▸ hv, hl⟩
              obtain ⟨_, _, hr, _, _, _⟩ := hxs xs e0' e' ls' ⟨hl', hs0st ▸ hv⟩
              rw [hr]
            | result _ _ | «break» _ | «continue» _ =>
              obtain ⟨_, _, hxs⟩ := hss
              obtain ⟨_, hr, _, _⟩ := hxs xs (hs0st ▸ hv)
              rw [hr]
        rcases hrun1 : evaluate body { s0 with stack := xs } with ⟨r1', s1'⟩
        rw [hrun1] at hres1; dsimp only at hres1; subst hres1
        simp only [hcont, Bool.false_eq_true, ↓reduceIte]; exact hb1
  | call ret dest args handler =>
    rw [wordRvBudget_call_eq, wordRvBudget_call_eq]
    have hgvEq : getVars args { s with stack := xs } = getVars args s :=
      (getVars_congr { s with stack := xs } s rfl args).symm
    rw [hgvEq]
    rw [evaluate_call_eq] at hne
    cases hgv : getVars args s with
    | none => simp [hgv] at hne
    | some xv =>
      simp only [hgv] at hne ⊢
      by_cases hbad : wordSemBadDestArgs dest args = true
      · simp [hbad] at hne
      simp only [hbad, Bool.false_eq_true, ↓reduceIte] at hne ⊢
      cases hfc : wordSemFindCode dest (wordSemAddRetLoc ret xv) s.code s.stackSize with
      | none => simp [hfc] at hne
      | some triple =>
        rcases triple with ⟨args1, prog, ss⟩
        simp only [hfc] at hne ⊢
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
              have hdec' : decClock { s with stack := xs } = { decClock s with stack := xs } := rfl
              rw [hdec', callEnv_withStack args1 ss (decClock s) xs hv]
              have hb := ih' prog (WordSemStateFiniteExact.callEnv args1 ss (decClock s)) xs
                (Prod.Lex.right _ (Prod.Lex.left _ _ (by simp [WordSemStateFiniteExact.callEnv, decClock]; omega)))
                (by rw [heP]; exact hrPne) hv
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
              have hdec' : decClock { s with stack := xs } = { decClock s with stack := xs } := rfl
              obtain ⟨fr, hfrSt, hpeEq⟩ := pushEnv_withStack envs handler (decClock s) xs hv
              have hvFr : sValEq (pushEnv envs handler (decClock s)).stack (fr :: xs) := by
                rw [hfrSt]; exact ⟨hv, of_eq_true (sFrameValEqRefl fr)⟩
              have hs0eq : WordSemStateFiniteExact.callEnv args1 ss
                  (pushEnv envs handler (decClock { s with stack := xs })) =
                  { s0 with stack := fr :: xs } := by
                rw [hdec', hpeEq, callEnv_withStack args1 ss _ (fr :: xs) hvFr]
              have hs0st : s0.stack = fr :: s.stack := hfrSt
              have hs0clk : s0.clock = s.clock - 1 := by
                simp only [s0, WordSemStateFiniteExact.callEnv, pushEnv_clock, decClock]
              have hs0td : s0.termdep = s.termdep := by
                simp only [s0, WordSemStateFiniteExact.callEnv, pushEnv_termdep, decClock]
              rw [hs0eq]
              rcases heP : evaluate prog s0 with ⟨rP, s2⟩
              rw [heP] at hne
              have hrPne : rP ≠ some .error := by rintro rfl; simp at hne
              have hltP : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
                  (s0.termdep, s0.clock, sizeOf prog)
                  (s.termdep, s.clock, sizeOf (WordLangProgHOL.call (some (n, names, rh, l1, l2)) dest args handler)) := by
                rw [hs0td]; exact Prod.Lex.right _ (Prod.Lex.left _ _ (by omega))
              have hbP := ih' prog s0 (fr :: xs) hltP (by rw [heP]; exact hrPne) hvFr
              have hclkP := evaluate_clock prog s0 rP s2 heP
              have hss := evaluateStackSwap prog s0
              unfold stackSwapPost at hss
              rw [heP] at hss
              rcases rP with _ | v
              · simp at hne
              · cases v with
                | error => exact absurd rfl hrPne
                | «break» _ => simp at hne
                | «continue» _ => simp at hne
                | timeOut =>
                  obtain ⟨_, _, hxs⟩ := hss; rw [hxs (fr :: xs) hvFr]; simp [hbP]
                | notEnoughSpace =>
                  obtain ⟨_, _, hxs⟩ := hss; rw [hxs (fr :: xs) hvFr]; simp [hbP]
                | finalFfi _ =>
                  obtain ⟨_, _, hxs⟩ := hss; rw [hxs (fr :: xs) hvFr]; simp [hbP]
                | result x ys =>
                  obtain ⟨hk2, _, hxs⟩ := hss
                  obtain ⟨st2, hrun2, hv2, hk2'⟩ := hxs (fr :: xs) hvFr
                  rw [hrun2]
                  simp only at hne ⊢
                  by_cases hbadR : x ≠ .loc l1 l2 ∨ ys.length ≠ n.length
                  · simp [hbadR] at hne
                  simp only [hbadR, ↓reduceIte] at hne ⊢
                  cases hpop : popEnv s2 with
                  | none => simp [hpop] at hne
                  | some s1 =>
                    simp only [hpop] at hne
                    -- Extract top frame equality from `sKeyEq` (both match `fr`) and `sValEq`
                    rcases hst2 : s2.stack with _ | ⟨fr2, r2⟩
                    · unfold popEnv at hpop; rw [hst2] at hpop; cases hpop
                    rcases st2 with _ | ⟨fr2', r2'⟩
                    · rw [hst2] at hv2; exact absurd hv2 (by simp [sValEq])
                    rw [hs0st, hst2] at hk2
                    obtain ⟨_, hkf2⟩ := hk2
                    obtain ⟨_, hkf2'⟩ := hk2'
                    rw [hst2] at hv2
                    obtain ⟨hvr2, hvf2⟩ := hv2
                    rcases fr with ⟨mf, e0f, ef, of⟩
                    rcases fr2 with ⟨m2, e02, e2, o2⟩
                    rcases fr2' with ⟨m2', e02', e2', o2'⟩
                    obtain ⟨hfst2, rfl, rfl, rfl⟩ := (sFrameKeyEqDef2 _ _ _ _ _ _ _ _).mp hkf2
                    obtain ⟨hfst2', rfl, rfl, rfl⟩ := (sFrameKeyEqDef2 _ _ _ _ _ _ _ _).mp hkf2'
                    obtain ⟨hsnd2, _, _⟩ := (sFrameValEqDef2 _ _ _ _ _ _ _ _).mp hvf2
                    have he2eq : e2' = e2 := listEq_of_map_fst_snd e2' e2 (hfst2'.symm.trans hfst2) hsnd2.symm
                    subst he2eq
                    have hpop' : popEnv { s2 with stack := .stackFrame mf e0f e2' of :: r2' } =
                        some { s1 with stack := r2' } := by
                      unfold popEnv at hpop ⊢
                      rw [hst2] at hpop
                      cases of with
                      | none => simp only [Option.some.injEq] at hpop; subst hpop; rfl
                      | some hh =>
                        rcases hh with ⟨h1, _, _⟩
                        simp only [Option.some.injEq] at hpop; subst hpop; rfl
                    have hs1st : s1.stack = r2 := by
                      unfold popEnv at hpop; rw [hst2] at hpop
                      cases of with
                      | none => simp only [Option.some.injEq] at hpop; subst hpop; rfl
                      | some hh =>
                        rcases hh with ⟨_, _, _⟩
                        simp only [Option.some.injEq] at hpop; subst hpop; rfl
                    rw [hpop']
                    by_cases hdu : sptDomainEqUnion s1.locals envs.1 envs.2
                    · simp only [hdu, ↓reduceIte] at hne ⊢
                      have hpopF := popEnv_fields hpop
                      have hset : setVars n ys { s1 with stack := r2' } =
                          { setVars n ys s1 with stack := r2' } := rfl
                      rw [hset]
                      have hltR : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
                          ((setVars n ys s1).termdep, (setVars n ys s1).clock, sizeOf rh)
                          (s.termdep, s.clock, sizeOf (WordLangProgHOL.call (some (n, names, rh, l1, l2)) dest args handler)) := by
                        rw [show (setVars n ys s1).termdep = s.termdep by
                          simp only [setVars]; rw [hpopF.2.2.2.2.2, hclkP.2, hs0td]]
                        exact Prod.Lex.right _ (Prod.Lex.left _ _ (by
                          simp only [setVars]; rw [hpopF.2.2.2.2.1]; omega))
                      have hbR := ih' rh (setVars n ys s1) r2' hltR hne (by
                        show sValEq s1.stack r2'; rw [hs1st]; exact hvr2)
                      simp only [hbP, hbR]
                    · simp [hdu] at hne
                | exception x y =>
                  obtain ⟨hlt, e0, e, nn, ls, m, lss, hl, hm, ⟨hfe, hloc⟩, hks, hhn, hxs⟩ := hss
                  rcases handler with _ | ⟨hn, hp, hl1, hl2⟩
                  · obtain ⟨e0', e', ls', hl', _, _⟩ := sValEqLastNExists s0.stack (fr :: xs) (s0.handler + 1) m e0 e nn ls ⟨hvFr, hl⟩
                    obtain ⟨_, _, hrun2, _, _, _⟩ := hxs (fr :: xs) e0' e' ls' ⟨hl', hvFr⟩
                    rw [hrun2]; simp [hbP]
                  · have hs0h : s0.handler = s.stack.length := rfl
                    rw [hs0h, hs0st, lastNLengthCond _ _ (by simp)] at hl
                    simp only [List.cons.injEq] at hl
                    obtain ⟨hfrEq, rfl⟩ := hl
                    have hl' : wordSemLastN (s0.handler + 1) (fr :: xs) =
                        WordSemStackFrame.stackFrame m e0 e (some nn) :: xs := by
                      rw [hs0h, lastNLengthCond _ _ (by simp [sValEqLength _ _ hv]), hfrEq]
                    obtain ⟨st2, locs2, hrun2, ⟨lss', hf', hlocs, hsnd'⟩, hv2, _⟩ :=
                      hxs (fr :: xs) e0 e xs ⟨hl', hvFr⟩
                    have hlss : lss = lss' := listEq_of_map_fst_snd _ _ (hfe.symm.trans hf') hsnd'
                    subst hlss
                    have hlocsEq : locs2 = s2.locals := hlocs.trans hloc.symm
                    rw [hlocsEq, ← hhn] at hrun2
                    have hstEq : ({ s2 with stack := st2, handler := s2.handler, locals := s2.locals } :
                        WordSemStateFiniteExact width C F) = { s2 with stack := st2 } := rfl
                    rw [hstEq] at hrun2
                    rw [hrun2]
                    simp only at hne ⊢
                    by_cases hbadH : x ≠ .loc hl1 hl2
                    · simp [hbadH] at hne
                    simp only [hbadH, ↓reduceIte] at hne ⊢
                    by_cases hdu : sptDomainEqUnion s2.locals envs.1 envs.2
                    · simp only [hdu, ↓reduceIte] at hne ⊢
                      have hset : setVar hn y { s2 with stack := st2 } =
                          { setVar hn y s2 with stack := st2 } := rfl
                      rw [hset]
                      have hltH : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
                          ((setVar hn y s2).termdep, (setVar hn y s2).clock, sizeOf hp)
                          (s.termdep, s.clock, sizeOf (WordLangProgHOL.call (some (n, names, rh, l1, l2)) dest args (some (hn, hp, hl1, hl2)))) := by
                        rw [show (setVar hn y s2).termdep = s.termdep by
                          simp only [setVar]; rw [hclkP.2, hs0td]]
                        exact Prod.Lex.right _ (Prod.Lex.left _ _ (by simp only [setVar]; omega))
                      have hbH := ih' hp (setVar hn y s2) st2 hltH hne hv2
                      simp only [hbP, hbH]
                    · simp [hdu] at hne
  | _ => simp [wordRvBudget]

end StackSwapBudget

/-! ## 2. `WordAlloc.applyColour` & `WordAlloc.wordAlloc` -/

section ApplyColourBudget
variable {width : Nat} [NeZero width] {C F : Type}
variable (Sc Sl Sr : Nat)

private theorem wordRvBudget_applyColour_loop (names exitNames : NumSet)
    (body : WordLangProgHOL (BitVec width)) (f : Nat → Nat) (live : NumSet)
    (lt : List (NumSet × NumSet))
    (hna : noAllocSubprogsHOL body = true) (hni : noInstallSubprogsHOL body = true)
    (ihBody : ∀ (st cst : WordSemStateFiniteExact width C F),
      colouringOk f body names ((names, exitNames) :: lt) →
      wordStateEqRel st cst →
      strongLocalsRel f (sptDomain (getLive body names ((names, exitNames) :: lt))) st.locals cst.locals →
      noAllocCode st.code → noInstallCode st.code → stackNodup st.stack →
      (evaluate body st).1 ≠ some .error →
      wordRvBudget Sc Sl Sr (applyColour f body) cst = wordRvBudget Sc Sl Sr body st) :
    ∀ (st cst : WordSemStateFiniteExact width C F),
      colouringOk f (.loop names body exitNames) live lt →
      wordStateEqRel st cst →
      strongLocalsRel f (sptDomain names) st.locals cst.locals →
      noAllocCode st.code → noInstallCode st.code → stackNodup st.stack →
      (evaluate (.loop names body exitNames) st).1 ≠ some .error →
      wordRvBudget Sc Sl Sr (applyColour f (.loop names body exitNames)) cst =
        wordRvBudget Sc Sl Sr (.loop names body exitNames) st := by
  intro st
  induction hcl : (st.termdep, st.clock) using
      (Prod.lex Nat.lt_wfRel Nat.lt_wfRel).wf.induction generalizing st with
  | _ mm ih =>
  subst hcl
  intro cst hc hs hl hca hci hd hne
  have hnaL : noAllocSubprogsHOL (.loop names body exitNames) = true := hna
  have hniL : noInstallSubprogsHOL (.loop names body exitNames) = true := hni
  have hht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
  cases hcut : cutState (names, .ln) st with
  | none =>
    rw [hht, hcut] at hne; exact absurd rfl hne
  | some entry =>
    obtain ⟨centry, hccut, hentry, hentrylocals⟩ :=
      cutStateColourTransportLive names .ln f
        (sptDomain (getLive body names ((names, exitNames) :: lt)))
        st cst entry (by simpa only [sptDomain_ln, or_false] using hc.1)
        hs (by simpa only [sptDomain_ln, or_false] using hl) hcut
    have hrenameLn : applyNummapKey f (.ln : NumSet) = .ln := rfl
    have hccut' : cutState (applyNummapKey f names, .ln) cst = some centry := by
      simpa only [applyNummapsKey, hrenameLn] using hccut
    obtain ⟨p, hp⟩ := evaluateApplyColour body entry centry f names ((names, exitNames) :: lt)
      ⟨hc.2.2, hentry, hentrylocals⟩
    -- Switch `st` to `{ st with permute := p }` via `wordRvBudget_permute`
    rw [← wordRvBudget_permute Sc Sl Sr (.loop names body exitNames) st p hne hnaL hniL hca hci hd]
    have hneP : (evaluate (.loop names body exitNames) { st with permute := p }).1 ≠ some .error := by
      rcases he : evaluate (.loop names body exitNames) st with ⟨r, s'⟩
      rw [he] at hne
      have h3 := permute_swap_lemma3 (.loop names body exitNames) st p []
      rw [he] at h3
      obtain ⟨_, _, hrun, _⟩ := h3 ⟨hne, hca, hnaL, hci, hniL, hd⟩
      rw [hrun]; exact hne
    have hcutp : cutState (names, .ln) { st with permute := p } = some { entry with permute := p } := by
      rw [cutState_withPermute, hcut]; rfl
    have hentryF : entry.code = st.code ∧ entry.stack = st.stack ∧
        entry.clock = st.clock ∧ entry.termdep = st.termdep := by
      unfold cutState at hcut; cases h : wordSemCutEnv (names, .ln) st.locals with
      | none => simp [h] at hcut
      | some e => simp [h] at hcut; cases hcut; exact ⟨rfl, rfl, rfl, rfl⟩
    simp only [applyColour]
    rw [wordRvBudget, wordRvBudget, hccut', hcutp]
    simp only [fix_clock_evaluate]
    rcases hb : evaluate body { entry with permute := p } with ⟨r1, out⟩
    rw [hht, hcutp] at hneP
    simp only [fix_clock_evaluate, hb] at hneP
    have hr1 : r1 ≠ some .error := by
      rintro rfl; simp [wordSemContLoop, wordSemExitLoop] at hneP
    rw [hb] at hp; dsimp only at hp; rw [if_neg hr1] at hp
    rcases hcb : evaluate (applyColour f body) centry with ⟨cr1, cout⟩
    rw [hcb] at hp; dsimp only at hp
    obtain ⟨hres, hsout, hlout⟩ := hp
    subst cr1
    have hentryP : wordStateEqRel { entry with permute := p } centry := hentry
    have hbud1 := ihBody { entry with permute := p } centry hc.2.2 hentryP hentrylocals
      (hentryF.1 ▸ hca) (hentryF.1 ▸ hci) (hentryF.2.1 ▸ hd) (by rw [hb]; exact hr1)
    rw [hbud1]
    by_cases hcont : wordSemContLoop r1 = true
    · simp only [hcont, ↓reduceIte] at hneP ⊢
      have hclkEq : cout.clock = out.clock := wsrClock hsout
      by_cases hz : out.clock = 0
      · simp [hz, hclkEq]
      · have hcz : cout.clock ≠ 0 := by rw [hclkEq]; exact hz
        simp only [hz, hcz, ↓reduceDIte, wordSemSTOP] at hneP ⊢
        have hnames : strongLocalsRel f (sptDomain names) (decClock out).locals (decClock cout).locals := by
          cases r1 with
          | none => exact hlout
          | some r =>
            cases r <;> simp [wordSemContLoop] at hcont
            case «continue» k =>
              cases k
              · simpa [decClock, applyColourLocals, sptOel_eq_getElem?] using hlout
              · simp [wordSemContLoop] at hcont
        have hclk1 := evaluate_clock body { entry with permute := p } r1 out hb
        have hcode1 : out.code = entry.code := by
          have := code_evaluate body { entry with permute := p } hni (hentryF.1 ▸ hci)
          rw [hb] at this; exact this
        have hd1 : stackNodup (decClock out).stack := by
          show stackNodup out.stack
          exact stackNodup_evaluate hb hr1 hna hni (hentryF.1 ▸ hca) (hentryF.1 ▸ hci) (hentryF.2.1 ▸ hd)
        have hlt : Prod.Lex (· < ·) (· < ·) ((decClock out).termdep, (decClock out).clock)
            (st.termdep, st.clock) := by
          rw [show (decClock out).termdep = st.termdep by
            simp [decClock]; rw [hclk1.2]; exact hentryF.2.2.2]
          have hck : out.clock ≤ st.clock := by
            have h1 := hclk1.1; dsimp only at h1; rw [← hentryF.2.2.1]; exact h1
          exact Prod.Lex.right _ (by simp [decClock]; omega)
        have hrec := ih _ hlt (decClock out) rfl (decClock cout) hc (wsrDecClock hsout) hnames
          (by show noAllocCode out.code; rw [hcode1, hentryF.1]; exact hca)
          (by show noInstallCode out.code; rw [hcode1, hentryF.1]; exact hci)
          hd1 hneP
        simp only [applyColour] at hrec
        rw [hrec]
    · simp [hcont]

private theorem wordRvBudget_applyColour_callSome (n : List Nat) (n1 n2 : NumSet)
    (rh : WordLangProgHOL (BitVec width)) (l1 l2 : Nat) (dest : Option Nat) (args : List Nat)
    (handler : Option (Nat × WordLangProgHOL (BitVec width) × Nat × Nat))
    (st cst : WordSemStateFiniteExact width C F) (f : Nat → Nat) (live : NumSet)
    (lt : List (NumSet × NumSet))
    (hok : colouringOk f (.call (some (n, (n1, n2), rh, l1, l2)) dest args handler) live lt)
    (hs : wordStateEqRel st cst)
    (hr : strongLocalsRel f (sptDomain (getLive (.call (some (n, (n1, n2), rh, l1, l2)) dest args handler) live lt)) st.locals cst.locals)
    (hna : noAllocSubprogsHOL (.call (some (n, (n1, n2), rh, l1, l2)) dest args handler) = true)
    (hni : noInstallSubprogsHOL (.call (some (n, (n1, n2), rh, l1, l2)) dest args handler) = true)
    (hca : noAllocCode st.code) (hci : noInstallCode st.code) (hd : stackNodup st.stack)
    (hne : (evaluate (.call (some (n, (n1, n2), rh, l1, l2)) dest args handler) st).1 ≠ some .error)
    (ihRh : ∀ (s' cs' : WordSemStateFiniteExact width C F),
      colouringOk f rh live lt → wordStateEqRel s' cs' →
      strongLocalsRel f (sptDomain (getLive rh live lt)) s'.locals cs'.locals →
      noAllocCode s'.code → noInstallCode s'.code → stackNodup s'.stack →
      (evaluate rh s').1 ≠ some .error →
      wordRvBudget Sc Sl Sr (applyColour f rh) cs' = wordRvBudget Sc Sl Sr rh s')
    (ihH : ∀ (v : Nat) (hp : WordLangProgHOL (BitVec width)) (l1' l2' : Nat),
      handler = some (v, hp, l1', l2') →
      ∀ (s' cs' : WordSemStateFiniteExact width C F),
      colouringOk f hp live lt → wordStateEqRel s' cs' →
      strongLocalsRel f (sptDomain (getLive hp live lt)) s'.locals cs'.locals →
      noAllocCode s'.code → noInstallCode s'.code → stackNodup s'.stack →
      (evaluate hp s').1 ≠ some .error →
      wordRvBudget Sc Sl Sr (applyColour f hp) cs' = wordRvBudget Sc Sl Sr hp s') :
    wordRvBudget Sc Sl Sr (applyColour f (.call (some (n, (n1, n2), rh, l1, l2)) dest args handler)) cst =
      wordRvBudget Sc Sl Sr (.call (some (n, (n1, n2), rh, l1, l2)) dest args handler) st := by
  have hna0 := hna; have hni0 := hni
  unfold colouringOk at hok
  obtain ⟨hinjA, hinjN, hokRh, hokH⟩ := hok
  simp only [getLive] at hr
  have hmA : ∀ k, (sptDomain n1 k ∨ sptDomain n2 k) →
      sptDomain (sptUnion (sptUnion n2 n1) (numsetListInsert args .ln)) k := by
    intro k hk; rw [sptDomain_uni, sptDomain_uni]
    rcases hk with hk | hk
    · exact Or.inl (Or.inr hk)
    · exact Or.inl (Or.inl hk)
  have hmR : ∀ k, (sptDomain n1 k ∨ sptDomain n2 k) →
      sptDomain (sptUnion (sptUnion n1 n2) (numsetListInsert args .ln)) k := by
    intro k hk; rw [sptDomain_uni, sptDomain_uni]; exact Or.inl hk
  have inj12 : ∀ a b, (sptDomain n1 a ∨ sptDomain n2 a) → (sptDomain n1 b ∨ sptDomain n2 b) →
      f a = f b → a = b := fun a b ha hb => hinjA a b (hmA a ha) (hmA b hb)
  have inj1 : ∀ a b, sptDomain n1 a → sptDomain n1 b → f a = f b → a = b :=
    fun a b ha hb => inj12 a b (Or.inl ha) (Or.inl hb)
  have inj2 : ∀ a b, sptDomain n2 a → sptDomain n2 b → f a = f b → a = b :=
    fun a b ha hb => inj12 a b (Or.inr ha) (Or.inr hb)
  have rel1 : strongLocalsRel f (sptDomain n1) st.locals cst.locals :=
    fun k v ⟨hk, h⟩ => hr k v ⟨hmR k (Or.inl hk), h⟩
  have rel2 : strongLocalsRel f (sptDomain n2) st.locals cst.locals :=
    fun k v ⟨hk, h⟩ => hr k v ⟨hmR k (Or.inr hk), h⟩
  have hcode : cst.code = st.code := by unfold wordStateEqRel at hs; exact hs.2.2.2.2.2.2.2.2.2.2.2.2.2.1
  have hss : cst.stackSize = st.stackSize := by unfold wordStateEqRel at hs; exact hs.2.2.2.2.2.2.1
  have hclk : cst.clock = st.clock := by unfold wordStateEqRel at hs; exact hs.2.2.2.2.2.2.2.2.2.2.2.2.1
  have hstk : cst.stack = st.stack := by unfold wordStateEqRel at hs; exact hs.2.2.2.1
  have hls : cst.localsSize = st.localsSize := by unfold wordStateEqRel at hs; exact hs.2.2.1
  have hhd : cst.handler = st.handler := by unfold wordStateEqRel at hs; exact hs.2.2.2.2.2.2.2.2.2.2.2.1
  have hne0 := hne
  rw [evaluate_call_eq] at hne0
  cases hgv : getVars args st with
  | none => simp [hgv] at hne0
  | some xv =>
    simp only [hgv] at hne0
    by_cases hbad : wordSemBadDestArgs dest args = true
    · simp [hbad] at hne0
    simp only [hbad, Bool.false_eq_true, ↓reduceIte] at hne0
    cases hfc : wordSemFindCode dest (wordSemAddRetLoc (some (n, (n1, n2), rh, l1, l2)) xv) st.code st.stackSize with
    | none => simp [hfc] at hne0
    | some triple =>
      rcases triple with ⟨args1, prog, ss⟩
      simp only [hfc] at hne0
      by_cases hg : sptDomainEmpty n1 ∨ ¬ n.Nodup
      · simp [hg] at hne0
      simp only [hg, ↓reduceIte] at hne0
      cases hce : wordSemCutEnvs (n1, n2) st.locals with
      | none => simp [hce] at hne0
      | some xs =>
        rcases xs with ⟨x1, x2⟩
        simp only [hce] at hne0
        obtain ⟨y1, y2, hceC, hdy1, hdy2, hr1, hr2, hi1, hi2, hdx1, hdx2⟩ :=
          cutEnvsLemma n1 n2 st.locals cst.locals x1 x2 f ⟨inj1, inj2, hce, rel1, rel2⟩
        have hgvC : getVars (args.map f) cst = some xv :=
          strongLocalsRelGetVars args xv f _ st cst ⟨hr, by
            intro k hk; rw [sptDomain_uni]; exact Or.inr ((sptDomain_numsetIns _ _ _).mpr (Or.inr hk)), hgv⟩
        have hbadC : wordSemBadDestArgs dest (args.map f) = wordSemBadDestArgs dest args := by
          cases dest with
          | some _ => rfl
          | none => cases args <;> simp [wordSemBadDestArgs]
        have hgC : ¬ (sptDomainEmpty (applyNummapsKey f (n1, n2)).1 ∨ ¬ (n.map f).Nodup) := by
          intro h; apply hg
          rcases h with h | h
          · left; intro k hk; apply h (f k)
            show sptDomain (applyNummapsKey f (n1, n2)).1 (f k)
            rw [(nummapsToNummap f (n1, n2)).1, applyNummapKeyDomain]; exact ⟨k, hk, rfl⟩
          · right; intro hnd; apply h
            refine nodup_map_of_injOn f n (fun a b ha hb hab => hinjN a b ?_ ?_ hab) hnd
            · exact (sptDomain_numsetIns _ _ _).mpr (Or.inr ha)
            · exact (sptDomain_numsetIns _ _ _).mpr (Or.inr hb)
        have hhs : handler.isSome = (colourHandler f handler).isSome := by
          rcases handler with _ | ⟨_, _, _, _⟩ <;> rfl
        have hdy2' : sptDomain y2 = fun key => ∃ source, sptDomain x2 source ∧ f source = key := by
          rw [hdx2]; exact hdy2
        have hdy1' : sptDomain y1 = fun key => ∃ source, sptDomain x1 source ∧ f source = key := by
          rw [hdx1]; exact hdy1
        have hr2' : strongLocalsRel f (sptDomain x2) x2 y2 := by rw [hdx2]; exact hr2
        have hr1' : strongLocalsRel f (sptDomain x1) x1 y1 := by rw [hdx1]; exact hr1
        obtain ⟨perm, henv, hsv⟩ := pushEnvSValEq (decClock st) (decClock cst) x2 x1 y2 y1 f handler
          (colourHandler f handler) (wordSemEnvToList y2 cst.permute).2
          ⟨hhd.symm, hstk.symm, hls.symm, hdy2', hi2, hdy1', hi1, hr2',
            by rcases handler with _ | ⟨_, _, _, _⟩ <;> simp [colourHandler]⟩
        rw [← wordRvBudget_permute Sc Sl Sr _ st perm hne hna0 hni0 hca hci hd]
        have hneP : (evaluate (.call (some (n, (n1, n2), rh, l1, l2)) dest args handler)
            { st with permute := perm }).1 ≠ some .error := by
          rcases he : evaluate (.call (some (n, (n1, n2), rh, l1, l2)) dest args handler) st with ⟨r, s'⟩
          rw [he] at hne
          have h3 := permute_swap_lemma3 (.call (some (n, (n1, n2), rh, l1, l2)) dest args handler) st perm []
          rw [he] at h3
          obtain ⟨_, _, hrun, _⟩ := h3 ⟨hne, hca, hna0, hci, hni0, hd⟩
          rw [hrun]; exact hne
        rw [applyColour_call_some]
        rw [wordRvBudget_call_eq, wordRvBudget_call_eq]
        have hgvP : getVars args { st with permute := perm } = some xv := by
          rw [getVars_withPermute]; exact hgv
        rw [hgvP, hgvC, hbadC]
        have hfc' : wordSemFindCode dest (.loc l1 l2 :: xv) st.code st.stackSize = some (args1, prog, ss) := hfc
        simp only [hbad, Bool.false_eq_true, ↓reduceIte, wordSemAddRetLoc, hcode, hss, hfc',
          hg, hgC, hce, hceC, hclk]
        by_cases hz : st.clock = 0
        · simp [hz]
        simp only [hz, ↓reduceIte]
        rcases hy : wordSemEnvToList y2 cst.permute with ⟨lsC, pmC⟩
        rcases hx : wordSemEnvToList x2 perm with ⟨lsB, pmB⟩
        have henv' := henv
        simp only [decClock] at henv'
        rw [hy, hx] at henv'
        obtain ⟨hpm, hmapB, _⟩ := henv'
        have hperm : (wordSemEnvToList x2 perm).2 = (wordSemEnvToList y2 cst.permute).2 := by
          rw [hx, hy]; exact hpm
        have hSwap := calleeSwap hs x1 x2 y1 y2 handler (colourHandler f handler) hhs perm hperm hsv args1 ss
        set S0 := WordSemStateFiniteExact.callEnv args1 ss
          (pushEnv (x1, x2) handler { decClock st with permute := perm })
        set Cc := WordSemStateFiniteExact.callEnv args1 ss
          (pushEnv (y1, y2) (colourHandler f handler) (decClock cst))
        have hdecP : decClock { st with permute := perm } = { decClock st with permute := perm } := rfl
        rw [hdecP]
        have hvS : sValEq S0.stack Cc.stack := hsv
        have hneP' : (callRetTail n rh l1 l2 (x1, x2) handler (evaluate prog S0)).1 ≠ some .error := by
          have hEq := evaluate_call_ret_eq { st with permute := perm } n (n1, n2) rh l1 l2 dest args
            handler xv args1 prog ss (x1, x2) hgvP hbad hfc hg hce hz
          rw [hdecP] at hEq
          rw [← hEq]; exact hneP
        rcases hE : evaluate prog S0 with ⟨r1, st1⟩
        rw [hE] at hneP'
        have hr1ne : r1 ≠ some .error := by rintro rfl; simp [callRetTail] at hneP'
        have hbProg : wordRvBudget Sc Sl Sr prog Cc = wordRvBudget Sc Sl Sr prog S0 := by
          rw [← hSwap]; exact wordRvBudget_stack_swap Sc Sl Sr prog S0 Cc.stack (by rw [hE]; exact hr1ne) hvS
        have hSS := (stackSwapPost_iff _ _).mp (evaluateStackSwap prog S0)
        rw [hE] at hSS
        have hCrun : ∀ q, evaluate prog { S0 with stack := Cc.stack } = q → evaluate prog Cc = q :=
          fun q h => by rw [← hSwap]; exact h
        have hnaP : noAllocSubprogsHOL prog = true := noAllocFindCode st.code dest _ _ _ prog _ ⟨hfc, hca⟩
        have hniP : noInstallSubprogsHOL prog = true := noInstallFindCode st.code dest _ _ _ prog _ ⟨hci, hfc⟩
        have hS0code : S0.code = st.code := by cases handler <;> rfl
        have hcode1 : st1.code = st.code := by
          have := code_evaluate prog S0 hniP (hS0code ▸ hci); rw [hE] at this; exact this.trans hS0code
        rcases r1 with _ | r1
        · simp [callRetTail] at hneP'
        cases r1 with
        | error => exact absurd rfl hr1ne
        | «break» _ => simp [callRetTail] at hneP'
        | «continue» _ => simp [callRetTail] at hneP'
        | timeOut =>
          obtain ⟨-, -, hxS⟩ := hSS; rw [hCrun _ (hxS _ hvS), hbProg]
        | notEnoughSpace =>
          obtain ⟨-, -, hxS⟩ := hSS; rw [hCrun _ (hxS _ hvS), hbProg]
        | finalFfi _ =>
          obtain ⟨-, -, hxS⟩ := hSS; rw [hCrun _ (hxS _ hvS), hbProg]
        | result x ys =>
          obtain ⟨hk1, _, hxS⟩ := hSS
          obtain ⟨st0, hst0, hvst, hkst⟩ := hxS Cc.stack hvS
          rw [hCrun _ hst0]
          simp only [callRetTail] at hneP'
          by_cases hg2 : x ≠ .loc l1 l2 ∨ ys.length ≠ n.length
          · rw [if_pos hg2] at hneP'; exact absurd rfl hneP'
          have hg2' : ¬ (x ≠ .loc l1 l2 ∨ ys.length ≠ (n.map f).length) := by simpa using hg2
          simp only [hg2, hg2', ↓reduceIte] at hneP' ⊢
          obtain ⟨nS, lS, lsS, optS, hst1st, s1, hpop, hloc1, hdom1, hk1s⟩ :=
            pushEnvPopEnvSKeyEq (x1, x2) handler { decClock st with permute := perm } st1 hk1
          obtain ⟨nC, lC, lsC', optC, hst0st, cy, hpopC, hlocC, hdomC, hkCy⟩ :=
            pushEnvPopEnvSKeyEq (y1, y2) (colourHandler f handler) (decClock cst)
              { st1 with stack := st0 } hkst
          rw [hpop] at hneP' ⊢
          rw [hpopC]
          by_cases hdu : sptDomainEqUnion s1.locals x1 x2
          case neg => simp [hdu] at hneP'
          have hdC : sptDomainEqUnion cy.locals y1 y2 := by
            intro k; have := congrFun hdomC k
            show sptDomain cy.locals k ↔ sptDomain y1 k ∨ sptDomain y2 k
            rw [← this]; exact Or.comm
          simp only [hdu, hdC, ↓reduceIte] at hneP' ⊢
          have hW : wordStateEqRel s1 cy := popEnvFrame st1 s1 cy st0
            ⟨hvst, sKeyEqTrans _ _ _ ⟨(sKeyEqSym _ _).mp hk1s,
              by show sKeyEq st.stack cy.stack; rw [← hstk]; exact hkCy⟩, hpopC, hpop⟩
          have hkeysS := sKeyEqPushEnvImpMapFst { decClock st with permute := perm } x1 x2 handler
            nS (sptToAList x1) lS optS lsS lsB pmB ⟨by rw [← hst1st]; exact hk1, hx⟩
          have hkeysC := sKeyEqPushEnvImpMapFst (decClock cst) y1 y2 (colourHandler f handler)
            nC (sptToAList y1) lC optC lsC' lsC pmC ⟨by rw [← hst0st]; exact hkst, hy⟩
          have hvals : lS.map Prod.snd = lC.map Prod.snd := by
            have hst0st' : st0 = _ := hst0st
            rw [hst1st, hst0st'] at hvst
            exact ((sFrameValEqDef2 _ _ _ _ _ _ _ _).mp hvst.2).1
          have hmapK := keyMapImplies f lsB lsC hmapB
          have hl' : lC.map Prod.fst = (lS.map Prod.fst).map f := by
            rw [← hkeysC.1, ← hmapK, hkeysS.1]
          have hkeysB := envToListKeys x2 perm
          rw [hx] at hkeysB
          have hdomL : ∀ a, a ∈ lS.map Prod.fst → sptDomain n2 a := by
            intro a ha; rw [← hkeysS.1] at ha
            have : sptDomain x2 a := by rw [← hkeysB]; exact ha
            rw [hdx2] at this; exact this
          have hrelAll : ∀ d, strongLocalsRel f d s1.locals cy.locals := by
            intro d; rw [hloc1, hlocC]
            have hz' : lS = (lS.map Prod.fst).zip (lC.map Prod.snd) := by
              rw [← hvals, zip_map_fst_snd]
            rw [hz']
            refine allocLocalsRel f x1 y1 (lS.map Prod.fst) lC hl' ?_ hr1' d
            intro a b ha hb hab; refine inj12 a b ?_ ?_ hab
            · rcases ha with ha | ha
              · exact Or.inr (hdomL a ha)
              · rw [hdx1] at ha; exact Or.inl ha
            · rcases hb with hb | hb
              · exact Or.inr (hdomL b hb)
              · rw [hdx1] at hb; exact Or.inl hb
          have hX : ∀ k, sptMem k s1.locals → sptDomain (numsetListInsert n (sptUnion n2 n1)) k := by
            intro k hk; have := (congrFun hdom1 k).mpr hk
            rw [sptDomain_numsetIns, sptDomain_uni, hdx2, hdx1] at *; exact Or.inl this
          have hlenN : n.length = ys.length := by
            have : ¬ ys.length ≠ n.length := fun h => hg2 (Or.inr h)
            exact (Classical.not_not.mp this).symm
          have hpopF := popEnv_fields hpop
          have hds1 : stackNodup s1.stack := stackNodup_of_sKeyEq hk1s hd
          have hbudR := ihRh (setVars n ys s1) (setVars (n.map f) ys cy) hokRh (wsrLocals _ _ hW)
            (strongLocalsRelSetVarsDom n ys f _ _ s1 cy ⟨hlenN, hinjN, hX,
              fun k hk => (sptDomain_numsetIns _ _ _).mpr (Or.inr hk), hrelAll _⟩)
            (by show noAllocCode s1.code; rw [hpopF.1, hcode1]; exact hca)
            (by show noInstallCode s1.code; rw [hpopF.1, hcode1]; exact hci)
            hds1 hneP'
          change Sc + wordRvBudget Sc Sl Sr prog Cc + wordRvBudget Sc Sl Sr (applyColour f rh) (setVars (n.map f) ys cy) =
            Sc + wordRvBudget Sc Sl Sr prog S0 + wordRvBudget Sc Sl Sr rh (setVars n ys s1)
          rw [hbProg, hbudR]
        | exception x y =>
          obtain ⟨hlt, e0, e, nn, ls, m, lss, hl, hm, ⟨hfe, hloc⟩, hks, hhn, hxS⟩ := hSS
          have hkeysB := envToListKeys x2 perm; rw [hx] at hkeysB
          have hkeysC := envToListKeys y2 cst.permute; rw [hy] at hkeysC
          have hmapK := keyMapImplies f lsB lsC hmapB
          rcases handler with _ | ⟨v, hp, l1', l2'⟩
          · have hS0h : S0.handler = st.handler := rfl
            have hS0st : S0.stack = .stackFrame st.localsSize (sptToAList x1) lsB none :: st.stack := by
              show (pushEnv (x1, x2) none { decClock st with permute := perm }).stack = _
              simp only [pushEnv, decClock, hx]
            have hCcst : Cc.stack = .stackFrame cst.localsSize (sptToAList y1) lsC none :: cst.stack := by
              show (pushEnv (y1, y2) none (decClock cst)).stack = _
              simp only [pushEnv, decClock, hy]
            rw [hS0h, hS0st] at hlt hl
            have hle : st.handler + 1 ≤ st.stack.length := by
              rcases Nat.lt_or_ge st.handler st.stack.length with h | h
              · exact h
              · exfalso
                have hlt' : st.handler < st.stack.length + 1 := by simpa using hlt
                have heq : st.handler + 1 = (WordSemStackFrame.stackFrame st.localsSize
                    (sptToAList x1) lsB none :: st.stack).length := by simp; omega
                rw [lastNLengthCond _ _ heq] at hl; simp at hl
            rw [lastN_cons _ _ _ hle] at hl
            have hlC0 : wordSemLastN (S0.handler + 1) Cc.stack =
                .stackFrame m e0 e (some nn) :: ls := by
              rw [hS0h, hCcst, lastN_cons _ _ _ (by rw [hstk]; exact hle), hstk]; exact hl
            obtain ⟨_, _, hstt, _, _, _⟩ := hxS Cc.stack e0 e ls ⟨hlC0, hvS⟩
            rw [hCrun _ hstt]; simp only [colourHandler]; rw [hbProg]
          · obtain ⟨hinjH, hokHp⟩ := hokH
            have hS0h : S0.handler = st.stack.length := rfl
            have hS0st : S0.stack = .stackFrame st.localsSize (sptToAList x1) lsB
                (some (st.handler, l1', l2')) :: st.stack := by
              show (pushEnv (x1, x2) (some (v, hp, l1', l2')) { decClock st with permute := perm }).stack = _
              simp only [pushEnv, decClock, hx]
            have hCcst : Cc.stack = .stackFrame cst.localsSize (sptToAList y1) lsC
                (some (cst.handler, l1', l2')) :: cst.stack := by
              show (pushEnv (y1, y2) (some (f v, applyColour f hp, l1', l2')) (decClock cst)).stack = _
              simp only [pushEnv, decClock, hy]
            rw [hS0h, hS0st, lastNLengthCond _ _ (by simp)] at hl
            simp only [List.cons.injEq, WordSemStackFrame.stackFrame.injEq, Option.some.injEq] at hl
            obtain ⟨⟨hm0, he0, hee, hnn⟩, hls0⟩ := hl
            subst hm0 he0 hee hnn hls0
            have hlC0 : wordSemLastN (S0.handler + 1) Cc.stack =
                .stackFrame st.localsSize (sptToAList y1) lsC (some (st.handler, l1', l2')) :: cst.stack := by
              rw [hS0h, hCcst, lastNLengthCond _ _ (by simp [hstk]), hls, hhd]
            obtain ⟨stt, locs, hstt, ⟨lss', hf', hlocs, hsnd'⟩, hvstt, hkstt⟩ :=
              hxS Cc.stack (sptToAList y1) lsC cst.stack ⟨hlC0, hvS⟩
            rw [hCrun _ hstt]
            simp only [colourHandler, callRetTail] at hneP' ⊢
            by_cases hxg : x ≠ .loc l1' l2'
            · rw [if_pos hxg] at hneP'; exact absurd rfl hneP'
            by_cases hdu : sptDomainEqUnion st1.locals x1 x2
            case neg => rw [if_neg hxg, if_neg hdu] at hneP'; exact absurd rfl hneP'
            have hdC : sptDomainEqUnion locs y1 y2 := by
              intro k; show sptDomain locs k ↔ sptDomain y1 k ∨ sptDomain y2 k
              rw [hlocs, sptDomain_frameLocals, ← hf']
              have : k ∈ lsC.map Prod.fst ↔ sptDomain y2 k := by rw [← hkeysC]
              rw [this]; exact Or.comm
            simp only [hxg, hdu, hdC, ↓reduceIte] at hneP' ⊢
            have hsttEq : stt = st1.stack :=
              (sValAndKeyEq _ _ ⟨hvstt, sKeyEqTrans _ _ _ ⟨hks, by rw [← hstk]; exact hkstt⟩⟩).symm
            have hkl : lss'.map Prod.fst = (lss.map Prod.fst).map f := by
              rw [← hf', ← hmapK, hfe]
            have hdomL : ∀ a, a ∈ lss.map Prod.fst → sptDomain n2 a := by
              intro a ha; rw [← hfe] at ha
              have : sptDomain x2 a := by rw [← hkeysB]; exact ha
              rw [hdx2] at this; exact this
            have hrelAll : ∀ d, strongLocalsRel f d st1.locals locs := by
              intro d; rw [hloc, hlocs]
              have hz' : lss = (lss.map Prod.fst).zip (lss'.map Prod.snd) := by
                rw [← hsnd', zip_map_fst_snd]
              rw [hz']
              refine allocLocalsRel f x1 y1 (lss.map Prod.fst) lss' hkl ?_ hr1' d
              intro a b ha hb hab; refine inj12 a b ?_ ?_ hab
              · rcases ha with ha | ha
                · exact Or.inr (hdomL a ha)
                · rw [hdx1] at ha; exact Or.inl ha
              · rcases hb with hb | hb
                · exact Or.inr (hdomL b hb)
                · rw [hdx1] at hb; exact Or.inl hb
            have hX : ∀ k, sptMem k st1.locals → sptDomain (sptInsert v () (sptUnion n2 n1)) k := by
              intro k hk; have hk' : sptDomain st1.locals k := hk
              rw [hloc, sptDomain_frameLocals] at hk'; rw [sptDomain_ins, sptDomain_uni]
              rcases hk' with hk' | hk'
              · exact Or.inr (Or.inl (hdomL k hk'))
              · rw [hdx1] at hk'; exact Or.inr (Or.inr hk')
            have hW : wordStateEqRel st1 { st1 with stack := stt, handler := st.handler, locals := locs } := by
              have hh1 : st.handler = st1.handler := hhn.symm
              rw [hsttEq, hh1]; exact wsrLocals st1.locals locs (wsrRefl st1)
            have hdst1 : stackNodup st1.stack := stackNodup_of_sKeyEq ((sKeyEqSym _ _).mp hks) hd
            have hbudH := ihH v hp l1' l2' rfl (setVar v y st1)
              (setVar (f v) y { st1 with stack := stt, handler := st.handler, locals := locs })
              hokHp (wsrLocals _ _ hW)
              (strongLocalsRelSetVarDom f _ _ v y st1 _ ⟨hinjH, hX,
                (sptDomain_ins _ _ _ _).mpr (Or.inl rfl), hrelAll _⟩)
              (hcode1 ▸ hca) (hcode1 ▸ hci) hdst1 hneP'
            change Sc + wordRvBudget Sc Sl Sr prog Cc + wordRvBudget Sc Sl Sr (applyColour f hp)
                (setVar (f v) y { st1 with stack := stt, handler := st.handler, locals := locs }) =
              Sc + wordRvBudget Sc Sl Sr prog S0 + wordRvBudget Sc Sl Sr hp (setVar v y st1)
            rw [hbProg, hbudH]

/-- `WordAlloc.applyColour` preserves `wordRvBudget` under `noAlloc`, `noInstall`, `stackNodup`. -/
theorem wordRvBudget_applyColour :
    ∀ (prog : WordLangProgHOL (BitVec width)) (st cst : WordSemStateFiniteExact width C F)
      (f : Nat → Nat) (live : NumSet) (lt : List (NumSet × NumSet)),
      colouringOk f prog live lt →
      wordStateEqRel st cst →
      strongLocalsRel f (sptDomain (getLive prog live lt)) st.locals cst.locals →
      noAllocSubprogsHOL prog = true → noInstallSubprogsHOL prog = true →
      noAllocCode st.code → noInstallCode st.code → stackNodup st.stack →
      (evaluate prog st).1 ≠ some .error →
      wordRvBudget Sc Sl Sr (applyColour f prog) cst = wordRvBudget Sc Sl Sr prog st
  | .skip, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .move _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .inst _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .assign _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .get _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .set _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .store _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .alloc _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .storeConsts _ _ _ _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .raise _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .return _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .break _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .continue _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .tick, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .opCurrHeap _ _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .locValue _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .install _ _ _ _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .codeBufferWrite _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .dataBufferWrite _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .ffi _ _ _ _ _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .shareInst _ _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _ => by
      simp [applyColour, wordRvBudget]
  | .mustTerminate q, st, cst, f, live, lt, hc, hs, hl, hna, hni, hca, hci, hd, hne => by
      simp only [noAllocSubprogsHOL, noInstallSubprogsHOL, notCreatedSubprogsWithMemOp,
        Bool.true_and] at hna hni
      simp only [getLive] at hl
      have htd : cst.termdep = st.termdep := by unfold wordStateEqRel at hs; exact hs.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
      simp only [applyColour]
      rw [wordRvBudget, wordRvBudget, htd]
      by_cases hz : st.termdep = 0
      · simp [hz]
      · simp only [hz, ↓reduceDIte]
        have hqne : (evaluate q { st with clock := wordSemMustTerminateLimit width, termdep := st.termdep - 1 }).1 ≠ some .error := by
          rcases hq : evaluate q { st with clock := wordSemMustTerminateLimit width, termdep := st.termdep - 1 } with ⟨rq, sq⟩
          have he := evaluate_mustTerminate_run q st hz rq sq hq
          rw [he] at hne; rintro rfl; simp at hne
        have hs' : wordStateEqRel
            { st with clock := wordSemMustTerminateLimit width, termdep := st.termdep - 1 }
            { cst with clock := wordSemMustTerminateLimit width, termdep := st.termdep - 1 } := by
          unfold wordStateEqRel at hs ⊢; simp_all
        exact wordRvBudget_applyColour q _ _ f live lt hc hs' hl hna hni hca hci hd hqne
  | .seq c1 c2, st, cst, f, live, lt, hc, hs, hl, hna, hni, hca, hci, hd, hne => by
      have hna0 := hna; have hni0 := hni
      simp only [noAllocSubprogsHOL, noInstallSubprogsHOL, notCreatedSubprogsWithMemOp,
        Bool.and_eq_true] at hna hni
      simp only [getLive] at hl
      obtain ⟨p1, hp1⟩ := evaluateApplyColour c1 st cst f (getLive c2 live lt) lt ⟨hc.2.2, hs, hl⟩
      rw [← wordRvBudget_permute Sc Sl Sr (.seq c1 c2) st p1 hne hna0 hni0 hca hci hd]
      have hneP : (evaluate (.seq c1 c2) { st with permute := p1 }).1 ≠ some .error := by
        rcases he : evaluate (.seq c1 c2) st with ⟨r, s'⟩
        rw [he] at hne
        have h3 := permute_swap_lemma3 (.seq c1 c2) st p1 []
        rw [he] at h3
        obtain ⟨_, _, hrun, _⟩ := h3 ⟨hne, hca, hna0, hci, hni0, hd⟩
        rw [hrun]; exact hne
      simp only [applyColour]
      rw [wordRvBudget_seq_eq, wordRvBudget_seq_eq]
      rcases he1 : evaluate c1 { st with permute := p1 } with ⟨r1, s1⟩
      have hr1 : r1 ≠ some .error := by
        rintro rfl; rw [evaluate_seq_run c1 c2 _ _ s1 he1] at hneP; exact hneP rfl
      rw [he1] at hp1; dsimp only at hp1; rw [if_neg hr1] at hp1
      rcases hce1 : evaluate (applyColour f c1) cst with ⟨cr1, cs1⟩
      rw [hce1] at hp1; dsimp only at hp1
      obtain ⟨hres1, hs1, hl1⟩ := hp1
      subst cr1
      have hbud1 := wordRvBudget_applyColour c1 { st with permute := p1 } cst f (getLive c2 live lt) lt
        hc.2.2 hs hl hna.1 hni.1 hca hci hd (by rw [he1]; exact hr1)
      cases r1 with
      | some _ => exact hbud1
      | none =>
        have hcode1 : s1.code = st.code := by
          have := code_evaluate c1 { st with permute := p1 } hni.1 hci; rw [he1] at this; exact this
        have hd1 : stackNodup s1.stack := stackNodup_evaluate he1 hr1 hna.1 hni.1 hca hci hd
        have hne2 : (evaluate c2 s1).1 ≠ some .error := by
          rw [evaluate_seq_run c1 c2 _ none s1 he1] at hneP; simpa using hneP
        have hbud2 := wordRvBudget_applyColour c2 s1 cs1 f live lt hc.2.1 hs1 hl1 hna.2 hni.2
          (hcode1 ▸ hca) (hcode1 ▸ hci) hd1 hne2
        simp only [hbud1, hbud2]
  | .ite cmp r1 ri c1 c2, st, cst, f, live, lt, hc, hs, hl, hna, hni, hca, hci, hd, hne => by
      simp only [noAllocSubprogsHOL, noInstallSubprogsHOL, notCreatedSubprogsWithMemOp,
        Bool.and_eq_true] at hna hni
      have hm : ∀ key, sptDomain (sptUnion (getLive c1 live lt) (getLive c2 live lt)) key →
          sptDomain (getLive (.ite cmp r1 ri c1 c2) live lt) key := by
        intro key hk
        cases ri <;> simp only [getLive]
        case imm => exact (sptDomain_ins _ _ _ key).mpr (Or.inr hk)
        case reg => exact (sptDomain_ins _ _ _ key).mpr (Or.inr ((sptDomain_ins _ _ _ key).mpr (Or.inr hk)))
      have hleft : sptDomain (getLive (.ite cmp r1 ri c1 c2) live lt) r1 := by
        cases ri <;> simp only [getLive]
        case imm => exact (sptDomain_ins _ _ _ r1).mpr (Or.inl rfl)
        case reg => exact (sptDomain_ins _ _ _ r1).mpr (Or.inr ((sptDomain_ins _ _ _ r1).mpr (Or.inl rfl)))
      rw [evaluate_ite_read] at hne
      cases hx : getVar r1 st with
      | none => simp [hx] at hne
      | some x =>
        cases hy : getVarImm ri st with
        | none => simp [hx, hy] at hne
        | some y =>
          have hcx := strongLocalsRelGetVar f _ st cst r1 x ⟨hl, hleft, hx⟩
          have hcy := strongLocalsRelGetVarImm f _ st cst ri y ⟨hl, by
            cases ri <;> simp only [getLive]
            case reg => exact (sptDomain_ins _ _ _ _).mpr (Or.inl rfl), hy⟩
          simp only [hx, hy] at hne
          cases hcmp : wordSemWordCmp cmp x y with
          | none => simp [hcmp] at hne
          | some b =>
            simp only [hcmp] at hne
            simp only [applyColour]
            rw [wordRvBudget_ite_eq, wordRvBudget_ite_eq, hx, hy, hcx, hcy]
            simp only [hcmp]
            cases b with
            | false =>
              exact wordRvBudget_applyColour c2 st cst f live lt hc.2.2 hs
                (slrMono hl (fun k hk => hm k ((sptDomain_uni _ _ k).mpr (Or.inr hk))))
                hna.2 hni.2 hca hci hd hne
            | true =>
              exact wordRvBudget_applyColour c1 st cst f live lt hc.2.1 hs
                (slrMono hl (fun k hk => hm k ((sptDomain_uni _ _ k).mpr (Or.inl hk))))
                hna.1 hni.1 hca hci hd hne
  | .loop names body exitNames, st, cst, f, live, lt, hc, hs, hl, hna, hni, hca, hci, hd, hne => by
      simp only [noAllocSubprogsHOL, noInstallSubprogsHOL, notCreatedSubprogsWithMemOp,
        Bool.true_and] at hna hni
      exact wordRvBudget_applyColour_loop Sc Sl Sr names exitNames body f live lt hna hni
        (fun s' cs' h1 h2 h3 h4 h5 h6 h7 =>
          wordRvBudget_applyColour body s' cs' f names ((names, exitNames) :: lt) h1 h2 h3 hna hni h4 h5 h6 h7)
        st cst hc hs (by simpa only [getLive] using hl) hca hci hd hne
  | .call none dest args handler, st, cst, f, live, lt, _, hs, hl, hna, hni, hca, hci, hd, hne => by
      rw [← wordRvBudget_permute Sc Sl Sr (.call none dest args handler) st cst.permute hne hna hni hca hci hd]
      have hneP : (evaluate (.call none dest args handler) { st with permute := cst.permute }).1 ≠ some .error := by
        rcases he : evaluate (.call none dest args handler) st with ⟨r, s'⟩
        rw [he] at hne
        have h3 := permute_swap_lemma3 (.call none dest args handler) st cst.permute []
        rw [he] at h3
        obtain ⟨_, _, hrun, _⟩ := h3 ⟨hne, hca, hna, hci, hni, hd⟩
        rw [hrun]; exact hne
      have hcode : cst.code = st.code := by unfold wordStateEqRel at hs; exact hs.2.2.2.2.2.2.2.2.2.2.2.2.2.1
      have hss : cst.stackSize = st.stackSize := by unfold wordStateEqRel at hs; exact hs.2.2.2.2.2.2.1
      have hclk : cst.clock = st.clock := by unfold wordStateEqRel at hs; exact hs.2.2.2.2.2.2.2.2.2.2.2.2.1
      rw [evaluate_call_eq] at hneP
      cases hgv : getVars args { st with permute := cst.permute } with
      | none => simp [hgv] at hneP
      | some xv =>
        have hgv0 : getVars args st = some xv := by rwa [getVars_withPermute] at hgv
        have hgvC : getVars (args.map f) cst = some xv :=
          strongLocalsRelGetVars args xv f _ st cst ⟨hl, by
            intro k hk; simp only [getLive]; exact (sptDomain_numsetIns _ _ _).mpr (Or.inr hk), hgv0⟩
        have hbadC : wordSemBadDestArgs dest (args.map f) = wordSemBadDestArgs dest args := by
          cases dest with
          | some _ => rfl
          | none => cases args <;> simp [wordSemBadDestArgs]
        rw [applyColour.eq_def]
        dsimp only
        rw [wordRvBudget_call_eq, wordRvBudget_call_eq, hgv, hgvC, hbadC, hcode, hss]
        simp only [hgv] at hneP
        by_cases hbad : wordSemBadDestArgs dest args = true
        · simp only [hbad, ↓reduceIte]
        simp only [hbad, Bool.false_eq_true, ↓reduceIte] at hneP ⊢
        cases hfc : wordSemFindCode dest (wordSemAddRetLoc (none : Option (List Nat × WordLangCutsetsHOL × WordLangProgHOL (BitVec width) × Nat × Nat)) xv) st.code st.stackSize with
        | none => rfl
        | some triple =>
          rcases triple with ⟨args1, prog, ss⟩
          cases handler with
          | some _ => rfl
          | none =>
            simp only [hclk]
            by_cases hz : st.clock = 0
            · simp [hz]
            · simp only [hz, ↓reduceIte]
              rw [callEnv_decClock_wsr hs]
  | .call (some (n, (n1, n2), rh, l1, l2)) dest args handler, st, cst, f, live, lt,
      hok, hs, hr, hna, hni, hca, hci, hd, hne => by
      have hnaRh : noAllocSubprogsHOL rh = true := by
        cases handler <;> simp [noAllocSubprogsHOL, notCreatedSubprogsWithMemOp] at hna <;> tauto
      have hniRh : noInstallSubprogsHOL rh = true := by
        cases handler <;> simp [noInstallSubprogsHOL, notCreatedSubprogsWithMemOp] at hni <;> tauto
      have hnaH : ∀ hn hp hl1 hl2, handler = some (hn, hp, hl1, hl2) → noAllocSubprogsHOL hp = true := by
        intro hn hp hl1 hl2 hh; subst hh
        simp [noAllocSubprogsHOL, notCreatedSubprogsWithMemOp] at hna; exact hna.2
      have hniH : ∀ hn hp hl1 hl2, handler = some (hn, hp, hl1, hl2) → noInstallSubprogsHOL hp = true := by
        intro hn hp hl1 hl2 hh; subst hh
        simp [noInstallSubprogsHOL, notCreatedSubprogsWithMemOp] at hni; exact hni.2
      exact wordRvBudget_applyColour_callSome Sc Sl Sr n n1 n2 rh l1 l2 dest args handler
        st cst f live lt hok hs hr hna hni hca hci hd hne
        (fun s' cs' h1 h2 h3 h4 h5 h6 h7 =>
          wordRvBudget_applyColour rh s' cs' f live lt h1 h2 h3 hnaRh hniRh h4 h5 h6 h7)
        (fun v hp l1' l2' hh s' cs' h1 h2 h3 h4 h5 h6 h7 =>
          wordRvBudget_applyColour hp s' cs' f live lt h1 h2 h3
            (hnaH v hp l1' l2' hh) (hniH v hp l1' l2' hh) h4 h5 h6 h7)
termination_by prog _ _ _ _ _ => sizeOf prog
decreasing_by
  all_goals simp_wf
  all_goals (try subst_vars)
  all_goals (try simp only [Option.some.sizeOf_spec, Prod.mk.sizeOf_spec])
  all_goals omega

/-- `WordAlloc.wordAlloc` preserves `wordRvBudget`. -/
theorem wordRvBudget_wordAlloc (fc : Nat) (c : AsmConfigExact width) (alg : Nat)
    (prog : WordLangProgHOL (BitVec width)) (k : Nat) (col_opt : Option (Spt Nat))
    (st : WordSemStateFiniteExact width C F)
    (hesl : Compiler.Backend.WordAlloc.Proofs.evenStartingLocals st.locals)
    (hwf : wfCutsets prog)
    (hna : noAllocSubprogsHOL prog = true) (hni : noInstallSubprogsHOL prog = true)
    (hca : noAllocCode st.code) (hci : noInstallCode st.code) (hd : stackNodup st.stack)
    (hne : (evaluate prog st).1 ≠ some .error) :
    wordRvBudget Sc Sl Sr (wordAlloc fc c alg k prog col_opt) st =
      wordRvBudget Sc Sl Sr prog st := by
  have hln : ∀ x, ¬ sptDomain (.ln : NumSet) x := fun x h => by simp [sptDomain, sptLookup] at h
  have hlnimg : ∀ (f : Nat → Nat), sptDomain (.ln : NumSet) =
      (fun y => ∃ x, sptDomain (.ln : NumSet) x ∧ f x = y) := fun f => by
    funext y; apply propext
    exact ⟨fun h => absurd h (hln y), fun ⟨x, hx, _⟩ => absurd hx (hln x)⟩
  have hrefl : wordStateEqRel st st := by simp only [wordStateEqRel, and_self]
  have tail : ∀ (f : Nat → Nat) (livein flivein : NumSet),
      checkClashTree f (getClashTree prog []) .ln .ln = some (livein, flivein) →
      (∀ n, isPhyVar n = true → f n = n) →
      wordRvBudget Sc Sl Sr (applyColour f prog) st = wordRvBudget Sc Sl Sr prog st :=
    fun f livein flivein hcc hf => by
      have hco := (clashTreeColouringOk prog [] f .ln .ln livein flivein
        ⟨hwf, rfl, (fun _ h => by cases h), hlnimg f,
          (fun a _ ha => absurd ha (hln a)), hcc⟩).2.2.1
      exact wordRvBudget_applyColour Sc Sl Sr prog st st f .ln [] hco hrefl
        (strongLocals_self f st.locals _ hesl hf) hna hni hca hci hd hne
  unfold wordAlloc
  simp only []
  cases hor : oracleColourOk k col_opt (getClashTree prog []) prog (getForced c prog []) with
  | some cp =>
    cases col_opt with
    | none => simp [oracleColourOk] at hor
    | some col =>
      simp only [oracleColourOk] at hor
      split at hor
      · next h1 =>
        split at hor
        · simp only [Option.some.injEq] at hor
          simp only [Bool.and_eq_true] at h1
          obtain ⟨hev, hcc⟩ := h1
          obtain ⟨⟨livein, flivein⟩, hcc⟩ := Option.isSome_iff_exists.mp hcc
          have hevc : ∀ x v, sptLookup x col = some v → isPhyVar x = true → 2 * v = x :=
            fun x v hl hp => by
              have hm := (sptMemToAList col x v).mpr hl
              have := List.all_eq_true.mp hev (x, v) hm
              simp only [hp, ↓reduceIte, beq_iff_eq] at this
              simp only [isPhyVar, decide_eq_true_eq] at hp
              omega
          rw [← hor]
          exact tail (totalColour col) livein flivein hcc (totalColour_phys col hevc)
        · cases hor
      · cases hor
  | none =>
    obtain ⟨hs, hgh⟩ : ∃ p, getHeuristics alg fc prog = p := ⟨_, rfl⟩
    obtain ⟨spcol, livein, flivein, hsel, hcc, hdom, hsup, _⟩ :=
      selectRegAllocCorrect alg hs.2 k hs.1 (getClashTree prog []) (getForced c prog [])
        (getStackOnly prog) (getForcedInGetClashTree prog [] c)
    have hinj : ∀ a b : Nat, (fun x => 2 * x) a = (fun x => 2 * x) b → a = b := fun a b h => by
      simp only at h; omega
    have hci' := checkClashTreeInj (getClashTree prog []) (spDefault spcol) (fun x => 2 * x)
      .ln .ln .ln ⟨hinj, hlnimg _⟩
    rw [hcc] at hci'
    obtain ⟨gout, hcc2, _⟩ := hci'
    rw [← totalColourAlt] at hcc2
    have hphys : ∀ x v, sptLookup x spcol = some v → isPhyVar x = true → 2 * v = x :=
      fun x v hl hp => by
        have hd' : sptDomain spcol x := by simp [sptDomain, hl]
        have hx := (hdom x (hsup x hd')).2
        rw [if_pos hp] at hx
        have : spDefault spcol x = v := by simp only [spDefault, hl]
        rw [this] at hx
        simp only [isPhyVar, decide_eq_true_eq] at hp
        omega
    rw [hgh]; simp only [hsel]
    exact tail (totalColour spcol) livein gout hcc2 (totalColour_phys spcol hphys)

end ApplyColourBudget

end InitECandidate.Solver.RvBound
