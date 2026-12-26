import InitECandidate.Solver.PanDirect.StmtLeafB

/-!
# Compound Statement Soundness (`StmtComp.lean`)

Provides `CodeLoadedAt` (static code availability derived from `ProgramCodeLoaded`) and
compositional soundness steps for the 4 structured control-flow statements:
- `exec_stmt_seq_step`
- `exec_stmt_dec_step`
- `exec_stmt_ite_step`
- `exec_stmt_while_step`
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.PanSemStateFiniteExact Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget

set_option autoImplicit false

/-! ## Static code-loading predicate (`CodeLoadedAt`) -/

/-- `code` is loaded at `pc` in every machine state satisfying `ProgramCodeLoaded decls`. -/
def CodeLoadedAt (decls : List (DeclHOL 64)) (pc : Nat) (code : List (HolAsm 64)) : Prop :=
  ∀ (mem : BitVec 64 → BitVec 8) (dom : BitVec 64 → Prop),
    ProgramCodeLoaded decls mem dom → CodeAt mem dom pc code

theorem codeLoadedAt_append {decls : List (DeclHOL 64)} {pc : Nat} {c1 c2 : List (HolAsm 64)} :
    CodeLoadedAt decls pc (c1 ++ c2) ↔
    CodeLoadedAt decls pc c1 ∧ CodeLoadedAt decls (pc + progBytesLen c1) c2 := by
  constructor
  · intro h
    exact ⟨fun mem dom hp => (codeAt_append.mp (h mem dom hp)).1,
           fun mem dom hp => (codeAt_append.mp (h mem dom hp)).2⟩
  · rintro ⟨h1, h2⟩ mem dom hp
    exact codeAt_append.mpr ⟨h1 mem dom hp, h2 mem dom hp⟩

theorem codeLoadedAt_of_eq {decls : List (DeclHOL 64)} {pc1 pc2 : Nat} {c1 c2 : List (HolAsm 64)}
    (hpc : pc1 = pc2) (hc : c1 = c2) (h : CodeLoadedAt decls pc1 c1) :
    CodeLoadedAt decls pc2 c2 := by
  subst hpc; subst hc; exact h

theorem countFrameWords_ge (p : ProgHOL 64) (n : Nat) : n ≤ countFrameWords n p := by
  match p with
  | .skip | .assign _ _ _ | .store _ _ | .store32 _ _ | .storeByte _ _ | .return _
  | .raise _ _ | .break | .continue | .tick | .annot _ _
  | .shMemLoad _ _ _ _ | .shMemStore _ _ _ | .extCall _ _ _ _ _ | .primitive _ _ _ =>
    exact Nat.le_refl n
  | .seq p1 _ =>
    simp only [countFrameWords]
    exact Nat.le_trans (countFrameWords_ge p1 n) (Nat.le_max_left _ _)
  | .ite _ p1 _ =>
    simp only [countFrameWords]
    exact Nat.le_trans (countFrameWords_ge p1 n) (Nat.le_max_left _ _)
  | .while _ body =>
    simp only [countFrameWords]
    exact countFrameWords_ge body n
  | .dec _ sh _ body =>
    simp only [countFrameWords]
    exact Nat.le_trans (Nat.le_add_right n _) (countFrameWords_ge body _)
  | .decCall _ sh _ _ cont =>
    simp only [countFrameWords]
    exact Nat.le_trans (Nat.le_add_right n _) (countFrameWords_ge cont _)
  | .call info _ _ =>
    match info with
    | none => exact Nat.le_refl n
    | some (_, none) => exact Nat.le_refl n
    | some (_, some (_, _, hbody)) =>
      simp only [countFrameWords]
      exact countFrameWords_ge hbody n
termination_by sizeOf p

/-! ## Helper: `compileStmt_bytesLen` and `stmtBytes_mod4` -/

theorem compileStmt_bytesLen_of_bounds (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat)
    (curPc epiPc : Nat) (breakPc : Option Nat) (p : ProgHOL 64)
    (hwf : stmtWf L env nextSlot breakPc.isSome p = true)
    (_hcur63 : curPc < 2 ^ 63) (hepi63 : epiPc < 2 ^ 63)
    (hcurLeEpi : curPc + stmtBytes L env nextSlot p ≤ epiPc)
    (hfnSize : epiPc - curPc ≤ 1000000)
    (hbpc : ∀ bpc : Nat, breakPc = some bpc →
      curPc + stmtBytes L env nextSlot p ≤ bpc ∧ bpc ≤ epiPc) :
    progBytesLen (compileStmt L env nextSlot curPc epiPc breakPc p) =
      stmtBytes L env nextSlot p := by
  apply compileStmt_bytesLen L env nextSlot curPc curPc epiPc breakPc p hwf (Nat.le_refl _) hcurLeEpi hfnSize hepi63
  intro bpc hb
  have ⟨h1, h2⟩ := hbpc bpc hb
  exact ⟨by omega, h2⟩

theorem stmtBytes_mod4 (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat)
    (curPc epiPc : Nat) (breakPc : Option Nat) (p : ProgHOL 64)
    (hwf : stmtWf L env nextSlot breakPc.isSome p = true)
    (hcur63 : curPc < 2 ^ 63) (hepi63 : epiPc < 2 ^ 63)
    (hcurLeEpi : curPc + stmtBytes L env nextSlot p ≤ epiPc)
    (hfnSize : epiPc - curPc ≤ 1000000)
    (hbpc : ∀ bpc : Nat, breakPc = some bpc →
      curPc + stmtBytes L env nextSlot p ≤ bpc ∧ bpc ≤ epiPc) :
    stmtBytes L env nextSlot p % 4 = 0 := by
  rw [← compileStmt_bytesLen_of_bounds L env nextSlot curPc epiPc breakPc p hwf hcur63 hepi63 hcurLeEpi hfnSize hbpc]
  have h4 := progBytesLen_eq_four_mul_steps (compileStmt L env nextSlot curPc epiPc breakPc p)
  omega

/-! ## Helper: `StmtPost` transfers -/

theorem stmtPost_early_transfer {σ : Type} {L : ProgLayout} {decls : List (DeclHOL 64)} {K : NatE}
    {env1 env2 : LocalEnv} {nextSlot1 nextSlot2 fw aw curPc1 curPc2 epiPc : Nat}
    {breakPc1 breakPc2 : Option Nat} {p1 p2 : ProgHOL 64} {savedFp savedRa : BitVec 64}
    {panSt panSt1 panSt2 : PanSemStateFiniteExact 64 σ} {st : AsmState 64}
    {steps : Nat} {res : Option (PanSemResultExact 64)}
    (hnotNone : res ≠ none) (hnotBreak : res ≠ some .break)
    (hmem : panSt2.memory = panSt1.memory)
    (hglobs : panSt2.globals = panSt1.globals)
    (hffi : panSt2.ffi = panSt1.ffi)
    (hdecls : DeclsLoaded L decls panSt1 → DeclsLoaded L decls panSt2)
    (h : StmtPost L decls K env1 nextSlot1 fw aw curPc1 epiPc breakPc1 p1 savedFp savedRa panSt st steps res panSt1) :
    StmtPost L decls K env2 nextSlot2 fw aw curPc2 epiPc breakPc2 p2 savedFp savedRa panSt st steps res panSt2 := by
  cases res with
  | none => exact absurd rfl hnotNone
  | some r =>
    cases r with
    | «break» => exact absurd rfl hnotBreak
    | returned v =>
      obtain ⟨hfl, hlen, st', hrun, hok, hcode, hpc, hfp, hbase, hgp, hexn, hret, hord, hgl, hdl, hsf, hsr, hcall⟩ := h
      exact ⟨hfl, hlen, st', hffi ▸ hrun, hok, hcode, hpc, hfp, hbase, hgp, hexn, hret,
        hmem ▸ hord, hglobs ▸ hgl, hdecls hdl, hsf, hsr, hcall⟩
    | exception eid v =>
      obtain ⟨id, w, hid, hpos, hle, hv, st', hrun, hok, hcode, hpc, hfp, hbase, hgp, hexn, hret0, hord, hgl, hdl, hsf, hsr, hcall⟩ := h
      exact ⟨id, w, hid, hpos, hle, hv, st', hffi ▸ hrun, hok, hcode, hpc, hfp, hbase, hgp, hexn, hret0,
        hmem ▸ hord, hglobs ▸ hgl, hdecls hdl, hsf, hsr, hcall⟩
    | finalFfi ev =>
      exact show AsmHalt (mkSubmission decls K) st panSt.ffi steps (.ffiOutcome ev) panSt2.ffi from hffi ▸ h
    | «continue» | error | timeOut => exact h

