import Flapjack.Compiler.Backend.WordAlloc.Proofs.FullSSACorrect
import Flapjack.Compiler.Backend.WordAlloc.Proofs.SSASemanticCallReturn
import Flapjack.Compiler.Backend.WordAlloc.Proofs.SSALoopSetup
import Flapjack.Compiler.Backend.WordAlloc.Proofs.SSAReconcile
import Flapjack.Compiler.Backend.WordAlloc.Proofs.SSAMapBounds
import Flapjack.Compiler.Backend.WordToWord.Proofs.CompileSingle
import Flapjack.Pancake.Proofs.WordConvs.NotCreatedTail
import InitECandidate.Solver.RvBound.WordToWordPass1
import InitECandidate.Solver.RvBound.WordToWordPass2
import InitECandidate.Solver.RvBound.WordToWordColour

/-!
# `word_to_word` RISC-V budget preservation — SSA & `compileSingle`

Proves:
1. `wordRvBudget_ssaCcTrans` & `wordRvBudget_fullSsaCcTrans`: SSA conversion
   preserves `wordRvBudget` under `noAlloc`, `noInstall`, `stackNodup`.
2. `wordRvBudget_compileSingle`: the full 10-pass `WordToWord.compileSingle`
   pipeline preserves `wordRvBudget`.
-/

namespace InitECandidate.Solver.RvBound

open Flapjack
open Flapjack.WordSemStateFiniteExact
open Flapjack.WordSemStackEq
open Flapjack.WordProps
open Flapjack.Compiler.Backend.WordAlloc
open Flapjack.Compiler.Backend.WordToWord
open Flapjack.Compiler.Encoders.Asm

/-! ## 1. Pure zero-budget SSA helper programs -/

section ZeroBudgetSSA
variable {width : Nat} [NeZero width] {C F : Type}
variable (Sc Sl Sr : Nat)

/-- Programs built solely from zero-budget statements and `.seq`. -/
def isZeroBudgetProg : WordLangProgHOL (BitVec width) → Bool
  | .skip | .move _ _ | .inst _ | .assign _ _ | .get _ _ | .set _ _ | .store _ _
  | .alloc _ _ | .storeConsts _ _ _ _ _ | .return _ _ | .break _ | .continue _
  | .tick | .opCurrHeap _ _ _ | .locValue _ _ | .install _ _ _ _ _
  | .codeBufferWrite _ _ | .dataBufferWrite _ _ | .ffi _ _ _ _ _ _ => true
  | .seq p1 p2 => isZeroBudgetProg p1 && isZeroBudgetProg p2
  | _ => false

theorem wordRvBudget_of_isZeroBudget :
    ∀ (p : WordLangProgHOL (BitVec width)) (s : WordSemStateFiniteExact width C F),
      isZeroBudgetProg p = true → wordRvBudget Sc Sl Sr p s = 0
  | .skip, _, _ | .move _ _, _, _ | .inst _, _, _ | .assign _ _, _, _
  | .get _ _, _, _ | .set _ _, _, _ | .store _ _, _, _ | .alloc _ _, _, _
  | .storeConsts _ _ _ _ _, _, _ | .return _ _, _, _ | .break _, _, _
  | .continue _, _, _ | .tick, _, _ | .opCurrHeap _ _ _, _, _ | .locValue _ _, _, _
  | .install _ _ _ _ _, _, _ | .codeBufferWrite _ _, _, _ | .dataBufferWrite _ _, _, _
  | .ffi _ _ _ _ _ _, _, _ => by simp [wordRvBudget]
  | .seq p1 p2, s, h => by
      simp only [isZeroBudgetProg, Bool.and_eq_true] at h
      rw [wordRvBudget_seq_eq, wordRvBudget_of_isZeroBudget p1 s h.1]
      cases evaluate p1 s with
      | mk r s1 =>
        cases r with
        | none => dsimp only; rw [wordRvBudget_of_isZeroBudget p2 s1 h.2]
        | some _ => rfl
  | .mustTerminate _, _, h | .ite _ _ _ _ _, _, h | .loop _ _ _, _, h
  | .raise _, _, h | .shareInst _ _ _, _, h | .call _ _ _ _, _, h => by
      simp [isZeroBudgetProg] at h

theorem wordRvBudget_seq_zero_right (p m : WordLangProgHOL (BitVec width))
    (s : WordSemStateFiniteExact width C F) (hm : isZeroBudgetProg m = true) :
    wordRvBudget Sc Sl Sr (.seq p m) s = wordRvBudget Sc Sl Sr p s := by
  rw [wordRvBudget_seq_eq]
  cases evaluate p s with
  | mk r s1 =>
    cases r with
    | none => dsimp only; rw [wordRvBudget_of_isZeroBudget Sc Sl Sr m s1 hm, Nat.add_zero]
    | some _ => rfl

theorem wordRvBudget_seq_zero_left (m p : WordLangProgHOL (BitVec width))
    (s s1 : WordSemStateFiniteExact width C F) (hm : isZeroBudgetProg m = true)
    (he : evaluate m s = (none, s1)) :
    wordRvBudget Sc Sl Sr (.seq m p) s = wordRvBudget Sc Sl Sr p s1 := by
  rw [wordRvBudget_seq_eq, he, wordRvBudget_of_isZeroBudget Sc Sl Sr m s hm]
  dsimp only; exact Nat.zero_add _

theorem isZeroBudget_listNextVarRenameMove (ssa : Spt Nat) (n : Nat) (ls : List Nat) :
    isZeroBudgetProg (width := width) (listNextVarRenameMove ssa n ls).1 = true := by
  unfold listNextVarRenameMove; rfl

theorem isZeroBudget_ssaReconcile {β : Type} (cur tgt : Spt Nat) (ns : Spt β) :
    isZeroBudgetProg (width := width) (ssaReconcile cur tgt ns) = true := by
  unfold ssaReconcile; dsimp only; split <;> rfl

theorem isZeroBudget_fakeMoves (prio : Option (Unit ⊕ Unit)) :
    ∀ (ls : List Nat) (ssaL ssaR : Spt Nat) (na : Nat),
      isZeroBudgetProg (width := width) (fakeMoves prio ls ssaL ssaR na).1 = true ∧
      isZeroBudgetProg (width := width) (fakeMoves prio ls ssaL ssaR na).2.1 = true
  | [], _, _, _ => ⟨rfl, rfl⟩
  | x :: xs, ssaL, ssaR, na => by
      have ih := isZeroBudget_fakeMoves prio xs ssaL ssaR na
      dsimp only [fakeMoves]
      rcases h : fakeMoves prio xs ssaL ssaR na with ⟨seqL, seqR, na', ssaL', ssaR'⟩
      rw [h] at ih; dsimp only at ih
      cases sptLookup x ssaL' <;> cases sptLookup x ssaR' <;>
        simp [isZeroBudgetProg, fakeMove, ih.1, ih.2]

theorem isZeroBudget_fixInconsistencies (prio : Option (Unit ⊕ Unit))
    (ssaL ssaR : Spt Nat) (na : Nat) :
    isZeroBudgetProg (width := width) (fixInconsistencies prio ssaL ssaR na).1 = true ∧
    isZeroBudgetProg (width := width) (fixInconsistencies prio ssaL ssaR na).2.1 = true := by
  unfold fixInconsistencies
  dsimp only
  rcases h1 : mergeMoves ((sptToAList (sptUnion ssaL ssaR)).map Prod.fst) ssaL ssaR na with
    ⟨lmov, rmov, na', ssaL', ssaR'⟩
  have hf := isZeroBudget_fakeMoves (width := width) prio
    ((sptToAList (sptUnion ssaL ssaR)).map Prod.fst) ssaL' ssaR' na'
  rcases h2 : fakeMoves (width := width) prio ((sptToAList (sptUnion ssaL ssaR)).map Prod.fst)
      ssaL' ssaR' na' with ⟨lseq, rseq, na'', ssaL'', ssaR''⟩
  rw [h2] at hf; dsimp only at hf
  exact ⟨by simp [isZeroBudgetProg, hf.1], by simp [isZeroBudgetProg, hf.2]⟩

theorem isZeroBudget_fakeFoldr :
    ∀ (ls : List Nat),
      isZeroBudgetProg (width := width) ((ls.map fun r => fakeMove r).foldr .seq .skip) = true
  | [] => rfl
  | _ :: ls => by
      simp only [List.map_cons, List.foldr_cons, isZeroBudgetProg, fakeMove, Bool.true_and]
      exact isZeroBudget_fakeFoldr ls

theorem isZeroBudget_loopSetup (names exits : Spt Unit) (ssa : Spt Nat) (na : Nat) :
    isZeroBudgetProg (width := width) (loopSetup names exits ssa na).1 = true := by
  unfold loopSetup
  simp only [isZeroBudgetProg, Bool.and_eq_true]
  exact ⟨isZeroBudget_fakeFoldr _, isZeroBudget_listNextVarRenameMove _ _ _⟩

theorem isZeroBudget_ssaCcTransInst (i : WordLangInst (BitVec width)) (ssa : Spt Nat) (na : Nat) :
    isZeroBudgetProg (width := width) (ssaCcTransInst i ssa na).1 = true := by
  cases i with
  | skip => rfl
  | const _ _ => rfl
  | arith a =>
    cases a with
    | binop _ _ _ ri => cases ri <;> rfl
    | shift _ _ _ ri => cases ri <;> rfl
    | div _ _ _ | addCarry _ _ _ _ | addOverflow _ _ _ _ | subOverflow _ _ _ _
    | longMul _ _ _ _ | longDiv _ _ _ _ _ => rfl
  | mem op _ a => cases op <;> cases a <;> rfl

theorem isZeroBudget_setupSSA (count limit : Nat) (prog : WordLangProgHOL (BitVec width)) :
    isZeroBudgetProg (width := width) (setupSSA (outputWidth := width) count limit prog).1 = true := by
  unfold setupSSA; rfl

end ZeroBudgetSSA

/-! ## 2. `WordAlloc.ssaCcTrans` & `WordAlloc.fullSsaCcTrans` -/

section SSABudget
variable {width : Nat} [NeZero width] {C F : Type}
variable (Sc Sl Sr : Nat)

