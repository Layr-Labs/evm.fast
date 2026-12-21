import Flapjack.Compiler.Backend.WordToWord.Proofs.NoInstallCompileSingle
import Flapjack.Compiler.Backend.WordToWord.Proofs.CompileSemantics
import Flapjack.Misc.Sptree.FromList2
import InitECandidate.Solver.RvBound.WordToWordSSA
import InitECandidate.Solver.Compiler.FrontEnd.WordToWord

/-!
# `word_to_word` RISC-V budget preservation — full code-table lift

Lifts `wordRvBudget_compileSingle` over `codeRel` (mirroring
`WordToWord.no_install_no_alloc_compile_single_correct` and
`FrontEnd.wordToWord_lockStep`):

* `wordRvBudget_codeRel`: for any program `p` and state `s` without `Alloc` or
  `Install`, running on a `codeRel`-related code table `l` with the same domain
  has the exact same `wordRvBudget`.
* `wordToWord_rvBudget`: entry-level theorem matching `FrontEnd.wordToWord_lockStep`.
-/

namespace InitECandidate.Solver.RvBound

open Flapjack
open Flapjack.WordSemStateFiniteExact
open Flapjack.WordProps
open Flapjack.Compiler.Backend.WordAlloc
open Flapjack.Compiler.Backend.WordToWord
open Flapjack.Compiler.Encoders.Asm

section CodeRelBudget
variable {width : Nat} [NeZero width] {C F : Type}
variable (Sc Sl Sr : Nat)

/-- A code table related by `codeRel` to one without `Alloc`, with the same domain,
has no `Alloc` (mirroring `noInstallCode_of_codeRel`). -/
theorem noAllocCode_of_codeRel
    (code l : Spt (Nat × WordLangProgHOL (BitVec width))) (hrel : codeRel code l)
    (hdom : sptDomain code = sptDomain l) (hc : noAllocCode code) : noAllocCode l := by
  intro k n p hk
  have hm : (sptLookup k code).isSome = true := by
    have := congrFun hdom k; simp only [sptDomain] at this; rw [this, hk]; rfl
  rcases hv : sptLookup k code with _ | ⟨ar, e⟩
  · rw [hv] at hm; cases hm
  obtain ⟨col, t, kk, a, c, h⟩ := hrel k _ hv
  rw [hk] at h
  have hp : p = (compileSingle t kk a c ((k, ar, e), col)).2.2 := congrArg (·.2) (Option.some.inj h)
  have he := hc k ar e hv
  rw [hp, noAllocSubprogsHOL_eq_notCreated]
  rw [noAllocSubprogsHOL_eq_notCreated] at he
  exact WordConvs.compile_single_not_created_subprogs _ t kk a c ((k, ar, e), col) he

private theorem stackNodup_pushEnv (s : WordSemStateFiniteExact width C F)
    (envs : Spt (WordLocW width) × Spt (WordLocW width))
    (h : Option (Nat × WordLangProgHOL (BitVec width) × Nat × Nat))
    (hd : stackNodup s.stack) :
    stackNodup (pushEnv envs h s).stack := by
  obtain ⟨_, _, _, hstk⟩ := pushEnv_swap s s.permute s.stack (permStack_refl_of_stackNodup hd) envs h
  exact stackNodup_of_permStack_right hstk

private theorem wordStateEqRel_sameLocals_eq {s t : WordSemStateFiniteExact width C F}
    (hw : Flapjack.WordAlloc.wordStateEqRel s t) (hl : s.locals = t.locals) :
    t = { s with permute := t.permute } := by
  have h := Flapjack.WordAlloc.wsrEq hw
  rw [← hl] at h
  exact h.symm

