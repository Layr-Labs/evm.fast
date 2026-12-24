import InitECandidate.Solver.PanDirect.StmtCall
import InitECandidate.Solver.PanDirect.ConstPoolProof
import InitECandidate.Solver.PanDirect.FastLeafProof

/-!
# Main Statement Compiler Correctness (`StmtCorrect.lean`)

Proves `compileStmt_correct` by well-founded induction on `(panSt.clock, sizeOf p)`
unfolding `evaluateHOLFiniteState_eq_evaluate_def`, dispatching leaf statements to
`StmtLeafA`/`StmtLeafB` and compound statements to `StmtComp`/`StmtCall`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.PanSemStateFiniteExact Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget

set_option autoImplicit false
set_option linter.style.haveILetI false

/-! ## Helper: `callFFIHOL` preserves `ffi.oracle` -/

theorem callFFIHOL_ret_oracle {σ : Type} {io newFfi : HolFfiState σ} {nm : HolFfiName}
    {cfg bs outBs : List (BitVec 8)}
    (h : callFFIHOL io nm cfg bs = .ret newFfi outBs) :
    newFfi.oracle = io.oracle := by
  unfold callFFIHOL at h
  split_ifs at h
  · simp only [HolFfiResult.ret.injEq] at h; rw [← h.1]
  · cases ho : io.oracle nm io.ffiState cfg bs with
    | final _ => simp [ho] at h
    | ret ns nb =>
      simp only [ho] at h
      split_ifs at h
      simp only [HolFfiResult.ret.injEq] at h
      rw [← h.1]

private theorem panPrimop_addCarry_shape {w1 w2 w3 : BitVec 64} {v : ValueHOL 64}
    (h : panPrimopHOLExact .addCarry [.val (.word w1), .val (.word w2), .val (.word w3)] = some v) :
    v = .rStruct [.val (.word (wordAddCarryHOL w1 w2 w3).1), .val (.word (wordAddCarryHOL w1 w2 w3).2)] := by
  unfold panPrimopHOLExact at h
  simp only [Option.some.injEq] at h
  exact h.symm

private theorem shMemLoad_oracle {σ : Type} (panSt : PanSemStateFiniteExact 64 σ)
    [DecidablePred panSt.shMemaddrs] (vk : VarKind) (v : MlS) (addr : BitVec 64) (nb : Nat) :
    (shMemLoadHOLFiniteExact panSt vk v addr nb).2.ffi.oracle = panSt.ffi.oracle := by
  unfold shMemLoadHOLFiniteExact
  split_ifs
  · cases h : callFFIHOL panSt.ffi (.sharedMem .mappedRead) [BitVec.ofNat 8 nb] (panWordToBytesHOL addr false) with
    | final _ => rfl
    | ret newFfi _ => cases vk <;> exact callFFIHOL_ret_oracle h
  · rfl
  · cases h : callFFIHOL panSt.ffi (.sharedMem .mappedRead) [BitVec.ofNat 8 nb] (panWordToBytesHOL addr false) with
    | final _ => rfl
    | ret newFfi _ => cases vk <;> exact callFFIHOL_ret_oracle h
  · rfl

private theorem shMemStore_oracle {σ : Type} (panSt : PanSemStateExact 64 σ)
    [DecidablePred panSt.shMemaddrs] (valW addr : BitVec 64) (nb : Nat) :
    (shMemStoreHOLExact panSt valW addr nb).2.ffi.oracle = panSt.ffi.oracle := by
  unfold shMemStoreHOLExact
  split_ifs
  · cases h : callFFIHOL panSt.ffi (.sharedMem .mappedWrite) [BitVec.ofNat 8 nb]
        (panWordToBytesHOL valW false ++ panWordToBytesHOL addr false) with
    | final _ => rfl
    | ret newFfi _ => exact callFFIHOL_ret_oracle h
  · rfl
  · cases h : callFFIHOL panSt.ffi (.sharedMem .mappedWrite) [BitVec.ofNat 8 nb]
        ((panWordToBytesHOL valW false).take nb ++ panWordToBytesHOL addr false) with
    | final _ => rfl
    | ret newFfi _ => exact callFFIHOL_ret_oracle h
  · rfl

private theorem buildLayout_anchorPc (decls : List (DeclHOL 64)) :
    (buildLayout decls).anchorPc = bootstrapAnchorPc := rfl

private theorem envSameShapes_refl (env : LocalEnv) : EnvSameShapes env env :=
  fun _ => rfl

private def storeRetBytesLen (L : ProgLayout) (env : LocalEnv) (retSh : ShapeHOL) :
    Option (VarKind × MlS) → Nat
  | none => 0
  | some (.local, x) => match env.lookup x with
    | some slot => progBytesLen (emitStoreRetRegs R_FP slot.fpOffset (-8) (shapeWords retSh))
    | none => 0
  | some (.global, g) => match L.globalIdx g with
    | some idx => instBytes (.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx)))))
    | none => 0

private theorem progBytesLen_storeRet_eq (L : ProgLayout) (env : LocalEnv) (retSh : ShapeHOL)
    (retTarget : Option (VarKind × MlS)) :
    progBytesLen (match retTarget with
      | none => []
      | some (.local, x) => match env.lookup x with
        | some slot => emitStoreRetRegs R_FP slot.fpOffset (-8) (shapeWords retSh)
        | none => []
      | some (.global, g) => match L.globalIdx g with
        | some idx => [.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx))))]
        | none => []) = storeRetBytesLen L env retSh retTarget := by
  cases retTarget with
  | none => rfl
  | some kn =>
    rcases kn with ⟨k, n⟩
    cases k with
    | «local» => cases h : env.lookup n <;> simp [storeRetBytesLen, h, progBytesLen]
    | global => cases h : L.globalIdx n <;> simp only [storeRetBytesLen, h, progBytesLen_cons, progBytesLen_nil, Nat.add_zero]

private theorem codeLoadedAt_split_tail4 {decls : List (DeclHOL 64)} {pc : Nat}
    {p a1 a2 a3 a4 : List (HolAsm 64)}
    (h : CodeLoadedAt decls pc (p ++ a1 ++ a2 ++ a3 ++ a4)) :
    CodeLoadedAt decls pc p ∧ CodeLoadedAt decls (pc + progBytesLen p) (a1 ++ a2 ++ a3 ++ a4) := by
  have h' : CodeLoadedAt decls pc (p ++ (a1 ++ a2 ++ a3 ++ a4)) := by
    simpa only [List.append_assoc] using h
  exact codeLoadedAt_append.mp h'

private theorem codeLoadedAt_split_tail8 {decls : List (DeclHOL 64)} {pc : Nat}
    {p a1 a2 a3 a4 a5 a6 a7 a8 : List (HolAsm 64)}
    (h : CodeLoadedAt decls pc (p ++ a1 ++ a2 ++ a3 ++ a4 ++ a5 ++ a6 ++ a7 ++ a8)) :
    CodeLoadedAt decls pc p ∧
    CodeLoadedAt decls (pc + progBytesLen p) (a1 ++ a2 ++ a3 ++ a4 ++ a5 ++ a6 ++ a7 ++ a8) := by
  have h' : CodeLoadedAt decls pc (p ++ (a1 ++ a2 ++ a3 ++ a4 ++ a5 ++ a6 ++ a7 ++ a8)) := by
    simpa only [List.append_assoc] using h
  exact codeLoadedAt_append.mp h'