theorem stmtPost_prefix_run {σ : Type} {L : ProgLayout} {decls : List (DeclHOL 64)} {K : NatE}
    {env : LocalEnv} {nextSlot fw aw curPc epiPc : Nat} {breakPc : Option Nat}
    {p : ProgHOL 64} {savedFp savedRa : BitVec 64}
    {panSt0 panSt1 panSt2 : PanSemStateFiniteExact 64 σ} {st0 st1 : AsmState 64}
    {s0 s1 : Nat} {res : Option (PanSemResultExact 64)}
    (hrun0 : AsmRun (mkSubmission decls K) st0 panSt0.ffi s0 st1 panSt1.ffi)
    (hfp01 : st1.regs R_FP = st0.regs R_FP)
    (hcall01 : CallerStackPreserved (st0.regs R_FP) aw st0.mem st1.mem)
    (hshad01 : ShadowedMemPreserved env (st0.regs R_FP) st0.mem st1.mem)
    (hpost1 : StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc p savedFp savedRa panSt1 st1 s1 res panSt2) :
    StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc p savedFp savedRa panSt0 st0 (s0 + s1) res panSt2 := by
  cases res with
  | none =>
    obtain ⟨st2, hrun1, hrel2, hpc2, hfp2, hsf2, hsr2, hcall12, hshad12⟩ := hpost1
    rw [hfp01] at hsf2 hsr2 hcall12 hshad12
    exact ⟨st2, AsmRun.trans hrun0 hrun1, hrel2, hpc2, hfp2.trans hfp01, hsf2, hsr2,
      callerStackPreserved_trans hcall01 hcall12, shadowedMemPreserved_trans hshad01 hshad12⟩
  | some r =>
    cases r with
    | «break» =>
      obtain ⟨bpc, hbpc, st2, hrun1, hrel2, hpc2, hfp2, hsf2, hsr2, hcall12, hshad12⟩ := hpost1
      rw [hfp01] at hsf2 hsr2 hcall12 hshad12
      exact ⟨bpc, hbpc, st2, AsmRun.trans hrun0 hrun1, hrel2, hpc2, hfp2.trans hfp01, hsf2, hsr2,
        callerStackPreserved_trans hcall01 hcall12, shadowedMemPreserved_trans hshad01 hshad12⟩
    | returned v =>
      obtain ⟨hfl, hlen, st2, hrun1, hok2, hcode2, hpc2, hfp2, hbase2, hgp2, hexn2, hret2, hord2, hgl2, hdl2, hsf2, hsr2, hcall12⟩ := hpost1
      rw [hfp01] at hsf2 hsr2 hcall12
      exact ⟨hfl, hlen, st2, AsmRun.trans hrun0 hrun1, hok2, hcode2, hpc2, hfp2.trans hfp01,
        hbase2, hgp2, hexn2, hret2, hord2, hgl2, hdl2, hsf2, hsr2, callerStackPreserved_trans hcall01 hcall12⟩
    | exception eid v =>
      obtain ⟨id, w, hid, hpos, hle, hv, st2, hrun1, hok2, hcode2, hpc2, hfp2, hbase2, hgp2, hexn2, hret0, hord2, hgl2, hdl2, hsf2, hsr2, hcall12⟩ := hpost1
      rw [hfp01] at hsf2 hsr2 hcall12
      exact ⟨id, w, hid, hpos, hle, hv, st2, AsmRun.trans hrun0 hrun1, hok2, hcode2, hpc2, hfp2.trans hfp01,
        hbase2, hgp2, hexn2, hret0, hord2, hgl2, hdl2, hsf2, hsr2, callerStackPreserved_trans hcall01 hcall12⟩
    | finalFfi ev =>
      exact AsmRun.transHalt hrun0 hpost1
    | «continue» | error | timeOut => exact hpost1

/-! ## 1. `.seq p1 p2` -/