/-- `wordRvBudget` is preserved when replacing `s.code` by a `codeRel`-related table `l`. -/
theorem wordRvBudget_codeRel :
    ∀ (p : WordLangProgHOL (BitVec width)) (s : WordSemStateFiniteExact width C F)
      (l : Spt (Nat × WordLangProgHOL (BitVec width))),
      codeRel s.code l → sptDomain s.code = sptDomain l →
      noAllocSubprogsHOL p = true → noInstallSubprogsHOL p = true →
      noAllocCode s.code → noInstallCode s.code →
      Compiler.Backend.WordSimp.gcFunConstOk s.gcFun →
      stackNodup s.stack →
      (evaluate p s).1 ≠ some .error →
      wordRvBudget Sc Sl Sr p { s with code := l } = wordRvBudget Sc Sl Sr p s := by
  intro p s l hrel hdom hna hni hca hci hgc hd hne
  induction hcl : (s.termdep, s.clock, sizeOf p) using
      (Prod.lex Nat.lt_wfRel (Prod.lex Nat.lt_wfRel Nat.lt_wfRel)).wf.induction
      generalizing p s l with
  | _ mm ih =>
  subst hcl
  have ih' : ∀ q u l',
      Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·)) (u.termdep, u.clock, sizeOf q)
        (s.termdep, s.clock, sizeOf p) →
      codeRel u.code l' → sptDomain u.code = sptDomain l' →
      noAllocSubprogsHOL q = true → noInstallSubprogsHOL q = true →
      noAllocCode u.code → noInstallCode u.code →
      Compiler.Backend.WordSimp.gcFunConstOk u.gcFun →
      stackNodup u.stack →
      (evaluate q u).1 ≠ some .error →
      wordRvBudget Sc Sl Sr q { u with code := l' } = wordRvBudget Sc Sl Sr q u :=
    fun q u l' hlt h1 h2 h3 h4 h5 h6 h7 h8 h9 =>
      ih _ hlt q u l' h1 h2 h3 h4 h5 h6 h7 h8 h9 rfl
  have hcal : noAllocCode l := noAllocCode_of_codeRel s.code l hrel hdom hca
  have hcil : noInstallCode l := noInstallCode_of_codeRel s.code l hrel hdom hci
  cases p with
  | mustTerminate q =>
    simp only [noAllocSubprogsHOL, noInstallSubprogsHOL, notCreatedSubprogsWithMemOp] at hna hni
    rw [wordRvBudget, wordRvBudget]
    by_cases hz : s.termdep = 0
    · simp [hz]
    · simp only [hz, ↓reduceDIte]
      let smt : WordSemStateFiniteExact width C F :=
        { s with clock := wordSemMustTerminateLimit width, termdep := s.termdep - 1 }
      have hqne : (evaluate q smt).1 ≠ some .error := by
        rcases hq : evaluate q smt with ⟨rq, sq⟩
        have he := evaluate_mustTerminate_run q s hz rq sq hq
        rw [he] at hne; rintro rfl; simp at hne
      exact ih' q smt l (Prod.Lex.left _ _ (by simp [smt]; omega)) hrel hdom hna hni hca hci hgc hd hqne
  | seq c1 c2 =>
    have hna0 := hna; have hni0 := hni
    simp only [noAllocSubprogsHOL, noInstallSubprogsHOL, notCreatedSubprogsWithMemOp,
      Bool.and_eq_true] at hna hni
    obtain ⟨p1, hp1⟩ := no_install_no_alloc_compile_single_correct c1 s l
      ⟨hrel, hni.1, hna.1, hci, hca, hdom, hgc⟩
    rw [← wordRvBudget_permute Sc Sl Sr (.seq c1 c2) s p1 hne hna0 hni0 hca hci hd]
    have hneP : (evaluate (.seq c1 c2) { s with permute := p1 }).1 ≠ some .error := by
      rcases he : evaluate (.seq c1 c2) s with ⟨r, s'⟩
      rw [he] at hne
      have h3 := permute_swap_lemma3 (.seq c1 c2) s p1 []
      rw [he] at h3
      obtain ⟨_, _, hrun, _⟩ := h3 ⟨hne, hca, hna0, hci, hni0, hd⟩
      rw [hrun]; exact hne
    rw [wordRvBudget_seq_eq, wordRvBudget_seq_eq]
    rcases he1 : evaluate c1 { s with permute := p1 } with ⟨r1, s1⟩
    have hr1 : r1 ≠ some .error := by
      rintro rfl; rw [evaluate_seq_run c1 c2 _ _ s1 he1] at hneP; exact hneP rfl
    rw [he1] at hp1; dsimp only at hp1; rw [if_neg hr1] at hp1
    rcases he1l : evaluate c1 { s with code := l } with ⟨r1l, s1l⟩
    rw [he1l] at hp1; dsimp only at hp1
    obtain ⟨hr1eq, hrel1, hdom1, hs1leq⟩ := hp1
    subst r1l
    have hcode1 : s1.code = s.code := by
      have := code_evaluate c1 { s with permute := p1 } hni.1 hci; rw [he1] at this; exact this
    have hcode1l : s1l.code = l := by
      have := code_evaluate c1 { s with code := l } hni.1 hcil; rw [he1l] at this; exact this
    have hgc1 : s1.gcFun = s.gcFun := (evaluate_consts c1 { s with permute := p1 } r1 s1 he1).1.symm
    have hne1l : (evaluate c1 { s with code := l }).1 ≠ some .error := by rw [he1l]; exact hr1
    have hb1 : wordRvBudget Sc Sl Sr c1 { s with code := l } =
        wordRvBudget Sc Sl Sr c1 { s with permute := p1 } := by
      rw [← wordRvBudget_permute Sc Sl Sr c1 { s with code := l } p1 hne1l hna.1 hni.1 hcal hcil hd]
      exact ih' c1 { s with permute := p1 } l
        (Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega))) hrel hdom hna.1 hni.1 hca hci hgc hd
        (by rw [he1]; exact hr1)
    cases r1 with
    | some _ => exact hb1
    | none =>
      have hclk1 := evaluate_clock c1 { s with permute := p1 } none s1 he1
      have hd1 : stackNodup s1.stack := stackNodup_evaluate he1 hr1 hna.1 hni.1 hca hci hd
      have hne2 : (evaluate c2 s1).1 ≠ some .error := by
        rw [evaluate_seq_run c1 c2 _ none s1 he1] at hneP; simpa using hneP
      have hlt2 : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
          (s1.termdep, s1.clock, sizeOf c2) (s.termdep, s.clock, sizeOf (WordLangProgHOL.seq c1 c2)) := by
        rw [hclk1.2]
        rcases Nat.lt_or_eq_of_le hclk1.1 with hlt | heq
        · exact Prod.Lex.right _ (Prod.Lex.left _ _ hlt)
        · exact heq ▸ Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega))
      rw [hs1leq, hcode1l]
      have hb2 := ih' c2 s1 l hlt2 (hcode1 ▸ hrel) (hcode1 ▸ hdom) hna.2 hni.2
        (hcode1 ▸ hca) (hcode1 ▸ hci) (hgc1 ▸ hgc) hd1 hne2
      simp only [hb1, hb2]
  | ite cmp r1 ri c1 c2 =>
    simp only [noAllocSubprogsHOL, noInstallSubprogsHOL, notCreatedSubprogsWithMemOp,
      Bool.and_eq_true] at hna hni
    rw [wordRvBudget_ite_eq, wordRvBudget_ite_eq]
    have hgx : getVar r1 { s with code := l } = getVar r1 s := rfl
    have hgy : getVarImm ri { s with code := l } = getVarImm ri s := by cases ri <;> rfl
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
            exact ih' c2 s l (Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega)))
              hrel hdom hna.2 hni.2 hca hci hgc hd hne
          · simp only [hc] at hne ⊢
            exact ih' c1 s l (Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega)))
              hrel hdom hna.1 hni.1 hca hci hgc hd hne
  | loop names body exitNames =>
    have hna0 := hna; have hni0 := hni
    simp only [noAllocSubprogsHOL, noInstallSubprogsHOL, notCreatedSubprogsWithMemOp] at hna hni
    have hht := (evaluate_def_rebound (width := width) (C := C) (F := F)).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1
    cases hcs : cutState (names, .ln) s with
    | none => rw [hht, hcs] at hne; exact absurd rfl hne
    | some s0 =>
      have ⟨env, hce, hs0eq⟩ : ∃ env, wordSemCutEnv (names, .ln) s.locals = some env ∧
          s0 = { s with locals := env } := by
        unfold cutState at hcs; cases h : wordSemCutEnv (names, .ln) s.locals with
        | none => simp [h] at hcs
        | some e => simp [h] at hcs; exact ⟨e, rfl, hcs.symm⟩
      subst hs0eq
      obtain ⟨p1, hp1⟩ := no_install_no_alloc_compile_single_correct body { s with locals := env } l
        ⟨hrel, hni, hna, hci, hca, hdom, hgc⟩
      rw [← wordRvBudget_permute Sc Sl Sr (.loop names body exitNames) s p1 hne hna0 hni0 hca hci hd]
      have hneP : (evaluate (.loop names body exitNames) { s with permute := p1 }).1 ≠ some .error := by
        rcases he : evaluate (.loop names body exitNames) s with ⟨r, s'⟩
        rw [he] at hne
        have h3 := permute_swap_lemma3 (.loop names body exitNames) s p1 []
        rw [he] at h3
        obtain ⟨_, _, hrun, _⟩ := h3 ⟨hne, hca, hna0, hci, hni0, hd⟩
        rw [hrun]; exact hne
      have hcsP : cutState (names, .ln) { s with permute := p1 } = some { s with locals := env, permute := p1 } := by
        rw [cutState_withPermute, hcs]; rfl
      have hcsL : cutState (names, .ln) { s with code := l } = some { s with locals := env, code := l } := by
        simp [cutState, hce]
      rw [wordRvBudget, wordRvBudget, hcsL, hcsP]
      simp only [fix_clock_evaluate]
      rcases hb : evaluate body { s with locals := env, permute := p1 } with ⟨r1, s1⟩
      rw [hht, hcsP] at hneP; simp only [fix_clock_evaluate, hb] at hneP
      have hr1 : r1 ≠ some .error := by rintro rfl; simp [wordSemContLoop, wordSemExitLoop] at hneP
      have hstP : ({ { s with locals := env } with permute := p1 } : WordSemStateFiniteExact width C F) =
          { s with locals := env, permute := p1 } := rfl
      rw [hstP, hb] at hp1; dsimp only at hp1; rw [if_neg hr1] at hp1
      rcases hbl : evaluate body { s with locals := env, code := l } with ⟨r1l, s1l⟩
      have hstL : ({ { s with locals := env } with code := l } : WordSemStateFiniteExact width C F) =
          { s with locals := env, code := l } := rfl
      rw [hstL, hbl] at hp1; dsimp only at hp1
      obtain ⟨hr1eq, _, _, hs1leq⟩ := hp1
      subst r1l
      have hne1l : (evaluate body { s with locals := env, code := l }).1 ≠ some .error := by
        rw [hbl]; exact hr1
      have hb1 : wordRvBudget Sc Sl Sr body { s with locals := env, code := l } =
          wordRvBudget Sc Sl Sr body { s with locals := env, permute := p1 } := by
        rw [← wordRvBudget_permute Sc Sl Sr body { s with locals := env, code := l } p1 hne1l hna hni hcal hcil hd]
        exact ih' body { s with locals := env, permute := p1 } l
          (Prod.Lex.right _ (Prod.Lex.right _ (by simp; omega))) hrel hdom hna hni hca hci hgc hd
          (by rw [hb]; exact hr1)
      rw [hb1]
      by_cases hcont : wordSemContLoop r1 = true
      · simp only [hcont, ↓reduceIte] at hneP ⊢
        have hclkEq : s1l.clock = s1.clock := by rw [hs1leq]
        by_cases hz : s1.clock = 0
        · simp [hz, hclkEq]
        · have hzl : s1l.clock ≠ 0 := by rw [hclkEq]; exact hz
          simp only [hz, hzl, ↓reduceDIte, wordSemSTOP] at hneP ⊢
          have hclk1 := evaluate_clock body { s with locals := env, permute := p1 } r1 s1 hb
          have hcode1 : s1.code = s.code := by
            have := code_evaluate body { s with locals := env, permute := p1 } hni hci
            rw [hb] at this; exact this
          have hcode1l : s1l.code = l := by
            have := code_evaluate body { s with locals := env, code := l } hni hcil
            rw [hbl] at this; exact this
          have hgc1 : s1.gcFun = s.gcFun :=
            (evaluate_consts body { s with locals := env, permute := p1 } r1 s1 hb).1.symm
          have hd1 : stackNodup (decClock s1).stack := by
            show stackNodup s1.stack; exact stackNodup_evaluate hb hr1 hna hni hca hci hd
          have hltL : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
              ((decClock s1).termdep, (decClock s1).clock, sizeOf (WordLangProgHOL.loop names body exitNames))
              (s.termdep, s.clock, sizeOf (WordLangProgHOL.loop names body exitNames)) := by
            rw [show (decClock s1).termdep = s.termdep by simp [decClock]; exact hclk1.2]
            have h1 := hclk1.1; dsimp only at h1
            exact Prod.Lex.right _ (Prod.Lex.left _ _ (by simp [decClock]; omega))
          have hdecL : decClock s1l = { decClock s1 with code := l } := by
            rw [hs1leq, hcode1l]; rfl
          rw [hdecL]
          have hb2 := ih' (.loop names body exitNames) (decClock s1) l hltL
            (hcode1 ▸ hrel) (hcode1 ▸ hdom) hna0 hni0 (hcode1 ▸ hca) (hcode1 ▸ hci) (hgc1 ▸ hgc) hd1 hneP
          rw [hb2]
      · simp [hcont]
  | call ret dest args handler =>
    have hna0 := hna; have hni0 := hni
    have hnaRet : ∀ n names rh l1 l2, ret = some (n, names, rh, l1, l2) → noAllocSubprogsHOL rh = true := by
      intro n names rh l1 l2 hr; subst hr
      cases handler <;> simp [noAllocSubprogsHOL, notCreatedSubprogsWithMemOp] at hna <;> tauto
    have hniRet : ∀ n names rh l1 l2, ret = some (n, names, rh, l1, l2) → noInstallSubprogsHOL rh = true := by
      intro n names rh l1 l2 hr; subst hr
      cases handler <;> simp [noInstallSubprogsHOL, notCreatedSubprogsWithMemOp] at hni <;> tauto
    have hnaH : ∀ hn hp hl1 hl2, handler = some (hn, hp, hl1, hl2) → noAllocSubprogsHOL hp = true := by
      intro hn hp hl1 hl2 hh; subst hh
      cases ret <;> simp [noAllocSubprogsHOL, notCreatedSubprogsWithMemOp] at hna <;> tauto
    have hniH : ∀ hn hp hl1 hl2, handler = some (hn, hp, hl1, hl2) → noInstallSubprogsHOL hp = true := by
      intro hn hp hl1 hl2 hh; subst hh
      cases ret <;> simp [noInstallSubprogsHOL, notCreatedSubprogsWithMemOp] at hni <;> tauto
    have hne0 := hne
    rw [evaluate_call_eq] at hne0
    cases hgv : getVars args s with
    | none => simp [hgv] at hne0
    | some xs =>
      simp only [hgv] at hne0
      by_cases hbad : wordSemBadDestArgs dest args = true
      · simp [hbad] at hne0
      simp only [hbad, Bool.false_eq_true, ↓reduceIte] at hne0
      cases hfc : wordSemFindCode dest (wordSemAddRetLoc ret xs) s.code s.stackSize with
      | none => simp [hfc] at hne0
      | some triple =>
        rcases triple with ⟨args1, prog, ss⟩
        simp only [hfc] at hne0
        have hrel' : ∀ n v, sptLookup n s.code = some v →
            ∃ (t : Bool) (k a : Nat) (c : AsmConfigExact width) (col : Option (Spt Nat)),
              sptLookup n l = some (compileSingle t k a c ((n, v), col)).2 := by
          intro n v hv; obtain ⟨col, t, k, a, c, h⟩ := hrel n v hv; exact ⟨t, k, a, c, col, h⟩
        obtain ⟨t, k, a, c, col, fn, prog', hcsEq, hfcL⟩ :=
          find_code_thm s l dest ret xs args1 prog ss ⟨hrel', hfc⟩
        have hprog' : prog' = (compileSingle t k a c ((fn, args1.length, prog), col)).2.2 :=
          (congrArg Prod.snd hcsEq).symm
        have hnaP : noAllocSubprogsHOL prog = true := noAllocFindCode s.code dest _ _ _ prog _ ⟨hfc, hca⟩
        have hniP : noInstallSubprogsHOL prog = true := noInstallFindCode s.code dest _ _ _ prog _ ⟨hci, hfc⟩
        rcases ret with _ | ⟨n, names, rh, l1, l2⟩
        · rcases handler with _ | hnd
          · simp only at hne0
            have hgvL : getVars args { s with code := l } = some xs := by
              rw [← getVars_congr { s with code := l } s rfl args]; exact hgv
            rw [wordRvBudget_call_eq, wordRvBudget_call_eq, hgv, hgvL]
            simp only [hbad, Bool.false_eq_true, ↓reduceIte, hfc, hfcL]
            by_cases hz : s.clock = 0
            · simp [hz]
            simp only [hz, ↓reduceIte] at hne0 ⊢
            set s0 := WordSemStateFiniteExact.callEnv args1 ss (decClock s)
            have hcalL : WordSemStateFiniteExact.callEnv args1 ss (decClock { s with code := l }) =
                { s0 with code := l } := rfl
            rw [hcalL]
            rcases heP : evaluate prog s0 with ⟨rP, s2⟩
            rw [heP] at hne0
            have hrPne : rP ≠ some .error := by rintro rfl; simp [wordSemBadFunReturn] at hne0
            -- `evaluate prog { s0 with code := l }` is also non-error
            have hnePL : (evaluate prog { s0 with code := l }).1 ≠ some .error := by
              obtain ⟨p1, hp1⟩ := no_install_no_alloc_compile_single_correct prog s0 l
                ⟨hrel, hniP, hnaP, hci, hca, hdom, hgc⟩
              have h3 := permute_swap_lemma3 prog s0 p1 []
              rw [heP] at h3
              obtain ⟨_, _, hrunP, _⟩ := h3 ⟨hrPne, hca, hnaP, hci, hniP, hd⟩
              dsimp only at hp1; rw [hrunP] at hp1; dsimp only at hp1; rw [if_neg hrPne] at hp1
              rw [hp1.1]; exact hrPne
            have hdomS0 : sptDomain ({ s0 with code := l } : WordSemStateFiniteExact width C F).locals =
                (fun key => key ∈ evenList args1.length) := sptDomainFromList2 args1
            have hcsBud : wordRvBudget Sc Sl Sr prog' { s0 with code := l } =
                wordRvBudget Sc Sl Sr prog { s0 with code := l } := by
              rw [hprog']
              exact wordRvBudget_compileSingle Sc Sl Sr t k a c fn args1.length col prog
                { s0 with code := l } hdomS0 hgc hnaP hniP hcal hcil hd hnePL
            have hltP : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
                (s0.termdep, s0.clock, sizeOf prog)
                (s.termdep, s.clock, sizeOf (WordLangProgHOL.call none dest args none : WordLangProgHOL (BitVec width))) :=
              Prod.Lex.right _ (Prod.Lex.left _ _ (by simp [s0, WordSemStateFiniteExact.callEnv, decClock]; omega))
            have hihP := ih' prog s0 l hltP hrel hdom hnaP hniP hca hci hgc hd (by rw [heP]; exact hrPne)
            rw [hcsBud, hihP]
          · simp at hne0
        · simp only at hne0
          by_cases hbadDom : sptDomainEmpty names.1 ∨ ¬ n.Nodup
          · simp [hbadDom] at hne0
          simp only [hbadDom, ↓reduceIte] at hne0
          cases hce : wordSemCutEnvs names s.locals with
          | none => simp [hce] at hne0
          | some envs =>
            simp only [hce] at hne0
            by_cases hz : s.clock = 0
            · have hgvL : getVars args { s with code := l } = some xs := by
                rw [← getVars_congr { s with code := l } s rfl args]; exact hgv
              rw [wordRvBudget_call_eq, wordRvBudget_call_eq, hgv, hgvL]
              simp only [hbad, Bool.false_eq_true, ↓reduceIte, hfc, hfcL, hbadDom, hce, hz]
            simp only [hz, ↓reduceIte] at hne0
            set s0 := WordSemStateFiniteExact.callEnv args1 ss (pushEnv envs handler (decClock s))
            have hdomS0L : sptDomain ({ s0 with code := l } : WordSemStateFiniteExact width C F).locals =
                (fun key => key ∈ evenList args1.length) := sptDomainFromList2 args1
            have hds0 : stackNodup s0.stack := stackNodup_pushEnv (decClock s) envs handler hd
            have hs0code : s0.code = s.code := by cases handler <;> rfl
            have hs0gc : s0.gcFun = s.gcFun := by cases handler <;> rfl
            have hs0clk : s0.clock = s.clock - 1 := by
              simp only [s0, WordSemStateFiniteExact.callEnv, pushEnv_clock, decClock]
            have hs0td : s0.termdep = s.termdep := by
              simp only [s0, WordSemStateFiniteExact.callEnv, pushEnv_termdep, decClock]
            -- Step 1: `compile_single_lem` at `{ s0 with code := l }` picks `perm1`
            obtain ⟨perm1, hCS⟩ := compile_single_lem t k a c fn col prog args1.length { s0 with code := l }
              ⟨hdomS0L, hs0gc ▸ hgc⟩
            -- Step 2: `no_install_no_alloc_compile_single_correct` at `{ s0 with permute := perm1 }` picks `perm2`
            obtain ⟨perm2, hNI⟩ := no_install_no_alloc_compile_single_correct prog
              { s0 with permute := perm1 } l
              ⟨hs0code ▸ hrel, hniP, hnaP, hs0code ▸ hci, hs0code ▸ hca, hs0code ▸ hdom, hs0gc ▸ hgc⟩
            -- Switch `s` to `{ s with permute := ppPerm s.permute perm2 }` so `pushEnv` keeps same frame and `s0` gets `perm2`!
            let permRoot := Flapjack.WordAlloc.ppPerm s.permute perm2
            rw [← wordRvBudget_permute Sc Sl Sr (.call (some (n, names, rh, l1, l2)) dest args handler)
              s permRoot hne hna0 hni0 hca hci hd]
            have hneP : (evaluate (.call (some (n, names, rh, l1, l2)) dest args handler)
                { s with permute := permRoot }).1 ≠ some .error := by
              rcases he : evaluate (.call (some (n, names, rh, l1, l2)) dest args handler) s with ⟨r, s'⟩
              rw [he] at hne
              have h3 := permute_swap_lemma3 (.call (some (n, names, rh, l1, l2)) dest args handler) s permRoot []
              rw [he] at h3
              obtain ⟨_, _, hrun, _⟩ := h3 ⟨hne, hca, hna0, hci, hni0, hd⟩
              rw [hrun]; exact hne
            have hgvP : getVars args { s with permute := permRoot } = some xs := by
              rw [getVars_withPermute]; exact hgv
            have hgvL : getVars args { s with code := l } = some xs := by
              rw [← getVars_congr { s with code := l } s rfl args]; exact hgv
            rw [wordRvBudget_call_eq, wordRvBudget_call_eq, hgvL, hgvP]
            simp only [hbad, Bool.false_eq_true, ↓reduceIte, hfc, hfcL, hbadDom, hce, hz]
            have hs0Peq : WordSemStateFiniteExact.callEnv args1 ss
                (pushEnv envs handler (decClock { s with permute := permRoot })) =
                { s0 with permute := perm2 } := by
              have hpp := Flapjack.WordAlloc.pushEnv_ppPerm envs handler (decClock s) s.permute perm2
              change WordSemStateFiniteExact.callEnv args1 ss
                (pushEnv envs handler { decClock s with permute := permRoot }) = _
              rw [hpp]; rfl
            have hs0Leq : WordSemStateFiniteExact.callEnv args1 ss
                (pushEnv envs handler (decClock { s with code := l })) =
                { s0 with code := l } := by cases handler <;> rfl
            rw [hs0Peq, hs0Leq]
            have hneP' : (Flapjack.WordAlloc.callRetTail n rh l1 l2 envs handler
                (evaluate prog { s0 with permute := perm2 })).1 ≠ some .error := by
              have hEq := Flapjack.WordAlloc.evaluate_call_ret_eq { s with permute := permRoot }
                n names rh l1 l2 dest args handler xs args1 prog ss envs hgvP hbad hfc hbadDom hce hz
              rw [hs0Peq] at hEq; rw [← hEq]; exact hneP
            rcases heP : evaluate prog { s0 with permute := perm2 } with ⟨rP, s2⟩
            rw [heP] at hneP'
            have hrPne : rP ≠ some .error := by rintro rfl; simp [Flapjack.WordAlloc.callRetTail] at hneP'
            -- Combine `hNI` and `hCS`
            have hs0p2 : ({ { s0 with permute := perm1 } with permute := perm2 } : WordSemStateFiniteExact width C F) =
                { s0 with permute := perm2 } := rfl
            rw [hs0p2, heP] at hNI; dsimp only at hNI; rw [if_neg hrPne] at hNI
            have hs0p1l : ({ { s0 with permute := perm1 } with code := l } : WordSemStateFiniteExact width C F) =
                { { s0 with code := l } with permute := perm1 } := rfl
            rw [hs0p1l] at hNI
            rcases heP1L : evaluate prog { { s0 with code := l } with permute := perm1 } with ⟨rP1, s2L1⟩
            rw [heP1L] at hNI; dsimp only at hNI
            obtain ⟨hrP1eq, _, _, hs2L1eq⟩ := hNI
            subst rP1
            have hcs2 : compileSingle t k a c ((fn, args1.length, prog), col) = (fn, args1.length, prog') := by
              rw [hprog']; rfl
            rw [heP1L, hcs2] at hCS; dsimp only at hCS; rw [if_neg hrPne] at hCS
            rcases heP'L : evaluate prog' { s0 with code := l } with ⟨rP', s2'⟩
            rw [heP'L] at hCS; dsimp only at hCS
            obtain ⟨hrP'eq, hwsr2, hloc2⟩ := hCS
            subst rP'
            -- Budget of `prog'` on `{ s0 with code := l }` = budget of `prog` on `{ s0 with permute := perm2 }`
            have hnePL : (evaluate prog { s0 with code := l }).1 ≠ some .error := by
              have h3 := permute_swap_lemma3 prog { { s0 with code := l } with permute := perm1 } s0.permute []
              rw [heP1L] at h3
              obtain ⟨_, _, hrun, _⟩ := h3 ⟨hrPne, hcal, hnaP, hcil, hniP, hds0⟩
              have hback : ({ { { s0 with code := l } with permute := perm1 } with permute := s0.permute } :
                  WordSemStateFiniteExact width C F) = { s0 with code := l } := rfl
              rw [hback] at hrun; rw [hrun]; exact hrPne
            have hbProg : wordRvBudget Sc Sl Sr prog' { s0 with code := l } =
                wordRvBudget Sc Sl Sr prog { s0 with permute := perm2 } := by
              have hb1 : wordRvBudget Sc Sl Sr prog' { s0 with code := l } =
                  wordRvBudget Sc Sl Sr prog { s0 with code := l } := by
                rw [hprog']
                exact wordRvBudget_compileSingle Sc Sl Sr t k a c fn args1.length col prog
                  { s0 with code := l } hdomS0L (hs0gc ▸ hgc) hnaP hniP hcal hcil hds0 hnePL
              have hb2 : wordRvBudget Sc Sl Sr prog { s0 with code := l } =
                  wordRvBudget Sc Sl Sr prog { s0 with permute := perm2 } := by
                rw [← wordRvBudget_permute Sc Sl Sr prog { s0 with code := l } perm2 hnePL hnaP hniP hcal hcil hds0]
                have hltP : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
                    (({ s0 with permute := perm2 } : WordSemStateFiniteExact width C F).termdep,
                      ({ s0 with permute := perm2 } : WordSemStateFiniteExact width C F).clock, sizeOf prog)
                    (s.termdep, s.clock, sizeOf (WordLangProgHOL.call (some (n, names, rh, l1, l2)) dest args handler)) := by
                  show Prod.Lex _ _ (s0.termdep, s0.clock, sizeOf prog) _
                  rw [hs0td]; exact Prod.Lex.right _ (Prod.Lex.left _ _ (by omega))
                exact ih' prog { s0 with permute := perm2 } l hltP
                  (hs0code ▸ hrel) (hs0code ▸ hdom) hnaP hniP (hs0code ▸ hca) (hs0code ▸ hci)
                  (hs0gc ▸ hgc) hds0 (by rw [heP]; exact hrPne)
              exact hb1.trans hb2
            have hclkP := evaluate_clock prog { s0 with permute := perm2 } rP s2 heP
            dsimp only at hclkP
            have hcode2 : s2.code = s.code := by
              have := code_evaluate prog { s0 with permute := perm2 } hniP (hs0code ▸ hci)
              rw [heP] at this; exact this.trans hs0code
            have hcode2L1 : s2L1.code = l := by
              have := code_evaluate prog { { s0 with code := l } with permute := perm1 } hniP hcil
              rw [heP1L] at this; exact this
            have hgc2 : s2.gcFun = s.gcFun :=
              (evaluate_consts prog { s0 with permute := perm2 } rP s2 heP).1.symm.trans hs0gc
            have hds2 : stackNodup s2.stack :=
              stackNodup_evaluate heP hrPne hnaP hniP (hs0code ▸ hca) (hs0code ▸ hci) hds0
            rcases rP with _ | v
            · simp [Flapjack.WordAlloc.callRetTail] at hneP'
            cases v with
            | error => exact absurd rfl hrPne
            | «break» _ => simp [Flapjack.WordAlloc.callRetTail] at hneP'
            | «continue» _ => simp [Flapjack.WordAlloc.callRetTail] at hneP'
            | timeOut | notEnoughSpace | finalFfi _ => simp [hbProg]
            | result x ys =>
              have hs2'eq : s2' = { s2 with code := l, permute := s2'.permute } := by
                have heq := wordStateEqRel_sameLocals_eq hwsr2 hloc2
                rw [hs2L1eq, hcode2L1] at heq; exact heq
              simp only [Flapjack.WordAlloc.callRetTail] at hneP'
              by_cases hbadR : x ≠ .loc l1 l2 ∨ ys.length ≠ n.length
              · rw [if_pos hbadR] at hneP'; exact absurd rfl hneP'
              simp only [hbadR, ↓reduceIte] at hneP' ⊢
              cases hpop : popEnv s2 with
              | none => rw [hpop] at hneP'; exact absurd rfl hneP'
              | some s1 =>
                rw [hpop] at hneP'; dsimp only at hneP'
                have hpop' : popEnv s2' = some { s1 with code := l, permute := s2'.permute } := by
                  rw [hs2'eq]
                  unfold popEnv at hpop ⊢
                  rcases hst : s2.stack with _ | ⟨⟨m, e0, e, opt⟩, rest⟩
                  · rw [hst] at hpop; cases hpop
                  · rw [hst] at hpop
                    cases opt with
                    | none => simp only [Option.some.injEq] at hpop; subst hpop; rfl
                    | some hh => rcases hh with ⟨h1, _, _⟩; simp only [Option.some.injEq] at hpop; subst hpop; rfl
                rw [hpop']
                by_cases hdu : sptDomainEqUnion s1.locals envs.1 envs.2
                case neg => rw [if_neg hdu] at hneP'; exact absurd rfl hneP'
                simp only [hdu, ↓reduceIte] at hneP' ⊢
                have hpopF := popEnv_fields hpop
                have hds1 : stackNodup s1.stack := by
                  unfold popEnv at hpop
                  rcases hst : s2.stack with _ | ⟨fr, rest⟩
                  · rw [hst] at hpop; cases hpop
                  · rw [hst] at hpop; rcases fr with ⟨_, _, _, opt⟩
                    cases opt with
                    | none =>
                      simp only [Option.some.injEq] at hpop; subst hpop
                      intro f hf; exact hds2 f (by rw [hst]; exact List.mem_cons_of_mem _ hf)
                    | some hh =>
                      rcases hh with ⟨_, _, _⟩; simp only [Option.some.injEq] at hpop; subst hpop
                      intro f hf; exact hds2 f (by rw [hst]; exact List.mem_cons_of_mem _ hf)
                have hltR : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
                    ((setVars n ys s1).termdep, (setVars n ys s1).clock, sizeOf rh)
                    (s.termdep, s.clock, sizeOf (WordLangProgHOL.call (some (n, names, rh, l1, l2)) dest args handler)) := by
                  rw [show (setVars n ys s1).termdep = s.termdep by
                    simp only [setVars]; rw [hpopF.2.2.2.2.2, hclkP.2, hs0td]]
                  exact Prod.Lex.right _ (Prod.Lex.left _ _ (by
                    simp only [setVars]; rw [hpopF.2.2.2.2.1]; omega))
                have hsetEq : setVars n ys { s1 with code := l, permute := s2'.permute } =
                    { { setVars n ys s1 with code := l } with permute := s2'.permute } := rfl
                rw [hsetEq]
                have hneRL : (evaluate rh { setVars n ys s1 with code := l }).1 ≠ some .error := by
                  obtain ⟨pR, hpR⟩ := no_install_no_alloc_compile_single_correct rh (setVars n ys s1) l
                    ⟨by show codeRel s1.code l; rw [hpopF.1, hcode2]; exact hrel,
                      hniRet n names rh l1 l2 rfl, hnaRet n names rh l1 l2 rfl,
                      by show noInstallCode s1.code; rw [hpopF.1, hcode2]; exact hci,
                      by show noAllocCode s1.code; rw [hpopF.1, hcode2]; exact hca,
                      by show sptDomain s1.code = sptDomain l; rw [hpopF.1, hcode2]; exact hdom,
                      by show Compiler.Backend.WordSimp.gcFunConstOk s1.gcFun; rw [hpopF.2.2.2.1, hgc2]; exact hgc⟩
                  have h3 := permute_swap_lemma3 rh (setVars n ys s1) pR []
                  rcases heR : evaluate rh (setVars n ys s1) with ⟨rR, sR⟩
                  rw [heR] at hneP' h3
                  obtain ⟨_, _, hrunR, _⟩ := h3 ⟨hneP',
                    by show noAllocCode s1.code; rw [hpopF.1, hcode2]; exact hca,
                    hnaRet n names rh l1 l2 rfl,
                    by show noInstallCode s1.code; rw [hpopF.1, hcode2]; exact hci,
                    hniRet n names rh l1 l2 rfl, hds1⟩
                  dsimp only at hpR; rw [hrunR] at hpR; dsimp only at hpR; rw [if_neg hneP'] at hpR
                  rw [hpR.1]; exact hneP'
                rw [wordRvBudget_permute Sc Sl Sr rh { setVars n ys s1 with code := l } s2'.permute
                  hneRL (hnaRet n names rh l1 l2 rfl) (hniRet n names rh l1 l2 rfl) hcal hcil hds1]
                have hbR := ih' rh (setVars n ys s1) l hltR
                  (by show codeRel s1.code l; rw [hpopF.1, hcode2]; exact hrel)
                  (by show sptDomain s1.code = sptDomain l; rw [hpopF.1, hcode2]; exact hdom)
                  (hnaRet n names rh l1 l2 rfl) (hniRet n names rh l1 l2 rfl)
                  (by show noAllocCode s1.code; rw [hpopF.1, hcode2]; exact hca)
                  (by show noInstallCode s1.code; rw [hpopF.1, hcode2]; exact hci)
                  (by show Compiler.Backend.WordSimp.gcFunConstOk s1.gcFun; rw [hpopF.2.2.2.1, hgc2]; exact hgc)
                  hds1 hneP'
                simp only [hbProg, hbR]
            | exception x y =>
              rcases handler with _ | ⟨hn, hp, hl1, hl2⟩
              · simp [hbProg]
              · have hs2'eq : s2' = { s2 with code := l, permute := s2'.permute } := by
                  have heq := wordStateEqRel_sameLocals_eq hwsr2 hloc2
                  rw [hs2L1eq, hcode2L1] at heq; exact heq
                simp only [Flapjack.WordAlloc.callRetTail] at hneP'
                by_cases hbadH : x ≠ .loc hl1 hl2
                · rw [if_pos hbadH] at hneP'; exact absurd rfl hneP'
                simp only [hbadH, ↓reduceIte] at hneP' ⊢
                rw [hs2'eq]
                by_cases hdu : sptDomainEqUnion s2.locals envs.1 envs.2
                case neg => rw [if_neg hdu] at hneP'; exact absurd rfl hneP'
                simp only [hdu, ↓reduceIte] at hneP' ⊢
                have hltH : Prod.Lex (· < ·) (Prod.Lex (· < ·) (· < ·))
                    ((setVar hn y s2).termdep, (setVar hn y s2).clock, sizeOf hp)
                    (s.termdep, s.clock, sizeOf (WordLangProgHOL.call (some (n, names, rh, l1, l2)) dest args (some (hn, hp, hl1, hl2)))) := by
                  rw [show (setVar hn y s2).termdep = s.termdep by
                    simp only [setVar]; rw [hclkP.2, hs0td]]
                  exact Prod.Lex.right _ (Prod.Lex.left _ _ (by simp only [setVar]; omega))
                have hsetEq : setVar hn y { s2 with code := l, permute := s2'.permute } =
                    { { setVar hn y s2 with code := l } with permute := s2'.permute } := rfl
                rw [hsetEq]
                have hneHL : (evaluate hp { setVar hn y s2 with code := l }).1 ≠ some .error := by
                  obtain ⟨pH, hpH⟩ := no_install_no_alloc_compile_single_correct hp (setVar hn y s2) l
                    ⟨by show codeRel s2.code l; rw [hcode2]; exact hrel,
                      hniH hn hp hl1 hl2 rfl, hnaH hn hp hl1 hl2 rfl,
                      by show noInstallCode s2.code; rw [hcode2]; exact hci,
                      by show noAllocCode s2.code; rw [hcode2]; exact hca,
                      by show sptDomain s2.code = sptDomain l; rw [hcode2]; exact hdom,
                      by show Compiler.Backend.WordSimp.gcFunConstOk s2.gcFun; rw [hgc2]; exact hgc⟩
                  have h3 := permute_swap_lemma3 hp (setVar hn y s2) pH []
                  rcases heH : evaluate hp (setVar hn y s2) with ⟨rH, sH⟩
                  rw [heH] at hneP' h3
                  obtain ⟨_, _, hrunH, _⟩ := h3 ⟨hneP',
                    by show noAllocCode s2.code; rw [hcode2]; exact hca,
                    hnaH hn hp hl1 hl2 rfl,
                    by show noInstallCode s2.code; rw [hcode2]; exact hci,
                    hniH hn hp hl1 hl2 rfl, hds2⟩
                  dsimp only at hpH; rw [hrunH] at hpH; dsimp only at hpH; rw [if_neg hneP'] at hpH
                  rw [hpH.1]; exact hneP'
                rw [wordRvBudget_permute Sc Sl Sr hp { setVar hn y s2 with code := l } s2'.permute
                  hneHL (hnaH hn hp hl1 hl2 rfl) (hniH hn hp hl1 hl2 rfl) hcal hcil hds2]
                have hbH := ih' hp (setVar hn y s2) l hltH
                  (by show codeRel s2.code l; rw [hcode2]; exact hrel)
                  (by show sptDomain s2.code = sptDomain l; rw [hcode2]; exact hdom)
                  (hnaH hn hp hl1 hl2 rfl) (hniH hn hp hl1 hl2 rfl)
                  (by show noAllocCode s2.code; rw [hcode2]; exact hca)
                  (by show noInstallCode s2.code; rw [hcode2]; exact hci)
                  (by show Compiler.Backend.WordSimp.gcFunConstOk s2.gcFun; rw [hgc2]; exact hgc)
                  hds2 hneP'
                simp only [hbProg, hbH]
  | _ => simp [wordRvBudget]

/-- **Entry-level `word_to_word` RISC-V budget preservation.**
Exact companion to `FrontEnd.wordToWord_lockStep`: the compiled Word program
has the exact same `wordRvBudget` as the uncompiled Word program at every non-error run. -/
theorem wordToWord_rvBudget (wconf : Compiler.Backend.WordToWord.Config)
    (ac : AsmConfigExact width)
    (wprog0 : List (Nat × Nat × WordLangProgHOL (BitVec width)))
    (col : List (Option (Spt Nat)))
    (wprog : List (Nat × Nat × WordLangProgHOL (BitVec width)))
    (s : WordSemStateFiniteExact width C F) (start : Nat)
    (t : WordSemStateFiniteExact width C F)
    (hcomp : Compiler.Backend.WordToWord.compile wconf ac wprog0 = (col, wprog))
    (hgc : Compiler.Backend.WordSimp.gcFunConstOk s.gcFun)
    (hnic : noInstallCode s.code) (hnac : noAllocCode s.code)
    (hnmc : noMtCode (sptFromAList wprog0)) (hstack : s.stack = [])
    (htc : t.code = sptFromAList wprog) (ht : t = { s with code := t.code })
    (hsc : s.code = sptFromAList wprog0)
    (k : Nat)
    (hne : (InitECandidate.Solver.Compiler.FrontEnd.wordRun s start k).1 ≠ some .error) :
    wordRvBudget Sc Sl Sr (.call none (some start) [0] none) { t with clock := k } =
      wordRvBudget Sc Sl Sr (.call none (some start) [0] none) { s with clock := k } := by
  have hext := code_rel_ext_word_to_word ac wprog0 wconf col wprog hcomp
  have hrel0 := no_mt_code_rel_ext _ _ ⟨hnmc, hext⟩
  have hdom0 : sptDomain (sptFromAList wprog0) = sptDomain (sptFromAList wprog) := by
    simp only [Compiler.Backend.WordToWord.compile, Prod.mk.injEq] at hcomp
    obtain ⟨-, rfl⟩ := hcomp
    funext n; simp only [sptDomain, sptLookup_sptFromAList]
    rw [sptAListLookup_isSome_map_fullCompileSingle _ _ _ _ wprog0 _ (compile_zip_length wconf wprog0)]
  rw [htc] at ht; subst ht
  rw [← hsc] at hrel0 hdom0
  have hd : stackNodup ({ s with clock := k } : WordSemStateFiniteExact width C F).stack := by
    intro fr hfr; change fr ∈ s.stack at hfr; rw [hstack] at hfr; cases hfr
  exact wordRvBudget_codeRel Sc Sl Sr (.call none (some start) [0] none) { s with clock := k }
    (sptFromAList wprog) hrel0 hdom0 rfl rfl hnac hnic hgc hd hne

end CodeRelBudget

end InitECandidate.Solver.RvBound