private theorem wordRvBudget_ssaCcTrans_loop (names exits : Spt Unit)
    (body output : WordLangProgHOL (BitVec width)) (refreshed mapOut : Spt Nat)
    (nextRefreshed nextOut : Nat) (tables : List (Spt Nat × Spt Unit × Spt Unit))
    (hcomp : ssaCcTrans body (sptInter refreshed names) nextRefreshed
      ((refreshed, names, exits) :: tables) = (output, mapOut, nextOut))
    (hvalid : ssaMapOK nextRefreshed refreshed) (halloc : isAllocVar nextRefreshed)
    (hbodyVars : everyVarHOL (fun key => decide (key < nextRefreshed)) body = true)
    (hinj : ∀ x y, sptDomain names x → sptDomain names y →
      optionLookup refreshed x = optionLookup refreshed y → x = y)
    (hmapped : ∀ key, sptDomain names key → sptDomain refreshed key)
    (hnb : ∀ key, sptDomain names key → key < nextRefreshed)
    (htab : ltOK ((refreshed, names, exits) :: tables))
    (hna : noAllocSubprogsHOL body = true) (hni : noInstallSubprogsHOL body = true)
    (ihBody : ∀ (st ct : WordSemStateFiniteExact width C F),
      Flapjack.WordAlloc.wordStateEqRel st ct →
      ssaLocalsRel nextRefreshed (sptInter refreshed names) st.locals ct.locals →
      noAllocCode st.code → noInstallCode st.code → stackNodup st.stack →
      (evaluate body st).1 ≠ some .error →
      wordRvBudget Sc Sl Sr output ct = wordRvBudget Sc Sl Sr body st) :
    let finalBody : WordLangProgHOL (BitVec width) := match ssaReconcile mapOut refreshed names with
      | .skip => output | moves => .seq output moves
    let targetLoop : WordLangProgHOL (BitVec width) :=
      .loop (Flapjack.WordAlloc.applyNummapKey (optionLookup refreshed) names) finalBody
        (Flapjack.WordAlloc.applyNummapKey (optionLookup refreshed) exits)
    ∀ (source target : WordSemStateFiniteExact width C F),
      Flapjack.WordAlloc.wordStateEqRel source target →
      Flapjack.WordAlloc.strongLocalsRel (optionLookup refreshed) (sptDomain names)
        source.locals target.locals →
      noAllocCode source.code → noInstallCode source.code → stackNodup source.stack →
      (evaluate (.loop names body exits) source).1 ≠ some .error →
      wordRvBudget Sc Sl Sr targetLoop target =
        wordRvBudget Sc Sl Sr (.loop names body exits) source := by
  intro finalBody targetLoop source
  induction hcl : (source.termdep, source.clock) using
      (Prod.lex Nat.lt_wfRel Nat.lt_wfRel).wf.induction generalizing source with
  | _ mm ih =>
  subst hcl
  intro target hframe hstrong hca hci hd hne
  have hnaL : noAllocSubprogsHOL (.loop names body exits) = true := hna
  have hniL : noInstallSubprogsHOL (.loop names body exits) = true := hni
  have hht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
  cases hcut : cutState (names, .ln) source with
  | none => rw [hht, hcut] at hne; exact absurd rfl hne
  | some entry =>
    have ⟨senv, hce, hentryEq⟩ : ∃ senv, wordSemCutEnv (names, .ln) source.locals = some senv ∧
        entry = { source with locals := senv } := by
      unfold cutState at hcut; cases h : wordSemCutEnv (names, .ln) source.locals with
      | none => simp [h] at hcut
      | some e => simp [h] at hcut; exact ⟨e, rfl, hcut.symm⟩
    subst hentryEq
    have emptyLn : ∀ key, ¬ sptDomain (Spt.ln : Spt Unit) key := fun _ h => by simp [sptDomain] at h
    have jointInj : ∀ x y, (sptDomain names x ∨ sptDomain (Spt.ln : Spt Unit) x) →
        (sptDomain names y ∨ sptDomain (Spt.ln : Spt Unit) y) →
        optionLookup refreshed x = optionLookup refreshed y → x = y := fun x y hx hy =>
      hinj x y (hx.resolve_right (emptyLn x)) (hy.resolve_right (emptyLn y))
    have jointStrong : Flapjack.WordAlloc.strongLocalsRel (optionLookup refreshed)
        (fun k => sptDomain names k ∨ sptDomain (Spt.ln : Spt Unit) k) source.locals target.locals :=
      fun k v hk => hstrong k v ⟨hk.1.resolve_right (emptyLn k), hk.2⟩
    obtain ⟨tenv, hceT, hImg, hRelCut, _, hDomCut⟩ :=
      Flapjack.WordAlloc.cutEnvLemma names .ln source.locals target.locals senv (optionLookup refreshed)
        ⟨jointInj, hce, jointStrong⟩
    have hceT' : wordSemCutEnv (Flapjack.WordAlloc.applyNummapKey (optionLookup refreshed) names, .ln)
        target.locals = some tenv := by
      simpa [Flapjack.WordAlloc.applyNummapsKey, Flapjack.WordAlloc.applyNummapKey, sptFromAList] using hceT
    have hcutT : cutState (Flapjack.WordAlloc.applyNummapKey (optionLookup refreshed) names, .ln) target =
        some { target with locals := tenv } := by simp [cutState, hceT']
    have hDomSenv : sptDomain senv = sptDomain names := by
      funext k; exact (congrFun hDomCut k).trans (propext (or_iff_left (emptyLn k)))
    have hCutRel : Flapjack.WordAlloc.strongLocalsRel (optionLookup refreshed) (sptDomain names) senv tenv :=
      fun k v hk => hRelCut k v ⟨Or.inl hk.1, hk.2⟩
    have hSsaBody : ssaLocalsRel nextRefreshed (sptInter refreshed names) senv tenv :=
      returningCutSSA nextRefreshed refreshed names senv tenv hmapped hDomSenv hCutRel hnb
    have hFrameEntry : Flapjack.WordAlloc.wordStateEqRel { source with locals := senv } { target with locals := tenv } :=
      hframe
    obtain ⟨p, hp⟩ := ssaCcTransCorrect body { source with locals := senv } { target with locals := tenv }
      (sptInter refreshed names) nextRefreshed ((refreshed, names, exits) :: tables)
      ⟨hFrameEntry, hSsaBody, halloc, hbodyVars, ssaMapOKInter nextRefreshed refreshed names hvalid, htab⟩
    -- Switch `source` to `{ source with permute := p }`
    rw [← wordRvBudget_permute Sc Sl Sr (.loop names body exits) source p hne hnaL hniL hca hci hd]
    have hneP : (evaluate (.loop names body exits) { source with permute := p }).1 ≠ some .error := by
      rcases he : evaluate (.loop names body exits) source with ⟨r, s'⟩
      rw [he] at hne
      have h3 := permute_swap_lemma3 (.loop names body exits) source p []
      rw [he] at h3
      obtain ⟨_, _, hrun, _⟩ := h3 ⟨hne, hca, hnaL, hci, hniL, hd⟩
      rw [hrun]; exact hne
    have hcutp : cutState (names, .ln) { source with permute := p } =
        some { source with locals := senv, permute := p } := by
      rw [cutState_withPermute, hcut]; rfl
    dsimp only [targetLoop]
    rw [wordRvBudget, wordRvBudget, hcutT, hcutp]
    simp only [fix_clock_evaluate]
    rcases hb : evaluate body { source with locals := senv, permute := p } with ⟨r1, out⟩
    rw [hht, hcutp] at hneP
    simp only [fix_clock_evaluate, hb] at hneP
    have hr1 : r1 ≠ some .error := by rintro rfl; simp [wordSemContLoop, wordSemExitLoop] at hneP
    have hstPEq : ({ { source with locals := senv } with permute := p } : WordSemStateFiniteExact width C F) =
        { source with locals := senv, permute := p } := rfl
    rw [hstPEq, hb] at hp; dsimp only at hp; rw [if_neg hr1, hcomp] at hp
    rcases hcb : evaluate output { target with locals := tenv } with ⟨cr1, cout⟩
    rw [hcb] at hp; dsimp only at hp
    obtain ⟨hres, hsout, hlocOut⟩ := hp
    subst cr1
    -- Budget of `finalBody` equals budget of `output` (backMoves is zero-budget)
    have hbudFinal : wordRvBudget Sc Sl Sr finalBody { target with locals := tenv } =
        wordRvBudget Sc Sl Sr output { target with locals := tenv } := by
      dsimp only [finalBody]
      have hzb := isZeroBudget_ssaReconcile (width := width) mapOut refreshed names
      cases hm : ssaReconcile (width := width) mapOut refreshed names with
      | skip => rfl
      | _ => rw [hm] at hzb; exact wordRvBudget_seq_zero_right Sc Sl Sr output _ _ hzb
    have hbud1 := ihBody { source with locals := senv, permute := p } { target with locals := tenv }
      hFrameEntry hSsaBody hca hci hd (by rw [hb]; exact hr1)
    -- Evaluate `finalBody`
    have hbodyProps := ssaCcTransProps body (sptInter refreshed names) nextRefreshed
      ((refreshed, names, exits) :: tables) output mapOut nextOut hcomp
      ⟨ssaMapOKInter nextRefreshed refreshed names hvalid, halloc⟩
    by_cases hcont : wordSemContLoop r1 = true
    · rcases r1 with _ | v
      · -- `r1 = none`: `finalBody` runs `backMoves` (`ssaReconcile`) after `output`
        obtain ⟨cout', hrecEval, hrecFrame, hrecStrong⟩ :=
          evaluateSSAReconcile nextOut mapOut refreshed names out.locals cout ⟨hlocOut, hinj⟩
        have hfinalEval : evaluate finalBody { target with locals := tenv } = (none, cout') := by
          dsimp only [finalBody]
          cases hm : ssaReconcile (width := width) mapOut refreshed names with
          | skip =>
            rw [hm, (evaluate_def_rebound (width := width) (C := C) (F := F)).1] at hrecEval
            simp only [Prod.mk.injEq] at hrecEval
            rw [← hrecEval.2]; exact hcb
          | _ =>
            rw [evaluate_seq_eq, hcb]; rw [hm] at hrecEval; exact hrecEval
        rw [hfinalEval, hbudFinal, hbud1]
        simp only [hcont, ↓reduceIte] at hneP ⊢
        have hframe' : Flapjack.WordAlloc.wordStateEqRel out cout' :=
          wordStateEqRel_trans hsout hrecFrame
        have hclkEq : cout'.clock = out.clock := Flapjack.WordAlloc.wsrClock hframe'
        by_cases hz : out.clock = 0
        · simp [hz, hclkEq]
        · have hcz : cout'.clock ≠ 0 := by rw [hclkEq]; exact hz
          simp only [hz, hcz, ↓reduceDIte, wordSemSTOP] at hneP ⊢
          have hclk1 := evaluate_clock body { source with locals := senv, permute := p } none out hb
          have hcode1 : out.code = source.code := by
            have := code_evaluate body { source with locals := senv, permute := p } hni hci
            rw [hb] at this; exact this
          have hd1 : stackNodup (decClock out).stack := by
            show stackNodup out.stack; exact stackNodup_evaluate hb hr1 hna hni hca hci hd
          have hlt : Prod.Lex (· < ·) (· < ·) ((decClock out).termdep, (decClock out).clock)
              (source.termdep, source.clock) := by
            rw [show (decClock out).termdep = source.termdep by simp [decClock]; exact hclk1.2]
            have h1 := hclk1.1; dsimp only at h1
            exact Prod.Lex.right _ (by simp [decClock]; omega)
          have hrec := ih _ hlt (decClock out) rfl (decClock cout')
            (Flapjack.WordAlloc.wsrDecClock hframe') hrecStrong
            (by show noAllocCode out.code; rw [hcode1]; exact hca)
            (by show noInstallCode out.code; rw [hcode1]; exact hci) hd1 hneP
          dsimp only [targetLoop] at hrec
          rw [hrec]
      · cases v with
        | «continue» k =>
          cases k with
          | succ _ => simp [wordSemContLoop] at hcont
          | zero =>
            have hfinalEval : evaluate finalBody { target with locals := tenv } = (some (.continue 0), cout) := by
              dsimp only [finalBody]
              cases ssaReconcile (width := width) mapOut refreshed names <;>
                simp [evaluate_seq_eq, hcb]
            rw [hfinalEval, hbudFinal, hbud1]
            simp only [hcont, ↓reduceIte] at hneP ⊢
            have hclkEq : cout.clock = out.clock := Flapjack.WordAlloc.wsrClock hsout
            by_cases hz : out.clock = 0
            · simp [hz, hclkEq]
            · have hcz : cout.clock ≠ 0 := by rw [hclkEq]; exact hz
              simp only [hz, hcz, ↓reduceDIte, wordSemSTOP] at hneP ⊢
              have hclk1 := evaluate_clock body { source with locals := senv, permute := p }
                (some (.continue 0)) out hb
              have hcode1 : out.code = source.code := by
                have := code_evaluate body { source with locals := senv, permute := p } hni hci
                rw [hb] at this; exact this
              have hd1 : stackNodup (decClock out).stack := by
                show stackNodup out.stack; exact stackNodup_evaluate hb hr1 hna hni hca hci hd
              have hlt : Prod.Lex (· < ·) (· < ·) ((decClock out).termdep, (decClock out).clock)
                  (source.termdep, source.clock) := by
                rw [show (decClock out).termdep = source.termdep by simp [decClock]; exact hclk1.2]
                have h1 := hclk1.1; dsimp only at h1
                exact Prod.Lex.right _ (by simp [decClock]; omega)
              have hrec := ih _ hlt (decClock out) rfl (decClock cout)
                (Flapjack.WordAlloc.wsrDecClock hsout) (by simpa [decClock] using hlocOut)
                (by show noAllocCode out.code; rw [hcode1]; exact hca)
                (by show noInstallCode out.code; rw [hcode1]; exact hci) hd1 hneP
              dsimp only [targetLoop] at hrec
              rw [hrec]
        | _ => simp [wordSemContLoop] at hcont
    · have hfinalEval : evaluate finalBody { target with locals := tenv } = (r1, cout) := by
        rcases r1 with _ | v
        · simp [wordSemContLoop] at hcont
        · dsimp only [finalBody]
          cases ssaReconcile (width := width) mapOut refreshed names <;>
            simp [evaluate_seq_eq, hcb]
      rw [hfinalEval, hbudFinal, hbud1]
      simp [hcont]

set_option maxHeartbeats 600000 in
private theorem wordRvBudget_ssaCcTrans_callSome (returns : List Nat)
    (firstNames secondNames : Spt Unit) (body : WordLangProgHOL (BitVec width))
    (l1 l2 : Nat) (dest : Option Nat) (args : List Nat)
    (handler : Option (Nat × WordLangProgHOL (BitVec width) × Nat × Nat))
    (source target : WordSemStateFiniteExact width C F) (ssa : Spt Nat) (next : Nat)
    (tables : List (Spt Nat × Spt Unit × Spt Unit))
    (hframe : Flapjack.WordAlloc.wordStateEqRel source target)
    (hrel : ssaLocalsRel next ssa source.locals target.locals)
    (halloc : isAllocVar next)
    (hvars : everyVarHOL (fun key => decide (key < next))
      (.call (some (returns, (firstNames, secondNames), body, l1, l2)) dest args handler) = true)
    (hvalid : ssaMapOK next ssa) (htab : ltOK tables)
    (hna : noAllocSubprogsHOL (.call (some (returns, (firstNames, secondNames), body, l1, l2)) dest args handler) = true)
    (hni : noInstallSubprogsHOL (.call (some (returns, (firstNames, secondNames), body, l1, l2)) dest args handler) = true)
    (hca : noAllocCode source.code) (hci : noInstallCode source.code) (hd : stackNodup source.stack)
    (hne : (evaluate (.call (some (returns, (firstNames, secondNames), body, l1, l2)) dest args handler) source).1 ≠ some .error)
    (ihBody : ∀ (st ct : WordSemStateFiniteExact width C F) (map : Spt Nat) (na : Nat),
      Flapjack.WordAlloc.wordStateEqRel st ct → ssaLocalsRel na map st.locals ct.locals →
      isAllocVar na → everyVarHOL (fun k => decide (k < na)) body = true →
      ssaMapOK na map → noAllocCode st.code → noInstallCode st.code → stackNodup st.stack →
      (evaluate body st).1 ≠ some .error →
      wordRvBudget Sc Sl Sr (ssaCcTrans body map na tables).1 ct = wordRvBudget Sc Sl Sr body st)
    (ihHandler : ∀ (v : Nat) (hp : WordLangProgHOL (BitVec width)) (hl1 hl2 : Nat),
      handler = some (v, hp, hl1, hl2) →
      ∀ (st ct : WordSemStateFiniteExact width C F) (map : Spt Nat) (na : Nat),
      Flapjack.WordAlloc.wordStateEqRel st ct → ssaLocalsRel na map st.locals ct.locals →
      isAllocVar na → everyVarHOL (fun k => decide (k < na)) hp = true →
      ssaMapOK na map → noAllocCode st.code → noInstallCode st.code → stackNodup st.stack →
      (evaluate hp st).1 ≠ some .error →
      wordRvBudget Sc Sl Sr (ssaCcTrans hp map na tables).1 ct = wordRvBudget Sc Sl Sr hp st) :
    wordRvBudget Sc Sl Sr
      (ssaCcTrans (.call (some (returns, (firstNames, secondNames), body, l1, l2)) dest args handler)
        ssa next tables).1 target =
      wordRvBudget Sc Sl Sr
        (.call (some (returns, (firstNames, secondNames), body, l1, l2)) dest args handler) source := by
  have hne0 := hne
  rw [evaluate_call_eq] at hne0
  cases hread : getVars args source with
  | none => simp [hread] at hne0
  | some values =>
    simp only [hread] at hne0
    by_cases hbad : wordSemBadDestArgs dest args = true
    · simp [hbad] at hne0
    simp only [hbad, Bool.false_eq_true, ↓reduceIte, wordSemAddRetLoc] at hne0
    cases hfound : wordSemFindCode dest (.loc l1 l2 :: values) source.code source.stackSize with
    | none => simp [hfound] at hne0
    | some triple =>
      rcases triple with ⟨calleeArgs, callee, size⟩
      simp only [hfound] at hne0
      by_cases hbadCut : sptDomainEmpty firstNames ∨ ¬ returns.Nodup
      · simp [hbadCut] at hne0
      simp only [hbadCut, ↓reduceIte] at hne0
      cases hcut : wordSemCutEnvs (firstNames, secondNames) source.locals with
      | none => simp [hcut] at hne0
      | some pair =>
        rcases pair with ⟨first, second⟩
        simp only [hcut] at hne0
        let names := sptUnion firstNames secondNames
        let nameList := (sptToAList names).map Prod.fst
        have prep := returningPrepareArguments source target ssa next args values firstNames secondNames
          first second hcut hread hrel halloc hvalid hframe
        rcases hstackProd : listNextVarRenameMove (width := width) ssa (next + 2) nameList with
          ⟨stackMove, fresh, counter⟩
        rw [hstackProd] at prep; dsimp only at prep
        rcases hstackRun : evaluate stackMove target with ⟨firstRes, refreshed⟩
        rw [hstackRun] at prep; dsimp only at prep
        obtain ⟨hnorm, hargRun, hargRead, hnewRel, hnewFrame, targetFirst, targetSecond, htargetCut,
          htargetFirstDom, htargetSecondDom, hfirstVals, hsecondVals, hfirstInj, hsecondInj,
          hfirstDom, hsecondDom⟩ := prep
        subst firstRes
        let renamedArgs := args.map (optionLookup ssa)
        let convArgs := (List.range renamedArgs.length).map (fun idx => 2 * (idx + 1))
        let prepared := setVars convArgs values refreshed
        let registers := (List.range returns.length).map (fun idx => 2 * (idx + 1))
        let targetNames := Flapjack.WordAlloc.applyNummapsKey (optionLookup fresh) (firstNames, secondNames)
        rcases hmoveProd : listNextVarRenameMove (width := width) (sptInter fresh names)
            (counter + 2) nameList with ⟨retMove, moveMap, moveNext⟩
        rcases hrenProd : listNextVarRename returns moveMap moveNext with ⟨renamed, retMap, retNext⟩
        rcases hbodyProd : ssaCcTrans body retMap retNext tables with ⟨compiled, leftMap, leftNext⟩
        let retBody : WordLangProgHOL (BitVec width) :=
          .seq retMove (.seq (.move 1 (renamed.zip registers)) compiled)
        have hprops := listNextVarRenameMoveProps2 nameList ssa next stackMove fresh counter
          hstackProd ⟨Or.inl halloc, hvalid⟩
        have hmoveProps := listNextVarRenameMoveProps nameList (sptInter fresh names) (counter + 2)
          retMove moveMap moveNext hmoveProd
          ⟨Or.inl (isStackVarFlip counter (hprops.2.1 halloc)),
            ssaMapOKMore counter _ (counter + 2) ⟨ssaMapOKInter counter fresh names hprops.2.2.2, by omega⟩⟩
        have hmoveAlloc := hmoveProps.2.1 (isStackVarFlip counter (hprops.2.1 halloc))
        have hretProps := listNextVarRenameProps returns moveMap moveNext renamed retMap retNext
          hrenProd ⟨Or.inl hmoveAlloc, hmoveProps.2.2.2⟩
        have hbodyProps := ssaCcTransProps body retMap retNext tables compiled leftMap leftNext hbodyProd
          ⟨hretProps.2.2.2, hretProps.2.1 hmoveAlloc⟩
        have hmapped : ∀ key, sptDomain names key → sptDomain fresh key := by
          have hsub := cutEnvsDomainSubset firstNames secondNames source.locals (first, second) hcut
          intro key hmem; rw [sptDomain_sptUnion] at hmem
          obtain ⟨val, hlu⟩ := (sptMem_iff_lookup key source.locals).mp (hmem.elim (hsub.1 key) (hsub.2 key))
          exact (hnewRel.2 key val hlu).1
        have hinj : ∀ a b, (sptDomain first a ∨ sptDomain second a) →
            (sptDomain first b ∨ sptDomain second b) →
            optionLookup fresh a = optionLookup fresh b → a = b := by
          intro a b ha hb heq
          have ha' : sptDomain names a := by rw [sptDomain_sptUnion]; simpa [hfirstDom, hsecondDom] using ha
          have hb' : sptDomain names b := by rw [sptDomain_sptUnion]; simpa [hfirstDom, hsecondDom] using hb
          exact listNextVarRenameMoveDistinct ssa (next + 2) nameList stackMove fresh counter a b
            ⟨hstackProd, sptAllDistinctMapFstToAList _, (sptMemMapFstToAList _ a).mpr ha',
              (sptMemMapFstToAList _ b).mpr hb', heq⟩
        have htargetGood : ¬ (sptDomainEmpty targetNames.1 ∨ ¬ registers.Nodup) := by
          refine not_or.mpr ⟨?_, not_not.mpr ?_⟩
          · change ¬ sptDomainEmpty (Flapjack.WordAlloc.applyNummapKey (optionLookup fresh) firstNames)
            intro hemp; apply (not_or.mp hbadCut).1; intro k hk
            apply hemp (optionLookup fresh k)
            change sptDomain (Flapjack.WordAlloc.applyNummapKey (optionLookup fresh) firstNames) (optionLookup fresh k)
            rw [Flapjack.WordAlloc.applyNummapKeyDomain]; exact ⟨k, hk, rfl⟩
          · apply List.Nodup.map _ List.nodup_range; intro x y h; change 2 * (x + 1) = 2 * (y + 1) at h; omega
        have htargetBad : ¬ wordSemBadDestArgs dest convArgs = true := by
          have : wordSemBadDestArgs dest convArgs = wordSemBadDestArgs dest args := by
            cases args <;> simp [convArgs, renamedArgs, wordSemBadDestArgs]
          rw [this]; exact hbad
        have hprepFrame : Flapjack.WordAlloc.wordStateEqRel source prepared := by
          simpa [prepared, convArgs, renamedArgs] using hnewFrame
        have hprepRead : getVars convArgs prepared = some values := by
          simpa [prepared, convArgs, renamedArgs] using hargRead
        have hprepCut : wordSemCutEnvs targetNames prepared.locals = some (targetFirst, targetSecond) := by
          simpa [prepared, convArgs, renamedArgs, targetNames] using htargetCut
        have hfields := hprepFrame
        rcases hfields with ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, h11, h12, h13, h14, h15, h16, h17, h18, h19, h20, h21⟩
        have htargetFound : wordSemFindCode dest (.loc l1 l2 :: values) prepared.code prepared.stackSize =
            some (calleeArgs, callee, size) := by rw [h14, h7]; exact hfound
        have hfirstImg : sptDomain targetFirst = (fun k => ∃ m, sptDomain first m ∧ optionLookup fresh m = k) := by
          rw [hfirstDom]; exact htargetFirstDom
        have hsecondImg : sptDomain targetSecond = (fun k => ∃ m, sptDomain second m ∧ optionLookup fresh m = k) := by
          rw [hsecondDom]; exact htargetSecondDom
        have hfirstRel : Flapjack.WordAlloc.strongLocalsRel (optionLookup fresh) (sptDomain first) first targetFirst := by
          rw [hfirstDom]; exact hfirstVals
        have hsecondRel : Flapjack.WordAlloc.strongLocalsRel (optionLookup fresh) (sptDomain second) second targetSecond := by
          rw [hsecondDom]; exact hsecondVals
        have hcutBounds : ∀ k, sptDomain names k → k < counter := by
          have hcv : (∀ k ∈ (sptToAList firstNames).map Prod.fst, k < next) ∧
              (∀ k ∈ (sptToAList secondNames).map Prod.fst, k < next) := by
            cases handler <;> simp only [everyVarHOL, everyNameHOL, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at hvars
            · exact hvars.2.1.1.2
            · exact hvars.2.1.1.2
          intro k hk; rw [sptDomain_sptUnion] at hk
          have hb := hk.elim (fun h => hcv.1 k ((sptMemMapFstToAList _ k).mpr h))
            (fun h => hcv.2 k ((sptMemMapFstToAList _ k).mpr h))
          omega
        have hretBounds : ∀ k ∈ returns, k < counter := by
          have hrv : ∀ k ∈ returns, k < next := by
            cases handler <;> simp only [everyVarHOL, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at hvars
            · exact hvars.2.1.1.1
            · exact hvars.2.1.1.1
          intro k hk; have := hrv k hk; omega
        have hbodyBounds : everyVarHOL (fun k => decide (k < counter)) body = true := by
          have hold : everyVarHOL (fun k => decide (k < next)) body = true := by
            cases handler <;> simp only [everyVarHOL, Bool.and_eq_true] at hvars
            · exact hvars.2.1.2
            · exact hvars.2.1.2
          exact Flapjack.everyVarMono _ body _ ⟨fun k hk => by simp only [decide_eq_true_eq] at hk ⊢; omega, hold⟩
        have hstackMoveZb : isZeroBudgetProg stackMove = true := by
          have := isZeroBudget_listNextVarRenameMove (width := width) ssa (next + 2) nameList
          rwa [hstackProd] at this
        have hretMoveZb : isZeroBudgetProg retMove = true := by
          have := isZeroBudget_listNextVarRenameMove (width := width) (sptInter fresh names) (counter + 2) nameList
          rwa [hmoveProd] at this
        have hnaP : noAllocSubprogsHOL callee = true :=
          noAllocFindCode source.code dest _ _ _ callee _ ⟨by simpa [wordSemAddRetLoc] using hfound, hca⟩
        have hniP : noInstallSubprogsHOL callee = true :=
          noInstallFindCode source.code dest _ _ _ callee _ ⟨hci, by simpa [wordSemAddRetLoc] using hfound⟩
        -- Helper for returning-call result continuation budget
        have hretContBud : ∀ (retCons : WordLangProgHOL (BitVec width)),
            isZeroBudgetProg retCons = true →
            ∀ (popped targetPopped : WordSemStateFiniteExact width C F) (ys : List (WordLocW width)),
              Flapjack.WordAlloc.wordStateEqRel popped targetPopped →
              sptDomain popped.locals = sptDomain names →
              Flapjack.WordAlloc.strongLocalsRel (optionLookup fresh) (sptDomain names)
                popped.locals targetPopped.locals →
              returns.length = ys.length →
              noAllocCode popped.code → noInstallCode popped.code → stackNodup popped.stack →
              (evaluate body (setVars returns ys popped)).1 ≠ some .error →
              wordRvBudget Sc Sl Sr (.seq retBody retCons) (setVars registers ys targetPopped) =
                wordRvBudget Sc Sl Sr body (setVars returns ys popped) ∧
              wordRvBudget Sc Sl Sr retBody (setVars registers ys targetPopped) =
                wordRvBudget Sc Sl Sr body (setVars returns ys popped) := by
          intro retCons hrcZb popped targetPopped ys hpf hpd hps hlen hpca hpci hpdn hpne
          rw [wordRvBudget_seq_zero_right Sc Sl Sr retBody retCons _ hrcZb, and_self]
          have hcutSsa := returningCutSSA counter fresh names popped.locals targetPopped.locals
            hmapped hpd hps hcutBounds
          have hnonphy : ¬ isPhyVar (counter + 2) :=
            ((conventionPartitions _).2.2.mp (isStackVarFlip counter (hprops.2.1 halloc))).1
          have hrest := returningRestoreRegistersRead popped targetPopped fresh names counter
            returns.length ys hcutSsa hprops.2.2.2 hpd hlen.symm hnonphy hpf
          rw [hmoveProd] at hrest; dsimp only at hrest
          rcases hrmRun : evaluate retMove (setVars registers ys targetPopped) with ⟨rmRes, rmSt⟩
          rw [hrmRun] at hrest; dsimp only at hrest
          obtain ⟨rfl, hrmRel, hrmFrame, hrmRead⟩ := hrest
          have hnonphyM : ¬ isPhyVar moveNext := ((conventionPartitions _).2.2.mp hmoveAlloc).1
          have hretBoundsM : ∀ k ∈ returns, k < moveNext := fun k hk => by have := hretBounds k hk; omega
          have hbind := returningBindResults popped rmSt moveMap moveNext returns ys hrmRel
            hmoveProps.2.2.2 hnonphyM hretBoundsM (not_not.mp (not_or.mp hbadCut).2) hlen hrmRead hrmFrame
          rw [hrenProd] at hbind; dsimp only at hbind
          obtain ⟨hbindRun, hbindRel, hbindFrame⟩ := hbind
          dsimp only [retBody]
          rw [wordRvBudget_seq_zero_left Sc Sl Sr retMove _ _ rmSt hretMoveZb hrmRun]
          rw [wordRvBudget_seq_zero_left Sc Sl Sr (.move 1 (renamed.zip registers)) compiled rmSt _ rfl hbindRun]
          have hbodyB2 : everyVarHOL (fun k => decide (k < retNext)) body = true :=
            Flapjack.everyVarMono _ body _ ⟨fun k hk => by simp only [decide_eq_true_eq] at hk ⊢; omega, hbodyBounds⟩
          have hbud := ihBody (setVars returns ys popped) (setVars renamed ys rmSt) retMap retNext
            hbindFrame hbindRel (hretProps.2.1 hmoveAlloc) hbodyB2 hretProps.2.2.2 hpca hpci hpdn hpne
          rwa [hbodyProd] at hbud
        -- Split on `handler`
        cases handler with
        | none =>
          have hcompW : (ssaCcTrans (.call (some (returns, (firstNames, secondNames), body, l1, l2)) dest args none)
              ssa next tables).1 =
              .seq stackMove (.seq (.move 1 (convArgs.zip renamedArgs))
                (.call (some (registers, targetNames, retBody, l1, l2)) dest convArgs none)) := by
            simp only [ssaCcTrans, names, nameList, hstackProd, hmoveProd, hrenProd, hbodyProd]
            rfl
          rw [hcompW]
          rw [wordRvBudget_seq_zero_left Sc Sl Sr stackMove _ target refreshed hstackMoveZb hstackRun]
          rw [wordRvBudget_seq_zero_left Sc Sl Sr (.move 1 (convArgs.zip renamedArgs)) _ refreshed prepared rfl hargRun]
          obtain ⟨rootPerm, hroots, hstackVals⟩ := Flapjack.WordAlloc.pushEnvSValEq
            (decClock source) (decClock prepared) second first targetSecond targetFirst
            (optionLookup fresh) none none (wordSemEnvToList targetSecond prepared.permute).2
            ⟨h12.symm, h4.symm, h3.symm, hsecondImg, hsecondInj, hfirstImg, hfirstInj, hsecondRel, rfl⟩
          rcases htRoot : wordSemEnvToList targetSecond prepared.permute with ⟨targetRoots, targetPerm⟩
          rcases hsRoot : wordSemEnvToList second rootPerm with ⟨sourceRoots, sourcePerm⟩
          have hrf := hroots; simp only [decClock] at hrf; rw [htRoot, hsRoot] at hrf; dsimp only at hrf
          have hpermEq : (wordSemEnvToList second rootPerm).2 = (wordSemEnvToList targetSecond prepared.permute).2 := by
            rw [hsRoot, htRoot]; exact hrf.1
          have hSwap := Flapjack.WordAlloc.calleeSwap hprepFrame first second targetFirst targetSecond
            none none rfl rootPerm hpermEq hstackVals calleeArgs size
          -- Switch `source` to `{ source with permute := rootPerm }`
          rw [← wordRvBudget_permute Sc Sl Sr
            (.call (some (returns, (firstNames, secondNames), body, l1, l2)) dest args none)
            source rootPerm hne hna hni hca hci hd]
          have hneP : (evaluate (.call (some (returns, (firstNames, secondNames), body, l1, l2)) dest args none)
              { source with permute := rootPerm }).1 ≠ some .error := by
            rcases he : evaluate (.call (some (returns, (firstNames, secondNames), body, l1, l2)) dest args none) source with ⟨r, s'⟩
            rw [he] at hne
            have h3 := permute_swap_lemma3 (.call (some (returns, (firstNames, secondNames), body, l1, l2)) dest args none)
              source rootPerm []
            rw [he] at h3
            obtain ⟨_, _, hrun, _⟩ := h3 ⟨hne, hca, hna, hci, hni, hd⟩
            rw [hrun]; exact hne
          rw [wordRvBudget_call_eq, wordRvBudget_call_eq]
          have hreadP : getVars args { source with permute := rootPerm } = some values := by
            rw [getVars_withPermute]; exact hread
          rw [hprepRead, hreadP]
          simp only [htargetBad, hbad, Bool.false_eq_true, ↓reduceIte, wordSemAddRetLoc,
            htargetFound, hfound, htargetGood, hbadCut, hprepCut, hcut, h13]
          by_cases hz : source.clock = 0
          · simp [hz]
          simp only [hz, ↓reduceIte]
          set S0 := WordSemStateFiniteExact.callEnv calleeArgs size
            (pushEnv (first, second) none { decClock source with permute := rootPerm })
          set T0 := WordSemStateFiniteExact.callEnv calleeArgs size
            (pushEnv (targetFirst, targetSecond) none (decClock prepared))
          have hdecP : decClock { source with permute := rootPerm } = { decClock source with permute := rootPerm } := rfl
          rw [hdecP]
          have hvS : sValEq S0.stack T0.stack := hstackVals
          have hneP' : (Flapjack.WordAlloc.callRetTail returns body l1 l2 (first, second) none
              (evaluate callee S0)).1 ≠ some .error := by
            have hEq := Flapjack.WordAlloc.evaluate_call_ret_eq { source with permute := rootPerm }
              returns (firstNames, secondNames) body l1 l2 dest args none values calleeArgs callee size
              (first, second) hreadP hbad (by simpa [wordSemAddRetLoc] using hfound) hbadCut hcut hz
            rw [hdecP] at hEq; rw [← hEq]; exact hneP
          rcases hE : evaluate callee S0 with ⟨r1, st1⟩
          rw [hE] at hneP'
          have hr1ne : r1 ≠ some .error := by rintro rfl; simp [Flapjack.WordAlloc.callRetTail] at hneP'
          have hbCallee : wordRvBudget Sc Sl Sr callee T0 = wordRvBudget Sc Sl Sr callee S0 := by
            rw [← hSwap]; exact wordRvBudget_stack_swap Sc Sl Sr callee S0 T0.stack (by rw [hE]; exact hr1ne) hvS
          have hSS := (stackSwapPost_iff _ _).mp (evaluateStackSwap callee S0)
          rw [hE] at hSS
          have hTrun : ∀ q, evaluate callee { S0 with stack := T0.stack } = q → evaluate callee T0 = q :=
            fun q h => by rw [← hSwap]; exact h
          have hcode1 : st1.code = source.code := by
            have := code_evaluate callee S0 hniP hci; rw [hE] at this; exact this
          rcases r1 with _ | r1
          · simp [Flapjack.WordAlloc.callRetTail] at hneP'
          cases r1 with
          | error => exact absurd rfl hr1ne
          | «break» _ => simp [Flapjack.WordAlloc.callRetTail] at hneP'
          | «continue» _ => simp [Flapjack.WordAlloc.callRetTail] at hneP'
          | timeOut => obtain ⟨-, -, hxS⟩ := hSS; rw [hTrun _ (hxS _ hvS), hbCallee]
          | notEnoughSpace => obtain ⟨-, -, hxS⟩ := hSS; rw [hTrun _ (hxS _ hvS), hbCallee]
          | finalFfi _ => obtain ⟨-, -, hxS⟩ := hSS; rw [hTrun _ (hxS _ hvS), hbCallee]
          | exception x y =>
            obtain ⟨_, e0, e, nn, ls, m, _, hl, _, _, _, _, hxS⟩ := hSS
            obtain ⟨e0', e', ls', hl', _, _⟩ := sValEqLastNExists S0.stack T0.stack (S0.handler + 1) m e0 e nn ls ⟨hvS, hl⟩
            obtain ⟨_, _, hrunT, _, _, _⟩ := hxS T0.stack e0' e' ls' ⟨hl', hvS⟩
            rw [hTrun _ hrunT, hbCallee]
          | result x ys =>
            obtain ⟨hk1, _, hxS⟩ := hSS
            obtain ⟨st0, hst0, hvst, hkst⟩ := hxS T0.stack hvS
            rw [hTrun _ hst0]
            simp only [Flapjack.WordAlloc.callRetTail] at hneP'
            by_cases hg2 : x ≠ .loc l1 l2 ∨ ys.length ≠ returns.length
            · rw [if_pos hg2] at hneP'; exact absurd rfl hneP'
            have hg2' : ¬ (x ≠ .loc l1 l2 ∨ ys.length ≠ registers.length) := by simpa [registers] using hg2
            simp only [hg2, hg2', ↓reduceIte] at hneP' ⊢
            obtain ⟨popped, targetPopped, hpop, hpopT, hpopFrame, hpopDom, hpopRel⟩ :=
              returningPopCutRelation { decClock source with permute := rootPerm } (decClock prepared) st1
                first second targetFirst targetSecond none none st0 (optionLookup fresh)
                sourceRoots targetRoots sourcePerm targetPerm h4.symm hsRoot htRoot hrf.2.1
                hfirstRel hinj hk1 hkst hvst
            rw [hpop] at hneP' ⊢; rw [hpopT]; dsimp only at hneP'
            by_cases hdu : sptDomainEqUnion popped.locals first second
            case neg => rw [if_neg hdu] at hneP'; exact absurd rfl hneP'
            have hdT : sptDomainEqUnion targetPopped.locals targetFirst targetSecond := by
              intro k
              have ⟨_, _, _, _, _, tp, hpt, _, hdomT, _⟩ :=
                pushEnvPopEnvSKeyEq (targetFirst, targetSecond) none (decClock prepared)
                  { st1 with stack := st0 } hkst
              rw [hpopT] at hpt; cases hpt
              have := congrFun hdomT k
              show sptDomain targetPopped.locals k ↔ sptDomain targetFirst k ∨ sptDomain targetSecond k
              rw [← this]; exact Or.comm
            simp only [hdu, hdT, ↓reduceIte] at hneP' ⊢
            have hpopDomN : sptDomain popped.locals = sptDomain names := by
              rw [hpopDom]; funext k; apply propext
              rw [sptDomain_sptUnion, hfirstDom, hsecondDom]
            have hlenR : returns.length = ys.length := by
              have : ¬ ys.length ≠ returns.length := fun h => hg2 (Or.inr h)
              exact (Classical.not_not.mp this).symm
            have hpopF := popEnv_fields hpop
            have hdp : stackNodup popped.stack := by
              have ⟨_, _, _, _, _, p0, hp0, _, _, hk0⟩ :=
                pushEnvPopEnvSKeyEq (first, second) none
                  { decClock source with permute := rootPerm } st1 hk1
              rw [hpop] at hp0; cases hp0
              exact stackNodup_of_sKeyEq hk0 hd
            have hbudR := (hretContBud .skip rfl popped targetPopped ys hpopFrame hpopDomN (hpopRel _)
              hlenR (by show noAllocCode popped.code; rw [hpopF.1, hcode1]; exact hca)
              (by show noInstallCode popped.code; rw [hpopF.1, hcode1]; exact hci) hdp hneP').2
            change Sc + wordRvBudget Sc Sl Sr callee T0 + wordRvBudget Sc Sl Sr retBody (setVars registers ys targetPopped) =
              Sc + wordRvBudget Sc Sl Sr callee S0 + wordRvBudget Sc Sl Sr body (setVars returns ys popped)
            rw [hbCallee, hbudR]
        | some hdp =>
          rcases hdp with ⟨excVar, excBody, hl1, hl2⟩
          rcases hexcRen : nextVarRename excVar moveMap leftNext with ⟨excOut, excMap, excNext⟩
          rcases hexcProd : ssaCcTrans excBody excMap excNext tables with ⟨compiledExc, rightMap, rightNext⟩
          let excBodyProg : WordLangProgHOL (BitVec width) :=
            .seq retMove (.seq (.move 1 [(excOut, 2)]) compiledExc)
          let prio := mkPrio retBody excBodyProg
          rcases hrecProd : fixInconsistencies (width := width) prio leftMap rightMap rightNext with
            ⟨retCons, excCons, finalNext, finalMap⟩
          let cont := WordLangProgHOL.seq retBody retCons
          let excCont := WordLangProgHOL.seq excBodyProg excCons
          have hconsZb : isZeroBudgetProg retCons = true ∧ isZeroBudgetProg excCons = true := by
            have := isZeroBudget_fixInconsistencies (width := width) prio leftMap rightMap rightNext
            rwa [hrecProd] at this
          have hcompW : (ssaCcTrans (.call (some (returns, (firstNames, secondNames), body, l1, l2))
                dest args (some (excVar, excBody, hl1, hl2))) ssa next tables).1 =
              .seq stackMove (.seq (.move 1 (convArgs.zip renamedArgs))
                (.call (some (registers, targetNames, cont, l1, l2)) dest convArgs
                  (some (2, excCont, hl1, hl2)))) := by
            have hre := hrecProd; dsimp only [prio, retBody, excBodyProg, registers] at hre
            simp only [ssaCcTrans, names, nameList, hstackProd, hmoveProd, hrenProd, hbodyProd,
              hexcRen, hexcProd, hre]
            rfl
          rw [hcompW]
          rw [wordRvBudget_seq_zero_left Sc Sl Sr stackMove _ target refreshed hstackMoveZb hstackRun]
          rw [wordRvBudget_seq_zero_left Sc Sl Sr (.move 1 (convArgs.zip renamedArgs)) _ refreshed prepared rfl hargRun]
          obtain ⟨rootPerm, hroots, hstackVals⟩ := Flapjack.WordAlloc.pushEnvSValEq
            (decClock source) (decClock prepared) second first targetSecond targetFirst
            (optionLookup fresh) (some (excVar, excBody, hl1, hl2)) (some (2, excCont, hl1, hl2))
            (wordSemEnvToList targetSecond prepared.permute).2
            ⟨h12.symm, h4.symm, h3.symm, hsecondImg, hsecondInj, hfirstImg, hfirstInj, hsecondRel, ⟨rfl, rfl⟩⟩
          rcases htRoot : wordSemEnvToList targetSecond prepared.permute with ⟨targetRoots, targetPerm⟩
          rcases hsRoot : wordSemEnvToList second rootPerm with ⟨sourceRoots, sourcePerm⟩
          have hrf := hroots; simp only [decClock] at hrf; rw [htRoot, hsRoot] at hrf; dsimp only at hrf
          have hpermEq : (wordSemEnvToList second rootPerm).2 = (wordSemEnvToList targetSecond prepared.permute).2 := by
            rw [hsRoot, htRoot]; exact hrf.1
          have hSwap := Flapjack.WordAlloc.calleeSwap hprepFrame first second targetFirst targetSecond
            (some (excVar, excBody, hl1, hl2)) (some (2, excCont, hl1, hl2)) rfl rootPerm hpermEq hstackVals calleeArgs size
          rw [← wordRvBudget_permute Sc Sl Sr
            (.call (some (returns, (firstNames, secondNames), body, l1, l2)) dest args (some (excVar, excBody, hl1, hl2)))
            source rootPerm hne hna hni hca hci hd]
          have hneP : (evaluate (.call (some (returns, (firstNames, secondNames), body, l1, l2))
                dest args (some (excVar, excBody, hl1, hl2))) { source with permute := rootPerm }).1 ≠ some .error := by
            rcases he : evaluate (.call (some (returns, (firstNames, secondNames), body, l1, l2))
                dest args (some (excVar, excBody, hl1, hl2))) source with ⟨r, s'⟩
            rw [he] at hne
            have h3 := permute_swap_lemma3 (.call (some (returns, (firstNames, secondNames), body, l1, l2))
                dest args (some (excVar, excBody, hl1, hl2))) source rootPerm []
            rw [he] at h3
            obtain ⟨_, _, hrun, _⟩ := h3 ⟨hne, hca, hna, hci, hni, hd⟩
            rw [hrun]; exact hne
          rw [wordRvBudget_call_eq, wordRvBudget_call_eq]
          have hreadP : getVars args { source with permute := rootPerm } = some values := by
            rw [getVars_withPermute]; exact hread
          rw [hprepRead, hreadP]
          simp only [htargetBad, hbad, Bool.false_eq_true, ↓reduceIte, wordSemAddRetLoc,
            htargetFound, hfound, htargetGood, hbadCut, hprepCut, hcut, h13]
          by_cases hz : source.clock = 0
          · simp [hz]
          simp only [hz, ↓reduceIte]
          set S0 := WordSemStateFiniteExact.callEnv calleeArgs size
            (pushEnv (first, second) (some (excVar, excBody, hl1, hl2)) { decClock source with permute := rootPerm })
          set T0 := WordSemStateFiniteExact.callEnv calleeArgs size
            (pushEnv (targetFirst, targetSecond) (some (2, excCont, hl1, hl2)) (decClock prepared))
          have hdecP : decClock { source with permute := rootPerm } = { decClock source with permute := rootPerm } := rfl
          rw [hdecP]
          have hvS : sValEq S0.stack T0.stack := hstackVals
          have hneP' : (Flapjack.WordAlloc.callRetTail returns body l1 l2 (first, second)
              (some (excVar, excBody, hl1, hl2)) (evaluate callee S0)).1 ≠ some .error := by
            have hEq := Flapjack.WordAlloc.evaluate_call_ret_eq { source with permute := rootPerm }
              returns (firstNames, secondNames) body l1 l2 dest args (some (excVar, excBody, hl1, hl2))
              values calleeArgs callee size (first, second) hreadP hbad
              (by simpa [wordSemAddRetLoc] using hfound) hbadCut hcut hz
            rw [hdecP] at hEq; rw [← hEq]; exact hneP
          rcases hE : evaluate callee S0 with ⟨r1, st1⟩
          rw [hE] at hneP'
          have hr1ne : r1 ≠ some .error := by rintro rfl; simp [Flapjack.WordAlloc.callRetTail] at hneP'
          have hbCallee : wordRvBudget Sc Sl Sr callee T0 = wordRvBudget Sc Sl Sr callee S0 := by
            rw [← hSwap]; exact wordRvBudget_stack_swap Sc Sl Sr callee S0 T0.stack (by rw [hE]; exact hr1ne) hvS
          have hSS := (stackSwapPost_iff _ _).mp (evaluateStackSwap callee S0)
          rw [hE] at hSS
          have hTrun : ∀ q, evaluate callee { S0 with stack := T0.stack } = q → evaluate callee T0 = q :=
            fun q h => by rw [← hSwap]; exact h
          have hcode1 : st1.code = source.code := by
            have := code_evaluate callee S0 hniP hci; rw [hE] at this; exact this
          rcases r1 with _ | r1
          · simp [Flapjack.WordAlloc.callRetTail] at hneP'
          cases r1 with
          | error => exact absurd rfl hr1ne
          | «break» _ => simp [Flapjack.WordAlloc.callRetTail] at hneP'
          | «continue» _ => simp [Flapjack.WordAlloc.callRetTail] at hneP'
          | timeOut => obtain ⟨-, -, hxS⟩ := hSS; rw [hTrun _ (hxS _ hvS), hbCallee]
          | notEnoughSpace => obtain ⟨-, -, hxS⟩ := hSS; rw [hTrun _ (hxS _ hvS), hbCallee]
          | finalFfi _ => obtain ⟨-, -, hxS⟩ := hSS; rw [hTrun _ (hxS _ hvS), hbCallee]
          | result x ys =>
            obtain ⟨hk1, _, hxS⟩ := hSS
            obtain ⟨st0, hst0, hvst, hkst⟩ := hxS T0.stack hvS
            rw [hTrun _ hst0]
            simp only [Flapjack.WordAlloc.callRetTail] at hneP'
            by_cases hg2 : x ≠ .loc l1 l2 ∨ ys.length ≠ returns.length
            · rw [if_pos hg2] at hneP'; exact absurd rfl hneP'
            have hg2' : ¬ (x ≠ .loc l1 l2 ∨ ys.length ≠ registers.length) := by simpa [registers] using hg2
            simp only [hg2, hg2', ↓reduceIte] at hneP' ⊢
            obtain ⟨popped, targetPopped, hpop, hpopT, hpopFrame, hpopDom, hpopRel⟩ :=
              returningPopCutRelation { decClock source with permute := rootPerm } (decClock prepared) st1
                first second targetFirst targetSecond (some (excVar, excBody, hl1, hl2))
                (some (2, excCont, hl1, hl2)) st0 (optionLookup fresh)
                sourceRoots targetRoots sourcePerm targetPerm h4.symm hsRoot htRoot hrf.2.1
                hfirstRel hinj hk1 hkst hvst
            rw [hpop] at hneP' ⊢; rw [hpopT]; dsimp only at hneP'
            by_cases hdu : sptDomainEqUnion popped.locals first second
            case neg => rw [if_neg hdu] at hneP'; exact absurd rfl hneP'
            have hdT : sptDomainEqUnion targetPopped.locals targetFirst targetSecond := by
              intro k
              have ⟨_, _, _, _, _, tp, hpt, _, hdomT, _⟩ :=
                pushEnvPopEnvSKeyEq (targetFirst, targetSecond)
                  (some (2, excCont, hl1, hl2)) (decClock prepared) { st1 with stack := st0 } hkst
              rw [hpopT] at hpt; cases hpt
              have := congrFun hdomT k
              show sptDomain targetPopped.locals k ↔ sptDomain targetFirst k ∨ sptDomain targetSecond k
              rw [← this]; exact Or.comm
            simp only [hdu, hdT, ↓reduceIte] at hneP' ⊢
            have hpopDomN : sptDomain popped.locals = sptDomain names := by
              rw [hpopDom]; funext k; apply propext; rw [sptDomain_sptUnion, hfirstDom, hsecondDom]
            have hlenR : returns.length = ys.length := by
              have : ¬ ys.length ≠ returns.length := fun h => hg2 (Or.inr h)
              exact (Classical.not_not.mp this).symm
            have hpopF := popEnv_fields hpop
            have hdp : stackNodup popped.stack := by
              have ⟨_, _, _, _, _, p0, hp0, _, _, hk0⟩ :=
                pushEnvPopEnvSKeyEq (first, second) (some (excVar, excBody, hl1, hl2))
                  { decClock source with permute := rootPerm } st1 hk1
              rw [hpop] at hp0; cases hp0; exact stackNodup_of_sKeyEq hk0 hd
            have hbudR := (hretContBud retCons hconsZb.1 popped targetPopped ys hpopFrame hpopDomN (hpopRel _)
              hlenR (by show noAllocCode popped.code; rw [hpopF.1, hcode1]; exact hca)
              (by show noInstallCode popped.code; rw [hpopF.1, hcode1]; exact hci) hdp hneP').1
            change Sc + wordRvBudget Sc Sl Sr callee T0 + wordRvBudget Sc Sl Sr cont (setVars registers ys targetPopped) =
              Sc + wordRvBudget Sc Sl Sr callee S0 + wordRvBudget Sc Sl Sr body (setVars returns ys popped)
            rw [hbCallee, hbudR]
          | exception x y =>
            obtain ⟨hlt, e0, e, nn, ls, m, lss, hl, hm, ⟨hfe, hloc⟩, hks, hhn, hxS⟩ := hSS
            have hS0h : S0.handler = source.stack.length := rfl
            have hS0st : S0.stack = .stackFrame source.localsSize (sptToAList first) sourceRoots
                (some (source.handler, hl1, hl2)) :: source.stack := by
              show (pushEnv (first, second) (some (excVar, excBody, hl1, hl2))
                { decClock source with permute := rootPerm }).stack = _
              simp only [pushEnv, decClock, hsRoot]
            have hT0st : T0.stack = .stackFrame prepared.localsSize (sptToAList targetFirst) targetRoots
                (some (prepared.handler, hl1, hl2)) :: prepared.stack := by
              show (pushEnv (targetFirst, targetSecond) (some (2, excCont, hl1, hl2)) (decClock prepared)).stack = _
              simp only [pushEnv, decClock, htRoot]
            rw [hS0h, hS0st, lastNLengthCond _ _ (by simp)] at hl
            simp only [List.cons.injEq, WordSemStackFrame.stackFrame.injEq, Option.some.injEq] at hl
            obtain ⟨⟨hm0, he0, hee, hnn⟩, hls0⟩ := hl
            subst hm0 he0 hee hnn hls0
            have hlT0 : wordSemLastN (S0.handler + 1) T0.stack =
                .stackFrame source.localsSize (sptToAList targetFirst) targetRoots
                  (some (source.handler, hl1, hl2)) :: prepared.stack := by
              rw [hS0h, hT0st, lastNLengthCond _ _ (by simp [h4]), h3, h12]
            obtain ⟨stt, locs, hstt, ⟨lss', hf', hlocs, hsnd'⟩, hvstt, hkstt⟩ :=
              hxS T0.stack (sptToAList targetFirst) targetRoots prepared.stack ⟨hlT0, hvS⟩
            rw [hTrun _ hstt]
            simp only [Flapjack.WordAlloc.callRetTail] at hneP'
            by_cases hxg : x ≠ .loc hl1 hl2
            · rw [if_pos hxg] at hneP'; exact absurd rfl hneP'
            by_cases hdu : sptDomainEqUnion st1.locals first second
            case neg => rw [if_neg hxg, if_neg hdu] at hneP'; exact absurd rfl hneP'
            have hkeysB := Flapjack.WordAlloc.envToListKeys second rootPerm; rw [hsRoot] at hkeysB
            have hkeysT := Flapjack.WordAlloc.envToListKeys targetSecond prepared.permute; rw [htRoot] at hkeysT
            have hdT : sptDomainEqUnion locs targetFirst targetSecond := by
              intro k; show sptDomain locs k ↔ sptDomain targetFirst k ∨ sptDomain targetSecond k
              rw [hlocs, Flapjack.WordAlloc.sptDomain_frameLocals, ← hf']
              have : k ∈ targetRoots.map Prod.fst ↔ sptDomain targetSecond k := by rw [← hkeysT]
              rw [this]; exact Or.comm
            simp only [hxg, hdu, hdT, ↓reduceIte] at hneP' ⊢
            have hsttEq : stt = st1.stack :=
              (sValAndKeyEq _ _ ⟨hvstt, sKeyEqTrans _ _ _ ⟨hks, by rw [← h4]; exact hkstt⟩⟩).symm
            have hmapK := Flapjack.WordAlloc.keyMapImplies (optionLookup fresh) sourceRoots targetRoots hrf.2.1
            have hkl : lss'.map Prod.fst = (lss.map Prod.fst).map (optionLookup fresh) := by
              rw [← hf', ← hmapK, hfe]
            have hdomL : ∀ a, a ∈ lss.map Prod.fst → sptDomain second a := by
              intro a ha; rw [← hfe] at ha; rw [← hkeysB]; exact ha
            have hrelAll : Flapjack.WordAlloc.strongLocalsRel (optionLookup fresh) (sptDomain names) st1.locals locs := by
              rw [hloc, hlocs]
              have hz' : lss = (lss.map Prod.fst).zip (lss'.map Prod.snd) := by
                rw [← hsnd', Flapjack.WordAlloc.zip_map_fst_snd]
              rw [hz']
              refine Flapjack.WordAlloc.allocLocalsRel (optionLookup fresh) first targetFirst
                (lss.map Prod.fst) lss' hkl ?_ hfirstRel (sptDomain names)
              intro a b ha hb hab; refine hinj a b ?_ ?_ hab
              · rcases ha with ha | ha
                · exact Or.inr (hdomL a ha)
                · exact Or.inl ha
              · rcases hb with hb | hb
                · exact Or.inr (hdomL b hb)
                · exact Or.inl hb
            have hdomSt1 : sptDomain st1.locals = sptDomain names := by
              funext k; apply propext
              have h1' := hdu k
              simp only [names, sptDomain_sptUnion, ← hfirstDom, ← hsecondDom]; exact h1'
            let tgtExcSt : WordSemStateFiniteExact width C F :=
              { st1 with stack := stt, handler := source.handler, locals := locs }
            have hW : Flapjack.WordAlloc.wordStateEqRel st1 tgtExcSt := by
              have hh1 : source.handler = st1.handler := hhn.symm
              dsimp only [tgtExcSt]; rw [hsttEq, hh1]
              exact Flapjack.WordAlloc.wsrLocals st1.locals locs (Flapjack.WordAlloc.wsrRefl st1)
            have hcutSsa := returningCutSSA counter fresh names st1.locals tgtExcSt.locals
              hmapped hdomSt1 hrelAll hcutBounds
            have hnonphy : ¬ isPhyVar (counter + 2) :=
              ((conventionPartitions _).2.2.mp (isStackVarFlip counter (hprops.2.1 halloc))).1
            have hrest := returningRestoreRegistersRead st1 tgtExcSt fresh names counter 1 [y]
              hcutSsa hprops.2.2.2 hdomSt1 rfl hnonphy hW
            rw [hmoveProd] at hrest; dsimp only at hrest
            have hsetEq : setVar 2 y tgtExcSt = setVars ((List.range 1).map fun idx => 2 * (idx + 1)) [y] tgtExcSt := rfl
            rw [← hsetEq] at hrest
            rcases hrmRun : evaluate retMove (setVar 2 y tgtExcSt) with ⟨rmRes, rmSt⟩
            rw [hrmRun] at hrest; dsimp only at hrest
            obtain ⟨rfl, hrmRel, hrmFrame, hrmRead⟩ := hrest
            have hmoveInc : moveNext ≤ leftNext := by omega
            have hexcListProd : listNextVarRename [excVar] moveMap leftNext = ([excOut], excMap, excNext) := by
              simp only [listNextVarRename, hexcRen]
            have hexcProps := listNextVarRenameProps [excVar] moveMap leftNext [excOut] excMap excNext
              hexcListProd ⟨Or.inl hbodyProps.2.1, ssaMapOKMore moveNext moveMap leftNext ⟨hmoveProps.2.2.2, hmoveInc⟩⟩
            have hnonphyL : ¬ isPhyVar leftNext := ((conventionPartitions _).2.2.mp hbodyProps.2.1).1
            have hexcBelow : ∀ nm ∈ [excVar], nm < leftNext := by
              intro nm hnm; simp only [List.mem_singleton] at hnm; subst hnm
              simp only [everyVarHOL, Bool.and_eq_true, decide_eq_true_eq] at hvars
              have := hvars.2.2.1; omega
            have hbind := returningBindResults st1 rmSt moveMap leftNext [excVar] [y]
              (ssaLocalsRelMore moveNext moveMap st1.locals rmSt.locals leftNext ⟨hrmRel, hmoveInc⟩)
              (ssaMapOKMore moveNext moveMap leftNext ⟨hmoveProps.2.2.2, hmoveInc⟩)
              hnonphyL hexcBelow (List.nodup_singleton _) rfl hrmRead hrmFrame
            rw [hexcListProd] at hbind; dsimp only at hbind
            obtain ⟨hbindRun, hbindRel, hbindFrame⟩ := hbind
            have hexcBodyBounds : everyVarHOL (fun k => decide (k < excNext)) excBody = true := by
              simp only [everyVarHOL, Bool.and_eq_true] at hvars
              exact Flapjack.everyVarMono _ excBody _ ⟨fun k hk => by
                simp only [decide_eq_true_eq] at hk ⊢; omega, hvars.2.2.2⟩
            have hdst1 : stackNodup st1.stack := stackNodup_of_sKeyEq ((sKeyEqSym _ _).mp hks) hd
            have hbudH := ihHandler excVar excBody hl1 hl2 rfl (setVar excVar y st1) (setVar excOut y rmSt)
              excMap excNext hbindFrame hbindRel (hexcProps.2.1 hbodyProps.2.1) hexcBodyBounds
              hexcProps.2.2.2 (hcode1 ▸ hca) (hcode1 ▸ hci) hdst1 hneP'
            rw [hexcProd] at hbudH
            have hcontEq : wordRvBudget Sc Sl Sr excCont (setVar 2 y tgtExcSt) =
                wordRvBudget Sc Sl Sr excBody (setVar excVar y st1) := by
              dsimp only [excCont, excBodyProg]
              rw [wordRvBudget_seq_zero_right Sc Sl Sr _ excCons _ hconsZb.2]
              rw [wordRvBudget_seq_zero_left Sc Sl Sr retMove _ _ rmSt hretMoveZb hrmRun]
              rw [wordRvBudget_seq_zero_left Sc Sl Sr (.move 1 [(excOut, 2)]) compiledExc rmSt _ rfl hbindRun]
              exact hbudH
            change Sc + wordRvBudget Sc Sl Sr callee T0 + wordRvBudget Sc Sl Sr excCont (setVar 2 y tgtExcSt) =
              Sc + wordRvBudget Sc Sl Sr callee S0 + wordRvBudget Sc Sl Sr excBody (setVar excVar y st1)
            rw [hbCallee, hcontEq]

/-- `WordAlloc.ssaCcTrans` preserves `wordRvBudget` under `noAlloc`, `noInstall`, `stackNodup`. -/
theorem wordRvBudget_ssaCcTrans :
    ∀ (prog : WordLangProgHOL (BitVec width))
      (source target : WordSemStateFiniteExact width C F) (ssa : Spt Nat) (next : Nat)
      (tables : List (Spt Nat × Spt Unit × Spt Unit)),
      Flapjack.WordAlloc.wordStateEqRel source target →
      ssaLocalsRel next ssa source.locals target.locals →
      isAllocVar next →
      everyVarHOL (fun key => decide (key < next)) prog = true →
      ssaMapOK next ssa → ltOK tables →
      noAllocSubprogsHOL prog = true → noInstallSubprogsHOL prog = true →
      noAllocCode source.code → noInstallCode source.code → stackNodup source.stack →
      (evaluate prog source).1 ≠ some .error →
      wordRvBudget Sc Sl Sr (ssaCcTrans prog ssa next tables).1 target =
        wordRvBudget Sc Sl Sr prog source
  | .skip, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .move _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .assign _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .get _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .set _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .store _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .opCurrHeap _ _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .tick, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .locValue _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .codeBufferWrite _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .dataBufferWrite _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _ => by
      simp [ssaCcTrans, wordRvBudget]
  | .storeConsts _ _ _ _ _, _, target, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _
  | .return _ _, _, target, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _ => by
      rw [wordRvBudget_of_isZeroBudget Sc Sl Sr _ target rfl]; simp [wordRvBudget]
  | .inst i, _, target, ssa, next, _, _, _, _, _, _, _, _, _, _, _, _, _ => by
      simp only [ssaCcTrans]
      rw [wordRvBudget_of_isZeroBudget Sc Sl Sr _ target (isZeroBudget_ssaCcTransInst i ssa next)]
      simp [wordRvBudget]
  | .alloc _ _, _, _, _, _, _, _, _, _, _, _, _, hna, _, _, _, _, _ => by
      simp [noAllocSubprogsHOL, notCreatedSubprogsWithMemOp] at hna
  | .install _ _ _ _ _, _, _, _, _, _, _, _, _, _, _, _, _, hni, _, _, _, _ => by
      simp [noInstallSubprogsHOL, notCreatedSubprogsWithMemOp] at hni
  | .ffi ffiIndex ptr1 len1 ptr2 len2 numset, _, target, ssa, next, tables, _, _, _, _, _, _, _, _, _, _, _, _ => by
      have hz : isZeroBudgetProg (width := width) (ssaCcTrans (.ffi ffiIndex ptr1 len1 ptr2 len2 numset) ssa next tables).1 = true := by
        simp only [ssaCcTrans, isZeroBudgetProg, Bool.and_eq_true]
        exact ⟨isZeroBudget_listNextVarRenameMove _ _ _, trivial, trivial, isZeroBudget_listNextVarRenameMove _ _ _⟩
      rw [wordRvBudget_of_isZeroBudget Sc Sl Sr _ target hz]; simp [wordRvBudget]
  | .break n, _, target, ssa, next, tables, _, _, _, _, _, _, _, _, _, _, _, _ => by
      simp only [ssaCcTrans]
      cases tables[n]? with
      | none => simp [wordRvBudget]
      | some entry =>
        rcases entry with ⟨tgtSsa, _, exitNames⟩
        have hzb := isZeroBudget_ssaReconcile (width := width) ssa tgtSsa exitNames
        dsimp only
        cases hm : ssaReconcile (width := width) ssa tgtSsa exitNames with
        | skip => simp [wordRvBudget]
        | _ =>
          rw [hm] at hzb
          rw [wordRvBudget_of_isZeroBudget Sc Sl Sr _ target
            (by show (isZeroBudgetProg _ && isZeroBudgetProg (.break n)) = true; rw [hzb]; rfl)]
          simp [wordRvBudget]
  | .continue n, _, target, ssa, next, tables, _, _, _, _, _, _, _, _, _, _, _, _ => by
      simp only [ssaCcTrans]
      cases tables[n]? with
      | none => simp [wordRvBudget]
      | some entry =>
        rcases entry with ⟨tgtSsa, names, _⟩
        have hzb := isZeroBudget_ssaReconcile (width := width) ssa tgtSsa names
        dsimp only
        cases hm : ssaReconcile (width := width) ssa tgtSsa names with
        | skip => simp [wordRvBudget]
        | _ =>
          rw [hm] at hzb
          rw [wordRvBudget_of_isZeroBudget Sc Sl Sr _ target
            (by show (isZeroBudgetProg _ && isZeroBudgetProg (.continue n)) = true; rw [hzb]; rfl)]
          simp [wordRvBudget]
  | .raise num, source, target, ssa, next, _, _, hrel, _, _, _, _, _, _, _, _, _, hne => by
      have hre := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
      rw [hre] at hne
      cases hgv : getVar num source with
      | none => simp [hgv] at hne
      | some v =>
        have hgvT : getVar (optionLookup ssa num) target = some v :=
          ssaLocalsRelGetVar next ssa source target num v ⟨hrel, hgv⟩
        have hmv : evaluate (.move 1 [(2, optionLookup ssa num)]) target =
            (none, setVars [2] [v] target) := by
          have hmEv := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.1
          rw [hmEv]
          simp [WordSemStateFiniteExact.getVars, hgvT]
        simp only [ssaCcTrans]
        rw [wordRvBudget_seq_zero_left Sc Sl Sr (.move 1 [(2, optionLookup ssa num)]) (.raise 2) target _ rfl hmv]
        simp [wordRvBudget]
  | .shareInst op _ _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _ => by
      simp only [ssaCcTrans]; split <;> simp [wordRvBudget]
  | .mustTerminate q, source, target, ssa, next, tables, hframe, hrel, halloc, hvars, hvalid, htab,
      hna, hni, hca, hci, hd, hne => by
      simp only [noAllocSubprogsHOL, noInstallSubprogsHOL, notCreatedSubprogsWithMemOp] at hna hni
      have htd : target.termdep = source.termdep := by
        unfold Flapjack.WordAlloc.wordStateEqRel at hframe; exact hframe.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
      simp only [ssaCcTrans]
      rw [wordRvBudget, wordRvBudget, htd]
      by_cases hz : source.termdep = 0
      · simp [hz]
      · simp only [hz, ↓reduceDIte]
        have hqne : (evaluate q { source with clock := wordSemMustTerminateLimit width, termdep := source.termdep - 1 }).1 ≠ some .error := by
          rcases hq : evaluate q { source with clock := wordSemMustTerminateLimit width, termdep := source.termdep - 1 } with ⟨rq, sq⟩
          have he := evaluate_mustTerminate_run q source hz rq sq hq
          rw [he] at hne; rintro rfl; simp at hne
        have hfr' : Flapjack.WordAlloc.wordStateEqRel
            { source with clock := wordSemMustTerminateLimit width, termdep := source.termdep - 1 }
            { target with clock := wordSemMustTerminateLimit width, termdep := source.termdep - 1 } := by
          unfold Flapjack.WordAlloc.wordStateEqRel at hframe ⊢; simp_all
        exact wordRvBudget_ssaCcTrans q _ _ ssa next tables hfr' hrel halloc hvars hvalid htab hna hni hca hci hd hqne
  | .seq c1 c2, source, target, ssa, next, tables, hframe, hrel, halloc, hvars, hvalid, htab,
      hna, hni, hca, hci, hd, hne => by
      have hna0 := hna; have hni0 := hni
      simp only [noAllocSubprogsHOL, noInstallSubprogsHOL, notCreatedSubprogsWithMemOp, Bool.and_eq_true] at hna hni
      simp only [everyVarHOL, Bool.and_eq_true] at hvars
      obtain ⟨p1, hp1⟩ := ssaCcTransCorrect c1 source target ssa next tables
        ⟨hframe, hrel, halloc, hvars.1, hvalid, htab⟩
      rw [← wordRvBudget_permute Sc Sl Sr (.seq c1 c2) source p1 hne hna0 hni0 hca hci hd]
      have hneP : (evaluate (.seq c1 c2) { source with permute := p1 }).1 ≠ some .error := by
        rcases he : evaluate (.seq c1 c2) source with ⟨r, s'⟩
        rw [he] at hne
        have h3 := permute_swap_lemma3 (.seq c1 c2) source p1 []
        rw [he] at h3
        obtain ⟨_, _, hrun, _⟩ := h3 ⟨hne, hca, hna0, hci, hni0, hd⟩
        rw [hrun]; exact hne
      rcases hc1 : ssaCcTrans c1 ssa next tables with ⟨c1', ssa1, next1⟩
      rcases hc2 : ssaCcTrans c2 ssa1 next1 tables with ⟨c2', ssa2, next2⟩
      simp only [ssaCcTrans, hc1, hc2]
      rw [wordRvBudget_seq_eq, wordRvBudget_seq_eq]
      rcases he1 : evaluate c1 { source with permute := p1 } with ⟨r1, s1⟩
      have hr1 : r1 ≠ some .error := by
        rintro rfl; rw [evaluate_seq_run c1 c2 _ _ s1 he1] at hneP; exact hneP rfl
      rw [he1] at hp1; dsimp only at hp1; rw [if_neg hr1, hc1] at hp1
      rcases hte1 : evaluate c1' target with ⟨tr1, t1⟩
      rw [hte1] at hp1; dsimp only at hp1
      obtain ⟨hres1, hfr1, hrel1⟩ := hp1
      subst tr1
      have hbud1 := wordRvBudget_ssaCcTrans c1 { source with permute := p1 } target ssa next tables
        hframe hrel halloc hvars.1 hvalid htab hna.1 hni.1 hca hci hd (by rw [he1]; exact hr1)
      rw [hc1] at hbud1
      cases r1 with
      | some _ => exact hbud1
      | none =>
        have hinv1 := ssaCcTransProps c1 ssa next tables c1' ssa1 next1 hc1 ⟨hvalid, halloc⟩
        have hvars2 : everyVarHOL (fun k => decide (k < next1)) c2 = true :=
          Flapjack.everyVarMono _ c2 _ ⟨fun k hk => by
            simp only [decide_eq_true_eq] at hk ⊢; exact Nat.lt_of_lt_of_le hk hinv1.1, hvars.2⟩
        have hcode1 : s1.code = source.code := by
          have := code_evaluate c1 { source with permute := p1 } hni.1 hci; rw [he1] at this; exact this
        have hd1 : stackNodup s1.stack := stackNodup_evaluate he1 hr1 hna.1 hni.1 hca hci hd
        have hne2 : (evaluate c2 s1).1 ≠ some .error := by
          rw [evaluate_seq_run c1 c2 _ none s1 he1] at hneP; simpa using hneP
        have hbud2 := wordRvBudget_ssaCcTrans c2 s1 t1 ssa1 next1 tables hfr1 hrel1 hinv1.2.1
          hvars2 hinv1.2.2 htab hna.2 hni.2 (hcode1 ▸ hca) (hcode1 ▸ hci) hd1 hne2
        rw [hc2] at hbud2
        simp only [hbud1, hbud2]
  | .ite cmp r1 ri c1 c2, source, target, ssa, next, tables, hframe, hrel, halloc, hvars, hvalid, htab,
      hna, hni, hca, hci, hd, hne => by
      simp only [noAllocSubprogsHOL, noInstallSubprogsHOL, notCreatedSubprogsWithMemOp, Bool.and_eq_true] at hna hni
      have hv1 : everyVarHOL (fun k => decide (k < next)) c1 = true := by
        cases ri <;> simp only [everyVarHOL, Bool.and_eq_true] at hvars <;> tauto
      have hv2 : everyVarHOL (fun k => decide (k < next)) c2 = true := by
        cases ri <;> simp only [everyVarHOL, Bool.and_eq_true] at hvars <;> tauto
      rw [evaluate_ite_read] at hne
      cases hx : getVar r1 source with
      | none => simp [hx] at hne
      | some x =>
        cases hy : getVarImm ri source with
        | none => simp [hx, hy] at hne
        | some y =>
          have hxT : getVar (optionLookup ssa r1) target = some x :=
            ssaLocalsRelGetVar next ssa source target r1 x ⟨hrel, hx⟩
          have hyT : getVarImm (match ri with | .reg r => .reg (optionLookup ssa r) | .imm v => .imm v) target = some y := by
            cases ri with
            | imm _ => exact hy
            | reg r2 => exact ssaLocalsRelGetVar next ssa source target r2 y ⟨hrel, hy⟩
          simp only [hx, hy] at hne
          cases hcmp : wordSemWordCmp cmp x y with
          | none => simp [hcmp] at hne
          | some b =>
            simp only [hcmp] at hne
            rcases hc1 : ssaCcTrans c1 ssa next tables with ⟨c1', ssa2, na2⟩
            rcases hc2 : ssaCcTrans c2 ssa na2 tables with ⟨c2', ssa3, na3⟩
            rcases hfix : fixInconsistencies (width := width) (mkPrio c1' c2') ssa2 ssa3 na3 with
              ⟨e2Cons, e3Cons, naFin, ssaFin⟩
            have hzb := isZeroBudget_fixInconsistencies (width := width) (mkPrio c1' c2') ssa2 ssa3 na3
            rw [hfix] at hzb
            simp only [ssaCcTrans, hc1, hc2, hfix]
            rw [wordRvBudget_ite_eq, wordRvBudget_ite_eq, hx, hy, hxT]
            have hyT' : getVarImm (match ri with | .reg r => .reg (optionLookup ssa r) | .imm v => .imm v) target = some y := hyT
            cases ri with
            | imm v =>
              dsimp only at hyT'
              rw [hyT']
              simp only [hcmp]
              cases b with
              | true =>
                rw [wordRvBudget_seq_zero_right Sc Sl Sr c1' e2Cons target hzb.1]
                have hb := wordRvBudget_ssaCcTrans c1 source target ssa next tables hframe hrel halloc
                  hv1 hvalid htab hna.1 hni.1 hca hci hd hne
                rwa [hc1] at hb
              | false =>
                rw [wordRvBudget_seq_zero_right Sc Sl Sr c2' e3Cons target hzb.2]
                have hinv1 := ssaCcTransProps c1 ssa next tables c1' ssa2 na2 hc1 ⟨hvalid, halloc⟩
                have hv2' : everyVarHOL (fun k => decide (k < na2)) c2 = true :=
                  Flapjack.everyVarMono _ c2 _ ⟨fun k hk => by
                    simp only [decide_eq_true_eq] at hk ⊢; exact Nat.lt_of_lt_of_le hk hinv1.1, hv2⟩
                have hb := wordRvBudget_ssaCcTrans c2 source target ssa na2 tables hframe
                  (ssaLocalsRelMore next ssa source.locals target.locals na2 ⟨hrel, hinv1.1⟩) hinv1.2.1 hv2'
                  (ssaMapOKMore next ssa na2 ⟨hvalid, hinv1.1⟩) htab hna.2 hni.2 hca hci hd hne
                rwa [hc2] at hb
            | reg r2 =>
              dsimp only at hyT'
              rw [hyT']
              simp only [hcmp]
              cases b with
              | true =>
                rw [wordRvBudget_seq_zero_right Sc Sl Sr c1' e2Cons target hzb.1]
                have hb := wordRvBudget_ssaCcTrans c1 source target ssa next tables hframe hrel halloc
                  hv1 hvalid htab hna.1 hni.1 hca hci hd hne
                rwa [hc1] at hb
              | false =>
                rw [wordRvBudget_seq_zero_right Sc Sl Sr c2' e3Cons target hzb.2]
                have hinv1 := ssaCcTransProps c1 ssa next tables c1' ssa2 na2 hc1 ⟨hvalid, halloc⟩
                have hv2' : everyVarHOL (fun k => decide (k < na2)) c2 = true :=
                  Flapjack.everyVarMono _ c2 _ ⟨fun k hk => by
                    simp only [decide_eq_true_eq] at hk ⊢; exact Nat.lt_of_lt_of_le hk hinv1.1, hv2⟩
                have hb := wordRvBudget_ssaCcTrans c2 source target ssa na2 tables hframe
                  (ssaLocalsRelMore next ssa source.locals target.locals na2 ⟨hrel, hinv1.1⟩) hinv1.2.1 hv2'
                  (ssaMapOKMore next ssa na2 ⟨hvalid, hinv1.1⟩) htab hna.2 hni.2 hca hci hd hne
                rwa [hc2] at hb
  | .loop names body exits, source, target, ssa, next, tables, hframe, hrel, halloc, hvars, hvalid, htab,
      hna, hni, hca, hci, hd, hne => by
      simp only [noAllocSubprogsHOL, noInstallSubprogsHOL, notCreatedSubprogsWithMemOp] at hna hni
      have hbounds : ((∀ key ∈ (sptToAList names).map Prod.fst, key < next) ∧
          everyVarHOL (fun key => decide (key < next)) body = true) ∧
          (∀ key ∈ (sptToAList exits).map Prod.fst, key < next) := by
        simpa only [everyVarHOL, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] using hvars
      rcases hsetup : loopSetup (width := width) names exits ssa next with ⟨setupProg, refreshed, nextRefreshed⟩
      obtain ⟨after, hsetupRun, hafterFrame, hafterLocals, hinc, hafterAlloc, hafterValid,
        hdom, hentryInj, hexitInj, himages⟩ :=
        loopSetupCorrect source target ssa next names exits setupProg refreshed nextRefreshed
          ⟨hframe, hrel, hvalid, halloc, hsetup⟩
      have hnamesMapped : ∀ key, sptDomain names key → sptDomain refreshed key := by
        intro k hk; rw [hdom, sptDomain_sptUnion]; exact Or.inr (Or.inl hk)
      have hexitsMapped : ∀ key, sptDomain exits key → sptDomain refreshed key := by
        intro k hk; rw [hdom, sptDomain_sptUnion]; exact Or.inr (Or.inr hk)
      have hbodyVars : everyVarHOL (fun key => decide (key < nextRefreshed)) body = true :=
        Flapjack.everyVarMono _ body _ ⟨fun k hk => by
          simp only [decide_eq_true_eq] at hk ⊢; exact Nat.lt_of_lt_of_le hk hinc, hbounds.1.2⟩
      rcases hcb : ssaCcTrans body (sptInter refreshed names) nextRefreshed
          ((refreshed, names, exits) :: tables) with ⟨output, mapOut, nextOut⟩
      have hsetupZb : isZeroBudgetProg setupProg = true := by
        have := isZeroBudget_loopSetup (width := width) names exits ssa next; rwa [hsetup] at this
      have hstrong : Flapjack.WordAlloc.strongLocalsRel (optionLookup refreshed) (sptDomain names)
          source.locals after.locals := by
        intro k v hk
        have r := hafterLocals.2 k v hk.2
        obtain ⟨reg, hlu⟩ := (sptMem_iff_lookup k refreshed).mp r.1
        simpa [optionLookup, hlu] using r.2.1
      have htab' : ltOK ((refreshed, names, exits) :: tables) := by
        intro tbl htbl
        rcases List.mem_cons.mp htbl with rfl | hmem
        · exact ⟨hentryInj, hexitInj⟩
        · exact htab tbl hmem
      have hcompL : (ssaCcTrans (.loop names body exits) ssa next tables).1 =
          .seq setupProg (.loop (Flapjack.WordAlloc.applyNummapKey (optionLookup refreshed) names)
            (match ssaReconcile mapOut refreshed names with | .skip => output | moves => .seq output moves)
            (Flapjack.WordAlloc.applyNummapKey (optionLookup refreshed) exits)) := by
        simp only [ssaCcTrans, hsetup, hcb]
        cases ssaReconcile (width := width) mapOut refreshed names <;> rfl
      rw [hcompL]
      rw [wordRvBudget_seq_zero_left Sc Sl Sr setupProg _ target after hsetupZb hsetupRun]
      exact wordRvBudget_ssaCcTrans_loop Sc Sl Sr names exits body output refreshed mapOut
        nextRefreshed nextOut tables hcb hafterValid hafterAlloc hbodyVars hentryInj hnamesMapped
        (fun k hk => Nat.lt_of_lt_of_le (hbounds.1.1 k ((sptMemMapFstToAList names k).mpr hk)) hinc)
        htab' hna hni
        (fun st' ct' h1 h2 h3 h4 h5 h6 => by
          have hb := wordRvBudget_ssaCcTrans body st' ct' (sptInter refreshed names) nextRefreshed
            ((refreshed, names, exits) :: tables) h1 h2 hafterAlloc hbodyVars
            (ssaMapOKInter nextRefreshed refreshed names hafterValid) htab' hna hni h3 h4 h5 h6
          rwa [hcb] at hb)
        source after hafterFrame hstrong hca hci hd hne
  | .call none dest args handler, source, target, ssa, next, _, hframe, hrel, _, _, _, _,
      hna, hni, hca, hci, hd, hne => by
      have hne0 := hne
      rw [evaluate_call_eq] at hne0
      cases hread : getVars args source with
      | none => simp [hread] at hne0
      | some values =>
        let renamed := args.map (optionLookup ssa)
        let regs := (List.range renamed.length).map fun k => 2 * k
        have hlen := Flapjack.WordAlloc.getVarsLength args source values hread
        have hnd : regs.Nodup := by
          apply List.Nodup.map _ List.nodup_range; intro x y h; change 2 * x = 2 * y at h; omega
        have hsame : regs.length = renamed.length := by simp [regs]
        have hvlen : values.length = regs.length := by simp [regs, renamed, hlen]
        have hrenRead := ssaLocalsRelGetVars args values next ssa source target ⟨hrel, hread⟩
        have hmvRun : evaluate (.move 1 (regs.zip renamed)) target = (none, setVars regs values target) := by
          simp only [evaluate, List.map_fst_zip (Nat.le_of_eq hsame),
            List.map_snd_zip (Nat.le_of_eq hsame.symm), hnd, ↓reduceIte]
          rw [show getVars renamed target = some values from hrenRead]
        have hregsRead : getVars regs (setVars regs values target) = some values :=
          getVarsSetVarsEq regs values target ⟨hnd, hvlen⟩
        have hbadEq : wordSemBadDestArgs dest regs = wordSemBadDestArgs dest args := by
          cases args <;> simp [regs, renamed, wordSemBadDestArgs]
        have hfr1 : Flapjack.WordAlloc.wordStateEqRel source (setVars regs values target) := hframe
        have hcode : target.code = source.code := by unfold Flapjack.WordAlloc.wordStateEqRel at hframe; exact hframe.2.2.2.2.2.2.2.2.2.2.2.2.2.1
        have hss : target.stackSize = source.stackSize := by unfold Flapjack.WordAlloc.wordStateEqRel at hframe; exact hframe.2.2.2.2.2.2.1
        have hclk : target.clock = source.clock := by unfold Flapjack.WordAlloc.wordStateEqRel at hframe; exact hframe.2.2.2.2.2.2.2.2.2.2.2.2.1
        rw [← wordRvBudget_permute Sc Sl Sr (.call none dest args handler) source target.permute hne hna hni hca hci hd]
        simp only [ssaCcTrans]
        rw [wordRvBudget_seq_zero_left Sc Sl Sr (.move 1 (regs.zip renamed)) _ target _ rfl hmvRun]
        rw [wordRvBudget_call_eq, wordRvBudget_call_eq]
        have hreadP : getVars args { source with permute := target.permute } = some values := by
          rw [getVars_withPermute]; exact hread
        rw [hregsRead, hreadP, hbadEq]
        by_cases hbad : wordSemBadDestArgs dest args = true
        · simp only [hbad, ↓reduceIte]
        simp only [hbad, Bool.false_eq_true, ↓reduceIte]
        have hcode1 : (setVars regs values target).code = source.code := hcode
        have hss1 : (setVars regs values target).stackSize = source.stackSize := hss
        rw [hcode1, hss1]
        cases hfc : wordSemFindCode dest (wordSemAddRetLoc (none : Option (List Nat × WordLangCutsetsHOL × WordLangProgHOL (BitVec width) × Nat × Nat)) values) source.code source.stackSize with
        | none => rfl
        | some triple =>
          rcases triple with ⟨args1, prog, ss⟩
          cases handler with
          | some _ => rfl
          | none =>
            have hclk1 : (setVars regs values target).clock = source.clock := hclk
            simp only [hclk1]
            by_cases hz : source.clock = 0
            · simp [hz]
            · simp only [hz, ↓reduceIte]
              rw [Flapjack.WordAlloc.callEnv_decClock_wsr hfr1]; rfl
  | .call (some (returns, (firstNames, secondNames), body, l1, l2)) dest args handler,
      source, target, ssa, next, tables, hframe, hrel, halloc, hvars, hvalid, htab,
      hna, hni, hca, hci, hd, hne => by
      have hnaB : noAllocSubprogsHOL body = true := by
        cases handler <;> simp [noAllocSubprogsHOL, notCreatedSubprogsWithMemOp] at hna <;> tauto
      have hniB : noInstallSubprogsHOL body = true := by
        cases handler <;> simp [noInstallSubprogsHOL, notCreatedSubprogsWithMemOp] at hni <;> tauto
      have hnaH : ∀ v hp hl1 hl2, handler = some (v, hp, hl1, hl2) → noAllocSubprogsHOL hp = true := by
        intro v hp hl1 hl2 hh; subst hh; simp [noAllocSubprogsHOL, notCreatedSubprogsWithMemOp] at hna; exact hna.2
      have hniH : ∀ v hp hl1 hl2, handler = some (v, hp, hl1, hl2) → noInstallSubprogsHOL hp = true := by
        intro v hp hl1 hl2 hh; subst hh; simp [noInstallSubprogsHOL, notCreatedSubprogsWithMemOp] at hni; exact hni.2
      exact wordRvBudget_ssaCcTrans_callSome Sc Sl Sr returns firstNames secondNames body l1 l2 dest args handler
        source target ssa next tables hframe hrel halloc hvars hvalid htab hna hni hca hci hd hne
        (fun st' ct' map na h1 h2 h3 h4 h5 h6 h7 h8 h9 =>
          wordRvBudget_ssaCcTrans body st' ct' map na tables h1 h2 h3 h4 h5 htab hnaB hniB h6 h7 h8 h9)
        (fun v hp hl1 hl2 hh st' ct' map na h1 h2 h3 h4 h5 h6 h7 h8 h9 =>
          wordRvBudget_ssaCcTrans hp st' ct' map na tables h1 h2 h3 h4 h5 htab
            (hnaH v hp hl1 hl2 hh) (hniH v hp hl1 hl2 hh) h6 h7 h8 h9)
termination_by prog _ _ _ _ _ => sizeOf prog
decreasing_by
  all_goals simp_wf
  all_goals (try subst_vars)
  all_goals (try simp only [Option.some.sizeOf_spec, Prod.mk.sizeOf_spec])
  all_goals omega

/-- `WordAlloc.fullSsaCcTrans` preserves `wordRvBudget`. -/
theorem wordRvBudget_fullSsaCcTrans (prog : WordLangProgHOL (BitVec width))
    (state : WordSemStateFiniteExact width C F) (count : Nat)
    (hdom : sptDomain state.locals = (fun key => key ∈ evenList count))
    (hna : noAllocSubprogsHOL prog = true) (hni : noInstallSubprogsHOL prog = true)
    (hca : noAllocCode state.code) (hci : noInstallCode state.code) (hd : stackNodup state.stack)
    (hne : (evaluate prog state).1 ≠ some .error) :
    wordRvBudget Sc Sl Sr (fullSsaCcTrans count prog) state = wordRvBudget Sc Sl Sr prog state := by
  obtain ⟨allocated, bounded⟩ := limitVarProps prog (limitVar prog) rfl
  rcases hprod : setupSSA (outputWidth := width) count (limitVar prog) prog with ⟨move, map, next⟩
  rcases hrun : evaluate move state with ⟨res, target⟩
  have hsetup := setupSSAProps (limitVar prog) count state prog ⟨allocated, hdom⟩
  rw [hprod] at hsetup; dsimp only at hsetup; rw [hrun] at hsetup
  obtain ⟨rfl, hframe, hvalid, hrel, hnextAlloc, hinc⟩ := hsetup
  have hvars : everyVarHOL (fun key => decide (key < next)) prog = true :=
    Flapjack.everyVarMono _ prog _ ⟨fun key hb => by
      simp only [decide_eq_true_eq] at hb ⊢; omega, bounded⟩
  have hmoveZb : isZeroBudgetProg move = true := by
    have := isZeroBudget_setupSSA (width := width) count (limitVar prog) prog; rwa [hprod] at this
  simp only [fullSsaCcTrans, hprod]
  rw [wordRvBudget_seq_zero_left Sc Sl Sr move _ state target hmoveZb hrun]
  exact wordRvBudget_ssaCcTrans Sc Sl Sr prog state target map next [] hframe hrel hnextAlloc
    hvars hvalid (by simp [ltOK]) hna hni hca hci hd hne

end SSABudget

/-! ## 3. Full `WordToWord.compileSingle` budget preservation -/

section CompileSingleBudget
variable {width : Nat} [NeZero width] {C F : Type}
variable (Sc Sl Sr : Nat)

/-- All 10 passes of `WordToWord.compileSingle` preserve `wordRvBudget`. -/
theorem wordRvBudget_compileSingle (t : Bool) (k a : Nat)
    (c : AsmConfigExact width) (name n : Nat) (col : Option (Spt Nat))
    (prog : WordLangProgHOL (BitVec width)) (st : WordSemStateFiniteExact width C F)
    (hdom : sptDomain st.locals = (fun key => key ∈ evenList n))
    (hgc : Compiler.Backend.WordSimp.gcFunConstOk st.gcFun)
    (hna : noAllocSubprogsHOL prog = true) (hni : noInstallSubprogsHOL prog = true)
    (hca : noAllocCode st.code) (hci : noInstallCode st.code) (hd : stackNodup st.stack)
    (hne : (evaluate prog st).1 ≠ some .error) :
    wordRvBudget Sc Sl Sr (compileSingle t k a c ((name, n, prog), col)).2.2 st =
      wordRvBudget Sc Sl Sr prog st := by
  let p0 := Compiler.Backend.WordSimp.compileExp prog
  let p1 := Compiler.Backend.WordInst.instSelect c (maxVarHOL p0 + 1) p0
  let p2 := fullSsaCcTrans n p1
  let p3 := Flapjack.WordAlloc.removeDeadProg p2
  let p4 := Compiler.Backend.WordCopy.copyProp (Compiler.Backend.WordCse.wordCommonSubexpElim p3)
  let p5 := Compiler.Backend.WordInst.threeToTwoRegProg t p4
  let p6 := Compiler.Backend.WordUnreach.removeUnreach p5
  let p7 := Flapjack.WordAlloc.removeDeadProg p6
  have hcs : (compileSingle t k a c ((name, n, prog), col)).2.2 =
      Flapjack.WordAlloc.wordAlloc name c a k p7 col := rfl
  rw [hcs]
  -- Syntactic side conditions (mirroring `CompileSingle.lean`)
  have flat2 : flatExpConventions p2 = true :=
    Flapjack.WordAlloc.fullSsaCcTrans_flatExpConventions p1 n (WordConvs.instSelect_flatExpConventions _ _ _)
  have flat3 : flatExpConventions p3 = true := (WordConvs.removeDeadProgConventions (fun _ => true) p2 c).1 flat2
  have flat6 : flatExpConventions p6 = true :=
    WordConvs.flatExpConventions_removeUnreach _
      (WordConvs.threeToTwoRegProg_flatExpConventions _ _
        (WordConvs.flat_exp_conventions_copy_prop _
          (WordConvs.flat_exp_conventions_word_common_subexp_elim _ flat3)))
  have wf7 : wfCutsets p7 :=
    (WordConvs.removeDeadProgConventions (fun _ => true) p6 c).2.2.2.2.1
      (WordConvs.wfCutsets_removeUnreach _
        (WordConvs.threeToTwoRegProg_wfCutsets _ _
          (WordConvs.wf_cutsets_copy_prop _
            (WordConvs.wf_cutsets_word_common_subexp_elim _
              ((WordConvs.removeDeadProgConventions (fun _ => true) p2 c).2.2.2.2.1
                (Flapjack.WordAlloc.fullSsaCcTrans_wfCutsets n p1))))))
  have dist4 : everyInst distinctTarReg p4 = true :=
    everyInst_distinctTarReg_exact _
      (WordConvs.every_inst_distinct_tar_reg_copy_prop _
        (Compiler.Backend.WordCse.every_inst_distinct_tar_reg_word_common_subexp_elim _
          ((WordConvs.removeDeadProgConventions _ p2 c).2.2.2.1
            (Flapjack.WordAlloc.fullSsaCcTrans_distinctTarReg n p1))))
  -- `noAlloc` and `noInstall` propagation along `p0 .. p7`
  have hna0 : noAllocSubprogsHOL p0 = true := by
    rw [noAllocSubprogsHOL_eq_notCreated] at hna ⊢; exact WordConvs.notCreated_compileExp _ prog hna
  have hni0 : noInstallSubprogsHOL p0 = true := by
    rw [noInstallSubprogsHOL_eq_notCreated] at hni ⊢; exact WordConvs.notCreated_compileExp _ prog hni
  have hna1 : noAllocSubprogsHOL p1 = true := by
    rw [noAllocSubprogsHOL_eq_notCreated] at hna0 ⊢; exact WordConvs.notCreated_instSelect _ _ _ p0 hna0
  have hni1 : noInstallSubprogsHOL p1 = true := by
    rw [noInstallSubprogsHOL_eq_notCreated] at hni0 ⊢; exact WordConvs.notCreated_instSelect _ _ _ p0 hni0
  have hna2 : noAllocSubprogsHOL p2 = true := by
    rw [noAllocSubprogsHOL_eq_notCreated] at hna1 ⊢; exact WordConvs.notCreated_fullSsaCcTrans _ n p1 hna1
  have hni2 : noInstallSubprogsHOL p2 = true := by
    rw [noInstallSubprogsHOL_eq_notCreated] at hni1 ⊢; exact WordConvs.notCreated_fullSsaCcTrans _ n p1 hni1
  have hna3 : noAllocSubprogsHOL p3 = true := by
    rw [noAllocSubprogsHOL_eq_notCreated] at hna2 ⊢; exact WordConvs.removeDeadProg_notCreatedSubprogs _ p2 hna2
  have hni3 : noInstallSubprogsHOL p3 = true := by
    rw [noInstallSubprogsHOL_eq_notCreated] at hni2 ⊢; exact WordConvs.removeDeadProg_notCreatedSubprogs _ p2 hni2
  have hna3' : noAllocSubprogsHOL (Compiler.Backend.WordCse.wordCommonSubexpElim p3) = true := by
    rw [noAllocSubprogsHOL_eq_notCreated] at hna3 ⊢; exact WordConvs.word_common_subexp_elim_not_created_subprogs _ p3 hna3
  have hni3' : noInstallSubprogsHOL (Compiler.Backend.WordCse.wordCommonSubexpElim p3) = true := by
    rw [noInstallSubprogsHOL_eq_notCreated] at hni3 ⊢; exact WordConvs.word_common_subexp_elim_not_created_subprogs _ p3 hni3
  have hna4 : noAllocSubprogsHOL p4 = true := by
    rw [noAllocSubprogsHOL_eq_notCreated] at hna3' ⊢; exact WordConvs.copy_prop_not_created_subprogs _ _ hna3'
  have hni4 : noInstallSubprogsHOL p4 = true := by
    rw [noInstallSubprogsHOL_eq_notCreated] at hni3' ⊢; exact WordConvs.copy_prop_not_created_subprogs _ _ hni3'
  have hna5 : noAllocSubprogsHOL p5 = true := by
    rw [noAllocSubprogsHOL_eq_notCreated] at hna4 ⊢; exact WordConvs.notCreated_threeToTwoRegProg _ t p4 hna4
  have hni5 : noInstallSubprogsHOL p5 = true := by
    rw [noInstallSubprogsHOL_eq_notCreated] at hni4 ⊢; exact WordConvs.notCreated_threeToTwoRegProg _ t p4 hni4
  have hna6 : noAllocSubprogsHOL p6 = true := by
    rw [noAllocSubprogsHOL_eq_notCreated] at hna5 ⊢; exact WordConvs.notCreated_removeUnreach _ p5 hna5
  have hni6 : noInstallSubprogsHOL p6 = true := by
    rw [noInstallSubprogsHOL_eq_notCreated] at hni5 ⊢; exact WordConvs.notCreated_removeUnreach _ p5 hni5
  have hna7 : noAllocSubprogsHOL p7 = true := by
    rw [noAllocSubprogsHOL_eq_notCreated] at hna6 ⊢; exact WordConvs.removeDeadProg_notCreatedSubprogs _ p6 hna6
  have hni7 : noInstallSubprogsHOL p7 = true := by
    rw [noInstallSubprogsHOL_eq_notCreated] at hni6 ⊢; exact WordConvs.removeDeadProg_notCreatedSubprogs _ p6 hni6
  -- Evaluation chain along `prog → p0 → p1 → p2 → p3 → p3' → p4 → p5 → p6 → p7` at `st`
  -- Step 0: `prog` at `st`
  rcases hrun : evaluate prog st with ⟨res, rst⟩
  rw [hrun] at hne; dsimp only at hne
  -- Step 1: `compileExp`
  have e0 : evaluate p0 st = (res, rst) := compile_exp_thm prog st rst res ⟨hrun, hne, hgc⟩
  have b0 : wordRvBudget Sc Sl Sr p0 st = wordRvBudget Sc Sl Sr prog st :=
    wordRvBudget_compileExp Sc Sl Sr prog st hgc
  -- Step 2: `instSelect`
  have hb : everyVarHOL (fun x => decide (x < maxVarHOL p0 + 1)) p0 = true :=
    everyVarMono _ p0 _ ⟨fun x hx => by simp only [decide_eq_true_eq] at hx ⊢; omega, maxVarMax p0⟩
  obtain ⟨loc1, e1, _⟩ := Compiler.Backend.WordInst.inst_select_thm c (maxVarHOL p0 + 1) p0
    st res rst st.locals ⟨e0, hb, hne, fun _ _ => rfl⟩
  have b1 : wordRvBudget Sc Sl Sr p1 st = wordRvBudget Sc Sl Sr p0 st :=
    wordRvBudget_instSelect Sc Sl Sr c (maxVarHOL p0 + 1) p0 st res rst st.locals e0 hb hne (fun _ _ => rfl)
  -- Step 3: `fullSsaCcTrans` (get `p2` non-error via `fullSsaCcTransCorrect` + `permute_swap_lemma3`)
  have b2 : wordRvBudget Sc Sl Sr p2 st = wordRvBudget Sc Sl Sr p1 st :=
    wordRvBudget_fullSsaCcTrans Sc Sl Sr p1 st n hdom hna1 hni1 hca hci hd (by rw [e1]; exact hne)
  obtain ⟨permS, hS⟩ := fullSsaCcTransCorrect p1 st n hdom
  have hS3 := permute_swap_lemma3 p1 st permS []
  rw [e1] at hS3
  obtain ⟨_, _, hrun1P, _⟩ := hS3 ⟨hne, hca, hna1, hci, hni1, hd⟩
  dsimp only at hS; rw [hrun1P] at hS; dsimp only at hS; rw [if_neg hne] at hS
  rcases e2 : evaluate p2 st with ⟨res2, rst2⟩
  rw [e2] at hS; dsimp only at hS
  have hres2 : res = res2 := hS.1; subst hres2
  -- Step 4: first `removeDeadProg`
  obtain ⟨t3, e3, _⟩ := Flapjack.WordAlloc.evaluateRemoveDeadProg p2 st rst2 res ⟨flat2, e2, hne⟩
  have b3 : wordRvBudget Sc Sl Sr p3 st = wordRvBudget Sc Sl Sr p2 st :=
    wordRvBudget_removeDeadProg Sc Sl Sr p2 st rst2 res flat2 e2 hne
  -- Step 5: `wordCommonSubexpElim`
  have e3' : evaluate (Compiler.Backend.WordCse.wordCommonSubexpElim p3) st = (res, { rst2 with locals := t3 }) :=
    Compiler.Backend.WordCse.word_common_subexp_elim_correct p3 st res _ ⟨e3, flat3, hne⟩
  have b3' : wordRvBudget Sc Sl Sr (Compiler.Backend.WordCse.wordCommonSubexpElim p3) st =
      wordRvBudget Sc Sl Sr p3 st :=
    wordRvBudget_wordCommonSubexpElim Sc Sl Sr p3 st res _ e3 flat3 hne
  -- Step 6: `copyProp`
  have e4 : evaluate p4 st = (res, { rst2 with locals := t3 }) := by
    rw [show p4 = Compiler.Backend.WordCopy.copyProp (Compiler.Backend.WordCse.wordCommonSubexpElim p3) from rfl,
      Compiler.Backend.WordCopy.evaluateCopyProp (by rw [e3']; exact hne), e3']
  have b4 : wordRvBudget Sc Sl Sr p4 st =
      wordRvBudget Sc Sl Sr (Compiler.Backend.WordCse.wordCommonSubexpElim p3) st :=
    wordRvBudget_copyProp Sc Sl Sr _ st res _ e3' hne
  -- Step 7: `threeToTwoRegProg`
  have e5 : evaluate p5 st = (res, { rst2 with locals := t3 }) :=
    Compiler.Backend.WordInst.evaluate_three_to_two_reg_prog p4 st res _ t ⟨e4, hne, dist4⟩
  have b5 : wordRvBudget Sc Sl Sr p5 st = wordRvBudget Sc Sl Sr p4 st :=
    wordRvBudget_threeToTwoRegProg Sc Sl Sr t p4 st res _ e4 hne dist4
  -- Step 8: `removeUnreach`
  have e6 : evaluate p6 st = (res, { rst2 with locals := t3 }) :=
    Compiler.Backend.WordUnreach.evaluateRemoveUnreach p5 st res _ ⟨e5, hne⟩
  have b6 : wordRvBudget Sc Sl Sr p6 st = wordRvBudget Sc Sl Sr p5 st :=
    wordRvBudget_removeUnreach Sc Sl Sr p5 st res _ e5 hne
  -- Step 9: second `removeDeadProg`
  obtain ⟨t7, e7, _⟩ := Flapjack.WordAlloc.evaluateRemoveDeadProg p6 st _ res ⟨flat6, e6, hne⟩
  have b7 : wordRvBudget Sc Sl Sr p7 st = wordRvBudget Sc Sl Sr p6 st :=
    wordRvBudget_removeDeadProg Sc Sl Sr p6 st _ res flat6 e6 hne
  -- Step 10: `wordAlloc`
  have b8 : wordRvBudget Sc Sl Sr (Flapjack.WordAlloc.wordAlloc name c a k p7 col) st =
      wordRvBudget Sc Sl Sr p7 st :=
    wordRvBudget_wordAlloc Sc Sl Sr name c a p7 k col st
      (evenStartingLocals_of_domain _ _ hdom) wf7 hna7 hni7 hca hci hd (by rw [e7]; exact hne)
  rw [b8, b7, b6, b5, b4, b3', b3, b2, b1, b0]

end CompileSingleBudget

end InitECandidate.Solver.RvBound