theorem exec_stmt_seq_step {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64)
    (p1 p2 : ProgHOL 64)
    (hnone : matchConstStoreChain L (.seq p1 p2) = none)
    (panSt panSt1 panSt2 : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (s1 s2 : Nat) (res1 res2 : Option (PanSemResultExact 64))
    (hpost1 : StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc p1 savedFp savedRa
      panSt st s1 res1 panSt1)
    (hpost2 : res1 = none → ∀ st1 : AsmState 64,
      StateRel L decls K env fw aw 0 panSt1 st1 →
      st1.pc = BitVec.ofNat 64 (curPc + stmtBytes L env nextSlot p1) →
      st1.regs R_FP = st.regs R_FP →
      wordStoredAt st1.mem (st.regs R_FP) savedFp →
      wordStoredAt st1.mem (st.regs R_FP + 8) savedRa →
      StmtPost L decls K env nextSlot fw aw (curPc + stmtBytes L env nextSlot p1) epiPc breakPc p2
        savedFp savedRa panSt1 st1 s2 res2 panSt2) :
    match res1 with
    | none =>
        StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc (.seq p1 p2) savedFp savedRa
          panSt st (s1 + s2) res2 panSt2
    | some r =>
        StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc (.seq p1 p2) savedFp savedRa
          panSt st s1 (some r) panSt1 := by
  cases res1 with
  | none =>
    obtain ⟨st1, hrun1, hrel1, hpc1, hfp1, hsf1, hsr1, hcall1, hshad1⟩ := hpost1
    have hp2 := hpost2 rfl st1 hrel1 hpc1 hfp1 hsf1 hsr1
    cases res2 with
    | none =>
      obtain ⟨st2, hrun2, hrel2, hpc2, hfp2, hsf2, hsr2, hcall2, hshad2⟩ := hp2
      rw [hfp1] at hsf2 hsr2 hcall2 hshad2
      refine ⟨st2, AsmRun.trans hrun1 hrun2, hrel2, ?_, hfp2.trans hfp1, hsf2, hsr2,
        callerStackPreserved_trans hcall1 hcall2, shadowedMemPreserved_trans hshad1 hshad2⟩
      simpa only [stmtBytes_seq_none hnone, Nat.add_assoc] using hpc2
    | some r2 =>
      cases r2 with
      | «break» =>
        obtain ⟨bpc, hbpc, st2, hrun2, hrel2, hpc2, hfp2, hsf2, hsr2, hcall2, hshad2⟩ := hp2
        rw [hfp1] at hsf2 hsr2 hcall2 hshad2
        exact ⟨bpc, hbpc, st2, AsmRun.trans hrun1 hrun2, hrel2, hpc2, hfp2.trans hfp1, hsf2, hsr2,
          callerStackPreserved_trans hcall1 hcall2, shadowedMemPreserved_trans hshad1 hshad2⟩
      | returned v =>
        exact stmtPost_prefix_run hrun1 hfp1 hcall1 hshad1
          (stmtPost_early_transfer (by simp) (by simp) rfl rfl rfl id hp2)
      | exception eid v =>
        exact stmtPost_prefix_run hrun1 hfp1 hcall1 hshad1
          (stmtPost_early_transfer (by simp) (by simp) rfl rfl rfl id hp2)
      | finalFfi ev =>
        exact AsmRun.transHalt hrun1 hp2
      | «continue» | error | timeOut => exact hp2
  | some r =>
    cases r with
    | «break» => exact hpost1
    | returned v => exact stmtPost_early_transfer (by simp) (by simp) rfl rfl rfl id hpost1
    | exception eid v => exact stmtPost_early_transfer (by simp) (by simp) rfl rfl rfl id hpost1
    | finalFfi ev => exact hpost1
    | «continue» | error | timeOut => exact hpost1

/-! ## 2. `.dec x sh e body` -/

theorem exec_stmt_dec_step {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64)
    (panSt bodyOutSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    [DecidablePred panSt.memaddrs]
    (x : MlS) (sh : ShapeHOL) (e : ExpHOL 64) (body : ProgHOL 64)
    (v : ValueHOL 64) (bodyRes : Option (PanSemResultExact 64)) (bodySteps : Nat)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hfw256 : fw ≤ 256)
    (hcfw : countFrameWords nextSlot (.dec x sh e body) ≤ fw)
    (habove : EnvSlotsAbove nextSlot env)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcode : CodeLoadedAt decls curPc (compileStmt L env nextSlot curPc epiPc breakPc (.dec x sh e body)))
    (hrange : PcExecRange curPc (stmtBytes L env nextSlot (.dec x sh e body)))
    (hwf : stmtWf L env nextSlot breakPc.isSome (.dec x sh e body) = true)
    (hroomE : stackStart + 8 * (fw + expStackNeed env e) ≤ (st.regs R_FP).toNat)
    (hevalE : panSt.evalHOLFinite e = some v)
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa)
    (hpostBody :
      let w := shapeWords sh
      let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
      let initBytes :=
        if isOneShape sh && canCompileWord env 0 e then
          progBytesLen (compileWord L env 0 e) +
          instBytes (.inst (.mem .store (scratchReg 0) (.addr R_FP (BitVec.ofInt 64 slotOff))))
        else
          progBytesLen (compileExp L env e) +
          progBytesLen (emitPopWordsTo R_FP slotOff (-8) w)
      let pcBody := curPc + initBytes
      ∀ st2 : AsmState 64,
        StateRel L decls K env' fw aw 0 (setVarHOLFinite x v panSt) st2 →
        EnvSlotsAbove (nextSlot + w) env' →
        st2.pc = BitVec.ofNat 64 pcBody →
        st2.regs R_FP = st.regs R_FP →
        wordStoredAt st2.mem (st.regs R_FP) savedFp →
        wordStoredAt st2.mem (st.regs R_FP + 8) savedRa →
        StmtPost L decls K env' (nextSlot + w) fw aw pcBody epiPc breakPc body savedFp savedRa
          (setVarHOLFinite x v panSt) st2 bodySteps bodyRes bodyOutSt) :
    StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc (.dec x sh e body) savedFp savedRa
      panSt st
      ((if isOneShape sh && canCompileWord env 0 e then
          progStepsLen (compileWord L env 0 e) + 1
        else
          progStepsLen (compileExp L env e) + 3 * shapeWords sh) + bodySteps)
      bodyRes { bodyOutSt with
        locals := HolFiniteMapExact.resVarEq bodyOutSt.locals (x, panSt.locals.lookup x) } := by
  simp only [stmtWf, Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq] at hwf
  obtain ⟨⟨⟨⟨hflat, hwfE⟩, hinfE⟩, hnextLe⟩, _hwfB⟩ := hwf
  have hfit : nextSlot + shapeWords sh ≤ fw := by
    simp only [countFrameWords] at hcfw
    exact Nat.le_trans (countFrameWords_ge body (nextSlot + shapeWords sh)) hcfw
  obtain ⟨shE, hinfE2, hshV, _⟩ := evalHOLFinite_shape hrel e hwfE v hevalE
  rw [hinfE] at hinfE2; simp only [Option.some.injEq] at hinfE2; subst hinfE2
  have hlenV : (flattenWords v).length = shapeWords sh := by
    rw [flattenWords_length_eq_shapeWords v (by rw [hshV]; exact hflat), hshV]
  set w := shapeWords sh
  set slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
  set sNew : LocalSlot := { name := x, shape := sh, fpOffset := slotOff }
  set env' : LocalEnv := sNew :: env
  have hfpB : stackStart + 8 * fw ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 + 8 * aw ≤ ramEnd :=
    ⟨by have := hrel.fpBounds.1; omega, hrel.fpBounds.2⟩
  have hsNewIn : SlotInRange (st.regs R_FP) fw aw sNew := by
    refine ⟨hflat, fun j hj => ?_⟩
    dsimp only [sNew, slotOff] at hj ⊢
    set off := -8 * ((nextSlot + 1 : Nat) : Int) - 8 * (j : Int)
    have hoffOk : asmAddrOffsetOkExact riscvConfig (BitVec.ofInt 64 off) = true := by
      simp only [asmAddrOffsetOkExact, asmOffsetOkExact, asmAligned, Bool.and_eq_true, decide_eq_true_eq]
      have hlo : (riscvConfig.addrOffset.1).toInt = -2048 := by decide
      have hhi : (riscvConfig.addrOffset.2).toInt = 2047 := by decide
      have hto : (BitVec.ofInt 64 off).toInt = off := by
        rw [BitVec.toInt_ofInt, Int.bmod_eq_of_le (by omega) (by omega)]
      exact ⟨⟨by omega, by omega⟩, by change _ % 1 = 0; exact Nat.mod_one _⟩
    exact ⟨hoffOk, Or.inl ⟨by omega, by omega⟩, by omega⟩
  set initBytes :=
    if isOneShape sh && canCompileWord env 0 e then
      progBytesLen (compileWord L env 0 e) +
      instBytes (.inst (.mem .store (scratchReg 0) (.addr R_FP (BitVec.ofInt 64 slotOff))))
    else
      progBytesLen (compileExp L env e) +
      progBytesLen (emitPopWordsTo R_FP slotOff (-8) w)
  set initSteps :=
    if isOneShape sh && canCompileWord env 0 e then
      progStepsLen (compileWord L env 0 e) + 1
    else
      progStepsLen (compileExp L env e) + 3 * w
  have hinit : ∃ st2 : AsmState 64,
      AsmRun (mkSubmission decls K) st panSt.ffi initSteps st2 panSt.ffi ∧
      StateRel L decls K env' fw aw 0 (setVarHOLFinite x v panSt) st2 ∧
      EnvSlotsAbove (nextSlot + w) env' ∧
      st2.pc = BitVec.ofNat 64 (curPc + initBytes) ∧
      st2.regs R_FP = st.regs R_FP ∧
      wordStoredAt st2.mem (st.regs R_FP) savedFp ∧
      wordStoredAt st2.mem (st.regs R_FP + 8) savedRa ∧
      CallerStackPreserved (st.regs R_FP) aw st.mem st2.mem ∧
      (∀ s ∈ env, ∀ j : Nat, j < shapeWords s.shape → ∀ b : Nat, b < 8 →
        st2.mem (st.regs R_FP + BitVec.ofInt 64 (s.fpOffset - 8 * (j : Int)) + BitVec.ofNat 64 b) =
        st.mem (st.regs R_FP + BitVec.ofInt 64 (s.fpOffset - 8 * (j : Int)) + BitVec.ofNat 64 b)) := by
    by_cases hfast : (isOneShape sh && canCompileWord env 0 e) = true
    · have hinitB : initBytes = progBytesLen (compileWord L env 0 e) +
          instBytes (.inst (.mem .store (scratchReg 0) (.addr R_FP (BitVec.ofInt 64 slotOff)))) := by
        simp only [initBytes, hfast, ↓reduceIte]
      have hinitS : initSteps = progStepsLen (compileWord L env 0 e) + 1 := by
        simp only [initSteps, hfast, ↓reduceIte]
      simp only [compileStmt, hfast, ↓reduceIte] at hcode
      rw [codeLoadedAt_append, codeLoadedAt_append] at hcode
      obtain ⟨⟨hcW, hcSt⟩, _hcBody⟩ := hcode
      simp only [stmtBytes, hfast, ↓reduceIte] at hrange
      simp only [Bool.and_eq_true] at hfast
      have hsh1 : sh = .one := by cases hs : sh <;> simp [hs, isOneShape] at hfast; rfl
      have hcan : canCompileWord env 0 e = true := hfast.2
      have hbSt : instBytes (.inst (.mem .store (scratchReg 0) (.addr R_FP (BitVec.ofInt 64 slotOff)))) = 4 := by
        rw [instBytes_eq_four_mul]; rfl
      rw [hbSt] at hrange
      obtain ⟨w0, hfw, st1, hrun1, hok1, hpc1, hmem1, hw1, hregs1⟩ :=
        compileWord_correct L decls K hadm env fw aw 0 panSt st curPc 0 e v
          hrel hpc hcan hwfE hevalE (hcW _ _ hrel.codeLoaded)
          (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
      have hfp1 : st1.regs R_FP = st.regs R_FP := hregs1 R_FP (Or.inr (by decide))
      have hsp1 : st1.regs R_SP = st.regs R_SP := hregs1 R_SP (Or.inr (by decide))
      have hbase1 : st1.regs R_BASE = BitVec.ofNat 64 sourceBase := (hregs1 R_BASE (Or.inr (by decide))).trans hrel.regBase
      have hgp1 : st1.regs R_GP = BitVec.ofNat 64 heapEnd := (hregs1 R_GP (Or.inr (by decide))).trans hrel.regGp
      have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hrel.okBase.memDomain_eq]
      obtain ⟨hoff, halign, _, _, _, hram, hdom⟩ :=
        slotWord_addr_props hadm hrel.fpAligned hfpB hsNewIn 0 (by dsimp only [sNew]; rw [hsh1, shapeWords]; omega)
      simp only [sNew, Int.ofNat_zero, mul_zero, sub_zero] at hoff halign hram hdom
      have hrunSt := exec_store64 decls K st1 panSt.ffi (curPc + progBytesLen (compileWord L env 0 e))
        (scratchReg 0) R_FP (BitVec.ofInt 64 slotOff) hok1 hpc1
        (by rw [hmem1, hdom1]; exact hcSt _ _ hrel.codeLoaded)
        (pcExecRange_sub hrange (by omega) (by omega))
        (by decide) (by decide) hoff (by rw [hfp1]; exact halign)
        (fun b hb => by rw [hfp1, hok1.memDomain_eq]; exact hdom b hb)
      let mem2 := memWriteWord64 st.mem (st.regs R_FP + BitVec.ofInt 64 slotOff) w0
      let st2 := updPc (BitVec.ofNat 64 (curPc + progBytesLen (compileWord L env 0 e) + 4)) { st1 with mem := mem2 }
      have hrunSt' : AsmRun (mkSubmission decls K) st1 panSt.ffi 1 st2 panSt.ffi := by
        rw [hmem1, hfp1, hw1] at hrunSt; exact hrunSt
      have hwritten : ∀ (i : Nat) (hi : i < (flattenWords v).length),
          wordStoredAt mem2 (st.regs R_FP + BitVec.ofInt 64 (slotOff + (-8) * (i : Int))) (flattenWords v)[i] := by
        intro i hi
        have hi0 : i = 0 := by rw [hfw] at hi; simp at hi; omega
        subst hi0
        have hw0 : (flattenWords v)[0]'hi = w0 := by simp [hfw]
        rw [hw0]
        simpa [mem2] using wordStoredAt_memWriteWord64 st.mem (st.regs R_FP + BitVec.ofInt 64 slotOff) w0
      have hother : ∀ a : BitVec 64,
          (∀ i : Nat, i < (flattenWords v).length → ∀ b : Nat, b < 8 →
            a ≠ st.regs R_FP + BitVec.ofInt 64 (slotOff + (-8) * (i : Int)) + BitVec.ofNat 64 b) →
          mem2 a = st.mem a := by
        intro a ha
        apply memWriteWord64_other
        intro b hb heq
        exact ha 0 (by rw [hfw]; simp) b hb (by simpa using heq)
      obtain ⟨hcode2, hord2, hglobs2, hloc2, habove2, hwsFp2, hwsRa2, hcall2, hpresEnv02⟩ :=
        mem_write_new_slot_preserves hadm hfw256 hfpB hrel.codeLoaded hrel.ordMem hrel.globs
          hrel.locals habove hwsFp hwsRa hflat hfit hshV hwritten
          (by intro a ha; exact hother a (by intro i hi; exact ha i (by omega)))
      have hrel2 : StateRel L decls K env' fw aw 0 (setVarHOLFinite x v panSt) st2 :=
        ⟨⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩,
          by change ProgramCodeLoaded decls mem2 st1.memDomain; rw [hdom1]; exact hcode2,
          hbase1, hgp1,
          by change (st1.regs R_FP).toNat % 8 = 0; rw [hfp1]; exact hrel.fpAligned,
          by simpa only [st2, updPc, hfp1] using hrel.fpBounds,
          by change st1.regs R_SP = st1.regs R_FP - _; rw [hsp1, hfp1]; exact hrel.spEq,
          hord2, hglobs2, by change LocalEnvRel _ (st1.regs R_FP) _ _ _ _; rw [hfp1]; exact hloc2, hrel.declsOk⟩
      refine ⟨st2, ?_, hrel2, habove2, ?_, hfp1, hwsFp2, hwsRa2, hcall2, hpresEnv02⟩
      · rw [hinitS]; exact AsmRun.trans hrun1 hrunSt'
      · simp only [st2, updPc, hinitB, hbSt, Nat.add_assoc]
    · have hinitB : initBytes = progBytesLen (compileExp L env e) +
          progBytesLen (emitPopWordsTo R_FP slotOff (-8) w) := by
        simp only [initBytes, hfast, Bool.false_eq_true, ↓reduceIte]
      have hinitS : initSteps = progStepsLen (compileExp L env e) + 3 * w := by
        simp only [initSteps, hfast, Bool.false_eq_true, ↓reduceIte]
      have hbPop : progBytesLen (emitPopWordsTo R_FP slotOff (-8) w) = 12 * w :=
        emitPopWordsTo_bytes R_FP slotOff (-8) w
      simp only [compileStmt, hfast, Bool.false_eq_true, ↓reduceIte] at hcode
      rw [codeLoadedAt_append, codeLoadedAt_append] at hcode
      obtain ⟨⟨hcE, hcPop⟩, _hcBody⟩ := hcode
      simp only [stmtBytes, hfast, Bool.false_eq_true, ↓reduceIte] at hrange
      have hspOk := stateRel_stackOk hrel (by simpa using hroomE)
      obtain ⟨st1, hrun1, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
        compileExp_correct L decls K hadm env fw aw 0 panSt st curPc e v hrel hpc
          (hcE _ _ hrel.codeLoaded) (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
          hwfE (by simpa using hroomE) hevalE
      have hfp1 : st1.regs R_FP = st.regs R_FP := hregs1 R_FP (by decide) (by decide) (by decide) (by decide)
      have hbase1 : st1.regs R_BASE = BitVec.ofNat 64 sourceBase :=
        (hregs1 R_BASE (by decide) (by decide) (by decide) (by decide)).trans hrel.regBase
      have hgp1 : st1.regs R_GP = BitVec.ofNat 64 heapEnd :=
        (hregs1 R_GP (by decide) (by decide) (by decide) (by decide)).trans hrel.regGp
      have hwLeExp : w ≤ expStackNeed env e := by
        have := expOutWords_le_stackNeed L env e hwfE; simpa only [expOutWords, hinfE] using this
      have hrel1 : StateRel L decls K env fw aw w panSt st1 :=
        stateRel_of_stackMemFrame hadm hrel hok1 hregs1
          (by rw [hsp1, hlenV, hrel.spEq, BitVec.sub_sub, ← BitVec.ofNat_add]; congr 2; omega)
          hspOk (by omega) hframe1
      have hfpPres1 := frame_preserved_of_stackMemFrame hfpB hrel.locals.1
        (by simpa [hrel.spEq] using hframe1) hwsFp hwsRa
      have hsp1Ok : StackOk (st1.regs R_SP) 0 := by
        have := stateRel_stackOk (room := 0) hrel1 (by rw [hfp1]; omega); simpa using this
      have hsp1_toNat : (st1.regs R_SP).toNat = (st.regs R_FP).toNat - 8 * (fw + w) := by
        rw [hrel1.spEq, hfp1]
        have hle : 8 * (fw + w) ≤ (st.regs R_FP).toNat := by
          simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hroomE; omega
        rw [BitVec.toNat_sub_of_le (by simp only [BitVec.le_def, BitVec.toNat_ofNat]; omega),
          BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by have := (st.regs R_FP).isLt; omega)]
      have hwords1 : wordsStoredDown st1.mem
          (st1.regs R_SP + BitVec.ofNat 64 (8 * (flattenWords v).length) - 8) (flattenWords v) := by
        have haddr : st1.regs R_SP + BitVec.ofNat 64 (8 * (flattenWords v).length) - 8 = st.regs R_SP - 8 := by
          rw [hsp1]
          have : st.regs R_SP - BitVec.ofNat 64 (8 * (flattenWords v).length) +
              BitVec.ofNat 64 (8 * (flattenWords v).length) = st.regs R_SP := by
            apply BitVec.eq_of_toNat_eq; simp
          rw [this]
        rwa [haddr]
      obtain ⟨mem2, t1', hrunPop, hwritten, hother⟩ :=
        exec_popWordsTo decls K hadm st1 panSt.ffi (curPc + progBytesLen (compileExp L env e))
          R_FP slotOff (-8) (flattenWords v) 0 hok1 hpc1
          (by rw [hlenV]; exact hcPop _ _ hrel1.codeLoaded)
          (by rw [hlenV]; exact pcExecRange_sub hrange (by omega) (by rw [hbPop]; omega))
          (by decide) (by decide) (by decide) hsp1Ok (by rw [hsp1_toNat, hlenV]; omega) hwords1
          (by
            intro i hi
            rw [hfp1, hsp1_toNat, hlenV, show slotOff + (-8) * (i : Int) = sNew.fpOffset - 8 * (i : Int) by dsimp [sNew]; omega]
            obtain ⟨hoff, halign, _, hreg, hstk, hram, hdom⟩ :=
              slotWord_addr_props hadm hrel.fpAligned hfpB hsNewIn i (by dsimp only [sNew]; omega)
            have hhd := regions_disjoint
            refine ⟨hoff, halign, by simp only [heapStart] at hhd; omega, hram,
              fun b hb => hok1.memDomain_eq ▸ hdom b hb, Or.inr ?_⟩
            rcases hreg with ⟨h1, _⟩ | ⟨h1, _⟩ <;> omega)
          (by
            intro i j hi hj hij bi bj hbi hbj
            rw [hfp1, show slotOff + (-8) * (i : Int) = sNew.fpOffset - 8 * (i : Int) by dsimp [sNew]; omega,
              show slotOff + (-8) * (j : Int) = sNew.fpOffset - 8 * (j : Int) by dsimp [sNew]; omega]
            exact slot_byte_ne_of_off_ne hfpB hsNewIn hsNewIn (by dsimp only [sNew]; omega) (by dsimp only [sNew]; omega) (by omega) hbi hbj)
      rw [hfp1] at hwritten hother
      have hloc1_fp : LocalEnvRel env (st.regs R_FP) fw aw panSt.locals st1.mem := by
        have hl := hrel1.locals; rwa [hfp1] at hl
      obtain ⟨hcode2, hord2, hglobs2, hloc2, habove2, hwsFp2, hwsRa2, hcall2, hpresEnv12⟩ :=
        mem_write_new_slot_preserves hadm hfw256 hfpB hrel1.codeLoaded hrel1.ordMem hrel1.globs
          hloc1_fp habove hfpPres1.1 hfpPres1.2.1 hflat hfit hshV hwritten
          (by intro a ha; exact hother a (by intro i hi; exact ha i (by omega)))
      let st2 := updPc (BitVec.ofNat 64 (curPc + progBytesLen (compileExp L env e) + 12 * (flattenWords v).length))
        { updReg R_SP (st1.regs R_SP + BitVec.ofNat 64 (8 * (flattenWords v).length))
          (updReg R_T1 t1' st1) with mem := mem2 }
      have hfp2 : st2.regs R_FP = st.regs R_FP := by
        simp [st2, updPc, updReg, show R_FP ≠ R_SP by decide, show R_FP ≠ R_T1 by decide, hfp1]
      have hsp2 : st2.regs R_SP = st.regs R_FP - BitVec.ofNat 64 (8 * (fw + 0)) := by
        simp only [st2, updPc, updReg, ↓reduceIte, hsp1]
        have : st.regs R_SP - BitVec.ofNat 64 (8 * (flattenWords v).length) +
            BitVec.ofNat 64 (8 * (flattenWords v).length) = st.regs R_SP := by
          apply BitVec.eq_of_toNat_eq; simp
        rw [this, hrel.spEq]
      have hrel2 : StateRel L decls K env' fw aw 0 (setVarHOLFinite x v panSt) st2 :=
        ⟨⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩,
          hcode2,
          by simp [st2, updPc, updReg, show R_BASE ≠ R_SP by decide, show R_BASE ≠ R_T1 by decide, hbase1],
          by simp [st2, updPc, updReg, show R_GP ≠ R_SP by decide, show R_GP ≠ R_T1 by decide, hgp1],
          by rw [hfp2]; exact hrel.fpAligned, by rw [hfp2]; exact hrel.fpBounds,
          by rw [hfp2]; exact hsp2, hord2, hglobs2, by rw [hfp2]; exact hloc2, hrel.declsOk⟩
      have hpresEnv02 : ∀ s ∈ env, ∀ j : Nat, j < shapeWords s.shape → ∀ b : Nat, b < 8 →
          st2.mem (st.regs R_FP + BitVec.ofInt 64 (s.fpOffset - 8 * (j : Int)) + BitVec.ofNat 64 b) =
          st.mem (st.regs R_FP + BitVec.ofInt 64 (s.fpOffset - 8 * (j : Int)) + BitVec.ofNat 64 b) := by
        intro s hs j hj b hb
        change mem2 _ = _
        rw [hpresEnv12 s hs j hj b hb]
        have hbd := slot_byte_bounds (i := j) (b := b) hfpB (hrel.locals.1 s hs) hj hb
        rw [show s.fpOffset + (-8) * (j : Int) = s.fpOffset - 8 * (j : Int) by omega] at hbd
        apply hframe1; right
        rw [hrel.spEq]
        have hspSub : (st.regs R_FP - BitVec.ofNat 64 (8 * (fw + 0))).toNat = (st.regs R_FP).toNat - 8 * fw := by
          have hle : 8 * fw ≤ (st.regs R_FP).toNat := by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hfpB; omega
          rw [Nat.add_zero, BitVec.toNat_sub_of_le (by simp only [BitVec.le_def, BitVec.toNat_ofNat]; omega),
            BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by have := (st.regs R_FP).isLt; omega)]
        rw [hspSub]; rcases hbd.2 with ⟨h1, _⟩ | ⟨h1, _⟩ <;> omega
      refine ⟨st2, ?_, hrel2, habove2, ?_, hfp2, hwsFp2, hwsRa2,
        callerStackPreserved_trans hfpPres1.2.2.1 hcall2, hpresEnv02⟩
      · rw [hinitS, ← hlenV]; exact AsmRun.trans hrun1 hrunPop
      · simp only [st2, updPc, hinitB, hbPop, hlenV, Nat.add_assoc]
  obtain ⟨st2, hrun02, hrel2, habove2, hpc2, hfp2, hwsFp2, hwsRa2, hcall02, hpresEnv02⟩ := hinit
  -- Step 3: run `hpostBody`
  have hB := hpostBody st2 hrel2 habove2 hpc2 hfp2 hwsFp2 hwsRa2
  cases bodyRes with
  | none =>
    obtain ⟨st3, hrunB, hrel3, hpc3, hfp3, hsf3, hsr3, hcall23, hshad23⟩ := hB
    rw [hfp2] at hsf3 hsr3 hcall23 hshad23
    have hloc3_fp : LocalEnvRel env' (st.regs R_FP) fw aw bodyOutSt.locals st3.mem := by
      have hl := hrel3.locals; rwa [hfp3, hfp2] at hl
    obtain ⟨hlocRestored, hshad03⟩ :=
      localEnvRel_restore_after_dec habove hrel.locals hpresEnv02 hloc3_fp hshad23
    have hrelRestored : StateRel L decls K env fw aw 0
        { bodyOutSt with locals := HolFiniteMapExact.resVarEq bodyOutSt.locals (x, panSt.locals.lookup x) } st3 :=
      ⟨hrel3.okBase, hrel3.codeLoaded, hrel3.regBase, hrel3.regGp, hrel3.fpAligned, hrel3.fpBounds,
        hrel3.spEq, hrel3.ordMem, hrel3.globs, by rw [hfp3, hfp2]; exact hlocRestored, hrel3.declsOk⟩
    refine ⟨st3, AsmRun.trans hrun02 hrunB, hrelRestored, ?_, hfp3.trans hfp2, hsf3, hsr3,
      callerStackPreserved_trans hcall02 hcall23, hshad03⟩
    simpa only [stmtBytes, initBytes, Nat.add_assoc] using hpc3
  | some r =>
    cases r with
    | «break» =>
      obtain ⟨bpc, hbpc, st3, hrunB, hrel3, hpc3, hfp3, hsf3, hsr3, hcall23, hshad23⟩ := hB
      rw [hfp2] at hsf3 hsr3 hcall23 hshad23
      have hloc3_fp : LocalEnvRel env' (st.regs R_FP) fw aw bodyOutSt.locals st3.mem := by
        have hl := hrel3.locals; rwa [hfp3, hfp2] at hl
      obtain ⟨hlocRestored, hshad03⟩ :=
        localEnvRel_restore_after_dec habove hrel.locals hpresEnv02 hloc3_fp hshad23
      have hrelRestored : StateRel L decls K env fw aw 0
          { bodyOutSt with locals := HolFiniteMapExact.resVarEq bodyOutSt.locals (x, panSt.locals.lookup x) } st3 :=
        ⟨hrel3.okBase, hrel3.codeLoaded, hrel3.regBase, hrel3.regGp, hrel3.fpAligned, hrel3.fpBounds,
          hrel3.spEq, hrel3.ordMem, hrel3.globs, by rw [hfp3, hfp2]; exact hlocRestored, hrel3.declsOk⟩
      exact ⟨bpc, hbpc, st3, AsmRun.trans hrun02 hrunB, hrelRestored, hpc3, hfp3.trans hfp2, hsf3, hsr3,
        callerStackPreserved_trans hcall02 hcall23, hshad03⟩
    | returned rv =>
      have hB' := stmtPost_early_transfer (env1 := env') (nextSlot1 := nextSlot + w)
        (curPc1 := curPc + initBytes)
        (breakPc1 := breakPc) (p1 := body) (fw := fw)
        (env2 := env) (nextSlot2 := nextSlot) (curPc2 := curPc)
        (breakPc2 := breakPc) (p2 := .dec x sh e body) (res := some (.returned rv))
        (panSt1 := bodyOutSt)
        (panSt2 := { bodyOutSt with locals := HolFiniteMapExact.resVarEq bodyOutSt.locals (x, panSt.locals.lookup x) })
        (by simp) (by simp) rfl rfl rfl id hB
      exact stmtPost_prefix_run hrun02 hfp2 hcall02
        (fun s hs _ j hj b hb => hpresEnv02 s hs j hj b hb) hB'
    | exception eid ev =>
      have hB' := stmtPost_early_transfer (env1 := env') (nextSlot1 := nextSlot + w)
        (curPc1 := curPc + initBytes)
        (breakPc1 := breakPc) (p1 := body) (fw := fw)
        (env2 := env) (nextSlot2 := nextSlot) (curPc2 := curPc)
        (breakPc2 := breakPc) (p2 := .dec x sh e body) (res := some (.exception eid ev))
        (panSt1 := bodyOutSt)
        (panSt2 := { bodyOutSt with locals := HolFiniteMapExact.resVarEq bodyOutSt.locals (x, panSt.locals.lookup x) })
        (by simp) (by simp) rfl rfl rfl id hB
      exact stmtPost_prefix_run hrun02 hfp2 hcall02
        (fun s hs _ j hj b hb => hpresEnv02 s hs j hj b hb) hB'
    | finalFfi ev =>
      exact AsmRun.transHalt hrun02 hB
    | «continue» | error | timeOut => exact hB