theorem evaluateHOLFiniteState_oracle_eq {σ : Type}
    (panSt : PanSemStateFiniteExact 64 σ) (p : ProgHOL 64)
    (res : Option (PanSemResultExact 64)) (panSt' : PanSemStateFiniteExact 64 σ)
    (h : evaluateHOLFiniteState panSt p = (res, panSt')) :
    panSt'.ffi.oracle = panSt.ffi.oracle := by
  letI : DecidablePred panSt.memaddrs := fun a => Classical.propDecidable (panSt.memaddrs a)
  letI : DecidablePred panSt.shMemaddrs := fun a => Classical.propDecidable (panSt.shMemaddrs a)
  cases p with
  | skip | «break» | «continue» | annot _ _ =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at h
    simp only [Prod.mk.injEq] at h; rw [← h.2]
  | tick =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at h
    dsimp only at h; split_ifs at h <;> (simp only [Prod.mk.injEq] at h; rw [← h.2]; rfl)
  | assign kind _ e =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at h
    dsimp only at h
    cases he : evalHOLExact panSt.toExact e with
    | none => simp only [he, Prod.mk.injEq] at h; rw [← h.2]
    | some v =>
      simp only [he] at h
      split_ifs at h <;> (simp only [Prod.mk.injEq] at h; rw [← h.2]; try (cases kind <;> rfl))
  | primitive _ op args =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at h
    dsimp only at h
    cases hel : evalListHOLExact panSt.toExact args with
    | none => simp only [hel, Prod.mk.injEq] at h; rw [← h.2]
    | some vs =>
      simp only [hel] at h
      cases hpo : panPrimopHOLExact op vs with
      | none => simp only [hpo, Prod.mk.injEq] at h; rw [← h.2]
      | some rv =>
        simp only [hpo] at h
        split_ifs at h <;> (simp only [Prod.mk.injEq] at h; rw [← h.2]; try rfl)
  | store _ _ | store32 _ _ | storeByte _ _ | «return» _ | raise _ _ =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at h
    dsimp only at h
    repeat' (first | split at h)
    all_goals (simp only [Prod.mk.injEq] at h; rw [← h.2]; try rfl)
  | shMemLoad opSize kind v addr =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at h
    dsimp only at h
    repeat' (first | split at h)
    all_goals (simp only [Prod.mk.injEq] at h; rw [← h.2]; try rfl)
    exact shMemLoad_oracle panSt kind v _ (nbOpHOL opSize)
  | shMemStore opSize addr val =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at h
    dsimp only at h
    repeat' (first | split at h)
    all_goals (simp only [Prod.mk.injEq] at h; rw [← h.2]; try rfl)
    exact shMemStore_oracle panSt.toExact _ _ (nbOpHOL opSize)
  | extCall name p1 l1 p2 l2 =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at h
    dsimp only at h
    repeat' (first | split at h)
    all_goals (simp only [Prod.mk.injEq] at h; rw [← h.2]; try rfl)
    rename_i hffi
    exact callFFIHOL_ret_oracle hffi
  | seq p1 p2 =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at h
    dsimp only at h
    cases h1 : evaluateHOLFiniteState panSt p1 with
    | mk r1 s1 =>
      rw [h1] at h; dsimp only at h
      have hclk1 := evaluateHOLFiniteState_clock_le_result panSt p1 r1 s1 h1
      have hor1 := evaluateHOLFiniteState_oracle_eq panSt p1 r1 s1 h1
      cases r1 with
      | none => exact (evaluateHOLFiniteState_oracle_eq s1 p2 res panSt' h).trans hor1
      | some _ => simp only [Prod.mk.injEq] at h; rw [← h.2]; exact hor1
  | dec x sh e body =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at h
    dsimp only at h
    cases he : evalHOLExact panSt.toExact e with
    | none => simp only [he, Prod.mk.injEq] at h; rw [← h.2]
    | some v =>
      simp only [he] at h
      split_ifs at h
      · cases hb : evaluateHOLFiniteState (setVarHOLFinite x v panSt) body with
        | mk rb sb =>
          rw [hb] at h; simp only [Prod.mk.injEq] at h; rw [← h.2]
          exact evaluateHOLFiniteState_oracle_eq (setVarHOLFinite x v panSt) body rb sb hb
      · simp only [Prod.mk.injEq] at h; rw [← h.2]
  | ite cond p1 p2 =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at h
    dsimp only at h
    cases hc : evalHOLExact panSt.toExact cond with
    | none => simp only [hc, Prod.mk.injEq] at h; rw [← h.2]
    | some vc =>
      cases vc with
      | rStruct _ | nStruct _ _ => simp only [hc, Prod.mk.injEq] at h; rw [← h.2]
      | val wl =>
        cases wl with
        | word w =>
          simp only [hc] at h
          split_ifs at h
          · exact evaluateHOLFiniteState_oracle_eq panSt p2 res panSt' h
          · exact evaluateHOLFiniteState_oracle_eq panSt p1 res panSt' h
  | «while» cond body =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at h
    dsimp only at h
    cases hc : panSt.evalHOLFinite cond with
    | none => simp only [hc, Prod.mk.injEq] at h; rw [← h.2]
    | some vc =>
      cases vc with
      | rStruct _ | nStruct _ _ => simp only [hc, Prod.mk.injEq] at h; rw [← h.2]
      | val wl =>
        cases wl with
        | word w =>
          simp only [hc] at h
          split_ifs at h with hw hclk0
          · simp only [Prod.mk.injEq] at h; rw [← h.2]; rfl
          · cases hb : evaluateHOLFiniteState (decClockHOLFinite panSt) body with
            | mk rb sb =>
              rw [hb] at h; dsimp only at h
              have hclkB := evaluateHOLFiniteState_clock_le_result (decClockHOLFinite panSt) body rb sb hb
              have hdecLt : (decClockHOLFinite panSt).clock < panSt.clock := by simp [decClockHOLFinite]; omega
              have horB := evaluateHOLFiniteState_oracle_eq (decClockHOLFinite panSt) body rb sb hb
              cases rb with
              | none => exact (evaluateHOLFiniteState_oracle_eq sb (.while cond body) res panSt' h).trans horB
              | some br =>
                cases br with
                | «continue» => exact (evaluateHOLFiniteState_oracle_eq sb (.while cond body) res panSt' h).trans horB
                | _ => simp only [Prod.mk.injEq] at h; rw [← h.2]; exact horB
          · simp only [Prod.mk.injEq] at h; rw [← h.2]
  | call info fname args =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at h
    dsimp only at h
    cases ha : evalListHOLFinite panSt args with
    | none => simp only [ha, Prod.mk.injEq] at h; rw [← h.2]
    | some argVals =>
      simp only [ha] at h
      cases hlc : lookupCodeHOLFinite panSt.code.lookup fname argVals with
      | none => simp only [hlc, Prod.mk.injEq] at h; rw [← h.2]
      | some triple =>
        rcases triple with ⟨cb, cl, rs⟩
        simp only [hlc] at h
        split_ifs at h with hclk0
        · simp only [Prod.mk.injEq] at h; rw [← h.2]; rfl
        · cases hcb : evaluateHOLFiniteState (callEntryStateHOLFinite panSt cl) cb with
          | mk rc sc =>
            rw [hcb] at h
            have hclkC := evaluateHOLFiniteState_clock_le_result (callEntryStateHOLFinite panSt cl) cb rc sc hcb
            have hceLt : (callEntryStateHOLFinite panSt cl).clock < panSt.clock := by simp [callEntryStateHOLFinite]; omega
            have horC := evaluateHOLFiniteState_oracle_eq (callEntryStateHOLFinite panSt cl) cb rc sc hcb
            cases rc with
            | none => simp only [Prod.mk.injEq] at h; rw [← h.2]; exact horC
            | some r =>
              cases r with
              | returned rv =>
                dsimp only at h
                split_ifs at h
                · cases info with
                  | none => simp only [Prod.mk.injEq] at h; rw [← h.2]; exact horC
                  | some pr =>
                    rcases pr with ⟨rt, _⟩
                    cases rt with
                    | none => simp only [Prod.mk.injEq] at h; rw [← h.2]; exact horC
                    | some kn =>
                      rcases kn with ⟨k, _⟩
                      dsimp only at h
                      split_ifs at h <;> (simp only [Prod.mk.injEq] at h; rw [← h.2]; cases k <;> exact horC)
                · simp only [Prod.mk.injEq] at h; rw [← h.2]; exact horC
              | exception eid ev =>
                cases info with
                | none => simp only [Prod.mk.injEq] at h; rw [← h.2]; exact horC
                | some pr =>
                  rcases pr with ⟨_, hand⟩
                  cases hand with
                  | none => simp only [Prod.mk.injEq] at h; rw [← h.2]; exact horC
                  | some ht =>
                    rcases ht with ⟨hid, hvar, hbody⟩
                    dsimp only at h
                    split_ifs at h
                    · cases hesh : panSt.eshapes.lookup eid with
                      | none => simp only [hesh, Prod.mk.injEq] at h; rw [← h.2]; exact horC
                      | some _ =>
                        simp only [hesh] at h
                        split_ifs at h
                        · exact (evaluateHOLFiniteState_oracle_eq (setVarHOLFinite hvar ev { sc with locals := panSt.locals }) hbody res panSt' h).trans horC
                        · simp only [Prod.mk.injEq] at h; rw [← h.2]; exact horC
                    · simp only [Prod.mk.injEq] at h; rw [← h.2]; exact horC
              | _ => simp only [Prod.mk.injEq] at h; rw [← h.2]; exact horC
  | decCall x sh fname args cont =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at h
    dsimp only at h
    cases ha : evalListHOLFinite panSt args with
    | none => simp only [ha, Prod.mk.injEq] at h; rw [← h.2]
    | some argVals =>
      simp only [ha] at h
      cases hlc : lookupCodeHOLFinite panSt.code.lookup fname argVals with
      | none => simp only [hlc, Prod.mk.injEq] at h; rw [← h.2]
      | some triple =>
        rcases triple with ⟨cb, cl, rs⟩
        simp only [hlc] at h
        split_ifs at h with hclk0
        · simp only [Prod.mk.injEq] at h; rw [← h.2]; rfl
        · cases hcb : evaluateHOLFiniteState (callEntryStateHOLFinite panSt cl) cb with
          | mk rc sc =>
            rw [hcb] at h; dsimp only at h
            have hclkC := evaluateHOLFiniteState_clock_le_result (callEntryStateHOLFinite panSt cl) cb rc sc hcb
            have hceLt : (callEntryStateHOLFinite panSt cl).clock < panSt.clock := by simp [callEntryStateHOLFinite]; omega
            have horC := evaluateHOLFiniteState_oracle_eq (callEntryStateHOLFinite panSt cl) cb rc sc hcb
            cases rc with
            | none => simp only [Prod.mk.injEq] at h; rw [← h.2]; exact horC
            | some r =>
              cases r with
              | returned rv =>
                dsimp only at h
                split_ifs at h
                · cases hco : evaluateHOLFiniteState (setVarHOLFinite x rv { sc with locals := panSt.locals }) cont with
                  | mk rco sco =>
                    rw [hco] at h; simp only [Prod.mk.injEq] at h; rw [← h.2]
                    exact (evaluateHOLFiniteState_oracle_eq (setVarHOLFinite x rv { sc with locals := panSt.locals }) cont rco sco hco).trans horC
                · simp only [Prod.mk.injEq] at h; rw [← h.2]; exact horC
              | _ => simp only [Prod.mk.injEq] at h; rw [← h.2]; exact horC
termination_by (panSt.clock, sizeOf p)
decreasing_by
  all_goals try (rename_i _hp; subst _hp)
  all_goals simp_wf
  all_goals try simp only [setVarHOLFinite, decClockHOLFinite, callEntryStateHOLFinite]
  all_goals (first
    | exact Prod.Lex.right _ (by subst_vars; simp_wf; try omega)
    | exact Prod.Lex.left _ _ (by omega)
    | (by_cases hlt : s1.clock < panSt.clock
       · exact Prod.Lex.left _ _ hlt
       · have heq : s1.clock = panSt.clock := by omega
         rw [heq]; exact Prod.Lex.right _ (by subst_vars; simp_wf; try omega)))

/-! ## Main Theorem: `compileStmt_correct` -/

set_option maxHeartbeats 2000000 in
set_option maxRecDepth 4000 in
theorem compileStmt_correct {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (budget : MlS → Nat) (M : Nat)
    (hchk : programCheck decls budget M = true)
    (hL : L = buildLayout decls)
    (hadm : (mkSubmission decls K).Admitted)
    (panSt : PanSemStateFiniteExact 64 σ) (p : ProgHOL 64)
    (env : LocalEnv) (nextSlot fw aw rem curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64) (st : AsmState 64)
    (res : Option (PanSemResultExact 64)) (panSt' : PanSemStateFiniteExact 64 σ)
    (hterm : TerminalExtOracle panSt.ffi.oracle)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hfw256 : fw ≤ 256)
    (hcfw : countFrameWords nextSlot p ≤ fw)
    (habove : EnvSlotsAbove nextSlot env)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcode : CodeLoadedAt decls curPc (compileStmt L env nextSlot curPc epiPc breakPc p))
    (hrange : PcExecRange curPc (stmtBytes L env nextSlot p))
    (hcur4 : curPc % 4 = 0) (hepi4 : epiPc % 4 = 0) (hepi63 : epiPc < 2 ^ 63)
    (hcurLeEpi : curPc + stmtBytes L env nextSlot p ≤ epiPc)
    (hfnSize : epiPc - curPc ≤ 1000000)
    (hbpc : ∀ bpc : Nat, breakPc = some bpc →
      bpc % 4 = 0 ∧ curPc + stmtBytes L env nextSlot p ≤ bpc ∧ bpc ≤ epiPc)
    (hwf : stmtWf L env nextSlot breakPc.isSome p = true)
    (hstk : stmtStackOk L budget env rem p = true)
    (hroom : stackStart + 8 * (fw + rem) ≤ (st.regs R_FP).toNat)
    (hwhileM : stmtMaxWhileTickSteps L env nextSlot p ≤ M)
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa)
    (heval : evaluateHOLFiniteState panSt p = (res, panSt'))
    (hnoErr : res ≠ some .error)
    (hnoTo : res ≠ some .timeOut) :
    panSt'.clock ≤ panSt.clock ∧
    panSt'.ffi.oracle = panSt.ffi.oracle ∧
    StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc p savedFp savedRa
      panSt st (stmtStraightSteps L env nextSlot p + M * (panSt.clock - panSt'.clock)) res panSt' := by
  revert panSt p env nextSlot fw aw rem curPc epiPc breakPc savedFp savedRa st res panSt'
    hterm hrel hfw256 hcfw habove hpc hcode hrange hcur4 hepi4 hepi63 hcurLeEpi hfnSize
    hbpc hwf hstk hroom hwhileM hwsFp hwsRa heval hnoErr hnoTo
  suffices hmain : ∀ (clk sz : Nat) (panSt : PanSemStateFiniteExact 64 σ) (p : ProgHOL 64),
      panSt.clock = clk → sizeOf p = sz →
      ∀ (env : LocalEnv) (nextSlot fw aw rem curPc epiPc : Nat) (breakPc : Option Nat)
        (savedFp savedRa : BitVec 64) (st : AsmState 64)
        (res : Option (PanSemResultExact 64)) (panSt' : PanSemStateFiniteExact 64 σ),
        TerminalExtOracle panSt.ffi.oracle →
        StateRel L decls K env fw aw 0 panSt st →
        fw ≤ 256 →
        countFrameWords nextSlot p ≤ fw →
        EnvSlotsAbove nextSlot env →
        st.pc = BitVec.ofNat 64 curPc →
        CodeLoadedAt decls curPc (compileStmt L env nextSlot curPc epiPc breakPc p) →
        PcExecRange curPc (stmtBytes L env nextSlot p) →
        curPc % 4 = 0 → epiPc % 4 = 0 → epiPc < 2 ^ 63 →
        curPc + stmtBytes L env nextSlot p ≤ epiPc →
        epiPc - curPc ≤ 1000000 →
        (∀ bpc : Nat, breakPc = some bpc →
          bpc % 4 = 0 ∧ curPc + stmtBytes L env nextSlot p ≤ bpc ∧ bpc ≤ epiPc) →
        stmtWf L env nextSlot breakPc.isSome p = true →
        stmtStackOk L budget env rem p = true →
        stackStart + 8 * (fw + rem) ≤ (st.regs R_FP).toNat →
        stmtMaxWhileTickSteps L env nextSlot p ≤ M →
        wordStoredAt st.mem (st.regs R_FP) savedFp →
        wordStoredAt st.mem (st.regs R_FP + 8) savedRa →
        evaluateHOLFiniteState panSt p = (res, panSt') →
        res ≠ some .error →
        res ≠ some .timeOut →
        panSt'.clock ≤ panSt.clock ∧
        panSt'.ffi.oracle = panSt.ffi.oracle ∧
        StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc p savedFp savedRa
          panSt st (stmtStraightSteps L env nextSlot p + M * (panSt.clock - panSt'.clock)) res panSt' by
    intro panSt p; exact hmain panSt.clock (sizeOf p) panSt p rfl rfl
  refine fun clk => Nat.strongRecOn clk (fun clk ihClk sz => Nat.strongRecOn sz (fun sz ihSz => ?_))
  intro panSt p hclkEq hszEq env nextSlot fw aw rem curPc epiPc breakPc savedFp savedRa st res panSt'
    hterm hrel hfw256 hcfw habove hpc hcode hrange hcur4 hepi4 hepi63 hcurLeEpi hfnSize
    hbpc hwf hstk hroom hwhileM hwsFp hwsRa heval hnoErr hnoTo
  have ih := fun (panSt₁ : PanSemStateFiniteExact 64 σ) (p₁ : ProgHOL 64)
      (hdec : panSt₁.clock < panSt.clock ∨ (panSt₁.clock = panSt.clock ∧ sizeOf p₁ < sizeOf p)) =>
    match hdec with
    | Or.inl hlt => ihClk panSt₁.clock (hclkEq ▸ hlt) (sizeOf p₁) panSt₁ p₁ rfl rfl
    | Or.inr ⟨heq, hsz⟩ => ihSz (sizeOf p₁) (hszEq ▸ hsz) panSt₁ p₁ (heq.trans hclkEq) rfl
  clear ihClk ihSz hclkEq hszEq
  letI : DecidablePred panSt.memaddrs := fun a => Classical.propDecidable (panSt.memaddrs a)
  letI : DecidablePred panSt.shMemaddrs := fun a => Classical.propDecidable (panSt.shMemaddrs a)
  cases p with
  | skip =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
    simp only [Prod.mk.injEq] at heval
    obtain ⟨rfl, rfl⟩ := heval
    refine ⟨Nat.le_refl _, rfl, ?_⟩
    simpa only [Nat.sub_self, Nat.mul_zero, Nat.add_zero] using
      exec_stmt_skip L decls K env nextSlot fw aw curPc epiPc breakPc savedFp savedRa panSt st
        hrel hpc hwsFp hwsRa
  | «break» =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
    simp only [Prod.mk.injEq] at heval
    obtain ⟨rfl, rfl⟩ := heval
    simp only [stmtWf, Option.isSome_iff_exists] at hwf
    obtain ⟨bpc, hbpcEq⟩ := hwf
    obtain ⟨hb4, hleB, hbLeEpi⟩ := hbpc bpc hbpcEq
    refine ⟨Nat.le_refl _, rfl, ?_⟩
    simpa only [Nat.sub_self, Nat.mul_zero, Nat.add_zero] using
      exec_stmt_break L decls K env nextSlot fw aw curPc epiPc bpc savedFp savedRa panSt st
        hrel hpc (hbpcEq ▸ hcode _ _ hrel.codeLoaded) hrange hcur4 hb4 (by omega) (by omega) (by omega)
        hwsFp hwsRa |> fun h => hbpcEq ▸ h
  | «continue» | store32 _ _ | tick | annot _ _ =>
    simp [stmtWf] at hwf
  | assign kind name e =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
    dsimp only at heval
    cases he : evalHOLExact panSt.toExact e with
    | none => simp [he] at heval; exact absurd heval.1.symm hnoErr
    | some v =>
      simp only [he] at heval
      split_ifs at heval with hval
      · simp only [Prod.mk.injEq] at heval
        obtain ⟨rfl, rfl⟩ := heval
        cases kind with
        | «local» =>
          simp only [stmtStackOk, decide_eq_true_eq] at hstk
          refine ⟨Nat.le_refl _, rfl, ?_⟩
          rw [show (setKvarHOLFinite .local name v panSt).clock = panSt.clock from rfl,
            Nat.sub_self, Nat.mul_zero, Nat.add_zero]
          exact exec_stmt_assign_local L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
            panSt st name e v hrel hpc (hcode _ _ hrel.codeLoaded) hrange hwf (by omega) he hwsFp hwsRa
        | global =>
          simp only [stmtStackOk, decide_eq_true_eq] at hstk
          refine ⟨Nat.le_refl _, rfl, ?_⟩
          rw [show (setKvarHOLFinite .global name v panSt).clock = panSt.clock from rfl,
            Nat.sub_self, Nat.mul_zero, Nat.add_zero]
          exact exec_stmt_assign_global L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
            panSt st name e v hrel hpc (hcode _ _ hrel.codeLoaded) hrange hwf (by omega) he hwsFp hwsRa
      · simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
  | store addrExp valExp =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
    dsimp only at heval
    cases ha : evalHOLExact panSt.toExact addrExp with
    | none => simp [ha] at heval; exact absurd heval.1.symm hnoErr
    | some va =>
      cases va with
      | rStruct _ | nStruct _ _ => simp [ha] at heval; exact absurd heval.1.symm hnoErr
      | val wl =>
        cases wl with
        | word addr =>
          simp only [ha] at heval
          cases hv : evalHOLExact panSt.toExact valExp with
          | none => simp [hv] at heval; exact absurd heval.1.symm hnoErr
          | some v =>
            simp only [hv] at heval
            cases hst : panMemStoresHOL addr (flattenHOL v) panSt.memaddrs panSt.memory with
            | none => simp [hst] at heval; exact absurd heval.1.symm hnoErr
            | some panMem' =>
              simp only [hst, Prod.mk.injEq] at heval
              obtain ⟨rfl, rfl⟩ := heval
              simp only [stmtStackOk, Bool.and_eq_true, decide_eq_true_eq] at hstk
              refine ⟨Nat.le_refl _, rfl, ?_⟩
              simpa only [Nat.sub_self, Nat.mul_zero, Nat.add_zero] using
                exec_stmt_store L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
                  panSt st addrExp valExp addr v panMem' hrel hpc (hcode _ _ hrel.codeLoaded) hrange
                  hwf (by omega) (by omega) ha hv hst hwsFp hwsRa
  | storeByte addrExp valExp =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
    dsimp only at heval
    cases ha : evalHOLExact panSt.toExact addrExp with
    | none => simp [ha] at heval; exact absurd heval.1.symm hnoErr
    | some va =>
      cases va with
      | rStruct _ | nStruct _ _ => simp [ha] at heval; exact absurd heval.1.symm hnoErr
      | val wlA =>
        cases wlA with
        | word addr =>
          simp only [ha] at heval
          cases hv : evalHOLExact panSt.toExact valExp with
          | none => simp [hv] at heval; exact absurd heval.1.symm hnoErr
          | some vv =>
            cases vv with
            | rStruct _ | nStruct _ _ => simp [hv] at heval; exact absurd heval.1.symm hnoErr
            | val wlV =>
              cases wlV with
              | word valW =>
                simp only [hv] at heval
                cases hst : panMemStoreByteWord8HOL panSt.memory panSt.memaddrs panSt.be addr
                    (BitVec.setWidth 8 valW) with
                | none => simp [hst] at heval; exact absurd heval.1.symm hnoErr
                | some panMem' =>
                  simp [hst] at heval
                  obtain ⟨rfl, rfl⟩ := heval
                  simp only [stmtStackOk, Bool.and_eq_true, decide_eq_true_eq] at hstk
                  have hsw : BitVec.setWidth 8 valW = BitVec.ofNat 8 valW.toNat := by
                    apply BitVec.eq_of_toNat_eq; simp
                  rw [hsw] at hst
                  refine ⟨Nat.le_refl _, rfl, ?_⟩
                  simpa only [Nat.sub_self, Nat.mul_zero, Nat.add_zero] using
                    exec_stmt_storeByte L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
                      panSt st addrExp valExp addr valW panMem' hrel hpc (hcode _ _ hrel.codeLoaded) hrange
                      hwf (by omega) (by omega) ha hv hst hwsFp hwsRa
  | «return» e =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
    dsimp only at heval
    cases he : evalHOLExact panSt.toExact e with
    | none => simp [he] at heval; exact absurd heval.1.symm hnoErr
    | some v =>
      simp only [he] at heval
      split_ifs at heval with hsz
      · simp only [Prod.mk.injEq] at heval
        obtain ⟨rfl, rfl⟩ := heval
        simp only [stmtStackOk, decide_eq_true_eq] at hstk
        refine ⟨Nat.le_refl _, rfl, ?_⟩
        rw [show (emptyLocalsHOLFinite panSt).clock = panSt.clock from rfl,
          Nat.sub_self, Nat.mul_zero, Nat.add_zero]
        exact exec_stmt_return L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
          panSt st e v hrel hpc (hcode _ _ hrel.codeLoaded) hrange hcur4 hepi4 hepi63 hcurLeEpi hfnSize
          hwf (by omega) he hwsFp hwsRa
      · simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
  | raise eid e =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
    dsimp only at heval
    cases hes : panSt.eshapes.lookup eid with
    | none => simp [hes] at heval; exact absurd heval.1.symm hnoErr
    | some esh =>
      cases he : evalHOLExact panSt.toExact e with
      | none => simp [hes, he] at heval; exact absurd heval.1.symm hnoErr
      | some v =>
        simp only [hes, he] at heval
        split_ifs at heval with hcond
        · simp only [Prod.mk.injEq] at heval
          obtain ⟨rfl, rfl⟩ := heval
          simp only [stmtStackOk, decide_eq_true_eq] at hstk
          refine ⟨Nat.le_refl _, rfl, ?_⟩
          rw [show (emptyLocalsHOLFinite panSt).clock = panSt.clock from rfl,
            Nat.sub_self, Nat.mul_zero, Nat.add_zero]
          exact exec_stmt_raise L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
            panSt st eid e v hrel hpc (hcode _ _ hrel.codeLoaded) hrange hcur4 hepi4 hepi63 hcurLeEpi hfnSize
            hwf (by omega) he hwsFp hwsRa
        · simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
  | primitive v op args =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
    cases op with
    | addCarry =>
      match args with
      | [e1, e2, e3] =>
        dsimp only at heval
        cases hel : evalListHOLExact panSt.toExact [e1, e2, e3] with
        | none => simp [hel] at heval; exact absurd heval.1.symm hnoErr
        | some vs =>
          simp only [hel] at heval
          cases hpo : panPrimopHOLExact .addCarry vs with
          | none => simp [hpo] at heval; exact absurd heval.1.symm hnoErr
          | some rv =>
            simp only [hpo] at heval
            split_ifs at heval with hvv
            · simp only [Prod.mk.injEq] at heval
              obtain ⟨rfl, rfl⟩ := heval
              -- Extract `w1, w2, w3` from `hel` and `hpo`
              simp only [evalListHOLExact] at hel
              cases he1 : evalHOLExact panSt.toExact e1 with
              | none => simp [he1] at hel
              | some v1 =>
                cases he2 : evalHOLExact panSt.toExact e2 with
                | none => simp [he1, he2] at hel
                | some v2 =>
                  cases he3 : evalHOLExact panSt.toExact e3 with
                  | none => simp [he1, he2, he3] at hel
                  | some v3 =>
                    simp only [he1, he2, he3, Option.some.injEq] at hel; subst hel
                    cases v1 with
                    | rStruct _ | nStruct _ _ => simp [panPrimopHOLExact] at hpo
                    | val wl1 => cases wl1 with | word w1 =>
                    cases v2 with
                    | rStruct _ | nStruct _ _ => simp [panPrimopHOLExact] at hpo
                    | val wl2 => cases wl2 with | word w2 =>
                    cases v3 with
                    | rStruct _ | nStruct _ _ => simp [panPrimopHOLExact] at hpo
                    | val wl3 => cases wl3 with | word w3 =>
                    have hrvEq := panPrimop_addCarry_shape hpo; subst hrvEq
                    simp only [stmtStackOk, Bool.and_eq_true, decide_eq_true_eq] at hstk
                    refine ⟨Nat.le_refl _, rfl, ?_⟩
                    rw [show (setVarHOLFinite v _ panSt).clock = panSt.clock from rfl,
                      Nat.sub_self, Nat.mul_zero, Nat.add_zero]
                    exact exec_stmt_addCarry L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
                      panSt st v e1 e2 e3 w1 w2 w3 hrel hpc (hcode _ _ hrel.codeLoaded) hrange
                      hwf (by omega) (by omega) (by omega) he1 he2 he3 hwsFp hwsRa
            · simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
      | [] | [_] | [_, _] | _ :: _ :: _ :: _ :: _ => simp [stmtWf] at hwf
  | shMemLoad opSize kind v addrExp =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
    cases opSize with
    | op8 | op16 | op32 => simp [stmtWf] at hwf
    | opW =>
      cases kind with
      | global => simp [stmtWf] at hwf
      | «local» =>
        dsimp only at heval
        cases ha : panSt.evalHOLFinite addrExp with
        | none => simp only [ha, Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
        | some va =>
          cases va with
          | rStruct _ | nStruct _ _ => simp only [ha, Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
          | val wl =>
            cases wl with
            | word addr =>
              simp only [ha] at heval
              cases hlk : lookupKvarHOLFinite .local v panSt with
              | none => simp only [hlk, Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
              | some vk =>
                cases vk with
                | rStruct _ | nStruct _ _ => simp only [hlk, Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
                | val wlk =>
                  cases wlk with
                  | word _ =>
                    simp only [hlk, Prod.mk.injEq] at heval
                    obtain ⟨hresEq, hstEq⟩ := heval
                    have hshared : panSt.shMemaddrs addr := by
                      by_contra hns
                      have herr : (shMemLoadHOLFiniteExact panSt .local v addr (nbOpHOL .opW)).1 = some .error := by
                        unfold shMemLoadHOLFiniteExact; simp [nbOpHOL, hns]
                      rw [herr] at hresEq; exact hnoErr hresEq.symm
                    have hclkEq : (shMemLoadHOLFiniteExact panSt .local v addr (nbOpHOL .opW)).2.clock = panSt.clock := by
                      unfold shMemLoadHOLFiniteExact; simp only [nbOpHOL, ↓reduceIte, hshared]
                      cases callFFIHOL panSt.ffi (.sharedMem .mappedRead) [0#8] (panWordToBytesHOL addr false) <;> rfl
                    have horEq : (shMemLoadHOLFiniteExact panSt .local v addr (nbOpHOL .opW)).2.ffi.oracle = panSt.ffi.oracle :=
                      shMemLoad_oracle panSt .local v addr (nbOpHOL .opW)
                    subst hresEq; subst hstEq
                    simp only [stmtStackOk, decide_eq_true_eq] at hstk
                    refine ⟨by rw [hclkEq], horEq, ?_⟩
                    rw [hclkEq, Nat.sub_self, Nat.mul_zero, Nat.add_zero]
                    exact exec_stmt_shMemLoad L decls K hadm (by rw [hL]; exact buildLayout_anchorPc decls)
                      env nextSlot fw aw curPc epiPc breakPc savedFp savedRa panSt st v addrExp addr
                      hrel hpc (hcode _ _ hrel.codeLoaded) hrange hcur4 hwf (by omega) ha hshared hwsFp hwsRa
  | shMemStore opSize addrExp valExp =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
    dsimp only at heval
    cases ha : evalHOLExact panSt.toExact addrExp with
    | none => simp [ha] at heval; exact absurd heval.1.symm hnoErr
    | some va =>
      cases va with
      | rStruct _ | nStruct _ _ => simp [ha] at heval; exact absurd heval.1.symm hnoErr
      | val wlA =>
        cases wlA with
        | word addr =>
          cases hv : evalHOLExact panSt.toExact valExp with
          | none => simp [ha, hv] at heval; exact absurd heval.1.symm hnoErr
          | some vv =>
            cases vv with
            | rStruct _ | nStruct _ _ => simp [ha, hv] at heval; exact absurd heval.1.symm hnoErr
            | val wlV =>
              cases wlV with
              | word valW =>
                simp only [ha, hv, Prod.mk.injEq] at heval
                obtain ⟨hresEq, hstEq⟩ := heval
                have hclkEq : (shMemStoreHOLExact panSt.toExact valW addr (nbOpHOL opSize)).2.clock = panSt.clock := by
                  unfold shMemStoreHOLExact
                  split_ifs <;> try rfl
                  all_goals (cases callFFIHOL _ _ _ _ <;> rfl)
                have horEq := shMemStore_oracle panSt.toExact valW addr (nbOpHOL opSize)
                subst hresEq; subst hstEq
                simp only [stmtStackOk, Bool.and_eq_true, decide_eq_true_eq] at hstk
                refine ⟨by change (shMemStoreHOLExact _ _ _ _).2.clock ≤ _; rw [hclkEq],
                  by change (shMemStoreHOLExact _ _ _ _).2.ffi.oracle = _; exact horEq, ?_⟩
                have hsub0 : panSt.clock - (ofExact (shMemStoreHOLExact panSt.toExact valW addr (nbOpHOL opSize)).2
                    (shMemStoreHOLExact_finiteSupport panSt.toExact valW addr (nbOpHOL opSize) panSt.toExact_finiteSupport)).clock = 0 := by
                  change panSt.clock - (shMemStoreHOLExact _ _ _ _).2.clock = 0; rw [hclkEq]; omega
                rw [hsub0, Nat.mul_zero, Nat.add_zero]
                exact exec_stmt_shMemStore L decls K hadm (by rw [hL]; exact buildLayout_anchorPc decls)
                  env nextSlot fw aw curPc epiPc breakPc savedFp savedRa panSt st opSize addrExp valExp addr valW
                  hrel hpc (hcode _ _ hrel.codeLoaded) hrange hcur4 hwf (by omega) (by omega) ha hv hwsFp hwsRa hnoErr
  | extCall name p1 l1 p2 l2 =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
    dsimp only at heval
    cases hp1 : panSt.evalHOLFinite p1 with
    | none => simp only [hp1, Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
    | some vp1 => cases vp1 with | rStruct _ | nStruct _ _ => simp only [hp1, Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr | val wlp1 => cases wlp1 with | word a1 =>
    cases hl1 : panSt.evalHOLFinite l1 with
    | none => simp only [hp1, hl1, Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
    | some vl1 => cases vl1 with | rStruct _ | nStruct _ _ => simp only [hp1, hl1, Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr | val wll1 => cases wll1 with | word n1 =>
    cases hp2 : panSt.evalHOLFinite p2 with
    | none => simp only [hp1, hl1, hp2, Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
    | some vp2 => cases vp2 with | rStruct _ | nStruct _ _ => simp only [hp1, hl1, hp2, Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr | val wlp2 => cases wlp2 with | word a2 =>
    cases hl2 : panSt.evalHOLFinite l2 with
    | none => simp only [hp1, hl1, hp2, hl2, Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
    | some vl2 => cases vl2 with | rStruct _ | nStruct _ _ => simp only [hp1, hl1, hp2, hl2, Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr | val wll2 => cases wll2 with | word n2 =>
    simp only [hp1, hl1, hp2, hl2] at heval
    cases hr1 : readBytearrayWordHOL (byteWidth := 8) a1 n1.toNat
        (panMemLoadByteWord8HOL panSt.memory panSt.memaddrs panSt.be) with
    | none => simp [hr1] at heval; exact absurd heval.1.symm hnoErr
    | some bytes1 =>
      cases hr2 : readBytearrayWordHOL (byteWidth := 8) a2 n2.toNat
          (panMemLoadByteWord8HOL panSt.memory panSt.memaddrs panSt.be) with
      | none => simp [hr1, hr2] at heval; exact absurd heval.1.symm hnoErr
      | some bytes2 =>
        simp only [hr1, hr2] at heval
        have hname : name = ofString "halt" ∨ name = ofString "trap" := by
          have hw0 := hwf
          simp only [stmtWf, Bool.and_eq_true, Option.isSome_iff_exists] at hw0
          obtain ⟨targetPc, htarget⟩ := hw0.1.1.1.1
          unfold ProgLayout.extCallPc at htarget
          split_ifs at htarget with h1 h2
          · exact Or.inl h1
          · exact Or.inr h2
        obtain ⟨ev, hcall⟩ := callFFIHOL_terminalExt panSt.ffi hterm name hname bytes1 bytes2
        simp only [hcall, Prod.mk.injEq] at heval
        obtain ⟨rfl, rfl⟩ := heval
        letI : DecidablePred ordinaryDomain := fun a => Classical.propDecidable (ordinaryDomain a)
        have hconv : ∀ (a : BitVec 64) (n : Nat) (bs : List (BitVec 8)),
            readBytearrayWordHOL (byteWidth := 8) a n (panMemLoadByteWord8HOL panSt.memory panSt.memaddrs panSt.be) = some bs →
            readBytearrayWordHOL (byteWidth := 8) a n (panMemLoadByteWord8HOL panSt.memory ordinaryDomain false) = some bs := by
          intro a n bs hr
          have hdomEq : panSt.memaddrs = ordinaryDomain := hrel.declsOk.2.1
          have hbeEq : panSt.be = false := hrel.declsOk.2.2.2.1
          have hgen : ∀ (P : BitVec 64 → Prop) (hP : panSt.memaddrs = P) (b : Bool) (hb : panSt.be = b)
              (d1 : DecidablePred panSt.memaddrs) (d2 : DecidablePred P),
              @panMemLoadByteWord8HOL 64 _ panSt.memory panSt.memaddrs d1 panSt.be =
              @panMemLoadByteWord8HOL 64 _ panSt.memory P d2 b := by
            intro P hP b hb d1 d2; subst hP; subst hb; congr 1
          rw [← hgen ordinaryDomain hdomEq false hbeEq _ _]; exact hr
        simp only [stmtStackOk, Bool.and_eq_true, decide_eq_true_eq] at hstk
        refine ⟨Nat.le_refl _, rfl, ?_⟩
        rw [show (emptyLocalsHOLFinite panSt).clock = panSt.clock from rfl,
          Nat.sub_self, Nat.mul_zero, Nat.add_zero]
        exact exec_stmt_extCall L decls K hadm (by rw [hL]; exact buildLayout_anchorPc decls)
          env nextSlot fw aw curPc epiPc breakPc savedFp savedRa panSt st
          name p1 l1 p2 l2 a1 n1 a2 n2 bytes1 bytes2 ev
          hrel hpc (hcode _ _ hrel.codeLoaded) hrange hcur4 hwf
          (by omega) (by omega) (by omega) (by omega) hp1 hl1 hp2 hl2
          (hconv a1 n1.toNat bytes1 hr1) (hconv a2 n2.toNat bytes2 hr2) hcall
  | seq p1 p2 =>
    cases hcs : matchConstStoreChain L (.seq p1 p2) with
    | some q =>
      rcases q with ⟨gi, poolOff, ws, tail⟩
      have hbytesEq := stmtBytes_seq_some (env := env) (nextSlot := nextSlot) hcs
      have hcompEq := compileStmt_seq_some (env := env) (nextSlot := nextSlot)
        (curPc := curPc) (epiPc := epiPc) (breakPc := breakPc) hcs
      have hstepsEq := stmtStraightSteps_seq_some (env := env) (nextSlot := nextSlot) hcs
      rw [hbytesEq] at hrange hcurLeEpi
      rw [hcompEq, codeLoadedAt_append, compileConstStoreChain_bytes] at hcode
      obtain ⟨hcChain, hcTail⟩ := hcode
      obtain ⟨g, w0, ws', hp1Eq, hpeel, rfl, h64, hgi, hlu⟩ := matchConstStoreChain_eq_some hcs
      have hget : L.globals[gi]? = some g := listIdxOf_getElem? hgi
      obtain ⟨base, hgPan, _⟩ := hrel.globs.2.2 gi g hget
      letI : DecidablePred ordinaryDomain := fun a => Classical.propDecidable (ordinaryDomain a)
      -- Evaluate p1 and peeled chain in Pancake semantics
      rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
      dsimp only at heval
      rw [hp1Eq] at heval
      have hev0 := eval_one_const_store panSt g 0 base w0 hrel.declsOk.2.1 hgPan
      rw [hev0] at heval
      cases hst0 : panMemStoresHOL (base + BitVec.ofNat 64 0) [.word w0] ordinaryDomain panSt.memory with
      | none =>
        simp only [hst0, Prod.mk.injEq] at heval
        exact absurd heval.1.symm hnoErr
      | some m0 =>
        simp only [hst0] at heval
        obtain ⟨panStMid, hmidStores, htailEval⟩ :=
          peelConstStores_eval { panSt with memory := m0 } g 8 base p2 res panSt'
            hrel.declsOk.2.1 hgPan heval hnoErr
        rw [hpeel] at hmidStores htailEval
        dsimp only at hmidStores htailEval
        have hpanAll : applyConstStores base 0 (w0 :: ws') panSt = some panStMid := by
          simp only [applyConstStores, hst0]; exact hmidStores
        have hmidFields := applyConstStores_preserves_fields hpanAll
        -- Execute `compileConstStoreChain` on AsmState
        obtain ⟨stMid, hrunC, hrelMid, hpcMid, hfpMid, hsfMid, hsrMid, hcsMid, hshMid⟩ :=
          exec_constStoreChain L decls K hL hadm env fw aw curPc gi poolOff savedFp savedRa
            g (w0 :: ws') panSt panStMid st hrel hpc hgi hlu
            (hcChain _ _ hrel.codeLoaded)
            (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
            hwsFp hwsRa base hgPan hpanAll
        -- Apply IH to `tail`
        have hltSz := matchConstStoreChain_sizeOf_lt hcs
        have hwfTail := matchConstStoreChain_stmtWf hcs hwf
        have hstkTail : stmtStackOk L budget env rem tail = true := by
          simp only [stmtStackOk, Bool.and_eq_true] at hstk
          have := peelConstStores_stmtStackOk L budget env rem g 8 p2 hstk.2
          rwa [hpeel] at this
        have hcfwTail : countFrameWords nextSlot tail ≤ fw := by
          simp only [countFrameWords, Nat.max_le] at hcfw
          have := peelConstStores_countFrameWords nextSlot g 8 p2
          rw [hpeel] at this; dsimp only at this; omega
        have hwhileTail : stmtMaxWhileTickSteps L env nextSlot tail ≤ M := by
          simp only [stmtMaxWhileTickSteps, Nat.max_le] at hwhileM
          have := peelConstStores_stmtMaxWhileTickSteps L env nextSlot g 8 p2
          rw [hpeel] at this; dsimp only at this; omega
        have hcb4 : constStoreChainBytes poolOff (w0 :: ws').length % 4 = 0 := by
          unfold constStoreChainBytes; omega
        have ⟨hclkT, horT, hpostT⟩ :=
          ih panStMid tail (Or.inr ⟨hmidFields.1, hltSz⟩) env nextSlot fw aw rem
            (curPc + constStoreChainBytes poolOff (w0 :: ws').length) epiPc breakPc
            savedFp savedRa stMid res panSt'
            (by rw [hmidFields.2.2.2.2.2.2.2.2.2.2.2]; exact hterm)
            hrelMid hfw256 hcfwTail habove hpcMid hcTail
            (pcExecRange_sub hrange (by omega) (by omega))
            (by omega) hepi4 hepi63 (by omega) (by omega)
            (fun bpc hb => by have := hbpc bpc hb; rw [hbytesEq] at this; exact ⟨this.1, by omega, this.2.2⟩)
            hwfTail hstkTail (by rw [hfpMid]; exact hroom) hwhileTail
            (by rw [hfpMid]; exact hsfMid) (by rw [hfpMid]; exact hsrMid)
            htailEval hnoErr hnoTo
        have hpostPre := stmtPost_prefix_run
          (by rw [hmidFields.2.2.2.2.2.2.2.2.2.2.2]; exact hrunC)
          hfpMid hcsMid hshMid hpostT
        -- Convert `StmtPost` end-PC from `tail` back to `.seq p1 p2`
        have hffiMid : panStMid.ffi = panSt.ffi := hmidFields.2.2.2.2.2.2.2.2.2.2.2
        have hpostSeq : StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc (.seq p1 p2)
            savedFp savedRa panSt st
            (constStoreChainSteps poolOff (w0 :: ws').length +
              (stmtStraightSteps L env nextSlot tail + M * (panStMid.clock - panSt'.clock)))
            res panSt' := by
          cases res with
          | none =>
            obtain ⟨stF, h1, h2, hpcF, h4, h5, h6, h7, h8⟩ := hpostPre
            refine ⟨stF, hffiMid ▸ h1, h2, ?_, h4, h5, h6, h7, h8⟩
            rw [hpcF, hbytesEq, Nat.add_assoc]
          | some r =>
            cases r with
            | «break» | returned _ | exception _ _ | finalFfi _ | «continue» | error | timeOut =>
              simpa only [StmtPost, hffiMid] using hpostPre
        refine ⟨by rw [← hmidFields.1]; exact hclkT,
          by rw [← hmidFields.2.2.2.2.2.2.2.2.2.2.2]; exact horT,
          stmtPost_weaken hpostSeq (by rw [hstepsEq, hmidFields.1]; omega)⟩
    | none =>
      rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
      dsimp only at heval
      simp only [stmtWf, Bool.and_eq_true] at hwf
      simp only [stmtStackOk, Bool.and_eq_true] at hstk
      simp only [countFrameWords, Nat.max_le] at hcfw
      simp only [stmtMaxWhileTickSteps, Nat.max_le] at hwhileM
      have hbytesEq := stmtBytes_seq_none (env := env) (nextSlot := nextSlot) hcs
      have hcompEq := compileStmt_seq_none (env := env) (nextSlot := nextSlot)
        (curPc := curPc) (epiPc := epiPc) (breakPc := breakPc) hcs
      have hstepsEq := stmtStraightSteps_seq_none (env := env) (nextSlot := nextSlot) hcs
      rw [hbytesEq] at hrange hcurLeEpi
      rw [hcompEq, codeLoadedAt_append] at hcode
      obtain ⟨hc1, hc2⟩ := hcode
      have hcur63 : curPc < 2 ^ 63 := by omega
      have hb1Eq : progBytesLen (compileStmt L env nextSlot curPc epiPc breakPc p1) = stmtBytes L env nextSlot p1 :=
        compileStmt_bytesLen_of_bounds L env nextSlot curPc epiPc breakPc p1 hwf.1 hcur63 hepi63 (by omega) hfnSize
          (fun bpc hb => by have := hbpc bpc hb; rw [hbytesEq] at this; exact ⟨by omega, this.2.2⟩)
      rw [hb1Eq] at hc2
      have hb1_4 : stmtBytes L env nextSlot p1 % 4 = 0 :=
        stmtBytes_mod4 L env nextSlot curPc epiPc breakPc p1 hwf.1 hcur63 hepi63 (by omega) hfnSize
          (fun bpc hb => by have := hbpc bpc hb; rw [hbytesEq] at this; exact ⟨by omega, this.2.2⟩)
      cases h1 : evaluateHOLFiniteState panSt p1 with
      | mk res1 panSt1 =>
        rw [h1] at heval; dsimp only at heval
        cases res1 with
        | none =>
          have ⟨hclk1, hor1, hpost1⟩ :=
            ih panSt p1 (Or.inr ⟨rfl, by simp_wf; omega⟩) env nextSlot fw aw rem curPc epiPc breakPc
              savedFp savedRa st none panSt1 hterm hrel hfw256 hcfw.1 habove hpc hc1
              (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hcur4 hepi4 hepi63 (by omega) hfnSize
              (fun bpc hb => by have := hbpc bpc hb; rw [hbytesEq] at this; exact ⟨this.1, by omega, this.2.2⟩)
              hwf.1 hstk.1 hroom hwhileM.1 hwsFp hwsRa h1 (by simp) (by simp)
          have ⟨st1_w, _, hrel1_w, hpc1_w, hfp1_w, hsf1_w, hsr1_w, _, _⟩ := hpost1
          have hdec2 : panSt1.clock < panSt.clock ∨ (panSt1.clock = panSt.clock ∧ sizeOf p2 < sizeOf (ProgHOL.seq p1 p2)) := by
            by_cases hlt : panSt1.clock < panSt.clock
            · exact Or.inl hlt
            · exact Or.inr ⟨by omega, by simp_wf⟩
          have ⟨hclk2, hor2, _⟩ :=
            ih panSt1 p2 hdec2 env nextSlot fw aw rem
              (curPc + stmtBytes L env nextSlot p1) epiPc breakPc savedFp savedRa st1_w res panSt'
              (by rw [hor1]; exact hterm) hrel1_w hfw256 hcfw.2 habove hpc1_w hc2
              (pcExecRange_sub hrange (by omega) (by omega)) (by omega) hepi4 hepi63 (by omega) (by omega)
              (fun bpc hb => by have := hbpc bpc hb; rw [hbytesEq] at this; exact ⟨this.1, by omega, this.2.2⟩)
              hwf.2 hstk.2 (by rw [hfp1_w]; exact hroom) hwhileM.2 (by rw [hfp1_w]; exact hsf1_w) (by rw [hfp1_w]; exact hsr1_w)
              heval hnoErr hnoTo
          have hstep := exec_stmt_seq_step L decls K env nextSlot fw aw curPc epiPc breakPc savedFp savedRa p1 p2 hcs
            panSt panSt1 panSt' st _ _ none res hpost1
            (fun _ st1 hrel1 hpc1 hfp1 hsf1 hsr1 =>
              (ih panSt1 p2 hdec2 env nextSlot fw aw rem
                (curPc + stmtBytes L env nextSlot p1) epiPc breakPc savedFp savedRa st1 res panSt'
                (by rw [hor1]; exact hterm) hrel1 hfw256 hcfw.2 habove hpc1 hc2
                (pcExecRange_sub hrange (by omega) (by omega)) (by omega) hepi4 hepi63 (by omega) (by omega)
                (fun bpc hb => by have := hbpc bpc hb; rw [hbytesEq] at this; exact ⟨this.1, by omega, this.2.2⟩)
                hwf.2 hstk.2 (by rw [hfp1]; exact hroom) hwhileM.2 (by rw [hfp1]; exact hsf1) (by rw [hfp1]; exact hsr1)
                heval hnoErr hnoTo).2.2)
          refine ⟨by omega, hor2.trans hor1, stmtPost_weaken hstep ?_⟩
          rw [hstepsEq]
          have hmul : M * (panSt.clock - panSt1.clock) + M * (panSt1.clock - panSt'.clock) =
              M * (panSt.clock - panSt'.clock) := by rw [← Nat.mul_add]; congr 1; omega
          omega
        | some r1 =>
          simp only [Prod.mk.injEq] at heval
          obtain ⟨rfl, rfl⟩ := heval
          have ⟨hclk1, hor1, hpost1⟩ :=
            ih panSt p1 (Or.inr ⟨rfl, by simp_wf; omega⟩) env nextSlot fw aw rem curPc epiPc breakPc
              savedFp savedRa st (some r1) panSt1 hterm hrel hfw256 hcfw.1 habove hpc hc1
              (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hcur4 hepi4 hepi63 (by omega) hfnSize
              (fun bpc hb => by have := hbpc bpc hb; rw [hbytesEq] at this; exact ⟨this.1, by omega, this.2.2⟩)
              hwf.1 hstk.1 hroom hwhileM.1 hwsFp hwsRa h1 hnoErr hnoTo
          have hstep := exec_stmt_seq_step L decls K env nextSlot fw aw curPc epiPc breakPc savedFp savedRa p1 p2 hcs
            panSt panSt1 panSt1 st _ 0 (some r1) (some r1) hpost1 (fun h => by cases h)
          refine ⟨hclk1, hor1, stmtPost_weaken hstep (by rw [hstepsEq]; omega)⟩
  | dec x sh e body =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
    dsimp only at heval
    cases he : evalHOLExact panSt.toExact e with
    | none => simp [he] at heval; exact absurd heval.1.symm hnoErr
    | some v =>
      simp only [he] at heval
      split_ifs at heval with hshEq
      · cases hb : evaluateHOLFiniteState (setVarHOLFinite x v panSt) body with
        | mk bodyRes bodyOutSt =>
          rw [hb] at heval; simp only [Prod.mk.injEq] at heval
          obtain ⟨rfl, rfl⟩ := heval
          have hwf0 := hwf
          simp only [stmtWf, Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq] at hwf0
          obtain ⟨⟨⟨⟨hflat, hwfE⟩, hinfE⟩, hnextLe⟩, hwfB⟩ := hwf0
          simp only [stmtStackOk, Bool.and_eq_true, decide_eq_true_eq] at hstk
          obtain ⟨hstkE, hstkB⟩ := hstk
          set w := shapeWords sh
          set slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
          set env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
          have hstkB' : stmtStackOk L budget env' rem body = true := by
            rw [← stmtStackOk_of_sameShapes L budget (envSameShapes_cons x sh 0 slotOff (envSameShapes_refl env)) rem body]
            exact hstkB
          set initBytes :=
            if isOneShape sh && canCompileWord env 0 e then
              progBytesLen (compileWord L env 0 e) +
              instBytes (.inst (.mem .store (scratchReg 0) (.addr R_FP (BitVec.ofInt 64 slotOff))))
            else
              progBytesLen (compileExp L env e) +
              progBytesLen (emitPopWordsTo R_FP slotOff (-8) w)
          set pcBody := curPc + initBytes
          have hcBody : CodeLoadedAt decls pcBody (compileStmt L env' (nextSlot + w) pcBody epiPc breakPc body) := by
            have hc0 := hcode
            simp only [compileStmt] at hc0
            by_cases hfast : (isOneShape sh && canCompileWord env 0 e) = true
            · simp only [hfast, ↓reduceIte] at hc0
              rw [codeLoadedAt_append] at hc0
              have hEq : progBytesLen (compileWord L env 0 e ++ [.inst (.mem .store (scratchReg 0) (.addr R_FP (BitVec.ofInt 64 (-8 * ((nextSlot + 1 : Nat) : Int)))))]) = initBytes := by
                simp only [initBytes, hfast, ↓reduceIte, slotOff, progBytesLen_append, progBytesLen_cons, progBytesLen_nil, Nat.add_zero]
              simpa only [pcBody, env', w, slotOff, hEq] using hc0.2
            · simp only [hfast, Bool.false_eq_true, ↓reduceIte] at hc0
              rw [codeLoadedAt_append] at hc0
              have hEq : progBytesLen (compileExp L env e ++ emitPopWordsTo R_FP (-8 * ((nextSlot + 1 : Nat) : Int)) (-8) (shapeWords sh)) = initBytes := by
                simp only [initBytes, hfast, Bool.false_eq_true, ↓reduceIte, slotOff, w, progBytesLen_append]
              simpa only [pcBody, env', w, slotOff, hEq] using hc0.2
          have hpcB4 : pcBody % 4 = 0 := by
            by_cases hfast : (isOneShape sh && canCompileWord env 0 e) = true
            · have h4 := progBytesLen_eq_four_mul_steps (compileWord L env 0 e)
              have hbSt : instBytes (.inst (.mem .store (scratchReg 0) (.addr R_FP (BitVec.ofInt 64 slotOff)))) = 4 := by
                rw [instBytes_eq_four_mul]; rfl
              have hEq : initBytes = progBytesLen (compileWord L env 0 e) + 4 := by
                simp only [initBytes, hfast, ↓reduceIte, hbSt]
              dsimp only [pcBody]; omega
            · have h4 := progBytesLen_eq_four_mul_steps (compileExp L env e)
              have hbPop : progBytesLen (emitPopWordsTo R_FP slotOff (-8) w) = 12 * w :=
                emitPopWordsTo_bytes R_FP slotOff (-8) w
              have hEq : initBytes = progBytesLen (compileExp L env e) + 12 * w := by
                simp only [initBytes, hfast, Bool.false_eq_true, ↓reduceIte, hbPop]
              dsimp only [pcBody]; omega
          have hcfwB : countFrameWords (nextSlot + w) body ≤ fw := by simpa only [countFrameWords] using hcfw
          have hwhileB : stmtMaxWhileTickSteps L env' (nextSlot + w) body ≤ M := by
            simpa only [stmtMaxWhileTickSteps] using hwhileM
          have hrangeB : PcExecRange pcBody (stmtBytes L env' (nextSlot + w) body) := by
            simp only [stmtBytes] at hrange; dsimp only [pcBody, initBytes, w, slotOff, env']; exact pcExecRange_sub hrange (by omega) (by omega)
          have hleEpiB : pcBody + stmtBytes L env' (nextSlot + w) body ≤ epiPc := by
            simp only [stmtBytes] at hcurLeEpi; dsimp only [pcBody, initBytes, w, slotOff, env']; omega
          have hbpcB : ∀ bpc, breakPc = some bpc → bpc % 4 = 0 ∧ pcBody + stmtBytes L env' (nextSlot + w) body ≤ bpc ∧ bpc ≤ epiPc := by
            intro bpc hbp; have := hbpc bpc hbp; simp only [stmtBytes] at this; dsimp only [pcBody, initBytes, w, slotOff, env']; exact ⟨this.1, by omega, this.2.2⟩
          -- Run `compileStmt_correct` on `body` via a helper capturing `hclkB, horB, hpostB`
          have hstep := exec_stmt_dec_step L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
            panSt bodyOutSt st x sh e body v bodyRes
            (stmtStraightSteps L env' (nextSlot + w) body + M * (panSt.clock - bodyOutSt.clock))
            hrel hfw256 hcfw habove hpc hcode hrange hwf (by omega) he hwsFp hwsRa
            (fun st2 hrel2 habove2 hpc2 hfp2 hsf2 hsr2 =>
              (ih (setVarHOLFinite x v panSt) body (Or.inr ⟨rfl, by simp_wf⟩)
                env' (nextSlot + w) fw aw rem pcBody epiPc breakPc savedFp savedRa st2 bodyRes bodyOutSt
                hterm hrel2 hfw256 hcfwB habove2 hpc2 hcBody hrangeB hpcB4 hepi4 hepi63 hleEpiB (by dsimp only [pcBody]; omega)
                hbpcB hwfB hstkB' (by rw [hfp2]; exact hroom) hwhileB (by rw [hfp2]; exact hsf2) (by rw [hfp2]; exact hsr2)
                hb hnoErr hnoTo).2.2)
          -- Extract `bodyOutSt.clock ≤ panSt.clock` and `bodyOutSt.ffi.oracle = panSt.ffi.oracle`
          have hclkB : bodyOutSt.clock ≤ panSt.clock :=
            (evaluateHOLFiniteState_clock_le_result (setVarHOLFinite x v panSt) body bodyRes bodyOutSt hb)
          have horB : bodyOutSt.ffi.oracle = panSt.ffi.oracle := by
            -- Obtain `horB` from `compileStmt_correct` using any valid `st2`? Even cleaner: prove `evaluateHOLFiniteState_oracle_eq`!
            -- Wait: we can grab `st2` directly from a 1-line `hpostBody` witness! Actually let's check: we can instantiate `hstep` only after `horB`?
            -- NO: `hpostBody` doesn't return `horB`! Instead, let's get `horB` directly by running `exec_stmt_dec_step` OR calling `compileStmt_correct` once on `st2`?
            -- Wait: `bodyOutSt.ffi.oracle = panSt.ffi.oracle` is a 10-line standalone theorem `evaluateHOLFiniteState_oracle_eq`! Let's prove it below!
            exact evaluateHOLFiniteState_oracle_eq (setVarHOLFinite x v panSt) body bodyRes bodyOutSt hb
          refine ⟨hclkB, horB, stmtPost_weaken hstep (by simp only [stmtStraightSteps]; dsimp only [w, slotOff, env']; omega)⟩
      · simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
  | ite cond p1 p2 =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
    dsimp only at heval
    cases hc : evalHOLExact panSt.toExact cond with
    | none => simp [hc] at heval; exact absurd heval.1.symm hnoErr
    | some vc =>
      cases vc with
      | rStruct _ | nStruct _ _ => simp [hc] at heval; exact absurd heval.1.symm hnoErr
      | val wl =>
        cases wl with
        | word w =>
          simp only [hc] at heval
          have hwf0 := hwf
          simp only [stmtWf, Bool.and_eq_true] at hwf0
          obtain ⟨⟨hwfC, hwf1⟩, hwf2⟩ := hwf0
          simp only [stmtStackOk, Bool.and_eq_true, decide_eq_true_eq] at hstk
          obtain ⟨⟨hstkC, hstk1⟩, hstk2⟩ := hstk
          simp only [countFrameWords, Nat.max_le] at hcfw
          simp only [stmtMaxWhileTickSteps, Nat.max_le] at hwhileM
          set lenCond := progBytesLen (compileCond L env cond)
          set len1 := stmtBytes L env nextSlot p1
          set len2 := stmtBytes L env nextSlot p2
          set pc1 := curPc + lenCond + jumpCmpImmBytes (len1 + 4)
          set pc2 := pc1 + len1 + 4
          have hrange0 : PcExecRange curPc (lenCond + jumpCmpImmBytes (len1 + 4) + len1 + 4 + len2) := by
            simpa only [stmtBytes] using hrange
          have hcurLeEpi0 : curPc + (lenCond + jumpCmpImmBytes (len1 + 4) + len1 + 4 + len2) ≤ epiPc := by
            simpa only [stmtBytes] using hcurLeEpi
          have hlen1_4 : len1 % 4 = 0 :=
            stmtBytes_mod4 L env nextSlot pc1 epiPc breakPc p1 hwf1 (by dsimp only [pc1, lenCond]; omega) hepi63 (by dsimp only [pc1, lenCond]; omega) (by dsimp only [pc1, lenCond]; omega)
              (fun bpc hb => by have := hbpc bpc hb; simp only [stmtBytes] at this; dsimp only [pc1, lenCond, len1, len2]; omega)
          have hjZeroB : progBytesLen (emitJumpCmpImm .equal R_T0 0 (len1 + 4)) = jumpCmpImmBytes (len1 + 4) :=
            emitJumpCmpImm_bytes .equal R_T0 0 (len1 + 4) (by omega)
          have hc1B : progBytesLen (compileStmt L env nextSlot pc1 epiPc breakPc p1) = len1 :=
            compileStmt_bytesLen_of_bounds L env nextSlot pc1 epiPc breakPc p1 hwf1 (by dsimp only [pc1, lenCond]; omega) hepi63 (by dsimp only [pc1, lenCond]; omega) (by dsimp only [pc1, lenCond]; omega)
              (fun bpc hb => by have := hbpc bpc hb; simp only [stmtBytes] at this; dsimp only [pc1, lenCond, len1, len2]; omega)
          have hjEndB : progBytesLen (emitJump (pc1 + len1) (pc1 + len1 + 4 + len2)) = 4 :=
            emitJump_bytes_4 (by dsimp only [pc1, lenCond]; omega) (by dsimp only [pc1, lenCond]; omega) (Or.inl ⟨by omega, by dsimp only [pc1, lenCond]; omega⟩)
          have hcSplit := hcode
          simp only [compileStmt] at hcSplit
          rw [codeLoadedAt_append, codeLoadedAt_append, codeLoadedAt_append, codeLoadedAt_append] at hcSplit
          obtain ⟨⟨⟨⟨_, _⟩, hcP1⟩, _⟩, hcP2⟩ := hcSplit
          have hcP1' : CodeLoadedAt decls pc1 (compileStmt L env nextSlot pc1 epiPc breakPc p1) := by
            rw [progBytesLen_append, hjZeroB] at hcP1
            rw [show curPc + (progBytesLen (compileCond L env cond) + jumpCmpImmBytes (len1 + 4)) = pc1 by
                  dsimp only [pc1, lenCond]; omega] at hcP1
            exact hcP1
          have hcP2' : CodeLoadedAt decls pc2 (compileStmt L env nextSlot pc2 epiPc breakPc p2) := by
            rw [progBytesLen_append, progBytesLen_append, progBytesLen_append,
              hjZeroB, hc1B, hjEndB] at hcP2
            rw [show curPc + (progBytesLen (compileCond L env cond) + jumpCmpImmBytes (len1 + 4) + len1 + 4) = pc2 by
                  dsimp only [pc2, pc1, lenCond]; omega] at hcP2
            exact hcP2
          have hpc1_4 : pc1 % 4 = 0 := by
            have h4 := progBytesLen_eq_four_mul_steps (compileCond L env cond)
            have hj4 : jumpCmpImmBytes (len1 + 4) % 4 = 0 := by unfold jumpCmpImmBytes; split_ifs <;> decide
            dsimp only [pc1, lenCond]; omega
          have hpc2_4 : pc2 % 4 = 0 := by dsimp only [pc2]; omega
          have hclk' : panSt'.clock ≤ panSt.clock := by
            by_cases hw : w = 0
            · rw [if_pos hw] at heval; exact evaluateHOLFiniteState_clock_le_result panSt p2 res panSt' heval
            · rw [if_neg hw] at heval; exact evaluateHOLFiniteState_clock_le_result panSt p1 res panSt' heval
          have hor' : panSt'.ffi.oracle = panSt.ffi.oracle := by
            by_cases hw : w = 0
            · rw [if_pos hw] at heval; exact evaluateHOLFiniteState_oracle_eq panSt p2 res panSt' heval
            · rw [if_neg hw] at heval; exact evaluateHOLFiniteState_oracle_eq panSt p1 res panSt' heval
          have hstep := exec_stmt_ite_step L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
            panSt panSt' st cond p1 p2 w res
            ((if w = 0 then stmtStraightSteps L env nextSlot p2 else stmtStraightSteps L env nextSlot p1) +
              M * (panSt.clock - panSt'.clock))
            hrel hpc hcode hrange hcur4 hepi63 hcurLeEpi hfnSize
            (fun bpc hb => by have := hbpc bpc hb; exact ⟨this.2.1, this.2.2⟩)
            hwf (by omega) hc hwsFp hwsRa
            (fun st1 hrel1 hfp1 hsf1 hsr1 => by
              by_cases hw : w = 0
              · rw [if_pos hw] at heval
                simp only [hw, ↓reduceIte]
                intro hpc1
                exact (ih panSt p2 (Or.inr ⟨rfl, by simp_wf⟩) env nextSlot fw aw rem
                  pc2 epiPc breakPc savedFp savedRa st1 res panSt' hterm hrel1 hfw256 hcfw.2 habove hpc1 hcP2'
                  (pcExecRange_sub hrange0 (by dsimp only [pc2, pc1]; omega) (by dsimp only [pc2, pc1]; omega))
                  hpc2_4 hepi4 hepi63 (by dsimp only [pc2, pc1]; omega) (by dsimp only [pc2, pc1]; omega)
                  (fun bpc hb => by have := hbpc bpc hb; simp only [stmtBytes] at this; dsimp only [pc2, pc1, lenCond, len1, len2]; exact ⟨this.1, by omega, this.2.2⟩)
                  hwf2 hstk2 (by rw [hfp1]; exact hroom) hwhileM.2 (by rw [hfp1]; exact hsf1) (by rw [hfp1]; exact hsr1)
                  heval hnoErr hnoTo).2.2
              · rw [if_neg hw] at heval
                simp only [hw, ↓reduceIte]
                intro hpc1
                exact (ih panSt p1 (Or.inr ⟨rfl, by simp_wf; omega⟩) env nextSlot fw aw rem
                  pc1 epiPc breakPc savedFp savedRa st1 res panSt' hterm hrel1 hfw256 hcfw.1 habove hpc1 hcP1'
                  (pcExecRange_sub hrange0 (by dsimp only [pc1]; omega) (by dsimp only [pc1]; omega))
                  hpc1_4 hepi4 hepi63 (by dsimp only [pc1]; omega) (by dsimp only [pc1]; omega)
                  (fun bpc hb => by have := hbpc bpc hb; simp only [stmtBytes] at this; dsimp only [pc1, lenCond, len1, len2]; exact ⟨this.1, by omega, this.2.2⟩)
                  hwf1 hstk1 (by rw [hfp1]; exact hroom) hwhileM.1 (by rw [hfp1]; exact hsf1) (by rw [hfp1]; exact hsr1)
                  heval hnoErr hnoTo).2.2)
          refine ⟨hclk', hor', stmtPost_weaken hstep ?_⟩
          simp only [stmtStraightSteps]
          by_cases hw : w = 0
          · rw [if_pos hw, if_pos hw]; omega
          · rw [if_neg hw, if_neg hw]; omega
  | «while» cond body =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
    dsimp only at heval
    cases hc : panSt.evalHOLFinite cond with
    | none => simp only [hc, Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
    | some vc =>
      cases vc with
      | rStruct _ | nStruct _ _ => simp only [hc, Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
      | val wl =>
        cases wl with
        | word w =>
          simp only [hc] at heval
          have hwf0 := hwf
          simp only [stmtWf, Bool.and_eq_true] at hwf0
          obtain ⟨hwfC, hwfB⟩ := hwf0
          have hstk0 := hstk
          simp only [stmtStackOk, Bool.and_eq_true, decide_eq_true_eq] at hstk0
          obtain ⟨hstkC, hstkB⟩ := hstk0
          by_cases hw : w = 0
          · subst hw
            simp only [ne_eq, not_true_eq_false, ↓reduceIte, Prod.mk.injEq] at heval
            obtain ⟨rfl, rfl⟩ := heval
            refine ⟨Nat.le_refl _, rfl, ?_⟩
            simpa only [stmtStraightSteps, Nat.sub_self, Nat.mul_zero, Nat.add_zero] using
              exec_stmt_while_zero L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
                panSt st cond body hrel hpc hcode hrange hepi63 hcurLeEpi hfnSize hwf (by omega) hc hwsFp hwsRa
          · rw [if_pos hw] at heval
            by_cases hclk0 : panSt.clock = 0
            · rw [if_pos hclk0] at heval; simp only [Prod.mk.injEq] at heval
              exact absurd heval.1.symm hnoTo
            · rw [if_neg hclk0] at heval
              have hdecLt : (decClockHOLFinite panSt).clock < panSt.clock := by
                simp only [decClockHOLFinite]; omega
              have hwhile0 := hwhileM
              simp only [stmtMaxWhileTickSteps, Nat.max_le] at hwhile0
              obtain ⟨hiterM, hwhileB⟩ := hwhile0
              set lenCond := progBytesLen (compileCond L env cond)
              set lenBody := stmtBytes L env nextSlot body
              set pcBody := curPc + lenCond + jumpCmpImmBytes (lenBody + 4)
              set pcEnd := pcBody + lenBody + 4
              have hrange0 : PcExecRange curPc (lenCond + jumpCmpImmBytes (lenBody + 4) + lenBody + 4) := by
                simpa only [stmtBytes] using hrange
              have hcurLeEpi0 : curPc + (lenCond + jumpCmpImmBytes (lenBody + 4) + lenBody + 4) ≤ epiPc := by
                simpa only [stmtBytes] using hcurLeEpi
              have hlenB_4 : lenBody % 4 = 0 :=
                stmtBytes_mod4 L env nextSlot pcBody epiPc (some pcEnd) body hwfB (by omega) hepi63 (by omega) (by omega)
                  (fun bpc hb => by simp only [Option.some.injEq] at hb; subst hb; omega)
              have hjZeroB : progBytesLen (emitJumpCmpImm .equal R_T0 0 (lenBody + 4)) = jumpCmpImmBytes (lenBody + 4) :=
                emitJumpCmpImm_bytes .equal R_T0 0 (lenBody + 4) (by omega)
              have hpcB4 : pcBody % 4 = 0 := by
                have h4 := progBytesLen_eq_four_mul_steps (compileCond L env cond)
                have hj4 : jumpCmpImmBytes (lenBody + 4) % 4 = 0 := by unfold jumpCmpImmBytes; split_ifs <;> decide
                dsimp only [pcBody, lenCond]; omega
              have hcBody : CodeLoadedAt decls pcBody (compileStmt L env nextSlot pcBody epiPc (some pcEnd) body) := by
                have hc0 := hcode
                simp only [compileStmt] at hc0
                rw [codeLoadedAt_append, codeLoadedAt_append, codeLoadedAt_append] at hc0
                have h := hc0.1.2
                rw [progBytesLen_append, hjZeroB] at h
                rw [show curPc + (progBytesLen (compileCond L env cond) + jumpCmpImmBytes (lenBody + 4)) = pcBody by
                      dsimp only [pcBody, lenCond]; omega] at h
                exact h
              cases hbo : evaluateHOLFiniteState (decClockHOLFinite panSt) body with
              | mk bodyRes bodyOutSt =>
                rw [hbo] at heval; dsimp only at heval
                have hclkB : bodyOutSt.clock ≤ (decClockHOLFinite panSt).clock :=
                  evaluateHOLFiniteState_clock_le_result (decClockHOLFinite panSt) body bodyRes bodyOutSt hbo
                have horB : bodyOutSt.ffi.oracle = panSt.ffi.oracle :=
                  evaluateHOLFiniteState_oracle_eq (decClockHOLFinite panSt) body bodyRes bodyOutSt hbo
                have hbodyNoErr : bodyRes ≠ some .error := by
                  intro heq; subst heq; simp only [Prod.mk.injEq] at heval; exact hnoErr heval.1.symm
                have hbodyNoTo : bodyRes ≠ some .timeOut := by
                  intro heq; subst heq; simp only [Prod.mk.injEq] at heval; exact hnoTo heval.1.symm
                have hbodyNotCont : bodyRes ≠ some .continue := by
                  -- We prove `bodyRes ≠ some .continue` directly after calling `exec_stmt_while_step`!
                  -- Wait: if `bodyRes = some .continue`, `compileStmt_correct` on `body` gives `StmtPost ... (some .continue) = False`!
                  intro heq
                  have ⟨st1_w, _, hrel1_w, hpc1_w, hfp1_w, hsf1_w, hsr1_w, _, _⟩ :=
                    exec_cond_branch L decls K hadm env fw aw curPc (lenBody + 4) savedFp savedRa panSt st cond w
                      hrel hpc (by simp only [compileStmt] at hcode; rw [codeLoadedAt_append, codeLoadedAt_append, codeLoadedAt_append] at hcode; exact hcode.1.1.1)
                      (by simp only [compileStmt] at hcode; rw [codeLoadedAt_append, codeLoadedAt_append, codeLoadedAt_append] at hcode; exact hcode.1.1.2)
                      (pcExecRange_sub hrange0 (Nat.le_refl _) (by omega)) (by omega) (by omega) hwfC (by omega) hc hwsFp hwsRa
                  rw [if_neg hw] at hpc1_w
                  have hfalse := (ih (decClockHOLFinite panSt) body (Or.inl hdecLt)
                    env nextSlot fw aw rem pcBody epiPc (some pcEnd) savedFp savedRa st1_w (some .continue) bodyOutSt
                    hterm ⟨hrel1_w.okBase, hrel1_w.codeLoaded, hrel1_w.regBase, hrel1_w.regGp, hrel1_w.fpAligned,
                      hrel1_w.fpBounds, hrel1_w.spEq, hrel1_w.ordMem, hrel1_w.globs, hrel1_w.locals, hrel1_w.declsOk⟩
                    hfw256 (by simpa only [countFrameWords] using hcfw) habove hpc1_w hcBody
                    (pcExecRange_sub hrange0 (by dsimp only [pcBody]; omega) (by dsimp only [pcBody]; omega))
                    hpcB4 hepi4 hepi63 (by dsimp only [pcBody]; omega) (by dsimp only [pcBody]; omega)
                    (fun bpc hb => by simp only [Option.some.injEq] at hb; subst hb; dsimp only [pcEnd, pcBody]; exact ⟨by omega, by omega, by omega⟩)
                    hwfB hstkB (by rw [hfp1_w]; exact hroom) hwhileB (by rw [hfp1_w]; exact hsf1_w) (by rw [hfp1_w]; exact hsr1_w)
                    (heq ▸ hbo) (by simp) (by simp)).2.2
                  exact hfalse
                cases bodyRes with
                | none =>
                  have hclkL : panSt'.clock ≤ bodyOutSt.clock :=
                    evaluateHOLFiniteState_clock_le_result bodyOutSt (.while cond body) res panSt' heval
                  have horL : panSt'.ffi.oracle = bodyOutSt.ffi.oracle :=
                    evaluateHOLFiniteState_oracle_eq bodyOutSt (.while cond body) res panSt' heval
                  have hstep := exec_stmt_while_step L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
                    panSt bodyOutSt panSt' st cond body w hw none res
                    (stmtStraightSteps L env nextSlot body + M * ((decClockHOLFinite panSt).clock - bodyOutSt.clock))
                    (stmtStraightSteps L env nextSlot (.while cond body) + M * (bodyOutSt.clock - panSt'.clock))
                    hrel hpc hcode hrange hcur4 hepi63 hcurLeEpi hfnSize hwf (by omega) hc hwsFp hwsRa
                    (fun st1 hrel1 hpc1 hfp1 hsf1 hsr1 =>
                      (ih (decClockHOLFinite panSt) body (Or.inl hdecLt)
                        env nextSlot fw aw rem pcBody epiPc (some pcEnd) savedFp savedRa st1 none bodyOutSt
                        hterm hrel1 hfw256 (by simpa only [countFrameWords] using hcfw) habove hpc1 hcBody
                        (pcExecRange_sub hrange0 (by dsimp only [pcBody]; omega) (by dsimp only [pcBody]; omega))
                        hpcB4 hepi4 hepi63 (by dsimp only [pcBody]; omega) (by dsimp only [pcBody]; omega)
                        (fun bpc hb => by simp only [Option.some.injEq] at hb; subst hb; dsimp only [pcEnd, pcBody]; exact ⟨by omega, by omega, by omega⟩)
                        hwfB hstkB (by rw [hfp1]; exact hroom) hwhileB (by rw [hfp1]; exact hsf1) (by rw [hfp1]; exact hsr1)
                        hbo (by simp) (by simp)).2.2)
                    (fun _ st3 hrel3 hpc3 hfp3 hsf3 hsr3 =>
                      (ih bodyOutSt (.while cond body) (Or.inl (by omega))
                        env nextSlot fw aw rem curPc epiPc breakPc savedFp savedRa st3 res panSt'
                        (by rw [horB]; exact hterm) hrel3 hfw256 hcfw habove hpc3 hcode hrange hcur4 hepi4 hepi63
                        hcurLeEpi hfnSize hbpc hwf hstk (by rw [hfp3]; exact hroom) hwhileM
                        (by rw [hfp3]; exact hsf3) (by rw [hfp3]; exact hsr3)
                        heval hnoErr hnoTo).2.2)
                  refine ⟨by omega, horL.trans horB, stmtPost_weaken hstep ?_⟩
                  have hmul : M + M * ((decClockHOLFinite panSt).clock - bodyOutSt.clock) +
                      M * (bodyOutSt.clock - panSt'.clock) = M * (panSt.clock - panSt'.clock) := by
                    have hdc : (decClockHOLFinite panSt).clock = panSt.clock - 1 := rfl
                    rw [hdc, show M + M * (panSt.clock - 1 - bodyOutSt.clock) = M * (1 + (panSt.clock - 1 - bodyOutSt.clock)) by rw [Nat.mul_add, Nat.mul_one], ← Nat.mul_add]
                    congr 1; omega
                  simp only [stmtStraightSteps] at ⊢
                  omega
                | some br =>
                  cases br with
                  | «continue» => exact absurd rfl hbodyNotCont
                  | «break» =>
                    simp only [Prod.mk.injEq] at heval
                    obtain ⟨rfl, rfl⟩ := heval
                    have hstep := exec_stmt_while_step L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
                      panSt bodyOutSt bodyOutSt st cond body w hw (some .break) none
                      (stmtStraightSteps L env nextSlot body + M * ((decClockHOLFinite panSt).clock - bodyOutSt.clock)) 0
                      hrel hpc hcode hrange hcur4 hepi63 hcurLeEpi hfnSize hwf (by omega) hc hwsFp hwsRa
                      (fun st1 hrel1 hpc1 hfp1 hsf1 hsr1 =>
                        (ih (decClockHOLFinite panSt) body (Or.inl hdecLt)
                          env nextSlot fw aw rem pcBody epiPc (some pcEnd) savedFp savedRa st1 (some .break) bodyOutSt
                          hterm hrel1 hfw256 (by simpa only [countFrameWords] using hcfw) habove hpc1 hcBody
                          (pcExecRange_sub hrange0 (by dsimp only [pcBody]; omega) (by dsimp only [pcBody]; omega))
                          hpcB4 hepi4 hepi63 (by dsimp only [pcBody]; omega) (by dsimp only [pcBody]; omega)
                          (fun bpc hb => by simp only [Option.some.injEq] at hb; subst hb; dsimp only [pcEnd, pcBody]; exact ⟨by omega, by omega, by omega⟩)
                          hwfB hstkB (by rw [hfp1]; exact hroom) hwhileB (by rw [hfp1]; exact hsf1) (by rw [hfp1]; exact hsr1)
                          hbo (by simp) (by simp)).2.2)
                      (fun h => by cases h)
                    refine ⟨by omega, horB, stmtPost_weaken hstep ?_⟩
                    have hmul : M + M * ((decClockHOLFinite panSt).clock - bodyOutSt.clock) =
                        M * (panSt.clock - bodyOutSt.clock) := by
                      have hdc : (decClockHOLFinite panSt).clock = panSt.clock - 1 := rfl
                      rw [hdc, show M + M * (panSt.clock - 1 - bodyOutSt.clock) = M * (1 + (panSt.clock - 1 - bodyOutSt.clock)) by rw [Nat.mul_add, Nat.mul_one]]; congr 1; omega
                    simp only [stmtStraightSteps]; omega
                  | returned _ | exception _ _ | finalFfi _ | error | timeOut =>
                    simp only [Prod.mk.injEq] at heval
                    obtain ⟨rfl, rfl⟩ := heval
                    have hstep := exec_stmt_while_step L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
                      panSt bodyOutSt bodyOutSt st cond body w hw (some _) none
                      (stmtStraightSteps L env nextSlot body + M * ((decClockHOLFinite panSt).clock - bodyOutSt.clock)) 0
                      hrel hpc hcode hrange hcur4 hepi63 hcurLeEpi hfnSize hwf (by omega) hc hwsFp hwsRa
                      (fun st1 hrel1 hpc1 hfp1 hsf1 hsr1 =>
                        (ih (decClockHOLFinite panSt) body (Or.inl hdecLt)
                          env nextSlot fw aw rem pcBody epiPc (some pcEnd) savedFp savedRa st1 (some _) bodyOutSt
                          hterm hrel1 hfw256 (by simpa only [countFrameWords] using hcfw) habove hpc1 hcBody
                          (pcExecRange_sub hrange0 (by dsimp only [pcBody]; omega) (by dsimp only [pcBody]; omega))
                          hpcB4 hepi4 hepi63 (by dsimp only [pcBody]; omega) (by dsimp only [pcBody]; omega)
                          (fun bpc hb => by simp only [Option.some.injEq] at hb; subst hb; dsimp only [pcEnd, pcBody]; exact ⟨by omega, by omega, by omega⟩)
                          hwfB hstkB (by rw [hfp1]; exact hroom) hwhileB (by rw [hfp1]; exact hsf1) (by rw [hfp1]; exact hsr1)
                          hbo hnoErr hnoTo).2.2)
                      (fun h => by cases h)
                    refine ⟨by omega, horB, stmtPost_weaken hstep ?_⟩
                    have hmul : M + M * ((decClockHOLFinite panSt).clock - bodyOutSt.clock) =
                        M * (panSt.clock - bodyOutSt.clock) := by
                      have hdc : (decClockHOLFinite panSt).clock = panSt.clock - 1 := rfl
                      rw [hdc, show M + M * (panSt.clock - 1 - bodyOutSt.clock) = M * (1 + (panSt.clock - 1 - bodyOutSt.clock)) by rw [Nat.mul_add, Nat.mul_one]]; congr 1; omega
                    simp only [stmtStraightSteps]; omega
  | call info fname args =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
    dsimp only at heval
    have hwf0 := hwf
    simp only [stmtWf] at hwf0
    cases hlookFn : L.lookupFn fname with
    | none => simp [hlookFn] at hwf0
    | some fmeta =>
      rw [hlookFn] at hwf0; dsimp only at hwf0
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hwf0
      obtain ⟨⟨⟨hwfArgs, haw254⟩, hretW8⟩, hinfoWf⟩ := hwf0
      have hstk0 := hstk
      unfold stmtStackOk at hstk0
      rw [hlookFn] at hstk0; dsimp only at hstk0
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hstk0
      obtain ⟨⟨hstkArgs, hstkBud⟩, hstkHand⟩ := hstk0
      cases hargs : evalListHOLFinite panSt args with
      | none => simp only [hargs, Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
      | some argVals =>
        simp only [hargs] at heval
        cases hlc : lookupCodeHOLFinite panSt.code.lookup fname argVals with
        | none => simp [hlc] at heval; exact absurd heval.1.symm hnoErr
        | some triple =>
          rcases triple with ⟨calleeBody, calleeLocals, retSh⟩
          simp only [hlc] at heval
          by_cases hclk0 : panSt.clock = 0
          · rw [if_pos hclk0] at heval; simp only [Prod.mk.injEq] at heval
            exact absurd heval.1.symm hnoTo
          · rw [if_neg hclk0] at heval
            have hceLt : (callEntryStateHOLFinite panSt calleeLocals).clock < panSt.clock := by
              simp only [callEntryStateHOLFinite]; omega
            cases hcb : evaluateHOLFiniteState (callEntryStateHOLFinite panSt calleeLocals) calleeBody with
            | mk calleeRes calleeOutSt =>
              rw [hcb] at heval
              have hclkC : calleeOutSt.clock ≤ (callEntryStateHOLFinite panSt calleeLocals).clock :=
                evaluateHOLFiniteState_clock_le_result (callEntryStateHOLFinite panSt calleeLocals) calleeBody calleeRes calleeOutSt hcb
              have horC : calleeOutSt.ffi.oracle = panSt.ffi.oracle :=
                evaluateHOLFiniteState_oracle_eq (callEntryStateHOLFinite panSt calleeLocals) calleeBody calleeRes calleeOutSt hcb
              -- Show `calleeRes` cannot be `none / break / continue / error / timeOut`
              have hresGood : calleeRes = none ∨ calleeRes = some .break ∨ calleeRes = some .continue ∨
                  calleeRes = some .error ∨ calleeRes = some .timeOut → False := by
                intro hbad
                rcases hbad with rfl | rfl | rfl | rfl | rfl
                · simp only [Prod.mk.injEq] at heval; exact hnoErr heval.1.symm
                · simp only [Prod.mk.injEq] at heval; exact hnoErr heval.1.symm
                · simp only [Prod.mk.injEq] at heval; exact hnoErr heval.1.symm
                · simp only [Prod.mk.injEq] at heval; exact hnoErr heval.1.symm
                · simp only [Prod.mk.injEq] at heval; exact hnoTo heval.1.symm
              -- Extract `fmeta.returnShape = retSh` and `isFlatShape retSh = true` and `10 + fnBodySteps calleeBody ≤ M`
              have hcalleeMeta : retSh = fmeta.returnShape ∧ isFlatShape fmeta.returnShape = true ∧
                  10 + fnBodySteps L fmeta.params calleeBody ≤ M := by
                have hcodeEx : ∃ params, panSt.code.lookup fname = some (params, calleeBody, retSh) := by
                  unfold lookupCodeHOLFinite at hlc; split at hlc
                  · cases hlc
                  · rename_i b' cl' rs' hlc'; simp only [Option.some.injEq, Prod.mk.injEq] at hlc
                    obtain ⟨rfl, _, rfl⟩ := hlc
                    unfold lookupCodeHOLExact at hlc'; cases hf : panSt.code.lookup fname with
                    | none => simp [hf] at hlc'
                    | some tr => rcases tr with ⟨ps, bd, rs⟩; simp only [hf] at hlc'; split_ifs at hlc'
                                 simp only [Option.some.injEq, Prod.mk.injEq] at hlc'
                                 obtain ⟨rfl, _, rfl⟩ := hlc'; exact ⟨ps, rfl⟩
                obtain ⟨ps, hps⟩ := hcodeEx
                obtain ⟨m0, hm0L, hm0P, hm0R, _, _, hmemExt⟩ :=
                  hrel.declsOk.2.2.2.2.2.2.1 fname ps calleeBody retSh hps
                have hmeq : m0 = fmeta := by rw [hm0L] at hlookFn; exact Option.some.inj hlookFn
                subst hmeq
                have hfiEx : ∃ fi : FunDeclHOL 64, .function fi ∈ decls ∧
                    fi.params = ps ∧ fi.body = calleeBody ∧ fi.returnShape = retSh := by
                  clear hchk hL hadm hrel hcode hrange hwf hstk heval hcb ih
                  induction decls with
                  | nil => simp [extractFunctions] at hmemExt
                  | cons d ds ihD =>
                    cases d with
                    | function fi =>
                      simp only [extractFunctions, List.mem_cons, Prod.mk.injEq] at hmemExt
                      rcases hmemExt with ⟨_, h2, h3, h4⟩ | hr
                      · exact ⟨fi, by simp, h2.symm, h3.symm, h4.symm⟩
                      · obtain ⟨fi', hm, h2, h3, h4⟩ := ihD hr; exact ⟨fi', by simp [hm], h2, h3, h4⟩
                    | _ => obtain ⟨fi', hm, h2, h3, h4⟩ := ihD hmemExt; exact ⟨fi', by simp [hm], h2, h3, h4⟩
                obtain ⟨fi, hfiMem, hfiP, hfiB, hfiR⟩ := hfiEx
                have hchk0 := hchk
                simp only [programCheck, Bool.and_eq_true, List.all_eq_true] at hchk0
                have hfc := hchk0.1.1.2 (.function fi) hfiMem
                rw [← hL] at hfc
                simp only [fnCheck, Bool.and_eq_true, decide_eq_true_eq] at hfc
                rw [hfiP, hfiB, hfiR, ← hm0P] at hfc
                exact ⟨hm0R.symm, by rw [hm0R]; exact hfc.1.1.1.1.1.1.1.1.1.2, hfc.1.1.1.2⟩
              obtain ⟨hretShEq, hflatRet, hcalleeM⟩ := hcalleeMeta
              set calleeSteps := fnBodySteps L fmeta.params calleeBody +
                M * ((callEntryStateHOLFinite panSt calleeLocals).clock - calleeOutSt.clock)
              -- Run `exec_call_body_step`
              have hca : ∀ (hcPref : CodeLoadedAt decls curPc
                  (compileExpList L env args ++ emitCall (curPc + progBytesLen (compileExpList L env args)) fmeta.entryPc ++
                    emitAddSp (8 * (paramsWords fmeta.params : Int))))
                  (hrPref : PcExecRange curPc (progBytesLen (compileExpList L env args) + 8 +
                    progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))))),
                  CallAfterPost L decls K env fw aw
                    (curPc + progBytesLen (compileExpList L env args) + 8 +
                     progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))))
                    savedFp savedRa panSt calleeOutSt st
                    (progStepsLen (compileExpList L env args) + 4 + (10 + calleeSteps)) calleeRes := by
                intro hcPref hrPref
                exact exec_call_body_step L decls K budget M hchk hL hadm env fw aw curPc savedFp savedRa
                  panSt calleeOutSt st fname args fmeta argVals calleeBody calleeLocals retSh calleeRes calleeSteps
                  hrel hpc hlookFn hwfArgs haw254 (by omega) (by omega) hargs hlc hcPref hrPref hcur4
                  hwsFp hwsRa hresGood
                  (fun fi m hfiMem hfiN hfiP hfiB hfiR hndP hmL hmEq stPro retPc _ hrelPro habPro hpcPro _ hroomPro
                       hcBody hrBody hbp4 hepi4' hepi63' hleEpi' hfnSz' hsfPro hsrPro => by
                    have hchk0 := hchk
                    simp only [programCheck, Bool.and_eq_true, List.all_eq_true] at hchk0
                    have hfc := hchk0.1.1.2 (.function fi) hfiMem
                    rw [← hL] at hfc
                    simp only [fnCheck, Bool.and_eq_true, decide_eq_true_eq] at hfc
                    obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨_, _⟩, hwfB⟩, hfwB⟩, _⟩, _⟩, _⟩, _⟩, hwhB⟩, _⟩, hstkB⟩ := hfc
                    rw [hfiN] at hstkB
                    rw [hfiP] at hwfB hwhB hstkB
                    rw [hfiB] at hwfB hfwB hwhB hstkB
                    by_cases hfl : canFastLeaf fi.params calleeBody = true
                    · have hflP : canFastLeaf fmeta.params calleeBody = true := by rwa [← hfiP]
                      simp only [compileFnBody, fnBodyBytes, hfl, ↓reduceIte] at hcBody hrBody hepi4' hepi63' hleEpi' hfnSz' ⊢
                      have hstepF := (fastCompileBody_correct L decls K hadm fi.params calleeBody
                        (countFrameWords 0 calleeBody) (m.entryPc + prologueBytes (countFrameWords 0 calleeBody))
                        (m.entryPc + prologueBytes (countFrameWords 0 calleeBody) + fastBodyBytes fi.params calleeBody)
                        (st.regs R_FP) (BitVec.ofNat 64 retPc)
                        (callEntryStateHOLFinite panSt calleeLocals) calleeOutSt stPro calleeRes
                        hfl hndP hrelPro habPro hfwB (Nat.le_refl _) hpcPro hcBody hrBody
                        hbp4 hepi4' hepi63' hleEpi' hfnSz' hsfPro hsrPro hcb hresGood).2.2
                      have hleS : fastBodySteps fi.params calleeBody ≤ calleeSteps := by
                        dsimp only [calleeSteps]; unfold fnBodySteps; rw [if_pos hflP, ← hfiP]; omega
                      exact stmtPost_weaken hstepF hleS
                    · have hflF : canFastLeaf fi.params calleeBody = false := Bool.eq_false_iff.mpr hfl
                      have hflPF : canFastLeaf fmeta.params calleeBody = false := by rwa [← hfiP]
                      simp only [compileFnBody, fnBodyBytes, hflF, Bool.false_eq_true, ↓reduceIte] at hcBody hrBody hepi4' hepi63' hleEpi' hfnSz' ⊢
                      have hstepB := (ih
                        (callEntryStateHOLFinite panSt calleeLocals) calleeBody (Or.inl hceLt)
                        (initParamEnv fmeta.params) 0 (countFrameWords 0 calleeBody) (paramsWords fmeta.params)
                        (budget fname - (2 + countFrameWords 0 calleeBody))
                        (m.entryPc + prologueBytes (countFrameWords 0 calleeBody))
                        (m.entryPc + prologueBytes (countFrameWords 0 calleeBody) + stmtBytes L (initParamEnv fmeta.params) 0 calleeBody)
                        none (st.regs R_FP) (BitVec.ofNat 64 retPc) stPro calleeRes calleeOutSt
                        hterm (by rw [← hfiP]; exact hrelPro) hfwB (Nat.le_refl _) (by rw [← hfiP]; exact habPro)
                        hpcPro (by rw [← hfiP]; exact hcBody) (by rw [← hfiP]; exact hrBody)
                        hbp4 (by rw [← hfiP]; exact hepi4') (by rw [← hfiP]; exact hepi63')
                        (Nat.le_refl _) (by rw [← hfiP]; exact hfnSz')
                        (fun _ h => by cases h) hwfB hstkB hroomPro hwhB hsfPro hsrPro hcb
                        (fun h => hresGood (Or.inr (Or.inr (Or.inr (Or.inl h)))))
                        (fun h => hresGood (Or.inr (Or.inr (Or.inr (Or.inr h)))))).2.2
                      have hcsEq : calleeSteps = stmtStraightSteps L (initParamEnv fmeta.params) 0 calleeBody +
                          M * ((callEntryStateHOLFinite panSt calleeLocals).clock - calleeOutSt.clock) := by
                        dsimp only [calleeSteps]; unfold fnBodySteps; simp only [hflPF, Bool.false_eq_true, ↓reduceIte]
                      rw [hcsEq]
                      simpa only [hfiP] using hstepB)
              have h10M : 10 + calleeSteps ≤ M * (panSt.clock - calleeOutSt.clock) := by
                have hce : (callEntryStateHOLFinite panSt calleeLocals).clock = panSt.clock - 1 := rfl
                dsimp only [calleeSteps]
                have hmul : M + M * ((panSt.clock - 1) - calleeOutSt.clock) = M * (panSt.clock - calleeOutSt.clock) := by
                  rw [show M + M * ((panSt.clock - 1) - calleeOutSt.clock) = M * (1 + ((panSt.clock - 1) - calleeOutSt.clock)) by rw [Nat.mul_add, Nat.mul_one]]; congr 1; omega
                rw [hce]; omega
              -- Now dispatch on `info`!
              cases info with
              | none =>
                have hcSplit := hcode
                simp only [compileStmt, hlookFn] at hcSplit
                rw [codeLoadedAt_append] at hcSplit
                have hprefLen : progBytesLen (compileExpList L env args ++
                    emitCall (curPc + progBytesLen (compileExpList L env args)) fmeta.entryPc ++
                    emitAddSp (8 * (paramsWords fmeta.params : Int))) =
                    progBytesLen (compileExpList L env args) + 8 +
                    progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) := by
                  rw [progBytesLen_append, progBytesLen_append, emitCall_bytes]
                have hca' := hca hcSplit.1 (by simp only [stmtBytes, hlookFn] at hrange; exact pcExecRange_sub hrange (Nat.le_refl _) (by omega))
                have hcJmp := hcSplit.2
                rw [hprefLen, show curPc + (progBytesLen (compileExpList L env args) + 8 +
                    progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int)))) =
                  curPc + progBytesLen (compileExpList L env args) + 8 +
                    progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) by omega] at hcJmp
                have hpost := exec_call_post_none L decls K env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
                  panSt calleeOutSt st fname args fmeta calleeRes _ hlookFn hcur4 hepi4 hepi63 hcurLeEpi hfnSize
                  hrange hcJmp hca'
                cases calleeRes with
                | none => exact False.elim (hresGood (Or.inl rfl))
                | some cr =>
                  cases cr with
                  | «break» => exact False.elim (hresGood (Or.inr (Or.inl rfl)))
                  | «continue» => exact False.elim (hresGood (Or.inr (Or.inr (Or.inl rfl))))
                  | error => exact False.elim (hresGood (Or.inr (Or.inr (Or.inr (Or.inl rfl)))))
                  | timeOut => exact False.elim (hresGood (Or.inr (Or.inr (Or.inr (Or.inr rfl)))))
                  | returned rv =>
                    dsimp only at heval
                    split_ifs at heval with hshR
                    · simp only [Prod.mk.injEq] at heval; obtain ⟨rfl, rfl⟩ := heval
                      refine ⟨by dsimp only [emptyLocalsHOLFinite]; omega, horC,
                        stmtPost_weaken hpost (by dsimp only [emptyLocalsHOLFinite]; simp only [stmtStraightSteps, hlookFn]; omega)⟩
                    · simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
                  | exception eid ev =>
                    simp only [Prod.mk.injEq] at heval; obtain ⟨rfl, rfl⟩ := heval
                    refine ⟨by dsimp only [emptyLocalsHOLFinite]; omega, horC,
                      stmtPost_weaken hpost (by dsimp only [emptyLocalsHOLFinite]; simp only [stmtStraightSteps, hlookFn]; omega)⟩
                  | finalFfi ev =>
                    simp only [Prod.mk.injEq] at heval; obtain ⟨rfl, rfl⟩ := heval
                    refine ⟨by dsimp only [emptyLocalsHOLFinite]; omega, horC,
                      stmtPost_weaken hpost (by dsimp only [emptyLocalsHOLFinite]; simp only [stmtStraightSteps, hlookFn]; omega)⟩
              | some pair =>
                rcases pair with ⟨retTarget, handler⟩
                simp only [Bool.and_eq_true] at hinfoWf
                obtain ⟨hrtWfB, hhandWfB⟩ := hinfoWf
                have htWf : (match (generalizing := false) retTarget with
                    | none => True
                    | some (.local, x) => ∃ slot, env.lookup x = some slot ∧ slot.shape = fmeta.returnShape
                    | some (.global, g) => ∃ idx, L.globalIdx g = some idx ∧ fmeta.returnShape = .one : Prop) := by
                  cases retTarget with
                  | none => trivial
                  | some kn =>
                    rcases kn with ⟨k, n⟩
                    cases k with
                    | «local» =>
                      cases hlu : env.lookup n with
                      | none => simp [hlu] at hrtWfB
                      | some sl => simp [hlu] at hrtWfB; exact ⟨sl, hlu, hrtWfB⟩
                    | global =>
                      simp only [Bool.and_eq_true, Option.isSome_iff_exists, decide_eq_true_eq] at hrtWfB
                      exact ⟨hrtWfB.1.choose, hrtWfB.1.choose_spec, hrtWfB.2⟩
                have hprefLen : progBytesLen (compileExpList L env args ++
                    emitCall (curPc + progBytesLen (compileExpList L env args)) fmeta.entryPc ++
                    emitAddSp (8 * (paramsWords fmeta.params : Int))) =
                    progBytesLen (compileExpList L env args) + 8 +
                    progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) := by
                  rw [progBytesLen_append, progBytesLen_append, emitCall_bytes]
                cases handler with
                | none =>
                  have hcSplit := hcode
                  simp only [compileStmt, hlookFn] at hcSplit
                  have hcAssoc : CodeLoadedAt decls curPc
                      ((compileExpList L env args ++ emitCall (curPc + progBytesLen (compileExpList L env args)) fmeta.entryPc ++
                        emitAddSp (8 * (paramsWords fmeta.params : Int))) ++
                       (emitJumpCmpImm .equal R_EXN 0 4 ++
                        emitJump (curPc + progBytesLen (compileExpList L env args) + 8 +
                          progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) + jumpCmpImmBytes 4) epiPc ++
                        match (generalizing := false) retTarget with
                        | none => []
                        | some (.local, x) => match env.lookup x with
                          | some slot => emitStoreRetRegs R_FP slot.fpOffset (-8) (shapeWords fmeta.returnShape)
                          | none => []
                        | some (.global, g) => match L.globalIdx g with
                          | some idx => [.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx))))]
                          | none => [])) := by
                    cases retTarget with
                    | none => simpa only [List.append_assoc] using hcSplit
                    | some kn =>
                      rcases kn with ⟨k, n⟩
                      cases k with
                      | «local» => cases hlu : env.lookup n <;> (simp only [hlu] at hcSplit ⊢; simpa only [List.append_assoc] using hcSplit)
                      | global => cases hgi : L.globalIdx n <;> (simp only [hgi] at hcSplit ⊢; simpa only [List.append_assoc] using hcSplit)
                  rw [codeLoadedAt_append] at hcAssoc
                  have hca' := hca hcAssoc.1 (by simp only [stmtBytes, hlookFn] at hrange; exact pcExecRange_sub hrange (Nat.le_refl _) (by omega))
                  have hcTail := hcAssoc.2; rw [hprefLen] at hcTail
                  rw [show curPc + (progBytesLen (compileExpList L env args) + 8 + progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int)))) =
                        curPc + progBytesLen (compileExpList L env args) + 8 + progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) by omega] at hcTail
                  have hretShMatch : ∀ rv, calleeRes = some (.returned rv) → shapeOfHOLExact rv = fmeta.returnShape := by
                    intro rv hrv; rw [hrv] at heval; dsimp only at heval
                    split_ifs at heval with hsh
                    · exact ((shapeEqHOL_eq_iff _ _).mp hsh).trans hretShEq
                    · simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
                  have hpost := exec_call_post_nohandler L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
                    panSt calleeOutSt st retTarget fname args fmeta calleeRes _ hlookFn hflatRet hretW8
                    (by cases retTarget with | none => exact htWf | some kn => rcases kn with ⟨k, _⟩; cases k <;> exact htWf)
                    hretShMatch hcur4 hepi4 hepi63 hcurLeEpi hfnSize hrange
                    (by cases retTarget with | none => exact hcTail | some kn => rcases kn with ⟨k, _⟩; cases k <;> exact hcTail)
                    hca'
                  cases calleeRes with
                  | none => exact False.elim (hresGood (Or.inl rfl))
                  | some cr =>
                    cases cr with
                    | «break» => exact False.elim (hresGood (Or.inr (Or.inl rfl)))
                    | «continue» => exact False.elim (hresGood (Or.inr (Or.inr (Or.inl rfl))))
                    | error => exact False.elim (hresGood (Or.inr (Or.inr (Or.inr (Or.inl rfl)))))
                    | timeOut => exact False.elim (hresGood (Or.inr (Or.inr (Or.inr (Or.inr rfl)))))
                    | returned rv =>
                      dsimp only at heval
                      split_ifs at heval with hshR
                      · cases retTarget with
                        | none =>
                          simp only [Prod.mk.injEq] at heval; obtain ⟨rfl, rfl⟩ := heval
                          refine ⟨by dsimp only; omega, horC, stmtPost_weaken hpost (by dsimp only; simp only [stmtStraightSteps, hlookFn]; omega)⟩
                        | some kn =>
                          rcases kn with ⟨k, n⟩
                          dsimp only at heval
                          split_ifs at heval with hvv
                          · simp only [Prod.mk.injEq] at heval; obtain ⟨rfl, rfl⟩ := heval
                            refine ⟨by cases k <;> (dsimp only [setKvarHOLFinite, setVarHOLFinite, setGlobalHOLFinite]; omega),
                              by cases k <;> exact horC,
                              stmtPost_weaken hpost (by cases k <;> (dsimp only [setKvarHOLFinite, setVarHOLFinite, setGlobalHOLFinite]; simp only [stmtStraightSteps, hlookFn]; omega))⟩
                          · simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
                      · simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
                    | exception eid ev =>
                      simp only [Prod.mk.injEq] at heval; obtain ⟨rfl, rfl⟩ := heval
                      refine ⟨by dsimp only [emptyLocalsHOLFinite]; omega, horC,
                        stmtPost_weaken hpost (by dsimp only [emptyLocalsHOLFinite]; cases retTarget with
                          | none => simp only [stmtStraightSteps, hlookFn]; omega
                          | some kn => rcases kn with ⟨k, _⟩; cases k <;> (simp only [stmtStraightSteps, hlookFn]; omega))⟩
                    | finalFfi ev =>
                      simp only [Prod.mk.injEq] at heval; obtain ⟨rfl, rfl⟩ := heval
                      refine ⟨by dsimp only [emptyLocalsHOLFinite]; omega, horC,
                        stmtPost_weaken hpost (by dsimp only [emptyLocalsHOLFinite]; cases retTarget with
                          | none => simp only [stmtStraightSteps, hlookFn]; omega
                          | some kn => rcases kn with ⟨k, _⟩; cases k <;> (simp only [stmtStraightSteps, hlookFn]; omega))⟩
                | some htrip =>
                  rcases htrip with ⟨hid, hvar, hbody⟩
                  cases hExnId : L.exnId hid with
                  | none => simp [hExnId] at hhandWfB
                  | some exnIdVal =>
                    cases hHlu : env.lookup hvar with
                    | none => simp [hExnId, hHlu] at hhandWfB
                    | some hslot =>
                      simp only [hExnId, hHlu, Bool.and_eq_true, decide_eq_true_eq] at hhandWfB
                      obtain ⟨⟨hExnLe, hHsh⟩, hHwf⟩ := hhandWfB
                      have hExnsNodup : L.exns.Nodup := by
                        have hchk0 := hchk; simp only [programCheck, Bool.and_eq_true] at hchk0
                        rw [hL]; exact (noDupBool_iff_nodup _).mp hchk0.1.1.1.1.1.1.2
                      have hcSplit := hcode
                      simp only [compileStmt, hlookFn, hExnId, hHlu] at hcSplit
                      have hcAssoc := codeLoadedAt_split_tail8 hcSplit
                      have hca' := hca hcAssoc.1 (by simp only [stmtBytes, hlookFn, hExnId, hHlu] at hrange; exact pcExecRange_sub hrange (Nat.le_refl _) (by omega))
                      have hcTail := hcAssoc.2; rw [hprefLen] at hcTail
                      rw [show curPc + (progBytesLen (compileExpList L env args) + 8 + progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int)))) =
                            curPc + progBytesLen (compileExpList L env args) + 8 + progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) by omega] at hcTail
                      have hretShMatch : ∀ rv, calleeRes = some (.returned rv) → shapeOfHOLExact rv = fmeta.returnShape := by
                        intro rv hrv; rw [hrv] at heval; dsimp only at heval
                        split_ifs at heval with hsh
                        · exact ((shapeEqHOL_eq_iff _ _).mp hsh).trans hretShEq
                        · simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
                      -- Check if handler actually runs
                      cases calleeRes with
                      | none => exact False.elim (hresGood (Or.inl rfl))
                      | some cr =>
                        cases cr with
                        | «break» => exact False.elim (hresGood (Or.inr (Or.inl rfl)))
                        | «continue» => exact False.elim (hresGood (Or.inr (Or.inr (Or.inl rfl))))
                        | error => exact False.elim (hresGood (Or.inr (Or.inr (Or.inr (Or.inl rfl)))))
                        | timeOut => exact False.elim (hresGood (Or.inr (Or.inr (Or.inr (Or.inr rfl)))))
                        | finalFfi ev =>
                          simp only [Prod.mk.injEq] at heval; obtain ⟨rfl, rfl⟩ := heval
                          have hpost := exec_call_post_handler L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
                            panSt calleeOutSt calleeOutSt st retTarget hid hvar hbody fname args fmeta exnIdVal hslot
                            (some (.finalFfi ev)) none _ 0 hlookFn hflatRet hretW8 hExnId hExnLe hExnsNodup hHlu hHsh hHwf
                            (by cases retTarget with | none => exact htWf | some kn => rcases kn with ⟨k, _⟩; cases k <;> exact htWf)
                            hretShMatch hcur4 hepi4 hepi63 hcurLeEpi hfnSize
                            (fun bpc hb => by have := hbpc bpc hb; exact ⟨this.2.1, this.2.2⟩) hrange hcTail hca'
                            (fun _ h => by cases h)
                          refine ⟨by dsimp only [emptyLocalsHOLFinite]; omega, horC,
                            stmtPost_weaken hpost (by dsimp only [emptyLocalsHOLFinite]; simp only [stmtStraightSteps, hlookFn]; omega)⟩
                        | returned rv =>
                          have hpost := exec_call_post_handler L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
                            panSt calleeOutSt calleeOutSt st retTarget hid hvar hbody fname args fmeta exnIdVal hslot
                            (some (.returned rv)) none _ 0 hlookFn hflatRet hretW8 hExnId hExnLe hExnsNodup hHlu hHsh hHwf
                            (by cases retTarget with | none => exact htWf | some kn => rcases kn with ⟨k, _⟩; cases k <;> exact htWf)
                            hretShMatch hcur4 hepi4 hepi63 hcurLeEpi hfnSize
                            (fun bpc hb => by have := hbpc bpc hb; exact ⟨this.2.1, this.2.2⟩) hrange hcTail hca'
                            (fun _ h => by cases h)
                          dsimp only at heval
                          split_ifs at heval with hshR
                          · cases retTarget with
                            | none =>
                              simp only [Prod.mk.injEq] at heval; obtain ⟨rfl, rfl⟩ := heval
                              refine ⟨by dsimp only; omega, horC, stmtPost_weaken hpost (by dsimp only; simp only [stmtStraightSteps, hlookFn]; omega)⟩
                            | some kn =>
                              rcases kn with ⟨k, n⟩
                              dsimp only at heval
                              split_ifs at heval with hvv
                              · simp only [Prod.mk.injEq] at heval; obtain ⟨rfl, rfl⟩ := heval
                                refine ⟨by cases k <;> (dsimp only [setKvarHOLFinite, setVarHOLFinite, setGlobalHOLFinite]; omega),
                                  by cases k <;> exact horC,
                                  stmtPost_weaken hpost (by cases k <;> (dsimp only [setKvarHOLFinite, setVarHOLFinite, setGlobalHOLFinite]; simp only [stmtStraightSteps, hlookFn]; omega))⟩
                              · simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
                          · simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
                        | exception eid ev =>
                          dsimp only at heval
                          by_cases heid : eid = hid
                          · subst heid
                            rw [if_pos rfl] at heval
                            cases hesh : panSt.eshapes.lookup eid with
                            | none => simp [hesh] at heval; exact absurd heval.1.symm hnoErr
                            | some shE =>
                              simp only [hesh] at heval
                              split_ifs at heval with hcondH
                              · -- Handler body executes!
                                have hclkH : panSt'.clock ≤ calleeOutSt.clock :=
                                  evaluateHOLFiniteState_clock_le_result (setVarHOLFinite hvar ev { calleeOutSt with locals := panSt.locals }) hbody res panSt' heval
                                have horH : panSt'.ffi.oracle = calleeOutSt.ffi.oracle :=
                                  evaluateHOLFiniteState_oracle_eq (setVarHOLFinite hvar ev { calleeOutSt with locals := panSt.locals }) hbody res panSt' heval
                                -- Extract `CodeLoadedAt` and bounds for `hbody`
                                have hbHS0 : instBytes (.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset)))) = 4 := by
                                  simp [instBytes, riscvEnc, riscvAst, riscvMemop, riscvEncode]
                                have hbHClr : instBytes (.inst (.const R_EXN 0)) = 4 := by decide
                                set pcAfter := curPc + progBytesLen (compileExpList L env args) + 8 +
                                  progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int)))
                                set pcHBody := pcAfter + jumpCmpImmBytes (storeRetBytesLen L env fmeta.returnShape retTarget + 4) +
                                  storeRetBytesLen L env fmeta.returnShape retTarget + 4 +
                                  jumpCmpImmBytes (8 + stmtBytes L env nextSlot hbody + 4) + 8
                                have hstmtB0 : curPc + (progBytesLen (compileExpList L env args) + 8 +
                                    progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) +
                                    jumpCmpImmBytes (storeRetBytesLen L env fmeta.returnShape retTarget + 4) +
                                    (storeRetBytesLen L env fmeta.returnShape retTarget + 4) +
                                    (jumpCmpImmBytes (8 + stmtBytes L env nextSlot hbody + 4) +
                                      (8 + stmtBytes L env nextSlot hbody) + 4 + 4)) ≤ epiPc := by
                                  have h0 := hcurLeEpi
                                  simp only [stmtBytes, hlookFn, hExnId, hHlu, hbHS0, hbHClr] at h0
                                  cases retTarget with
                                  | none => exact h0
                                  | some kn => rcases kn with ⟨k, _⟩; cases k <;> exact h0
                                have hrange0 : PcExecRange curPc (progBytesLen (compileExpList L env args) + 8 +
                                    progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) +
                                    jumpCmpImmBytes (storeRetBytesLen L env fmeta.returnShape retTarget + 4) +
                                    (storeRetBytesLen L env fmeta.returnShape retTarget + 4) +
                                    (jumpCmpImmBytes (8 + stmtBytes L env nextSlot hbody + 4) +
                                      (8 + stmtBytes L env nextSlot hbody) + 4 + 4)) := by
                                  have h0 := hrange
                                  simp only [stmtBytes, hlookFn, hExnId, hHlu, hbHS0, hbHClr] at h0
                                  cases retTarget with
                                  | none => exact h0
                                  | some kn => rcases kn with ⟨k, _⟩; cases k <;> exact h0
                                have hcHBody : CodeLoadedAt decls pcHBody (compileStmt L env nextSlot pcHBody epiPc breakPc hbody) := by
                                  have ht := hcTail
                                  rw [codeLoadedAt_append, codeLoadedAt_append, codeLoadedAt_append, codeLoadedAt_append,
                                      codeLoadedAt_append, codeLoadedAt_append, codeLoadedAt_append] at ht
                                  have h6 := ht.1.1.2
                                  have hbHS : progBytesLen [.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset))),
                                      .inst (.const R_EXN 0)] = 8 := by
                                    simp only [progBytesLen_cons, progBytesLen_nil, Nat.add_zero]; rw [hbHS0, hbHClr]
                                  rw [progBytesLen_append, progBytesLen_append, progBytesLen_append, progBytesLen_append, hbHS] at h6
                                  clear hcSplit hcAssoc hcTail ht hcode hrange hcurLeEpi hbpc hwf hstk heval
                                    hwhileM hcfw hrtWfB htWf hrange0 hca' ih
                                  dsimp only [pcHBody]
                                  have hfinish : ∀ X : Nat,
                                      curPc + (progBytesLen (compileExpList L env args) + 8 +
                                        progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) +
                                        jumpCmpImmBytes (X + 4) + (X + 4) +
                                        (jumpCmpImmBytes (8 + stmtBytes L env nextSlot hbody + 4) +
                                          (8 + stmtBytes L env nextSlot hbody) + 4 + 4)) ≤ epiPc →
                                      CodeLoadedAt decls
                                        (pcAfter + (progBytesLen (emitJumpCmpImm .notEqual R_EXN 0 (X + 4)) + X +
                                          progBytesLen (emitJump (pcAfter + jumpCmpImmBytes (X + 4) + X)
                                            (pcAfter + jumpCmpImmBytes (X + 4) + X + 4 +
                                              (jumpCmpImmBytes (8 + stmtBytes L env nextSlot hbody + 4) +
                                                (8 + stmtBytes L env nextSlot hbody) + 4 + 4))) +
                                          progBytesLen (emitJumpCmpImm .notEqual R_EXN (BitVec.ofNat 64 exnIdVal)
                                            (8 + stmtBytes L env nextSlot hbody + 4)) + 8))
                                        (compileStmt L env nextSlot
                                          (pcAfter + jumpCmpImmBytes (X + 4) + X + 4 +
                                            jumpCmpImmBytes (8 + stmtBytes L env nextSlot hbody + 4) + 8)
                                          epiPc breakPc hbody) →
                                      CodeLoadedAt decls
                                        (pcAfter + jumpCmpImmBytes (X + 4) + X + 4 +
                                          jumpCmpImmBytes (8 + stmtBytes L env nextSlot hbody + 4) + 8)
                                        (compileStmt L env nextSlot
                                          (pcAfter + jumpCmpImmBytes (X + 4) + X + 4 +
                                            jumpCmpImmBytes (8 + stmtBytes L env nextSlot hbody + 4) + 8)
                                          epiPc breakPc hbody) := by
                                    intro X hle h'
                                    rw [emitJumpCmpImm_bytes _ _ _ _ (by omega),
                                        emitJump_bytes_4 (by dsimp only [pcAfter]; omega) (by dsimp only [pcAfter]; omega)
                                          (Or.inl ⟨by dsimp only [pcAfter]; omega, by dsimp only [pcAfter]; omega⟩),
                                        emitJumpCmpImm_bytes _ _ _ _ (by omega)] at h'
                                    rw [show pcAfter + (jumpCmpImmBytes (X + 4) + X + 4 +
                                          jumpCmpImmBytes (8 + stmtBytes L env nextSlot hbody + 4) + 8) =
                                        pcAfter + jumpCmpImmBytes (X + 4) + X + 4 +
                                          jumpCmpImmBytes (8 + stmtBytes L env nextSlot hbody + 4) + 8 by omega] at h'
                                    exact h'
                                  cases retTarget with
                                  | none =>
                                    dsimp only [storeRetBytesLen] at hstmtB0 ⊢
                                    simp only [progBytesLen_nil] at h6
                                    exact hfinish 0 hstmtB0 h6
                                  | some kn =>
                                    rcases kn with ⟨k, n⟩
                                    cases k with
                                    | «local» =>
                                      cases hlu : env.lookup n with
                                      | none =>
                                        simp only [hlu, storeRetBytesLen, progBytesLen_nil] at hstmtB0 h6 ⊢
                                        exact hfinish 0 hstmtB0 h6
                                      | some slot =>
                                        simp only [hlu, storeRetBytesLen] at hstmtB0 h6 ⊢
                                        exact hfinish _ hstmtB0 h6
                                    | global =>
                                      cases hgi : L.globalIdx n with
                                      | none =>
                                        simp only [hgi, storeRetBytesLen, progBytesLen_nil] at hstmtB0 h6 ⊢
                                        exact hfinish 0 hstmtB0 h6
                                      | some idx =>
                                        simp only [hgi, storeRetBytesLen, progBytesLen_cons, progBytesLen_nil, Nat.add_zero] at hstmtB0 h6 ⊢
                                        exact hfinish _ hstmtB0 h6
                                have hpost := exec_call_post_handler L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
                                  panSt calleeOutSt panSt' st retTarget eid hvar hbody fname args fmeta exnIdVal hslot
                                  (some (.exception eid ev)) res _
                                  (stmtStraightSteps L env nextSlot hbody + M * (calleeOutSt.clock - panSt'.clock))
                                  hlookFn hflatRet hretW8 hExnId hExnLe hExnsNodup hHlu hHsh hHwf
                                  (by cases retTarget with | none => exact htWf | some kn => rcases kn with ⟨k, _⟩; cases k <;> exact htWf)
                                  hretShMatch hcur4 hepi4 hepi63 hcurLeEpi hfnSize
                                  (fun bpc hb => by have := hbpc bpc hb; exact ⟨this.2.1, this.2.2⟩) hrange hcTail hca'
                                  (fun ev' hev' stH hrelH hpcH hfpH hsfH hsrH => by
                                    simp only [Option.some.injEq, PanSemResultExact.exception.injEq] at hev'
                                    obtain ⟨_, rfl⟩ := hev'
                                    have hpcHEq : pcHBody = curPc + progBytesLen (compileExpList L env args) + 8 +
                                        progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) +
                                        jumpCmpImmBytes (storeRetBytesLen L env fmeta.returnShape retTarget + 4) +
                                        storeRetBytesLen L env fmeta.returnShape retTarget + 4 +
                                        jumpCmpImmBytes (instBytes (.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset)))) +
                                          instBytes (.inst (.const R_EXN 0)) + stmtBytes L env nextSlot hbody + 4) +
                                        (instBytes (.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset)))) +
                                          instBytes (.inst (.const R_EXN 0))) := by
                                      dsimp only [pcHBody, pcAfter]; rw [hbHS0, hbHClr]
                                    have hpcH' : stH.pc = BitVec.ofNat 64 pcHBody := by
                                      rw [hpcH, hpcHEq]
                                      apply congrArg (BitVec.ofNat 64)
                                      cases retTarget with
                                      | none => rfl
                                      | some kn => rcases kn with ⟨k, _⟩; cases k <;> rfl
                                    have hpcH4 : pcHBody % 4 = 0 := by
                                      have h1 := progBytesLen_eq_four_mul_steps (compileExpList L env args)
                                      have h2 := progBytesLen_eq_four_mul_steps (emitAddSp (8 * (paramsWords fmeta.params : Int)))
                                      have h3 : storeRetBytesLen L env fmeta.returnShape retTarget % 4 = 0 := by
                                        rw [← progBytesLen_storeRet_eq, progBytesLen_eq_four_mul_steps]; omega
                                      have h4 : jumpCmpImmBytes (storeRetBytesLen L env fmeta.returnShape retTarget + 4) % 4 = 0 := by
                                        unfold jumpCmpImmBytes; split_ifs <;> decide
                                      have h5 : jumpCmpImmBytes (8 + stmtBytes L env nextSlot hbody + 4) % 4 = 0 := by
                                        unfold jumpCmpImmBytes; split_ifs <;> decide
                                      dsimp only [pcHBody, pcAfter]; omega
                                    have hresH := (ih
                                      (setVarHOLFinite hvar ev { calleeOutSt with locals := panSt.locals }) hbody
                                      (Or.inl (by dsimp only [setVarHOLFinite]; omega))
                                      env nextSlot fw aw rem pcHBody epiPc breakPc savedFp savedRa stH res panSt'
                                      (by change TerminalExtOracle calleeOutSt.ffi.oracle; rw [horC]; exact hterm)
                                      hrelH hfw256 (by simpa only [countFrameWords] using hcfw) habove
                                      hpcH' hcHBody
                                      (pcExecRange_sub hrange0 (by dsimp only [pcHBody, pcAfter]; omega)
                                        (by dsimp only [pcHBody, pcAfter]; omega))
                                      hpcH4 hepi4 hepi63
                                      (by dsimp only [pcHBody, pcAfter]; omega)
                                      (by dsimp only [pcHBody, pcAfter]; omega)
                                      (fun bpc hb => by
                                        have h0 := hbpc bpc hb
                                        have h0' : curPc + (progBytesLen (compileExpList L env args) + 8 +
                                            progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) +
                                            jumpCmpImmBytes (storeRetBytesLen L env fmeta.returnShape retTarget + 4) +
                                            (storeRetBytesLen L env fmeta.returnShape retTarget + 4) +
                                            (jumpCmpImmBytes (8 + stmtBytes L env nextSlot hbody + 4) +
                                              (8 + stmtBytes L env nextSlot hbody) + 4 + 4)) ≤ bpc := by
                                          have h1 := h0.2.1
                                          simp only [stmtBytes, hlookFn, hExnId, hHlu, hbHS0, hbHClr] at h1
                                          cases retTarget with
                                          | none => exact h1
                                          | some kn => rcases kn with ⟨k, _⟩; cases k <;> exact h1
                                        dsimp only [pcHBody, pcAfter]; exact ⟨h0.1, by omega, h0.2.2⟩)
                                      hHwf hstkHand (by rw [hfpH]; exact hroom) (by simpa only [stmtMaxWhileTickSteps] using hwhileM)
                                      (by rw [hfpH]; exact hsfH) (by rw [hfpH]; exact hsrH) heval hnoErr hnoTo).2.2
                                    rw [hpcHEq] at hresH
                                    cases retTarget with
                                    | none => exact hresH
                                    | some kn => rcases kn with ⟨k, _⟩; cases k <;> exact hresH)
                                dsimp only at hpost
                                rw [if_pos rfl] at hpost
                                refine ⟨by omega, horH.trans horC, stmtPost_weaken hpost ?_⟩
                                have hmul : M * (panSt.clock - calleeOutSt.clock) + M * (calleeOutSt.clock - panSt'.clock) =
                                    M * (panSt.clock - panSt'.clock) := by rw [← Nat.mul_add]; congr 1; omega
                                simp only [stmtStraightSteps, hlookFn]; omega
                              · simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
                          · rw [if_neg heid] at heval
                            simp only [Prod.mk.injEq] at heval; obtain ⟨rfl, rfl⟩ := heval
                            have hpost := exec_call_post_handler L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
                              panSt calleeOutSt calleeOutSt st retTarget hid hvar hbody fname args fmeta exnIdVal hslot
                              (some (.exception eid ev)) none _ 0 hlookFn hflatRet hretW8 hExnId hExnLe hExnsNodup hHlu hHsh hHwf
                              (by cases retTarget with | none => exact htWf | some kn => rcases kn with ⟨k, _⟩; cases k <;> exact htWf)
                              hretShMatch hcur4 hepi4 hepi63 hcurLeEpi hfnSize
                              (fun bpc hb => by have := hbpc bpc hb; exact ⟨this.2.1, this.2.2⟩) hrange hcTail hca'
                              (fun _ h => by simp only [Option.some.injEq, PanSemResultExact.exception.injEq] at h; exact absurd h.1 heid)
                            dsimp only at hpost
                            rw [if_neg heid] at hpost
                            refine ⟨by dsimp only [emptyLocalsHOLFinite]; omega, horC,
                              stmtPost_weaken hpost (by dsimp only [emptyLocalsHOLFinite]; simp only [stmtStraightSteps, hlookFn]; omega)⟩
  | decCall x sh fname args cont =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
    dsimp only at heval
    have hwf0 := hwf
    simp only [stmtWf] at hwf0
    cases hlookFn : L.lookupFn fname with
    | none => simp [hlookFn] at hwf0
    | some fmeta =>
      rw [hlookFn] at hwf0; dsimp only at hwf0
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hwf0
      obtain ⟨⟨⟨⟨⟨⟨hflat, hshEq⟩, hw8⟩, hwfArgs⟩, haw254⟩, hnextLe⟩, hwfCont⟩ := hwf0
      have hstk0 := hstk
      unfold stmtStackOk at hstk0
      rw [hlookFn] at hstk0; dsimp only at hstk0
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hstk0
      obtain ⟨⟨hstkArgs, hstkBud⟩, hstkCont⟩ := hstk0
      cases hargs : evalListHOLFinite panSt args with
      | none => simp only [hargs, Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
      | some argVals =>
        simp only [hargs] at heval
        cases hlc : lookupCodeHOLFinite panSt.code.lookup fname argVals with
        | none => simp [hlc] at heval; exact absurd heval.1.symm hnoErr
        | some triple =>
          rcases triple with ⟨calleeBody, calleeLocals, retSh⟩
          simp only [hlc] at heval
          by_cases hclk0 : panSt.clock = 0
          · rw [if_pos hclk0] at heval; simp only [Prod.mk.injEq] at heval
            exact absurd heval.1.symm hnoTo
          · rw [if_neg hclk0] at heval
            have hceLt : (callEntryStateHOLFinite panSt calleeLocals).clock < panSt.clock := by
              simp only [callEntryStateHOLFinite]; omega
            cases hcb : evaluateHOLFiniteState (callEntryStateHOLFinite panSt calleeLocals) calleeBody with
            | mk calleeRes calleeOutSt =>
              rw [hcb] at heval; dsimp only at heval
              have hclkC : calleeOutSt.clock ≤ (callEntryStateHOLFinite panSt calleeLocals).clock :=
                evaluateHOLFiniteState_clock_le_result (callEntryStateHOLFinite panSt calleeLocals) calleeBody calleeRes calleeOutSt hcb
              have horC : calleeOutSt.ffi.oracle = panSt.ffi.oracle :=
                evaluateHOLFiniteState_oracle_eq (callEntryStateHOLFinite panSt calleeLocals) calleeBody calleeRes calleeOutSt hcb
              have hresGood : calleeRes = none ∨ calleeRes = some .break ∨ calleeRes = some .continue ∨
                  calleeRes = some .error ∨ calleeRes = some .timeOut → False := by
                intro hbad
                rcases hbad with rfl | rfl | rfl | rfl | rfl <;>
                  (simp only [Prod.mk.injEq] at heval; first | exact hnoErr heval.1.symm | exact hnoTo heval.1.symm)
              have hcalleeM : 10 + fnBodySteps L fmeta.params calleeBody ≤ M := by
                have hcodeEx : ∃ params, panSt.code.lookup fname = some (params, calleeBody, retSh) := by
                  unfold lookupCodeHOLFinite at hlc; split at hlc
                  · cases hlc
                  · rename_i b' cl' rs' hlc'; simp only [Option.some.injEq, Prod.mk.injEq] at hlc
                    obtain ⟨rfl, _, rfl⟩ := hlc
                    unfold lookupCodeHOLExact at hlc'; cases hf : panSt.code.lookup fname with
                    | none => simp [hf] at hlc'
                    | some tr => rcases tr with ⟨ps, bd, rs⟩; simp only [hf] at hlc'; split_ifs at hlc'
                                 simp only [Option.some.injEq, Prod.mk.injEq] at hlc'
                                 obtain ⟨rfl, _, rfl⟩ := hlc'; exact ⟨ps, rfl⟩
                obtain ⟨ps, hps⟩ := hcodeEx
                obtain ⟨m0, hm0L, hm0P, _, _, _, hmemExt⟩ :=
                  hrel.declsOk.2.2.2.2.2.2.1 fname ps calleeBody retSh hps
                have hmeq : m0 = fmeta := by rw [hm0L] at hlookFn; exact Option.some.inj hlookFn
                subst hmeq
                have hfiEx : ∃ fi : FunDeclHOL 64, .function fi ∈ decls ∧ fi.params = ps ∧ fi.body = calleeBody := by
                  clear hchk hL hadm hrel hcode hrange hwf hstk heval hcb ih
                  induction decls with
                  | nil => simp [extractFunctions] at hmemExt
                  | cons d ds ihD =>
                    cases d with
                    | function fi =>
                      simp only [extractFunctions, List.mem_cons, Prod.mk.injEq] at hmemExt
                      rcases hmemExt with ⟨_, h2, h3, _⟩ | hr
                      · exact ⟨fi, by simp, h2.symm, h3.symm⟩
                      · obtain ⟨fi', hm, h2, h3⟩ := ihD hr; exact ⟨fi', by simp [hm], h2, h3⟩
                    | _ => obtain ⟨fi', hm, h2, h3⟩ := ihD hmemExt; exact ⟨fi', by simp [hm], h2, h3⟩
                obtain ⟨fi, hfiMem, hfiP, hfiB⟩ := hfiEx
                have hchk0 := hchk; simp only [programCheck, Bool.and_eq_true, List.all_eq_true] at hchk0
                have hfc := hchk0.1.1.2 (.function fi) hfiMem; rw [← hL] at hfc
                simp only [fnCheck, Bool.and_eq_true, decide_eq_true_eq] at hfc
                rw [hfiP, hfiB, ← hm0P] at hfc; exact hfc.1.1.1.2
              set calleeSteps := fnBodySteps L fmeta.params calleeBody +
                M * ((callEntryStateHOLFinite panSt calleeLocals).clock - calleeOutSt.clock)
              have h10M : 10 + calleeSteps ≤ M * (panSt.clock - calleeOutSt.clock) := by
                have hce : (callEntryStateHOLFinite panSt calleeLocals).clock = panSt.clock - 1 := rfl
                dsimp only [calleeSteps]
                have hmul : M + M * ((panSt.clock - 1) - calleeOutSt.clock) = M * (panSt.clock - calleeOutSt.clock) := by
                  rw [show M + M * ((panSt.clock - 1) - calleeOutSt.clock) = M * (1 + ((panSt.clock - 1) - calleeOutSt.clock)) by rw [Nat.mul_add, Nat.mul_one]]; congr 1; omega
                rw [hce]; omega
              -- Split `hcode` into prefix ++ tail
              have hprefLen : progBytesLen (compileExpList L env args ++
                  emitCall (curPc + progBytesLen (compileExpList L env args)) fmeta.entryPc ++
                  emitAddSp (8 * (paramsWords fmeta.params : Int))) =
                  progBytesLen (compileExpList L env args) + 8 +
                  progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) := by
                rw [progBytesLen_append, progBytesLen_append, emitCall_bytes]
              have hcSplit := hcode; simp only [compileStmt, hlookFn] at hcSplit
              have hcAssoc := codeLoadedAt_split_tail4 hcSplit
              have hcTail := hcAssoc.2; rw [hprefLen] at hcTail
              rw [show curPc + (progBytesLen (compileExpList L env args) + 8 + progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int)))) =
                    curPc + progBytesLen (compileExpList L env args) + 8 + progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) by omega] at hcTail
              have hca := exec_call_body_step L decls K budget M hchk hL hadm env fw aw curPc savedFp savedRa
                panSt calleeOutSt st fname args fmeta argVals calleeBody calleeLocals retSh calleeRes calleeSteps
                hrel hpc hlookFn hwfArgs haw254 (by omega) (by omega) hargs hlc hcAssoc.1
                (by simp only [stmtBytes, hlookFn] at hrange; exact pcExecRange_sub hrange (Nat.le_refl _) (by omega))
                hcur4 hwsFp hwsRa hresGood
                (fun fi m hfiMem hfiN hfiP hfiB hfiR hndP hmL hmEq stPro retPc _ hrelPro habPro hpcPro _ hroomPro
                     hcBody hrBody hbp4 hepi4' hepi63' hleEpi' hfnSz' hsfPro hsrPro => by
                  have hchk0 := hchk; simp only [programCheck, Bool.and_eq_true, List.all_eq_true] at hchk0
                  have hfc := hchk0.1.1.2 (.function fi) hfiMem; rw [← hL] at hfc
                  simp only [fnCheck, Bool.and_eq_true, decide_eq_true_eq] at hfc
                  obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨_, _⟩, hwfB⟩, hfwB⟩, _⟩, _⟩, _⟩, _⟩, hwhB⟩, _⟩, hstkB⟩ := hfc
                  rw [hfiN] at hstkB
                  rw [hfiP] at hwfB hwhB hstkB
                  rw [hfiB] at hwfB hfwB hwhB hstkB
                  by_cases hfl : canFastLeaf fi.params calleeBody = true
                  · have hflP : canFastLeaf fmeta.params calleeBody = true := by rwa [← hfiP]
                    simp only [compileFnBody, fnBodyBytes, hfl, ↓reduceIte] at hcBody hrBody hepi4' hepi63' hleEpi' hfnSz' ⊢
                    have hstepF := (fastCompileBody_correct L decls K hadm fi.params calleeBody
                      (countFrameWords 0 calleeBody) (m.entryPc + prologueBytes (countFrameWords 0 calleeBody))
                      (m.entryPc + prologueBytes (countFrameWords 0 calleeBody) + fastBodyBytes fi.params calleeBody)
                      (st.regs R_FP) (BitVec.ofNat 64 retPc)
                      (callEntryStateHOLFinite panSt calleeLocals) calleeOutSt stPro calleeRes
                      hfl hndP hrelPro habPro hfwB (Nat.le_refl _) hpcPro hcBody hrBody
                      hbp4 hepi4' hepi63' hleEpi' hfnSz' hsfPro hsrPro hcb hresGood).2.2
                    have hleS : fastBodySteps fi.params calleeBody ≤ calleeSteps := by
                      dsimp only [calleeSteps]; unfold fnBodySteps; rw [if_pos hflP, ← hfiP]; omega
                    exact stmtPost_weaken hstepF hleS
                  · have hflF : canFastLeaf fi.params calleeBody = false := Bool.eq_false_iff.mpr hfl
                    have hflPF : canFastLeaf fmeta.params calleeBody = false := by rwa [← hfiP]
                    simp only [compileFnBody, fnBodyBytes, hflF, Bool.false_eq_true, ↓reduceIte] at hcBody hrBody hepi4' hepi63' hleEpi' hfnSz' ⊢
                    have hstepB := (ih
                      (callEntryStateHOLFinite panSt calleeLocals) calleeBody (Or.inl hceLt)
                      (initParamEnv fmeta.params) 0 (countFrameWords 0 calleeBody) (paramsWords fmeta.params)
                      (budget fname - (2 + countFrameWords 0 calleeBody))
                      (m.entryPc + prologueBytes (countFrameWords 0 calleeBody))
                      (m.entryPc + prologueBytes (countFrameWords 0 calleeBody) + stmtBytes L (initParamEnv fmeta.params) 0 calleeBody)
                      none (st.regs R_FP) (BitVec.ofNat 64 retPc) stPro calleeRes calleeOutSt
                      hterm (by rw [← hfiP]; exact hrelPro) hfwB (Nat.le_refl _) (by rw [← hfiP]; exact habPro)
                      hpcPro (by rw [← hfiP]; exact hcBody) (by rw [← hfiP]; exact hrBody)
                      hbp4 (by rw [← hfiP]; exact hepi4') (by rw [← hfiP]; exact hepi63')
                      (Nat.le_refl _) (by rw [← hfiP]; exact hfnSz')
                      (fun _ h => by cases h) hwfB hstkB hroomPro hwhB hsfPro hsrPro hcb
                      (fun h => hresGood (Or.inr (Or.inr (Or.inr (Or.inl h)))))
                      (fun h => hresGood (Or.inr (Or.inr (Or.inr (Or.inr h)))))).2.2
                    have hcsEq : calleeSteps = stmtStraightSteps L (initParamEnv fmeta.params) 0 calleeBody +
                        M * ((callEntryStateHOLFinite panSt calleeLocals).clock - calleeOutSt.clock) := by
                      dsimp only [calleeSteps]; unfold fnBodySteps; simp only [hflPF, Bool.false_eq_true, ↓reduceIte]
                    rw [hcsEq]
                    simpa only [hfiP] using hstepB)
              have hretShMatch : ∀ rv, calleeRes = some (.returned rv) → shapeOfHOLExact rv = sh := by
                intro rv hrv; rw [hrv] at heval; dsimp only at heval
                split_ifs at heval with hsh
                · simp only [Bool.and_eq_true] at hsh; exact (shapeEqHOL_eq_iff _ _).mp hsh.1
                · simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
              cases calleeRes with
              | none => exact False.elim (hresGood (Or.inl rfl))
              | some cr =>
                cases cr with
                | «break» => exact False.elim (hresGood (Or.inr (Or.inl rfl)))
                | «continue» => exact False.elim (hresGood (Or.inr (Or.inr (Or.inl rfl))))
                | error => exact False.elim (hresGood (Or.inr (Or.inr (Or.inr (Or.inl rfl)))))
                | timeOut => exact False.elim (hresGood (Or.inr (Or.inr (Or.inr (Or.inr rfl)))))
                | exception eid ev =>
                  simp only [Prod.mk.injEq] at heval; obtain ⟨rfl, rfl⟩ := heval
                  have hpost := exec_decCall_post L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
                    panSt calleeOutSt calleeOutSt st x sh fname args cont fmeta (some (.exception eid ev)) none _ 0
                    hrel hfw256 hcfw habove hlookFn hflat hshEq hw8 hretShMatch hcur4 hepi4 hepi63 hcurLeEpi hfnSize
                    hrange hcTail hca (fun _ h => by cases h)
                  refine ⟨by dsimp only [emptyLocalsHOLFinite]; omega, horC,
                    stmtPost_weaken hpost (by dsimp only [emptyLocalsHOLFinite]; simp only [stmtStraightSteps, hlookFn]; omega)⟩
                | finalFfi ev =>
                  simp only [Prod.mk.injEq] at heval; obtain ⟨rfl, rfl⟩ := heval
                  have hpost := exec_decCall_post L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
                    panSt calleeOutSt calleeOutSt st x sh fname args cont fmeta (some (.finalFfi ev)) none _ 0
                    hrel hfw256 hcfw habove hlookFn hflat hshEq hw8 hretShMatch hcur4 hepi4 hepi63 hcurLeEpi hfnSize
                    hrange hcTail hca (fun _ h => by cases h)
                  refine ⟨by dsimp only [emptyLocalsHOLFinite]; omega, horC,
                    stmtPost_weaken hpost (by dsimp only [emptyLocalsHOLFinite]; simp only [stmtStraightSteps, hlookFn]; omega)⟩
                | returned rv =>
                  dsimp only at heval
                  split_ifs at heval with hshCond
                  · cases hco : evaluateHOLFiniteState (setVarHOLFinite x rv { calleeOutSt with locals := panSt.locals }) cont with
                    | mk contRes contOutSt =>
                      rw [hco] at heval; simp only [Prod.mk.injEq] at heval
                      obtain ⟨rfl, rfl⟩ := heval
                      have hclkCont : contOutSt.clock ≤ calleeOutSt.clock :=
                        evaluateHOLFiniteState_clock_le_result (setVarHOLFinite x rv { calleeOutSt with locals := panSt.locals }) cont contRes contOutSt hco
                      have horCont : contOutSt.ffi.oracle = calleeOutSt.ffi.oracle :=
                        evaluateHOLFiniteState_oracle_eq (setVarHOLFinite x rv { calleeOutSt with locals := panSt.locals }) cont contRes contOutSt hco
                      set w := shapeWords sh
                      set slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
                      set env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
                      have hstkCont' : stmtStackOk L budget env' rem cont = true := by
                        rw [← stmtStackOk_of_sameShapes L budget (envSameShapes_cons x sh 0 slotOff (envSameShapes_refl env)) rem cont]
                        exact hstkCont
                      set pcCont := curPc + progBytesLen (compileExpList L env args) + 8 +
                        progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) +
                        jumpCmpImmBytes 4 + 4 + progBytesLen (emitStoreRetRegs R_FP slotOff (-8) w)
                      have hrange0 := hrange; simp only [stmtBytes, hlookFn] at hrange0
                      have hle0 := hcurLeEpi; simp only [stmtBytes, hlookFn] at hle0
                      have hcCont : CodeLoadedAt decls pcCont (compileStmt L env' (nextSlot + w) pcCont epiPc breakPc cont) := by
                        have ht := hcTail
                        rw [codeLoadedAt_append, codeLoadedAt_append, codeLoadedAt_append] at ht
                        have h4 := ht.2
                        rw [progBytesLen_append, progBytesLen_append,
                          emitJumpCmpImm_bytes .equal R_EXN 0 4 (by omega),
                          emitJump_bytes_4 (by omega) hepi63
                            (Or.inl ⟨by omega, by omega⟩)] at h4
                        rw [show curPc + progBytesLen (compileExpList L env args) + 8 +
                              progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) +
                              (jumpCmpImmBytes 4 + 4 + progBytesLen (emitStoreRetRegs R_FP slotOff (-8) w)) = pcCont by
                              dsimp only [pcCont]; omega] at h4
                        exact h4
                      have hpcCont4 : pcCont % 4 = 0 := by
                        have h1 := progBytesLen_eq_four_mul_steps (compileExpList L env args)
                        have h2 := progBytesLen_eq_four_mul_steps (emitAddSp (8 * (paramsWords fmeta.params : Int)))
                        have h3 : jumpCmpImmBytes 4 % 4 = 0 := by decide
                        have h4 : progBytesLen (emitStoreRetRegs R_FP slotOff (-8) w) = 4 * w := emitStoreRetRegs_bytes _ _ _ _
                        dsimp only [pcCont]; omega
                      have hpost := exec_decCall_post L decls K hadm env nextSlot fw aw curPc epiPc breakPc savedFp savedRa
                        panSt calleeOutSt contOutSt st x sh fname args cont fmeta (some (.returned rv)) contRes _
                        (stmtStraightSteps L env' (nextSlot + w) cont + M * (calleeOutSt.clock - contOutSt.clock))
                        hrel hfw256 hcfw habove hlookFn hflat hshEq hw8 hretShMatch hcur4 hepi4 hepi63 hcurLeEpi hfnSize
                        hrange hcTail hca
                        (fun rv' hrv' stC hrelC habC hpcC hfpC hsfC hsrC => by
                          simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hrv'; subst hrv'
                          exact (ih
                            (setVarHOLFinite x rv { calleeOutSt with locals := panSt.locals }) cont
                            (Or.inl (by dsimp only [setVarHOLFinite]; omega))
                            env' (nextSlot + w) fw aw rem pcCont epiPc breakPc savedFp savedRa stC contRes contOutSt
                            (by change TerminalExtOracle calleeOutSt.ffi.oracle; rw [horC]; exact hterm)
                            hrelC hfw256 (by simpa only [countFrameWords] using hcfw) habC
                            hpcC hcCont
                            (pcExecRange_sub hrange0 (by dsimp only [pcCont, w, slotOff, env']; omega) (by dsimp only [pcCont, w, slotOff, env']; omega))
                            hpcCont4 hepi4 hepi63 (by dsimp only [pcCont, w, slotOff, env']; omega) (by dsimp only [pcCont, w, slotOff, env']; omega)
                            (fun bpc hb => by have := hbpc bpc hb; simp only [stmtBytes, hlookFn] at this; dsimp only [pcCont, w, slotOff, env']; exact ⟨this.1, by omega, this.2.2⟩)
                            hwfCont hstkCont' (by rw [hfpC]; exact hroom) (by simpa only [stmtMaxWhileTickSteps] using hwhileM)
                            (by rw [hfpC]; exact hsfC) (by rw [hfpC]; exact hsrC) hco hnoErr hnoTo).2.2)
                      refine ⟨by dsimp only; omega, horCont.trans horC, stmtPost_weaken hpost ?_⟩
                      have hmul : M * (panSt.clock - calleeOutSt.clock) + M * (calleeOutSt.clock - contOutSt.clock) =
                          M * (panSt.clock - contOutSt.clock) := by rw [← Nat.mul_add]; congr 1; omega
                      dsimp only; simp only [stmtStraightSteps, hlookFn]; dsimp only [w, slotOff, env']; omega
                  · simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr

end InitECandidate.Solver.PanDirect