/-! ## 3. `.ite cond p1 p2` -/

/-- Shared helper for `.ite` and `.while`: evaluate `cond` into `R_T0` via `compileCond`
and execute `emitJumpCmpImm .equal R_T0 0 skipBytes` in `progStepsLen (compileCond L env cond) + 3` steps. -/
theorem exec_cond_branch {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (fw aw curPc skipBytes : Nat)
    (savedFp savedRa : BitVec 64)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    [DecidablePred panSt.memaddrs]
    (cond : ExpHOL 64) (w : BitVec 64)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcCond : CodeLoadedAt decls curPc (compileCond L env cond))
    (hcJmp : CodeLoadedAt decls (curPc + progBytesLen (compileCond L env cond))
      (emitJumpCmpImm .equal R_T0 0 skipBytes))
    (hrange : PcExecRange curPc (progBytesLen (compileCond L env cond) + jumpCmpImmBytes skipBytes))
    (hskip4 : skipBytes % 4 = 0)
    (hskipLt : skipBytes ≤ 1000010)
    (hwfC : expWf L env cond = true)
    (hroomC : stackStart + 8 * (fw + expStackNeed env cond) ≤ (st.regs R_FP).toNat)
    (hevalC : panSt.evalHOLFinite cond = some (.val (.word w)))
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa) :
    let lenCond := progBytesLen (compileCond L env cond)
    let targetPc := if w = 0 then curPc + lenCond + jumpCmpImmBytes skipBytes + skipBytes
                    else curPc + lenCond + jumpCmpImmBytes skipBytes
    ∃ st' : AsmState 64,
      AsmRun (mkSubmission decls K) st panSt.ffi (progStepsLen (compileCond L env cond) + 3) st' panSt.ffi ∧
      StateRel L decls K env fw aw 0 panSt st' ∧
      st'.pc = BitVec.ofNat 64 targetPc ∧
      st'.regs R_FP = st.regs R_FP ∧
      wordStoredAt st'.mem (st.regs R_FP) savedFp ∧
      wordStoredAt st'.mem (st.regs R_FP + 8) savedRa ∧
      CallerStackPreserved (st.regs R_FP) aw st.mem st'.mem ∧
      ShadowedMemPreserved env (st.regs R_FP) st.mem st'.mem := by
  by_cases hcan : canCompileWord env 0 cond = true
  · simp only [compileCond, hcan, ↓reduceIte] at hcCond hcJmp hrange ⊢
    obtain ⟨w', hfw', st1, hrun1, hok1, hpc1, hmem1, hw1, hregs1⟩ :=
      compileWord_correct L decls K hadm env fw aw 0 panSt st curPc 0 cond (.val (.word w))
        hrel hpc hcan hwfC hevalC (hcCond _ _ hrel.codeLoaded)
        (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
    have hwEq : w' = w := by simp [flattenWords] at hfw'; exact hfw'.symm
    rw [hwEq] at hw1
    have hrel1 : StateRel L decls K env fw aw 0 panSt st1 := stateRel_of_wordPost hrel hok1 hmem1 hregs1
    have hfp1 : st1.regs R_FP = st.regs R_FP := hregs1 R_FP (Or.inr (by decide))
    have hrunJmp := exec_jumpCmpImm decls K st1 panSt.ffi
      (curPc + progBytesLen (compileWord L env 0 cond)) .equal R_T0 0 skipBytes hok1 hpc1
      (hcJmp _ _ hrel1.codeLoaded)
      (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide) hskip4 (by omega)
    have ht0_1 : st1.regs R_T0 = w := hw1
    have hcmp : wordCmpHOL .equal (st1.regs R_T0) 0 = decide (w = 0) := by
      rw [ht0_1]; unfold wordCmpHOL
      by_cases h : w = 0
      · subst h; decide
      · rw [beq_eq_false_iff_ne.mpr h, decide_eq_false h]
    let st2 := updPc (if wordCmpHOL .equal (st1.regs R_T0) 0 then
        BitVec.ofNat 64 (curPc + progBytesLen (compileWord L env 0 cond) + jumpCmpImmBytes skipBytes + skipBytes)
      else BitVec.ofNat 64 (curPc + progBytesLen (compileWord L env 0 cond) + jumpCmpImmBytes skipBytes)) st1
    have hrel2 : StateRel L decls K env fw aw 0 panSt st2 :=
      ⟨⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩,
        hrel1.codeLoaded, hrel1.regBase, hrel1.regGp, hrel1.fpAligned, hrel1.fpBounds,
        hrel1.spEq, hrel1.ordMem, hrel1.globs, hrel1.locals, hrel.declsOk⟩
    refine ⟨st2, (AsmRun.trans hrun1 hrunJmp).weaken (by omega), hrel2, ?_, hfp1,
      by change wordStoredAt st1.mem _ _; rw [hmem1]; exact hwsFp,
      by change wordStoredAt st1.mem _ _; rw [hmem1]; exact hwsRa,
      by change CallerStackPreserved _ _ _ st1.mem; rw [hmem1]; exact fun _ _ => rfl,
      by change ShadowedMemPreserved _ _ _ st1.mem; rw [hmem1]; exact fun _ _ _ _ _ _ _ => rfl⟩
    simp only [st2, updPc, hcmp]
    by_cases hw : w = 0
    · simp only [hw, decide_true, ↓reduceIte, Nat.add_assoc]
    · simp only [hw, decide_false, Bool.false_eq_true, ↓reduceIte, Nat.add_assoc]
  · simp only [compileCond, hcan, Bool.false_eq_true, ↓reduceIte] at hcCond hcJmp hrange ⊢
    have hbPop : progBytesLen (emitPop R_T0) = 8 := by decide
    have hsPop : progStepsLen (emitPop R_T0) = 2 := by decide
    rw [codeLoadedAt_append] at hcCond
    obtain ⟨hcE, hcPop⟩ := hcCond
    rw [progBytesLen_append, hbPop] at hcJmp hrange ⊢
    rw [progStepsLen_append, hsPop]
    have h1LeC : 1 ≤ expStackNeed env cond := by
      have := expOutWords_le_stackNeed L env cond hwfC
      obtain ⟨s, hi, hs, _⟩ := evalHOLFinite_shape hrel cond hwfC _ hevalC
      simp only [shapeOfHOLExact] at hs; subst hs; simp only [expOutWords, hi, shapeWords] at this; omega
    have hspOk := stateRel_stackOk hrel (by simpa using hroomC)
    have hfpB : stackStart + 8 * fw ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 + 8 * aw ≤ ramEnd :=
      ⟨by have := hrel.fpBounds.1; omega, hrel.fpBounds.2⟩
    obtain ⟨st1, hrun1, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
      compileExp_correct L decls K hadm env fw aw 0 panSt st curPc cond (.val (.word w)) hrel hpc
        (hcE _ _ hrel.codeLoaded) (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
        hwfC (by simpa using hroomC) hevalC
    have hfp1 : st1.regs R_FP = st.regs R_FP := hregs1 R_FP (by decide) (by decide) (by decide) (by decide)
    have hbase1 : st1.regs R_BASE = BitVec.ofNat 64 sourceBase :=
      (hregs1 R_BASE (by decide) (by decide) (by decide) (by decide)).trans hrel.regBase
    have hgp1 : st1.regs R_GP = BitVec.ofNat 64 heapEnd :=
      (hregs1 R_GP (by decide) (by decide) (by decide) (by decide)).trans hrel.regGp
    have hsp1_eq : st1.regs R_SP = st.regs R_SP - 8 := by simpa [flattenWords] using hsp1
    have hrel1 : StateRel L decls K env fw aw 1 panSt st1 :=
      stateRel_of_stackMemFrame hadm hrel hok1 hregs1
        (by rw [hsp1_eq, hrel.spEq, BitVec.sub_sub, show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add]; congr 2)
        hspOk (by omega) hframe1
    have hfpPres1 := frame_preserved_of_stackMemFrame hfpB hrel.locals.1
      (by simpa [hrel.spEq] using hframe1) hwsFp hwsRa
    have hsp1Ok : StackOk (st1.regs R_SP) 0 := by
      have := stateRel_stackOk (room := 0) hrel1 (by rw [hfp1]; omega); simpa using this
    have hsp1_toNat : (st1.regs R_SP).toNat = (st.regs R_SP).toNat - 8 := by
      rw [hsp1_eq]; have := hspOk.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this
      rw [BitVec.toNat_sub_of_le (by simp only [BitVec.le_def, show (8 : BitVec 64).toNat = 8 from rfl]; omega)]; rfl
    have hw1 : wordStoredAt st1.mem (st1.regs R_SP) w := by
      have := hws1 0 (by simp [flattenWords]); simpa [flattenWords, hsp1_eq] using this
    have hrunPop := exec_pop decls K hadm st1 panSt.ffi (curPc + progBytesLen (compileExp L env cond))
      R_T0 0 w hok1 hpc1 (hcPop _ _ hrel1.codeLoaded)
      (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide) hsp1Ok
      (by rw [hsp1_toNat]; have := hspOk.2.2; omega) hw1
    let st2 := updPc (BitVec.ofNat 64 (curPc + progBytesLen (compileExp L env cond) + 8))
      (updReg R_SP (st1.regs R_SP + 8) (updReg R_T0 w st1))
    have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
      ⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩
    have hrunJmp := exec_jumpCmpImm decls K st2 panSt.ffi
      (curPc + progBytesLen (compileExp L env cond) + 8) .equal R_T0 0 skipBytes hok2 rfl
      (by change CodeAt st1.mem st1.memDomain _ _; simpa only [Nat.add_assoc] using hcJmp _ _ hrel1.codeLoaded)
      (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide) hskip4 (by omega)
    have ht0_2 : st2.regs R_T0 = w := by simp [st2, updPc, updReg, show R_T0 ≠ R_SP by decide]
    have hcmp : wordCmpHOL .equal (st2.regs R_T0) 0 = decide (w = 0) := by
      rw [ht0_2]; unfold wordCmpHOL
      by_cases h : w = 0
      · subst h; decide
      · rw [beq_eq_false_iff_ne.mpr h, decide_eq_false h]
    let st3 := updPc (if wordCmpHOL .equal (st2.regs R_T0) 0 then
        BitVec.ofNat 64 (curPc + progBytesLen (compileExp L env cond) + 8 + jumpCmpImmBytes skipBytes + skipBytes)
      else BitVec.ofNat 64 (curPc + progBytesLen (compileExp L env cond) + 8 + jumpCmpImmBytes skipBytes)) st2
    have hfp3 : st3.regs R_FP = st.regs R_FP := by
      simp [st3, st2, updPc, updReg, show R_FP ≠ R_SP by decide, show R_FP ≠ R_T0 by decide, hfp1]
    have hsp3 : st3.regs R_SP = st.regs R_FP - BitVec.ofNat 64 (8 * (fw + 0)) := by
      simp only [st3, st2, updPc, updReg, ↓reduceIte, hsp1_eq]
      have : st.regs R_SP - 8 + 8 = st.regs R_SP := by apply BitVec.eq_of_toNat_eq; simp
      rw [this, hrel.spEq]
    have hrel3 : StateRel L decls K env fw aw 0 panSt st3 :=
      ⟨⟨hok2.memDomain_eq, hok2.lr_eq, hok2.be_eq, hok2.align_eq, hok2.not_failed⟩,
        hrel1.codeLoaded,
        by simp [st3, st2, updPc, updReg, show R_BASE ≠ R_SP by decide, show R_BASE ≠ R_T0 by decide, hbase1],
        by simp [st3, st2, updPc, updReg, show R_GP ≠ R_SP by decide, show R_GP ≠ R_T0 by decide, hgp1],
        by rw [hfp3]; exact hrel.fpAligned, by rw [hfp3]; exact hrel.fpBounds,
        by rw [hfp3]; exact hsp3, hrel1.ordMem, hrel1.globs,
        by rw [hfp3, ← hfp1]; exact hrel1.locals, hrel.declsOk⟩
    refine ⟨st3, ?_, hrel3, ?_, hfp3, hfpPres1.1, hfpPres1.2.1, hfpPres1.2.2.1, hfpPres1.2.2.2⟩
    · exact (AsmRun.trans (AsmRun.trans hrun1 hrunPop) hrunJmp).weaken (by omega)
    · simp only [st3, updPc, hcmp]
      by_cases hw : w = 0
      · simp only [hw, decide_true, ↓reduceIte, Nat.add_assoc]
      · simp only [hw, decide_false, Bool.false_eq_true, ↓reduceIte, Nat.add_assoc]

theorem exec_stmt_ite_step {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64)
    (panSt panSt' : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    [DecidablePred panSt.memaddrs]
    (cond : ExpHOL 64) (p1 p2 : ProgHOL 64) (w : BitVec 64)
    (res : Option (PanSemResultExact 64)) (branchSteps : Nat)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcode : CodeLoadedAt decls curPc (compileStmt L env nextSlot curPc epiPc breakPc (.ite cond p1 p2)))
    (hrange : PcExecRange curPc (stmtBytes L env nextSlot (.ite cond p1 p2)))
    (hcur4 : curPc % 4 = 0)
    (hepi63 : epiPc < 2 ^ 63)
    (hcurLeEpi : curPc + stmtBytes L env nextSlot (.ite cond p1 p2) ≤ epiPc)
    (hfnSize : epiPc - curPc ≤ 1000000)
    (hbpc : ∀ bpc : Nat, breakPc = some bpc →
      curPc + stmtBytes L env nextSlot (.ite cond p1 p2) ≤ bpc ∧ bpc ≤ epiPc)
    (hwf : stmtWf L env nextSlot breakPc.isSome (.ite cond p1 p2) = true)
    (hroomC : stackStart + 8 * (fw + expStackNeed env cond) ≤ (st.regs R_FP).toNat)
    (hevalC : panSt.evalHOLFinite cond = some (.val (.word w)))
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa)
    (hpostBranch :
      let lenCond := progBytesLen (compileCond L env cond)
      let len1 := stmtBytes L env nextSlot p1
      let pc1 := curPc + lenCond + jumpCmpImmBytes (len1 + 4)
      let pc2 := pc1 + len1 + 4
      ∀ st1 : AsmState 64,
        StateRel L decls K env fw aw 0 panSt st1 →
        st1.regs R_FP = st.regs R_FP →
        wordStoredAt st1.mem (st.regs R_FP) savedFp →
        wordStoredAt st1.mem (st.regs R_FP + 8) savedRa →
        if w = 0 then
          st1.pc = BitVec.ofNat 64 pc2 →
          StmtPost L decls K env nextSlot fw aw pc2 epiPc breakPc p2 savedFp savedRa
            panSt st1 branchSteps res panSt'
        else
          st1.pc = BitVec.ofNat 64 pc1 →
          StmtPost L decls K env nextSlot fw aw pc1 epiPc breakPc p1 savedFp savedRa
            panSt st1 branchSteps res panSt') :
    StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc (.ite cond p1 p2) savedFp savedRa
      panSt st (progStepsLen (compileCond L env cond) + 3 + (if w = 0 then branchSteps else branchSteps + 1))
      res panSt' := by
  simp only [stmtWf, Bool.and_eq_true] at hwf
  obtain ⟨⟨hwfC, hwf1⟩, hwf2⟩ := hwf
  set lenCond := progBytesLen (compileCond L env cond)
  set len1 := stmtBytes L env nextSlot p1
  set len2 := stmtBytes L env nextSlot p2
  set pc1 := curPc + lenCond + jumpCmpImmBytes (len1 + 4)
  set pcJmpEnd := pc1 + len1
  set pc2 := pcJmpEnd + 4
  have hcur63 : curPc < 2 ^ 63 := by omega
  have hrange0 : PcExecRange curPc (lenCond + jumpCmpImmBytes (len1 + 4) + len1 + 4 + len2) := by
    simpa only [stmtBytes] using hrange
  have hcurLeEpi0 : curPc + (lenCond + jumpCmpImmBytes (len1 + 4) + len1 + 4 + len2) ≤ epiPc := by
    simpa only [stmtBytes] using hcurLeEpi
  have hlen1_4 : len1 % 4 = 0 :=
    stmtBytes_mod4 L env nextSlot pc1 epiPc breakPc p1 hwf1 (by omega) hepi63 (by omega) (by omega)
      (fun bpc hb => by have := hbpc bpc hb; simp only [stmtBytes] at this; dsimp only [pc1, lenCond, len1, len2] at *; omega)
  have hlen2_4 : len2 % 4 = 0 :=
    stmtBytes_mod4 L env nextSlot pc2 epiPc breakPc p2 hwf2 (by omega) hepi63 (by omega) (by omega)
      (fun bpc hb => by have := hbpc bpc hb; simp only [stmtBytes] at this; dsimp only [pc2, pcJmpEnd, pc1, lenCond, len1, len2] at *; omega)
  have hc1B : progBytesLen (compileStmt L env nextSlot pc1 epiPc breakPc p1) = len1 :=
    compileStmt_bytesLen_of_bounds L env nextSlot pc1 epiPc breakPc p1 hwf1 (by omega) hepi63 (by omega) (by omega)
      (fun bpc hb => by have := hbpc bpc hb; simp only [stmtBytes] at this; dsimp only [pc1, lenCond, len1, len2] at *; omega)
  have hjZeroB : progBytesLen (emitJumpCmpImm .equal R_T0 0 (len1 + 4)) = jumpCmpImmBytes (len1 + 4) :=
    emitJumpCmpImm_bytes .equal R_T0 0 (len1 + 4) (by omega)
  simp only [compileStmt] at hcode
  rw [codeLoadedAt_append, codeLoadedAt_append, codeLoadedAt_append, codeLoadedAt_append] at hcode
  obtain ⟨⟨⟨⟨hcCond, hcJZero⟩, _hc1⟩, hcJEnd⟩, _hc2⟩ := hcode
  obtain ⟨st1, hrunC, hrel1, hpc1, hfp1, hsf1, hsr1, hcall1, hshad1⟩ :=
    exec_cond_branch L decls K hadm env fw aw curPc (len1 + 4) savedFp savedRa panSt st cond w
      hrel hpc hcCond hcJZero (pcExecRange_sub hrange0 (Nat.le_refl _) (by omega))
      (by omega) (by omega) hwfC hroomC hevalC hwsFp hwsRa
  have hB := hpostBranch st1 hrel1 hfp1 hsf1 hsr1
  by_cases hw : w = 0
  · rw [if_pos hw] at hpc1 hB ⊢
    have hpc1' : st1.pc = BitVec.ofNat 64 pc2 := by
      simpa only [pc2, pcJmpEnd, pc1, lenCond, Nat.add_assoc] using hpc1
    have hp2 := hB hpc1'
    cases res with
    | none =>
      obtain ⟨st2, hrun2, hrel2, hpc2, hfp2, hsf2, hsr2, hcall2, hshad2⟩ := hp2
      rw [hfp1] at hsf2 hsr2 hcall2 hshad2
      refine ⟨st2, AsmRun.trans hrunC hrun2, hrel2, ?_, hfp2.trans hfp1, hsf2, hsr2,
        callerStackPreserved_trans hcall1 hcall2, shadowedMemPreserved_trans hshad1 hshad2⟩
      simp only [stmtBytes]
      simpa only [pc2, pcJmpEnd, pc1, lenCond, len1, len2, Nat.add_assoc] using hpc2
    | some r =>
      cases r with
      | «break» =>
        obtain ⟨bpc, hbpc', st2, hrun2, hrel2, hpc2, hfp2, hsf2, hsr2, hcall2, hshad2⟩ := hp2
        rw [hfp1] at hsf2 hsr2 hcall2 hshad2
        exact ⟨bpc, hbpc', st2, AsmRun.trans hrunC hrun2, hrel2, hpc2, hfp2.trans hfp1, hsf2, hsr2,
          callerStackPreserved_trans hcall1 hcall2, shadowedMemPreserved_trans hshad1 hshad2⟩
      | returned v =>
        exact stmtPost_prefix_run hrunC hfp1 hcall1 hshad1
          (stmtPost_early_transfer (by simp) (by simp) rfl rfl rfl id hp2)
      | exception eid v =>
        exact stmtPost_prefix_run hrunC hfp1 hcall1 hshad1
          (stmtPost_early_transfer (by simp) (by simp) rfl rfl rfl id hp2)
      | finalFfi ev => exact AsmRun.transHalt hrunC hp2
      | «continue» | error | timeOut => exact hp2
  · rw [if_neg hw] at hpc1 hB ⊢
    have hp1 := hB hpc1
    cases res with
    | none =>
      obtain ⟨st2, hrun1, hrel2, hpc2, hfp2, hsf2, hsr2, hcall2, hshad2⟩ := hp1
      rw [hfp1] at hsf2 hsr2 hcall2 hshad2
      have hpcCond4 : lenCond % 4 = 0 := by
        have h4 := progBytesLen_eq_four_mul_steps (compileCond L env cond)
        dsimp only [lenCond]; omega
      have hjz4 : jumpCmpImmBytes (len1 + 4) % 4 = 0 := by
        unfold jumpCmpImmBytes; split_ifs <;> decide
      have hpcJmp4 : pcJmpEnd % 4 = 0 := by dsimp only [pcJmpEnd, pc1]; omega
      have hcJEnd2 : CodeAt st2.mem st2.memDomain pcJmpEnd (emitJump pcJmpEnd (pcJmpEnd + 4 + len2)) := by
        have h := hcJEnd _ _ hrel2.codeLoaded
        rw [progBytesLen_append, progBytesLen_append, hjZeroB] at h
        have hpc1Eq : curPc + (progBytesLen (compileCond L env cond) + jumpCmpImmBytes (len1 + 4) +
            progBytesLen (compileStmt L env nextSlot pc1 epiPc breakPc p1)) = pcJmpEnd := by
          rw [hc1B]; dsimp only [pcJmpEnd, pc1, lenCond]; omega
        rw [hpc1Eq] at h; exact h
      have hrunJEnd := exec_emitJump_near decls K st2 panSt'.ffi pcJmpEnd (pcJmpEnd + 4 + len2)
        hrel2.okBase hpc2 hcJEnd2
        (pcExecRange_sub hrange0 (by dsimp only [pcJmpEnd, pc1]; omega) (by dsimp only [pcJmpEnd, pc1]; omega))
        hpcJmp4 (by omega) (by omega) (by omega) (Or.inl ⟨by omega, by omega⟩)
      let st3 := updPc (BitVec.ofNat 64 (pcJmpEnd + 4 + len2)) st2
      have hrel3 : StateRel L decls K env fw aw 0 panSt' st3 :=
        ⟨⟨hrel2.okBase.memDomain_eq, hrel2.okBase.lr_eq, hrel2.okBase.be_eq,
          hrel2.okBase.align_eq, hrel2.okBase.not_failed⟩,
          hrel2.codeLoaded, hrel2.regBase, hrel2.regGp, hrel2.fpAligned, hrel2.fpBounds,
          hrel2.spEq, hrel2.ordMem, hrel2.globs, hrel2.locals, hrel2.declsOk⟩
      refine ⟨st3, ?_, hrel3, ?_, hfp2.trans hfp1, hsf2, hsr2,
        callerStackPreserved_trans hcall1 hcall2, shadowedMemPreserved_trans hshad1 hshad2⟩
      · exact (AsmRun.trans (AsmRun.trans hrunC hrun1) hrunJEnd).weaken (by omega)
      · simp only [st3, updPc, stmtBytes, pcJmpEnd, pc1, lenCond, len1, len2, Nat.add_assoc]
    | some r =>
      cases r with
      | «break» =>
        obtain ⟨bpc, hbpc', st2, hrun1, hrel2, hpc2, hfp2, hsf2, hsr2, hcall2, hshad2⟩ := hp1
        rw [hfp1] at hsf2 hsr2 hcall2 hshad2
        exact ⟨bpc, hbpc', st2, (AsmRun.trans hrunC hrun1).weaken (by omega), hrel2, hpc2,
          hfp2.trans hfp1, hsf2, hsr2,
          callerStackPreserved_trans hcall1 hcall2, shadowedMemPreserved_trans hshad1 hshad2⟩
      | returned v =>
        exact stmtPost_weaken (stmtPost_prefix_run hrunC hfp1 hcall1 hshad1
          (stmtPost_early_transfer (by simp) (by simp) rfl rfl rfl id hp1)) (by omega)
      | exception eid v =>
        exact stmtPost_weaken (stmtPost_prefix_run hrunC hfp1 hcall1 hshad1
          (stmtPost_early_transfer (by simp) (by simp) rfl rfl rfl id hp1)) (by omega)
      | finalFfi ev =>
        exact (AsmRun.transHalt hrunC hp1).weaken (by omega)
      | «continue» | error | timeOut => exact hp1

/-! ## 4. `.while cond body` -/

/-- Case A of `.while cond body`: `cond` evaluates to `0`, exiting immediately in `condSteps + 3` steps. -/
theorem exec_stmt_while_zero {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    [DecidablePred panSt.memaddrs]
    (cond : ExpHOL 64) (body : ProgHOL 64)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcode : CodeLoadedAt decls curPc (compileStmt L env nextSlot curPc epiPc breakPc (.while cond body)))
    (hrange : PcExecRange curPc (stmtBytes L env nextSlot (.while cond body)))
    (hepi63 : epiPc < 2 ^ 63)
    (hcurLeEpi : curPc + stmtBytes L env nextSlot (.while cond body) ≤ epiPc)
    (hfnSize : epiPc - curPc ≤ 1000000)
    (hwf : stmtWf L env nextSlot breakPc.isSome (.while cond body) = true)
    (hroomC : stackStart + 8 * (fw + expStackNeed env cond) ≤ (st.regs R_FP).toNat)
    (hevalC : panSt.evalHOLFinite cond = some (.val (.word 0)))
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa) :
    StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc (.while cond body) savedFp savedRa
      panSt st (progStepsLen (compileCond L env cond) + 3) none panSt := by
  simp only [stmtWf, Bool.and_eq_true] at hwf
  obtain ⟨hwfC, hwfB⟩ := hwf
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
  simp only [compileStmt] at hcode
  rw [codeLoadedAt_append, codeLoadedAt_append, codeLoadedAt_append] at hcode
  obtain ⟨⟨⟨hcCond, hcJZero⟩, _hcBody⟩, _hcJBack⟩ := hcode
  obtain ⟨st1, hrunC, hrel1, hpc1, hfp1, hsf1, hsr1, hcall1, hshad1⟩ :=
    exec_cond_branch L decls K hadm env fw aw curPc (lenBody + 4) savedFp savedRa panSt st cond 0
      hrel hpc hcCond hcJZero (pcExecRange_sub hrange0 (Nat.le_refl _) (by omega))
      (by omega) (by omega) hwfC hroomC hevalC hwsFp hwsRa
  refine ⟨st1, hrunC, hrel1, ?_, hfp1, hsf1, hsr1, hcall1, hshad1⟩
  simp only [stmtBytes]
  simpa only [↓reduceIte, lenCond, lenBody, Nat.add_assoc] using hpc1

/-- Case B of `.while cond body`: `cond` evaluates to `w ≠ 0` and `panSt.clock ≠ 0`,
running one iteration of `body` (at `decClockHOLFinite panSt`) and continuing if `bodyRes = none`. -/
theorem exec_stmt_while_step {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64)
    (panSt bodyOutSt loopOutSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    [DecidablePred panSt.memaddrs]
    (cond : ExpHOL 64) (body : ProgHOL 64) (w : BitVec 64) (hwNe : w ≠ 0)
    (bodyRes loopRes : Option (PanSemResultExact 64)) (bodySteps loopSteps : Nat)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcode : CodeLoadedAt decls curPc (compileStmt L env nextSlot curPc epiPc breakPc (.while cond body)))
    (hrange : PcExecRange curPc (stmtBytes L env nextSlot (.while cond body)))
    (hcur4 : curPc % 4 = 0)
    (hepi63 : epiPc < 2 ^ 63)
    (hcurLeEpi : curPc + stmtBytes L env nextSlot (.while cond body) ≤ epiPc)
    (hfnSize : epiPc - curPc ≤ 1000000)
    (hwf : stmtWf L env nextSlot breakPc.isSome (.while cond body) = true)
    (hroomC : stackStart + 8 * (fw + expStackNeed env cond) ≤ (st.regs R_FP).toNat)
    (hevalC : panSt.evalHOLFinite cond = some (.val (.word w)))
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa)
    (hpostBody :
      let lenCond := progBytesLen (compileCond L env cond)
      let lenBody := stmtBytes L env nextSlot body
      let pcBody := curPc + lenCond + jumpCmpImmBytes (lenBody + 4)
      let pcEnd := pcBody + lenBody + 4
      ∀ st1 : AsmState 64,
        StateRel L decls K env fw aw 0 (decClockHOLFinite panSt) st1 →
        st1.pc = BitVec.ofNat 64 pcBody →
        st1.regs R_FP = st.regs R_FP →
        wordStoredAt st1.mem (st.regs R_FP) savedFp →
        wordStoredAt st1.mem (st.regs R_FP + 8) savedRa →
        StmtPost L decls K env nextSlot fw aw pcBody epiPc (some pcEnd) body savedFp savedRa
          (decClockHOLFinite panSt) st1 bodySteps bodyRes bodyOutSt)
    (hpostLoop : bodyRes = none →
      ∀ st3 : AsmState 64,
        StateRel L decls K env fw aw 0 bodyOutSt st3 →
        st3.pc = BitVec.ofNat 64 curPc →
        st3.regs R_FP = st.regs R_FP →
        wordStoredAt st3.mem (st.regs R_FP) savedFp →
        wordStoredAt st3.mem (st.regs R_FP + 8) savedRa →
        StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc (.while cond body) savedFp savedRa
          bodyOutSt st3 loopSteps loopRes loopOutSt) :
    match bodyRes with
    | none =>
        StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc (.while cond body) savedFp savedRa
          panSt st ((progStepsLen (compileCond L env cond) + 3 + bodySteps + 1) + loopSteps)
          loopRes loopOutSt
    | some .break =>
        StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc (.while cond body) savedFp savedRa
          panSt st (progStepsLen (compileCond L env cond) + 3 + bodySteps)
          none bodyOutSt
    | some r =>
        StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc (.while cond body) savedFp savedRa
          panSt st (progStepsLen (compileCond L env cond) + 3 + bodySteps)
          (some r) bodyOutSt := by
  simp only [stmtWf, Bool.and_eq_true] at hwf
  obtain ⟨hwfC, hwfB⟩ := hwf
  set lenCond := progBytesLen (compileCond L env cond)
  set lenBody := stmtBytes L env nextSlot body
  set pcBody := curPc + lenCond + jumpCmpImmBytes (lenBody + 4)
  set pcBack := pcBody + lenBody
  set pcEnd := pcBack + 4
  have hrange0 : PcExecRange curPc (lenCond + jumpCmpImmBytes (lenBody + 4) + lenBody + 4) := by
    simpa only [stmtBytes] using hrange
  have hcurLeEpi0 : curPc + (lenCond + jumpCmpImmBytes (lenBody + 4) + lenBody + 4) ≤ epiPc := by
    simpa only [stmtBytes] using hcurLeEpi
  have hlenB_4 : lenBody % 4 = 0 :=
    stmtBytes_mod4 L env nextSlot pcBody epiPc (some pcEnd) body hwfB (by omega) hepi63 (by omega) (by omega)
      (fun bpc hb => by simp only [Option.some.injEq] at hb; subst hb; omega)
  have hcBodyB : progBytesLen (compileStmt L env nextSlot pcBody epiPc (some pcEnd) body) = lenBody :=
    compileStmt_bytesLen_of_bounds L env nextSlot pcBody epiPc (some pcEnd) body hwfB (by omega) hepi63 (by omega) (by omega)
      (fun bpc hb => by simp only [Option.some.injEq] at hb; subst hb; omega)
  have hjZeroB : progBytesLen (emitJumpCmpImm .equal R_T0 0 (lenBody + 4)) = jumpCmpImmBytes (lenBody + 4) :=
    emitJumpCmpImm_bytes .equal R_T0 0 (lenBody + 4) (by omega)
  simp only [compileStmt] at hcode
  rw [codeLoadedAt_append, codeLoadedAt_append, codeLoadedAt_append] at hcode
  obtain ⟨⟨⟨hcCond, hcJZero⟩, _hcBody⟩, hcJBack⟩ := hcode
  obtain ⟨st1, hrunC, hrel1, hpc1, hfp1, hsf1, hsr1, hcall1, hshad1⟩ :=
    exec_cond_branch L decls K hadm env fw aw curPc (lenBody + 4) savedFp savedRa panSt st cond w
      hrel hpc hcCond hcJZero (pcExecRange_sub hrange0 (Nat.le_refl _) (by omega))
      (by omega) (by omega) hwfC hroomC hevalC hwsFp hwsRa
  rw [if_neg hwNe] at hpc1
  have hrel1_dec : StateRel L decls K env fw aw 0 (decClockHOLFinite panSt) st1 :=
    ⟨hrel1.okBase, hrel1.codeLoaded, hrel1.regBase, hrel1.regGp, hrel1.fpAligned, hrel1.fpBounds,
      hrel1.spEq, hrel1.ordMem, hrel1.globs, hrel1.locals, hrel1.declsOk⟩
  have hB := hpostBody st1 hrel1_dec hpc1 hfp1 hsf1 hsr1
  cases bodyRes with
  | none =>
    obtain ⟨st2, hrunB, hrel2, hpc2, hfp2, hsf2, hsr2, hcall2, hshad2⟩ := hB
    rw [hfp1] at hsf2 hsr2 hcall2 hshad2
    have hpcCond4 : lenCond % 4 = 0 := by
      have h4 := progBytesLen_eq_four_mul_steps (compileCond L env cond)
      dsimp only [lenCond]; omega
    have hjz4 : jumpCmpImmBytes (lenBody + 4) % 4 = 0 := by
      unfold jumpCmpImmBytes; split_ifs <;> decide
    have hpcBack4 : pcBack % 4 = 0 := by dsimp only [pcBack, pcBody]; omega
    have hcJBack2 : CodeAt st2.mem st2.memDomain pcBack (emitJump pcBack curPc) := by
      have h := hcJBack _ _ hrel2.codeLoaded
      rw [progBytesLen_append, progBytesLen_append, hjZeroB] at h
      have hpcBackEq : curPc + (progBytesLen (compileCond L env cond) + jumpCmpImmBytes (lenBody + 4) +
          progBytesLen (compileStmt L env nextSlot pcBody epiPc (some pcEnd) body)) = pcBack := by
        rw [hcBodyB]; dsimp only [pcBack, pcBody, lenCond]; omega
      rw [hpcBackEq] at h; exact h
    have hrunBack := exec_emitJump_near decls K st2 bodyOutSt.ffi pcBack curPc
      hrel2.okBase hpc2 hcJBack2
      (pcExecRange_sub hrange0 (by dsimp only [pcBack, pcBody]; omega) (by dsimp only [pcBack, pcBody]; omega))
      hpcBack4 hcur4 (by omega) (by omega) (Or.inr ⟨by dsimp only [pcBack, pcBody]; omega, by dsimp only [pcBack, pcBody]; omega⟩)
    let st3 := updPc (BitVec.ofNat 64 curPc) st2
    have hrel3 : StateRel L decls K env fw aw 0 bodyOutSt st3 :=
      ⟨⟨hrel2.okBase.memDomain_eq, hrel2.okBase.lr_eq, hrel2.okBase.be_eq,
        hrel2.okBase.align_eq, hrel2.okBase.not_failed⟩,
        hrel2.codeLoaded, hrel2.regBase, hrel2.regGp, hrel2.fpAligned, hrel2.fpBounds,
        hrel2.spEq, hrel2.ordMem, hrel2.globs, hrel2.locals, hrel2.declsOk⟩
    have hL := hpostLoop rfl st3 hrel3 rfl (hfp2.trans hfp1) hsf2 hsr2
    have hrunIter : AsmRun (mkSubmission decls K) st panSt.ffi
        (progStepsLen (compileCond L env cond) + 3 + bodySteps + 1) st3 bodyOutSt.ffi :=
      AsmRun.trans (AsmRun.trans hrunC hrunB) hrunBack
    exact stmtPost_prefix_run hrunIter (hfp2.trans hfp1)
      (callerStackPreserved_trans hcall1 hcall2) (shadowedMemPreserved_trans hshad1 hshad2) hL
  | some r =>
    cases r with
    | «break» =>
      obtain ⟨bpc, hbpc', st2, hrunB, hrel2, hpc2, hfp2, hsf2, hsr2, hcall2, hshad2⟩ := hB
      simp only [Option.some.injEq] at hbpc'; subst hbpc'
      rw [hfp1] at hsf2 hsr2 hcall2 hshad2
      refine ⟨st2, AsmRun.trans hrunC hrunB, hrel2, ?_, hfp2.trans hfp1, hsf2, hsr2,
        callerStackPreserved_trans hcall1 hcall2, shadowedMemPreserved_trans hshad1 hshad2⟩
      simp only [stmtBytes]
      simpa only [pcEnd, pcBack, pcBody, lenCond, lenBody, Nat.add_assoc] using hpc2
    | returned v =>
      exact stmtPost_prefix_run hrunC hfp1 hcall1 hshad1
        (stmtPost_early_transfer (env1 := env) (nextSlot1 := nextSlot) (curPc1 := pcBody)
          (breakPc1 := some pcEnd) (p1 := body) (res := some (.returned v))
          (by simp) (by simp) rfl rfl rfl id hB)
    | exception eid v =>
      exact stmtPost_prefix_run hrunC hfp1 hcall1 hshad1
        (stmtPost_early_transfer (env1 := env) (nextSlot1 := nextSlot) (curPc1 := pcBody)
          (breakPc1 := some pcEnd) (p1 := body) (res := some (.exception eid v))
          (by simp) (by simp) rfl rfl rfl id hB)
    | finalFfi ev =>
      exact AsmRun.transHalt hrunC hB
    | «continue» | error | timeOut => exact hB

end InitECandidate.Solver.PanDirect
